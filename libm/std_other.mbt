// Fallbacks for `std_native.mbt` on non-native targets (not bit-exact with
// upstream).

///|
/// `f64::sin`.
pub fn f64_sin(x : Double) -> Double {
  @math.sin(x)
}

///|
/// `f64::cos`.
pub fn f64_cos(x : Double) -> Double {
  @math.cos(x)
}

///|
/// `f64::tan`.
pub fn f64_tan(x : Double) -> Double {
  @math.tan(x)
}

///|
/// `f64::acos`.
pub fn f64_acos(x : Double) -> Double {
  @math.acos(x)
}

///|
/// `f64::atan2`.
pub fn f64_atan2(y : Double, x : Double) -> Double {
  @math.atan2(y, x)
}

///|
/// `f64::powf`.
pub fn f64_powf(x : Double, y : Double) -> Double {
  @math.pow(x, y)
}

///|
/// `f64::ln`.
pub fn f64_ln(x : Double) -> Double {
  @math.ln(x)
}

///|
/// `f64::log2`.
pub fn f64_log2(x : Double) -> Double {
  @math.log2(x)
}

///|
/// `f64::hypot`.
pub fn f64_hypot(x : Double, y : Double) -> Double {
  @math.hypot(x, y)
}

///|
/// `f64 % f64`.
pub fn f64_rem(x : Double, y : Double) -> Double {
  x % y
}

///|
/// `f64::mul_add`; not fused on non-native targets.
pub fn f64_mul_add(a : Double, b : Double, c : Double) -> Double {
  a * b + c
}

///|
/// The `sin` part of `f64::sin_cos`.
pub fn f64_sincos_sin(x : Double) -> Double {
  @math.sin(x)
}

///|
/// The `cos` part of `f64::sin_cos`.
pub fn f64_sincos_cos(x : Double) -> Double {
  @math.cos(x)
}

///|
/// `f32::floor`.
pub fn f32_floor(x : Float) -> Float {
  x.floor()
}

///|
/// `f32::ceil`.
pub fn f32_ceil(x : Float) -> Float {
  x.ceil()
}

///|
/// `f32::trunc`.
pub fn f32_trunc(x : Float) -> Float {
  x.trunc()
}

///|
/// `f32::round` (half away from zero).
pub fn f32_round(x : Float) -> Float {
  let t = x.trunc()
  if (x - t).abs() >= 0.5 {
    t + (if x < 0 { -1.0 } else { 1.0 })
  } else {
    t
  }
}

///|
/// Round half to even (`f32::round_ties_even`).
pub fn f32_round_ties_even(x : Float) -> Float {
  let f = x.floor()
  let d = x - f
  if d > 0.5 {
    f + 1.0
  } else if d < 0.5 {
    f
  } else if (f * 0.5).floor() == f * 0.5 {
    f
  } else {
    f + 1.0
  }
}

///|
/// `f32::sin`.
pub fn f32_sin(x : Float) -> Float {
  Float::from_double(@math.sin(x.to_double()))
}

///|
/// `f32::cos`.
pub fn f32_cos(x : Float) -> Float {
  Float::from_double(@math.cos(x.to_double()))
}

///|
/// `f32::tan`.
pub fn f32_tan(x : Float) -> Float {
  Float::from_double(@math.tan(x.to_double()))
}

///|
/// `f32::acos`.
pub fn f32_acos(x : Float) -> Float {
  Float::from_double(@math.acos(x.to_double()))
}

///|
/// `f32::atan2`.
pub fn f32_atan2(y : Float, x : Float) -> Float {
  Float::from_double(@math.atan2(y.to_double(), x.to_double()))
}

///|
/// `f32::powf`: a `Double` power, rounded.
pub fn f32_powf(x : Float, y : Float) -> Float {
  Float::from_double(@math.pow(x.to_double(), y.to_double()))
}

///|
/// `f32::mul_add`, computed in `Double`.
pub fn f32_mul_add(x : Float, y : Float, z : Float) -> Float {
  Float::from_double(x.to_double() * y.to_double() + z.to_double())
}

///|
/// `f32 % f32`.
pub fn f32_rem(x : Float, y : Float) -> Float {
  let xd = x.to_double()
  let yd = y.to_double()
  Float::from_double(xd - (xd / yd).trunc() * yd)
}

///|
/// The `sin` part of `f32::sin_cos`.
pub fn f32_sincos_sin(x : Float) -> Float {
  f32_sin(x)
}

///|
/// The `cos` part of `f32::sin_cos`.
pub fn f32_sincos_cos(x : Float) -> Float {
  f32_cos(x)
}
