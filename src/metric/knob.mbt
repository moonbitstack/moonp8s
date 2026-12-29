// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a family does when a new label combination would exceed `max_series`.
#derive(Eq, Debug)
pub(all) enum CardinalityAction {
  Overflow
  Refuse
  Evict
}

///|
/// Hard cardinality guard for a `Family` or `TypedFamily`.
#derive(Eq, Debug)
pub(all) struct CardinalityPolicy {
  max_series : Int32
  action : CardinalityAction
  overflow_label : String
  idle_ttl : Double
}

///|
pub let default_cardinality : CardinalityPolicy = {
  max_series: 0,
  action: Overflow,
  overflow_label: "_overflow",
  idle_ttl: 0.0,
}

///|
pub fn CardinalityPolicy::new(
  max_series~ : Int32 = 0,
  action~ : CardinalityAction = Overflow,
  overflow_label~ : String = "_overflow",
  idle_ttl~ : Double = 0.0,
) -> CardinalityPolicy {
  { max_series, action, overflow_label, idle_ttl, }
}

///|
pub impl @moonknob.Mergeable for CardinalityPolicy with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  {
    max_series: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "max_series"),
      self.max_series,
      Some(other.max_series),
    ),
    action: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "action"),
      self.action,
      Some(other.action),
    ),
    overflow_label: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "overflow_label"),
      self.overflow_label,
      Some(other.overflow_label),
    ),
    idle_ttl: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "idle_ttl"),
      self.idle_ttl,
      Some(other.idle_ttl),
    ),
  }
}

///|
/// Three-layer (`Preset < Config < Flat`) merge for `CardinalityPolicy`.
#callsite(autofill(loc))
pub fn CardinalityPolicy::resolve(
  base? : CardinalityPolicy,
  max_series? : Int32,
  action? : CardinalityAction,
  overflow_label? : String,
  idle_ttl? : Double,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
  clash~ : @moonknob.OnClash[CardinalityPolicy] = @moonknob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> CardinalityPolicy {
  let m = @moonknob.Merge::new(wins)
  let b = base.unwrap_or(default_cardinality)
  let merged : CardinalityPolicy = {
    max_series: m.pick("max_series", b.max_series, max_series),
    action: m.pick("action", b.action, action),
    overflow_label: m.pick("overflow_label", b.overflow_label, overflow_label),
    idle_ttl: m.pick("idle_ttl", b.idle_ttl, idle_ttl),
  }
  m.settle(clash, b, merged, "CardinalityPolicy", loc~)
}

///|
pub impl @moonknob.Mergeable for Native with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  {
    factor: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "factor"),
      self.factor,
      Some(other.factor),
    ),
    zero_threshold: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "zero_threshold"),
      self.zero_threshold,
      Some(other.zero_threshold),
    ),
    max_buckets: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "max_buckets"),
      self.max_buckets,
      Some(other.max_buckets),
    ),
    min_reset: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "min_reset"),
      self.min_reset,
      Some(other.min_reset),
    ),
    max_zero_threshold: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "max_zero_threshold"),
      self.max_zero_threshold,
      Some(other.max_zero_threshold),
    ),
    max_exemplars: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "max_exemplars"),
      self.max_exemplars,
      Some(other.max_exemplars),
    ),
    exemplar_ttl: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "exemplar_ttl"),
      self.exemplar_ttl,
      Some(other.exemplar_ttl),
    ),
  }
}

///|
/// Three-layer (`Preset < Config < Flat`) merge for `Native` histogram settings.
#callsite(autofill(loc))
pub fn Native::resolve(
  base? : Native,
  factor? : Double,
  zero_threshold? : Double,
  max_buckets? : Int32,
  min_reset? : Double,
  max_zero_threshold? : Double,
  max_exemplars? : Int32,
  exemplar_ttl? : Double,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
  clash~ : @moonknob.OnClash[Native] = @moonknob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> Native {
  let m = @moonknob.Merge::new(wins)
  let b = base.unwrap_or(native)
  let merged : Native = {
    factor: m.pick("factor", b.factor, factor),
    zero_threshold: m.pick("zero_threshold", b.zero_threshold, zero_threshold),
    max_buckets: m.pick("max_buckets", b.max_buckets, max_buckets),
    min_reset: m.pick("min_reset", b.min_reset, min_reset),
    max_zero_threshold: m.pick(
      "max_zero_threshold",
      b.max_zero_threshold,
      max_zero_threshold,
    ),
    max_exemplars: m.pick("max_exemplars", b.max_exemplars, max_exemplars),
    exemplar_ttl: m.pick("exemplar_ttl", b.exemplar_ttl, exemplar_ttl),
  }
  m.settle(clash, b, merged, "Native", loc~)
}

///|
/// Unified three-layer observability configuration for `moonp8s`.
#derive(Eq, Debug)
pub(all) struct P8sConfig {
  default_buckets : Array[Double]
  native_config : Native?
  cardinality : CardinalityPolicy
  max_expose_bytes : Int32
  summary_max_age : Double
  summary_age_buckets : Int32
}

///|
pub let default_config : P8sConfig = {
  default_buckets: [
    0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1.0, 2.5, 5.0, 7.5, 10.0,
  ],
  native_config: None,
  cardinality: default_cardinality,
  max_expose_bytes: 0,
  summary_max_age: 0.0,
  summary_age_buckets: 5,
}

///|
pub fn P8sConfig::new(
  default_buckets~ : Array[Double] = default_config.default_buckets,
  native_config? : Native,
  cardinality~ : CardinalityPolicy = default_cardinality,
  max_expose_bytes~ : Int32 = 0,
  summary_max_age~ : Double = 0.0,
  summary_age_buckets~ : Int32 = 5,
) -> P8sConfig {
  {
    default_buckets,
    native_config,
    cardinality,
    max_expose_bytes,
    summary_max_age,
    summary_age_buckets,
  }
}

///|
pub impl @moonknob.Mergeable for P8sConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  {
    default_buckets: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "default_buckets"),
      self.default_buckets,
      Some(other.default_buckets),
    ),
    native_config: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "native_config"),
      self.native_config,
      Some(other.native_config),
    ),
    cardinality: @moonknob.Mergeable::merge_into(
      self.cardinality,
      other.cardinality,
      merge,
      @moonknob.Merge::scoped_name(prefix, "cardinality"),
    ),
    max_expose_bytes: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "max_expose_bytes"),
      self.max_expose_bytes,
      Some(other.max_expose_bytes),
    ),
    summary_max_age: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "summary_max_age"),
      self.summary_max_age,
      Some(other.summary_max_age),
    ),
    summary_age_buckets: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "summary_age_buckets"),
      self.summary_age_buckets,
      Some(other.summary_age_buckets),
    ),
  }
}

///|
/// Three-layer (`Preset < Config < Flat`) resolution for `P8sConfig`.
#callsite(autofill(loc))
pub fn P8sConfig::resolve(
  base? : P8sConfig,
  default_buckets? : Array[Double],
  native_config? : Native?,
  cardinality? : CardinalityPolicy,
  max_expose_bytes? : Int32,
  summary_max_age? : Double,
  summary_age_buckets? : Int32,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
  clash~ : @moonknob.OnClash[P8sConfig] = @moonknob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> P8sConfig {
  let m = @moonknob.Merge::new(wins)
  let b = base.unwrap_or(default_config)
  let merged : P8sConfig = {
    default_buckets: m.pick(
      "default_buckets",
      b.default_buckets,
      default_buckets,
    ),
    native_config: m.pick("native_config", b.native_config, native_config),
    cardinality: m.pick("cardinality", b.cardinality, cardinality),
    max_expose_bytes: m.pick(
      "max_expose_bytes",
      b.max_expose_bytes,
      max_expose_bytes,
    ),
    summary_max_age: m.pick(
      "summary_max_age",
      b.summary_max_age,
      summary_max_age,
    ),
    summary_age_buckets: m.pick(
      "summary_age_buckets",
      b.summary_age_buckets,
      summary_age_buckets,
    ),
  }
  m.settle(clash, b, merged, "P8sConfig", loc~)
}

///|
/// Map a `Refused` error to `@moonward.ErrorClass`.
pub fn Refused::error_class(self : Refused) -> @moonward.ErrorClass {
  let msg = self.message()
  if msg.contains("limit exceeded") || msg.contains("cardinality") {
    @moonward.ErrorClass::Exceeded
  } else {
    @moonward.ErrorClass::Refused
  }
}

///|
pub impl @moonward.ErrorClassified for Refused with fn error_class(self) {
  Refused::error_class(self)
}
