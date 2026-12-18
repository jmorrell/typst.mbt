///|
pub fn Collector::begin_page(
  self : Collector,
  width : Double,
  height : Double,
) -> @sourcemap.PageBuilder {
  self.builder.page(width, height)
}

///|
/// Record an object's final bounds in output points.
pub fn Collector::add_box(
  self : Collector,
  page : @sourcemap.PageBuilder,
  span : @syntax.Span,
  bounds : (Double, Double, Double, Double),
) -> Unit {
  guard self.resolve(span) is Some(source) else { return }
  let (left, top, right, bottom) = bounds
  page.add(source, left, top, right - left, bottom - top)
}

///|
/// PDF clips the transformed run itself, before taking its axis-aligned bounds.
pub fn Collector::add_text(
  self : Collector,
  page : @sourcemap.PageBuilder,
  text : @library.TextItem,
  ts : @library.Transform,
  project? : (@library.Rect) -> @library.Rect?,
) -> Unit {
  guard !text.glyphs.is_empty() else { return }
  let metrics = text.font.metrics()
  let ascent = metrics.ascender.at(text.size)
  let descent = metrics.descender.at(text.size)
  let mut cursor = @library.Point::zero()
  let bytes = @utf8.encode(text.text)
  let mut i = 0
  let mut span = text.glyphs[0].span
  let mut next = self.resolve(span)
  while i < text.glyphs.length() {
    let source = next
    let first = i
    let mut min = @library.Point::splat(@library.Abs::inf())
    let mut max = @library.Point::splat(-@library.Abs::inf())
    while i < text.glyphs.length() {
      let glyph = text.glyphs[i]
      if glyph.span != span {
        span = glyph.span
        next = self.resolve(span)
        if next != source {
          break
        }
      }
      // Glyph positions are Y-up; offsets move the glyph but not the pen.
      let advance = @library.Point::new(
        glyph.x_advance.at(text.size),
        -glyph.y_advance.at(text.size),
      )
      if source is Some(_) {
        let start = cursor +
          @library.Point::new(
            glyph.x_offset.at(text.size),
            -glyph.y_offset.at(text.size),
          )
        let end = start + advance
        min = min.min(start).min(end)
        max = max.max(start).max(end)
      }
      cursor = cursor + advance
      i += 1
    }
    if source is Some(source) {
      let rect = @library.Rect::new(
        @library.Point::new(min.x, min.y - ascent),
        @library.Point::new(max.x, max.y - descent),
      )
      let bounds = match project {
        Some(project) => project(rect)
        None => Some(page_bounds(rect, ts))
      }
      if bounds is Some(bounds) {
        let source = self.glyph_source(text.glyphs[first:i], bytes, source)
        let size = bounds.size()
        page.add(
          source,
          bounds.min.x.to_pt(),
          bounds.min.y.to_pt(),
          size.x.to_pt(),
          size.y.to_pt(),
        )
      }
    }
  }
}

///|
fn page_bounds(rect : @library.Rect, ts : @library.Transform) -> @library.Rect {
  let a = rect.min.transform_inf(ts)
  let b = rect.max.transform_inf(ts)
  let c = @library.Point::new(rect.min.x, rect.max.y).transform_inf(ts)
  let d = @library.Point::new(rect.max.x, rect.min.y).transform_inf(ts)
  @library.Rect::new(a.min(b).min(c).min(d), a.max(b).max(c).max(d))
}
