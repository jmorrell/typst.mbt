// Port of `krilla-svg/src/image.rs`.

///|
/// Render an image into a surface.
///
/// Returns `None` if the image could not be rendered.
fn svg_image_render(
  image : @usvg.Image,
  surface : @export.Surface,
  process_context : SvgProcessContext,
) -> Unit? {
  if !image.is_visible() {
    return Some(())
  }
  let size = @export.Size::from_wh(
    image.size().width().to_double(),
    image.size().height().to_double(),
  ).unwrap()
  match image.kind() {
    JPEG(d) => {
      guard svg_jpeg_image(d) is Some(image) else { return None }
      surface.draw_image(image, size)
    }
    PNG(d) => {
      guard svg_png_image(d, process_context.fonts.cache) is Some(image) else {
        return None
      }
      surface.draw_image(image, size)
    }
    GIF(d) => {
      guard svg_gif_image(d, process_context.fonts.cache) is Some(image) else {
        return None
      }
      surface.draw_image(image, size)
    }
    WEBP(d) => {
      guard svg_webp_image(d, process_context.fonts.cache) is Some(image) else {
        return None
      }
      surface.draw_image(image, size)
    }
    SVG(t) => {
      guard @export.Rect::from_xywh(
          0.0,
          0.0,
          t.size().width().to_double(),
          t.size().height().to_double(),
        )
        is Some(rect) else {
        return None
      }
      let clip_path = svg_rect_to_clip_path(rect)
      surface.push_clip_path(clip_path, NonZero)
      svg_group_render(t.root(), surface, process_context)
      surface.pop()
    }
  }
  Some(())
}

///|
/// krilla `Image::from_jpeg(data, false)`.
fn svg_jpeg_image(data : Bytes) -> @export.Image? {
  let info = @codecs.jpeg_image_info(data[:]) catch { _ => return None }
  Some(
    convert_jpeg(
      bytes_key(data),
      data,
      info.width.reinterpret_as_int(),
      info.height.reinterpret_as_int(),
      info.icc,
      false,
    ),
  )
}

///|
/// krilla `Image::from_png(data, false)`: PNGs that allow it are embedded as
/// is (`PngData`), others are decoded with the `EXPAND` transformation.
///
/// A PNG whose metadata cannot be read (`png_metadata`: `read_info` fails)
/// is not an image, and krilla-svg skips it. krilla decodes the others when
/// the document is written, and an error then (after valid metadata) fails
/// the export (`KrillaError::Image`, "failed to process image"): it is
/// noted in `cache` for the caller that draws the SVG.
///
/// Deviation: 16-bit images are reduced to 8 bits (krilla keeps 16 bits per
/// component).
fn svg_png_image(data : Bytes, cache : SvgFontCache) -> @export.Image? {
  // `png_metadata`.
  let info = @codecs.read_png_info(data[:], limits=Default) catch {
    _ => return None
  }
  let width = info.width.reinterpret_as_int()
  let height = info.height.reinterpret_as_int()
  let key = bytes_key(data)
  if PngData::new(data[:]) is Some(png) {
    // krilla writes an image without data for chunks of image data that
    // are all empty, and a negative dimension for one of 2^31 pixels and
    // more (`as i32`); the exporter rejects both ("the PNG image data is
    // empty", "the PNG image is empty"), so such an image is left out.
    if png.idat.length() == 0 || width < 0 || height < 0 {
      return None
    }
    let colorspace : @export.ImageColorspace = match png.color_type {
      Grayscale => Luma
      _ => Rgb
    }
    return Some({
      key,
      width,
      height,
      colorspace,
      data: Png(png.idat, png.color_type.samples(), png.bit_depth, png.palette),
      icc: info.icc_profile,
      interpolate: false,
      inverted_cmyk: false,
    })
  }
  // `decode_png`
  let (info, pixels) = @codecs.decode_png_frame(data[:]) catch {
    err => {
      cache.note_image_error(
        match err {
          // `reader.next_frame(..).map_err(|e| e.to_string())`
          Decoding(msg) => msg
          // `reader.output_buffer_size().ok_or("image is too large")`
          OutputBufferSize => "image is too large"
        },
      )
      return None
    }
  }
  Some(krilla_sampled(key, width, height, info.color, pixels, info.icc))
}

///|
/// Notes the error of an image that krilla fails to decode when the document
/// is written (`KrillaError::Image`): the first one fails the export.
fn SvgFontCache::note_image_error(self : SvgFontCache, err : String) -> Unit {
  if self.image_error is None {
    self.image_error = Some(err)
  }
}

///|
/// krilla `Image::from_gif(data, false)`: the first frame, decoded to RGBA
/// with the `gif` crate. The size comes from the logical screen
/// (`imagesize`), like in krilla.
///
/// `gif_metadata` (`imagesize::blob_size`) cannot fail here: usvg keeps
/// only images whose size `imagesize` reads (`ImageKind::actual_size`). So
/// data of another format (a PNG in a `data:image/gif` URL) is decoded as a
/// GIF too, and like every error of `decode_gif`, that error is noted in
/// `cache` (see `svg_png_image`).
fn svg_gif_image(data : Bytes, cache : SvgFontCache) -> @export.Image? {
  // `decode_gif`.
  let first_frame = @codecs.decode_gif_first_frame(data[:]) catch {
    // `read_info(..).map_err(|e| e.to_string().to_ascii_lowercase())`
    ReadInfo(msg) => {
      cache.note_image_error(msg.to_lower())
      return None
    }
    // `read_next_frame().map_err(|e| e.to_string())`
    ReadNextFrame(msg) => {
      cache.note_image_error(msg)
      return None
    }
  }
  guard first_frame is Some(frame) else {
    cache.note_image_error("GIF image seems to be empty")
    return None
  }
  // The size of `gif_metadata`, the logical screen.
  Some(
    krilla_sampled(
      bytes_key(data),
      frame.screen_width,
      frame.screen_height,
      Rgba8,
      frame.rgba,
      None,
    ),
  )
}

///|
/// krilla `Image::from_webp(data, false)`: decoded with `image-webp`.
///
/// Like for `svg_png_image`, a WebP whose metadata cannot be read
/// (`webp_metadata`: `WebPDecoder::new` or `icc_profile` fails) is skipped,
/// and an error of `decode_webp` is noted in `cache`.
fn svg_webp_image(data : Bytes, cache : SvgFontCache) -> @export.Image? {
  // `webp_metadata`.
  let decoder = @codecs.WebPDecoder::new(data[:]) catch { _ => return None }
  let icc = decoder.icc_profile() catch { _ => return None }
  let (width, height) = decoder.dimensions()
  // `decode_webp`: `read_image(..).map_err(|e| e.to_string().to_ascii_lowercase())`.
  let pixels = decoder.read_image() catch {
    ImageError(msg) => {
      cache.note_image_error(msg.to_lower())
      return None
    }
  }
  Some(
    krilla_sampled(
      bytes_key(data),
      width.reinterpret_as_int(),
      height.reinterpret_as_int(),
      if decoder.has_alpha() {
        Rgba8
      } else {
        Rgb8
      },
      pixels,
      icc,
    ),
  )
}

///|
/// Decoded pixels as krilla embeds them (`handle_u8_image`/
/// `handle_u16_image`): the color channels and, for 8-bit images, an alpha
/// channel only if some pixel is not fully opaque.
///
/// Deviation: 16-bit samples are reduced to 8 bits.
fn krilla_sampled(
  key : String,
  width : Int32,
  height : Int32,
  color : @codecs.ColorType,
  buf : Bytes,
  icc : Bytes?,
) -> @export.Image {
  let channels = color.channel_count()
  let sixteen = color is (L16 | La16 | Rgb16 | Rgba16)
  let has_alpha = color is (La8 | Rgba8 | La16 | Rgba16)
  let color_channels = if channels >= 3 { 3 } else { 1 }
  let bpc = if sixteen { 2 } else { 1 }
  let sample = (i : Int32) => {
    if sixteen {
      u16_to_u8(buf[i].to_int() | (buf[i + 1].to_int() << 8))
    } else {
      buf[i]
    }
  }
  // All pixels of the buffer (for GIFs, those of the first frame, whose size
  // may differ from the logical screen's).
  let n = buf.length() / (channels * bpc)
  let color_buf = FixedArray::make(n * color_channels, b'\x00')
  let alpha_buf = FixedArray::make(if has_alpha { n } else { 0 }, b'\x00')
  let mut all_opaque = true
  for p in 0..<n {
    let base = p * channels * bpc
    for c in 0..<color_channels {
      color_buf[p * color_channels + c] = sample(base + c * bpc)
    }
    if has_alpha {
      let a = sample(base + (channels - 1) * bpc)
      alpha_buf[p] = a
      all_opaque = all_opaque && a == b'\xFF'
    }
  }
  let alpha = if has_alpha && (sixteen || !all_opaque) {
    Some(Bytes::from_array(alpha_buf))
  } else {
    None
  }
  {
    key,
    width,
    height,
    colorspace: if channels >= 3 {
      Rgb
    } else {
      Luma
    },
    data: Samples(Bytes::from_array(color_buf), alpha),
    icc: if sixteen {
      None
    } else {
      icc
    },
    interpolate: false,
    inverted_cmyk: false,
  }
}
