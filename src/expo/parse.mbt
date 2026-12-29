// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Parse an exposition back into families. When `strict` is true and `format`
/// is `OpenMetrics100`, requires a terminating `# EOF` line and rejects
/// duplicate/out-of-order family blocks.
pub fn parse(
  text : String,
  format~ : Format = Format::Text004,
  strict~ : Bool = false,
) -> Array[@metric.MetricFamily] raise @metric.Refused {
  let out : Array[@metric.MetricFamily] = []
  let seen : Map[String, Unit] = Map([])
  let mut current : Staged? = None
  let mut saw_eof = false
  let flush = (staged : Staged) => {
    let fam = finish(staged)
    if strict {
      if seen.contains(fam.name) {
        raise @metric.Refused("duplicate or out-of-order family: " + fam.name)
      }
      seen[fam.name] = ()
    }
    out.push(fam)
  }
  for raw_line in text.split("\n") {
    let line = raw_line.to_owned()
    let line = if line.length() > 0 && line[line.length() - 1] == '\r' {
      line[0:line.length() - 1].to_owned()
    } else {
      line
    }
    if line == "" {
      continue
    }
    if strip_prefix(line, "# HELP ") is Some(rest) {
      let c = Cursor::new(rest)
      let name = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
      c.skip_space()
      let help = c.take_until(fn(_ch) { false })
      if current is Some(staged) {
        flush(staged)
      }
      current = Some({
        name,
        kind: None,
        help: unescape_help(help),
        unit: None,
        samples: [],
      })
      continue
    }
    if strip_prefix(line, "# TYPE ") is Some(rest) {
      let c = Cursor::new(rest)
      let name = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
      c.skip_space()
      let spelling = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
      let kind = @metric.Kind::of(spelling)
      match current {
        Some(staged) =>
          if staged.name == name {
            staged.kind = Some(kind)
          } else {
            flush(staged)
            current = Some({
              name,
              kind: Some(kind),
              help: "",
              unit: None,
              samples: [],
            })
          }
        None =>
          current = Some({
            name,
            kind: Some(kind),
            help: "",
            unit: None,
            samples: [],
          })
      }
      continue
    }
    if strip_prefix(line, "# UNIT ") is Some(rest) {
      let c = Cursor::new(rest)
      let name = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
      c.skip_space()
      let unit = c.take_until(fn(_ch) { false })
      if current is Some(staged) && staged.name == name {
        staged.unit = Some(unit)
      }
      continue
    }
    if line == "# EOF" {
      saw_eof = true
      break
    }
    if strip_prefix(line, "#") is Some(_) {
      continue
    }
    let sample = parse_sample(line)
    match current {
      Some(staged) => staged.samples.push(sample)
      None =>
        current = Some({
          name: sample.name,
          kind: None,
          help: "",
          unit: None,
          samples: [sample],
        })
    }
  }
  if current is Some(staged) {
    flush(staged)
  }
  if strict && format is Format::OpenMetrics100 && !saw_eof {
    raise @metric.Refused("missing OpenMetrics # EOF terminator")
  }
  out
}
