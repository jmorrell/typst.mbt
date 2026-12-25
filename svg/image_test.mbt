///|
/// A raw-pixel image of 2x2 RGB pixels with the given ICC profile.
fn pixel_image(icc : Bytes) -> @library.Image raise {
  let format : @library.PixelFormat = { encoding: Rgb8, width: 2, height: 2, }
  let raster = @library.RasterImage::new(
    Bytes::makei(12, i => (i * 20).to_byte()),
    Pixel(format),
    Custom(icc),
  )
  @library.Image::new(Raster(raster), None, Auto)
}

///|
test "WebImage embeds the ICC profile of a pixel image" {
  let icc = Bytes::makei(300, i => (i % 23).to_byte())
  let web = @svg.WebImage::new(pixel_image(icc))
  assert_eq(web.format, Png)
  assert_eq(@codecs.read_png_info(web.data[:]).icc_profile, Some(icc))
  // An empty profile is not written.
  let web = @svg.WebImage::new(pixel_image(b""))
  assert_eq(@codecs.read_png_info(web.data[:]).icc_profile, None)
}

///|
test "WebImage base64 url matches standard encoding" {
  for sample in [b"", b"f", b"fo", b"foo", b"foob", b"fooba", b"foobar"] {
    let web : @svg.WebImage = { format: Png, data: sample, }
    assert_eq(
      web.to_base64_url(),
      "data:image/png;base64," + @base64.encode(sample[:]),
    )
  }
}
