///|
/// Pattern cells use the same geometry but stop at the first visible slice.
/// Only output pages resolve origins or append regions to the map.
pub struct Canvas {
  priv width : Double
  priv height : Double
  priv output : (Collector, @sourcemap.PageBuilder)?
  priv mut visible : Bool
}

///|
priv enum Sink {
  Cell
  Region(@sourcemap.PageBuilder, Int32)
}

///|
pub fn Canvas::cell(width : Double, height : Double) -> Canvas {
  { width, height, output: None, visible: false, }
}

///|
pub fn Canvas::cell_painted(self : Canvas) -> Bool {
  self.visible
}

///|
async fn Canvas::sink(self : Canvas, span : @syntax.Span) -> Sink? noraise {
  match self.output {
    Some((map, page)) => map.resolve(span).map(source => Region(page, source))
    None => if self.visible { None } else { Some(Cell) }
  }
}

///|
pub fn Collector::begin_page(
  self : Collector,
  width : Double,
  height : Double,
) -> Canvas {
  {
    width,
    height,
    output: Some((self, self.builder.page(width, height))),
    visible: false,
  }
}

///|
/// Record an object's final bounds in output points.
pub async fn Canvas::add_box(
  self : Canvas,
  span : @syntax.Span,
  bounds : (Double, Double, Double, Double),
) -> Unit noraise {
  guard self.sink(span) is Some(sink) else { return }
  let (left, top, right, bottom) = bounds
  self.box(sink, left, top, right - left, bottom - top)
}

///|
fn Canvas::box(
  self : Canvas,
  sink : Sink,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Unit {
  match sink {
    Region(page, source) => page.add(source, x, y, width, height)
    Cell =>
      if Double::min(x + width, self.width) > Double::max(x, 0.0) &&
        Double::min(y + height, self.height) > Double::max(y, 0.0) {
        self.visible = true
      }
  }
}

///|
/// Stroke before transforming: non-uniform scaling also acts on caps and joins.
pub async fn Canvas::add_path(
  self : Canvas,
  span : @syntax.Span,
  path : @tiny_skia_path.Path,
  rule~ : @library.FillRule = NonZero,
  transform~ : @tiny_skia_path.Transform = @tiny_skia_path.Transform::identity(),
  stroke? : @tiny_skia_path.Stroke,
  clips~ : Clips = Clips::new(),
) -> Unit noraise {
  guard self.sink(span) is Some(sink) else { return }
  let path = match stroke {
    None => path
    Some(style) => {
      guard style.width > 0.0 else { return }
      let scale = @tiny_skia_path.PathStroker::compute_resolution_scale(
        transform,
      )
      let path = match style.dash {
        None => path
        Some(pattern) => {
          guard path.dash(pattern, scale) is Some(dashed) else { return }
          dashed
        }
      }
      guard path.stroke(style, scale) is Some(outline) else { return }
      outline
    }
  }
  if path.transform(transform) is Some(path) {
    clips.paint(self, sink, path, rule)
  }
}

///|
pub fn path_transform(ts : @library.Transform) -> @tiny_skia_path.Transform {
  let f = Float::from_double
  @tiny_skia_path.Transform::from_row(
    f(ts.sx.get()),
    f(ts.ky.get()),
    f(ts.kx.get()),
    f(ts.sy.get()),
    f(ts.tx.to_pt()),
    f(ts.ty.to_pt()),
  )
}

///|
pub async fn Canvas::add_rect(
  self : Canvas,
  span : @syntax.Span,
  rect : @library.Rect,
  ts : @library.Transform,
  clips : Clips,
) -> Unit noraise {
  if self.sink(span) is Some(sink) {
    clips.rect(self, sink, rect, ts)
  }
}

///|
fn Clips::rect(
  self : Clips,
  page : Canvas,
  sink : Sink,
  rect : @library.Rect,
  ts : @library.Transform,
) -> Unit {
  if self.layers.is_empty() && ts.kx.get() == 0.0 && ts.ky.get() == 0.0 {
    let a = rect.min.transform_inf(ts)
    let b = rect.max.transform_inf(ts)
    let min = a.min(b)
    let size = a.max(b) - min
    page.box(sink, min.x.to_pt(), min.y.to_pt(), size.x.to_pt(), size.y.to_pt())
    return
  }
  let f = Float::from_double
  guard @tiny_skia_path.Rect::from_ltrb(
      f(rect.min.x.to_pt()),
      f(rect.min.y.to_pt()),
      f(rect.max.x.to_pt()),
      f(rect.max.y.to_pt()),
    )
    is Some(r) else {
    return
  }
  if @tiny_skia_path.PathBuilder::from_rect(r).transform(path_transform(ts))
    is Some(path) {
    self.paint(page, sink, path, NonZero)
  }
}

///|
pub async fn Canvas::add_text(
  self : Canvas,
  text : @library.TextItem,
  ts : @library.Transform,
  clips~ : Clips = Clips::new(),
) -> Unit noraise {
  guard !text.glyphs.is_empty() && !self.visible else { return }
  guard self.output is Some((collector, page)) else {
    let ink = text.bbox()
    if ink.min.x < ink.max.x {
      clips.rect(
        self,
        Cell,
        @library.Rect::new(ink.min.min(ink.max), ink.min.max(ink.max)),
        ts,
      )
    }
    return
  }
  let metrics = text.font.metrics()
  let ascent = metrics.ascender.at(text.size)
  let descent = metrics.descender.at(text.size)
  let mut cursor = @library.Point::zero()
  let bytes = @utf8.encode(text.text)
  let mut i = 0
  let mut span = text.glyphs[0].span
  let mut next = collector.resolve(span)
  while i < text.glyphs.length() {
    let source = next
    let first = i
    let mut min = @library.Point::splat(@library.Abs::inf())
    let mut max = @library.Point::splat(-@library.Abs::inf())
    while i < text.glyphs.length() {
      let glyph = text.glyphs[i]
      if glyph.span != span {
        span = glyph.span
        next = collector.resolve(span)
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
      let source = collector.glyph_source(text.glyphs[first:i], bytes, source)
      clips.rect(self, Region(page, source), rect, ts)
    }
  }
}
