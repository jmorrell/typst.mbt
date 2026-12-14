// Stage 1: the block tree of each page (plan §3.1).
//
// The walk follows the approach of the PDF tag tree (`pdf/tags_build.mbt`,
// a port of `typst-pdf/src/tags/tree/build.rs`) but builds a tree per page
// and keeps every frame item:
//
// - Start and end tags open and close blocks. An end tag that closes a block
//   which is not the innermost one closes the blocks inside it and reopens
//   them after it (upstream's `split_inner_groups`).
// - Blocks still open at the end of a page continue on the next page.
// - A group with a logical parent (`GroupItem::parent`) becomes a `Detached`
//   block at the page root, or in the open table for the rest of a broken
//   cell. Blocks opened in it and left open are resumed
//   by the next group with the same parent (upstream's
//   `unfinished_stacks`), as for a table cell broken across pages. When the
//   page is done, detached blocks are resolved into their parents
//   (`Walker::attach`).
//
// Page furniture (headers, footers, page numbers, watermarks, backgrounds)
// goes at the page root, apart from the flow blocks open around it. A
// detached group whose parent never appears stays a `Detached` block, and
// blocks still open at the end of the document are dropped silently: the
// tree is only a guide for placing frame items, and every item is kept.
//

///|
/// One page as the later stages see it.
priv struct PageModel {
  /// The page's index in the document.
  index : Int32
  /// The size of the page frame, without bleed.
  size : @library.Size
  /// The page background, `None` when it is transparent or `auto`.
  fill : @library.Paint?
  /// The page's block tree.
  root : Block
  /// What the document's links point to.
  links : Links
  /// The page's marks for pdfpc (`<pdfpc>` metadata), which presentation
  /// packages (touying, polylux) write: speaker notes and which logical
  /// slide the page shows.
  pdfpc : Array[@library.Value]
  /// The paragraph lines each drawn item is on, by its place in the
  /// drawing order, outermost first, as a paragraph in an inline box has
  /// lines in its line. Empty for an item on none (a display equation's).
  lines : Array[Array[MarkedLine]]
  /// Where each paragraph line on the page is, by its paragraph and its
  /// index (`MarkedLine`).
  extents : Map[(Int32, Int32), LineExtent]
  /// How far down each drawn item is, by its place in the drawing order,
  /// along its frame's vertical, as `LineExtent` has it.
  downs : Array[Double]
  /// How far down a baseline shift (`@library.MarkKind::Shift`) moves each
  /// drawn item, by its place in the drawing order, along its frame's
  /// vertical.
  shifts : Array[Double]
  /// The stroke layout underlines each drawn item with
  /// (`@library.Mark::Underline`), by its place in the drawing order.
  underlines : Array[@library.FixedStroke?]
  /// The bidi level shaping set each drawn item at
  /// (`@library.Mark::BidiLevel`, else 0), by its place in the drawing
  /// order.
  levels : Array[Int32]
  /// The objects of lines each drawn item is in (`BidiObject`), outermost
  /// first, by its place in the drawing order.
  objects : Array[Array[BidiObject]]
  /// The spacing of its line laid out before each drawn item, in the line
  /// it is on or one it is in (`BidiSpace`), by its place in the drawing
  /// order.
  spaces : Array[Array[BidiSpace]]
}

///|
/// An item of a line with bidirectional text that is not text, which
/// layout reordered at a bidi level as one neutral object
/// (`@library.MarkKind::Bidi`): an inline box or equation.
priv struct BidiObject {
  /// The object, by its id on the page.
  id : Int32
  /// The level layout reordered it at.
  level : Int32
  /// How many paragraph lines its line is in, itself too.
  depth : Int32
  /// How many texts were drawn on the page before it (a shape, a
  /// highlight's or a box's, is no item of a line), and where it starts.
  texts : Int32
  region : Region
  pos : @library.Point
}

///|
/// Spacing in a line with bidirectional text, which layout reordered at a
/// bidi level as a neutral space (`@library.MarkKind::Bidi`), or an object
/// that draws nothing.
priv struct BidiSpace {
  /// The level layout reordered it at.
  level : Int32
  /// How many paragraph lines its line is in, itself too.
  depth : Int32
  /// Where it starts.
  region : Region
  pos : @library.Point
}

///|
/// Where a paragraph line is, from the corners its marks are at, along
/// its text's vertical (turned with it), and its text's size if it is
/// empty (`@library.MarkKind::Line`).
priv struct LineExtent {
  top : Double
  bottom : Double
  /// Where its text is, unless raised or lowered.
  baseline : Double
  /// The rotation of its frame, in radians, as `Item::angle` has it.
  angle : Double
  empty : Double?
}

///|
/// The extent on a slide, at the page's scale on it.
fn LineExtent::scaled(self : LineExtent, scale : Double) -> LineExtent {
  {
    top: self.top * scale,
    bottom: self.bottom * scale,
    baseline: self.baseline * scale,
    angle: self.angle,
    empty: self.empty.map(size => size * scale),
  }
}

///|
/// How tall a line is.
fn LineExtent::height(self : LineExtent) -> Double {
  self.bottom - self.top
}

///|
/// A line of a paragraph that layout marks (`@library.MarkKind::Line`).
priv struct MarkedLine {
  /// The line's paragraph, by its id on the page.
  par : Int32
  /// The line, by its id on the page.
  id : Int32
  /// The line's index among its paragraph's lines.
  index : Int32
  /// Whether its paragraph is written right to left.
  rtl : Bool
  /// Whether the line, in a paragraph laid out in another line (an inline
  /// box's), is where that line's item has its baseline: the first line
  /// of the first paragraph of a box whose baseline is its content's.
  anchor : Bool
  /// Whether the line is an equation's (math text), not a box's or a
  /// paragraph's.
  math : Bool
}

///|
priv struct Walker {
  /// The open blocks, outermost first, with their locations. Detached
  /// blocks have none.
  stack : Array[(@library.Location?, Block)]
  /// Blocks left open in detached content, by the location of its logical
  /// parent.
  unfinished : Map[@library.Location, Array[(@library.Location?, Block)]]
  /// End tags met in detached content for blocks opened outside it, one
  /// list per open detached group; they are applied when it ends.
  deferred : Array[Array[@library.Location]]
  /// The root of the current page.
  mut root : Block
  /// The latest block of each location, on any page so far.
  by_loc : Map[@library.Location, Block]
  /// The blocks of the current page, by location.
  on_page : Map[@library.Location, Block]
  /// The number of frame items drawn so far on the current page.
  mut drawn : Int32
  /// The current page's `<pdfpc>` metadata, in document order.
  pdfpc : Array[@library.Value]
  /// The blocks open in a broken equation at the end of one of its parts
  /// or rows, by the equation's location and whether it is a row: they go
  /// on in its next part or row (`Mark::Start(EquationPart)`,
  /// `Mark::Start(EquationRow)`). A tag in an equation may span its line
  /// breaks, and so the regions it is broken across.
  between : Map[(@library.Location, Bool), Array[(@library.Location?, Block)]]
  /// The blocks open in an equation where its number starts, for each
  /// number open (a numbering may hold a numbered equation): they are not
  /// the number's, and go on after it.
  beside_number : Array[Array[(@library.Location?, Block)]]
  /// The paragraph lines open, outermost first, with where their tops and
  /// baselines are on the page (`down`).
  open_lines : Array[MarkedLine]
  line_tops : Array[(Double, Double)]
  /// The paragraphs that a next line may go on, at each depth of lines:
  /// their ids, and their last lines' indices.
  pars : Array[Array[(Int32, Int32)]]
  /// Whether the next line to start is where an item of the line open has
  /// its baseline (`MarkedLine::anchor`).
  mut anchoring : Bool
  /// How deep in groups the walk is in the line open: at 0, in the line's
  /// own frame, a group is an item of the line.
  mut groups_in_line : Int32
  /// What `groups_in_line` was outside each line open.
  groups_outside : Array[Int32]
  /// How many paragraph lines and paragraphs the current page has.
  mut line_count : Int32
  mut par_count : Int32
  /// The paragraph lines of each item drawn on the current page
  /// (`PageModel::lines`).
  lines : Array[Array[MarkedLine]]
  /// `PageModel::extents` of the current page.
  extents : Map[(Int32, Int32), LineExtent]
  /// `PageModel::downs` of the current page.
  downs : Array[Double]
  /// `PageModel::shifts` of the current page, and the shifts open.
  shifts : Array[Double]
  open_shifts : Array[Double]
  /// `PageModel::underlines` of the current page.
  underlines : Array[@library.FixedStroke?]
  /// `PageModel::levels` of the current page.
  levels : Array[Int32]
  /// `PageModel::objects` and `PageModel::spaces` of the current page, the
  /// objects open and the spacing not yet before an item, and how many
  /// objects the page has.
  objects : Array[Array[BidiObject]]
  spaces : Array[Array[BidiSpace]]
  open_objects : Array[BidiObject]
  pending_spaces : Array[BidiSpace]
  mut object_count : Int32
  /// How many texts were drawn on the current page (`BidiObject::texts`).
  mut texts : Int32
}

///|
fn walk(document : @layout.PagedDocument) -> Array[PageModel] {
  let walker : Walker = {
    stack: [],
    unfinished: Map([]),
    deferred: [],
    root: Block::new(Root, None),
    by_loc: Map([]),
    on_page: Map([]),
    drawn: 0,
    pdfpc: [],
    between: Map([]),
    beside_number: [],
    open_lines: [],
    line_tops: [],
    pars: [],
    anchoring: false,
    groups_in_line: 0,
    groups_outside: [],
    line_count: 0,
    par_count: 0,
    lines: [],
    extents: Map([]),
    downs: [],
    shifts: [],
    open_shifts: [],
    underlines: [],
    levels: [],
    objects: [],
    spaces: [],
    open_objects: [],
    pending_spaces: [],
    object_count: 0,
    texts: 0,
  }
  let links = Links::new(document)
  let pages : Array[PageModel] = document
    .pages()
    .iter()
    .mapi((index, page) => {
      walker.start_page()
      let region = {
        ts: @library.Transform::identity(),
        size: page.frame.size(),
        page: true,
        hard: true,
        turned: false,
        clip: None,
        parent: None,
      }
      walker.visit_frame(page.frame, region)
      walker.attach(walker.root, [])
      walker.root.prune()
      {
        index,
        size: page.frame.size(),
        fill: page.fill_or_transparent(),
        root: walker.root,
        links: links.on(index),
        pdfpc: walker.pdfpc.copy(),
        lines: walker.lines.copy(),
        extents: walker.extents.copy(),
        downs: walker.downs.copy(),
        shifts: walker.shifts.copy(),
        underlines: walker.underlines.copy(),
        levels: walker.levels.copy(),
        objects: walker.objects.copy(),
        spaces: walker.spaces.copy(),
      }
    })
    .collect()
  // A float can be placed on a page before the one of its anchor.
  for page in pages {
    walker.resolve_late(page.root)
  }
  pages
}

///|
/// Start a page, continuing the blocks left open on the previous one.
fn Walker::start_page(self : Walker) -> Unit {
  self.root = Block::new(Root, None)
  self.on_page.clear()
  self.drawn = 0
  self.pdfpc.clear()
  self.open_lines.clear()
  self.line_tops.clear()
  self.pars.clear()
  self.anchoring = false
  self.groups_in_line = 0
  self.groups_outside.clear()
  self.line_count = 0
  self.par_count = 0
  self.lines.clear()
  self.extents.clear()
  self.downs.clear()
  self.shifts.clear()
  self.open_shifts.clear()
  self.underlines.clear()
  self.levels.clear()
  self.objects.clear()
  self.spaces.clear()
  self.open_objects.clear()
  self.pending_spaces.clear()
  self.object_count = 0
  self.texts = 0
  let open = self.stack.copy()
  self.stack.clear()
  for entry in open {
    self.reopen(entry)
  }
}

///|
/// The innermost open block.
fn Walker::current(self : Walker) -> Block {
  match self.stack.last() {
    Some((_, block)) => block
    None => self.root
  }
}

///|
fn Walker::push(self : Walker, block : Block) -> Unit {
  // Page furniture is drawn apart from the flow, whatever is open in it.
  let container = match block.kind {
    Artifact(Header | Footer | Watermark | Background | PageNumber) => self.root
    _ => self.current()
  }
  container.children.push(Sub(block))
  let loc = block.elem.bind(elem => elem.location())
  self.remember(loc, block)
  self.stack.push((loc, block))
}

///|
/// Open a continuation of a block that was closed or left elsewhere.
fn Walker::reopen(self : Walker, entry : (@library.Location?, Block)) -> Unit {
  let block = entry.1.continuation(None)
  self.current().children.push(Sub(block))
  self.remember(entry.0, block)
  self.stack.push((entry.0, block))
}

///|
fn Walker::remember(
  self : Walker,
  loc : @library.Location?,
  block : Block,
) -> Unit {
  // A repeated header or footer cell has the location of the original.
  if loc is Some(loc) && !(block.kind is (TableCell(true) | GridCell(true))) {
    self.by_loc[loc] = block
    self.on_page[loc] = block
  }
}

///|
fn Walker::visit_frame(
  self : Walker,
  frame : @library.Frame,
  region : Region,
) -> Unit {
  // The text of the next item that is its own (`Mark::OwnText`).
  let mut own = None
  // The stroke the next item is underlined with (`Mark::Underline`).
  let mut underline = None
  // The bidi level shaping set the next item at (`Mark::BidiLevel`).
  let mut level = 0
  for entry in frame.items() {
    let (pos, item) = entry
    let own_text = own
    own = None
    match item {
      Group(group) => {
        let inner = {
          ts: region.ts
          .pre_concat(@library.Transform::translate(pos.x, pos.y))
          .pre_concat(group.transform),
          size: group.frame.size(),
          page: false,
          hard: group.frame.kind() is Hard,
          turned: !group.transform.is_identity(),
          clip: group.clip,
          parent: Some(region),
        }
        // An item of a line has its baseline where its frame's is: a
        // box's is its content's first line's (in a block in it or not),
        // unless it has none (a stack's). One line of an item is.
        let (anchoring, before) = (self.anchoring, self.line_count)
        let item = self.groups_in_line == 0
        self.anchoring = (item || anchoring) && group.frame.has_baseline()
        self.groups_in_line += 1
        match group.parent {
          Some(parent) => self.visit_detached(group.frame, inner, parent)
          None => self.visit_frame(group.frame, inner)
        }
        self.groups_in_line -= 1
        self.anchoring = item || (anchoring && self.line_count == before)
      }
      Tag(Start(elem, flags)) => {
        if flags.introspectable && pdfpc_mark(elem) is Some(value) {
          self.pdfpc.push(value)
        }
        if flags.tagged {
          match classify(elem, self.current().kind) {
            Some(kind) => {
              let block = Block::new(kind, Some(elem))
              block.start = Some(region)
              block.start_at = pos
              self.push(block)
            }
            // A cell of a grid that lays out another element (a
            // bibliography's labels and entries) is not a block, but what
            // a broken grid places apart names it as its parent: that is
            // the block the cell is in.
            None =>
              if @library.GridCell::of(elem) is Some(_) {
                self.remember(elem.location(), self.current())
              }
          }
        }
      }
      Tag(End(loc, _, flags)) => if flags.tagged { self.close(loc) }
      // A paragraph's lines tell which items share one; they are no block,
      // as tags may span them.
      Mark(Start(Line(index, baseline, _, dir))) => {
        self.line_tops.push(
          (down(region, pos), down(region, { ..pos, y: pos.y + baseline, })),
        )
        self.start_line(index, dir is RTL)
      }
      Mark(End(Line(_, _, empty, _))) => {
        // Spacing at the line's end is before no item of it.
        let depth = self.open_lines.length()
        self.pending_spaces.retain(space => space.depth < depth)
        // The mark is at the line's bottom, the start at its top.
        if (self.open_lines.pop(), self.line_tops.pop())
          is (Some(line), Some((top, baseline))) {
          let ts = region.ts
          let scale = (ts.sx.get() * ts.sy.get() - ts.kx.get() * ts.ky.get())
            .abs()
            .sqrt()
          self.extents[(line.par, line.index)] = {
            top,
            bottom: down(region, pos),
            baseline,
            angle: @math.atan2(ts.ky.get(), ts.sx.get()),
            empty: empty.map(size => size.to_pt() * scale),
          }
        }
        self.groups_in_line = self.groups_outside.pop().unwrap_or(0)
        // A paragraph laid out in the line's own frame (a math text) is an
        // item of it; in an item, its other lines are not where it is.
        self.anchoring = self.groups_in_line == 0
      }
      // A baseline shift is no block either.
      Mark(Start(Shift(shift))) => {
        let ts = region.ts
        let vertical = (ts.kx.get() * ts.kx.get() + ts.sy.get() * ts.sy.get()).sqrt()
        self.open_shifts.push(shift.to_pt() * vertical)
      }
      Mark(End(Shift(_))) => self.open_shifts.pop() |> ignore
      // Nor is an object of a line, or its spacing.
      Mark(Start(Bidi(level))) => {
        self.object_count += 1
        self.open_objects.push({
          id: self.object_count,
          level,
          depth: self.open_lines.length(),
          texts: self.texts,
          region,
          pos,
        })
      }
      Mark(End(Bidi(_))) =>
        if self.open_objects.pop() is Some(object) && object.texts == self.texts {
          // It holds no text, which is what lines are read of: spacing, a
          // neutral where it starts, as is a shape or an image.
          self.pending_spaces.push({
            level: object.level,
            depth: object.depth,
            region: object.region,
            pos: object.pos,
          })
        }
      Mark(Start(kind)) => {
        if kind is EquationNumber {
          self.beside_number.push(self.set_aside())
        }
        let block = Block::new(Marked(kind), None)
        block.start = Some(region)
        block.start_at = pos
        self.push(block)
        if kind is (EquationPart(..) | EquationRow(_)) &&
          self.equation() is Some((_, Some(loc))) {
          let key = (loc, kind is EquationRow(_))
          if self.between.get(key) is Some(open) {
            self.between.remove(key)
            open.each(entry => self.reopen(entry))
          }
        }
      }
      // Marks are balanced in a frame, so the block is open in the
      // detached group we are in; tags in an equation need not be.
      Mark(End(kind)) =>
        for i = self.stack.length() - 1; i >= 0; i = i - 1 {
          match self.stack[i].1.kind {
            Marked(k) if k == kind => {
              let open = self.stack[i + 1:].to_owned()
              self.stack.truncate(i)
              match kind {
                EquationNumber =>
                  if self.beside_number.pop() is Some(beside) {
                    beside.each(entry => self.reopen(entry))
                  }
                EquationPart(..) | EquationRow(_) =>
                  if self.equation() is Some((_, Some(loc))) {
                    self.between[(loc, kind is EquationRow(_))] = open
                  }
                // A piece of an inline equation is in its line, and so is
                // what is open in it.
                EquationPiece(_) => open.each(entry => self.reopen(entry))
                // No block (above).
                Line(_, _, _, _) | Shift(_) | Bidi(_) => ()
              }
              break
            }
            Detached(_) => break
            _ => ()
          }
        }
      Mark(Underline(stroke)) => underline = Some(stroke)
      Mark(BidiLevel(n)) => level = n
      // Room has no place in the drawing order.
      Mark(Hidden(_, _) | InlineEquation(_, _, _, _)) =>
        self.current().marks.push({ item, pos, region, order: self.drawn, })
      Mark(OwnText(start, end, rise)) => own = Some((start, end, rise))
      // An item with no text of its own that moves back (a mark, or an
      // accent with negative tracking) shows nothing PowerPoint does not;
      // in an equation it still has ink (an accent over a numerator).
      Text(text) if own_text is Some((start, end, _)) &&
        start == end &&
        text.width().to_pt() < 0.0 &&
        self.equation() is None => {
        underline = None
        level = 0
      }
      Text(_) | Shape(_, _) | Image(_, _, _) | Link(_, _) => {
        let (item, pos) = match (item, own_text) {
          (Text(text), Some((start, end, rise))) =>
            (
              @library.FrameItem::Text(own_text_of(text, start, end, rise)),
              // On its run's baseline, where PowerPoint sets its text.
              @library.Point::new(pos.x, pos.y + rise),
            )
          _ => (item, pos)
        }
        self.current().children.push(
          Leaf({ item, pos, region, order: self.drawn, }),
        )
        self.lines.push(self.open_lines.copy())
        self.downs.push(down(region, pos))
        self.shifts.push(self.open_shifts.fold(init=0.0, (a, b) => a + b))
        self.underlines.push(if item is Text(_) { underline } else { None })
        self.levels.push(if item is Text(_) { level } else { 0 })
        self.objects.push(
          if self.open_objects.is_empty() {
            []
          } else {
            self.open_objects.copy()
          },
        )
        // Spacing goes to the next text, not a shape before it (a
        // highlight's, a box's background).
        self.spaces.push(
          if self.pending_spaces.is_empty() || !(item is Text(_)) {
            []
          } else {
            let spaces = self.pending_spaces.copy()
            self.pending_spaces.clear()
            spaces
          },
        )
        underline = None
        level = 0
        if item is Text(_) {
          self.texts += 1
        }
        self.drawn += 1
      }
    }
  }
}

///|
/// The text item with only its text from UTF-8 offset `start` to before
/// `end`, its own (`Mark::OwnText`): none, if they are equal. Its glyphs
/// keep their places, so it keeps the room it takes (tracking after a
/// raised accent); the ranges of those outside it are clamped to its
/// ends. Its glyphs are raised by `rise`, so that the item can be placed
/// on its run's baseline and keep its ink.
fn own_text_of(
  text : @library.TextItem,
  start : Int32,
  end : Int32,
  rise : @library.Abs,
) -> @library.TextItem {
  let lift = @library.Em::from_abs(rise, text.size)
  let clamp = (offset : UInt16) => {
    (@cmp.maximum(start, @cmp.minimum(end, offset.to_int())) - start).to_uint16()
  }
  {
    ..text,
    text: @syntax.utf8_slice(text.text, start, end),
    glyphs: text.glyphs.map(glyph => {
      ..glyph,
      range_start: clamp(glyph.range_start),
      range_end: clamp(glyph.range_end),
      y_offset: glyph.y_offset + lift,
    }),
  }
}

///|
/// The innermost open equation, or part of one, in the detached group we
/// are in: its index in the stack and the equation's location.
fn Walker::equation(self : Walker) -> (Int32, @library.Location?)? {
  for i = self.stack.length() - 1; i >= 0; i = i - 1 {
    match self.stack[i] {
      (loc, { kind: Equation(_), .. }) => return Some((i, loc))
      (_, { kind: Marked(EquationPart(..) | EquationRow(_)), .. }) =>
        for j = i - 1; j >= 0; j = j - 1 {
          match self.stack[j] {
            (loc, { kind: Equation(_), .. }) => return Some((i, loc))
            (_, { kind: Detached(_), .. }) => return None
            _ => ()
          }
        }
      (_, { kind: Detached(_), .. }) => return None
      _ => ()
    }
  }
  None
}

///|
/// Take the blocks open in the innermost equation off the stack.
fn Walker::set_aside(self : Walker) -> Array[(@library.Location?, Block)] {
  guard self.equation() is Some((i, _)) else { return [] }
  let open = self.stack[i + 1:].to_owned()
  self.stack.truncate(i + 1)
  open
}

///|
/// A group whose logical parent is elsewhere.
fn Walker::visit_detached(
  self : Walker,
  frame : @library.Frame,
  region : Region,
  parent : @library.FrameParent,
) -> Unit {
  let depth = self.stack.length()
  let detached = Block::new(Detached(parent.location), None)
  // The rest of a broken cell is laid out where the cell goes on this page.
  detached.start = Some(region)
  // A float or a footnote entry is drawn apart from the flow around it, so
  // it goes at the page root. The rest of a broken cell stays in its table.
  let in_cell = self.by_loc.get(parent.location)
    is Some({ kind: TableCell(_) | GridCell(_), .. })
  let container = if in_cell { self.current() } else { self.root }
  container.children.push(Sub(detached))
  self.stack.push((None, detached))
  if self.unfinished.get(parent.location) is Some(open) {
    self.unfinished.remove(parent.location)
    for entry in open {
      self.reopen(entry)
    }
  }
  self.deferred.push([])
  // Its paragraphs are its own.
  let pars = self.pars.copy()
  self.pars.clear()
  self.visit_frame(frame, region)
  self.pars.clear()
  self.pars.append(pars)
  // Keep what is still open for the next group with the same parent.
  if self.stack.length() > depth + 1 {
    self.unfinished[parent.location] = self.stack[depth + 1:].to_owned()
  }
  self.stack.truncate(depth)
  for loc in self.deferred.pop().unwrap_or([]) {
    self.close(loc)
  }
}

///|
/// How far down a point of a frame in a region is on the page, along the
/// frame's vertical, which turns with it.
fn down(region : Region, pos : @library.Point) -> Double {
  let ts = region.ts
  let (x, y) = (pos.x.to_pt(), pos.y.to_pt())
  let page_x = ts.sx.get() * x + ts.kx.get() * y + ts.tx.to_pt()
  let page_y = ts.ky.get() * x + ts.sy.get() * y + ts.ty.to_pt()
  let (vx, vy) = (ts.kx.get(), ts.sy.get())
  let length = (vx * vx + vy * vy).sqrt()
  guard length > 0.0 else { return page_y }
  (page_x * vx + page_y * vy) / length
}

///|
/// Start a line of a paragraph. A paragraph's first line starts it; a next
/// line goes on with the latest paragraph at its depth whose last line is
/// the one before it, as lines of other paragraphs may come between (line
/// numbers that layout adds after a column's lines). A float's or a
/// footnote's paragraphs are their own (`visit_detached`); a box's are in
/// one line.
fn Walker::start_line(self : Walker, index : Int32, rtl : Bool) -> Unit {
  let depth = self.open_lines.length()
  while self.pars.length() <= depth {
    self.pars.push([])
  }
  self.pars.truncate(depth + 1)
  let pars = self.pars[depth]
  let mut par = -1
  if index > 0 {
    for k = pars.length() - 1; k >= 0; k = k - 1 {
      if pars[k].1 == index - 1 {
        par = pars[k].0
        pars.remove(k) |> ignore
        break
      }
    }
  }
  if par < 0 {
    par = self.par_count
    self.par_count += 1
  }
  pars.push((par, index))
  let line = {
    par,
    id: self.line_count,
    index,
    rtl,
    anchor: depth > 0 && self.anchoring,
    // In a piece of an inline equation or a row of a display one: not
    // only in its element, whose start tag may come before a box's line
    // that it starts (a box of equations only).
    math: self.stack
    .iter()
    .any(entry => {
      entry.1.kind
      is Marked(EquationPiece(_) | EquationRow(_) | EquationPart(..))
    }),
  }
  self.line_count += 1
  self.open_lines.push(line)
  // Its own items may have their baselines on it.
  self.groups_outside.push(self.groups_in_line)
  self.groups_in_line = 0
  self.anchoring = true
}

///|
/// Close the block with the location.
fn Walker::close(self : Walker, loc : @library.Location) -> Unit {
  let mut index = -1
  for i = self.stack.length() - 1; i >= 0; i = i - 1 {
    match self.stack[i] {
      (Some(l), _) if l == loc => {
        index = i
        break
      }
      // The block was opened outside the detached group we are in: close
      // it when the group ends.
      (None, { kind: Detached(_), .. }) => {
        if self.deferred.last() is Some(deferred) {
          deferred.push(loc)
        }
        return
      }
      _ => ()
    }
  }
  // An end tag whose start is not open (it was in content that is not on
  // a page) is ignored, as upstream does.
  guard index >= 0 else { return }
  self.close_at(index)
}

///|
/// Close the open block at `index` of the stack.
fn Walker::close_at(self : Walker, index : Int32) -> Unit {
  // Close the blocks inside it too and reopen them after it.
  let inner = self.stack[index + 1:].to_owned()
  self.stack.truncate(index)
  for entry in inner {
    self.reopen(entry)
  }
}

///|
/// Resolve the detached blocks of a page into their logical parents.
///
/// - Content whose parent is on this page and holds nothing of its own (a
///   table cell, whose content is always placed this way, or the anchor of
///   a float) moves into the parent.
/// - Otherwise the detached block becomes a continuation of its parent
///   where it is placed: the rest of a broken cell on a later page, or a
///   footnote entry under its footnote.
///
/// `targets` are the parents that received content on this page.
fn Walker::attach(self : Walker, block : Block, targets : Array[Block]) -> Unit {
  let kept = []
  for child in block.children {
    match child {
      Sub({ kind: Detached(loc), children, .. } as detached) => {
        self.attach(detached, targets)
        match (self.on_page.get(loc), self.by_loc.get(loc)) {
          (Some(parent), _) if !parent.holds(detached) &&
            (
              !parent.has_leaves() ||
              targets.iter().any(t => physical_equal(t, parent))
            ) => {
            parent.children.append(children)
            parent.marks.append(detached.marks)
            targets.push(parent)
          }
          (_, Some(parent)) => {
            let continued = parent.continuation(detached.start)
            continued.children.append(children)
            continued.marks.append(detached.marks)
            kept.push(Child::Sub(continued))
          }
          _ => kept.push(child)
        }
      }
      Sub(sub) => {
        self.attach(sub, targets)
        kept.push(child)
      }
      Leaf(_) => kept.push(child)
    }
  }
  block.children.clear()
  block.children.append(kept)
}

///|
/// Turn the detached blocks whose parent appeared only on a later page into
/// continuations of that parent, where they are placed.
fn Walker::resolve_late(self : Walker, block : Block) -> Unit {
  for i, child in block.children {
    guard child is Sub(sub) else { continue }
    self.resolve_late(sub)
    if sub.kind is Detached(loc) && self.by_loc.get(loc) is Some(parent) {
      let continued = parent.continuation(sub.start)
      continued.children.append(sub.children)
      continued.marks.append(sub.marks)
      block.children[i] = Sub(continued)
    }
  }
}

///|
/// Whether `inner` is the block or inside it.
fn Block::holds(self : Block, inner : Block) -> Bool {
  physical_equal(self, inner) ||
  self.children.iter().any(child => child is Sub(sub) && sub.holds(inner))
}

///|
/// Whether the block or a block inside it holds a frame item.
fn Block::has_leaves(self : Block) -> Bool {
  self.children
  .iter()
  .any(child => {
    match child {
      Leaf(_) => true
      Sub(sub) => sub.has_leaves()
    }
  })
}

///|
/// Remove the continuations that stayed empty (a block whose end tag came
/// right after a page break or an overlapping end tag).
fn Block::prune(self : Block) -> Unit {
  let kept = self.children.filter(child => {
    match child {
      Sub(sub) => {
        sub.prune()
        !(sub.continued && sub.children.is_empty() && sub.marks.is_empty())
      }
      Leaf(_) => true
    }
  })
  self.children.clear()
  self.children.append(kept)
}

///|
/// The block kind of an element's start tag, or `None` if the element is
/// not a block of its own.
fn classify(elem : @library.Content, parent : BlockKind) -> BlockKind? {
  let styles = @library.StyleChain::empty()
  if @library.HideElem::of(elem) is Some(_) {
    Some(Artifact(Other))
  } else if @library.ArtifactElem::of(elem) is Some(artifact) {
    Some(
      Artifact(
        match artifact.kind(styles) {
          Header => Header
          Footer => Footer
          Watermark => Watermark
          Background => Background
          PageNumber => PageNumber
          LineNumber
          | PaginationOther
          | Layout
          | Redaction
          | Bates
          | Page
          | Other => Other
        },
      ),
    )
  } else if @library.RepeatElem::of(elem) is Some(_) {
    Some(Artifact(Repeat))
  } else if @library.PdfPdfMarkerTag::of(elem) is Some(tag) {
    match tag.kind() {
      OutlineBody => Some(Outline)
      Bibliography(_) => Some(List(Bibliography))
      BibEntry => Some(BibEntry)
      ListItemLabel => Some(ItemLabel)
      ListItemBody => Some(ItemBody)
      TermsItemLabel => Some(TermLabel)
      TermsItemBody => Some(TermBody)
      Label => None
    }
  } else if @library.LinkMarker::of(elem) is Some(_) {
    Some(Inline(Link))
  } else if @library.TitleElem::of(elem) is Some(_) {
    Some(DocTitle)
  } else if @library.OutlineEntry::of(elem) is Some(_) {
    Some(OutlineEntry)
  } else if @library.ListElem::of(elem) is Some(_) {
    Some(List(Bullet))
  } else if @library.EnumElem::of(elem) is Some(_) {
    Some(List(Numbered))
  } else if @library.TermsElem::of(elem) is Some(_) {
    Some(List(Terms))
  } else if @library.FigureElem::of(elem) is Some(_) {
    Some(Figure)
  } else if @library.FigureCaption::of(elem) is Some(_) {
    Some(Caption)
  } else if @library.ImageElem::of(elem) is Some(_) {
    Some(Image)
  } else if @library.EquationElem::of(elem) is Some(equation) {
    Some(Equation(equation.block(styles)))
  } else if @library.TableElem::of(elem) is Some(_) {
    Some(Table)
  } else if @library.TableCell::of(elem) is Some(cell) {
    Some(TableCell(cell.is_repeated(styles)))
  } else if @library.GridElem::of(elem) is Some(_) {
    Some(Grid)
  } else if @library.GridCell::of(elem) is Some(cell) {
    // Without a grid parent, a grid layouter is used internally.
    if parent is Grid {
      Some(GridCell(cell.is_repeated(styles)))
    } else {
      None
    }
  } else if @library.HeadingElem::of(elem) is Some(_) {
    Some(Heading)
  } else if @library.FootnoteElem::of(elem) is Some(_) {
    Some(Footnote)
  } else if @library.FootnoteEntry::of(elem) is Some(_) {
    Some(FootnoteEntry)
  } else if @library.QuoteElem::of(elem) is Some(quote) {
    Some(Quote(quote.block(styles)))
  } else if @library.RawElem::of(elem) is Some(raw) {
    Some(Code(raw.block(styles)))
  } else if @library.RawLine::of(elem) is Some(_) {
    if parent is Code(true) {
      Some(CodeLine)
    } else {
      None
    }
  } else if @library.PlaceElem::of(elem) is Some(_) {
    Some(Placed)
  } else if @library.ParElem::of(elem) is Some(_) {
    Some(Par)
  } else if @library.SubElem::of(elem) is Some(_) {
    Some(Inline(Sub))
  } else if @library.SuperElem::of(elem) is Some(_) {
    Some(Inline(Super))
  } else if @library.HighlightElem::of(elem) is Some(_) {
    Some(Inline(Highlight))
  } else if @library.UnderlineElem::of(elem) is Some(_) {
    Some(Inline(Underline))
  } else if @library.OverlineElem::of(elem) is Some(_) {
    Some(Inline(Overline))
  } else if @library.StrikeElem::of(elem) is Some(_) {
    Some(Inline(Strike))
  } else {
    None
  }
}

///|
/// The value of `<pdfpc>` metadata.
fn pdfpc_mark(elem : @library.Content) -> @library.Value? {
  guard elem.label() is Some(label) &&
    label.resolve() == "pdfpc" &&
    @library.MetadataElem::of(elem) is Some(metadata) else {
    return None
  }
  Some(metadata.value())
}
