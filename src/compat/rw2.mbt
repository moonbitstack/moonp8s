// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Compression negotiation for Prometheus Remote-Write v2 (PRW 2.0).
#derive(Eq, Debug)
pub(all) enum Rw2Compression {
  None
  Snappy
  Zstd
}

///|
/// PRW 2.0 sample referencing symbol-table indices via its owning series.
#derive(Eq, Debug)
pub(all) struct Rw2Sample {
  value : Double
  timestamp_ms : Int64
}

///|
/// PRW 2.0 exemplar referencing label pairs via `symbols` indices `(name_ref, value_ref)`.
#derive(Eq, Debug)
pub(all) struct Rw2Exemplar {
  labels_refs : Array[Int32]
  value : Double
  timestamp_ms : Int64
}

///|
/// Inline series metadata in PRW 2.0 referencing `symbols` indices.
#derive(Eq, Debug)
pub(all) struct Rw2Metadata {
  metric_type : Int32
  help_ref : Int32
  unit_ref : Int32
}

///|
/// Compact native sparse histogram representation inside a PRW 2.0 time series.
#derive(Eq, Debug)
pub(all) struct Rw2NativeHist {
  count : Int64
  sum : Double
  schema : Int32
  zero_threshold : Double
  zero_count : Int64
  positive : Array[(Int32, Int64)]
  negative : Array[(Int32, Int64)]
  timestamp_ms : Int64
}

///|
/// One time series in `io.prometheus.write.v2.Request`.
#derive(Eq, Debug)
pub(all) struct Rw2TimeSeries {
  labels_refs : Array[Int32]
  samples : Array[Rw2Sample]
  exemplars : Array[Rw2Exemplar]
  histograms : Array[Rw2NativeHist]
  metadata : Rw2Metadata?
  created_timestamp_ms : Int64
}

///|
/// Prometheus Remote-Write v2 (`io.prometheus.write.v2.Request`) message with
/// a globally deduplicated `symbols` string table.
#derive(Eq, Debug)
pub(all) struct WriteRequest2 {
  symbols : Array[String]
  timeseries : Array[Rw2TimeSeries]
}

///|
fn encode_rw2_metadata(m : Rw2Metadata) -> Bytes {
  let w = @wire.Writer::new()
  if m.metric_type != 0 {
    w.int32(1, m.metric_type)
  }
  if m.help_ref != 0 {
    w.uint32(2, m.help_ref.reinterpret_as_uint())
  }
  if m.unit_ref != 0 {
    w.uint32(3, m.unit_ref.reinterpret_as_uint())
  }
  w.to_bytes()
}

///|
fn encode_rw2_sample(s : Rw2Sample) -> Bytes {
  let w = @wire.Writer::new()
  if s.value != 0.0 {
    w.double_(1, s.value)
  }
  if s.timestamp_ms != 0L {
    w.int64(2, s.timestamp_ms)
  }
  w.to_bytes()
}

///|
fn encode_rw2_exemplar(ex : Rw2Exemplar) -> Bytes {
  let w = @wire.Writer::new()
  for r in ex.labels_refs {
    w.uint32(1, r.reinterpret_as_uint())
  }
  if ex.value != 0.0 {
    w.double_(2, ex.value)
  }
  if ex.timestamp_ms != 0L {
    w.int64(3, ex.timestamp_ms)
  }
  w.to_bytes()
}

///|
fn encode_rw2_pair(p : (Int32, Int64)) -> Bytes {
  let w = @wire.Writer::new()
  w.sint32(1, p.0)
  w.sint64(2, p.1)
  w.to_bytes()
}

///|
fn encode_rw2_hist(h : Rw2NativeHist) -> Bytes {
  let w = @wire.Writer::new()
  w.uint64(1, h.count.reinterpret_as_uint64())
  w.double_(2, h.sum)
  w.sint32(3, h.schema)
  w.double_(4, h.zero_threshold)
  w.uint64(5, h.zero_count.reinterpret_as_uint64())
  for p in h.positive {
    w.message_(6, encode_rw2_pair(p))
  }
  for n in h.negative {
    w.message_(7, encode_rw2_pair(n))
  }
  if h.timestamp_ms != 0L {
    w.int64(8, h.timestamp_ms)
  }
  w.to_bytes()
}

///|
fn encode_rw2_series(ts : Rw2TimeSeries) -> Bytes {
  let w = @wire.Writer::new()
  for r in ts.labels_refs {
    w.uint32(1, r.reinterpret_as_uint())
  }
  for s in ts.samples {
    w.message_(2, encode_rw2_sample(s))
  }
  for ex in ts.exemplars {
    w.message_(3, encode_rw2_exemplar(ex))
  }
  for h in ts.histograms {
    w.message_(4, encode_rw2_hist(h))
  }
  if ts.metadata is Some(m) {
    w.message_(5, encode_rw2_metadata(m))
  }
  if ts.created_timestamp_ms != 0L {
    w.int64(6, ts.created_timestamp_ms)
  }
  w.to_bytes()
}

///|
/// Encode a PRW 2.0 `WriteRequest2` into protobuf wire bytes.
pub fn encode_write_request2(req : WriteRequest2) -> Bytes {
  let w = @wire.Writer::new()
  for sym in req.symbols {
    w.string_(1, sym)
  }
  for ts in req.timeseries {
    w.message_(2, encode_rw2_series(ts))
  }
  w.to_bytes()
}
