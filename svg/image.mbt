// Port of `typst-svg/src/image.rs`: rendering of images, images prepared
// for the web platform (`WebImage`) and the CSS `image-rendering`
// conversion.

///|
let b64_alphabet : Bytes = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

///|
fn write_base64_to_buf(buf : @buffer.Buffer, data : Bytes) -> Unit {
  let len = data.length()
  let mut i = 0
  while i + 3 <= len {
    let b0 = data.unsafe_get(i).to_int()
    let b1 = data.unsafe_get(i + 1).to_int()
    let b2 = data.unsafe_get(i + 2).to_int()
    let n = (b0 << 16) | (b1 << 8) | b2
    let c0 = b64_alphabet.unsafe_get((n >> 18) & 0x3F).to_uint()
    let c1 = b64_alphabet.unsafe_get((n >> 12) & 0x3F).to_uint()
    let c2 = b64_alphabet.unsafe_get((n >> 6) & 0x3F).to_uint()
    let c3 = b64_alphabet.unsafe_get(n & 0x3F).to_uint()
    buf.write_uint_be((c0 << 24) | (c1 << 16) | (c2 << 8) | c3)
    i += 3
  }
  let rem = len - i
  if rem == 1 {
    let n = data.unsafe_get(i).to_int() << 16
    let c0 = b64_alphabet.unsafe_get((n >> 18) & 0x3F).to_uint()
    let c1 = b64_alphabet.unsafe_get((n >> 12) & 0x3F).to_uint()
    buf.write_uint_be((c0 << 24) | (c1 << 16) | 0x3D3DU)
  } else if rem == 2 {
    let n = (data.unsafe_get(i).to_int() << 16) |
      (data.unsafe_get(i + 1).to_int() << 8)
    let c0 = b64_alphabet.unsafe_get((n >> 18) & 0x3F).to_uint()
    let c1 = b64_alphabet.unsafe_get((n >> 12) & 0x3F).to_uint()
    let c2 = b64_alphabet.unsafe_get((n >> 6) & 0x3F).to_uint()
    buf.write_uint_be((c0 << 24) | (c1 << 16) | (c2 << 8) | 0x3DU)
  }
}

///|
fn WebImageFormat::mime_bytes(self : WebImageFormat) -> BytesView {
  match self {
    Png => b"image/png"
    Jpg => b"image/jpeg"
    Gif => b"image/gif"
    Webp => b"image/webp"
    Svg => b"image/svg+xml"
  }
}

///|
/// Render an image element.
fn SVGRenderer::render_image(
  _self : SVGRenderer,
  svg : SvgElem,
  state : State,
  image : @library.Image,
  size : @library.Axes[@library.Abs],
) -> Unit {
  let web = WebImage::new(image)
  let svg = svg.elem("image")
  if !state.transform.is_identity() {
    svg.attr_transform_raw(b"transform", state.transform) |> ignore
  }
  let buf = svg.xml.begin_attribute_raw(b"xlink:href")
  buf.write_bytesview(b"data:")
  buf.write_bytesview(web.format.mime_bytes())
  buf.write_bytesview(b";base64,")
  write_base64_to_buf(buf, web.data)
  svg.xml.end_attribute()
  svg.attr_num_raw(b"width", size.x.to_pt()) |> ignore
  svg.attr_num_raw(b"height", size.y.to_pt()) |> ignore
  svg.attr_raw_kv(b"preserveAspectRatio", b"none") |> ignore
  if convert_image_scaling(image.scaling()) is Some(value) {
    svg.attr_with("style", attr => {
      attr.push_bytes_raw(b"image-rendering: ")
      attr.push_str(value)
    })
    |> ignore
  }
  svg.end()
}

///|
/// Converts an image scaling to a CSS `image-rendering` property value.
pub fn convert_image_scaling(
  scaling : @library.Smart[@library.ImageScaling],
) -> String? {
  match scaling {
    Auto => None
    Custom(Smooth) =>
      // This is still experimental and not implemented in all major
      // browsers.
      // https://developer.mozilla.org/en-US/docs/Web/CSS/image-rendering#browser_compatibility
      Some("smooth")
    Custom(Pixelated) => Some("pixelated")
  }
}

///|
/// An image format supported on the web.
#derive(Eq, Debug)
pub(all) enum WebImageFormat {
  Png
  Jpg
  Gif
  Webp
  Svg
}

///|
/// The mime type for this format.
pub fn WebImageFormat::mime(self : WebImageFormat) -> String {
  match self {
    Png => "image/png"
    Jpg => "image/jpeg"
    Gif => "image/gif"
    Webp => "image/webp"
    Svg => "image/svg+xml"
  }
}

///|
/// The canonical extension used for this format.
pub fn WebImageFormat::extension(self : WebImageFormat) -> String {
  match self {
    Png => "png"
    Jpg => "jpg"
    Gif => "gif"
    Webp => "webp"
    Svg => "svg"
  }
}

///|
/// An image that is prepared for use in the web platform (SVG or HTML).
#derive(Eq, Debug)
pub(all) struct WebImage {
  format : WebImageFormat
  data : Bytes
}

///|
/// Prepare an image for embedding in SVG or HTML.
pub fn WebImage::new(image : @library.Image) -> WebImage {
  let (format, data) = match image.kind() {
    Raster(raster) =>
      match raster.format() {
        Exchange(format) =>
          (
            match format {
              Png => WebImageFormat::Png
              Jpg => Jpg
              Gif => Gif
              Webp => Webp
            },
            raster.data(),
          )
        Pixel(_) => {
          let dynamic = raster.dynamic()
          let color : @codecs.PngColorType = match dynamic.color {
            L8 => Grayscale
            La8 => GrayscaleAlpha
            Rgb8 => Rgb
            Rgba8 => Rgba
            _ => abort("pixel images have 8-bit channels")
          }
          let png = @codecs.encode_png(
            dynamic.buf[:],
            dynamic.width.reinterpret_as_int(),
            dynamic.height.reinterpret_as_int(),
            color,
            icc_profile?=raster.icc().map(icc => icc[:]),
          )
          (WebImageFormat::Png, png)
        }
      }
    Svg(svg) => (WebImageFormat::Svg, svg.data())
    Pdf(pdf) => (WebImageFormat::Svg, @utf8.encode(pdf_to_svg(pdf)))
  }
  { format, data, }
}

///|
/// Turns the image into a base64 URL.
///
/// The format of the URL is `data:{mime};base64,`.
pub fn WebImage::to_base64_url(self : WebImage) -> String {
  let mime = self.format.mime_bytes()
  let cap = 5 + mime.length() + 8 + (self.data.length() + 2) / 3 * 4
  let buf = @buffer.Buffer(capacity=cap)
  buf.write_bytesview(b"data:")
  buf.write_bytesview(mime)
  buf.write_bytesview(b";base64,")
  write_base64_to_buf(buf, self.data)
  @utf8.decode_lossy(buf.to_bytes())
}

///|
/// Select the substitute for one of the 14 PDF standard fonts
/// (`typst_assets::pdf`).
fn select_standard_font(
  font : @hayro_interpret.StandardFont,
) -> (Bytes, Int32)? {
  let bytes = match font {
    Helvetica => @pdf_fonts.sans()
    HelveticaBold => @pdf_fonts.sans_bold()
    HelveticaOblique => @pdf_fonts.sans_italic()
    HelveticaBoldOblique => @pdf_fonts.sans_bold_italic()
    Courier => @pdf_fonts.fixed()
    CourierBold => @pdf_fonts.fixed_bold()
    CourierOblique => @pdf_fonts.fixed_italic()
    CourierBoldOblique => @pdf_fonts.fixed_bold_italic()
    TimesRoman => @pdf_fonts.serif()
    TimesBold => @pdf_fonts.serif_bold()
    TimesItalic => @pdf_fonts.serif_italic()
    TimesBoldItalic => @pdf_fonts.serif_bold_italic()
    ZapfDingBats => @pdf_fonts.ding_bats()
    Symbol => @pdf_fonts.symbol()
  }
  Some((bytes, 0))
}

///|
// Keep this in sync with `typst-png`!
fn pdf_to_svg(pdf : @library.PdfImage) -> String {
  let interpreter_settings : @hayro_interpret.InterpreterSettings = {
    font_resolver: query => {
      match query {
        Standard(s) => select_standard_font(s)
        Fallback(f) => select_standard_font(f.pick_standard_font())
      }
    },
    cmap_resolver: _ => None,
    warning_sink: _ => (),
    render_annotations: false,
  }
  let cache = @hayro_svg.RenderCache::new()
  @hayro_svg.convert(pdf.page(), cache, interpreter_settings, {
    bg_color: [0, 0, 0, 0],
  })
}
