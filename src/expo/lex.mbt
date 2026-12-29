// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A parsed sample line before it is folded into a family.
priv struct RawSample {
  name : String
  labels : Array[(String, String)]
  value : Double
  timestamp : Double?
  ex_labels : Array[(String, String)]
  ex_value : Double?
  ex_timestamp : Double?
}

///|
priv struct Cursor {
  chars : Array[Char]
  mut i : Int32
}

///|
fn Cursor::new(s : String) -> Cursor {
  { chars: s.to_array(), i: 0, }
}

///|
fn Cursor::at_end(self : Cursor) -> Bool {
  self.i >= self.chars.length()
}

///|
fn Cursor::peek(self : Cursor) -> Char? {
  if self.i < self.chars.length() {
    Some(self.chars[self.i])
  } else {
    None
  }
}

///|
fn Cursor::bump(self : Cursor) -> Unit {
  self.i = self.i + 1
}

///|
fn Cursor::skip_space(self : Cursor) -> Unit {
  while !self.at_end() {
    let c = self.chars[self.i]
    if c == ' ' || c == '\t' {
      self.bump()
    } else {
      break
    }
  }
}

///|
fn Cursor::take_until(self : Cursor, stop : (Char) -> Bool) -> String {
  let sb = StringBuilder()
  while !self.at_end() && !stop(self.chars[self.i]) {
    sb.write_char(self.chars[self.i])
    self.bump()
  }
  sb.to_string()
}

///|
fn parse_float(s : String) -> Double? {
  let text = s.trim()
  match text {
    "NaN" | "nan" | "NAN" => Some(0.0 / 0.0)
    "+Inf" | "Inf" | "inf" | "+inf" | "INF" | "infinity" | "Infinity" =>
      Some(1.0 / 0.0)
    "-Inf" | "-inf" | "-INF" | "-infinity" | "-Infinity" =>
      Some(0.0 - 1.0 / 0.0)
    _ => Some(@string.parse_double(text)) catch { _ => None }
  }
}

///|
fn parse_label_value(c : Cursor) -> String raise @metric.Refused {
  match c.peek() {
    Some('"') => c.bump()
    _ =>
      raise @metric.Refused(
        "expected a quoted label value at " + c.i.to_string(),
      )
  }
  let sb = StringBuilder()
  while !c.at_end() {
    let ch = c.chars[c.i]
    if ch == '"' {
      c.bump()
      return sb.to_string()
    }
    if ch == '\\' {
      c.bump()
      if c.at_end() {
        raise @metric.Refused("unterminated escape in label value")
      }
      let e = c.chars[c.i]
      if e == '\\' {
        sb.write_char('\\')
      } else if e == '"' {
        sb.write_char('"')
      } else if e == 'n' {
        sb.write_char('\n')
      } else {
        sb.write_char(e)
      }
      c.bump()
    } else {
      sb.write_char(ch)
      c.bump()
    }
  }
  raise @metric.Refused("unterminated label value")
}

///|
fn parse_labels(c : Cursor) -> Array[(String, String)] raise @metric.Refused {
  let out : Array[(String, String)] = []
  c.skip_space()
  match c.peek() {
    Some('{') => c.bump()
    _ => return out
  }
  c.skip_space()
  match c.peek() {
    Some('}') => {
      c.bump()
      return out
    }
    _ => ()
  }
  while true {
    c.skip_space()
    let name = c.take_until(fn(ch) {
      ch == '=' || ch == ' ' || ch == '}' || ch == ','
    })
    if name == "" {
      raise @metric.Refused("empty label name at " + c.i.to_string())
    }
    c.skip_space()
    match c.peek() {
      Some('=') => c.bump()
      _ => raise @metric.Refused("expected = after label name " + name)
    }
    c.skip_space()
    let value = parse_label_value(c)
    out.push((name, value))
    c.skip_space()
    match c.peek() {
      Some(',') => {
        c.bump()
        continue
      }
      Some('}') => {
        c.bump()
        break
      }
      _ => raise @metric.Refused("expected , or } in label set")
    }
  }
  out
}

///|
fn parse_sample(line : String) -> RawSample raise @metric.Refused {
  let c = Cursor::new(line)
  c.skip_space()
  let name = c.take_until(fn(ch) { ch == '{' || ch == ' ' || ch == '\t' })
  if name == "" {
    raise @metric.Refused("empty sample name")
  }
  let labels = parse_labels(c)
  c.skip_space()
  let value_token = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
  let value = match parse_float(value_token) {
    Some(v) => v
    None => raise @metric.Refused("bad sample value: " + value_token)
  }
  c.skip_space()
  let mut timestamp : Double? = None
  let mut ex_labels : Array[(String, String)] = []
  let mut ex_value : Double? = None
  let mut ex_timestamp : Double? = None
  match c.peek() {
    Some('#') => {
      c.bump()
      c.skip_space()
      ex_labels = parse_labels(c)
      c.skip_space()
      let t = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
      ex_value = parse_float(t)
      c.skip_space()
      if !c.at_end() {
        let ts = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
        ex_timestamp = parse_float(ts)
      }
    }
    Some(_) => {
      let t = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
      timestamp = parse_float(t)
      c.skip_space()
      match c.peek() {
        Some('#') => {
          c.bump()
          c.skip_space()
          ex_labels = parse_labels(c)
          c.skip_space()
          let v = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
          ex_value = parse_float(v)
          c.skip_space()
          if !c.at_end() {
            let ts = c.take_until(fn(ch) { ch == ' ' || ch == '\t' })
            ex_timestamp = parse_float(ts)
          }
        }
        _ => ()
      }
    }
    None => ()
  }
  { name, labels, value, timestamp, ex_labels, ex_value, ex_timestamp, }
}

///|
fn strip_prefix(s : String, prefix : String) -> String? {
  if s.length() >= prefix.length() && s[0:prefix.length()].to_owned() == prefix {
    Some(s[prefix.length():].to_owned())
  } else {
    None
  }
}

///|
fn strip_suffix(s : String, suffix : String) -> String? {
  if s.length() >= suffix.length() &&
    s[s.length() - suffix.length():].to_owned() == suffix {
    Some(s[0:s.length() - suffix.length()].to_owned())
  } else {
    None
  }
}

///|
fn unescape_help(s : String) -> String {
  let sb = StringBuilder()
  let chars = s.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\\' && i + 1 < chars.length() {
      let n = chars[i + 1]
      if n == '\\' {
        sb.write_char('\\')
        i = i + 2
      } else if n == 'n' {
        sb.write_char('\n')
        i = i + 2
      } else if n == '"' {
        sb.write_char('"')
        i = i + 2
      } else {
        sb.write_char(chars[i])
        i = i + 1
      }
    } else {
      sb.write_char(chars[i])
      i = i + 1
    }
  }
  sb.to_string()
}

///|
fn label_key(labels : Array[(String, String)]) -> String {
  let sorted : Array[(String, String)] = []
  for p in labels {
    sorted.push(p)
  }
  sorted.sort_by(fn(a, b) { String::lexical_compare(a.0, b.0) })
  let sb = StringBuilder()
  for p in sorted {
    sb.write_string(p.0.length().to_string())
    sb.write_char(':')
    sb.write_string(p.0)
    sb.write_string(p.1.length().to_string())
    sb.write_char(':')
    sb.write_string(p.1)
  }
  sb.to_string()
}
