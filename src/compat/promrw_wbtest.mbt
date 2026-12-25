// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "remote-write protobuf round-trip preserves labels and samples" {
  let req : WriteRequest = {
    timeseries: [
      {
        labels: [
          { name: "__name__", value: "http_requests_total", },
          { name: "method", value: "GET", },
        ],
        samples: [{ value: 42.5, timestamp_ms: 1700000000123L, }],
      },
    ],
  }
  let encoded = encode_write_request(req)
  let decoded = decode_write_request(encoded[:])
  assert_eq(decoded, req)
}

///|
test "write_request_of_registry exports counters, gauges, and histograms" {
  let reg = @metric.Registry::new()
  let c = reg.counter("jobs", "processed jobs")
  c.inc(by=3.0)
  let h = reg.histogram("latency", "latency seconds", buckets=[0.5, 1.0])
  h.observe(0.25)
  let req = write_request_of_registry(reg, 1700000000000L)
  let decoded = decode_write_request(encode_write_request(req)[:])
  assert_eq(decoded, req)
  let names = decoded.timeseries.map(ts => ts.labels[0].value)
  assert_true(names.contains("jobs_total") || names.contains("jobs"))
  assert_true(names.contains("latency_bucket"))
  assert_true(names.contains("latency_sum"))
  assert_true(names.contains("latency_count"))

  let writer = RemoteWriter::new("http://127.0.0.1:9090/api/v1/write")
  let http_req = writer.protobuf_request(req)
  assert_eq(http_req.http_method, "POST")
  assert_true(http_req.body.length() > 0)
  assert_eq(http_req.headers[1], ("X-Prometheus-Remote-Write-Version", "0.1.0"))
}
