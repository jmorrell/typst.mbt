// Media: an image as the bytes PowerPoint embeds (plan §3.4).
//
// PNG, JPEG and GIF stay as they are. Formats PowerPoint does not read
// (WebP, raw pixels) become PNG, in sRGB. SVG and PDF images become an
// SVG picture with a PNG for viewers without SVG, as sharp as the
// largest place the deck shows the image needs. Each image is prepared
// once per deck.

///|
/// An image's bytes, as a picture embeds them.
#derive(Eq)
priv enum MediaPlan {
  /// PNG, JPEG or GIF, and the EXIF orientation (2 to 8) that the picture
  /// applies to its pixels, if any.
  Raster(Bytes, turn~ : UInt32?)
  /// An SVG image and the PNG that viewers without SVG show.
  Vector(svg~ : Bytes, fallback~ : Bytes)
}

///|
/// The deck's images, each prepared once.
priv struct Media {
  prepared : Map[@library.Image, MediaPlan?]
  /// The longer side of each image where the deck shows it largest, in
  /// points of the slide (`shown_sizes`).
  shown : Map[@library.Image, Double]
}

///|
fn Media::new(shown : Map[@library.Image, Double]) -> Media {
  { prepared: Map([]), shown, }
}

///|
/// The bytes of an image; `None`, with a warning, when it cannot be
/// prepared.
fn Media::of(
  self : Media,
  image : @library.Image,
  span : @syntax.Span,
  warnings : Warnings,
) -> MediaPlan? {
  match self.prepared.get(image) {
    Some(media) => media
    None => {
      let media = prepare(image, self.shown.get(image), span, warnings)
      self.prepared[image] = media
      media
    }
  }
}

///|
fn prepare(
  image : @library.Image,
  shown : Double?,
  span : @syntax.Span,
  warnings : Warnings,
) -> MediaPlan? {
  match image.kind() {
    Raster(raster) => {
      let pixelated = image.scaling() is Custom(Pixelated)
      let turn = match raster.exif_rotation() {
        Some(1) | None => None
        turn => turn
      }
      // Pixels as Typst shows them, which Typst turned by their
      // orientation.
      let decoded = () => {
        Some(Raster(png_of(raster, pixelated, span, warnings), turn=None))
      }
      match raster.format() {
        // PowerPoint smooths pictures when it scales them, so pixel art is
        // enlarged first (`png_of`).
        _ if pixelated => decoded()
        Exchange(Png | Gif) if turn is None =>
          Some(Raster(raster.data(), turn=None))
        // A JPEG's orientation is its picture's rotation (`image.mbt`):
        // its pixels stay as they are, under a tag that says so.
        Exchange(Jpg) =>
          match turn {
            None => Some(Raster(raster.data(), turn=None))
            Some(turn) =>
              match exif_orientation(raster.data()) {
                Some({ value, .. } as tag) if value == turn =>
                  Some(Raster(tag.upright(raster.data()), turn=Some(turn)))
                // The orientation is not where we look for it.
                _ => decoded()
              }
          }
        _ => decoded()
      }
    }
    // As usvg writes it: gradients, styles and references resolved and
    // text in outlines of the fonts Typst chose, so that every viewer
    // draws it the same.
    Svg(svg) =>
      vector(
        image,
        @utf8.encode(
          svg
          .tree()
          .to_string({
            ..@usvg.WriteOptions::default(),
            indent: None,
            attributes_indent: None,
          }),
        ),
        shown,
        span,
        warnings,
      )
    Pdf(_) => {
      let web = @svg.WebImage::new(image)
      vector(image, web.data, shown, span, warnings)
    }
  }
}

///|
/// An SVG image with a PNG for viewers that do not read SVG.
fn vector(
  image : @library.Image,
  svg : Bytes,
  shown : Double?,
  span : @syntax.Span,
  warnings : Warnings,
) -> MediaPlan? {
  match fallback_png(image, shown) {
    Some(fallback) => Some(Vector(svg~, fallback~))
    None => {
      warnings.once(
        span,
        "failed to render an image for viewers without SVG",
        hint="the image is left out",
      )
      None
    }
  }
}

///|
/// The most pixels on the longer side of the PNG that stands in for an
/// SVG image: sharp on a projector, small in the file.
let fallback_pixels : Double = 2048.0

///|
/// The pixels per inch of the slide that the PNG gets where the image is
/// shown: a 4K screen shows a 13.33 in wide slide at 288 ppi, and this
/// leaves room to zoom.
let fallback_ppi : Double = 384.0

///|
/// The pixels on the longer side of the PNG for an image whose longer side
/// is `shown` points on the slide where it is largest: `fallback_pixels`
/// when that is unknown.
fn fallback_side(shown : Double?) -> Double {
  match shown {
    Some(shown) if shown > 0.0 =>
      @cmp.minimum(
        fallback_pixels,
        @cmp.maximum(1.0, shown / 72.0 * fallback_ppi),
      )
    _ => fallback_pixels
  }
}

///|
/// The image rendered with `fallback_side(shown)` pixels on its longer
/// side.
fn fallback_png(image : @library.Image, shown : Double?) -> Bytes? {
  let (w, h) = (image.width(), image.height())
  guard w > 0.0 && h > 0.0 else { return None }
  let ppi = fallback_side(shown) / @cmp.maximum(w, h) * 72.0
  let size = @library.Axes::new(@library.Abs::pt(w), @library.Abs::pt(h))
  let frame = @library.Frame::hard(size)
  frame.push(
    @library.Point::zero(),
    Image(image, size, @syntax.Span::detached()),
  )
  let page : @layout.Page = {
    frame,
    bleed: @library.Sides::splat(@library.Abs::zero()),
    fill: Custom(None),
    numbering: None,
    supplement: @library.Content::empty(),
    number: 1,
  }
  let pixmap = @render.render(page, { render_bleed: false, format: { ppi, }, }) catch {
    _ => return None
  }
  Some(pixmap.encode_png())
}

///|
/// A raster image as PNG, in sRGB: the pixels as Typst decoded them (with
/// the image's orientation applied), converted from the image's colour
/// profile. Pixelated images are enlarged with whole pixels, so that
/// PowerPoint's smoothing does not blur them.
fn png_of(
  raster : @library.RasterImage,
  pixelated : Bool,
  span : @syntax.Span,
  warnings : Warnings,
) -> Bytes {
  let image = raster.dynamic()
  let mut width = image.width
  let mut height = image.height
  let mut color = image.color
  let mut buf = image.buf
  // PNG keeps 8 bits a channel here, which the colour conversion takes.
  if color is (L16 | La16 | Rgb16 | Rgba16) {
    buf = @codecs.to_rgba8(width, height, color, buf)
    color = Rgba8
  }
  if raster.icc() is Some(icc) {
    match to_srgb(icc, color, buf) {
      Some(converted) => buf = converted
      None =>
        warnings.once(
          span,
          "the image's colour profile cannot be read",
          hint="its colours are taken to be sRGB",
        )
    }
  }
  if pixelated {
    let factor = pixel_factor(width, height)
    if factor > 1U {
      buf = @codecs.resize_exact(
        width,
        height,
        color,
        buf,
        width * factor,
        height * factor,
        Nearest,
      )
      width = width * factor
      height = height * factor
    }
  }
  let png : @codecs.PngColorType = match color {
    L8 => Grayscale
    La8 => GrayscaleAlpha
    Rgb8 => Rgb
    _ => Rgba
  }
  @codecs.encode_png(
    buf[:],
    width.reinterpret_as_int(),
    height.reinterpret_as_int(),
    png,
  )
}

///|
/// How many times to enlarge a pixelated image: until its longer side has
/// 512 pixels, at most 16 times.
fn pixel_factor(width : UInt32, height : UInt32) -> UInt32 {
  let longest = @cmp.maximum(width, height)
  guard longest > 0U else { return 1U }
  @cmp.maximum(1U, @cmp.minimum(16U, (512U + longest - 1U) / longest))
}

///|
/// Pixels in a colour profile, converted to sRGB; `None` when the profile
/// cannot convert them.
fn to_srgb(icc : Bytes, color : @codecs.ColorType, buf : Bytes) -> Bytes? {
  let layout : @moxcms.Layout = match color {
    L8 => Gray
    La8 => GrayAlpha
    Rgb8 => Rgb
    Rgba8 => Rgba
    _ => return None
  }
  let source = @moxcms.ColorProfile::new_from_slice(icc[:]) catch {
    _ => return None
  }
  // Grey stays grey: the profile's grey, as sRGB's.
  let target = @moxcms.ColorProfile::new_srgb()
  let transform = source.create_transform_8bit(
    layout,
    target,
    layout,
    @moxcms.TransformOptions::default(),
  ) catch {
    _ => return None
  }
  let out = FixedArray::make(buf.length(), b'\x00')
  transform.transform(buf.to_array()[:], out) catch {
    _ => return None
  }
  Some(Bytes::from_array(out))
}

///|
/// A JPEG's EXIF orientation tag: its value and where it is.
priv struct OrientationTag {
  /// From 1 (upright) to 8.
  value : UInt32
  /// The offset of the value in the file.
  at : Int32
  /// Whether the EXIF numbers are big-endian.
  big : Bool
}

///|
/// The JPEG with its orientation set to upright: PowerPoint draws a JPEG's
/// pixels as they are stored, but other viewers turn them, so the picture
/// turns them instead (`image.mbt`).
fn OrientationTag::upright(self : OrientationTag, data : Bytes) -> Bytes {
  let bytes = data.to_fixedarray()
  let (hi, lo) = if self.big { (0, 1) } else { (1, 0) }
  bytes[self.at + hi] = b'\x00'
  bytes[self.at + lo] = b'\x01'
  Bytes::from_array(bytes)
}

///|
/// The orientation tag in the first EXIF segment of a JPEG; `None` when it
/// has none, or the EXIF data is broken. Every read stays in the segment.
fn exif_orientation(data : Bytes) -> OrientationTag? {
  let n = data.length()
  guard n >= 4 && data[0] == b'\xFF' && data[1] == b'\xD8' else { return None }
  let mut i = 2
  while i + 4 <= n {
    guard data[i] == b'\xFF' else { return None }
    let marker = data[i + 1]
    // Fill bytes before a marker.
    if marker == b'\xFF' {
      i += 1
      continue
    }
    // The image data starts: no EXIF before it.
    guard marker != b'\xDA' && marker != b'\xD9' else { return None }
    // Markers without a segment.
    if marker == b'\x01' || (marker >= b'\xD0' && marker <= b'\xD7') {
      i += 2
      continue
    }
    let length = (data[i + 2].to_int() << 8) | data[i + 3].to_int()
    let end = i + 2 + length
    guard length >= 2 && end <= n else { return None }
    let body = i + 4
    if marker == b'\xE1' &&
      end - body >= 6 &&
      data[body:body + 6] == b"Exif\x00\x00"[:] {
      return tiff_orientation(data, body + 6, end)
    }
    i = end
  }
  None
}

///|
/// The orientation tag in the first IFD of the TIFF data in
/// `data[start:end]`.
fn tiff_orientation(
  data : Bytes,
  start : Int32,
  end : Int32,
) -> OrientationTag? {
  guard end - start >= 8 else { return None }
  let big = match (data[start], data[start + 1]) {
    (b'M', b'M') => true
    (b'I', b'I') => false
    _ => return None
  }
  // Offsets are from the TIFF header, and checked against the segment.
  let u16 = (at : Int32) => {
    let (a, b) = (data[start + at].to_int(), data[start + at + 1].to_int())
    if big {
      (a << 8) | b
    } else {
      a | (b << 8)
    }
  }
  let u32 = (at : Int32) => {
    let (a, b) = (u16(at).to_int64(), u16(at + 2).to_int64())
    if big {
      (a << 16) | b
    } else {
      a | (b << 16)
    }
  }
  let size = end - start
  guard u16(2) == 42 else { return None }
  let ifd = u32(4)
  guard ifd >= 8L && ifd + 2L <= size.to_int64() else { return None }
  let ifd = ifd.to_int()
  let count = u16(ifd)
  for k in 0..<count {
    let entry = ifd + 2 + 12 * k
    guard entry + 12 <= size else { return None }
    // A SHORT, as the tag has it.
    if u16(entry) == 0x0112 {
      guard u16(entry + 2) == 3 else { return None }
      let value = u16(entry + 8)
      guard value >= 1 && value <= 8 else { return None }
      return Some({
        value: value.reinterpret_as_uint(),
        at: start + entry + 8,
        big,
      })
    }
  }
  None
}
