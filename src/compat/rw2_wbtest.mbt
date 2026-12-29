// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "remote-write v1 snappy round-trip" {
  let req : WriteRequest = {
    timeseries: [
      {
        labels: [
          { name: "__name__", value: "http_requests_total", },
          { name: "method", value: "GET", },
        ],
        samples: [{ value: 42.0, timestamp_ms: 1700000000000L, }],
      },
    ],
  }
  let w = RemoteWriter::new("https://prom.local/api/v1/write")
  let http_req = w.protobuf_request(req, snappy=true)
  inspect(
    http_req.headers.contains(("Content-Encoding", "snappy")),
    content="true",
  )
  let decoded = decode_write_request_snappy(http_req.body[:])
  inspect(decoded == req, content="true")
}

///|
test "remote-write v2 symbol table shrinks 1000 series by > 50%" {
  let v1_series : Array[RwTimeSeries] = []
  let fams : Array[@metric.MetricFamily] = []
  let pts : Array[@metric.Point] = []
  for i in 0..<1000 {
    let labels = [
      ("environment", "production-eu-west-1"),
      ("service", "checkout-api-gateway"),
      ("cluster", "k8s-primary-cluster-01"),
      ("instance", "worker-" + i.to_string()),
    ]
    pts.push({
      labels,
      value: @metric.Value::Number(i.to_double()),
      timestamp: Some(1700000000.0),
      created: None,
      exemplars: [],
    })
    let rw_labels : Array[RwLabel] = [
      { name: "__name__", value: "http_requests_total", },
    ]
    for p in labels {
      rw_labels.push({ name: p.0, value: p.1, })
    }
    v1_series.push({
      labels: rw_labels,
      samples: [{ value: i.to_double(), timestamp_ms: 1700000000000L, }],
    })
  }
  fams.push({
    name: "http_requests_total",
    kind: @metric.Kind::Counter,
    help: "Total HTTP requests served.",
    unit: None,
    metrics: pts,
  })
  let v1_bytes = encode_write_request({ timeseries: v1_series, })
  let v2 = write_request2_of_families(fams, 1700000000000L)
  let v2_bytes = encode_write_request2(v2)
  // PRW 2.0 deduplicated symbol table shrinks wire size > 50%
  inspect(v2_bytes.length() * 2 < v1_bytes.length(), content="true")
  let decoded = decode_write_request2(v2_bytes[:])
  inspect(decoded == v2, content="true")
}

///|
test "remote-write v2 rejects out-of-bounds symbol index" {
  let bad : WriteRequest2 = {
    symbols: [""],
    timeseries: [
      {
        labels_refs: [0, 99],
        samples: [],
        exemplars: [],
        histograms: [],
        metadata: None,
        created_timestamp_ms: 0L,
      },
    ],
  }
  let raw = encode_write_request2(bad)
  let mut failed = false
  ignore(decode_write_request2(raw[:])) catch {
    InvalidWire(_) => failed = true
  }
  inspect(failed, content="true")
}
