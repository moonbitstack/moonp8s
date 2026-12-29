// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The finest and the coarsest schema a native histogram can have.
let schema_max : Int32 = 8

///|
let schema_min : Int32 = -4

///|
let max_double : Double = 1.7976931348623157e308

///|
/// The schema for a growth factor: the coarsest whose buckets grow by at most `factor`.
fn schema_of(factor : Double) -> Int32 {
  let floor = log2(log2(factor)).floor()
  if floor <= -8.0 {
    schema_max
  } else if floor >= 4.0 {
    schema_min
  } else {
    -floor.to_int()
  }
}

///|
/// `x` as a fraction in [0.5, 1) and a power of two. Zero, infinities and NaN come back as
/// themselves with exponent 0.
fn frexp(x : Double) -> (Double, Int32) {
  if x == 0.0 || x != x || x.is_inf() {
    return (x, 0)
  }
  let mut bits = x.reinterpret_as_uint64()
  let mut shift = 0
  if ((bits >> 52) & 0x7ffUL) == 0UL {
    // A subnormal number: make it normal first.
    bits = (x * 18446744073709551616.0).reinterpret_as_uint64()
    shift = -64
  }
  let exp = ((bits >> 52) & 0x7ffUL).to_int() - 1022 + shift
  let frac = (bits & 0x800fffffffffffffUL) | (1022UL << 52)
  (frac.reinterpret_as_double(), exp)
}

///|
/// 2^e for an exponent a double can hold as a normal number.
fn pow2(e : Int32) -> Double {
  ((e + 1023).to_uint64() << 52).reinterpret_as_double()
}

///|
/// `frac × 2^exp`, without overflowing on the way when `exp` is beyond a normal exponent.
fn ldexp(frac : Double, exp : Int32) -> Double {
  let mut x = frac
  let mut e = exp
  while e > 1000 {
    x = x * pow2(1000)
    e = e - 1000
  }
  while e < -1000 {
    x = x * pow2(-1000)
    e = e + 1000
  }
  x * pow2(e)
}

///|
/// log2 that is exact at powers of two, which `schema_of` relies on at the edges of a schema.
fn log2(x : Double) -> Double {
  let (frac, exp) = frexp(x)
  if frac == 0.5 {
    return (exp - 1).to_double()
  }
  @math.ln(frac) * (1.0 / 0.6931471805599453) + exp.to_double()
}

///|
/// The first index whose bound is at least `frac`.
fn search(bounds : FixedArray[Double], frac : Double) -> Int32 {
  let mut low = 0
  let mut high = bounds.length()
  while low < high {
    let mid = (low + high) / 2
    if bounds[mid] < frac {
      low = mid + 1
    } else {
      high = mid
    }
  }
  low
}

///|
/// The bucket a value falls in at `schema`. Bucket `k` covers (2^((k-1)/2^schema),
/// 2^(k/2^schema)], so bucket 0 ends at 1. An infinity goes to the bucket after the one that
/// holds the largest double.
fn bucket_key(value : Double, schema : Int32) -> Int32 {
  let inf = value.is_inf()
  let (frac, exp) = frexp(if inf { max_double } else { value.abs() })
  let key = if schema > 0 {
    let bounds = native_bounds[schema]
    search(bounds, frac) + (exp - 1) * bounds.length()
  } else {
    let k = if frac == 0.5 { exp - 1 } else { exp }
    let offset = (1 << -schema) - 1
    (k + offset) >> -schema
  }
  if inf {
    key + 1
  } else {
    key
  }
}

///|
/// The upper bound of bucket `key` at `schema`. The bucket before the one for infinities ends
/// at the largest double rather than at an infinite bound.
fn upper_of(key : Int32, schema : Int32) -> Double {
  if schema < 0 {
    let exp = key << -schema
    if exp == 1024 {
      return max_double
    }
    return ldexp(1.0, exp)
  }
  let frac = native_bounds[schema][key & ((1 << schema) - 1)]
  let exp = (key >> schema) + 1
  if frac == 0.5 && exp == 1025 {
    return max_double
  }
  ldexp(frac, exp)
}
