// The block tree: the structure the walker recovers from frames and tags
// (plan §3.1). It names every kind of block the export maps, including
// those whose emitters come in later phases; until then the plan stage
// degrades them (plan §0.1).

///|
/// A node of the block tree.
///
/// A block that continues on the next page (a paragraph, a list or a table
/// broken across pages) appears in the tree of each page, with the same
/// location; the later parts are continuations.
///
/// Inline blocks (`Inline`) are transparent: when formatting spans a
/// paragraph break, an `underline` block holds the paragraphs it spans.
priv struct Block {
  kind : BlockKind
  /// The element whose tags delimit the block; `None` for the page root and
  /// for detached content. Later stages read its fields through typed views
  /// (`@library.HeadingElem::of`).
  elem : @library.Content?
  /// Whether the block continues one on an earlier page or one that an
  /// overlapping end tag closed.
  continued : Bool
  /// The region the block's start tag is in. Layout puts it where the
  /// block's frame begins, even when the block draws nothing, so it shows
  /// which frame a cell's content went into. `None` for the root and for
  /// continuations, but for the rest of a broken cell, whose frame is laid
  /// out where the cell goes on its page.
  mut start : Region?
  /// Where the start tag is in its region: a table cell's top left corner.
  mut start_at : @library.Point
  /// The region the block's end tag is in, and where in it, if it was
  /// seen. An inline element's end tag is on the baseline of the line it
  /// ends in (`commit` in `inline/line.rs`); its start tag, at the start of
  /// a line, is on the line before.
  mut end : (Region, @library.Point)?
  children : Array[Child]
  /// The room that layout marks in the block, with its size: what it hid
  /// (`@library.Mark::Hidden`) and the pieces of an inline equation
  /// (`@library.Mark::InlineEquation`). It draws nothing, so it is no
  /// child.
  marks : Array[Placed]
}

///|
priv enum Child {
  Sub(Block)
  /// A text, shape, image or link frame item.
  Leaf(Placed)
}

///|
/// A frame item and where it is.
priv struct Placed {
  item : @library.FrameItem
  /// The item's position in the frame of its region.
  pos : @library.Point
  region : Region
  /// The item's place in the page's drawing order: items drawn later are
  /// on top.
  order : Int32
}

///|
/// The frame an item is directly in: the page's frame or a group's.
///
/// Line frames are usually inlined into the frame around them, so the region
/// of a line of text is the nearest frame that was not: a block, a box, a
/// cell, a transformed group or the page.
priv struct Region {
  /// The region's coordinates to the page's.
  ts : @library.Transform
  size : @library.Size
  /// Whether the region is the page itself, whose margins the frames do not
  /// record.
  page : Bool
  /// Whether the frame has a size of its own: a block's, a box's or the
  /// page's. Layout inlines only soft frames (lines, cell contents) into the
  /// frame around them, and only when they are small, so a soft frame says
  /// nothing reliable about the text's column.
  hard : Bool
  /// Whether the group transforms its frame: turns or scales it (`move`
  /// shifts a frame's items instead, `translate_visual`).
  turned : Bool
  /// The outline the group clips its frame to, in the region's
  /// coordinates.
  clip : @library.Curve?
  /// The region the group is in; `None` for the page.
  parent : Region?
}

///|
/// The nearest frame around the region's items that layout kept for what it
/// is: a hard frame, a turned group or the page.
fn Region::frame(self : Region) -> Region {
  let mut region = self
  while !(region.page || region.hard || region.turned) &&
        region.parent is Some(parent) {
    region = parent
  }
  region
}

///|
/// The smallest region that holds both regions.
fn Region::common(self : Region, other : Region) -> Region {
  let mut region = self
  while !other.within(region) && region.parent is Some(parent) {
    region = parent
  }
  region
}

///|
/// Whether a group transforms the region's items from where items in
/// `other` are: a group that turns or scales its frame below the regions'
/// common one, on either side. (`move` shifts a frame's items without a
/// group, `translate_visual`.)
fn Region::moved_from(self : Region, other : Region) -> Bool {
  let common = self.common(other)
  let turned = (from : Region) => {
    let mut region = from
    while !physical_equal(region, common) {
      if region.turned {
        return true
      }
      guard region.parent is Some(parent) else { return false }
      region = parent
    }
    false
  }
  turned(self) || turned(other)
}

///|
/// Whether a region is `other` or inside it.
fn Region::within(self : Region, other : Region) -> Bool {
  let mut region = Some(self)
  while region is Some(r) {
    if physical_equal(r, other) {
      return true
    }
    region = r.parent
  }
  false
}

///|
priv enum BlockKind {
  /// The page.
  Root
  /// Content placed here whose logical parent is elsewhere: a float, a
  /// footnote entry or the rest of a table cell broken across pages, with
  /// the location of that parent. The walker resolves it into the parent
  /// when it can (see `Walker::attach`).
  Detached(@library.Location)
  /// Content that is not part of the document's text: headers, footers,
  /// page numbers, hidden content.
  Artifact(ArtifactKind)
  /// The document title (`title()`).
  DocTitle
  Heading
  Par
  List(ListKind)
  /// The marker or number of a list or enum item.
  ItemLabel
  /// The body of a list or enum item.
  ItemBody
  /// The term of a terms item.
  TermLabel
  /// The description of a terms item, including its term.
  TermBody
  BibEntry
  Outline
  OutlineEntry
  Figure
  Caption
  Image
  /// An equation; `true` if it is a block.
  Equation(Bool)
  /// What layout marks (`@library.Mark::Start`): an equation's number, or
  /// the part of a broken equation that a region holds.
  Marked(@library.MarkKind)
  Table
  /// A table cell; `true` for a repeated header or footer cell, which a
  /// slide shows again.
  TableCell(Bool)
  Grid
  /// A grid cell; `true` for a repeated header or footer cell.
  GridCell(Bool)
  /// A quote; `true` if it is a block.
  Quote(Bool)
  /// Raw text; `true` if it is a block.
  Code(Bool)
  CodeLine
  /// A footnote reference in the text.
  Footnote
  FootnoteEntry
  /// Content placed with `place`, floating or not: it is positioned on
  /// its own.
  Placed
  /// Inline formatting and links. Their visible effect is in the text
  /// items; the export needs them to tell decorations from shapes and to
  /// put links on runs.
  Inline(InlineKind)
}

///|
priv enum ArtifactKind {
  Header
  Footer
  Watermark
  /// The page's `background` (or `foreground`, when tagged).
  Background
  PageNumber
  /// Line numbers, repeated content, content hidden with `hide` and other
  /// artifacts.
  Other
}

///|
priv enum ListKind {
  Bullet
  Numbered
  Terms
  Bibliography
}

///|
///
/// Strong and emphasized text are not blocks: their effect is the face of
/// the text.
priv enum InlineKind {
  Underline
  Overline
  Strike
  Highlight
  Sub
  Super
  Link
}

///|
fn Block::new(kind : BlockKind, elem : @library.Content?) -> Block {
  {
    kind,
    elem,
    continued: false,
    start: None,
    start_at: @library.Point::zero(),
    end: None,
    children: [],
    marks: [],
  }
}

///|
/// The span of the block's element, or detached.
fn Block::span(self : Block) -> @syntax.Span {
  match self.elem {
    Some(elem) => elem.span()
    None => @syntax.Span::detached()
  }
}

///|
/// The numbers in an equation (`@library.MarkKind::EquationNumber`), which
/// are not part of it: what they draw is drawn as outside it.
fn Block::numbers(self : Block) -> Array[Block] {
  let out = []
  fn go(block : Block) {
    for child in block.children {
      match child {
        Sub({ kind: Marked(EquationNumber), .. } as number) => out.push(number)
        Sub(sub) => go(sub)
        Leaf(_) => ()
      }
    }
  }

  go(self)
  out
}

///|
/// An empty copy of the block, for its continuation on another page or
/// after an overlapping tag closed it. `start`: where layout put the rest of
/// it, a broken cell's frame on the next page.
fn Block::continuation(self : Block, start : Region?) -> Block {
  {
    kind: self.kind,
    elem: self.elem,
    continued: true,
    start,
    start_at: @library.Point::zero(),
    end: None,
    children: [],
    marks: [],
  }
}
