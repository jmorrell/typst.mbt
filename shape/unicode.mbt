// Port of rustybuzz 0.20.1 `src/hb/unicode.rs`.
//
// Codepoints are `Int`s. General categories use rustybuzz's `hb_gc`
// numbering (`GC_*` below). The properties come from the `unicode` package
// (generated from the crates rustybuzz uses).

// hb_gc

///|
pub const GC_CONTROL : Int32 = 0

///|
pub const GC_FORMAT : Int32 = 1

///|
pub const GC_UNASSIGNED : Int32 = 2

///|
pub const GC_PRIVATE_USE : Int32 = 3

///|
pub const GC_SURROGATE : Int32 = 4

///|
pub const GC_LOWERCASE_LETTER : Int32 = 5

///|
pub const GC_MODIFIER_LETTER : Int32 = 6

///|
pub const GC_OTHER_LETTER : Int32 = 7

///|
pub const GC_TITLECASE_LETTER : Int32 = 8

///|
pub const GC_UPPERCASE_LETTER : Int32 = 9

///|
pub const GC_SPACING_MARK : Int32 = 10

///|
pub const GC_ENCLOSING_MARK : Int32 = 11

///|
pub const GC_NON_SPACING_MARK : Int32 = 12

///|
pub const GC_DECIMAL_NUMBER : Int32 = 13

///|
pub const GC_LETTER_NUMBER : Int32 = 14

///|
pub const GC_OTHER_NUMBER : Int32 = 15

///|
pub const GC_CONNECT_PUNCTUATION : Int32 = 16

///|
pub const GC_DASH_PUNCTUATION : Int32 = 17

///|
pub const GC_CLOSE_PUNCTUATION : Int32 = 18

///|
pub const GC_FINAL_PUNCTUATION : Int32 = 19

///|
pub const GC_INITIAL_PUNCTUATION : Int32 = 20

///|
pub const GC_OTHER_PUNCTUATION : Int32 = 21

///|
pub const GC_OPEN_PUNCTUATION : Int32 = 22

///|
pub const GC_CURRENCY_SYMBOL : Int32 = 23

///|
pub const GC_MODIFIER_SYMBOL : Int32 = 24

///|
pub const GC_MATH_SYMBOL : Int32 = 25

///|
pub const GC_OTHER_SYMBOL : Int32 = 26

///|
pub const GC_LINE_SEPARATOR : Int32 = 27

///|
pub const GC_PARAGRAPH_SEPARATOR : Int32 = 28

///|
pub const GC_SPACE_SEPARATOR : Int32 = 29

///|
fn gc_is_mark(gc : Int32) -> Bool {
  gc == GC_SPACING_MARK || gc == GC_ENCLOSING_MARK || gc == GC_NON_SPACING_MARK
}

///|
fn gc_is_letter(gc : Int32) -> Bool {
  gc == GC_LOWERCASE_LETTER ||
  gc == GC_MODIFIER_LETTER ||
  gc == GC_OTHER_LETTER ||
  gc == GC_TITLECASE_LETTER ||
  gc == GC_UPPERCASE_LETTER
}

// Space estimates based on:
// https://unicode.org/charts/PDF/U2000.pdf
// https://docs.microsoft.com/en-us/typography/develop/character-design-standards/whitespace
// (hb_unicode_funcs_t::space_t)

///|
const NOT_SPACE : Int32 = 0

///|
const SPACE_EM : Int32 = 1

///|
const SPACE_EM_2 : Int32 = 2

///|
const SPACE_EM_3 : Int32 = 3

///|
const SPACE_EM_4 : Int32 = 4

///|
const SPACE_EM_5 : Int32 = 5

///|
const SPACE_EM_6 : Int32 = 6

///|
const SPACE_EM_16 : Int32 = 16

///|
/// 4/18th of an EM!
const SPACE_4_EM_18 : Int32 = 17

///|
const SPACE : Int32 = 18

///|
const SPACE_FIGURE : Int32 = 19

///|
const SPACE_PUNCTUATION : Int32 = 20

///|
const SPACE_NARROW : Int32 = 21

///|
/// Modified combining classes (`MODIFIED_COMBINING_CLASS`): the identity,
/// except for the Hebrew (10-25), Arabic (27-33), Telugu (84, 91), Thai (103),
/// and Tibetan (130, 132) permutations documented in rustybuzz's
/// `modified_combining_class` module.
let modified_combining_class_table : ReadOnlyArray[Int32] = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9,
  // Hebrew (10-26)
   22, 15, 16, 17, 23, 18, 19, 20, 21, 14, 24, 12, 25, 13, 10, 11, 26,
  // Arabic (27-35)
   28, 29, 30, 31, 32, 33, 27, 34, 35,
  // Syriac (36) .. 83
   36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55,
  56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75,
  76, 77, 78, 79, 80, 81, 82, 83,
  // Telugu (84, 91 zeroed)
   0, 85, 86, 87, 88, 89, 90, 0, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102,
  // Thai (103 -> 3)
   3, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118,
  119, 120, 121, 122, 123, 124, 125, 126, 127, 128,
  // Tibetan (130 -> 132, 132 -> 131)
   129, 132, 131, 131, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144,
  145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160,
  161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176,
  177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192,
  193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208,
  209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224,
  225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240,
  241, 242, 243, 244, 245, 246, 247, 248, 249, 250, 251, 252, 253, 254, 255,
]

///|
/// The rustybuzz script of a codepoint (`CharExt::script`).
fn char_script(u : Int32) -> Script {
  Script(@otf.Tag::from_str(@unicode.rb_script_tag(u)))
}

///|
fn char_general_category(u : Int32) -> Int32 {
  @unicode.rb_general_category(u)
}

///|
fn char_space_fallback(u : Int32) -> Int32 {
  // All GC=Zs chars that can use a fallback.
  match u {
    0x0020 => SPACE // SPACE
    0x00A0 => SPACE // NO-BREAK SPACE
    0x2000 => SPACE_EM_2 // EN QUAD
    0x2001 => SPACE_EM // EM QUAD
    0x2002 => SPACE_EM_2 // EN SPACE
    0x2003 => SPACE_EM // EM SPACE
    0x2004 => SPACE_EM_3 // THREE-PER-EM SPACE
    0x2005 => SPACE_EM_4 // FOUR-PER-EM SPACE
    0x2006 => SPACE_EM_6 // SIX-PER-EM SPACE
    0x2007 => SPACE_FIGURE // FIGURE SPACE
    0x2008 => SPACE_PUNCTUATION // PUNCTUATION SPACE
    0x2009 => SPACE_EM_5 // THIN SPACE
    0x200A => SPACE_EM_16 // HAIR SPACE
    0x202F => SPACE_NARROW // NARROW NO-BREAK SPACE
    0x205F => SPACE_4_EM_18 // MEDIUM MATHEMATICAL SPACE
    0x3000 => SPACE_EM // IDEOGRAPHIC SPACE
    _ => NOT_SPACE // OGHAM SPACE MARK
  }
}

///|
fn char_modified_combining_class(u : Int32) -> Int32 {
  // Reorder SAKOT to ensure it comes after any tone marks.
  if u == 0x1A60 {
    return 254
  }

  // Reorder PADMA to ensure it comes after any vowel marks.
  if u == 0x0FC6 {
    return 254
  }

  // Reorder TSA -PHRU to reorder before U+0F74
  if u == 0x0F39 {
    return 127
  }
  modified_combining_class_table[@unicode.rb_combining_class(u)]
}

///|
fn char_mirrored(u : Int32) -> Int32? {
  @unicode.rb_mirrored(u)
}

///|
fn char_is_emoji_extended_pictographic(u : Int32) -> Bool {
  // Generated by scripts/gen-unicode-is-emoji-ext-pict.py
  let table = emoji_extended_pictographic_table
  let n = table.length() / 2
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    if u < table[2 * mid] {
      continue lo, mid
    } else if u > table[2 * mid + 1] {
      continue mid + 1, hi
    } else {
      break true
    }
  } nobreak {
    false
  }
}

///|
/// Default_Ignorable codepoints:
///
/// Note: While U+115F, U+1160, U+3164 and U+FFA0 are Default_Ignorable,
/// we do NOT want to hide them, as the way Uniscribe has implemented them
/// is with regular spacing glyphs, and that's the way fonts are made to work.
/// As such, we make exceptions for those four.
/// Also ignoring U+1BCA0..1BCA3. https://github.com/harfbuzz/harfbuzz/issues/503
fn char_is_default_ignorable(ch : Int32) -> Bool {
  let plane = ch >> 16
  if plane == 0 {
    // BMP
    let page = ch >> 8
    match page {
      0x00 => ch == 0x00AD
      0x03 => ch == 0x034F
      0x06 => ch == 0x061C
      0x17 => ch >= 0x17B4 && ch <= 0x17B5
      0x18 => ch >= 0x180B && ch <= 0x180E
      0x20 =>
        (ch >= 0x200B && ch <= 0x200F) ||
        (ch >= 0x202A && ch <= 0x202E) ||
        (ch >= 0x2060 && ch <= 0x206F)
      0xFE => (ch >= 0xFE00 && ch <= 0xFE0F) || ch == 0xFEFF
      0xFF => ch >= 0xFFF0 && ch <= 0xFFF8
      _ => false
    }
  } else {
    // Other planes
    match plane {
      0x01 => ch >= 0x1D173 && ch <= 0x1D17A
      0x0E => ch >= 0xE0000 && ch <= 0xE0FFF
      _ => false
    }
  }
}

///|
fn char_is_variation_selector(ch : Int32) -> Bool {
  // U+180B..180D, U+180F MONGOLIAN FREE VARIATION SELECTORs are handled in the
  // Arabic shaper. No need to match them here.
  (ch >= 0x0FE00 && ch <= 0x0FE0F) || // VARIATION SELECTOR - 1..16
  (ch >= 0xE0100 && ch <= 0xE01EF) // VARIATION SELECTOR - 17..256
}

///|
fn char_vertical(u : Int32) -> Int32? {
  match u >> 8 {
    0x20 =>
      match u {
        0x2013 => Some(0xfe32) // EN DASH
        0x2014 => Some(0xfe31) // EM DASH
        0x2025 => Some(0xfe30) // TWO DOT LEADER
        0x2026 => Some(0xfe19) // HORIZONTAL ELLIPSIS
        _ => None
      }
    0x30 =>
      match u {
        0x3001 => Some(0xfe11) // IDEOGRAPHIC COMMA
        0x3002 => Some(0xfe12) // IDEOGRAPHIC FULL STOP
        0x3008 => Some(0xfe3f) // LEFT ANGLE BRACKET
        0x3009 => Some(0xfe40) // RIGHT ANGLE BRACKET
        0x300a => Some(0xfe3d) // LEFT DOUBLE ANGLE BRACKET
        0x300b => Some(0xfe3e) // RIGHT DOUBLE ANGLE BRACKET
        0x300c => Some(0xfe41) // LEFT CORNER BRACKET
        0x300d => Some(0xfe42) // RIGHT CORNER BRACKET
        0x300e => Some(0xfe43) // LEFT WHITE CORNER BRACKET
        0x300f => Some(0xfe44) // RIGHT WHITE CORNER BRACKET
        0x3010 => Some(0xfe3b) // LEFT BLACK LENTICULAR BRACKET
        0x3011 => Some(0xfe3c) // RIGHT BLACK LENTICULAR BRACKET
        0x3014 => Some(0xfe39) // LEFT TORTOISE SHELL BRACKET
        0x3015 => Some(0xfe3a) // RIGHT TORTOISE SHELL BRACKET
        0x3016 => Some(0xfe17) // LEFT WHITE LENTICULAR BRACKET
        0x3017 => Some(0xfe18) // RIGHT WHITE LENTICULAR BRACKET
        _ => None
      }
    0xfe =>
      match u {
        0xfe4f => Some(0xfe34) // WAVY LOW LINE
        _ => None
      }
    0xff =>
      match u {
        0xff01 => Some(0xfe15) // FULLWIDTH EXCLAMATION MARK
        0xff08 => Some(0xfe35) // FULLWIDTH LEFT PARENTHESIS
        0xff09 => Some(0xfe36) // FULLWIDTH RIGHT PARENTHESIS
        0xff0c => Some(0xfe10) // FULLWIDTH COMMA
        0xff1a => Some(0xfe13) // FULLWIDTH COLON
        0xff1b => Some(0xfe14) // FULLWIDTH SEMICOLON
        0xff1f => Some(0xfe16) // FULLWIDTH QUESTION MARK
        0xff3b => Some(0xfe47) // FULLWIDTH LEFT SQUARE BRACKET
        0xff3d => Some(0xfe48) // FULLWIDTH RIGHT SQUARE BRACKET
        0xff3f => Some(0xfe33) // FULLWIDTH LOW LINE
        0xff5b => Some(0xfe37) // FULLWIDTH LEFT CURLY BRACKET
        0xff5d => Some(0xfe38) // FULLWIDTH RIGHT CURLY BRACKET
        _ => None
      }
    _ => None
  }
}

///|
const S_BASE : Int32 = 0xAC00

///|
const L_BASE : Int32 = 0x1100

///|
const V_BASE : Int32 = 0x1161

///|
const T_BASE : Int32 = 0x11A7

///|
const L_COUNT : Int32 = 19

///|
const V_COUNT : Int32 = 21

///|
const T_COUNT : Int32 = 28

///|
const N_COUNT : Int32 = 588 // V_COUNT * T_COUNT

///|
const S_COUNT : Int32 = 11172 // L_COUNT * N_COUNT

///|
fn compose(a : Int32, b : Int32) -> Int32? {
  if compose_hangul(a, b) is Some(ab) {
    return Some(ab)
  }
  let table = composition_table
  let n = table.length() / 3
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let ma = table[3 * mid]
    let mb = table[3 * mid + 1]
    if a < ma || (a == ma && b < mb) {
      continue lo, mid
    } else if a > ma || (a == ma && b > mb) {
      continue mid + 1, hi
    } else {
      break Some(table[3 * mid + 2])
    }
  } nobreak {
    None
  }
}

///|
fn compose_hangul(a : Int32, b : Int32) -> Int32? {
  let l = a
  let v = b
  if L_BASE <= l && l < L_BASE + L_COUNT && V_BASE <= v && v < V_BASE + V_COUNT {
    let r = S_BASE + (l - L_BASE) * N_COUNT + (v - V_BASE) * T_COUNT
    Some(r)
  } else if S_BASE <= l &&
    l <= S_BASE + S_COUNT - T_COUNT &&
    T_BASE <= v &&
    v < T_BASE + T_COUNT &&
    (l - S_BASE) % T_COUNT == 0 {
    let r = l + (v - T_BASE)
    Some(r)
  } else {
    None
  }
}

///|
/// Decomposes `ab` into `(a, b)` (`b` is 0 for singleton decompositions).
fn decompose(ab : Int32) -> (Int32, Int32)? {
  if decompose_hangul(ab) is Some(ab) {
    return Some(ab)
  }
  let table = decomposition_table
  let n = table.length() / 3
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let m = table[3 * mid]
    if ab < m {
      continue lo, mid
    } else if ab > m {
      continue mid + 1, hi
    } else {
      break Some((table[3 * mid + 1], table[3 * mid + 2]))
    }
  } nobreak {
    None
  }
}

///|
fn decompose_hangul(ab : Int32) -> (Int32, Int32)? {
  let si = ab - S_BASE
  if si < 0 || si >= S_COUNT {
    return None
  }
  if si % T_COUNT != 0 {
    // LV,T
    Some((S_BASE + si / T_COUNT * T_COUNT, T_BASE + si % T_COUNT))
  } else {
    // L,V
    Some((L_BASE + si / N_COUNT, V_BASE + si % N_COUNT / T_COUNT))
  }
}
