///|
/// Horizontal edges have no winding. All other edges run top to bottom;
/// delta retains their original direction (or toggles parity for EvenOdd).
priv struct MapEdge {
  layer : Int32
  delta : Int32
  top : Double
  bottom : Double
  x0 : Double
  x1 : Double
}

///|
/// The page is the outermost clip, even without a clipping group. A hollow
/// outline can surround the entire page without painting anything on it.
fn page_clip(width : Double, height : Double) -> Array[MapEdge] {
  [
    { layer: 0, delta: -1, top: 0.0, bottom: height, x0: 0.0, x1: 0.0, },
    { layer: 0, delta: 1, top: 0.0, bottom: height, x0: width, x1: width, },
  ]
}

///|
fn MapEdge::x(self : MapEdge, y : Double) -> Double {
  self.x0 + (self.x1 - self.x0) * ((y - self.top) / (self.bottom - self.top))
}

///|
fn map_edges(
  path : @tiny_skia_path.Path,
  layer : Int32,
  rule : @library.FillRule,
) -> Array[MapEdge] {
  let edges = []
  fn line(a : @tiny_skia_path.Point, b : @tiny_skia_path.Point) -> Unit {
    if a.y == b.y {
      return
    }
    let (p, q) = if a.y < b.y { (a, b) } else { (b, a) }
    edges.push({
      layer,
      delta: if rule is EvenOdd {
        0
      } else if a.y < b.y {
        1
      } else {
        -1
      },
      top: p.y.to_double(),
      bottom: q.y.to_double(),
      x0: p.x.to_double(),
      x1: q.x.to_double(),
    })
  }
  // Subdivide in output points so scaling a group does not magnify the tolerance.
  fn cubic(
    a : @tiny_skia_path.Point,
    b : @tiny_skia_path.Point,
    c : @tiny_skia_path.Point,
    d : @tiny_skia_path.Point,
    depth : Int32,
  ) -> Unit {
    if depth == 0 ||
      ((a - b + (c - b)).length() <= 0.01 && (b - c + (d - c)).length() <= 0.01) {
      line(a, d)
      return
    }
    let ab = (a + b).scale(0.5)
    let bc = (b + c).scale(0.5)
    let cd = (c + d).scale(0.5)
    let l = (ab + bc).scale(0.5)
    let r = (bc + cd).scale(0.5)
    let m = (l + r).scale(0.5)
    cubic(a, ab, l, m, depth - 1)
    cubic(m, r, cd, d, depth - 1)
  }
  let mut start = @tiny_skia_path.Point::zero()
  let mut prev = start
  for seg in path.segments().iter() {
    match seg {
      MoveTo(p) => {
        line(prev, start)
        start = p
        prev = p
      }
      LineTo(p) => {
        line(prev, p)
        prev = p
      }
      QuadTo(a, p) => {
        cubic(
          prev,
          prev + (a - prev).scale(2.0 / 3.0),
          p + (a - p).scale(2.0 / 3.0),
          p,
          14,
        )
        prev = p
      }
      CubicTo(a, b, p) => {
        cubic(prev, a, b, p, 14)
        prev = p
      }
      Close => {
        line(prev, start)
        prev = start
      }
    }
  }
  line(prev, start)
  edges
}

///|
fn map_bounds(
  path : @tiny_skia_path.Path,
  rule : @library.FillRule,
  clips : Array[Array[MapEdge]],
) -> @export.Rect? {
  guard path.compute_tight_bounds() is Some(r) && !r.is_empty() else {
    return None
  }
  if clips is [[_, { x0: width, bottom: height, .. }]] &&
    r.left() >= 0.0 &&
    r.top() >= 0.0 &&
    r.right().to_double() <= width &&
    r.bottom().to_double() <= height {
    return @export.Rect::from_ltrb(
      r.left().to_double(),
      r.top().to_double(),
      r.right().to_double(),
      r.bottom().to_double(),
    )
  }
  let edges = map_edges(path, clips.length(), rule)
  for clip in clips {
    for edge in clip {
      if edge.top < r.bottom().to_double() && edge.bottom > r.top().to_double() {
        edges.push(edge)
      }
    }
  }
  edges.sort_by((a, b) => a.top.compare(b.top))
  let mut result : @export.Rect? = None
  let mut active : Array[MapEdge] = []
  let mut i = 0
  let mut y = r.top().to_double()
  while y < r.bottom().to_double() {
    active = active.filter(e => e.bottom > y)
    while i < edges.length() && edges[i].top <= y {
      active.push(edges[i])
      i += 1
    }
    let mut end = r.bottom().to_double()
    if i < edges.length() {
      end = Double::min(end, edges[i].top)
    }
    for e in active {
      end = Double::min(end, e.bottom)
    }
    // Between consecutive vertices and crossings, edge order is constant.
    // Every visible interval therefore sweeps out a trapezoid.
    if active.length() >= 2 * (clips.length() + 1) {
      let cuts = [y, end]
      // Each inversion between the two orders is one crossing. Avoid
      // testing all pairs of disjoint edges (e.g. a long dashed line).
      active.sort_by((a, b) => a.x(y).compare(b.x(y)))
      for index in 1..<active.length() {
        let a = active[index]
        let mut j = index
        while j > 0 && active[j - 1].x(end) > a.x(end) {
          let b = active[j - 1]
          let u = a.x(y) - b.x(y)
          let v = a.x(end) - b.x(end)
          if u > 0.0 {
            cuts.push(y + (end - y) * (u / (u - v)))
          }
          active[j] = b
          j -= 1
        }
        active[j] = a
      }
      cuts.sort()
      for k in 1..<cuts.length() {
        let top = cuts[k - 1]
        let bottom = cuts[k]
        guard top < bottom else { continue }
        let mid = (top + bottom) / 2.0
        active.sort_by((a, b) => a.x(mid).compare(b.x(mid)))
        let winding = Array::make(clips.length() + 1, 0)
        let mut inside = 0
        for index, edge in active {
          let before = winding[edge.layer]
          let after = if edge.delta == 0 {
            1 - before
          } else {
            before + edge.delta
          }
          winding[edge.layer] = after
          if before == 0 {
            inside += 1
          }
          if after == 0 {
            inside -= 1
          }
          guard inside == winding.length() && index + 1 < active.length() else {
            continue
          }
          let right = active[index + 1]
          guard edge.x(mid) < right.x(mid) else { continue }
          let bounds : @export.Rect = {
            left: Double::min(edge.x(top), edge.x(bottom)),
            right: Double::max(right.x(top), right.x(bottom)),
            top,
            bottom,
          }
          result = Some(
            match result {
              None => bounds
              Some(r) => r.union(bounds)
            },
          )
        }
      }
    }
    y = end
  }
  result
}
