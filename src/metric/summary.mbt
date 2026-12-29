// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Targeted-quantile biased sketch (CKMS / Cormode-Korn-Muthukrishnan-Srivastava).
/// Gives tighter rank error near high-percentile tails (p99 / p999) than a single
/// global `epsilon`.
priv struct Ckms {
  targets : Array[(Double, Double)]
  mut n : Int64
  buf : Array[(Double, Int64, Int64)]
}

///|
fn Ckms::new(targets : Array[(Double, Double)]) -> Ckms {
  { targets, n: 0L, buf: [], }
}

///|
fn Ckms::invariant(self : Ckms, r : Double) -> Double {
  let n = self.n.to_double()
  let mut min_err = n
  for pair in self.targets {
    let q = pair.0
    let eps = pair.1
    let bound = if r <= q * n {
      2.0 * eps * (n - r) / (1.0 - q).max(1.0e-9)
    } else {
      2.0 * eps * r / q.max(1.0e-9)
    }
    if bound < min_err {
      min_err = bound
    }
  }
  min_err
}

///|
fn Ckms::compress(self : Ckms) -> Unit {
  if self.buf.length() < 3 {
    return
  }
  let mut r = self.buf[0].1
  let mut i = 1
  while i < self.buf.length() - 1 {
    let g = self.buf[i].1
    let next = self.buf[i + 1]
    let allowed = self.invariant(r.to_double())
    if (g + next.1 + next.2).to_double() <= allowed {
      self.buf[i + 1] = (next.0, g + next.1, next.2)
      ignore(self.buf.remove(i))
    } else {
      r = r + g
      i = i + 1
    }
  }
}

///|
fn Ckms::insert(self : Ckms, v : Double) -> Unit {
  let mut i = 0
  let mut r = 0L
  while i < self.buf.length() && self.buf[i].0 <= v {
    r = r + self.buf[i].1
    i = i + 1
  }
  let delta = if i == 0 || i == self.buf.length() {
    0L
  } else {
    let d = self.invariant(r.to_double()).floor().to_int64() - 1L
    if d < 0L {
      0L
    } else {
      d
    }
  }
  self.buf.insert(i, (v, 1L, delta))
  self.n = self.n + 1L
  if self.n % 256L == 0L {
    self.compress()
  }
}

///|
fn Ckms::query(self : Ckms, q : Double) -> Double {
  if self.buf.length() == 0 {
    return 0.0
  }
  let rank = q * self.n.to_double()
  let mut r = 0L
  for i = 0; i < self.buf.length(); i = i + 1 {
    r = r + self.buf[i].1
    if r.to_double() + self.buf[i].2.to_double() > rank {
      return self.buf[i].0
    }
  }
  self.buf[self.buf.length() - 1].0
}

///|
/// Mergeable centroid quantile sketch (Dunning T-Digest).
pub struct TDigest {
  compression : Double
  centroids : Array[(Double, Double)]
  mut total : Double
}

///|
pub fn TDigest::new(compression~ : Double = 100.0) -> TDigest {
  let c = if compression < 20.0 { 20.0 } else { compression }
  { compression: c, centroids: [], total: 0.0, }
}

///|
pub fn TDigest::count(self : TDigest) -> Double {
  self.total
}

///|
pub fn TDigest::insert(
  self : TDigest,
  value : Double,
  weight~ : Double = 1.0,
) -> Unit {
  if value != value || weight <= 0.0 {
    return
  }
  self.centroids.push((value, weight))
  self.total = self.total + weight
  let cap = (self.compression * 2.0).to_int()
  if self.centroids.length() >= cap {
    self.compress()
  }
}

///|
/// Merge another `TDigest` into `self` in place.
pub fn TDigest::merge(self : TDigest, other : TDigest) -> Unit {
  for c in other.centroids {
    self.centroids.push(c)
  }
  self.total = self.total + other.total
  self.compress()
}

///|
fn TDigest::compress(self : TDigest) -> Unit {
  if self.centroids.length() <= 1 || self.total <= 0.0 {
    return
  }
  self.centroids.sort_by(fn(a, b) {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      0
    }
  })
  let merged : Array[(Double, Double)] = []
  let mut cur_mean = self.centroids[0].0
  let mut cur_w = self.centroids[0].1
  let mut weight_so_far = 0.0
  for i = 1; i < self.centroids.length(); i = i + 1 {
    let (m, w) = self.centroids[i]
    let q = (weight_so_far + cur_w * 0.5) / self.total
    let limit = (4.0 * self.total * q * (1.0 - q) / self.compression).max(1.0)
    if cur_w + w <= limit {
      let next_w = cur_w + w
      cur_mean = cur_mean + (m - cur_mean) * (w / next_w)
      cur_w = next_w
    } else {
      merged.push((cur_mean, cur_w))
      weight_so_far = weight_so_far + cur_w
      cur_mean = m
      cur_w = w
    }
  }
  merged.push((cur_mean, cur_w))
  self.centroids.clear()
  for c in merged {
    self.centroids.push(c)
  }
}

///|
/// Estimate quantile `q` in `[0, 1]`. Returns `NaN` when empty.
pub fn TDigest::query(self : TDigest, q : Double) -> Double {
  if self.centroids.length() == 0 || self.total <= 0.0 {
    return 0.0 / 0.0
  }
  self.compress()
  let n = self.centroids.length()
  if n == 1 {
    return self.centroids[0].0
  }
  let target = q.max(0.0).min(1.0) * self.total
  let mut cum = 0.0
  for i = 0; i < n; i = i + 1 {
    let (m, w) = self.centroids[i]
    let next_cum = cum + w
    if target <= cum + w * 0.5 {
      if i == 0 {
        return m
      }
      let (pm, pw) = self.centroids[i - 1]
      let pmid = cum - pw * 0.5
      let mid = cum + w * 0.5
      let span = mid - pmid
      if span <= 0.0 {
        return m
      }
      return pm + (m - pm) * ((target - pmid) / span)
    }
    cum = next_cum
  }
  self.centroids[n - 1].0
}

///|
/// A summary: the count and sum of the observations, plus approximate quantiles
/// when the constructor is given target quantiles and their permitted rank
/// error. Supports optional sliding time window (`max_age`, `age_buckets`, `clock`)
/// backed by targeted-error `CKMS` buckets.
struct Summary {
  mut count : Int64
  mut sum : Double
  created : Double?
  targets : Array[(Double, Double)]
  max_age : Double
  age_buckets : Int32
  clock : () -> Double
  streams : Array[Ckms]
  mut head : Int32
  mut last_rotate : Double
}

///|
pub fn Summary::new(
  quantiles? : Array[(Double, Double)],
  created? : Double,
  max_age~ : Double = 0.0,
  age_buckets~ : Int32 = 5,
  clock? : () -> Double,
) -> Summary raise Refused {
  let targets : Array[(Double, Double)] = match quantiles {
    Some(qs) => qs
    None => []
  }
  for pair in targets {
    let q = pair.0
    let err = pair.1
    if q != q || q < 0.0 || q > 1.0 {
      raise Refused("quantile target out of [0, 1]: " + q.to_string())
    }
    if err != err || err <= 0.0 {
      raise Refused("quantile error must be positive, got " + err.to_string())
    }
  }
  let buckets = if max_age > 0.0 {
    if age_buckets < 1 {
      raise Refused("age_buckets must be >= 1, got " + age_buckets.to_string())
    }
    age_buckets
  } else {
    1
  }
  let clk = clock.unwrap_or(wall)
  let streams : Array[Ckms] = []
  if targets.length() > 0 {
    for _ in 0..<buckets {
      streams.push(Ckms::new(targets))
    }
  }
  let now = if max_age > 0.0 { clk() } else { 0.0 }
  {
    count: 0L,
    sum: 0.0,
    created,
    targets,
    max_age,
    age_buckets: buckets,
    clock: clk,
    streams,
    head: 0,
    last_rotate: now,
  }
}

///|
fn Summary::rotate(self : Summary) -> Unit {
  if self.max_age <= 0.0 || self.streams.length() == 0 {
    return
  }
  let now = (self.clock)()
  let width = self.max_age / self.age_buckets.to_double()
  let elapsed = now - self.last_rotate
  if elapsed < width {
    return
  }
  let steps = (elapsed / width).floor().to_int()
  let count = if steps > self.age_buckets { self.age_buckets } else { steps }
  for _ in 0..<count {
    self.head = (self.head + 1) % self.age_buckets
    self.streams[self.head] = Ckms::new(self.targets)
  }
  self.last_rotate = now
}

///|
/// Record one observation.
pub fn Summary::observe(self : Summary, v : Double) -> Unit {
  self.count = self.count + 1L
  self.sum = self.sum + v
  if self.streams.length() > 0 {
    self.rotate()
    for s in self.streams {
      s.insert(v)
    }
  }
}

///|
/// The snapshot of this summary: the configured quantiles (empty when none were
/// configured), the sum, and the count.
pub fn Summary::snapshot(self : Summary) -> Point {
  let quantiles : Array[(Double, Double)] = if self.streams.length() > 0 {
    self.rotate()
    let active = self.streams[self.head]
    if active.n == 0L {
      self.targets.map(fn(pair) { (pair.0, 0.0 / 0.0) })
    } else {
      self.targets.map(fn(pair) { (pair.0, active.query(pair.0)) })
    }
  } else {
    []
  }
  {
    labels: [],
    value: Quantiles(quantiles~, sum=self.sum, count=self.count),
    timestamp: None,
    created: self.created,
    exemplars: [],
  }
}

///|
/// The number of observations.
pub fn Summary::total(self : Summary) -> Int64 {
  self.count
}

///|
pub impl Metric for Summary with fn kind(_self) {
  Kind::Summary
}

///|
pub impl Metric for Summary with fn points(self) {
  [self.snapshot()]
}

///|
pub extend Summary with Metric::{kind, points}
