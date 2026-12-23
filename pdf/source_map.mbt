///|
/// Collect at the same point that the PDF surface receives the final path,
/// paint and clip. Pattern cells have no page of their own.
priv struct PageMap {
  page : @mapping.Canvas
  clips : @mapping.Clips
}

///|
/// Only reject an entirely transparent raster. Partial alpha does not
/// turn image placement into a pixel mask. Match convert_samples' 16→8 rounding.
fn visible_image(image : @library.Image) -> Bool {
  guard image.kind() is Raster(raster) else { return true }
  let { color, buf, .. } = raster.dynamic()
  let bytes = match color {
    La8 | Rgba8 => 1
    La16 | Rgba16 => 2
    _ => return true
  }
  let stride = color.channel_count() * bytes
  for pixel in 0..<(buf.length() / stride) {
    let i = (pixel + 1) * stride - bytes
    let alpha = if bytes == 1 {
      buf[i]
    } else {
      u16_to_u8(buf[i].to_int() | (buf[i + 1].to_int() << 8))
    }
    if alpha != b'\x00' {
      return true
    }
  }
  false
}

///|
async fn PageMap::draw(
  self : PageMap,
  span : @syntax.Span,
  ts : @library.Transform,
  path : @export.Path,
  rule : @library.FillRule?,
  stroke : @export.Stroke?,
) -> Unit noraise {
  guard (rule is Some(_) || stroke is Some(_)) && map_path(path) is Some(path) else {
    return
  }
  let transform = @mapping.path_transform(ts)
  if rule is Some(rule) {
    self.page.add_path(span, path, rule~, transform~, clips=self.clips)
  }
  guard stroke is Some(s) else { return }
  let f = Float::from_double
  let stroke : @tiny_skia_path.Stroke = {
    width: f(s.width),
    miter_limit: f(s.miter_limit),
    line_cap: match s.line_cap {
      Butt => Butt
      Round => Round
      Square => Square
    },
    line_join: match s.line_join {
      Miter => Miter
      Round => Round
      Bevel => Bevel
    },
    dash: s.dash.bind(dash => {
      let lengths = dash.array.map(f)
      if lengths.length() % 2 == 1 {
        lengths.append(lengths.copy())
      }
      @tiny_skia_path.StrokeDash::new(lengths, f(dash.offset))
    }),
  }
  self.page.add_path(span, path, transform~, stroke~, clips=self.clips)
}

///|
fn map_path(path : @export.Path) -> @tiny_skia_path.Path? {
  let builder = @tiny_skia_path.PathBuilder::new()
  let f = Float::from_double
  for segment in path.segments {
    match segment {
      MoveTo(p) => builder.move_to(f(p.x), f(p.y))
      LineTo(p) => builder.line_to(f(p.x), f(p.y))
      QuadTo(a, b) => builder.quad_to(f(a.x), f(a.y), f(b.x), f(b.y))
      CubicTo(a, b, c) =>
        builder.cubic_to(f(a.x), f(a.y), f(b.x), f(b.y), f(c.x), f(c.y))
      Close => builder.close()
    }
  }
  builder.finish()
}
