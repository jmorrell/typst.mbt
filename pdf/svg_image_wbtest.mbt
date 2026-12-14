// krilla-svg's raster images in an SVG: a file whose metadata cannot be read
// is skipped, and a decoding error (which krilla reports when the document is
// written) is noted for the caller.

///|
/// The image and the noted error of a GIF in an SVG.
fn gif_case(data : Bytes) -> (Bool, String?) {
  let cache = SvgFontCache::new()
  let image = svg_gif_image(data, cache)
  (image is Some(_), cache.image_error)
}

///|
test "svg_gif_image: errors of read_info, read_next_frame and empty files" {
  let header = b"GIF89a\x01\x00\x01\x00\x80\x00\x00"
  let palette = b"\x00\x00\x00\xff\xff\xff"
  let descriptor = b"\x2c\x00\x00\x00\x00\x01\x00\x01\x00\x00"
  let gif = (parts : Array[Bytes]) => {
    let buf : Array[Byte] = []
    for part in parts {
      buf.append(part.to_array())
    }
    Bytes::from_array(buf)
  }
  // A valid 1x1 image.
  let valid = gif([header, palette, descriptor, b"\x02\x02\x44\x01\x00\x3b"])
  assert_eq(gif_case(valid), (true, None))
  // Too short for `imagesize` (12 bytes): skipped.
  assert_eq(gif_case(b"GIF89a\x01\x00\x01\x00\x00"), (false, None))
  // Errors of `read_info` are lowercased.
  assert_eq(
    gif_case(b"GIF8\x00\x00\x01\x00\x01\x00\x00\x00"),
    (false, Some("malformed gif header")),
  )
  assert_eq(
    gif_case(gif([header, palette])),
    (false, Some("unexpected end of file")),
  )
  // The header ends on the byte after the image block type, so the end of
  // the file there is an error of `read_info`, and later errors are those of
  // `read_next_frame`.
  assert_eq(
    gif_case(gif([header, palette, b"\x2c"])),
    (false, Some("unexpected end of file")),
  )
  assert_eq(
    gif_case(gif([header, palette, b"\x2c\x00"])),
    (false, Some("Unexpected End of File")),
  )
  assert_eq(
    gif_case(gif([header, palette, b"\x00\x00"])),
    (false, Some("unknown block type encountered")),
  )
  // An invalid LZW code (7 before any string was defined).
  assert_eq(
    gif_case(gif([header, palette, descriptor, b"\x02\x01\x07\x00\x3b"])),
    (false, Some("invalid code in LZW stream")),
  )
  // No frame.
  assert_eq(
    gif_case(gif([header, palette, b"\x3b\x00"])),
    (false, Some("GIF image seems to be empty")),
  )
  assert_eq(
    gif_case(gif([header, palette, b"\x21\xfe\x00\x3b"])),
    (false, Some("GIF image seems to be empty")),
  )
}

///|
/// The image and the noted error of a WebP in an SVG.
fn webp_case(data : Bytes) -> (Bool, String?) {
  let cache = SvgFontCache::new()
  let image = svg_webp_image(data, cache)
  (image is Some(_), cache.image_error)
}

///|
test "svg_webp_image: metadata errors skip, decoding errors are noted" {
  let valid = @base64.decode(
    "UklGRjABAABXRUJQVlA4ICQBAACwBgCdASolABcAP5m4z2A5LqklqqwDIDMJ" +
    "bA3HRMDQPhPP2rBPZ88qO0zx/BbtfBhJOTMTN3a5CHfbmDMKAAD+0jfdnmSX" +
    "wXYFEBkHbO5iryPbP8B3Q1wkpFsJpOLqGrBT1H/BnKsV2iO67LR0jbsHq1yb" +
    "hkmEbW2X6OKbKYyrDV2mlAY0ijaNKWU3CZKiri2GRPo823agV3i7AYffJoeO" +
    "fRgnDRbgcgCjNuPadrGhRizE6KcMQw0/ru6G+ALbjohe0fmOf6+B5NG69YXI" +
    "EGrm6IaIAN+CidZcOs8+A8+1ybDKwHguZiZ5iS6a9UQ2m49lYOvDGFw9PGYI" +
    "dcjVhvApkddEKTT+bGjAkfUyDc14in5PlgE2Qyf3DMA/nw/sSt9UAAAA",
  )
  assert_eq(webp_case(valid), (true, None))
  // `WebPDecoder::new` fails: skipped.
  assert_eq(webp_case(b"RIFX\x00\x00\x00\x00WEBP"), (false, None))
  // A lossless 1x1 image without image data: `read_image` fails, and the
  // error is lowercased.
  let lossless = b"RIFF\x12\x00\x00\x00WEBPVP8L\x05\x00\x00\x00\x2f\x00\x00\x00\x00\x00"
  // (`BitStreamError`, "Corrupt bitstream").
  assert_eq(webp_case(lossless), (false, Some("corrupt bitstream")))
}
