// Paragraphs: what a paragraph's lines tell of its column, alignment,
// indents, spacing and line breaks, and the boxes that stack paragraphs.
//
// The analysis runs one way: the column is settled first; where the lines
// start and end in it gives the alignment and the indents; with those, each
// line break is one PowerPoint makes itself (soft) or one it must be given.

///|
/// How far apart, in points on the slide, positions that layout made equal
/// can be.
let position_tolerance = 0.5

///|
/// How far apart, in points, the edges of lines that layout put at a
/// margin can be: they are computed alike, so only rounding tells them
/// apart. Ragged lines end within `position_tolerance` of each other often
/// enough.
let edge_tolerance = 0.01

///|
/// How far a line may stick out of its column, in em, before the box is
/// widened for it: further than punctuation hangs, it is text Typst could
/// not break.
let overflow_em = 0.5

///|
/// How far above the bottom of a line PowerPoint puts its baseline, as a
/// share of the line's height: a quarter, for every font and size, with
/// exact (`spcPts`) and percentage spacing alike (measured in PowerPoint
/// 16.115 with Aptos, Calibri, Times New Roman, Georgia, Consolas and
/// Arial at 12, 24 and 48pt, spaced 1 to 2 em; within 0.6pt). Viewers set
/// lines with metrics of their own, not the font's; LibreOffice leaves
/// 0.2 em instead (plan §3.2).
let line_descent = 0.25

///|
/// A length as PowerPoint lays text out: in whole points from the top of
/// its box. It rounds an exact line spacing, the space before and after a
/// paragraph, and the distance from a line's top to its baseline
/// (measured in PowerPoint 16.115: lines spaced 14.45pt are 14pt apart,
/// 16.55pt ones 17pt; a space of 10.25pt is 10pt, one of 10.5pt 11pt). The
/// export writes the whole points, which every viewer then sets alike.
fn whole_points(pt : Double) -> Double {
  pt.round()
}

///|
/// How far below the top of a line spaced exactly `pitch` PowerPoint puts
/// its baseline (`line_descent`, `whole_points`).
fn exact_above(pitch : Double) -> Double {
  whole_points((1.0 - line_descent) * pitch)
}

///|
/// How far below the last baseline of its text PowerPoint makes a table
/// row reach, in em of the line's largest text, whatever the line's own
/// height: a row is its top margin, the text down to its last baseline,
/// this and its bottom margin, or the height it is given if more
/// (measured in PowerPoint 16.115 at 16 and 24pt, lines spaced 6 to 34pt
/// exactly: 0.23 to 0.27em, with whole-point rounding).
let row_descent = 0.25

///|
/// How far below its last baseline PowerPoint makes a table row hold the
/// paragraph, and anchors it in the cell, spaced `pitch` apart: a row holds
/// `row_descent` below the baseline, or below three quarters of an exact
/// line if rounding (`exact_above`) put the baseline above that (measured
/// in PowerPoint 16.115 at 16, 24 and 32pt, lines 21 to 40pt apart,
/// anchored at the top, the middle and the bottom: within 0.2pt; adding
/// what rounding put the baseline below takes too little, and rows grow).
fn ParPlan::reach(self : ParPlan, pitch : Double) -> Double {
  match self.percent {
    None =>
      self.row_descent +
      @cmp.maximum(0.0, (1.0 - line_descent) * pitch - exact_above(pitch))
    Some(_) => self.row_descent
  }
}

///|
/// Minimum space to allow below the last baseline when fitting a cell.
/// On Mac 16.78 the row can grow even when the anchored text fits:
/// the height uses the unrounded three quarters of the pitch, plus
/// about 6.5 to 7pt at 24pt across fonts. Budget a quarter of a
/// single-spaced line (7.2pt) there. Keep the anchor calculation
/// separate so this allowance doesn't move text in roomier rows.
fn ParPlan::row_reach(self : ParPlan, pitch : Double) -> Double {
  match self.percent {
    None =>
      @cmp.maximum(
        self.row_descent,
        (1.0 - line_descent) * pitch +
        single_line_em * self.row_descent -
        exact_above(pitch),
      )
    Some(_) => self.row_descent
  }
}

///|
/// PowerPoint's single line spacing, in em of a line's largest text. It is
/// the same for every font (measured in PowerPoint 16.115 with Aptos,
/// Calibri, Avenir Next, Georgia and Times New Roman, whose own line
/// heights run from 1.14 to 1.37 em); a line holding an equation grows to
/// fit it.
let single_line_em = 1.2

///|
/// Where PowerPoint puts the baseline of a display equation's line, in em
/// of the equation: the line is `single_line_em` high, and its bottom is
/// Cambria Math's descent (0.222em) scaled to it, as for text in viewers
/// that size lines by the font (measured in PowerPoint 16.115 from 10 to
/// 72pt: the baseline is this far down, rounded to whole points).
let math_ascent : Double = single_line_em * (1.0 - 0.222)

///|
/// How far below its baseline a display equation's line ends, in em,
/// unless its ink goes lower: then the line ends at the ink.
let math_descent : Double = single_line_em - math_ascent

///|
/// The space Cambria Math asks for above the ink of a formula whose parts
/// are stacked, in em of the formula: its `MathLeading` (300 of 2048
/// units), which OpenType sets aside to keep lines of formulas apart.
/// PowerPoint's math layout leaves it above the ink of fractions,
/// binomials, matrices, cases, roots and bars, and a line grows to fit it
/// (measured in PowerPoint 16.115 at 20 and 40pt: the line's top is this
/// far above the ink, within 0.5pt, for display equations from 10 to 72pt
/// too); a lone script and an operator's limits beside it leave none.
/// Over a limit, a brace's label or an accent it leaves about half
/// (`Formula::stacks`).
let math_leading : Double = 300.0 / 2048.0

///|
/// The top and the bottom of the line PowerPoint sets a display equation
/// in: its first and last baselines and the extent of its line, at its
/// size: its ink, with `math_leading` above it if it stacks parts.
fn math_line(
  first : Double,
  last : Double,
  extent : (Double, Double, Int32),
  size : Double,
) -> (Double, Double) {
  let (above, below, rows) = extent
  // A line of one row (`display_lines`) whose ink is too tall for a line
  // about any baseline in it (stacked pieces, `1/2`) is set to its ink
  // alone (measured: `equations` p1 is 1.9pt further off when the line is
  // set about its baseline). Rows have baselines.
  if rows == 1 && above + math_ascent * size <= below - math_descent * size {
    (above, below)
  } else {
    // The first baseline is whole points below the line's top.
    let reach = @cmp.maximum(math_ascent * size, first - above)
    (
      first - whole_points(reach),
      @cmp.maximum(last + math_descent * size, below),
    )
  }
}

///|
/// The line PowerPoint sets at `m` times single spacing (`spcPct`): how
/// far it reaches above and below its baseline, from how far the line
/// reaches single spaced. Text reaches three quarters of `single_line_em`
/// above its baseline and a quarter below (`line_descent`); an equation
/// as far as its ink, and `math_leading` above it if it stacks parts
/// (`line_math`). Measured in PowerPoint 16.115 with lines of text
/// holding fractions, binomials, scripts, matrices, cases, limits, roots
/// and accents, at 16 to 40pt, spaced 100 to 200% (within 1pt, but for a
/// subscript and a superscript together, whose line can reach up to 1.7pt
/// less above its baseline):
/// - the line is `m` times as high;
/// - the part below the baseline stays as it was, if that is at least a
///   quarter of the line: the line grows above alone (a fraction with a
///   deep denominator);
/// - otherwise the part is a quarter of the line, or what it was and a
///   quarter of the growth, whichever is more. The second is more exactly
///   when the part was at least a quarter of the line single spaced.
///
/// So the part jumps by a quarter of the growth where it falls under a
/// quarter of the line, as measured on both sides: `1/2` at 32pt is
/// 16.6pt below its baseline at 109%, its own 16pt, and 19.4pt at 120%,
/// just past the quarter (16.2pt).
///
/// At exactly 100% PowerPoint keeps the line as it is, so 101% can leave
/// less room above the baseline than 100%, when the part below grows to a
/// quarter of the line. Below 100% is not modelled: the export never
/// spaces equations closer than PowerPoint's single spacing.
fn spaced_line(above : Double, below : Double, m : Double) -> (Double, Double) {
  guard m > 1.0 else { return (above, below) }
  let natural = above + below
  let height = m * natural
  let quarter = line_descent * height
  let below = if below >= quarter {
    below
  } else {
    @cmp.maximum(quarter, below + line_descent * (height - natural))
  }
  (height - below, below)
}

///|
/// What a paragraph needs to stay where Typst put it when its box widens.
priv enum Keeps {
  /// The left edge: left-aligned text, or right-to-left text aligned to
  /// its end.
  LeftEdge
  RightEdge
  /// Both edges: justified text spans its column.
  BothEdges
  /// The middle: centred text.
  Middle
}

///|
/// A paragraph with its lines, as the box planning sees it.
priv struct Paragraph {
  plan : ParPlan
  container : Block
  role : TextRole
  /// Whether the paragraph is page furniture.
  artifact : Bool
  /// The list the paragraph is in.
  list : ListMark?
  /// The list item's label, in reading order, if the paragraph is the
  /// item's first, and whether its own paragraph is right to left.
  label : Array[Item]
  label_rtl : Bool
  /// The paragraph's number, in a numbered list whose labels PowerPoint
  /// can number.
  numbered : Numbered?
  /// Where its items are in the page's drawing order.
  drawn : Drawn
  /// The shape it is drawn on, by its place in the drawing order (see
  /// `surface`).
  surface : Int32?
  /// The table cell it is in, if the cell is PowerPoint's (an index into
  /// the page's `CellSlot`s).
  slot : Int32?
  column : Extent
  angle : Double
  /// The first baseline and the last, as PowerPoint puts them
  /// (`set_lines`), with the lines' errors spread least.
  first : Double
  last : Double
  /// The number of lines PowerPoint shows, empty ones included.
  lines : Int32
  /// How far the first line reaches above its baseline, as PowerPoint
  /// sets it; the last line's reach below is `ParPlan::below`.
  above : Double
  /// For a display equation, whose line PowerPoint sizes to fit it
  /// (`math_line`): the top and the bottom of its ink, with
  /// `math_leading` above it if it stacks parts, and its rows
  /// (`display_lines`).
  extent : (Double, Double, Int32)?
  /// The width of the widest line, hanging punctuation included.
  widest : Double
  /// Whether Typst wrapped any line, so PowerPoint must wrap them too.
  wraps : Bool
  /// Whether a `repeat` fills one of its lines (`TextBoxPlan::filled`).
  filled : Bool
  /// How much wider than the column the box must be on its left and its
  /// right for PowerPoint to fit each line: PowerPoint neither shrinks
  /// spaces to justify a line nor hangs punctuation into the margin.
  extra : Sides
  /// What of the paragraph's place the box must keep when it widens.
  keeps : Keeps
  /// The size of its largest text, in points.
  size : Double
  /// How much wider than the column the box may be before PowerPoint fits
  /// a word on a line that Typst moved to the next.
  slack : Double
  /// Where its text starts and its last baseline, as Typst sets them:
  /// the first line's top edge (`top_edge`) or its equations' reach, a
  /// display equation's ink. PowerPoint sets lines nearly there (`first`,
  /// `last`), its box maybe well above and below.
  text_top : Double
  text_bottom : Double
  /// Whether it is a display equation's number (`number_unit`).
  number : Bool
  /// The tracking of its last text that shows it, which text too short
  /// to show its own after it has.
  tracked : Double?
  /// Whether PowerPoint ends each line but the last with a line break,
  /// rather than wrapping it, and with no empty line after it.
  forced : Array[Bool]
}

///|
/// The text column of the page, between its margins: the frames don't
/// record them. `units` are the paragraphs laid out in the page's column;
/// text in the background or a watermark can be anywhere and is left out.
/// Without lines, the margins are Typst's default.
fn page_column(
  units : Array[TextUnit],
  size : @library.Size,
  fit : PageFit,
) -> Extent {
  let default = default_margin *
    fit.scale *
    @cmp.minimum(size.x.to_pt(), size.y.to_pt())
  let page : Extent = {
    left: fit.dx,
    right: fit.dx + fit.scale * size.x.to_pt(),
  }
  inner_column(units.filter(u => !u.items[0].ctx.backdrop), page, default).unwrap_or({
      left: page.left + default,
      right: page.right - default,
    },
  )
}

///|
/// Where the column of some paragraphs is inside `outer`, the edges of
/// what they were laid out in: a page between its margins, a block or a
/// cell inside its inset.
///
/// An edge of the column is an edge that two of the lines share and that
/// no line passes: most lines start at the left edge, and justified and
/// right-aligned ones end at the right one. Lines with the same text in
/// the same place show nothing more than one of them. An edge that no
/// lines show is taken to be as far in as the other. With neither, both
/// are as far in as the smallest gap between a line and `outer`, unless
/// the line is centred and so tells nothing: then they are no further in
/// than `cap`. `None` when no line is in `outer`.
///
/// Wherever the edges end up, every line in `outer` is in the column, and
/// no word that Typst moved to the next line fits at the end of the line
/// before.
fn inner_column(
  units : Array[TextUnit],
  outer : Extent,
  cap : Double,
) -> Extent? {
  let tol = position_tolerance
  let { left: outer_left, right: outer_right, } = outer
  let lefts = []
  let rights = []
  let seen : Array[(String, Double, Double)] = []
  // The column ends before a word that Typst moved to the next line.
  let mut left_bound = -@double.infinity
  let mut right_bound = @double.infinity
  // The smallest gap to `outer`, and whether its line is centred.
  let mut closest : (Double, Bool)? = None
  for unit in units {
    for i, line in unit.lines {
      guard line.items.iter().any(i => i.ctx.equation == 0) else { continue }
      let { left: x0, right: x1, } = line.extent()
      // A line that passes `outer` holds a word Typst could not break,
      // which says nothing of the column.
      guard x0 >= outer_left - tol && x1 <= outer_right + tol else { continue }
      let text = line.logical.map(i => i.text).join("")
      if !seen.iter().any(l => l.0 == text && l.1 == x0 && l.2 == x1) {
        seen.push((text, x0, x1))
        lefts.push(x0)
        rights.push(x1)
      }
      let (a, b) = (x0 - outer_left, outer_right - x1)
      for gap in [a, b] {
        if gap >= 0.0 && !(closest is Some((g, _)) && g <= gap) {
          closest = Some((gap, (a - b).abs() <= 2.0 * tol))
        }
      }
      // With the next word on it, punctuation at the line's end would not
      // hang: the line is as wide as all of its text.
      // A forced break on a centred line gives no evidence for moving
      // just one margin. That would turn its alignment into an indent.
      if i + 1 < unit.lines.length() &&
        opportunity(unit.lines, i) &&
        !((a - b).abs() <= 2.0 * tol && mandatory_break(unit.lines, i)) {
        let next = next_segment(unit, i)
        if unit.rtl {
          left_bound = @cmp.maximum(left_bound, line.x0 - next)
        } else {
          right_bound = @cmp.minimum(right_bound, line.x1 + next)
        }
      }
    }
  }
  guard !lefts.is_empty() else { return None }
  lefts.sort()
  rights.sort()
  let n = rights.length()
  let left = if n >= 2 && lefts[1] - lefts[0] <= edge_tolerance {
    Some(lefts[0])
  } else {
    None
  }
  let right = if n >= 2 && rights[n - 1] - rights[n - 2] <= edge_tolerance {
    Some(rights[n - 1])
  } else {
    None
  }
  let (left, right) = match (left, right) {
    (Some(l), Some(r)) => (l, r)
    (Some(l), None) => (l, outer_right - (l - outer_left))
    (None, Some(r)) => (outer_left + (outer_right - r), r)
    (None, None) => {
      let inset = match closest {
        Some((gap, true)) => @cmp.minimum(gap, cap)
        Some((gap, false)) => gap
        None => 0.0
      }
      (outer_left + inset, outer_right - inset)
    }
  }
  Some({
    left: @cmp.minimum(@cmp.maximum(left, left_bound + tol), lefts[0]),
    right: @cmp.maximum(@cmp.minimum(right, right_bound - tol), rights[n - 1]),
  })
}

///|
/// Typst's default page margin, as a part of the page's shorter side.
let default_margin : Double = 2.5 / 21.0

///|
/// Where a paragraph's column comes from.
priv enum Column {
  /// A frame's edges.
  Frame(Extent)
  /// The page's column, between margins that the page's paragraphs show.
  Page
  /// A column of a page or a `columns` element, inside an inset that its
  /// paragraphs show.
  InColumn(InColumn)
  /// The extent of the paragraph's lines.
  Lines
}

///|
/// Set the column of each paragraph: the frame it was laid out in, or the
/// page's column.
///
/// Layout sizes a block without a set width to its content, so a frame that
/// is just as wide as its text says nothing of the width the text had: the
/// column is then the frame around it, as long as Typst's line breaks agree
/// (`settle`). A cell's frame is a frame of its own only when layout kept it
/// rather than inlining it into the table's, which depends on how much it
/// holds. So a paragraph in a cell takes the cell's frame only when no
/// other cell's text is in it; otherwise the cell's lines tell its extent.
/// Pieces of lines set apart, inline equations alone and placed text whose
/// frame layout inlined hug their lines.
fn assign_columns(
  units : Array[TextUnit],
  root : Block,
  size : @library.Size,
  fit : PageFit,
  slots : Array[CellSlot],
  laid : Array[LaidColumn?],
) -> Unit {
  let frames = []
  let page_left = fit.dx
  let page_right = fit.dx + fit.scale * size.x.to_pt()
  let of_cell = (cell : Block) => {
    units.filter(u => u.cell is Some(c) && physical_equal(c, cell))
  }
  let columns = units.map(unit => {
    match (text_frame(unit), unit.cell) {
      // A cell of PowerPoint's table: the cell, inside its inset, which
      // holds the lines Typst put there. (An inset in em is of the cell's
      // text size, which the largest of its text may not be.)
      (_, Some(cell)) if !unit.hug &&
        unit.items[0].angle == 0.0 &&
        unit.slot is Some(k) => {
        let units = of_cell(cell)
        let em = units.fold(init=0.0, (m, u) => {
          u.items.fold(init=m, (m, i) => @cmp.maximum(m, i.size))
        })
        let column = units.fold(init=slots[k].column(em), (c, u) => {
          u.lines.fold(init=c, (c, line) => {
            let e = line.extent()
            {
              left: @cmp.minimum(c.left, e.left),
              right: @cmp.maximum(c.right, e.right),
            }
          })
        })
        Frame(column)
      }
      (None, _) => Lines
      (Some(_), _) if unit.hug => Lines
      (Some((text, angle)), Some(cell)) =>
        match
          (cell_frame(frames, cell, root), laid_column(unit, laid, fit, angle)) {
          // Columns laid out in the cell: text right in one has it.
          (_, Some(column)) if column.laid.cell is Some(c) &&
            physical_equal(c, cell) &&
            physical_equal(column.at, text) => InColumn(column)
          (Some(frame), _) =>
            Frame(inset_column(of_cell(cell), column_of(frame, fit, angle)))
          (None, _) => Lines
        }
      (Some((frame, angle)), None) =>
        match
          settle(
            units,
            frame,
            angle,
            { left: page_left, right: page_right, },
            fit,
            laid_column(unit, laid, fit, angle),
          ) {
          Page | InColumn(_) if unit.container.kind is Placed => Lines
          column => column
        }
    }
  })
  let on_page = []
  for i, unit in units {
    if columns[i] is Page {
      on_page.push(unit)
    }
  }
  let page = page_column(on_page, size, fit)
  // Each column of a page or a `columns` element, inside the inset that
  // the paragraphs in it show, as the page's.
  let in_columns : Array[(LaidColumn, Extent)] = []
  for i in 0..<units.length() {
    guard columns[i] is InColumn(column) &&
      !in_columns.iter().any(c => physical_equal(c.0, column.laid)) else {
      continue
    }
    let inside = []
    for j, other in units {
      if columns[j] is InColumn(c) && physical_equal(c.laid, column.laid) {
        inside.push(other)
      }
    }
    in_columns.push((column.laid, inset_column(inside, column.extent)))
  }
  for i, unit in units {
    let (column, framed) = match columns[i] {
      Frame(column) => (column, true)
      Page => (page, true)
      InColumn(column) => {
        // Every column a paragraph settled in has its inset (above).
        let found = in_columns
          .iter()
          .find_first(c => physical_equal(c.0, column.laid))
        guard! found is Some((_, extent))
        (extent, true)
      }
      Lines =>
        match unit.cell {
          Some(cell) if !unit.hug =>
            (
              // An equation's number hugs its text (`number_unit`).
              extent_of(
                units.filter(other => {
                  !other.hug && other.cell is Some(c) && physical_equal(c, cell)
                }),
              ),
              false,
            )
          _ => (extent_of([unit]), false)
        }
    }
    unit.column = column
    unit.framed = framed
  }
}

///|
/// A column of a page or a `columns` element that layout set text in
/// (`LaidColumn`), in the box space of text turned by `angle`, and the
/// frame layout inlined it into, which is as wide as all the columns.
priv struct InColumn {
  laid : LaidColumn
  extent : Extent
  at : Region
}

///|
/// The column of a page or a `columns` element that layout set all of a
/// paragraph's text in, if it is one.
fn laid_column(
  unit : TextUnit,
  laid : Array[LaidColumn?],
  fit : PageFit,
  angle : Double,
) -> InColumn? {
  let text = unit.items.filter(i => i.ctx.equation == 0 || i.ctx.display)
  guard text is [first, ..] &&
    laid.get(first.order) is Some(Some(column)) &&
    text
    .iter()
    .all(item => {
      laid.get(item.order) is Some(Some(c)) && physical_equal(c, column)
    }) else {
    return None
  }
  let (a, _) = to_box(
    column.region,
    @library.Point::with_x(column.x),
    fit,
    angle,
  )
  let (b, _) = to_box(
    column.region,
    @library.Point::with_x(column.x + column.width),
    fit,
    angle,
  )
  Some({
    laid: column,
    extent: { left: @cmp.minimum(a, b), right: @cmp.maximum(a, b), },
    at: column.region.frame(),
  })
}

///|
/// A paragraph of text whose lines change pitch, in parts where they do
/// (`part_starts`), each at its own exact pitch and the gap between them
/// space before; a part of one line is spaced by the paragraph's leading.
/// `par` is the paragraph `unit` makes whole, whose role, column, surface
/// and cell the parts keep, and its alignment, margin, leading and
/// tracking (`Whole`). Only where
/// that sets every line where Typst does, each part's lines after its
/// first one pitch apart (a soft break may keep lines of two sizes in a
/// part), where the parts stack in one box, each joining the parts
/// before, and where the first part's pitch is its first line's own;
/// else the paragraph stays whole, at one pitch. Not headings and
/// titles, which stay one paragraph of their own, nor text in a cell of
/// PowerPoint's table, whose rows fit one paragraph's pitch, nor lines
/// with equations, spaced relatively (`nearest_percent`).
fn parted(
  unit : TextUnit,
  par : Paragraph,
  equations : Array[EquationPlan?],
  sizes : Map[Int32, Double],
  map_fit : PageFit?,
) -> Array[Paragraph] {
  let lines = unit.lines
  guard par.role == Body &&
    par.slot is None &&
    par.plan.percent is None &&
    lines.length() >= 3 &&
    unit.items.iter().all(item => item.ctx.equation == 0) else {
    return [par]
  }
  let starts = part_starts(lines, par.forced, sizes)
  guard starts.length() > 1 else { return [par] }
  let gap = line_gaps(lines)
  for k, start in starts {
    let end = if k + 1 < starts.length() {
      starts[k + 1]
    } else {
      lines.length()
    }
    for i in (start + 2)..<end {
      guard (gap[i] - gap[start + 1]).abs() <= position_tolerance else {
        return [par]
      }
    }
  }
  // The paragraph's alignment, as its widest line or its margins tell: a
  // part of one line may tell nothing.
  let align = if par.plan.rtl {
    match par.plan.align {
      Left => Right
      Right => Left
      other => other
    }
  } else {
    par.plan.align
  }
  let leading = lines
    .iter()
    .filter_map(marked_leading)
    .filter(leading => leading >= 0.0)
    .fold(init=@double.infinity, @cmp.minimum)
  // The first part's pitch sets how far its box reaches above its first
  // line, and nothing checks what is above it (another box, a shape's
  // edge): no further than the first line's own pitch, the leading and
  // its top edge, would (a larger line wrapped onto it).
  if starts[1] >= 2 &&
    !leading.is_inf() &&
    gap[1] > leading + top_edge(lines[0], sizes) + position_tolerance {
    return [par]
  }
  // An item too short to show its tracking has that of the text before
  // it, in a part before too.
  let mut tracked : Double? = None
  let parts = starts.mapi((k, start) => {
    let end = if k + 1 < starts.length() {
      starts[k + 1]
    } else {
      lines.length()
    }
    let lines = lines[start:end].to_owned()
    // A part's last line has no next line in it.
    lines[lines.length() - 1] = { ..lines[lines.length() - 1], gap: None, }
    let items = []
    for line in lines {
      items.append(line.logical)
    }
    let whole = {
      leading: if leading.is_inf() {
        None
      } else {
        Some(leading)
      },
      align,
      margin: par.plan.margin.to_double() / emu_per_pt,
      tracked,
    }
    let paragraph = analyse(
      { ..unit, items, lines, whole: Some(whole), },
      equations,
      sizes,
      map_fit,
    )
    tracked = paragraph.tracked
    // Typst broke the line ending a part but the last.
    if k + 1 < starts.length() {
      end_line(paragraph.plan.pieces)
    }
    {
      ..paragraph,
      plan: { ..paragraph.plan, continues: k > 0, },
      surface: par.surface,
      slot: par.slot,
    }
  })
  for k in 1..<parts.length() {
    guard fits(parts[:k].to_owned(), parts[k]) else { return [par] }
  }
  parts
}

///|
/// Whether a box of the paragraphs `group` takes `par` too: the rule that
/// stacks paragraphs into boxes (`plan_text`), and parts into one
/// (`parted`).
fn fits(group : Array[Paragraph], par : Paragraph) -> Bool {
  group.last() is Some(prev) &&
  joins(prev, par) &&
  widens_alike(group, par) &&
  wraps_alike(group, par)
}

///|
/// The frame of a cell, found once per cell (`frames` keeps them): the
/// smallest region that holds the cell's start and all it draws, unless
/// something outside the cell is in it too. Layout inlines a cell's frame
/// into the row or grid around it when that frame is still empty (the
/// first cell of every row) or the cell draws little; then the cell has no
/// frame of its own and its text keeps to its lines.
fn cell_frame(
  frames : Array[(Block, Region?)],
  cell : Block,
  root : Block,
) -> Region? {
  if frames.search_by(entry => physical_equal(entry.0, cell)) is Some(i) {
    return frames[i].1
  }
  let own = []
  regions_of(cell, None, own)
  let frame = match own {
    [] => None
    [first, .. rest] => {
      let frame = rest.fold(init=first, (frame, r) => frame.common(r))
      let others = []
      regions_of(root, Some(cell), others)
      if frame.page || others.iter().any(r => r.within(frame)) {
        None
      } else {
        Some(frame)
      }
    }
  }
  frames.push((cell, frame))
  frame
}

///|
/// The regions where the blocks of a tree start and draw, leaving out the
/// block `skip`.
fn regions_of(block : Block, skip : Block?, out : Array[Region]) -> Unit {
  if skip is Some(skip) && physical_equal(block, skip) {
    return
  }
  if block.start is Some(region) {
    out.push(region)
  }
  for child in block.children {
    match child {
      Leaf(placed) => out.push(placed.region)
      Sub(sub) => regions_of(sub, skip, out)
    }
  }
}

///|
/// The frame of a paragraph's text, leaving out its inline equations, and
/// the angle of the text.
fn text_frame(unit : TextUnit) -> (Region, Double)? {
  let text = unit.items.filter(i => i.ctx.equation == 0 || i.ctx.display)
  guard frame_of(text[:]) is Some(frame) else { return None }
  Some((frame, text[0].angle))
}

///|
/// The column of text in `frame` (see `text_frame`): the frame, or a frame
/// around it while the frames inside are as wide as their text and the
/// wider column keeps the lines Typst broke. Before the page's margins are
/// known, the page's edges stand for its column: a wider column keeps fewer
/// breaks, so text leaves a frame for the page only if it would for any
/// margins.
fn settle(
  units : Array[TextUnit],
  frame : Region,
  angle : Double,
  page : Extent,
  fit : PageFit,
  laid_in : InColumn?,
) -> Column {
  let mut region = frame
  while !region.page {
    // Layout inlines a column of a page or a `columns` element into a
    // frame around all of them: there, the text's frame is the column.
    if laid_in is Some(c) && physical_equal(region, c.at) {
      return InColumn(c)
    }
    let inside = units.filter(unit => {
      !unit.hug &&
      unit.cell is None &&
      text_frame(unit) is Some((f, _)) &&
      f.within(region)
    })
    let column = inset_column(
      inside.filter(u => {
        text_frame(u) is Some((f, _)) && physical_equal(f, region)
      }),
      column_of(region, fit, angle),
    )
    guard !region.turned &&
      hugs(inside, column) &&
      region.parent is Some(parent) else {
      return Frame(column)
    }
    let outer = parent.frame()
    let wider = match laid_in {
      Some(c) if physical_equal(outer, c.at) => c.extent
      _ if outer.page => page
      _ => column_of(outer, fit, angle)
    }
    guard keeps_breaks(inside, wider) else { return Frame(column) }
    region = outer
  }
  match laid_in {
    Some(c) if c.at.page => InColumn(c)
    _ => Page
  }
}

///|
/// The column of the paragraphs in a frame, inside the frame's inset,
/// which the frame includes and which no element records: no further in
/// than 1em of their text where only a centred line shows it.
fn inset_column(units : Array[TextUnit], frame : Extent) -> Extent {
  let em = units.fold(init=0.0, (m, u) => {
    u.items.fold(init=m, (m, i) => @cmp.maximum(m, i.size))
  })
  inner_column(units, frame, em).unwrap_or(frame)
}

///|
/// Whether a line of the paragraphs spans the column: then the column may
/// just be as wide as the text.
fn hugs(units : Array[TextUnit], column : Extent) -> Bool {
  let tol = position_tolerance
  let { left, right, } = column
  units
  .iter()
  .any(unit => {
    unit.lines
    .iter()
    .any(line => {
      let { left: x0, right: x1, } = line.extent()
      ((line.x0 - left).abs() <= tol || (x0 - left).abs() <= tol) &&
      ((line.x1 - right).abs() <= tol || (x1 - right).abs() <= tol)
    })
  })
}

///|
/// Whether every line that the paragraphs break where PowerPoint could
/// break too (`opportunity`, a mandatory break too) would still break
/// there in a column as wide as `column`.
fn keeps_breaks(units : Array[TextUnit], column : Extent) -> Bool {
  let width = column.width()
  units
  .iter()
  .all(unit => {
    let lines = unit.lines
    (0)
    .until(lines.length() - 1)
    .all(i => {
      !opportunity(lines, i) ||
      lines[i].x1 - lines[i].x0 + next_segment(unit, i) >
      width - position_tolerance
    })
  })
}

///|
/// The left and right ends of the lines of some paragraphs, as layout
/// aligned them: without what hangs into the margins.
fn extent_of(units : Array[TextUnit]) -> Extent {
  let mut left = @double.infinity
  let mut right = -@double.infinity
  for unit in units {
    for line in unit.lines {
      let extent = line.extent()
      left = @cmp.minimum(left, extent.left)
      right = @cmp.maximum(right, extent.right)
    }
  }
  { left, right, }
}

///|
/// How far off centre a display equation's text may be, in em: the space
/// layout puts around a fraction is 0.1 em on each side.
let display_slack = 0.25

///|
/// The start margin of the column that a display equation's lines are
/// centred in, if they are: the column ends where the box does, and starts
/// where a list item's or an indented block's text does.
fn centred_margin(
  starts : Array[Double],
  ends : Array[Double],
  size : Double,
) -> Double? {
  let start = starts.fold(init=@double.infinity, @cmp.minimum)
  let end = ends.fold(init=@double.infinity, @cmp.minimum)
  let margin = start - end
  // At a margin: aligned to it (a glyph's side bearing apart).
  if start <= position_tolerance {
    None
  } else if margin.abs() <= display_slack * size {
    Some(0.0)
  } else if end <= display_slack * size {
    None
  } else if margin > 0.0 {
    Some(margin)
  } else {
    None
  }
}

///|
/// The plan of a paragraph, and what box planning needs to know about it.
/// `sizes`: the size of each equation's text (`equation_sizes`).
fn analyse(
  unit : TextUnit,
  equations : Array[EquationPlan?],
  sizes : Map[Int32, Double],
  map_fit : PageFit?,
) -> Paragraph {
  let lines = unit.lines
  let n = lines.length()
  let rtl = unit.rtl
  // Each item's size as PowerPoint sets it: an equation's that of its
  // text, which its glyphs may be smaller than.
  let sized = (item : Item) => text_size(sizes, item)
  let size = unit.items.fold(init=0.0, (m, i) => @cmp.maximum(m, sized(i)))
  let tol = position_tolerance
  // The column, widened to lines that stick out of it: Typst could not
  // break them. PowerPoint would break them, or re-flow the other lines at
  // the wider width, so the box keeps every line as it is.
  let column = lines.fold(init=unit.column, (column, line) => {
    let extent = line.extent()
    let reach = overflow_em * size
    {
      left: if extent.left < column.left - reach {
        extent.left
      } else {
        column.left
      },
      right: if extent.right > column.right + reach {
        extent.right
      } else {
        column.right
      },
    }
  })
  let { left, right, } = column
  let widened = column != unit.column
  // Each line's distance from the start and the end of the column.
  let snap = (d : Double) => if d.abs() <= tol { 0.0 } else { d }
  // A display equation's extent includes its fractions' bars.
  let extents = lines.map(line => {
    let extent = line.extent()
    guard line.items is [first, ..] && first.ctx.display else { return extent }
    unit.rules.fold(init=extent, (e, rule) => {
      // Its piece's (an equation array's rows are one line, of its first
      // row's piece), or, unmarked, near the line.
      let on_line = if rule.piece >= 0 {
        line.items.iter().any(i => i.ctx.piece == rule.piece)
      } else {
        (rule.y - line.y).abs() <= first.size * 2.0
      }
      if rule.equation == first.ctx.equation && on_line {
        {
          left: @cmp.minimum(e.left, rule.x0),
          right: @cmp.maximum(e.right, rule.x1),
        }
      } else {
        e
      }
    })
  })
  let start_of = (e : Extent) => {
    snap(if rtl { right - e.right } else { e.left - left })
  }
  let end_of = (e : Extent) => {
    snap(if rtl { e.left - left } else { right - e.right })
  }
  let starts = extents.map(start_of)
  let ends = extents.map(end_of)
  let shown = lines.mapi((i, line) => {
    line.shows_break() &&
    !(i + 1 < lines.length() &&
    (rows_apart(line, next_start(lines, i + 1)) || mandatory_break(lines, i)))
  })
  let stretched = lines[:n - 1].iter().any(Line::stretched)
  let centred = if lines[0].items[0].ctx.display {
    // Layout centres an equation with all it hides, in rows that are all
    // hidden too, which have no line.
    let equation = lines[0].items[0].ctx.equation
    let hidden = unit.rooms
      .filter(p => p.hidden && p.equation == equation)
      .map(p => Extent::{ left: p.x0, right: p.x1, })
    centred_margin(
      [..starts, ..hidden.map(start_of)],
      [..ends, ..hidden.map(end_of)],
      size,
    )
  } else {
    None
  }
  let align = if centred is Some(_) {
    Center
  } else if unit.whole is Some(whole) {
    whole.align
  } else {
    alignment(
      starts,
      ends,
      shown,
      lines.map(Line::filled),
      unit.framed,
      stretched,
    )
  }
  // In a list, the margin is where the item's text starts, and the first
  // line starts at the label.
  let text_starts = if unit.list is Some(_) {
    lines.map(line => {
      let text = line.extent_without(i => i.ctx.label)
      snap(if rtl { right - text.right } else { text.left - left })
    })
  } else {
    starts[1:].to_owned()
  }
  let (margin, indent) = match align {
    Left | Justify => {
      let margin = if unit.whole is Some(whole) {
        whole.margin
      } else if text_starts is [first, .. rest] {
        @cmp.maximum(0.0, rest.fold(init=first, @cmp.minimum))
      } else {
        0.0
      }
      (margin, @cmp.maximum(starts[0] - margin, -margin))
    }
    Center | Right => (centred.unwrap_or(0.0), 0.0)
  }
  // A display equation's line is as high as PowerPoint sets it. Its ink
  // is that of Typst's layout, its lines' (`Line.equations`): its items
  // may be a fraction's parts at its bar.
  let alone = display_equation(unit, equations)
  let display = alone is Some(_)
  // A display equation's rows are layout's, hidden ones too, which
  // PowerPoint keeps room for (`m:phant`): their baselines, as layout
  // marks them, top to bottom.
  let rows = if display { display_rows(unit) } else { [] }
  // The ink of a display equation's glyphs, top and bottom.
  let ink : (Double, Double)? = if display {
    lines.fold(init=None, (ink, line) => {
      line.equations.fold(init=ink, (ink, glyphs) => {
        match ink {
          Some((top, bottom)) =>
            Some((@cmp.minimum(top, glyphs.1), @cmp.maximum(bottom, glyphs.2)))
          None => Some((glyphs.1, glyphs.2))
        }
      })
    })
  } else {
    None
  }
  let extent = if alone is Some(plan) {
    let union = (ink : (Double, Double)?, glyphs : (Double, Double)?) => {
      match (ink, glyphs) {
        (Some((top, bottom)), Some((above, below))) =>
          Some((@cmp.minimum(top, above), @cmp.maximum(bottom, below)))
        (None, glyphs) => glyphs
        (ink, None) => ink
      }
    }
    let equation = unit.items[0].ctx.equation
    let (top, bottom) = unit.rooms
      .fold(init=ink, (ink, room) => {
        if room.hidden && room.equation == equation {
          union(ink, Some((room.top, room.bottom)))
        } else {
          ink
        }
      })
      .unwrap_or((lines[0].y, lines[0].y))
    let lead = if plan.formula.top_stacks(display=true) {
      math_leading * sized(lines[0].items[0])
    } else {
      0.0
    }
    Some((top - lead, bottom, display_lines(plan.formula).length()))
  } else {
    None
  }
  // How large each line's text is, and how far its equations reach, as
  // PowerPoint sets them.
  let math = line_math(unit, equations, sizes)
  let single = if extent is Some(extent) {
    let (top, bottom) = math_line(lines[0].y, lines[0].y, extent, size)
    @cmp.maximum(single_spacing(unit.items, sizes), bottom - top)
  } else {
    single_spacing(unit.items, sizes)
  }
  let (spacing, spans, sides, told) = line_spacing(
    lines,
    single,
    sizes,
    unit.whole.bind(whole => whole.leading),
  )
  // The size of each gap's empty lines: layout's, else the text of the
  // line by which they were told (`line_spacing`).
  let empties = sides.mapi((i, side) => {
    told[i].unwrap_or(math[i + side].largest)
  })
  let spacing = if rows.length() > 1 {
    (rows[rows.length() - 1] - rows[0]) / (rows.length() - 1).to_double()
  } else {
    spacing
  }
  // Spaces that Typst shrank to justify a line; PowerPoint keeps them whole.
  let shrunk = lines.map(Line::shrink)
  // There is no character before an opening mark to carry negative
  // tracking. Restore its side bearing on the left of the box. Only
  // widen an edge shared by all lines, so unrelated lines stay put.
  let opening = (line : Line) => {
    guard line.logical is [first, ..] && first.cjk is Some([(0, gap), ..]) else {
      return 0.0
    }
    -gap * first.scale
  }
  let leading = lines.fold(init=@double.infinity, (m, line) => {
    @cmp.minimum(m, opening(line))
  })
  // The width each line leaves for its text, and how much more it needs
  // as PowerPoint sets it: whole spaces, no hanging punctuation.
  let available = (i : Int32) => {
    match align {
      Left | Justify =>
        right - left - margin - (if i == 0 { indent } else { 0.0 })
      Center | Right => right - left - margin
    }
  }
  let need = (0)
    .until(n)
    .fold(init=0.0, (m, i) => {
      @cmp.maximum(m, lines[i].x1 - lines[i].x0 + shrunk[i] - available(i))
    })
  // The pieces, in reading order, with the line breaks PowerPoint would
  // not make.
  let pieces : Array[Piece] = []
  let mut wraps = false
  let mut slack = @double.infinity
  let mut tracked : Double? = unit.whole.bind(whole => whole.tracked)
  // A paragraph with a line a `repeat` fills keeps Typst's breaks, unless
  // an equation goes on across one: PowerPoint breaks it there itself.
  let has_fill = lines.iter().any(Line::filled)
  let filled_par = has_fill &&
    !(0)
    .until(n - 1)
    .any(i => {
      let end = lines[i].logical[lines[i].logical.length() - 1]
      end.ctx.equation != 0 && equation_goes_on(lines, i)
    })
  // Whether a line break of one line ends each line (`Paragraph::forced`).
  let forced = Array::make(@cmp.maximum(n - 1, 0), false)
  // Whether PowerPoint breaks the line before this one itself.
  let mut soft_before = false
  // PowerPoint sets what is at the ends of text read in another direction
  // than its paragraph's (punctuation, brackets) by the paragraph's; marks
  // of the text's direction (LRM, RLM) around each span of such lines keep
  // it as Typst sets it. PowerPoint 16.115 shows an embedding's controls
  // (LRE, RLE, PDF) as glyphs, and does not embed. The span's mark.
  let mut open : Char? = None
  for i, line in lines {
    mark_runs(line, lines.get(i + 1))
    let mark = if line.reads_rtl { '\u{200F}' } else { '\u{200E}' }
    // A span ends at a forced break and at the paragraph's end, and where
    // the direction changes; it opens again after a break.
    if open is Some(m) &&
      (
        line.reads_rtl == rtl ||
        m != mark ||
        pieces.last() is Some(LineBreak(_))
      ) {
      close_mark(pieces, m)
      open = None
    }
    // The span's first line opens it before its first text, after the
    // space that sets the line in; not in a display equation, which is a
    // paragraph's one piece.
    let mut opens = !display && line.reads_rtl != rtl && open is None
    let spaced = line.spaced()
    // Where each item's text is in the paragraph's, for `settle_order`.
    let line_from = piece_chars(pieces)
    let placed : Array[(Int32, Int32, Int32, Int32)] = []
    let adjacent = line.adjacent()
    // The copies of a `repeat` keep the pitch Typst set them at: the room
    // after a copy is the letter spacing of its last character (`Fill`).
    let fills = line.fills()
    let fill_of = (item : Item) => {
      match line.items.search_by(i => physical_equal(i, item)) {
        Some(k) => fills[k]
        None => None
      }
    }
    for j, item in line.logical {
      // The label becomes the paragraph's bullet or number.
      guard !item.ctx.label else { continue }
      // PowerPoint does not repeat the hyphen where it breaks a line; a
      // break it is given keeps it.
      guard !(j == 0 && soft_before && repeats_hyphen(lines, i)) else {
        continue
      }
      // An equation PowerPoint shows is one piece, where its first item is.
      let equation = equation_of(equations, item)
      guard !(equation is Some(e) && e.placed) else { continue }
      let mut text = run_text(item.text)
      if i == n - 1 && j == line.logical.length() - 1 {
        text = text.trim_end(chars=" ").to_owned()
      }
      // A space for a gap takes none of the decorations around it, and
      // the link of the text on both sides. It is in a right-to-left
      // language where Typst reads the two right to left, else in a
      // left-to-right one (`settle_order`).
      let gap_style = (before : Item?) => {
        let lang = match before {
          Some(before) if item.lang_rtl || before.lang_rtl =>
            if before.x > item.x {
              if item.lang_rtl {
                item.lang
              } else {
                before.lang
              }
            } else {
              "en"
            }
          _ => run_lang(item)
        }
        {
          ..run_style(item),
          lang,
          tracking: 0.0,
          baseline: 0,
          underline: false,
          underline_color: None,
          underline_width: None,
          strike: false,
          highlight: None,
          link: match before {
            Some(before) if before.ctx.link == item.ctx.link => before.ctx.link
            _ => None
          },
        }
      }
      // Items that show nothing (a ligature's empty mark) are between no
      // others (`Line::spaced`).
      let empty = (item : Item) => item.text.is_empty() && item.width == 0.0
      let mut b = j - 1
      while b >= 0 && empty(line.logical[b]) {
        b -= 1
      }
      if !empty(item) && b >= 0 && !line.logical[b].ctx.label {
        let before = line.logical[b]
        // Measured where the two are next to each other.
        let image = match adjacent(before, item) {
          Some((_, l, r)) => image_gap(unit.holes, line, l, r)
          None => None
        }
        match image {
          Some(width) =>
            push_run(
              pieces,
              "\u{A0}",
              gap_run(gap_style(Some(before)), item, '\u{A0}', width),
            )
          // As wide as Typst made it: a space between words that Typst set
          // apart, or the room of `h` or a term's separator.
          // The room around a `repeat`'s copies is no break opportunity.
          None =>
            if spaced(before, item) is Some(width) {
              let space = if before.ctx.repeat is Some(_) ||
                item.ctx.repeat is Some(_) {
                '\u{A0}'
              } else {
                ' '
              }
              push_run(
                pieces,
                space.to_string(),
                gap_run(gap_style(Some(before)), item, space, width),
              )
            }
        }
      } else if j == 0 && i > 0 && !rtl {
        // A line that starts past the start of the others: after an image
        // that starts it, or after `h` (`#h(1fr)` at the start of a line
        // pushes it right). The first line's start is the indent. The lead
        // is that of the line's leftmost item: the first in reading order
        // can be further right (a styled word of a right-to-left run). An
        // equation's first item can be inside its extent, so a line that
        // starts with one is left alone unless an image is before it.
        let start = left + margin
        let lead = line.x0 - start
        let image = unit.holes
          .iter()
          .any(h => {
            h.x1 <= line.x0 + tol && h.x0 >= start - tol && h.holds(line.y)
          })
        let spaced = align is (Left | Justify) &&
          item.ctx.equation == 0 &&
          line.items[0].ctx.equation == 0 &&
          lead > space_gap * item.size.abs()
        if lead > tol && (image || spaced) {
          push_run(
            pieces,
            "\u{A0}",
            gap_run(gap_style(None), item, '\u{A0}', lead),
          )
        }
      }
      // An item too short to show its tracking (a hyphen) has that of the
      // text before it, not of the spaces for gaps and images, nor a copy
      // of a `repeat`, whose last character has its own.
      let fill = fill_of(item)
      let style = match (item.tracking, tracked, fill) {
        (None, Some(tracking), None | Some({ repeat: None, .. })) =>
          { ..run_style(item), tracking, }
        (None, _, Some({ repeat: Some(_), inner, .. })) =>
          { ..run_style(item), tracking: inner, }
        _ => run_style(item)
      }
      if item.ctx.repeat is None {
        tracked = Some(style.tracking)
      }
      // A space next to the copies does not break, and that before them
      // takes the room up to them.
      let chars : Array[Char] = text.iter().collect()
      let next = line.logical.get(j + 1)
      if item.ctx.repeat is None {
        if chars.last() is Some(' ') &&
          next is Some({ ctx: { repeat: Some(_), .. }, .. }) {
          chars[chars.length() - 1] = '\u{A0}'
        }
        if chars is [' ', ..] &&
          j > 0 &&
          line.logical[j - 1].ctx.repeat is Some(_) {
          chars[0] = '\u{A0}'
        }
      }
      // The copy's last character, or the space before the copies, takes
      // the room; an image after the copy takes it as a space of its own.
      let image_next = next is Some(next) &&
        image_gap(unit.holes, line, item, next) is Some(_)
      let room = match fill {
        Some({ extra, .. }) if image_next => extra
        Some({ room, .. }) => room
        None => style.tracking
      }
      // After the spaces that start the line (a space after a shape).
      if opens && text.iter().any(c => c != ' ' && c != '\u{A0}') {
        let style = match equation {
          Some(_) => math_style(unit, item, sized(item))
          None => style
        }
        pieces.push(Run(mark.to_string(), mark_style(style)))
        open = Some(mark)
        opens = false
      }
      let item_from = piece_chars(pieces)
      match equation {
        Some(equation) => {
          equation.placed = true
          pieces.push(Math(equation, math_style(unit, item, sized(item))))
        }
        None if fill is None => {
          // A centred line moves by half the difference between its edge
          // adjustments. Cancel any opening compression the shared box
          // could not take against this line's closing compression.
          let balance = if align is Center && next is None {
            opening(line) - leading
          } else {
            0.0
          }
          push_spaced_text(
            pieces,
            item,
            String::from_array(chars),
            style,
            balance,
          )
        }
        None => {
          // Whole graphemes: a mark stays with its letter.
          let text = String::from_array(chars)
          // An image before the copy takes the room to it as a space of its
          // own.
          let image_before = j > 0 &&
            image_gap(unit.holes, line, line.logical[j - 1], item) is Some(_)
          let lead = match fill {
            Some({ lead, .. }) if !image_before => lead
            _ => 0.0
          }
          let first = if lead != 0.0 && text != "" {
            @unicode.grapheme_end(text, 0)
          } else {
            0
          }
          let cut = @cmp.maximum(
            first,
            @unicode.grapheme_start(text, text.length()),
          )
          let piece = (from : Int32, to : Int32) => {
            text.exact_view(start=from, end=to).to_owned()
          }
          if first == text.length() {
            push_run(pieces, text, { ..style, tracking: room + lead, })
          } else {
            push_run(pieces, piece(0, first), {
              ..style,
              tracking: style.tracking + lead,
            })
            push_run(pieces, piece(first, cut), style)
            push_run(pieces, piece(cut, text.length()), {
              ..style,
              tracking: room,
            })
          }
        }
      }
      let item_to = piece_chars(pieces)
      if item_to > item_from {
        let rank = line.items
          .search_by(x => physical_equal(x, item))
          .unwrap_or(j)
        placed.push((item_from, item_to, rank, item.level))
      }
    }
    if !display &&
      (
        rtl ||
        line.reads_rtl ||
        line.logical.iter().any(item => item.level % 2 == 1)
      ) {
      settle_order(pieces, rtl, line_from, placed)
    }
    guard i < n - 1 else { break }
    // PowerPoint breaks an equation's lines itself, where the box wraps.
    let end = line.logical[line.logical.length() - 1]
    if equation_of(equations, end) is Some(_) && equation_goes_on(lines, i) {
      soft_before = true
      // An inline one only where the box wraps, so as narrow as keeps
      // the next of its pieces off the line, as for words; a display
      // equation's lines are its own, though a box whose leader's width
      // would keep it from wrapping must wrap.
      if !end.ctx.display {
        wraps = true
        let next = line.x1 - line.x0 + shrunk[i] + next_segment(unit, i)
        slack = @cmp.minimum(slack, next - available(i))
      } else if has_fill {
        wraps = true
      }
      continue
    }
    // At the size of an equation's text, as the empty lines are set.
    let last = { ..run_style(end), size: sized(end), }
    // An empty line between: forced breaks, the line's at the size of its
    // largest text and the empty lines' at theirs, as they are set
    // (`set_lines`).
    if spans[i] > 1 {
      let at = (size : Double) => {
        ..last,
        size: if last.size < 0.0 {
          -size
        } else {
          size
        },
      }
      push_break(pieces, at(math[i].largest), hyphen=!mandatory_break(lines, i))
      for _ in 1..<spans[i] {
        push_break(pieces, at(empties[i]))
      }
      soft_before = false
      continue
    }
    // The width of the line with the next word, as PowerPoint would set
    // it: spaces whole, and no punctuation hanging at the end.
    let next = line.x1 - line.x0 + shrunk[i] + next_segment(unit, i)
    let available = available(i)
    let full = match align {
      // A justified line is full unless a forced break ends it.
      Justify => ends[i] <= tol
      Left | Center | Right => next > available - tol
    }
    // PowerPoint sets text a little wider or narrower than Typst, and a
    // `repeat` takes up the difference only in Typst: a paragraph with a
    // line it fills breaks where Typst does, and its box does not wrap.
    let soft = !widened &&
      !filled_par &&
      (shown[i] || (full && breakable(lines, i)))
    // Layout breaks an equation after an operator; PowerPoint needs a
    // space to break there.
    if soft && !shown[i] && equation_goes_on(lines, i) {
      push_run(pieces, " ", last)
    }
    soft_before = soft
    if soft {
      wraps = true
      slack = @cmp.minimum(slack, next - available)
    } else {
      forced[i] = true
      // Typst shows no soft hyphen at a mandatory break.
      push_break(pieces, last, hyphen=!mandatory_break(lines, i))
    }
  }
  if open is Some(m) {
    close_mark(pieces, m)
  }
  let count = if rows is [] {
    spans.fold(init=1, (sum, k) => sum + k)
  } else {
    rows.length()
  }
  let percent = if display {
    Some(100.0)
  } else if pieces.iter().any(p => p is Math(_, _)) {
    // Text lines keep Typst's pitch; a line with a taller equation
    // grows, never shrinks into the line above. PowerPoint grows a line
    // to its equations before spacing it (`set_lines`), so Typst's pitch
    // between lines one of which an equation made taller is too much: of
    // the percentages up to it, the one that sets the lines nearest
    // Typst's baselines.
    // PowerPoint spaces each line by its own text: the line of the
    // smallest text needs the most to keep Typst's pitch, an empty one too.
    let least = math.fold(init=size, (m, line) => {
      if line.largest > 0.0 {
        @cmp.minimum(m, line.largest)
      } else {
        m
      }
    })
    let least = empties.foldi(init=least, (i, m, empty) => {
      if spans[i] > 1 && empty > 0.0 {
        @cmp.minimum(m, empty)
      } else {
        m
      }
    })
    // Nor is Typst's pitch the same everywhere (a line with a taller top
    // edge): the widest step between its lines bounds the search.
    let widest = (0)
      .until(n - 1)
      .fold(init=spacing, (m, i) => {
        @cmp.maximum(m, (lines[i + 1].y - lines[i].y) / spans[i].to_double())
      })
    let most = @cmp.maximum(100.0, widest / (single_line_em * least) * 100.0)
    let typst = lines.map(line => line.y - lines[0].y)
    Some(nearest_percent(typst, math, spans, empties, spacing, most))
  } else {
    None
  }
  let pitch = match percent {
    Some(_) => spacing
    None => @cmp.maximum(1.0, whole_points(spacing))
  }
  // PowerPoint spaces its lines alike, and Typst's are not quite (exact
  // spacing in whole points, lines grown by equations): the errors are
  // spread least, as much above as below (`nearest_percent`).
  let set = set_lines(math, spans, empties, pitch, percent)
  let (first, last) = if rows is [first, .., last] {
    (first, last)
  } else if display {
    (lines[0].y, lines[0].y + (count - 1).to_double() * spacing)
  } else {
    let errors = lines.mapi((i, line) => line.y - lines[0].y - set.baselines[i])
    let least = errors.fold(init=@double.infinity, @cmp.minimum)
    let most = errors.fold(init=-@double.infinity, @cmp.maximum)
    let first = lines[0].y + (least + most) / 2.0
    (first, first + set.baselines[n - 1])
  }
  {
    plan: {
      align: if rtl {
        match align {
          Left => Right
          Right => Left
          other => other
        }
      } else {
        align
      },
      margin: emu(margin),
      indent: emu(indent),
      line_spacing: pitch,
      percent,
      space_before: 0.0,
      below: match extent {
        Some(extent) => math_line(first, last, extent, size).1 - last
        None => set.below
      },
      row_descent: row_descent * math[n - 1].largest,
      rtl,
      level: match unit.list {
        // DrawingML's levels go from 0 to 8.
        Some(list) => @cmp.minimum(list.depth, 8)
        None => 0
      },
      marker: None,
      pieces,
      continues: false,
      origins: Origin(
        map_fit.map(fit => {
          [
            for item in unit.items if item.color.a > 0 => item.origin(fit)
          ]
        }),
      ),
    },
    container: unit.container,
    role: unit.role,
    artifact: unit.artifact,
    list: unit.list,
    label: lines[0].logical.filter(i => i.ctx.label),
    label_rtl: lines[0].label_rtl,
    numbered: None,
    drawn: Drawn::of(unit.items),
    surface: None,
    slot: None,
    column,
    angle: unit.items[0].angle,
    first,
    last,
    lines: count,
    above: set.above,
    extent,
    size,
    widest: lines.fold(init=0.0, (m, l) => @cmp.maximum(m, l.x1 - l.x0)),
    wraps,
    filled: filled_par,
    forced,
    number: unit.items[0].ctx.number,
    tracked,
    text_top: match ink {
      Some((top, _)) => top
      _ =>
        lines[0].y -
        top_edge(lines[0], sizes) -
        equation_growth(lines[0], sizes).0
    },
    text_bottom: lines[lines.length() - 1].y,
    // On the side the lines grow to.
    keeps: match (align, rtl) {
      (Center, _) => Middle
      (Justify, _) => BothEdges
      (Left, false) | (Right, true) => LeftEdge
      (Left, true) | (Right, false) => RightEdge
    },
    extra: match (align, rtl) {
      (Center, _) => { left: leading + need / 2.0, right: need / 2.0, }
      (Left | Justify, false) | (Right, true) => { left: leading, right: need, }
      (Left | Justify, true) | (Right, false) =>
        { left: leading + need, right: 0.0, }
    },
    slack,
  }
}

///|
/// The alignment of lines that start and end `starts` and `ends` from the
/// start and end of their column; `shown[i]` tells whether line `i` ends
/// in a break that its text shows, `filled[i]` whether items repeated to
/// fill it make it reach the end (an outline entry's dots), whatever its
/// alignment. In a column that is just the extent of the lines (not
/// `framed`), the widest line reaches its end anyway.
fn alignment(
  starts : Array[Double],
  ends : Array[Double],
  shown : Array[Bool],
  filled : Array[Bool],
  framed : Bool,
  stretched : Bool,
) -> ParAlign {
  let n = starts.length()
  let tol = position_tolerance
  // A line that a `repeat` fills reaches the column's end at any
  // alignment: it tells nothing.
  let telling = (0).until(n).filter(i => !filled[i]).collect()
  // A filled line of centred text spans the column (its last character
  // may hang): an indented one is not centred.
  let balanced = telling.iter().any(i => starts[i] > tol) &&
    telling.iter().all(i => (starts[i] - ends[i]).abs() <= 2.0 * tol) &&
    (0)
    .until(n)
    .all(i => {
      !filled[i] || starts[i] <= tol || (starts[i] - ends[i]).abs() <= 2.0 * tol
    })
  // Layout stretched a line, every line but the last fills the column
  // unless a forced break ends it, and the lines after the first start at
  // the margin. A ragged line can end at the column's end too.
  let full = (0).until(n - 1).filter(i => ends[i] <= tol).count()
  let margin = if n >= 2 {
    starts[1:].iter().fold(init=starts[1], @cmp.minimum)
  } else {
    0.0
  }
  // With the lines after the first set in from the column's start, the
  // last line stops short of its end, unless a `repeat` fills it: else the
  // lines are right-aligned.
  let justified = stretched &&
    n >= 2 &&
    margin >= 0.0 &&
    (margin <= tol || ends[n - 1] > tol || filled[n - 1]) &&
    starts[1:].iter().all(a => a - margin <= tol) &&
    full >= (if framed { 1 } else { 2 }) &&
    (0).until(n - 1).all(i => ends[i] <= tol || !shown[i])
  if balanced {
    Center
  } else if justified {
    Justify
  } else if telling.iter().all(i => ends[i] <= tol) &&
    telling.iter().any(i => starts[i] > tol) {
    Right
  } else {
    Left
  }
}

///|
/// The text of an item as a run shows it: without the directional
/// embeddings that layout wraps text against the paragraph's direction in,
/// since the runs are in reading order and PowerPoint finds their direction
/// from their letters. Soft hyphens stay: layout draws a hyphenated line's
/// hyphen as a soft hyphen, which PowerPoint shows only where it breaks a
/// line, so it can break where Typst did.
fn run_text(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '\u{202A}'..<='\u{202E}' | '\u{2066}'..<='\u{2069}' => ()
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// Whether line `i` starts with the hyphen that some languages repeat at
/// the start of a line broken at a hyphen: in the text, there is one.
fn repeats_hyphen(lines : Array[Line], i : Int32) -> Bool {
  guard i > 0 && lines[i].logical.length() > 1 else { return false }
  let before = lines[i - 1].logical
  lines[i].logical[0].text == "-" &&
  before[before.length() - 1].text.has_suffix("-")
}

///|
/// The items at the start of line `i`, without a hyphen that repeats the
/// one ending the line before.
fn next_start(lines : Array[Line], i : Int32) -> ArrayView[Item] {
  let items = lines[i].logical
  if repeats_hyphen(lines, i) {
    items[1:]
  } else {
    items[:]
  }
}

///|
/// Whether the text could break after line `i` by itself, by a mandatory
/// break or not: it shows the break, or has a break opportunity there. A
/// box is as narrow as such a break needs, so its text keeps its box where
/// a mandatory break forces the break too.
fn opportunity(lines : Array[Line], i : Int32) -> Bool {
  let next = next_start(lines, i + 1)
  !rows_apart(lines[i], next) &&
  (lines[i].shows_break() || breaks_by_text(lines, i))
}

///|
/// Whether layout broke line `i` of a paragraph by a mandatory break (a
/// forced break, a newline or its paragraph's end, `MarkedLine::mandatory`): PowerPoint must
/// break there too, though the next word would not have fitted either, or
/// the text shows a break opportunity, and never wrap elsewhere instead.
fn mandatory_break(lines : Array[Line], i : Int32) -> Bool {
  // From the paragraph line its last item is on (an inline box's that
  // breaks, after text before the box) to the next line's: a break inside
  // the paragraph they share at the first level they differ, or the end of
  // the line's paragraph where the next is another's (a stack's next
  // child, a display equation, which is on none), or the start of a
  // paragraph inside the one it ends on (a stack's child after a display
  // equation). Lines read in their order: in right-to-left text, the end
  // of a line is its left. A paragraph that goes on from the line to the
  // next tells first, the deepest (a box that wraps beside another box
  // whose paragraph ends, a number read after it).
  let (above, below) = (lines[i].read_marked, lines[i + 1].read_marked)
  let mut deepest : (Int32, Bool)? = None
  for a in above {
    for k, la in a {
      let goes_on = below
        .iter()
        .any(b => {
          b.get(k) is Some(lb) && lb.par == la.par && lb.index == la.index + 1
        })
      if goes_on && !(deepest is Some((d, _)) && d >= k) {
        deepest = Some((k, la.mandatory))
      }
    }
  }
  if deepest is Some((_, mandatory)) {
    return mandatory
  }
  let a = above.last().unwrap_or([])
  let b = below.get(0).unwrap_or([])
  for k in 0..<a.length() {
    match b.get(k) {
      Some(lb) if lb.par == a[k].par =>
        if lb.id != a[k].id {
          return lb.index > a[k].index && a[k].mandatory
        }
      _ => return a[k].mandatory
    }
  }
  b.get(a.length()) is Some(inner) && inner.index == 0
}

///|
/// Whether a line and the next are rows of an equation that is text, which
/// break where layout's do: never by PowerPoint's wrapping.
fn rows_apart(line : Line, next : ArrayView[Item]) -> Bool {
  guard next is [first, ..] else { return false }
  let end = line.logical[line.logical.length() - 1]
  end.ctx.row >= 0 && first.ctx.row >= 0 && end.ctx.row != first.ctx.row
}

///|
/// Whether PowerPoint could break between a line and the next by itself:
/// their text has a line break opportunity there (UAX #14), or an inline
/// equation goes on (a space is added where layout broke it). A forced
/// break (`\`) takes the space before it along, so letters meet where
/// Typst was told to break; a display equation's rows are lines of their
/// own.
fn breakable(lines : Array[Line], i : Int32) -> Bool {
  !mandatory_break(lines, i) && breaks_by_text(lines, i)
}

///|
/// Whether the text has a break opportunity after line `i`, by a mandatory
/// break or not (`breakable`).
fn breaks_by_text(lines : Array[Line], i : Int32) -> Bool {
  let line = lines[i]
  let next = next_start(lines, i + 1)
  guard next is [first, ..] else { return false }
  if rows_apart(line, next) {
    return false
  }
  let end = line.logical[line.logical.length() - 1]
  if equation_goes_on(lines, i) {
    return !end.ctx.display
  }
  // Items whose text another item has (`Mark::OwnText`) keep only their
  // room: the break is between the text around them.
  let end = line.last_text()
  let first = next.iter().find_first(item => item.text != "").unwrap_or(first)
  let before = run_text(end.text)
  let breaks = @linebreak.default_segmenter().segment_str(
    before + run_text(first.text),
  )
  breaks.contains(@syntax.utf8_len(before))
}

///|
/// Whether a line may break between an inline equation and the text item
/// after it: layout sets the equation as an object replacement character
/// (UAX #14 class CB), so not before closing punctuation.
fn breaks_after_equation(item : Item) -> Bool {
  let object = "\u{FFFC}"
  @linebreak.default_segmenter()
  .segment_str(object + run_text(item.text))
  .contains(@syntax.utf8_len(object))
}

///|
/// The width of the text at the start of a line up to its first line
/// break opportunity, without the spaces there: what did not fit on the
/// line before when Typst broke the line. A piece of an inline equation
/// is as wide as its room (`piece_segment`), its parts stacked or not.
fn first_segment(items : ArrayView[Item], rooms : Array[Room]) -> Double {
  let mut width = 0.0
  for k, item in items {
    if piece_room(rooms, item) is Some(room) {
      return width + piece_segment(items[k:], room, rooms)
    }
    let text = item.source.text
    let breaks = @linebreak.default_segmenter().segment_str(text)
    let len = breaks[breaks.length() - 1]
    let end = if breaks.length() > 1 { breaks[1] } else { 0 }
    if end < len || text.has_suffix(" ") {
      return width + width_before(item, end)
    }
    width += item.width
  }
  width
}

///|
/// The width the start of line `i + 1` of a unit would add to line `i`, up
/// to where it could break again: its next word with the space before it,
/// or, where an equation goes on, its pieces up to the next Typst may
/// break after (`equation_segment`).
fn next_segment(unit : TextUnit, i : Int32) -> Double {
  let lines = unit.lines
  let line = lines[i]
  let next = next_start(lines, i + 1)
  let end = line.logical[line.logical.length() - 1]
  if !equation_goes_on(lines, i) {
    return line.trailing_space() + first_segment(next, unit.rooms)
  }
  match
    lines[i + 1].bare.iter().find_first(r => r.equation == end.ctx.equation) {
    Some(room) if next is [] || next[0].ctx.equation != end.ctx.equation =>
      spacing_after(end, unit.rooms) + room_segment(room, next, unit.rooms)
    _ => equation_segment(end, next, unit.rooms)
  }
}

///|
/// Whether the equation that ends line `i` goes on at the start of the
/// next line: with its items (a display equation's next row too), or, for
/// an inline equation, with a piece that draws no glyph there (a hidden
/// term, `Line::bare`).
fn equation_goes_on(lines : Array[Line], i : Int32) -> Bool {
  guard i + 1 < lines.length() else { return false }
  let line = lines[i]
  let end = line.logical[line.logical.length() - 1]
  guard end.ctx.equation != 0 else { return false }
  match next_start(lines, i + 1) {
    [first, ..] if first.ctx.equation == end.ctx.equation => true
    _ =>
      lines[i + 1].bare
      .iter()
      .any(room => room.equation == end.ctx.equation && !end.ctx.display)
  }
}

///|
/// The spacing after the piece of an inline equation that ends a line,
/// which layout gives the paragraph (after an operator) and PowerPoint
/// sets before the next piece.
fn spacing_after(end : Item, rooms : Array[Room]) -> Double {
  match piece_room(rooms, end) {
    Some({ after: Some(after), .. }) => after.width()
    _ => 0.0
  }
}

///|
/// The width an inline equation's next line would add to the line ending
/// at `end`, up to where Typst may break it again: the spacing after the
/// piece ending the line, which layout gives the paragraph (after an
/// operator) and PowerPoint sets before the next piece, and the next piece
/// (`Context::piece`), which layout gives the paragraph whole: their
/// rooms, as layout marks them (`Room`). Where no room tells, the items of
/// the piece, or of the equation up to the line's end, without spacing.
fn equation_segment(
  end : Item,
  items : ArrayView[Item],
  rooms : Array[Room],
) -> Double {
  guard items is [first, ..] else { return 0.0 }
  let after = spacing_after(end, rooms)
  if piece_room(rooms, first) is Some(next) {
    return after + piece_segment(items, next, rooms)
  }
  let mut x0 = first.x
  let mut x1 = first.x + first.width
  for item in items {
    guard item.ctx.equation == first.ctx.equation &&
      item.ctx.piece == first.ctx.piece else {
      break
    }
    x0 = @cmp.minimum(x0, item.x)
    x1 = @cmp.maximum(x1, item.x + item.width)
  }
  after + x1 - x0
}

///|
/// The room of the piece of an inline equation that an item is in, as
/// layout marks it (`Room`), if it does.
fn piece_room(rooms : Array[Room], item : Item) -> Room? {
  guard item.ctx.equation != 0 && item.ctx.piece >= 0 else { return None }
  rooms
  .iter()
  .find_first(r => {
    !r.hidden && r.equation == item.ctx.equation && r.piece == item.ctx.piece
  })
}

///|
/// The width of the piece of an inline equation that `items` start with,
/// whose room is `room`, up to where a line may break: after it, which
/// layout gives the paragraph whole, but for text after the equation's
/// last piece with no break between (`$a = e$,`), as Typst measures it.
fn piece_segment(
  items : ArrayView[Item],
  room : Room,
  rooms : Array[Room],
) -> Double {
  let first = items[0]
  let rest = items.search_by(i => {
    i.ctx.equation != first.ctx.equation || i.ctx.piece != first.ctx.piece
  })
  room_segment(room, items[rest.unwrap_or(items.length()):], rooms)
}

///|
/// The width of a piece of an inline equation whose room is `room`, and
/// of the text `rest` after it up to where a line may break
/// (`piece_segment`).
fn room_segment(
  room : Room,
  rest : ArrayView[Item],
  rooms : Array[Room],
) -> Double {
  let width = room.x1 - room.x0
  guard rest is [next, ..] &&
    next.ctx.equation == 0 &&
    !breaks_after_equation(next) else {
    return width
  }
  width + @cmp.maximum(0.0, next.x - room.x1) + first_segment(rest, rooms)
}

///|
/// The width of an item's text before UTF-8 offset `end`, without the
/// spaces just before it.
fn width_before(item : Item, end : Int32) -> Double {
  let mut bytes = 0
  let mut visible = 0
  for c in item.source.text {
    guard bytes < end else { break }
    bytes += @bidi.utf8_char_len(c.to_int())
    if c != ' ' {
      visible = bytes
    }
  }
  item.source.glyphs.fold(init=0.0, (w, g) => {
    if g.range_start.to_int() < visible {
      w + g.x_advance.get() * item.source.size.to_pt() * item.scale
    } else {
      w
    }
  })
}

///|
/// The language of an item's run. PowerPoint sets a run in a right-to-left
/// language as one right-to-left unit (`settle_order`), so text that layout
/// set left to right in one (Latin words and numbers in Arabic) takes a
/// left-to-right language, as PowerPoint gives text typed so: else its
/// runs (a word in bold) would read right to left one after the other.
fn run_lang(item : Item) -> String {
  if item.ltr_run {
    "en"
  } else {
    item.lang
  }
}

///|
/// Which items of a line take a left-to-right language (`run_lang`): those
/// with no right-to-left letters that layout set left to right in a
/// right-to-left language, at the paragraph's level in a left-to-right
/// one: PowerPoint has no other level than the paragraph's for a letter
/// of that direction, but sets a run in a right-to-left language as a
/// unit, right to left, and its letters left to right in it. A space or punctuation that layout set right to
/// left keeps its language and so is a right-to-left unit of its own: in
/// a run with the words before it, PowerPoint would set it at their level
/// (a space after an English word before Arabic on the word's other side).
/// The spaces that end a line are at the paragraph's level (rule L1), but
/// not where PowerPoint breaks the line otherwise: they are left to right
/// between left-to-right text before them and on the next line (its first
/// letters or digits).
fn mark_runs(line : Line, next : Line?) -> Unit {
  let blank = (item : Item) => {
    item.text.iter().all(c => @bidi.bidi_class(c) is (WS | BN | S))
  }
  let mut end = line.logical.length()
  while end > 0 && blank(line.logical[end - 1]) {
    end -= 1
  }
  for k, item in line.logical {
    item.ltr_run = if k >= end && k > 0 {
      // Between the text before it and the next line's, as it is where
      // PowerPoint wraps elsewhere.
      let before = line.logical[k - 1]
      let after = match
        next.bind(next => {
          next.logical
          .iter()
          .find_first(first => {
            first.text
            .iter()
            .any(c => @bidi.bidi_class(c) is (L | R | AL | EN | AN))
          })
        }) {
        Some(first) =>
          !first.lang_rtl ||
          (
            first.text.iter().any(c => @bidi.bidi_class(c) is (L | EN)) &&
            !first.text.iter().any(c => @bidi.bidi_class(c) is (R | AL))
          )
        None => true
      }
      // Left to right before it as Typst reads it: digits after an Arabic
      // word are Arabic numbers (rule W2), after a Latin one Latin (W7).
      let left = {
        let mut found : Bool? = None
        for j = k - 1; j >= 0 && found is None; j = j - 1 {
          let text = line.logical[j].text
          for c in text.rev_iter() {
            match @bidi.bidi_class(c) {
              L => found = Some(true)
              R | AL | AN => found = Some(false)
              _ => ()
            }
            if found is Some(_) {
              break
            }
          }
        }
        found.unwrap_or(!line.reads_rtl)
      }
      item.lang_rtl && (before.ltr_run || !before.lang_rtl) && left && after
    } else {
      item.lang_rtl &&
      (if line.reads_rtl { item.level % 2 == 0 } else { item.level == 0 }) &&
      !item.text.iter().any(c => @bidi.bidi_class(c) is (R | AL))
    }
  }
}

///|
fn run_style(item : Item) -> RunStyle {
  {
    font: item.face.family,
    hints: item.face.hints,
    size: item.size,
    bold: item.face.bold,
    italic: item.face.italic,
    color: item.color,
    lang: run_lang(item),
    // In hundredths of a point, as DrawingML has it.
    tracking: (item.tracking.unwrap_or(0.0) *
    item.source.size.to_pt() *
    item.scale *
    100.0).round() /
    100.0,
    baseline: match item.script {
      -1 => -25
      1 => 30
      _ => 0
    },
    underline: item.underline,
    underline_color: item.underline_color,
    underline_width: item.underline_width,
    strike: item.ctx.strike,
    highlight: item.ctx.highlight,
    link: item.ctx.link,
  }
}

///|
/// DrawingML puts the gap after the preceding character. Split only at
/// whole graphemes, without inserting a space into the editable text.
fn push_spaced_text(
  pieces : Array[Piece],
  item : Item,
  text : String,
  style : RunStyle,
  balance : Double,
) -> Unit {
  guard item.cjk is Some(gaps) && item.source.text.has_prefix(text) else {
    return push_run(pieces, text, style)
  }
  let mut from = 0
  let mut end = 0
  let mut byte = 0
  for gap in gaps {
    guard gap.0 > 0 &&
      item.source.glyphs.get(gap.0 - 1) is Some(glyph) &&
      glyph.range_start < glyph.range_end else {
      continue
    }
    let target = glyph.range_end.to_int()
    let mut cut = end
    while byte < target && end < text.length() {
      cut = end
      end = @unicode.grapheme_end(text, end)
      byte += @syntax.utf8_len(text[cut:end])
    }
    guard byte == target && cut < end else { continue }
    let delta = gap.1 * item.scale
    let spacing = if end == text.length() && delta < 0.0 {
      @cmp.minimum(0.0, delta + balance)
    } else {
      delta
    }
    push_run(pieces, text[from:cut].to_owned(), style)
    push_run(pieces, text[cut:end].to_owned(), {
      ..style,
      tracking: style.tracking + spacing,
    })
    from = end
  }
  push_run(pieces, text[from:].to_owned(), style)
}

///|
/// Append text, merging it into the previous run of the same style.
fn push_run(pieces : Array[Piece], text : String, style : RunStyle) -> Unit {
  guard text != "" else { return }
  match pieces.last() {
    Some(Run(prev, prev_style)) if prev_style == style &&
      !is_mark(prev) &&
      !is_mark(text) => pieces[pieces.length() - 1] = Run(prev + text, style)
    _ => pieces.push(Run(text, style))
  }
}

///|
/// The most options for marks (four a place) on a line for which
/// `settle_order` tries two marks at once.
let pair_options = 48

///|
/// The characters of pieces as PowerPoint reads them (`settle_order`): an
/// equation is one neutral object, a line break a line separator.
fn piece_text(piece : Piece) -> String {
  match piece {
    Run(text, _) => text
    LineBreak(_) => "\u{2028}"
    Math(_, _) => "\u{FFFC}"
  }
}

///|
/// The number of characters (code points) of pieces' text.
fn piece_chars(pieces : Array[Piece]) -> Int32 {
  pieces.iter().fold(init=0, (n, piece) => n + piece_text(piece).iter().count())
}

///|
/// Whether a run's language tag (`ar`, `he-IL`) is of a language written
/// right to left.
fn rtl_language(tag : String) -> Bool {
  let primary = match tag.find("-") {
    Some(i) => tag.exact_view(start=0, end=i).to_owned()
    None => tag
  }
  @library.Lang(primary).dir() is RTL
}

///|
/// The order of marks in a line's text: by place, a mark at the end of the
/// run before a place first (`settle_order`).
fn mark_order(mark : (Int32, Char, Bool)) -> (Int32, Int32) {
  (mark.0, if mark.2 { 1 } else { 0 })
}

///|
/// How PowerPoint reads a piece of a line (`settle_order`).
priv enum RunKind {
  Ltr
  Rtl
  Atom
  Other
}

///|
/// Directional marks (LRM, RLM) in a line's text where PowerPoint would
/// draw its items in another order than Typst. Each of `items` is the
/// characters of one item's text in the pieces', from `from` on, its place
/// from the left in Typst's line and its bidi level there. Marks go where
/// they bring the most items to Typst's order, as long as they do: layout
/// reads an inline box as one neutral character, which
/// PowerPoint cannot know (two English buttons in Arabic would else be one
/// run with each one's text on the other's background).
///
/// PowerPoint 16 has no embedding levels. It reads a run of letters or
/// digits in a right-to-left language as one strong character, of the
/// direction of its first letter (or right to left), set right to left in
/// itself, which the digits after it do not see and a space or
/// punctuation beside it takes as of its own run's language (a space after
/// an English word before Arabic is the word's, set on its other side),
/// and the characters of other runs as they are, with an equation as one
/// neutral object (`run_lang`). A mark therefore goes into a run of the
/// latter: after a word, or at the start or the end of the run. Items of neutrals only do not
/// count: Typst may set a bracket in a run of the other direction,
/// mirrored, where PowerPoint sets it outside, and an item is where its
/// letters and digits are.
fn settle_order(
  pieces : Array[Piece],
  rtl : Bool,
  from : Int32,
  items : Array[(Int32, Int32, Int32, Int32)],
) -> Unit {
  guard items.length() > 1 else { return }
  let chars : Array[Char] = []
  let is_strong = (c : Char) => @bidi.bidi_class(c) is (L | R | AL | EN | AN)
  // Each piece's characters, whether it is a run of text and how PowerPoint
  // reads it: `Ltr` and `Rtl` for runs in a language of that direction,
  // `Atom` for such a run with letters or digits, `Other` for an equation
  // or a line break.
  let runs : Array[(Int32, Int32, Bool, RunKind)] = []
  for piece in pieces {
    let start = chars.length()
    for c in piece_text(piece) {
      chars.push(c)
    }
    let (text, kind) = match piece {
      Run(_, style) if rtl_language(style.lang) =>
        (
          true,
          if chars[start:].iter().any(is_strong) {
            RunKind::Atom
          } else {
            Rtl
          },
        )
      Run(_, _) => (true, Ltr)
      _ => (false, Other)
    }
    runs.push((start, chars.length(), text, kind))
  }
  let level = if rtl { @bidi.Level::rtl() } else { @bidi.Level::ltr() }
  let strong = items.map(item => chars[item.0:item.1].iter().any(is_strong))
  // Each character's place inside its unit, from the left, if it is in one.
  let inner = Array::make(chars.length(), 0)
  for run in runs {
    let (start, end, _, kind) = run
    guard kind is Atom && end > from && end > start else { continue }
    let text = String::from_array(chars[start:end].to_owned())
    let info = @bidi.BidiInfo::new(text, Some(@bidi.Level::rtl()))
    let levels = []
    let mut byte = 0
    for c in text {
      levels.push(info.levels[byte])
      byte += @bidi.utf8_char_len(c.to_int())
    }
    for v, logical in @bidi.BidiInfo::reorder_visual(levels[:]) {
      inner[start + logical] = v
    }
  }
  // The pairs of items PowerPoint draws in the other order than Typst,
  // with marks at the given characters, each in the run of the character
  // there (`true`) or of the one before.
  let wrong = (marks : Array[(Int32, Char, Bool)]) => {
    let text : Array[Char] = []
    // How PowerPoint reads each character of the text: as its run's, or
    // as a mark (`None`).
    let kinds : Array[RunKind?] = []
    // Each character's place in the text read, or its unit's.
    let place_of = Array::make(chars.length(), -1)
    for run in runs {
      let (start, end, _, kind) = run
      guard end > from && end > start else { continue }
      if kind is Atom {
        for k in start..<end {
          place_of[k] = text.length()
        }
        // Of the direction of its first letter, its language's for digits.
        let first = chars[start:end]
          .iter()
          .find_first(c => @bidi.bidi_class(c) is (L | R | AL))
        text.push(
          if first is Some(c) && @bidi.bidi_class(c) is L {
            'a'
          } else {
            '\u{05D0}'
          },
        )
        kinds.push(Some(Atom))
        continue
      }
      for mark in marks {
        if mark.0 == start && mark.2 {
          text.push(mark.1)
          kinds.push(None)
        }
      }
      for k in start..<end {
        for mark in marks {
          if mark.0 == k && k > start {
            text.push(mark.1)
            kinds.push(None)
          }
        }
        place_of[k] = text.length()
        text.push(chars[k])
        kinds.push(Some(kind))
      }
      for mark in marks {
        if mark.0 == end && !mark.2 {
          text.push(mark.1)
          kinds.push(None)
        }
      }
    }
    // A unit is no letter to the digits after it: they take the direction
    // of the letters before it (rules W2 and W7).
    let seen : Array[Char] = text.copy()
    // The text before rule W7: numbers join (W4, W5) before digits after
    // letters take their direction.
    let numbered : Array[Char] = text.copy()
    let mut before : @bidi.BidiClass? = None
    for k, c in text {
      guard !(kinds[k] is Some(Atom)) else { continue }
      match @bidi.bidi_class(c) {
        L | R | AL as class => before = Some(class)
        EN =>
          match before {
            Some(L) => seen[k] = 'a'
            None if !rtl => seen[k] = 'a'
            Some(AL) => {
              seen[k] = '\u{0661}'
              numbered[k] = '\u{0661}'
            }
            _ => ()
          }
        _ => ()
      }
    }
    let info = @bidi.BidiInfo::new(String::from_array(seen), Some(level))
    let levels = []
    let mut byte = 0
    for c in seen {
      levels.push(info.levels[byte])
      byte += @bidi.utf8_char_len(c.to_int())
    }
    // Spaces and punctuation between letters of one direction are in it,
    // else in the paragraph's (rule N1), where numbers are right to left
    // and a unit is in the direction of the neutral's run; but those of a
    // run in a right-to-left language are right to left.
    let is_number = (k : Int32) => {
      k >= 0 &&
      k < numbered.length() &&
      @bidi.bidi_class(numbered[k]) is (EN | AN)
    }
    let joins = (k : Int32) => {
      match @bidi.bidi_class(seen[k]) {
        CS | ES => is_number(k - 1) && is_number(k + 1)
        ET => {
          let mut l = k
          while l > 0 && @bidi.bidi_class(seen[l - 1]) is ET {
            l -= 1
          }
          let mut r = k
          while r + 1 < seen.length() && @bidi.bidi_class(seen[r + 1]) is ET {
            r += 1
          }
          is_number(l - 1) || is_number(r + 1)
        }
        _ => false
      }
    }
    let neutral = (k : Int32) => {
      @bidi.bidi_class(seen[k]) is (WS | ON | CS | ES | ET | S) && !joins(k)
    }
    // The direction of a strong character (`true` right to left), as a
    // neutral of the given kind sees it.
    let side = (k : Int32, kind : RunKind) => {
      if k < 0 || k >= seen.length() {
        rtl
      } else if kinds[k] is Some(Atom) {
        !(kind is Ltr) && @bidi.bidi_class(seen[k]) is (R | AL)
      } else {
        !(@bidi.bidi_class(seen[k]) is L)
      }
    }
    let mut k = 0
    while k < seen.length() {
      guard neutral(k) else {
        k += 1
        continue
      }
      let start = k
      while k < seen.length() && neutral(k) {
        k += 1
      }
      for n in start..<k {
        guard kinds[n] is Some(kind) && !(@bidi.bidi_class(seen[n]) is NSM) else {
          continue
        }
        // Beside no unit, as the bidi algorithm has it (paired brackets
        // too, rule N0).
        let beside = (start > 0 && kinds[start - 1] is Some(Atom)) ||
          (k < kinds.length() && kinds[k] is Some(Atom))
        guard kind is Rtl || beside else { continue }
        let before = side(start - 1, kind)
        let after = side(k, kind)
        let dir = kind is Rtl || (if before == after { before } else { rtl })
        levels[n] = match (dir, rtl) {
          (false, false) => @bidi.Level::ltr()
          (false, true) => @bidi.Level(2)
          _ => @bidi.Level::rtl()
        }
      }
    }
    // The spaces that end the line are at the paragraph's level (rule L1).
    let mut k = levels.length() - 1
    while k >= 0 && @bidi.bidi_class(text[k]) is (WS | BN | S) {
      levels[k] = level
      k -= 1
    }
    let visual = @bidi.BidiInfo::reorder_visual(levels[:])
    let place = Array::make(visual.length(), 0)
    for v, logical in visual {
      place[logical] = v
    }
    let left = items.map(item => {
      let mut x = 1 << 30
      for c in item.0..<item.1 {
        if is_strong(chars[c]) && place_of[c] >= 0 {
          x = x.min(place[place_of[c]] * 65536 + inner[c])
        }
      }
      x
    })
    let mut count = 0
    for a in 0..<items.length() {
      for b in (a + 1)..<items.length() {
        if strong[a] &&
          strong[b] &&
          (left[a] < left[b]) != (items[a].2 < items[b].2) {
          count += 1
        }
      }
    }
    // An item's letters and digits read in its own direction too (a number
    // before an English word in Arabic).
    for k, item in items {
      guard strong[k] else { continue }
      let forward = item.3 % 2 == 0
      let mut last : Int32? = None
      for c in item.0..<item.1 {
        guard is_strong(chars[c]) && place_of[c] >= 0 else { continue }
        let x = place[place_of[c]] * 65536 + inner[c]
        if last is Some(prev) && x != prev && (x > prev) != forward {
          count += 1
        }
        last = Some(x)
      }
    }
    count
  }
  let marks : Array[(Int32, Char, Bool)] = []
  let mut now = wrong(marks)
  guard now > 0 else { return }
  // Where a mark can go: before an item's letters or digits, after them
  // (before the spaces after them), and at either end of each run of the
  // line, in a run that is no unit.
  let places : Array[Int32] = []
  for k, item in items {
    // Also before the line's first: a number at the start of a
    // right-to-left line.
    if strong[k] && item.0 >= from {
      places.push(item.0)
    }
    let mut end = item.1
    while end > item.0 && !is_strong(chars[end - 1]) {
      end -= 1
    }
    if end > item.0 && end < item.1 && !places.contains(end) {
      places.push(end)
    }
  }
  for run in runs {
    if run.0 > from && run.0 < chars.length() && !places.contains(run.0) {
      places.push(run.0)
    }
  }
  let read = (target : Int32) => {
    runs.search_by(run => run.0 <= target && target < run.1) is Some(p) &&
    runs[p].3 is Ltr
  }
  let options : Array[(Int32, Char, Bool)] = []
  for at in places {
    for c in ['\u{200F}', '\u{200E}'] {
      if read(at) {
        options.push((at, c, true))
      }
      // Inside a run, both sides are one place.
      let inside = runs.search_by(run => run.0 < at && at < run.1) is Some(_)
      if read(at - 1) && at - 1 >= from && !(inside && read(at)) {
        options.push((at, c, false))
      }
    }
  }
  let free = (option : (Int32, Char, Bool)) => {
    !marks.iter().any(mark => mark.0 == option.0 && mark.2 == option.2)
  }
  let try_marks = (added : Array[(Int32, Char, Bool)]) => {
    let tried = marks + added
    tried.sort_by_key(mark_order)
    wrong(tried)
  }
  while now > 0 {
    let mut best : (Array[(Int32, Char, Bool)], Int32)? = None
    for option in options {
      guard free(option) else { continue }
      let n = try_marks([option])
      if n < now && (best is None || (best is Some((_, m)) && n < m)) {
        best = Some(([option], n))
      }
    }
    // Two marks can take what neither does alone. Only in a short line:
    // each try reads the line.
    if best is None && options.length() <= pair_options {
      for a, first in options {
        guard free(first) else { continue }
        for second in options[a + 1:] {
          guard free(second) && (second.0 != first.0 || second.2 != first.2) else {
            continue
          }
          let n = try_marks([first, second])
          if n < now && (best is None || (best is Some((_, m)) && n < m)) {
            best = Some(([first, second], n))
          }
        }
      }
    }
    guard best is Some((added, n)) else { break }
    marks.append(added)
    marks.sort_by_key(mark_order)
    now = n
  }
  // Into the pieces, from the end, so that the places before stay.
  marks.sort_by_key(mark_order)
  for mark in marks.rev_iter() {
    let (at, c, own) = mark
    // The character whose run the mark goes into.
    let target = if own { at } else { at - 1 }
    guard runs.search_by(run => run.0 <= target && target < run.1) is Some(p) &&
      pieces[p] is Run(text, run_style) else {
      continue
    }
    let cut = text.offset_of_nth_char(at - runs[p].0).unwrap_or(text.length())
    pieces[p] = Run(
      text.exact_view(start=0, end=cut).to_owned() +
      c.to_string() +
      text.exact_view(start=cut, end=text.length()).to_owned(),
      run_style,
    )
  }
}

///|
/// The style of a directional mark in text of `style`: of its font and
/// size, with nothing that would draw it or give it room (tracking, a
/// link, decorations).
fn mark_style(style : RunStyle) -> RunStyle {
  {
    ..style,
    // In a right-to-left language, PowerPoint reads it as a unit of its own
    // that the digits after it do not see (`settle_order`).
    lang: if rtl_language(style.lang) {
      "en"
    } else {
      style.lang
    },
    tracking: 0.0,
    baseline: 0,
    underline: false,
    strike: false,
    highlight: None,
    link: None,
  }
}

///|
/// Whether a run is a directional mark alone (`close_mark`), which no text
/// joins.
fn is_mark(text : String) -> Bool {
  text == "\u{200E}" || text == "\u{200F}"
}

///|
/// Close a span of text read in another direction than its paragraph's
/// with its mark: before the line breaks that end it, after the text and
/// the hyphen that a break shows (`push_break`), in the style of the text
/// it closes. The spaces that end it are the paragraph's (as at the end of
/// a line, Unicode's rule L1), and so is the room of an image after it:
/// PowerPoint would read them in the span's direction where it sets them
/// on one line with the text after the span, and move them.
fn close_mark(pieces : Array[Piece], mark : Char) -> Unit {
  let mut at = pieces.length()
  while at > 0 && pieces[at - 1] is LineBreak(_) {
    at -= 1
  }
  let blank = (text : String) => {
    text != "" && text.iter().all(c => c == ' ' || c == '\u{A0}')
  }
  while at > 1 && pieces[at - 1] is Run(text, _) && blank(text) {
    at -= 1
  }
  if pieces.get(at - 1) is Some(Run(text, style)) &&
    !is_mark(text) &&
    text.trim_end(chars=" ") is kept &&
    kept.length() < text.length() &&
    kept != "" {
    pieces[at - 1] = Run(kept.to_owned(), style)
    pieces.insert(at, Run(text[kept.length():].to_owned(), style))
  }
  let style = match pieces.get(at - 1) {
    Some(Run(_, style) | Math(_, style) | LineBreak(style)) => style
    None => return
  }
  pieces.insert(at, Run(mark.to_string(), mark_style(style)))
}

///|
/// Append a line break, dropping the spaces before it.
fn push_break(
  pieces : Array[Piece],
  style : RunStyle,
  hyphen~ : Bool = true,
) -> Unit {
  end_line(pieces, hyphen~)
  pieces.push(LineBreak(style))
}

///|
/// End a line where PowerPoint does not break it itself, at a line break
/// or the end of a part of a paragraph (`parted`): without its trailing
/// spaces, a soft hyphen shown, inside the mark that closes text read in
/// another direction (`close_mark`).
fn end_line(pieces : Array[Piece], hyphen~ : Bool = true) -> Unit {
  let at = match pieces.last() {
    Some(Run(text, _)) if is_mark(text) => pieces.length() - 2
    _ => pieces.length() - 1
  }
  if pieces.get(at) is Some(Run(text, run_style)) {
    let text = text.trim_end(chars=" ").to_owned()
    // PowerPoint shows a soft hyphen only where it breaks a line itself:
    // Typst's shows where it broke there (`hyphen`), not at a mandatory
    // break.
    let text = if text.has_suffix("\u{AD}") {
      text.trim_end(chars="\u{AD}").to_owned() + (if hyphen { "-" } else { "" })
    } else {
      text
    }
    if text != "" {
      pieces[at] = Run(text, run_style)
    } else {
      pieces.remove(at) |> ignore
    }
  }
}

///|
/// How far apart two paragraphs of a box may be, in lines: further, and
/// they were laid out apart (`v(1fr)` between them); editing the first
/// would push the second away from where it belongs.
let paragraph_gap = 2.0

///|
/// The most space above a paragraph that DrawingML allows, in points.
let max_space_before = 1584.0

///|
/// Whether a paragraph goes in the same box as the one before it.
fn joins(prev : Paragraph, next : Paragraph) -> Bool {
  let space = space_between(prev, next)
  prev.role == Body &&
  next.role == Body &&
  physical_equal(prev.container, next.container) &&
  prev.surface == next.surface &&
  !restarts(prev, next) &&
  (prev.column.left - next.column.left).abs() <= position_tolerance &&
  (prev.column.right - next.column.right).abs() <= position_tolerance &&
  (prev.angle - next.angle).abs() <= 1.0e-6 &&
  space >= -position_tolerance &&
  // Parts of one paragraph are as far apart as its lines are.
  (
    next.plan.continues ||
    space <=
    paragraph_gap * @cmp.maximum(prev.plan.line_spacing, next.plan.line_spacing)
  ) &&
  space <= max_space_before
}

///|
/// Whether a numbered list starts right after another at the same level,
/// whose count PowerPoint would continue in one box.
fn restarts(prev : Paragraph, next : Paragraph) -> Bool {
  prev.numbered is Some(_) &&
  next.numbered is Some(_) &&
  prev.plan.level == next.plan.level &&
  (prev.list, next.list) is (Some(a), Some(b)) &&
  !physical_equal(a.list, b.list)
}

///|
/// The space PowerPoint must add above a paragraph so its first line is
/// where Typst put it.
fn space_between(prev : Paragraph, next : Paragraph) -> Double {
  next.top() - prev.bottom()
}

///|
/// The top of the paragraph's first line as PowerPoint sets it
/// (`set_lines`, or `math_line` for a display equation).
fn Paragraph::top(self : Paragraph) -> Double {
  match self.extent {
    Some(extent) => math_line(self.first, self.last, extent, self.size).0
    None => self.first - self.above
  }
}

///|
/// The bottom of the paragraph's last line as PowerPoint sets it.
fn Paragraph::bottom(self : Paragraph) -> Double {
  self.last + self.plan.below
}

///|
/// The height of the paragraph's lines as PowerPoint sets them.
fn Paragraph::height(self : Paragraph) -> Double {
  self.bottom() - self.top()
}

///|
/// How much wider than their column the box of some paragraphs is on its
/// left and its right: wide enough for PowerPoint to fit every line, if
/// that brings no word up from a line below.
fn widening(paragraphs : Array[Paragraph]) -> Sides {
  let more = paragraphs.fold(init=no_sides, (m, p) => {
    left: @cmp.maximum(m.left, p.extra.left),
    right: @cmp.maximum(m.right, p.extra.right),
  })
  let slack = paragraphs.fold(init=@double.infinity, (m, p) => {
    @cmp.minimum(m, p.slack)
  })
  if more.left + more.right < slack - position_tolerance {
    more
  } else {
    no_sides
  }
}

///|
/// The most room, in em of the text, that a box of wrapping text gets
/// beyond its widest line on the side where the text is ragged: a viewer
/// that measures text a little wider than Typst still fits each line.
let spare_em = 0.25

///|
/// The room a box of wrapping paragraphs gets on its left and its right
/// beyond `used`, its widening (see `spare_em`): no more than brings no
/// word up from a line below, and only where no paragraph keeps the edge.
fn spare(paragraphs : Array[Paragraph], used : Double) -> Sides {
  guard paragraphs.iter().any(p => p.wraps) else { return no_sides }
  let slack = paragraphs.fold(init=@double.infinity, (m, p) => {
    @cmp.minimum(m, p.slack)
  })
  let size = paragraphs.fold(init=0.0, (m, p) => @cmp.maximum(m, p.size))
  let room = @cmp.minimum(slack - position_tolerance - used, spare_em * size)
  guard room > 0.0 else { return no_sides }
  if paragraphs.iter().all(p => p.keeps is LeftEdge) {
    { left: 0.0, right: room, }
  } else if paragraphs.iter().all(p => p.keeps is RightEdge) {
    { left: room, right: 0.0, }
  } else if paragraphs.iter().all(p => p.keeps is Middle) {
    { left: room / 2.0, right: room / 2.0, }
  } else {
    no_sides
  }
}

///|
/// Whether a paragraph can go in the box of `group` and wrap as they do.
fn wraps_alike(group : Array[Paragraph], next : Paragraph) -> Bool {
  // A box wraps all its lines or none: a filled line must not wrap
  // (`TextBoxPlan::filled`), a line Typst wrapped must.
  let all = [..group, next]
  !(all.iter().any(p => p.filled) && all.iter().any(p => p.wraps))
}

///|
/// Whether a paragraph can go in the box of `group` without the box's
/// widening moving any of them: a paragraph widened more than it needs on
/// a side it keeps would move.
fn widens_alike(group : Array[Paragraph], next : Paragraph) -> Bool {
  let all = [..group, next]
  let more = widening(all)
  let tol = position_tolerance
  all
  .iter()
  .all(p => {
    let left = more.left - p.extra.left
    let right = more.right - p.extra.right
    match p.keeps {
      LeftEdge => left <= tol
      RightEdge => right <= tol
      BothEdges => left <= tol && right <= tol
      Middle => (left - right).abs() <= tol
    }
  })
}

///|
/// The box of stacked paragraphs.
fn box_of(paragraphs : Array[Paragraph]) -> TextBoxPlan {
  let starts = number_starts(paragraphs)
  let first = paragraphs[0]
  let top = first.top()
  // Where PowerPoint ends the paragraphs so far, below the box's top.
  let mut height = 0.0
  let plans = []
  for i, par in paragraphs {
    // From where PowerPoint ends the paragraph above, so that the rounding
    // does not add up. `joins` allows a little overlap.
    let space_before = if i == 0 {
      0.0
    } else {
      @cmp.maximum(0.0, whole_points(par.top() - (top + height)))
    }
    height += space_before + par.height()
    let marker = match (par.numbered, starts[i]) {
      (Some({ scheme, style, .. }), Some(start)) =>
        Some(Number(scheme, start, style))
      _ => par.plan.marker
    }
    plans.push({ ..par.plan, space_before, marker, })
  }
  let more = widening(paragraphs)
  let spare = spare(paragraphs, more.left + more.right)
  let left = first.column.left - more.left - spare.left
  let right = first.column.right + more.right + spare.right
  let widest = paragraphs.fold(init=0.0, (m, p) => @cmp.maximum(m, p.widest))
  let wraps = paragraphs.iter().any(p => p.wraps)
  let code = paragraphs.iter().all(p => p.container.kind is Code(true))
  let filled = paragraphs.iter().any(p => p.filled)
  let wrap = wraps || (!code && !filled && right - left > widest + 1.0)
  // Turn the box's centre into place; PowerPoint turns the box about it.
  let width = right - left
  let (cx, cy) = (left + width / 2.0, top + height / 2.0)
  let (c, s) = (@math.cos(first.angle), @math.sin(first.angle))
  let (px, py) = (c * cx - s * cy, s * cx + c * cy)
  {
    x: emu(px - width / 2.0),
    y: emu(py - height / 2.0),
    text_top: if first.angle == 0.0 {
      emu(first.text_top)
    } else {
      emu(py - height / 2.0)
    },
    text_bottom: if first.angle == 0.0 {
      emu(paragraphs[paragraphs.length() - 1].text_bottom)
    } else {
      emu(py + height / 2.0)
    },
    w: emu(width),
    h: emu(height),
    rotation: normal_turn(first.angle * 180.0 / @math.PI),
    wrap,
    typst_wrapped: wraps,
    spare: (emu(spare.left), emu(spare.right)),
    filled,
    code,
    widest,
    role: first.role,
    artifact: first.artifact,
    placeholder: None,
    drawn: paragraphs.fold(init=first.drawn, (d, p) => d.join(p.drawn)),
    surface: first.surface,
    link: None,
    cell: first.slot,
    number: paragraphs.iter().all(p => p.number),
    paragraphs: plans,
  }
}

///|
/// Points to EMU.
fn emu(pt : Double) -> Int64 {
  (pt * emu_per_pt).round().to_int64()
}

///|
/// The width between two items next to each other on a line when an image
/// is between them. The room that an equation takes and draws nothing in
/// is the equation's (`Line::gap`).
fn image_gap(holes : Array[Hole], line : Line, a : Item, b : Item) -> Double? {
  let (l, r) = if a.x <= b.x { (a, b) } else { (b, a) }
  let (lo, hi) = (l.x + l.width, r.x)
  let tol = position_tolerance
  if hi - lo > tol &&
    holes
    .iter()
    .any(h => h.x0 >= lo - tol && h.x1 <= hi + tol && h.holds(line.y)) {
    Some(line.gap(l, lo, r, hi))
  } else {
    None
  }
}

///|
/// Whether an image is on the line with this baseline: inline images sit
/// on it, or reach across it.
fn Hole::holds(self : Hole, baseline : Double) -> Bool {
  self.top <= baseline + position_tolerance &&
  self.bottom >= baseline - position_tolerance
}

///|
/// A space `space` as wide as a gap in the text, `width` points, in the
/// style of the text after it. For an image in the text it is a no-break
/// space: PowerPoint keeps room for the picture drawn there and wraps the
/// text around it as Typst does. Between words it is as wide as Typst set
/// them apart.
fn gap_run(
  style : RunStyle,
  item : Item,
  space : Char,
  width : Double,
) -> RunStyle {
  let advance = match item.source.font.ttf() {
    Some(face) =>
      match face.glyph_index(space) {
        Some(id) => item.source.font.x_advance(id.0).map(em => em.get())
        None => None
      }
    None => None
  }
  // Most fonts' space is a quarter of an em. A negative size mirrors the
  // text; the space is as wide.
  let advance = advance.unwrap_or(0.25) * item.size.abs()
  { ..style, tracking: width - advance, }
}

///|
/// The equation that an item is part of, if PowerPoint shows it.
fn equation_of(equations : Array[EquationPlan?], item : Item) -> EquationPlan? {
  if item.ctx.equation == 0 {
    None
  } else {
    equations[item.ctx.equation - 1]
  }
}

///|
/// The baselines of the rows of the display equation that a paragraph is
/// alone (`display_equation`), top to bottom: of the pieces its items and
/// its hidden pieces are in, as layout marks them (`Context::piece`); an
/// equation array is one. Empty where layout marks none.
fn display_rows(unit : TextUnit) -> Array[Double] {
  let equation = unit.items[0].ctx.equation
  let ids : Set[Int32] = Set([])
  for item in unit.items {
    if item.ctx.piece >= 0 {
      ids.insert(item.ctx.piece)
    }
  }
  for room in unit.rooms {
    if room.equation == equation && room.piece >= 0 {
      ids.insert(room.piece)
    }
  }
  for piece in unit.rows {
    ids.insert(piece)
  }
  let rows = ids
    .iter()
    .filter_map(id => {
      match unit.pieces.get(id) {
        Some(y) if !y.is_nan() => Some(y)
        _ => None
      }
    })
    .to_array()
  rows.sort()
  rows
}

///|
/// The display equation that a paragraph is alone, which PowerPoint shows
/// as one (`m:oMathPara`, `ParPlan::display_math`): all its items are a
/// display equation's that PowerPoint can show. A display equation beside
/// other text (a heading's) or shown as text is a paragraph's text; its
/// number is a paragraph of its own (`Collector::number_unit`). So is a list item's label: PowerPoint
/// draws a marker before text only, so the label stays text before the
/// equation (`plan_markers`).
fn display_equation(
  unit : TextUnit,
  equations : Array[EquationPlan?],
) -> EquationPlan? {
  let items = unit.items
  guard items is [first, ..] &&
    equation_of(equations, first) is Some(plan) &&
    plan.display &&
    items.iter().all(i => i.ctx.equation == first.ctx.equation) else {
    return None
  }
  Some(plan)
}

///|
/// The size of the text of each equation on a page that PowerPoint shows,
/// by equation; one it doesn't is text: what most of what it draws says
/// (`EquationPlan::size`). Without that (content without a source), Typst
/// scaled its glyphs down from it by their level (`Formula::glyph_level`),
/// in the style it set the equation in (`EquationPlan::style`): its
/// largest glyphs, those that draw something, give it, scaled up as far,
/// at its math font's `ScriptPercentScaleDown` or
/// `ScriptScriptPercentScaleDown` (`EquationPlan::scales`). Item sizes are
/// Typst's.
fn equation_sizes(
  units : Array[TextUnit],
  equations : Array[EquationPlan?],
) -> Map[Int32, Double] {
  let typst = (item : Item) => (item.source.size.to_pt() * item.scale).abs()
  // Each equation's largest glyphs.
  let largest : Map[Int32, Item] = Map([])
  for unit in units {
    for item in unit.items {
      let equation = item.ctx.equation
      guard equation != 0 &&
        equations[equation - 1] is Some(_) &&
        item.text.iter().any(c => !math_blank(c)) else {
        continue
      }
      match largest.get(equation) {
        Some(m) if typst(m) >= typst(item) => ()
        _ => largest[equation] = item
      }
    }
  }
  let sizes : Map[Int32, Double] = Map([])
  for equation, item in largest {
    guard equations[equation - 1] is Some(plan) else { continue }
    sizes[equation] = match plan.size {
      Some(size) => size
      None => {
        let scale = match plan.formula.glyph_level(plan.style) {
          Some(1) => plan.scales.0
          Some(2) => plan.scales.1
          _ => 1.0
        }
        // Typst draws at no size a font scales scripts to nothing.
        if scale > 0.0 {
          typst(item) / scale
        } else {
          typst(item)
        }
      }
    }
  }
  sizes
}

///|
/// The size of an item's text: an equation's at `sizes`
/// (`equation_sizes`), whose glyphs may be smaller.
fn text_size(sizes : Map[Int32, Double], item : Item) -> Double {
  sizes.get(item.ctx.equation).unwrap_or(item.size)
}

///|
/// What PowerPoint sizes a line spaced by percentage by (`set_lines`).
priv struct LineMath {
  /// The size of its largest text, an equation's at the size of its text
  /// (`equation_sizes`), whose parts may be smaller.
  largest : Double
  /// How far the equations that PowerPoint shows in it reach above and
  /// below its baseline, if it holds any.
  reach : (Double, Double)?
}

///|
/// What PowerPoint sizes each of a paragraph's lines by, its equations'
/// text at `sizes` (`equation_sizes`). An equation
/// reaches as far as Typst's ink, and `math_leading` above it if it
/// stacks parts. PowerPoint draws it as Typst does (an inline fraction's
/// ink is as tall on both sides), so Typst's ink stands for PowerPoint's.
/// Its line is a line of text: a display equation there is in an
/// `m:oMath` of the paragraph, set inline.
fn line_math(
  unit : TextUnit,
  equations : Array[EquationPlan?],
  sizes : Map[Int32, Double],
) -> Array[LineMath] {
  unit.lines.map(line => {
    let largest = line.items.fold(init=0.0, (m, item) => {
      @cmp.maximum(m, text_size(sizes, item).abs())
    })
    let reach = line.equations.fold(init=None, (reach : (Double, Double)?, ink) => {
      let (equation, top, bottom) = ink
      guard equations[equation - 1] is Some(plan) else { return reach }
      let lead = if plan.formula.top_stacks(display=false) {
        math_leading * sizes.get(equation).unwrap_or(0.0)
      } else {
        0.0
      }
      let (above, below) = (line.y - top + lead, bottom - line.y)
      match reach {
        Some((a, b)) => Some((@cmp.maximum(a, above), @cmp.maximum(b, below)))
        None => Some((above, below))
      }
    })
    { largest, reach, }
  })
}

///|
/// The style of an equation's text: that of its item, at `size`, that of
/// its text (`equation_sizes`).
fn math_style(unit : TextUnit, item : Item, size : Double) -> RunStyle {
  let equation = item.ctx.equation
  // The equation's colour is that of most of its glyphs: a `text` rule in
  // it colours a part (its own runs say so).
  let colors : Array[(Int32, Item)] = []
  for other in unit.items {
    if other.ctx.equation == equation {
      let glyphs = other.source.glyphs.length()
      match colors.search_by(entry => entry.1.color == other.color) {
        Some(i) => colors[i] = (colors[i].0 + glyphs, colors[i].1)
        None => colors.push((glyphs, other))
      }
    }
  }
  let item = colors.fold(init=(0, item), (best, entry) => {
      if entry.0 > best.0 {
        entry
      } else {
        best
      }
    }).1
  {
    ..run_style(item),
    size,
    tracking: 0.0,
    baseline: 0,
    underline: false,
    underline_color: None,
    underline_width: None,
    strike: false,
  }
}

///|
/// The top and the bottom of an item's glyphs, if it has any.
fn item_ink(item : Item) -> (Double, Double)? {
  let bbox = item.source.bbox()
  let (a, b) = (bbox.min.y.to_pt(), bbox.max.y.to_pt())
  guard !a.is_inf() && !b.is_inf() else { return None }
  Some(
    (
      item.y + @cmp.minimum(a, b) * item.scale,
      item.y + @cmp.maximum(a, b) * item.scale,
    ),
  )
}

///|
/// The percentage of single spacing, from 100 to `most`, at which
/// PowerPoint sets a paragraph's lines (`set_lines`) nearest Typst's
/// baselines (`typst`, below the first's): where the spread of their errors is least, and of as near,
/// the largest, Typst's pitch where the lines are alike. Percentages are
/// those DrawingML holds, in thousandths (`ST_Percentage`).
///
/// A line's baseline is linear in the percentage between the points where
/// `spaced_line` changes how it spaces a line: 100%, and where a line's
/// part below its baseline stops being a quarter of it or more. There
/// each error is linear, so their spread (the largest less the least) is
/// convex: a search in each such interval finds its least, and the
/// thousandths beside each jump are tried on both sides of it.
fn nearest_percent(
  typst : Array[Double],
  math : Array[LineMath],
  spans : Array[Int32],
  empties : Array[Double],
  pitch : Double,
  most : Double,
) -> Double {
  // In thousandths of a percent, as DrawingML holds them.
  let most = (most * 1000.0).round().to_int()
  guard typst.length() > 1 && most > 100_000 else {
    return most.to_double() / 1000.0
  }
  let spread = (k : Int32) => {
    let set = set_lines(
      math,
      spans,
      empties,
      pitch,
      Some(k.to_double() / 1000.0),
    )
    let mut least = @double.infinity
    let mut largest = -@double.infinity
    for i, y in typst {
      let error = y - set.baselines[i]
      least = @cmp.minimum(least, error)
      largest = @cmp.maximum(largest, error)
    }
    largest - least
  }
  let mut best = most
  let mut best_spread = spread(most)
  let consider = (k : Int32) => {
    if k >= 100_000 && k <= most {
      let s = spread(k)
      if s < best_spread - 1.0e-6 || (s <= best_spread + 1.0e-6 && k > best) {
        best = k
        best_spread = s
      }
    }
  }
  // Where `spaced_line` changes: above 100%, and where a line's part
  // below its baseline is a quarter of the line at `m` times its single
  // height. The last thousandth at or before each.
  let jumps = [100_000, most]
  for line in math {
    let (above, below) = line_extent(line)
    let m = below / (line_descent * (above + below))
    if m > 1.0 && m * 100.0 < most.to_double() / 1000.0 {
      jumps.push((m * 100_000.0).floor().to_int())
    }
  }
  jumps.sort()
  // The thousandths beside a jump, on both sides: the model's own
  // comparison puts each where it is, whatever the rounding above.
  for jump in jumps {
    for k in (jump - 1)..<=(jump + 2) {
      consider(k)
    }
  }
  // Within each interval, the spread is convex: a ternary search finds
  // its least.
  for n in 1..<jumps.length() {
    let mut low = jumps[n - 1] + 1
    let mut high = jumps[n]
    while high - low > 2 {
      let a = low + (high - low) / 3
      let b = high - (high - low) / 3
      if spread(a) <= spread(b) {
        high = b
      } else {
        low = a
      }
    }
    for k in low..<=high {
      consider(k)
    }
  }
  best.to_double() / 1000.0
}

///|
/// The lines of a paragraph as PowerPoint sets them.
priv struct SetLines {
  /// Each line's baseline, below the first's.
  baselines : Array[Double]
  /// How far the first line reaches above its baseline, and the last
  /// below its own.
  above : Double
  below : Double
}

///|
/// How far a line reaches above and below its baseline single spaced: as
/// high as `single_line_em` of its largest text, and as far as its
/// equations reach.
fn line_extent(line : LineMath) -> (Double, Double) {
  let single = single_line_em * line.largest
  match line.reach {
    Some((above, below)) =>
      (
        @cmp.maximum((1.0 - line_descent) * single, above),
        @cmp.maximum(line_descent * single, below),
      )
    None => ((1.0 - line_descent) * single, line_descent * single)
  }
}

///|
/// How PowerPoint sets lines spaced `pitch` apart, or at `percent` of its
/// single spacing. An exact line is in whole points (`whole_points`). A
/// relative one is first set single spaced, as high as `single_line_em` of
/// its largest text and as far as its equations reach (`line_math`, one
/// for each line), then spaced (`spaced_line`). The empty lines between
/// two (`spans`) are each as high as a line of their text (`empties`, its
/// size for each gap).
fn set_lines(
  lines : Array[LineMath],
  spans : Array[Int32],
  empties : Array[Double],
  pitch : Double,
  percent : Double?,
) -> SetLines {
  // Above the baseline and below it.
  let extents = lines.map(line => {
    match percent {
      None => {
        let above = exact_above(pitch)
        (above, pitch - above)
      }
      Some(percent) => {
        let (above, below) = line_extent(line)
        spaced_line(above, below, percent / 100.0)
      }
    }
  })
  // The height of an empty line of text of a size.
  let empty = (size : Double) => {
    match percent {
      None => pitch
      Some(percent) => percent / 100.0 * single_line_em * size
    }
  }
  let baselines = [0.0]
  for i in 1..<lines.length() {
    let (_, below) = extents[i - 1]
    baselines.push(
      baselines[i - 1] +
      below +
      (spans[i - 1] - 1).to_double() * empty(empties[i - 1]) +
      extents[i].0,
    )
  }
  { baselines, above: extents[0].0, below: extents[lines.length() - 1].1, }
}
