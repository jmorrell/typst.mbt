// Number helpers that reproduce Rust `std` behavior exactly (Typst's reprs
// and messages are built from these). The float formatting lives in
// `internal/rust_fmt`, shared with the ported crates.

///|
pub using @rust_fmt {
  rust_display_f32,
  rust_display_f64,
  rust_debug_f64,
  rust_fixed_f64,
}

///|
/// Rust's `f64::round`: round half away from zero.
pub fn rust_round(x : Double) -> Double {
  if x.is_nan() || x.is_inf() {
    return x
  }
  let t = x.trunc()
  let diff = (x - t).abs()
  if diff >= 0.5 {
    t + (if x < 0.0 { -1.0 } else { 1.0 })
  } else {
    t
  }
}

///|
/// `libm::exp10` of an integer (`round_with_precision`; exact for
/// `|n| < 16`, `libm::pow(10.0, n)` beyond).
pub fn exp10(n : Int32) -> Double {
  @libm.exp10(n.to_double())
}

///|
/// Port of `typst_utils::round_with_precision`.
pub fn round_with_precision(value : Double, precision : Int32) -> Double {
  if value.is_inf() ||
    value.is_nan() ||
    (precision >= 0 && value.abs() >= 9007199254740992.0) ||
    precision >= 15 {
    return value
  }
  if precision < -308 {
    return value * 0.0
  }
  if precision > 0 {
    let offset = exp10(precision)
    rust_round(value * offset) / offset
  } else {
    let offset = exp10(-precision)
    rust_round(value / offset) * offset
  }
}
