// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn write_created_family(
  sb : StringBuilder,
  name : String,
  help : String,
  lines : StringBuilder,
) -> Unit {
  sb.write_string("# HELP ")
  sb.write_string(name)
  sb.write_char(' ')
  sb.write_string(escape_help(help, false))
  sb.write_char('\n')
  sb.write_string("# TYPE ")
  sb.write_string(name)
  sb.write_string(" gauge\n")
  sb.write_string(lines.to_string())
}

///|
fn encode_text_family(
  sb : StringBuilder,
  family : @metric.MetricFamily,
) -> Unit {
  let base = family.name
  let (declared, spelling) = text_declared(family.kind, base)
  sb.write_string("# HELP ")
  sb.write_string(declared)
  sb.write_char(' ')
  sb.write_string(escape_help(family.help, false))
  sb.write_char('\n')
  sb.write_string("# TYPE ")
  sb.write_string(declared)
  sb.write_char(' ')
  sb.write_string(spelling)
  sb.write_char('\n')
  let created = StringBuilder()
  let gcount = StringBuilder()
  let gsum = StringBuilder()
  for point in family.metrics {
    match point.value {
      @metric.Value::Number(v) => {
        write_line(
          sb,
          number_name(family.kind, base),
          point.labels,
          format_float(v),
          point.timestamp,
          true,
          "",
        )
        if is_counter(family.kind) && point.created is Some(c) {
          write_line(
            created,
            base + "_created",
            point.labels,
            format_float(c),
            point.timestamp,
            true,
            "",
          )
        }
      }
      @metric.Value::Buckets(buckets~, sum~, count~)
      | @metric.Value::Native(buckets~, sum~, count~, ..) => {
        for entry in buckets {
          write_line(
            sb,
            base + "_bucket",
            with_pair(point.labels, "le", format_float(entry.0)),
            format_float(entry.1.to_double()),
            point.timestamp,
            true,
            "",
          )
        }
        write_line(
          sb,
          base + "_bucket",
          with_pair(point.labels, "le", "+Inf"),
          format_float(count.to_double()),
          point.timestamp,
          true,
          "",
        )
        if is_gauge_histogram(family.kind) {
          write_line(
            gcount,
            base + "_gcount",
            point.labels,
            format_float(count.to_double()),
            point.timestamp,
            true,
            "",
          )
          write_line(
            gsum,
            base + "_gsum",
            point.labels,
            format_float(sum),
            point.timestamp,
            true,
            "",
          )
        } else {
          write_line(
            sb,
            base + "_count",
            point.labels,
            format_float(count.to_double()),
            point.timestamp,
            true,
            "",
          )
          write_line(
            sb,
            base + "_sum",
            point.labels,
            format_float(sum),
            point.timestamp,
            true,
            "",
          )
        }
        if point.created is Some(c) {
          write_line(
            created,
            base + "_created",
            point.labels,
            format_float(c),
            point.timestamp,
            true,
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
            true,
            "",
          )
        }
        write_line(
          sb,
          base + "_count",
          point.labels,
          format_float(count.to_double()),
          point.timestamp,
          true,
          "",
        )
        write_line(
          sb,
          base + "_sum",
          point.labels,
          format_float(sum),
          point.timestamp,
          true,
          "",
        )
        if point.created is Some(c) {
          write_line(
            created,
            base + "_created",
            point.labels,
            format_float(c),
            point.timestamp,
            true,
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
            true,
            "",
          )
        }
    }
  }
  if created.to_string() != "" {
    write_created_family(sb, base + "_created", family.help, created)
  }
  if gcount.to_string() != "" {
    write_created_family(sb, base + "_gcount", family.help, gcount)
  }
  if gsum.to_string() != "" {
    write_created_family(sb, base + "_gsum", family.help, gsum)
  }
}

///|
/// Stream families in Prometheus text exposition format 0.0.4 into `sink`.
pub fn text_into(
  families : Array[@metric.MetricFamily],
  sink : &ByteSink,
) -> Unit {
  for family in families {
    let sb = StringBuilder()
    encode_text_family(sb, family)
    sink.write_str(sb.to_string())
  }
}

///|
/// Write families in the Prometheus text exposition format, version 0.0.4.
pub fn text(families : Array[@metric.MetricFamily]) -> String {
  let sb = StringBuilder()
  let sink : BuilderSink = { sb, }
  text_into(families, sink)
  sb.to_string()
}
