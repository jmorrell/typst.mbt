// The C math wrappers this package used to export, kept for compatibility:
// they moved to `libm` (`libm/std_native.mbt`).

///|
#deprecated("use `@libm.f32_floor`")
pub fn floorf(x : Float) -> Float {
  @libm.f32_floor(x)
}

///|
#deprecated("use `@libm.f32_ceil`")
pub fn ceilf(x : Float) -> Float {
  @libm.f32_ceil(x)
}

///|
#deprecated("use `@libm.f32_trunc`")
pub fn truncf(x : Float) -> Float {
  @libm.f32_trunc(x)
}

///|
#deprecated("use `@libm.f32_round`")
pub fn roundf(x : Float) -> Float {
  @libm.f32_round(x)
}

///|
#deprecated("use `@libm.f32_round_ties_even`")
pub fn rintf(x : Float) -> Float {
  @libm.f32_round_ties_even(x)
}

///|
#deprecated("use `@libm.f32_sin`")
pub fn sinf(x : Float) -> Float {
  @libm.f32_sin(x)
}

///|
#deprecated("use `@libm.f32_cos`")
pub fn cosf(x : Float) -> Float {
  @libm.f32_cos(x)
}

///|
#deprecated("use `@libm.f32_tan`")
pub fn tanf(x : Float) -> Float {
  @libm.f32_tan(x)
}

///|
#deprecated("use `@libm.f32_acos`")
pub fn acosf(x : Float) -> Float {
  @libm.f32_acos(x)
}

///|
#deprecated("use `@libm.f32_atan2`")
pub fn atan2f(y : Float, x : Float) -> Float {
  @libm.f32_atan2(y, x)
}

///|
#deprecated("use `@libm.f32_powf`")
pub fn powf(x : Float, y : Float) -> Float {
  @libm.f32_powf(x, y)
}

///|
#deprecated("use `@libm.f32_mul_add`")
pub fn fmaf(x : Float, y : Float, z : Float) -> Float {
  @libm.f32_mul_add(x, y, z)
}

///|
#deprecated("use `@libm.f32_rem`")
pub fn fmodf(x : Float, y : Float) -> Float {
  @libm.f32_rem(x, y)
}
