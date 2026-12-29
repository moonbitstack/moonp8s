// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn encode_om_family(sb : StringBuilder, family : @metric.MetricFamily) -> Unit {
  let base = family.name
  sb.write_string("# HELP ")
  sb.write_string(base)
  sb.write_char(' ')
  sb.write_string(escape_help(family.help, true))
  sb.write_char('\n')
  sb.write_string("# TYPE ")
  sb.write_string(base)
  sb.write_char(' ')
  sb.write_string(family.kind.code())
  sb.write_char('\n')
  if family.unit is Some(u) {
    sb.write_string("# UNIT ")
    sb.write_string(base)
    sb.write_char(' ')
    sb.write_string(u)
    sb.write_char('\n')
  }
  let neg_inf = 0.0 - 1.0 / 0.0
  for point in family.metrics {
    match point.value {
      @metric.Value::Number(v) => {
        let ex = if point.exemplars.length() > 0 && is_counter(family.kind) {
          exemplar_text(point.exemplars[0])
        } else {
          ""
        }
        write_line(
          sb,
          number_name(family.kind, base),
          point.labels,
          format_float(v),
          point.timestamp,
          false,
          ex,
        )
        if is_counter(family.kind) {
          if point.created is Some(c) {
            write_line(
              sb,
              base + "_created",
              point.labels,
              format_float(c),
              point.timestamp,
              false,
              "",
            )
          }
        }
      }
      @metric.Value::Buckets(buckets~, sum~, count~)
      | @metric.Value::Native(buckets~, sum~, count~, ..) => {
        let mut low = neg_inf
        for entry in buckets {
          write_line(
            sb,
            base + "_bucket",
            with_pair(point.labels, "le", format_float(entry.0)),
            format_float(entry.1.to_double()),
            point.timestamp,
            false,
            find_exemplar(point.exemplars, low, entry.0, false),
          )
          low = entry.0
        }
        let last = if buckets.length() == 0 {
          0.0
        } else {
          buckets[buckets.length() - 1].0
        }
        write_line(
          sb,
          base + "_bucket",
          with_pair(point.labels, "le", "+Inf"),
          format_float(count.to_double()),
          point.timestamp,
          false,
          find_exemplar(point.exemplars, last, 0.0, true),
        )
        if is_gauge_histogram(family.kind) {
          write_line(
            sb,
            base + "_gcount",
            point.labels,
            format_float(count.to_double()),
            point.timestamp,
            false,
            "",
          )
          write_line(
            sb,
            base + "_gsum",
            point.labels,
            format_float(sum),
            point.timestamp,
            false,
            "",
          )
        } else {
          write_line(
            sb,
            base + "_count",
            point.labels,
            format_float(count.to_double()),
            point.timestamp,
            false,
            "",
          )
          write_line(
            sb,
            base + "_sum",
            point.labels,
            format_float(sum),
            point.timestamp,
            false,
            "",
          )
        }
        if point.created is Some(c) {
          write_line(
            sb,
            base + "_created",
            point.labels,
            format_float(c),
            point.timestamp,
            false,
            "",
          )
        }
      }
      @metric.Value::Quantiles(quantiles~, sum~, count~) => {
        for q in quantiles {
          write_line(
            sb,
            base,
            with_pair(point.labels, "quantile", format_float(q.0)),
            format_float(q.1),
            point.timestamp,
            false,
            "",
          )
        }
        write_line(
          sb,
          base + "_count",
          point.labels,
          format_float(count.to_double()),
          point.timestamp,
          false,
          "",
        )
        write_line(
          sb,
          base + "_sum",
          point.labels,
          format_float(sum),
          point.timestamp,
          false,
          "",
        )
        if point.created is Some(c) {
          write_line(
            sb,
            base + "_created",
            point.labels,
            format_float(c),
            point.timestamp,
            false,
            "",
          )
        }
      }
      @metric.Value::State(states~) =>
        for state in states {
          write_line(
            sb,
            base,
            with_pair(point.labels, base, state.0),
            if state.1 {
              "1.0"
            } else {
              "0.0"
            },
            point.timestamp,
            false,
            "",
          )
        }
    }
  }
}

///|
/// Stream families in OpenMetrics 1.0 text format into `sink`, ending with `# EOF`.
pub fn openmetrics_into(
  families : Array[@metric.MetricFamily],
  sink : &ByteSink,
) -> Unit {
  for family in families {
    let sb = StringBuilder()
    encode_om_family(sb, family)
    sink.write_str(sb.to_string())
  }
  sink.write_str("# EOF\n")
}

///|
/// Write families in the OpenMetrics text format, version 1.0.0, ending with `# EOF`.
pub fn openmetrics(families : Array[@metric.MetricFamily]) -> String {
  let sb = StringBuilder()
  let sink : BuilderSink = { sb, }
  openmetrics_into(families, sink)
  sb.to_string()
}
