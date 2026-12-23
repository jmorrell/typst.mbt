///|
/// DrawingML flips the local axes before rotating about the placement centre.
fn Placement::to_slide(self : Placement) -> @tiny_skia_path.Transform {
  let angle = self.rotation * @math.PI / 180.0
  let (cos, sin) = (@math.cos(angle), @math.sin(angle))
  let (x, y) = (pt_of(self.w) / 2.0, pt_of(self.h) / 2.0)
  let (a, b) = if self.flip_h { (-cos, -sin) } else { (cos, sin) }
  let (c, d) = if self.flip_v { (sin, -cos) } else { (-sin, cos) }
  let f = Float::from_double
  @tiny_skia_path.Transform::from_row(
    f(a),
    f(b),
    f(c),
    f(d),
    f(pt_of(self.x) + x - a * x - c * y),
    f(pt_of(self.y) + y - b * x - d * y),
  )
}

///|
fn FillPlan::visible(self : FillPlan) -> Bool {
  match self {
    SolidPlan(color) => color.a > 0
    LinearPlan(_, stops) | RadialPlan(_, _, stops) =>
      stops.iter().any(stop => stop.color.a > 0)
  }
}

///|
async fn GeomPlan::map_regions(
  self : GeomPlan,
  page : @mapping.Canvas,
) -> Unit noraise {
  guard self.local_path() is Some(path) else { return }
  let span = self.origin.0
  let transform = self.at.to_slide()
  if self.fill is Some(fill) && fill.visible() {
    page.add_path(span, path, transform~)
  }
  if self.stroke is Some(stroke) && stroke.width > 0L && stroke.paint.visible() {
    let outline = self.outline.0.unwrap_or(span).or(span)
    page.add_path(outline, path, transform~, stroke=stroke.style())
  }
}

///|
fn GeomPlan::local_path(self : GeomPlan) -> @tiny_skia_path.Path? {
  let path = @tiny_skia_path.PathBuilder::new()
  let f = (value : Int64) => Float::from_double(pt_of(value))
  let (w, h) = (f(self.at.w), f(self.at.h))
  match self.kind {
    RectGeom => {
      guard @tiny_skia_path.Rect::from_xywh(0.0, 0.0, w, h) is Some(rect) else {
        return None
      }
      path.push_rect(rect)
    }
    RoundRectGeom(_) | EllipseGeom => {
      // Both presets start on the left and turn clockwise. The starting
      // point matters for dashes, even on a closed path.
      let (x, y) = if self.kind is RoundRectGeom(adj) {
        let r = Float::from_double(
          pt_of(@cmp.minimum(self.at.w, self.at.h)) * adj.to_double() / 100000.0,
        )
        (r, r)
      } else {
        (w / 2.0, h / 2.0)
      }
      // Quarter-ellipse cubic with its midpoint on the ellipse.
      let (a, b) = (x * 0.55228475, y * 0.55228475)
      path.move_to(0.0, y)
      path.cubic_to(0.0, y - b, x - a, 0.0, x, 0.0)
      if w - x > x {
        path.line_to(w - x, 0.0)
      }
      path.cubic_to(w - x + a, 0.0, w, y - b, w, y)
      if h - y > y {
        path.line_to(w, h - y)
      }
      path.cubic_to(w, h - y + b, w - x + a, h, w - x, h)
      if w - x > x {
        path.line_to(x, h)
      }
      path.cubic_to(x - a, h, 0.0, h - y + b, 0.0, h - y)
      path.close()
    }
    LineGeom => {
      path.move_to(0.0, 0.0)
      path.line_to(w, h)
    }
    CustomGeom(ops) =>
      for op in ops {
        match op {
          MoveOp(x, y) => path.move_to(f(x), f(y))
          LineOp(x, y) => path.line_to(f(x), f(y))
          CubicOp(a, b, c, d, x, y) =>
            path.cubic_to(f(a), f(b), f(c), f(d), f(x), f(y))
          CloseOp => path.close()
        }
      }
  }
  path.finish()
}

///|
fn StrokePlan::style(self : StrokePlan) -> @tiny_skia_path.Stroke {
  let width = Float::from_double(pt_of(self.width))
  let dash = self.dash.bind(lengths => {
    // PowerPoint counts both caps inside each dash. Inset the centreline
    // by half a width at each end, including the start of the pattern.
    let caps = if self.cap is Butt { 0.0 } else { 1.0 }
    let intervals = lengths.mapi((i, length) => {
      let n = if i % 2 == 0 { length - caps } else { length + caps }
      Float::from_double(n) * width
    })
    @tiny_skia_path.StrokeDash::new(
      intervals,
      -Float::from_double(caps) * width / 2.0,
    )
  })
  {
    width,
    miter_limit: Float::from_double(self.miter_limit),
    line_cap: match self.cap {
      Butt => Butt
      Round => Round
      Square => Square
    },
    line_join: match self.join {
      Miter => Miter
      Round => Round
      Bevel => Bevel
    },
    dash,
  }
}
