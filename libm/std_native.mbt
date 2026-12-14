// The C math library functions that Rust's float methods call on native
// targets, for bit-identical results with upstream where the core `@math`
// implementations differ in the last place. Each is named after the Rust
// method it stands for; `std_other.mbt` has the non-native fallbacks.
//
// `f64::cbrt` is not among them: Rust links its own on Linux, see
// `f64_cbrt` (`f64_native.mbt`).

///|
/// `f64::sin`.
pub extern "C" fn f64_sin(x : Double) -> Double = "sin"

///|
/// `f64::cos`.
pub extern "C" fn f64_cos(x : Double) -> Double = "cos"

///|
/// `f64::tan`.
pub extern "C" fn f64_tan(x : Double) -> Double = "tan"

///|
/// `f64::acos`.
pub extern "C" fn f64_acos(x : Double) -> Double = "acos"

///|
/// `f64::atan2`.
pub extern "C" fn f64_atan2(y : Double, x : Double) -> Double = "atan2"

///|
/// `f64::powf`.
pub extern "C" fn f64_powf(x : Double, y : Double) -> Double = "pow"

///|
/// `f64::ln`.
pub extern "C" fn f64_ln(x : Double) -> Double = "log"

///|
/// `f64::log2`.
pub extern "C" fn f64_log2(x : Double) -> Double = "log2"

///|
/// `f64::hypot`.
pub extern "C" fn f64_hypot(x : Double, y : Double) -> Double = "hypot"

///|
/// `f64 % f64`.
pub extern "C" fn f64_rem(x : Double, y : Double) -> Double = "fmod"

///|
/// `f64::mul_add` (a fused multiply-add with a single rounding).
pub extern "C" fn f64_mul_add(a : Double, b : Double, c : Double) -> Double = "fma"

///|
/// The `sin` part of `f64::sin_cos`, or of `x.sin()` next to `x.cos()`
/// (merged by LLVM into one `sincos` call; see `sincos_stub.c`).
pub extern "C" fn f64_sincos_sin(x : Double) -> Double = "typst_libm_sincos_sin"

///|
/// The `cos` part of `f64::sin_cos` (see `f64_sincos_sin`).
pub extern "C" fn f64_sincos_cos(x : Double) -> Double = "typst_libm_sincos_cos"

///|
/// `f32::floor` (exact; clang compiles it to one instruction, while the core
/// helper is a call). Unlike the core helper it quiets a signaling NaN.
pub extern "C" fn f32_floor(x : Float) -> Float = "floorf"

///|
/// `f32::ceil`.
pub extern "C" fn f32_ceil(x : Float) -> Float = "ceilf"

///|
/// `f32::trunc`.
pub extern "C" fn f32_trunc(x : Float) -> Float = "truncf"

///|
/// `f32::round` (half away from zero).
pub extern "C" fn f32_round(x : Float) -> Float = "roundf"

///|
/// Round half to even (`f32::round_ties_even`, NEON `vrndnq_f32`).
pub extern "C" fn f32_round_ties_even(x : Float) -> Float = "rintf"

///|
/// `f32::sin`.
pub extern "C" fn f32_sin(x : Float) -> Float = "sinf"

///|
/// `f32::cos`.
pub extern "C" fn f32_cos(x : Float) -> Float = "cosf"

///|
/// `f32::tan`.
pub extern "C" fn f32_tan(x : Float) -> Float = "tanf"

///|
/// `f32::acos`.
pub extern "C" fn f32_acos(x : Float) -> Float = "acosf"

///|
/// `f32::atan2`.
pub extern "C" fn f32_atan2(y : Float, x : Float) -> Float = "atan2f"

///|
/// `f32::powf`.
pub extern "C" fn f32_powf(x : Float, y : Float) -> Float = "powf"

///|
/// `f32::mul_add` / NEON `vfmaq_f32` (fused multiply-add).
pub extern "C" fn f32_mul_add(x : Float, y : Float, z : Float) -> Float = "fmaf"

///|
/// `f32 % f32`.
pub extern "C" fn f32_rem(x : Float, y : Float) -> Float = "fmodf"

///|
/// The `sin` part of `f32::sin_cos`, or of `x.sin()` next to `x.cos()` (as
/// in tiny-skia's `Transform::from_rotate`; see `sincos_stub.c`).
pub extern "C" fn f32_sincos_sin(x : Float) -> Float = "typst_libm_sincosf_sin"

///|
/// The `cos` part of `f32::sin_cos` (see `f32_sincos_sin`).
pub extern "C" fn f32_sincos_cos(x : Float) -> Float = "typst_libm_sincosf_cos"
