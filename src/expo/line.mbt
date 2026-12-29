// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Streaming output sink for chunked exposition encoding without allocating a
/// single monolithic string.
pub(open) trait ByteSink {
  fn write_str(Self, String) -> Unit
}

///|
priv struct BuilderSink {
  sb : StringBuilder
}

///|
impl ByteSink for BuilderSink with fn write_str(self, s) {
  self.sb.write_string(s)
}

///|
fn with_pair(
  labels : Array[(String, String)],
  name : String,
  value : String,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for p in labels {
    out.push(p)
  }
  out.push((name, value))
  out
}

///|
fn compare_pair(a : (String, String), b : (String, String)) -> Int32 {
  String::lexical_compare(a.0, b.0)
}

///|
fn render_labels(labels : Array[(String, String)]) -> String {
  if labels.length() == 0 {
    return ""
  }
  let sorted : Array[(String, String)] = []
  for p in labels {
    sorted.push(p)
  }
  sorted.sort_by(fn(a, b) { compare_pair(a, b) })
  let sb = StringBuilder()
  sb.write_char('{')
  for i = 0; i < sorted.length(); i = i + 1 {
    if i > 0 {
      sb.write_char(',')
    }
    sb.write_string(sorted[i].0)
    sb.write_string("=\"")
    sb.write_string(escape_label_value(sorted[i].1))
    sb.write_char('"')
  }
  sb.write_char('}')
  sb.to_string()
}

///|
fn exemplar_text(ex : @metric.Exemplar) -> String {
  let sb = StringBuilder()
  sb.write_string(" # ")
  if ex.labels.length() == 0 {
    sb.write_string("{}")
  } else {
    sb.write_string(render_labels(ex.labels))
  }
  sb.write_char(' ')
  sb.write_string(format_float(ex.value))
  if ex.timestamp is Some(t) {
    sb.write_char(' ')
    sb.write_string(format_float(t))
  }
  sb.to_string()
}

///|
fn timestamp_text(ts : Double, milliseconds : Bool) -> String {
  if milliseconds {
    " " + (ts * 1000.0).to_int64().to_string()
  } else {
    " " + format_float(ts)
  }
}

///|
fn write_line(
  sb : StringBuilder,
  name : String,
  labels : Array[(String, String)],
  value : String,
  timestamp : Double?,
  milliseconds : Bool,
  exemplar : String,
) -> Unit {
  sb.write_string(name)
  sb.write_string(render_labels(labels))
  sb.write_char(' ')
  sb.write_string(value)
  if timestamp is Some(ts) {
    sb.write_string(timestamp_text(ts, milliseconds))
  }
  sb.write_string(exemplar)
  sb.write_char('\n')
}

///|
fn is_counter(kind : @metric.Kind) -> Bool {
  kind is @metric.Kind::Counter
}

///|
fn is_gauge_histogram(kind : @metric.Kind) -> Bool {
  kind is @metric.Kind::GaugeHistogram
}

///|
fn number_name(kind : @metric.Kind, base : String) -> String {
  match kind {
    @metric.Kind::Counter => base + "_total"
    @metric.Kind::Info => base + "_info"
    _ => base
  }
}

///|
fn text_declared(kind : @metric.Kind, base : String) -> (String, String) {
  match kind {
    @metric.Kind::Counter => (base + "_total", "counter")
    @metric.Kind::Info => (base + "_info", "gauge")
    @metric.Kind::StateSet => (base, "gauge")
    @metric.Kind::GaugeHistogram => (base, "histogram")
    @metric.Kind::Unknown => (base, "untyped")
    _ => (base, kind.code())
  }
}

///|
fn find_exemplar(
  exemplars : Array[@metric.Exemplar],
  low : Double,
  high : Double,
  infinity : Bool,
) -> String {
  for ex in exemplars {
    let hit = if infinity {
      ex.value > low
    } else {
      ex.value > low && ex.value <= high
    }
    if hit {
      return exemplar_text(ex)
    }
  }
  ""
}
