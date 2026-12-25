// Port of `biblatex/src/types/lang.rs`.

///|
/// The languages supported by biblatex
#derive(Eq, Debug)
pub(all) enum Language {
  Basque
  Bulgarian
  Catalan
  Croatian
  Czech
  Danish
  Dutch
  EnglishUS
  EnglishUK
  EnglishCA
  EnglishAUS
  EnglishNZ
  Estonian
  Finnish
  French
  German
  GermanAT
  GermanCH
  GermanNew
  GermanATNew
  GermanCHNew
  Greek
  Hungarian
  Icelandic
  Italian
  Latvian
  Lithuanian
  Marathi
  NorwegianBokmal
  NorwegainNynorsk
  Polish
  PortugueseBR
  Portuguese
  Romanian
  Russian
  SerbianLatin
  SerbianCyrillic
  Slovak
  Slovene
  Spanish
  Swedish
  Turkish
  Ukrainian
}

///|
/// `(variant, display name, serializations)`.
fn biblatex_decode_utf8(b : Bytes, start : Int32, len : Int32) -> String {
  let sb = StringBuilder(capacity=len)
  let end = start + len
  let mut i = start
  while i < end {
    let b0 = b[i].to_int()
    if b0 < 0x80 {
      sb.write_char(b0.unsafe_to_char())
      i += 1
    } else if b0 < 0xE0 {
      let cp = ((b0 & 0x1F) << 6) | (b[i + 1].to_int() & 0x3F)
      sb.write_char(cp.unsafe_to_char())
      i += 2
    } else {
      let cp = ((b0 & 0x0F) << 12) |
        ((b[i + 1].to_int() & 0x3F) << 6) |
        (b[i + 2].to_int() & 0x3F)
      sb.write_char(cp.unsafe_to_char())
      i += 3
    }
  }
  sb.to_string()
}

///|
let languages_cell : Ref[ReadOnlyArray[(Language, String, ReadOnlyArray[String])]?] = { val: None, }

///|
fn languages() -> ReadOnlyArray[(Language, String, ReadOnlyArray[String])] {
  match languages_cell.val {
    Some(arr) => arr
    None => {
      let variants : ReadOnlyArray[Language] = [Basque, Bulgarian, Catalan, Croatian, Czech, Danish, Dutch, EnglishUS, EnglishUK, EnglishCA, EnglishAUS, EnglishNZ, Estonian, Finnish, French, German, GermanAT, GermanCH, GermanNew, GermanATNew, GermanCHNew, Greek, Hungarian, Icelandic, Italian, Latvian, Lithuanian, Marathi, NorwegianBokmal, NorwegainNynorsk, Polish, PortugueseBR, Portuguese, Romanian, Russian, SerbianLatin, SerbianCyrillic, Slovak, Slovene, Spanish, Swedish, Turkish, Ukrainian]
      let b : Bytes = b"\x06Basque\x01\x06basque\x09Bulgarian\x01\x09bulgarian\x07Catalan\x01\x07catalan\x08Croatian\x01\x08croatian\x05Czech\x01\x05czech\x06Danish\x01\x06danish\x05Dutch\x01\x05dutch\x10American English\x03\x08american\x09USenglish\x07english\x0fBritish English\x02\x07british\x09UKenglish\x10Canadian English\x01\x08canadian\x12Australian English\x01\x0aaustralian\x13New Zealand English\x01\x0anewzealand\x08Estonian\x01\x08estonian\x07Finnish\x01\x07finnish\x06French\x01\x06french\x06German\x01\x06german\x08Austrian\x01\x08austrian\x0cSwiss German\x01\x0bswissgerman\x0aNew German\x01\x07ngerman\x0cNew Austrian\x01\x09naustrian\x10New Swiss German\x01\x0cnswissgerman\x05Greek\x01\x05greek\x09Hungarian\x02\x06magyar\x09hungarian\x09Icelandic\x01\x09icelandic\x07Italian\x01\x07italian\x07Latvian\x01\x07latvian\x0aLithuanian\x01\x0alithuanian\x07Marathi\x01\x07marathi\x13Norwegian (Bokm\xc3\xa5l)\x01\x05norsk\x13Norwegian (Nynorsk)\x01\x07nynorsk\x06Polish\x01\x06polish\x14Brazilian Portuguese\x01\x06brazil\x0aPortuguese\x02\x0aportuguese\x08portuges\x08Romanian\x01\x08romanian\x07Russian\x01\x07russian\x0fSerbian (Latin)\x01\x07serbian\x12Serbian (Cyrillic)\x01\x08serbianc\x06Slovak\x01\x06slovak\x07Slovene\x02\x07slovene\x09slovenian\x07Spanish\x01\x07spanish\x07Swedish\x01\x07swedish\x07Turkish\x01\x07turkish\x09Ukrainian\x01\x09ukrainian"
      let out : Array[(Language, String, ReadOnlyArray[String])] = Array(capacity=variants.length())
      let mut p = 0
      for v in variants[:] {
        let dlen = b[p].to_int()
        p += 1
        let disp = biblatex_decode_utf8(b, p, dlen)
        p += dlen
        let nser = b[p].to_int()
        p += 1
        let sers : Array[String] = Array(capacity=nser)
        for _ in 0..<nser {
          let slen = b[p].to_int()
          p += 1
          sers.push(biblatex_decode_utf8(b, p, slen))
          p += slen
        }
        out.push((v, disp, ReadOnlyArray::from_array(sers[:])))
      }
      let arr = ReadOnlyArray::from_array(out[:])
      languages_cell.val = Some(arr)
      arr
    }
  }
}

///|
pub impl Show for Language with fn output(self, logger) {
  for l in languages()[:] {
    if l.0 == self {
      logger.write_string(l.1)
      return
    }
  }
}

///|
/// Strum's `FromStr` (the display name and all serializations).
pub fn Language::from_str(s : String) -> Language? {
  for l in languages()[:] {
    if l.1 == s || l.2.contains(s) {
      return Some(l.0)
    }
  }
  None
}

///|
/// `impl Type for Language`.
pub fn parse_language(
  chunks : ArrayView[Spanned[Chunk]],
) -> Result[Language, TypeError] {
  let span = chunks_span(chunks)
  match Language::from_str(format_verbatim(chunks)) {
    Some(l) => Ok(l)
    None => Err({ span, kind: UnknownLangId, })
  }
}

///|
/// `impl From<Language> for LanguageIdentifier`, as the identifier string.
pub fn Language::to_langid(self : Language) -> String {
  match self {
    Basque => "eu"
    Bulgarian => "bg"
    Catalan => "ca"
    Croatian => "hr"
    Czech => "cs"
    Danish => "da"
    Dutch => "nl"
    EnglishUS => "en-US"
    EnglishUK => "en-UK"
    EnglishCA => "en-CA"
    EnglishAUS => "en-AU"
    EnglishNZ => "en-NZ"
    Estonian => "et"
    Finnish => "fi"
    French => "fr"
    German | GermanNew => "de"
    GermanAT | GermanATNew => "de-AT"
    GermanCH | GermanCHNew => "de-CH"
    Greek => "el"
    Hungarian => "hu"
    Icelandic => "is"
    Italian => "it"
    Latvian => "lv"
    Lithuanian => "lt"
    Marathi => "mr"
    NorwegianBokmal => "nb"
    NorwegainNynorsk => "nn"
    Polish => "pl"
    PortugueseBR => "pt-BR"
    Portuguese => "pt-PT"
    Romanian => "ro"
    Russian => "ru"
    SerbianLatin => "sr-Latn"
    SerbianCyrillic => "sr-Cyrl"
    Slovak => "sk"
    Slovene => "sl"
    Spanish => "es"
    Swedish => "sv"
    Turkish => "tr"
    Ukrainian => "uk"
  }
}
