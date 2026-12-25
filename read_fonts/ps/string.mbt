// Port of read-fonts 0.39.2 `src/ps/string.rs`.

///|
/// PostScript string identifier (SID).
#derive(Eq, Compare, Hash, Debug)
pub(all) struct Sid(Int32)

///|
/// Creates an identifier from a 16-bit unsigned integer.
pub fn Sid::new(raw : Int32) -> Sid {
  Sid(raw & 0xFFFF)
}

///|
/// Returns the underlying identifier as a 16-bit unsigned integer.
pub fn Sid::to_u16(self : Sid) -> Int32 {
  self.0
}

///|
/// Resolves the identifier as a standard string.
///
/// If the identifier represents a standard string, returns `Ok(string)`,
/// otherwise returns `Err(index)` with the index that should be used to
/// retrieve the string from the CFF string INDEX.
pub fn Sid::resolve_standard(self : Sid) -> Result[String, Int32] {
  let ix = self.0
  if ix < standard_strings.length() {
    Ok(standard_strings[ix])
  } else {
    Err(ix - standard_strings.length())
  }
}

///|
/// The PostScript standard string set.
fn init_standard_strings() -> ReadOnlyArray[String] {
  let b = b".notdef\x00space\x00exclam\x00quotedbl\x00numbersign\x00dollar\x00percent\x00ampersand\x00quoteright\x00parenleft\x00parenright\x00asterisk\x00plus\x00comma\x00hyphen\x00period\x00slash\x00zero\x00one\x00two\x00three\x00four\x00five\x00six\x00seven\x00eight\x00nine\x00colon\x00semicolon\x00less\x00equal\x00greater\x00question\x00at\x00A\x00B\x00C\x00D\x00E\x00F\x00G\x00H\x00I\x00J\x00K\x00L\x00M\x00N\x00O\x00P\x00Q\x00R\x00S\x00T\x00U\x00V\x00W\x00X\x00Y\x00Z\x00bracketleft\x00backslash\x00bracketright\x00asciicircum\x00underscore\x00quoteleft\x00a\x00b\x00c\x00d\x00e\x00f\x00g\x00h\x00i\x00j\x00k\x00l\x00m\x00n\x00o\x00p\x00q\x00r\x00s\x00t\x00u\x00v\x00w\x00x\x00y\x00z\x00braceleft\x00bar\x00braceright\x00asciitilde\x00exclamdown\x00cent\x00sterling\x00fraction\x00yen\x00florin\x00section\x00currency\x00quotesingle\x00quotedblleft\x00guillemotleft\x00guilsinglleft\x00guilsinglright\x00fi\x00fl\x00endash\x00dagger\x00daggerdbl\x00periodcentered\x00paragraph\x00bullet\x00quotesinglbase\x00quotedblbase\x00quotedblright\x00guillemotright\x00ellipsis\x00perthousand\x00questiondown\x00grave\x00acute\x00circumflex\x00tilde\x00macron\x00breve\x00dotaccent\x00dieresis\x00ring\x00cedilla\x00hungarumlaut\x00ogonek\x00caron\x00emdash\x00AE\x00ordfeminine\x00Lslash\x00Oslash\x00OE\x00ordmasculine\x00ae\x00dotlessi\x00lslash\x00oslash\x00oe\x00germandbls\x00onesuperior\x00logicalnot\x00mu\x00trademark\x00Eth\x00onehalf\x00plusminus\x00Thorn\x00onequarter\x00divide\x00brokenbar\x00degree\x00thorn\x00threequarters\x00twosuperior\x00registered\x00minus\x00eth\x00multiply\x00threesuperior\x00copyright\x00Aacute\x00Acircumflex\x00Adieresis\x00Agrave\x00Aring\x00Atilde\x00Ccedilla\x00Eacute\x00Ecircumflex\x00Edieresis\x00Egrave\x00Iacute\x00Icircumflex\x00Idieresis\x00Igrave\x00Ntilde\x00Oacute\x00Ocircumflex\x00Odieresis\x00Ograve\x00Otilde\x00Scaron\x00Uacute\x00Ucircumflex\x00Udieresis\x00Ugrave\x00Yacute\x00Ydieresis\x00Zcaron\x00aacute\x00acircumflex\x00adieresis\x00agrave\x00aring\x00atilde\x00ccedilla\x00eacute\x00ecircumflex\x00edieresis\x00egrave\x00iacute\x00icircumflex\x00idieresis\x00igrave\x00ntilde\x00oacute\x00ocircumflex\x00odieresis\x00ograve\x00otilde\x00scaron\x00uacute\x00ucircumflex\x00udieresis\x00ugrave\x00yacute\x00ydieresis\x00zcaron\x00exclamsmall\x00Hungarumlautsmall\x00dollaroldstyle\x00dollarsuperior\x00ampersandsmall\x00Acutesmall\x00parenleftsuperior\x00parenrightsuperior\x00twodotenleader\x00onedotenleader\x00zerooldstyle\x00oneoldstyle\x00twooldstyle\x00threeoldstyle\x00fouroldstyle\x00fiveoldstyle\x00sixoldstyle\x00sevenoldstyle\x00eightoldstyle\x00nineoldstyle\x00commasuperior\x00threequartersemdash\x00periodsuperior\x00questionsmall\x00asuperior\x00bsuperior\x00centsuperior\x00dsuperior\x00esuperior\x00isuperior\x00lsuperior\x00msuperior\x00nsuperior\x00osuperior\x00rsuperior\x00ssuperior\x00tsuperior\x00ff\x00ffi\x00ffl\x00parenleftinferior\x00parenrightinferior\x00Circumflexsmall\x00hyphensuperior\x00Gravesmall\x00Asmall\x00Bsmall\x00Csmall\x00Dsmall\x00Esmall\x00Fsmall\x00Gsmall\x00Hsmall\x00Ismall\x00Jsmall\x00Ksmall\x00Lsmall\x00Msmall\x00Nsmall\x00Osmall\x00Psmall\x00Qsmall\x00Rsmall\x00Ssmall\x00Tsmall\x00Usmall\x00Vsmall\x00Wsmall\x00Xsmall\x00Ysmall\x00Zsmall\x00colonmonetary\x00onefitted\x00rupiah\x00Tildesmall\x00exclamdownsmall\x00centoldstyle\x00Lslashsmall\x00Scaronsmall\x00Zcaronsmall\x00Dieresissmall\x00Brevesmall\x00Caronsmall\x00Dotaccentsmall\x00Macronsmall\x00figuredash\x00hypheninferior\x00Ogoneksmall\x00Ringsmall\x00Cedillasmall\x00questiondownsmall\x00oneeighth\x00threeeighths\x00fiveeighths\x00seveneighths\x00onethird\x00twothirds\x00zerosuperior\x00foursuperior\x00fivesuperior\x00sixsuperior\x00sevensuperior\x00eightsuperior\x00ninesuperior\x00zeroinferior\x00oneinferior\x00twoinferior\x00threeinferior\x00fourinferior\x00fiveinferior\x00sixinferior\x00seveninferior\x00eightinferior\x00nineinferior\x00centinferior\x00dollarinferior\x00periodinferior\x00commainferior\x00Agravesmall\x00Aacutesmall\x00Acircumflexsmall\x00Atildesmall\x00Adieresissmall\x00Aringsmall\x00AEsmall\x00Ccedillasmall\x00Egravesmall\x00Eacutesmall\x00Ecircumflexsmall\x00Edieresissmall\x00Igravesmall\x00Iacutesmall\x00Icircumflexsmall\x00Idieresissmall\x00Ethsmall\x00Ntildesmall\x00Ogravesmall\x00Oacutesmall\x00Ocircumflexsmall\x00Otildesmall\x00Odieresissmall\x00OEsmall\x00Oslashsmall\x00Ugravesmall\x00Uacutesmall\x00Ucircumflexsmall\x00Udieresissmall\x00Yacutesmall\x00Thornsmall\x00Ydieresissmall\x00001.000\x00001.001\x00001.002\x00001.003\x00Black\x00Bold\x00Book\x00Light\x00Medium\x00Regular\x00Roman\x00Semibold"
  let out : Array[String] = Array(capacity=391)
  let sb = StringBuilder()
  for i in 0..<b.length() {
    let c = b[i].to_int()
    if c == 0 {
      out.push(sb.to_string())
      sb.reset()
    } else {
      sb.write_char(c.unsafe_to_char())
    }
  }
  out.push(sb.to_string())
  ReadOnlyArray::from_array(out)
}

///|
pub let standard_strings : ReadOnlyArray[String] = init_standard_strings()
