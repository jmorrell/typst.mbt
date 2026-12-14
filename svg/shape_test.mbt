///|
/// A line from the origin to (100pt, 0pt), stroked 10pt thick with butt caps.
fn stroked_line(dash : @library.FixedDashPattern?) -> @library.Shape {
  let curve = @library.Curve::new()
  curve.move_(@library.Point::zero())
  curve.line({ x: @library.Abs::pt(100.0), y: @library.Abs::zero(), })
  {
    geometry: Curve(curve),
    fill: None,
    fill_rule: NonZero,
    stroke: Some({
      ..@library.FixedStroke::default(),
      thickness: @library.Abs::pt(10.0),
      cap: Butt,
      dash,
    }),
  }
}

///|
fn rect_pt(r : @library.Rect) -> (Double, Double, Double, Double) {
  (r.min.x.to_pt(), r.min.y.to_pt(), r.max.x.to_pt(), r.max.y.to_pt())
}

///|
test "shape_bbox strokes the dashed curve (upstream Curve::bbox)" {
  let solid = @svg.shape_bbox(stroked_line(None), true)
  assert_eq(rect_pt(solid), (0.0, -5.0, 100.0, 5.0))
  // Only the first dash, 20pt long, is drawn: the next starts after 200pt.
  let dashed = @svg.shape_bbox(
    stroked_line(
      Some({
        array: [@library.Abs::pt(20.0), @library.Abs::pt(200.0)],
        phase: @library.Abs::zero(),
      }),
    ),
    true,
  )
  assert_eq(rect_pt(dashed), (0.0, -5.0, 20.0, 5.0))
}
