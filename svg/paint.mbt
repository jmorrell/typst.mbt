// Port of `typst-svg/src/paint.rs`: fills, strokes, gradients, tilings and
// color formatting.

///|
/// The number of segments in a conic gradient. This is a heuristic value
/// that seems to work well. Smaller values could be interesting for
/// optimization.
let num_conic_segments : Int32 = 360

///|
/// Render a frame to UTF-8 SVG bytes.
fn SVGRenderer::render_tiling_frame(
  self : SVGRenderer,
  state : State,
  frame : @library.Frame,
) -> Bytes {
  let xml = @xmlwriter.XmlWriter::new(@xmlwriter.Options::default())
  let svg = SvgElem::new(xml, "g")
  self.render_frame(svg, state, frame)
  svg.end()
  xml.end_document_bytes()
}

///|
/// Write a fill attribute.
fn SVGRenderer::write_fill(
  self : SVGRenderer,
  svg : SvgElem,
  fill : @library.Paint,
  fill_rule : @library.FillRule,
  aspect_ratio : @library.Ratio,
  ts : @library.Transform,
) -> Unit {
  match fill {
    Solid(color) => svg.attr_color("fill", color) |> ignore
    Gradient(gradient) => {
      let id = self.push_gradient(gradient, aspect_ratio, ts)
      svg.attr_url("fill", id) |> ignore
    }
    Tiling(tiling) => {
      let id = self.push_tiling(tiling, ts)
      svg.attr_url("fill", id) |> ignore
    }
  }
  match fill_rule {
    NonZero => svg.attr_raw_bytes("fill-rule", b"nonzero") |> ignore
    EvenOdd => svg.attr_raw_bytes("fill-rule", b"evenodd") |> ignore
  }
}

///|
/// Pushes a gradient to the list of gradients to write SVG file.
///
/// If the gradient is already present, returns the id of the existing
/// gradient. Otherwise, inserts the gradient and returns the id of the
/// inserted gradient. If the transform of the gradient is the identify
/// matrix, the returned ID will be the ID of the "source" gradient, this is a
/// file size optimization.
fn SVGRenderer::push_gradient(
  self : SVGRenderer,
  gradient : @library.Gradient,
  aspect_ratio : @library.Ratio,
  ts : @library.Transform,
) -> DedupId {
  let key = {
    let h = @library.SipHasher128::new()
    hash_gradient(h, gradient)
    hash_ratio(h, aspect_ratio)
    h.finish128()
  }
  let gradient_id = self.gradients.insert_with(key, () => {
    (gradient, aspect_ratio)
  })
  if ts.is_identity() {
    return gradient_id
  }
  let key = {
    let h = @library.SipHasher128::new()
    hash_dedup_id(h, gradient_id)
    hash_transform(h, ts)
    h.finish128()
  }
  self.gradient_refs.insert_with(key, () => {
    id: gradient_id,
    kind: GradientKind::from_gradient(gradient),
    transform: ts,
  })
}

///|
fn SVGRenderer::push_tiling(
  self : SVGRenderer,
  tiling : @library.Tiling,
  ts : @library.Transform,
) -> DedupId {
  let tiling_size = tiling.size.add_size(tiling.spacing)
  let tiling_offset = tiling.offset
  let tiling_angle = tiling.angle
  // Unfortunately due to a limitation of `xmlwriter`, we need to render the
  // frame twice: once to allocate all of the resources that it needs and
  // once to actually render it.
  let rendered = self.render_tiling_frame(State::new(tiling_size), tiling.frame)

  // Use the rendered SVG and the tiling's properties as a key, since the
  // `Tiling` itself includes `Location`s which aren't stable.
  let key = {
    let h = @library.SipHasher128::new()
    hash_size(h, tiling_size)
    hash_size(h, tiling_offset)
    hash_angle(h, tiling_angle)
    // Matches `SipHasher128::write_str`: UTF-8 bytes followed by `0xff`.
    h.write_bytes(rendered[:])
    h.write_u8(b'\xff')
    h.finish128()
  }
  let tiling_id = self.tilings.insert_with(key, () => tiling)
  if ts.is_identity() {
    return tiling_id
  }

  // The tiling reference is written as a SVG `pattern` with a `href`
  // attribute, which will overwrite the `patternTransform` of the referenced
  // pattern. Thus any pre-existing `patternTransform` of the referenced
  // pattern needs to be concatenated.
  let transform = ts.pre_concat(tiling_transform(tiling))
  let tiling_ref : TilingRef = { id: tiling_id, transform, }
  let key = {
    let h = @library.SipHasher128::new()
    hash_dedup_id(h, tiling_id)
    hash_transform(h, transform)
    h.finish128()
  }
  self.tiling_refs.insert_with(key, () => tiling_ref)
}

///|
/// The transform of a tiling (upstream `Tiling::transform`).
fn tiling_transform(tiling : @library.Tiling) -> @library.Transform {
  @library.Transform::translate(tiling.offset.x, tiling.offset.y).pre_concat(
    @library.Transform::rotate(tiling.angle),
  )
}

///|
/// Corrects this angle for the aspect ratio of a gradient (upstream
/// `Gradient::correct_aspect_ratio`).
fn correct_aspect_ratio(
  angle : @library.Angle,
  aspect_ratio : @library.Ratio,
) -> @library.Angle {
  @library.Angle::atan2(angle.sin() / aspect_ratio.get().abs(), angle.cos()).normalized()
}

///|
/// Write the raw gradients (without transform) to the SVG file.
fn SVGRenderer::write_gradients(self : SVGRenderer, svg : SvgElem) -> Unit {
  if self.gradients.is_empty() {
    return
  }
  let defs = svg.elem("defs")
  let grad_kind = self.gradients.kind
  for hash, value in self.gradients.map {
    let id : DedupId = { kind: grad_kind, hash, }
    let (gradient, aspect_ratio) = value
    let svg = match gradient {
      Linear(linear) => {
        let gradient = defs.elem("linearGradient")
        gradient.attr_id("id", id) |> ignore
        gradient.attr_raw_bytes("spreadMethod", b"pad") |> ignore
        gradient.attr_raw_bytes("gradientUnits", b"userSpaceOnUse") |> ignore
        let angle = correct_aspect_ratio(linear.angle, aspect_ratio)
        let (sin, cos) = (angle.sin(), angle.cos())

        // Scale to edges of unit square.
        let factor = sin.abs() + cos.abs()
        let (x1, y1) = match angle.quadrant() {
          First => (0.0, 0.0)
          Second => (1.0, 0.0)
          Third => (1.0, 1.0)
          Fourth => (0.0, 1.0)
        }
        let x2 = x1 + cos * factor
        let y2 = y1 + sin * factor
        gradient.attr_num("x1", x1) |> ignore
        gradient.attr_num("y1", y1) |> ignore
        gradient.attr_num("x2", x2) |> ignore
        gradient.attr_num("y2", y2) |> ignore
        gradient
      }
      Radial(radial) => {
        let gradient = defs.elem("radialGradient")
        gradient.attr_id("id", id) |> ignore
        gradient.attr_raw_bytes("spreadMethod", b"pad") |> ignore
        gradient.attr_raw_bytes("gradientUnits", b"userSpaceOnUse") |> ignore
        gradient.attr_num("cx", radial.center.x.get()) |> ignore
        gradient.attr_num("cy", radial.center.y.get()) |> ignore
        gradient.attr_num("r", radial.radius.get()) |> ignore
        gradient.attr_num("fx", radial.focal_center.x.get()) |> ignore
        gradient.attr_num("fy", radial.focal_center.y.get()) |> ignore
        gradient.attr_num("fr", radial.focal_radius.get()) |> ignore
        gradient
      }
      Conic(conic) => {
        let pattern = defs.elem("pattern")
        pattern.attr_id("id", id) |> ignore
        pattern.attr_raw_bytes("viewBox", b"0 0 1 1") |> ignore
        pattern.attr_raw_bytes("preserveAspectRatio", b"none") |> ignore
        pattern.attr_raw_bytes("patternUnits", b"userSpaceOnUse") |> ignore
        pattern.attr_raw_bytes("width", b"2") |> ignore
        pattern.attr_raw_bytes("height", b"2") |> ignore
        // TODO: Refactor this.
        pattern.attr_raw_bytes("x", b"-0.5") |> ignore
        pattern.attr_raw_bytes("y", b"-0.5") |> ignore
        let center = conic.center

        // Correct the angles with the inverse aspect-ratio, to compensate for
        // the transformation that is applied later on to the gradient fill.
        let inverse_ratio = aspect_ratio.recip()

        // We build an arg segment for each segment of a circle.
        let dtheta = @library.Angle::rad(
          2.0 * @math.PI / num_conic_segments.to_double(),
        )
        let angle_add = (a : @library.Angle, b : @library.Angle) => {
          @library.Angle::raw(a.to_raw() + b.to_raw())
        }
        let angle_neg = (a : @library.Angle) => @library.Angle::raw(-a.to_raw())
        for i in 0..<num_conic_segments {
          // Negate the angle for clockwise gradient rotation.
          let theta1 = angle_neg(
            correct_aspect_ratio(
              angle_add(conic.angle, dtheta.times(i.to_double())),
              inverse_ratio,
            ),
          )
          let theta2 = angle_neg(
            correct_aspect_ratio(
              angle_add(conic.angle, dtheta.times((i + 1).to_double())),
              inverse_ratio,
            ),
          )

          // Create the path for the segment.
          let builder = SvgPathBuilder::empty()
          builder.move_to(correct_tiling_pos(center.x, center.y))
          builder.line_to(
            correct_tiling_pos(
              @library.Ratio::new(-2.0 * theta1.cos()) + center.x,
              @library.Ratio::new(2.0 * theta1.sin()) + center.y,
            ),
          )
          builder.arc(
            @library.Axes::splat(@library.Abs::pt(1.0)),
            @library.Angle::zero(),
            0,
            1,
            correct_tiling_pos(
              @library.Ratio::new(-2.0 * theta2.cos()) + center.x,
              @library.Ratio::new(2.0 * theta2.sin()) + center.y,
            ),
          )
          builder.close()
          let t1 = i.to_double() / num_conic_segments.to_double()
          let t2 = (i + 1).to_double() / num_conic_segments.to_double()
          let subgradient : SVGSubGradient = {
            center: conic.center,
            t0: theta1,
            t1: theta2,
            c0: gradient.sample(Ratio(@library.Ratio::new(t1))),
            c1: gradient.sample(Ratio(@library.Ratio::new(t2))),
          }
          let key = {
            let h = @library.SipHasher128::new()
            hash_ratio(h, subgradient.center.x)
            hash_ratio(h, subgradient.center.y)
            hash_angle(h, subgradient.t0)
            hash_angle(h, subgradient.t1)
            hash_color(h, subgradient.c0)
            hash_color(h, subgradient.c1)
            h.finish128()
          }
          let id = self.conic_subgradients.insert_with(key, () => subgradient)

          // Add the path to the pattern.
          pattern
          .elem("path")
          .attr_raw_bytes("d", builder.finsish_bytes()[:])
          .attr_url("fill", id)
          .attr_raw_bytes("stroke", b"none")
          .attr_raw_bytes("shape-rendering", b"optimizeSpeed")
          .end()
        }

        // We skip the default stop generation code.
        pattern.end()
        continue
      }
    }

    // Unwraps of to_space with this and the stops are safe since the stops
    // have been checked before to be compatible with the gradient.
    let gradient_space = gradient.space()
    let stops = gradient.stops_ref()
    for i in 0..<(stops.length() - 1) {
      let (start_c, start_t) = stops[i]
      let (end_c, end_t) = stops[i + 1]
      svg
      .elem("stop")
      .attr_str("offset", start_t.repr())
      .attr_color_hex("stop-color", to_space(start_c, gradient_space))
      .end()

      // Generate intermediate stops between the two stops. This is a
      // workaround for a bug in many readers: They tend to just ignore the
      // color space of the gradient.
      if end_t > start_t && gradient.anti_alias() {
        generate_intermediate_stops_for_rgb_interpolation(
          gradient,
          (start_c, start_t),
          (end_c, end_t),
          (c, t) => {
            let c = to_space(c, gradient.space())
            svg
            .elem("stop")
            .attr_str("offset", t.repr())
            .attr_color_hex("stop-color", c)
            .end()
          },
        )
      }
    }
    if stops.last() is Some((last_c, last_t)) {
      svg
      .elem("stop")
      .attr_str("offset", last_t.repr())
      .attr_color_hex("stop-color", to_space(last_c, gradient.space()))
      .end()
    }
    svg.end()
  }
  defs.end()
}

///|
/// `Color::to_space(..).unwrap()`.
fn to_space(
  color : @library.Color,
  space : @library.ColorSpace,
) -> @library.Color {
  color.to_space(space) catch {
    _ => abort("gradient stops are compatible with the gradient space")
  }
}

///|
/// Rust `f32::min` (IEEE `minNum`, matching `library/palette.mbt`).
fn f32_min_num(a : Float, b : Float) -> Float {
  if a.is_nan() {
    b
  } else if b.is_nan() {
    a
  } else if a < b {
    a
  } else {
    b
  }
}

///|
/// Palette's `f32` to `u8` stimulus conversion (`into_format`, matching
/// `library/color.mbt`).
fn f32_to_u8_stimulus(x : Float) -> Int32 {
  let max : Float = 255.0
  let scaled = f32_min_num(x * max, max)
  let c23 : UInt32 = 0x4b00_0000
  let f = scaled + Float::reinterpret_from_uint(c23)
  let bits = f.reinterpret_as_uint()
  let v = if bits < c23 { 0U } else { bits - c23 }
  (v & 0xff).reinterpret_as_int()
}

///|
fn write_hex_byte_lower(buf : @buffer.Buffer, v : Int32) -> Unit {
  let hi = (v >> 4) & 0xF
  let lo = v & 0xF
  buf.write_byte((if hi < 10 { 48 + hi } else { 87 + hi }).to_byte())
  buf.write_byte((if lo < 10 { 48 + lo } else { 87 + lo }).to_byte())
}

///|
/// Zero-allocation equivalent of `ProcessColor::to_hex()`.
fn write_process_color_hex(
  f : SvgFormatter,
  color : @library.ProcessColor,
) -> Unit {
  let c = color.to_rgb()
  let r = f32_to_u8_stimulus(c.red)
  let g = f32_to_u8_stimulus(c.green)
  let b = f32_to_u8_stimulus(c.blue)
  let a = f32_to_u8_stimulus(c.alpha)
  f.push_byte_raw(b'#')
  let buf = f.buf
  write_hex_byte_lower(buf, r)
  write_hex_byte_lower(buf, g)
  write_hex_byte_lower(buf, b)
  if a != 255 {
    write_hex_byte_lower(buf, a)
  }
}

///|
/// Upstream `Color::to_hex`, written directly into `f`.
fn write_color_hex(f : SvgFormatter, color : @library.Color) -> Unit {
  match color {
    Process(c) => write_process_color_hex(f, c)
    Spot(c) => write_process_color_hex(f, c.fallback())
  }
}

///|
/// Generates additional stops to replicate a gradient in rgb color space
/// interpolation by bisecting (upstream
/// `Gradient::generate_intermediate_stops_for_rgb_interpolation`).
fn generate_intermediate_stops_for_rgb_interpolation(
  gradient : @library.Gradient,
  first : (@library.Color, @library.Ratio),
  second : (@library.Color, @library.Ratio),
  yield_ : (@library.Color, @library.Ratio) -> Unit,
) -> Unit {
  let threshold : Float = 0.001
  let max_subdivisions : UInt64 = 64
  let t0 = first.1.get()
  let dt = second.1.get() - t0
  let mut prev_color = first.0
  let mut next_stop = second.1
  let mut next_color = second.0
  let mut n : UInt64 = 1 // number of subdivisions
  let mut i : UInt64 = 1 // next stop at this subdivision
  while true {
    let mut intermediate_stop = None
    // linear interpolation error at midpoint
    let euclidean_error = {
      let mid = @library.Ratio::new(
        t0 + dt * (i.to_double() - 0.5) / n.to_double(),
      )
      let exact = gradient.sample(Ratio(mid))
      let approx = @library.Color::mix_iter(
        [
          @library.WeightedColor::new(prev_color, 0.5),
          @library.WeightedColor::new(next_color, 0.5),
        ],
        Custom(Process(Srgb)),
      ) catch {
        _ => abort("mixing two colors in sRGB cannot fail")
      }
      let exact_color = premultiply(exact.to_rgb())
      let approx_color = premultiply(approx.to_rgb())
      let d0 = exact_color.0 - approx_color.0
      let d1 = exact_color.1 - approx_color.1
      let d2 = exact_color.2 - approx_color.2
      (d0 * d0 + d1 * d1 + d2 * d2).sqrt()
    }
    if n < max_subdivisions && euclidean_error > threshold {
      // deviation to large -> subdivide again
      n = n * 2
      i = 2 * i - 1
    } else if i >= n {
      // second stop reached -> done
      break
    } else {
      // intermediate stop found -> yield
      intermediate_stop = Some((next_color, next_stop))
      prev_color = next_color
      // next subdivision (largest possible)
      let shift = i.ctz()
      n = n >> shift
      i = i >> shift
      i = i + 1
    }
    next_stop = @library.Ratio::new(t0 + dt * i.to_double() / n.to_double())
    next_color = gradient.sample(Ratio(next_stop))
    if intermediate_stop is Some((c, t)) {
      yield_(c, t)
    }
  }
}

///|
/// The premultiplied color components of an RGB color (palette
/// `Alpha::premultiply`).
fn premultiply(c : @library.Rgb) -> (Float, Float, Float) {
  (c.red * c.alpha, c.green * c.alpha, c.blue * c.alpha)
}

///|
/// Write the sub-gradients that are used for conic gradients.
fn SVGRenderer::write_subgradients(self : SVGRenderer, svg : SvgElem) -> Unit {
  if self.conic_subgradients.is_empty() {
    return
  }
  let defs = svg.elem("defs")
  let kind = self.conic_subgradients.kind
  for hash, gradient in self.conic_subgradients.map {
    let id : DedupId = { kind, hash, }
    let x1 = 2.0 - gradient.t0.cos() + gradient.center.x.get()
    let y1 = gradient.t0.sin() + gradient.center.y.get()
    let x2 = 2.0 - gradient.t1.cos() + gradient.center.x.get()
    let y2 = gradient.t1.sin() + gradient.center.y.get()
    let elem = defs
      .elem("linearGradient")
      .attr_id("id", id)
      .attr_raw_bytes("gradientUnits", b"objectBoundingBox")
      .attr_num("x1", x1)
      .attr_num("y1", y1)
      .attr_num("x2", x2)
      .attr_num("y2", y2)
    elem
    .elem("stop")
    .attr_raw_bytes("offset", b"0%")
    .attr_color_hex("stop-color", gradient.c0)
    .end()
    elem
    .elem("stop")
    .attr_raw_bytes("offset", b"100%")
    .attr_color_hex("stop-color", gradient.c1)
    .end()
    elem.end()
  }
  defs.end()
}

///|
fn SVGRenderer::write_gradient_refs(self : SVGRenderer, svg : SvgElem) -> Unit {
  if self.gradient_refs.is_empty() {
    return
  }
  let defs = svg.elem("defs")
  let kind = self.gradient_refs.kind
  for hash, gradient_ref in self.gradient_refs.map {
    let id : DedupId = { kind, hash, }
    let (elem_name, transform_name) = match gradient_ref.kind {
      Linear => ("linearGradient", "gradientTransform")
      Radial => ("radialGradient", "gradientTransform")
      Conic => ("pattern", "patternTransform")
    }
    defs
    .elem(elem_name)
    .attr_transform(transform_name, gradient_ref.transform)
    .attr_id("id", id)
    // Writing the href attribute to the "reference" gradient.
    .attr_id_ref("href", gradient_ref.id)
    // Also writing the xlink:href attribute for compatibility.
    .attr_id_ref("xlink:href", gradient_ref.id)
    .end()
  }
  defs.end()
}

///|
/// Write the raw tilings (without transform) to the SVG file.
fn SVGRenderer::write_tilings(self : SVGRenderer, svg : SvgElem) -> Unit {
  if self.tilings.is_empty() {
    return
  }
  let defs = svg.elem("defs")
  let kind = self.tilings.kind
  for hash, tiling in self.tilings.map {
    let id : DedupId = { kind, hash, }
    let size = tiling.size.add_size(tiling.spacing)
    let pattern = defs
      .elem("pattern")
      .attr_id("id", id)
      .attr_num("width", size.x.to_pt())
      .attr_num("height", size.y.to_pt())
      .attr_raw_bytes("patternUnits", b"userSpaceOnUse")
      .attr_transform("patternTransform", tiling_transform(tiling))
      .attr_with("viewBox", attr => {
        attr.push_num4(0.0, 0.0, size.x.to_pt(), size.y.to_pt())
      })
    // Render the frame.
    let state = State::new(size)
    self.render_frame(pattern, state, tiling.frame)
    pattern.end()
  }
  defs.end()
}

///|
/// Writes the references to the deduplicated tilings for each usage site.
fn SVGRenderer::write_tiling_refs(self : SVGRenderer, svg : SvgElem) -> Unit {
  if self.tiling_refs.is_empty() {
    return
  }
  let defs = svg.elem("defs")
  let kind = self.tiling_refs.kind
  for hash, tiling_ref in self.tiling_refs.map {
    let id : DedupId = { kind, hash, }
    defs
    .elem("pattern")
    .attr_transform("patternTransform", tiling_ref.transform)
    .attr_id("id", id)
    // Writing the href attribute to the "reference" pattern.
    .attr_id_ref("href", tiling_ref.id)
    // Also writing the xlink:href attribute for compatibility.
    .attr_id_ref("xlink:href", tiling_ref.id)
    .end()
  }
  defs.end()
}

///|
/// A reference to a deduplicated tiling, with a transform matrix.
///
/// Allows tilings to be reused across multiple invocations, simply by
/// changing the transform matrix.
priv struct TilingRef {
  /// The ID of the deduplicated gradient
  id : DedupId
  /// The transform matrix to apply to the tiling.
  transform : @library.Transform
}

///|
/// A reference to a deduplicated gradient, with a transform matrix.
///
/// Allows gradients to be reused across multiple invocations, simply by
/// changing the transform matrix.
priv struct GradientRef {
  /// The ID of the deduplicated gradient
  id : DedupId
  /// The gradient kind (used to determine the SVG element to use) but
  /// without needing to clone the entire gradient.
  kind : GradientKind
  /// The transform matrix to apply to the gradient.
  transform : @library.Transform
}

///|
/// A subgradient for conic gradients.
priv struct SVGSubGradient {
  /// The center point of the gradient.
  center : @library.Axes[@library.Ratio]
  /// The start point of the subgradient.
  t0 : @library.Angle
  /// The end point of the subgradient.
  t1 : @library.Angle
  /// The color at the start point of the subgradient.
  c0 : @library.Color
  /// The color at the end point of the subgradient.
  c1 : @library.Color
}

///|
/// The kind of linear gradient.
priv enum GradientKind {
  /// A linear gradient.
  Linear
  /// A radial gradient.
  Radial
  /// A conic gradient.
  Conic
}

///|
fn GradientKind::from_gradient(value : @library.Gradient) -> GradientKind {
  match value {
    Linear(_) => Linear
    Radial(_) => Radial
    Conic(_) => Conic
  }
}

///|
fn write_color(f : SvgFormatter, color : @library.Color) -> Unit {
  match color.to_process() {
    Rgb(_) | Luma(_) | Cmyk(_) | Hsv(_) as c => write_process_color_hex(f, c)
    LinearRgb(rgb) => {
      f.push_bytes_raw(b"color(srgb-linear ")
      f.push_num3(
        round_f32(rgb.red, 5),
        round_f32(rgb.green, 5),
        round_f32(rgb.blue, 5),
      )
      if rgb.alpha != 1.0 {
        f.push_bytes_raw(b" / ")
        f.push_num(round_f32(rgb.alpha, 5))
      }
      f.push_byte_raw(b')')
    }
    Oklab(oklab) => {
      f.push_bytes_raw(b"oklab(")
      f.push_num(round_f32((100.0 : Float) * oklab.l, 3))
      f.push_bytes_raw(b"% ")
      f.push_num2(round_f32(oklab.a, 5), round_f32(oklab.b, 5))
      if oklab.alpha != 1.0 {
        f.push_bytes_raw(b" / ")
        f.push_num(round_f32(oklab.alpha, 5))
      }
      f.push_byte_raw(b')')
    }
    Oklch(oklch) => {
      f.push_bytes_raw(b"oklch(")
      f.push_num(round_f32((100.0 : Float) * oklch.l, 3))
      f.push_bytes_raw(b"% ")
      f.push_num(round_f32(oklch.chroma, 5))
      f.push_byte_raw(b' ')
      f.push_num(round_f32(into_degrees(oklch.hue), 5))
      if oklch.alpha != 1.0 {
        f.push_bytes_raw(b" / ")
        f.push_num(round_f32(oklch.alpha, 5))
      }
      f.push_byte_raw(b')')
    }
    Hsl(hsl) => {
      if hsl.alpha != 1.0 {
        f.push_bytes_raw(b"hsla(")
      } else {
        f.push_bytes_raw(b"hsl(")
      }
      f.push_num(round_f32(into_degrees(hsl.hue), 3))
      f.push_bytes_raw(b"deg ")
      f.push_num(round_f32((100.0 : Float) * hsl.saturation, 3))
      f.push_bytes_raw(b"% ")
      f.push_num(round_f32((100.0 : Float) * hsl.lightness, 3))
      if hsl.alpha != 1.0 {
        f.push_bytes_raw(b" / ")
        f.push_num(round_f32(hsl.alpha, 5))
      }
      f.push_byte_raw(b')')
    }
  }
}

///|
pub impl SvgDisplay for @library.Color with fn fmt(self, f) {
  write_color(f, self)
}

///|
/// Palette's `RgbHue::into_degrees`: the hue normalized to `(-180, 180]`.
fn into_degrees(x : Float) -> Float {
  let ceil = ((x + 180.0) / 360.0 - 1.0).to_double().ceil()
  x - Float::from_double(ceil) * 360.0
}

///|
/// Upstream `round::<DIGITS>`.
fn round_f32(num : Float, digits : Int32) -> Double {
  let factor = @library.exp10(digits)
  @library.rust_round(num.to_double() * factor) / factor
}

///|
/// Maps a coordinate in a unit size square to a coordinate in the tiling.
fn correct_tiling_pos(x : @library.Ratio, y : @library.Ratio) -> @library.Point {
  (
    { x: @library.Abs::pt(x.get() + 0.5), y: @library.Abs::pt(y.get() + 0.5), } :
    @library.Point).times(0.5)
}
