// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "cardinality overflow sentinel caps active series" {
  let policy = @metric.CardinalityPolicy::new(max_series=5, action=Overflow)
  let fam = @metric.Family::new(
    ["id"],
    fn() { @metric.Counter::new() },
    policy~,
  )
  for i in 0..<200 {
    fam[["req_" + i.to_string()]].inc()
  }
  inspect(fam.size(), content="5")
  let pts = @metric.Metric::points(fam)
  // 5 real + 1 overflow sentinel
  inspect(pts.length(), content="6")
}

///|
test "cardinality refuse classifies as Exceeded" {
  let policy = @metric.CardinalityPolicy::new(max_series=2, action=Refuse)
  let fam = @metric.Family::new(
    ["id"],
    fn() { @metric.Counter::new() },
    policy~,
  )
  fam.labels(["a"]).inc()
  fam.labels(["b"]).inc()
  let mut caught = false
  fam.labels(["c"]).inc() catch {
    e => {
      caught = true
      inspect(e.error_class().to_string(), content="Exceeded")
    }
  }
  inspect(caught, content="true")
}

///|
test "cardinality evict LRU and idle TTL" {
  let now : Ref[Double] = { val: 10.0, }
  let policy = @metric.CardinalityPolicy::new(
    max_series=2,
    action=Evict,
    idle_ttl=50.0,
  )
  let fam = @metric.Family::new(
    ["k"],
    fn() { @metric.Counter::new() },
    policy~,
    clock=fn() { now.val },
  )
  fam.labels(["a"]).inc()
  now.val = 20.0
  fam.labels(["b"]).inc()
  now.val = 30.0
  fam.labels(["a"]).inc() // refresh "a", so "b" is oldest
  now.val = 40.0
  fam.labels(["c"]).inc() // evicts "b"
  inspect(fam.size(), content="2")
  now.val = 100.0
  fam.labels(["d"]).inc() // "a" and "c" both idle >= 50s -> evicted
  inspect(fam.size(), content="1")
}

///|
test "P8sConfig resolve three-layer precedence" {
  let resolved = @metric.P8sConfig::resolve(
    base=@metric.default_config,
    max_expose_bytes=65536,
    summary_max_age=120.0,
  )
  inspect(resolved.max_expose_bytes, content="65536")
  inspect(resolved.summary_max_age, content="120")
  let n = @metric.Native::resolve(base=@metric.native, max_buckets=64)
  inspect(n.max_buckets, content="64")
}

///|
test "TraceHook auto-attaches W3C traceparent exemplar" {
  let tp = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
  let parsed = @metric.parse_traceparent(tp)
  inspect(parsed is Some(_), content="true")
  let hook = @metric.TraceHook::new(fn() { parsed })
  let h = @metric.Histogram::new(buckets=[0.1, 0.5, 1.0], trace_hook=hook)
  h.observe(0.42)
  let snap = h.snapshot()
  inspect(snap.exemplars.length(), content="1")
  inspect(snap.exemplars[0].labels[0].0, content="trace_id")
  inspect(
    snap.exemplars[0].labels[0].1,
    content="4bf92f3577b34da6a3ce929d0e0e4736",
  )
}

///|
test "TDigest merge across two workers preserves median and tail" {
  let a = @metric.TDigest::new(compression=100.0)
  let b = @metric.TDigest::new(compression=100.0)
  for i in 1..<=500 {
    a.insert(i.to_double())
  }
  for i in 501..<=1000 {
    b.insert(i.to_double())
  }
  a.merge(b)
  let p50 = a.query(0.5)
  let p99 = a.query(0.99)
  inspect((p50 - 500.5).abs() < 10.0, content="true")
  inspect((p99 - 990.0).abs() < 10.0, content="true")
}

///|
test "Summary sliding window rotates out stale extremes" {
  let now : Ref[Double] = { val: 0.0, }
  let s = @metric.Summary::new(
    quantiles=[(0.5, 0.01), (0.99, 0.001)],
    max_age=10.0,
    age_buckets=2,
    clock=fn() { now.val },
  )
  s.observe(999.0)
  now.val = 15.0 // past full max_age -> all buckets cleared
  match s.snapshot().value {
    Quantiles(quantiles~, ..) =>
      inspect(quantiles[0].1 != quantiles[0].1, content="true")
    _ => fail("expected quantiles")
  }
}
