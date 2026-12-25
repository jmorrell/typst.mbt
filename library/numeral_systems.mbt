// Port of `codex::numeral_systems` (typst/codex, rev 2e43ab9) and the parts
// of the `chinese-number` crate (0.7.8) it uses: various ways of displaying
// non-negative integers.

///|
/// A list of named numeral systems.
///
/// The underlying system of a named numeral system can be obtained with the
/// [NamedNumeralSystem::system] method.
#derive(Eq, Hash, Debug)
pub(all) enum NamedNumeralSystem {
  /// Decimal positional notation using Western Arabic numerals.
  Arabic
  /// Circled decimal positional notation using Western Arabic numerals.
  CircledArabic
  /// Double circled decimal positional notation using Western Arabic
  /// numerals.
  DoubleCircledArabic
  /// Lowercase Latin letters.
  LowerLatin
  /// Uppercase Latin letters.
  UpperLatin
  /// Lowercase Roman numerals.
  LowerRoman
  /// Uppercase Roman numerals.
  UpperRoman
  /// Lowercase Greek numerals.
  LowerGreek
  /// Uppercase Greek numerals.
  UpperGreek
  /// Lowercase Armenian numerals.
  LowerArmenian
  /// Uppercase Armenian numerals.
  UpperArmenian
  /// Hebrew alphabetic numerals without a gershayim or geresh.
  Hebrew
  /// Everyday ordinary simplified Chinese numerals.
  LowerSimplifiedChinese
  /// Financial ("capital") ordinary simplified Chinese numerals.
  UpperSimplifiedChinese
  /// Everyday ordinary traditional Chinese numerals.
  LowerTraditionalChinese
  /// Financial ("capital") ordinary traditional Chinese numerals.
  UpperTraditionalChinese
  /// Hiragana in the gojūon order. Includes n but excludes wi and we.
  HiraganaAiueo
  /// Hiragana in the iroha order. Includes wi and we but excludes n.
  HiraganaIroha
  /// Katakana in the gojūon order. Includes n but excludes wi and we.
  KatakanaAiueo
  /// Katakana in the iroha order. Includes wi and we but excludes n.
  KatakanaIroha
  /// Korean jamo.
  KoreanJamo
  /// Korean syllables.
  KoreanSyllable
  /// Decimal positional notation using Eastern Arabic numerals.
  EasternArabic
  /// Arabic abjad numerals.
  ArabicAbjad
  /// Decimal positional notation using Persian numerals.
  Persian
  /// Decimal positional notation using Devanagari numerals.
  Devanagari
  /// Decimal positional notation using Tibetan numerals.
  Tibetan
  /// Decimal positional notation using Bengali numerals.
  Bengali
  /// Bengali letters.
  BengaliLetters
  /// Symbols: `*`, `†`, `‡`, `§`, `¶`, `‖`.
  Symbols
}

///|
/// All named numeral systems, in declaration order.
pub fn NamedNumeralSystem::all() -> Array[NamedNumeralSystem] {
  [
    Arabic,
    CircledArabic,
    DoubleCircledArabic,
    LowerLatin,
    UpperLatin,
    LowerRoman,
    UpperRoman,
    LowerGreek,
    UpperGreek,
    LowerArmenian,
    UpperArmenian,
    Hebrew,
    LowerSimplifiedChinese,
    UpperSimplifiedChinese,
    LowerTraditionalChinese,
    UpperTraditionalChinese,
    HiraganaAiueo,
    HiraganaIroha,
    KatakanaAiueo,
    KatakanaIroha,
    KoreanJamo,
    KoreanSyllable,
    EasternArabic,
    ArabicAbjad,
    Persian,
    Devanagari,
    Tibetan,
    Bengali,
    BengaliLetters,
    Symbols,
  ]
}

///|
/// Returns the name of a named numeral system.
pub fn NamedNumeralSystem::name(self : NamedNumeralSystem) -> String {
  match self {
    Arabic => "arabic"
    CircledArabic => "arabic.o"
    DoubleCircledArabic => "arabic.oo"
    LowerLatin => "latin"
    UpperLatin => "Latin"
    LowerRoman => "roman"
    UpperRoman => "Roman"
    LowerGreek => "greek"
    UpperGreek => "Greek"
    LowerArmenian => "armenian"
    UpperArmenian => "Armenian"
    Hebrew => "hebrew"
    LowerSimplifiedChinese => "chinese.simple"
    UpperSimplifiedChinese => "Chinese.simple"
    LowerTraditionalChinese => "chinese.trad"
    UpperTraditionalChinese => "Chinese.trad"
    HiraganaAiueo => "hiragana.aiueo"
    HiraganaIroha => "hiragana.iroha"
    KatakanaAiueo => "katakana.aiueo"
    KatakanaIroha => "katakana.iroha"
    KoreanJamo => "korean.jamo"
    KoreanSyllable => "korean.syllable"
    EasternArabic => "arabic.eastern"
    ArabicAbjad => "arabic.abjad"
    Persian => "persian"
    Devanagari => "devanagari"
    Tibetan => "tibetan"
    Bengali => "bengali"
    BengaliLetters => "bengali.letter"
    Symbols => "symbol"
  }
}

///|
/// Returns the named numeral system associated with a name, if any.
pub fn NamedNumeralSystem::from_name(name : String) -> NamedNumeralSystem? {
  for system in NamedNumeralSystem::all() {
    if system.name() == name {
      return Some(system)
    }
  }
  None
}

///|
/// Returns the optional shorthand for a named numeral system.
///
/// A shorthand is a short string that identifies a named numeral system,
/// such as `"I"` for upper Roman numerals. Usually, this is the number one
/// represented in the system.
pub fn NamedNumeralSystem::shorthand(self : NamedNumeralSystem) -> String? {
  match self {
    Arabic => Some("1")
    CircledArabic => Some("①")
    DoubleCircledArabic => Some("⓵")
    LowerLatin => Some("a")
    UpperLatin => Some("A")
    LowerRoman => Some("i")
    UpperRoman => Some("I")
    LowerGreek => Some("α")
    UpperGreek => Some("Α")
    LowerArmenian => Some("ա")
    UpperArmenian => Some("Ա")
    Hebrew => Some("א")
    LowerSimplifiedChinese => Some("一")
    UpperSimplifiedChinese => Some("壹")
    LowerTraditionalChinese => None
    UpperTraditionalChinese => None
    HiraganaAiueo => Some("あ")
    HiraganaIroha => Some("い")
    KatakanaAiueo => Some("ア")
    KatakanaIroha => Some("イ")
    KoreanJamo => Some("ㄱ")
    KoreanSyllable => Some("가")
    EasternArabic => Some("١")
    ArabicAbjad => Some("أ")
    Persian => Some("۱")
    Devanagari => Some("१")
    Tibetan => Some("༡")
    Bengali => Some("১")
    BengaliLetters => Some("ক")
    Symbols => Some("*")
  }
}

///|
/// Returns the named numeral system associated with a shorthand.
pub fn NamedNumeralSystem::from_shorthand(
  shorthand : String,
) -> NamedNumeralSystem? {
  shorthand_systems().get(shorthand)
}

///|
/// The systems by shorthand (the first system with a given shorthand wins,
/// like upstream's linear search over all systems).
let shorthand_systems_cell : Ref[Map[String, NamedNumeralSystem]?] = { val: None, }

///|
fn shorthand_systems() -> Map[String, NamedNumeralSystem] {
  match shorthand_systems_cell.val {
    Some(map) => map
    None => {
      let map = Map([])
      for system in NamedNumeralSystem::all() {
        if system.shorthand() is Some(shorthand) && !map.contains(shorthand) {
          map[shorthand] = system
        }
      }
      shorthand_systems_cell.val = Some(map)
      map
    }
  }
}

///|
let numeral_tables_bytes : Bytes = b"\x010\x011\x012\x013\x014\x015\x016\x017\x018\x019\x03\xe2\x93\xaa\x03\xe2\x91\xa0\x03\xe2\x91\xa1\x03\xe2\x91\xa2\x03\xe2\x91\xa3\x03\xe2\x91\xa4\x03\xe2\x91\xa5\x03\xe2\x91\xa6\x03\xe2\x91\xa7\x03\xe2\x91\xa8\x03\xe2\x91\xa9\x03\xe2\x91\xaa\x03\xe2\x91\xab\x03\xe2\x91\xac\x03\xe2\x91\xad\x03\xe2\x91\xae\x03\xe2\x91\xaf\x03\xe2\x91\xb0\x03\xe2\x91\xb1\x03\xe2\x91\xb2\x03\xe2\x91\xb3\x03\xe3\x89\x91\x03\xe3\x89\x92\x03\xe3\x89\x93\x03\xe3\x89\x94\x03\xe3\x89\x95\x03\xe3\x89\x96\x03\xe3\x89\x97\x03\xe3\x89\x98\x03\xe3\x89\x99\x03\xe3\x89\x9a\x03\xe3\x89\x9b\x03\xe3\x89\x9c\x03\xe3\x89\x9d\x03\xe3\x89\x9e\x03\xe3\x89\x9f\x03\xe3\x8a\xb1\x03\xe3\x8a\xb2\x03\xe3\x8a\xb3\x03\xe3\x8a\xb4\x03\xe3\x8a\xb5\x03\xe3\x8a\xb6\x03\xe3\x8a\xb7\x03\xe3\x8a\xb8\x03\xe3\x8a\xb9\x03\xe3\x8a\xba\x03\xe3\x8a\xbb\x03\xe3\x8a\xbc\x03\xe3\x8a\xbd\x03\xe3\x8a\xbe\x03\xe3\x8a\xbf\x03\xe2\x93\xb5\x03\xe2\x93\xb6\x03\xe2\x93\xb7\x03\xe2\x93\xb8\x03\xe2\x93\xb9\x03\xe2\x93\xba\x03\xe2\x93\xbb\x03\xe2\x93\xbc\x03\xe2\x93\xbd\x03\xe2\x93\xbe\x01a\x01b\x01c\x01d\x01e\x01f\x01g\x01h\x01i\x01j\x01k\x01l\x01m\x01n\x01o\x01p\x01q\x01r\x01s\x01t\x01u\x01v\x01w\x01x\x01y\x01z\x01A\x01B\x01C\x01D\x01E\x01F\x01G\x01H\x01I\x01J\x01K\x01L\x01M\x01N\x01O\x01P\x01Q\x01R\x01S\x01T\x01U\x01V\x01W\x01X\x01Y\x01Z\x03\xe3\x81\x82\x03\xe3\x81\x84\x03\xe3\x81\x86\x03\xe3\x81\x88\x03\xe3\x81\x8a\x03\xe3\x81\x8b\x03\xe3\x81\x8d\x03\xe3\x81\x8f\x03\xe3\x81\x91\x03\xe3\x81\x93\x03\xe3\x81\x95\x03\xe3\x81\x97\x03\xe3\x81\x99\x03\xe3\x81\x9b\x03\xe3\x81\x9d\x03\xe3\x81\x9f\x03\xe3\x81\xa1\x03\xe3\x81\xa4\x03\xe3\x81\xa6\x03\xe3\x81\xa8\x03\xe3\x81\xaa\x03\xe3\x81\xab\x03\xe3\x81\xac\x03\xe3\x81\xad\x03\xe3\x81\xae\x03\xe3\x81\xaf\x03\xe3\x81\xb2\x03\xe3\x81\xb5\x03\xe3\x81\xb8\x03\xe3\x81\xbb\x03\xe3\x81\xbe\x03\xe3\x81\xbf\x03\xe3\x82\x80\x03\xe3\x82\x81\x03\xe3\x82\x82\x03\xe3\x82\x84\x03\xe3\x82\x86\x03\xe3\x82\x88\x03\xe3\x82\x89\x03\xe3\x82\x8a\x03\xe3\x82\x8b\x03\xe3\x82\x8c\x03\xe3\x82\x8d\x03\xe3\x82\x8f\x03\xe3\x82\x92\x03\xe3\x82\x93\x03\xe3\x81\x84\x03\xe3\x82\x8d\x03\xe3\x81\xaf\x03\xe3\x81\xab\x03\xe3\x81\xbb\x03\xe3\x81\xb8\x03\xe3\x81\xa8\x03\xe3\x81\xa1\x03\xe3\x82\x8a\x03\xe3\x81\xac\x03\xe3\x82\x8b\x03\xe3\x82\x92\x03\xe3\x82\x8f\x03\xe3\x81\x8b\x03\xe3\x82\x88\x03\xe3\x81\x9f\x03\xe3\x82\x8c\x03\xe3\x81\x9d\x03\xe3\x81\xa4\x03\xe3\x81\xad\x03\xe3\x81\xaa\x03\xe3\x82\x89\x03\xe3\x82\x80\x03\xe3\x81\x86\x03\xe3\x82\x90\x03\xe3\x81\xae\x03\xe3\x81\x8a\x03\xe3\x81\x8f\x03\xe3\x82\x84\x03\xe3\x81\xbe\x03\xe3\x81\x91\x03\xe3\x81\xb5\x03\xe3\x81\x93\x03\xe3\x81\x88\x03\xe3\x81\xa6\x03\xe3\x81\x82\x03\xe3\x81\x95\x03\xe3\x81\x8d\x03\xe3\x82\x86\x03\xe3\x82\x81\x03\xe3\x81\xbf\x03\xe3\x81\x97\x03\xe3\x82\x91\x03\xe3\x81\xb2\x03\xe3\x82\x82\x03\xe3\x81\x9b\x03\xe3\x81\x99\x03\xe3\x82\xa2\x03\xe3\x82\xa4\x03\xe3\x82\xa6\x03\xe3\x82\xa8\x03\xe3\x82\xaa\x03\xe3\x82\xab\x03\xe3\x82\xad\x03\xe3\x82\xaf\x03\xe3\x82\xb1\x03\xe3\x82\xb3\x03\xe3\x82\xb5\x03\xe3\x82\xb7\x03\xe3\x82\xb9\x03\xe3\x82\xbb\x03\xe3\x82\xbd\x03\xe3\x82\xbf\x03\xe3\x83\x81\x03\xe3\x83\x84\x03\xe3\x83\x86\x03\xe3\x83\x88\x03\xe3\x83\x8a\x03\xe3\x83\x8b\x03\xe3\x83\x8c\x03\xe3\x83\x8d\x03\xe3\x83\x8e\x03\xe3\x83\x8f\x03\xe3\x83\x92\x03\xe3\x83\x95\x03\xe3\x83\x98\x03\xe3\x83\x9b\x03\xe3\x83\x9e\x03\xe3\x83\x9f\x03\xe3\x83\xa0\x03\xe3\x83\xa1\x03\xe3\x83\xa2\x03\xe3\x83\xa4\x03\xe3\x83\xa6\x03\xe3\x83\xa8\x03\xe3\x83\xa9\x03\xe3\x83\xaa\x03\xe3\x83\xab\x03\xe3\x83\xac\x03\xe3\x83\xad\x03\xe3\x83\xaf\x03\xe3\x83\xb2\x03\xe3\x83\xb3\x03\xe3\x82\xa4\x03\xe3\x83\xad\x03\xe3\x83\x8f\x03\xe3\x83\x8b\x03\xe3\x83\x9b\x03\xe3\x83\x98\x03\xe3\x83\x88\x03\xe3\x83\x81\x03\xe3\x83\xaa\x03\xe3\x83\x8c\x03\xe3\x83\xab\x03\xe3\x83\xb2\x03\xe3\x83\xaf\x03\xe3\x82\xab\x03\xe3\x83\xa8\x03\xe3\x82\xbf\x03\xe3\x83\xac\x03\xe3\x82\xbd\x03\xe3\x83\x84\x03\xe3\x83\x8d\x03\xe3\x83\x8a\x03\xe3\x83\xa9\x03\xe3\x83\xa0\x03\xe3\x82\xa6\x03\xe3\x83\xb0\x03\xe3\x83\x8e\x03\xe3\x82\xaa\x03\xe3\x82\xaf\x03\xe3\x83\xa4\x03\xe3\x83\x9e\x03\xe3\x82\xb1\x03\xe3\x83\x95\x03\xe3\x82\xb3\x03\xe3\x82\xa8\x03\xe3\x83\x86\x03\xe3\x82\xa2\x03\xe3\x82\xb5\x03\xe3\x82\xad\x03\xe3\x83\xa6\x03\xe3\x83\xa1\x03\xe3\x83\x9f\x03\xe3\x82\xb7\x03\xe3\x83\xb1\x03\xe3\x83\x92\x03\xe3\x83\xa2\x03\xe3\x82\xbb\x03\xe3\x82\xb9\x03\xe3\x84\xb1\x03\xe3\x84\xb4\x03\xe3\x84\xb7\x03\xe3\x84\xb9\x03\xe3\x85\x81\x03\xe3\x85\x82\x03\xe3\x85\x85\x03\xe3\x85\x87\x03\xe3\x85\x88\x03\xe3\x85\x8a\x03\xe3\x85\x8b\x03\xe3\x85\x8c\x03\xe3\x85\x8d\x03\xe3\x85\x8e\x03\xea\xb0\x80\x03\xeb\x82\x98\x03\xeb\x8b\xa4\x03\xeb\x9d\xbc\x03\xeb\xa7\x88\x03\xeb\xb0\x94\x03\xec\x82\xac\x03\xec\x95\x84\x03\xec\x9e\x90\x03\xec\xb0\xa8\x03\xec\xb9\xb4\x03\xed\x83\x80\x03\xed\x8c\x8c\x03\xed\x95\x98\x02\xd9\xa0\x02\xd9\xa1\x02\xd9\xa2\x02\xd9\xa3\x02\xd9\xa4\x02\xd9\xa5\x02\xd9\xa6\x02\xd9\xa7\x02\xd9\xa8\x02\xd9\xa9\x02\xd8\xa3\x02\xd8\xa8\x02\xd8\xac\x02\xd8\xaf\x05\xd9\x87\xe2\x80\x8d\x02\xd9\x88\x02\xd8\xb2\x02\xd8\xad\x02\xd8\xb7\x02\xd9\x8a\x02\xd9\x83\x02\xd9\x84\x02\xd9\x85\x02\xd9\x86\x02\xd8\xb3\x02\xd8\xb9\x02\xd9\x81\x02\xd8\xb5\x02\xd9\x82\x02\xd8\xb1\x02\xd8\xb4\x02\xd8\xaa\x02\xd8\xab\x02\xd8\xae\x02\xd8\xb0\x02\xd8\xb6\x02\xd8\xb8\x02\xd8\xba\x02\xdb\xb0\x02\xdb\xb1\x02\xdb\xb2\x02\xdb\xb3\x02\xdb\xb4\x02\xdb\xb5\x02\xdb\xb6\x02\xdb\xb7\x02\xdb\xb8\x02\xdb\xb9\x03\xe0\xa5\xa6\x03\xe0\xa5\xa7\x03\xe0\xa5\xa8\x03\xe0\xa5\xa9\x03\xe0\xa5\xaa\x03\xe0\xa5\xab\x03\xe0\xa5\xac\x03\xe0\xa5\xad\x03\xe0\xa5\xae\x03\xe0\xa5\xaf\x03\xe0\xbc\xa0\x03\xe0\xbc\xa1\x03\xe0\xbc\xa2\x03\xe0\xbc\xa3\x03\xe0\xbc\xa4\x03\xe0\xbc\xa5\x03\xe0\xbc\xa6\x03\xe0\xbc\xa7\x03\xe0\xbc\xa8\x03\xe0\xbc\xa9\x03\xe0\xa7\xa6\x03\xe0\xa7\xa7\x03\xe0\xa7\xa8\x03\xe0\xa7\xa9\x03\xe0\xa7\xaa\x03\xe0\xa7\xab\x03\xe0\xa7\xac\x03\xe0\xa7\xad\x03\xe0\xa7\xae\x03\xe0\xa7\xaf\x03\xe0\xa6\x95\x03\xe0\xa6\x96\x03\xe0\xa6\x97\x03\xe0\xa6\x98\x03\xe0\xa6\x99\x03\xe0\xa6\x9a\x03\xe0\xa6\x9b\x03\xe0\xa6\x9c\x03\xe0\xa6\x9d\x03\xe0\xa6\x9e\x03\xe0\xa6\x9f\x03\xe0\xa6\xa0\x03\xe0\xa6\xa1\x03\xe0\xa6\xa2\x03\xe0\xa6\xa3\x03\xe0\xa6\xa4\x03\xe0\xa6\xa5\x03\xe0\xa6\xa6\x03\xe0\xa6\xa7\x03\xe0\xa6\xa8\x03\xe0\xa6\xaa\x03\xe0\xa6\xab\x03\xe0\xa6\xac\x03\xe0\xa6\xad\x03\xe0\xa6\xae\x03\xe0\xa6\xaf\x03\xe0\xa6\xb0\x03\xe0\xa6\xb2\x03\xe0\xa6\xb6\x03\xe0\xa6\xb7\x03\xe0\xa6\xb8\x03\xe0\xa6\xb9\x01*\x03\xe2\x80\xa0\x03\xe2\x80\xa1\x02\xc2\xa7\x02\xc2\xb6\x03\xe2\x80\x96\x03m\xcc\x85\xc0\x84=\x03d\xcc\x85\xa0\xc2\x1e\x03c\xcc\x85\xa0\x8d\x06\x03l\xcc\x85\xd0\x86\x03\x03x\xcc\x85\x90N\x03v\xcc\x85\x88'\x06i\xcc\x85v\xcc\x85\xa0\x1f\x01m\xe8\x07\x02cm\x84\x07\x01d\xf4\x03\x02cd\x90\x03\x01cd\x02xcZ\x01l2\x02xl(\x01x\x0a\x02ix\x09\x01v\x05\x02iv\x04\x01i\x01\x01n\x00\x03M\xcc\x85\xc0\x84=\x03D\xcc\x85\xa0\xc2\x1e\x03C\xcc\x85\xa0\x8d\x06\x03L\xcc\x85\xd0\x86\x03\x03X\xcc\x85\x90N\x03V\xcc\x85\x88'\x06I\xcc\x85V\xcc\x85\xa0\x1f\x01M\xe8\x07\x02CM\x84\x07\x01D\xf4\x03\x02CD\x90\x03\x01Cd\x02XCZ\x01L2\x02XL(\x01X\x0a\x02IX\x09\x01V\x05\x02IV\x04\x01I\x01\x01N\x00\x04\xcd\xb5\xce\xb8\xa8F\x04\xcd\xb5\xce\xb7\xc0>\x04\xcd\xb5\xce\xb6\xd86\x04\xcd\xb5\xcf\x9b\xf0.\x04\xcd\xb5\xce\xb5\x88'\x04\xcd\xb5\xce\xb4\xa0\x1f\x04\xcd\xb5\xce\xb3\xb8\x17\x04\xcd\xb5\xce\xb2\xd0\x0f\x04\xcd\xb5\xce\xb1\xe8\x07\x02\xcf\xa1\x84\x07\x02\xcf\x89\xa0\x06\x02\xcf\x88\xbc\x05\x02\xcf\x87\xd8\x04\x02\xcf\x86\xf4\x03\x02\xcf\x85\x90\x03\x02\xcf\x84\xac\x02\x02\xcf\x83\xc8\x01\x02\xcf\x81d\x02\xcf\x9fZ\x02\xcf\x80P\x02\xce\xbfF\x02\xce\xbe<\x02\xce\xbd2\x02\xce\xbc(\x02\xce\xbb\x1e\x02\xce\xba\x14\x02\xce\xb9\x0a\x02\xce\xb8\x09\x02\xce\xb7\x08\x02\xce\xb6\x07\x04\xcf\x83\xcf\x84\x06\x02\xce\xb5\x05\x02\xce\xb4\x04\x02\xce\xb3\x03\x02\xce\xb2\x02\x02\xce\xb1\x01\x04\xf0\x90\x86\x8a\x00\x04\xcd\xb5\xce\x98\xa8F\x04\xcd\xb5\xce\x97\xc0>\x04\xcd\xb5\xce\x96\xd86\x04\xcd\xb5\xcf\x9a\xf0.\x04\xcd\xb5\xce\x95\x88'\x04\xcd\xb5\xce\x94\xa0\x1f\x04\xcd\xb5\xce\x93\xb8\x17\x04\xcd\xb5\xce\x92\xd0\x0f\x04\xcd\xb5\xce\x91\xe8\x07\x02\xcf\xa0\x84\x07\x02\xce\xa9\xa0\x06\x02\xce\xa8\xbc\x05\x02\xce\xa7\xd8\x04\x02\xce\xa6\xf4\x03\x02\xce\xa5\x90\x03\x02\xce\xa4\xac\x02\x02\xce\xa3\xc8\x01\x02\xce\xa1d\x02\xcf\x9eZ\x02\xce\xa0P\x02\xce\x9fF\x02\xce\x9e<\x02\xce\x9d2\x02\xce\x9c(\x02\xce\x9b\x1e\x02\xce\x9a\x14\x02\xce\x99\x0a\x02\xce\x98\x09\x02\xce\x97\x08\x02\xce\x96\x07\x04\xce\xa3\xce\xa4\x06\x02\xce\x95\x05\x02\xce\x94\x04\x02\xce\x93\x03\x02\xce\x92\x02\x02\xce\x91\x01\x04\xf0\x90\x86\x8a\x00\x02\xd6\x84\xa8F\x02\xd6\x83\xc0>\x02\xd6\x82\xd86\x02\xd6\x81\xf0.\x02\xd6\x80\x88'\x02\xd5\xbf\xa0\x1f\x02\xd5\xbe\xb8\x17\x02\xd5\xbd\xd0\x0f\x02\xd5\xbc\xe8\x07\x02\xd5\xbb\x84\x07\x02\xd5\xba\xa0\x06\x02\xd5\xb9\xbc\x05\x02\xd5\xb8\xd8\x04\x02\xd5\xb7\xf4\x03\x02\xd5\xb6\x90\x03\x02\xd5\xb5\xac\x02\x02\xd5\xb4\xc8\x01\x02\xd5\xb3d\x02\xd5\xb2Z\x02\xd5\xb1P\x02\xd5\xb0F\x02\xd5\xaf<\x02\xd5\xae2\x02\xd5\xad(\x02\xd5\xac\x1e\x02\xd5\xab\x14\x02\xd5\xaa\x0a\x02\xd5\xa9\x09\x02\xd5\xa8\x08\x02\xd5\xa7\x07\x02\xd5\xa6\x06\x02\xd5\xa5\x05\x02\xd5\xa4\x04\x02\xd5\xa3\x03\x02\xd5\xa2\x02\x02\xd5\xa1\x01\x02\xd5\x94\xa8F\x02\xd5\x93\xc0>\x02\xd5\x92\xd86\x02\xd5\x91\xf0.\x02\xd5\x90\x88'\x02\xd5\x8f\xa0\x1f\x02\xd5\x8e\xb8\x17\x02\xd5\x8d\xd0\x0f\x02\xd5\x8c\xe8\x07\x02\xd5\x8b\x84\x07\x02\xd5\x8a\xa0\x06\x02\xd5\x89\xbc\x05\x02\xd5\x88\xd8\x04\x02\xd5\x87\xf4\x03\x02\xd5\x86\x90\x03\x02\xd5\x85\xac\x02\x02\xd5\x84\xc8\x01\x02\xd5\x83d\x02\xd5\x82Z\x02\xd5\x81P\x02\xd5\x80F\x02\xd4\xbf<\x02\xd4\xbe2\x02\xd4\xbd(\x02\xd4\xbc\x1e\x02\xd4\xbb\x14\x02\xd4\xba\x0a\x02\xd4\xb9\x09\x02\xd4\xb8\x08\x02\xd4\xb7\x07\x02\xd4\xb6\x06\x02\xd4\xb5\x05\x02\xd4\xb4\x04\x02\xd4\xb3\x03\x02\xd4\xb2\x02\x02\xd4\xb1\x01\x02\xd7\xaa\x90\x03\x02\xd7\xa9\xac\x02\x02\xd7\xa8\xc8\x01\x02\xd7\xa7d\x02\xd7\xa6Z\x02\xd7\xa4P\x02\xd7\xa2F\x02\xd7\xa1<\x02\xd7\xa02\x02\xd7\x9e(\x02\xd7\x9c\x1e\x02\xd7\x9b\x14\x04\xd7\x99\xd7\x98\x13\x04\xd7\x99\xd7\x97\x12\x04\xd7\x99\xd7\x96\x11\x04\xd7\x98\xd7\x96\x10\x04\xd7\x98\xd7\x95\x0f\x02\xd7\x99\x0a\x02\xd7\x98\x09\x02\xd7\x97\x08\x02\xd7\x96\x07\x02\xd7\x95\x06\x02\xd7\x94\x05\x02\xd7\x93\x04\x02\xd7\x92\x03\x02\xd7\x91\x02\x02\xd7\x90\x01"

///|
fn numeral_decode_strs(off : Int32, count : Int32) -> ReadOnlyArray[String] {
  let b = numeral_tables_bytes
  let arr : Array[String] = Array(capacity=count)
  let mut p = off
  for _ in 0..<count {
    let len = b[p].to_int()
    p += 1
    arr.push(@utf8.decode_lossy(b[p:p + len]))
    p += len
  }
  ReadOnlyArray::from_array(arr[:])
}

///|
fn numeral_decode_pairs(off : Int32, count : Int32) -> ReadOnlyArray[(String, UInt64)] {
  let b = numeral_tables_bytes
  let arr : Array[(String, UInt64)] = Array(capacity=count)
  let mut p = off
  for _ in 0..<count {
    let len = b[p].to_int()
    p += 1
    let s = @utf8.decode_lossy(b[p:p + len])
    p += len
    let mut w : UInt64 = 0
    let mut shift = 0
    while true {
      let byte = b[p].to_int()
      p += 1
      w = w | ((byte & 0x7F).to_uint64() << shift)
      if (byte & 0x80) == 0 {
        break
      }
      shift += 7
    }
    arr.push((s, w))
  }
  ReadOnlyArray::from_array(arr[:])
}

///|
let numeral_str_cache : FixedArray[ReadOnlyArray[String]?] = FixedArray::make(19, None)

///|
let numeral_pair_cache : FixedArray[ReadOnlyArray[(String, UInt64)]?] = FixedArray::make(7, None)

///|
fn get_numeral_strs(slot : Int32, off : Int32, count : Int32) -> ReadOnlyArray[String] {
  match numeral_str_cache[slot] {
    Some(a) => a
    None => {
      let a = numeral_decode_strs(off, count)
      numeral_str_cache[slot] = Some(a)
      a
    }
  }
}

///|
fn get_numeral_pairs(slot : Int32, off : Int32, count : Int32) -> ReadOnlyArray[(String, UInt64)] {
  match numeral_pair_cache[slot] {
    Some(a) => a
    None => {
      let a = numeral_decode_pairs(off, count)
      numeral_pair_cache[slot] = Some(a)
      a
    }
  }
}

///|
fn positional_arabic() -> ReadOnlyArray[String] {
  get_numeral_strs(0, 0, 10)
}

///|
fn fixed_circled_arabic() -> ReadOnlyArray[String] {
  get_numeral_strs(1, 20, 51)
}

///|
fn zeroless_double_circled_arabic() -> ReadOnlyArray[String] {
  get_numeral_strs(2, 224, 10)
}

///|
fn bijective_lower_latin() -> ReadOnlyArray[String] {
  get_numeral_strs(3, 264, 26)
}

///|
fn bijective_upper_latin() -> ReadOnlyArray[String] {
  get_numeral_strs(4, 316, 26)
}

///|
fn bijective_hiragana_aiueo() -> ReadOnlyArray[String] {
  get_numeral_strs(5, 368, 46)
}

///|
fn bijective_hiragana_iroha() -> ReadOnlyArray[String] {
  get_numeral_strs(6, 552, 47)
}

///|
fn bijective_katakana_aiueo() -> ReadOnlyArray[String] {
  get_numeral_strs(7, 740, 46)
}

///|
fn bijective_katakana_iroha() -> ReadOnlyArray[String] {
  get_numeral_strs(8, 924, 47)
}

///|
fn bijective_korean_jamo() -> ReadOnlyArray[String] {
  get_numeral_strs(9, 1112, 14)
}

///|
fn bijective_korean_syllable() -> ReadOnlyArray[String] {
  get_numeral_strs(10, 1168, 14)
}

///|
fn positional_eastern_arabic() -> ReadOnlyArray[String] {
  get_numeral_strs(11, 1224, 10)
}

///|
fn bijective_arabic_abjad() -> ReadOnlyArray[String] {
  get_numeral_strs(12, 1254, 28)
}

///|
fn positional_persian() -> ReadOnlyArray[String] {
  get_numeral_strs(13, 1341, 10)
}

///|
fn positional_devanagari() -> ReadOnlyArray[String] {
  get_numeral_strs(14, 1371, 10)
}

///|
fn positional_tibetan() -> ReadOnlyArray[String] {
  get_numeral_strs(15, 1411, 10)
}

///|
fn positional_bengali() -> ReadOnlyArray[String] {
  get_numeral_strs(16, 1451, 10)
}

///|
fn bijective_bengali_letters() -> ReadOnlyArray[String] {
  get_numeral_strs(17, 1491, 32)
}

///|
fn symbolic_symbols() -> ReadOnlyArray[String] {
  get_numeral_strs(18, 1619, 6)
}

///|
fn additive_lower_roman() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(0, 1639, 21)
}

///|
fn additive_upper_roman() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(1, 1740, 21)
}

///|
fn additive_lower_greek() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(2, 1841, 37)
}

///|
fn additive_upper_greek() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(3, 2028, 37)
}

///|
fn additive_lower_armenian() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(4, 2215, 36)
}

///|
fn additive_upper_armenian() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(5, 2376, 36)
}

///|
fn additive_hebrew() -> ReadOnlyArray[(String, UInt64)] {
  get_numeral_pairs(6, 2537, 27)
}

///|
/// Returns the underlying numeral system of a named numeral system.
pub fn NamedNumeralSystem::system(self : NamedNumeralSystem) -> NumeralSystem {
  match self {
    Arabic => Positional(positional_arabic())
    CircledArabic => Fixed(fixed_circled_arabic())
    DoubleCircledArabic => ZerolessFixed(zeroless_double_circled_arabic())
    LowerLatin => Bijective(bijective_lower_latin())
    UpperLatin => Bijective(bijective_upper_latin())
    LowerRoman => Additive(additive_lower_roman())
    UpperRoman => Additive(additive_upper_roman())
    LowerGreek => Additive(additive_lower_greek())
    UpperGreek => Additive(additive_upper_greek())
    LowerArmenian => Additive(additive_lower_armenian())
    UpperArmenian => Additive(additive_upper_armenian())
    Hebrew => Additive(additive_hebrew())
    LowerSimplifiedChinese => Chinese(Simple, Lower)
    UpperSimplifiedChinese => Chinese(Simple, Upper)
    LowerTraditionalChinese => Chinese(Traditional, Lower)
    UpperTraditionalChinese => Chinese(Traditional, Upper)
    HiraganaAiueo => Bijective(bijective_hiragana_aiueo())
    HiraganaIroha => Bijective(bijective_hiragana_iroha())
    KatakanaAiueo => Bijective(bijective_katakana_aiueo())
    KatakanaIroha => Bijective(bijective_katakana_iroha())
    KoreanJamo => Bijective(bijective_korean_jamo())
    KoreanSyllable => Bijective(bijective_korean_syllable())
    EasternArabic => Positional(positional_eastern_arabic())
    ArabicAbjad => Bijective(bijective_arabic_abjad())
    Persian => Positional(positional_persian())
    Devanagari => Positional(positional_devanagari())
    Tibetan => Positional(positional_tibetan())
    Bengali => Positional(positional_bengali())
    BengaliLetters => Bijective(bijective_bengali_letters())
    Symbols => Symbolic(symbolic_symbols())
  }
}

///|
/// The Chinese script variant (upstream `chinese_variant::ChineseVariant`).
#derive(Eq, Debug)
pub(all) enum ChineseVariant {
  Traditional
  Simple
}

///|
/// Upper or lower case Chinese numerals (upstream
/// `chinese_number::ChineseCase`).
#derive(Eq, Debug)
pub(all) enum ChineseCase {
  Upper
  Lower
}

///|
/// A numeral system.
pub(all) enum NumeralSystem {
  /// A positional numeral system with the given digits, from zero upwards.
  Positional(ReadOnlyArray[String])
  /// A bijective numeral system with the given digits, from one upwards.
  Bijective(ReadOnlyArray[String])
  /// An additive numeral system with the given numerals and their weights,
  /// in decreasing order of weight.
  Additive(ReadOnlyArray[(String, UInt64)])
  /// A symbolic numeral system: symbols are repeated to count past their
  /// number.
  Symbolic(ReadOnlyArray[String])
  /// A fixed set of symbols, from zero upwards.
  Fixed(ReadOnlyArray[String])
  /// A fixed set of symbols, from one upwards.
  ZerolessFixed(ReadOnlyArray[String])
  /// Chinese numerals.
  Chinese(ChineseVariant, ChineseCase)
}

///|
/// An error that occurs when representing a number in a numeral system.
#derive(Eq, Debug)
pub(all) enum RepresentationError {
  /// Zero cannot be represented.
  Zero
  /// The number is too large.
  TooLarge
}

///|
/// Represents the number in this numeral system.
pub fn NumeralSystem::represent(
  self : NumeralSystem,
  number : UInt64,
) -> Result[String, RepresentationError] {
  match self {
    Positional(_) | Chinese(_, _) => ()
    Bijective(_) | Symbolic(_) => if number == 0 { return Err(Zero) }
    Additive(numerals) =>
      if number == 0 && !(numerals.last() is Some((_, 0))) {
        return Err(Zero)
      }
    Fixed(symbols) =>
      if number >= symbols.length().to_uint64() {
        return Err(TooLarge)
      }
    ZerolessFixed(symbols) => {
      if number == 0 {
        return Err(Zero)
      }
      if number > symbols.length().to_uint64() {
        return Err(TooLarge)
      }
    }
  }
  Ok(represent_number(self, number))
}

///|
/// Rust's `u64::ilog`.
fn ilog_u64(n : UInt64, base : UInt64) -> UInt32 {
  let mut n = n
  let mut log = 0U
  while n >= base {
    n = n / base
    log += 1
  }
  log
}

///|
/// Rust's `u64::pow` (wrapping).
fn pow_u64(base : UInt64, exp : UInt32) -> UInt64 {
  let mut out = 1UL
  for _ in 0U..<exp {
    out = out * base
  }
  out
}

///|
/// Writes the digits of `n` (of the given size) positionally.
fn write_positional(
  f : StringBuilder,
  digits : ReadOnlyArray[String],
  n : UInt64,
  size : UInt32,
) -> Unit {
  let radix = digits.length().to_uint64()
  let mut n = n
  // The place value of the most significant digit. For a number of size 1,
  // the MSD's place is the ones place, hence `- 1`.
  let mut msd_place = pow_u64(radix, size - 1)
  for _ in 0U..<size {
    let msd = n / msd_place
    f.write_string(digits[msd.to_int()])
    n -= msd * msd_place
    msd_place /= radix
  }
}

///|
fn represent_number(system : NumeralSystem, number : UInt64) -> String {
  let f = StringBuilder()
  match system {
    Positional(digits) => {
      let n = number
      if n == 0 {
        return digits[0]
      }
      let radix = digits.length().to_uint64()
      let size = ilog_u64(n, radix) + 1
      write_positional(f, digits, n, size)
    }
    Bijective(digits) => {
      let mut n = number
      let radix = digits.length().to_uint64()
      // Number of digits when representing `n` in this system.
      let size = ilog_u64((n + 1) * (radix - 1), radix)
      // Remove from `n` the number consisting of `size - 1` ones in
      // base-`radix`, and the print the result using the symbols as a
      // positional numeral system.
      n -= (pow_u64(radix, size) - 1) / (radix - 1)
      write_positional(f, digits, n, size)
    }
    Additive(numerals) => {
      let mut n = number
      if n == 0 {
        match numerals.last() {
          Some((numeral, 0)) => return numeral
          _ => abort("unreachable")
        }
      }
      // Greedily add any symbol that fits.
      for pair in numerals[:] {
        let (numeral, weight) = pair
        if weight == 0 || weight > n {
          continue
        }
        let reps = n / weight
        for _ in 0UL..<reps {
          f.write_string(numeral)
        }
        n -= weight * reps
      }
    }
    Symbolic(symbols) => {
      let n = number
      let symbol_count = symbols.length().to_uint64()
      let count = (n + symbol_count - 1) / symbol_count
      for _ in 0UL..<count {
        f.write_string(symbols[((n - 1) % symbol_count).to_int()])
      }
    }
    Fixed(symbols) => f.write_string(symbols[number.to_int()])
    ZerolessFixed(symbols) => f.write_string(symbols[(number - 1).to_int()])
    Chinese(variant, case_) =>
      f.write_string(
        unsigned_integer_to_chinese_ten_thousand(variant, case_, false, number),
      )
  }
  f.to_string()
}

// Port of `chinese-number`'s number-to-Chinese conversion (`chinese_characters.rs`,
// `number_to_chinese/functions.rs`).

///|
/// `ChineseNumber` digits 零..十.
fn chinese_number_str(
  ordinal : UInt64,
  variant : ChineseVariant,
  case_ : ChineseCase,
) -> String {
  match ordinal {
    0 => "零"
    1 =>
      match case_ {
        Upper => "壹"
        Lower => "一"
      }
    2 =>
      match case_ {
        Upper =>
          match variant {
            Traditional => "貳"
            Simple => "贰"
          }
        Lower => "二"
      }
    3 =>
      match case_ {
        Upper =>
          match variant {
            Traditional => "參"
            Simple => "叁"
          }
        Lower => "三"
      }
    4 =>
      match case_ {
        Upper => "肆"
        Lower => "四"
      }
    5 =>
      match case_ {
        Upper => "伍"
        Lower => "五"
      }
    6 =>
      match case_ {
        Upper =>
          match variant {
            Traditional => "陸"
            Simple => "陆"
          }
        Lower => "六"
      }
    7 =>
      match case_ {
        Upper => "柒"
        Lower => "七"
      }
    8 =>
      match case_ {
        Upper => "捌"
        Lower => "八"
      }
    9 =>
      match case_ {
        Upper => "玖"
        Lower => "九"
      }
    _ =>
      match case_ {
        Upper => "拾"
        Lower => "十"
      }
  }
}

///|
/// `ChineseExponent` ordinals: 分 角 個 十 百 千 萬 億 兆 京 垓 秭 穰 溝 澗 正 載 極.
let chinese_exponent_shi : Int32 = 3

///|
let chinese_exponent_bai : Int32 = 4

///|
let chinese_exponent_wan : Int32 = 6

///|
fn chinese_exponent_str(
  ordinal : Int32,
  variant : ChineseVariant,
  case_ : ChineseCase,
) -> String {
  let trad = variant is Traditional
  match ordinal {
    0 => "分"
    1 => "角"
    2 => if trad { "個" } else { "个" }
    3 =>
      match case_ {
        Upper => "拾"
        Lower => "十"
      }
    4 =>
      match case_ {
        Upper => "佰"
        Lower => "百"
      }
    5 =>
      match case_ {
        Upper => "仟"
        Lower => "千"
      }
    6 => if trad { "萬" } else { "万" }
    7 => if trad { "億" } else { "亿" }
    8 => "兆"
    9 => "京"
    10 => "垓"
    11 => "秭"
    12 => "穰"
    13 => if trad { "溝" } else { "沟" }
    14 => if trad { "澗" } else { "涧" }
    15 => "正"
    16 => if trad { "載" } else { "载" }
    _ => if trad { "極" } else { "极" }
  }
}

///|
fn unsigned_integer_to_chinese_low(
  variant : ChineseVariant,
  case_ : ChineseCase,
  dependent : Bool,
  value : UInt64,
) -> String {
  let mut value = value
  let mut s = ""
  let mut lower_d = value % 10
  value /= 10
  if lower_d > 0 {
    s = s + chinese_number_str(lower_d, variant, case_)
  } else if value == 0 {
    return chinese_number_str(0, variant, case_)
  }
  let d = value % 10
  value /= 10
  if d > 0 {
    s = chinese_exponent_str(chinese_exponent_shi, variant, case_) + s
    if value > 0 || dependent || d > 1 {
      s = chinese_number_str(d, variant, case_) + s
    }
  }
  if value == 0 {
    return s
  }
  lower_d = d
  let mut i = chinese_exponent_bai
  while true {
    let d = value % 10
    value /= 10
    if d > 0 {
      if lower_d < 1 && !s.is_empty() {
        s = chinese_number_str(0, variant, case_) + s
      }
      s = chinese_exponent_str(i, variant, case_) + s
      s = chinese_number_str(d, variant, case_) + s
    }
    if value == 0 {
      break
    }
    lower_d = d
    i += 1
  }
  s
}

///|
fn unsigned_integer_to_chinese_ten_thousand(
  variant : ChineseVariant,
  case_ : ChineseCase,
  dependent : Bool,
  value : UInt64,
) -> String {
  let mut value = value
  let mut lower_d = value % 10000
  value /= 10000
  let mut has_more = value > 0
  let mut s = if lower_d > 0 {
    unsigned_integer_to_chinese_low(
      variant,
      case_,
      dependent || has_more,
      lower_d,
    )
  } else if value == 0 {
    return chinese_number_str(0, variant, case_)
  } else {
    ""
  }
  if !has_more {
    return s
  }
  let mut i = chinese_exponent_wan
  while true {
    let d = value % 10000
    value /= 10000
    has_more = value > 0
    if d > 0 {
      if lower_d < 1000 && !s.is_empty() {
        s = chinese_number_str(0, variant, case_) + s
      }
      s = chinese_exponent_str(i, variant, case_) + s
      s = unsigned_integer_to_chinese_low(
          variant,
          case_,
          dependent || has_more,
          d,
        ) +
        s
    }
    if !has_more {
      break
    }
    lower_d = d
    i += 1
  }
  s
}
