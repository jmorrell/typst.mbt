// Port of `typst-svg/src/shape.rs`: rendering of shapes and strokes.

///|
/// Render a shape element.
fn SVGRenderer::render_shape(
  self : SVGRenderer,
  svg : SvgElem,
  state : State,
  shape : @library.Shape,
) -> Unit {
  let svg = svg.elem("path")
  if shape.fill is Some(paint) {
    self.write_fill(
      svg,
      paint,
      shape.fill_rule,
      self.shape_fill_size(state, paint, shape).aspect_ratio(),
      self.shape_paint_transform(state, paint, shape, false),
    )
  } else {
    svg.attr_raw_bytes("fill", b"none") |> ignore
  }
  if shape.stroke is Some(stroke) {
    self.write_stroke(
      svg,
      stroke,
      self.shape_fill_size(state, stroke.paint, shape).aspect_ratio(),
      self.shape_paint_transform(state, stroke.paint, shape, true),
    )
  }
  if !state.transform.is_identity() {
    svg.attr_transform("transform", state.transform) |> ignore
  }
  svg.attr_with("d", f => write_geometry_path(f, shape.geometry)).end()
}

///|
/// Calculate the transform of the shape's fill or stroke.
fn SVGRenderer::shape_paint_transform(
  _self : SVGRenderer,
  state : State,
  paint : @library.Paint,
  shape : @library.Shape,
  include_stroke_in_bbox : Bool,
) -> @library.Transform {
  // Only gradients and tilings depend on the bounding box.
  if paint is Solid(_) {
    return @library.Transform::identity()
  }
  let bbox = shape_bbox(shape, include_stroke_in_bbox)
  let mut offset = bbox.min
  let mut size = bbox.size()

  // Special handling for rectangles (mirrors gradients for negative sizes)
  if shape.geometry is Rect(rect) {
    if rect.x.signum() < 1.0 {
      offset = { ..offset, x: offset.x + size.x, }
      size = { ..size, x: size.x.times(-1.0), }
    }
    if rect.y.signum() < 1.0 {
      offset = { ..offset, y: offset.y + size.y, }
      size = { ..size, y: size.y.times(-1.0), }
    }
  }
  if size.x.is_zero() {
    size = { ..size, x: @library.Abs::pt(1.0), }
  }
  if size.y.is_zero() {
    size = { ..size, y: @library.Abs::pt(1.0), }
  }
  match paint {
    Gradient(gradient) =>
      match gradient.unwrap_relative(false) {
        Self_ =>
          @library.Transform::scale(
            @library.Ratio::new(size.x.to_pt()),
            @library.Ratio::new(size.y.to_pt()),
          ).post_concat(@library.Transform::translate(offset.x, offset.y))
        Parent =>
          @library.Transform::scale(
            @library.Ratio::new(state.size.x.to_pt()),
            @library.Ratio::new(state.size.y.to_pt()),
          ).post_concat(state.transform.invert().unwrap())
      }
    Tiling(tiling) =>
      match tiling.unwrap_relative(false) {
        Self_ => @library.Transform::identity()
        Parent => state.transform.invert().unwrap()
      }
    Solid(_) => @library.Transform::identity()
  }
}

///|
/// Calculate the size of the shape's fill.
fn SVGRenderer::shape_fill_size(
  _self : SVGRenderer,
  state : State,
  paint : @library.Paint,
  shape : @library.Shape,
) -> @library.Axes[@library.Abs] {
  // Only gradients use the aspect ratio derived from this size.
  guard paint is Gradient(gradient) else {
    return { x: @library.Abs::pt(1.0), y: @library.Abs::pt(1.0), }
  }
  let mut shape_size = shape_bbox(shape, true).size()
  // Edge cases for strokes.
  if shape_size.x.is_zero() {
    shape_size = { ..shape_size, x: @library.Abs::pt(1.0), }
  }
  if shape_size.y.is_zero() {
    shape_size = { ..shape_size, y: @library.Abs::pt(1.0), }
  }
  match gradient.unwrap_relative(false) {
    Self_ => shape_size
    Parent => state.size
  }
}

///|
/// Write a stroke attribute.
fn SVGRenderer::write_stroke(
  self : SVGRenderer,
  svg : SvgElem,
  stroke : @library.FixedStroke,
  aspect_ratio : @library.Ratio,
  fill_transform : @library.Transform,
) -> Unit {
  match stroke.paint {
    Solid(color) => svg.attr_color("stroke", color) |> ignore
    Gradient(gradient) => {
      let id = self.push_gradient(gradient, aspect_ratio, fill_transform)
      svg.attr_url("stroke", id) |> ignore
    }
    Tiling(tiling) => {
      let id = self.push_tiling(tiling, fill_transform)
      svg.attr_url("stroke", id) |> ignore
    }
  }
  svg.attr_num("stroke-width", stroke.thickness.to_pt()) |> ignore
  svg.attr_raw_bytes(
    "stroke-linecap",
    match stroke.cap {
      Butt => b"butt"
      Round => b"round"
      Square => b"square"
    },
  )
  |> ignore
  svg.attr_raw_bytes(
    "stroke-linejoin",
    match stroke.join {
      Miter => b"miter"
      Round => b"round"
      Bevel => b"bevel"
    },
  )
  |> ignore
  svg.attr_num("stroke-miterlimit", stroke.miter_limit.get()) |> ignore
  if stroke.dash is Some(dash) {
    svg.attr_num("stroke-dashoffset", dash.phase.to_pt()) |> ignore
    svg.attr_with("stroke-dasharray", attr => {
      for i, d in dash.array {
        if i > 0 {
          attr.push_byte_raw(b' ')
        }
        attr.push_num(d.to_pt())
      }
    })
    |> ignore
  }
}

///|
/// Write a geometry's SVG path directly into `f`.
fn write_geometry_path(f : SvgFormatter, geometry : @library.Geometry) -> Unit {
  let builder = SvgPathBuilder::with_translate_to(f, @library.Point::zero())
  match geometry {
    Line(t) => builder.line_to(t)
    Rect(size) => builder.rect(size)
    Curve(p) => write_curve_items(builder, p)
  }
}

///|
fn write_curve_items(
  builder : SvgPathBuilder,
  curve : @library.Curve,
) -> Unit {
  for item in curve.items() {
    match item {
      Move(pos) => builder.move_to(pos)
      Line(pos) => builder.line_to(pos)
      Cubic(p1, p2, p3) => builder.curve_to(p1, p2, p3)
      Close => builder.close()
    }
  }
}

///|
fn convert_curve_bytes(
  initial_point : @library.Point,
  curve : @library.Curve,
) -> Bytes {
  let builder = SvgPathBuilder::with_translate(initial_point)
  write_curve_items(builder, curve)
  builder.finsish_bytes()
}

///|
/// The bounding box of the shape, optionally taking the stroke into account
/// (upstream `Shape::bbox`).
pub fn shape_bbox(
  shape : @library.Shape,
  include_stroke : Bool,
) -> @library.Rect {
  geometry_bbox(
    shape.geometry,
    if include_stroke {
      shape.stroke
    } else {
      None
    },
  )
}

///|
/// The bounding box of the geometry, optionally taking the stroke width of
/// the shape into account (upstream `Geometry::bbox`).
fn geometry_bbox(
  geometry : @library.Geometry,
  stroke : @library.FixedStroke?,
) -> @library.Rect {
  let zero = @library.Point::zero()
  match geometry {
    Line(end) =>
      if stroke is Some(stroke) {
        bbox_of_stroked_line(end, stroke)
      } else {
        @library.Rect::new(end.min(zero), end.max(zero))
      }
    Rect(size) => {
      let min = size.to_point().min(zero)
      let stroke_width = match stroke {
        Some(s) => s.thickness
        None => @library.Abs::zero()
      }
      @library.Rect::from_pos_size(
        min.map(i => i - stroke_width.times(0.5)),
        size.map(i => i.abs() + stroke_width),
      )
    }
    Curve(curve) => curve_bbox(curve, stroke)
  }
}

///|
/// The bounding box of a line including the stroke (upstream
/// `bbox_of_stroked_line`).
fn bbox_of_stroked_line(
  end : @library.Point,
  stroke : @library.FixedStroke,
) -> @library.Rect {
  let style = @kurbo.Stroke::new(stroke.thickness.to_raw()).with_caps(
    kurbo_cap(stroke.cap),
  )
  let opts = @kurbo.StrokeOpts::default()
  let tolerance = 0.01
  let bbox = @kurbo.stroke(
    [@kurbo.PathEl::LineTo(point_to_kurbo(end))].iter(),
    style,
    opts,
    tolerance,
  ).bounding_box()
  kurbo_rect_to_rect(bbox)
}

///|
/// Computes the bounding box of a curve (upstream `Curve::bbox`).
fn curve_bbox(
  curve : @library.Curve,
  stroke : @library.FixedStroke?,
) -> @library.Rect {
  let bbox = match stroke {
    Some(stroke) => to_kurbo_stroke(curve, stroke).bounding_box()
    None => @kurbo.BezPath::from_vec(curve_to_kurbo(curve)).bounding_box()
  }
  kurbo_rect_to_rect(bbox)
}

///|
/// Upstream `Curve::to_kurbo`.
fn curve_to_kurbo(curve : @library.Curve) -> Array[@kurbo.PathEl] {
  curve
  .items()
  .map(item => {
    match item {
      Move(p) => @kurbo.PathEl::MoveTo(point_to_kurbo(p))
      Line(p) => LineTo(point_to_kurbo(p))
      Cubic(p1, p2, p3) =>
        CurveTo(point_to_kurbo(p1), point_to_kurbo(p2), point_to_kurbo(p3))
      Close => ClosePath
    }
  })
}

///|
/// Upstream `Curve::to_kurbo_stroke`.
fn to_kurbo_stroke(
  curve : @library.Curve,
  stroke : @library.FixedStroke,
) -> @kurbo.BezPath {
  let width = stroke.thickness.to_raw()
  let join : @kurbo.Join = match stroke.join {
    Miter => Miter
    Round => Round
    Bevel => Bevel
  }
  let miter_limit = stroke.miter_limit.get()
  let mut style = @kurbo.Stroke::new(width)
    .with_caps(kurbo_cap(stroke.cap))
    .with_join(join)
    .with_miter_limit(miter_limit)
  if stroke.dash is Some(dash) {
    style = style.with_dashes(
      dash.phase.to_raw(),
      dash.array.map(d => d.to_raw()),
    )
  }
  let opts = @kurbo.StrokeOpts::default()
  let tolerance = 0.01
  @kurbo.stroke(curve_to_kurbo(curve).iter(), style, opts, tolerance)
}

///|
fn kurbo_cap(cap : @library.LineCap) -> @kurbo.Cap {
  match cap {
    Butt => Butt
    Round => Round
    Square => Square
  }
}

///|
/// Upstream `point_to_kurbo`.
fn point_to_kurbo(point : @library.Point) -> @kurbo.Point {
  @kurbo.Point::new(point.x.to_raw(), point.y.to_raw())
}

///|
fn kurbo_rect_to_rect(r : @kurbo.Rect) -> @library.Rect {
  @library.Rect::new(
    { x: @library.Abs::raw(r.x0), y: @library.Abs::raw(r.y0), },
    { x: @library.Abs::raw(r.x1), y: @library.Abs::raw(r.y1), },
  )
}
