// Port of zlib-rs 0.6.8 `src/deflate/trees_tbl.rs`. Upstream spells the
// tables out; they are the standard zlib tables, computed here the way zlib's
// `tr_static_init` builds them.

///|
/// Number of length codes, not counting the special END_BLOCK code.
const LENGTH_CODES : Int32 = 29

///|
/// Number of literal bytes 0..255.
const LITERALS : Int32 = 256

///|
/// Number of Literal or Length codes, including the END_BLOCK code.
const L_CODES : Int32 = 286 // LITERALS + 1 + LENGTH_CODES

///|
/// Number of distance codes.
const D_CODES : Int32 = 30

///|
/// Number of codes used to transfer the bit lengths.
const BL_CODES : Int32 = 19

///|
/// Maximum heap size.
const HEAP_SIZE : Int32 = 573 // 2 * L_CODES + 1

///|
/// All codes must not exceed MAX_BITS bits.
const MAX_BITS : Int32 = 15

///|
/// Bit length codes must not exceed MAX_BL_BITS bits.
const MAX_BL_BITS : Int32 = 7

///|
/// Extra bits for each length code.
let extra_lbits : ReadOnlyArray[Int32] = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5,
  5, 0,
]

///|
/// Extra bits for each distance code.
let extra_dbits : ReadOnlyArray[Int32] = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11,
  12, 12, 13, 13,
]

///|
/// Extra bits for each bit length code.
let extra_blbits : ReadOnlyArray[Int32] = [
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 3, 7,
]

///|
/// The lengths of the bit length codes are sent in order of decreasing
/// probability, to avoid transmitting the lengths for unused bit length codes.
let bl_order : ReadOnlyArray[Int32] = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
]

///|
/// Reverses the first `len` bits of a code.
fn bi_reverse(code : Int32, len : Int32) -> Int32 {
  let mut code = code
  let mut res = 0
  for _ in 0..<len {
    res = (res << 1) | (code & 1)
    code = code >> 1
  }
  res
}

///|
priv struct ZlibTables {
  length_code : FixedArray[Int32]
  base_length : FixedArray[Int32]
  dist_code : FixedArray[Int32]
  base_dist : FixedArray[Int32]
  static_ltree : (FixedArray[Int32], FixedArray[Int32])
  static_dtree : (FixedArray[Int32], FixedArray[Int32])
  static_l_desc : StaticTreeDesc
  static_d_desc : StaticTreeDesc
}

///|
let zlib_tables_cell : Ref[ZlibTables?] = { val: None, }

///|
fn zlib_tables() -> ZlibTables {
  match zlib_tables_cell.val {
    Some(t) => t
    None => {
      // Length code for each normalized match length (0 == STD_MIN_MATCH).
      let length_code = FixedArray::make(256, 0)
      let mut length = 0
      for code in 0..<(LENGTH_CODES - 1) {
        for _ in 0..<(1 << extra_lbits[code]) {
          length_code[length] = code
          length += 1
        }
      }
      // Note that the length 255 (match length 258) can be represented in two
      // different ways: code 284 + 5 bits or code 285, so we overwrite
      // length_code[255] to use the best encoding.
      length_code[length - 1] = LENGTH_CODES - 1

      // First normalized length for each code (0 = STD_MIN_MATCH).
      let base_length = FixedArray::make(LENGTH_CODES, 0)
      let mut bl = 0
      for code in 0..<(LENGTH_CODES - 1) {
        base_length[code] = bl
        bl += 1 << extra_lbits[code]
      }

      // Distance codes. The first 256 values correspond to the distances 3 ..
      // 258, the last 256 values correspond to the top 8 bits of the 15 bit
      // distances.
      let dist_code = FixedArray::make(512, 0)
      let mut dist = 0
      for code in 0..<16 {
        for _ in 0..<(1 << extra_dbits[code]) {
          dist_code[dist] = code
          dist += 1
        }
      }
      dist = dist >> 7 // from now on, all distances are divided by 128
      for code in 16..<D_CODES {
        for _ in 0..<(1 << (extra_dbits[code] - 7)) {
          dist_code[256 + dist] = code
          dist += 1
        }
      }

      // First normalized distance for each code (0 = distance of 1).
      let base_dist = FixedArray::make(D_CODES, 0)
      let mut bd = 0
      for code in 0..<16 {
        base_dist[code] = bd
        bd += 1 << extra_dbits[code]
      }
      bd = bd >> 7
      for code in 16..<D_CODES {
        base_dist[code] = bd << 7
        bd += 1 << (extra_dbits[code] - 7)
      }

      // The static literal tree (codes and lengths).
      let lcodes = FixedArray::make(L_CODES + 2, 0)
      let llens = FixedArray::make(L_CODES + 2, 0)
      let bl_count = FixedArray::make(MAX_BITS + 1, 0)
      for n in 0..<(L_CODES + 2) {
        let len = if n <= 143 {
          8
        } else if n <= 255 {
          9
        } else if n <= 279 {
          7
        } else {
          8
        }
        llens[n] = len
        bl_count[len] += 1
      }
      gen_codes(lcodes, llens, L_CODES + 1, bl_count)
      let static_ltree = (lcodes, llens)

      // The static distance tree.
      let static_dtree = (
        FixedArray::makei(D_CODES, n => bi_reverse(n, 5)),
        FixedArray::make(D_CODES, 5),
      )

      let static_l_desc : StaticTreeDesc = {
        static_lens: Some(static_ltree.1),
        extra_bits: extra_lbits,
        extra_base: LITERALS + 1,
        elems: L_CODES,
        max_length: MAX_BITS,
      }
      let static_d_desc : StaticTreeDesc = {
        static_lens: Some(static_dtree.1),
        extra_bits: extra_dbits,
        extra_base: 0,
        elems: D_CODES,
        max_length: MAX_BITS,
      }

      let t : ZlibTables = {
        length_code,
        base_length,
        dist_code,
        base_dist,
        static_ltree,
        static_dtree,
        static_l_desc,
        static_d_desc,
      }
      zlib_tables_cell.val = Some(t)
      t
    }
  }
}
