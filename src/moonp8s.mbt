// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The metric model re-exported for callers that want one import.
pub using @metric {
  type Kind,
  type Value,
  type Point,
  type MetricFamily,
  type Exemplar,
  type Counter,
  type LocalCounter,
  type Gauge,
  type Histogram,
  type Native,
  type Sparse,
  type GaugeHistogram,
  type Summary,
  type TDigest,
  type Info,
  type StateSet,
  type Family,
  trait LabelSet,
  type TypedFamily,
  type Registry,
  type ProcessCollector,
  type ProcessStats,
  type CardinalityAction,
  type CardinalityPolicy,
  type P8sConfig,
  type TraceHook,
  buckets,
  default_cardinality,
  default_config,
  exemplar_label_limit,
  exponential,
  exponential_range,
  is_valid_label_name,
  is_valid_metric_name,
  is_valid_unit,
  linear,
  native,
  parse_traceparent,
  replace_exemplar,
}

///|
/// The exposition formats and their encoders and parser, and the protobuf
/// format a scraper reads.
pub using @expo {
  type Format,
  type LintProblem,
  trait ByteSink,
  format_float,
  lint,
  negotiate,
  openmetrics,
  openmetrics_into,
  protobuf,
  protobuf_content_type,
  text,
  text_into,
  wants_protobuf,
}

///|
/// How several processes' values become one series, and the model of the files
/// they leave behind. The directory these files live in is a native package of
/// its own: `moonbitstack/moonp8s/multiproc/directory`.
pub using @multiproc {type Mode, type Entry, type Part, merge}

///|
/// Push gateway request construction.
pub using @push {type PushRequest, delete, push, push_add}

///|
/// The `/metrics` handler and the request-counting middleware for an ASGI app.
pub using @asgi {app, middleware}
