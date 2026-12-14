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
  mut x0 : Double
  mut x1 : Double
  /// The baseline: that of the line's text, not of raised or lowered parts.
  mut y : Double
  /// The baselines of the inline equations that end in the line, where
  /// their end tags are their glyphs' (`EquationEnd`).
  ends : Map[Int32, Double]
  /// The baseline of each equation in the line, as its structure says
  /// (`item_places`): the one most of its pieces in the line say.
  bases : Map[Int32, Double]
  /// The top and the bottom of each equation's glyphs in the line, by its
  /// equation (`Context::equation`), inline or display, as Typst drew
  /// them: the items of a stacked part move to its line (`linear_stacks`).
  mut equations : Array[(Int32, Double, Double)]
  /// The room that the line's equations take, by equation (`Room`): their
  /// hidden pieces, and the pieces of inline equations with the spacing at
  /// their ends.
  marks : Array[(Int32, Extent)]
  /// The spacing after pieces of inline equations that layout gives the
  /// paragraph as items of their own, by equation: it is the equation's
  /// (`Line::gap`), and in no extent, as a line's end trims it.
  spacing : Array[(Int32, Extent)]
}

///|
/// Split a paragraph's items into lines, as Typst drew them: splitting the
/// paragraph further reads them so (`split_at_leaps`, `split_at_surfaces`,
/// `split_at_gaps`); `read_lines` then reads each piece's for runs.
///
/// Items are drawn line by line. An item starts a new line when it is a line
/// down; the pieces of an equation, placed freely, stay on the line of the
/// piece before unless layout broke the equation there. `base_rtl` is the
/// paragraph's direction.
fn split_lines(
  items : Array[Item],
  base_rtl : Bool,
  rules : Array[Rule],
  ends : Map[Int32, EquationEnd],
  shapes : Map[Int32, EquationShape],
  sizes : Map[Int32, Double],
  rooms : Array[Room],
) -> Array[Line] {
  let lines : Array[Line] = []
  let places = item_places(items, rules, ends, shapes)
  // The pieces of equations the last line has, and the baselines its
  // items' pieces say, by line.
  let held : Set[(Int32, Int32)] = Set([])
  let found : Array[Array[(Int32, Double, Double)]] = []
  for i, item in items {
    // Text after an equation goes on from the equation's baseline, where
    // its end tag is: its first glyph, a line's start, may be far above
    // it (a tall fraction's numerator). A line with text keeps the text's
    // (an equation in a raised box).
    let previous = if i > 0 { items[i - 1].ctx.equation } else { 0 }
    if previous != 0 &&
      item.ctx.equation != previous &&
      ends.get(previous) is Some(end) &&
      lines.last() is Some(line) &&
      line.items.iter().all(other => other.ctx.equation != 0) {
      line.y = end.y
    }
    match lines.last() {
      Some(line) if continues_line(
          line, items, i, places, held, rules, ends, shapes, sizes,
        ) => {
        line.items.push(item)
        line.x0 = @cmp.minimum(line.x0, item.x)
        line.x1 = @cmp.maximum(line.x1, item.x + item.width)
      }
      _ => {
        held.clear()
        found.push([])
        lines.push({
          items: [item],
          rtl: [],
          logical: [],
          equations: [],
          ends: Map([]),
          bases: Map([]),
          x0: item.x,
          x1: item.x + item.width,
          y: places[i].bind(p => p.baseline).unwrap_or(item.y),
          marks: [],
          spacing: [],
        })
      }
    }
    if places[i] is Some({ piece: Some(piece), baseline, .. }) {
      // One say for each piece.
      if baseline is Some(y) && !held.contains((item.ctx.equation, piece)) {
        found[lines.length() - 1].push((item.ctx.equation, y, item.size.abs()))
      }
      held.insert((item.ctx.equation, piece))
    }
  }
  // The line each equation ends in, whose baseline Typst marked.
  let last : Map[Int32, Int32] = Map([])
  for i, line in lines {
    for item in line.items {
      last[item.ctx.equation] = i
    }
  }
  for i, line in lines {
    // Of an equation's pieces' baselines, the one most say (within a
    // thousandth of their text's size), of as many the highest on the
    // page (the least `y`).
    let said = found[i].copy()
    said.sort_by((a, b) => {
      if a.0 != b.0 {
        a.0.compare(b.0)
      } else {
        a.1.compare(b.1)
      }
    })
    let mut start = 0
    let mut best : (Int32, Int32)? = None
    for k in 1..<=said.length() {
      if k == said.length() ||
        said[k].0 != said[start].0 ||
        said[k].1 - said[start].1 > 1.0e-3 * said[start].2 {
        let equation = said[start].0
        match best {
          Some((first, n)) if said[first].0 == equation && n >= k - start => ()
          _ => {
            best = Some((start, k - start))
            line.bases[equation] = said[start].1
          }
        }
        start = k
      }
    }
    drawing_order(line.items)
    line.equations = equation_ink(line.items)
    for ink in line.equations {
      if last.get(ink.0) == Some(i) && ends.get(ink.0) is Some(end) {
        line.ends[ink.0] = end.y
      }
    }
    line.y = baseline(line, rules)
  }
  // A hidden piece is on the line of its equation, wherever it is in it (a
  // numerator, a limit). Of an equation of several rows, it is on the row
  // whose baseline it spans (a fraction, a matrix), or else the row whose
  // baseline is near its own: within half an em, as a script's are, while
  // rows are more than an em apart. A row that is all hidden has no line,
  // and its pieces are on none. A piece of an inline equation is on the
  // line whose baseline is within an em of its own: its bottom may be its
  // baseline (`layout_equation_inline` trims its descent), and the line's
  // baseline a glyph's below it (a fraction alone), while lines are more
  // than an em apart. A piece with no glyph of its own (hidden) is on its
  // line too, whatever the line holds.
  for room in rooms {
    let holding = lines.filter(line => {
      !room.hidden ||
      line.items.iter().any(i => i.ctx.equation == room.equation)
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
    guard best is Some(line) else { continue }
    line.marks.push((room.equation, { left: room.x0, right: room.x1, }))
    line.x0 = @cmp.minimum(line.x0, room.x0)
    line.x1 = @cmp.maximum(line.x1, room.x1)
    if room.after is Some(after) {
      line.spacing.push((room.equation, after))
    }
  }
  for line in lines {
    line.rtl = directions(line.items, base_rtl)
    line.logical = reading_order(line.items, line.rtl, base_rtl)
  }
  lines
}

///|
/// Read the lines of a paragraph, split as far as it is, as runs show
/// them: the stacked pieces of equations that stay text side by side
/// (`linear_stacks`), and synthesized scripts at the size of the text
/// beside them in their piece (`restore_script_sizes`). Until then the
/// lines are as Typst drew them (`split_lines`).
fn read_lines(unit : TextUnit) -> Unit {
  for line in unit.lines {
    linear_stacks(line, unit.rules)
    equation_scripts(line)
    restore_script_sizes(line)
    line.rtl = directions(line.items, unit.rtl)
    line.logical = reading_order(line.items, line.rtl, unit.rtl)
  }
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
  // A stable insertion sort: lines have few items.
  for i in 1..<groups.length() {
    let mut j = i
    while j > 0 && left(groups[j - 1]) > left(groups[j]) {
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
  places : Array[ItemPlace?],
  held : Set[(Int32, Int32)],
  rules : Array[Rule],
  ends : Map[Int32, EquationEnd],
  shapes : Map[Int32, EquationShape],
  sizes : Map[Int32, Double],
) -> Bool {
  let item = items[i]
  let size = line.items.fold(init=item.size, (m, i) => @cmp.maximum(m, i.size))
  let equation = item.ctx.equation
  let before = items[i - 1]
  // Layout's rows of a broken equation are lines of their own.
  if equation != 0 &&
    before.ctx.equation == equation &&
    before.ctx.row >= 0 &&
    item.ctx.row >= 0 &&
    before.ctx.row != item.ctx.row {
    return false
  }
  // An inline equation of several rows or an equation array is one line;
  // a display equation's rows are lines of their own. (The item before
  // is on the line.)
  if items[i - 1].ctx.equation == equation &&
    shapes.get(equation) is Some(shape) {
    if shape.whole {
      return true
    }
    if places[i] is Some({ row: Some(row), .. }) &&
      places[i - 1] is Some({ row: Some(before), .. }) &&
      row != before {
      return false
    }
  }
  // A piece of the equation's row is on one line, at its baseline
  // (`item_places`).
  let piece = places[i].bind(p => p.piece)
  if piece is Some(piece) && held.contains((equation, piece)) {
    return true
  }
  let y = places[i].bind(p => p.baseline).unwrap_or(item.y)
  // Where the structure does not tell, limits and stacked parts are told
  // by where they are; between a display equation's rows, only a
  // fraction's parts, on either side of its bar (content reused).
  let stacked = piece is None &&
    (
      (
        (match shapes.get(equation) {
          Some(shape) => shape.rows == 1
          None => true
        }) &&
        over_equation(line, item)
      ) ||
      across_bar(line, item, rules)
    )
  let dy = y - line.y
  if equation != 0 && items[i - 1].ctx.equation == equation {
    // A limit or a part under the equation's other parts (in a piece the
    // line has, where its structure is known), or a piece further right,
    // such as a tall delimiter that layout assembled with its baseline at
    // its bottom piece's; a broken equation goes on at the start of the
    // next line.
    if dy < line_down * size || stacked || item.x >= line.x1 - line_back * size {
      return true
    }
  } else if equation != 0 &&
    ends.get(equation) is Some(end) &&
    (end.y - line.y).abs() <= 1.0e-3 * text_size(sizes, item) {
    // An equation that ends on the line's baseline, as its end tag says,
    // however far above or below it its first glyph is.
    return true
  }
  dy < line_down * size &&
  dy > -line_up * size &&
  !(item.x < line.x1 - line_back * size && dy > line_step * size)
}

///|
/// Where an item is in its equation's structure (`item_places`), as far
/// as its glyphs' sources tell.
priv struct ItemPlace {
  /// The piece of the row it is in (`EquationShape::pieces`).
  piece : Int32?
  /// The row it is in.
  row : Int32?
  /// Its piece's baseline, where its glyphs may be off it.
  baseline : Double?
}

///|
/// The piece of its equation's top-level row each item is in
/// (`EquationShape`), as its glyphs' sources say, and the piece's
/// baseline: a piece of one item has its glyph's; a fraction's is
/// `AxisHeight` below the bar that holds its parts (`Rule::below`); a
/// piece with a base on the baseline has its base's; another piece of
/// more than one item (a matrix, whose assembled delimiters have their
/// baselines at their bottom pieces), or a glyph that may be off the
/// baseline, is on the line of the next piece in its row where Typst
/// cannot break between them (`RowPiece::breaks`), so at that piece's
/// baseline, else at the equation's end tag's, in its last row. A source
/// drawn in several pieces (content reused) tells none of them; in several
/// rows, no row. Each piece is resolved once.
fn item_places(
  items : Array[Item],
  rules : Array[Rule],
  ends : Map[Int32, EquationEnd],
  shapes : Map[Int32, EquationShape],
) -> Array[ItemPlace?] {
  // The piece and the row each item's sources tell.
  let told : Array[(Int32?, Int32?)?] = items.map(item => {
    guard shapes.get(item.ctx.equation) is Some(shape) else { return None }
    let mut found = None
    for glyph in item.source.glyphs {
      guard shape.places.get(glyph.span) is Some(ids) else { continue }
      let piece = if ids.iter().all(id => id == ids[0]) {
        Some(ids[0])
      } else {
        None
      }
      let row = shape.pieces[ids[0]].row
      let row = if ids.iter().all(id => shape.pieces[id].row == row) {
        Some(row)
      } else {
        None
      }
      found = Some((piece, row))
      if piece is Some(_) {
        break
      }
    }
    found
  })
  // Each piece's items, in drawing order.
  let members : Map[(Int32, Int32), Array[Item]] = Map([])
  for i, item in items {
    if told[i] is Some((Some(id), _)) {
      let key = (item.ctx.equation, id)
      match members.get(key) {
        Some(list) => list.push(item)
        None => members[key] = [item]
      }
    }
  }
  // Fractions' bars, by their source.
  let bars : Map[@syntax.Span, Array[Rule]] = Map([])
  for rule in rules {
    if rule.below is Some(_) && !rule.span.is_detached() {
      match bars.get(rule.span) {
        Some(list) => list.push(rule)
        None => bars[rule.span] = [rule]
      }
    }
  }
  // A piece's baseline from its own glyphs or its bar, where they tell it.
  let direct : Map[(Int32, Int32), Double] = Map([])
  for key, parts in members {
    let (equation, id) = key
    guard shapes.get(equation) is Some(shape) else { continue }
    let piece = shape.pieces[id]
    if parts is [only] && !piece.off {
      direct[key] = only.y
      continue
    }
    // Its bar: of those of its source that hold its parts above and
    // below, the widest, as a fraction holds the fractions in it.
    let mut bar : Rule? = None
    for rule in bars.get(piece.span).unwrap_or([]) {
      if rule.equation == equation &&
        parts.iter().any(p => rule.holds(p, p.size) && p.y < rule.y) &&
        parts.iter().any(p => rule.holds(p, p.size) && p.y > rule.y) &&
        !(bar is Some(b) && b.x1 - b.x0 >= rule.x1 - rule.x0) {
        bar = Some(rule)
      }
    }
    if bar is Some(bar) {
      direct[key] = bar.y + bar.below.unwrap()
      continue
    }
    if piece.base is Some(base) {
      for part in parts {
        if part.source.glyphs.iter().any(g => g.span == base) {
          direct[key] = part.y
          break
        }
      }
    }
  }
  // The rest: at the next piece in its row, if Typst cannot break
  // between them (it breaks only after a piece that `breaks`); at the
  // end tag's, if the row is the last and nothing after it can break.
  let baseline_of = (equation : Int32, id : Int32) => {
    guard direct.get((equation, id)) is None else { direct.get((equation, id)) }
    guard shapes.get(equation) is Some(shape) else { return None }
    let row = shape.pieces[id].row
    let mut k = id
    while true {
      if shape.pieces[k].breaks {
        return None
      }
      k += 1
      if k >= shape.pieces.length() || shape.pieces[k].row != row {
        break
      }
      if direct.get((equation, k)) is Some(y) {
        return Some(y)
      }
    }
    if row == shape.rows - 1 {
      ends.get(equation).map(end => end.y)
    } else {
      None
    }
  }
  let baselines : Map[(Int32, Int32), Double?] = Map([])
  items.mapi((i, item) => {
    guard told[i] is Some((piece, row)) else { return None }
    guard piece is Some(id) else {
      return Some({ piece, row, baseline: None, })
    }
    let key = (item.ctx.equation, id)
    let baseline = match baselines.get(key) {
      Some(baseline) => baseline
      None => {
        let baseline = baseline_of(item.ctx.equation, id)
        baselines[key] = baseline
        baseline
      }
    }
    Some({ piece, row, baseline, })
  })
}

///|
/// Whether an item is on the other side of a fraction's bar from an item
/// of its equation on the line, both held by the bar: the fraction's other
/// part.
fn across_bar(line : Line, item : Item, rules : Array[Rule]) -> Bool {
  rules
  .iter()
  .any(rule => {
    rule.below is Some(_) &&
    rule.holds(item, item.size) &&
    line.items
    .iter()
    .any(other => {
      rule.holds(other, other.size) && (other.y < rule.y) != (item.y < rule.y)
    })
  })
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
/// The baseline of a line: that of its largest text, leaving out
/// subscripts, superscripts and equations; else that of an inline equation
/// that ends in it (`Line::ends`), where no glyph need be: a fraction's
/// parts are above and below it, a radical's sign is raised. Else the one
/// most of its equations' pieces say (`Line::bases`). Else, where
/// all its largest pieces are a fraction's parts, the font's `AxisHeight`
/// below the widest fraction's bar (Typst's `layout_fraction`), at the
/// size its `FractionRuleThickness` says, both the equation's math font's
/// (`Rule::below`): a fraction's bar is a rule of `rules` with parts above
/// and below it, as Typst drew them. Else, the baseline
/// that most of its largest pieces share.
fn baseline(line : Line, rules : Array[Rule]) -> Double {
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
    if line.ends.get(item.ctx.equation) is Some(y) {
      return y
    }
  }
  for item in line.items {
    if line.bases.get(item.ctx.equation) is Some(y) {
      return y
    }
  }
  let size = line.items.fold(init=0.0, (m, i) => @cmp.maximum(m, i.size))
  let largest = line.items.filter(i => i.size >= size - 1.0e-6)
  let inside = (rule : Rule, i : Item) => rule.holds(i, size)
  let bars = rules.filter(rule => {
    rule.below is Some(_) &&
    line.items.iter().any(i => inside(rule, i) && i.y < rule.y) &&
    line.items.iter().any(i => inside(rule, i) && i.y > rule.y)
  })
  if !bars.is_empty() &&
    largest.iter().all(i => bars.iter().any(rule => inside(rule, i))) {
    // Of bars as wide (nested fractions), the last drawn: a fraction's
    // bar is drawn after its parts.
    let bar = bars.fold(init=bars[0], (m, r) => {
      if r.x1 - r.x0 >= m.x1 - m.x0 - 1.0e-6 * size {
        r
      } else {
        m
      }
    })
    if bar.below is Some(below) {
      return bar.y + below
    }
  }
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
  let base = (equation : Int32) => {
    line.items.fold(init=0.0, (m, p) => {
      if p.ctx.equation == equation {
        @cmp.maximum(m, p.size)
      } else {
        m
      }
    })
  }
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
/// Layout shapes each item in one direction: glyphs of right-to-left text
/// are stored right to left, so their clusters go backwards. An item of one
/// glyph has the direction of its first strong character, and one without
/// strong characters (spaces, punctuation) that of the items around it if
/// they agree, else the paragraph's (Unicode's rule N1).
fn directions(items : Array[Item], base_rtl : Bool) -> Array[Bool] {
  let own = items.map(item => {
    let glyphs = item.source.glyphs
    let n = glyphs.length()
    if n >= 2 && glyphs[0].range_start != glyphs[n - 1].range_start {
      Some(glyphs[0].range_start > glyphs[n - 1].range_start)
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
/// Undoes Unicode's reordering (rule L2) for a paragraph with runs of text
/// against its direction: a left-to-right paragraph reverses its
/// right-to-left runs, and a right-to-left one reverses the whole line and
/// then its left-to-right runs.
fn reading_order(
  items : Array[Item],
  rtl : Array[Bool],
  base_rtl : Bool,
) -> Array[Item] {
  let order = Array::makei(items.length(), i => i)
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
  order.map(k => items[k])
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
    let c = char_at(item.source.text, glyph.range_start.to_int())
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
/// The distance between the baselines of a paragraph's lines, and how many
/// lines each gap between them spans.
///
/// A forced break onto an empty line leaves no text there, so the next line
/// is two lines down. The step between lines is the smallest gap; a single
/// gap is compared with `single`, the spacing of a paragraph of one line,
/// as there is nothing else to tell a wide leading from an empty line.
fn line_spacing(lines : Array[Line], single : Double) -> (Double, Array[Int32]) {
  let gaps = Array::makei(lines.length() - 1, i => lines[i + 1].y - lines[i].y)
  let positive = gaps.filter(g => g > 0.0)
  let step = positive.fold(
    init=if positive.length() >= 2 { @double.infinity } else { single },
    @cmp.minimum,
  )
  let spans = gaps.map(g => {
    let k = (g / step).round()
    if k >= 2.0 && (g - k * step).abs() <= 0.05 * step {
      k.to_int()
    } else {
      1
    }
  })
  // The most common gap between adjacent lines: a line made taller by
  // large inline content doesn't change it.
  let counts : Map[Int64, Int32] = Map([])
  for i, g in gaps {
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
  let spacing = match best {
    Some((key, _)) => key.to_double() / 100.0
    None => step
  }
  (spacing, spans)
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
    if !same && lines[i].y - lines[i - 1].y > leap_lines * single {
      pieces.push([lines[i]])
    } else {
      pieces[pieces.length() - 1].push(lines[i])
    }
  }
  guard pieces.length() > 1 else { return [unit] }
  pieces.map(lines => {
    let items = []
    for line in lines {
      items.append(line.logical)
    }
    { ..unit, items, lines, }
  })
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
    // A list item's label stays with its text, whatever the indent.
    // An image between them is in the text (see `image_gap`).
    let apart = line.gap(a, right(a), b, left(b)) >
      gap_apart * @cmp.maximum(a.size, b.size) &&
      image_gap(unit.holes, line, a, b) is None &&
      (b.ctx.equation == 0 || b.ctx.equation != a.ctx.equation) &&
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
      rtl: directions(items, unit.rtl),
      logical: [],
      x0: items.fold(init=items[0].x, (m, i) => @cmp.minimum(m, i.x)),
      x1: items.fold(init=items[0].x + items[0].width, (m, i) => {
        @cmp.maximum(m, i.x + i.width)
      }),
      marks: line.marks.filter(mark => own(mark.0)),
      spacing: line.spacing.filter(mark => own(mark.0)),
      y: 0.0,
      ends: Map([]),
      bases: Map([]),
      equations: line.equations.filter(ink => {
        items.iter().any(item => item.ctx.equation == ink.0)
      }),
    }
    for item in items {
      if line.ends.get(item.ctx.equation) is Some(y) {
        piece.ends[item.ctx.equation] = y
      }
      if line.bases.get(item.ctx.equation) is Some(y) {
        piece.bases[item.ctx.equation] = y
      }
    }
    for mark in piece.marks {
      piece.x0 = @cmp.minimum(piece.x0, mark.1.left)
      piece.x1 = @cmp.maximum(piece.x1, mark.1.right)
    }
    piece.y = baseline(piece, unit.rules)
    piece.logical = reading_order(items, piece.rtl, unit.rtl)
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
  let text = self.logical[self.logical.length() - 1].text
  text.has_suffix(" ") ||
  text.has_suffix("\u{AD}") ||
  text.has_suffix("-") ||
  text.has_suffix("\u{200B}")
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
        char_at(item.source.text, glyph.range_start.to_int())
        is Some(' ' | '\u{A0}' | '\u{3000}') &&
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
      match char_at(item.source.text, glyph.range_start.to_int()) {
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
  let item = self.logical[self.logical.length() - 1]
  let to_pt = item.source.size.to_pt() * item.scale
  let mut width = 0.0
  for glyph in item.source.glyphs {
    if glyph.x_advance.get() == 0.0 &&
      char_at(item.source.text, glyph.range_start.to_int()) is Some(' ') &&
      item.source.font.x_advance(glyph.id) is Some(natural) {
      width = natural.get() * to_pt
    }
  }
  width
}

///|
/// The width of the gap between two items that follow each other in
/// reading order, if a space stands for it: they are next to each other on
/// the line, far enough apart, and neither has a space there. The gap of
/// an item in an inline box that the other is not in starts at the box's
/// edge: the box's inset is no space. Items repeated to fill a line (an
/// outline's dots) are not spaced: a space is wider than their gaps, and
/// the line would no longer fit.
fn Line::spaced(self : Line) -> (Item, Item) -> Double? {
  let items = self.items
  let n = items.length()
  let (reach_left, reach_right) = equation_reach(items)
  let gaps = Array::makei(n - 1, i => {
    let (a, b) = (items[i], items[i + 1])
    let repeated = (k : Int32) => {
      k >= 0 && k + 1 < n && items[k].text == items[k + 1].text
    }
    let (fa, fb) = (a.region.frame(), b.region.frame())
    // Where the items' frames end, or an equation's whole width where
    // its ink reaches further (a fraction's narrow numerator in a frame
    // of its own), not into a box around it.
    let apart = a.ctx.equation != b.ctx.equation
    let right = if fb.within(fa) { a.x + a.width } else { a.frame_x.right }
    let right = if apart && a.ctx.equation != 0 {
      @cmp.maximum(right, reach_right(a))
    } else {
      right
    }
    let left = if fa.within(fb) { b.x } else { b.frame_x.left }
    let left = if apart && b.ctx.equation != 0 {
      @cmp.minimum(left, reach_left(b))
    } else {
      left
    }
    let gap = self.gap(a, right, b, left)
    let spaced = gap > space_gap * @cmp.maximum(a.size, b.size) &&
      !(repeated(i) && (repeated(i - 1) || repeated(i + 1))) &&
      !a.text.has_suffix(" ") &&
      !b.text.has_prefix(" ")
    if spaced {
      Some(gap)
    } else {
      None
    }
  })
  let index = (item : Item) => {
    items.search_by(i => physical_equal(i, item)).unwrap_or(-1)
  }
  (a, b) => {
    let (i, j) = (index(a), index(b))
    let k = @cmp.minimum(i, j)
    if i >= 0 && j >= 0 && (i - j).abs() == 1 {
      gaps[k]
    } else {
      None
    }
  }
}
