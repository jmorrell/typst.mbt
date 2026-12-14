///|
/// A lossless WebP with a VP8X canvas of `width` x `height` pixels (no
/// alpha) and a 1x1 image.
fn extended_webp(width : Int32, height : Int32) -> Bytes {
  let w = width - 1
  let h = height - 1
  let header : Array[Byte] = [
    0x00,
    0x00,
    0x00,
    0x00,
    (w & 0xFF).to_byte(),
    ((w >> 8) & 0xFF).to_byte(),
    ((w >> 16) & 0xFF).to_byte(),
    (h & 0xFF).to_byte(),
    ((h >> 8) & 0xFF).to_byte(),
    ((h >> 16) & 0xFF).to_byte(),
  ]
  b"RIFF\x24\x00\x00\x00WEBPVP8X\x0a\x00\x00\x00" +
  Bytes::from_array(header) +
  b"VP8L\x05\x00\x00\x00\x2f\x00\x00\x00\x00\x00"
}

///|
test "decode_webp: a canvas whose pixels do not fit an Int32 is too large" {
  // 32768 x 16384 RGB pixels fit, but the RGBA scratch buffer of the
  // lossless decoder does not.
  let large = extended_webp(32768, 16384)
  let err = (f : () -> Unit raise @codecs.ImageError) => {
    f() catch {
      @codecs.ImageError(msg) => return msg
    }
    "ok"
  }
  inspect(
    err(() => ignore(@codecs.decode_webp(large[:]))),
    content="Format error decoding WebP: Image too large",
  )
  inspect(
    err(() => ignore(@codecs.decode_webp_image(large[:]))),
    content="Format error decoding WebP: Image too large",
  )
  // The container is fine (krilla would not skip the image): only
  // `read_image` fails.
  let decoder = @codecs.WebPDecoder::new(large[:])
  assert_eq(decoder.dimensions().0, 32768)
  assert_eq(decoder.dimensions().1, 16384)
  inspect(err(() => ignore(decoder.read_image())), content="Image too large")
  // RGB pixels that do not fit either.
  inspect(
    err(() => ignore(@codecs.decode_webp(extended_webp(32768, 32768)[:]))),
    content="Format error decoding WebP: Image too large",
  )
  // A small canvas gets to the (here corrupt) image data.
  inspect(
    err(() => ignore(@codecs.decode_webp(extended_webp(1, 1)[:]))),
    content="Format error decoding WebP: Corrupt bitstream",
  )
}
