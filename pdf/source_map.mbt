///|
fn collect_frame(
  map : @mapping.Collector,
  page : @sourcemap.PageBuilder,
  frame : @library.Frame,
  parent : @library.Transform,
  clips : Array[Array[MapEdge]],
) -> Unit {
  for entry in frame.items() {
    let (pos, item) = entry
    let ts = parent.pre_concat(@library.Transform::translate(pos.x, pos.y))
    match item {
      Group(group) => {
        let ts = ts.pre_concat(group.transform)
        let clip = group.clip.bind(p => convert_geometry(Curve(p)))
        if clip is Some(path) {
          guard map_path(path).bind(p => p.transform(map_transform(ts)))
            is Some(path) else {
            continue
          }
          clips.push(map_edges(path, clips.length(), NonZero))
        }
        collect_frame(map, page, group.frame, ts, clips)
        if clip is Some(_) {
          ignore(clips.pop())
        }
      }
      Text(text) =>
        if clips.length() == 1 && ts.kx.get() == 0.0 && ts.ky.get() == 0.0 {
          map.add_text(page, text, ts)
        } else {
          map.add_text(page, text, ts, project=rect => {
            map_rect(rect, ts, clips).map(r => {
              @library.Rect::new(
                @library.Point::new(
                  @library.Abs::pt(r.left),
                  @library.Abs::pt(r.top),
                ),
                @library.Point::new(
                  @library.Abs::pt(r.right),
                  @library.Abs::pt(r.bottom),
                ),
              )
            })
          })
        }
      Image(_, size, span) => {
        let rect = @library.Rect::from_pos_size(@library.Point::zero(), size)
        if map_rect(rect, ts, clips) is Some(r) {
          map.add_box(page, span, (r.left, r.top, r.right, r.bottom))
        }
      }
      Shape(shape, span) =>
        if map_shape(shape, map_transform(ts), clips) is Some(r) {
          map.add_box(page, span, (r.left, r.top, r.right, r.bottom))
        }
      Link(_, _) | Tag(_) | Mark(_) => ()
    }
  }
}

///|
fn map_transform(ts : @library.Transform) -> @tiny_skia_path.Transform {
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
fn map_rect(
  rect : @library.Rect,
  ts : @library.Transform,
  clips : Array[Array[MapEdge]],
) -> @export.Rect? {
  let f = Float::from_double
  guard @tiny_skia_path.Rect::from_ltrb(
      f(rect.min.x.to_pt()),
      f(rect.min.y.to_pt()),
      f(rect.max.x.to_pt()),
      f(rect.max.y.to_pt()),
    )
    is Some(rect) else {
    return None
  }
  guard @tiny_skia_path.PathBuilder::from_rect(rect).transform(
      map_transform(ts),
    )
    is Some(path) else {
    return None
  }
  map_bounds(path, NonZero, clips)
}

///|
fn map_path(path : @export.Path) -> @tiny_skia_path.Path? {
  let builder = @tiny_skia_path.PathBuilder::new()
  let f = Float::from_double
  for segment in path.segments {
    match segment {
      MoveTo(p) => builder.move_to(f(p.x), f(p.y))
      LineTo(p) => builder.line_to(f(p.x), f(p.y))
      QuadTo(a, b) => builder.quad_to(f(a.x), f(a.y), f(b.x), f(b.y))
      CubicTo(a, b, c) =>
        builder.cubic_to(f(a.x), f(a.y), f(b.x), f(b.y), f(c.x), f(c.y))
      Close => builder.close()
    }
  }
  builder.finish()
}

///|
fn map_shape(
  shape : @library.Shape,
  ts : @tiny_skia_path.Transform,
  clips : Array[Array[MapEdge]],
) -> @export.Rect? {
  let stroke = painted_stroke(shape)
  guard stroke is Some(_) || shape.fill is Some(_) else { return None }
  guard convert_geometry(shape.geometry).bind(map_path) is Some(path) else {
    return None
  }
  let fill = if shape.fill is Some(_) && !(shape.geometry is Line(_)) {
    path.transform(ts).bind(p => map_bounds(p, shape.fill_rule, clips))
  } else {
    None
  }
  guard stroke is Some(stroke) else { return fill }
  // Stroke in user space: an anisotropic transform acts on the caps and joins too.
  let scale = @tiny_skia_path.PathStroker::compute_resolution_scale(ts)
  let path = if stroke.dash is Some(dash) && !dash.array.is_empty() {
    let lengths = dash.array.map(d => Float::from_double(d.to_pt()))
    if lengths.length() % 2 == 1 {
      lengths.append(lengths.copy())
    }
    if @tiny_skia_path.StrokeDash::new(
        lengths,
        Float::from_double(dash.phase.to_pt()),
      )
      is Some(pattern) {
      guard path.dash(pattern, scale) is Some(dashed) else { return fill }
      dashed
    } else {
      path
    }
  } else {
    path
  }
  let style : @tiny_skia_path.Stroke = {
    width: Float::from_double(stroke.thickness.to_pt()),
    miter_limit: Float::from_double(stroke.miter_limit.get()),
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
  guard path
    .stroke(style, scale)
    .bind(p => p.transform(ts))
    .bind(p => map_bounds(p, NonZero, clips))
    is Some(bounds) else {
    return fill
  }
  match fill {
    Some(fill) => Some(fill.union(bounds))
    None => Some(bounds)
  }
}
