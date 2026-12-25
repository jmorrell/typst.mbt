// Port of read-fonts 0.39.2 `src/tables/name.rs` (+ `generated_name.rs`)
// and the localized string selection from skrifa 0.42.1 `src/string.rs`.

///|
/// The [name](https://docs.microsoft.com/en-us/typography/opentype/spec/name) table.
pub struct Name {
  data : FontData
}

///|
pub fn FontRef::name(self : FontRef) -> Name raise ReadError {
  let data = self.expect_data_for_tag("name")
  if data.len() < 6 {
    raise OutOfBounds
  }
  { data, }
}

///|
pub fn Name::version(self : Name) -> Int32 {
  u16_at(self.data, 0)
}

///|
pub fn Name::count(self : Name) -> Int32 {
  u16_at(self.data, 2)
}

///|
pub fn Name::storage_offset(self : Name) -> Int32 {
  u16_at(self.data, 4)
}

///|
/// A name record.
#derive(Debug)
pub(all) struct NameRecord {
  platform_id : Int32
  encoding_id : Int32
  language_id : Int32
  name_id : Int32
  length : Int32
  string_offset : Int32
}

///|
pub fn Name::name_record(self : Name) -> Array[NameRecord] {
  let recs = self.data.read_array(6, self.count(), 12) catch {
    _ => FontData::empty()
  }
  [
    for i in 0..<(recs.len() / 12) => {
      NameRecord::{
        platform_id: u16_at(recs, i * 12),
        encoding_id: u16_at(recs, i * 12 + 2),
        language_id: u16_at(recs, i * 12 + 4),
        name_id: u16_at(recs, i * 12 + 6),
        length: u16_at(recs, i * 12 + 8),
        string_offset: u16_at(recs, i * 12 + 10),
      }
    }
  ]
}

///|
/// Language tag records (length, offset) of version 1 tables.
pub fn Name::lang_tag_record(self : Name) -> Array[(Int32, Int32)]? {
  if self.version() < 1 {
    return None
  }
  let start = 6 + self.count() * 12
  let lang_tag_count = u16_at(self.data, start)
  if lang_tag_count == 0 {
    return None
  }
  let recs = self.data.read_array(start + 2, lang_tag_count, 4) catch {
    _ => return None
  }
  Some(
    [
      for i in 0..<lang_tag_count => {
        (u16_at(recs, i * 4), u16_at(recs, i * 4 + 2))
      }
    ],
  )
}

///|
pub fn Name::string_data(self : Name) -> FontData {
  self.data.split_off(self.storage_offset()).unwrap_or(FontData::empty())
}

///|
/// String encodings of name records.
#derive(Eq, Debug)
pub(all) enum NameEncoding {
  Utf16Be
  MacRoman
  Unknown
}

///|
pub fn NameEncoding::new(
  platform_id : Int32,
  encoding_id : Int32,
) -> NameEncoding {
  match (platform_id, encoding_id) {
    (0, _) => Utf16Be
    (1, 0) => MacRoman
    (3, 0) => Utf16Be
    (3, 1) => Utf16Be
    (3, 10) => Utf16Be
    _ => Unknown
  }
}

///|
/// An encoded name string.
pub struct NameString {
  data : BytesView
  encoding : NameEncoding
}

///|
pub fn NameRecord::string(
  self : NameRecord,
  data : FontData,
) -> NameString raise ReadError {
  let start = self.string_offset
  let end = start + self.length
  guard data.get(start, end) is Some(bytes) else { raise OutOfBounds }
  {
    data: bytes,
    encoding: NameEncoding::new(self.platform_id, self.encoding_id),
  }
}

///|
fn lang_tag_string(
  length : Int32,
  offset : Int32,
  data : FontData,
) -> NameString raise ReadError {
  guard data.get(offset, offset + length) is Some(bytes) else {
    raise OutOfBounds
  }
  { data: bytes, encoding: Utf16Be, }
}

///|
/// Decodes the string into characters.
pub fn NameString::chars(self : NameString) -> Array[Char] {
  let result = []
  let data = self.data
  let mut pos = 0
  let rep = '\u{FFFD}'
  while pos < data.length() {
    match self.encoding {
      Utf16Be => {
        if pos + 2 > data.length() {
          break
        }
        let c1 = (data[pos].to_int() << 8) | data[pos + 1].to_int()
        pos += 2
        let raw = if c1 >= 0xD800 && c1 < 0xDC00 {
          if pos + 2 > data.length() {
            result.push(rep)
            continue
          }
          let c2 = (data[pos].to_int() << 8) | data[pos + 1].to_int()
          pos += 2
          ((c1 & 0x3FF) << 10) + (c2 & 0x3FF) + 0x10000
        } else {
          c1
        }
        result.push(char_from_u32(raw).unwrap_or(rep))
      }
      MacRoman => {
        let c = data[pos].to_int()
        pos += 1
        let raw = if c < 128 { c } else { mac_roman_decode[c - 128] }
        result.push(char_from_u32(raw).unwrap_or(rep))
      }
      Unknown => break
    }
  }
  result
}

///|
fn char_from_u32(v : Int32) -> Char? {
  if v < 0 || v > 0x10FFFF || (v >= 0xD800 && v <= 0xDFFF) {
    None
  } else {
    Some(Int32::unsafe_to_char(v))
  }
}

///|
pub fn NameString::to_string(self : NameString) -> String {
  String::from_array(self.chars())
}

///|
let mac_roman_decode : ReadOnlyArray[Int32] = [
  196, 197, 199, 201, 209, 214, 220, 225, 224, 226, 228, 227, 229, 231, 233, 232,
  234, 235, 237, 236, 238, 239, 241, 243, 242, 244, 246, 245, 250, 249, 251, 252,
  8224, 176, 162, 163, 167, 8226, 182, 223, 174, 169, 8482, 180, 168, 8800, 198,
  216, 8734, 177, 8804, 8805, 165, 181, 8706, 8721, 8719, 960, 8747, 170, 186, 937,
  230, 248, 191, 161, 172, 8730, 402, 8776, 8710, 171, 187, 8230, 160, 192, 195,
  213, 338, 339, 8211, 8212, 8220, 8221, 8216, 8217, 247, 9674, 255, 376, 8260, 8364,
  8249, 8250, 64257, 64258, 8225, 183, 8218, 8222, 8240, 194, 202, 193, 203, 200,
  205, 206, 207, 204, 211, 212, 63743, 210, 218, 219, 217, 305, 710, 732, 175, 728,
  729, 730, 184, 733, 731, 711,
]

///|
/// A localized string: language (BCP 47 tag) and value.
pub struct LocalizedString {
  language : String?
  value : NameString?
}

///|
pub fn LocalizedString::language(self : LocalizedString) -> String? {
  self.language
}

///|
pub fn LocalizedString::chars(self : LocalizedString) -> Array[Char] {
  match self.value {
    Some(v) => v.chars()
    None => []
  }
}

///|
fn LocalizedString::new(name : Name, record : NameRecord) -> LocalizedString {
  let language = name_language(name, record)
  let value = Some(record.string(name.string_data())) catch { _ => None }
  { language, value, }
}

///|
fn name_language(name : Name, record : NameRecord) -> String? {
  let language_id = record.language_id
  // For version 1 name tables, prefer language tags
  if name.version() == 1 && language_id >= 0x8000 {
    let index = language_id - 0x8000
    guard name.lang_tag_record() is Some(recs) else { return None }
    guard recs.get(index) is Some((length, offset)) else { return None }
    let s = lang_tag_string(length, offset, name.string_data()) catch {
      _ => return None
    }
    let chars = s.chars()
    if chars.length() > 30 {
      return None
    }
    for ch in chars {
      if ch.to_int() >= 0x80 {
        return None
      }
    }
    Some(String::from_array(chars))
  } else {
    match record.platform_id {
      // We only match Macintosh and Windows language ids.
      1 | 3 => language_id_to_bcp47(language_id)
      _ => None
    }
  }
}

///|
let language_id_to_bcp47_cell : Ref[Bytes?] = { val: None, }

///|
fn language_id_to_bcp47(language_id : Int32) -> String? {
  let b = match language_id_to_bcp47_cell.val {
    Some(x) => x
    None => {
      let x = language_id_to_bcp47_raw()
      language_id_to_bcp47_cell.val = Some(x)
      x
    }
  }
  let n = b[0].to_int() | (b[1].to_int() << 8)
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let off = b[2 + mid * 2].to_int() | (b[3 + mid * 2].to_int() << 8)
    let k = b[off].to_int() | (b[off + 1].to_int() << 8)
    if k < language_id {
      lo = mid + 1
    } else if k > language_id {
      hi = mid
    } else {
      let vlen = b[off + 2].to_int()
      let sb = StringBuilder(capacity=vlen)
      for i in 0..<vlen {
        sb.write_char(b[off + 3 + i].to_int().unsafe_to_char())
      }
      return Some(sb.to_string())
    }
  }
  None
}

///|
/// Returns the localized strings for the given name id.
pub fn FontRef::localized_strings(
  self : FontRef,
  id : Int32,
) -> Array[LocalizedString] {
  let name = self.name() catch { _ => return [] }
  let result = []
  for record in name.name_record() {
    if record.name_id == id {
      result.push(LocalizedString::new(name, record))
    }
  }
  result
}

///|
/// Returns the best available English string or the first string in the
/// sequence.
pub fn english_or_first(strings : Array[LocalizedString]) -> LocalizedString? {
  let mut best_rank = -1
  let mut best_string : LocalizedString? = None
  for i, string in strings {
    let rank = match (i, string.language) {
      (_, Some("en-US")) => return Some(string)
      (_, Some("en")) => 2
      (_, None) => 1
      (0, _) => 0
      _ => continue
    }
    if rank > best_rank {
      best_rank = rank
      best_string = Some(string)
    }
  }
  best_string
}

///|
/// Well-known name id: family name.
pub const NAME_ID_FAMILY_NAME : Int32 = 1

///|
/// Mapping from Mac/Windows language ids to BCP 47 tags (sorted by id).
fn language_id_to_bcp47_raw() -> Bytes {
  b"S\x01\xa8\x02\xad\x02\xb2\x02\xb7\x02\xbc\x02\xc1\x02\xc6\x02\xcb\x02\xd0\x02\xd5\x02\xda\x02\xdf\x02\xe4\x02\xe9\x02\xee\x02\xf3\x02\xf8\x02\xfd\x02\x02\x03\x07\x03\x11\x03\x16\x03\x1b\x03 \x03%\x03*\x03/\x034\x039\x03>\x03C\x03H\x03M\x03R\x03\x5c\x03a\x03f\x03k\x03p\x03u\x03z\x03\x7f\x03\x84\x03\x89\x03\x8e\x03\x93\x03\x98\x03\x9d\x03\xa2\x03\xa7\x03\xb1\x03\xbb\x03\xc0\x03\xc5\x03\xca\x03\xcf\x03\xd4\x03\xd9\x03\xe3\x03\xed\x03\xf2\x03\xf7\x03\xfc\x03\x01\x04\x06\x04\x0b\x04\x10\x04\x15\x04\x1a\x04\x1f\x04$\x04)\x04.\x043\x048\x04=\x04B\x04G\x04L\x04Q\x04V\x04[\x04`\x04e\x04o\x04y\x04~\x04\x83\x04\x88\x04\x8d\x04\x92\x04\x97\x04\x9c\x04\xa1\x04\xa6\x04\xab\x04\xb0\x04\xb5\x04\xba\x04\xbf\x04\xc4\x04\xc9\x04\xce\x04\xd3\x04\xd8\x04\xdd\x04\xe7\x04\xf1\x04\xf6\x04\xfb\x04\x00\x05\x05\x05\x0a\x05\x0f\x05\x14\x05\x19\x05\x1e\x05#\x05-\x052\x05:\x05B\x05J\x05R\x05Z\x05b\x05j\x05r\x05z\x05\x89\x05\x91\x05\x99\x05\xa1\x05\xa6\x05\xae\x05\xb3\x05\xbb\x05\xc3\x05\xcb\x05\xd3\x05\xdb\x05\xe3\x05\xeb\x05\xf3\x05\xfb\x05\x03\x06\x0b\x06\x13\x06\x1b\x06#\x06+\x063\x06;\x06C\x06K\x06S\x06[\x06c\x06k\x06s\x06{\x06\x88\x06\x90\x06\x98\x06\xa0\x06\xad\x06\xb5\x06\xbe\x06\xc6\x06\xce\x06\xd6\x06\xde\x06\xe6\x06\xee\x06\xf6\x06\xfe\x06\x06\x07\x0e\x07\x16\x07\x1e\x07&\x07.\x076\x07C\x07H\x07P\x07X\x07`\x07h\x07p\x07x\x07\x80\x07\x88\x07\x90\x07\x98\x07\xa0\x07\xa8\x07\xb2\x07\xba\x07\xc2\x07\xca\x07\xd2\x07\xda\x07\xe3\x07\xec\x07\xf4\x07\x01\x08\x09\x08\x11\x08\x19\x08!\x08*\x082\x08?\x08G\x08P\x08Y\x08a\x08i\x08q\x08y\x08\x81\x08\x8a\x08\x93\x08\x9b\x08\xa3\x08\xab\x08\xb3\x08\xbb\x08\xc4\x08\xcd\x08\xd6\x08\xde\x08\xe6\x08\xef\x08\xf7\x08\xff\x08\x09\x09\x11\x09\x19\x09!\x09)\x091\x099\x09A\x09I\x09V\x09^\x09k\x09t\x09z\x09\x82\x09\x8a\x09\x92\x09\x9f\x09\xa7\x09\xb4\x09\xc1\x09\xcf\x09\xd8\x09\xe0\x09\xea\x09\xf2\x09\xfa\x09\x02\x0a\x0a\x0a\x17\x0a\x1f\x0a(\x0a0\x0a8\x0a@\x0aH\x0aP\x0aX\x0a`\x0ai\x0aq\x0ay\x0a\x81\x0a\x89\x0a\x91\x0a\x99\x0a\xa6\x0a\xab\x0a\xb4\x0a\xba\x0a\xc2\x0a\xca\x0a\xd2\x0a\xda\x0a\xe7\x0a\xf0\x0a\xf8\x0a\x00\x0b\x08\x0b\x15\x0b\x1e\x0b$\x0b,\x0b4\x0b<\x0bI\x0bS\x0b\x5c\x0bb\x0bj\x0bs\x0b{\x0b\x88\x0b\x91\x0b\x99\x0b\xa1\x0b\xa9\x0b\xb6\x0b\xbe\x0b\xc6\x0b\xce\x0b\xdb\x0b\xe3\x0b\xeb\x0b\xf3\x0b\x00\x0c\x08\x0c\x10\x0c\x18\x0c \x0c(\x0c0\x0c8\x0c@\x0cH\x0cP\x0cX\x0c`\x0ch\x0cp\x0cx\x0c\x80\x0c\x00\x00\x02en\x01\x00\x02fr\x02\x00\x02de\x03\x00\x02it\x04\x00\x02nl\x05\x00\x02sv\x06\x00\x02es\x07\x00\x02da\x08\x00\x02pt\x09\x00\x02nb\x0a\x00\x02he\x0b\x00\x02ja\x0c\x00\x02ar\x0d\x00\x02fi\x0e\x00\x02el\x0f\x00\x02is\x10\x00\x02mt\x11\x00\x02tr\x12\x00\x02hr\x13\x00\x07zh-Hant\x14\x00\x02ur\x15\x00\x02hi\x16\x00\x02th\x17\x00\x02ko\x18\x00\x02lt\x19\x00\x02pl\x1a\x00\x02hu\x1b\x00\x02et\x1c\x00\x02lv\x1d\x00\x02se\x1e\x00\x02fo\x1f\x00\x02fa \x00\x02ru!\x00\x07zh-Hans\x22\x00\x02nl#\x00\x02ga$\x00\x02sq%\x00\x02ro&\x00\x02cs'\x00\x02sk(\x00\x02sl)\x00\x02yi*\x00\x02sr+\x00\x02mk,\x00\x02bg-\x00\x02uk.\x00\x02be/\x00\x02uz0\x00\x02kk1\x00\x07az-Cyrl2\x00\x07az-Arab3\x00\x02hy4\x00\x02ka5\x00\x02mo6\x00\x02ky7\x00\x02tg8\x00\x02tk9\x00\x07mn-Mong:\x00\x07mn-Cyrl;\x00\x02ps<\x00\x02ku=\x00\x02ks>\x00\x02sd?\x00\x02bo@\x00\x02neA\x00\x02saB\x00\x02mrC\x00\x02bnD\x00\x02asE\x00\x02guF\x00\x02paG\x00\x02orH\x00\x02mlI\x00\x02knJ\x00\x02taK\x00\x02teL\x00\x02siM\x00\x02myN\x00\x02kmO\x00\x02loP\x00\x02viQ\x00\x02idR\x00\x02tlS\x00\x07ms-LatnT\x00\x07ms-ArabU\x00\x02amV\x00\x02tiW\x00\x02omX\x00\x02soY\x00\x02swZ\x00\x02rw[\x00\x02rn\x5c\x00\x02ny]\x00\x02mg^\x00\x02eo\x80\x00\x02cy\x81\x00\x02eu\x82\x00\x02ca\x83\x00\x02la\x84\x00\x02qu\x85\x00\x02gn\x86\x00\x02ay\x87\x00\x02tt\x88\x00\x02ug\x89\x00\x02dz\x8a\x00\x07jv-Latn\x8b\x00\x07su-Latn\x8c\x00\x02gl\x8d\x00\x02af\x8e\x00\x02br\x8f\x00\x02iu\x90\x00\x02gd\x91\x00\x02gv\x92\x00\x02ga\x93\x00\x02to\x94\x00\x02el\x95\x00\x02kl\x96\x00\x07az-Latn\x97\x00\x02nn\x01\x04\x05ar-SA\x02\x04\x05bg-BG\x03\x04\x05ca-ES\x04\x04\x05zh-TW\x05\x04\x05cs-CZ\x06\x04\x05da-DK\x07\x04\x05de-DE\x08\x04\x05el-GR\x09\x04\x05en-US\x0a\x04\x0ces-ES_tradnl\x0b\x04\x05fi-FI\x0c\x04\x05fr-FR\x0d\x04\x05he-IL\x0d\x04\x02he\x0e\x04\x05hu-HU\x0e\x04\x02hu\x0f\x04\x05is-IS\x10\x04\x05it-IT\x11\x04\x05ja-JP\x12\x04\x05ko-KR\x13\x04\x05nl-NL\x14\x04\x05nb-NO\x15\x04\x05pl-PL\x16\x04\x05pt-BR\x17\x04\x05rm-CH\x18\x04\x05ro-RO\x19\x04\x05ru-RU\x1a\x04\x05hr-HR\x1b\x04\x05sk-SK\x1c\x04\x05sq-AL\x1d\x04\x05sv-SE\x1e\x04\x05th-TH\x1f\x04\x05tr-TR \x04\x05ur-PK!\x04\x05id-ID\x22\x04\x05uk-UA#\x04\x05be-BY$\x04\x05sl-SI%\x04\x05et-EE&\x04\x05lv-LV'\x04\x05lt-LT(\x04\x0atg-Cyrl-TJ)\x04\x05fa-IR*\x04\x05vi-VN+\x04\x05hy-AM,\x04\x0aaz-Latn-AZ-\x04\x05eu-ES.\x04\x06hsb-DE/\x04\x05mk-MK2\x04\x05tn-ZA4\x04\x05xh-ZA5\x04\x05zu-ZA6\x04\x05af-ZA7\x04\x05ka-GE8\x04\x05fo-FO9\x04\x05hi-IN:\x04\x05mt-MT;\x04\x05se-NO>\x04\x05ms-MY?\x04\x05kk-KZ@\x04\x05ky-KGA\x04\x05sw-KEB\x04\x05tk-TMC\x04\x0auz-Latn-UZC\x04\x02uzD\x04\x05tt-RUE\x04\x05bn-INF\x04\x05pa-ING\x04\x05gu-INH\x04\x05or-INI\x04\x05ta-INJ\x04\x05te-INK\x04\x05kn-INL\x04\x05ml-INM\x04\x05as-INN\x04\x05mr-INO\x04\x05sa-INP\x04\x07mn-CyrlQ\x04\x05bo-CNR\x04\x05cy-GBS\x04\x05km-KHT\x04\x05lo-LAV\x04\x05gl-ESW\x04\x06kok-INZ\x04\x06syr-SY[\x04\x05si-LK]\x04\x0aiu-Cans-CA^\x04\x05am-ETa\x04\x05ne-NPb\x04\x05fy-NLc\x04\x05ps-AFd\x04\x06fil-PHe\x04\x05dv-MVh\x04\x0aha-Latn-NGj\x04\x05yo-NGk\x04\x06quz-BOl\x04\x06nso-ZAm\x04\x05ba-RUn\x04\x05lb-LUo\x04\x05kl-GLp\x04\x05ig-NGx\x04\x05ii-CNz\x04\x06arn-CL|\x04\x06moh-CA~\x04\x05br-FR\x80\x04\x05ug-CN\x81\x04\x05mi-NZ\x82\x04\x05oc-FR\x83\x04\x05co-FR\x84\x04\x06gsw-FR\x85\x04\x06sah-RU\x86\x04\x06qut-GT\x87\x04\x05rw-RW\x88\x04\x05wo-SN\x8c\x04\x06prs-AF\x91\x04\x05gd-GB\x01\x08\x05ar-IQ\x04\x08\x07zh-Hans\x07\x08\x05de-CH\x09\x08\x05en-GB\x0a\x08\x05es-MX\x0c\x08\x05fr-BE\x10\x08\x05it-CH\x13\x08\x05nl-BE\x14\x08\x05nn-NO\x16\x08\x05pt-PT\x1a\x08\x0asr-Latn-CS\x1d\x08\x05sv-FI,\x08\x0aaz-Cyrl-AZ.\x08\x06dsb-DE.\x08\x03dsb;\x08\x05se-SE<\x08\x05ga-IE>\x08\x05ms-BNC\x08\x0auz-Cyrl-UZE\x08\x05bn-BDP\x08\x0amn-Mong-CN]\x08\x0aiu-Latn-CA_\x08\x0btzm-Latn-DZk\x08\x06quz-EC\x01\x0c\x05ar-EG\x04\x0c\x07zh-Hant\x07\x0c\x05de-AT\x09\x0c\x05en-AU\x0a\x0c\x05es-ES\x0c\x0c\x05fr-CA\x1a\x0c\x0asr-Cyrl-CS;\x0c\x05se-FIk\x0c\x06quz-PE\x01\x10\x05ar-LY\x04\x10\x05zh-SG\x07\x10\x05de-LU\x09\x10\x05en-CA\x0a\x10\x05es-GT\x0c\x10\x05fr-CH\x1a\x10\x05hr-BA;\x10\x06smj-NO\x01\x14\x05ar-DZ\x04\x14\x05zh-MO\x07\x14\x05de-LI\x09\x14\x05en-NZ\x0a\x14\x05es-CR\x0c\x14\x05fr-LU\x1a\x14\x0abs-Latn-BA\x1a\x14\x02bs;\x14\x06smj-SE;\x14\x03smj\x01\x18\x05ar-MA\x09\x18\x05en-IE\x0a\x18\x05es-PA\x0c\x18\x05fr-MC\x1a\x18\x0asr-Latn-BA;\x18\x06sma-NO\x01\x1c\x05ar-TN\x09\x1c\x05en-ZA\x0a\x1c\x05es-DO\x1a\x1c\x0asr-Cyrl-BA;\x1c\x06sma-SE;\x1c\x03sma\x01 \x05ar-OM\x09 \x05en-JM\x0a \x05es-VE\x1a \x0abs-Cyrl-BA\x1a \x07bs-Cyrl; \x06sms-FI; \x03sms\x01$\x05ar-YE\x09$\x06en-029\x0a$\x05es-CO\x1a$\x0asr-Latn-RS;$\x06smn-FI\x01(\x05ar-SY\x09(\x05en-BZ\x0a(\x05es-PE\x1a(\x0asr-Cyrl-RS\x01,\x05ar-JO\x09,\x05en-TT\x0a,\x05es-AR\x1a,\x0asr-Latn-ME\x010\x05ar-LB\x090\x05en-ZW\x0a0\x05es-EC\x1a0\x0asr-Cyrl-ME\x014\x05ar-KW\x094\x05en-PH\x0a4\x05es-CL\x018\x05ar-AE\x0a8\x05es-UY\x01<\x05ar-BH\x0a<\x05es-PY\x01@\x05ar-QA\x09@\x05en-IN\x0a@\x05es-BO\x09D\x05en-MY\x0aD\x05es-SV\x09H\x05en-SG\x0aH\x05es-HN\x0aL\x05es-NI\x0aP\x05es-PR\x0aT\x05es-US"
}
