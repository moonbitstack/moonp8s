// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single `promtool`-style compliance finding for a `MetricFamily`.
#derive(Eq, Debug)
pub(all) struct LintProblem {
  /// Stable rule identifier (e.g. `counter_missing_total`, `non_base_unit`).
  rule : String
  /// Offending metric family name.
  metric : String
  /// Actionable diagnostic message.
  message : String
}

///|
fn has_suffix(s : String, suffix : String) -> Bool {
  s.length() >= suffix.length() &&
  s[s.length() - suffix.length():].to_owned() == suffix
}

///|
fn label_names_key(labels : Array[(String, String)]) -> String {
  let names = labels.map(p => p.0)
  names.sort_by(String::lexical_compare)
  names.join(",")
}

///|
/// Run `promtool check metrics`-equivalent static and structural checks on
/// a batch of `MetricFamily` snapshots.
pub fn lint(families : ArrayView[@metric.MetricFamily]) -> Array[LintProblem] {
  let problems : Array[LintProblem] = []
  for family in families {
    let name = family.name
    if !@metric.is_valid_metric_name(name) {
      problems.push({
        rule: "invalid_metric_name",
        metric: name,
        message: "metric name is not valid OpenMetrics syntax",
      })
    }
    if family.help.trim() == "" {
      problems.push({
        rule: "missing_help",
        metric: name,
        message: "metric family should include a non-empty HELP string",
      })
    }
    // Counter naming conventions.
    if family.kind is @metric.Kind::Counter && !has_suffix(name, "_total") {
      problems.push({
        rule: "counter_missing_total",
        metric: name,
        message: "counter metric name should end with _total",
      })
    }
    // Non-base unit checks.
    if has_suffix(name, "_ms") || has_suffix(name, "_milliseconds") {
      problems.push({
        rule: "non_base_unit",
        metric: name,
        message: "use base SI unit _seconds instead of milliseconds",
      })
    } else if has_suffix(name, "_kb") ||
      has_suffix(name, "_mb") ||
      has_suffix(name, "_gb") ||
      has_suffix(name, "_kilobytes") ||
      has_suffix(name, "_megabytes") ||
      has_suffix(name, "_gigabytes") {
      problems.push({
        rule: "non_base_unit",
        metric: name,
        message: "use base SI unit _bytes instead of prefixed byte units",
      })
    }
    // Declared unit vs suffix consistency.
    if family.unit is Some(u) {
      if !@metric.is_valid_unit(u) {
        problems.push({
          rule: "invalid_unit",
          metric: name,
          message: "unit '" + u + "' is not a valid OpenMetrics unit",
        })
      } else if !has_suffix(name, "_" + u) {
        problems.push({
          rule: "unit_suffix_mismatch",
          metric: name,
          message: "metric name should end with unit suffix '_" + u + "'",
        })
      }
    }
    // Check label consistency, monotonicity, and quantile bounds.
    let mut expected_labels : String? = None
    for point in family.metrics {
      for pair in point.labels {
        if !@metric.is_valid_label_name(pair.0) {
          problems.push({
            rule: "invalid_label_name",
            metric: name,
            message: "label name '" + pair.0 + "' is invalid",
          })
        }
      }
      let sig = label_names_key(point.labels)
      match expected_labels {
        None => expected_labels = Some(sig)
        Some(prev) =>
          if prev != sig {
            problems.push({
              rule: "inconsistent_labels",
              metric: name,
              message: "series within a family have mismatched label sets",
            })
          }
      }
      match point.value {
        @metric.Value::Buckets(buckets~, count~, ..)
        | @metric.Value::Native(buckets~, count~, ..) => {
          let mut prev_le = 0.0 - 1.0 / 0.0
          let mut prev_c = 0L
          for i = 0; i < buckets.length(); i = i + 1 {
            let (le, c) = buckets[i]
            if i > 0 && le <= prev_le {
              problems.push({
                rule: "bucket_order",
                metric: name,
                message: "histogram bucket bounds must be strictly increasing",
              })
            }
            if c < prev_c {
              problems.push({
                rule: "bucket_monotonic",
                metric: name,
                message: "cumulative histogram bucket counts must be non-decreasing",
              })
            }
            prev_le = le
            prev_c = c
          }
          if count < prev_c {
            problems.push({
              rule: "bucket_count_overflow",
              metric: name,
              message: "histogram total count is less than last finite bucket",
            })
          }
        }
        @metric.Value::Quantiles(quantiles~, ..) => {
          let mut prev_q = -1.0
          for pair in quantiles {
            if pair.0 < 0.0 || pair.0 > 1.0 || pair.0 != pair.0 {
              problems.push({
                rule: "invalid_quantile",
                metric: name,
                message: "summary quantile must be in [0, 1]",
              })
            }
            if pair.0 <= prev_q {
              problems.push({
                rule: "quantile_order",
                metric: name,
                message: "summary quantiles must be strictly increasing",
              })
            }
            prev_q = pair.0
          }
        }
        _ => ()
      }
    }
  }
  problems
}
