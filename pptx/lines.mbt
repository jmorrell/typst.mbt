// Lines: a paragraph's text items, split into the lines Typst laid out, each
// in drawing order and in reading order.
//
// Distances here are in em of the text involved, so they hold at any size.

///|
/// How far left of a line's end an item may start and still continue the
/// line (kerning, a negative `h`), in em. Further left, it is on the next
/// line if it is also lower by `line_step`; else it is a run of text against
/// the paragraph's direction, which layout keeps in reading order.
let line_back = 0.25

///|
/// How far down the next line starts at least, in em: lines are closer
/// only with a leading far below the default (0.65em).
let line_step = 0.3

///|
/// How far down an item may be and still continue the line (lowered text),
/// in em; text further down is on the next line.
let line_down = 0.9

///|
/// How far up an item may be and still continue the line (raised text), in
/// em; text further up is in another column.
let line_up = 1.0

///|
/// The gap between two items of a line that sets them apart (a footer's
/// `h(1fr)`), in em.
let gap_apart = 1.0

///|
/// A stretch of the page from left to right, in points, in the box space
/// of the text (`to_box`).
#derive(Eq)
priv struct Extent {
  left : Double
  right : Double
}

///|
fn Extent::width(self : Extent) -> Double {
  self.right - self.left
}

///|
/// How much a box grows on its left and on its right.
priv struct Sides {
  left : Double
  right : Double
}

///|
let no_sides : Sides = { left: 0.0, right: 0.0, }

///|
/// A line of a paragraph.
priv struct Line {
  /// The items from left to right.
  items : Array[Item]
  /// Whether each item is written right to left.
  mut rtl : Array[Bool]
  /// The items in reading order.
  mut logical : Array[Item]
  /// Whether it is read right to left: its paragraph's direction
  /// (`read_line`).
  mut reads_rtl : Bool
  /// Whether its list label is: its own paragraph's (`read_line`).
  mut label_rtl : Bool
  /// The paragraph lines that layout set each item on, outermost first,
  /// by its order (`Item::order`, `PageModel::lines`; `read_line`).
  stacks : Map[Int32, Array[MarkedLine]]
  mut x0 : Double
  mut x1 : Double
  /// The baseline: that of the line's text, not of raised or lowered parts.
  mut y : Double
  /// The top and the bottom of each equation's ink in the line, by its
  /// equation (`Context::equation`), inline or display, as Typst drew
  /// it: its glyphs, its bars, and its hidden parts, whose room PowerPoint
  /// keeps (`Line::add_ink`). The items of a stacked part move to its line
  /// (`linear_stacks`).
  mut equations : Array[(Int32, Double, Double)]
  /// The room that the line's equations take, by equation (`Room`): their
  /// hidden pieces, and the pieces of inline equations with the spacing at
  /// their ends.
  marks : Array[(Int32, Extent)]
  /// How far the pieces of inline equations in the line reach above and
  /// below its baseline, as layout sets them in the line (their rooms,
  /// `Room`): into the leading by up to 0.7 of it before the line grows
  /// (`layout_equation_inline`).
  mut reach : (Double, Double)
  /// The spacing after pieces of inline equations that layout gives the
  /// paragraph as items of their own, by equation: it is the equation's
  /// (`Line::gap`), and in no extent, as a line's end trims it.
  spacing : Array[(Int32, Extent)]
  /// The rooms of pieces of inline equations on the line that draw no
  /// glyph (a hidden term the line wraps to): the line goes on with their
  /// equation though none of its items is in it (`equation_goes_on`).
  bare : Array[Room]
  /// The paragraph lines that layout set the line's items on, outermost
  /// first (`PageModel::lines`): its first item's that is on one, not a
  /// list item's label.
  mut marked : Array[MarkedLine]
  /// The paragraph lines of the items the line reads, in their order
  /// (`Line::logical`), that are on one, not a label's: an inline box's
  /// line where the line ends in a box that breaks (`mandatory_break`).
  mut read_marked : Array[Array[MarkedLine]]
  /// Where the line and the next are, and the lines of their paragraph
  /// between them, where layout tells (`PageModel::extents`): the lines
  /// are of one paragraph.
  mut gap : Gap?
  /// Whether the baseline is layout's (`laid_baseline`).
  mut laid : Bool
}

///|
/// The lines of a paragraph from one line to the next (`Line::gap`).
priv struct Gap {
  above : LineExtent
  below : LineExtent
  /// Empty lines, or lines that draw no text (an image's).
  between : Array[LineExtent]
}

///|
/// Whether the lines between draw nothing: they are empty lines.
fn Gap::empty(self : Gap) -> Bool {
  self.between.iter().all(line => line.empty is Some(_))
}

///|
/// Whether two items are on one line of a paragraph, by the lines layout
/// set them on (`PageModel::lines`, `@library.MarkKind::Line`), outermost
/// first, or `None` where layout does not tell. On different lines of one
/// paragraph, they are not. On one line, they are if they are on it, or on
/// the lines of paragraphs in it where its items have their baselines
/// (`MarkedLine::anchor`: an inline box's first line, raised or not). Other
/// lines in it are the item's own (a box's next lines and paragraphs, a
/// stack's), placed in its frame, and items on paragraphs apart (a list
/// item's label) are where they are drawn: geometry tells.
fn par_line(a : Array[MarkedLine], b : Array[MarkedLine]) -> Bool? {
  let n = @cmp.minimum(a.length(), b.length())
  for k in 0..<n {
    if a[k].par != b[k].par {
      guard k > 0 else { return None }
      return if anchored(a, k) && anchored(b, k) { Some(true) } else { None }
    }
    if a[k].id != b[k].id {
      return Some(false)
    }
  }
  guard n > 0 && anchored(a, n) && anchored(b, n) else { return None }
  Some(true)
}

///|
/// Whether each of the lines from the `k`th on is where the item on the
/// line before it has its baseline.
fn anchored(lines : Array[MarkedLine], k : Int32) -> Bool {
  lines[k:].iter().all(line => line.anchor)
}

///|
/// The lines of one paragraph that layout set two lines on (`Line::marked`),
/// one after the other or with empty lines between; `None` where layout
/// does not tell: the lines are of paragraphs apart.
fn marked_lines(a : Line, b : Line) -> (MarkedLine, MarkedLine)? {
  for k in 0..<@cmp.minimum(a.marked.length(), b.marked.length()) {
    let (la, lb) = (a.marked[k], b.marked[k])
    guard la.par == lb.par else { return None }
    if la.id != lb.id {
      return if lb.index > la.index { Some((la, lb)) } else { None }
    }
  }
  None
}

///|
/// How many lines of their paragraph layout set from one line to the next:
/// one, or more with empty lines between (`Line::gap`). `None` where
/// layout does not tell, or a line between draws what is no text.
fn marked_span(a : Line) -> Int32? {
  match a.gap {
    Some(gap) if gap.empty() => Some(gap.between.length() + 1)
    _ => None
  }
}

///|
/// The leading of a gap where layout tells (`Line::gap`): Typst puts it
/// between the lines' extents, and between its empty lines'.
fn marked_leading(a : Line) -> Double? {
  match a.gap {
    Some(gap) if gap.empty() => {
      let between = gap.between.fold(init=0.0, (s, line) => s + line.height())
      Some(
        (gap.below.top - gap.above.bottom - between) /
        (gap.between.length() + 1).to_double(),
      )
    }
    _ => None
  }
}

///|
/// Split a paragraph's items into lines, as Typst drew them: splitting the
/// paragraph further reads them so (`split_at_leaps`, `split_at_surfaces`,
/// `split_at_gaps`); `read_lines` then reads each piece's for runs.
///
/// Items are drawn line by line. An item starts a new line when it is a line
/// down. An equation's items are placed freely: layout marks the pieces of
/// an inline equation that it gives the paragraph, each on one line, and
/// the rows of a display one, each a line of its own (`Context::piece`),
/// with their baselines (`pieces`). `base_rtl` is the paragraph's
/// direction.
fn split_lines(
  items : Array[Item],
  base_rtl : Bool,
  pieces : Array[Double],
  rooms : Array[Room],
  rules : Array[Rule],
  par_lines : Array[Array[MarkedLine]],
  extents : (Int32, Int32) -> LineExtent?,
  downs : (Int32) -> Double?,
  shifts : (Int32) -> Double?,
) -> Array[Line] {
  let lines : Array[Line] = []
  // The pieces the last line has, and where each piece starts.
  let held : Set[Int32] = Set([])
  let starts : Map[Int32, Double] = Map([])
  for room in rooms {
    if !room.hidden && room.piece >= 0 {
      starts[room.piece] = @cmp.minimum(
        starts.get(room.piece).unwrap_or(room.x0),
        room.x0,
      )
    }
  }
  let lines_of = (item : Item) => par_lines.get(item.order).unwrap_or([])
  for i, item in items {
    match lines.last() {
      Some(line) if continues_line(
          line, items, i, held, pieces, starts, lines_of,
        ) => {
        line.items.push(item)
        line.x0 = @cmp.minimum(line.x0, item.x)
        line.x1 = @cmp.maximum(line.x1, item.x + item.width)
      }
      _ => {
        held.clear()
        lines.push({
          items: [item],
          rtl: [],
          logical: [],
          reads_rtl: false,
          label_rtl: false,
          stacks: Map([]),
          equations: [],
          x0: item.x,
          x1: item.x + item.width,
          y: piece_baseline(pieces, item).unwrap_or(item.y),
          marks: [],
          reach: (0.0, 0.0),
          spacing: [],
          bare: [],
          marked: [],
          read_marked: [],
          gap: None,
          laid: false,
        })
      }
    }
    if item.ctx.piece >= 0 {
      held.insert(item.ctx.piece)
    }
  }
  for line in lines {
    drawing_order(line.items)
    line.equations = equation_ink(line.items)
    // Where layout set the line's text, unless raised or lowered; else as
    // its items tell (`baseline`).
    // Where some of its text is on it: text all raised or lowered (a
    // badge's) is on its own baseline.
    match laid_baseline(line, lines_of, extents, downs) {
      Some((y, at)) => {
        // How far below it each item's text is, as layout set it: its own
        // paragraph line's baseline (an inline box's), shifted by its text's
        // baseline (`shifts`); an equation's piece's baseline.
        for item in line.items {
          item.lift = if item.ctx.label || item.script != 0 {
            None
          } else if item.ctx.equation != 0 {
            piece_baseline(pieces, item).map(b => b - y)
          } else if lines_of(item).last() is Some(own) &&
            extents(own.par, own.index) is Some(inner) &&
            same_angle(inner.angle, at.angle) &&
            same_angle(item.angle, at.angle) {
            Some(
              inner.baseline + shifts(item.order).unwrap_or(0.0) - at.baseline,
            )
          } else {
            None
          }
        }
        if line.items
          .iter()
          .any(item => {
            item.lift is Some(lift) && lift.abs() <= position_tolerance
          }) {
          line.y = y
          line.laid = true
        } else {
          line.y = baseline(line, pieces)
        }
      }
      None => line.y = baseline(line, pieces)
    }
    line.marked = line.items
      .iter()
      .filter(item => !item.ctx.label)
      .map(lines_of)
      .find_first(marked => !marked.is_empty())
      .unwrap_or([])
  }
  for i in 1..<lines.length() {
    if marked_lines(lines[i - 1], lines[i]) is Some((a, b)) &&
      extents(a.par, a.index) is Some(above) &&
      extents(b.par, b.index) is Some(below) {
      let between = Array::makei(b.index - a.index - 1, k => {
        extents(a.par, a.index + 1 + k)
      })
      if between.iter().all(line => line is Some(_)) {
        lines[i - 1].gap = Some({
          above,
          below,
          between: between.map(line => line.unwrap()),
        })
      }
    }
  }
  // A room is on the line that holds the items of its piece. A hidden
  // piece of a display equation is on its row's line; a row that is all
  // hidden has no line, and its pieces are on none. Where layout marks no
  // piece, a hidden piece is on the line of its equation whose baseline is
  // near its own: within half an em, as a script's are, while rows are
  // more than an em apart. A piece of an inline equation with no glyph of
  // its own (hidden, or spacing) is on the line whose baseline is within an
  // em of its own, whatever the line holds: its bottom may be its baseline
  // (`layout_equation_inline` trims its descent), while lines are more than
  // an em apart; what it hides is on that line too.
  let placed : Map[Int32, Line] = Map([])
  for line in lines {
    for item in line.items {
      if item.ctx.piece >= 0 && !placed.contains(item.ctx.piece) {
        placed[item.ctx.piece] = line
      }
    }
  }
  let ordered = [
    ..rooms.filter(room => !room.hidden),
    ..rooms.filter(room => room.hidden),
  ]
  for room in ordered {
    let best = match placed.get(room.piece) {
      Some(line) if room.piece >= 0 => Some(line)
      _ if room.hidden && room.piece >= 0 => None
      _ => nearest_line(lines, room)
    }
    guard best is Some(line) else { continue }
    if room.piece >= 0 && !placed.contains(room.piece) {
      placed[room.piece] = line
      if !room.hidden {
        line.bare.push(room)
      }
    }
    line.marks.push((room.equation, { left: room.x0, right: room.x1, }))
    if !room.hidden {
      line.reach = (
        @cmp.maximum(line.reach.0, room.y - room.top),
        @cmp.maximum(line.reach.1, room.bottom - room.y),
      )
    } else {
      // PowerPoint keeps room for a hidden part (`m:phant`): its ink is
      // the equation's.
      line.add_ink(room.equation, room.top, room.bottom)
    }
    line.x0 = @cmp.minimum(line.x0, room.x0)
    line.x1 = @cmp.maximum(line.x1, room.x1)
    if room.after is Some(after) {
      line.spacing.push((room.equation, after))
    }
  }
  // A bar (an overline, a fraction's) is ink of its equation on its
  // piece's line, beyond its glyphs' (`math/line.rs` draws it apart).
  for rule in rules {
    guard rule.piece >= 0 && placed.get(rule.piece) is Some(line) else {
      continue
    }
    line.add_ink(
      rule.equation,
      rule.y - rule.thickness / 2.0,
      rule.y + rule.thickness / 2.0,
    )
  }
  // A line is read in its paragraph's direction, which a PowerPoint
  // paragraph of several may not have.
  for line in lines {
    read_line(line, par_lines, base_rtl)
  }
  lines
}

///|
/// Read a line in its paragraph's direction (`text_rtl`, else `base_rtl`),
/// a list label first and in its own paragraph's (`1.` in a list set right
/// to left whose item is code).
fn read_line(
  line : Line,
  par_lines : Array[Array[MarkedLine]],
  base_rtl : Bool,
) -> Unit {
  let base = text_rtl(line.items, par_lines).unwrap_or(base_rtl)
  line.reads_rtl = base
  let body = line.items.filter(item => !item.ctx.label)
  let stacks = body.map(item => par_lines.get(item.order).unwrap_or([]))
  for k, item in body {
    line.stacks[item.order] = stacks[k]
  }
  defer {
    place_outer_spaces(line, par_lines, base_rtl)
    line.read_marked = line.logical
      .filter(item => !item.ctx.label)
      .map(item => par_lines.get(item.order).unwrap_or([]))
      .filter(marked => !marked.is_empty())
  }
  let labels = line.items.filter(item => item.ctx.label)
  if labels.is_empty() || labels.length() == line.items.length() {
    line.label_rtl = base
    let (rtl, logical) = read(line.items, base, par_lines)
    line.rtl = rtl
    line.logical = logical
    return
  }
  let label_base = par_rtl(labels, par_lines).unwrap_or(base)
  line.label_rtl = label_base
  let (label_rtl, label_logical) = read(labels, label_base, par_lines)
  let (body_rtl, body_logical) = read(body, base, par_lines)
  let mut l = 0
  let mut b = 0
  line.rtl = line.items.map(item => {
    if item.ctx.label {
      l += 1
      label_rtl[l - 1]
    } else {
      b += 1
      body_rtl[b - 1]
    }
  })
  line.logical = [..label_logical, ..body_logical]
}

///|
/// Whether each item of a line is written right to left, and the items in
/// reading order (`directions`, `reading_order`).
fn read(
  items : Array[Item],
  base_rtl : Bool,
  par_lines : Array[Array[MarkedLine]],
) -> (Array[Bool], Array[Item]) {
  let rtl = directions(items, base_rtl, par_lines)
  (rtl, reading_order(items, rtl, base_rtl, par_lines))
}

///|
/// Set a space at an end of a line that is of a paragraph around the one
/// the line reads in (`reading_par`: a space between a shape or an image
/// and a box read the other way) on the side it is drawn on, as
/// PowerPoint sets the line in its paragraph's direction (`base_rtl`): at
/// the line's left, first in a paragraph read left to right and last in
/// one read right to left; at its right, the other way. One that ends the line in
/// its own paragraph's order (`reading_order`) stays last: the line wraps
/// there.
fn place_outer_spaces(
  line : Line,
  par_lines : Array[Array[MarkedLine]],
  base_rtl : Bool,
) -> Unit {
  let body = line.items.filter(item => !item.ctx.label)
  guard body is [first, .., last] &&
    reading_par(body, par_lines) is Some((depth, reading)) else {
    return
  }
  let outer = (item : Item) => {
    let stack = par_lines.get(item.order).unwrap_or([])
    item.text.iter().all(c => c.is_whitespace()) &&
    !(stack.get(depth) is Some(par) && par.par == reading.par)
  }
  let labels = line.logical.filter(item => item.ctx.label).length()
  let place = (item : Item, after : Bool) => {
    guard line.logical.search_by(i => physical_equal(i, item)) is Some(k) &&
      k < line.logical.length() - 1 else {
      return
    }
    line.logical.remove(k) |> ignore
    if after {
      line.logical.push(item)
    } else {
      line.logical.insert(labels, item)
    }
  }
  if outer(last) {
    place(last, !base_rtl)
  }
  if !physical_equal(first, last) && outer(first) {
    place(first, base_rtl)
  }
}

///|
/// Extend the ink of an equation in a line (`Line::equations`).
fn Line::add_ink(
  self : Line,
  equation : Int32,
  top : Double,
  bottom : Double,
) -> Unit {
  match self.equations.search_by(ink => ink.0 == equation) {
    Some(k) => {
      let (_, a, b) = self.equations[k]
      self.equations[k] = (
        equation,
        @cmp.minimum(a, top),
        @cmp.maximum(b, bottom),
      )
    }
    None => self.equations.push((equation, top, bottom))
  }
}

///|
/// The line a room whose piece no line holds is on (`split_lines`).
fn nearest_line(lines : Array[Line], room : Room) -> Line? {
  let holding = lines.filter(line => {
    !room.hidden || line.items.iter().any(i => i.ctx.equation == room.equation)
  })
  let mut best : Line? = None
  for line in holding {
    let size = line.items.fold(init=0.0, (m, i) => {
      if i.ctx.equation == room.equation || !room.hidden {
        @cmp.maximum(m, i.size)
      } else {
        m
      }
    })
    let distance = (y : Double) => {
      if room.top < y && y < room.bottom {
        0.0
      } else {
        (y - room.y).abs()
      }
    }
    let near = if room.hidden {
      holding.length() == 1 || distance(line.y) <= size / 2.0
    } else {
      distance(line.y) <= size
    }
    if near &&
      (match best {
        Some(b) => distance(line.y) < distance(b.y)
        None => true
      }) {
      best = Some(line)
    }
  }
  best
}

///|
/// The baseline of the piece an item is in (`Context::piece`), if layout
/// marks it.
fn piece_baseline(pieces : Array[Double], item : Item) -> Double? {
  match pieces.get(item.ctx.piece) {
    Some(y) if !y.is_nan() => Some(y)
    _ => None
  }
}

///|
/// Read the lines of a paragraph, split as far as it is, as runs show
/// them: the stacked pieces of equations that stay text side by side
/// (`linear_stacks`), and synthesized scripts at the size of the text
/// beside them in their piece (`restore_script_sizes`). Until then the
/// lines are as Typst drew them (`split_lines`).
fn read_lines(unit : TextUnit, par_lines : Array[Array[MarkedLine]]) -> Unit {
  for line in unit.lines {
    // An equation raised or lowered on a line on layout's baseline is on
    // it in PowerPoint (`shifted`): its ink is where it is drawn.
    if line.laid {
      line.equations = line.equations.map(ink => {
        let (equation, top, bottom) = ink
        let off = line.items
          .iter()
          .filter(item => item.ctx.equation == equation)
          .filter_map(item => item.lift)
          .head()
          .unwrap_or(0.0)
        (equation, top - off, bottom - off)
      })
    }
    linear_stacks(line, unit.rules)
    equation_scripts(line)
    restore_script_sizes(line)
    read_line(line, par_lines, unit.rtl)
  }
}

///|
/// The first item that the line does not set where layout raised or
/// lowered it (`Item::lift`): on a line on layout's baseline, text or an
/// inline equation's piece off it (in a raised box, or shifted by its
/// text's baseline); on another, text at baselines apart, as the line is
/// at one.
fn shifted(unit : TextUnit) -> Item? {
  for line in unit.lines {
    let lifted = line.items.filter(item => item.lift is Some(_))
    let lifts = lifted.map(item => item.lift.unwrap())
    guard lifts is [first, ..] else { continue }
    // Off the line's baseline, or, on a line at its text's own, apart
    // from the lowest of them.
    let least = lifts.fold(init=first, @cmp.minimum)
    for k, lift in lifts {
      let off = if line.laid { lift } else { lift - least }
      if off.abs() > position_tolerance {
        return Some(lifted[k])
      }
    }
  }
  None
}

///|
/// Whether two rotations, in radians, are one.
fn same_angle(a : Double, b : Double) -> Bool {
  @math.cos(a - b) >= 1.0 - 1.0e-9
}

///|
/// Sort a line's items left to right. Layout keeps a run of text against
/// the paragraph's direction in reading order. An equation's pieces stay
/// together, where its leftmost piece is.
fn drawing_order(items : Array[Item]) -> Unit {
  let groups : Array[Array[Item]] = []
  for i, item in items {
    if i > 0 &&
      item.ctx.equation != 0 &&
      items[i - 1].ctx.equation == item.ctx.equation {
      groups[groups.length() - 1].push(item)
    } else {
      groups.push([item])
    }
  }
  let left = (group : Array[Item]) => {
    group.fold(init=group[0].x, (m, i) => @cmp.minimum(m, i.x))
  }
  // An item of no width is drawn before one that starts where it is (the
  // space that ends a line right to left, at its left edge).
  let after = (a : Array[Item], b : Array[Item]) => {
    left(a) > left(b) ||
    (
      left(a) == left(b) &&
      a.iter().any(i => i.width > 0.0) &&
      b.iter().all(i => i.width == 0.0)
    )
  }
  // A stable insertion sort: lines have few items.
  for i in 1..<groups.length() {
    let mut j = i
    while j > 0 && after(groups[j - 1], groups[j]) {
      groups.swap(j - 1, j)
      j -= 1
    }
  }
  items.clear()
  for group in groups {
    items.push_iter(group.iter())
  }
}

///|
/// Whether item `i` continues the line before it.
fn continues_line(
  line : Line,
  items : Array[Item],
  i : Int32,
  held : Set[Int32],
  pieces : Array[Double],
  starts : Map[Int32, Double],
  lines_of : (Item) -> Array[MarkedLine],
) -> Bool {
  let item = items[i]
  // Where the item starts on its line: a piece of an inline equation where
  // its room does, its glyphs anywhere in it (a fraction's centred
  // numerator).
  let x = if item.ctx.piece >= 0 {
    starts.get(item.ctx.piece).unwrap_or(item.x)
  } else {
    item.x
  }
  let size = line.items.fold(init=item.size, (m, i) => @cmp.maximum(m, i.size))
  let equation = item.ctx.equation
  let before = items[i - 1]
  // Layout's rows of an equation that is text are lines of their own
  // (`Context::row`).
  if equation != 0 &&
    before.ctx.equation == equation &&
    before.ctx.row >= 0 &&
    item.ctx.row >= 0 &&
    before.ctx.row != item.ctx.row {
    return false
  }
  // Text placed on its own (`Context::placed`) is on a line with text
  // placed apart from it in the same frame only on a baseline of the line:
  // a diagram's labels at other heights on its canvas are not, and one in
  // a box of its placement's (a circuit's gate) is not however near; two
  // labels of no box a little off each other's baseline (sizes centred in
  // a badge) are on one row. With the text of the line it is placed in (a
  // badge in a heading), it is as text raised or lowered is, and so is it
  // beside text placed in another frame (badges of other sizes), beside
  // text of its own placement (a subscript) and beside a label on the same
  // baseline. A list's label is its item's.
  let placed = (other : Item) => other.ctx.placed is Some(_) && !other.ctx.label
  let baseline_of = (other : Item) => {
    piece_baseline(pieces, other).unwrap_or(other.y)
  }
  // A canvas no taller than the text of its line of layout (a badge's
  // box), also text after it, is in the line: its labels are text of the
  // line, raised or lowered.
  let largest = () => {
    let mut m = line.items
      .iter()
      .fold(init=item.size.abs(), (m, other) => {
        @cmp.maximum(m, other.size.abs())
      })
    // The paragraph's text on the line, or after it where the line starts
    // with the canvas; not a list's label, a paragraph of its own.
    let text = (other : Item) => !placed(other) && !other.ctx.label
    let anchor = if placed(item) {
      match line.items.iter().find_first(text) {
        Some(_) as anchor => anchor
        None => items[i:].iter().find_first(text)
      }
    } else {
      Some(item)
    }
    if anchor is Some(anchor) {
      m = @cmp.maximum(m, anchor.size.abs())
      let lines = lines_of(anchor)
      for other in items[i:] {
        if text(other) && par_line(lines_of(other), lines) is Some(true) {
          m = @cmp.maximum(m, other.size.abs())
        }
      }
    }
    m
  }
  if placed(item) &&
    !line.items.iter().any(other => placed(other) && same_placed(other, item)) &&
    line.items
    .iter()
    .any(other => {
      !placed(other) ||
      (placed(other) && !same_placed(other, item) && same_frame(other, item))
    }) &&
    tall_canvas(item, largest()) {
    let y = baseline_of(item)
    let on = (z : Double) => (y - z).abs() <= position_tolerance
    // On a row with every label of the canvas on the line, so that labels
    // along a slope do not make one.
    let canvas = (other : Item) => placed(other) && same_frame(other, item)
    let row = (other : Item) => {
      !boxed(item) &&
      !boxed(other) &&
      (y - baseline_of(other)).abs() <=
      row_shift * @cmp.maximum(item.size, other.size)
    }
    if !on(line.y) &&
      !line.items.iter().any(other => on(baseline_of(other))) &&
      !(line.items.iter().any(canvas) &&
      line.items.iter().all(other => !canvas(other) || row(other))) {
      return false
    }
  }
  // Text after a canvas whose labels are all the line has goes on with the
  // paragraph, not with the last label, unless on its baseline; so does a
  // short canvas's (a badge after a diagram).
  if !item.ctx.label &&
    (!placed(item) || !tall_canvas(item, largest())) &&
    line.items.iter().all(placed) &&
    ({
      let size = largest()
      line.items.iter().all(other => tall_canvas(other, size))
    }) &&
    (baseline_of(item) - line.y).abs() > position_tolerance {
    return false
  }
  if item.ctx.piece >= 0 {
    // A piece is on one line: an inline equation of several rows, a
    // fraction's parts, a limit.
    if held.contains(item.ctx.piece) {
      return true
    }
    // A display equation's rows are lines of their own.
    if item.ctx.display &&
      line.items.iter().any(other => other.ctx.equation == equation) {
      return false
    }
  }
  // Layout tells which items share a line of their paragraph
  // (`par_line`). A list item's label is a paragraph of its own, beside
  // its item's first line, and a display equation's rows are on none: the
  // geometry below tells for them.
  let mut same = false
  for other in line.items {
    match par_line(lines_of(other), lines_of(item)) {
      Some(false) => return false
      Some(true) => same = true
      None => ()
    }
  }
  if same {
    return true
  }
  let y = piece_baseline(pieces, item).unwrap_or(item.y)
  if equation != 0 && before.ctx.equation == equation {
    // The paragraph aligns the pieces of a line on its baseline; a broken
    // equation goes on a line down.
    if piece_baseline(pieces, before) is Some(at) &&
      piece_baseline(pieces, item) is Some(_) {
      return (y - at).abs() <= position_tolerance
    }
    // Unmarked: a limit or a fraction's part under the equation's other
    // pieces, or a piece further right, such as a tall delimiter that layout
    // assembled with its baseline at its bottom piece's.
    let dy = y - line.y
    if dy < line_down * size ||
      over_equation(line, item) ||
      item.x >= line.x1 - line_back * size {
      return true
    }
  }
  let dy = y - line.y
  dy < line_down * size &&
  dy > -line_up * size &&
  !(x < line.x1 - line_back * size && dy > line_step * size)
}

///|
/// How far apart, in em of the larger, the baselines of two labels placed
/// on a canvas may be on one row (`continues_line`).
let row_shift = 0.25

///|
/// How tall, in em of a line's largest text, a canvas may be and still be
/// in the line, as a badge's box is (`continues_line`).
let badge_height = 1.25

///|
/// Whether the canvas an item is placed on (`Context::placed`) is taller
/// than `badge_height` em of text `size` points large, on the slide as the
/// item's size is: scaled as the canvas and as the item.
fn tall_canvas(item : Item, size : Double) -> Bool {
  guard item.ctx.placed is Some({ start: Some(start), .. }) else {
    return false
  }
  let canvas = start.frame()
  let scale = (region : Region) => {
    let ts = region.ts
    (ts.sx.get() * ts.sy.get() - ts.kx.get() * ts.ky.get()).abs().sqrt()
  }
  let own = scale(item.region)
  guard own > 0.0 else { return false }
  // The slide's points per point of the canvas.
  let ratio = scale(canvas) * item.scale / own
  canvas.size.y.to_pt() * ratio > badge_height * size
}

///|
/// Whether text placed on its own is in a box its placement draws
/// (`Context::placed`): a rectangle or an outline around its start, as a
/// circuit's gate or a diagram's node, not a mark beside it (a status
/// dot) nor a decoration (a highlight).
fn boxed(item : Item) -> Bool {
  let (x, y) = item.at
  let tol = position_tolerance
  fn encloses(block : Block, deco : Decorations) -> Bool {
    let deco = deco.within(block.kind)
    for i, child in block.children {
      match child {
        Leaf(
          {
            item: Shape(
              { geometry: Rect(_) | Curve(_) as geometry, .. } as shape,
              _,
            ),
            pos,
            region,
            ..
          },
        ) if !deco.draws_at(block.children, i) && !highlight_fill(shape, deco) => {
          let ts = region.ts.pre_concat(
            @library.Transform::translate(pos.x, pos.y),
          )
          let (x0, y0, x1, y1) = geometry_bounds(geometry)
          let corners = [(x0, y0), (x1, y0), (x0, y1), (x1, y1)].map(corner => {
            @library.Point::new(
              @library.Abs::pt(corner.0),
              @library.Abs::pt(corner.1),
            ).transform(ts)
          })
          let xs = corners.map(p => p.x.to_pt())
          let ys = corners.map(p => p.y.to_pt())
          let min = (v : Array[Double]) => {
            v.fold(init=@double.infinity, @cmp.minimum)
          }
          let max = (v : Array[Double]) => {
            v.fold(init=-@double.infinity, @cmp.maximum)
          }
          if x >= min(xs) - tol &&
            x <= max(xs) + tol &&
            y >= min(ys) - tol &&
            y <= max(ys) + tol {
            return true
          }
        }
        Leaf(_) => ()
        Sub(sub) => if encloses(sub, deco) { return true }
      }
    }
    false
  }
  item.ctx.placed is Some(block) && encloses(block, Decorations::none())
}

///|
/// Whether two items are in the same content placed on its own, or both in
/// none (`Context::placed`).
fn same_placed(a : Item, b : Item) -> Bool {
  match (a.ctx.placed, b.ctx.placed) {
    (None, None) => true
    (Some(x), Some(y)) => physical_equal(x, y)
    _ => false
  }
}

///|
/// Whether the content two items are placed in on their own
/// (`Context::placed`) was placed in the same frame: a diagram's canvas,
/// not two badges' boxes.
fn same_frame(a : Item, b : Item) -> Bool {
  match (a.ctx.placed, b.ctx.placed) {
    (Some({ start: Some(x), .. }), Some({ start: Some(y), .. })) =>
      physical_equal(x.frame(), y.frame())
    _ => false
  }
}

///|
/// Whether two lines that layout set on one line of the deepest paragraph
/// they share have no text placed on its own in common, and one has some
/// (`Context::placed`, not a list's label): they are where each was
/// placed, not lines of one paragraph. Lines of a paragraph one after the
/// other (a badge above a heading's next line, also in a box) are not.
fn placed_apart(a : Line, b : Line) -> Bool {
  let placed = (item : Item) => item.ctx.placed is Some(_) && !item.ctx.label
  // Text in the canvas itself, not placed (a title under its section
  // label), is of what the canvas shows.
  let in_canvas = (line : Line, other : Line) => {
    other.items
    .iter()
    .any(p => {
      p.ctx.placed is Some({ start: Some(start), .. }) &&
      line.items
      .iter()
      .all(item => !placed(item) && item.region.within(start.frame()))
    })
  }
  guard !in_canvas(a, b) && !in_canvas(b, a) else { return false }
  let mut shared = -1
  while shared + 1 < a.marked.length() &&
        shared + 1 < b.marked.length() &&
        a.marked[shared + 1].par == b.marked[shared + 1].par {
    shared += 1
  }
  shared >= 0 &&
  a.marked[shared].index == b.marked[shared].index &&
  (a.items.iter().any(placed) || b.items.iter().any(placed)) &&
  !a.items.iter().any(x => b.items.iter().any(y => same_placed(x, y)))
}

///|
/// Whether an item is above or below the pieces of its equation on the
/// line: it overlaps them from left to right.
fn over_equation(line : Line, item : Item) -> Bool {
  line.items
  .iter()
  .any(i => i.ctx.equation == item.ctx.equation && overlap(i, item))
}

///|
/// Whether two items overlap from left to right by more than a third of the
/// narrower: pieces stacked in an equation, not neighbours that kerning
/// brings together.
fn overlap(a : Item, b : Item) -> Bool {
  let shared = @cmp.minimum(a.x + a.width, b.x + b.width) -
    @cmp.maximum(a.x, b.x)
  shared > @cmp.minimum(a.width, b.width) / 3.0
}

///|
/// The baseline of a line as layout set it (`LineExtent::baseline`), where
/// all its items are on paragraph lines: of the innermost one they are on
/// (an inline box's, if the line is all in it), carried to the items' frame
/// by one of them turned as it is (`downs`), with the line's extent: text
/// that layout raised or lowered is off it.
fn laid_baseline(
  line : Line,
  lines_of : (Item) -> Array[MarkedLine],
  extents : (Int32, Int32) -> LineExtent?,
  downs : (Int32) -> Double?,
) -> (Double, LineExtent)? {
  // Every item is on one, or layout does not tell (a display equation's
  // rows, with math texts on lines of their own).
  let marked = line.items
    .iter()
    .filter(item => !item.ctx.label)
    .map(lines_of)
    .collect()
  guard marked is [first, ..] && marked.iter().all(lines => !lines.is_empty()) else {
    return None
  }
  let mut depth = 0
  while marked
        .iter()
        .all(lines => {
          lines.length() > depth && lines[depth].id == first[depth].id
        }) {
    depth += 1
  }
  guard depth > 0 else { return None }
  let at = first[depth - 1]
  guard extents(at.par, at.index) is Some(extent) else { return None }
  // The item nearest the baseline carries it, against rounding, turned as
  // the line is: not a list item's label, which may be turned.
  let mut best : (Double, Double)? = None
  for item in line.items {
    guard !item.ctx.label && same_angle(item.angle, extent.angle) else {
      continue
    }
    if downs(item.order) is Some(down) {
      let off = extent.baseline - down
      match best {
        Some((o, _)) if o.abs() <= off.abs() => ()
        _ => best = Some((off, item.y + off))
      }
    }
  }
  best.map(pair => (pair.1, extent))
}

///|
/// The baseline of a line: that of its largest text, leaving out
/// subscripts, superscripts and equations; else that of a piece of an
/// equation in it, where layout marks it (`Context::piece`), wherever its
/// glyphs are: a fraction's parts are above and below it, a radical's sign
/// is raised. Else, the baseline that most of its largest pieces share.
fn baseline(line : Line, pieces : Array[Double]) -> Double {
  let mut best : Item? = None
  for item in line.items {
    if item.script == 0 && item.ctx.equation == 0 {
      match best {
        Some(b) if b.size >= item.size => ()
        _ => best = Some(item)
      }
    }
  }
  if best is Some(item) {
    return item.y
  }
  for item in line.items {
    if piece_baseline(pieces, item) is Some(y) {
      return y
    }
  }
  let size = line.items.fold(init=0.0, (m, i) => @cmp.maximum(m, i.size))
  let largest = line.items.filter(i => i.size >= size - 1.0e-6)
  let shared = (y : Double) => {
    largest.iter().filter(i => (i.y - y).abs() <= 1.0e-3 * size).count()
  }
  largest.fold(init=largest[0], (m, i) => {
    if shared(i.y) > shared(m.y) {
      i
    } else {
      m
    }
  }).y
}

///|
/// The top and the bottom of the glyphs of each equation among some items.
fn equation_ink(items : Array[Item]) -> Array[(Int32, Double, Double)] {
  let out : Array[(Int32, Double, Double)] = []
  for item in items {
    guard item.ctx.equation != 0 && item_ink(item) is Some((top, bottom)) else {
      continue
    }
    match out.search_by(e => e.0 == item.ctx.equation) {
      Some(i) => {
        let (equation, a, b) = out[i]
        out[i] = (equation, @cmp.minimum(a, top), @cmp.maximum(b, bottom))
      }
      None => out.push((item.ctx.equation, top, bottom))
    }
  }
  out
}

///|
/// Set the stacked pieces of inline equations in a line, which a run can
/// only show side by side: equations that PowerPoint's equations cannot
/// show stay text (plan §3.4).
///
/// The pieces above and below a rule, within its width, are a fraction's
/// parts: it becomes `num/den`, each part in parentheses where it holds an
/// operator, inner fractions first. Smaller pieces above or below a piece
/// on the baseline are its limits: they become a subscript and a
/// superscript after it.
fn linear_stacks(line : Line, rules : Array[Rule]) -> Unit {
  // The largest size of each equation's items: its base size. A
  // fraction's parts take it at their bar, so it stays as it is.
  let largest : Map[Int32, Double] = Map([])
  for p in line.items {
    largest[p.ctx.equation] = @cmp.maximum(
      largest.get(p.ctx.equation).unwrap_or(0.0),
      p.size,
    )
  }
  let base = (equation : Int32) => largest.get(equation).unwrap_or(0.0)
  let ordered = rules.filter(r => {
    line.items.iter().any(p => p.ctx.equation == r.equation)
  })
  ordered.sort_by((a, b) => (a.x1 - a.x0).compare(b.x1 - b.x0))
  for rule in ordered {
    let size = base(rule.equation)
    let inside = (p : Item) => rule.holds(p, size)
    let above = line.items.filter(p => inside(p) && p.y < rule.y)
    let below = line.items.filter(p => inside(p) && p.y > rule.y)
    guard !above.is_empty() && !below.is_empty() else { continue }
    let part = (pieces : Array[Item], suffix : String) => {
      let text = pieces.map(p => p.text).join("")
      let grouped = text
        .iter()
        .any(c => "+-−±∓=<>≤≥·×÷/, ".contains_char(c))
      pieces.mapi((k, p) => {
        let mut t = p.text
        if grouped && k == 0 {
          t = "(" + t
        }
        if k == pieces.length() - 1 {
          t = t + (if grouped { ")" } else { "" }) + suffix
        }
        // On the rule's line: an enclosing fraction sees it above or below
        // its own rule.
        { ..p, text: t, y: rule.y, size, script: 0, }
      })
    }
    let parts = [..part(above, "/"), ..part(below, "")]
    let first = line.items.search_by(p => inside(p) && p.y != rule.y).unwrap()
    let out = line.items[:first]
      .iter()
      .filter(p => !inside(p) || p.y == rule.y)
      .to_array()
    out.append(parts)
    out.append(
      line.items[first:]
      .iter()
      .filter(p => !inside(p) || p.y == rule.y)
      .to_array(),
    )
    line.items.clear()
    line.items.append(out)
  }
  // Limits: after their base, the lower one first.
  let limit = (p : Item) => {
    let size = base(p.ctx.equation)
    p.ctx.equation != 0 &&
    p.size < script_shrink * size &&
    (p.y - line.y).abs() > script_shift * size
  }
  let on = (p : Item) => {
    p.ctx.equation != 0 &&
    (p.y - line.y).abs() <= script_shift * base(p.ctx.equation)
  }
  let of = (b : Item, p : Item) => {
    on(b) && b.ctx.equation == p.ctx.equation && limit(p) && overlap(b, p)
  }
  // Each limit and the first piece it is a limit of.
  let limits = line.items.filter_map(p => {
    line.items.iter().find_first(b => of(b, p)).map(b => (p, b))
  })
  guard !limits.is_empty() else { return }
  let out = []
  for item in line.items {
    guard !limits.iter().any(l => physical_equal(l.0, item)) else { continue }
    out.push(item)
    let mine = limits.filter(l => physical_equal(l.1, item)).map(l => l.0)
    for l in mine {
      if l.y > line.y {
        l.script = -1
        out.push(l)
      }
    }
    for l in mine {
      if l.y < line.y {
        l.script = 1
        out.push(l)
      }
    }
  }
  line.items.clear()
  line.items.append(out)
}

///|
/// Mark the pieces of inline equations that layout made smaller and raised
/// or lowered (exponents, indices, the parts of a fraction) as superscripts
/// or subscripts, which PowerPoint can show. For an equation that stays
/// text (plan §3.4), that is the closest a run can come.
fn equation_scripts(line : Line) -> Unit {
  for item in line.items {
    guard item.ctx.equation != 0 && item.script == 0 else { continue }
    // The equation's largest piece is its base size.
    let base = line.items.fold(init=0.0, (m, i) => {
      if i.ctx.equation == item.ctx.equation {
        @cmp.maximum(m, i.size)
      } else {
        m
      }
    })
    let dy = item.y - line.y
    if item.size < script_shrink * base && dy.abs() > script_shift * base {
      item.script = if dy < 0.0 { 1 } else { -1 }
    }
  }
}

///|
/// How much smaller than its equation a raised or lowered piece is at most,
/// and how far up or down it is at least, in em, to be shown as a
/// superscript or subscript.
let script_shrink = 0.9

///|
let script_shift = 0.1

///|
/// Give the items of a synthesized subscript or superscript, which layout
/// shrank, the size of the text next to them: the run's baseline shift
/// shrinks them in PowerPoint.
fn restore_script_sizes(line : Line) -> Unit {
  let plain = (i : Item) => i.script == 0 && i.ctx.equation == 0
  for k, item in line.items {
    guard item.script != 0 else { continue }
    let mut base = None
    for j = k - 1; j >= 0 && base is None; j = j - 1 {
      if plain(line.items[j]) {
        base = Some(line.items[j].size)
      }
    }
    for j = k + 1; j < line.items.length() && base is None; j = j + 1 {
      if plain(line.items[j]) {
        base = Some(line.items[j].size)
      }
    }
    // An equation's pieces: the size of the equation's text.
    if base is None && item.ctx.equation != 0 {
      base = line.items
        .iter()
        .filter(i => i.ctx.equation == item.ctx.equation && i.script == 0)
        .map(i => i.size)
        .fold(init=None, (m : Double?, s) => {
          Some(@cmp.maximum(m.unwrap_or(s), s))
        })
    }
    if base is Some(size) && size > item.size {
      item.size = size
    }
  }
}

///|
/// Whether each item is written right to left.
///
/// An item of a paragraph is at the level layout reordered it at
/// (`@library.Mark::BidiLevel`), which a neutral character alone (a
/// bracket at the edge of a span in another direction) or an item of one
/// glyph cannot tell: right to left where it is odd, else left to right
/// unless its glyphs are stored right to left (text layout did not mark).
/// Of other text, layout shapes each item in one direction: glyphs of
/// right-to-left text are stored right to left, so their clusters go
/// backwards. An item of one glyph has the direction of its first strong
/// character, and one without strong characters (spaces, punctuation) that
/// of the items around it if they agree, else the paragraph's (Unicode's
/// rule N1).
fn directions(
  items : Array[Item],
  base_rtl : Bool,
  par_lines : Array[Array[MarkedLine]],
) -> Array[Bool] {
  let own = items.map(item => {
    // Glyphs of text another item has (`Mark::OwnText`) have their
    // clusters clamped to the item's text, empty at the end they were
    // past: in order still, by where they start and then end (a point
    // before a parenthesis of its own, right to left).
    let glyphs = item.source.glyphs
    let n = glyphs.length()
    let key = (k : Int32) => (glyphs[k].range_start, glyphs[k].range_end)
    if item.level != 0 {
      Some(item.level % 2 == 1)
    } else if n >= 2 && key(0) != key(n - 1) {
      Some(key(0) > key(n - 1))
    } else if par_lines.get(item.order) is Some([_, ..]) {
      Some(false)
    } else {
      match @bidi.get_base_direction(item.text) {
        Ltr => Some(false)
        Rtl => Some(true)
        Mixed => None
      }
    }
  })
  own.mapi((i, dir) => {
    match dir {
      Some(rtl) => rtl
      None => {
        let mut before = None
        for j = i - 1; j >= 0 && before is None; j = j - 1 {
          before = own[j]
        }
        let mut after = None
        for j = i + 1; j < own.length() && after is None; j = j + 1 {
          after = own[j]
        }
        match (before, after) {
          (Some(a), Some(b)) if a == b => a
          _ => base_rtl
        }
      }
    }
  })
}

///|
/// The items of a line in reading order.
///
/// Items of one paragraph's lines are in the order layout drew them, which
/// is logical (`@library.Mark::BidiLevel`), and so are the items of a box
/// with one paragraph in the line, where the box is (`laid_order`). Other
/// items (paragraphs side by side in a box, a repeat's copies) are read
/// as drawn: it undoes Unicode's reordering (rule L2) for a paragraph with
/// runs of text against its direction, as a left-to-right paragraph
/// reverses its right-to-left runs, and a right-to-left one reverses the
/// whole line and then its left-to-right runs.
fn reading_order(
  items : Array[Item],
  rtl : Array[Bool],
  base_rtl : Bool,
  par_lines : Array[Array[MarkedLine]],
) -> Array[Item] {
  let stacks = items.map(item => par_lines.get(item.order).unwrap_or([]))
  let all = Array::makei(items.length(), k => k)
  let order = if stacks.iter().all(stack => !stack.is_empty()) &&
    !items.is_empty() {
    let depth = shared_depth(stacks)
    if depth > 0 {
      all.sort_by_key(k => items[k].order)
      laid_order(items, rtl, stacks, all, depth - 1)
    } else {
      side_by_side(items, rtl, stacks, all, 0, base_rtl)
    }
  } else {
    as_drawn(all, rtl, base_rtl)
  }
  // An equation shown as text reads in the order its stacked parts were
  // set in a row (`linear_stacks`), which is that of the line's items, from
  // left to right; right-to-left text in it then reads by its offsets.
  let slots : Map[Int32, Array[Int32]] = Map([])
  for n, k in order {
    let equation = items[k].ctx.equation
    if equation != 0 {
      match slots.get(equation) {
        Some(at) => at.push(n)
        None => slots[equation] = [n]
      }
    }
  }
  let rtl_text = (k : Int32) => items[k].offset >= 0 && items[k].level % 2 == 1
  for _, at in slots {
    let members = at.map(n => order[n])
    members.sort()
    let mut m = 0
    while m < members.length() {
      guard rtl_text(members[m]) else {
        m += 1
        continue
      }
      let mut end = m
      while end < members.length() && rtl_text(members[end]) {
        end += 1
      }
      let run = members[m:end].to_owned()
      run.sort_by_key(k => items[k].offset)
      for r, k in run {
        members[m + r] = k
      }
      m = end
    }
    for m, n in at {
      order[n] = members[m]
    }
  }
  order.map(k => items[k])
}

///|
/// How many paragraph lines, outermost first, all the stacks share
/// (`Line::marked`).
fn shared_depth(stacks : Array[Array[MarkedLine]]) -> Int32 {
  guard stacks is [first, ..] else { return 0 }
  stacks.fold(init=first.length(), (d, stack) => {
    let mut n = 0
    while n < d && n < stack.length() && stack[n].par == first[n].par {
      n += 1
    }
    n
  })
}

///|
/// The items `at` of paragraphs side by side at `depth` of their stacks
/// (a stack's children, in a box or not), in reading order: the
/// paragraphs as drawn (`as_drawn`) in the direction `base_rtl` of what
/// is around them, each as one item in the direction its text reads in,
/// else its own; each in its own order (`laid_order`).
fn side_by_side(
  items : Array[Item],
  rtl : Array[Bool],
  stacks : Array[Array[MarkedLine]],
  at : Array[Int32],
  depth : Int32,
  base_rtl : Bool,
) -> Array[Int32] {
  let groups : Array[Array[Int32]] = []
  for k in at {
    let par = stacks[k][depth].par
    match groups.search_by(g => stacks[g[0]][depth].par == par) {
      Some(n) => groups[n].push(k)
      None => groups.push([k])
    }
  }
  let left = (group : Array[Int32]) => {
    group.fold(init=@double.infinity, (m, k) => @cmp.minimum(m, items[k].x))
  }
  let reads_rtl = groups.map(group => {
    let shown = group.filter(k => {
      !items[k].text.iter().all(c => c.is_whitespace())
    })
    if shown.iter().all(k => rtl[k]) && !shown.is_empty() {
      true
    } else if shown.iter().all(k => !rtl[k]) && !shown.is_empty() {
      false
    } else {
      stacks[group[0]][depth].rtl
    }
  })
  let drawn = Array::makei(groups.length(), n => n)
  drawn.sort_by_key(n => (left(groups[n]), n))
  let order = []
  for n in as_drawn(drawn, reads_rtl, base_rtl) {
    let group = groups[n]
    group.sort_by_key(k => items[k].order)
    order.append(laid_order(items, rtl, stacks, group, depth))
  }
  order
}

///|
/// The items `at` of lines of one paragraph, at `depth` of their stacks
/// (`Line::marked`), in drawing order, in reading order (`reading_order`):
/// the paragraph's own in the order drawn, but texts laid out right to
/// left drawn one after another, and the pieces of one that the line's
/// end splits (trailing whitespace at the paragraph's level), by where
/// their text starts in its paragraph's; each box's where it is.
fn laid_order(
  items : Array[Item],
  rtl : Array[Bool],
  stacks : Array[Array[MarkedLine]],
  at : Array[Int32],
  depth : Int32,
) -> Array[Int32] {
  let order = []
  let mut i = 0
  while i < at.length() {
    let stack = stacks[at[i]]
    let mut j = i + 1
    if stack.length() == depth + 1 {
      // The paragraph's own text.
      guard items[at[i]].offset >= 0 else {
        order.push(at[i])
        i += 1
        continue
      }
      while j < at.length() &&
            stacks[at[j]].length() == depth + 1 &&
            items[at[j]].offset >= 0 {
        j += 1
      }
      // In drawing order where they start alike (copies of a repeat).
      let run = at[i:j].mapi((n, k) => (items[k].offset, n, k))
      run.sort_by_key(entry => (entry.0, entry.1))
      for entry in run {
        order.push(entry.2)
      }
    } else {
      // A box's.
      let object = stack[depth + 1].object
      while j < at.length() &&
            stacks[at[j]].length() > depth + 1 &&
            stacks[at[j]][depth + 1].object == object {
        j += 1
      }
      let inner = at[i:j].to_owned()
      let par = stack[depth + 1].par
      if inner.iter().all(k => stacks[k][depth + 1].par == par) {
        order.append(laid_order(items, rtl, stacks, inner, depth + 1))
      } else {
        order.append(
          side_by_side(
            items,
            rtl,
            stacks,
            inner,
            depth + 1,
            stacks[at[i]][depth].rtl,
          ),
        )
      }
    }
    i = j
  }
  order
}

///|
/// The items `at`, in drawing order, in reading order (`reading_order`).
fn as_drawn(
  at : Array[Int32],
  rtl : Array[Bool],
  base_rtl : Bool,
) -> Array[Int32] {
  let order = at.copy()
  if base_rtl {
    order.rev_in_place()
  }
  let mut i = 0
  while i < order.length() {
    guard rtl[order[i]] != base_rtl else {
      i += 1
      continue
    }
    let mut j = i
    while j < order.length() && rtl[order[j]] != base_rtl {
      j += 1
    }
    for a = i, b = j - 1; a < b; a = a + 1, b = b - 1 {
      order.swap(a, b)
    }
    i = j
  }
  order
}

///|
/// Where the line's text starts and ends, without the punctuation that
/// hangs into the margins: layout aligns the line as if it were not there.
fn Line::extent(self : Line) -> Extent {
  let mut first = 0
  let mut last = 0
  for i, item in self.items {
    if item.x < self.items[first].x {
      first = i
    }
    if item.x + item.width > self.items[last].x + self.items[last].width {
      last = i
    }
  }
  // Right-to-left text hangs at its start, on the left; left-to-right text
  // at its end, on the right.
  let (a, b) = (self.items[first], self.items[last])
  let x0 = if self.rtl[first] { a.x + hang(a, from_end=false) } else { a.x }
  let x1 = if self.rtl[last] {
    b.x + b.width
  } else {
    b.x + b.width - hang(b, from_end=true)
  }
  self.marks.fold(init={ left: x0, right: x1, }, (e, mark) => {
    left: @cmp.minimum(e.left, mark.1.left),
    right: @cmp.maximum(e.right, mark.1.right),
  })
}

///|
/// The gap between two items next to each other on the line, `a` left of
/// `b`, from where `a`'s text ends (`right`) to where `b`'s starts
/// (`left`). The room that an equation takes and draws nothing in is the
/// equation's.
fn Line::gap(
  self : Line,
  a : Item,
  right : Double,
  b : Item,
  left : Double,
) -> Double {
  let mut right = right
  let mut left = left
  if a.ctx.equation != b.ctx.equation {
    for mark in [..self.marks, ..self.spacing] {
      let (equation, extent) = mark
      if equation == a.ctx.equation &&
        extent.right > right &&
        extent.left < left {
        right = extent.right
      }
      if equation == b.ctx.equation &&
        extent.left < left &&
        extent.right > right {
        left = extent.left
      }
    }
  }
  left - right
}

///|
/// The extent of the line's items but those that `skip` picks: a list
/// item's text, without its label.
fn Line::extent_without(self : Line, skip : (Item) -> Bool) -> Extent {
  let kept = self.items.filter(item => !skip(item))
  guard kept.length() < self.items.length() && !kept.is_empty() else {
    return self.extent()
  }
  let extent = kept.fold(
    init=Extent::{ left: @double.infinity, right: -@double.infinity, },
    (e, item) => {
      left: @cmp.minimum(e.left, item.x),
      right: @cmp.maximum(e.right, item.x + item.width),
    },
  )
  // The room of the hidden pieces of the equations kept.
  self.marks.fold(init=extent, (e, mark) => {
    let (equation, room) = mark
    if kept.iter().any(i => i.ctx.equation == equation) {
      {
        left: @cmp.minimum(e.left, room.left),
        right: @cmp.maximum(e.right, room.right),
      }
    } else {
      e
    }
  })
}

///|
/// How far the outermost visible glyph of an item, at the end of its glyphs
/// or at their start, hangs into the margin when hanging punctuation is on,
/// as it is by default (the frames don't record it).
///
/// The factors are upstream's `overhang` (`layout/inline/line.rs`), applied
/// to the glyph that layout kept: a trimmed space has no advance.
fn hang(item : Item, from_end~ : Bool) -> Double {
  let glyphs = item.source.glyphs
  let n = glyphs.length()
  for k in 0..<n {
    let glyph = glyphs[if from_end { n - 1 - k } else { k }]
    let c = glyph_char(item.source, glyph)
    // Past the spaces that layout trimmed.
    if glyph.x_advance.get() == 0.0 || c is Some(' ') {
      continue
    }
    let factor = match c {
      Some('–' | '—') => 0.2
      Some('-' | '\u{ad}') => 0.55
      Some('.' | ',') => 0.8
      Some(';' | ':') => 0.3
      Some('\u{60C}' | '\u{6D4}') => 0.4
      _ => 0.0
    }
    return factor *
      glyph.x_advance.get() *
      item.source.size.to_pt() *
      item.scale
  }
  0.0
}

///|
/// The character at a UTF-8 offset of a string.
/// The character a glyph of the text item starts at: none for a glyph of
/// text another item has (`Mark::OwnText`), whose range is empty.
fn glyph_char(text : @library.TextItem, glyph : @library.Glyph) -> Char? {
  guard glyph.range_start < glyph.range_end else { return None }
  char_at(text.text, glyph.range_start.to_int())
}

///|
fn char_at(text : String, offset : Int32) -> Char? {
  let mut at = 0
  for c in text {
    if at == offset {
      return Some(c)
    }
    guard at < offset else { break }
    at += @bidi.utf8_char_len(c.to_int())
  }
  None
}

///|
/// The distance between the baselines of a paragraph's lines, how many
/// lines each gap between them spans, which line's text size its empty
/// lines are at (0 for the line above, 1 for the one below), and the size
/// they are at where layout tells.
///
/// Typst puts the leading between the lines' extents: a gap is the
/// extent of the line above below its baseline, the leading, and the
/// extent of the line below above its baseline, its text's top edge
/// (`top_edge`) or its equations' rooms beyond it (`equation_growth`). A
/// forced break onto an empty line adds a leading and the empty line's top
/// edge, at the size of the text at the break. Where the lines are of one
/// paragraph, layout tells how many lines a gap spans and how tall its
/// empty lines are (`marked_span`, `marked_leading`), and so the
/// leading and their size. Else the empty lines are at the size of the
/// line above or below, the leading is the least of the gaps less the next
/// line's extent, and a paragraph of two lines takes Typst's default, 0.65em
/// of its largest text, as there is nothing else to tell a wide leading
/// from an empty line. A part of a paragraph (`Whole::leading`) takes
/// the paragraph's leading instead of Typst's default, and a part of one
/// line is spaced by it and its top edge, as Typst set it.
fn line_spacing(
  lines : Array[Line],
  single : Double,
  sizes : Map[Int32, Double],
  part : Double?,
) -> (Double, Array[Int32], Array[Int32], Array[Double?]) {
  let growth = lines.map(line => equation_growth(line, sizes))
  let edges = lines.map(line => top_edge(line, sizes))
  // Each gap without the extents of the lines beside it: its leading, and
  // that of the empty lines in it with their top edges.
  let rests = Array::makei(lines.length() - 1, i => {
    lines[i + 1].y - lines[i].y - growth[i].1 - growth[i + 1].0 - edges[i + 1]
  })
  // How many lines each gap spans, where layout tells (`marked_span`).
  let known = Array::makei(rests.length(), i => marked_span(lines[i]))
  let least = (pick : (Int32) -> Bool) => {
    rests
    .iter()
    .mapi((i, r) => (i, r))
    .filter(entry => entry.1 >= 0.0 && pick(entry.0))
    .fold(init=@double.infinity, (m, entry) => @cmp.minimum(m, entry.1))
  }
  // The leading: layout's, where it tells (`marked_leading`); else the
  // least of the gaps.
  let leading = lines[:rests.length()]
    .iter()
    .filter_map(marked_leading)
    .filter(leading => leading >= 0.0)
    .fold(init=@double.infinity, @cmp.minimum)
  let leading = if !leading.is_inf() {
    leading
  } else if rests.length() >= 2 {
    least(i => known[i] is None)
  } else {
    @double.infinity
  }
  // The paragraph's, for a part of one; else Typst's default leading,
  // 0.65em of the largest text.
  let leading = if leading.is_inf() && part is Some(part) {
    part
  } else if leading.is_inf() {
    0.65 *
    lines.fold(init=0.0, (m, line) => {
      line.items.fold(init=m, (m, item) => {
        @cmp.maximum(m, text_size(sizes, item).abs())
      })
    })
  } else {
    leading
  }
  let sides = rests.map(_ => 0)
  let spans = rests.mapi((i, rest) => {
    let extra = rest - leading
    // Layout's count, its empty lines at their own sizes (`told`).
    if known[i] is Some(span) {
      return span
    }
    let mut span = 1
    for side in 0..<2 {
      let pitch = leading + edges[i + side]
      guard pitch > 0.0 else { continue }
      let m = (extra / pitch).round()
      if m >= 1.0 && (extra - m * pitch).abs() <= 0.05 * pitch {
        span = m.to_int() + 1
        sides[i] = side
        break
      }
    }
    span
  })
  // The most common gap between adjacent lines: a line made taller by
  // large inline content doesn't change it.
  let counts : Map[Int64, Int32] = Map([])
  for i in 0..<rests.length() {
    let g = lines[i + 1].y - lines[i].y
    if spans[i] == 1 && g > 0.0 {
      let key = (g * 100.0).round().to_int64()
      counts[key] = counts.get(key).unwrap_or(0) + 1
    }
  }
  let mut best = None
  for key, count in counts {
    match best {
      Some((k, n)) if n > count || (n == count && k < key) => ()
      _ => best = Some((key, count))
    }
  }
  // Else the smallest gap a line, where layout tells or there are more
  // than two lines, or Typst's default for a paragraph of two lines.
  let smallest = Array::makei(rests.length(), i => {
      if known[i] is Some(_) || lines.length() > 2 {
        (lines[i + 1].y - lines[i].y) / spans[i].to_double()
      } else {
        -1.0
      }
    })
    .iter()
    .filter(g => g > 0.0)
    .fold(init=@double.infinity, @cmp.minimum)
  let spacing = match best {
    Some((key, _)) => key.to_double() / 100.0
    None if !smallest.is_inf() => smallest
    None =>
      match part {
        Some(part) => part + growth[0].0 + edges[0]
        None => single
      }
  }
  // An empty line's size, as layout set it.
  let told = Array::makei(spans.length(), i => {
    match lines[i].gap {
      Some({ between: [first, ..], .. }) => first.empty
      _ => None
    }
  })
  (spacing, spans, sides, told)
}

///|
/// How far a line's inline equations reach above and below its text's
/// edges as Typst sets them (`Line::reach`): the top edge at the cap height
/// of its largest text, an equation's at the size of its text, the bottom
/// edge at the baseline. Typst puts the leading between the lines'
/// extents, so this is what the line adds to the gaps above and below it.
fn equation_growth(line : Line, sizes : Map[Int32, Double]) -> (Double, Double) {
  (@cmp.maximum(0.0, line.reach.0 - top_edge(line, sizes)), line.reach.1)
}

///|
/// The top edge of a line's text as Typst sets it: the cap height of its
/// largest text, an equation's at the size of its text.
fn top_edge(line : Line, sizes : Map[Int32, Double]) -> Double {
  line.items.fold(init=0.0, (m, item) => {
    @cmp.maximum(m, item.face.cap_height * text_size(sizes, item).abs())
  })
}

///|
/// The spacing of a paragraph of one line of the items: Typst's default
/// leading and top edge for the largest, an equation at the size of its
/// text (`sizes`, from `equation_sizes`; its glyphs may be smaller), text
/// before an equation as large. A negative font size draws the text
/// turned; its size is its magnitude.
fn single_spacing(items : Array[Item], sizes : Map[Int32, Double]) -> Double {
  let size = (item : Item) => text_size(sizes, item)
  let big = items.fold(init=items[0], (m, i) => {
    let (a, b) = (size(i).abs(), size(m).abs())
    // An equation's size is scaled down and up again: alike within a
    // rounding error.
    let tie = (a - b).abs() <= 1.0e-9 * @cmp.maximum(a, b)
    if (a > b && !tie) || (tie && i.ctx.equation == 0 && m.ctx.equation != 0) {
      i
    } else {
      m
    }
  })
  (0.65 + big.face.cap_height) * size(big).abs()
}

///|
/// How many single line spacings apart two lines of a paragraph can be: a
/// wide leading stays below it (double spacing is about two), the gap that
/// `v(1fr)` or a stack leaves between loose text does not. A paragraph
/// must not span such a gap, since its line spacing would put the top of
/// its box far above its first line.
let leap_lines = 3.0

///|
/// Split a paragraph where its lines are further apart than a leading
/// sets them (see `leap_lines`).
fn split_at_leaps(
  unit : TextUnit,
  sizes : Map[Int32, Double],
) -> Array[TextUnit] {
  let lines = unit.lines
  let pieces = [[lines[0]]]
  for i in 1..<lines.length() {
    let single = @cmp.maximum(
      single_spacing(lines[i - 1].items, sizes),
      single_spacing(lines[i].items, sizes),
    )
    // The lines of an equation stay together, however tall it is.
    let equation = lines[i].items[0].ctx.equation
    let same = equation != 0 &&
      lines[i - 1].items.iter().any(item => item.ctx.equation == equation)
    // A line's share of it, where layout tells how many lines it spans.
    let gap = (
        lines[i].y -
        lines[i - 1].y -
        equation_growth(lines[i - 1], sizes).1 -
        equation_growth(lines[i], sizes).0
      ) /
      marked_span(lines[i - 1]).unwrap_or(1).to_double()
    // A paragraph's lines go down, their extents apart: a line above the
    // end of the one before is in the next column. Where layout does not
    // tell, the top edge of its text is above the one before's baseline.
    // What a line between draws (an image) is no text: it parts them.
    let (up, parted) = match lines[i - 1].gap {
      Some(gap) =>
        (gap.below.top < gap.above.bottom - position_tolerance, !gap.empty())
      None =>
        (
          lines[i].y - top_edge(lines[i], sizes) <
          lines[i - 1].y - position_tolerance,
          false,
        )
    }
    if parted ||
      (
        !same &&
        (
          gap > leap_lines * single ||
          up ||
          placed_apart(lines[i - 1], lines[i])
        )
      ) {
      pieces.push([lines[i]])
    } else {
      pieces[pieces.length() - 1].push(lines[i])
    }
  }
  guard pieces.length() > 1 else { return [unit] }
  // Text placed on its own apart from the unit's own (a diagram's labels in
  // a paragraph) is not what the unit is.
  let placed = (lines : Array[Line]) => {
    lines
    .iter()
    .all(line => {
      line.logical
      .iter()
      .all(item => item.ctx.placed is Some(_) || item.ctx.label)
    })
  }
  let own = pieces.iter().any(lines => !placed(lines))
  pieces.map(lines => {
    let items = []
    for line in lines {
      items.append(line.logical)
    }
    // A piece's last line has no next line in it.
    lines[lines.length() - 1].gap = None
    let role = if own && placed(lines) { Body } else { unit.role }
    { ..unit, items, lines, role, }
  })
}

///|
/// The distance from each line's baseline to the baseline above, per line
/// of the gap where layout tells it spans empty lines (`marked_span`): the
/// pitch PowerPoint must set it at. The first line's is 0.
fn line_gaps(lines : Array[Line]) -> Array[Double] {
  lines.mapi((i, line) => {
    if i == 0 {
      0.0
    } else {
      (line.y - lines[i - 1].y) /
      marked_span(lines[i - 1]).unwrap_or(1).to_double()
    }
  })
}

///|
/// Where a paragraph of text is parted at a change of pitch: the first line
/// of each part. PowerPoint sets a paragraph's lines one pitch apart, and
/// Typst sets each line its top edge (the cap height of its largest text,
/// or what it holds that is taller, an inline box) and the leading below
/// the line before, so a line of another size is further apart or nearer
/// than the lines before it. Each part is set at its own pitch (`parted`).
/// A part's first line is in no gap of it, so a smaller or larger first
/// line changes nothing to its pitch. A line of larger text is best first
/// in its part, where its gap is in none: where the gap above a line is
/// smaller than the gap above the line before (a smaller line after a
/// larger), the line before goes first in the new part, and a line whose
/// text is larger than its part's first (`top_edge`) starts a part, so
/// that the larger pitch does not set the smaller line's box far above it.
///
/// Only a forced break between lines of text (`mandatory_break`) parts a paragraph:
/// across a soft one PowerPoint would no longer reflow the paragraph as
/// one, nor justify the line before.
fn part_starts(
  lines : Array[Line],
  forced : Array[Bool],
  sizes : Map[Int32, Double],
) -> Array[Int32] {
  let gap = line_gaps(lines)
  let top = lines.map(line => top_edge(line, sizes))
  let starts = [0]
  for i in 1..<lines.length() {
    let start = starts[starts.length() - 1]
    if i - start == 1 {
      if top[i] > top[start] + position_tolerance && forced[i - 1] {
        starts.push(i)
      }
      continue
    }
    guard (gap[i] - gap[i - 1]).abs() > position_tolerance else { continue }
    if gap[i] < gap[i - 1] && forced[i - 2] {
      starts.push(i - 1)
    } else if forced[i - 1] {
      starts.push(i)
    }
  }
  starts
}

///|
/// Split a one-line paragraph where its items are set apart (a footer with
/// `h(1fr)` between its parts) into pieces whose boxes hug them, so that
/// each part stays where it is.
fn split_at_gaps(unit : TextUnit) -> Array[TextUnit] {
  // The line's items are in drawing order.
  guard unit.lines is [line] && line.items.length() > 1 else { return [unit] }
  let (left, right) = equation_reach(line.items)
  let pieces = [[line.items[0]]]
  for i in 1..<line.items.length() {
    let (a, b) = (line.items[i - 1], line.items[i])
    // A list item's label stays with its text, whatever the indent, and
    // a `repeat` with its copies and what it fills between, whatever their
    // gap (a copy that does not fit, an inset).
    // An image between them is in the text (see `image_gap`).
    let apart = line.gap(a, right(a), b, left(b)) >
      gap_apart * @cmp.maximum(a.size, b.size) &&
      image_gap(unit.holes, line, a, b) is None &&
      (b.ctx.equation == 0 || b.ctx.equation != a.ctx.equation) &&
      a.ctx.repeat is None &&
      b.ctx.repeat is None &&
      !(a.ctx.label || b.ctx.label)
    if apart {
      pieces.push([b])
    } else {
      pieces[pieces.length() - 1].push(b)
    }
  }
  guard pieces.length() > 1 else { return [unit] }
  pieces.map(items => {
    // A piece is part of the line as Typst drew it (`split_lines`): its
    // equations reach as far as the line's ink, and end in it where the
    // line's do. It is on a baseline of its own: text can be raised, and a
    // display equation set apart from its number is centred on it.
    let display = items.iter().all(i => i.ctx.display)
    // It takes the rooms of its own equations only.
    let own = (equation : Int32) => {
      items.iter().any(i => i.ctx.equation == equation)
    }
    // The line's items are its own: reading them moves them
    // (`linear_stacks`), the unit's stay as drawn.
    let piece : Line = {
      items: items.copy(),
      rtl: directions(items, unit.rtl, []),
      logical: [],
      reads_rtl: unit.rtl,
      label_rtl: unit.rtl,
      stacks: Map([]),
      x0: items.fold(init=items[0].x, (m, i) => @cmp.minimum(m, i.x)),
      x1: items.fold(init=items[0].x + items[0].width, (m, i) => {
        @cmp.maximum(m, i.x + i.width)
      }),
      marks: line.marks.filter(mark => own(mark.0)),
      // Typst's line is as tall for every piece of it.
      reach: line.reach,
      spacing: line.spacing.filter(mark => own(mark.0)),
      bare: line.bare.filter(room => own(room.equation)),
      marked: line.marked,
      read_marked: line.read_marked,
      gap: None,
      laid: line.laid,
      y: 0.0,
      equations: line.equations.filter(ink => own(ink.0)),
    }
    for mark in piece.marks {
      piece.x0 = @cmp.minimum(piece.x0, mark.1.left)
      piece.x1 = @cmp.maximum(piece.x1, mark.1.right)
    }
    // A piece of a line is on its baseline where layout tells and some of
    // it is on it; a piece set apart raised or lowered is where it is.
    piece.laid = line.laid &&
      items
      .iter()
      .any(item => item.lift is Some(lift) && lift.abs() <= position_tolerance)
    piece.y = if piece.laid { line.y } else { baseline(piece, unit.pieces) }
    piece.logical = reading_order(items, piece.rtl, unit.rtl, [])
    {
      ..unit,
      items,
      rooms: unit.rooms.filter(room => own(room.equation)),
      lines: [piece],
      par: None,
      // A display equation keeps its column; its number hugs its text.
      hug: !display,
    }
  })
}

///|
/// Where each item of a line starts and ends, an equation's as wide as the
/// equation: a fraction's narrow numerator, drawn first, is not where the
/// fraction starts. For the gaps between items of different equations, or
/// an equation and text (`split_at_gaps`, `Line::spaced`).
fn equation_reach(items : Array[Item]) -> ((Item) -> Double, (Item) -> Double) {
  let reach : Map[Int32, (Double, Double)] = Map([])
  for item in items {
    if item.ctx.equation != 0 {
      let (x0, x1) = reach
        .get(item.ctx.equation)
        .unwrap_or((item.x, item.x + item.width))
      reach[item.ctx.equation] = (
        @cmp.minimum(x0, item.x),
        @cmp.maximum(x1, item.x + item.width),
      )
    }
  }
  (
    item => reach.get(item.ctx.equation).map(r => r.0).unwrap_or(item.x),
    item => {
      reach.get(item.ctx.equation).map(r => r.1).unwrap_or(item.x + item.width)
    },
  )
}

///|
/// The gap between two items of a line that a space stands for (a heading's
/// number and its text, `h`), in em; smaller gaps are kerning.
let space_gap = 0.2

///|
/// Whether the line ends in a break that its text shows: after a space, a
/// hyphen or a zero-width space. Other breaks are forced, unless the next
/// word did not fit.
fn Line::shows_break(self : Line) -> Bool {
  let text = self.last_text().text
  text.has_suffix(" ") ||
  text.has_suffix("\u{AD}") ||
  text.has_suffix("-") ||
  text.has_suffix("\u{200B}")
}

///|
/// The last item of the line in reading order with text: an item whose
/// text another item has (`Mark::OwnText`) keeps only its room.
fn Line::last_text(self : Line) -> Item {
  let logical = self.logical
  for k = logical.length() - 1; k > 0; k = k - 1 {
    if logical[k].text != "" {
      return logical[k]
    }
  }
  logical[0]
}

///|
/// How much narrower layout made the line's spaces than the font has them,
/// in points, and negative where it made them wider: Typst shrinks or
/// stretches spaces to justify a line, PowerPoint sets them as they are
/// until it justifies the line itself.
fn Line::shrink(self : Line) -> Double {
  let mut shrink = 0.0
  for item in self.items {
    let font = item.source.font
    let to_pt = item.source.size.to_pt() * item.scale
    for glyph in item.source.glyphs {
      let advance = glyph.x_advance.get()
      // A space that layout trimmed at the end of the line has no advance.
      guard advance > 0.0 &&
        glyph_char(item.source, glyph) is Some(' ' | '\u{A0}' | '\u{3000}') &&
        font.x_advance(glyph.id) is Some(natural) else {
        continue
      }
      // Tracking widens spaces too, in PowerPoint as well.
      shrink += (natural.get() + item.tracking.unwrap_or(0.0) - advance) * to_pt
    }
  }
  shrink
}

///|
/// Whether layout justified the line: it changed the width of its spaces,
/// or of most of its CJK ideographs where they have no spaces, from the
/// font's. Kerning and CJK-Latin spacing change other glyphs, and few
/// ideographs.
fn Line::stretched(self : Line) -> Bool {
  let mut ideographs = 0
  let mut adjusted = 0
  for item in self.items {
    let font = item.source.font
    for glyph in item.source.glyphs {
      let advance = glyph.x_advance.get()
      guard advance > 0.0 && font.x_advance(glyph.id) is Some(natural) else {
        continue
      }
      let changed = (natural.get() + item.tracking.unwrap_or(0.0) - advance).abs() >
        1.0e-3
      match glyph_char(item.source, glyph) {
        Some(' ' | '\u{A0}' | '\u{3000}') => if changed { return true }
        Some(c) if is_ideograph(c) => {
          ideographs += 1
          if changed {
            adjusted += 1
          }
        }
        _ => ()
      }
    }
  }
  ideographs > 0 && 2 * adjusted > ideographs
}

///|
/// Whether a character is a Han ideograph or kana, which Typst justifies
/// by spacing them out.
fn is_ideograph(c : Char) -> Bool {
  c
  is ('\u{3040}'..<='\u{30FF}'
  | '\u{3400}'..<='\u{4DBF}'
  | '\u{4E00}'..<='\u{9FFF}'
  | '\u{F900}'..<='\u{FAFF}'
  | '\u{20000}'..<='\u{3FFFF}')
}

///|
/// The width of the space that layout trimmed at the end of the line, as
/// the font has it: what PowerPoint puts before a word it fits there.
fn Line::trailing_space(self : Line) -> Double {
  let item = self.last_text()
  let to_pt = item.source.size.to_pt() * item.scale
  let mut width = 0.0
  for glyph in item.source.glyphs {
    if glyph.x_advance.get() == 0.0 &&
      glyph_char(item.source, glyph) is Some(' ') &&
      item.source.font.x_advance(glyph.id) is Some(natural) {
      width = natural.get() * to_pt
    }
  }
  width
}

///|
/// An item that is a copy, or part of a copy, of the body that `repeat`
/// lays out to fill its room (an outline entry's dots), or that is next to
/// such copies on its line.
priv struct Fill {
  /// The `repeat` block the item is in; `None` for an item next to its
  /// copies.
  repeat : Block?
  /// The letter spacing of the item's last character, in points (as
  /// PowerPoint keeps it, in hundredths). For an item that ends a copy,
  /// the room up to what follows it in reading order, with what Typst
  /// adds to its last glyph's advance (tracking): the copies keep their
  /// pitch. Else 0, but for text read just before the copies that ends
  /// in a space: the room from it to the copies, with what Typst added to
  /// the space (none at the end of its run).
  room : Double
  /// The letter spacing added to the item's first character: for the
  /// copy read first, when it starts with a space and the text before
  /// does not end in one, the room from that text to it.
  lead : Double
  /// What Typst adds to the advance of the last character of an item that
  /// ends a copy (tracking), in points; part of `room`.
  extra : Double
  /// What Typst adds to the advance of the other characters of a copy
  /// (tracking, which short copies do not show by themselves), in points.
  inner : Double
  /// Whether the next item in `items` starts another copy of the same
  /// `repeat`: there the room is the letter spacing, and no space.
  copy_ends : Bool
}

///|
/// The items of the line that are copies of a `repeat`'s body, and the
/// text read just before and after them, by index in `items` (`Fill`).
/// The copies of one `repeat` are the same frame placed side by side, so
/// its items on the line repeat with the period of the body's items.
fn Line::fills(self : Line) -> Array[Fill?] {
  let items = self.items
  let n = items.length()
  let fills : Array[Fill?] = Array::make(n, None)
  let repeat_of = (k : Int32) => {
    match items[k].ctx {
      { repeat: Some(block), equation: 0, .. } => Some(block)
      _ => None
    }
  }
  // In hundredths of a point.
  let round = (x : Double) => (x * 100.0).round() / 100.0
  let gap = (a : Int32, b : Int32) => items[b].x - items[a].x - items[a].width
  // The item's glyphs that own text, or all where none does.
  let owned = (k : Int32) => {
    let glyphs = items[k].source.glyphs
    let owned = glyphs.filter(g => g.range_start < g.range_end)
    if owned.is_empty() {
      glyphs[:]
    } else {
      owned[:]
    }
  }
  // What Typst adds to the advance of the item's last character.
  let extra = (k : Int32) => {
    let item = items[k]
    let glyphs = owned(k)
    guard glyphs.length() > 0 else { return 0.0 }
    let last = glyphs.fold(init=glyphs[0], (m, g) => {
      if g.range_start > m.range_start {
        g
      } else {
        m
      }
    })
    match item.source.font.x_advance(last.id) {
      Some(natural) => (last.x_advance.get() - natural.get()) * item.size
      None => 0.0
    }
  }
  // What Typst adds to the advance of each character of the item but its
  // last, on average.
  let inner = (k : Int32) => {
    let item = items[k]
    let glyphs = owned(k)
    guard glyphs.length() >= 2 else { return 0.0 }
    let last = glyphs.fold(init=glyphs[0].range_start, (m, g) => {
      if g.range_start > m {
        g.range_start
      } else {
        m
      }
    })
    let mut sum = 0.0
    let mut count = 0
    for g in glyphs {
      if g.range_start != last &&
        item.source.font.x_advance(g.id) is Some(natural) {
        sum += (g.x_advance.get() - natural.get()) * item.size
        count += 1
      }
    }
    if count == 0 {
      0.0
    } else {
      sum / count.to_double()
    }
  }
  let mut start = 0
  while start < n {
    guard repeat_of(start) is Some(repeat) else {
      start += 1
      continue
    }
    let mut end = start + 1
    while end < n && repeat_of(end) is Some(b) && physical_equal(b, repeat) {
      end += 1
    }
    let count = end - start
    // The body's items: the shortest period of the items' texts.
    let period = (1)
      .until(count, inclusive=true)
      .find_first(p => {
        count % p == 0 &&
        start.until(end - p).all(k => items[k].text == items[k + p].text)
      })
      .unwrap_or(count)
    // An item with no text of its own (a mark raised apart from its
    // letter) is not written: what falls to it falls to the nearest item of
    // its copy that has text, toward the copy's inside.
    let spoken = (k : Int32, step : Int32) => {
      let lo = start + (k - start) / period * period
      let hi = lo + period
      let mut i = k
      while i >= lo && i < hi && items[i].text == "" {
        i += step
      }
      if i >= lo && i < hi {
        i
      } else {
        k
      }
    }
    let rtl = self.rtl[start
      .until(end)
      .find_first(k => items[k].text != "")
      .unwrap_or(start)]
    for k in start..<end {
      let copy_ends = (k - start + 1) % period == 0 && k + 1 < end
      // Inside a copy, what Typst added to its items' last character
      // (tracking, where fallback split a run into items).
      let extra = round(extra(k))
      fills[k] = Some({
        repeat: Some(repeat),
        room: extra,
        lead: 0.0,
        extra,
        inner: round(inner(k)),
        copy_ends,
      })
    }
    // The room between copies, and from the last copy in reading order to
    // text that starts with a space, follows the copy read first: the
    // item before in `items`, or after if they are right to left.
    let (first, last, before, after) = if rtl {
      (spoken(end - 1, -1), spoken(start, 1), end, start - 1)
    } else {
      (spoken(start, 1), spoken(end - 1, -1), start - 1, end)
    }
    for c in 1..<(count / period) {
      let next = start + c * period
      let ends = if rtl { spoken(next, 1) } else { spoken(next - 1, -1) }
      let room = if rtl { gap(next - 1, ends) } else { gap(ends, next) }
      if fills[ends] is Some(fill) {
        fills[ends] = Some({ ..fill, room: round(fill.room + room), })
      }
    }
    // Where a space faces the room, no space stands for it
    // (`Line::spaced`): it is letter spacing.
    if after >= 0 && after < n && repeat_of(after) is None {
      if (items[after].text.has_prefix(" ") || items[last].text.has_suffix(" ")) &&
        fills[last] is Some(fill) {
        let room = if rtl { gap(after, last) } else { gap(last, after) }
        fills[last] = Some({ ..fill, room: round(fill.room + room), })
      }
    }
    if before >= 0 && before < n && repeat_of(before) is None {
      let room = if rtl { gap(first, before) } else { gap(before, first) }
      if items[before].text.has_suffix(" ") {
        let extra = extra(before)
        fills[before] = Some({
          repeat: None,
          room: round(extra + room),
          lead: 0.0,
          extra: round(extra),
          inner: 0.0,
          copy_ends: false,
        })
      } else if items[first].text.has_prefix(" ") && fills[first] is Some(fill) {
        // On the copy's own space, not on the text before (a letter that
        // joins, a decoration).
        fills[first] = Some({ ..fill, lead: round(room), })
      }
    }
    start = end
  }
  fills
}

///|
/// Whether a `repeat` fills part of the line, its copies text or
/// equations (which keep no pitch: PowerPoint places each).
fn Line::filled(self : Line) -> Bool {
  self.items.iter().any(item => item.ctx.repeat is Some(_))
}

///|
/// Whether two items are next to each other on the line, and where: the
/// gap after the `k`th of the items that show something (no text of their
/// own and no width: a mark whose cluster another item has), from left to
/// right, and the items on its sides. An object is one, however its items
/// are drawn (a fraction's parts, a box's styled words): a paragraph in
/// the deepest one the two share (an inline box's, a stack's child, also
/// in a box), or an equation in that paragraph's own text. The
/// item at its end in reading order is next to what is beside it.
fn Line::adjacent(self : Line) -> (Item, Item) -> (Int32, Item, Item)? {
  let items = self.items
  let empty = (item : Item) => item.text.is_empty() && item.width == 0.0
  let shown = Array::makei(items.length(), k => k).filter(k => !empty(items[k]))
  let index = (item : Item) => {
    shown.search_by(k => physical_equal(items[k], item)).unwrap_or(-1)
  }
  let stack = (i : Int32) => {
    let item = items[shown[i]]
    if item.ctx.label {
      []
    } else {
      self.stacks.get(item.order).unwrap_or([])
    }
  }
  // The object item `i` is in, as one of the paragraph lines both stacks
  // share (`depth` of them).
  let unit = (i : Int32, shared : Array[MarkedLine], depth : Int32) => {
    let stack = stack(i)
    guard stack.length() >= depth &&
      (0).until(depth).all(d => stack[d].par == shared[d].par) else {
      return None
    }
    // The paragraph it is in there: a box's, or a stack child's in it.
    let inner = stack.get(depth).map(line => line.par)
    // An equation is one, unless it is all in one box (text in it can be
    // a paragraph of its own).
    let equation = items[shown[i]].ctx.equation
    guard equation != 0 else { return inner }
    let boxed = inner is Some(_) &&
      shown
      .iter()
      .all(k => {
        items[k].ctx.equation != equation ||
        (
          self.stacks.get(items[k].order).unwrap_or([]) is line &&
          line.length() > depth &&
          (0).until(depth).all(d => line[d].par == shared[d].par) &&
          Some(line[depth].par) == inner
        )
      })
    if boxed {
      inner
    } else {
      Some(-1000000 - equation)
    }
  }
  let span = (i : Int32, shared : Array[MarkedLine], depth : Int32) => {
    guard unit(i, shared, depth) is Some(u) else { return (i, i) }
    let mut lo = i
    while lo > 0 && unit(lo - 1, shared, depth) == Some(u) {
      lo -= 1
    }
    let mut hi = i
    while hi < shown.length() - 1 && unit(hi + 1, shared, depth) == Some(u) {
      hi += 1
    }
    (lo, hi)
  }
  let at = (k : Int32) => Some((k, items[shown[k]], items[shown[k + 1]]))
  (a, b) => {
    let (i, j) = (index(a), index(b))
    guard i >= 0 && j >= 0 else { return None }
    if (i - j).abs() == 1 {
      return at(@cmp.minimum(i, j))
    }
    let (si, sj) = (stack(i), stack(j))
    let mut depth = 0
    while depth < si.length() &&
          depth < sj.length() &&
          si[depth].par == sj[depth].par {
      depth += 1
    }
    // Lines of no paragraph (a label's) share none.
    guard depth > 0 || (si.length() > 0 && sj.length() > 0) else { return None }
    let (ui, uj) = (unit(i, si, depth), unit(j, si, depth))
    // Two items of an equation, or of a box, in the paragraph's text.
    if ui == uj && (ui is Some(_) || a.ctx.equation == b.ctx.equation) {
      return None
    }
    let ((lo_a, hi_a), (lo_b, hi_b)) = (span(i, si, depth), span(j, si, depth))
    if hi_a + 1 == lo_b {
      at(hi_a)
    } else if hi_b + 1 == lo_a {
      at(hi_b)
    } else {
      None
    }
  }
}

///|
/// The width of the gap between two items that follow each other in
/// reading order, if a space stands for it: they are next to each other on
/// the line, far enough apart, and neither has a space there. The gap of
/// an item in an inline box that the other is not in starts at the box's
/// edge: the box's inset is no space. The copies of a `repeat` (an
/// outline's dots) are not spaced: the room after each is its letter
/// spacing (`Line::fills`). The room before and after them is a space
/// however narrow, inset included: they fill their box. Items that show
/// nothing (no text of their own and no width: a mark whose cluster
/// another item has) are between none. An equation's items are one
/// object: its first or last, in reading order, is next to what is beside
/// the equation. Items next to each other in
/// reading order that are not on the line have no gap (runs that the
/// Unicode bidi algorithm reversed around spacing between them: numbers
/// in Arabic text with `h` between them).
fn Line::spaced(self : Line) -> (Item, Item) -> Double? {
  // Gaps between the items that show something, by `Line::adjacent`.
  let items = self.items
  let (reach_left, reach_right) = equation_reach(items)
  let fills = self.fills()
  let empty = (item : Item) => item.text.is_empty() && item.width == 0.0
  let shown = Array::makei(items.length(), k => k).filter(k => !empty(items[k]))
  let gaps = Array::makei(@cmp.maximum(shown.length() - 1, 0), s => {
    let (i, i1) = (shown[s], shown[s + 1])
    let (a, b) = (items[i], items[i1])
    let (fa, fb) = (a.region.frame(), b.region.frame())
    // Where the items' frames end, or an equation's whole width where
    // its ink reaches further (a fraction's narrow numerator in a frame
    // of its own), not into a box around it. A `repeat`'s copies fill its
    // box, so the room up to them is the box's inset too, and any of it is
    // kept.
    let apart = a.ctx.equation != b.ctx.equation
    let copy = (fill : Fill?) => fill is Some({ repeat: Some(_), .. })
    let (copy_a, copy_b) = (copy(fills[i]), copy(fills[i1]))
    let right = if fb.within(fa) || copy_a {
      a.x + a.width
    } else {
      a.frame_x.right
    }
    let right = if apart && a.ctx.equation != 0 {
      @cmp.maximum(right, reach_right(a))
    } else {
      right
    }
    let left = if fa.within(fb) || copy_b { b.x } else { b.frame_x.left }
    let left = if apart && b.ctx.equation != 0 {
      @cmp.minimum(left, reach_left(b))
    } else {
      left
    }
    let gap = self.gap(a, right, b, left)
    // Room inside a copy is kept however narrow, as at the copies' ends.
    let least = if copy_a || copy_b {
      position_tolerance
    } else {
      space_gap * @cmp.maximum(a.size, b.size)
    }
    // The ends of the items that face each other: the start of one that
    // is right to left is on its right.
    let a_space = if self.rtl[i] {
      a.text.has_prefix(" ")
    } else {
      a.text.has_suffix(" ")
    }
    let b_space = if self.rtl[i1] {
      b.text.has_suffix(" ")
    } else {
      b.text.has_prefix(" ")
    }
    let spaced = gap > least &&
      // The end of a copy is on an item that shows nothing (its last
      // mark's) too.
      !i.until(i1).any(k => fills[k] is Some({ copy_ends: true, .. })) &&
      !a_space &&
      !b_space
    if spaced {
      Some(gap)
    } else {
      None
    }
  })
  let adjacent = self.adjacent()
  (a, b) => adjacent(a, b).bind(at => gaps[at.0])
}
