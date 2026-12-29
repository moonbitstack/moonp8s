// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct Staged {
  name : String
  mut kind : @metric.Kind?
  help : String
  mut unit : String?
  samples : Array[RawSample]
}

///|
priv struct Group {
  labels : Array[(String, String)]
  mut number : Double?
  mut sum : Double?
  mut count : Double?
  mut created : Double?
  buckets : Array[(Double, Double)]
  quantiles : Array[(Double, Double)]
  states : Array[(String, Bool)]
  exemplars : Array[@metric.Exemplar]
}

///|
fn group_for(
  groups : Map[String, Group],
  labels : Array[(String, String)],
) -> Group {
  let key = label_key(labels)
  match groups.get(key) {
    Some(g) => g
    None => {
      let g : Group = {
        labels,
        number: None,
        sum: None,
        count: None,
        created: None,
        buckets: [],
        quantiles: [],
        states: [],
        exemplars: [],
      }
      groups[key] = g
      g
    }
  }
}

///|
fn sort_buckets(buckets : Array[(Double, Double)]) -> Array[(Double, Double)] {
  let out = buckets.copy()
  out.sort_by(fn(a, b) {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      0
    }
  })
  out
}

///|
fn finish_counter(staged : Staged) -> @metric.MetricFamily {
  let base = strip_suffix(staged.name, "_total").unwrap_or(staged.name)
  let groups : Map[String, Group] = Map([])
  for s in staged.samples {
    if s.name == base + "_total" {
      let g = group_for(groups, s.labels)
      g.number = Some(s.value)
      if s.ex_value is Some(v) {
        g.exemplars.push({
          labels: s.ex_labels,
          value: v,
          timestamp: s.ex_timestamp,
        })
      }
    } else if s.name == base + "_created" {
      group_for(groups, s.labels).created = Some(s.value)
    }
  }
  let points : Array[@metric.Point] = []
  for _, g in groups {
    points.push({
      labels: g.labels,
      value: @metric.Value::Number(g.number.unwrap_or(0.0)),
      timestamp: None,
      created: g.created,
      exemplars: g.exemplars,
    })
  }
  {
    name: base,
    kind: @metric.Kind::Counter,
    help: staged.help,
    unit: staged.unit,
    metrics: points,
  }
}

///|
fn finish_histogram(
  staged : Staged,
  kind : @metric.Kind,
) -> @metric.MetricFamily {
  let base = staged.name
  let (count_name, sum_name) = match kind {
    @metric.Kind::GaugeHistogram => ("_gcount", "_gsum")
    _ => ("_count", "_sum")
  }
  let groups : Map[String, Group] = Map([])
  for s in staged.samples {
    if s.name == base + "_bucket" {
      let mut le = 0.0
      let mut has_le = false
      let rest : Array[(String, String)] = []
      for p in s.labels {
        if p.0 == "le" {
          has_le = true
          if parse_float(p.1) is Some(v) {
            le = v
          }
        } else {
          rest.push(p)
        }
      }
      if has_le {
        let g = group_for(groups, rest)
        g.buckets.push((le, s.value))
        if s.ex_value is Some(v) {
          g.exemplars.push({
            labels: s.ex_labels,
            value: v,
            timestamp: s.ex_timestamp,
          })
        }
      }
    } else if s.name == base + count_name {
      group_for(groups, s.labels).count = Some(s.value)
    } else if s.name == base + sum_name {
      group_for(groups, s.labels).sum = Some(s.value)
    } else if s.name == base + "_created" {
      group_for(groups, s.labels).created = Some(s.value)
    }
  }
  let points : Array[@metric.Point] = []
  for _, g in groups {
    let finite : Array[(Double, Int64)] = []
    let mut last = 0.0
    for b in sort_buckets(g.buckets) {
      if b.0 != 1.0 / 0.0 {
        finite.push((b.0, b.1.to_int64()))
      }
      last = b.1
    }
    let total = g.count.unwrap_or(last).to_int64()
    points.push({
      labels: g.labels,
      value: @metric.Value::Buckets(
        buckets=finite,
        sum=g.sum.unwrap_or(0.0),
        count=total,
      ),
      timestamp: None,
      created: g.created,
      exemplars: g.exemplars,
    })
  }
  { name: base, kind, help: staged.help, unit: staged.unit, metrics: points, }
}

///|
fn finish_summary(staged : Staged) -> @metric.MetricFamily {
  let base = staged.name
  let groups : Map[String, Group] = Map([])
  for s in staged.samples {
    let has_quantile = s.labels.iter().any(p => p.0 == "quantile")
    if s.name == base && has_quantile {
      let mut q = 0.0
      let rest : Array[(String, String)] = []
      for p in s.labels {
        if p.0 == "quantile" {
          if parse_float(p.1) is Some(v) {
            q = v
          }
        } else {
          rest.push(p)
        }
      }
      group_for(groups, rest).quantiles.push((q, s.value))
    } else if s.name == base + "_count" {
      group_for(groups, s.labels).count = Some(s.value)
    } else if s.name == base + "_sum" {
      group_for(groups, s.labels).sum = Some(s.value)
    } else if s.name == base + "_created" {
      group_for(groups, s.labels).created = Some(s.value)
    }
  }
  let points : Array[@metric.Point] = []
  for _, g in groups {
    let qs = g.quantiles.copy()
    qs.sort_by(fn(a, b) {
      if a.0 < b.0 {
        -1
      } else if a.0 > b.0 {
        1
      } else {
        0
      }
    })
    points.push({
      labels: g.labels,
      value: @metric.Value::Quantiles(
        quantiles=qs,
        sum=g.sum.unwrap_or(0.0),
        count=g.count.unwrap_or(0.0).to_int64(),
      ),
      timestamp: None,
      created: g.created,
      exemplars: [],
    })
  }
  {
    name: base,
    kind: @metric.Kind::Summary,
    help: staged.help,
    unit: staged.unit,
    metrics: points,
  }
}

///|
fn finish_info(staged : Staged) -> @metric.MetricFamily {
  let om_style = staged.samples.iter().any(s => s.name == staged.name + "_info")
  let base = if om_style {
    staged.name
  } else {
    strip_suffix(staged.name, "_info").unwrap_or(staged.name)
  }
  let points : Array[@metric.Point] = staged.samples.map(s => {
    labels: s.labels,
    value: @metric.Value::Number(1.0),
    timestamp: s.timestamp,
    created: None,
    exemplars: [],
  })
  {
    name: base,
    kind: @metric.Kind::Info,
    help: staged.help,
    unit: staged.unit,
    metrics: points,
  }
}

///|
fn finish_stateset(staged : Staged) -> @metric.MetricFamily {
  let base = staged.name
  let groups : Map[String, Group] = Map([])
  for s in staged.samples {
    let mut state = ""
    let rest : Array[(String, String)] = []
    for p in s.labels {
      if p.0 == base {
        state = p.1
      } else {
        rest.push(p)
      }
    }
    group_for(groups, rest).states.push((state, s.value != 0.0))
  }
  let points : Array[@metric.Point] = []
  for _, g in groups {
    points.push({
      labels: g.labels,
      value: @metric.Value::State(states=g.states),
      timestamp: None,
      created: None,
      exemplars: [],
    })
  }
  {
    name: base,
    kind: @metric.Kind::StateSet,
    help: staged.help,
    unit: staged.unit,
    metrics: points,
  }
}

///|
fn finish_plain(staged : Staged, kind : @metric.Kind) -> @metric.MetricFamily {
  let points : Array[@metric.Point] = []
  for s in staged.samples {
    if s.name == staged.name {
      points.push({
        labels: s.labels,
        value: @metric.Value::Number(s.value),
        timestamp: s.timestamp,
        created: None,
        exemplars: [],
      })
    }
  }
  {
    name: staged.name,
    kind,
    help: staged.help,
    unit: staged.unit,
    metrics: points,
  }
}

///|
fn finish(staged : Staged) -> @metric.MetricFamily {
  match staged.kind {
    Some(@metric.Kind::Counter) => finish_counter(staged)
    Some(@metric.Kind::Histogram) =>
      finish_histogram(staged, @metric.Kind::Histogram)
    Some(@metric.Kind::GaugeHistogram) =>
      finish_histogram(staged, @metric.Kind::GaugeHistogram)
    Some(@metric.Kind::Summary) => finish_summary(staged)
    Some(@metric.Kind::Info) => finish_info(staged)
    Some(@metric.Kind::StateSet) => finish_stateset(staged)
    Some(k) => finish_plain(staged, k)
    None => finish_plain(staged, @metric.Kind::Unknown)
  }
}
