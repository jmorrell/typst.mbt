///|
/// Expected PNG sizes and CRC-32 checksums of the output of upstream
/// `image::codecs::png::PngEncoder` (image 0.25.10, png 0.18.1) for
/// generated pixel data, produced with a Rust probe.
let png_vectors : Array[(String, Int32, Int32, String, Int32, UInt32)] = [
  ("Rgb8", 3, 3, "grad", 98, 0xD9F15588U),
  ("Rgb8", 17, 9, "grad", 536, 0xC07807B3U),
  ("Rgb8", 40, 30, "rand", 3698, 0x656317BCU),
  ("Rgb8", 64, 64, "grad", 12420, 0x5A8519BEU),
  ("Rgb8", 5, 7, "zero", 133, 0x577CDC9EU),
  ("Rgb8", 300, 300, "smooth", 98439, 0xB2AE6E83U),
  ("Rgba8", 3, 3, "grad", 107, 0xB4B6A091U),
  ("Rgba8", 17, 9, "grad", 689, 0x38F4DAEEU),
  ("Rgba8", 40, 30, "rand", 4898, 0x96D03D4AU),
  ("Rgba8", 64, 64, "grad", 640, 0x62C8C343U),
  ("Rgba8", 5, 7, "zero", 142, 0x0197ACE5U),
  ("Rgba8", 300, 300, "smooth", 99903, 0x7D61743DU),
  ("Luma8", 3, 3, "grad", 80, 0xEB49A937U),
  ("Luma8", 17, 9, "grad", 230, 0xC40AA7AEU),
  ("Luma8", 40, 30, "rand", 1298, 0xEA202738U),
  ("Luma8", 64, 64, "grad", 3745, 0x786AD9C6U),
  ("Luma8", 5, 7, "zero", 110, 0xD116F4B6U),
  ("Luma8", 300, 300, "smooth", 34076, 0xC2F36422U),
  ("Lumaa8", 3, 3, "grad", 89, 0xA524D033U),
  ("Lumaa8", 17, 9, "grad", 376, 0xA00FBA26U),
  ("Lumaa8", 40, 30, "rand", 2498, 0x12303229U),
  ("Lumaa8", 64, 64, "grad", 8324, 0x6FEF1FD9U),
  ("Lumaa8", 5, 7, "zero", 136, 0xDDCF8B75U),
  ("Lumaa8", 300, 300, "smooth", 67878, 0x350AFF9AU),
]

///|
test "encode_png matches upstream" {
  let mut seed = 12345U
  for vector in png_vectors {
    let (enc, w, h, kind, len, crc) = vector
    let (color, ch) : (@codecs.PngColorType, Int32) = match enc {
      "Rgb8" => (Rgb, 3)
      "Rgba8" => (Rgba, 4)
      "Luma8" => (Grayscale, 1)
      _ => (GrayscaleAlpha, 2)
    }
    let n = w * h * ch
    let data = Bytes::makei(n, j => {
      match kind {
        "grad" => (j * 7 % 256).to_byte()
        "rand" => {
          seed = seed * 1103515245U + 12345U
          (seed >> 16).to_byte()
        }
        "zero" => b'\x00'
        _ => (j / ch / 300 + j % 5).to_byte()
      }
    })
    let png = @codecs.encode_png(data[:], w, h, color)
    assert_eq(png.length(), len, msg="\{enc} \{w}x\{h} \{kind}")
    assert_eq(@codecs.crc32([png[:]]), crc, msg="\{enc} \{w}x\{h} \{kind}")
  }
}

///|
test "encode_png writes the ICC profile like upstream" {
  let pixels = Bytes::makei(4 * 3 * 3, j => (j * 11 % 256).to_byte())
  let icc = Bytes::makei(600, j => (j % 37 + j / 50).to_byte())
  let plain = @codecs.encode_png(pixels[:], 4, 3, Rgb)
  let png = @codecs.encode_png(pixels[:], 4, 3, Rgb, icc_profile=icc[:])
  // Upstream `Writer::encode_header`: the `iCCP` chunk directly follows
  // `IHDR` (8 + 25 bytes); its data is the name `_`, a NUL, the compression
  // method 0 and the profile compressed by `flate2` at its default level.
  let data = Bytes::from_array(
    [b'_', b'\x00', b'\x00'] + @codecs.zlib_compress(icc[:]).to_array(),
  )
  let n = data.length()
  let len = Bytes::makei(4, i => (n >> (8 * (3 - i))).to_byte())
  let chunk = Bytes::from_array(
    len.to_array() +
    b"iCCP".to_array() +
    data.to_array() +
    Bytes::makei(4, i => {
      (@codecs.crc32([b"iCCP"[:], data[:]]) >> (8 * (3 - i))).to_byte()
    }).to_array(),
  )
  assert_eq(png[:33], plain[:33])
  assert_eq(png[33:33 + chunk.length()], chunk[:])
  assert_eq(png[33 + chunk.length():], plain[33:])
  assert_eq(@codecs.read_png_info(png[:]).icc_profile, Some(icc))
  // An empty profile is not written (`PngEncoder` ignores it).
  assert_eq(@codecs.encode_png(pixels[:], 4, 3, Rgb, icc_profile=b""[:]), plain)
}

///|
test "encode_png compresses the ICC profile like flate2" {
  // The profile of the flate2 vector `(6, 70000, 67030, 0x9D01591D)` in
  // `zlib_deflate_test.mbt`, written whole like `write_iccp_chunk` does.
  let icc = gen_data(70000)
  let png = @codecs.encode_png(
    b"\x00\x00\x00"[:],
    1,
    1,
    Rgb,
    icc_profile=icc[:],
  )
  // Signature, IHDR, then the iCCP length and type.
  let n = (png[33].to_int() << 24) |
    (png[34].to_int() << 16) |
    (png[35].to_int() << 8) |
    png[36].to_int()
  assert_eq(png[37:41], b"iCCP"[:])
  assert_eq(n, 3 + 67030)
  assert_eq(png[41:44], b"_\x00\x00"[:])
  assert_eq(@codecs.crc32([png[44:41 + n]]), 0x9D01591DU)
}
