// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single label pair in a Prometheus Remote-Write v1 time series.
#derive(Eq, Debug)
pub(all) struct RwLabel {
  name : String
  value : String
}

///|
/// A single `(value, timestamp_ms)` observation in a Prometheus Remote-Write v1 series.
#derive(Eq, Debug)
pub(all) struct RwSample {
  value : Double
  timestamp_ms : Int64
}

///|
/// One labeled time series in a Prometheus Remote-Write v1 `WriteRequest`.
#derive(Eq, Debug)
pub(all) struct RwTimeSeries {
  labels : Array[RwLabel]
  samples : Array[RwSample]
}

///|
/// A Prometheus Remote-Write v1 `prometheus.WriteRequest` message.
#derive(Eq, Debug)
pub(all) struct WriteRequest {
  timeseries : Array[RwTimeSeries]
}

///|
/// Binary HTTP POST payload ready to send to a Prometheus Remote-Write endpoint.
#derive(Eq, Debug)
pub(all) struct RemoteProtoRequest {
  http_method : String
  url : String
  headers : Array[(String, String)]
  body : Bytes
}

///|
/// Decode errors raised on malformed Remote-Write protobuf wire input.
pub suberror RemoteWriteError {
  InvalidWire(String)
}

///|
fn encode_rw_label(label : RwLabel) -> Bytes {
  let w = @wire.Writer::new()
  if label.name != "" {
    w.string_(1, label.name)
  }
  if label.value != "" {
    w.string_(2, label.value)
  }
  w.to_bytes()
}

///|
fn encode_rw_sample(sample : RwSample) -> Bytes {
  let w = @wire.Writer::new()
  if sample.value != 0.0 {
    w.double_(1, sample.value)
  }
  if sample.timestamp_ms != 0L {
    w.int64(2, sample.timestamp_ms)
  }
  w.to_bytes()
}

///|
fn encode_rw_timeseries(ts : RwTimeSeries) -> Bytes {
  let w = @wire.Writer::new()
  for l in ts.labels {
    w.message_(1, encode_rw_label(l))
  }
  for s in ts.samples {
    w.message_(2, encode_rw_sample(s))
  }
  w.to_bytes()
}

///|
/// Encode a Prometheus Remote-Write v1 `WriteRequest` into standard protobuf wire bytes.
pub fn encode_write_request(req : WriteRequest) -> Bytes {
  let w = @wire.Writer::new()
  for ts in req.timeseries {
    w.message_(1, encode_rw_timeseries(ts))
  }
  w.to_bytes()
}

///|
fn decode_rw_label(data : Bytes) -> RwLabel raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let mut name = ""
  let mut value = ""
  while !r.eof() {
    let (field, wt) = r.read_tag() catch {
      e => raise InvalidWire("label tag: " + e.to_string())
    }
    match (field, wt) {
      (1, LengthDelimited) =>
        name = r.read_string() catch {
          e => raise InvalidWire("label name: " + e.to_string())
        }
      (2, LengthDelimited) =>
        value = r.read_string() catch {
          e => raise InvalidWire("label value: " + e.to_string())
        }
      _ =>
        r.skip(wt) catch {
          e => raise InvalidWire("label skip: " + e.to_string())
        }
    }
  }
  { name, value, }
}

///|
fn decode_rw_sample(data : Bytes) -> RwSample raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let mut value = 0.0
  let mut timestamp_ms = 0L
  while !r.eof() {
    let (field, wt) = r.read_tag() catch {
      e => raise InvalidWire("sample tag: " + e.to_string())
    }
    match (field, wt) {
      (1, Fixed64) => {
        let bits = r.read_fixed64() catch {
          e => raise InvalidWire("sample value: " + e.to_string())
        }
        value = bits.reinterpret_as_double()
      }
      (2, Varint) => {
        let raw = r.read_varint() catch {
          e => raise InvalidWire("sample timestamp: " + e.to_string())
        }
        timestamp_ms = raw.reinterpret_as_int64()
      }
      _ =>
        r.skip(wt) catch {
          e => raise InvalidWire("sample skip: " + e.to_string())
        }
    }
  }
  { value, timestamp_ms, }
}

///|
fn decode_rw_timeseries(data : Bytes) -> RwTimeSeries raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let labels : Array[RwLabel] = []
  let samples : Array[RwSample] = []
  while !r.eof() {
    let (field, wt) = r.read_tag() catch {
      e => raise InvalidWire("timeseries tag: " + e.to_string())
    }
    match (field, wt) {
      (1, LengthDelimited) => {
        let raw = r.read_bytes() catch {
          e => raise InvalidWire("timeseries label: " + e.to_string())
        }
        labels.push(decode_rw_label(raw))
      }
      (2, LengthDelimited) => {
        let raw = r.read_bytes() catch {
          e => raise InvalidWire("timeseries sample: " + e.to_string())
        }
        samples.push(decode_rw_sample(raw))
      }
      _ =>
        r.skip(wt) catch {
          e => raise InvalidWire("timeseries skip: " + e.to_string())
        }
    }
  }
  { labels, samples, }
}

///|
/// Decode protobuf wire bytes into a Prometheus Remote-Write v1 `WriteRequest`.
pub fn decode_write_request(
  data : BytesView,
) -> WriteRequest raise RemoteWriteError {
  let r = @wire.Reader::new(data.to_owned())
  let timeseries : Array[RwTimeSeries] = []
  while !r.eof() {
    let (field, wt) = r.read_tag() catch {
      e => raise InvalidWire("write request tag: " + e.to_string())
    }
    match (field, wt) {
      (1, LengthDelimited) => {
        let raw = r.read_bytes() catch {
          e => raise InvalidWire("write request timeseries: " + e.to_string())
        }
        timeseries.push(decode_rw_timeseries(raw))
      }
      _ =>
        r.skip(wt) catch {
          e => raise InvalidWire("write request skip: " + e.to_string())
        }
    }
  }
  { timeseries, }
}

///|
fn make_labels(
  metric_name : String,
  base : Array[(String, String)],
  extra? : (String, String),
) -> Array[RwLabel] {
  let out : Array[RwLabel] = [{ name: "__name__", value: metric_name, }]
  for pair in base {
    out.push({ name: pair.0, value: pair.1, })
  }
  if extra is Some(p) {
    out.push({ name: p.0, value: p.1, })
  }
  out
}

///|
/// Convert collected `MetricFamily` records into a Prometheus Remote-Write v1 `WriteRequest`.
pub fn write_request_of_families(
  families : Array[@metric.MetricFamily],
  timestamp_ms : Int64,
) -> WriteRequest {
  let series : Array[RwTimeSeries] = []
  for fam in families {
    for pt in fam.metrics {
      let ts_ms = match pt.timestamp {
        Some(sec) => (sec * 1000.0).to_int64()
        None => timestamp_ms
      }
      match pt.value {
        Number(v) =>
          series.push({
            labels: make_labels(fam.name, pt.labels),
            samples: [{ value: v, timestamp_ms: ts_ms, }],
          })
        Buckets(buckets~, sum~, count~) | Native(buckets~, sum~, count~, ..) => {
          for b in buckets {
            series.push({
              labels: make_labels(
                fam.name + "_bucket",
                pt.labels,
                extra=("le", @expo.format_float(b.0)),
              ),
              samples: [{ value: b.1.to_double(), timestamp_ms: ts_ms, }],
            })
          }
          series.push({
            labels: make_labels(fam.name + "_sum", pt.labels),
            samples: [{ value: sum, timestamp_ms: ts_ms, }],
          })
          series.push({
            labels: make_labels(fam.name + "_count", pt.labels),
            samples: [{ value: count.to_double(), timestamp_ms: ts_ms, }],
          })
        }
        Quantiles(quantiles~, sum~, count~) => {
          for q in quantiles {
            series.push({
              labels: make_labels(
                fam.name,
                pt.labels,
                extra=("quantile", @expo.format_float(q.0)),
              ),
              samples: [{ value: q.1, timestamp_ms: ts_ms, }],
            })
          }
          series.push({
            labels: make_labels(fam.name + "_sum", pt.labels),
            samples: [{ value: sum, timestamp_ms: ts_ms, }],
          })
          series.push({
            labels: make_labels(fam.name + "_count", pt.labels),
            samples: [{ value: count.to_double(), timestamp_ms: ts_ms, }],
          })
        }
        State(states~) =>
          for st in states {
            series.push({
              labels: make_labels(fam.name, pt.labels, extra=(fam.name, st.0)),
              samples: [
                { value: if st.1 { 1.0 } else { 0.0 }, timestamp_ms: ts_ms, },
              ],
            })
          }
      }
    }
  }
  { timeseries: series, }
}

///|
/// Collect all metrics from `reg` and convert them into a Prometheus Remote-Write v1 `WriteRequest`.
pub fn write_request_of_registry(
  reg : @metric.Registry,
  timestamp_ms : Int64,
) -> WriteRequest {
  write_request_of_families(reg.collect(), timestamp_ms)
}

///|
/// Encode and Snappy-block-compress a Remote-Write v1 `WriteRequest`.
pub fn encode_write_request_snappy(req : WriteRequest) -> Bytes {
  @snappy.snappy(encode_write_request(req)[:])
}

///|
/// Decompress a Snappy-block-compressed Remote-Write v1 payload and decode it.
pub fn decode_write_request_snappy(
  data : BytesView,
  limit? : Int32,
) -> WriteRequest raise RemoteWriteError {
  let raw = @snappy.unsnappy(data, limit?) catch {
    e => raise InvalidWire("snappy decompress: " + e.to_string())
  }
  decode_write_request(raw[:])
}

///|
/// Build a Prometheus Remote-Write v1 protobuf POST request for `req`.
/// When `snappy` is true, compresses the body with Snappy block framing and
/// adds `Content-Encoding: snappy`.
pub fn RemoteWriter::protobuf_request(
  self : RemoteWriter,
  req : WriteRequest,
  snappy~ : Bool = false,
) -> RemoteProtoRequest {
  let headers : Array[(String, String)] = [
    ("Content-Type", "application/x-protobuf"),
    ("X-Prometheus-Remote-Write-Version", "0.1.0"),
  ]
  let body = if snappy {
    headers.push(("Content-Encoding", "snappy"))
    encode_write_request_snappy(req)
  } else {
    encode_write_request(req)
  }
  { http_method: "POST", url: self.endpoint, headers, body, }
}
