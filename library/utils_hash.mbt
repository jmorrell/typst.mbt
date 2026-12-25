// Port of `typst-utils/src/hash.rs` (`hash128`) and the `siphasher` crate's
// `SipHasher13` with 128-bit output, which upstream uses for all
// identity-relevant hashes (locations, convergence checks, query caches).
//
// MoonBit's builtin `Hash` produces 32-bit hashes with a process-specific
// hasher, so it is not usable for stable identities. Instead, types that take
// part in identity hashing implement [Fingerprint], a structural hash that
// follows what upstream's `Hash` impls feed into the hasher. The resulting
// numbers are not identical to Rust's (payload encodings differ), but they are
// deterministic and collision-resistant.

///|
/// An unsigned 128-bit integer (upstream `u128`), used for hashes.
///
/// A value type: every [hash128] gives one, and they are the keys of the
/// memoization tables.
#derive(Eq, Compare, Default, Debug)
#valtype
pub(all) struct U128 {
  /// The upper 64 bits.
  hi : UInt64
  /// The lower 64 bits.
  lo : UInt64
}

///|
pub impl Hash for U128 with fn hash_combine(self, hasher) {
  hasher.combine(self.hi)
  hasher.combine(self.lo)
}

///|
/// The hash of a key of a map (not the default, which allocates a `Hasher`
/// for every lookup): the number is a hash already, or small, so its halves
/// folded together will do. Nothing may depend on the value: core's hashes
/// are seeded per process on native.
pub impl Hash for U128 with fn hash(self) {
  let folded = self.lo ^ self.hi
  (folded ^ (folded >> 32)).to_int()
}

///|
pub extend U128 with Default::{default}

///|
/// Create a 128-bit integer from a 64-bit one.
pub fn U128::from_u64(lo : UInt64) -> U128 {
  { hi: 0, lo, }
}

///|
/// Zero.
pub let u128_zero : U128 = { hi: 0, lo: 0, }

///|
pub impl Show for U128 with fn output(self, logger) {
  logger.write_string("0x")
  let hex = (v : UInt64) => {
    let digits = "0123456789abcdef"
    let buf = StringBuilder()
    for i = 15; i >= 0; i = i - 1 {
      let nibble = ((v >> (i * 4)) & 0xf).to_int()
      buf.write_char(digits.unsafe_get(nibble).unsafe_to_char())
    }
    buf.to_string()
  }
  logger.write_string(hex(self.hi))
  logger.write_string(hex(self.lo))
}

///|
/// A SipHash-1-3 hasher with 128-bit output and zero keys (upstream
/// `siphasher::sip128::SipHasher13::new()`).
pub struct SipHasher128 {
  priv mut v0 : UInt64
  priv mut v1 : UInt64
  priv mut v2 : UInt64
  priv mut v3 : UInt64
  /// Unprocessed bytes (little endian, `ntail` of them).
  priv mut tail : UInt64
  priv mut ntail : Int32
  /// Total number of bytes written.
  priv mut length : UInt64
}

///|
/// Create a new hasher.
pub fn SipHasher128::new() -> SipHasher128 {
  {
    v0: 0x736f6d6570736575UL,
    // The 128-bit variant xors `0xee` into `v1`.
    v1: 0x646f72616e646f6dUL ^ 0xeeUL,
    v2: 0x6c7967656e657261UL,
    v3: 0x7465646279746573UL,
    tail: 0,
    ntail: 0,
    length: 0,
  }
}

///|
/// Make the hasher what [SipHasher128::new] gives.
fn SipHasher128::reset(self : SipHasher128) -> Unit {
  self.v0 = 0x736f6d6570736575UL
  self.v1 = 0x646f72616e646f6dUL ^ 0xeeUL
  self.v2 = 0x6c7967656e657261UL
  self.v3 = 0x7465646279746573UL
  self.tail = 0
  self.ntail = 0
  self.length = 0
}

///|
/// Write a single byte.
pub fn SipHasher128::write_u8(self : SipHasher128, b : Byte) -> Unit {
  let ntail = self.ntail
  self.length += 1
  let v = b.to_int().reinterpret_as_uint().to_uint64()
  let word = self.tail | (v << (8 * ntail))
  if ntail < 7 {
    self.tail = word
    self.ntail = ntail + 1
  } else {
    let mut v0 = self.v0
    let mut v1 = self.v1
    let mut v2 = self.v2
    let mut v3 = self.v3 ^ word
    v0 = v0 + v1
    v1 = (v1 << 13) | (v1 >> 51)
    v1 = v1 ^ v0
    v0 = (v0 << 32) | (v0 >> 32)
    v2 = v2 + v3
    v3 = (v3 << 16) | (v3 >> 48)
    v3 = v3 ^ v2
    v0 = v0 + v3
    v3 = (v3 << 21) | (v3 >> 43)
    v3 = v3 ^ v0
    v2 = v2 + v1
    v1 = (v1 << 17) | (v1 >> 47)
    v1 = v1 ^ v2
    v2 = (v2 << 32) | (v2 >> 32)
    self.v0 = v0 ^ word
    self.v1 = v1
    self.v2 = v2
    self.v3 = v3
    self.tail = 0
    self.ntail = 0
  }
}

///|
/// Write a 64-bit integer (little endian, like Rust's `write_u64`).
pub fn SipHasher128::write_u64(self : SipHasher128, v : UInt64) -> Unit {
  let n = self.ntail
  let word = if n == 0 {
    v
  } else {
    // Merge into the unaligned tail.
    let w = self.tail | (v << (8 * n))
    self.tail = v >> (64 - 8 * n)
    w
  }
  self.length += 8
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ word
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  self.v0 = v0 ^ word
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
}

///|
/// Write bytes.
///
/// What a call of `write_u8` per byte does, a word at a time where the
/// bytes fill whole words (image and font data is hashed here).
pub fn SipHasher128::write_bytes(
  self : SipHasher128,
  bytes : BytesView,
) -> Unit {
  let data = bytes.data()
  let start = bytes.start_offset()
  let n = bytes.length()
  if n == 0 {
    return
  }
  // Keep state in locals across the whole buffer to avoid GC struct
  // field reads/writes in the compression loop.
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3
  let mut tail = self.tail
  let mut ntail = self.ntail
  let mut i = 0
  // Until the pending word is full.
  while i < n && ntail != 0 {
    let b = data.unsafe_get(start + i).to_int().reinterpret_as_uint().to_uint64()
    tail = tail | (b << (8 * ntail))
    ntail += 1
    if ntail == 8 {
      v3 = v3 ^ tail
      v0 = v0 + v1
      v1 = (v1 << 13) | (v1 >> 51)
      v1 = v1 ^ v0
      v0 = (v0 << 32) | (v0 >> 32)
      v2 = v2 + v3
      v3 = (v3 << 16) | (v3 >> 48)
      v3 = v3 ^ v2
      v0 = v0 + v3
      v3 = (v3 << 21) | (v3 >> 43)
      v3 = v3 ^ v0
      v2 = v2 + v1
      v1 = (v1 << 17) | (v1 >> 47)
      v1 = v1 ^ v2
      v2 = (v2 << 32) | (v2 >> 32)
      v0 = v0 ^ tail
      tail = 0
      ntail = 0
    }
    i += 1
  }
  // Whole words (little endian).
  let limit = n - 8
  while i <= limit {
    let p = start + i
    let lo = data.unsafe_get(p).to_int() |
      (data.unsafe_get(p + 1).to_int() << 8) |
      (data.unsafe_get(p + 2).to_int() << 16) |
      (data.unsafe_get(p + 3).to_int() << 24)
    let hi = data.unsafe_get(p + 4).to_int() |
      (data.unsafe_get(p + 5).to_int() << 8) |
      (data.unsafe_get(p + 6).to_int() << 16) |
      (data.unsafe_get(p + 7).to_int() << 24)
    let m = lo.reinterpret_as_uint().to_uint64() |
      (hi.reinterpret_as_uint().to_uint64() << 32)
    v3 = v3 ^ m
    v0 = v0 + v1
    v1 = (v1 << 13) | (v1 >> 51)
    v1 = v1 ^ v0
    v0 = (v0 << 32) | (v0 >> 32)
    v2 = v2 + v3
    v3 = (v3 << 16) | (v3 >> 48)
    v3 = v3 ^ v2
    v0 = v0 + v3
    v3 = (v3 << 21) | (v3 >> 43)
    v3 = v3 ^ v0
    v2 = v2 + v1
    v1 = (v1 << 17) | (v1 >> 47)
    v1 = v1 ^ v2
    v2 = (v2 << 32) | (v2 >> 32)
    v0 = v0 ^ m
    i += 8
  }
  // The rest (at most 7 bytes; ntail is 0 whenever i < n here).
  while i < n {
    let b = data.unsafe_get(start + i).to_int().reinterpret_as_uint().to_uint64()
    tail = tail | (b << (8 * ntail))
    ntail += 1
    i += 1
  }
  self.v0 = v0
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
  self.tail = tail
  self.ntail = ntail
  self.length += n.reinterpret_as_uint().to_uint64()
}

///|
/// Write a 32-bit integer (inlined `write_short(..., 4)`).
pub fn SipHasher128::write_u32(self : SipHasher128, v : UInt32) -> Unit {
  let v64 = v.to_uint64()
  let ntail = self.ntail
  self.length += 4
  let word = self.tail | (v64 << (8 * ntail))
  if ntail < 4 {
    self.tail = word
    self.ntail = ntail + 4
  } else {
    let mut v0 = self.v0
    let mut v1 = self.v1
    let mut v2 = self.v2
    let mut v3 = self.v3 ^ word
    v0 = v0 + v1
    v1 = (v1 << 13) | (v1 >> 51)
    v1 = v1 ^ v0
    v0 = (v0 << 32) | (v0 >> 32)
    v2 = v2 + v3
    v3 = (v3 << 16) | (v3 >> 48)
    v3 = v3 ^ v2
    v0 = v0 + v3
    v3 = (v3 << 21) | (v3 >> 43)
    v3 = v3 ^ v0
    v2 = v2 + v1
    v1 = (v1 << 17) | (v1 >> 47)
    v1 = v1 ^ v2
    v2 = (v2 << 32) | (v2 >> 32)
    self.v0 = v0 ^ word
    self.v1 = v1
    self.v2 = v2
    self.v3 = v3
    self.tail = v64 >> (8 * (8 - ntail))
    self.ntail = ntail - 4
  }
}

///|
/// Write a 64-bit word followed by a single byte, keeping state in locals.
/// Bit-for-bit identical to `write_u64(a); write_u8(b)`.
fn SipHasher128::write_u64_u8(
  self : SipHasher128,
  a : UInt64,
  b : Byte,
) -> Unit {
  let n = self.ntail
  let mut tail = self.tail
  let w0 = if n == 0 {
    a
  } else {
    let w = tail | (a << (8 * n))
    tail = a >> (64 - 8 * n)
    w
  }
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ w0
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w0
  let bv = b.to_int().reinterpret_as_uint().to_uint64()
  let word = tail | (bv << (8 * n))
  if n < 7 {
    self.v0 = v0
    self.v1 = v1
    self.v2 = v2
    self.v3 = v3
    self.tail = word
    self.ntail = n + 1
  } else {
    v3 = v3 ^ word
    v0 = v0 + v1
    v1 = (v1 << 13) | (v1 >> 51)
    v1 = v1 ^ v0
    v0 = (v0 << 32) | (v0 >> 32)
    v2 = v2 + v3
    v3 = (v3 << 16) | (v3 >> 48)
    v3 = v3 ^ v2
    v0 = v0 + v3
    v3 = (v3 << 21) | (v3 >> 43)
    v3 = v3 ^ v0
    v2 = v2 + v1
    v1 = (v1 << 17) | (v1 >> 47)
    v1 = v1 ^ v2
    v2 = (v2 << 32) | (v2 >> 32)
    self.v0 = v0 ^ word
    self.v1 = v1
    self.v2 = v2
    self.v3 = v3
    self.tail = 0
    self.ntail = 0
  }
  self.length += 9
}

///|
/// Write two 64-bit words keeping state in locals. Bit-for-bit identical to
/// `write_u64(a); write_u64(b)`.
fn SipHasher128::write_u64_pair(
  self : SipHasher128,
  a : UInt64,
  b : UInt64,
) -> Unit {
  let n = self.ntail
  let mut tail = self.tail
  let w0 = if n == 0 {
    a
  } else {
    let w = tail | (a << (8 * n))
    tail = a >> (64 - 8 * n)
    w
  }
  let w1 = if n == 0 {
    b
  } else {
    let w = tail | (b << (8 * n))
    tail = b >> (64 - 8 * n)
    w
  }
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ w0
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w0
  v3 = v3 ^ w1
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  self.v0 = v0 ^ w1
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
  self.tail = tail
  self.length += 16
}

///|
/// Write three 64-bit words keeping state in locals. Bit-for-bit identical to
/// `write_u64(a); write_u64(b); write_u64(c)`.
fn SipHasher128::write_u64_triple(
  self : SipHasher128,
  a : UInt64,
  b : UInt64,
  c : UInt64,
) -> Unit {
  let n = self.ntail
  let mut tail = self.tail
  let w0 = if n == 0 {
    a
  } else {
    let w = tail | (a << (8 * n))
    tail = a >> (64 - 8 * n)
    w
  }
  let w1 = if n == 0 {
    b
  } else {
    let w = tail | (b << (8 * n))
    tail = b >> (64 - 8 * n)
    w
  }
  let w2 = if n == 0 {
    c
  } else {
    let w = tail | (c << (8 * n))
    tail = c >> (64 - 8 * n)
    w
  }
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ w0
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w0
  v3 = v3 ^ w1
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w1
  v3 = v3 ^ w2
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  self.v0 = v0 ^ w2
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
  self.tail = tail
  self.length += 24
}

///|
/// Write four 64-bit words keeping state in locals. Bit-for-bit identical to
/// `write_u64(a); write_u64(b); write_u64(c); write_u64(d)`.
fn SipHasher128::write_u64_quad(
  self : SipHasher128,
  a : UInt64,
  b : UInt64,
  c : UInt64,
  d : UInt64,
) -> Unit {
  let n = self.ntail
  let mut tail = self.tail
  let w0 = if n == 0 {
    a
  } else {
    let w = tail | (a << (8 * n))
    tail = a >> (64 - 8 * n)
    w
  }
  let w1 = if n == 0 {
    b
  } else {
    let w = tail | (b << (8 * n))
    tail = b >> (64 - 8 * n)
    w
  }
  let w2 = if n == 0 {
    c
  } else {
    let w = tail | (c << (8 * n))
    tail = c >> (64 - 8 * n)
    w
  }
  let w3 = if n == 0 {
    d
  } else {
    let w = tail | (d << (8 * n))
    tail = d >> (64 - 8 * n)
    w
  }
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ w0
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w0
  v3 = v3 ^ w1
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w1
  v3 = v3 ^ w2
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w2
  v3 = v3 ^ w3
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  self.v0 = v0 ^ w3
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
  self.tail = tail
  self.length += 32
}

///|
/// Write a `usize` (hashed as `u64`, like upstream on 64-bit platforms).
pub fn SipHasher128::write_usize(self : SipHasher128, v : Int32) -> Unit {
  self.write_u64(v.to_int64().reinterpret_as_uint64())
}

///|
/// Write a signed 64-bit integer.
pub fn SipHasher128::write_i64(self : SipHasher128, v : Int64) -> Unit {
  self.write_u64(v.reinterpret_as_uint64())
}

///|
/// Write a 128-bit integer.
pub fn SipHasher128::write_u128(self : SipHasher128, v : U128) -> Unit {
  let n = self.ntail
  let mut tail = self.tail
  let w0 = if n == 0 {
    v.lo
  } else {
    let w = tail | (v.lo << (8 * n))
    tail = v.lo >> (64 - 8 * n)
    w
  }
  let w1 = if n == 0 {
    v.hi
  } else {
    let w = tail | (v.hi << (8 * n))
    tail = v.hi >> (64 - 8 * n)
    w
  }
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ w0
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ w0
  v3 = v3 ^ w1
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  self.v0 = v0 ^ w1
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
  self.tail = tail
  self.length += 16
}

///|
/// Write a boolean (as one byte).
pub fn SipHasher128::write_bool(self : SipHasher128, v : Bool) -> Unit {
  self.write_u8(if v { b'\x01' } else { b'\x00' })
}

///|
/// Write an enum discriminant (Rust hashes `isize` discriminants).
pub fn SipHasher128::write_discriminant(self : SipHasher128, d : Int32) -> Unit {
  self.write_usize(d)
}

///|
/// Write a float by its bit pattern (upstream hashes `f64::to_bits`), so that
/// `0.0` and `-0.0` differ.
pub fn SipHasher128::write_f64(self : SipHasher128, v : Double) -> Unit {
  self.write_u64(v.reinterpret_as_uint64())
}

///|
/// Write a string: its UTF-8 bytes followed by `0xff` (like Rust's `str`
/// hash).
pub fn SipHasher128::write_str(self : SipHasher128, s : StringView) -> Unit {
  // ASCII, which most hashed strings are (names, keys): the bytes are the
  // code units, collected into words here in locals to avoid GC struct
  // field reads/writes and per-byte calls.
  let len = s.length()
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3
  let mut tail = self.tail
  let mut ntail = self.ntail
  let mut i = 0
  // Align to an 8-byte word boundary if bytes are already pending.
  while i < len && ntail != 0 {
    let unit = s.unsafe_get(i).to_int()
    if unit >= 0x80 {
      break
    }
    tail = tail | (unit.reinterpret_as_uint().to_uint64() << (8 * ntail))
    ntail += 1
    if ntail == 8 {
      v3 = v3 ^ tail
      v0 = v0 + v1
      v1 = (v1 << 13) | (v1 >> 51)
      v1 = v1 ^ v0
      v0 = (v0 << 32) | (v0 >> 32)
      v2 = v2 + v3
      v3 = (v3 << 16) | (v3 >> 48)
      v3 = v3 ^ v2
      v0 = v0 + v3
      v3 = (v3 << 21) | (v3 >> 43)
      v3 = v3 ^ v0
      v2 = v2 + v1
      v1 = (v1 << 17) | (v1 >> 47)
      v1 = v1 ^ v2
      v2 = (v2 << 32) | (v2 >> 32)
      v0 = v0 ^ tail
      tail = 0
      ntail = 0
    }
    i += 1
  }
  // Fast path: 8 ASCII code units packed directly into one word.
  if ntail == 0 {
    let limit = len - 8
    while i <= limit {
      let u0 = s.unsafe_get(i).to_int()
      let u1 = s.unsafe_get(i + 1).to_int()
      let u2 = s.unsafe_get(i + 2).to_int()
      let u3 = s.unsafe_get(i + 3).to_int()
      let u4 = s.unsafe_get(i + 4).to_int()
      let u5 = s.unsafe_get(i + 5).to_int()
      let u6 = s.unsafe_get(i + 6).to_int()
      let u7 = s.unsafe_get(i + 7).to_int()
      if (u0 | u1 | u2 | u3 | u4 | u5 | u6 | u7) >= 0x80 {
        break
      }
      let lo = u0 | (u1 << 8) | (u2 << 16) | (u3 << 24)
      let hi = u4 | (u5 << 8) | (u6 << 16) | (u7 << 24)
      let m = lo.reinterpret_as_uint().to_uint64() |
        (hi.reinterpret_as_uint().to_uint64() << 32)
      v3 = v3 ^ m
      v0 = v0 + v1
      v1 = (v1 << 13) | (v1 >> 51)
      v1 = v1 ^ v0
      v0 = (v0 << 32) | (v0 >> 32)
      v2 = v2 + v3
      v3 = (v3 << 16) | (v3 >> 48)
      v3 = v3 ^ v2
      v0 = v0 + v3
      v3 = (v3 << 21) | (v3 >> 43)
      v3 = v3 ^ v0
      v2 = v2 + v1
      v1 = (v1 << 17) | (v1 >> 47)
      v1 = v1 ^ v2
      v2 = (v2 << 32) | (v2 >> 32)
      v0 = v0 ^ m
      i += 8
    }
  }
  // Remaining ASCII code units before the end or the first non-ASCII unit.
  while i < len {
    let unit = s.unsafe_get(i).to_int()
    if unit >= 0x80 {
      break
    }
    tail = tail | (unit.reinterpret_as_uint().to_uint64() << (8 * ntail))
    ntail += 1
    if ntail == 8 {
      v3 = v3 ^ tail
      v0 = v0 + v1
      v1 = (v1 << 13) | (v1 >> 51)
      v1 = v1 ^ v0
      v0 = (v0 << 32) | (v0 >> 32)
      v2 = v2 + v3
      v3 = (v3 << 16) | (v3 >> 48)
      v3 = v3 ^ v2
      v0 = v0 + v3
      v3 = (v3 << 21) | (v3 >> 43)
      v3 = v3 ^ v0
      v2 = v2 + v1
      v1 = (v1 << 17) | (v1 >> 47)
      v1 = v1 ^ v2
      v2 = (v2 << 32) | (v2 >> 32)
      v0 = v0 ^ tail
      tail = 0
      ntail = 0
    }
    i += 1
  }
  if i == len {
    // Append the `0xff` terminator directly in locals.
    tail = tail | (0xffUL << (8 * ntail))
    ntail += 1
    if ntail == 8 {
      v3 = v3 ^ tail
      v0 = v0 + v1
      v1 = (v1 << 13) | (v1 >> 51)
      v1 = v1 ^ v0
      v0 = (v0 << 32) | (v0 >> 32)
      v2 = v2 + v3
      v3 = (v3 << 16) | (v3 >> 48)
      v3 = v3 ^ v2
      v0 = v0 + v3
      v3 = (v3 << 21) | (v3 >> 43)
      v3 = v3 ^ v0
      v2 = v2 + v1
      v1 = (v1 << 17) | (v1 >> 47)
      v1 = v1 ^ v2
      v2 = (v2 << 32) | (v2 >> 32)
      v0 = v0 ^ tail
      tail = 0
      ntail = 0
    }
    self.v0 = v0
    self.v1 = v1
    self.v2 = v2
    self.v3 = v3
    self.tail = tail
    self.ntail = ntail
    self.length += (len + 1).reinterpret_as_uint().to_uint64()
    return
  }
  self.v0 = v0
  self.v1 = v1
  self.v2 = v2
  self.v3 = v3
  self.tail = tail
  self.ntail = ntail
  self.length += i.reinterpret_as_uint().to_uint64()
  // The rest, from the first character that is not ASCII (a character
  // boundary: everything before it is one code unit per character).
  let s = s.exact_view(start=i)
  for c in s {
    let code = c.to_int()
    if code < 0x80 {
      self.write_u8(code.to_byte())
    } else if code < 0x800 {
      self.write_u8((0xc0 | (code >> 6)).to_byte())
      self.write_u8((0x80 | (code & 0x3f)).to_byte())
    } else if code < 0x10000 {
      self.write_u8((0xe0 | (code >> 12)).to_byte())
      self.write_u8((0x80 | ((code >> 6) & 0x3f)).to_byte())
      self.write_u8((0x80 | (code & 0x3f)).to_byte())
    } else {
      self.write_u8((0xf0 | (code >> 18)).to_byte())
      self.write_u8((0x80 | ((code >> 12) & 0x3f)).to_byte())
      self.write_u8((0x80 | ((code >> 6) & 0x3f)).to_byte())
      self.write_u8((0x80 | (code & 0x3f)).to_byte())
    }
  }
  self.write_u8(b'\xff')
}

///|
/// Finish the hash, returning the 128-bit result. The hasher must not be
/// used afterwards.
pub fn SipHasher128::finish128(self : SipHasher128) -> U128 {
  let b = ((self.length & 0xff) << 56) | self.tail
  let mut v0 = self.v0
  let mut v1 = self.v1
  let mut v2 = self.v2
  let mut v3 = self.v3 ^ b
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  v0 = v0 ^ b
  v2 = v2 ^ 0xee
  // Round 1
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  // Round 2
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  // Round 3
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  let h1 = v0 ^ v1 ^ v2 ^ v3
  v1 = v1 ^ 0xdd
  // Round 1
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  // Round 2
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  // Round 3
  v0 = v0 + v1
  v1 = (v1 << 13) | (v1 >> 51)
  v1 = v1 ^ v0
  v0 = (v0 << 32) | (v0 >> 32)
  v2 = v2 + v3
  v3 = (v3 << 16) | (v3 >> 48)
  v3 = v3 ^ v2
  v0 = v0 + v3
  v3 = (v3 << 21) | (v3 >> 43)
  v3 = v3 ^ v0
  v2 = v2 + v1
  v1 = (v1 << 17) | (v1 >> 47)
  v1 = v1 ^ v2
  v2 = (v2 << 32) | (v2 >> 32)
  let h2 = v0 ^ v1 ^ v2 ^ v3
  // `Hash128::as_u128` puts `h2` into the upper half.
  { hi: h2, lo: h1, }
}

///|
/// A structural, identity-relevant hash (upstream's `Hash` impls as consumed
/// by `typst_utils::hash128`). Implementations feed exactly the information
/// upstream hashes, including enum discriminants, so that e.g. `0` and `0.0`
/// or content with different spans or locations hash differently.
pub(open) trait Fingerprint {
  fn fingerprint(Self, SipHasher128) -> Unit
}

///|
/// Feed a value into the hasher.
pub fn[T : Fingerprint] SipHasher128::write(
  self : SipHasher128,
  value : T,
) -> Unit {
  value.fingerprint(self)
}

///|
/// Flags of the fingerprint being computed (not upstream; see `memo.mbt`):
/// [fingerprint_lossy] if it contains a value whose [Fingerprint] does not
/// capture all of the data that upstream's `Hash` covers (no impl does at
/// the moment; such an impl must call [mark_fingerprint_lossy]),
/// [fingerprint_identity] if it contains a value that compares by identity
/// and that is another value than one with the same fingerprint to what is
/// memoized: host closures, whose fingerprint is a key of the host's and
/// which upstream does not have. Not closures, which compare by their hash
/// like upstream's; not native functions, elements and types, whose
/// fingerprint is the number of their descriptor; and not modules, which
/// compare by identity for `==` and which memoized calls take by their
/// hash, as upstream's do. Equal
/// fingerprints with flags do not prove
/// interchangeable values, and a lossy fingerprint gives elements a
/// location key that upstream would not give them. What the flags of a key
/// mean for its entry is said in one place, [MemoKey] (`memo.mbt`).
let fingerprint_flags : Ref[Int32] = { val: 0, }

///|
/// See [fingerprint_flags].
pub let fingerprint_lossy : Int32 = 1

///|
/// See [fingerprint_flags].
pub let fingerprint_identity : Int32 = 2

///|
/// See [fingerprint_flags]: the fingerprint contains a host closure (a
/// [HostFunc]; it also sets [fingerprint_identity]).
pub let fingerprint_host : Int32 = 4

///|
/// The collector of the host closures visited by fingerprint computations
/// (see [fingerprint_hosts_in]).
let fingerprint_hosts : Ref[Array[HostFunc]?] = { val: None, }

///|
/// Runs `f` (a fingerprint computation) and returns the host closures it
/// visited, in order. Host closures compare by identity, which a
/// fingerprint cannot express: their fingerprint is a key that the host
/// promises to be unique. Where identity matters (the validation of
/// recorded introspector reads), the visited closures are compared too.
pub fn fingerprint_hosts_in(f : () -> Unit) -> Array[HostFunc] {
  let outer = fingerprint_hosts.val
  let hosts = []
  fingerprint_hosts.val = Some(hosts)
  f()
  fingerprint_hosts.val = outer
  hosts
}

///|
/// A collector armed for the next [hash128_output] (the validation of a
/// recorded introspector read sets it around the replay).
let fingerprint_output_hosts : Ref[Array[HostFunc]?] = { val: None, }

///|
/// [hash128] of the result of a replayed introspector read. If a collector
/// is armed, it receives the host closures of this fingerprint and only of
/// this one: fingerprints computed while the result was produced (the
/// argument is evaluated before the call) are not collected.
fn[T : Fingerprint] hash128_output(value : T) -> U128 {
  match fingerprint_output_hosts.val {
    None => hash128(value)
    Some(hosts) => {
      fingerprint_output_hosts.val = None
      let outer = fingerprint_hosts.val
      fingerprint_hosts.val = Some(hosts)
      let hash = hash128(value)
      fingerprint_hosts.val = outer
      hash
    }
  }
}

///|
/// Record that the value being fingerprinted is not fully captured by its
/// fingerprint.
pub fn mark_fingerprint_lossy() -> Unit {
  fingerprint_flags.val = fingerprint_flags.val | fingerprint_lossy
}

///|
/// Record flags for the value being fingerprinted (e.g. from a cache).
pub fn mark_fingerprint_flags(flags : Int32) -> Unit {
  fingerprint_flags.val = fingerprint_flags.val | flags
}

///|
/// Runs `f` and returns the flags of what it fingerprinted (the flags of an
/// enclosing fingerprint computation are kept).
pub fn fingerprint_flags_in(f : () -> Unit) -> Int32 {
  let outer = fingerprint_flags.val
  fingerprint_flags.val = 0
  f()
  let flags = fingerprint_flags.val
  fingerprint_flags.val = outer | flags
  flags
}

///|
/// Runs `f` and returns whether it fingerprinted a lossy value.
pub fn fingerprint_lossy_in(f : () -> Unit) -> Bool {
  (fingerprint_flags_in(f) & fingerprint_lossy) != 0
}

///|
/// Borrow a reset hasher from [spare_hasher], or allocate one if it is
/// currently taken by an enclosing computation.
fn take_hasher() -> SipHasher128 {
  match spare_hasher.val {
    Some(state) => {
      spare_hasher.val = None
      state.reset()
      state
    }
    None => SipHasher128::new()
  }
}

///|
/// Return a finished or reset hasher to [spare_hasher].
fn return_hasher(state : SipHasher128) -> Unit {
  spare_hasher.val = Some(state)
}

///|
/// Calculate a 128-bit SipHash of a value (upstream `typst_utils::hash128`).
pub fn[T : Fingerprint] hash128(value : T) -> U128 {
  // (Upstream's hasher is on the stack. Here it is an object, so the one
  // that the last call put back is taken again. While it is taken it is
  // nobody else's: a call inside `write` makes its own, or takes what a
  // call before it inside the same `write` put back.)
  let state = take_hasher()
  state.write(value)
  let hash = state.finish128()
  return_hasher(state)
  hash
}

///|
/// The hasher that the last [hash128] is done with (not upstream).
let spare_hasher : Ref[SipHasher128?] = Ref(None)

///|
pub impl Fingerprint for Unit with fn fingerprint(_, _) {
  ()
}

///|
pub impl Fingerprint for Bool with fn fingerprint(self, state) {
  state.write_bool(self)
}

///|
pub impl Fingerprint for Int32 with fn fingerprint(self, state) {
  state.write_usize(self)
}

///|
pub impl Fingerprint for Int64 with fn fingerprint(self, state) {
  state.write_i64(self)
}

///|
pub impl Fingerprint for UInt64 with fn fingerprint(self, state) {
  state.write_u64(self)
}

///|
pub impl Fingerprint for UInt32 with fn fingerprint(self, state) {
  state.write_u32(self)
}

///|
pub impl Fingerprint for Double with fn fingerprint(self, state) {
  state.write_f64(self)
}

///|
pub impl Fingerprint for String with fn fingerprint(self, state) {
  state.write_str(self)
}

///|
pub impl Fingerprint for U128 with fn fingerprint(self, state) {
  state.write_u128(self)
}

///|
pub impl[T : Fingerprint] Fingerprint for T? with fn fingerprint(self, state) {
  match self {
    None => state.write_discriminant(0)
    Some(v) => {
      state.write_discriminant(1)
      state.write(v)
    }
  }
}

///|
pub impl[T : Fingerprint, E : Fingerprint] Fingerprint for Result[T, E] with fn fingerprint(
  self,
  state,
) {
  match self {
    Ok(v) => {
      state.write_discriminant(0)
      state.write(v)
    }
    Err(e) => {
      state.write_discriminant(1)
      state.write(e)
    }
  }
}

///|
/// Slices hash their length followed by their items.
pub impl[T : Fingerprint] Fingerprint for Array[T] with fn fingerprint(
  self,
  state,
) {
  state.write_usize(self.length())
  for item in self {
    state.write(item)
  }
}

///|
/// A view of a slice hashes as the slice.
pub impl[T : Fingerprint] Fingerprint for ArrayView[T] with fn fingerprint(
  self,
  state,
) {
  state.write_usize(self.length())
  for item in self {
    state.write(item)
  }
}

///|
pub impl[A : Fingerprint, B : Fingerprint] Fingerprint for (A, B) with fn fingerprint(
  self,
  state,
) {
  state.write(self.0)
  state.write(self.1)
}

///|
pub impl[A : Fingerprint, B : Fingerprint, C : Fingerprint] Fingerprint for (
  A,
  B,
  C,
) with fn fingerprint(self, state) {
  state.write(self.0)
  state.write(self.1)
  state.write(self.2)
}

///|
pub impl[A : Fingerprint, B : Fingerprint, C : Fingerprint, D : Fingerprint] Fingerprint for (
  A,
  B,
  C,
  D,
) with fn fingerprint(self, state) {
  state.write(self.0)
  state.write(self.1)
  state.write(self.2)
  state.write(self.3)
}

///|
/// Hash a value that has no structural [Fingerprint] yet by its repr and its
/// builtin hash. Used for leaf types whose port is in flux (e.g. colors).
pub fn[T : Hash] SipHasher128::write_leaf(
  self : SipHasher128,
  repr : String,
  value : T,
) -> Unit {
  self.write_str(repr)
  self.write_u32(value.hash().reinterpret_as_uint())
}

///|
/// A lazily computed fingerprint of immutable data, cached with the object
/// that owns the data (upstream `typst_utils::LazyHash`), together with the
/// [fingerprint_flags] of the data.
///
/// The owner's data must not change once it was fingerprinted (upstream
/// `LazyHash` only hands out its value mutably by resetting the hash):
/// closures, modules and the frames of tilings are values that evaluation
/// never modifies after they were built, although their fields are
/// reachable through the public API. An owner that does modify its data
/// calls [LazyFingerprint::reset].
///
/// Evaluation cannot build data that (indirectly) holds itself, but the API
/// can (a module in its own scope). Such cycles terminate: an owner that is
/// reached again while its fingerprint is computed is written as a marker.
/// A fingerprint that was cut short this way by an owner further up is not
/// cached (it is neither the whole data nor are its flags complete); the
/// owner where the cycle closes is, with the flags of everything in it.
pub struct LazyFingerprint {
  priv mut cached : Bool
  /// The depth of the computation of this fingerprint among the running
  /// ones ([lazy_depth]), or zero if it is not being computed.
  priv mut busy : Int32
  priv mut hash : U128
  priv mut flags : Int32
}

///|
/// The number of [LazyFingerprint] computations that are running (nested).
let lazy_depth : Ref[Int32] = { val: 0, }

///|
/// The smallest depth of a running computation that was reached again
/// (see [LazyFingerprint]): every computation deeper than it was cut short.
let lazy_cut : Ref[Int32] = { val: lazy_no_cut, }

///|
let lazy_no_cut : Int32 = 0x7fffffff

///|
/// Whether the fingerprint computation that just ended inside a running
/// [LazyFingerprint] computation may have been cut short by a cycle, so
/// that its result must not be cached. (Conservative: a cycle found earlier
/// in the same owner counts too. Outside of running computations it is
/// false.)
fn lazy_fingerprint_cut() -> Bool {
  lazy_cut.val != lazy_no_cut
}

///|
/// An empty cache.
pub fn LazyFingerprint::new() -> LazyFingerprint {
  { cached: false, busy: 0, hash: u128_zero, flags: 0, }
}

///|
/// The cache is not part of the value that owns it.
pub impl Eq for LazyFingerprint with fn equal(_, _) {
  true
}

///|
pub impl Hash for LazyFingerprint with fn hash_combine(_, _) {
  ()
}

///|
/// Forget the cached fingerprint (the owner's data is about to change).
pub fn LazyFingerprint::reset(self : LazyFingerprint) -> Unit {
  self.cached = false
}

///|
/// Feeds the cached hash into `state`, if there is one. Returns whether it
/// did; otherwise the caller computes it with [LazyFingerprint::write].
///
/// While host closures are collected ([fingerprint_hosts_in]), a cached
/// hash of data that holds some is not used: the collector must visit them.
pub fn LazyFingerprint::write_cached(
  self : LazyFingerprint,
  state : SipHasher128,
) -> Bool {
  if self.cached &&
    !(fingerprint_hosts.val is Some(_) && (self.flags & fingerprint_host) != 0) {
    mark_fingerprint_flags(self.flags)
    state.write_u128(self.hash)
    true
  } else {
    false
  }
}

///|
/// Feeds the 128-bit hash of what `f` writes into `state` (like upstream's
/// `Hash for LazyHash`, which writes the `u128`) and caches it with the
/// flags of what `f` fingerprinted.
pub fn LazyFingerprint::write(
  self : LazyFingerprint,
  state : SipHasher128,
  f : (SipHasher128) -> Unit,
) -> Unit {
  if !self.write_cached(state) {
    self.compute(state, f) |> ignore
  }
}

///|
/// [LazyFingerprint::write] without a usable cache. Returns the flags of the
/// data.
fn LazyFingerprint::compute(
  self : LazyFingerprint,
  state : SipHasher128,
  f : (SipHasher128) -> Unit,
) -> Int32 {
  if self.busy != 0 {
    // A cycle: everything between the owner and here is cut short.
    if self.busy < lazy_cut.val {
      lazy_cut.val = self.busy
    }
    state.write_discriminant(-1)
    return 0
  }
  let depth = lazy_depth.val + 1
  lazy_depth.val = depth
  self.busy = depth
  let inner = take_hasher()
  let flags = fingerprint_flags_in(() => f(inner))
  self.busy = 0
  lazy_depth.val = depth - 1
  // Cut short by an owner further up; the cycles that close here are whole.
  let cut = lazy_cut.val < depth
  if !cut {
    lazy_cut.val = lazy_no_cut
  }
  if self.cached {
    // Only the collector of host closures needed the visit: the data and
    // its fingerprint are what they were.
    return_hasher(inner)
    mark_fingerprint_flags(self.flags)
    state.write_u128(self.hash)
    return self.flags
  }
  let hash = inner.finish128()
  return_hasher(inner)
  if !cut {
    self.hash = hash
    self.flags = flags
    self.cached = true
  }
  state.write_u128(hash)
  flags
}

///|
/// The flags of the fingerprint (computing it with `f` if needed).
pub fn LazyFingerprint::flags(
  self : LazyFingerprint,
  f : (SipHasher128) -> Unit,
) -> Int32 {
  if self.cached {
    self.flags
  } else {
    let h = take_hasher()
    let flags = self.compute(h, f)
    return_hasher(h)
    flags
  }
}

///|
/// Syntax nodes are hashed through [@syntax.SyntaxNode::hash_into].
pub impl @syntax.NodeHasher for SipHasher128 with fn write_u64(self, v) {
  SipHasher128::write_u64(self, v)
}

///|
pub impl @syntax.NodeHasher for SipHasher128 with fn write_str(self, s) {
  SipHasher128::write_str(self, s)
}
// No `extend` for this impl, nothing is left to name: `write_u64` and
// `write_str` are regular methods of the type.

///|
test "SipHasher128 batched writes match sequential writes for all alignments" {
  let a = 0x0123456789abcdefUL
  let b = 0xfedcba9876543210UL
  let c = 0x1122334455667788UL
  let d = 0x99aabbccddeeff00UL
  let byte_val = b'\x5a'
  let u32_val = 0xa1b2c3d4U
  for pad in 0..<8 {
    // write_u64_u8
    let h1 = SipHasher128::new()
    let h2 = SipHasher128::new()
    for i in 0..<pad {
      let p = (i + 1).to_byte()
      h1.write_u8(p)
      h2.write_u8(p)
    }
    h1.write_u64_u8(a, byte_val)
    h2.write_u64(a)
    h2.write_u8(byte_val)
    assert_eq(h1.finish128(), h2.finish128())

    // write_u64_pair
    let h1 = SipHasher128::new()
    let h2 = SipHasher128::new()
    for i in 0..<pad {
      let p = (i + 3).to_byte()
      h1.write_u8(p)
      h2.write_u8(p)
    }
    h1.write_u64_pair(a, b)
    h2.write_u64(a)
    h2.write_u64(b)
    assert_eq(h1.finish128(), h2.finish128())

    // write_u64_triple
    let h1 = SipHasher128::new()
    let h2 = SipHasher128::new()
    for i in 0..<pad {
      let p = (i + 5).to_byte()
      h1.write_u8(p)
      h2.write_u8(p)
    }
    h1.write_u64_triple(a, b, c)
    h2.write_u64(a)
    h2.write_u64(b)
    h2.write_u64(c)
    assert_eq(h1.finish128(), h2.finish128())

    // write_u64_quad
    let h1 = SipHasher128::new()
    let h2 = SipHasher128::new()
    for i in 0..<pad {
      let p = (i + 7).to_byte()
      h1.write_u8(p)
      h2.write_u8(p)
    }
    h1.write_u64_quad(a, b, c, d)
    h2.write_u64(a)
    h2.write_u64(b)
    h2.write_u64(c)
    h2.write_u64(d)
    assert_eq(h1.finish128(), h2.finish128())

    // write_u32
    let h1 = SipHasher128::new()
    let h2 = SipHasher128::new()
    for i in 0..<pad {
      let p = (i + 9).to_byte()
      h1.write_u8(p)
      h2.write_u8(p)
    }
    h1.write_u32(u32_val)
    h2.write_u8((u32_val & 0xffU).to_byte())
    h2.write_u8(((u32_val >> 8) & 0xffU).to_byte())
    h2.write_u8(((u32_val >> 16) & 0xffU).to_byte())
    h2.write_u8(((u32_val >> 24) & 0xffU).to_byte())
    assert_eq(h1.finish128(), h2.finish128())
  }
}
