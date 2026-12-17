// 128-bit integer parsing and float conversion for YAML scalars (matching
// serde_yaml's `{u64,i64,u128,i128}::from_str_radix` and Typst's `IntoValue`).

///|
/// Rust's `char::to_digit` for ASCII code units.
fn ascii_to_digit(c : Int32, radix : Int32) -> Int32? {
  let d = if c >= '0' && c <= '9' {
    c - '0'
  } else if c >= 'a' && c <= 'z' {
    c - 'a' + 10
  } else if c >= 'A' && c <= 'Z' {
    c - 'A' + 10
  } else {
    return None
  }
  if d < radix {
    Some(d)
  } else {
    None
  }
}

///|
/// A parsed integer: sign and 128-bit magnitude `hi * 2^64 + lo`.
priv struct Wide {
  negative : Bool
  hi : UInt64
  lo : UInt64
}

///|
/// Parses a non-empty sequence of `radix` digits into a 128-bit unsigned
/// magnitude paired with `negative`, returning `None` on invalid digits or
/// overflow beyond 128 bits.
fn parse_wide(s : StringView, radix : Int32, negative : Bool) -> Wide? {
  if s.is_empty() {
    return None
  }
  let r = radix.to_uint64()
  let mut hi = 0UL
  let mut lo = 0UL
  for i in 0..<s.length() {
    guard ascii_to_digit(s.code_unit_at(i).to_int(), radix) is Some(d) else {
      return None
    }
    // (hi, lo) = (hi, lo) * r + d, failing on overflow beyond 128 bits.
    let lo_lo = (lo & 0xFFFF_FFFFUL) * r
    let lo_hi = (lo >> 32) * r + (lo_lo >> 32)
    let new_lo = (lo_hi << 32) | (lo_lo & 0xFFFF_FFFFUL)
    let carry = lo_hi >> 32
    if hi > 0xFFFF_FFFF_FFFF_FFFFUL / r {
      return None
    }
    let hi_mul = hi * r
    if hi_mul > 0xFFFF_FFFF_FFFF_FFFFUL - carry {
      return None
    }
    hi = hi_mul + carry
    lo = new_lo + d.to_uint64()
    if lo < new_lo {
      if hi == 0xFFFF_FFFF_FFFF_FFFFUL {
        return None
      }
      hi = hi + 1
    }
  }
  Some({ negative, hi, lo, })
}

///|
/// `value as f64` for a 128-bit integer (round to nearest, ties to even),
/// followed by Typst's `IntoValue` for `u128`/`i128` (an `Int` if the value
/// fits into `i64`).
fn Wide::into_data(self : Wide) -> @serde.Data {
  if self.hi == 0 {
    if !self.negative && self.lo <= 0x7FFF_FFFF_FFFF_FFFFUL {
      return Int(self.lo.reinterpret_as_int64())
    }
    if self.negative && self.lo <= 0x8000_0000_0000_0000UL {
      return Int((0UL - self.lo).reinterpret_as_int64())
    }
  }
  let magnitude = if self.hi == 0 {
    self.lo.to_double()
  } else {
    // Keep the top 64 bits and fold the rest into a sticky bit, which gives
    // the same rounding to 53 bits.
    let lz = self.hi.clz()
    let shift = 64 - lz
    let top = if lz == 0 {
      self.hi
    } else {
      (self.hi << lz) | (self.lo >> shift)
    }
    let rest = if lz == 0 { self.lo } else { self.lo << (64 - shift) }
    let top = if rest != 0 { top | 1 } else { top }
    let mut f = top.to_double()
    for _ in 0..<shift {
      f = f * 2.0
    }
    f
  }
  Float(if self.negative { -magnitude } else { magnitude })
}
