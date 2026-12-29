// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct CollectSink {
  sb : StringBuilder
}

///|
impl ByteSink for CollectSink with fn write_str(self, s) {
  self.sb.write_string(s)
}

///|
test "lint detects naming, unit, and monotonicity issues" {
  let families : Array[@metric.MetricFamily] = [
    {
      name: "requests",
      kind: @metric.Kind::Counter,
      help: "",
      unit: None,
      metrics: [@metric.point_of(@metric.Value::Number(1.0))],
    },
    {
      name: "latency_ms",
      kind: @metric.Kind::Histogram,
      help: "Latency.",
      unit: Some("seconds"),
      metrics: [
        @metric.point_of(
          @metric.Value::Buckets(
            buckets=[(0.1, 5L), (0.5, 2L)],
            sum=1.0,
            count=2L,
          ),
        ),
      ],
    },
  ]
  let problems = lint(families[:])
  let rules = problems.map(p => p.rule)
  inspect(rules.contains("missing_help"), content="true")
  inspect(rules.contains("counter_missing_total"), content="true")
  inspect(rules.contains("non_base_unit"), content="true")
  inspect(rules.contains("unit_suffix_mismatch"), content="true")
  inspect(rules.contains("bucket_monotonic"), content="true")
}

///|
test "streaming ByteSink matches text and openmetrics output" {
  let reg = @metric.Registry::new()
  reg.counter("hits", "Hits.").inc(by=3.0)
  let fams = reg.collect()
  let ts : CollectSink = { sb: StringBuilder(), }
  text_into(fams, ts)
  inspect(ts.sb.to_string() == text(fams), content="true")
  let os : CollectSink = { sb: StringBuilder(), }
  openmetrics_into(fams, os)
  inspect(os.sb.to_string() == openmetrics(fams), content="true")
}

///|
test "strict openmetrics parse rejects missing EOF and duplicate family" {
  let no_eof = "# HELP hits Hits.\n# TYPE hits counter\nhits_total 1\n"
  let mut failed_eof = false
  ignore(parse(no_eof, format=Format::OpenMetrics100, strict=true)) catch {
    @metric.Refused(_) => failed_eof = true
  }
  inspect(failed_eof, content="true")
  let dup = "# HELP hits Hits.\n# TYPE hits counter\nhits_total 1\n# HELP hits Hits.\n# TYPE hits counter\nhits_total 2\n# EOF\n"
  let mut failed_dup = false
  ignore(parse(dup, format=Format::OpenMetrics100, strict=true)) catch {
    @metric.Refused(_) => failed_dup = true
  }
  inspect(failed_dup, content="true")
}
