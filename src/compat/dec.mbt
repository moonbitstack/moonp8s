// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn check_sym(idx : Int32, sym_len : Int32) -> Int32 raise RemoteWriteError {
  if idx < 0 || idx >= sym_len {
    raise InvalidWire("symbol index out of bounds: " + idx.to_string())
  }
  idx
}

///|
fn decode_rw2_metadata(
  data : Bytes,
  sym_len : Int32,
) -> Rw2Metadata raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let mut metric_type = 0
  let mut help_ref = 0
  let mut unit_ref = 0
  while !r.eof() {
    let (f, wt) = r.read_tag() catch { e => raise InvalidWire(e.to_string()) }
    match (f, wt) {
      (1, Varint) =>
        metric_type = (r.read_varint() catch {
          e => raise InvalidWire(e.to_string())
        }).to_int()
      (2, Varint) =>
        help_ref = check_sym(
          (r.read_varint() catch { e => raise InvalidWire(e.to_string()) }).to_int(),
          sym_len,
        )
      (3, Varint) =>
        unit_ref = check_sym(
          (r.read_varint() catch { e => raise InvalidWire(e.to_string()) }).to_int(),
          sym_len,
        )
      _ => r.skip(wt) catch { e => raise InvalidWire(e.to_string()) }
    }
  }
  { metric_type, help_ref, unit_ref, }
}

///|
fn decode_rw2_exemplar(
  data : Bytes,
  sym_len : Int32,
) -> Rw2Exemplar raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let labels_refs : Array[Int32] = []
  let mut value = 0.0
  let mut timestamp_ms = 0L
  while !r.eof() {
    let (f, wt) = r.read_tag() catch { e => raise InvalidWire(e.to_string()) }
    match (f, wt) {
      (1, Varint) =>
        labels_refs.push(
          check_sym(
            (r.read_varint() catch { e => raise InvalidWire(e.to_string()) }).to_int(),
            sym_len,
          ),
        )
      (2, Fixed64) =>
        value = (r.read_fixed64() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_double()
      (3, Varint) =>
        timestamp_ms = (r.read_varint() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_int64()
      _ => r.skip(wt) catch { e => raise InvalidWire(e.to_string()) }
    }
  }
  { labels_refs, value, timestamp_ms, }
}

///|
fn decode_rw2_pair(data : Bytes) -> (Int32, Int64) raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let mut k = 0
  let mut c = 0L
  while !r.eof() {
    let (f, wt) = r.read_tag() catch { e => raise InvalidWire(e.to_string()) }
    match (f, wt) {
      (1, Varint) =>
        k = @wire.decode_zigzag(
          r.read_varint() catch {
            e => raise InvalidWire(e.to_string())
          },
        ).to_int()
      (2, Varint) =>
        c = @wire.decode_zigzag(
          r.read_varint() catch {
            e => raise InvalidWire(e.to_string())
          },
        )
      _ => r.skip(wt) catch { e => raise InvalidWire(e.to_string()) }
    }
  }
  (k, c)
}

///|
fn decode_rw2_hist(data : Bytes) -> Rw2NativeHist raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let mut count = 0L
  let mut sum = 0.0
  let mut schema = 0
  let mut zero_threshold = 0.0
  let mut zero_count = 0L
  let positive : Array[(Int32, Int64)] = []
  let negative : Array[(Int32, Int64)] = []
  let mut timestamp_ms = 0L
  while !r.eof() {
    let (f, wt) = r.read_tag() catch { e => raise InvalidWire(e.to_string()) }
    match (f, wt) {
      (1, Varint) =>
        count = (r.read_varint() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_int64()
      (2, Fixed64) =>
        sum = (r.read_fixed64() catch { e => raise InvalidWire(e.to_string()) }).reinterpret_as_double()
      (3, Varint) =>
        schema = @wire.decode_zigzag(
          r.read_varint() catch {
            e => raise InvalidWire(e.to_string())
          },
        ).to_int()
      (4, Fixed64) =>
        zero_threshold = (r.read_fixed64() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_double()
      (5, Varint) =>
        zero_count = (r.read_varint() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_int64()
      (6, LengthDelimited) =>
        positive.push(
          decode_rw2_pair(
            r.read_bytes() catch {
              e => raise InvalidWire(e.to_string())
            },
          ),
        )
      (7, LengthDelimited) =>
        negative.push(
          decode_rw2_pair(
            r.read_bytes() catch {
              e => raise InvalidWire(e.to_string())
            },
          ),
        )
      (8, Varint) =>
        timestamp_ms = (r.read_varint() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_int64()
      _ => r.skip(wt) catch { e => raise InvalidWire(e.to_string()) }
    }
  }
  {
    count,
    sum,
    schema,
    zero_threshold,
    zero_count,
    positive,
    negative,
    timestamp_ms,
  }
}

///|
fn decode_rw2_series(
  data : Bytes,
  sym_len : Int32,
) -> Rw2TimeSeries raise RemoteWriteError {
  let r = @wire.Reader::new(data)
  let labels_refs : Array[Int32] = []
  let samples : Array[Rw2Sample] = []
  let exemplars : Array[Rw2Exemplar] = []
  let histograms : Array[Rw2NativeHist] = []
  let mut metadata : Rw2Metadata? = None
  let mut created_timestamp_ms = 0L
  while !r.eof() {
    let (f, wt) = r.read_tag() catch { e => raise InvalidWire(e.to_string()) }
    match (f, wt) {
      (1, Varint) =>
        labels_refs.push(
          check_sym(
            (r.read_varint() catch { e => raise InvalidWire(e.to_string()) }).to_int(),
            sym_len,
          ),
        )
      (2, LengthDelimited) => {
        let s = decode_rw_sample(
          r.read_bytes() catch {
            e => raise InvalidWire(e.to_string())
          },
        )
        samples.push({ value: s.value, timestamp_ms: s.timestamp_ms, })
      }
      (3, LengthDelimited) =>
        exemplars.push(
          decode_rw2_exemplar(
            r.read_bytes() catch {
              e => raise InvalidWire(e.to_string())
            },
            sym_len,
          ),
        )
      (4, LengthDelimited) =>
        histograms.push(
          decode_rw2_hist(
            r.read_bytes() catch {
              e => raise InvalidWire(e.to_string())
            },
          ),
        )
      (5, LengthDelimited) =>
        metadata = Some(
          decode_rw2_metadata(
            r.read_bytes() catch {
              e => raise InvalidWire(e.to_string())
            },
            sym_len,
          ),
        )
      (6, Varint) =>
        created_timestamp_ms = (r.read_varint() catch {
          e => raise InvalidWire(e.to_string())
        }).reinterpret_as_int64()
      _ => r.skip(wt) catch { e => raise InvalidWire(e.to_string()) }
    }
  }
  {
    labels_refs,
    samples,
    exemplars,
    histograms,
    metadata,
    created_timestamp_ms,
  }
}

///|
/// Decode protobuf wire bytes into a PRW 2.0 `WriteRequest2`, validating that
/// every symbol index is in bounds.
pub fn decode_write_request2(
  data : BytesView,
) -> WriteRequest2 raise RemoteWriteError {
  let bytes = data.to_owned()
  let r1 = @wire.Reader::new(bytes)
  let symbols : Array[String] = []
  let raw_series : Array[Bytes] = []
  while !r1.eof() {
    let (f, wt) = r1.read_tag() catch { e => raise InvalidWire(e.to_string()) }
    match (f, wt) {
      (1, LengthDelimited) =>
        symbols.push(
          r1.read_string() catch {
            e => raise InvalidWire(e.to_string())
          },
        )
      (2, LengthDelimited) =>
        raw_series.push(
          r1.read_bytes() catch {
            e => raise InvalidWire(e.to_string())
          },
        )
      _ => r1.skip(wt) catch { e => raise InvalidWire(e.to_string()) }
    }
  }
  let sym_len = symbols.length()
  let timeseries : Array[Rw2TimeSeries] = []
  for raw in raw_series {
    timeseries.push(decode_rw2_series(raw, sym_len))
  }
  { symbols, timeseries, }
}
