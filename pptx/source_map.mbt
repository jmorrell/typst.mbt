///|
/// DrawingML flips the local axes before rotating about the placement centre.
fn Placement::to_slide(self : Placement) -> Affine {
  let angle = self.rotation * @math.PI / 180.0
  let (cos, sin) = (@math.cos(angle), @math.sin(angle))
  let (x, y) = (pt_of(self.w) / 2.0, pt_of(self.h) / 2.0)
  let (a, b) = if self.flip_h { (-cos, -sin) } else { (cos, sin) }
  let (c, d) = if self.flip_v { (sin, -cos) } else { (-sin, cos) }
  {
    a,
    b,
    c,
    d,
    e: pt_of(self.x) + x - a * x - c * y,
    f: pt_of(self.y) + y - b * x - d * y,
  }
}

///|
fn GeomPlan::map_regions(
  self : GeomPlan,
  map : @mapping.Collector,
  page : @sourcemap.PageBuilder,
) -> Unit {
  let span = self.origin.0
  guard self.stroke is Some(stroke) && stroke.width > 0L else {
    if self.fill is Some(_) {
      map.add_box(page, span, self.at.bounds())
    }
    return
  }
  let outline = self.outline.0.unwrap_or(span).or(span)
  let half = pt_of(stroke.width) / 2.0
  let (w, h) = (pt_of(self.at.w), pt_of(self.at.h))
  let ts = self.at.to_slide()
  let separate = self.fill is None || span != outline
  if separate && self.fill is Some(_) {
    map.add_box(page, span, self.at.bounds())
  }
  match self.kind {
    RectGeom => {
      // A merged border must not swallow the fill's entire hit area. Keep
      // side boxes separate, including the joins at their ends.
      let miter = stroke.join is Miter && stroke.miter_limit >= 2.0.sqrt()
      let end = if miter { half } else { 0.0 }
      if !separate && (miter || ts.axis_aligned()) {
        map.add_box(page, span, ts.map_box((-half, -half, w + half, h + half)))
        return
      }
      if !separate {
        map.add_box(page, span, self.at.bounds())
      }
      // Each half of a turned side stays on one side of at least one
      // slide axis through the centre. The whole side's box need not.
      fn sides(length : Double, across : Double, vertical : Bool) -> Unit {
        let cuts = if ts.axis_aligned() {
          [-end, length + end]
        } else {
          [-end, length / 2.0, length + end]
        }
        for pos in [0.0, across] {
          for i in 1..<cuts.length() {
            let (l, r) = (cuts[i - 1], cuts[i])
            let bounds = if vertical {
              (pos - half, l, pos + half, r)
            } else {
              (l, pos - half, r, pos + half)
            }
            map.add_box(page, outline, ts.map_box(bounds))
          }
        }
      }
      sides(w, h, false)
      sides(h, w, true)
      if stroke.join is Round {
        for x in [0.0, w] {
          for y in [0.0, h] {
            let (cx, cy) = ts.apply(x, y)
            map.add_box(
              page,
              outline,
              (cx - half, cy - half, cx + half, cy + half),
            )
          }
        }
      }
    }
    // `place` lowers a sheared rectangle to a closed four-edge freeform.
    // Use its rounded EMU vertices rather than the original frame transform.
    CustomGeom(
      [MoveOp(ax, ay), LineOp(bx, by), LineOp(cx, cy), LineOp(dx, dy), CloseOp],
    ) if separate => {
      let vertex = (x : Int64, y : Int64) => ts.apply(pt_of(x), pt_of(y))
      let corners = [
        vertex(ax, ay),
        vertex(bx, by),
        vertex(cx, cy),
        vertex(dx, dy),
      ]
      let (mx, my) = ts.apply(w / 2.0, h / 2.0)
      for i, (x, y) in corners {
        let (u, v) = corners[(i + 1) % 4]
        let (px, py) = corners[(i + 3) % 4]
        let len = @math.hypot(u - x, v - y)
        guard len > 0.0 else { continue }
        let (tx, ty) = ((u - x) / len, (v - y) / len)
        let (nx, ny) = (ty.abs() * half, tx.abs() * half)
        fn side(a : Double, b : Double) -> Unit {
          let (x0, y0) = (x + a * tx, y + a * ty)
          let (x1, y1) = (x + b * tx, y + b * ty)
          map.add_box(
            page,
            outline,
            (
              Double::min(x0, x1) - nx,
              Double::min(y0, y1) - ny,
              Double::max(x0, x1) + nx,
              Double::max(y0, y1) + ny,
            ),
          )
        }
        // The centre's projection need not bisect a sheared side.
        let cut = (mx - x) * tx + (my - y) * ty
        if cut > 0.0 && cut < len && tx != 0.0 && ty != 0.0 {
          side(0.0, cut)
          side(cut, len)
        } else {
          side(0.0, len)
        }
        let prev = @math.hypot(x - px, y - py)
        guard prev > 0.0 else { continue }
        let (sx, sy) = ((x - px) / prev, (y - py) / prev)
        let sign = if sx * ty - sy * tx > 0.0 { half } else { -half }
        if stroke.join is Round {
          map.add_box(page, outline, (x - half, y - half, x + half, y + half))
          continue
        }
        let a = point(sign * sy, -sign * sx)
        let b = point(sign * ty, -sign * tx)
        // Intersect the two outward offsets. Beyond the miter limit the
        // bevel only needs the vertex and the two ends of the offsets.
        let denom = 1.0 + sx * tx + sy * ty
        let tip = if stroke.join is Miter &&
          denom > 0.0 &&
          2.0 <= denom * stroke.miter_limit * stroke.miter_limit {
          (a + b).div_by(denom)
        } else {
          @library.Point::zero()
        }
        let origin = point(x, y)
        let min = origin + @library.Point::zero().min(a).min(b).min(tip)
        let max = origin + @library.Point::zero().max(a).max(b).max(tip)
        map.add_box(
          page,
          outline,
          (min.x.to_pt(), min.y.to_pt(), max.x.to_pt(), max.y.to_pt()),
        )
      }
    }
    LineGeom | CustomGeom(_) => {
      let path = @tiny_skia_path.PathBuilder::new()
      let f = (value : Int64) => Float::from_double(pt_of(value))
      if self.kind is CustomGeom(ops) {
        for op in ops {
          match op {
            MoveOp(x, y) => path.move_to(f(x), f(y))
            LineOp(x, y) => path.line_to(f(x), f(y))
            CubicOp(a, b, c, d, x, y) =>
              path.cubic_to(f(a), f(b), f(c), f(d), f(x), f(y))
            CloseOp => path.close()
          }
        }
      } else {
        path.move_to(0.0, 0.0)
        path.line_to(f(self.at.w), f(self.at.h))
      }
      guard path.finish() is Some(path) else { return }
      let style : @tiny_skia_path.Stroke = {
        width: f(stroke.width),
        miter_limit: Float::from_double(stroke.miter_limit),
        line_cap: match stroke.cap {
          Butt => Butt
          Round => Round
          Square => Square
        },
        line_join: match stroke.join {
          Miter => Miter
          Round => Round
          Bevel => Bevel
        },
        dash: None,
      }
      let float = Float::from_double
      let turn = @tiny_skia_path.Transform::from_row(
        float(ts.a),
        float(ts.b),
        float(ts.c),
        float(ts.d),
        0.0,
        0.0,
      )
      guard path
        .stroke(style, 1.0)
        .bind(p => p.transform(turn))
        .bind(p => p.compute_tight_bounds())
        is Some(r) else {
        if !separate {
          map.add_box(page, span, self.at.bounds())
        }
        return
      }
      map.add_box(
        page,
        outline,
        (
          ts.e + r.left().to_double(),
          ts.f + r.top().to_double(),
          ts.e + r.right().to_double(),
          ts.f + r.bottom().to_double(),
        ),
      )
    }
    RoundRectGeom(_) | EllipseGeom =>
      map.add_box(page, outline, self.at.bounds(pad=half))
  }
}
