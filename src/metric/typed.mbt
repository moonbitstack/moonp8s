// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct TypedChild[M] {
  pairs : Array[(String, String)]
  metric : M
  mut last_used : Double
}

///|
/// A family keyed by a typed label set implementing `LabelSet + Hash + Eq`.
struct TypedFamily[L, M] {
  make : () -> M raise Refused
  mut children : Array[TypedChild[M]]
  mut index : Map[L, Int32]
  cached_kind : Kind?
  policy : CardinalityPolicy
  clock : () -> Double
  mut overflow_metric : M?
}

///|
/// A typed family, creating a child with `make` on first sight.
pub fn[L : Hash + Eq, M : Metric] TypedFamily::new(
  make : () -> M raise Refused,
  policy~ : CardinalityPolicy = default_cardinality,
  clock? : () -> Double,
) -> TypedFamily[L, M] raise Refused {
  let probe = make()
  {
    make,
    children: [],
    index: Map([]),
    cached_kind: Some(Metric::kind(probe)),
    policy,
    clock: clock.unwrap_or(wall),
    overflow_metric: None,
  }
}

///|
/// The child for `labels`, created if this is the first time it is seen.
#alias("_[_]")
pub fn[L : Hash + Eq + LabelSet, M] TypedFamily::get(
  self : TypedFamily[L, M],
  labels : L,
) -> M raise Refused {
  let tracked = self.policy.max_series > 0 || self.policy.idle_ttl > 0.0
  let now = if tracked { (self.clock)() } else { 0.0 }
  match self.index.get(labels) {
    Some(i) => {
      if tracked {
        self.children[i].last_used = now
      }
      self.children[i].metric
    }
    None => {
      if self.policy.max_series > 0 &&
        self.children.length() >= self.policy.max_series {
        match self.policy.action {
          Overflow =>
            match self.overflow_metric {
              Some(m) => return m
              None => {
                let m = (self.make)()
                self.overflow_metric = Some(m)
                return m
              }
            }
          Refuse =>
            raise Refused(
              "cardinality limit exceeded: max_series=" +
              self.policy.max_series.to_string(),
            )
          Evict => {
            let mut oldest_idx = 0
            let mut oldest_at = self.children[0].last_used
            for idx = 1; idx < self.children.length(); idx = idx + 1 {
              if self.children[idx].last_used < oldest_at {
                oldest_idx = idx
                oldest_at = self.children[idx].last_used
              }
            }
            let pairs = LabelSet::pairs(labels)
            let metric = (self.make)()
            self.children[oldest_idx] = { pairs, metric, last_used: now, }
            let rebuilt : Map[L, Int32] = Map([])
            for k, old in self.index {
              if old != oldest_idx {
                rebuilt[k] = old
              }
            }
            rebuilt[labels] = oldest_idx
            self.index = rebuilt
            return metric
          }
        }
      }
      let pairs = LabelSet::pairs(labels)
      let metric = (self.make)()
      let i = self.children.length()
      self.children.push({ pairs, metric, last_used: now, })
      self.index[labels] = i
      metric
    }
  }
}

///|
pub fn[L : Hash + Eq, M] TypedFamily::remove(
  self : TypedFamily[L, M],
  labels : L,
) -> Unit {
  if self.index.get(labels) is Some(i) {
    ignore(self.children.remove(i))
    ignore(self.index.remove(labels))
    let rebuilt : Map[L, Int32] = Map([])
    for key, old in self.index {
      rebuilt[key] = if old > i { old - 1 } else { old }
    }
    self.index = rebuilt
  }
}

///|
pub fn[L : Hash + Eq, M] TypedFamily::clear(self : TypedFamily[L, M]) -> Unit {
  self.children = []
  self.index = Map([])
  self.overflow_metric = None
}

///|
pub fn[L, M] TypedFamily::size(self : TypedFamily[L, M]) -> Int32 {
  self.children.length()
}

///|
pub impl[L, M : Metric] Metric for TypedFamily[L, M] with fn kind(self) {
  self.cached_kind.unwrap_or(Kind::Unknown)
}

///|
pub impl[L, M : Metric] Metric for TypedFamily[L, M] with fn points(self) {
  let out : Array[Point] = []
  for child in self.children {
    for p in Metric::points(child.metric) {
      out.push({ ..p, labels: child.pairs + p.labels, })
    }
  }
  if self.overflow_metric is Some(m) {
    for p in Metric::points(m) {
      out.push({
        ..p,
        labels: [("__overflow__", self.policy.overflow_label)] + p.labels,
      })
    }
  }
  out
}

///|
pub extend TypedFamily with Metric::{kind, points}
