///|
test "svg_rasterize_filter draws the filtered group with resvg" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
    #|<filter id="f"><feGaussianBlur stdDeviation="2"/></filter>
    #|<rect x="10" y="10" width="80" height="80" fill="red" filter="url(#f)"/>
    #|</svg>
  let tree = @usvg.Tree::from_str(svg, @usvg.Options::default())
  guard tree.root().children() is [Group(group)] &&
    group.filters().length() == 1 else {
    fail("expected one filtered group")
  }
  // The layer of the group (the filter region: the bounding box and 10% on
  // every side) at scale 1, like `svg_filter_render` positions it.
  let bbox = group.layer_bounding_box()
  assert_eq(bbox.x(), 2.0)
  assert_eq(bbox.y(), 2.0)
  assert_eq(bbox.width(), 96.0)
  assert_eq(bbox.height(), 96.0)
  let transform = @tiny_skia_path.Transform::from_translate(
    -bbox.x(),
    -bbox.y(),
  ).pre_concat(
    @tiny_skia_path.Transform::from_translate(
      group.abs_layer_bounding_box().x(),
      group.abs_layer_bounding_box().y(),
    ),
  )
  guard svg_rasterize_filter(group, transform, 96, 96) is Some(image) else {
    fail("no image")
  }
  assert_eq(image.width, 96)
  assert_eq(image.height, 96)
  assert_eq(image.colorspace, Rgb)
  guard image.data is Samples(color, Some(alpha)) else {
    fail("expected separate color and alpha samples")
  }
  assert_eq(color.length(), 96 * 96 * 3)
  // The middle is opaque red, a corner is transparent, and the blurred edge
  // of the rectangle (x = 10 in the SVG, 8 in the image) is in between.
  let at = (x : Int32, y : Int32) => y * 96 + x
  assert_eq(alpha[at(48, 48)], b'\xFF')
  assert_eq(
    (
      color[at(48, 48) * 3],
      color[at(48, 48) * 3 + 1],
      color[at(48, 48) * 3 + 2],
    ),
    (b'\xFF', b'\x00', b'\x00'),
  )
  assert_eq(alpha[at(0, 0)], b'\x00')
  let edge = alpha[at(8, 48)].to_int()
  assert_true(edge > 0 && edge < 255, msg="edge alpha \{edge}")
  // Demultiplied: the edge is red, not darkened by its alpha.
  assert_eq(
    (color[at(8, 48) * 3], color[at(8, 48) * 3 + 1], color[at(8, 48) * 3 + 2]),
    (b'\xFF', b'\x00', b'\x00'),
  )
}
