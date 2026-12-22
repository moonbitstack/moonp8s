///|
pub fn clamp_permille(
  q : Int32,
) -> Int32 where {
  proof_ensure: r => valid_permille(r),
} {
  if q < 0 {
    0
  } else if q > 10000 {
    10000
  } else {
    q
  }
}

///|
#proof_pure
pub fn counter_step(current : Int32, delta : Int32) -> Int32 {
  if delta <= 0 {
    current
  } else {
    current + delta
  }
}

///|
pub fn observe_counter(
  current : Int32,
  delta : Int32,
) -> Int32 where {
  proof_require: current >= 0 && current <= 1000000 && delta <= 1000000,
  proof_ensure: r => r >= current,
} {
  if delta <= 0 {
    current
  } else {
    current + delta
  }
}

///|
pub fn observe_counter_idempotent_zero(
  current : Int32,
) -> Int32 where {
  proof_require: current >= 0 && current <= 1000000,
  proof_ensure: r => r == current,
} {
  current
}
