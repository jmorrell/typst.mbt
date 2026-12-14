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
/// Split a paragraph's items into lines.
///
/// Items are drawn line by line. An item starts a new line when it is a line
/// down; the pieces of an equation, placed freely, stay on the line of the
/// piece before unless layout broke the equation there. `base_rtl` is the
/// paragraph's direction.
fn split_lines(
  items : Array[Item],
  base_rtl : Bool,
  rules : Array[Rule],
  rooms : Array[Room],
) -> Array[Line] {
  let lines : Array[Line] = []
  for i, item in items {
    match lines.last() {
      Some(line) if continues_line(line, items, i) => {
        line.items.push(item)
        line.x0 = @cmp.minimum(line.x0, item.x)
        line.x1 = @cmp.maximum(line.x1, item.x + item.width)
      }
      _ =>
        lines.push({
          items: [item],
          rtl: [],
          logical: [],
          x0: item.x,
          x1: item.x + item.width,
          y: item.y,
          marks: [],
          spacing: [],
        })
    }
  }
  for line in lines {
    drawing_order(line.items)
    line.y = baseline(line)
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
    linear_stacks(line, rules)
    equation_scripts(line)
    restore_script_sizes(line)
    line.rtl = directions(line.items, base_rtl)
    line.logical = reading_order(line.items, line.rtl, base_rtl)
  }
  lines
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
fn continues_line(line : Line, items : Array[Item], i : Int32) -> Bool {
  let item = items[i]
  let size = line.items.fold(init=item.size, (m, i) => @cmp.maximum(m, i.size))
  let dy = item.y - line.y
  let before = items[i - 1]
  // Layout's rows of a broken equation are lines of their own.
  if item.ctx.equation != 0 &&
    before.ctx.equation == item.ctx.equation &&
    before.ctx.row >= 0 &&
    item.ctx.row >= 0 &&
    before.ctx.row != item.ctx.row {
    return false
  }
  if item.ctx.equation != 0 && before.ctx.equation == item.ctx.equation {
    // A limit or a fraction's part under the equation's other pieces, or
    // a piece further right, such as a tall delimiter that layout
    // assembled with its baseline at its bottom piece's; a broken
    // equation goes on at the start of the next line.
    if dy < line_down * size ||
      over_equation(line, item) ||
      item.x >= line.x1 - line_back * size {
      return true
    }
  }
  dy < line_down * size &&
  dy > -line_up * size &&
  !(item.x < line.x1 - line_back * size && dy > line_step * size)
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
/// subscripts, superscripts and equations. A line of equations alone has
/// the baseline that most of its largest pieces share: its first piece can
/// be a numerator.
fn baseline(line : Line) -> Double {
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
    let tol = 0.1 * size
    let inside = (p : Item) => {
      p.ctx.equation == rule.equation &&
      p.x >= rule.x0 - tol &&
      p.x + p.width <= rule.x1 + tol
    }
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
    // Glyphs of text another item has (`Mark::OwnText`) have their
    // clusters clamped to the item's text, empty at the end they were
    // past: in order still, by where they start and then end (a point
    // before a parenthesis of its own, right to left).
    let glyphs = item.source.glyphs
    let n = glyphs.length()
    let key = (k : Int32) => (glyphs[k].range_start, glyphs[k].range_end)
    if n >= 2 && key(0) != key(n - 1) {
      Some(key(0) > key(n - 1))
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
/// leading and top edge for the largest. A negative font size draws the
/// text turned; its size is its magnitude.
fn single_spacing(items : Array[Item]) -> Double {
  let big = items.fold(init=items[0], (m, i) => {
    if i.size.abs() > m.size.abs() {
      i
    } else {
      m
    }
  })
  (0.65 + big.face.cap_height) * big.size.abs()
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
fn split_at_leaps(unit : TextUnit) -> Array[TextUnit] {
  let lines = unit.lines
  let pieces = [[lines[0]]]
  for i in 1..<lines.length() {
    let single = @cmp.maximum(
      single_spacing(lines[i - 1].items),
      single_spacing(lines[i].items),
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
  let pieces = [[line.items[0]]]
  for i in 1..<line.items.length() {
    let (a, b) = (line.items[i - 1], line.items[i])
    // A list item's label stays with its text, whatever the indent, and
    // a `repeat` with its copies and what it fills between, whatever their
    // gap (a copy that does not fit, an inset).
    // An image between them is in the text (see `image_gap`).
    let apart = line.gap(a, a.x + a.width, b, b.x) >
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
    // A piece of a line takes the rooms of its own equations only.
    let rooms = unit.rooms.filter(room => {
      items.iter().any(i => i.ctx.equation == room.equation)
    })
    {
      ..unit,
      items,
      rooms,
      lines: split_lines(items, unit.rtl, unit.rules, rooms),
      par: None,
      // A display equation keeps its column.
      hug: !items.iter().all(i => i.ctx.display),
    }
  })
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
/// The width of the gap between two items that follow each other in
/// reading order, if a space stands for it: they are next to each other on
/// the line, far enough apart, and neither has a space there. The gap of
/// an item in an inline box that the other is not in starts at the box's
/// edge: the box's inset is no space. The copies of a `repeat` (an
/// outline's dots) are not spaced: the room after each is its letter
/// spacing (`Line::fills`). The room before and after them is a space
/// however narrow, inset included: they fill their box.
fn Line::spaced(self : Line) -> (Item, Item) -> Double? {
  let items = self.items
  let n = items.length()
  let fills = self.fills()
  let gaps = Array::makei(n - 1, i => {
    let (a, b) = (items[i], items[i + 1])
    let (fa, fb) = (a.region.frame(), b.region.frame())
    // A `repeat`'s copies fill its box, so the room up to them is the
    // box's inset too, and any of it is kept.
    let copy = (fill : Fill?) => fill is Some({ repeat: Some(_), .. })
    let (copy_a, copy_b) = (copy(fills[i]), copy(fills[i + 1]))
    let right = if fb.within(fa) || copy_a {
      a.x + a.width
    } else {
      a.frame_x.right
    }
    let left = if fa.within(fb) || copy_b { b.x } else { b.frame_x.left }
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
    let b_space = if self.rtl[i + 1] {
      b.text.has_suffix(" ")
    } else {
      b.text.has_prefix(" ")
    }
    let spaced = gap > least &&
      !(fills[i] is Some({ copy_ends: true, .. })) &&
      !a_space &&
      !b_space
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
