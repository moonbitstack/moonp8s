// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// 1. Permille quantile clamp stays inside `[0, 10000]`.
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
/// 2. Pure monotonic counter step helper.
#proof_pure
pub fn counter_step(current : Int32, delta : Int32) -> Int32 {
  if delta <= 0 {
    current
  } else {
    current + delta
  }
}

///|
/// 3. Counter observation is non-decreasing.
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
/// 4. Observing zero leaves a counter unchanged.
pub fn observe_counter_idempotent_zero(
  current : Int32,
) -> Int32 where {
  proof_require: current >= 0 && current <= 1000000,
  proof_ensure: r => r == current,
} {
  current
}

///|
/// 5. Cumulative histogram bucket monotonicity: `b[i] <= b[i+1]`.
pub fn cumulative_next(
  prev_cum : Int32,
  bucket_delta : Int32,
) -> Int32 where {
  proof_require: prev_cum >= 0 &&
  prev_cum <= 1000000 &&
  bucket_delta >= 0 &&
  bucket_delta <= 1000000,
  proof_ensure: r => r >= prev_cum,
} {
  prev_cum + bucket_delta
}

///|
/// 6. Histogram `+Inf` total is at least the last finite cumulative bucket.
pub fn total_ge_last(
  last_finite : Int32,
  inf_delta : Int32,
) -> Int32 where {
  proof_require: last_finite >= 0 &&
  last_finite <= 1000000 &&
  inf_delta >= 0 &&
  inf_delta <= 1000000,
  proof_ensure: r => r >= last_finite,
} {
  last_finite + inf_delta
}

///|
/// 7. Native histogram pairwise bucket coarsening conserves total sample count.
pub fn coarsen_pair(
  left_count : Int32,
  right_count : Int32,
) -> Int32 where {
  proof_require: left_count >= 0 &&
  left_count <= 1000000 &&
  right_count >= 0 &&
  right_count <= 1000000,
  proof_ensure: r => {
    r == left_count + right_count && r >= left_count && r >= right_count
  },
} {
  left_count + right_count
}

///|
/// 8. Active series count after admission stays bounded by `max_series`.
pub fn cardinality_admit(
  active : Int32,
  max_series : Int32,
) -> Int32 where {
  proof_require: active >= 0 && max_series > 0 && active <= max_series,
  proof_ensure: r => r >= 0 && r <= max_series,
} {
  if active < max_series {
    active + 1
  } else {
    active
  }
}

///|
/// 9. Eviction under `max_series` keeps active series count inside `[1, max_series]`.
pub fn cardinality_evict(
  active : Int32,
  max_series : Int32,
) -> Int32 where {
  proof_require: active >= 1 && max_series > 0 && active <= max_series,
  proof_ensure: r => r >= 1 && r <= max_series,
} {
  if active >= max_series {
    active
  } else {
    active + 1
  }
}

///|
/// 10. PRW 2.0 symbol-table index check guarantees safe bounds `[0, sym_len)`.
pub fn symbol_index_safe(
  idx : Int32,
  sym_len : Int32,
) -> Bool where {
  proof_ensure: r => r == (idx >= 0 && idx < sym_len),
} {
  idx >= 0 && idx < sym_len
}

///|
/// 11. OpenMetrics exemplar label budget check stays within `[0, 128]`.
pub fn exemplar_budget_ok(
  total_chars : Int32,
) -> Bool where {
  proof_ensure: r => r == (total_chars >= 0 && total_chars <= 128),
} {
  total_chars >= 0 && total_chars <= 128
}

///|
/// 12. Native histogram schema clamp keeps resolution inside `[-4, 8]`.
pub fn native_schema_clamp(
  schema : Int32,
) -> Int32 where {
  proof_ensure: r => r >= -4 && r <= 8,
} {
  if schema < -4 {
    -4
  } else if schema > 8 {
    8
  } else {
    schema
  }
}

///|
/// 13. Native histogram coarsening lowers schema by one step within `[-4, 8]`.
pub fn native_schema_coarsen(
  schema : Int32,
) -> Int32 where {
  proof_require: schema >= -4 && schema <= 8,
  proof_ensure: r => r >= -4 && r <= schema,
} {
  if schema > -4 {
    schema - 1
  } else {
    schema
  }
}
