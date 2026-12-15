// Geometry: Typst's shapes as PowerPoint's (plan §3.1).
//
// Layout draws rounded rectangles, ellipses and polygons as curves, so a
// shape's kind comes from its outline: a rectangle, a rounded rectangle,
// an ellipse or a line becomes PowerPoint's preset shape, which keeps its
// handles when edited, and anything else a freeform.

///|
/// An affine map from a shape's frame to the slide, in points:
/// `x' = a x + c y + e`, `y' = b x + d y + f`.
priv struct Affine {
  a : Double
  b : Double
  c : Double
  d : Double
  e : Double
  f : Double
}

///|
/// The map from the frame of an item at `pos` in `region` to the slide.
fn Affine::of_item(
  region : Region,
  pos : @library.Point,
  fit : PageFit,
) -> Affine {
  let ts = region.ts.pre_concat(@library.Transform::translate(pos.x, pos.y))
  let s = fit.scale
  {
    a: s * ts.sx.get(),
    b: s * ts.ky.get(),
    c: s * ts.kx.get(),
    d: s * ts.sy.get(),
    e: s * ts.tx.to_pt() + fit.dx,
    f: s * ts.ty.to_pt() + fit.dy,
  }
}

///|
fn Affine::apply(self : Affine, x : Double, y : Double) -> (Double, Double) {
  (self.a * x + self.c * y + self.e, self.b * x + self.d * y + self.f)
}

///|
/// The map that applies `inner` first, then this one.
fn Affine::after(self : Affine, inner : Affine) -> Affine {
  {
    a: self.a * inner.a + self.c * inner.b,
    b: self.b * inner.a + self.d * inner.b,
    c: self.a * inner.c + self.c * inner.d,
    d: self.b * inner.c + self.d * inner.d,
    e: self.a * inner.e + self.c * inner.f + self.e,
    f: self.b * inner.e + self.d * inner.f + self.f,
  }
}

///|
/// The map back; `None` when the map flattens the plane.
fn Affine::invert(self : Affine) -> Affine? {
  let det = self.a * self.d - self.b * self.c
  guard det.abs() > 1.0e-12 else { return None }
  let a = self.d / det
  let b = -self.b / det
  let c = -self.c / det
  let d = self.a / det
  Some({
    a,
    b,
    c,
    d,
    e: -(a * self.e + c * self.f),
    f: -(b * self.e + d * self.f),
  })
}

///|
/// Whether the map keeps a box's sides along the axes: it scales, mirrors
/// and moves, or turns by a multiple of a quarter turn.
fn Affine::axis_aligned(self : Affine) -> Bool {
  let tiny = 1.0e-9 *
    (self.a.abs() + self.b.abs() + self.c.abs() + self.d.abs())
  (self.b.abs() <= tiny && self.c.abs() <= tiny) ||
  (self.a.abs() <= tiny && self.d.abs() <= tiny)
}

///|
/// The bounds of a mapped rectangle, from its center and half-extents.
fn Affine::map_box(
  self : Affine,
  box : (Double, Double, Double, Double),
) -> (Double, Double, Double, Double) {
  let (l, t, r, b) = box
  let (x, y) = self.apply((l + r) / 2.0, (t + b) / 2.0)
  let (w, h) = ((r - l).abs() / 2.0, (b - t).abs() / 2.0)
  let dx = self.a.abs() * w + self.c.abs() * h
  let dy = self.b.abs() * w + self.d.abs() * h
  (x - dx, y - dy, x + dx, y + dy)
}

///|
priv enum Visibility {
  Hidden
  Visible
  Partial
}

///|
/// Intersect only the surviving bounds, in each clip's own coordinates.
/// Defer measuring ink until there is a clip. Partial includes uncertain
/// intersections, such as a box reaching into a rounded corner.
fn clip_visibility(
  region : Region,
  pos : @library.Point,
  fit : PageFit,
  ink : () -> (Double, Double, Double, Double),
) -> Visibility {
  let mut next = Some(region)
  let mut piece = None
  let mut result : Visibility = Visible
  while next is Some(r) {
    next = r.parent
    guard r.clip is Some(clip) else { continue }
    let (x0, y0, x1, y1) = path_bounds(clip.items())
    if x0 >= x1 || y0 >= y1 {
      return Hidden
    }
    let to_slide = Affine::of_item(r, @library.Point::zero(), fit)
    guard to_slide.invert() is Some(inverse) else {
      result = Partial
      continue
    }
    let (from, bounds) = match piece {
      Some(piece) => piece
      None => (Affine::of_item(region, pos, fit), ink())
    }
    let (left, top, right, bottom) = inverse.after(from).map_box(bounds)
    let x0 = @cmp.maximum(left, x0)
    let y0 = @cmp.maximum(top, y0)
    let x1 = @cmp.minimum(right, x1)
    let y1 = @cmp.minimum(bottom, y1)
    if x0 > x1 || y0 > y1 {
      return Hidden
    }
    let outline = curve_outline(clip.items())
    if !outline.holds(left, top, 0.5) ||
      !outline.holds(left, bottom, 0.5) ||
      !outline.holds(right, top, 0.5) ||
      !outline.holds(right, bottom, 0.5) {
      result = Partial
    }
    piece = Some((to_slide, (x0, y0, x1, y1)))
  }
  result
}

///|
/// A path's items, mapped.
fn Affine::map_items(
  self : Affine,
  items : Array[@library.CurveItem],
) -> Array[@library.CurveItem] {
  let at = (p : @library.Point) => {
    let (x, y) = self.apply(p.x.to_pt(), p.y.to_pt())
    point(x, y)
  }
  items.map(item => {
    match item {
      Move(p) => Move(at(p))
      Line(p) => Line(at(p))
      Cubic(a, b, p) => Cubic(at(a), at(b), at(p))
      Close => Close
    }
  })
}

///|
/// The box around a path, mapped, from (`x0`, `y0`) to (`x1`, `y1`): the
/// box of its curves, not of their control points.
fn Affine::bounds(
  self : Affine,
  items : Array[@library.CurveItem],
) -> (Double, Double, Double, Double) {
  path_bounds(self.map_items(items))
}

///|
/// The box around a path; empty, from infinity to minus infinity, when
/// the path has no points.
fn path_bounds(
  items : Array[@library.CurveItem],
) -> (Double, Double, Double, Double) {
  let mut x0 = @double.infinity
  let mut y0 = @double.infinity
  let mut x1 = -@double.infinity
  let mut y1 = -@double.infinity
  let reach = (p : (Double, Double)) => {
    x0 = @cmp.minimum(x0, p.0)
    y0 = @cmp.minimum(y0, p.1)
    x1 = @cmp.maximum(x1, p.0)
    y1 = @cmp.maximum(y1, p.1)
  }
  let mut current = (0.0, 0.0)
  for item in items {
    match item {
      Move(p) | Line(p) => {
        current = xy(p)
        reach(current)
      }
      Cubic(a, b, p) => {
        let piece : Bezier = {
          p0: current,
          c1: xy(a),
          c2: xy(b),
          p3: xy(p),
          straight: false,
        }
        for t in piece.extremes() {
          reach(piece.at(t))
        }
        current = piece.p3
        reach(current)
      }
      Close => ()
    }
  }
  (x0, y0, x1, y1)
}

///|
/// How much the map scales lengths, on average.
fn Affine::scale(self : Affine) -> Double {
  (self.a * self.d - self.b * self.c).abs().sqrt()
}

///|
/// An affine map without skew: a scale along each axis of the frame, a
/// mirror and a rotation.
priv struct Frame {
  /// The scale along the frame's x axis, negative when the map mirrors.
  sx : Double
  sy : Double
  /// In degrees clockwise, as PowerPoint stores it (see `normal_turn`).
  rotation : Double
}

///|
/// The map as a frame; `None` when it skews.
fn Affine::decompose(self : Affine) -> Frame? {
  let sx = @math.hypot(self.a, self.b)
  let sy = @math.hypot(self.c, self.d)
  guard sx > 0.0 &&
    sy > 0.0 &&
    (self.a * self.c + self.b * self.d).abs() <= 1.0e-9 * sx * sy else {
    return None
  }
  // A mirror turns the x axis around: `R(θ) · diag(-sx, sy)`.
  let mirrored = self.a * self.d - self.b * self.c < 0.0
  let (sx, a, b) = if mirrored {
    (-sx, -self.a, -self.b)
  } else {
    (sx, self.a, self.b)
  }
  Some({ sx, sy, rotation: normal_turn(@math.atan2(b, a) * 180.0 / @math.PI), })
}

///|
/// A turn in degrees clockwise as PowerPoint stores it: in whole 1/60000
/// degree, from 0 up to a full turn. Turns compare equal as PowerPoint
/// sees them.
fn normal_turn(degrees : Double) -> Double {
  let full = 360L * 60000L
  let t = (degrees * 60000.0).round().to_int64() % full
  ((t + full) % full).to_double() / 60000.0
}

///|
/// What a shape's outline is, in the shape's frame, in points.
priv enum Outline {
  /// A rectangle from (`x0`, `y0`) to (`x1`, `y1`), with round corners of
  /// a radius when it is not zero.
  Box(Double, Double, Double, Double, Double)
  /// The ellipse in a rectangle.
  Oval(Double, Double, Double, Double)
  /// A straight line from one point to another.
  Segment(Double, Double, Double, Double)
  /// Any other outline.
  Freeform(Array[@library.CurveItem])
}

///|
/// Whether a point is inside a rectangle, a rounded rectangle or an
/// ellipse, give or take `tol`; `false` for other outlines.
fn Outline::holds(self : Outline, x : Double, y : Double, tol : Double) -> Bool {
  match self {
    Box(x0, y0, x1, y1, r) => {
      guard x >= x0 - tol && x <= x1 + tol && y >= y0 - tol && y <= y1 + tol else {
        return false
      }
      // In a corner, inside its arc.
      let cx = @cmp.maximum(x0 + r, @cmp.minimum(x, x1 - r))
      let cy = @cmp.maximum(y0 + r, @cmp.minimum(y, y1 - r))
      let (dx, dy) = (x - cx, y - cy)
      dx * dx + dy * dy <= (r + tol) * (r + tol)
    }
    Oval(x0, y0, x1, y1) => {
      let (rx, ry) = ((x1 - x0) / 2.0 + tol, (y1 - y0) / 2.0 + tol)
      guard rx > 0.0 && ry > 0.0 else { return false }
      let (dx, dy) = ((x - (x0 + x1) / 2.0) / rx, (y - (y0 + y1) / 2.0) / ry)
      dx * dx + dy * dy <= 1.0
    }
    Segment(_, _, _, _) | Freeform(_) => false
  }
}

///|
/// Points around a rectangle, a rounded rectangle or an ellipse, close
/// enough that it is inside a convex outline when they are.
fn Outline::samples(self : Outline) -> Array[(Double, Double)] {
  let around = (
    cx : Double,
    cy : Double,
    rx : Double,
    ry : Double,
    from : Int32,
    to : Int32,
  ) => {
    (from * 4)
    .until(to * 4 + 1)
    .map(k => {
      let a = k.to_double() * @math.PI / 8.0
      (cx + rx * @math.cos(a), cy + ry * @math.sin(a))
    })
    .to_array()
  }
  match self {
    Box(x0, y0, x1, y1, r) if r > 0.0 => {
      let out = []
      out.append(around(x1 - r, y1 - r, r, r, 0, 1))
      out.append(around(x0 + r, y1 - r, r, r, 1, 2))
      out.append(around(x0 + r, y0 + r, r, r, 2, 3))
      out.append(around(x1 - r, y0 + r, r, r, 3, 4))
      out
    }
    Box(x0, y0, x1, y1, _) => [(x0, y0), (x1, y0), (x0, y1), (x1, y1)]
    Oval(x0, y0, x1, y1) =>
      around(
        (x0 + x1) / 2.0,
        (y0 + y1) / 2.0,
        (x1 - x0) / 2.0,
        (y1 - y0) / 2.0,
        0,
        4,
      )
    Segment(x0, y0, x1, y1) => [(x0, y0), (x1, y1)]
    Freeform(items) => {
      let (x0, y0, x1, y1) = path_bounds(items)
      [(x0, y0), (x1, y0), (x0, y1), (x1, y1)]
    }
  }
}

///|
/// The box of a geometry, in points from its origin: x0, y0, x1, y1.
fn geometry_bounds(
  geometry : @library.Geometry,
) -> (Double, Double, Double, Double) {
  match geometry {
    Line(_) | Rect(_) => {
      let (x, y) = match geometry {
        Line(to) => (to.x.to_pt(), to.y.to_pt())
        Rect(size) => (size.x.to_pt(), size.y.to_pt())
        Curve(_) => (0.0, 0.0)
      }
      (
        @cmp.minimum(0.0, x),
        @cmp.minimum(0.0, y),
        @cmp.maximum(0.0, x),
        @cmp.maximum(0.0, y),
      )
    }
    Curve(curve) => path_bounds(curve.items())
  }
}

///|
fn outline_of(geometry : @library.Geometry) -> Outline {
  match geometry {
    Line(to) => Segment(0.0, 0.0, to.x.to_pt(), to.y.to_pt())
    Rect(size) => {
      let (w, h) = (size.x.to_pt(), size.y.to_pt())
      Box(
        @cmp.minimum(0.0, w),
        @cmp.minimum(0.0, h),
        @cmp.maximum(0.0, w),
        @cmp.maximum(0.0, h),
        0.0,
      )
    }
    Curve(curve) => curve_outline(curve.items())
  }
}

///|
/// A piece of an outline, as a cubic Bézier curve; a straight piece has
/// its control points at its ends.
priv struct Bezier {
  p0 : (Double, Double)
  c1 : (Double, Double)
  c2 : (Double, Double)
  p3 : (Double, Double)
  straight : Bool
}

///|
fn Bezier::at(self : Bezier, t : Double) -> (Double, Double) {
  let u = 1.0 - t
  let mix = (a : Double, b : Double, c : Double, d : Double) => {
    u * u * u * a + 3.0 * u * u * t * b + 3.0 * u * t * t * c + t * t * t * d
  }
  (
    mix(self.p0.0, self.c1.0, self.c2.0, self.p3.0),
    mix(self.p0.1, self.c1.1, self.c2.1, self.p3.1),
  )
}

///|
fn xy(p : @library.Point) -> (Double, Double) {
  (p.x.to_pt(), p.y.to_pt())
}

///|
fn distance(p : (Double, Double), q : (Double, Double)) -> Double {
  @math.hypot(p.0 - q.0, p.1 - q.1)
}

///|
/// The kind of a curve's outline. Layout's rectangles with round corners
/// and its ellipses are one closed path of straight pieces and quarter
/// arcs; the stroke of a rounded rectangle is open but ends where it
/// starts. An outline is a rectangle, a rounded rectangle or an ellipse
/// when every point of it is on that shape and it goes around it once.
fn curve_outline(items : Array[@library.CurveItem]) -> Outline {
  let freeform = Freeform(items)
  guard items is [Move(start), .. rest] else { return freeform }
  let start = xy(start)
  let pieces : Array[Bezier] = []
  let mut current = start
  let mut closed = false
  for item in rest {
    match item {
      Move(_) => return freeform
      Line(p) => {
        let p = xy(p)
        pieces.push({ p0: current, c1: current, c2: p, p3: p, straight: true, })
        current = p
      }
      Cubic(a, b, p) => {
        let p = xy(p)
        pieces.push({
          p0: current,
          c1: xy(a),
          c2: xy(b),
          p3: p,
          straight: false,
        })
        current = p
      }
      Close => {
        if distance(current, start) > 0.0 {
          pieces.push({
            p0: current,
            c1: current,
            c2: start,
            p3: start,
            straight: true,
          })
        }
        current = start
        closed = true
      }
    }
  }
  match pieces {
    [{ straight: true, p0, p3, .. }] if !closed =>
      return Segment(p0.0, p0.1, p3.0, p3.1)
    [] => return freeform
    _ => ()
  }
  guard closed || distance(current, start) <= 1.0e-3 else { return freeform }
  // Points along the outline, and its length.
  let samples = []
  for piece in pieces {
    for k in 0..<16 {
      samples.push(piece.at(k.to_double() / 16.0))
    }
  }
  let mut length = 0.0
  let mut area = 0.0
  for i, p in samples {
    let q = samples[(i + 1) % samples.length()]
    length += distance(p, q)
    area += p.0 * q.1 - q.0 * p.1
  }
  let area = area.abs() / 2.0
  let x0 = samples.fold(init=@double.infinity, (m, p) => @cmp.minimum(m, p.0))
  let y0 = samples.fold(init=@double.infinity, (m, p) => @cmp.minimum(m, p.1))
  let x1 = samples.fold(init=-@double.infinity, (m, p) => @cmp.maximum(m, p.0))
  let y1 = samples.fold(init=-@double.infinity, (m, p) => @cmp.maximum(m, p.1))
  let (w, h) = (x1 - x0, y1 - y0)
  guard w > 0.0 && h > 0.0 else { return freeform }
  let tol = @cmp.maximum(0.05, 0.003 * @cmp.minimum(w, h))
  let (cx, cy) = ((x0 + x1) / 2.0, (y0 + y1) / 2.0)
  // Once around the shape, enclosing it: a path that doubles back along
  // an edge has its length but not its area.
  let around = (perimeter : Double, inside : Double) => {
    (length - perimeter).abs() <= 0.01 * perimeter &&
    (area - inside).abs() <= 0.02 * inside
  }
  let (rx, ry) = (w / 2.0, h / 2.0)
  // A circle is also a square with round corners; PowerPoint draws it as
  // an ellipse.
  if samples.all(p => {
      let q = @math.hypot((p.0 - cx) / rx, (p.1 - cy) / ry)
      (q - 1.0).abs() * @cmp.minimum(rx, ry) <= tol
    }) &&
    around(ellipse_perimeter(rx, ry), @math.PI * rx * ry) {
    return Oval(x0, y0, x1, y1)
  }
  // A rounded corner is a quarter arc, as wide as it is high.
  let r = match pieces.iter().find_first(p => !p.straight) {
    Some(p) => @cmp.maximum((p.p3.0 - p.p0.0).abs(), (p.p3.1 - p.p0.1).abs())
    None => 0.0
  }
  if r <= @cmp.minimum(w, h) / 2.0 + tol &&
    samples.all(p => rounded_rect_distance(p, cx, cy, w, h, r).abs() <= tol) &&
    around(
      2.0 * (w + h) - 8.0 * r + 2.0 * @math.PI * r,
      w * h - (4.0 - @math.PI) * r * r,
    ) {
    return Box(x0, y0, x1, y1, if r <= tol { 0.0 } else { r })
  }
  freeform
}

///|
/// The signed distance of a point from the outline of a rectangle centred
/// at (`cx`, `cy`) with corners of radius `r`.
fn rounded_rect_distance(
  p : (Double, Double),
  cx : Double,
  cy : Double,
  w : Double,
  h : Double,
  r : Double,
) -> Double {
  let qx = (p.0 - cx).abs() - (w / 2.0 - r)
  let qy = (p.1 - cy).abs() - (h / 2.0 - r)
  @math.hypot(@cmp.maximum(qx, 0.0), @cmp.maximum(qy, 0.0)) +
  @cmp.minimum(@cmp.maximum(qx, qy), 0.0) -
  r
}

///|
/// Ramanujan's approximation of an ellipse's perimeter.
fn ellipse_perimeter(rx : Double, ry : Double) -> Double {
  @math.PI * (3.0 * (rx + ry) - ((3.0 * rx + ry) * (rx + 3.0 * ry)).sqrt())
}

///|
/// A shape's geometry, as PowerPoint has it.
#derive(Eq)
priv enum GeomKind {
  RectGeom
  /// With the corners' radius, in 1/100000 of the shorter side.
  RoundRectGeom(Int32)
  EllipseGeom
  LineGeom
  /// Subpaths of points in EMU from the shape's top left corner.
  CustomGeom(Array[PathOp])
}

///|
#derive(Eq)
priv enum PathOp {
  MoveOp(Int64, Int64)
  LineOp(Int64, Int64)
  CubicOp(Int64, Int64, Int64, Int64, Int64, Int64)
  CloseOp
}

///|
/// Where a shape is on the slide, in EMU, before its rotation about its
/// centre, which is in degrees clockwise.
#derive(Eq)
priv struct Placement {
  x : Int64
  y : Int64
  w : Int64
  h : Int64
  rotation : Double
  flip_h : Bool
  flip_v : Bool
}

///|
/// A shape's geometry and placement on the slide.
fn place(outline : Outline, map : Affine) -> (GeomKind, Placement) {
  match outline {
    Segment(x0, y0, x1, y1) => {
      let (ax, ay) = map.apply(x0, y0)
      let (bx, by) = map.apply(x1, y1)
      (
        LineGeom,
        {
          x: emu(@cmp.minimum(ax, bx)),
          y: emu(@cmp.minimum(ay, by)),
          w: emu((bx - ax).abs()),
          h: emu((by - ay).abs()),
          rotation: 0.0,
          flip_h: bx < ax,
          flip_v: by < ay,
        },
      )
    }
    Box(x0, y0, x1, y1, r) =>
      match map.decompose() {
        // Corners stay round only under a uniform scale.
        Some(frame) if r == 0.0 ||
          (frame.sx.abs() - frame.sy).abs() <= 1.0e-6 * frame.sy => {
          let w = (x1 - x0) * frame.sx.abs()
          let h = (y1 - y0) * frame.sy
          let kind = if r == 0.0 {
            RectGeom
          } else {
            let adj = (r * frame.sy / @cmp.minimum(w, h) * 100000.0)
              .round()
              .to_int()
            RoundRectGeom(@cmp.minimum(50000, adj))
          }
          (kind, centred(map, frame, x0, y0, x1, y1))
        }
        _ => freeform(box_path(x0, y0, x1, y1, r), map)
      }
    Oval(x0, y0, x1, y1) =>
      match map.decompose() {
        Some(frame) => (EllipseGeom, centred(map, frame, x0, y0, x1, y1))
        None => freeform(ellipse_path(x0, y0, x1, y1), map)
      }
    Freeform(items) => freeform(items, map)
  }
}

///|
/// The placement of the frame's box from (`x0`, `y0`) to (`x1`, `y1`).
fn centred(
  map : Affine,
  frame : Frame,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Placement {
  let w = (x1 - x0) * frame.sx.abs()
  let h = (y1 - y0) * frame.sy
  let (cx, cy) = map.apply((x0 + x1) / 2.0, (y0 + y1) / 2.0)
  {
    x: emu(cx - w / 2.0),
    y: emu(cy - h / 2.0),
    w: emu(w),
    h: emu(h),
    rotation: frame.rotation,
    flip_h: frame.sx < 0.0,
    flip_v: false,
  }
}

///|
fn point(x : Double, y : Double) -> @library.Point {
  @library.Point::new(@library.Abs::pt(x), @library.Abs::pt(y))
}

///|
/// The path of a rectangle with round corners of radius `r`.
fn box_path(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
  r : Double,
) -> Array[@library.CurveItem] {
  let p = point
  if r == 0.0 {
    return [
      Move(p(x0, y0)),
      Line(p(x1, y0)),
      Line(p(x1, y1)),
      Line(p(x0, y1)),
      Close,
    ]
  }
  // The control points of a quarter arc.
  let k = r * (1.0 - 0.551784)
  [
    Move(p(x0 + r, y0)),
    Line(p(x1 - r, y0)),
    Cubic(p(x1 - k, y0), p(x1, y0 + k), p(x1, y0 + r)),
    Line(p(x1, y1 - r)),
    Cubic(p(x1, y1 - k), p(x1 - k, y1), p(x1 - r, y1)),
    Line(p(x0 + r, y1)),
    Cubic(p(x0 + k, y1), p(x0, y1 - k), p(x0, y1 - r)),
    Line(p(x0, y0 + r)),
    Cubic(p(x0, y0 + k), p(x0 + k, y0), p(x0 + r, y0)),
    Close,
  ]
}

///|
/// The closed path of the ellipse in a box.
fn ellipse_path(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Array[@library.CurveItem] {
  let curve = @library.Curve::ellipse(
    @library.Axes::new(@library.Abs::pt(x1 - x0), @library.Abs::pt(y1 - y0)),
  )
  curve.translate(point(x0, y0))
  [..curve.items(), Close]
}

///|
/// A freeform. Its points are in its own frame, scaled and mirrored as the
/// map does, and the shape turns as the map does, so that it keeps a
/// rotation handle and its gradient turns with it; under a skew, the
/// points are on the slide. The box around it is the path's own, not its
/// control points'.
fn freeform(
  items : Array[@library.CurveItem],
  map : Affine,
) -> (GeomKind, Placement) {
  let frame = map.decompose()
  let own : Affine = match frame {
    Some({ sx, sy, .. }) => { a: sx, b: 0.0, c: 0.0, d: sy, e: 0.0, f: 0.0, }
    None => map
  }
  let at = (p : @library.Point) => own.apply(xy(p).0, xy(p).1)
  let (x0, y0, x1, y1) = own.bounds(items)
  guard x0 <= x1 && y0 <= y1 else {
    return (
      CustomGeom([]),
      {
        x: 0L,
        y: 0L,
        w: 1L,
        h: 1L,
        rotation: 0.0,
        flip_h: false,
        flip_v: false,
      },
    )
  }
  let (left, top) = (emu(x0), emu(y0))
  let rel = (p : @library.Point) => {
    let (x, y) = at(p)
    (emu(x) - left, emu(y) - top)
  }
  let ops = items.map(item => {
    match item {
      Move(p) => {
        let (x, y) = rel(p)
        MoveOp(x, y)
      }
      Line(p) => {
        let (x, y) = rel(p)
        LineOp(x, y)
      }
      Cubic(a, b, p) => {
        let (ax, ay) = rel(a)
        let (bx, by) = rel(b)
        let (x, y) = rel(p)
        CubicOp(ax, ay, bx, by, x, y)
      }
      Close => CloseOp
    }
  })
  let (w, h) = (x1 - x0, y1 - y0)
  // Where the box's centre goes: the frame's centre turned into place.
  let (mx, my) = ((x0 + x1) / 2.0, (y0 + y1) / 2.0)
  let (cx, cy) = match frame {
    Some({ sx, sy, .. }) => map.apply(mx / sx, my / sy)
    None => (mx, my)
  }
  (
    CustomGeom(ops),
    {
      x: emu(cx - w / 2.0),
      y: emu(cy - h / 2.0),
      w: @cmp.maximum(1L, emu(w)),
      h: @cmp.maximum(1L, emu(h)),
      rotation: frame.map_or(0.0, f => f.rotation),
      flip_h: false,
      flip_v: false,
    },
  )
}

///|
/// The parameters, from 0 to 1, where the curve turns back in x or in y.
fn Bezier::extremes(self : Bezier) -> Array[Double] {
  let out = []
  let axis = (p0 : Double, p1 : Double, p2 : Double, p3 : Double) => {
    // The derivative's coefficients, divided by 3: a t² + b t + c.
    let a = -p0 + 3.0 * p1 - 3.0 * p2 + p3
    let b = 2.0 * (p0 - 2.0 * p1 + p2)
    let c = p1 - p0
    let roots = if a.abs() < 1.0e-12 {
      if b.abs() < 1.0e-12 {
        []
      } else {
        [-c / b]
      }
    } else {
      let disc = b * b - 4.0 * a * c
      if disc < 0.0 {
        []
      } else {
        let q = disc.sqrt()
        [(-b + q) / (2.0 * a), (-b - q) / (2.0 * a)]
      }
    }
    for t in roots {
      if t > 0.0 && t < 1.0 {
        out.push(t)
      }
    }
  }
  axis(self.p0.0, self.c1.0, self.c2.0, self.p3.0)
  axis(self.p0.1, self.c1.1, self.c2.1, self.p3.1)
  out
}
