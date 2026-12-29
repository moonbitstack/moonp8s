// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct SymbolInterner {
  symbols : Array[String]
  index : Map[String, Int32]
}

///|
fn SymbolInterner::new() -> SymbolInterner {
  { symbols: [""], index: Map([("", 0)]), }
}

///|
fn SymbolInterner::intern(self : SymbolInterner, s : String) -> Int32 {
  match self.index.get(s) {
    Some(i) => i
    None => {
      let i = self.symbols.length()
      self.symbols.push(s)
      self.index[s] = i
      i
    }
  }
}

///|
/// Convert collected `MetricFamily` snapshots into a deduplicated PRW 2.0 `WriteRequest2`.
pub fn write_request2_of_families(
  families : Array[@metric.MetricFamily],
  timestamp_ms : Int64,
) -> WriteRequest2 {
  let intern = SymbolInterner::new()
  let series : Array[Rw2TimeSeries] = []
  let name_key = intern.intern("__name__")
  for fam in families {
    let meta : Rw2Metadata = {
      metric_type: match fam.kind {
        @metric.Kind::Counter => 1
        @metric.Kind::Gauge => 2
        @metric.Kind::Histogram => 3
        @metric.Kind::GaugeHistogram => 4
        @metric.Kind::Summary => 5
        @metric.Kind::Info => 6
        @metric.Kind::StateSet => 7
        @metric.Kind::Unknown => 0
      },
      help_ref: intern.intern(fam.help),
      unit_ref: intern.intern(fam.unit.unwrap_or("")),
    }
    let name_ref = intern.intern(fam.name)
    for pt in fam.metrics {
      let ts_ms = match pt.timestamp {
        Some(sec) => (sec * 1000.0).to_int64()
        None => timestamp_ms
      }
      let created_ms = match pt.created {
        Some(sec) => (sec * 1000.0).to_int64()
        None => 0L
      }
      let refs : Array[Int32] = [name_key, name_ref]
      for pair in pt.labels {
        refs.push(intern.intern(pair.0))
        refs.push(intern.intern(pair.1))
      }
      let exs = pt.exemplars.map(ex => {
        let er : Array[Int32] = []
        for p in ex.labels {
          er.push(intern.intern(p.0))
          er.push(intern.intern(p.1))
        }
        {
          labels_refs: er,
          value: ex.value,
          timestamp_ms: match ex.timestamp {
            Some(sec) => (sec * 1000.0).to_int64()
            None => ts_ms
          },
        }
      })
      match pt.value {
        Number(v) =>
          series.push({
            labels_refs: refs,
            samples: [{ value: v, timestamp_ms: ts_ms, }],
            exemplars: exs,
            histograms: [],
            metadata: Some(meta),
            created_timestamp_ms: created_ms,
          })
        Native(sparse~, sum~, count~, ..) =>
          series.push({
            labels_refs: refs,
            samples: [],
            exemplars: exs,
            histograms: [
              {
                count,
                sum,
                schema: sparse.schema,
                zero_threshold: sparse.zero_threshold,
                zero_count: sparse.zero_count,
                positive: sparse.positive,
                negative: sparse.negative,
                timestamp_ms: ts_ms,
              },
            ],
            metadata: Some(meta),
            created_timestamp_ms: created_ms,
          })
        Buckets(buckets~, sum~, count~) => {
          for b in buckets {
            let br = refs.copy()
            br.push(intern.intern("le"))
            br.push(intern.intern(@expo.format_float(b.0)))
            series.push({
              labels_refs: br,
              samples: [{ value: b.1.to_double(), timestamp_ms: ts_ms, }],
              exemplars: [],
              histograms: [],
              metadata: Some(meta),
              created_timestamp_ms: created_ms,
            })
          }
          series.push({
            labels_refs: refs,
            samples: [{ value: count.to_double(), timestamp_ms: ts_ms, }],
            exemplars: exs,
            histograms: [],
            metadata: Some(meta),
            created_timestamp_ms: created_ms,
          })
          ignore(sum)
        }
        Quantiles(sum~, count~, ..) =>
          series.push({
            labels_refs: refs,
            samples: [
              { value: sum, timestamp_ms: ts_ms, },
              { value: count.to_double(), timestamp_ms: ts_ms, },
            ],
            exemplars: exs,
            histograms: [],
            metadata: Some(meta),
            created_timestamp_ms: created_ms,
          })
        State(states~) =>
          for st in states {
            let sr = refs.copy()
            sr.push(name_ref)
            sr.push(intern.intern(st.0))
            series.push({
              labels_refs: sr,
              samples: [
                { value: if st.1 { 1.0 } else { 0.0 }, timestamp_ms: ts_ms, },
              ],
              exemplars: [],
              histograms: [],
              metadata: Some(meta),
              created_timestamp_ms: created_ms,
            })
          }
      }
    }
  }
  { symbols: intern.symbols, timeseries: series, }
}

///|
/// Build a Prometheus Remote-Write v2 HTTP POST request with optional Snappy or Zstd compression.
pub fn RemoteWriter::protobuf2_request(
  self : RemoteWriter,
  req : WriteRequest2,
  compression~ : Rw2Compression = Snappy,
) -> RemoteProtoRequest {
  let raw = encode_write_request2(req)
  let headers : Array[(String, String)] = [
    (
      "Content-Type", "application/x-protobuf;proto=io.prometheus.write.v2.Request",
    ),
    ("X-Prometheus-Remote-Write-Version", "2.0.0"),
  ]
  let body = match compression {
    None => raw
    Snappy => {
      headers.push(("Content-Encoding", "snappy"))
      @snappy.snappy(raw[:])
    }
    Zstd => {
      headers.push(("Content-Encoding", "zstd"))
      @zstd.zstd(raw[:])
    }
  }
  { http_method: "POST", url: self.endpoint, headers, body, }
}
