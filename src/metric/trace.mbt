// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Zero-coupling trace context hook returning an active `(trace_id, span_id)`
/// pair when a span is in scope. Lets `moonp8s` attach OpenMetrics exemplars
/// without importing `moontel`.
pub(all) struct TraceHook {
  extract : () -> (String, String)?
}

///|
pub fn TraceHook::new(extract : () -> (String, String)?) -> TraceHook {
  { extract, }
}

///|
/// Build an `Exemplar` from the active trace context if one is present and its
/// combined label length fits within `exemplar_label_limit` (128 code points).
pub fn TraceHook::sample(
  self : TraceHook,
  value : Double,
  timestamp? : Double,
) -> Exemplar? {
  match (self.extract)() {
    Some((trace_id, span_id)) => {
      if trace_id == "" {
        return None
      }
      let labels : Array[(String, String)] = if span_id == "" {
        [("trace_id", trace_id)]
      } else {
        [("trace_id", trace_id), ("span_id", span_id)]
      }
      Some(Exemplar::new(labels, value, timestamp?)) catch {
        _ => None
      }
    }
    None => None
  }
}

///|
/// Parse a W3C `traceparent` header (`00-<32hex>-<16hex>-<2hex>`) into
/// `(trace_id, span_id)`. Returns `None` on malformed or all-zero IDs.
pub fn parse_traceparent(header : String) -> (String, String)? {
  let parts : Array[String] = []
  for part in header.trim().split("-") {
    parts.push(part.to_owned())
  }
  if parts.length() < 4 {
    return None
  }
  let trace_id = parts[1]
  let span_id = parts[2]
  if trace_id.length() != 32 || span_id.length() != 16 {
    return None
  }
  if !is_hex(trace_id) || !is_hex(span_id) {
    return None
  }
  if trace_id == "00000000000000000000000000000000" ||
    span_id == "0000000000000000" {
    return None
  }
  Some((trace_id, span_id))
}

///|
fn is_hex(s : String) -> Bool {
  for ch in s {
    let ok = (ch >= '0' && ch <= '9') ||
      (ch >= 'a' && ch <= 'f') ||
      (ch >= 'A' && ch <= 'F')
    if !ok {
      return false
    }
  }
  true
}

///|
/// Bucket-aware exemplar replacement: prefer keeping the newer exemplar when
/// the bucket is empty, the new observation is at least as high (tail latency),
/// or the existing exemplar is older than `ttl` seconds.
pub fn replace_exemplar(
  current : Exemplar?,
  candidate : Exemplar,
  now : Double,
  ttl~ : Double = 300.0,
) -> Exemplar {
  match current {
    None => candidate
    Some(prev) => {
      let prev_at = prev.timestamp.unwrap_or(0.0)
      if candidate.value >= prev.value || now - prev_at >= ttl {
        candidate
      } else {
        prev
      }
    }
  }
}
