// Port of read-fonts 0.39.2 `src/tables/post.rs` and `generated_post.rs`.

///|
/// The [post](https://docs.microsoft.com/en-us/typography/opentype/spec/post) table.
pub struct Post {
  data : FontData
}

///|
pub fn FontRef::post(self : FontRef) -> Post raise ReadError {
  let data = self.expect_data_for_tag("post")
  if data.len() < 32 {
    raise OutOfBounds
  }
  { data, }
}

///|
pub fn Post::version(self : Post) -> Version16Dot16 {
  Version16Dot16(u32_at(self.data, 0))
}

///|
pub fn Post::italic_angle(self : Post) -> Fixed {
  Fixed::from_bits(self.data.read_i32(4)) catch {
    _ => Fixed::zero()
  }
}

///|
pub fn Post::underline_position(self : Post) -> Int32 {
  i16_at(self.data, 8)
}

///|
pub fn Post::underline_thickness(self : Post) -> Int32 {
  i16_at(self.data, 10)
}

///|
pub fn Post::is_fixed_pitch(self : Post) -> UInt32 {
  u32_at(self.data, 12)
}

///|
pub fn Post::num_glyphs(self : Post) -> Int32? {
  if !self.version().compatible(2, 0) {
    return None
  }
  try self.data.read_u16(32) catch {
    _ => None
  } noraise {
    v => Some(v)
  }
}

///|
/// The glyph name indices (version 2.0 only).
pub fn Post::glyph_name_index(self : Post) -> Array[Int32]? {
  if !self.version().compatible(2, 0) {
    return None
  }
  let num_glyphs = self.num_glyphs().unwrap_or(0)
  let arr = self.data.read_array(34, num_glyphs, 2) catch { _ => return None }
  Some([ for i in 0..<num_glyphs => u16_at(arr, i * 2) ])
}

///|
fn Post::string_data_start(self : Post) -> Int32 {
  let num_glyphs = self.num_glyphs().unwrap_or(0)
  34 + num_glyphs * 2
}

///|
/// The Pascal strings following the glyph name indices (version 2.0 only).
///
/// Each item is `Ok(name)` or an error if the string is not ASCII (like
/// iterating the upstream `VarLenArray<PString>`).
pub fn Post::string_data(self : Post) -> Array[Result[String, ReadError]]? {
  if !self.version().compatible(2, 0) {
    return None
  }
  let start = self.string_data_start()
  let len = self.data.len() - start
  if len <= 0 {
    // empty range
    return None
  }
  guard self.data.split_off(start) is Some(data) else { return None }
  let result = []
  let mut d = data.as_bytes()
  while d.length() != 0 {
    let item_len = d[0].to_int() + 1
    if item_len > d.length() {
      break
    }
    let item = d[1:item_len]
    let mut ascii = true
    for b in item {
      if b.to_int() >= 0x80 {
        ascii = false
      }
    }
    if ascii {
      let sb = StringBuilder()
      for b in item {
        sb.write_char(Int32::unsafe_to_char(b.to_int()))
      }
      result.push(Ok(sb.to_string()))
    } else {
      result.push(Err(MalformedData("Must be valid ascii")))
    }
    d = d[item_len:]
  }
  Some(result)
}

///|
/// The 258 standard Macintosh glyph names.
fn init_default_glyph_names() -> ReadOnlyArray[String] {
  let b = b".notdef\x00.null\x00nonmarkingreturn\x00space\x00exclam\x00quotedbl\x00numbersign\x00dollar\x00percent\x00ampersand\x00quotesingle\x00parenleft\x00parenright\x00asterisk\x00plus\x00comma\x00hyphen\x00period\x00slash\x00zero\x00one\x00two\x00three\x00four\x00five\x00six\x00seven\x00eight\x00nine\x00colon\x00semicolon\x00less\x00equal\x00greater\x00question\x00at\x00A\x00B\x00C\x00D\x00E\x00F\x00G\x00H\x00I\x00J\x00K\x00L\x00M\x00N\x00O\x00P\x00Q\x00R\x00S\x00T\x00U\x00V\x00W\x00X\x00Y\x00Z\x00bracketleft\x00backslash\x00bracketright\x00asciicircum\x00underscore\x00grave\x00a\x00b\x00c\x00d\x00e\x00f\x00g\x00h\x00i\x00j\x00k\x00l\x00m\x00n\x00o\x00p\x00q\x00r\x00s\x00t\x00u\x00v\x00w\x00x\x00y\x00z\x00braceleft\x00bar\x00braceright\x00asciitilde\x00Adieresis\x00Aring\x00Ccedilla\x00Eacute\x00Ntilde\x00Odieresis\x00Udieresis\x00aacute\x00agrave\x00acircumflex\x00adieresis\x00atilde\x00aring\x00ccedilla\x00eacute\x00egrave\x00ecircumflex\x00edieresis\x00iacute\x00igrave\x00icircumflex\x00idieresis\x00ntilde\x00oacute\x00ograve\x00ocircumflex\x00odieresis\x00otilde\x00uacute\x00ugrave\x00ucircumflex\x00udieresis\x00dagger\x00degree\x00cent\x00sterling\x00section\x00bullet\x00paragraph\x00germandbls\x00registered\x00copyright\x00trademark\x00acute\x00dieresis\x00notequal\x00AE\x00Oslash\x00infinity\x00plusminus\x00lessequal\x00greaterequal\x00yen\x00mu\x00partialdiff\x00summation\x00product\x00pi\x00integral\x00ordfeminine\x00ordmasculine\x00Omega\x00ae\x00oslash\x00questiondown\x00exclamdown\x00logicalnot\x00radical\x00florin\x00approxequal\x00Delta\x00guillemotleft\x00guillemotright\x00ellipsis\x00nonbreakingspace\x00Agrave\x00Atilde\x00Otilde\x00OE\x00oe\x00endash\x00emdash\x00quotedblleft\x00quotedblright\x00quoteleft\x00quoteright\x00divide\x00lozenge\x00ydieresis\x00Ydieresis\x00fraction\x00currency\x00guilsinglleft\x00guilsinglright\x00fi\x00fl\x00daggerdbl\x00periodcentered\x00quotesinglbase\x00quotedblbase\x00perthousand\x00Acircumflex\x00Ecircumflex\x00Aacute\x00Edieresis\x00Egrave\x00Iacute\x00Icircumflex\x00Idieresis\x00Igrave\x00Oacute\x00Ocircumflex\x00apple\x00Ograve\x00Uacute\x00Ucircumflex\x00Ugrave\x00dotlessi\x00circumflex\x00tilde\x00macron\x00breve\x00dotaccent\x00ring\x00cedilla\x00hungarumlaut\x00ogonek\x00caron\x00Lslash\x00lslash\x00Scaron\x00scaron\x00Zcaron\x00zcaron\x00brokenbar\x00Eth\x00eth\x00Yacute\x00yacute\x00Thorn\x00thorn\x00minus\x00multiply\x00onesuperior\x00twosuperior\x00threesuperior\x00onehalf\x00onequarter\x00threequarters\x00franc\x00Gbreve\x00gbreve\x00Idotaccent\x00Scedilla\x00scedilla\x00Cacute\x00cacute\x00Ccaron\x00ccaron\x00dcroat"
  let out : Array[String] = Array(capacity=258)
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
pub let default_glyph_names : ReadOnlyArray[String] = init_default_glyph_names()
