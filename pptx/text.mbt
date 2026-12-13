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
}

///|
/// An equation while its text is collected: what Typst drew for it.
priv struct EquationDrawing {
  equation : @library.EquationElem
  display : Bool
  span : @syntax.Span
  /// If it has a number, which is not part of it: how to tell its text.
  numbered : EquationNumber?
  /// The characters Typst drew for it, in drawing order.
  drawn : StringBuilder
  /// Where its glyphs are, by their source.
  glyphs : Map[@syntax.Span, DrawnExtent]
  /// Its font's space (Typst's math space), in em, once a glyph is drawn.
  mut space : Double?
  /// Its font's script scales (`EquationPlan::scales`), once a glyph is
  /// drawn.
  mut scales : (Double, Double)?
}

///|
#derive(Eq)
priv struct RunStyle {
  /// The face's family, as PowerPoint names it (see `Face`).
  font : String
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
  underline : Bool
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
  /// The table or grid cell the item is in.
  cell : Block?
  /// Whether the item is code.
  code : Bool
  /// Whether the item is in the page's background or watermark, which
  /// can be anywhere on the page.
  backdrop : Bool
  /// Whether the item is page furniture: a header, a footer, hidden or
  /// repeated content.
  artifact : Bool
  /// The innermost bullet or numbered list the item is in.
  list : ListMark?
  /// Whether the item is a list item's marker or number.
  label : Bool
  /// The innermost link the item is in.
  link : LinkPlan?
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
  ctx : Context
  /// -1 for a subscript, 1 for a superscript: in a subscript or
  /// superscript, or a lowered or raised piece of an inline equation.
  mut script : Int32
  /// The rotation of the text, in radians, and its scale.
  angle : Double
  scale : Double
  /// The left end of the baseline.
  x : Double
  y : Double
  width : Double
  /// The laid-out item, whose glyphs give its direction and widths.
  source : @library.TextItem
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
}

///|
/// The text of a paragraph.
priv struct TextUnit {
  /// The items in the order they are drawn.
  items : Array[Item]
  /// The bars of the fractions in its inline equations.
  rules : Array[Rule]
  /// The hidden pieces of its equations.
  phantoms : Array[Phantom]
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
  mut hug : Bool
  /// The places of the images in its lines.
  holes : Array[Hole]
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
  /// What Typst drew for the page's equations, by number, until they are
  /// checked.
  drawings : Array[EquationDrawing?]
  /// The numbers of the equations being collected, innermost last.
  within_equations : Array[Int32]
  /// The lines drawn in the page's equations, and their hidden pieces:
  /// they are the equations', whichever paragraph their text goes to.
  rules : Array[Rule]
  phantoms : Array[Phantom]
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
  warnings : Warnings,
) -> Array[TextBoxPlan] {
  let collector = {
    fit,
    warnings,
    faces: Map([]),
    links: page.links,
    entries: [],
    open: None,
    side: None,
    drawn_over: false,
    last_par: None,
    equations: [],
    drawings: [],
    within_equations: [],
    rules: [],
    phantoms: [],
    label: None,
  }
  let ctx = {
    deco: Decorations::none(),
    underline: false,
    strike: false,
    highlight: None,
    script: 0,
    equation: 0,
    display: false,
    cell: None,
    code: false,
    backdrop: false,
    artifact: false,
    list: None,
    label: false,
    link: None,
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
  // Lines, and the pieces of lines that are set apart.
  let entries = []
  for entry in collector.entries {
    match entry {
      Unit(unit) if !unit.items.is_empty() => {
        // Its equations' lines, and the room of their hidden pieces where
        // PowerPoint shows them as equations (`m:phant`).
        let equations = Set([])
        unit.items.each(item => equations.insert(item.ctx.equation))
        unit.rules.append(
          collector.rules.filter(r => equations.contains(r.equation)),
        )
        unit.phantoms.append(
          collector.phantoms.filter(p => {
            equations.contains(p.equation) &&
            collector.equations[p.equation - 1] is Some(_)
          }),
        )
        unit.rtl = base_rtl(unit.items)
        unit.lines = split_lines(
          unit.items,
          unit.rtl,
          unit.rules,
          unit.phantoms,
        )
        unit.slot = unit.cell.bind(cell => slot_of(slots, cell))
        let above = floor(unit)
        for part in split_at_leaps(unit) {
          for held in split_at_surfaces(part, shapes, above) {
            for piece in split_at_gaps(held) {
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
  assign_columns(units, page.root, page.size, fit, slots)
  // Paragraphs, stacked into boxes.
  let surfaces = units.map(unit => surface(unit, shapes, floor(unit)))
  fit_to_surfaces(units, surfaces, shapes)
  let paragraphs = plan_markers(
    units.mapi((i, unit) => {
      ..analyse(unit, collector.equations),
      surface: surfaces[i].map(k => shapes[k].order),
      slot: units[i].slot,
    }),
  )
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
  for entry in entries {
    match entry {
      Barrier => flush()
      Unit(_) => {
        let par = paragraphs[next]
        next += 1
        if group.last() is Some(prev) &&
          !(joins(prev, par) && widens_alike(group, par)) {
          flush()
        }
        group.push(par)
      }
    }
  }
  flush()
  boxes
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
  for i, child in block.children {
    match child {
      Leaf({ item: Text(text), pos, region, order, }) => {
        let (ctx, apart) = self.number(ctx)
        let item = self.item(text, pos, region, order, ctx)
        self.draw(item)
        // Text outside paragraphs goes on while it stays in the frame it
        // started in (an inline box is in it, another block is not), or
        // goes on the same line out of the inline box it started in.
        if apart {
          self.number_unit(container, ctx)
        } else if self.open is Some(unit) &&
          physical_equal(unit.container, container) &&
          (unit.items.is_empty() || goes_on(unit.items, item)) {
          self.drawn_over = false
        } else {
          self.close()
          self.start(container, ctx, Body, None)
        }
        self.add(item)
      }
      Leaf({ item: Shape(shape, _), pos, region, .. }) if ctx.equation != 0 =>
        self.rule(shape, pos, region, ctx)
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
            let label = TextUnit::new(container, ctx, Body, None)
            self.open = Some(label)
            self.gather(sub, ctx)
            self.close()
            self.label = Some(label)
          }
          // A term starts its description's first line, and so does the
          // separator after it.
          TermLabel => self.walk(sub, container, self.within(sub, ctx))
          // A hidden piece of an equation stays in it.
          Artifact(Other) if ctx.equation != 0 => {
            self.phantom(sub, ctx)
            self.walk(sub, container, self.within(sub, ctx))
          }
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
/// A horizontal line in an inline equation: a fraction's bar, a radical's
/// or an overline. Pieces above and below it are a fraction's parts.
priv struct Rule {
  equation : Int32
  x0 : Double
  x1 : Double
  y : Double
}

///|
/// Where a hidden piece of an equation is: Typst lays it out and draws none
/// of it (`hide`), and PowerPoint's equation keeps its room (`m:phant`).
/// Its start and end tags are at its sides, on the baseline.
priv struct Phantom {
  equation : Int32
  x0 : Double
  x1 : Double
  y : Double
}

///|
/// Note where a hidden piece of an equation is. A piece that a line break
/// splits is a point on each line, where it starts and where it ends: the
/// tags do not tell where the lines end.
fn Collector::phantom(self : Collector, block : Block, ctx : Context) -> Unit {
  guard ctx.equation != 0 &&
    block.elem.bind(@library.HideElem::of) is Some(_) &&
    // What a number hides is not the equation's.
    !(self.drawings[ctx.equation - 1] is Some({ numbered: Some(n), .. }) &&
    n.code.contains(block.span())) &&
    block.start is Some(start) &&
    block.end is Some((end, end_at)) else {
    return
  }
  // Text in the equation is turned like the tags; `to_box` undoes that.
  let angle = @math.atan2(start.ts.ky.get(), start.ts.sx.get())
  let (a, y) = to_box(start, block.start_at, self.fit, angle)
  let (b, y_end) = to_box(end, end_at, self.fit, angle)
  let equation = ctx.equation
  if (y - y_end).abs() <= position_tolerance {
    self.phantoms.push({
      equation,
      x0: @cmp.minimum(a, b),
      x1: @cmp.maximum(a, b),
      y,
    })
  } else {
    self.phantoms.push({ equation, x0: a, x1: a, y, })
    self.phantoms.push({ equation, x0: b, x1: b, y: y_end, })
  }
}

///|
/// Note a horizontal line drawn in an inline equation.
fn Collector::rule(
  self : Collector,
  shape : @library.Shape,
  pos : @library.Point,
  region : Region,
  ctx : Context,
) -> Unit {
  guard shape.geometry is Line(end) && end.y.to_pt() == 0.0 else { return }
  // Text in the equation is turned like the rule; `to_box` undoes that.
  let angle = @math.atan2(region.ts.ky.get(), region.ts.sx.get())
  let (a, y) = to_box(region, pos, self.fit, angle)
  let (b, _) = to_box(
    region,
    @library.Point::new(pos.x + end.x, pos.y),
    self.fit,
    angle,
  )
  self.rules.push({
    equation: ctx.equation,
    x0: @cmp.minimum(a, b),
    x1: @cmp.maximum(a, b),
    y,
  })
}

///|
/// The space that tracking added after each glyph of a text item, in em.
/// Layout adds it to every glyph's advance but the last. Kerning changes
/// some pairs, by different amounts, and justification changes spaces and
/// ideographs; so tracking is the change that at least two thirds of the
/// other glyphs share. `None` with fewer than two such glyphs.
fn tracking_of(text : @library.TextItem) -> Double? {
  let changes = []
  let font = text.font
  for k, glyph in text.glyphs {
    guard k + 1 < text.glyphs.length() &&
      font.x_advance(glyph.id) is Some(natural) else {
      continue
    }
    match char_at(text.text, glyph.range_start.to_int()) {
      Some(' ' | '\u{A0}' | '\u{3000}') => continue
      Some(c) if is_ideograph(c) => continue
      _ => changes.push(glyph.x_advance.get() - natural.get())
    }
  }
  guard changes.length() >= 2 else { return None }
  let mut best = (0.0, 0)
  for change in changes {
    let count = changes.iter().filter(c => (c - change).abs() <= 1.0e-3).count()
    if count > best.1 {
      best = (change, count)
    }
  }
  let (change, count) = best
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
  for child in block.children {
    match child {
      Leaf({ item: Text(text), pos, region, order, }) => {
        let (ctx, apart) = self.number(ctx)
        let item = self.item(text, pos, region, order, ctx)
        self.draw(item)
        if apart && self.open is Some(unit) {
          self.number_unit(unit.container, ctx)
        }
        self.add(item)
      }
      Leaf({ item: Shape(shape, _), pos, region, .. }) if ctx.equation != 0 =>
        self.rule(shape, pos, region, ctx)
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
      Sub(sub) => {
        if sub.kind is Artifact(Other) {
          self.phantom(sub, ctx)
        }
        self.gather(sub, self.within(sub, ctx))
      }
    }
  }
}

///|
/// Start the unit of a display equation's number, unless it is open: layout
/// puts the number in the equation's frame, and it is a paragraph of its
/// own whose box hugs it, wherever it is beside the equation's lines. The
/// open unit hugs its text only if it is a number's, until
/// `split_at_gaps`.
fn Collector::number_unit(
  self : Collector,
  container : Block,
  ctx : Context,
) -> Unit {
  guard !(self.open is Some({ hug: true, .. })) else { return }
  self.close()
  self.start(container, ctx, Body, None)
  if self.open is Some(unit) {
    unit.hug = true
  }
}

///|
/// An empty unit for text in `container`.
fn TextUnit::new(
  container : Block,
  ctx : Context,
  role : TextRole,
  par : @library.Content?,
) -> TextUnit {
  {
    items: [],
    rules: [],
    phantoms: [],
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
    hug: false,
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
  let unit = TextUnit::new(container, ctx, role, par)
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
    Inline(Underline) => { ..ctx, underline: true, }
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
          numbered: match equation.numbering(@library.StyleChain::empty()) {
            Some(numbering) if display =>
              Some(EquationNumber::new(equation, numbering, block))
            _ => None
          },
          drawn: StringBuilder(),
          glyphs: {},
          space: None,
          scales: None,
        }),
      )
      self.within_equations.push(self.equations.length())
      { ..ctx, equation: self.equations.length(), display, }
    }
    TableCell(_) | GridCell(_) => { ..ctx, cell: Some(block), }
    Code(_) => { ..ctx, code: true, }
    Artifact(Background | Watermark) =>
      { ..ctx, backdrop: true, artifact: true, }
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
/// A text item in box space.
fn Collector::item(
  self : Collector,
  text : @library.TextItem,
  pos : @library.Point,
  region : Region,
  order : Int32,
  ctx : Context,
) -> Item {
  let span = if !text.glyphs.is_empty() {
    text.glyphs[0].span
  } else {
    @syntax.Span::detached()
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
  {
    text: text.text,
    face,
    size: text.size.to_pt() * scale,
    color: self.paint(text.fill, span, "text"),
    lang,
    lang_rtl: text.lang.dir() is RTL,
    ctx,
    script: ctx.script,
    angle,
    scale,
    x,
    y,
    width: item_width(text, ctx) * scale,
    frame_x: column_of(region.frame(), self.fit, angle),
    tracking: tracking_of(text),
    source: text,
    region,
    order,
  }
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
/// Whether a paragraph is written right to left: whether most of its text,
/// leaving out code, is in a language written right to left. Layout takes
/// the direction from the paragraph's language, which inline code and short
/// quotations in other languages leave alone.
fn base_rtl(items : Array[Item]) -> Bool {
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
/// An equation's number, which is not part of it. Layout lays the number
/// out in a frame of its own and adds it after the content
/// (`add_equation_number` in `layout/math`), so on a page the number is the
/// equation's last texts. Their glyphs tell which: they come from the
/// numbering's code, a function's (and what it captures), or,
/// with no span of their own, get the equation's (`.spanned(span)`), as a
/// pattern's do. What a show rule or `context` made in the equation comes
/// from neither.
///
/// A package that rebuilds an equation and its content at one call site
/// (touying) gives the content the equation's span too. A pattern's number
/// is then told by the formula: the texts before it show its characters.
/// Failing that (the equation stays text), the number is the texts at the
/// end that follow one another on one baseline, as the runs of the line
/// the number is laid out in do.
priv struct EquationNumber {
  /// How many of the equation's texts on the page, in drawing order, are
  /// its content's; the rest are the number's.
  content : Int32
  /// How many of the equation's texts were collected.
  mut seen : Int32
  /// The spans of the numbering function's code.
  code : Set[@syntax.Span]
}

///|
/// A text of an equation, and where it is in its frame.
priv struct PlacedText {
  text : @library.TextItem
  region : Region
  left : Double
  right : Double
  y : Double
}

///|
/// The number of a display equation numbered by `numbering`.
fn EquationNumber::new(
  equation : @library.EquationElem,
  numbering : @library.Numbering,
  block : Block,
) -> EquationNumber {
  let span = block.span()
  let spans = Set([])
  equation
  .body()
  .traverse(c => {
    spans.insert(c.span())
    true
  })
  |> ignore
  let rebuilt = spans.contains(span)
  let code = Set([])
  if numbering is Func(f) {
    code_spans(f, code)
  }
  let texts = []
  texts_of(block, texts)
  let of_number = (t : PlacedText) => {
    t.text.glyphs
    .iter()
    .all(g => code.contains(g.span) || (!rebuilt && g.span == span))
  }
  let mut content = texts.length()
  while content > 0 && of_number(texts[content - 1]) {
    content -= 1
  }
  if rebuilt && numbering is Pattern(_) {
    // Layout's placement does not change the characters, nor do spaces.
    let shown = match read_equation(equation, true, _ => None, space=0.0) {
      Ok((formula, _)) => formula_texts(formula, texts)
      Err(_) => None
    }
    content = match shown {
      Some(k) => k
      None => {
        let mut k = texts.length() - 1
        while k > 0 && follows(texts[k - 1], texts[k]) {
          k -= 1
        }
        @cmp.maximum(k, 0)
      }
    }
  }
  { content, seen: 0, code, }
}

///|
/// The spans of a function's code, and of the functions and content it
/// captures.
fn code_spans(func : @library.Func, out : Set[@syntax.Span]) -> Unit {
  match func.inner {
    Closure({ node: Closure(node) | Context(node), captured, .. }) => {
      guard !out.contains(node.span()) else { return }
      syntax_spans(node, out)
      for entry in captured.iter() {
        match entry.1.value {
          Func(f) => code_spans(f, out)
          Content(c) =>
            c.traverse(c => {
              out.insert(c.span())
              true
            })
            |> ignore
          _ => ()
        }
      }
    }
    With(f, _) => code_spans(f, out)
    _ => ()
  }
}

///|
fn syntax_spans(node : @syntax.SyntaxNode, out : Set[@syntax.Span]) -> Unit {
  out.insert(node.span())
  for child in node.children() {
    syntax_spans(child, out)
  }
}

///|
/// Whether two texts are next to each other on one baseline of a frame,
/// either way round: a line right to left has its runs in either order.
fn follows(a : PlacedText, b : PlacedText) -> Bool {
  physical_equal(a.region, b.region) &&
  (a.y - b.y).abs() <= position_tolerance &&
  (
    (a.right - b.left).abs() <= position_tolerance ||
    (b.right - a.left).abs() <= position_tolerance
  )
}

///|
/// How many of the first texts show the characters of a formula, if some
/// do: the most, as a text that shows nothing is the formula's.
fn formula_texts(formula : Formula, texts : Array[PlacedText]) -> Int32? {
  // How many of each character the texts so far lack (negative: have too
  // many), and how many characters are off.
  let lack : Map[Char, Int32] = Map([])
  for c in drawn_chars(chars_of(formula)) {
    lack[c] = lack.get(c).unwrap_or(0) + 1
  }
  let mut off = lack.length()
  let mut found = if off == 0 { Some(0) } else { None }
  for k, text in texts {
    for c in drawn_chars(text.text.text) {
      let before = lack.get(c).unwrap_or(0)
      lack[c] = before - 1
      if before == 0 {
        off += 1
      } else if before == 1 {
        off -= 1
      }
    }
    if off == 0 {
      found = Some(k + 1)
    }
  }
  found
}

///|
/// The texts in a block, in drawing order.
fn texts_of(block : Block, out : Array[PlacedText]) -> Unit {
  for child in block.children {
    match child {
      Leaf({ item: Text(text), pos, region, .. }) => {
        let width = text.glyphs.fold(init=0.0, (w, g) => w + g.x_advance.get()) *
          text.size.to_pt()
        let left = pos.x.to_pt()
        out.push({ text, region, left, right: left + width, y: pos.y.to_pt(), })
      }
      Leaf(_) => ()
      Sub(sub) => texts_of(sub, out)
    }
  }
}

///|
/// The context of a text item of an equation, and whether it is the
/// number of an equation it is in. A number is not in its equation; an
/// equation in a number (a numbering may give one) stays one, inline.
/// Texts are collected in drawing order, so each counts towards the
/// numbers of the equations it is in.
fn Collector::number(self : Collector, ctx : Context) -> (Context, Bool) {
  let mut number : Int32? = None
  for e in self.within_equations {
    if self.drawings[e - 1] is Some({ numbered: Some(n), .. }) {
      if n.seen >= n.content && number is None {
        number = Some(e)
      }
      n.seen += 1
    }
  }
  match number {
    Some(e) if e == ctx.equation =>
      ({ ..ctx, equation: 0, display: false, }, true)
    Some(_) => (ctx, true)
    None => (ctx, false)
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
  }
  // From the equation's math font (upstream's `style_for_script_scale`),
  // not a fallback font's glyph drawn first.
  if drawing.scales is None &&
    text.font.font().info().flags.contains(@library.font_flags_math) {
    let math = text.font.math()
    drawing.scales = Some(
      (
        math.script_percent_scale_down.to_double() / 100.0,
        math.script_script_percent_scale_down.to_double() / 100.0,
      ),
    )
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
        if !seen.contains(glyph.span) {
          extent.items += 1
        }
      }
      None => drawing.glyphs[glyph.span] = { left, right, items: 1, }
    }
    seen.insert(glyph.span)
  }
}

///|
/// Read an equation into a formula for PowerPoint, unless its formula
/// cannot show what Typst drew: set rules from outside the equation and
/// show rules reach only the layout. Then it stays text, with a warning.
fn Collector::check(self : Collector, equation : Int32) -> Unit {
  if self.within_equations.last() == Some(equation) {
    self.within_equations.pop() |> ignore
  }
  guard self.drawings[equation - 1] is Some(drawing) else { return }
  self.drawings[equation - 1] = None
  guard drawing.drawn.to_string() is drawn && drawn != "" else { return }
  let span = drawing.span
  let layout = (span : @syntax.Span) => drawing.glyphs.get(span)
  let space = drawing.space.unwrap_or(4.0 / 18.0)
  match read_equation(drawing.equation, drawing.display, layout, space~) {
    Ok((formula, lost)) =>
      match match_drawn(formula, drawn) {
        Some(formula) => {
          for what in lost {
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
            // Typst's own where no glyph is in a math font
            // (`MathConstants::fallback`).
            scales: drawing.scales.unwrap_or((0.7, 0.5)),
          })
        }
        None =>
          self.warnings.once(
            span,
            "PPTX export could not match an equation to its layout",
            hint="the equation is text; rules from outside it, such as show rules, may change it",
          )
      }
    Err(name) =>
      self.warnings.once(
        span,
        "PowerPoint's equations cannot hold `\{name}`",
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
