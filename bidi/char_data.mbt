// Port of `unicode-bidi 0.3.18`: `char_data/mod.rs`, `data_source.rs` and
// `format_chars.rs`. The tables live in `tables_gen.mbt`.

///|
/// Represents values of the Unicode character property
/// [`Bidi_Class`](http://www.unicode.org/reports/tr44/#Bidi_Class), also
/// known as the *bidirectional character type*.
///
/// * <http://www.unicode.org/reports/tr9/#Bidirectional_Character_Types>
/// * <http://www.unicode.org/reports/tr44/#Bidi_Class_Values>
#derive(Eq, Hash, Debug)
pub(all) enum BidiClass {
  AL
  AN
  B
  BN
  CS
  EN
  ES
  ET
  FSI
  L
  LRE
  LRI
  LRO
  NSM
  ON
  PDF
  PDI
  R
  RLE
  RLI
  RLO
  S
  WS
}

///|
let bidi_classes : ReadOnlyArray[BidiClass] = [
  AL,
  AN,
  B,
  BN,
  CS,
  EN,
  ES,
  ET,
  FSI,
  L,
  LRE,
  LRI,
  LRO,
  NSM,
  ON,
  PDF,
  PDI,
  R,
  RLE,
  RLI,
  RLO,
  S,
  WS,
]

///|
/// Find the `BidiClass` of a single char.
pub fn bidi_class(c : Char) -> BidiClass {
  bidi_class_of(c.to_int())
}

///|
/// O(1) lookup table for ASCII code points `0x00..=0x7F` (matching
/// `bidi_class_table` in `tables_gen.mbt`).
let ascii_bidi_classes : ReadOnlyArray[BidiClass] = [
  BN, BN, BN, BN, BN, BN, BN, BN, BN, S, B, S, WS, B, BN, BN,
  BN, BN, BN, BN, BN, BN, BN, BN, BN, BN, BN, BN, B, B, B, S,
  WS, ON, ON, ET, ET, ET, ON, ON, ON, ON, ON, ES, CS, ES, CS, CS,
  EN, EN, EN, EN, EN, EN, EN, EN, EN, EN, CS, ON, ON, ON, ON, ON,
  ON, L, L, L, L, L, L, L, L, L, L, L, L, L, L, L,
  L, L, L, L, L, L, L, L, L, L, L, ON, ON, ON, ON, ON,
  ON, L, L, L, L, L, L, L, L, L, L, L, L, L, L, L,
  L, L, L, L, L, L, L, L, L, L, L, ON, ON, ON, ON, BN,
]

///|
/// `bsearch_range_value_table` over `bidi_class_table`, with O(1) ASCII path.
fn bidi_class_of(c : Int32) -> BidiClass {
  if c >= 0 && c < 0x80 {
    return ascii_bidi_classes.unsafe_get(c)
  }
  let table = bidi_class_table
  let n = table.length() / 3
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let idx = 3 * mid
    if c < table.unsafe_get(idx) {
      continue lo, mid
    } else if c > table.unsafe_get(idx + 1) {
      continue mid + 1, hi
    } else {
      break bidi_classes.unsafe_get(table.unsafe_get(idx + 2))
    }
  } nobreak {
    L
  }
  // UCD/extracted/DerivedBidiClass.txt: "All code points not explicitly listed
  // for Bidi_Class have the value Left_To_Right (L)."
}

///|
#derive(Eq, Debug)
pub(all) struct BidiMatchedOpeningBracket {
  /// The corresponding opening bracket in this bracket pair, normalized
  ///
  /// In case of opening brackets, this will be the bracket itself, except for when the bracket
  /// is not normalized, in which case it will be the normalized form.
  opening : Int32
  /// Whether or not the requested bracket was an opening bracket. True for opening
  is_open : Bool
}

///|
/// If this character is a bracket according to BidiBrackets.txt,
/// return the corresponding *normalized* *opening bracket* of the pair,
/// and whether or not it itself is an opening bracket.
pub fn bidi_matched_opening_bracket(c : Int32) -> BidiMatchedOpeningBracket? {
  let table = bidi_pairs_table
  for k = 0; k < table.length(); k = k + 3 {
    if table[k] == c || table[k + 1] == c {
      let skeleton = if table[k + 2] >= 0 { table[k + 2] } else { table[k] }
      return Some({ opening: skeleton, is_open: table[k] == c, })
    }
  }
  None
}

///|
pub fn is_rtl(bidi_class : BidiClass) -> Bool {
  bidi_class is (RLE | RLO | RLI)
}

///|
/// Directional formatting characters (`format_chars.rs`).
pub let char_alm : Int32 = 0x061C

///|
pub let char_lrm : Int32 = 0x200E

///|
pub let char_rlm : Int32 = 0x200F

///|
pub let char_lri : Int32 = 0x2066

///|
pub let char_rli : Int32 = 0x2067

///|
pub let char_fsi : Int32 = 0x2068

///|
pub let char_pdi : Int32 = 0x2069

///|
pub let char_lre : Int32 = 0x202A

///|
pub let char_rle : Int32 = 0x202B

///|
pub let char_pdf : Int32 = 0x202C

///|
pub let char_lro : Int32 = 0x202D

///|
pub let char_rlo : Int32 = 0x202E
