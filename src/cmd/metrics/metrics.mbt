// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// `#p8s.counter`, `#p8s.timed`, `#p8s.labels`, and `#p8s.metric` code generator.
priv struct Metrics {}

///|
impl @gen.Generator for Metrics with fn name(_) {
  "moonp8s metrics"
}

///|
let counter_spec : @attr.Spec = @attr.Spec::new("p8s.counter")
  .positional("name", Str)
  .required("help", Str)
  .optional("on", Ident)

///|
let timed_spec : @attr.Spec = @attr.Spec::new("p8s.timed")
  .positional("name", Str)
  .required("help", Str)
  .optional("buckets", Str)

///|
let labels_spec : @attr.Spec = @attr.Spec::new("p8s.labels")

///|
let metric_spec : @attr.Spec = @attr.Spec::new("p8s.metric")
  .positional("name", Str)
  .required("help", Str)
  .optional("kind", Ident)

///|
fn at(attr : @attribute.Attribute, file : String) -> String {
  "\{file}:\{attr.loc.start.lnum}:\{attr.loc.start.column()}"
}

///|
priv enum On {
  Call
  Done
  Raised
}

///|
priv enum Meter {
  Counter(name~ : String, help~ : String, on~ : On)
  Timed(name~ : String, help~ : String, buckets~ : String?)
}

///|
fn Meter::name(self : Meter) -> String {
  match self {
    Counter(name~, ..) | Timed(name~, ..) => name
  }
}

///|
fn buckets_of(text : String, where_ : String) -> String raise {
  let values = []
  for part in text.split(",") {
    let value = @string.parse_double(part.trim(chars=" ")) catch {
      _ => fail("\{where_}: `\{part}` in `buckets` is not a number")
    }
    if values.last() is Some(previous) && value <= previous {
      fail("\{where_}: `buckets` go up, and `\{part}` does not")
    }
    values.push(value)
  }
  guard values is [_, ..] else { fail("\{where_}: `buckets` is empty") }
  let literal = (v : Double) => {
    let text = "\{v}"
    if text.contains(".") || text.contains("e") {
      text
    } else {
      text + ".0"
    }
  }
  "[" + values.map(literal).join(", ") + "]"
}

///|
fn check_valid_metric(name : String, where_ : String) -> String raise {
  if !@metric.is_valid_metric_name(name) {
    fail("\{where_}: `\{name}` is not a metric name")
  }
  name
}

///|
fn meter_of(attr : @attribute.Attribute, file : String) -> Meter raise {
  let where_ = at(attr, file)
  guard @attr.name_of(attr) is Some(kind) else { fail("\{where_}: unnamed") }
  match kind {
    "p8s.counter" => {
      let args = counter_spec.bind(attr)
      let on = match args.get("on") {
        [] => Call
        [Ident("call")] => Call
        [Ident("done")] => Done
        [Ident("raised")] => Raised
        _ => fail("\{where_}: `on` is call, done or raised")
      }
      Counter(
        name=check_valid_metric(args.str("name").unwrap_or(""), where_),
        help=args.str("help").unwrap_or(""),
        on~,
      )
    }
    "p8s.timed" => {
      let args = timed_spec.bind(attr)
      Timed(
        name=check_valid_metric(args.str("name").unwrap_or(""), where_),
        help=args.str("help").unwrap_or(""),
        buckets=args.str("buckets").map(text => buckets_of(text, where_)),
      )
    }
    _ => fail("\{where_}: `\{attr.raw}` is not a moonp8s annotation")
  }
}

///|
fn holder(meter : Meter, public : Bool) -> String {
  let vis = if public { "pub " } else { "" }
  match meter {
    Counter(name~, ..) =>
      "\{vis}let \{name} : @moonp8s.Counter = @moonp8s.Counter::new()"
    Timed(name~, buckets=None, ..) =>
      "\{vis}let \{name} : @moonp8s.Histogram = @moonp8s.Histogram::new() catch { _ => abort(\"\{name}\") }"
    Timed(name~, buckets=Some(list), ..) =>
      "\{vis}let \{name} : @moonp8s.Histogram = @moonp8s.Histogram::new(buckets=\{list}) catch { _ => abort(\"\{name}\") }"
  }
}

///|
fn counted(metric : String) -> String {
  "\{metric}.inc() catch { _ => () }"
}

///|
fn wrapper(
  meters : Array[Meter],
  name : String,
  params : Array[@gen.Param],
  returns : String?,
  is_async : Bool,
  public : Bool,
  raises : String,
  where_ : String,
) -> String raise {
  let declared = []
  let passed = []
  for param in params {
    guard param.declared() is Some(d) && param.passed() is Some(p) else {
      fail(
        "\{where_}: the arguments of a metered function are passed on, so they are named and typed",
      )
    }
    declared.push(d)
    passed.push(p)
  }
  let raising = raises != ""
  let clocked = meters.iter().any(m => m is Timed(..))
  if clocked {
    declared.push("now~ : () -> Double")
  }
  let before = []
  let after = []
  let failed = []
  if clocked {
    before.push("let started = now()")
  }
  for meter in meters {
    match meter {
      Counter(name=metric, on=Call, ..) => before.push(counted(metric))
      Counter(name=metric, on=Done, ..) => after.push(counted(metric))
      Counter(name=metric, on=Raised, ..) => {
        if !raising {
          fail(
            "\{where_}: `\{name}` does not raise, so `on=raised` never counts",
          )
        }
        failed.push(counted(metric))
      }
      Timed(name=metric, ..) => {
        after.push("\{metric}.observe(now() - started)")
        if raising {
          failed.push("\{metric}.observe(now() - started)")
        }
      }
    }
  }
  if failed is [_, ..] {
    before.push("errdefer {\n    \{failed.join("\n    ")}\n  }")
  }
  let vis = if public { "pub " } else { "" }
  let run = if is_async { "async " } else { "" }
  let result = returns.unwrap_or("Unit")
  let tail = if raising { " \{raises}" } else { "" }
  (
    $|\{vis}\{run}fn \{name}_metered(\{declared.join(", ")}) -> \{result}\{tail} {
    $|  \{before.join("\n  ")}
    $|  let result = \{name}(\{passed.join(", ")})
    $|  \{after.join("\n  ")}
    $|  result
    $|}
  )
}

///|
/// Generate `LabelSet` impl for a `#p8s.labels` struct, rejecting invalid or
/// reserved (`__*`) label names at generation time.
fn gen_labels_impl(
  struct_name : String,
  fields : Array[@gen.Field],
  where_ : String,
) -> String raise {
  let pairs = []
  for f in fields {
    if f.name.has_prefix("__") {
      fail("\{where_}: label field `\{f.name}` uses reserved prefix `__`")
    }
    if !@metric.is_valid_label_name(f.name) {
      fail(
        "\{where_}: label field `\{f.name}` is not a valid OpenMetrics label name",
      )
    }
    let expr = if f.ty == "String" {
      "self.\{f.name}"
    } else {
      "self.\{f.name}.to_string()"
    }
    pairs.push("(\{@quote.string(f.name)}, \{expr})")
  }
  (
    $|pub impl @metric.LabelSet for \{struct_name} with fn pairs(self) {
    $|  [\{pairs.join(", ")}]
    $|}
  )
}

///|
/// Generate a `TypedFamily` handle and register statement for `#p8s.metric`.
fn gen_typed_metric(
  attr : @attribute.Attribute,
  struct_name : String,
  public : Bool,
  file : String,
) -> (String, String, String) raise {
  let where_ = at(attr, file)
  let args = metric_spec.bind(attr)
  let name = check_valid_metric(args.str("name").unwrap_or(""), where_)
  let help = args.str("help").unwrap_or("")
  let (metric_ty, ctor) = match args.get("kind") {
    [] | [Ident("counter")] => ("@moonp8s.Counter", "@moonp8s.Counter::new()")
    [Ident("gauge")] => ("@moonp8s.Gauge", "@moonp8s.Gauge::new()")
    [Ident("histogram")] => ("@moonp8s.Histogram", "@moonp8s.Histogram::new()")
    [Ident("summary")] => ("@moonp8s.Summary", "@moonp8s.Summary::new()")
    _ => fail("\{where_}: `kind` is counter, gauge, histogram or summary")
  }
  let vis = if public { "pub " } else { "" }
  let decl = "\{vis}let \{name} : @moonp8s.TypedFamily[\{struct_name}, \{metric_ty}] = @moonp8s.TypedFamily::new(fn() { \{ctor} }) catch { _ => abort(\"\{name}\") }"
  let reg = "registry.register(\{@quote.string(name)}, \{@quote.string(help)}, \{name})"
  (name, decl, reg)
}

///|
impl @gen.Generator for Metrics with fn generate(_, decls) {
  let holders = []
  let wrappers = []
  let reg_lines = []
  let label_impls = []
  let seen : Set[String] = Set([])
  let mut any_public = false
  for decl in decls {
    match decl {
      Func(
        owner~,
        name~,
        params~,
        returns~,
        is_async~,
        attrs~,
        public~,
        file~,
        ..
      ) => {
        for attr in @attr.malformed(attrs, "p8s") {
          fail(
            "\{at(attr, file)}: `\{attr.raw}` does not parse as an annotation",
          )
        }
        let found = @attr.under(attrs, "p8s")
        guard found is [first, ..] else { continue }
        if owner is Some(_) {
          fail("\{at(first, file)}: `#p8s.*` goes on a free function")
        }
        let meters = []
        for attr in found {
          let meter = meter_of(attr, file)
          if !seen.insert_and_check(meter.name()) {
            fail(
              "\{at(attr, file)}: the metric `\{meter.name()}` is declared twice",
            )
          }
          holders.push(holder(meter, public))
          match meter {
            Counter(name=mname, help~, ..) | Timed(name=mname, help~, ..) =>
              reg_lines.push(
                "registry.register(\{@quote.string(mname)}, \{@quote.string(help)}, \{mname})",
              )
          }
          meters.push(meter)
        }
        any_public = any_public || public
        wrappers.push(
          wrapper(
            meters,
            name,
            params,
            returns,
            is_async,
            public,
            decl.raises(),
            at(first, file),
          ),
        )
      }
      Struct(name~, fields~, attrs~, public~, file~, ..) => {
        for attr in @attr.malformed(attrs, "p8s") {
          fail(
            "\{at(attr, file)}: `\{attr.raw}` does not parse as an annotation",
          )
        }
        let found = @attr.under(attrs, "p8s")
        if found is [] {
          continue
        }
        let mut has_labels = false
        for attr in found {
          match @attr.name_of(attr) {
            Some("p8s.labels") => {
              ignore(labels_spec.bind(attr))
              has_labels = true
              label_impls.push(gen_labels_impl(name, fields, at(attr, file)))
            }
            Some("p8s.metric") => {
              let (mname, decl_line, reg_line) = gen_typed_metric(
                attr, name, public, file,
              )
              if !seen.insert_and_check(mname) {
                fail(
                  "\{at(attr, file)}: the metric `\{mname}` is declared twice",
                )
              }
              holders.push(decl_line)
              reg_lines.push(reg_line)
              any_public = any_public || public
            }
            _ =>
              fail(
                "\{at(attr, file)}: `\{attr.raw}` goes on a free function (struct supports `#p8s.labels` and `#p8s.metric`)",
              )
          }
        }
        if !has_labels {
          fail(
            "\{at(found[0], file)}: struct `\{name}` with `#p8s.metric` requires `#p8s.labels`",
          )
        }
      }
      Enum(attrs~, file~, ..) =>
        if @attr.under(attrs, "p8s") is [first, ..] {
          fail("\{at(first, file)}: `#p8s.*` goes on a free function or struct")
        }
      Other(..) => ()
    }
  }
  if wrappers is [] && label_impls is [] && holders is [] {
    return @quote.items("").render()
  }
  let parts = [..label_impls, ..holders]
  if reg_lines is [_, ..] {
    let vis = if any_public { "pub " } else { "" }
    parts.push(
      (
        $|\{vis}fn register_metrics(registry : @moonp8s.Registry) -> Unit raise @metric.Refused {
        $|  \{reg_lines.join("\n  ")}
        $|}
      ),
    )
  }
  for w in wrappers {
    parts.push(w)
  }
  @quote.items(parts.join("\n\n")).render()
}
