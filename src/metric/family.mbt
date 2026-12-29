// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A record that can name its own label pairs. Implementing this for a struct
/// and using `TypedFamily` gives a family keyed by a typed label set instead of
/// an array of strings.
pub(open) trait LabelSet {
  fn pairs(Self) -> Array[(String, String)]
}

///|
fn key_of(values : Array[String]) -> String {
  let sb = StringBuilder()
  for v in values {
    sb.write_string(v.length().to_string())
    sb.write_char(':')
    sb.write_string(v)
  }
  sb.to_string()
}

///|
priv struct FamilyEntry[M] {
  values : Array[String]
  metric : M
  mut last_used : Double
}

///|
/// A family of metrics sharing one name and one fixed list of label names.
/// Supports optional `CardinalityPolicy` (`Overflow`, `Refuse`, `Evict`) and idle TTL.
struct Family[M] {
  names : Array[String]
  make : () -> M raise Refused
  mut children : Map[String, FamilyEntry[M]]
  cached_kind : Kind?
  policy : CardinalityPolicy
  clock : () -> Double
  mut overflow_entry : FamilyEntry[M]?
}

///|
/// A family over `names`, creating a child with `make` on first sight.
pub fn[M : Metric] Family::new(
  names : Array[String],
  make : () -> M raise Refused,
  policy~ : CardinalityPolicy = default_cardinality,
  clock? : () -> Double,
) -> Family[M] raise Refused {
  let probe = make()
  let kind = Metric::kind(probe)
  for i = 0; i < names.length(); i = i + 1 {
    check_label_name(names[i])
    for j = i + 1; j < names.length(); j = j + 1 {
      if names[i] == names[j] {
        raise Refused("a label name appears twice: " + names[i])
      }
    }
    match kind {
      Kind::Histogram | Kind::GaugeHistogram =>
        if names[i] == "le" {
          raise Refused("a histogram cannot have a label named le")
        }
      Kind::Summary =>
        if names[i] == "quantile" {
          raise Refused("a summary cannot have a label named quantile")
        }
      _ => ()
    }
  }
  {
    names,
    make,
    children: Map([]),
    cached_kind: Some(kind),
    policy,
    clock: clock.unwrap_or(wall),
    overflow_entry: None,
  }
}

///|
fn[M] Family::evict_idle(self : Family[M], now : Double) -> Unit {
  if self.policy.idle_ttl <= 0.0 {
    return
  }
  let expired : Array[String] = []
  for key, entry in self.children {
    if now - entry.last_used >= self.policy.idle_ttl {
      expired.push(key)
    }
  }
  for key in expired {
    self.children.remove(key)
  }
}

///|
fn[M] Family::evict_lru(self : Family[M]) -> Unit {
  let mut oldest_key : String? = None
  let mut oldest_at = 0.0
  for key, entry in self.children {
    if oldest_key is None || entry.last_used < oldest_at {
      oldest_key = Some(key)
      oldest_at = entry.last_used
    }
  }
  if oldest_key is Some(k) {
    self.children.remove(k)
  }
}

///|
/// The child for `values`, created if this is the first time it is seen.
#alias("_[_]")
pub fn[M] Family::labels(
  self : Family[M],
  values : Array[String],
) -> M raise Refused {
  if values.length() != self.names.length() {
    raise Refused(
      "expected " +
      self.names.length().to_string() +
      " label values, got " +
      values.length().to_string(),
    )
  }
  let tracked = self.policy.max_series > 0 || self.policy.idle_ttl > 0.0
  let now = if tracked { (self.clock)() } else { 0.0 }
  let key = key_of(values)
  match self.children.get(key) {
    Some(entry) => {
      if tracked {
        entry.last_used = now
      }
      entry.metric
    }
    None => {
      if tracked {
        self.evict_idle(now)
      }
      if self.policy.max_series > 0 &&
        self.children.length() >= self.policy.max_series {
        match self.policy.action {
          Overflow =>
            match self.overflow_entry {
              Some(ov) => {
                ov.last_used = now
                return ov.metric
              }
              None => {
                let ov_values = Array::make(
                  self.names.length(),
                  self.policy.overflow_label,
                )
                let metric = (self.make)()
                self.overflow_entry = Some({
                  values: ov_values,
                  metric,
                  last_used: now,
                })
                return metric
              }
            }
          Refuse =>
            raise Refused(
              "cardinality limit exceeded: max_series=" +
              self.policy.max_series.to_string(),
            )
          Evict => self.evict_lru()
        }
      }
      let metric = (self.make)()
      self.children[key] = { values, metric, last_used: now, }
      metric
    }
  }
}

///|
pub fn[M] Family::remove(self : Family[M], values : Array[String]) -> Unit {
  self.children.remove(key_of(values))
}

///|
pub fn[M] Family::clear(self : Family[M]) -> Unit {
  self.children = Map([])
  self.overflow_entry = None
}

///|
pub fn[M] Family::size(self : Family[M]) -> Int32 {
  self.children.length()
}

///|
pub impl[M : Metric] Metric for Family[M] with fn kind(self) {
  self.cached_kind.unwrap_or(Kind::Unknown)
}

///|
pub impl[M : Metric] Metric for Family[M] with fn points(self) {
  let out : Array[Point] = []
  for _, entry in self.children {
    let pairs : Array[(String, String)] = []
    for i = 0; i < self.names.length(); i = i + 1 {
      pairs.push((self.names[i], entry.values[i]))
    }
    for p in Metric::points(entry.metric) {
      out.push({ ..p, labels: pairs + p.labels, })
    }
  }
  if self.overflow_entry is Some(entry) {
    let pairs : Array[(String, String)] = []
    for i = 0; i < self.names.length(); i = i + 1 {
      pairs.push((self.names[i], entry.values[i]))
    }
    for p in Metric::points(entry.metric) {
      out.push({ ..p, labels: pairs + p.labels, })
    }
  }
  out
}

///|
pub extend Family with Metric::{kind, points}
