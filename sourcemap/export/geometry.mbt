///|
/// Start a page for an exporter that places individual objects, rather than
/// painting a clipped frame intact.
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
/// Append an intact frame, translated by the page's bleed.
pub fn Collector::page(
  self : Collector,
  frame : @library.Frame,
  width : Double,
  height : Double,
  dx~ : Double = 0.0,
  dy~ : Double = 0.0,
) -> Unit {
  let ts = @library.Transform::translate(
    @library.Abs::pt(dx),
    @library.Abs::pt(dy),
  )
  self.collect_frame(self.begin_page(width, height), frame, ts, None)
}

///|
fn Collector::collect_frame(
  self : Collector,
  page : @sourcemap.PageBuilder,
  frame : @library.Frame,
  parent : @library.Transform,
  clip : @library.Rect?,
) -> Unit {
  for entry in frame.items() {
    let (pos, item) = entry
    let ts = parent.pre_concat(@library.Transform::translate(pos.x, pos.y))
    match item {
      Group(group) => {
        let ts = ts.pre_concat(group.transform)
        let clip = match group.clip {
          None => clip
          Some(path) => {
            guard curve_bounds(path) is Some(rect) else { continue }
            guard page_bounds(rect, ts, clip) is Some(bounds) else { continue }
            Some(bounds)
          }
        }
        self.collect_frame(page, group.frame, ts, clip)
      }
      Text(text) => self.add_text(page, text, ts, clip?)
      Image(_, size, span) => {
        guard self.resolve(span) is Some(source) else { continue }
        let rect = @library.Rect::from_pos_size(@library.Point::zero(), size)
        add_region(page, source, rect, ts, clip)
      }
      Shape(shape, span) => {
        guard shape.fill is Some(_) || shape.stroke is Some(_) else { continue }
        guard self.resolve(span) is Some(source) else { continue }
        guard shape_bounds(shape) is Some(rect) else { continue }
        add_region(page, source, rect, ts, clip)
      }
      Link(_, _) | Tag(_) | Mark(_) => ()
    }
  }
}

///|
pub fn Collector::add_text(
  self : Collector,
  page : @sourcemap.PageBuilder,
  text : @library.TextItem,
  ts : @library.Transform,
  clip? : @library.Rect,
) -> Unit {
  guard !text.glyphs.is_empty() else { return }
  let metrics = text.font.metrics()
  let ascent = metrics.ascender.at(text.size)
  let descent = metrics.descender.at(text.size)
  let mut cursor = @library.Point::zero()
  let mut i = 0
  let mut span = text.glyphs[0].span
  let mut next = self.resolve(span)
  while i < text.glyphs.length() {
    let source = next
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
      add_region(page, source, rect, ts, clip)
    }
  }
}

///|
fn add_region(
  page : @sourcemap.PageBuilder,
  source : Int32,
  rect : @library.Rect,
  ts : @library.Transform,
  clip : @library.Rect?,
) -> Unit {
  guard page_bounds(rect, ts, clip) is Some(bounds) else { return }
  let size = bounds.size()
  page.add(
    source,
    bounds.min.x.to_pt(),
    bounds.min.y.to_pt(),
    size.x.to_pt(),
    size.y.to_pt(),
  )
}

///|
fn page_bounds(
  rect : @library.Rect,
  ts : @library.Transform,
  clip : @library.Rect?,
) -> @library.Rect? {
  let a = rect.min.transform_inf(ts)
  let b = rect.max.transform_inf(ts)
  let c = @library.Point::new(rect.min.x, rect.max.y).transform_inf(ts)
  let d = @library.Point::new(rect.max.x, rect.min.y).transform_inf(ts)
  let mut min = a.min(b).min(c).min(d)
  let mut max = a.max(b).max(c).max(d)
  if clip is Some(clip) {
    min = min.max(clip.min)
    max = max.min(clip.max)
  }
  guard min.x < max.x && min.y < max.y else { return None }
  Some(@library.Rect::new(min, max))
}

///|
fn shape_bounds(shape : @library.Shape) -> @library.Rect? {
  let zero = @library.Point::zero()
  let rect = match shape.geometry {
    Line(end) => @library.Rect::new(zero.min(end), zero.max(end))
    Rect(size) => @library.Rect::from_pos_size(zero, size)
    Curve(path) => {
      guard curve_bounds(path) is Some(bounds) else { return None }
      bounds
    }
  }
  guard shape.stroke is Some(stroke) else { return Some(rect) }
  let pad = @library.Point::splat(stroke.thickness.times(0.5))
  Some(
    @library.Rect::new(
      rect.min.min(rect.max) - pad,
      rect.max.max(rect.min) + pad,
    ),
  )
}

///|
/// The control hull encloses every cubic without flattening or stroking it.
fn curve_bounds(path : @library.Curve) -> @library.Rect? {
  let mut min = @library.Point::splat(@library.Abs::inf())
  let mut max = @library.Point::splat(-@library.Abs::inf())
  for item in path.items() {
    match item {
      Move(p) | Line(p) => {
        min = min.min(p)
        max = max.max(p)
      }
      Cubic(a, b, c) => {
        min = min.min(a).min(b).min(c)
        max = max.max(a).max(b).max(c)
      }
      Close => ()
    }
  }
  guard min.x <= max.x else { return None }
  Some(@library.Rect::new(min, max))
}
