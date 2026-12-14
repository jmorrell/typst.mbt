// Port of the parts of the `png` crate's encoder (v0.18.1, `src/encoder.rs`,
// `src/filter/mod.rs`, `src/filter/paeth.rs`) that the `image` crate's
// `PngEncoder` uses with its default settings (`CompressionType::Fast` =
// `DeflateCompression::FdeflateUltraFast`, `FilterType::Adaptive`), and that
// `png::Encoder` uses with its own defaults (`Compression::Balanced` =
// `DeflateCompression::Level(6)` through flate2/zlib-rs, `Filter::Adaptive`).

///|
/// The color type of a PNG image.
#derive(Eq, Debug)
pub(all) enum PngColorType {
  Grayscale
  Rgb
  Indexed
  GrayscaleAlpha
  Rgba
}

///|
/// The numeric code of the color type.
pub fn PngColorType::code(self : PngColorType) -> Int32 {
  match self {
    Grayscale => 0
    Rgb => 2
    Indexed => 3
    GrayscaleAlpha => 4
    Rgba => 6
  }
}

///|
/// The color type with the given numeric code.
pub fn PngColorType::from_code(n : Int32) -> PngColorType? {
  match n {
    0 => Some(Grayscale)
    2 => Some(Rgb)
    3 => Some(Indexed)
    4 => Some(GrayscaleAlpha)
    6 => Some(Rgba)
    _ => None
  }
}

///|
/// The number of samples per pixel.
pub fn PngColorType::samples(self : PngColorType) -> Int32 {
  match self {
    Grayscale | Indexed => 1
    Rgb => 3
    GrayscaleAlpha => 2
    Rgba => 4
  }
}

///|
/// The CRC-32 checksum of the given bytes (as used by PNG chunks).
pub fn crc32(parts : Array[BytesView]) -> UInt32 {
  let mut c = 0U
  for part in parts {
    c = crc32_braid(c, part)
  }
  c
}

///|
/// Writes a PNG chunk (length, type, data, CRC).
fn write_chunk(w : Buffer, name : Bytes, data : BytesView) -> Unit {
  write_u32_be(w, data.length().reinterpret_as_uint())
  w.write_bytesview(name)
  w.write_bytesview(data)
  write_u32_be(w, crc32([name[:], data]))
}

///|
/// The PNG signature.
let png_signature : Bytes = b"\x89PNG\r\n\x1a\n"

///|
/// Encodes 8-bit image data as a PNG (upstream: `image::codecs::png::
/// PngEncoder::new(..)`, `set_icc_profile(icc_profile)` if given, then
/// `write_image(..)`).
pub fn encode_png(
  data : BytesView,
  width : Int32,
  height : Int32,
  color : PngColorType,
  icc_profile? : BytesView,
) -> Bytes {
  write_png(
    width,
    height,
    color,
    encode_image_data(data, width, height, color),
    icc_profile?,
  )
}

///|
/// Writes the PNG signature, the IHDR chunk, the ICC profile, the compressed
/// image data and the IEND chunk (upstream `Writer::encode_header` with only
/// `icc_profile` set besides the size and color, then the image data).
fn write_png(
  width : Int32,
  height : Int32,
  color : PngColorType,
  zlib_encoded : Bytes,
  icc_profile? : BytesView,
) -> Bytes {
  let w = Buffer()
  w.write_bytesview(png_signature)

  // Encode the IHDR chunk
  let ihdr = FixedArray::make(13, b'\x00')
  for i in 0..<4 {
    ihdr[i] = (width >> (8 * (3 - i))).to_byte()
    ihdr[4 + i] = (height >> (8 * (3 - i))).to_byte()
  }
  ihdr[8] = b'\x08' // bit depth
  ihdr[9] = color.code().to_byte()
  write_chunk(w, b"IHDR", Bytes::makei(13, i => ihdr[i])[:])
  // The `image` crate's `PngEncoder` sets the profile only if it is not
  // empty.
  if icc_profile is Some(icc) && !icc.is_empty() {
    write_iccp_chunk(w, "_", icc)
  }
  write_zlib_encoded_idat(w, zlib_encoded[:])
  write_chunk(w, b"IEND", b""[:])
  w.to_bytes()
}

///|
/// Upstream `Writer::write_iccp_chunk`: the profile name (ISO 8859-1), a NUL,
/// the compression method (0) and the profile compressed with `flate2`'s
/// default level.
fn write_iccp_chunk(w : Buffer, profile_name : String, icc : BytesView) -> Unit {
  guard profile_name.length() is (1..<=79) &&
    profile_name.iter().all(c => c.to_int() is (1..<=0xFF)) else {
    abort("invalid ICC profile name")
  }
  let data = Buffer()
  for c in profile_name {
    data.write_byte(c.to_int().to_byte())
  }
  data.write_bytesview(b"\x00\x00"[:])
  data.write_bytesview(zlib_compress(icc)[:])
  write_chunk(w, b"iCCP", data.to_bytes()[:])
}

///|
/// The maximum length of an IDAT chunk (upstream `MAX_IDAT_CHUNK_LEN`).
const MAX_IDAT_CHUNK_LEN : Int32 = 0x7FFFFFFF

///|
/// Upstream `Writer::write_zlib_encoded_idat`.
fn write_zlib_encoded_idat(w : Buffer, zlib_encoded : BytesView) -> Unit {
  let mut i = 0
  while i < zlib_encoded.length() {
    let n = @cmp.minimum(MAX_IDAT_CHUNK_LEN, zlib_encoded.length() - i)
    write_chunk(w, b"IDAT", zlib_encoded[i:i + n])
    i += n
  }
}

///|
/// Encodes 8-bit image data as a PNG with the `png` crate's default settings
/// (upstream `png::Encoder::new(w, width, height)` with the given color type
/// and `BitDepth::Eight`, then `write_header()` and `write_image_data(data)`):
/// adaptive filtering and zlib level 6 (`Compression::Balanced`).
pub fn encode_png_balanced(
  data : BytesView,
  width : Int32,
  height : Int32,
  color : PngColorType,
) -> Bytes {
  write_png(
    width,
    height,
    color,
    encode_image_data_level(data, width, height, color, 6),
  )
}

///|
/// The filter type bytes written before each row.
let png_filter_type_bytes : FixedArray[Bytes] = [
  b"\x00", b"\x01", b"\x02", b"\x03", b"\x04",
]

///|
/// Filters and compresses the image data (upstream
/// `Writer::write_image_data` with `DeflateCompression::Level(level)`).
fn encode_image_data_level(
  data : BytesView,
  width : Int32,
  height : Int32,
  color : PngColorType,
  level : Int32,
) -> Bytes {
  let bpp = color.samples()
  let in_len = width * bpp
  let mut prev = FixedArray::make(in_len, b'\x00')
  let current = FixedArray::make(in_len + 1, b'\x00')
  let scratch = FixedArray::make(in_len + 1, b'\x00')
  let line = FixedArray::make(in_len, b'\x00')
  let zlib = ZlibEncoder::new(level)
  let mut line = line
  for y in 0..<height {
    line.blit_from_bytesview(0, data[y * in_len:(y + 1) * in_len])
    let filter_type = adaptive_filter(bpp, prev, line, current, scratch)
    zlib.write_all(png_filter_type_bytes[filter_type][:])
    zlib.write_all_array(current, 1, in_len)
    // The current line becomes the previous one (instead of a copy).
    let next = prev
    prev = line
    line = next
  }
  zlib.finish()
}

///|
/// Filters and compresses the image data (upstream
/// `Writer::write_image_data` with `DeflateCompression::FdeflateUltraFast`).
fn encode_image_data(
  data : BytesView,
  width : Int32,
  height : Int32,
  color : PngColorType,
) -> Bytes {
  let bpp = color.samples()
  let in_len = width * bpp
  let mut prev = FixedArray::make(in_len, b'\x00')
  let compressor = Compressor::new()
  let current = FixedArray::make(in_len + 1, b'\x00')
  let scratch = FixedArray::make(in_len + 1, b'\x00')
  let mut line = FixedArray::make(in_len, b'\x00')
  for y in 0..<height {
    line.blit_from_bytesview(0, data[y * in_len:(y + 1) * in_len])
    let filter_type = adaptive_filter(bpp, prev, line, current, scratch)
    current[0] = filter_type.to_byte()
    compressor.write_data(Bytes::from_array(current[:])[:])
    // The current line becomes the previous one (instead of a copy).
    let next = prev
    prev = line
    line = next
  }
  let compressed = compressor.finish()
  if compressed.length() >
    StoredOnlyCompressor::compressed_size((in_len + 1) * height) {
    // Write uncompressed data since the result from fast compression would
    // take more space than that.
    //
    // This is essentially a fallback to NoCompression.
    let compressor = StoredOnlyCompressor::new()
    for y in 0..<height {
      compressor.write_data(b"\x00"[:])
      compressor.write_data(data[y * in_len:(y + 1) * in_len])
    }
    compressor.finish()
  } else {
    compressed
  }
}

///|
/// Upstream `filter_paeth_fpnge`.
fn filter_paeth(a : Int32, b : Int32, c : Int32) -> Int32 {
  let pa = @cmp.maximum(b, c) - @cmp.minimum(c, b)
  let pb = @cmp.maximum(a, c) - @cmp.minimum(c, a)
  let pc = if (a < c) == (c < b) {
    @cmp.maximum(pa, pb) - @cmp.minimum(pa, pb)
  } else {
    255
  }
  if pa <= pb && pa <= pc {
    a
  } else if pb <= pc {
    b
  } else {
    c
  }
}

///|
/// Chooses the filter with the least `sum_buffer` cost (upstream
/// `adaptive_filter`). Returns the filter code; `output[1..]` holds the
/// filtered row.
fn adaptive_filter(
  bpp : Int32,
  previous : FixedArray[Byte],
  current : FixedArray[Byte],
  output : FixedArray[Byte],
  scratch : FixedArray[Byte],
) -> Int32 {
  let mut min_cost = 0xFFFFFFFFFFFFFFFFUL
  let mut filter_choice = 0
  // The best row so far and the buffer for the next filter: the candidates
  // alternate between `output` and `scratch` so that the best one is kept
  // instead of being recomputed like upstream does (same bytes).
  let mut best = output
  let mut out = output
  for filter in adaptive_filter_order[:] {
    // A filter whose cost exceeds the minimum so far cannot be chosen, so
    // its computation can stop early (with a partially filtered row).
    let cost = filter_row_cost(filter, bpp, previous, current, out, min_cost)
    if cost <= min_cost {
      min_cost = cost
      filter_choice = filter
      best = out
      out = if physical_equal(out, output) { scratch } else { output }
      if cost == 0 {
        break
      }
    }
  }
  if !physical_equal(best, output) {
    best.blit_to(output, len=current.length(), src_offset=1, dst_offset=1)
  }
  filter_choice
}

///|
/// Up, Sub, Avg, Paeth (the order of upstream's adaptive filter).
let adaptive_filter_order : ReadOnlyArray[Int32] = [2, 1, 3, 4]
