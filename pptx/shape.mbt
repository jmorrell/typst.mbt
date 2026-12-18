// Shapes: the rectangles, ellipses, lines and paths on a page (plan §3.4),
// and the text that goes inside them.

///|
/// A shape on a slide.
#derive(Eq)
priv struct GeomPlan {
  kind : GeomKind
  origin : Origin[@syntax.Span]
  /// A stroke merged from a separate drawing of the same outline.
  outline : Origin[@syntax.Span?]
  at : Placement
  fill : FillPlan?
  stroke : StrokePlan?
  /// The drawing order of the shape's first item.
  order : Int32
  /// Whether the shape is the page's background or watermark, which holds
  /// no text.
  backdrop : Bool
  /// Where clicking the shape goes.
  link : LinkPlan?
  /// The text inside the shape: a block's fill or stroke and its text are
  /// one shape, as a person would draw it.
  text : Seat?
}

///|
/// Text in a shape, and its distances from the shape's edges, in EMU.
#derive(Eq)
priv struct Seat {
  text : TextBoxPlan
  left : Int64
  top : Int64
  right : Int64
  bottom : Int64
}

///|
/// The shapes on a page, in drawing order.
///
/// Decorations are properties of the text, and an equation's lines are
/// PowerPoint's equation's, or `num/den` in the runs of one kept as text.
/// A table's lines and fills are here too, until `plan_tables` takes those
/// its cells draw.
fn plan_shapes(
  page : PageModel,
  fit : PageFit,
  warnings : Warnings,
) -> Array[GeomPlan] {
  let shapes = []
  let within = { deco: Decorations::none(), backdrop: false, link: None, }
  collect_shapes(page.root, within, page.links, fit, warnings, shapes)
  merge_outlines(shapes)
}

///|
fn collect_shapes(
  block : Block,
  within : Within,
  links : Links,
  fit : PageFit,
  warnings : Warnings,
  out : Array[GeomPlan],
) -> Unit {
  for i, child in block.children {
    match child {
      // Only an equation's numbers hold shapes of their own.
      Sub({ kind: Equation(_), .. } as equation) => {
        let within = within.enter(equation, links)
        for number in equation.numbers() {
          collect_shapes(
            number,
            within.enter(number, links),
            links,
            fit,
            warnings,
            out,
          )
        }
      }
      Sub(sub) => {
        let within = within.enter(sub, links)
        collect_shapes(sub, within, links, fit, warnings, out)
      }
      Leaf({ item: Shape(_, _), .. }) if within.deco.draws_at(
          block.children,
          i,
          fit~,
        ) => ()
      Leaf({ item: Shape(shape, span), pos, region, order, }) => {
        let span = if span.is_detached() { block.span() } else { span }
        // Layout draws a table's sides as lines and its fills as cells'
        // rectangles, however thin (`plan_tables` takes them).
        if plan_shape(
            shape,
            Affine::of_item(region, pos, fit),
            order,
            span,
            warnings,
            rules=!(block.kind is Table),
          )
          is Some(plan) {
          let plan = { ..plan, backdrop: within.backdrop, link: within.link, }
          if plan.at.outside_clips(region, fit) {
            warnings.once(
              span,
              "PowerPoint does not clip shapes",
              hint="a shape that reaches past the frame that clips it is drawn whole",
            )
          }
          out.push(plan)
        }
      }
      Leaf(_) => ()
    }
  }
}

///|
/// What the blocks around a shape or picture make of it.
priv struct Within {
  deco : Decorations
  /// Whether it is in the page's background or watermark.
  backdrop : Bool
  /// The innermost link it is in.
  link : LinkPlan?
}

///|
fn Within::enter(self : Within, block : Block, links : Links) -> Within {
  {
    deco: self.deco.within(block.kind),
    backdrop: self.backdrop || block.kind is Artifact(Background | Watermark),
    link: links.within(block, self.link),
  }
}

///|
/// The box around the turned shape, in points on the slide.
fn Placement::bounds(
  self : Placement,
  pad~ : Double = 0.0,
) -> (Double, Double, Double, Double) {
  let w = self.w.to_double() / emu_per_pt
  let h = self.h.to_double() / emu_per_pt
  let angle = self.rotation * @math.PI / 180.0
  let (c, s) = (@math.cos(angle).abs(), @math.sin(angle).abs())
  let (half_w, half_h) = ((w * c + h * s) / 2.0, (w * s + h * c) / 2.0)
  let cx = self.x.to_double() / emu_per_pt + w / 2.0
  let cy = self.y.to_double() / emu_per_pt + h / 2.0
  (cx - half_w - pad, cy - half_h - pad, cx + half_w + pad, cy + half_h + pad)
}

///|
/// Whether a shape reaches past the box of a clip around it.
fn Placement::outside_clips(
  self : Placement,
  region : Region,
  fit : PageFit,
) -> Bool {
  let (left, top, right, bottom) = self.bounds()
  let tol = 0.5
  let mut next = Some(region)
  while next is Some(r) {
    next = r.parent
    guard r.clip is Some(clip) else { continue }
    let (x0, y0, x1, y1) = Affine::of_item(r, @library.Point::zero(), fit).bounds(
      clip.items(),
    )
    if left < x0 - tol ||
      right > x1 + tol ||
      top < y0 - tol ||
      bottom > y1 + tol {
      return true
    }
  }
  false
}

///|
/// A Typst shape on the slide; `None` when it draws nothing.
fn plan_shape(
  shape : @library.Shape,
  map : Affine,
  order : Int32,
  span : @syntax.Span,
  warnings : Warnings,
  rules~ : Bool = true,
) -> GeomPlan? {
  let outline = outline_of(shape.geometry)
  // A line has no inside to fill, and is as thick as the map makes it
  // across the line.
  let (fill, scale) = match outline {
    Segment(x0, y0, x1, y1) => {
      let (dx, dy) = (x1 - x0, y1 - y0)
      let along = @math.hypot(map.a * dx + map.c * dy, map.b * dx + map.d * dy)
      let det = (map.a * map.d - map.b * map.c).abs()
      let length = @math.hypot(dx, dy)
      (None, if along > 0.0 { det * length / along } else { map.scale() })
    }
    _ =>
      (
        shape.fill.bind(paint => plan_paint(paint, span, warnings, what="shape")),
        map.scale(),
      )
  }
  let stroke = shape.stroke.bind(stroke => {
    plan_stroke(stroke, scale, span, warnings)
  })
  guard fill is Some(_) || stroke is Some(_) else { return None }
  let (kind, at) = place(outline, map)
  // A shape with no extent draws only what its stroke's caps draw: a line
  // of no length is a dot with round caps and a square with square ones.
  if at.w == 0L && at.h == 0L {
    guard stroke is Some(stroke) && stroke.width > 0L else { return None }
    let kind = match stroke.cap {
      Butt => return None
      Round => EllipseGeom
      Square => RectGeom
    }
    let half = stroke.width / 2L
    return Some({
      kind,
      origin: Origin(span),
      outline: Origin(None),
      at: {
        ..at,
        x: at.x - half,
        y: at.y - half,
        w: stroke.width,
        h: stroke.width,
      },
      fill: Some(stroke.paint),
      stroke: None,
      order,
      backdrop: false,
      link: None,
      text: None,
    })
  }
  let plan = {
    kind,
    origin: Origin(span),
    outline: Origin(None),
    at,
    fill,
    stroke,
    order,
    backdrop: false,
    link: None,
    text: None,
  }
  Some(if rules { as_rule(plan) } else { plan })
}

///|
/// The thickest rule that is drawn as a line: a filled bar no thicker than
/// this and at least four times as long is a line, as a person draws a
/// border or a rule (layout fills one side of a stroke).
let rule_thickness : Int64 = 4L * 12700L

///|
fn as_rule(shape : GeomPlan) -> GeomPlan {
  let { w, h, .. } = shape.at
  guard shape.kind is RectGeom &&
    shape.stroke is None &&
    shape.fill is Some(paint) &&
    shape.at.rotation == 0.0 &&
    !shape.at.flip_h &&
    @cmp.maximum(w, h) > 0L &&
    @cmp.minimum(w, h) <= rule_thickness &&
    @cmp.maximum(w, h) >= 4L * @cmp.minimum(w, h) else {
    return shape
  }
  let at = if w >= h {
    { ..shape.at, y: shape.at.y + h / 2L, h: 0L, }
  } else {
    { ..shape.at, x: shape.at.x + w / 2L, w: 0L, }
  }
  {
    ..shape,
    kind: LineGeom,
    at,
    fill: None,
    stroke: Some({
      paint,
      width: @cmp.minimum(w, h),
      cap: Butt,
      join: Miter,
      miter_limit: 4.0,
      dash: None,
    }),
  }
}

///|
/// Merge a fill and the stroke that layout draws right after it along the
/// same outline (a rounded rectangle with a stroke) into one shape.
fn merge_outlines(shapes : Array[GeomPlan]) -> Array[GeomPlan] {
  let out : Array[GeomPlan] = []
  for shape in shapes {
    match out.last() {
      Some(prev) if prev.order + 1 == shape.order &&
        prev.stroke is None &&
        shape.fill is None &&
        prev.kind == shape.kind &&
        prev.at.same(shape.at) =>
        out[out.length() - 1] = {
          ..prev,
          stroke: shape.stroke,
          outline: Origin(Some(shape.origin.0)),
        }
      _ => out.push(shape)
    }
  }
  out
}

///|
/// Whether two placements are the same, up to rounding.
fn Placement::same(self : Placement, other : Placement) -> Bool {
  let close = (a : Int64, b : Int64) => (a - b).abs() <= 127L
  close(self.x, other.x) &&
  close(self.y, other.y) &&
  close(self.w, other.w) &&
  close(self.h, other.h) &&
  (self.rotation - other.rotation).abs() <= 1.0e-6 &&
  self.flip_h == other.flip_h &&
  self.flip_v == other.flip_v
}

///|
/// The shape a paragraph is drawn on, an index into `shapes`: the last
/// drawn before it whose box holds each of its items, turned as the text
/// is. The page's background holds no text.
fn surface(unit : TextUnit, shapes : Array[GeomPlan], above : Int32) -> Int32? {
  surface_of(unit.items, shapes, above)
}

///|
///
/// Only shapes drawn after `above` count: the text of a cell of
/// PowerPoint's table is on the table, not on what is under the table.
fn surface_of(
  items : Array[Item],
  shapes : Array[GeomPlan],
  above : Int32,
) -> Int32? {
  let first = Drawn::of(items).first
  let mut found = None
  for k, shape in shapes {
    if shape.order < first &&
      shape.order > above &&
      !shape.backdrop &&
      shape.kind is (RectGeom | RoundRectGeom(_) | EllipseGeom | CustomGeom(_)) &&
      items.iter().all(item => shape.at.holds_item(item)) {
      found = Some(k)
    }
  }
  found
}

///|
/// Split text that no paragraph holds where its lines go from one shape to
/// another: the text of two rectangles one after the other, whose content
/// has no paragraph of its own, is two texts. The lines of a paragraph stay
/// together, whatever is drawn under some of them.
fn split_at_surfaces(
  unit : TextUnit,
  shapes : Array[GeomPlan],
  above : Int32,
) -> Array[TextUnit] {
  guard unit.par is None && unit.lines.length() > 1 else { return [unit] }
  let surfaces = unit.lines.map(line => surface_of(line.items, shapes, above))
  let pieces = [[unit.lines[0]]]
  for i in 1..<unit.lines.length() {
    if surfaces[i] != surfaces[i - 1] {
      pieces.push([unit.lines[i]])
    } else {
      pieces[pieces.length() - 1].push(unit.lines[i])
    }
  }
  guard pieces.length() > 1 else { return [unit] }
  pieces.map(lines => {
    let items = []
    for line in lines {
      items.append(line.logical)
    }
    // A piece's last line has no next line in it.
    lines[lines.length() - 1].gap = None
    { ..unit, items, lines, }
  })
}

///|
/// Whether an item's glyphs, roughly, are in the box of a shape.
fn Placement::holds_item(self : Placement, item : Item) -> Bool {
  let (c, s) = (@math.cos(item.angle), @math.sin(item.angle))
  let slide = (bx : Double, by : Double) => (c * bx - s * by, s * bx + c * by)
  let top = item.y - 0.7 * item.size
  let bottom = item.y + 0.2 * item.size
  [
    slide(item.x, top),
    slide(item.x + item.width, top),
    slide(item.x, bottom),
    slide(item.x + item.width, bottom),
  ]
  .iter()
  .all(p => self.contains(p.0, p.1))
}

///|
/// Narrow the columns of paragraphs drawn on a shape to the shape, less
/// its inset. The content of a rectangle or an ellipse is not a block of
/// its own, so its column is the page's, and a block's frame has its inset
/// in it. Typst sets the lines inside the inset, so the least distance of
/// a line on the shape from either side is the inset, when the inset is
/// the same on both sides.
fn fit_to_surfaces(
  units : Array[TextUnit],
  surfaces : Array[Int32?],
  shapes : Array[GeomPlan],
) -> Unit {
  let tol = position_tolerance
  let groups : Map[Int32, Array[TextUnit]] = Map([])
  for i, unit in units {
    if surfaces[i] is Some(k) &&
      same_turn(shapes[k].at.rotation, unit.items[0].angle * 180.0 / @math.PI) {
      groups.get_or_init(k, () => []).push(unit)
    }
  }
  for k, on in groups {
    let shape = shapes[k].at
    // The shape's box, in the box space of the text.
    let angle = on[0].items[0].angle
    let w = shape.w.to_double() / emu_per_pt
    let cx = shape.x.to_double() / emu_per_pt + w / 2.0
    let cy = (shape.y.to_double() + shape.h.to_double() / 2.0) / emu_per_pt
    let mid = @math.cos(angle) * cx + @math.sin(angle) * cy
    let (left, right) = (mid - w / 2.0, mid + w / 2.0)
    // The least distance of a line from each side.
    let gaps = on.fold(init=(@double.infinity, @double.infinity), (m, unit) => {
      unit.lines.fold(init=m, (m, line) => {
        let e = line.extent()
        (@cmp.minimum(m.0, e.left - left), @cmp.minimum(m.1, right - e.right))
      })
    })
    let inset = @cmp.maximum(0.0, @cmp.minimum(gaps.0, gaps.1))
    // Lines nearer one side than the other show the inset; a column that
    // reaches past the shape is the page's. Narrowing keeps a column that
    // is inside the inset already (a block's in a larger shape), and one
    // of centred lines, which tell nothing about it (a cell's frame).
    let lopsided = (gaps.0 - gaps.1).abs() > tol
    for unit in on {
      guard lopsided ||
        unit.column.left < left - tol ||
        unit.column.right > right + tol else {
        continue
      }
      let column : Extent = {
        left: @cmp.maximum(unit.column.left, left + inset),
        right: @cmp.minimum(unit.column.right, right - inset),
      }
      if column != unit.column {
        unit.column = column
        unit.framed = true
      }
    }
  }
}

///|
/// Whether two turns, in degrees, are the same as PowerPoint stores them.
fn same_turn(a : Double, b : Double) -> Bool {
  normal_turn(a) == normal_turn(b)
}

///|
/// Whether a point, in points on the slide, is in the box of a shape.
fn Placement::contains(self : Placement, x : Double, y : Double) -> Bool {
  let tol = 1.0
  let w = self.w.to_double() / emu_per_pt
  let h = self.h.to_double() / emu_per_pt
  let cx = self.x.to_double() / emu_per_pt + w / 2.0
  let cy = self.y.to_double() / emu_per_pt + h / 2.0
  let angle = -self.rotation * @math.PI / 180.0
  let (c, s) = (@math.cos(angle), @math.sin(angle))
  let dx = c * (x - cx) - s * (y - cy)
  let dy = s * (x - cx) + c * (y - cy)
  dx.abs() <= w / 2.0 + tol && dy.abs() <= h / 2.0 + tol
}

///|
/// For each text box, the shape it goes inside and its place in it: the
/// shape its text is drawn on, when no other text box is on the shape and
/// no other shape is drawn over the text in between (the text of a shape
/// is drawn with it), and the box fits (`seat`).
///
/// Boxes `seated` in tables' cells are not on the slide; the tables are
/// drawn over what is under them.
fn hosts(
  shapes : Array[GeomPlan],
  boxes : Array[TextBoxPlan],
  pictures : Array[PicturePlan],
  tables : Array[TablePlan],
  seated : Array[Bool],
) -> Array[(Int32, Seat)?] {
  let index : Map[Int32, Int32] = Map([])
  for k, shape in shapes {
    index[shape.order] = k
  }
  boxes.mapi((i, box) => {
    guard !seated[i] &&
      box.surface is Some(order) &&
      index.get(order) is Some(k) else {
      return None
    }
    let host = shapes[k]
    let alone = (0)
      .until(boxes.length())
      .all(j => j == i || seated[j] || !host.at.overlaps(boxes[j]))
    let between = (order : Int32, at : Placement) => {
      order > host.order && order < box.drawn.last && at.overlaps(box)
    }
    let covered = shapes.iter().any(other => between(other.order, other.at)) ||
      pictures.iter().any(picture => between(picture.order, picture.at)) ||
      tables.iter().any(table => between(table.order, table.at()))
    guard alone && !covered && host.seat(box) is Some(seat) else { return None }
    Some((k, seat))
  })
}

///|
/// Where a box's text goes in the shape: the box, narrowed to the shape
/// where that moves no line. `None` when it does not fit: the shape is
/// turned otherwise or mirrored, the box's top or bottom is outside the
/// shape, narrowing would move a line or rewrap the text, or the box is a
/// title and the shape much taller than it (the page's background).
fn GeomPlan::seat(self : GeomPlan, box : TextBoxPlan) -> Seat? {
  guard self.kind is (RectGeom | RoundRectGeom(_) | EllipseGeom) &&
    same_turn(self.at.rotation, box.rotation) &&
    !self.at.flip_h &&
    !self.at.flip_v &&
    (box.placeholder is None || self.at.h <= 3L * box.h) else {
    return None
  }
  let (left, top, right, bottom) = self.insets(box)
  // From the shape's text rectangle, which is smaller than its box for an
  // ellipse and a rounded rectangle.
  let (dx, dy) = self.text_rect()
  seat_text(
    box,
    (left - dx, top - dy, right - dx, bottom - dy),
    self.at.w - 2L * dx,
    false,
  )
}

///|
/// Where a box's text goes in a box `inner` wide whose sides are `insets`
/// (left, top, right, bottom) from the text box's: there, narrowed where
/// that moves no line. `None` when it does not fit: the text box's top or
/// bottom is outside, or narrowing would move a line or rewrap the text.
/// `cell`: the box is a table cell's text. PowerPoint wraps it whatever
/// the box says, so lines Typst did not wrap get all the room there is and
/// a line wider than the cell does not fit; its top and bottom are the
/// cell's to settle (see `seat_in_cell`).
fn seat_text(
  box : TextBoxPlan,
  insets : (Int64, Int64, Int64, Int64),
  inner : Int64,
  cell : Bool,
) -> Seat? {
  // Half a point.
  let tol = 6350L
  let (left, top, right, bottom) = insets
  guard cell || (top >= -tol && bottom >= -tol) else { return None }
  let cut_left = @cmp.maximum(0L, -left)
  let cut_right = @cmp.maximum(0L, -right)
  let anchors = box.paragraphs.map(par => {
    match (par.align, par.rtl) {
      (Left, _) | (Justify, false) => Left
      (Right, _) | (Justify, true) => Right
      (Center, _) => Center
    }
  })
  // Text Typst wrapped keeps its width: PowerPoint fits whole spaces. It
  // may lose the room a box of wrapping text gets beyond its lines
  // (`TextBoxPlan::spare`), which a narrow inset (a card's) does not
  // hold: the shape's side holds it. A cell's holds up to `spare_em`.
  let (spare_left, spare_right) = if cell {
    let spare = emu(spare_em * box.em())
    (spare, spare)
  } else {
    box.spare
  }
  // Centred text loses as much room on both sides, or it moves; text
  // aligned to a side as well (a heading over it in a cell) keeps that
  // side.
  let centred = !anchors.is_empty() &&
    anchors.iter().all(anchor => anchor is Center)
  let (cut_left, cut_right, spare_left, spare_right) = if box.typst_wrapped &&
    centred {
    let cut = @cmp.maximum(cut_left, cut_right)
    let spare = @cmp.minimum(spare_left, spare_right)
    (cut, cut, spare, spare)
  } else {
    (cut_left, cut_right, spare_left, spare_right)
  }
  let keeps = if box.typst_wrapped {
    cut_left <= tol + spare_left && cut_right <= tol + spare_right
  } else {
    anchors
    .iter()
    .all(anchor => {
      match anchor {
        Left => cut_left <= tol
        Right => cut_right <= tol
        _ => (cut_left - cut_right).abs() <= tol
      }
    })
  }
  guard keeps else { return None }
  let (left, right) = (
    @cmp.maximum(0L, left + cut_left),
    @cmp.maximum(0L, right + cut_right),
  )
  let widest = emu(box.widest)
  // A line alone in its column reads as aligned to its start; centred in
  // the shape with room around it, it is centred, as a person would set
  // it. A cell's column is its own, and says how its text is aligned; a
  // line a `repeat` fills tells no alignment.
  let (box, anchors) = match box.paragraphs {
    [par] if !cell &&
      !box.typst_wrapped &&
      !box.filled &&
      anchors is [Left] &&
      !par.pieces.iter().any(piece => piece is LineBreak(_)) &&
      (inner - left - widest - left).abs() <= tol &&
      left > default_inset =>
      ({ ..box, paragraphs: [{ ..par, align: Center, }], }, [Center])
    _ => (box, anchors)
  }
  // Lines Typst did not wrap stay where they are with another inset on a
  // side they are not aligned to: the same inset as on the other side, as
  // a person would set it, where that leaves an em of room, and
  // PowerPoint's default for centred text.
  let room = (l : Int64, r : Int64) => inner - l - r >= widest + emu(box.em())
  let (left, right) = if box.typst_wrapped {
    (left, right)
  } else if anchors.all(a => a is Left) {
    let right = if room(left, left) {
      left
    } else if cell {
      0L
    } else {
      @cmp.minimum(right, left)
    }
    (left, right)
  } else if anchors.all(a => a is Right) {
    let left = if room(right, right) {
      right
    } else if cell {
      0L
    } else {
      @cmp.minimum(left, right)
    }
    (left, right)
  } else if anchors.all(a => a is Center) &&
    (left - right).abs() <= tol &&
    cell &&
    !room(left, right) {
    (0L, 0L)
  } else if anchors.all(a => a is Center) && (left - right).abs() <= tol {
    let inset = @cmp.minimum(@cmp.minimum(left, right), default_inset)
    (inset, inset)
  } else {
    (left, right)
  }
  let width = (inner - left - right).to_double() / emu_per_pt
  // A line Typst did not wrap that is wider than the cell would wrap
  // there. (Justified lines may be narrower than their text.)
  guard !cell || box.typst_wrapped || width + pt_of(tol) >= box.widest else {
    return None
  }
  Some({
    text: {
      ..box,
      wrap: box.typst_wrapped ||
      (!box.code && !box.filled && width > box.widest + 1.0),
    },
    left,
    top: if cell {
      top
    } else {
      @cmp.maximum(0L, top)
    },
    right,
    bottom: if cell {
      bottom
    } else {
      @cmp.maximum(0L, bottom)
    },
  })
}

///|
/// PowerPoint's default left and right inset of a shape's text: 0.1 in.
let default_inset : Int64 = 91440L

///|
/// How far the text rectangle of PowerPoint's preset shape is inside its
/// box, horizontally and vertically, in EMU (`presetShapeDefinitions.xml`).
fn GeomPlan::text_rect(self : GeomPlan) -> (Int64, Int64) {
  let (w, h) = (self.at.w.to_double(), self.at.h.to_double())
  // 1 - cos 45°: where a quarter arc crosses its diagonal.
  let arc = 1.0 - 2.0.sqrt() / 2.0
  match self.kind {
    RoundRectGeom(adj) => {
      let d = (@cmp.minimum(w, h) * adj.to_double() / 100000.0 * arc)
        .round()
        .to_int64()
      (d, d)
    }
    EllipseGeom =>
      ((w / 2.0 * arc).round().to_int64(), (h / 2.0 * arc).round().to_int64())
    RectGeom | LineGeom | CustomGeom(_) => (0L, 0L)
  }
}

///|
/// The distances from the shape's edges to a box inside it, in EMU, in the
/// shape's frame: left, top, right and bottom.
fn GeomPlan::insets(
  self : GeomPlan,
  box : TextBoxPlan,
) -> (Int64, Int64, Int64, Int64) {
  // Both turn about their centres: compare their centres in the shape's
  // frame.
  let angle = -self.at.rotation * @math.PI / 180.0
  let dx = (box.x + box.w / 2L - (self.at.x + self.at.w / 2L)).to_double()
  let dy = (box.y + box.h / 2L - (self.at.y + self.at.h / 2L)).to_double()
  let cx = @math.cos(angle) * dx - @math.sin(angle) * dy
  let cy = @math.sin(angle) * dx + @math.cos(angle) * dy
  let left = (self.at.w - box.w).to_double() / 2.0 + cx
  let top = (self.at.h - box.h).to_double() / 2.0 + cy
  (
    left.round().to_int64(),
    top.round().to_int64(),
    ((self.at.w - box.w).to_double() - left).round().to_int64(),
    ((self.at.h - box.h).to_double() - top).round().to_int64(),
  )
}

///|
/// Whether a shape's box overlaps a text box by more than a point each
/// way (before their rotations): boxes that touch do not, nor does the
/// room beyond the box's lines (`TextBoxPlan::spare`).
fn Placement::overlaps(self : Placement, box : TextBoxPlan) -> Bool {
  let tol = 12700L
  let (x0, x1) = (box.x + box.spare.0, box.x + box.w - box.spare.1)
  @cmp.minimum(self.x + self.w, x1) - @cmp.maximum(self.x, x0) > tol &&
  @cmp.minimum(self.y + self.h, box.y + box.h) - @cmp.maximum(self.y, box.y) >
  tol
}
