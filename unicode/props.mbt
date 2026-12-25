// Unicode property data for regular expressions (as in regex-syntax's
// `unicode.rs`), backed by `text_tables_gen.mbt`.

///|
/// Convert a flat `[lo0, hi0, lo1, hi1, ...]` table into ranges.
fn table_ranges(table : ReadOnlyArray[Int32]) -> Array[(Int32, Int32)] {
  let out = []
  for i = 0; i + 1 < table.length(); i = i + 2 {
    out.push((table[i], table[i + 1]))
  }
  out
}

///|
/// The ranges of `\w` (regex-syntax `perl_word`).
pub fn perl_word_ranges() -> Array[(Int32, Int32)] {
  table_ranges(perl_word_table)
}

///|
/// The ranges of `\d` (regex-syntax `perl_digit`, general category Nd).
pub fn perl_digit_ranges() -> Array[(Int32, Int32)] {
  table_ranges(perl_digit_table)
}

///|
/// The ranges of `\s` (regex-syntax `perl_space`, `White_Space`).
pub fn perl_space_ranges() -> Array[(Int32, Int32)] {
  table_ranges(perl_space_table)
}

///|
/// Whether `c` is a word character as defined by regex-syntax's
/// `is_word_character` (used for `\b`).
pub fn is_word_character(c : Int32) -> Bool {
  if c < 0x80 {
    (c >= 'a' && c <= 'z') ||
    (c >= 'A' && c <= 'Z') ||
    (c >= '0' && c <= '9') ||
    c == '_'
  } else {
    in_ranges(perl_word_table, c)
  }
}

///|
fn u16_le(b : Bytes, off : Int32) -> Int32 {
  b[off].to_int() | (b[off + 1].to_int() << 8)
}

///|
fn decode_ascii(b : Bytes, off : Int32, len : Int32) -> String {
  let sb = StringBuilder(capacity=len)
  for i in 0..<len {
    sb.write_char(b[off + i].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
fn eq_ascii(b : Bytes, off : Int32, len : Int32, key : String) -> Bool {
  if len != key.length() {
    return false
  }
  for i in 0..<len {
    if b[off + i].to_int() != key[i].to_int() {
      return false
    }
  }
  true
}

///|
fn cmp_key_ascii(key : String, b : Bytes, off : Int32, len : Int32) -> Int32 {
  let qlen = key.length()
  let n = if qlen < len { qlen } else { len }
  for i in 0..<n {
    let d = key[i].to_int() - b[off + i].to_int()
    if d != 0 {
      return d
    }
  }
  qlen - len
}

///|
fn find_str_in_bytes(b : Bytes, target : String) -> Int32? {
  let n = u16_le(b, 0)
  for i in 0..<n {
    let off = u16_le(b, 2 + i * 2)
    let len = b[off].to_int()
    if eq_ascii(b, off + 1, len, target) {
      return Some(i)
    }
  }
  None
}

///|
/// Binary search a packed sorted `[key, value, ...]` `Bytes` table.
fn lookup_pairs(table : Bytes, key : String) -> String? {
  let n = u16_le(table, 0)
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let off = u16_le(table, 2 + mid * 2)
    let klen = table[off].to_int()
    let o = cmp_key_ascii(key, table, off + 1, klen)
    if o < 0 {
      continue lo, mid
    } else if o > 0 {
      continue mid + 1, hi
    } else {
      let voff = off + 1 + klen
      let vlen = table[voff].to_int()
      break Some(decode_ascii(table, voff + 1, vlen))
    }
  } nobreak {
    None
  }
}

///|
/// The canonical property name for a normalized property name (regex-syntax
/// `canonical_prop`).
pub fn canonical_property_name(normalized : String) -> String? {
  lookup_pairs(property_name_pairs_bytes, normalized)
}

///|
/// The canonical general category for a normalized value (regex-syntax
/// `property_values("General_Category")`).
pub fn canonical_general_category(normalized : String) -> String? {
  lookup_pairs(gc_alias_pairs_bytes, normalized)
}

///|
/// The canonical script for a normalized value (regex-syntax
/// `property_values("Script")`).
pub fn canonical_script(normalized : String) -> String? {
  lookup_pairs(script_alias_pairs_bytes, normalized)
}

///|
/// Merge sorted ranges that touch.
fn merge_ranges(ranges : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  for r in ranges {
    match out.last() {
      Some((a, b)) if b + 1 >= r.0 =>
        out[out.length() - 1] = (a, if r.1 > b { r.1 } else { b })
      _ => out.push(r)
    }
  }
  out
}

///|
/// The ranges of a valued table whose value satisfies `pred`; chars missing
/// from the table have value `default`.
fn valued_ranges(
  table : ReadOnlyArray[Int32],
  default : Int32,
  pred : (Int32) -> Bool,
) -> Array[(Int32, Int32)] {
  let out = []
  let mut next = 0
  for i = 0; i + 2 < table.length(); i = i + 3 {
    let (lo, hi, v) = (table[i], table[i + 1], table[i + 2])
    if lo > next && pred(default) {
      out.push((next, lo - 1))
    }
    if pred(v) {
      out.push((lo, hi))
    }
    next = hi + 1
  }
  if next <= 0x10FFFF && pred(default) {
    out.push((next, 0x10FFFF))
  }
  merge_ranges(out)
}

///|
/// The ranges of a canonical general category (leaf or group), excluding the
/// special `Any`, `Assigned` and `ASCII`. `None` if there is no data for it.
pub fn general_category_ranges(canonical : String) -> Array[(Int32, Int32)]? {
  let leaves : Array[Int32] = []
  if find_str_in_bytes(gc_names_bytes, canonical) is Some(i) {
    leaves.push(i)
  }
  if leaves.is_empty() {
    let gn = u16_le(gc_groups_bytes, 0)
    let mut i = 0
    while i < gn {
      let goff = u16_le(gc_groups_bytes, 2 + i * 2)
      let glen = gc_groups_bytes[goff].to_int()
      let matches = eq_ascii(gc_groups_bytes, goff + 1, glen, canonical)
      i += 1
      while i < gn {
        let eoff = u16_le(gc_groups_bytes, 2 + i * 2)
        let elen = gc_groups_bytes[eoff].to_int()
        if elen == 0 {
          break
        }
        if matches {
          let leaf_name = decode_ascii(gc_groups_bytes, eoff + 1, elen)
          if find_str_in_bytes(gc_names_bytes, leaf_name) is Some(j) {
            leaves.push(j)
          }
        }
        i += 1
      }
      i += 1
    }
  }
  if leaves.is_empty() {
    return None
  }
  Some(valued_ranges(gc_table, gc_unassigned, v => leaves.contains(v)))
}

///|
/// The ranges of a canonical script. `None` if there is no data for it.
pub fn script_ranges(canonical : String) -> Array[(Int32, Int32)]? {
  match find_str_in_bytes(regex_script_names_bytes, canonical) {
    Some(i) => Some(valued_ranges(regex_script_table, -1, v => v == i))
    None => None
  }
}

///|
/// The `Script_Extensions` ranges of a canonical script. `None` if there is
/// no data for it.
pub fn script_extension_ranges(canonical : String) -> Array[(Int32, Int32)]? {
  match find_str_in_bytes(regex_script_names_bytes, canonical) {
    Some(i) => {
      let out = []
      for j = script_extension_offsets[i]
          j < script_extension_offsets[i + 1]
          j = j + 2 {
        out.push((script_extension_table[j], script_extension_table[j + 1]))
      }
      Some(out)
    }
    None => None
  }
}

///|
/// The ranges of a canonical binary property. `None` if there is no data
/// for it.
pub fn bool_property_ranges(canonical : String) -> Array[(Int32, Int32)]? {
  match find_str_in_bytes(bool_prop_names_bytes, canonical) {
    Some(i) => {
      let out = []
      for j = bool_prop_offsets[i]; j < bool_prop_offsets[i + 1]; j = j + 2 {
        out.push((bool_prop_ranges[j], bool_prop_ranges[j + 1]))
      }
      Some(out)
    }
    None => None
  }
}

///|
/// The next character in the simple case folding orbit of `c` (regex-syntax
/// `SimpleCaseFolder`), or `None` if `c` has no case variants.
pub fn simple_fold_next(c : Int32) -> Int32? {
  let n = case_fold_table.length() / 2
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let k = case_fold_table[2 * mid]
    if c < k {
      continue lo, mid
    } else if c > k {
      continue mid + 1, hi
    } else {
      break Some(case_fold_table[2 * mid + 1])
    }
  } nobreak {
    None
  }
}

///|
/// All characters in `lo..=hi` that have case variants.
pub fn chars_with_case_variants(lo : Int32, hi : Int32) -> Array[Int32] {
  let n = case_fold_table.length() / 2
  // First entry >= lo.
  let start = for l = 0, h = n; l < h; {
    let mid = l + (h - l) / 2
    if case_fold_table[2 * mid] < lo {
      continue mid + 1, h
    } else {
      continue l, mid
    }
  } nobreak {
    l
  }
  let out = []
  for i = start; i < n && case_fold_table[2 * i] <= hi; i = i + 1 {
    out.push(case_fold_table[2 * i])
  }
  out
}
