// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A histogram with cumulative buckets. Counts are kept per bucket and made
/// cumulative on snapshot, which is what the wire format carries. With `native`
/// it also keeps native buckets, or only those when no classic buckets were asked
/// for.
struct Histogram {
  bounds : Array[Double]
  counts : Array[Int64]
  mut sum : Double
  mut count : Int64
  exemplars : Array[Exemplar?]
  mut created : Double?
  sparse : SparseState?
  clock : () -> Double
  trace_hook : TraceHook?
}

///|
/// The time in Unix seconds, which is what a native histogram's resets are measured in.
fn wall() -> Double {
  @env.now().to_double() / 1000.0
}

///|
/// A histogram over `buckets`. Without `buckets` it uses the shared defaults, or none at
/// all when `native` is given, which is what client_golang does with a bucket factor and no
/// bucket list. `native` adds native buckets with those settings; `clock` is the time in Unix
/// seconds the native buckets' resets are measured by, the system clock unless given;
/// `trace_hook` automatically attaches an exemplar from active trace context when no
/// explicit exemplar is supplied.
pub fn Histogram::new(
  buckets? : Array[Double],
  created? : Double,
  native? : Native,
  clock? : () -> Double,
  trace_hook? : TraceHook,
) -> Histogram raise Refused {
  let bounds = match (buckets, native) {
    (Some(given), Some(_)) if given.length() == 0 => []
    (Some(given), _) => {
      check_buckets(given)
      copy_bounds(given)
    }
    (None, Some(_)) => []
    (None, None) => default_buckets()
  }
  let clock = clock.unwrap_or(wall)
  let sparse = match native {
    Some(config) => {
      if !(config.factor > 1.0) {
        raise Refused(
          "a native histogram's factor must be above 1, got " +
          config.factor.to_string(),
        )
      }
      Some(SparseState::new(config, clock()))
    }
    None => None
  }
  let n = bounds.length() + 1
  {
    bounds,
    counts: Array::make(n, 0L),
    sum: 0.0,
    count: 0L,
    exemplars: Array::make(n, None),
    created,
    sparse,
    clock,
    trace_hook,
  }
}

///|
fn Histogram::bucket_of(self : Histogram, v : Double) -> Int32 {
  let mut index = self.bounds.length()
  for i = 0; i < self.bounds.length(); i = i + 1 {
    if v <= self.bounds[i] {
      index = i
      break
    }
  }
  index
}

///|
fn Histogram::count_in(self : Histogram, v : Double) -> Unit {
  let index = self.bucket_of(v)
  self.counts[index] = self.counts[index] + 1L
  self.sum = self.sum + v
  self.count = self.count + 1L
  match self.sparse {
    Some(sparse) if v == v => sparse.observe(v)
    _ => ()
  }
}

///|
fn Histogram::clear(self : Histogram, at : Double) -> Unit {
  for i = 0; i < self.counts.length(); i = i + 1 {
    self.counts[i] = 0L
  }
  self.sum = 0.0
  self.count = 0L
  if self.sparse is Some(sparse) {
    sparse.clear()
    sparse.last_reset = at
  }
  if self.created is Some(_) {
    self.created = Some(at)
  }
}

///|
fn Histogram::settle(self : Histogram, now : Double) -> Unit {
  guard self.sparse is Some(sparse) else { return }
  guard sparse.reset_at is Some(at) && now >= at else { return }
  self.clear(at)
  sparse.reset_at = None
}

///|
fn Histogram::limit(self : Histogram, v : Double, now : Double) -> Unit {
  guard self.sparse is Some(sparse) else { return }
  let max = sparse.config.max_buckets
  if max == 0 || sparse.buckets() <= max {
    return
  }
  let wait = sparse.config.min_reset
  if wait > 0.0 && sparse.reset_at is None && now - sparse.last_reset >= wait {
    self.clear(now)
    self.count_in(v)
    return
  }
  if wait > 0.0 && sparse.reset_at is None {
    sparse.reset_at = Some(sparse.last_reset + wait)
  }
  if sparse.widen_zero() {
    return
  }
  sparse.coarsen()
}

///|
/// Record one observation in the first bucket whose bound it does not exceed,
/// or in the `+Inf` bucket when it exceeds every bound, and in its native bucket.
/// NaN counts in the sum and the count but in no native bucket.
pub fn Histogram::observe(
  self : Histogram,
  v : Double,
  exemplar? : Exemplar,
) -> Unit {
  let has_clock = self.sparse is Some(_) || self.trace_hook is Some(_)
  let now = if has_clock { (self.clock)() } else { 0.0 }
  self.settle(now)
  self.count_in(v)
  if v == v {
    self.limit(v, now)
  }
  let ex = match exemplar {
    Some(e) => Some(e)
    None =>
      match self.trace_hook {
        Some(hook) => hook.sample(v, timestamp=now)
        None => None
      }
  }
  match ex {
    Some(e) => {
      let idx = self.bucket_of(v)
      let ttl = match self.sparse {
        Some(sparse) => sparse.config.exemplar_ttl
        None => 300.0
      }
      self.exemplars[idx] = Some(
        replace_exemplar(self.exemplars[idx], e, now, ttl~),
      )
      match self.sparse {
        Some(sparse) if v == v =>
          sparse.keep_exemplar(e, e.timestamp.unwrap_or(now))
        _ => ()
      }
    }
    None => ()
  }
}

///|
/// The snapshot of this histogram: cumulative bucket counts, the sum, and the
/// total count, with the retained exemplars, and the native buckets when it keeps them.
pub fn Histogram::snapshot(self : Histogram) -> Point {
  if self.sparse is Some(_) {
    self.settle((self.clock)())
  }
  let cumulative : Array[(Double, Int64)] = []
  let mut acc = 0L
  for i = 0; i < self.bounds.length(); i = i + 1 {
    acc = acc + self.counts[i]
    cumulative.push((self.bounds[i], acc))
  }
  let exemplars : Array[Exemplar] = []
  for e in self.exemplars {
    match e {
      Some(x) => exemplars.push(x)
      None => ()
    }
  }
  let value = match self.sparse {
    Some(sparse) =>
      Native(
        buckets=cumulative,
        sparse=sparse.value(),
        sum=self.sum,
        count=self.count,
      )
    None => Buckets(buckets=cumulative, sum=self.sum, count=self.count)
  }
  { labels: [], value, timestamp: None, created: self.created, exemplars, }
}

///|
/// The number of observations.
pub fn Histogram::total(self : Histogram) -> Int64 {
  self.count
}

///|
/// The sum of the observations.
pub fn Histogram::sum_value(self : Histogram) -> Double {
  self.sum
}

///|
pub impl Metric for Histogram with fn kind(_self) {
  Kind::Histogram
}

///|
pub impl Metric for Histogram with fn points(self) {
  [self.snapshot()]
}

///|
pub extend Histogram with Metric::{kind, points}

///|
/// A gauge histogram: the same buckets as a histogram, but the sum and count are
/// a gauge's, and the wire format spells them `_gsum` and `_gcount`.
struct GaugeHistogram {
  inner : Histogram
}

///|
/// A gauge histogram over `buckets` (the shared defaults unless given).
pub fn GaugeHistogram::new(
  buckets~ : Array[Double] = default_buckets(),
  created? : Double,
) -> GaugeHistogram raise Refused {
  { inner: Histogram::new(buckets~, created?), }
}

///|
/// Record one observation.
pub fn GaugeHistogram::observe(
  self : GaugeHistogram,
  v : Double,
  exemplar? : Exemplar,
) -> Unit {
  self.inner.observe(v, exemplar?)
}

///|
/// The snapshot of this gauge histogram.
pub fn GaugeHistogram::snapshot(self : GaugeHistogram) -> Point {
  self.inner.snapshot()
}

///|
pub impl Metric for GaugeHistogram with fn kind(_self) {
  Kind::GaugeHistogram
}

///|
pub impl Metric for GaugeHistogram with fn points(self) {
  [self.snapshot()]
}

///|
pub extend GaugeHistogram with Metric::{kind, points}
