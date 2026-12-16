// Paint: Typst's fills and strokes as DrawingML has them (plan §3.4).
//
// DrawingML fills solid colours and linear and radial gradients in sRGB.
// A gradient in another colour space gets stops between Typst's, where
// interpolating in sRGB would differ; a conic gradient and a tiling have no
// equivalent and get the nearest fill, with a warning.

///|
/// An sRGB colour with alpha, each 0 to 255.
#derive(Eq)
priv struct Rgba {
  r : Int32
  g : Int32
  b : Int32
  a : Int32
}

///|
fn rgba(color : @library.Color) -> Rgba {
  let c = @library.Color::Process(Rgb(color.to_rgb())).to_vec4_u8()
  { r: c[0], g: c[1], b: c[2], a: c[3], }
}

///|
/// A fill, of a shape, a line or a slide's background.
#derive(Eq)
priv enum FillPlan {
  SolidPlan(Rgba)
  /// A gradient along an angle, in degrees clockwise from left to right,
  /// as it looks on the slide: its colours change in that direction from
  /// the corner of the bounding box where it starts to the opposite one,
  /// whatever the box's aspect ratio (Typst's `correct_aspect_ratio`).
  LinearPlan(Double, Array[StopPlan])
  /// A gradient out from a point of the bounding box (`cx`, `cy`, from 0
  /// to 1) to the box's farthest corner.
  RadialPlan(Double, Double, Array[StopPlan])
}

///|
/// A colour of a gradient and its place, from 0 to 100%.
#derive(Eq)
priv struct StopPlan {
  position : Double
  color : Rgba
}

///|
/// A line: a shape's outline or a straight line.
#derive(Eq)
priv struct StrokePlan {
  paint : FillPlan
  /// In EMU.
  width : Int64
  cap : @library.LineCap
  join : @library.LineJoin
  /// The miter limit, as a multiple of the width.
  miter_limit : Double
  /// The lengths of the dashes and the gaps between them, alternating, as
  /// multiples of the width; `None` for a solid line. A dash includes its
  /// caps, as PowerPoint draws them.
  dash : Array[Double]?
}

///|
/// A paint as a fill. `what` names what is painted, for warnings.
fn plan_paint(
  paint : @library.Paint,
  span : @syntax.Span,
  warnings : Warnings,
  what~ : String,
) -> FillPlan? {
  match paint {
    Solid(color) => Some(SolidPlan(rgba(color)))
    Gradient(gradient) => {
      if gradient.relative() is Custom(Parent) {
        warnings.once(
          span,
          "PowerPoint has no gradient relative to the parent of a shape",
          hint="the gradient spans the \{what} itself",
        )
      }
      Some(plan_gradient(gradient, span, warnings))
    }
    Tiling(tiling) => {
      let average = average_colour(tiling)
      warnings.once(
        span,
        "PowerPoint has no equivalent of a tiling",
        hint=if average is Some(_) {
          "the \{what} is filled with the tiling's average colour"
        } else {
          "the \{what} is left without the tiling, which draws nothing PowerPoint can average"
        },
      )
      average.map(c => SolidPlan(c))
    }
  }
}

///|
fn plan_gradient(
  gradient : @library.Gradient,
  span : @syntax.Span,
  warnings : Warnings,
) -> FillPlan {
  let stops = gradient_stops(gradient)
  match gradient {
    Linear(linear) => LinearPlan(degrees(linear.angle), stops)
    Radial(radial) => {
      if radial.focal_center != radial.center ||
        radial.focal_radius.get() != 0.0 {
        warnings.once(
          span,
          "PowerPoint has no radial gradient with a focal point",
          hint="the gradient radiates from its centre",
        )
      }
      // Typst's stops run out to `radius`, PowerPoint's to the farthest
      // corner of the box; past the corner, the gradient is cut where the
      // box ends.
      let cx = radial.center.x.get()
      let cy = radial.center.y.get()
      let reach = @math.hypot(
        @cmp.maximum(cx, 1.0 - cx),
        @cmp.maximum(cy, 1.0 - cy),
      )
      let factor = radial.radius.get() / reach
      let scaled = stops.filter_map(stop => {
        let position = stop.position * factor
        if position < 100.0 {
          Some({ ..stop, position, })
        } else {
          None
        }
      })
      if stops.iter().any(stop => stop.position * factor >= 100.0) {
        let end = gradient.sample(Ratio(@library.Ratio::new(1.0 / factor)))
        scaled.push({ position: 100.0, color: rgba(end), })
      }
      RadialPlan(cx, cy, scaled)
    }
    Conic(conic) => {
      warnings.once(
        span,
        "PowerPoint has no conic gradient",
        hint="the conic gradient becomes a linear one with the same colours",
      )
      LinearPlan(degrees(conic.angle), stops)
    }
  }
}

///|
/// An angle in degrees, from 0 to 360.
fn degrees(angle : @library.Angle) -> Double {
  let d = angle.to_deg() % 360.0
  if d < 0.0 {
    d + 360.0
  } else {
    d
  }
}

///|
/// The largest difference, in sRGB from 0 to 1, between a gradient and the
/// one that PowerPoint interpolates in sRGB between its stops.
let stop_tolerance : Float = 0.01

///|
/// A gradient's stops, with stops between them where interpolating in sRGB
/// would differ from interpolating in the gradient's colour space by more
/// than `stop_tolerance`.
///
/// After upstream `generate_intermediate_stops_for_rgb_interpolation`
/// (`svg/paint.mbt`), with a coarser tolerance: a slide's gradient gets a
/// few stops, as one made by hand does.
fn gradient_stops(gradient : @library.Gradient) -> Array[StopPlan] {
  let out = []
  let push = (color : @library.Color, t : Double) => {
    out.push({ position: t * 100.0, color: rgba(color), })
  }
  let stops = gradient.stops_ref()
  for i in 0..<(stops.length() - 1) {
    let (c0, t0) = stops[i]
    let (c1, t1) = stops[i + 1]
    push(c0, t0.get())
    if t1.get() > t0.get() {
      between_stops(gradient, (c0, t0.get()), (c1, t1.get()), push)
    }
  }
  if stops.last() is Some((c, t)) {
    push(c, t.get())
  }
  // PowerPoint for Mac 16.78 renders two-stop linear gradients in
  // linear light in its PDF output (black to white gives 187 at halfway
  // instead of 128). With three stops it interpolates in sRGB. If the
  // bisection left just the endpoints, keep Typst's midpoint as well.
  if gradient is Linear(_) && out is [a, b] && a.color != b.color {
    let mid = gradient.sample(Ratio(@library.Ratio::new(0.5)))
    out.insert(1, { position: 50.0, color: rgba(mid), })
  }
  out
}

///|
/// Push the stops that sRGB interpolation needs between two stops at `t0`
/// and `t1`, by bisection.
fn between_stops(
  gradient : @library.Gradient,
  first : (@library.Color, Double),
  second : (@library.Color, Double),
  push : (@library.Color, Double) -> Unit,
) -> Unit {
  let (t0, t1) = (first.1, second.1)
  let max_subdivisions : UInt64 = 64
  let dt = t1 - t0
  let sample = (t : Double) => gradient.sample(Ratio(@library.Ratio::new(t)))
  // From the stops' own colours: at a hard stop, sampling would give the
  // colour before it.
  let mut prev = first.0
  let mut n : UInt64 = 1
  let mut i : UInt64 = 1
  let mut next = second.0
  while true {
    let mid = sample(t0 + dt * (i.to_double() - 0.5) / n.to_double())
    let approx = @library.Color::mix_iter(
      [
        @library.WeightedColor::new(prev, 0.5),
        @library.WeightedColor::new(next, 0.5),
      ],
      Custom(Process(Srgb)),
    ) catch {
      _ => abort("mixing two colours in sRGB cannot fail")
    }
    if n < max_subdivisions && srgb_distance(mid, approx) > stop_tolerance {
      n = n * 2
      i = 2 * i - 1
    } else if i >= n {
      break
    } else {
      let t = t0 + dt * i.to_double() / n.to_double()
      push(next, t)
      prev = next
      let shift = i.ctz()
      n = n >> shift
      i = (i >> shift) + 1
    }
    next = sample(t0 + dt * i.to_double() / n.to_double())
  }
}

///|
/// The distance between two colours, premultiplied, in sRGB.
fn srgb_distance(a : @library.Color, b : @library.Color) -> Float {
  let a = a.to_rgb()
  let b = b.to_rgb()
  let d0 = a.red * a.alpha - b.red * b.alpha
  let d1 = a.green * a.alpha - b.green * b.alpha
  let d2 = a.blue * a.alpha - b.blue * b.alpha
  (d0 * d0 + d1 * d1 + d2 * d2).sqrt()
}

///|
/// The average colour of a tiling's cell: the solid paint of its shapes,
/// in its groups too, weighted by the part of the cell that each fill or
/// stroke covers. `None` when nothing in the cell is painted solid.
fn average_colour(tiling : @library.Tiling) -> Rgba? {
  let cell = (tiling.size.x + tiling.spacing.x).to_pt() *
    (tiling.size.y + tiling.spacing.y).to_pt()
  guard cell > 0.0 else { return None }
  let sums = [0.0, 0.0, 0.0, 0.0]
  let add = (color : @library.Color, area : Double) => {
    let c = color.to_rgb()
    let weight = @cmp.minimum(1.0, area / cell) * c.alpha.to_double()
    sums[0] += weight * c.red.to_double()
    sums[1] += weight * c.green.to_double()
    sums[2] += weight * c.blue.to_double()
    sums[3] += weight
  }
  paint_in(tiling.frame, add)
  let a = sums[3]
  guard a > 0.0 else { return None }
  let channel = (v : Double) => (v / a * 255.0).round().to_int()
  Some({
    r: channel(sums[0]),
    g: channel(sums[1]),
    b: channel(sums[2]),
    a: (@cmp.minimum(1.0, a) * 255.0).round().to_int(),
  })
}

///|
/// Each solid fill and stroke in a frame and its groups, with the area it
/// covers, roughly.
fn paint_in(
  frame : @library.Frame,
  add : (@library.Color, Double) -> Unit,
) -> Unit {
  for entry in frame.items() {
    match entry.1 {
      Group(group) => paint_in(group.frame, add)
      Shape(shape, _) => {
        if shape.fill is Some(Solid(color)) {
          let area = match shape.geometry {
            Rect(size) => (size.x.to_pt() * size.y.to_pt()).abs()
            Curve(curve) => curve_area(curve)
            Line(_) => 0.0
          }
          add(color, area)
        }
        if shape.stroke is Some({ paint: Solid(color), thickness, .. }) {
          add(color, outline_length(shape.geometry) * thickness.to_pt())
        }
      }
      _ => ()
    }
  }
}

///|
/// The length of a shape's outline, through its control points: close
/// enough for an average colour.
fn outline_length(geometry : @library.Geometry) -> Double {
  match geometry {
    Line(to) => @math.hypot(to.x.to_pt(), to.y.to_pt())
    Rect(size) => 2.0 * (size.x.to_pt().abs() + size.y.to_pt().abs())
    Curve(curve) => {
      let mut length = 0.0
      let mut start = (0.0, 0.0)
      let mut current = (0.0, 0.0)
      for item in curve.items() {
        let points = match item {
          Move(p) => {
            start = xy(p)
            current = start
            []
          }
          Line(p) => [xy(p)]
          Cubic(a, b, p) => [xy(a), xy(b), xy(p)]
          Close => [start]
        }
        for p in points {
          length += distance(current, p)
          current = p
        }
      }
      length
    }
  }
}

///|
/// The area a curve encloses, by the shoelace formula over its points and
/// control points: close enough for an average colour.
fn curve_area(curve : @library.Curve) -> Double {
  let points = []
  for item in curve.items() {
    match item {
      Move(p) | Line(p) => points.push(p)
      Cubic(a, b, p) => {
        points.push(a)
        points.push(b)
        points.push(p)
      }
      Close => ()
    }
  }
  let mut sum = 0.0
  for i, p in points {
    let q = points[(i + 1) % points.length()]
    sum += p.x.to_pt() * q.y.to_pt() - q.x.to_pt() * p.y.to_pt()
  }
  sum.abs() / 2.0
}

///|
/// A stroke, `scale` times as thick as Typst draws it.
fn plan_stroke(
  stroke : @library.FixedStroke,
  scale : Double,
  span : @syntax.Span,
  warnings : Warnings,
) -> StrokePlan? {
  let width = stroke.thickness.to_pt() * scale
  guard width > 0.0 &&
    plan_paint(stroke.paint, span, warnings, what="line") is Some(paint) else {
    return None
  }
  let dash = match stroke.dash {
    Some({ array, .. }) if !array.is_empty() => {
      // An odd number of lengths repeats, as in SVG.
      let lengths = if array.length() % 2 == 1 {
        [..array, ..array]
      } else {
        array
      }
      let lengths = lengths.map(l => l.to_pt() * scale / width)
      // Typst's round and square caps reach half the width past each end
      // of a dash, into the gaps.
      if stroke.cap is (Round | Square) {
        for i in 0..<lengths.length() {
          lengths[i] = if i % 2 == 0 {
            lengths[i] + 1.0
          } else {
            @cmp.maximum(0.0, lengths[i] - 1.0)
          }
        }
      }
      // Dashes without gaps are a solid line.
      if (0).until(lengths.length()).any(i => i % 2 == 1 && lengths[i] > 0.0) {
        Some(lengths)
      } else {
        None
      }
    }
    _ => None
  }
  Some({
    paint,
    width: emu(width),
    cap: stroke.cap,
    join: stroke.join,
    miter_limit: stroke.miter_limit.get(),
    dash,
  })
}
