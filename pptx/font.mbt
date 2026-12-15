// Fonts as PowerPoint names and measures them.

///|
/// A font face as a run selects it.
///
/// PowerPoint, like GDI, groups faces by their legacy family name (name ID
/// 1) and picks one with the bold and italic flags, so a static "Inter
/// SemiBold" is the family "Inter SemiBold" with neither flag.
priv struct Face {
  family : String
  bold : Bool
  italic : Bool
  /// The cap height, in em.
  cap_height : Double
  /// The instance's weight from its variations, for a variable font not at
  /// one of the weights its flags can show.
  odd_weight : Bool
  /// What PowerPoint picks a substitute by where the family is not
  /// installed.
  hints : FontHints?
}

///|
/// What PowerPoint matches a substitute by when a run's typeface is not
/// installed: the `panose`, `pitchFamily` and `charset` of a `CT_TextFont`,
/// from the font's OS/2 table.
#derive(Eq)
priv struct FontHints {
  /// The PANOSE classification, as 20 hexadecimal digits; `None` where the
  /// font leaves it unset (all zero).
  panose : String?
  /// The pitch (fixed or variable) and family (roman, swiss, modern,
  /// script, decorative), as GDI's `LOGFONT` has them.
  pitch_family : Int32
  /// The Windows code pages the font covers (`ulCodePageRange1`); `None`
  /// before OS/2 version 1, which has none.
  code_pages : UInt32?
  /// Whether the font maps its characters in the Windows symbol encoding,
  /// as shaping takes them where its `cmap` has such a table.
  symbol : Bool
}

///|
/// A font's substitution hints, from its OS/2 table: the PANOSE digits,
/// the family from them (else from the IBM family class), fixed pitch from
/// the `post` table or PANOSE, and the code pages; and whether its `cmap`
/// is in the symbol encoding. A pictorial or symbolic font (Wingdings) is
/// of no family, as Windows has it.
fn hints_of(ttf : @otf.Face) -> FontHints? {
  guard ttf.raw_face().table(@otf.Tag::from_str("OS/2")) is Some(os2) &&
    os2.length() >= 42 else {
    return None
  }
  let byte = (at : Int32) => os2[at].to_int()
  let digits = (32).until(42).map(byte).collect()
  let panose = if digits.iter().all(d => d == 0) {
    None
  } else {
    Some(
      digits
      .map(d => {
        let hex = "0123456789ABCDEF"
        "\{hex[d >> 4].to_int().unsafe_to_char()}\{hex[d & 15].to_int().unsafe_to_char()}"
      })
      .join(""),
    )
  }
  let (kind, serif, proportion) = (digits[0], digits[1], digits[3])
  // The high byte of `sFamilyClass`.
  let class = byte(30)
  let by_class = match class {
    1..<=5 | 7 => FF_ROMAN
    8 => FF_SWISS
    9 => FF_DECORATIVE
    10 => FF_SCRIPT
    _ => 0
  }
  let fixed = ttf.is_monospaced() || (kind == 2 && proportion == 9)
  let family = if fixed {
    FF_MODERN
  } else {
    match kind {
      // Latin text: sans from its serif style (normal, obtuse and
      // perpendicular sans, flared, rounded), else serif.
      2 =>
        match serif {
          11..<=15 => FF_SWISS
          2..<=10 => FF_ROMAN
          _ => by_class
        }
      3 => FF_SCRIPT
      4 => FF_DECORATIVE
      // Pictorial.
      5 => 0
      _ => by_class
    }
  }
  let version = (byte(0) << 8) | byte(1)
  let code_pages = if version >= 1 && os2.length() >= 82 {
    Some(
      ((byte(78) << 24) | (byte(79) << 16) | (byte(80) << 8) | byte(81)).reinterpret_as_uint(),
    )
  } else {
    None
  }
  let symbol = match ttf.tables().cmap {
    Some(cmap) =>
      cmap.subtables
      .iter()
      .any(subtable => {
        subtable.platform_id is Windows && subtable.encoding_id.to_int() == 0
      })
    None => false
  }
  Some({
    panose,
    pitch_family: family | (if fixed { 1 } else { 2 }),
    code_pages,
    symbol,
  })
}

///|
/// GDI's font families (`FF_*`).
const FF_ROMAN = 0x10

///|
const FF_SWISS = 0x20

///|
const FF_MODERN = 0x30

///|
const FF_SCRIPT = 0x40

///|
const FF_DECORATIVE = 0x50

///|
/// The Windows character set of a code page bit of `ulCodePageRange1`, as
/// `CT_TextFont` writes it: a signed byte.
let charsets : ReadOnlyArray[(Int32, Int32)] = [
  (0, 0), // Latin 1
  (1, 238), // Latin 2
  (2, 204), // Cyrillic
  (3, 161), // Greek
  (4, 162), // Turkish
  (5, 177), // Hebrew
  (6, 178), // Arabic
  (7, 186), // Baltic
  (8, 163), // Vietnamese
  (16, 222), // Thai
  (17, 128), // Japanese
  (18, 134), // Simplified Chinese
  (19, 129), // Korean
  (20, 136), // Traditional Chinese
  (21, 130), // Korean Johab
]

///|
/// The character set a slot's font is for: the symbol one for a font in
/// the symbol encoding; else, among the code pages the font covers, the
/// one of the run's language for East Asian and complex scripts; else
/// the slot's one (a Japanese font, Korean's two counting as one), or the
/// first of Latin's for Latin; else the first of Latin's; `None` where
/// the font names no code page.
fn charset_of(hints : FontHints, slot : Slot, lang : String) -> Int32? {
  if hints.symbol {
    return Some(2)
  }
  guard hints.code_pages is Some(pages) else { return None }
  let covers = (bit : Int32) => ((pages >> bit) & 1U) != 0U
  let set = (bit : Int32) => {
    charsets
    .iter()
    .find_first(c => c.0 == bit)
    .map(c => if c.1 > 127 { c.1 - 256 } else { c.1 })
  }
  let parts = lang.split("-").map(p => p.to_owned()).collect()
  let primary = language_alias(parts.get(0).unwrap_or("").to_lower())
  // Text has a language and a region, no script.
  let traditional = primary == "yue" ||
    parts[1:].iter().any(p => p is ("TW" | "HK" | "MO"))
  let own = match (slot, primary) {
    (EastAsian, "ja") => [17]
    (EastAsian, "ko") => [19, 21]
    (EastAsian, "zh" | "yue") => if traditional { [20] } else { [18] }
    (Complex, "he" | "yi") => [5]
    (Complex, "ar" | "fa" | "ur" | "ps" | "sd" | "ug") => [6]
    (Complex, "th") => [16]
    _ => []
  }
  let latin = [0, 1, 2, 3, 4, 7, 8]
  for bit in own {
    if covers(bit) {
      return set(bit)
    }
  }
  // Korean's two code pages are one script.
  let covered = (match slot {
    Latin => latin
    EastAsian => [17, 18, 20, if covers(19) { 19 } else { 21 }]
    Complex => [6, 5, 16]
  }).filter(covers)
  // Several Chinese, Japanese and Korean pages, or Arabic and Hebrew,
  // tell no script; nor does a language for Latin (Serbian is written
  // in two).
  if covered.length() == 1 || (slot is Latin && covered.length() > 0) {
    return set(covered[0])
  }
  match latin.iter().find_first(covers) {
    Some(bit) => set(bit)
    None => None
  }
}

///|
/// The two-letter code of a three-letter language code, where it has one
/// a character set is chosen by; Cantonese stays `yue`.
fn language_alias(code : String) -> String {
  match code {
    "zho" | "chi" | "cmn" | "wuu" | "hak" | "nan" => "zh"
    "jpn" => "ja"
    "kor" => "ko"
    "heb" => "he"
    "yid" => "yi"
    "ara" | "arb" => "ar"
    "fas" | "per" | "pes" => "fa"
    "urd" => "ur"
    "pus" | "pbt" => "ps"
    "snd" => "sd"
    "uig" => "ug"
    "tha" => "th"
    code => code
  }
}

///|
/// The slot of a run PowerPoint sets a character in, by its script; a
/// character of no script (`・`) is in its language's.
fn char_slot(c : Char, lang : String) -> Slot {
  match @unicode.script(c) {
    "Common" | "Inherited" =>
      match
        language_alias(
          lang.split("-").next().unwrap_or("").to_lower().to_owned(),
        ) {
        "ja" | "ko" | "zh" | "yue" => EastAsian
        "he" | "yi" | "ar" | "fa" | "ur" | "ps" | "sd" | "ug" | "th" => Complex
        _ => Latin
      }
    "Han" | "Hiragana" | "Katakana" | "Hangul" | "Bopomofo" | "Yi" => EastAsian
    "Arabic"
    | "Hebrew"
    | "Syriac"
    | "Thaana"
    | "Nko"
    | "Thai"
    | "Lao"
    | "Khmer"
    | "Myanmar"
    | "Devanagari"
    | "Bengali"
    | "Gurmukhi"
    | "Gujarati"
    | "Oriya"
    | "Tamil"
    | "Telugu"
    | "Kannada"
    | "Malayalam"
    | "Sinhala"
    | "Tibetan" => Complex
    _ => Latin
  }
}

///|
/// A run's three typeface slots.
priv enum Slot {
  Latin
  EastAsian
  Complex
}

///|
/// A face can share Regular's legacy family without being style-linked
/// as bold (PingFang SC Semibold). A weight named by the legacy family
/// itself, such as Inter SemiBold, already selects the right face.
fn needs_bold_flag(
  legacy : String?,
  family : String,
  weight : Int32,
  subfamily : String?,
) -> Bool {
  // A standalone heavy face can still be Regular in its own family.
  weight >= 600 &&
  legacy is Some(a) &&
  a == family &&
  subfamily is Some(style) &&
  style =~ re"(?i:bold|heavy|black|demi)"
}

///|
fn face_of(font : @library.FontInstance) -> Face {
  let info = font.font().info()
  let metrics = font.metrics()
  let (family, bold, italic) = match font.ttf() {
    Some(ttf) => {
      let legacy = @library.find_name(ttf, @otf.name_id_family)
      (
        legacy.unwrap_or(info.family),
        ttf.is_bold() ||
        needs_bold_flag(
          legacy,
          info.family,
          info.variant.weight.to_number(),
          @library.find_name(ttf, @otf.name_id_subfamily),
        ),
        ttf.is_italic(),
      )
    }
    None =>
      (
        info.family,
        info.variant.weight.to_number() >= 600,
        !(info.variant.style is Normal),
      )
  }
  // A variable font's legacy name names its default instance; the weight
  // axis gives the instance's weight.
  let mut bold = bold
  let mut odd_weight = false
  let @library.FontVariations(variations) = font.variations()
  for variation in variations {
    let (@library.OpenTypeTag(tag), value) = variation
    if tag == "wght" {
      let weight = value.get().to_double()
      bold = weight >= 600.0
      odd_weight = weight != 400.0 && weight != 700.0
    }
  }
  let hints = font.ttf().bind(hints_of)
  {
    family,
    bold,
    italic,
    cap_height: metrics.cap_height.get(),
    odd_weight,
    hints,
  }
}
