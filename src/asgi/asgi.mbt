// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn now_seconds() -> Double {
  @env.now().reinterpret_as_int64().to_double() / 1000.0
}

///|
fn plain(status : Int32, body : String) -> @moonasgi.Response {
  @moonasgi.Response::new(
    status,
    [("Content-Type", "text/plain; charset=utf-8")],
    @utf8.encode(body),
  )
}

///|
fn encode_response(
  accept_encoding : String,
  content_type : String,
  raw : Bytes,
) -> @moonasgi.Response {
  let headers : Array[(String, String)] = [("Content-Type", content_type)]
  if accept_encoding.contains("zstd") {
    headers.push(("Content-Encoding", "zstd"))
    @moonasgi.Response::new(200, headers, @zstd.zstd(raw[:]))
  } else if accept_encoding.contains("gzip") {
    headers.push(("Content-Encoding", "gzip"))
    @moonasgi.Response::new(200, headers, @gzip.gzip(raw[:]))
  } else {
    @moonasgi.Response::new(200, headers, raw)
  }
}

///|
/// A `/metrics` handler for a registry. `GET` negotiates the format from the
/// `Accept` header and optionally compresses the body based on
/// `Accept-Encoding` (`zstd` or `gzip`). `OPTIONS` advertises allowed methods,
/// anything else is refused with 405, and `/favicon.ico` is answered empty.
pub fn app(registry : @metric.Registry) -> @moonasgi.Handler {
  fn(request) {
    if request.http_method == "OPTIONS" {
      @moonasgi.Response::new(200, [("Allow", "OPTIONS,GET")], @utf8.encode(""))
    } else if request.http_method != "GET" {
      plain(405, "# HTTP 405: use OPTIONS or GET\n")
    } else if request.path == "/favicon.ico" {
      @moonasgi.Response::new(200, [], @utf8.encode(""))
    } else {
      let accept = request.header("Accept").unwrap_or("")
      let enc = request.header("Accept-Encoding").unwrap_or("")
      let families = registry.collect()
      if @expo.wants_protobuf(accept) {
        encode_response(
          enc,
          @expo.protobuf_content_type,
          @expo.protobuf(families),
        )
      } else {
        let format = @expo.negotiate(accept)
        let body = match format {
          @expo.Format::Text004 => @expo.text(families)
          @expo.Format::OpenMetrics100 => @expo.openmetrics(families)
        }
        encode_response(enc, format.content_type(), @utf8.encode(body))
      }
    }
  }
}

///|
/// A middleware that counts handled requests (`http_requests`, labelled by
/// method, route, and status) and observes their duration in seconds
/// (`http_request_duration_seconds`, labelled by method and route).
///
/// - `normalize_path`: optional route template normalizer to prevent dynamic
///   path segments (e.g. `/items/987`) from exploding label cardinality.
/// - Automatically parses W3C `traceparent` headers into OpenMetrics exemplars
///   on the observed duration sample.
pub fn middleware(
  registry : @metric.Registry,
  now? : () -> Double,
  normalize_path? : (String) -> String,
) -> @moonasgi.Middleware raise @metric.Refused {
  let clock = now.unwrap_or(fn() { now_seconds() })
  let requests = @metric.Family::new(["method", "route", "status"], fn() {
    @metric.Counter::new()
  })
  registry.register("http_requests", "HTTP requests handled.", requests)
  let duration = @metric.Family::new(["method", "route"], fn() raise @metric.Refused {
    @metric.Histogram::new()
  })
  registry.register(
    "http_request_duration_seconds", "HTTP request duration in seconds.", duration,
  )
  fn(next : (@moonasgi.Request) -> @moonasgi.Response) {
    fn(request : @moonasgi.Request) -> @moonasgi.Response {
      let start = clock()
      let response = next(request)
      let elapsed = clock() - start
      let route = match normalize_path {
        Some(f) => f(request.path)
        None => request.path
      }
      let exemplar : @metric.Exemplar? = match request.header("traceparent") {
        Some(tp) =>
          match @metric.parse_traceparent(tp) {
            Some((trace_id, span_id)) =>
              Some(
                @metric.Exemplar::new(
                  [("trace_id", trace_id), ("span_id", span_id)],
                  elapsed,
                  timestamp=start + elapsed,
                ),
              ) catch {
                _ => None
              }
            None => None
          }
        None => None
      }
      try {
        requests
        .labels([request.http_method, route, response.status.to_string()])
        .inc()
        duration
        .labels([request.http_method, route])
        .observe(elapsed, exemplar?)
      } catch {
        @metric.Refused(_) => ()
      }
      response
    }
  }
}
