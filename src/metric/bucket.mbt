// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The default bucket bounds the official Prometheus clients share: 0.005
/// through 10, fourteen finite bounds plus the implicit `+Inf` bucket every
/// histogram has.
pub let buckets : Array[Double] = [
  0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1.0, 2.5, 5.0, 7.5, 10.0,
]

///|
fn default_buckets() -> Array[Double] {
  [
    0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1.0, 2.5, 5.0, 7.5, 10.0,
  ]
}

///|
/// Bounds must be finite and strictly increasing; the implicit `+Inf` bucket is
/// added at encoding time, so passing infinity here is refused.
fn copy_bounds(bounds : Array[Double]) -> Array[Double] {
  let out : Array[Double] = []
  for b in bounds {
    out.push(b)
  }
  out
}

///|
fn check_buckets(bounds : Array[Double]) -> Unit raise Refused {
  if bounds.length() == 0 {
    raise Refused("a histogram needs at least one bucket")
  }
  let inf = 1.0 / 0.0
  let mut prev = 0.0 - inf
  let mut first = true
  for b in bounds {
    if b != b {
      raise Refused("bucket bound is NaN")
    }
    if b == inf || b == 0.0 - inf {
      raise Refused("bucket bounds must be finite")
    }
    if b < 0.0 {
      raise Refused("bucket bounds must not be negative, got " + b.to_string())
    }
    if !first && b <= prev {
      raise Refused("bucket bounds must be strictly increasing")
    }
    prev = b
    first = false
  }
}

///|
/// `count` bounds starting at `start` and growing by `width`.
pub fn linear(
  start : Double,
  width : Double,
  count : Int32,
) -> Array[Double] raise Refused {
  if count <= 0 {
    raise Refused("linear needs a positive count, got " + count.to_string())
  }
  if width <= 0.0 {
    raise Refused("linear needs a positive width, got " + width.to_string())
  }
  let out : Array[Double] = []
  for i = 0; i < count; i = i + 1 {
    out.push(start + width * i.to_double())
  }
  out
}

///|
/// `count` bounds starting at `start` and multiplying by `factor`.
pub fn exponential(
  start : Double,
  factor : Double,
  count : Int32,
) -> Array[Double] raise Refused {
  if count <= 0 {
    raise Refused(
      "exponential needs a positive count, got " + count.to_string(),
    )
  }
  if start <= 0.0 {
    raise Refused(
      "exponential needs a positive start, got " + start.to_string(),
    )
  }
  if factor <= 0.0 {
    raise Refused(
      "exponential needs a positive factor, got " + factor.to_string(),
    )
  }
  let out : Array[Double] = []
  let mut v = start
  for i = 0; i < count; i = i + 1 {
    out.push(v)
    v = v * factor
  }
  out
}

///|
/// `count` bounds from `low` to `high`, each a fixed multiple of the one before.
pub fn exponential_range(
  low : Double,
  high : Double,
  count : Int32,
) -> Array[Double] raise Refused {
  if count < 2 {
    raise Refused(
      "exponential_range needs at least two bounds, got " + count.to_string(),
    )
  }
  if low <= 0.0 {
    raise Refused(
      "exponential_range needs a positive low bound, got " + low.to_string(),
    )
  }
  if high <= low {
    raise Refused(
      "exponential_range needs a high bound above the low one, got " +
      high.to_string(),
    )
  }
  let factor = @math.pow(high / low, 1.0 / (count - 1).to_double())
  let out : Array[Double] = []
  for i = 0; i < count; i = i + 1 {
    out.push(low * @math.pow(factor, i.to_double()))
  }
  out
}
