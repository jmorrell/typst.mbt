// Text boxes (plan §3.2): a page's text as PowerPoint text boxes that keep
// the lines Typst laid out.
//
// 1. The collector (this file) gathers the text items of each paragraph:
//    a paragraph block (`Par`, a heading, a code line, ...) or text directly
//    in another block. It records what the formatting around each item adds
//    to it (underline, a subscript, ...).
// 2. `lines.mbt` splits a paragraph's items into lines and puts each line's
//    items in reading order.
// 3. `paragraph.mbt` finds the column each paragraph was laid out in, reads
//    its alignment, indents, line spacing and line breaks from where its
//    lines are, and stacks consecutive paragraphs of a block into a box.
//
// Positions are in points on the slide, turned back by the rotation of the
// text so that its lines are horizontal ("box space"). The boxes are turned
// into place at the end.

///|
/// A text box on a slide; positions and sizes in EMU.
#derive(Eq)
priv struct TextBoxPlan {
  /// The left edge of the box, before rotation.
  x : Int64
  /// The top edge of the box, before rotation.
  y : Int64
  /// Where its text starts and its last baseline, as Typst sets them, for
  /// a box that is not turned (`Paragraph::text_top`). PowerPoint's line
  /// spacing may set the box's top well above its text. A turned box's are
  /// its top and bottom.
  text_top : Int64
  text_bottom : Int64
  w : Int64
  h : Int64
  /// The clockwise rotation about the box's centre, in degrees, in
  /// [0, 360).
  rotation : Double
  /// Whether PowerPoint wraps lines at the box's width. A box that hugs
  /// lines Typst did not wrap does not wrap them either.
  wrap : Bool
  /// Whether Typst wrapped any of its lines.
  typst_wrapped : Bool
  /// The room on its left and on its right beyond its lines, in EMU
  /// (`spare`): no text is there, so a shape's side may hold it and it
  /// covers nothing (`seat_text`, `Placement::overlaps`).
  spare : (Int64, Int64)
  /// Whether a `repeat` fills one of its lines: PowerPoint sets text a
  /// little wider or narrower than Typst, and only Typst's `repeat` takes
  /// up the difference, so the box does not wrap, nor is it a table
  /// cell's text, which PowerPoint wraps.
  filled : Bool
  /// Whether all its text is code, whose lines PowerPoint must not wrap
  /// where Typst did not: a viewer without the code's font draws it in a
  /// wider one, and code wrapped in the middle of a line reads wrong.
  code : Bool
  /// The width of its widest line, in points.
  widest : Double
  /// What the box's text is: a heading's font is the theme's heading
  /// font, and a slide's title can be one.
  role : TextRole
  /// Whether the box is page furniture: a header or footer.
  artifact : Bool
  /// The slide placeholder the box is, if it is one.
  placeholder : Placeholder?
  /// Where its items are in the page's drawing order.
  drawn : Drawn
  /// The shape its text is drawn on, by its place in the drawing order.
  surface : Int32?
  /// Where clicking the box goes, when all its text is one link (see
  /// `lift_link`).
  link : LinkPlan?
  /// The table cell its text is in, if the cell is PowerPoint's (an index
  /// into the page's `CellSlot`s).
  cell : Int32?
  /// Whether its text is a display equation's number, which is beside its
  /// equation: the equation's box is where its text is.
  number : Bool
  paragraphs : Array[ParPlan]
}

///|
/// Where a text's items are in the page's drawing order: a shape drawn
/// before the first is under all of it, one drawn after the last over it.
#derive(Eq)
priv struct Drawn {
  first : Int32
  last : Int32
}

///|
fn Drawn::of(items : Array[Item]) -> Drawn {
  items.fold(init={ first: items[0].order, last: items[0].order, }, (d, i) => {
    first: @cmp.minimum(d.first, i.order),
    last: @cmp.maximum(d.last, i.order),
  })
}

///|
fn Drawn::join(self : Drawn, other : Drawn) -> Drawn {
  {
    first: @cmp.minimum(self.first, other.first),
    last: @cmp.maximum(self.last, other.last),
  }
}

///|
/// What a paragraph is, as far as the slide's layout cares.
#derive(Eq)
priv enum TextRole {
  Body
  Heading
  /// The document's title (`title()`).
  DocTitle
}

///|
/// A placeholder of the slide's layout.
#derive(Eq)
priv enum Placeholder {
  /// The slide's title, in a "Title Only" layout.
  Title
  /// A title slide's title, in a "Title Slide" layout.
  CenterTitle
}

///|
#derive(Eq)
priv struct ParPlan {
  align : ParAlign
  /// The start margin of every line, in EMU; not negative.
  margin : Int64
  /// The first line's indent from the margin, in EMU; negative for a
  /// hanging indent, but not past the box's edge.
  indent : Int64
  /// The distance between baselines, in points.
  line_spacing : Double
  /// Where the paragraph holds an equation: its line spacing as a
  /// percentage of PowerPoint's single spacing, not in exact points.
  /// PowerPoint sets equations in its own math font, to heights Typst
  /// cannot know; an exact line would not hold one, but a line spaced
  /// relatively grows to fit it (`single_line_em`).
  percent : Double?
  /// The space above the paragraph, in points.
  space_before : Double
  /// How far below its last baseline PowerPoint ends the paragraph, in
  /// points: its last line's part below the baseline (`set_lines`), or a
  /// display equation's line's (`math_line`).
  below : Double
  /// How far below its last baseline PowerPoint makes a table row hold
  /// the paragraph, in points (`row_descent`).
  row_descent : Double
  rtl : Bool
  /// The list level, from 0.
  level : Int32
  /// The bullet or number of a paragraph in a list.
  marker : Marker?
  pieces : Array[Piece]
  /// Whether it is a part of the paragraph before, one paragraph of Typst
  /// (`parted`).
  continues : Bool
  origins : Origin[Array[TextOrigin]?]
}

///|
priv struct TextOrigin {
  text : @library.TextItem
  transform : @library.Transform
}

///|
/// Keep the placed baseline, but only the rotation and uniform scale
/// supported by PowerPoint, as chosen by `Collector::item`.
fn Item::origin(self : Item, fit : PageFit) -> TextOrigin {
  let scale = @library.Ratio::new(self.scale)
  let transform = @library.Transform::translate(
      @library.Abs::pt(fit.dx + fit.scale * self.at.0),
      @library.Abs::pt(fit.dy + fit.scale * self.at.1),
    )
    .pre_concat(@library.Transform::rotate(@library.Angle::rad(self.angle)))
    .pre_concat(@library.Transform::scale(scale, scale))
  { text: self.source, transform, }
}

///|
/// Whether the paragraph is a display equation alone, which PowerPoint
/// shows as one (`m:oMathPara`).
fn ParPlan::display_math(self : ParPlan) -> Bool {
  self.pieces is [Math({ display: true, .. }, _)]
}

///|
#derive(Eq)
priv enum ParAlign {
  Left
  Center
  Right
  Justify
}

///|
#derive(Eq)
priv enum Piece {
  Run(String, RunStyle)
  /// A line break that PowerPoint would not make itself.
  LineBreak(RunStyle)
  /// An equation, in the style of its text.
  Math(EquationPlan, RunStyle)
}

///|
/// The style of a piece's text.
fn Piece::style(self : Piece) -> RunStyle {
  match self {
    Run(_, style) | LineBreak(style) | Math(_, style) => style
  }
}

///|
/// An equation that PowerPoint's equations show.
#derive(Eq)
priv struct EquationPlan {
  formula : Formula
  /// Whether it is a block of its own.
  display : Bool
  /// Whether a paragraph holds it already: the rest of its items are in
  /// it.
  mut placed : Bool
  /// How much smaller Typst sets text in its scripts and in scripts of
  /// scripts: its math font's `ScriptPercentScaleDown` and
  /// `ScriptScriptPercentScaleDown` (upstream's `style_for_script_scale`).
  scales : (Double, Double)
  /// The style Typst set it in: its own, display or text, or the other
  /// one that a style from outside set (`math.display` on an inline
  /// equation, `math.inline` on a display one; `read_equation`).
  style : @library.MathSize
  /// The size of its text, in points on the slide, as most of what it
  /// draws says (`MathReader::drawn_size`), if anything does.
  size : Double?
}

///|
/// An equation while its text is collected: what Typst drew for it.
priv struct EquationDrawing {
  equation : @library.EquationElem
  display : Bool
  span : @syntax.Span
  /// The rows of it that a region holds, from the first to before the
  /// second, of the third in all, where layout breaks it
  /// (`@library.MarkKind::EquationPart`); `None` for all.
  rows : (Int32, Int32, Int32)?
  /// The characters Typst drew for it, in drawing order.
  drawn : StringBuilder
  /// Where its glyphs are, by their source.
  glyphs : Map[@syntax.Span, DrawnExtent]
  /// Its font's space (Typst's math space), in em, once a glyph is drawn.
  mut space : Double?
  /// Its math font's constants, once a glyph in a font with a MATH table
  /// is drawn: upstream's `ctx.font()`, not a fallback font's. That is
  /// the first such font drawn: a part in another math font
  /// (`text(font: ..)`), which upstream lays out with its own, is read
  /// with it.
  mut math : @library.MathConstants?
  /// The constants of the font of its first glyph, for an equation with
  /// no glyph in a font with a MATH table: Typst's fallback ones
  /// (`MathConstants::fallback`).
  mut plain : @library.MathConstants?
  /// The rules it draws (`Rule`): fractions' bars among them.
  rules : Array[Rule]
  /// Whether it draws a shape or a picture.
  mut graphics : Bool
}

///|
#derive(Eq)
priv struct RunStyle {
  /// The face's family, as PowerPoint names it (see `Face`).
  font : String
  /// What PowerPoint picks a substitute for the family by.
  hints : FontHints?
  /// The size, in points.
  size : Double
  bold : Bool
  italic : Bool
  color : Rgba
  /// The BCP 47 language tag.
  lang : String
  /// The space added after each character, in points.
  tracking : Double
  /// The baseline shift of a subscript (negative) or superscript, in
  /// percent of the size.
  baseline : Int32
  underline : Bool
  /// The colour and width, in points, of an underline whose stroke sets
  /// them; else the text's colour and the font's thickness, as
  /// PowerPoint draws its own.
  underline_color : Rgba?
  underline_width : Double?
  strike : Bool
  highlight : Rgba?
  /// Where the text links to.
  link : LinkPlan?
}

///|
/// How a page's points map to the slide's: scaled by `scale`, then moved by
/// `dx` and `dy` points.
priv struct PageFit {
  scale : Double
  dx : Double
  dy : Double
}

///|
/// What the content around a text item adds to it.
priv struct Context {
  deco : Decorations
  strike : Bool
  highlight : Rgba?
  /// -1 in a subscript, 1 in a superscript.
  script : Int32
  /// The equation the item is part of, numbered from 1; 0 outside
  /// equations. An equation's pieces are placed freely and stay on their
  /// line.
  equation : Int32
  /// Whether the equation is a block of its own, which is a paragraph.
  display : Bool
  /// The row of a display equation the item is in, as layout marks it
  /// (`EquationRow`), -1 if none or if PowerPoint shows the equation: the
  /// rows of an equation that is text are lines of their own.
  row : Int32
  /// The piece of its equation the item is in, as layout marks it, by its
  /// index among the page's (`Collector::pieces`), -1 if none: a piece of
  /// an inline equation that layout gives its line
  /// (`@library.MarkKind::EquationPiece`), or a row of a display one
  /// (`EquationRow`). A piece is on one line, at its baseline.
  piece : Int32
  /// Whether the item is in a display equation's number, whose units hug
  /// their text (`Collector::number_unit`).
  number : Bool
  /// The table or grid cell the item is in.
  cell : Block?
  /// Whether the item is code.
  code : Bool
  /// Whether the item is in the page's background or watermark, which
  /// can be anywhere on the page.
  backdrop : Bool
  /// Whether the item is page furniture: a header, a footer, hidden
  /// content.
  artifact : Bool
  /// The innermost bullet or numbered list the item is in.
  list : ListMark?
  /// Whether the item is a list item's marker or number.
  label : Bool
  /// The innermost link the item is in.
  link : LinkPlan?
  /// The `repeat` the item is a copy of its body in.
  repeat : Block?
  /// The outermost content placed with `place` on a canvas in a paragraph
  /// the item is in (`on_canvas`), positioned on its own (a diagram's
  /// label, which is an inline box in the paragraph, with a badge in it;
  /// not the paragraph of content placed as a whole): on a line with text
  /// placed apart from it only on a
  /// baseline of the line, and in no paragraph with a line it is not on
  /// of the same line of the paragraph (`continues_line`,
  /// `split_at_leaps`).
  placed : Block?
}

///|
/// A bullet or numbered list, or a bibliography, that text is in. A
/// bibliography's labels stay text before a tab (`plan_markers`).
priv struct ListMark {
  /// The list's block, which numbers its items as one sequence.
  list : Block
  kind : ListKind
  /// How deep the list is nested, from 0.
  depth : Int32
}

///|
/// A text item on the slide, in box space.
priv struct Item {
  text : String
  face : Face
  /// The size, in points on the slide; a synthesized subscript or
  /// superscript gets the size of the text around it.
  mut size : Double
  color : Rgba
  lang : String
  /// Whether the language is written right to left.
  lang_rtl : Bool
  /// Whether its run takes a left-to-right language (`run_lang`), as its
  /// line reads it.
  mut ltr_run : Bool
  ctx : Context
  /// -1 for a subscript, 1 for a superscript: in a subscript or
  /// superscript, or a lowered or raised piece of an inline equation.
  mut script : Int32
  /// How far below its line's baseline (`Line::y`, where layout sets it)
  /// its text is unless a script, from layout's lines and shifts, not from
  /// where shaping puts its glyphs (`split_lines`); None where layout does
  /// not tell, and for a list item's label.
  mut lift : Double?
  /// The rotation of the text, in radians, and its scale.
  angle : Double
  scale : Double
  /// The left end of the baseline.
  x : Double
  y : Double
  /// The left end of the baseline on the page, as layout placed it (before
  /// the page is fitted to the slide).
  at : (Double, Double)
  width : Double
  /// The laid-out item, whose glyphs give its direction and widths.
  source : @library.TextItem
  /// Signed CJK spacing at glyph boundaries of `source`, before scaling.
  cjk : Array[(Int32, Double)]?
  /// The frame the item is in.
  region : Region
  /// Where the item's frame (`Region::frame`) starts and ends, in box
  /// space: an inline box's edges.
  frame_x : Extent
  /// The space that `text(tracking: ..)` added after each glyph, in em;
  /// `None` for an item too short to tell (a hyphen).
  tracking : Double?
  /// Its place in the page's drawing order.
  order : Int32
  /// Whether layout underlines it (`@library.Mark::Underline`), and the colour and width,
  /// in points on the slide, of the line, where they are not PowerPoint's
  /// own: the text's colour and the font's thickness.
  underline : Bool
  underline_color : Rgba?
  underline_width : Double?
  /// The bidi level layout reordered it at (`@library.Mark::BidiLevel`):
  /// 0 for left-to-right text of a paragraph that has no other and for
  /// text not shaped as a paragraph's (an equation's glyphs).
  level : Int32
  /// Where its text starts in its paragraph's, where its level is not 0;
  /// else -1.
  offset : Int32
}

///|
/// The text of a paragraph.
priv struct TextUnit {
  /// The items in the order they are drawn.
  items : Array[Item]
  /// The bars of the fractions in its inline equations, once they are
  /// all collected; units that share arrays get their own then.
  mut rules : Array[Rule]
  /// The rooms of its equations' hidden pieces and inline pieces
  /// (`Room`), as `rules`.
  mut rooms : Array[Room]
  /// The rows of its display equation where PowerPoint shows them as lines
  /// of their own, by their pieces (`Context::piece`), drawn or not: an
  /// empty row has its baseline too.
  mut rows : Array[Int32]
  /// The baseline of each piece of the page's equations
  /// (`Collector::pieces`, shared).
  pieces : Array[Double]
  /// The items' lines, once they are all collected.
  mut lines : Array[Line]
  /// Whether the paragraph is written right to left, once it is known.
  mut rtl : Bool
  /// The column the lines were laid out in, once it is known.
  mut column : Extent
  /// Whether the column is a frame or the page's, rather than the extent of
  /// the lines: then a line that reaches its end may just be the widest.
  mut framed : Bool
  /// The block whose paragraphs may share a box with this one.
  container : Block
  /// The cell the paragraph is in.
  cell : Block?
  /// The cell, if it is PowerPoint's (an index into the page's
  /// `CellSlot`s).
  mut slot : Int32?
  role : TextRole
  /// Whether the paragraph is page furniture (see `Context::artifact`).
  artifact : Bool
  /// The list the paragraph is in. Its first item is the list item's
  /// label (`Context::label`) if the paragraph is the item's first.
  list : ListMark?
  /// The `Par` element, which a continuation of the paragraph shares.
  par : @library.Content?
  /// Whether the unit is a piece of a line set apart from the rest (see
  /// `split_at_gaps`) or an equation's number, whose box hugs it.
  hug : Bool
  /// What it keeps of the paragraph it is a part of (`parted`).
  whole : Whole?
  /// The places of the images in its lines.
  holes : Array[Hole]
}

///|
/// What a part of a paragraph (`parted`) keeps of the whole paragraph,
/// which its own lines may not tell: a part of one line tells no leading,
/// nor whether it is centred, nor where the lines after a list item's
/// first start.
priv struct Whole {
  /// The paragraph's leading, where layout tells.
  leading : Double?
  /// Its alignment, in its direction.
  align : ParAlign
  /// Its margin, in points.
  margin : Double
  /// The tracking of the text before the part, which text too short to
  /// show its own has.
  tracked : Double?
}

///|
/// The place of an image or a shape in a line, in box space: it is drawn
/// there, and the text keeps room for it (see `gap_run`).
priv struct Hole {
  x0 : Double
  x1 : Double
  top : Double
  bottom : Double
}

///|
priv enum Entry {
  Unit(TextUnit)
  /// Something drawn between paragraphs, which a box must not cover.
  Barrier
}

///|
priv struct Collector {
  fit : PageFit
  warnings : Warnings
  faces : Map[@library.FontInstance, Face]
  links : Links
  /// `PageModel::underlines`.
  underlines : Array[@library.FixedStroke?]
  /// `PageModel::levels`.
  levels : Array[(Int32, Int32)]
  cjk : Map[Int32, Array[(Int32, Double)]]
  entries : Array[Entry]
  /// The unit that receives text: the paragraph being gathered, or the
  /// text found directly in a block.
  mut open : TextUnit?
  /// The unit of text in the open unit turned or scaled unlike it.
  mut side : TextUnit?
  /// Whether something is drawn after the open unit's text, which parts it
  /// from what follows unless that goes on along its line (the fill of an
  /// inline box).
  mut drawn_over : Bool
  /// The last paragraph started, which a continuation goes on.
  mut last_par : TextUnit?
  /// The page's equations, by number, if PowerPoint can show them.
  equations : Array[EquationPlan?]
  /// The baseline of each piece of the page's equations, by its index
  /// (`Context::piece`): of a row, where layout marks it; of a piece of an
  /// inline equation, its room's (`Collector::marked_room`).
  pieces : Array[Double]
  /// The index of each piece among `pieces`, by its equation and its row's
  /// or its own index in it (`Collector::piece_id`).
  piece_ids : Map[(Int32, Int32, Int32), Int32]
  /// The pieces of each equation's rows, by its index, as met.
  row_pieces : Map[Int32, Array[Int32]]
  /// What Typst drew for the page's equations, by number, until they are
  /// checked.
  drawings : Array[EquationDrawing?]
  /// The lines drawn in the page's equations, and the rooms of their
  /// hidden and inline pieces (`Room`): they are the equations',
  /// whichever paragraph their text goes to.
  rules : Array[Rule]
  rooms : Array[Room]
  /// What each row of the document's broken equations draws
  /// (`equation_rows`).
  rows : EquationRows
  /// A list item's label, which goes into the item's first paragraph if
  /// that is in the list's box; otherwise it is a paragraph of its own
  /// (`flush_label`).
  mut label : TextUnit?
}

///|
/// The text boxes of a page.
fn plan_text(
  page : PageModel,
  fit : PageFit,
  shapes : Array[GeomPlan],
  slots : Array[CellSlot],
  rows : EquationRows,
  warnings : Warnings,
  mapping : Bool,
) -> Array[TextBoxPlan] {
  let collector = {
    fit,
    warnings,
    faces: Map([]),
    links: page.links,
    underlines: page.underlines,
    levels: page.levels,
    cjk: page.cjk,
    entries: [],
    open: None,
    side: None,
    drawn_over: false,
    last_par: None,
    equations: [],
    drawings: [],
    pieces: [],
    piece_ids: Map([]),
    row_pieces: Map([]),
    rules: [],
    rooms: [],
    rows,
    label: None,
  }
  let ctx = {
    deco: Decorations::none(),
    strike: false,
    highlight: None,
    script: 0,
    equation: 0,
    display: false,
    row: -1,
    piece: -1,
    number: false,
    cell: None,
    code: false,
    backdrop: false,
    artifact: false,
    list: None,
    label: false,
    link: None,
    repeat: None,
    placed: None,
  }
  collector.walk(page.root, page.root, ctx)
  // The text of a cell of PowerPoint's table is on what the table draws
  // over it, not on what is under the table.
  let floor = (unit : TextUnit) => {
    match unit.slot {
      Some(k) => slots[k].order - 1
      None => -1
    }
  }
  // The size of each equation's text, from all of its glyphs.
  let sizes = equation_sizes(
    collector.entries.filter_map(entry => {
      if entry is Unit(unit) {
        Some(unit)
      } else {
        None
      }
    }),
    collector.equations,
  )
  // Lines, and the pieces of lines that are set apart.
  let entries = []
  for entry in collector.entries {
    match entry {
      Unit(unit) if !unit.items.is_empty() => {
        // Its equations' lines, and the room of their hidden pieces where
        // PowerPoint shows them as equations (`m:phant`).
        let equations = Set([])
        unit.items.each(item => equations.insert(item.ctx.equation))
        // Fresh arrays: a unit set apart from another (scaled) shares
        // them, and takes none of the other's.
        unit.rules = [
          ..unit.rules,
          ..collector.rules.filter(r => equations.contains(r.equation)),
        ]
        unit.rooms = [
          ..unit.rooms,
          ..collector.rooms.filter(p => {
            equations.contains(p.equation) &&
            collector.equations[p.equation - 1] is Some(_)
          }),
        ]
        // Layout's rows are lines of their own where the equation is text.
        // Where PowerPoint shows it, they are its lines (`m:oMath`) if it
        // is a paragraph of its own (`display_equation`) and they do not
        // align; else it is one line, an equation array (`m:eqArr`), at
        // its first row's baseline (`display_lines`).
        let alone = unit.items is [first, ..] &&
          unit.items.iter().all(i => i.ctx.equation == first.ctx.equation)
        let first_rows : Map[Int32, Int32] = Map([])
        for i, item in unit.items {
          guard item.ctx.equation != 0 &&
            collector.equations[item.ctx.equation - 1] is Some(plan) else {
            continue
          }
          let mut ctx = item.ctx
          if ctx.row >= 0 {
            if !alone || display_lines(plan.formula) is [_] {
              let first = match first_rows.get(ctx.equation) {
                Some(first) => first
                None => {
                  first_rows[ctx.equation] = ctx.piece
                  ctx.piece
                }
              }
              ctx = { ..ctx, piece: first, }
            }
            ctx = { ..ctx, row: -1, }
          }
          if !physical_equal(ctx, item.ctx) {
            unit.items[i] = { ..item, ctx, }
          }
        }
        // So are its rows' hidden pieces, and it is at its first row's
        // baseline, hidden, empty or not: its first piece (pieces are
        // numbered as they are drawn).
        for equation in first_rows.keys().to_array() {
          first_rows[equation] = collector.row_pieces
            .get(equation)
            .unwrap_or([])
            .fold(init=first_rows[equation], @cmp.minimum)
        }
        for room in unit.rooms {
          match first_rows.get(room.equation) {
            Some(first) if room.piece >= 0 && room.piece < first =>
              first_rows[room.equation] = room.piece
            _ => ()
          }
        }
        // Rows of their own are lines of the equation, drawn or not.
        if alone && !first_rows.contains(unit.items[0].ctx.equation) {
          unit.rows = collector.row_pieces
            .get(unit.items[0].ctx.equation)
            .unwrap_or([])
            .copy()
        }
        for i, item in unit.items {
          match first_rows.get(item.ctx.equation) {
            Some(first) if item.ctx.piece != first =>
              unit.items[i] = { ..item, ctx: { ..item.ctx, piece: first, }, }
            _ => ()
          }
        }
        unit.rooms = unit.rooms.map(room => {
          match first_rows.get(room.equation) {
            Some(first) if room.piece >= 0 => { ..room, piece: first, }
            _ => room
          }
        })
        unit.rules = unit.rules.map(rule => {
          match first_rows.get(rule.equation) {
            Some(first) if rule.piece >= 0 => { ..rule, piece: first, }
            _ => rule
          }
        })
        unit.rtl = base_rtl(unit.items, page.lines, [], collector.equations)
        unit.lines = split_lines(
          unit.items,
          unit.rtl,
          collector.pieces,
          unit.rooms,
          unit.rules,
          page.lines,
          (par, index) => {
            page.extents
            .get((par, index))
            .map(extent => extent.scaled(collector.fit.scale))
          },
          order => page.downs.get(order).map(y => y * collector.fit.scale),
          order => page.shifts.get(order).map(y => y * collector.fit.scale),
        )
        // Its lines say where an item's letters read against their
        // paragraph (`body_rtl`).
        let rtl = base_rtl(
          unit.items,
          page.lines,
          unit.lines,
          collector.equations,
        )
        if rtl != unit.rtl {
          unit.rtl = rtl
          for line in unit.lines {
            read_line(line, page.lines, rtl)
          }
        }
        unit.slot = unit.cell.bind(cell => slot_of(slots, cell))
        let above = floor(unit)
        for part in split_at_leaps(unit, sizes) {
          for held in split_at_surfaces(part, shapes, above) {
            for piece in split_at_gaps(held) {
              // A paragraph of its own has its own direction.
              piece.rtl = base_rtl(
                piece.items,
                page.lines,
                piece.lines,
                collector.equations,
              )
              read_lines(piece, page.lines)
              // DrawingML raises and lowers text only as a superscript or a
              // subscript, smaller.
              if shifted(piece) is Some(item) &&
                item.source.glyphs.get(0) is Some(glyph) {
                collector.warnings.once(
                  glyph.span,
                  "PowerPoint cannot raise or lower text in a line without making it smaller",
                  hint="text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline",
                )
              }
              entries.push(Unit(piece))
            }
          }
        }
      }
      Unit(_) => ()
      Barrier => entries.push(Barrier)
    }
  }
  let units = entries.filter_map(entry => {
    if entry is Unit(unit) {
      Some(unit)
    } else {
      None
    }
  })
  assign_columns(units, page.root, page.size, fit, slots, page.columns)
  // Paragraphs, stacked into boxes.
  let surfaces = units.map(unit => surface(unit, shapes, floor(unit)))
  fit_to_surfaces(units, surfaces, shapes)
  // Each unit's paragraph, in parts where its lines change size.
  let map_fit = if mapping { Some(fit) } else { None }
  let parts = units.mapi((i, unit) => {
    parted(
      unit,
      {
        ..analyse(unit, collector.equations, sizes, map_fit),
        surface: surfaces[i].map(k => shapes[k].order),
        slot: units[i].slot,
      },
      collector.equations,
      sizes,
      map_fit,
    )
  })
  let paragraphs = []
  for unit_parts in parts {
    paragraphs.append(unit_parts)
  }
  let paragraphs = plan_markers(paragraphs)
  let boxes = []
  let group : Array[Paragraph] = []
  let flush = () => {
    if !group.is_empty() {
      let box = box_of(group)
      // A box of spaces between boxes and shapes shows nothing.
      if box.paragraphs
        .iter()
        .any(par => !par.pieces.is_empty() || par.marker is Some(_)) {
        boxes.push(box)
      }
      group.clear()
    }
  }
  let mut next = 0
  let mut unit = 0
  for entry in entries {
    match entry {
      Barrier => flush()
      Unit(_) => {
        let count = parts[unit].length()
        let pars = paragraphs[next:next + count]
        next += count
        unit += 1
        // The parts of one paragraph share a box (`parted`): where the
        // box so far would take its first part but not a later one, they
        // start a box of their own.
        if count > 1 && fits(group, pars[0]) {
          let joined = group.copy()
          for par in pars {
            guard fits(joined, par) else {
              flush()
              break
            }
            joined.push(par)
          }
        }
        for par in pars {
          if !group.is_empty() && !fits(group, par) {
            flush()
          }
          group.push(par)
        }
      }
    }
  }
  flush()
  boxes
}

///|
/// Whether a block is on the line of the text before it, being gathered,
/// or of the text after it (`rest`, what follows it in its parent): its
/// first text's baseline within half that text's size of theirs.
fn Collector::in_line(
  self : Collector,
  block : Block,
  rest : ArrayView[Child],
) -> Bool {
  // The baseline and size of the first text, in points on the slide.
  fn first(self : Collector, children : ArrayView[Child]) -> (Double, Double)? {
    for child in children {
      match child {
        Leaf({ item: Text(text), pos, region, .. }) => {
          let ts = region.ts
          let angle = @math.atan2(ts.ky.get(), ts.sx.get())
          let (_, y) = to_box(region, pos, self.fit, angle)
          return Some((y, text.size.to_pt() * self.fit.scale))
        }
        Sub(sub) =>
          if first(self, sub.children[:]) is Some(found) {
            return Some(found)
          }
        Leaf(_) => ()
      }
    }
    None
  }

  guard first(self, block.children[:]) is Some((y, _)) else { return true }
  match self.open {
    Some({ items: [.., last], .. }) if (y - last.y).abs() <= 0.5 * last.size =>
      return true
    _ => ()
  }
  match first(self, rest) {
    Some((after, size)) => (y - after).abs() <= 0.5 * size
    None => self.open is None
  }
}

///|
/// Collect the paragraphs in a block. `container` is the block whose
/// paragraphs may share a box.
fn Collector::walk(
  self : Collector,
  block : Block,
  container : Block,
  ctx : Context,
) -> Unit {
  self.marked_room(block, ctx)
  for i, child in block.children {
    self.note_drawn(child, ctx)
    match child {
      Leaf({ item: Text(text), pos, region, order, }) => {
        guard self.item(text, pos, region, order, ctx) is Some(item) else {
          continue
        }
        self.draw(item)
        // Text outside paragraphs goes on while it stays in the frame it
        // started in (an inline box is in it, another block is not), or
        // goes on the same line out of the inline box it started in.
        if self.open is Some(unit) &&
          physical_equal(unit.container, container) &&
          (unit.items.is_empty() || goes_on(unit.items, item)) {
          self.drawn_over = false
        } else {
          self.close()
          self.start(container, ctx, Body, None)
        }
        self.add(item)
      }
      Leaf({ item: Shape(shape, span), pos, region, .. }) if ctx.equation != 0 =>
        self.rule(shape, span, pos, region, ctx)
      Leaf({ item: Shape(_, _), .. }) if ctx.deco.draws_at(block.children, i) =>
        ()
      Leaf({ item: Shape(_, _) | Image(_, _, _) as item, pos, region, .. }) =>
        if self.open is Some(_) {
          self.drawn_over = true
          // An inline box's image or shape, if text goes on after it.
          let bounds = match item {
            Shape(shape, _) => geometry_bounds(shape.geometry)
            Image(_, size, _) => (0.0, 0.0, size.x.to_pt(), size.y.to_pt())
            _ => (0.0, 0.0, 0.0, 0.0)
          }
          self.hole(bounds, pos, region)
        } else {
          self.barrier()
        }
      Leaf(_) => ()
      Sub(sub) =>
        match sub.kind {
          // A display equation is a paragraph of its own.
          Equation(true) => {
            self.close()
            // A list item's label stays apart, as before a figure.
            self.flush_label()
            let ctx = self.within(sub, ctx)
            self.start(container, ctx, Body, None)
            self.walk(sub, container, ctx)
            self.close()
            self.check(ctx.equation)
          }
          Equation(false) => {
            let ctx = self.within(sub, ctx)
            self.walk(sub, container, ctx)
            self.check(ctx.equation)
          }
          // An equation's number is not part of it (`number_unit`).
          Marked(EquationNumber) => {
            let number = Collector::number_ctx(ctx)
            self.number_unit(container, number)
            self.walk(sub, container, number)
            self.close()
            self.start(container, ctx, Body, None)
          }
          // Each region's part of a broken equation is an equation of its
          // own, where Typst lays it out.
          Marked(EquationPart(..)) => {
            let part = self.within(sub, ctx)
            self.close()
            self.start(container, part, Body, None)
            self.walk(sub, container, part)
            self.close()
            self.check(part.equation)
            self.start(container, ctx, Body, None)
          }
          // A row is in its equation or its part, a piece in its inline
          // equation.
          Marked(EquationRow(_) | EquationPiece(_)) =>
            self.walk(sub, container, self.within(sub, ctx))
          // No block (`Walker::visit_frame`).
          Marked(Line(_, _, _, _, _) | Shift(_) | Column(_)) =>
            self.walk(sub, container, ctx)
          // The rest of a paragraph that an overlapping end tag split.
          Par if sub.continued && self.continues(sub, container) => {
            self.gather(sub, self.within(sub, ctx))
            self.close()
          }
          // A list item's label goes into the item's first paragraph,
          // which PowerPoint gives it as a bullet or number.
          ItemLabel => {
            self.close()
            self.flush_label()
            let ctx = self.within(sub, ctx)
            let label = TextUnit::new(container, ctx, Body, None, self.pieces)
            self.open = Some(label)
            self.gather(sub, ctx)
            self.close()
            self.label = Some(label)
          }
          // A term starts its description's first line, and so does the
          // separator after it.
          TermLabel => self.walk(sub, container, self.within(sub, ctx))
          // A hidden piece of an equation or its number stays in it.
          Artifact(Other) if ctx.equation != 0 || ctx.number =>
            self.walk(sub, container, self.within(sub, ctx))
          Artifact(Other) if block.kind is TermBody =>
            self.walk(sub, container, self.within(sub, ctx))
          Par | Heading | DocTitle | CodeLine | OutlineEntry | BibEntry => {
            let par = if sub.kind is Par { sub.elem } else { None }
            let role : TextRole = match sub.kind {
              Heading => Heading
              DocTitle => DocTitle
              _ => Body
            }
            self.start(container, ctx, role, par)
            self.gather(sub, self.within(sub, ctx))
            self.close()
          }
          // Inline content continues the text around it. Text with no
          // paragraph has an image only in an inline box: a block image
          // would make paragraphs of the text around it.
          Inline(_) | Footnote | Code(false) | Quote(false) | Image =>
            self.walk(sub, container, self.within(sub, ctx))
          // A `repeat` on the line of the text before it fills that line (a
          // leader); one of its own (a divider between a stack's children)
          // is a block.
          Artifact(Repeat) if self.in_line(sub, block.children[i + 1:]) =>
            self.walk(sub, container, self.within(sub, ctx))
          // Other blocks keep their text in boxes of their own. Each kind
          // is named, so a new kind needs a decision here.
          Root
          | Detached(_)
          | Artifact(_)
          | List(_)
          | ItemBody
          | TermBody
          | Outline
          | Figure
          | Caption
          | Table
          | TableCell(_)
          | Grid
          | GridCell(_)
          | Quote(true)
          | Code(true)
          | FootnoteEntry
          | Placed => {
            self.close()
            // A list's items and nested lists share its boxes.
            let inner = match sub.kind {
              List(_) | ItemBody | TermBody if container.kind is List(_) =>
                container
              _ => sub
            }
            let ctx = self.within(sub, ctx)
            self.walk(sub, inner, ctx)
            self.close()
            // An item with no text keeps its label.
            if sub.kind is ItemBody {
              self.flush_label()
            }
          }
        }
    }
  }
}

///|
/// Whether an item is a piece of the rule's equation within the rule's
/// width (by a tenth of `size`, the equation's): above or below it, a
/// part of the fraction whose bar it would be (`linear_stacks`).
fn Rule::holds(self : Rule, item : Item, size : Double) -> Bool {
  item.ctx.equation == self.equation &&
  item.x >= self.x0 - 0.1 * size &&
  item.x + item.width <= self.x1 + 0.1 * size
}

///|
/// A horizontal line in an equation: a fraction's bar (a rectangle with a
/// text stroke), a radical's, an overline or an underline. Pieces above
/// and below it are a fraction's parts.
priv struct Rule {
  equation : Int32
  /// The piece of the equation it is in (`Context::piece`), -1 if none:
  /// its ink is on that piece's line.
  piece : Int32
  /// The source of the element that drew it (a fraction's).
  span : @syntax.Span
  x0 : Double
  x1 : Double
  /// The middle of the line.
  y : Double
  /// How thick it is drawn, scaled as text is (`Item::size`): a
  /// fraction's bar is its math font's `FractionRuleThickness` at the size
  /// of the text around the fraction.
  thickness : Double
}

///|
/// Room that an equation takes on its line beyond its glyphs: a hidden
/// piece, which Typst lays out and draws none of (`hide`) and PowerPoint's
/// equation keeps the room of (`m:phant`), or a piece of an inline
/// equation, with the spacing at its ends. `y` is its baseline; `top` and
/// `bottom` are its top and bottom.
priv struct Room {
  equation : Int32
  /// The piece of the equation it is in (`Context::piece`), -1 if none.
  piece : Int32
  x0 : Double
  x1 : Double
  y : Double
  top : Double
  bottom : Double
  /// Where the spacing after it is that layout gives the paragraph as an
  /// item of its own (`@library.Mark::InlineEquation`): to its right, as
  /// layout isolates an equation left to right, unless the text is turned.
  after : Extent?
  /// Whether it is a hidden piece.
  hidden : Bool
}

///|
/// What each row of the display equations draws, by the equation's
/// location and the row's index (`@library.MarkKind::EquationRow`): its
/// text, in drawing order, on every page. Broken equations read theirs.
type EquationRows = Map[@library.Location, Map[Int32, String]]

///|
/// What each row of the pages' display equations draws.
fn equation_rows(pages : Array[PageModel]) -> EquationRows {
  let built : Map[@library.Location, Map[Int32, StringBuilder]] = Map([])
  fn visit(block : Block, equation : @library.Location?, row : Int32?) -> Unit {
    let rows = (loc : @library.Location) => {
      match built.get(loc) {
        Some(rows) => rows
        None => {
          let rows = Map([])
          built[loc] = rows
          rows
        }
      }
    }
    let (equation, row) = match block.kind {
      // An equation in a row is what the row draws.
      Equation(_) if row is None => (block.elem.bind(e => e.location()), None)
      Marked(EquationRow(index)) => {
        // A row may draw no text (it is hidden).
        if equation is Some(loc) && !rows(loc).contains(index) {
          rows(loc)[index] = StringBuilder()
        }
        (equation, Some(index))
      }
      _ => (equation, row)
    }
    for child in block.children {
      match child {
        Sub(sub) => visit(sub, equation, row)
        Leaf({ item: Text(text), .. }) =>
          if equation is Some(loc) &&
            row is Some(index) &&
            rows(loc).get(index) is Some(drawn) {
            drawn.write_string(text.text)
          }
        Leaf(_) => ()
      }
    }
  }

  for page in pages {
    visit(page.root, None, None)
  }
  let out : EquationRows = Map([])
  for loc, rows in built {
    out[loc] = Map::from_iter(
      rows.iter().map(entry => (entry.0, entry.1.to_string())),
    )
  }
  out
}

///|
/// Note that an equation draws a shape or a picture.
fn Collector::note_drawn(
  self : Collector,
  child : Child,
  ctx : Context,
) -> Unit {
  if ctx.equation != 0 &&
    child is Leaf({ item: Shape(_, _) | Image(_, _, _), .. }) &&
    self.drawings[ctx.equation - 1] is Some(drawing) {
    drawing.graphics = true
  }
}

///|
/// The index of a row or of a piece of an inline equation among the
/// page's pieces (`Context::piece`), by the equation and the row's or the
/// piece's index in it: a tag that spans pieces splits a piece's block,
/// whose parts are one piece.
fn Collector::piece_id(
  self : Collector,
  equation : Int32,
  row? : Int32,
  index? : Int32,
) -> Int32 {
  let key = (equation, row.unwrap_or(-1), index.unwrap_or(-1))
  match self.piece_ids.get(key) {
    Some(id) => id
    None => {
      let id = self.pieces.length()
      self.pieces.push(@double.not_a_number)
      self.piece_ids[key] = id
      id
    }
  }
}

///|
/// Note the room that layout marks in a block of an equation: its hidden
/// pieces (`@library.Mark::Hidden`) and, of an inline equation, its pieces
/// on their lines (`@library.Mark::InlineEquation`), with the spacing at
/// their ends: Typst lays it out in the equation, and PowerPoint's equation
/// holds it.
fn Collector::marked_room(
  self : Collector,
  block : Block,
  ctx : Context,
) -> Unit {
  guard ctx.equation != 0 else { return }
  for placed in block.marks {
    let (size, baseline, after, shift, hidden) = match placed.item {
      // An inline equation's pieces hold what they hide, each on its line;
      // a hidden part takes its height there (`m:phant`).
      Mark(Hidden(size, baseline)) =>
        (size, baseline, @library.Abs::zero(), @library.Abs::zero(), true)
      Mark(InlineEquation(size, baseline, after, shift)) =>
        (size, baseline, after, shift, false)
      _ => continue
    }
    let region = placed.region
    // Text in the equation is turned like the marks; `to_box` undoes that.
    let angle = @math.atan2(region.ts.ky.get(), region.ts.sx.get())
    let at = (x : @library.Abs, y : @library.Abs) => {
      to_box(
        region,
        @library.Point::new(placed.pos.x + x, placed.pos.y + y),
        self.fit,
        angle,
      )
    }
    let (a, y) = at(@library.Abs::zero(), baseline)
    let (b, _) = at(size.x, baseline)
    let (c, _) = at(size.x + after, baseline)
    let (_, top) = at(@library.Abs::zero(), @library.Abs::zero())
    let (_, bottom) = at(@library.Abs::zero(), size.y)
    // The piece's baseline is where its glyphs are, which a baseline
    // shift moves (`text(baseline:)`) and its room does not.
    if !hidden && ctx.piece >= 0 {
      self.pieces[ctx.piece] = at(@library.Abs::zero(), baseline + shift).1
    }
    self.rooms.push({
      equation: ctx.equation,
      piece: ctx.piece,
      x0: @cmp.minimum(a, b),
      x1: @cmp.maximum(a, b),
      y,
      top: @cmp.minimum(top, bottom),
      bottom: @cmp.maximum(top, bottom),
      after: if after.to_pt() > 0.0 {
        Some({ left: @cmp.minimum(b, c), right: @cmp.maximum(b, c), })
      } else {
        None
      },
      hidden,
    })
  }
}

///|
/// Note a horizontal line drawn in an equation (`Rule`).
fn Collector::rule(
  self : Collector,
  shape : @library.Shape,
  span : @syntax.Span,
  pos : @library.Point,
  region : Region,
  ctx : Context,
) -> Unit {
  // A fraction's bar is a line; with a text stroke, a rectangle as thick,
  // from where the line is (`layout_fraction`).
  let (width, thick) = match shape.geometry {
    Line(end) if end.y.to_pt() == 0.0 =>
      (end.x, shape.stroke.map(s => s.thickness.to_pt()).unwrap_or(0.0))
    Rect(size) if shape.fill is Some(_) && shape.stroke is Some(_) =>
      (size.x, size.y.to_pt())
    _ => return
  }
  // Text in the equation is turned like the rule; `to_box` undoes that.
  let angle = @math.atan2(region.ts.ky.get(), region.ts.sx.get())
  let (a, y) = to_box(region, pos, self.fit, angle)
  let (b, _) = to_box(
    region,
    @library.Point::new(pos.x + width, pos.y),
    self.fit,
    angle,
  )
  let ts = region.ts
  let det = ts.sx.get() * ts.sy.get() - ts.kx.get() * ts.ky.get()
  let rule = {
    equation: ctx.equation,
    piece: ctx.piece,
    span,
    x0: @cmp.minimum(a, b),
    x1: @cmp.maximum(a, b),
    y,
    thickness: (thick * det.abs().sqrt() * self.fit.scale).abs(),
  }
  self.rules.push(rule)
  if self.drawings.get(ctx.equation - 1) is Some(Some(drawing)) {
    drawing.rules.push(rule)
  }
}

///|
/// The number of leading elements of `sorted` that satisfy `pred`, which
/// holds for a prefix of it.
fn partition_point(sorted : Array[Double], pred : (Double) -> Bool) -> Int32 {
  let mut lo = 0
  let mut hi = sorted.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if pred(sorted[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// The first of `changes` with the most of them within 1e-3 of it, and how
/// many there are. Those within that distance of one are a run of them in
/// sorted order, as `c - change` grows with `c`: two binary searches count
/// them, instead of a scan of the line per glyph.
fn most_shared(changes : Array[Double]) -> (Double, Int32) {
  let sorted = changes.copy()
  sorted.sort()
  let mut best = (0.0, 0)
  for change in changes {
    let lo = partition_point(sorted, c => c - change < -1.0e-3)
    let hi = partition_point(sorted, c => c - change <= 1.0e-3)
    if hi - lo > best.1 {
      best = (change, hi - lo)
    }
  }
  best
}

///|
/// The space that tracking added after each glyph of a text item, in em.
/// Layout adds it to every glyph's advance but the last. Kerning changes
/// some pairs, by different amounts, and justification changes spaces and
/// ideographs; so tracking is the change that at least two thirds of the
/// other glyphs share. `None` with fewer than two such glyphs.
fn tracking_of(
  text : @library.TextItem,
  cjk : Array[(Int32, Double)]?,
) -> Double? {
  let changes = []
  let font = text.font
  let mut gap = 0
  for k, glyph in text.glyphs {
    // Repeated compressed punctuation can look like uniform tracking.
    // Leave the adjusted glyphs out of the sample.
    if cjk is Some(gaps) {
      while gap < gaps.length() && gaps[gap].0 < k + 1 {
        gap += 1
      }
      if (k == 0 && gaps is [(0, _), ..]) ||
        (gap < gaps.length() && gaps[gap].0 == k + 1 && gaps[gap].1 < 0.0) {
        continue
      }
    }
    guard k + 1 < text.glyphs.length() &&
      font.x_advance(glyph.id) is Some(natural) else {
      continue
    }
    match glyph_char(text, glyph) {
      // A glyph of text another item has (`Mark::OwnText`).
      None => continue
      Some(' ' | '\u{A0}' | '\u{3000}') => continue
      Some(c) if is_ideograph(c) => continue
      _ => changes.push(glyph.x_advance.get() - natural.get())
    }
  }
  guard changes.length() >= 2 else { return None }
  let (change, count) = most_shared(changes)
  if 3 * count >= 2 * changes.length() && change.abs() > 1.0e-3 {
    Some(change)
  } else {
    Some(0.0)
  }
}

///|
/// Whether loose text goes on the text before it: it is in the frame of
/// that text, or that text is in its frame and ends on the same line.
fn goes_on(items : Array[Item], item : Item) -> Bool {
  guard frame_of(items[:]) is Some(start) else { return false }
  let frame = item.region.frame()
  frame.within(start) ||
  (
    start.within(frame) &&
    (items[items.length() - 1].y - item.y).abs() <= position_tolerance
  )
}

///|
/// The smallest frame that holds the items: a paragraph's whole text, of
/// which the first word alone can be in an inline box.
fn frame_of(items : ArrayView[Item]) -> Region? {
  let mut frame : Region? = None
  for item in items {
    let region = item.region.frame()
    frame = Some(
      match frame {
        Some(f) => f.common(region).frame()
        None => region
      },
    )
  }
  frame
}

///|
/// Collect all the text in a paragraph block.
fn Collector::gather(self : Collector, block : Block, ctx : Context) -> Unit {
  self.marked_room(block, ctx)
  for child in block.children {
    self.note_drawn(child, ctx)
    match child {
      Leaf({ item: Text(text), pos, region, order, }) => {
        guard self.item(text, pos, region, order, ctx) is Some(item) else {
          continue
        }
        self.draw(item)
        self.add(item)
      }
      Leaf({ item: Shape(shape, span), pos, region, .. }) if ctx.equation != 0 =>
        self.rule(shape, span, pos, region, ctx)
      Leaf({ item: Image(_, size, _), pos, region, .. }) if ctx.equation == 0 =>
        self.hole((0.0, 0.0, size.x.to_pt(), size.y.to_pt()), pos, region)
      Leaf({ item: Shape(shape, _), pos, region, .. }) =>
        self.hole(geometry_bounds(shape.geometry), pos, region)
      Leaf(_) => ()
      // A display equation in a heading or a `par` is in its paragraph,
      // which goes on after its number.
      Sub({ kind: Equation(_), .. } as sub) => {
        let outer = self.open
        let inner = self.within(sub, ctx)
        self.gather(sub, inner)
        self.check(inner.equation)
        if sub.kind is Equation(true) &&
          outer is Some(par) &&
          self.open is Some(unit) &&
          !physical_equal(unit, par) {
          self.close()
          self.start(par.container, ctx, par.role, par.par)
        }
      }
      // Each region's part of a broken equation is a paragraph of its own
      // (`walk`); the paragraph it is in goes on after it.
      Sub({ kind: Marked(EquationPart(..)), .. } as sub) => {
        let part = self.within(sub, ctx)
        match self.open {
          Some(unit) => {
            self.close()
            self.start(unit.container, part, unit.role, unit.par)
            self.gather(sub, part)
            self.close()
            self.start(unit.container, ctx, unit.role, unit.par)
          }
          None => self.gather(sub, part)
        }
        self.check(part.equation)
      }
      Sub({ kind: Marked(EquationNumber), .. } as sub) =>
        if self.open is Some(unit) {
          let number = Collector::number_ctx(ctx)
          self.number_unit(unit.container, number)
          self.gather(sub, number)
          self.close()
          self.start(unit.container, ctx, unit.role, unit.par)
        } else {
          self.gather(sub, Collector::number_ctx(ctx))
        }
      Sub({ kind: Placed, .. } as sub) => {
        // A heading's canvas is its title's (a badge in it): its labels
        // are text of the heading.
        let heading = self.open is Some({ role: Heading | DocTitle, .. })
        let placed = match ctx.placed {
          Some(_) => ctx.placed
          None =>
            if !heading && on_canvas(block, sub, ctx.deco) {
              Some(sub)
            } else {
              None
            }
        }
        self.gather(sub, { ..self.within(sub, ctx), placed, })
      }
      Sub(sub) => self.gather(sub, self.within(sub, ctx))
    }
  }
}

///|
/// Whether a shape is a highlight's fill (`deco`), also past its text
/// (`extent`) and rounded (`radius`): it draws no canvas and encloses no
/// label.
fn highlight_fill(shape : @library.Shape, deco : Decorations) -> Bool {
  deco.highlight &&
  shape.geometry is (Rect(_) | Curve(_)) &&
  shape.fill is Some(_) &&
  shape.stroke is None
}

///|
/// Whether content placed in a paragraph (`block`) is on a canvas: a frame
/// that draws shapes other than its own fill and stroke and its text's
/// decorations (`deco`), as a diagram draws its nodes and edges
/// (`Context::placed`). Badges and labels in a box that draws nothing else
/// are text of the line.
fn on_canvas(block : Block, placed : Block, deco : Decorations) -> Bool {
  guard placed.start is Some(start) else { return false }
  let canvas = start.frame()
  let tol = position_tolerance
  // A box draws its fill and stroke as one rectangle or one outline (with
  // rounded corners) over all of it, from its corner or, with an
  // `outset`, before it.
  let own = (shape : @library.Shape, pos : @library.Point, region : Region) => {
    let (x, y) = (pos.x.to_pt(), pos.y.to_pt())
    physical_equal(region, canvas) &&
    x < tol &&
    y < tol &&
    (match shape.geometry {
      Rect(size) =>
        x + size.x.to_pt() > region.size.x.to_pt() - tol &&
        y + size.y.to_pt() > region.size.y.to_pt() - tol
      Curve(_) => true
      Line(_) => false
    })
  }
  fn draws(block : Block, deco : Decorations) -> Bool {
    let deco = deco.within(block.kind)
    for i, child in block.children {
      let drawn = match child {
        Leaf({ item: Shape(shape, _), pos, region, .. }) =>
          region.within(canvas) &&
          !own(shape, pos, region) &&
          !deco.draws_at(block.children, i) &&
          !highlight_fill(shape, deco)
        Leaf(_) => false
        // A shape in a line of text (a status dot before a label) is text.
        Sub({ kind: Par, .. }) => false
        Sub(sub) => draws(sub, deco)
      }
      if drawn {
        return true
      }
    }
    false
  }
  draws(block, deco)
}

///|
/// The context of an equation's number, which is not in the equation: an
/// equation in it (a numbering may give one) is an inline equation.
fn Collector::number_ctx(ctx : Context) -> Context {
  { ..ctx, equation: 0, display: false, row: -1, piece: -1, number: true, }
}

///|
/// Start the unit of a display equation's number. Layout lays the number
/// out apart and adds it to the equation's frame, in each region, and marks
/// it (`@library.MarkKind::EquationNumber`): it is a paragraph of its own
/// whose box hugs it, wherever it is beside the equation's lines. A unit
/// hugs its text only if it is a number's, until `split_at_gaps`.
fn Collector::number_unit(
  self : Collector,
  container : Block,
  ctx : Context,
) -> Unit {
  self.close()
  self.start(container, ctx, Body, None)
}

///|
/// An empty unit for text in `container`.
fn TextUnit::new(
  container : Block,
  ctx : Context,
  role : TextRole,
  par : @library.Content?,
  pieces : Array[Double],
) -> TextUnit {
  {
    items: [],
    rules: [],
    pieces,
    rooms: [],
    rows: [],
    lines: [],
    rtl: false,
    column: { left: 0.0, right: 0.0, },
    framed: false,
    container,
    cell: ctx.cell,
    slot: None,
    role,
    artifact: ctx.artifact,
    list: ctx.list,
    par,
    hug: ctx.number,
    whole: None,
    holes: [],
  }
}

///|
/// Start a unit that receives the text that follows. The first paragraph
/// of a list item takes the item's label.
fn Collector::start(
  self : Collector,
  container : Block,
  ctx : Context,
  role : TextRole,
  par : @library.Content?,
) -> Unit {
  let unit = TextUnit::new(container, ctx, role, par, self.pieces)
  match self.label {
    Some(label) if physical_equal(label.container, container) &&
      (match (label.cell, ctx.cell) {
        (None, None) => true
        (Some(a), Some(b)) => physical_equal(a, b)
        _ => false
      }) => {
      unit.items.append(label.items)
      self.label = None
    }
    Some(_) => self.flush_label()
    None => ()
  }
  self.entries.push(Unit(unit))
  self.open = Some(unit)
  self.side = None
  if par is Some(_) {
    self.last_par = Some(unit)
  }
}

///|
/// Reopen the paragraph that `par` continues, if it is on this page.
fn Collector::continues(
  self : Collector,
  par : Block,
  container : Block,
) -> Bool {
  guard self.last_par is Some(unit) &&
    physical_equal(unit.container, container) &&
    unit.par is Some(first) &&
    par.elem is Some(rest) &&
    first.location() is Some(location) &&
    rest.location() == Some(location) else {
    return false
  }
  self.open = Some(unit)
  self.side = None
  true
}

///|
/// Stop collecting into the open unit.
fn Collector::close(self : Collector) -> Unit {
  if self.drawn_over {
    self.entries.push(Barrier)
    self.drawn_over = false
  }
  self.open = None
  self.side = None
}

///|
/// Separate the boxes before and after the current point.
fn Collector::barrier(self : Collector) -> Unit {
  self.close()
  self.flush_label()
  self.entries.push(Barrier)
}

///|
/// Make a list item's label that found no paragraph in its list's box (the
/// item is empty, or starts with a figure, a table or another list) a
/// paragraph of its own, which shows it as text.
fn Collector::flush_label(self : Collector) -> Unit {
  if self.label is Some(label) {
    self.label = None
    if !label.items.is_empty() {
      self.entries.push(Unit(label))
    }
  }
}

///|
/// Add an item to the open unit. Text turned or scaled unlike the rest of
/// its paragraph (an inline `rotate`) gets a unit, and so a box, of its
/// own; the paragraph goes on after it.
fn Collector::add(self : Collector, item : Item) -> Unit {
  guard self.open is Some(unit) else { return }
  // A list item's label can be scaled unlike the item's text.
  match unit.items.iter().find_first(i => !i.ctx.label) {
    Some(first) if !same_transform(first, item) => ()
    _ => {
      unit.items.push(item)
      return
    }
  }
  match self.side {
    Some(side) if same_transform(side.items[0], item) => side.items.push(item)
    _ => {
      let side = { ..unit, items: [item], lines: [], par: None, holes: [], }
      self.entries.push(Unit(side))
      self.side = Some(side)
    }
  }
}

///|
/// Note the place of an image or a shape in the text being gathered, by
/// its box (x0, y0, x1, y1, in points from `pos`).
fn Collector::hole(
  self : Collector,
  bounds : (Double, Double, Double, Double),
  pos : @library.Point,
  region : Region,
) -> Unit {
  guard self.open is Some(unit) else { return }
  let ts = region.ts
  let angle = @math.atan2(ts.ky.get(), ts.sx.get())
  let (x0, y0, x1, y1) = bounds
  let point = (x : Double, y : Double) => {
    pos + @library.Point::new(@library.Abs::pt(x), @library.Abs::pt(y))
  }
  let corners = [point(x0, y0), point(x1, y0), point(x0, y1), point(x1, y1)].map(p => {
      to_box(region, p, self.fit, angle)
    },
  )
  let xs = corners.map(c => c.0)
  let ys = corners.map(c => c.1)
  let min = (vs : Array[Double]) => vs.fold(init=@double.infinity, @cmp.minimum)
  let max = (vs : Array[Double]) => {
    vs.fold(init=@double.neg_infinity, @cmp.maximum)
  }
  unit.holes.push({ x0: min(xs), x1: max(xs), top: min(ys), bottom: max(ys), })
}

///|
fn same_transform(a : Item, b : Item) -> Bool {
  (a.angle - b.angle).abs() <= 1.0e-6 && (a.scale - b.scale).abs() <= 1.0e-6
}

///|
/// The context of the content in a block.
fn Collector::within(self : Collector, block : Block, ctx : Context) -> Context {
  let ctx = { ..ctx, deco: ctx.deco.within(block.kind), }
  match block.kind {
    Inline(Strike) => { ..ctx, strike: true, }
    Inline(Overline) => {
      if block.has_leaves() {
        self.warnings.once(
          block.span(),
          "PowerPoint has no overline",
          hint="the text is not overlined",
        )
      }
      ctx
    }
    Inline(Highlight) =>
      match first_fill(block) {
        Some(fill) =>
          {
            ..ctx,
            highlight: Some(self.paint(fill, block.span(), "highlights")),
          }
        None => ctx
      }
    Inline(Link) => { ..ctx, link: self.links.within(block, ctx.link), }
    Inline(Sub) => { ..ctx, script: -1, }
    Inline(Super) => { ..ctx, script: 1, }
    Equation(display) => {
      self.equations.push(None)
      self.drawings.push(
        block.elem
        .bind(@library.EquationElem::of)
        .map(equation => {
          equation,
          display,
          span: block.span(),
          rows: None,
          drawn: StringBuilder(),
          glyphs: {},
          space: None,
          math: None,
          plain: None,
          rules: [],
          graphics: false,
        }),
      )
      let equation = self.equations.length()
      { ..ctx, equation, display, row: -1, piece: -1, }
    }
    // A row of an equation, at its baseline, where its marks are.
    Marked(EquationRow(row)) => {
      let piece = self.piece_id(ctx.equation, row~)
      match self.row_pieces.get(ctx.equation) {
        Some(pieces) if !pieces.contains(piece) => pieces.push(piece)
        Some(_) => ()
        None => self.row_pieces[ctx.equation] = [piece]
      }
      if block.start is Some(region) && self.pieces[piece].is_nan() {
        let ts = region.ts
        let angle = @math.atan2(ts.ky.get(), ts.sx.get())
        self.pieces[piece] = to_box(region, block.start_at, self.fit, angle).1
      }
      { ..ctx, row, piece, }
    }
    // A piece of an inline equation, at its room's baseline
    // (`Collector::marked_room`).
    Marked(EquationPiece(index)) =>
      { ..ctx, piece: self.piece_id(ctx.equation, index~), }
    // The rows of the equation that a region holds.
    Marked(EquationPart(first~, end~, rows~)) => {
      let drawing = if ctx.equation != 0 {
        self.drawings[ctx.equation - 1]
      } else {
        None
      }
      self.equations.push(None)
      self.drawings.push(
        drawing.map(outer => {
          ..outer,
          rows: Some((first, end, rows)),
          drawn: StringBuilder(),
          glyphs: {},
          space: None,
          math: None,
          plain: None,
          rules: [],
          graphics: false,
        }),
      )
      { ..ctx, equation: self.equations.length(), }
    }
    TableCell(_) | GridCell(_) => { ..ctx, cell: Some(block), }
    Code(_) => { ..ctx, code: true, }
    Artifact(Background | Watermark) =>
      { ..ctx, backdrop: true, artifact: true, }
    // A `repeat` is an artifact to PDF readers, but its copies are part of
    // the text: no page furniture.
    Artifact(Repeat) => { ..ctx, repeat: Some(block), }
    Artifact(_) => { ..ctx, artifact: true, }
    List(Bullet | Numbered | Bibliography as kind) =>
      {
        ..ctx,
        list: Some({
          list: block,
          kind,
          depth: match ctx.list {
            Some(outer) => outer.depth + 1
            None => 0
          },
        }),
      }
    ItemLabel => { ..ctx, label: true, }
    _ => ctx
  }
}

///|
/// The fill of the first filled shape in a block: a highlight's, which can
/// be in a paragraph or cell inside it.
fn first_fill(block : Block) -> @library.Paint? {
  for child in block.children {
    match child {
      Leaf({ item: Shape(shape, _), .. }) if shape.fill is Some(fill) =>
        return Some(fill)
      Leaf(_) => ()
      Sub(sub) => if first_fill(sub) is Some(fill) { return Some(fill) }
    }
  }
  None
}

///|
/// Ink bounds in run coordinates, allowing for the stroke's joins.
/// Without an outline, use the font's vertical extent and the advance.
fn text_ink(text : @library.TextItem) -> (Double, Double, Double, Double) {
  let box = text.bbox()
  let (left, top, right, bottom) = if box.min.is_finite() && box.max.is_finite() {
    // TextItem::bbox flips the glyphs' y axis.
    (box.min.x, box.max.y, box.max.x, box.min.y)
  } else {
    let m = text.font.metrics()
    (
      @library.Abs::zero(),
      -m.ascender.at(text.size),
      text.width(),
      -m.descender.at(text.size),
    )
  }
  let pad = match text.stroke {
    Some(s) =>
      s.thickness.to_pt().abs() * @cmp.maximum(1.0, s.miter_limit.get()) / 2.0
    None => 0.0
  }
  (
    left.to_pt() - pad,
    top.to_pt() - pad,
    right.to_pt() + pad,
    bottom.to_pt() + pad,
  )
}

///|
/// A text item in box space, unless its clips hide it.
fn Collector::item(
  self : Collector,
  text : @library.TextItem,
  pos : @library.Point,
  region : Region,
  order : Int32,
  ctx : Context,
) -> Item? {
  let span = if !text.glyphs.is_empty() {
    text.glyphs[0].span
  } else {
    @syntax.Span::detached()
  }
  match clip_visibility(region, pos, self.fit, () => text_ink(text)) {
    Visible => ()
    Hidden if ctx.equation == 0 => return None
    // An undecorated space has advance but no ink to clip.
    Partial if !ctx.deco.lines &&
      !ctx.deco.highlight &&
      text.text.iter().all(@unicode.is_whitespace) => ()
    // Keep equations intact and partially visible runs editable.
    Hidden | Partial =>
      self.warnings.once(
        span,
        "PowerPoint does not clip text",
        hint="text that reaches past the frame that clips it is drawn whole",
      )
  }
  let ts = region.ts
  let (sx, ky, kx, sy) = (ts.sx.get(), ts.ky.get(), ts.kx.get(), ts.sy.get())
  // Text can be turned and scaled alike in both directions; anything else
  // is dropped.
  let det = sx * sy - kx * ky
  let tol = 1.0e-6 * (sx.abs() + ky.abs() + kx.abs() + sy.abs())
  if det <= 0.0 ||
    (sx * sx + ky * ky - (kx * kx + sy * sy)).abs() > tol ||
    (sx * kx + ky * sy).abs() > tol {
    self.warnings.once(
      span,
      "PPTX export does not support skewed, stretched or mirrored text",
      hint="the text is only turned and scaled",
    )
  }
  let angle = @math.atan2(ky, sx)
  let scale = det.abs().sqrt() * self.fit.scale
  let (x, y) = to_box(region, pos, self.fit, angle)
  let page = pos.transform(region.ts)
  if text.stroke is Some(_) {
    self.warnings.once(
      span,
      "PPTX export does not support stroked text yet",
      hint="the text is drawn without its stroke",
    )
  }
  let face = match self.faces.get(text.font) {
    Some(face) => face
    None => {
      let face = face_of(text.font)
      self.faces[text.font] = face
      face
    }
  }
  if face.odd_weight {
    self.warnings.once(
      span,
      "PowerPoint shows a variable font at regular or bold weight only",
      hint="the text uses the nearest of the two",
    )
  }
  let lang = match text.region {
    Some(region) => "\{text.lang.as_str()}-\{region.as_str()}"
    None => text.lang.as_str()
  }
  let color = self.paint(text.fill, span, "text")
  // Text is underlined where layout says it is: in an equation, only text
  // (`"total"`), not its glyphs.
  let stroke = self.underlines.get(order).unwrap_or(None)
  let underline = stroke is Some(_)
  let (underline_color, underline_width) = match stroke {
    Some(stroke) => self.underline_of(text, stroke, scale, span)
    None => (None, None)
  }
  Some({
    text: text.text,
    face,
    size: text.size.to_pt() * scale,
    color,
    lang,
    lang_rtl: text.lang.dir() is RTL,
    ltr_run: false,
    ctx,
    script: ctx.script,
    lift: None,
    angle,
    scale,
    x,
    at: (page.x.to_pt(), page.y.to_pt()),
    y,
    width: item_width(text, ctx) * scale,
    frame_x: column_of(region.frame(), self.fit, angle),
    tracking: tracking_of(text, self.cjk.get(order)),
    source: text,
    cjk: self.cjk.get(order),
    region,
    order,
    underline,
    level: self.levels.get(order).unwrap_or((0, -1)).0,
    offset: self.levels.get(order).unwrap_or((0, -1)).1,
    underline_color,
    underline_width,
  })
}

///|
/// The colour and width, in points on the slide, of the underline layout
/// draws under a text item with this stroke, where they are not what
/// PowerPoint draws: the text's colour, and the thickness the font gives at
/// the text's size.
fn Collector::underline_of(
  self : Collector,
  text : @library.TextItem,
  stroke : @library.FixedStroke,
  scale : Double,
  span : @syntax.Span,
) -> (Rgba?, Double?) {
  // An underline's own paint is the text's, as a decoration.
  let color = if stroke.paint != text.fill.as_decoration() {
    Some(self.paint(stroke.paint, span, "underlines"))
  } else {
    None
  }
  let own = text.font.metrics().underline.thickness.at(text.size).to_pt()
  let thickness = stroke.thickness.to_pt()
  // As wide as layout draws it, scaled with the text; DrawingML's lines are
  // at most 1584pt.
  let width = if (thickness - own).abs() > 1.0e-3 && thickness > 0.0 {
    Some(@cmp.minimum(1584.0, thickness * scale))
  } else {
    None
  }
  (color, width)
}

///|
/// A point of a region's frame on the slide, in the box space of text turned
/// by `angle`.
fn to_box(
  region : Region,
  p : @library.Point,
  fit : PageFit,
  angle : Double,
) -> (Double, Double) {
  let q = p.transform(region.ts)
  let x = fit.dx + fit.scale * q.x.to_pt()
  let y = fit.dy + fit.scale * q.y.to_pt()
  let (c, s) = (@math.cos(angle), @math.sin(angle))
  (c * x + s * y, c * y - s * x)
}

///|
/// The left and right edges of a region's frame, in the box space of text
/// turned by `angle`.
fn column_of(region : Region, fit : PageFit, angle : Double) -> Extent {
  let (a, _) = to_box(region, @library.Point::zero(), fit, angle)
  let (b, _) = to_box(region, @library.Point::with_x(region.size.x), fit, angle)
  { left: @cmp.minimum(a, b), right: @cmp.maximum(a, b), }
}

///|
/// Whether a paragraph is written right to left, as layout set it
/// (`Mark::Line`): its text's (`text_rtl`). A list item's is the side of
/// its label, as Typst places a label by its list's direction, which its
/// body's paragraph may not have (an item of inline code in an Arabic
/// list); its lines read in their own paragraph's direction, marked where
/// that is another (`close_mark`), but where an item has letters read
/// against its paragraph's on one of its lines `read` (`body_rtl`): it
/// is in that paragraph's direction then, its label on the other side. Where neither says
/// (text on no line, a display equation's, or of paragraphs side by side),
/// whether most of its text, leaving out code, is in a language written
/// right to left.
fn base_rtl(
  items : Array[Item],
  lines : Array[Array[MarkedLine]],
  read : Array[Line],
  equations : Array[EquationPlan?],
) -> Bool {
  let labels = items.filter(item => item.ctx.label)
  if !labels.is_empty() && label_side(items, lines) is Some(rtl) {
    return body_rtl(read, lines, equations).unwrap_or(rtl)
  }
  if text_rtl(items, lines) is Some(rtl) {
    return rtl
  }
  let mut rtl = 0
  let mut ltr = 0
  for item in items {
    guard !item.ctx.code else { continue }
    let n = item.text.length()
    if item.lang_rtl {
      rtl += n
    } else {
      ltr += n
    }
  }
  if rtl == ltr {
    items[0].lang_rtl
  } else {
    rtl > ltr
  }
}

///|
/// Whether the list labels among `items` are on the right, as Typst
/// places them in a list set right to left, whatever direction a label's
/// own text is in (a marker of code): of the labels' and the rest's
/// middles, or the labels' paragraph's direction where they are alone.
fn label_side(items : Array[Item], lines : Array[Array[MarkedLine]]) -> Bool? {
  let middle = (items : Iter[Item]) => {
    let mut left = @double.infinity
    let mut right = @double.neg_infinity
    for item in items {
      left = @cmp.minimum(left, item.x)
      right = @cmp.maximum(right, item.x + item.width)
    }
    (left + right) / 2.0
  }
  let labels = items.filter(item => item.ctx.label)
  if labels.length() == items.length() {
    par_rtl(labels, lines)
  } else {
    Some(
      middle(labels.iter()) >
      middle(items.iter().filter(item => !item.ctx.label)),
    )
  }
}

///|
/// The direction of the paragraphs of the lines of `items`' list items
/// that have letters read against it (`Hello مرحبا everyone!` in English,
/// `2026: مرحبا` or `٢٠٢٦ Hello` too), where those agree: PowerPoint,
/// which has no embeddings, reads such an item in its paragraph's
/// direction only. A line reads in the deepest paragraph that holds all
/// its text but its label (`text_rtl`, as `read_line` reads it): the
/// item's own, or a box that holds all of it, not one in it (a code pill
/// among its words). `None` where no line needs one (the text of each
/// reads in one direction, which marks keep on its label's side), or
/// lines need both. An equation PowerPoint shows (`equations`) is an
/// object of its own, read in its own order; one shown as text is text.
fn body_rtl(
  lines : Array[Line],
  par_lines : Array[Array[MarkedLine]],
  equations : Array[EquationPlan?],
) -> Bool? {
  let mut dir : Bool? = None
  for line in lines {
    let body = line.items.filter(item => !item.ctx.label)
    guard !body.is_empty() && par_rtl(body, par_lines) is Some(rtl) else {
      continue
    }
    let against = body
      .iter()
      .any(item => {
        equation_of(equations, item) is None &&
        item.text
        .iter()
        .any(c => {
          match @bidi.bidi_class(c) {
            L => rtl
            R | AL | AN => !rtl
            _ => false
          }
        })
      })
    guard against else { continue }
    match dir {
      None => dir = Some(rtl)
      Some(d) if d != rtl => return None
      _ => ()
    }
  }
  dir
}

///|
/// The direction of the paragraph of `items`' text but a list label's
/// (`par_rtl`), in which it reads.
fn text_rtl(items : Array[Item], lines : Array[Array[MarkedLine]]) -> Bool? {
  let body = items.filter(item => !item.ctx.label)
  par_rtl(if body.is_empty() { items } else { body }, lines)
}

///|
/// The direction layout set the deepest paragraph in (`Mark::Line`) whose
/// lines hold all of `items`, as a box in a line has a paragraph of its
/// own; `None` where there is none (text on no line, paragraphs side by
/// side). Spaces count only where there is nothing else.
fn par_rtl(items : Array[Item], lines : Array[Array[MarkedLine]]) -> Bool? {
  reading_par(items, lines).map(par => par.1.rtl)
}

///|
/// The deepest paragraph line whose lines hold all of `items` (`par_rtl`),
/// with its depth in their paragraph lines.
fn reading_par(
  items : Array[Item],
  lines : Array[Array[MarkedLine]],
) -> (Int32, MarkedLine)? {
  // A space between a box and what is beside it (an image) has no
  // direction: the box's text is all there is.
  let blank = (item : Item) => item.text.iter().all(c => c.is_whitespace())
  let items = if items.iter().all(blank) {
    items
  } else {
    items.filter(item => !blank(item))
  }
  let mut shared : ArrayView[MarkedLine]? = None
  for item in items {
    let stack = lines.get(item.order).unwrap_or([])
    shared = Some(
      match shared {
        None => stack[:]
        Some(shared) => {
          let mut n = 0
          while n < shared.length() &&
                n < stack.length() &&
                shared[n].par == stack[n].par {
            n += 1
          }
          shared[:n]
        }
      },
    )
  }
  match shared {
    Some([.., line] as shared) => Some((shared.length() - 1, line))
    _ => None
  }
}

///|
/// A solid colour for a paint, reporting what it stands in for.
fn Collector::paint(
  self : Collector,
  paint : @library.Paint,
  span : @syntax.Span,
  what : String,
) -> Rgba {
  match paint {
    Solid(color) => rgba(color)
    Gradient(gradient) => {
      self.warnings.once(
        span,
        "PPTX export does not support gradients on \{what} yet",
        hint="the \{what} has the gradient's middle colour",
      )
      rgba(gradient.sample(Ratio(@library.Ratio::new(0.5))))
    }
    Tiling(_) => {
      self.warnings.once(
        span,
        "PowerPoint has no equivalent of tilings on \{what}",
        hint="the \{what} is black",
      )
      { r: 0, g: 0, b: 0, a: 255, }
    }
  }
}

///|
/// Note an equation's item: its characters, and where its glyphs are.
fn Collector::draw(self : Collector, item : Item) -> Unit {
  guard item.ctx.equation != 0 &&
    self.drawings[item.ctx.equation - 1] is Some(drawing) else {
    return
  }
  let text = item.source
  drawing.drawn.write_string(text.text)
  if drawing.space is None {
    drawing.space = Some(text.font.math().space_width.get())
    drawing.plain = Some(text.font.math())
  }
  // The equation's math font, not a fallback font's glyph drawn first.
  if drawing.math is None &&
    text.font.font().info().flags.contains(@library.font_flags_math) {
    drawing.math = Some(text.font.math())
  }
  let to_pt = text.size.to_pt() * item.scale
  let seen : Set[@syntax.Span] = Set([])
  let mut cursor = item.x
  for glyph in text.glyphs {
    let at = cursor + glyph.x_offset.get() * to_pt
    let advance = glyph.x_advance.get() * to_pt
    // A piece of an assembled delimiter has no advance.
    let (left, right) = match text.font.glyph_bounding_box(glyph.id) {
      Some(rect) =>
        (
          at + text.font.to_em(rect.x_min.to_double()).get() * to_pt,
          at + text.font.to_em(rect.x_max.to_double()).get() * to_pt,
        )
      None => (at, at + advance)
    }
    cursor += advance
    guard !glyph.span.is_detached() else { continue }
    match drawing.glyphs.get(glyph.span) {
      Some(extent) => {
        extent.left = @cmp.minimum(extent.left, left)
        extent.right = @cmp.maximum(extent.right, right)
        extent.sizes = (
          @cmp.minimum(extent.sizes.0, to_pt.abs()),
          @cmp.maximum(extent.sizes.1, to_pt.abs()),
        )
        if !seen.contains(glyph.span) {
          extent.items += 1
        }
      }
      None =>
        drawing.glyphs[glyph.span] = {
          left,
          right,
          items: 1,
          sizes: (to_pt.abs(), to_pt.abs()),
        }
    }
    seen.insert(glyph.span)
  }
}

///|
/// Read an equation into a formula for PowerPoint, unless its formula
/// cannot show what Typst drew: set rules from outside the equation and
/// show rules reach only the layout. Then it stays text, with a warning.
fn Collector::check(self : Collector, equation : Int32) -> Unit {
  guard self.drawings[equation - 1] is Some(drawing) else { return }
  self.drawings[equation - 1] = None
  let drawn = drawing.drawn.to_string()
  // What draws nothing (it is hidden, or its parts draw it) is no equation,
  // and tells nothing.
  guard drawn != "" || drawing.graphics else { return }
  let span = drawing.span
  let layout = (span : @syntax.Span) => drawing.glyphs.get(span)
  let space = drawing.space.unwrap_or(4.0 / 18.0)
  // Typst's own where no glyph is in a math font
  // (`MathConstants::fallback`).
  let math = match drawing.math {
    Some(_) => drawing.math
    None => drawing.plain
  }
  let scales = match math {
    Some(math) =>
      (
        math.script_percent_scale_down.to_double() / 100.0,
        math.script_script_percent_scale_down.to_double() / 100.0,
      )
    None => (0.7, 0.5)
  }
  // The size of each fraction's text, which its bar is the math font's
  // `FractionRuleThickness` of (`layout_fraction`). A fraction drawn twice
  // at different sizes (content reused) says nothing.
  let fractions : Map[@syntax.Span, (Double, Double)] = Map([])
  let rule = match math {
    Some(math) => math.fraction_rule_thickness.get()
    None => 0.0
  }
  if rule > 0.0 {
    for bar in drawing.rules {
      guard bar.thickness > 0.0 && !bar.span.is_detached() else { continue }
      let size = bar.thickness / rule
      fractions[bar.span] = match fractions.get(bar.span) {
        Some((low, high)) => (@cmp.minimum(low, size), @cmp.maximum(high, size))
        None => (size, size)
      }
    }
  }
  let fraction = (span : @syntax.Span) => {
    match fractions.get(span) {
      Some((low, high)) if high - low <= 1.0e-6 * high => Some(high)
      _ => None
    }
  }
  let rows = drawing.rows
  // What the rows draw, all of them, wherever they are.
  let drawn_rows = match rows {
    Some((_, _, all)) =>
      drawing.equation
      .pack()
      .location()
      .bind(loc => self.rows.get(loc))
      .bind(rows => {
        let texts = []
        for row in 0..<all {
          guard rows.get(row) is Some(text) else { return None }
          texts.push(text)
        }
        Some(texts)
      })
    None => None
  }
  match
    read_equation(
      drawing.equation,
      drawing.display,
      layout,
      space~,
      fraction~,
      scales~,
      rows~,
      drawn_rows~,
    ) {
    Ok(read) =>
      match match_drawn(read.formula, drawn) {
        // An equation needs text to be placed by.
        Some(_) if drawn == "" =>
          self.warnings.once(
            span,
            "PPTX export cannot place an equation that draws no text",
            hint="what it draws is left out",
          )
        Some(formula) => {
          for what in read.lost {
            self.warnings.once(
              span,
              "PowerPoint's equations have no \{what}",
              hint="the equation leaves them out",
            )
          }
          self.equations[equation - 1] = Some({
            formula,
            display: drawing.display,
            placed: false,
            scales,
            style: read.style,
            size: read.size,
          })
        }
        None =>
          self.warnings.once(
            span,
            "PPTX export could not match an equation to its layout",
            hint="the equation is text; rules from outside it, such as show rules, may change it",
          )
      }
    Err(Unsupported(name)) =>
      self.warnings.once(
        span,
        "PowerPoint's equations cannot hold `\{name}`",
        hint="the equation is text",
      )
    Err(Rows) =>
      self.warnings.once(
        span,
        "PPTX export could not tell which lines of an equation are in which column or page",
        hint="the equation is text",
      )
  }
}

///|
/// A text item's width. The pieces of a delimiter that math layout
/// assembled have no advance; the delimiter is as wide as its widest piece
/// (`assemble` in `layout/math_glyph.mbt`).
fn item_width(text : @library.TextItem, ctx : Context) -> Double {
  let width = text.width().to_pt()
  guard ctx.equation != 0 else { return width }
  let to_pt = text.size.to_pt()
  let mut cursor = 0.0
  let mut reach = width
  for glyph in text.glyphs {
    let advance = text.font
      .x_advance(glyph.id)
      .map(em => em.get())
      .unwrap_or(0.0)
    let at = cursor + glyph.x_offset.get() * to_pt
    reach = @cmp.maximum(reach, at + advance * to_pt)
    cursor += glyph.x_advance.get() * to_pt
  }
  reach
}
