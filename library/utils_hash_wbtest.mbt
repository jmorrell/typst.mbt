// `SipHasher128`'s writers for strings and short integers collect bytes
// into words themselves; they must hash what the byte-wise writers hash.

///|
fn ref_compress(h : SipHasher128, m : UInt64) -> Unit {
  let mut v0 = h.v0
  let mut v1 = h.v1
  let mut v2 = h.v2
  let mut v3 = h.v3 ^ m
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
  h.v0 = v0 ^ m
  h.v1 = v1
  h.v2 = v2
  h.v3 = v3
}

///|
/// `write_u8` as a byte of the stream, written out (the reference).
fn ref_write_u8(h : SipHasher128, b : Byte) -> Unit {
  h.tail = h.tail | (b.to_uint64() << (8 * h.ntail))
  h.ntail += 1
  h.length += 1
  if h.ntail == 8 {
    ref_compress(h, h.tail)
    h.tail = 0
    h.ntail = 0
  }
}

///|
/// A string as its UTF-8 bytes followed by `0xff`.
fn ref_write_str(h : SipHasher128, s : String) -> Unit {
  for c in s {
    let code = c.to_int()
    if code < 0x80 {
      ref_write_u8(h, code.to_byte())
    } else if code < 0x800 {
      ref_write_u8(h, (0xc0 | (code >> 6)).to_byte())
      ref_write_u8(h, (0x80 | (code & 0x3f)).to_byte())
    } else if code < 0x10000 {
      ref_write_u8(h, (0xe0 | (code >> 12)).to_byte())
      ref_write_u8(h, (0x80 | ((code >> 6) & 0x3f)).to_byte())
      ref_write_u8(h, (0x80 | (code & 0x3f)).to_byte())
    } else {
      ref_write_u8(h, (0xf0 | (code >> 18)).to_byte())
      ref_write_u8(h, (0x80 | ((code >> 12) & 0x3f)).to_byte())
      ref_write_u8(h, (0x80 | ((code >> 6) & 0x3f)).to_byte())
      ref_write_u8(h, (0x80 | (code & 0x3f)).to_byte())
    }
  }
  ref_write_u8(h, b'\xff')
}

///|
test "SipHasher128: strings and short integers hash as their bytes" {
  let mut seed = 0x9E3779B97F4A7C15UL
  let next = () => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    seed
  }
  let pieces = [
    "", "a", "ab", "abcdefg", "abcdefgh", "abcdefghi", "é", "aé", "éa", "abcdefgé",
    "abcdefghé", "日本語", "a日b本c語d", "😀", "abc😀def😀", "x\u{0}y",
    "\u{7f}\u{80}\u{7ff}\u{800}\u{ffff}\u{10000}", "the quick brown fox jumps over the lazy dog",
    "stroke-thickness", "naïve café",
  ]
  for round in 0..<400 {
    let a = SipHasher128::new()
    let b = SipHasher128::new()
    let steps = (next() % 12UL).to_int() + (if round < 20 { 0 } else { 1 })
    for _ in 0..<steps {
      let r = next()
      match (r % 5UL).to_int() {
        0 => {
          let byte = (r >> 8).to_byte()
          a.write_u8(byte)
          ref_write_u8(b, byte)
        }
        1 => {
          let v = (r >> 8).to_uint()
          a.write_u32(v)
          for i in 0..<4 {
            ref_write_u8(b, (v >> (8 * i)).to_byte())
          }
        }
        2 => {
          a.write_u64(r)
          for i in 0..<8 {
            ref_write_u8(b, (r >> (8 * i)).to_byte())
          }
        }
        3 => {
          let flag = ((r >> 8) & 1UL) == 1UL
          a.write_bool(flag)
          ref_write_u8(b, if flag { b'\x01' } else { b'\x00' })
        }
        _ => {
          // One piece, two joined, or a part of one.
          let p = pieces[((r >> 8) % pieces.length().to_uint64()).to_int()]
          let q = pieces[((r >> 24) % pieces.length().to_uint64()).to_int()]
          let text = if ((r >> 40) & 1UL) == 1UL { p + q } else { p }
          a.write_str(text)
          ref_write_str(b, text)
        }
      }
    }
    assert_eq(a.finish128(), b.finish128())
  }
  // A view into a string hashes as its text.
  let text = "0123456789éabcdefghij"
  for start in [0, 3, 11] {
    for len in [0, 1, 7, 8, 9] {
      let view = text[start:start + len]
      let a = SipHasher128::new()
      a.write_str(view)
      let b = SipHasher128::new()
      ref_write_str(b, view.to_owned())
      assert_eq(a.finish128(), b.finish128())
    }
  }
}

///|
test "SipHasher128: write_bytes hashes what a write_u8 per byte hashes" {
  let mut seed = 0xD1B54A32D192ED03UL
  let next = () => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    seed
  }
  let data = Bytes::makei(96, _ => (next() >> 24).to_byte())
  // Every pending-word length before the bytes, every length, views at
  // every offset of a word, and more bytes after them.
  for before in 0..<9 {
    for offset in 0..<9 {
      for length in 0..<70 {
        let a = SipHasher128::new()
        let b = SipHasher128::new()
        for i in 0..<before {
          a.write_u8(data[i])
          ref_write_u8(b, data[i])
        }
        a.write_bytes(data[offset:offset + length])
        for i in offset..<(offset + length) {
          ref_write_u8(b, data[i])
        }
        a.write_u32(0xDEADBEEFU)
        for i in 0..<4 {
          ref_write_u8(b, (0xDEADBEEFU >> (8 * i)).to_byte())
        }
        assert_eq(a.finish128(), b.finish128())
      }
    }
  }
}

///|
test "SipHasher128: write_u128, buffers 0..32, mixed sequences, and reset/reuse" {
  // Known empty SipHash-1-3 128-bit digest for zero key (matches upstream).
  let empty = SipHasher128::new()
  assert_eq(empty.finish128(), {
    hi: 0xb91c5ed031fb3303UL,
    lo: 0x2134935d61d9b40dUL,
  })

  // write_u128 at every pending-byte alignment 0..7.
  let v : U128 = { hi: 0x0123456789ABCDEFUL, lo: 0xFEDCBA9876543210UL, }
  for pad in 0..<8 {
    let a = SipHasher128::new()
    let b = SipHasher128::new()
    for i in 0..<pad {
      let byte = (i * 17 + 3).to_byte()
      a.write_u8(byte)
      ref_write_u8(b, byte)
    }
    a.write_u128(v)
    for i in 0..<8 {
      ref_write_u8(b, (v.lo >> (8 * i)).to_byte())
    }
    for i in 0..<8 {
      ref_write_u8(b, (v.hi >> (8 * i)).to_byte())
    }
    a.write_u64(0xCAFEBABE11223344UL)
    for i in 0..<8 {
      ref_write_u8(b, (0xCAFEBABE11223344UL >> (8 * i)).to_byte())
    }
    assert_eq(a.finish128(), b.finish128())
  }

  // Exact 0..32 byte buffers and mixed write_u64 + write_bytes + write_str.
  let buf = Bytes::makei(32, i => (i * 31 + 7).to_byte())
  for n in 0..<=32 {
    let a = SipHasher128::new()
    let b = SipHasher128::new()
    a.write_u64(0x0011223344556677UL)
    for i in 0..<8 {
      ref_write_u8(b, (0x0011223344556677UL >> (8 * i)).to_byte())
    }
    a.write_bytes(buf[:n])
    for i in 0..<n {
      ref_write_u8(b, buf[i])
    }
    a.write_str("0123456789abcdef")
    ref_write_str(b, "0123456789abcdef")
    a.write_str("abcdefg\u{e9}日本語😀")
    ref_write_str(b, "abcdefg\u{e9}日本語😀")
    assert_eq(a.finish128(), b.finish128())
  }

  // ASCII 8-byte boundary coverage and reused spare hasher parity.
  let ascii_cases = [
    "", "a", "abcdefg", "abcdefgh", "abcdefghi", "0123456789abcde",
    "0123456789abcdef", "0123456789abcdefg", "01234567éabcdefg",
    "abcdefgh01234567\u{10000}",
  ]
  let reused = take_hasher()
  for s in ascii_cases {
    reused.reset()
    reused.write_str(s)
    let h1 = reused.finish128()
    let fresh = SipHasher128::new()
    ref_write_str(fresh, s)
    assert_eq(h1, fresh.finish128())
  }
  return_hasher(reused)
  assert_eq(hash128("abcdefgh"), hash128("abcdefgh"))
}
