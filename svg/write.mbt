// Port of `typst-svg/src/write.rs`: a thin layer over `xmlwriter` for
// writing SVG elements and attributes, plus the number formatting shared by
// all SVG output.
//
// Upstream's `SvgElem`/`LazySvgElem` close their element on `Drop`; here the
// element must be closed explicitly with `end`/`finish`.

///|
/// An SVG element that is being written.
pub struct SvgElem {
  priv xml : @xmlwriter.XmlWriter
  priv fmt : SvgFormatter
}

///|
/// Starts a new element.
pub fn SvgElem::new(xml : @xmlwriter.XmlWriter, name : String) -> SvgElem {
  xml.start_element(name)
  {
    xml,
    fmt: {
      buf: @buffer.Buffer(),
      escape_quote: true,
      use_single_quote: xml.use_single_quote(),
    },
  }
}

///|
/// Starts a child element. It must be closed with [SvgElem::end].
pub fn SvgElem::elem(self : SvgElem, name : String) -> SvgElem {
  self.xml.start_element(name)
  self
}

///|
/// Creates a [LazySvgElem].
pub fn SvgElem::lazy_elem(self : SvgElem, name : String) -> LazySvgElem {
  LazySvgElem::new(self, name)
}

///|
fn SvgElem::begin_attr(self : SvgElem, name : String) -> SvgFormatter {
  let buf = self.xml.begin_attribute(name)
  let f = self.fmt
  f.buf = buf
  f.escape_quote = true
  f.use_single_quote = self.xml.use_single_quote()
  f
}

///|
/// Write an SVG attribute.
pub fn[T : SvgDisplay] SvgElem::attr(
  self : SvgElem,
  name : String,
  value : T,
) -> SvgElem {
  let f = self.begin_attr(name)
  value.fmt(f)
  self.xml.end_attribute()
  self
}

///|
/// Write an SVG attribute, to an [SvgFormatter].
pub fn SvgElem::attr_with(
  self : SvgElem,
  name : String,
  fmt : (SvgFormatter) -> Unit,
) -> SvgElem {
  let f = self.begin_attr(name)
  fmt(f)
  self.xml.end_attribute()
  self
}

fn SvgElem::begin_attr_raw(self : SvgElem, name : BytesView) -> SvgFormatter {
  let buf = self.xml.begin_attribute_raw(name)
  let f = self.fmt
  f.buf = buf
  f.escape_quote = true
  f.use_single_quote = self.xml.use_single_quote()
  f
}

///|
fn SvgElem::attr_raw_kv(
  self : SvgElem,
  name : BytesView,
  value : BytesView,
) -> SvgElem {
  let buf = self.xml.begin_attribute_raw(name)
  buf.write_bytesview(value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_num_raw(
  self : SvgElem,
  name : BytesView,
  value : Double,
) -> SvgElem {
  let buf = self.xml.begin_attribute_raw(name)
  write_num_to_buf(buf, value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_id_raw(
  self : SvgElem,
  name : BytesView,
  value : DedupId,
) -> SvgElem {
  let f = self.begin_attr_raw(name)
  write_dedup_id(f, value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_transform_raw(
  self : SvgElem,
  name : BytesView,
  ts : @library.Transform,
) -> SvgElem {
  let f = self.begin_attr_raw(name)
  write_transform(f, ts)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_color_raw(
  self : SvgElem,
  name : BytesView,
  color : @library.Color,
) -> SvgElem {
  let f = self.begin_attr_raw(name)
  write_color(f, color)
  self.xml.end_attribute()
  self
}

///|
/// Write a pre-escaped ASCII/UTF-8 byte slice attribute directly.
fn SvgElem::attr_raw_bytes(
  self : SvgElem,
  name : String,
  value : BytesView,
) -> SvgElem {
  let buf = self.xml.begin_attribute(name)
  buf.write_bytesview(value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_str(self : SvgElem, name : String, value : String) -> SvgElem {
  let f = self.begin_attr(name)
  f.push_str(value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_num(self : SvgElem, name : String, value : Double) -> SvgElem {
  let buf = self.xml.begin_attribute(name)
  write_num_to_buf(buf, value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_id(self : SvgElem, name : String, value : DedupId) -> SvgElem {
  let f = self.begin_attr(name)
  write_dedup_id(f, value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_id_ref(
  self : SvgElem,
  name : String,
  value : DedupId,
) -> SvgElem {
  let f = self.begin_attr(name)
  f.buf.write_byte(b'#')
  write_dedup_id(f, value)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_url(self : SvgElem, name : String, value : DedupId) -> SvgElem {
  let f = self.begin_attr(name)
  f.buf.write_bytesview(b"url(#")
  write_dedup_id(f, value)
  f.buf.write_byte(b')')
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_transform(
  self : SvgElem,
  name : String,
  ts : @library.Transform,
) -> SvgElem {
  let f = self.begin_attr(name)
  write_transform(f, ts)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_color(
  self : SvgElem,
  name : String,
  color : @library.Color,
) -> SvgElem {
  let f = self.begin_attr(name)
  write_color(f, color)
  self.xml.end_attribute()
  self
}

///|
fn SvgElem::attr_color_hex(
  self : SvgElem,
  name : String,
  color : @library.Color,
) -> SvgElem {
  let f = self.begin_attr(name)
  write_color_hex(f, color)
  self.xml.end_attribute()
  self
}

///|
/// Closes the element (upstream `Drop`).
pub fn SvgElem::end(self : SvgElem) -> Unit {
  self.xml.end_element()
}

///|
/// Allows deferring the creation of a children element.
pub struct LazySvgElem {
  priv inner : SvgElem
  priv mut initialized : Bool
  priv name : String
}

///|
pub fn LazySvgElem::new(parent : SvgElem, name : String) -> LazySvgElem {
  { inner: parent, initialized: false, name, }
}

///|
/// Initialize the child element, if not already present.
pub fn LazySvgElem::init(self : LazySvgElem) -> SvgElem {
  if !self.initialized {
    self.inner.xml.start_element(self.name)
    self.initialized = true
  }
  self.inner
}

///|
/// Either get the child element, if it has been initialized, otherwise get
/// the parent.
pub fn LazySvgElem::lazy_(self : LazySvgElem) -> SvgElem {
  self.inner
}

///|
/// Closes the element if it was initialized (upstream `Drop`).
pub fn LazySvgElem::finish(self : LazySvgElem) -> Unit {
  if self.initialized {
    self.inner.xml.end_element()
  }
}

///|
/// Writes SVG attribute values or path data (upstream `SvgWrite` with the
/// `SvgFormatter` implementations).
///
/// When writing, the XML metacharacters `&` and `<` are escaped (the writer
/// itself only escapes the quotation mark). Otherwise a value such as a link
/// URL containing `&` or `<` yields malformed SVG.
pub struct SvgFormatter {
  priv mut buf : @buffer.Buffer
  priv mut escape_quote : Bool
  priv mut use_single_quote : Bool
}

///|
pub fn SvgFormatter::new() -> SvgFormatter {
  {
    buf: @buffer.Buffer(capacity=64),
    escape_quote: false,
    use_single_quote: false,
  }
}

///|
fn SvgFormatter::to_bytes(self : SvgFormatter) -> Bytes {
  self.buf.to_bytes()
}

///|
/// The written text.
pub fn SvgFormatter::to_string(self : SvgFormatter) -> String {
  @utf8.decode_lossy(self.buf.to_bytes())
}

///|
fn SvgFormatter::push_byte_raw(self : SvgFormatter, value : Byte) -> Unit {
  self.buf.write_byte(value)
}

///|
fn SvgFormatter::push_bytes_raw(
  self : SvgFormatter,
  value : BytesView,
) -> Unit {
  self.buf.write_bytesview(value)
}

///|
/// Write a string, escaping XML metacharacters.
pub fn SvgFormatter::push_str(self : SvgFormatter, value : String) -> Unit {
  let buf = self.buf
  let escape_quote = self.escape_quote
  let quote_code = if self.use_single_quote { 39 } else { 34 }
  let quote_escaped = if self.use_single_quote { b"&apos;" } else { b"&quot;" }
  let len = value.length()
  let mut i = 0
  while i < len {
    let cu = value.unsafe_get(i).to_int()
    if cu < 0x80 {
      if cu == 38 {
        buf.write_bytesview(b"&amp;")
      } else if cu == 60 {
        buf.write_bytesview(b"&lt;")
      } else if escape_quote && cu == quote_code {
        buf.write_bytesview(quote_escaped)
      } else {
        buf.write_byte(cu.to_byte())
      }
      i += 1
    } else {
      let quote_char = if self.use_single_quote { '\'' } else { '"' }
      for c in value.exact_view(start=i) {
        if c == '&' {
          buf.write_bytesview(b"&amp;")
        } else if c == '<' {
          buf.write_bytesview(b"&lt;")
        } else if escape_quote && c == quote_char {
          buf.write_bytesview(quote_escaped)
        } else {
          buf.write_char_utf8(c)
        }
      }
      break
    }
  }
}

///|
/// Write a character, escaping XML metacharacters.
pub fn SvgFormatter::push_char(self : SvgFormatter, value : Char) -> Unit {
  match value {
    '&' => self.buf.write_bytesview(b"&amp;")
    '<' => self.buf.write_bytesview(b"&lt;")
    '\'' if self.escape_quote && self.use_single_quote =>
      self.buf.write_bytesview(b"&apos;")
    '"' if self.escape_quote && !self.use_single_quote =>
      self.buf.write_bytesview(b"&quot;")
    _ => {
      let code = value.to_int()
      if code < 0x80 {
        self.buf.write_byte(code.to_byte())
      } else {
        self.buf.write_char_utf8(value)
      }
    }
  }
}

///|
/// Write a number.
///
/// Numbers are rounded to nine decimal places to make them more deterministic
/// and to reduce the file size. Integers are written without a fractional
/// part (`itoa`), other numbers in the shortest round-trip representation
/// (`ryu`).
pub fn SvgFormatter::push_num(self : SvgFormatter, num : Double) -> Unit {
  write_num_to_buf(self.buf, num)
}

///|
/// Write an integer.
pub fn SvgFormatter::push_int(self : SvgFormatter, num : Int64) -> Unit {
  write_i64_dec(self.buf, num)
}

///|
/// Convenience method to write a list of space separated numbers.
pub fn SvgFormatter::push_nums(
  self : SvgFormatter,
  nums : ArrayView[Double],
) -> Unit {
  for i, num in nums {
    if i > 0 {
      self.buf.write_byte(b' ')
    }
    write_num_to_buf(self.buf, num)
  }
}

///|
fn SvgFormatter::push_num2(
  self : SvgFormatter,
  a : Double,
  b : Double,
) -> Unit {
  let buf = self.buf
  write_num_to_buf(buf, a)
  buf.write_byte(b' ')
  write_num_to_buf(buf, b)
}

///|
fn SvgFormatter::push_num3(
  self : SvgFormatter,
  a : Double,
  b : Double,
  c : Double,
) -> Unit {
  let buf = self.buf
  write_num_to_buf(buf, a)
  buf.write_byte(b' ')
  write_num_to_buf(buf, b)
  buf.write_byte(b' ')
  write_num_to_buf(buf, c)
}

///|
fn SvgFormatter::push_num4(
  self : SvgFormatter,
  a : Double,
  b : Double,
  c : Double,
  d : Double,
) -> Unit {
  let buf = self.buf
  write_num_to_buf(buf, a)
  buf.write_byte(b' ')
  write_num_to_buf(buf, b)
  buf.write_byte(b' ')
  write_num_to_buf(buf, c)
  buf.write_byte(b' ')
  write_num_to_buf(buf, d)
}

///|
fn SvgFormatter::push_num6(
  self : SvgFormatter,
  a : Double,
  b : Double,
  c : Double,
  d : Double,
  e : Double,
  f : Double,
) -> Unit {
  let buf = self.buf
  write_num_to_buf(buf, a)
  buf.write_byte(b' ')
  write_num_to_buf(buf, b)
  buf.write_byte(b' ')
  write_num_to_buf(buf, c)
  buf.write_byte(b' ')
  write_num_to_buf(buf, d)
  buf.write_byte(b' ')
  write_num_to_buf(buf, e)
  buf.write_byte(b' ')
  write_num_to_buf(buf, f)
}

///|
fn SvgFormatter::push_num7(
  self : SvgFormatter,
  a : Double,
  b : Double,
  c : Double,
  d : Double,
  e : Double,
  f : Double,
  g : Double,
) -> Unit {
  let buf = self.buf
  write_num_to_buf(buf, a)
  buf.write_byte(b' ')
  write_num_to_buf(buf, b)
  buf.write_byte(b' ')
  write_num_to_buf(buf, c)
  buf.write_byte(b' ')
  write_num_to_buf(buf, d)
  buf.write_byte(b' ')
  write_num_to_buf(buf, e)
  buf.write_byte(b' ')
  write_num_to_buf(buf, f)
  buf.write_byte(b' ')
  write_num_to_buf(buf, g)
}

///|
/// Write a value that implements [SvgDisplay].
pub fn[T : SvgDisplay] SvgFormatter::push(
  self : SvgFormatter,
  value : T,
) -> Unit {
  value.fmt(self)
}

///|
/// Zero-allocation decimal writer for `0 <= n < 1_000_000_000`.
fn write_u32_dec(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n < 10 {
    buf.write_byte((48 + n).to_byte())
    return
  }
  if n < 100 {
    let q = n / 10
    buf.write_byte((48 + q).to_byte())
    buf.write_byte((48 + (n - q * 10)).to_byte())
    return
  }
  let mut started = false
  let mut rem = n
  if rem >= 100_000_000 {
    let d = rem / 100_000_000
    buf.write_byte((48 + d).to_byte())
    rem -= d * 100_000_000
    started = true
  }
  if started || rem >= 10_000_000 {
    let d = rem / 10_000_000
    buf.write_byte((48 + d).to_byte())
    rem -= d * 10_000_000
    started = true
  }
  if started || rem >= 1_000_000 {
    let d = rem / 1_000_000
    buf.write_byte((48 + d).to_byte())
    rem -= d * 1_000_000
    started = true
  }
  if started || rem >= 100_000 {
    let d = rem / 100_000
    buf.write_byte((48 + d).to_byte())
    rem -= d * 100_000
    started = true
  }
  if started || rem >= 10_000 {
    let d = rem / 10_000
    buf.write_byte((48 + d).to_byte())
    rem -= d * 10_000
    started = true
  }
  if started || rem >= 1_000 {
    let d = rem / 1_000
    buf.write_byte((48 + d).to_byte())
    rem -= d * 1_000
    started = true
  }
  if started || rem >= 100 {
    let d = rem / 100
    buf.write_byte((48 + d).to_byte())
    rem -= d * 100
    started = true
  }
  if started || rem >= 10 {
    let d = rem / 10
    buf.write_byte((48 + d).to_byte())
    rem -= d * 10
  }
  buf.write_byte((48 + rem).to_byte())
}

///|
/// Writes exactly 9 zero-padded decimal digits (`0 <= n < 1_000_000_000`).
fn write_u32_dec9_padded(buf : @buffer.Buffer, n : Int32) -> Unit {
  let mut rem = n
  let d0 = rem / 100_000_000
  buf.write_byte((48 + d0).to_byte())
  rem -= d0 * 100_000_000
  let d1 = rem / 10_000_000
  buf.write_byte((48 + d1).to_byte())
  rem -= d1 * 10_000_000
  let d2 = rem / 1_000_000
  buf.write_byte((48 + d2).to_byte())
  rem -= d2 * 1_000_000
  let d3 = rem / 100_000
  buf.write_byte((48 + d3).to_byte())
  rem -= d3 * 100_000
  let d4 = rem / 10_000
  buf.write_byte((48 + d4).to_byte())
  rem -= d4 * 10_000
  let d5 = rem / 1_000
  buf.write_byte((48 + d5).to_byte())
  rem -= d5 * 1_000
  let d6 = rem / 100
  buf.write_byte((48 + d6).to_byte())
  rem -= d6 * 100
  let d7 = rem / 10
  buf.write_byte((48 + d7).to_byte())
  rem -= d7 * 10
  buf.write_byte((48 + rem).to_byte())
}

///|
/// Writes 1..9 fractional digits (`1 <= fp < 1_000_000_000`), preserving
/// leading zeros and stripping trailing zeros.
fn write_frac9_trimmed(buf : @buffer.Buffer, fp : Int32) -> Unit {
  let mut rem = fp
  let d0 = rem / 100_000_000
  buf.write_byte((48 + d0).to_byte())
  rem -= d0 * 100_000_000
  if rem == 0 {
    return
  }
  let d1 = rem / 10_000_000
  buf.write_byte((48 + d1).to_byte())
  rem -= d1 * 10_000_000
  if rem == 0 {
    return
  }
  let d2 = rem / 1_000_000
  buf.write_byte((48 + d2).to_byte())
  rem -= d2 * 1_000_000
  if rem == 0 {
    return
  }
  let d3 = rem / 100_000
  buf.write_byte((48 + d3).to_byte())
  rem -= d3 * 100_000
  if rem == 0 {
    return
  }
  let d4 = rem / 10_000
  buf.write_byte((48 + d4).to_byte())
  rem -= d4 * 10_000
  if rem == 0 {
    return
  }
  let d5 = rem / 1_000
  buf.write_byte((48 + d5).to_byte())
  rem -= d5 * 1_000
  if rem == 0 {
    return
  }
  let d6 = rem / 100
  buf.write_byte((48 + d6).to_byte())
  rem -= d6 * 100
  if rem == 0 {
    return
  }
  let d7 = rem / 10
  buf.write_byte((48 + d7).to_byte())
  rem -= d7 * 10
  if rem == 0 {
    return
  }
  buf.write_byte((48 + rem).to_byte())
}

///|
/// Zero-allocation decimal writer for `n >= 0L`.
fn write_u64_dec(buf : @buffer.Buffer, n : Int64) -> Unit {
  if n < 1_000_000_000L {
    write_u32_dec(buf, n.to_int())
    return
  }
  let hi = n / 1_000_000_000L
  let lo = (n - hi * 1_000_000_000L).to_int()
  if hi < 1_000_000_000L {
    write_u32_dec(buf, hi.to_int())
  } else {
    let hi2 = hi / 1_000_000_000L
    let lo2 = (hi - hi2 * 1_000_000_000L).to_int()
    write_u32_dec(buf, hi2.to_int())
    write_u32_dec9_padded(buf, lo2)
  }
  write_u32_dec9_padded(buf, lo)
}

///|
/// Zero-allocation decimal writer for signed `Int64`.
fn write_i64_dec(buf : @buffer.Buffer, num : Int64) -> Unit {
  if num == -9223372036854775807L - 1L {
    buf.write_bytesview(b"-9223372036854775808")
    return
  }
  if num < 0L {
    buf.write_byte(b'-')
    write_u64_dec(buf, -num)
  } else {
    write_u64_dec(buf, num)
  }
}

///|
/// Writes `num` directly into `buf`, matching [format_num] bit-for-bit.
///
/// Fast path: when `scaled = rust_round(1e9 * num)` satisfies `|scaled| < 1e15`,
/// `k = scaled.to_int64()` is exact (`1e15 < 2^53`), `1e9` is exact, and for
/// `|k| < 1e15` (`|v| < 1e6 < 2^20`), `0.5 * ulp(v) <= 2^-34 < 0.6e-10 < 1e-10`,
/// so `k / 1e9` stripped of trailing zeros is guaranteed to be the exact
/// shortest round-trip decimal representation of `k.to_double() / 1e9` (and in
/// scientific notation `d[.ddd]e-E` for `1 <= |k| < 10_000`).
fn write_num_to_buf(buf : @buffer.Buffer, num : Double) -> Unit {
  if num == 0.0 {
    buf.write_byte(b'0')
    return
  }
  let rounding_factor = 1.0e9
  let scaled = @library.rust_round(rounding_factor * num)
  if scaled > -1.0e15 && scaled < 1.0e15 {
    let k = scaled.to_int64()
    if k == 0L {
      buf.write_byte(b'0')
      return
    }
    let u = if k < 0L {
      buf.write_byte(b'-')
      -k
    } else {
      k
    }
    if u >= 10_000L {
      let ip = (u / 1_000_000_000L).to_int()
      let fp = (u % 1_000_000_000L).to_int()
      write_u32_dec(buf, ip)
      if fp != 0 {
        buf.write_byte(b'.')
        write_frac9_trimmed(buf, fp)
      }
      return
    }
    // 1 <= u < 10_000: scientific notation `d[.ddd]e-E` matching `ryu_format`.
    let mut m = u.to_int()
    let mut exp_digit = 9
    if m >= 1000 {
      exp_digit = 6
    } else if m >= 100 {
      exp_digit = 7
      m *= 10
    } else if m >= 10 {
      exp_digit = 8
      m *= 100
    } else {
      m *= 1000
    }
    let d0 = m / 1000
    buf.write_byte((48 + d0).to_byte())
    let mut rem = m - d0 * 1000
    if rem != 0 {
      buf.write_byte(b'.')
      let d1 = rem / 100
      buf.write_byte((48 + d1).to_byte())
      rem -= d1 * 100
      if rem != 0 {
        let d2 = rem / 10
        buf.write_byte((48 + d2).to_byte())
        rem -= d2 * 10
        if rem != 0 {
          buf.write_byte((48 + rem).to_byte())
        }
      }
    }
    buf.write_byte(b'e')
    buf.write_byte(b'-')
    buf.write_byte((48 + exp_digit).to_byte())
    return
  }
  let rounded = scaled / rounding_factor
  let as_int : Int64 = if rounded.is_nan() {
    0L
  } else if rounded >= 9223372036854775807.0 {
    9223372036854775807L
  } else if rounded <= -9223372036854775808.0 {
    -9223372036854775807L - 1L
  } else {
    rounded.to_int64()
  }
  if rounded == as_int.to_double() {
    write_i64_dec(buf, as_int)
    return
  }
  let s = ryu_format(rounded)
  for i in 0..<s.length() {
    buf.write_byte(s.unsafe_get(i).to_byte())
  }
}

///|
/// Formats a number like upstream's `SvgWrite::push_num`.
pub fn format_num(num : Double) -> String {
  let buf = @buffer.Buffer(capacity=24)
  write_num_to_buf(buf, num)
  @utf8.decode_lossy(buf.to_bytes())
}

///|
/// The `ryu` crate's `Buffer::format` of a double (shortest round-trip
/// digits; exponent notation outside of `1e-5 <= |x| < 1e16`).
fn ryu_format(f : Double) -> String {
  if f.is_nan() {
    return "NaN"
  }
  if f.is_inf() {
    return if f > 0.0 { "inf" } else { "-inf" }
  }
  let buf = StringBuilder()
  let bits = f.reinterpret_as_uint64()
  if bits >> 63 != 0 {
    buf.write_char('-')
  }
  let f = f.abs()
  if f == 0.0 {
    buf.write_string("0.0")
    return buf.to_string()
  }
  // Extract the shortest digits and the decimal exponent from Rust's
  // `Display` (which uses the same shortest round-trip digits).
  let s = @library.rust_display_f64(f)
  let (int_part, frac_part) = match s.find(".") {
    Some(i) =>
      (
        s.unsafe_substring(start=0, end=i),
        s.unsafe_substring(start=i + 1, end=s.length()),
      )
    None => (s, "")
  }
  let all = int_part + frac_part
  let mut start = 0
  while start < all.length() && all.unsafe_get(start) == '0' {
    start += 1
  }
  let mut end = all.length()
  while end > start && all.unsafe_get(end - 1) == '0' {
    end -= 1
  }
  let mantissa = all.unsafe_substring(start~, end~)
  let length = mantissa.length()
  // `10^(kk-1) <= v < 10^kk`
  let kk = int_part.length() - start
  let k = kk - length
  if 0 <= k && kk <= 16 {
    // 1234e7 -> 12340000000.0
    buf.write_string(mantissa)
    for _ in length..<kk {
      buf.write_char('0')
    }
    buf.write_string(".0")
  } else if 0 < kk && kk <= 16 {
    // 1234e-2 -> 12.34
    buf.write_string(mantissa.unsafe_substring(start=0, end=kk))
    buf.write_char('.')
    buf.write_string(mantissa.unsafe_substring(start=kk, end=length))
  } else if -5 < kk && kk <= 0 {
    // 1234e-6 -> 0.001234
    buf.write_string("0.")
    for _ in 0..<-kk {
      buf.write_char('0')
    }
    buf.write_string(mantissa)
  } else if length == 1 {
    // 1e30
    buf.write_string(mantissa)
    buf.write_char('e')
    buf.write_string((kk - 1).to_string())
  } else {
    // 1234e30 -> 1.234e33
    buf.write_string(mantissa.unsafe_substring(start=0, end=1))
    buf.write_char('.')
    buf.write_string(mantissa.unsafe_substring(start=1, end=length))
    buf.write_char('e')
    buf.write_string((kk - 1).to_string())
  }
  buf.to_string()
}

///|
/// A value that can be written as (part of) an SVG attribute.
pub(open) trait SvgDisplay {
  fn fmt(Self, SvgFormatter) -> Unit
}

///|
pub impl SvgDisplay for Char with fn fmt(self, f) {
  f.push_char(self)
}

///|
pub impl SvgDisplay for String with fn fmt(self, f) {
  f.push_str(self)
}

///|
pub impl SvgDisplay for Double with fn fmt(self, f) {
  f.push_num(self)
}

///|
/// Displays as an SVG transform. The exact representation is chosen based on
/// the specific transform. Either `matrix`, `scale`, or `translate` is used.
///
/// See <https://developer.mozilla.org/en-US/docs/Web/SVG/Attribute/transform>
pub(all) struct SvgTransform(@library.Transform)

///|
fn write_transform(f : SvgFormatter, ts : @library.Transform) -> Unit {
  let sx = ts.sx.get()
  let sy = ts.sy.get()
  let kx = ts.kx.get()
  let ky = ts.ky.get()
  let tx = ts.tx.to_pt()
  let ty = ts.ty.to_pt()
  if ts.is_only_scale() {
    f.buf.write_bytesview(b"scale(")
    if sx == sy {
      write_num_to_buf(f.buf, sx)
    } else {
      f.push_num2(sx, sy)
    }
    f.buf.write_byte(b')')
  } else if ts.is_only_translate() {
    f.buf.write_bytesview(b"translate(")
    if ty == 0.0 {
      write_num_to_buf(f.buf, tx)
    } else {
      f.push_num2(tx, ty)
    }
    f.buf.write_byte(b')')
  } else {
    f.buf.write_bytesview(b"matrix(")
    f.push_num6(sx, ky, kx, sy, tx, ty)
    f.buf.write_byte(b')')
  }
}

///|
pub impl SvgDisplay for SvgTransform with fn fmt(self, f) {
  let SvgTransform(ts) = self
  write_transform(f, ts)
}

///|
/// An SVG URL.
pub(all) struct SvgUrl(DedupId)

///|
pub impl SvgDisplay for SvgUrl with fn fmt(self, f) {
  let SvgUrl(id) = self
  f.buf.write_bytesview(b"url(#")
  write_dedup_id(f, id)
  f.buf.write_byte(b')')
}

///|
/// A referenced SVG ID.
pub(all) struct SvgIdRef(DedupId)

///|
pub impl SvgDisplay for SvgIdRef with fn fmt(self, f) {
  let SvgIdRef(id) = self
  f.buf.write_byte(b'#')
  write_dedup_id(f, id)
}
