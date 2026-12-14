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
/// How far above its ink a display equation's line starts, in em, when its
/// ink is higher than `math_ascent` (fractions, limits, matrices: 0.13 to
/// 0.17em, from 10 to 72pt).
let math_headroom = 0.15

///|
/// The top and the bottom of the line PowerPoint sets a display equation
/// in: its first and last baselines and its ink, at its size.
fn math_line(
  first : Double,
  last : Double,
  ink : (Double, Double),
  size : Double,
) -> (Double, Double) {
  let (top, bottom) = ink
  let (above, below) = (top - math_headroom * size, bottom)
  // Ink too tall for a line about any baseline in it sets the line alone:
  // stacked pieces (`1/2`) have no text on the equation's baseline.
  if above + math_ascent * size <= below - math_descent * size {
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
  /// item's first.
  label : Array[Item]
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
  /// (`set_lines`): where the error at either end is least.
  first : Double
  last : Double
  /// The number of lines PowerPoint shows, empty ones included.
  lines : Int32
  /// How far the first line reaches above its baseline, as PowerPoint
  /// sets it; the last line's reach below is `ParPlan::below`.
  above : Double
  /// The top and the bottom of its ink, for a display equation, whose line
  /// PowerPoint sizes to fit it (`math_line`).
  ink : (Double, Double)?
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
      if i + 1 < unit.lines.length() && can_break(unit.lines, i) {
        let next = line.trailing_space() +
          first_segment(next_start(unit.lines, i + 1))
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
      (Some((_, angle)), Some(cell)) =>
        match cell_frame(frames, cell, root) {
          Some(frame) =>
            Frame(inset_column(of_cell(cell), column_of(frame, fit, angle)))
          None => Lines
        }
      (Some((frame, angle)), None) =>
        match
          settle(
            units,
            frame,
            angle,
            { left: page_left, right: page_right, },
            fit,
          ) {
          Page if unit.container.kind is Placed => Lines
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
  for i, unit in units {
    let (column, framed) = match columns[i] {
      Frame(column) => (column, true)
      Page => (page, true)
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
) -> Column {
  let mut region = frame
  while !region.page {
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
    let wider = if outer.page { page } else { column_of(outer, fit, angle) }
    guard keeps_breaks(inside, wider) else { return Frame(column) }
    region = outer
  }
  Page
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
/// break too (`can_break`) would still break there in a column as wide as
/// `column`.
fn keeps_breaks(units : Array[TextUnit], column : Extent) -> Bool {
  let width = column.width()
  units
  .iter()
  .all(unit => {
    let lines = unit.lines
    (0)
    .until(lines.length() - 1)
    .all(i => {
      !can_break(lines, i) ||
      lines[i].x1 -
      lines[i].x0 +
      lines[i].trailing_space() +
      first_segment(next_start(lines, i + 1)) >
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
fn analyse(unit : TextUnit, equations : Array[EquationPlan?]) -> Paragraph {
  let lines = unit.lines
  let n = lines.length()
  let rtl = unit.rtl
  let size = unit.items.fold(init=0.0, (m, i) => @cmp.maximum(m, i.size))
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
      if rule.equation == first.ctx.equation &&
        (rule.y - line.y).abs() <= first.size * 2.0 {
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
    !(i + 1 < lines.length() && rows_apart(line, next_start(lines, i + 1)))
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
      let margin = if text_starts is [first, .. rest] {
        @cmp.maximum(0.0, rest.fold(init=first, @cmp.minimum))
      } else {
        0.0
      }
      (margin, @cmp.maximum(starts[0] - margin, -margin))
    }
    Center | Right => (centred.unwrap_or(0.0), 0.0)
  }
  // A display equation's line is as high as PowerPoint sets it. Its ink
  // is that of Typst's layout: its line holds the text PowerPoint shows
  // without equations, side by side.
  let display = lines[0].items[0].ctx.display
  let ink = if display {
    unit.items
    .fold(init=None, (ink : (Double, Double)?, item) => {
      match (ink, item_ink(item)) {
        (Some((top, bottom)), Some((above, below))) =>
          Some((@cmp.minimum(top, above), @cmp.maximum(bottom, below)))
        (None, glyphs) => glyphs
        (ink, None) => ink
      }
    })
    .unwrap_or((lines[0].y, lines[0].y))
    |> Some
  } else {
    None
  }
  let single = if ink is Some(ink) {
    let (top, bottom) = math_line(lines[0].y, lines[0].y, ink, size)
    @cmp.maximum(single_spacing(unit.items), bottom - top)
  } else {
    single_spacing(unit.items)
  }
  let (spacing, spans) = line_spacing(lines, single)
  // Spaces that Typst shrank to justify a line; PowerPoint keeps them whole.
  let shrunk = lines.map(Line::shrink)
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
  let mut tracked : Double? = None
  // A paragraph with a line a `repeat` fills keeps Typst's breaks, unless
  // an equation goes on across one: PowerPoint breaks it there itself.
  let has_fill = lines.iter().any(Line::filled)
  let filled_par = has_fill &&
    !(0)
    .until(n - 1)
    .any(i => {
      let end = lines[i].logical[lines[i].logical.length() - 1]
      end.ctx.equation != 0 &&
      next_start(lines, i + 1) is [first, ..] &&
      first.ctx.equation == end.ctx.equation
    })
  // Whether PowerPoint breaks the line before this one itself.
  let mut soft_before = false
  for i, line in lines {
    let spaced = line.spaced()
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
      // the link of the text on both sides.
      let gap_style = (before : Item?) => {
        ..run_style(item),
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
      if j > 0 && !line.logical[j - 1].ctx.label {
        let before = line.logical[j - 1]
        match image_gap(unit.holes, line, before, item) {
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
      match equation {
        Some(equation) => {
          equation.placed = true
          pieces.push(Math(equation, math_style(unit, item)))
        }
        None if fill is None =>
          push_run(pieces, String::from_array(chars), style)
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
    }
    guard i < n - 1 else { break }
    // PowerPoint breaks an equation's lines itself; a box whose leader's
    // width would keep it from wrapping must wrap.
    let end = line.logical[line.logical.length() - 1]
    if equation_of(equations, end) is Some(_) &&
      next_start(lines, i + 1) is [first, ..] &&
      first.ctx.equation == end.ctx.equation {
      soft_before = true
      if has_fill {
        wraps = true
      }
      continue
    }
    let last = run_style(end)
    // An empty line between: forced breaks.
    if spans[i] > 1 {
      for _ in 0..<spans[i] {
        push_break(pieces, last)
      }
      soft_before = false
      continue
    }
    // The width of the line with the next word, as PowerPoint would set
    // it: spaces whole, and no punctuation hanging at the end.
    let next = line.x1 -
      line.x0 +
      shrunk[i] +
      line.trailing_space() +
      first_segment(next_start(lines, i + 1))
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
      (shown[i] || (full && breakable(line, next_start(lines, i + 1))))
    // Layout breaks an equation after an operator; PowerPoint needs a
    // space to break there.
    let end = line.logical[line.logical.length() - 1]
    if soft &&
      !shown[i] &&
      end.ctx.equation != 0 &&
      next_start(lines, i + 1) is [first, ..] &&
      first.ctx.equation == end.ctx.equation {
      push_run(pieces, " ", last)
    }
    soft_before = soft
    if soft {
      wraps = true
      slack = @cmp.minimum(slack, next - available)
    } else {
      push_break(pieces, last)
    }
  }
  let count = spans.fold(init=1, (sum, k) => sum + k)
  let percent = if display {
    Some(100.0)
  } else if pieces.iter().any(p => p is Math(_, _)) {
    // Text lines keep Typst's pitch; a line with a taller equation
    // grows, never shrinks into the line above.
    Some(@cmp.maximum(100.0, spacing / (single_line_em * size) * 100.0))
  } else {
    None
  }
  let pitch = match percent {
    Some(_) => spacing
    None => @cmp.maximum(1.0, whole_points(spacing))
  }
  // PowerPoint spaces its lines alike, and Typst's are not quite (exact
  // spacing in whole points, lines grown by equations): the error adds up
  // down the paragraph, so it is as large at either end.
  let set = set_lines(lines, spans, pitch, percent)
  let (first, last) = if display {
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
      below: match ink {
        Some(ink) => math_line(first, last, ink, size).1 - last
        None => set.below
      },
      row_descent: row_descent *
      lines[n - 1].items.fold(init=0.0, (m, i) => @cmp.maximum(m, i.size.abs())),
      rtl,
      level: match unit.list {
        // DrawingML's levels go from 0 to 8.
        Some(list) => @cmp.minimum(list.depth, 8)
        None => 0
      },
      marker: None,
      pieces,
    },
    container: unit.container,
    role: unit.role,
    artifact: unit.artifact,
    list: unit.list,
    label: lines[0].logical.filter(i => i.ctx.label),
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
    ink,
    size,
    widest: lines.fold(init=0.0, (m, l) => @cmp.maximum(m, l.x1 - l.x0)),
    wraps,
    filled: filled_par,
    // On the side the lines grow to.
    keeps: match (align, rtl) {
      (Center, _) => Middle
      (Justify, _) => BothEdges
      (Left, false) | (Right, true) => LeftEdge
      (Left, true) | (Right, false) => RightEdge
    },
    extra: match (align, rtl) {
      (Center, _) => { left: need / 2.0, right: need / 2.0, }
      (Left | Justify, false) | (Right, true) => { left: 0.0, right: need, }
      (Left | Justify, true) | (Right, false) => { left: need, right: 0.0, }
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
/// Whether PowerPoint could break after line `i` where Typst did: the
/// text shows the break, or has a break opportunity there.
fn can_break(lines : Array[Line], i : Int32) -> Bool {
  let next = next_start(lines, i + 1)
  !rows_apart(lines[i], next) &&
  (lines[i].shows_break() || breakable(lines[i], next))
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
/// their text has a line break opportunity there (UAX #14), or an equation
/// goes on (a space is added where layout broke it). A forced break (`\`)
/// takes the space before it along, so letters meet where Typst was told
/// to break.
fn breakable(line : Line, next : ArrayView[Item]) -> Bool {
  guard next is [first, ..] else { return false }
  if rows_apart(line, next) {
    return false
  }
  let end = line.logical[line.logical.length() - 1]
  if end.ctx.equation != 0 && first.ctx.equation == end.ctx.equation {
    return true
  }
  let before = run_text(end.text)
  let breaks = @linebreak.default_segmenter().segment_str(
    before + run_text(first.text),
  )
  breaks.contains(@syntax.utf8_len(before))
}

///|
/// The width of the text at the start of a line up to its first line
/// break opportunity, without the spaces there: what did not fit on the
/// line before when Typst broke the line.
fn first_segment(items : ArrayView[Item]) -> Double {
  let mut width = 0.0
  for item in items {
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
fn run_style(item : Item) -> RunStyle {
  {
    font: item.face.family,
    size: item.size,
    bold: item.face.bold,
    italic: item.face.italic,
    color: item.color,
    lang: item.lang,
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
    underline: item.ctx.underline,
    underline_color: item.ctx.underline_color,
    // As layout draws it, scaled with the text.
    underline_width: item.ctx.underline_thickness.map(thickness => {
      thickness.at(item.source.size).to_pt() * item.scale
    }),
    strike: item.ctx.strike,
    highlight: item.ctx.highlight,
    link: item.ctx.link,
  }
}

///|
/// Append text, merging it into the previous run of the same style.
fn push_run(pieces : Array[Piece], text : String, style : RunStyle) -> Unit {
  guard text != "" else { return }
  match pieces.last() {
    Some(Run(prev, prev_style)) if prev_style == style =>
      pieces[pieces.length() - 1] = Run(prev + text, style)
    _ => pieces.push(Run(text, style))
  }
}

///|
/// Append a line break, dropping the spaces before it.
fn push_break(pieces : Array[Piece], style : RunStyle) -> Unit {
  if pieces.last() is Some(Run(text, run_style)) {
    let text = text.trim_end(chars=" ").to_owned()
    // PowerPoint shows a soft hyphen only where it breaks a line itself.
    let text = if text.has_suffix("\u{AD}") {
      text.trim_end(chars="\u{AD}").to_owned() + "-"
    } else {
      text
    }
    pieces.pop() |> ignore
    if text != "" {
      pieces.push(Run(text, run_style))
    }
  }
  pieces.push(LineBreak(style))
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
  space <=
  paragraph_gap * @cmp.maximum(prev.plan.line_spacing, next.plan.line_spacing) &&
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
  match self.ink {
    Some(ink) => math_line(self.first, self.last, ink, self.size).0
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
    w: emu(width),
    h: emu(height),
    rotation: normal_turn(first.angle * 180.0 / @math.PI),
    wrap,
    typst_wrapped: wraps,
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
/// The style of an equation's text: that of its item, at the size of its
/// text. Its largest text is at that size unless all of it is smaller, as
/// in a fraction alone in a line of text: then the text next to it has the
/// equation's size. (A font's MATH table scales scripts to 60–75%.)
fn math_style(unit : TextUnit, item : Item) -> RunStyle {
  let equation = item.ctx.equation
  let mut size = item.size
  let mut first = unit.items.length()
  let mut last = -1
  for i, other in unit.items {
    if other.ctx.equation == equation {
      size = @cmp.maximum(size, other.size)
      first = @cmp.minimum(first, i)
      last = i
    }
  }
  let beside = [unit.items.get(first - 1), unit.items.get(last + 1)]
  for other in beside {
    if other is Some(other) &&
      other.ctx.equation == 0 &&
      size < script_scale * other.size {
      size = other.size
      break
    }
  }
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
/// Of a font's size, the size its MATH table scales scripts to at most.
let script_scale = 0.75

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
/// How PowerPoint sets lines spaced `pitch` apart, or at `percent` of its
/// single spacing. An exact line is in whole points (`whole_points`). A
/// relative one is that share of `single_line_em` of its largest text, and
/// grows to fit its equations as a display equation's line does
/// (`math_line`). An empty line between two (`spans`) is as high as the
/// line above it.
fn set_lines(
  lines : Array[Line],
  spans : Array[Int32],
  pitch : Double,
  percent : Double?,
) -> SetLines {
  // Above the baseline, below it, and the line's height.
  let extents = lines.map(line => {
    match percent {
      None => {
        let above = exact_above(pitch)
        (above, pitch - above, pitch)
      }
      Some(percent) => {
        let largest = line.items.fold(init=0.0, (m, i) => {
          @cmp.maximum(m, i.size.abs())
        })
        let height = percent / 100.0 * single_line_em * largest
        let mut above = (1.0 - line_descent) * height
        let mut below = line_descent * height
        for item in line.items {
          if item.ctx.equation != 0 && item_ink(item) is Some((top, bottom)) {
            above = @cmp.maximum(
              above,
              line.y - (top - math_headroom * largest),
            )
            below = @cmp.maximum(below, bottom - line.y)
          }
        }
        (above, below, height)
      }
    }
  })
  let baselines = [0.0]
  for i in 1..<lines.length() {
    let (_, below, height) = extents[i - 1]
    baselines.push(
      baselines[i - 1] +
      below +
      (spans[i - 1] - 1).to_double() * height +
      extents[i].0,
    )
  }
  { baselines, above: extents[0].0, below: extents[lines.length() - 1].1, }
}
