// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "asgi middleware normalizes path and attaches traceparent exemplar" {
  let reg = @metric.Registry::new()
  let now : Ref[Double] = { val: 100.0, }
  let mw = middleware(reg, now=fn() { now.val }, normalize_path=fn(p) {
    if p.has_prefix("/items/") {
      "/items/:id"
    } else {
      p
    }
  })
  let inner : @moonasgi.Handler = fn(_req) {
    now.val = now.val + 0.125
    @moonasgi.Response::new(200, [], @utf8.encode("ok"))
  }
  let wrapped = mw(inner)
  let tp = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
  for id in ["1", "2", "3"] {
    let req = empty_request("GET", "/items/" + id, [("traceparent", tp)])
    ignore(wrapped(req))
  }
  let om = @expo.openmetrics(reg.collect())
  assert_true(om.contains("route=\"/items/:id\""))
  assert_false(om.contains("/items/1"))
  assert_true(om.contains("trace_id=\"4bf92f3577b34da6a3ce929d0e0e4736\""))
}

///|
test "asgi app compresses response for gzip and zstd" {
  let reg = @metric.Registry::new()
  reg.counter("reqs", "Requests.").inc(by=7.0)
  let handler = app(reg)
  let req_gz = empty_request("GET", "/metrics", [("Accept-Encoding", "gzip")])
  let resp_gz = handler(req_gz)
  assert_eq(resp_gz.header("Content-Encoding"), Some("gzip"))
  let plain_gz = @gzip.gunzip(resp_gz.body[:])
  assert_true(@utf8.decode(plain_gz).contains("reqs_total 7.0"))
  let req_zs = empty_request("GET", "/metrics", [("Accept-Encoding", "zstd")])
  let resp_zs = handler(req_zs)
  assert_eq(resp_zs.header("Content-Encoding"), Some("zstd"))
  let plain_zs = @zstd.unzstd(resp_zs.body[:])
  assert_true(@utf8.decode(plain_zs).contains("reqs_total 7.0"))
}
