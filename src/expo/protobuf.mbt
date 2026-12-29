// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The `Content-Type` an HTTP response should carry for the delimited
/// `io.prometheus.client.MetricFamily` protobuf stream.
pub let protobuf_content_type : String = "application/vnd.google.protobuf; proto=io.prometheus.client.MetricFamily; encoding=delimited"

///|
fn proto_type(kind : @metric.Kind) -> Int32 {
  match kind {
    @metric.Kind::Counter => 0
    @metric.Kind::Gauge => 1
    @metric.Kind::Summary => 2
    @metric.Kind::Unknown => 3
    @metric.Kind::Histogram => 4
    @metric.Kind::GaugeHistogram => 5
    @metric.Kind::Info => 1
    @metric.Kind::StateSet => 1
  }
}

///|
fn append_double(buf : Buffer, number : Int32, value : Double) -> Unit {
  @wire.append_tag(buf, number, @wire.WireType::Fixed64)
  @wire.append_fixed64(buf, value.reinterpret_as_uint64())
}

///|
fn append_uint(buf : Buffer, number : Int32, value : Int64) -> Unit {
  @wire.append_tag(buf, number, @wire.WireType::Varint)
  @wire.append_varint(buf, value.reinterpret_as_uint64())
}

///|
fn append_sint(buf : Buffer, number : Int32, value : Int64) -> Unit {
  @wire.append_tag(buf, number, @wire.WireType::Varint)
  @wire.append_varint(buf, @wire.encode_zigzag(value))
}

///|
fn timestamp_proto(seconds : Double) -> Bytes {
  let whole = seconds.floor()
  let nanos = ((seconds - whole) * 1.0e9).round().to_int()
  let body = Buffer()
  if whole != 0.0 {
    append_uint(body, 1, whole.to_int64())
  }
  if nanos != 0 {
    append_uint(body, 2, nanos.to_int64())
  }
  body.to_bytes()
}

///|
fn append_enum(buf : Buffer, number : Int32, value : Int32) -> Unit {
  @wire.append_tag(buf, number, @wire.WireType::Varint)
  @wire.append_varint(buf, value.to_uint64())
}

///|
fn append_string(buf : Buffer, number : Int32, value : String) -> Unit {
  @wire.append_tag(buf, number, @wire.WireType::LengthDelimited)
  @wire.append_string(buf, value)
}

///|
fn append_message(buf : Buffer, number : Int32, body : Bytes) -> Unit {
  @wire.append_tag(buf, number, @wire.WireType::LengthDelimited)
  @wire.append_bytes(buf, body)
}

///|
fn label_pair(name : String, value : String) -> Bytes {
  let body = Buffer()
  append_string(body, 1, name)
  append_string(body, 2, value)
  body.to_bytes()
}

///|
fn quantile(q : Double, value : Double) -> Bytes {
  let body = Buffer()
  append_double(body, 1, q)
  append_double(body, 2, value)
  body.to_bytes()
}

///|
fn bucket(
  upper_bound : Double,
  cumulative_count : Int64,
  exemplar : @metric.Exemplar?,
) -> Bytes {
  let body = Buffer()
  append_uint(body, 1, cumulative_count)
  append_double(body, 2, upper_bound)
  if exemplar is Some(ex) {
    append_message(body, 3, exemplar_proto(ex))
  }
  body.to_bytes()
}

///|
fn gauge(value : Double) -> Bytes {
  let body = Buffer()
  append_double(body, 1, value)
  body.to_bytes()
}

///|
fn exemplar_proto(ex : @metric.Exemplar) -> Bytes {
  let body = Buffer()
  for pair in ex.labels {
    append_message(body, 1, label_pair(pair.0, pair.1))
  }
  append_double(body, 2, ex.value)
  if ex.timestamp is Some(t) {
    append_message(body, 3, timestamp_proto(t))
  }
  body.to_bytes()
}

///|
fn counter(value : Double, exemplar : @metric.Exemplar?) -> Bytes {
  let body = Buffer()
  append_double(body, 1, value)
  if exemplar is Some(ex) {
    append_message(body, 2, exemplar_proto(ex))
  }
  body.to_bytes()
}

///|
fn summary(
  count : Int64,
  sum : Double,
  quantiles : Array[(Double, Double)],
) -> Bytes {
  let body = Buffer()
  append_uint(body, 1, count)
  append_double(body, 2, sum)
  for q in quantiles {
    append_message(body, 3, quantile(q.0, q.1))
  }
  body.to_bytes()
}

///|
fn exemplar_in(
  exemplars : Array[@metric.Exemplar],
  bounds : Array[(Double, Int64)],
  index : Int32,
) -> @metric.Exemplar? {
  for ex in exemplars {
    let mut at = bounds.length()
    for i, entry in bounds {
      if ex.value <= entry.0 {
        at = i
        break
      }
    }
    if at == index {
      return Some(ex)
    }
  }
  None
}

///|
fn spans_of(
  buckets : Array[(Int32, Int64)],
) -> (Array[(Int32, Int32)], Array[Int64]) {
  let spans : Array[(Int32, Int32)] = []
  let deltas : Array[Int64] = []
  let mut previous = 0L
  let mut next = 0
  for n, entry in buckets {
    let gap = entry.0 - next
    if n == 0 || gap > 2 {
      spans.push((gap, 0))
    } else {
      for _ in 0..<gap {
        let last = spans.length() - 1
        spans[last] = (spans[last].0, spans[last].1 + 1)
        deltas.push(0L - previous)
        previous = 0L
      }
    }
    let last = spans.length() - 1
    spans[last] = (spans[last].0, spans[last].1 + 1)
    deltas.push(entry.1 - previous)
    previous = entry.1
    next = entry.0 + 1
  }
  (spans, deltas)
}

///|
fn span(offset : Int32, length : Int32) -> Bytes {
  let body = Buffer()
  append_sint(body, 1, offset.to_int64())
  append_uint(body, 2, length.to_int64())
  body.to_bytes()
}

///|
fn histogram(
  count : Int64,
  sum : Double,
  buckets : Array[(Double, Int64)],
  exemplars : Array[@metric.Exemplar],
  sparse : @metric.Sparse?,
) -> Bytes {
  let body = Buffer()
  append_uint(body, 1, count)
  append_double(body, 2, sum)
  for i, entry in buckets {
    if entry.0 != 1.0 / 0.0 {
      append_message(
        body,
        3,
        bucket(entry.0, entry.1, exemplar_in(exemplars, buckets, i)),
      )
    }
  }
  if exemplar_in(exemplars, buckets, buckets.length()) is Some(ex) {
    append_message(body, 3, bucket(1.0 / 0.0, count, Some(ex)))
  }
  if sparse is Some(native) {
    append_sint(body, 5, native.schema.to_int64())
    append_double(body, 6, native.zero_threshold)
    append_uint(body, 7, native.zero_count)
    let (negative, negative_deltas) = spans_of(native.negative)
    let (positive, positive_deltas) = spans_of(native.positive)
    for s in negative {
      append_message(body, 9, span(s.0, s.1))
    }
    for d in negative_deltas {
      append_sint(body, 10, d)
    }
    if native.zero_threshold == 0.0 &&
      native.zero_count == 0L &&
      positive.is_empty() &&
      negative.is_empty() {
      append_message(body, 12, span(0, 0))
    }
    for s in positive {
      append_message(body, 12, span(s.0, s.1))
    }
    for d in positive_deltas {
      append_sint(body, 13, d)
    }
    for ex in native.exemplars {
      append_message(body, 16, exemplar_proto(ex))
    }
  }
  body.to_bytes()
}

///|
fn first_exemplar(exemplars : Array[@metric.Exemplar]) -> @metric.Exemplar? {
  if exemplars.length() == 0 {
    None
  } else {
    Some(exemplars[0])
  }
}

///|
fn append_timestamp(buf : Buffer, timestamp : Double?) -> Unit {
  if timestamp is Some(ts) {
    append_uint(buf, 6, (ts * 1000.0).to_int64())
  }
}

///|
fn number_metric(family : @metric.MetricFamily, point : @metric.Point) -> Bytes {
  let body = Buffer()
  for pair in point.labels {
    append_message(body, 1, label_pair(pair.0, pair.1))
  }
  if point.value is @metric.Value::Number(v) {
    match family.kind {
      @metric.Kind::Counter =>
        append_message(body, 3, counter(v, first_exemplar(point.exemplars)))
      @metric.Kind::Unknown => append_message(body, 5, gauge(v))
      _ => append_message(body, 2, gauge(v))
    }
  }
  append_timestamp(body, point.timestamp)
  body.to_bytes()
}

///|
fn histogram_metric(point : @metric.Point) -> Bytes {
  let body = Buffer()
  for pair in point.labels {
    append_message(body, 1, label_pair(pair.0, pair.1))
  }
  match point.value {
    @metric.Value::Buckets(buckets~, sum~, count~) =>
      append_message(
        body,
        7,
        histogram(count, sum, buckets, point.exemplars, None),
      )
    @metric.Value::Native(buckets~, sparse~, sum~, count~) =>
      append_message(
        body,
        7,
        histogram(count, sum, buckets, point.exemplars, Some(sparse)),
      )
    _ => ()
  }
  append_timestamp(body, point.timestamp)
  body.to_bytes()
}

///|
fn summary_metric(point : @metric.Point) -> Bytes {
  let body = Buffer()
  for pair in point.labels {
    append_message(body, 1, label_pair(pair.0, pair.1))
  }
  if point.value is @metric.Value::Quantiles(quantiles~, sum~, count~) {
    append_message(body, 4, summary(count, sum, quantiles))
  }
  append_timestamp(body, point.timestamp)
  body.to_bytes()
}

///|
fn state_metrics(
  family : @metric.MetricFamily,
  point : @metric.Point,
  out : Buffer,
) -> Unit {
  if point.value is @metric.Value::State(states~) {
    for state in states {
      let body = Buffer()
      for pair in point.labels {
        append_message(body, 1, label_pair(pair.0, pair.1))
      }
      append_message(body, 1, label_pair(family.name, state.0))
      append_message(body, 2, gauge(if state.1 { 1.0 } else { 0.0 }))
      append_timestamp(body, point.timestamp)
      append_message(out, 4, body.to_bytes())
    }
  }
}

///|
fn encode_family_metrics(
  family : @metric.MetricFamily,
  point : @metric.Point,
  out : Buffer,
) -> Unit {
  match point.value {
    @metric.Value::State(_) => state_metrics(family, point, out)
    @metric.Value::Number(_) =>
      append_message(out, 4, number_metric(family, point))
    @metric.Value::Buckets(_) | @metric.Value::Native(_) =>
      append_message(out, 4, histogram_metric(point))
    @metric.Value::Quantiles(_) => append_message(out, 4, summary_metric(point))
  }
}

///|
fn encode_family(family : @metric.MetricFamily) -> Bytes {
  let body = Buffer()
  append_string(body, 1, text_declared(family.kind, family.name).0)
  append_string(body, 2, family.help)
  append_enum(body, 3, proto_type(family.kind))
  for point in family.metrics {
    encode_family_metrics(family, point, body)
  }
  body.to_bytes()
}

///|
/// Write families in the Prometheus delimited protobuf format
/// (`io.prometheus.client.MetricFamily`).
pub fn protobuf(families : Array[@metric.MetricFamily]) -> Bytes {
  let out = Buffer()
  for family in families {
    @wire.append_bytes(out, encode_family(family))
  }
  out.to_bytes()
}
