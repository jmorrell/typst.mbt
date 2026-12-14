// Presentation features (plan §3.5): speaker notes, sections and
// subslides.
//
// Presentation packages (touying, polylux) write pdfpc metadata (`<pdfpc>`)
// on every page: the logical slide that the page shows, and the speaker
// notes. The pages of one logical slide are its subslides, one for each
// step of `#pause` or `#uncover`. They stay one slide each unless merging
// is asked for (`PptxOptions::new(merge_subslides=true)`); then a slide
// whose steps only add shapes or paragraphs where they will stay becomes
// one slide on which they appear on clicks.

///|
/// A section of the deck: a heading above the slides' titles.
priv struct SectionPlan {
  title : String
  /// The slide it starts at.
  start : Int32
}

///|
/// A shape, or a paragraph of its text, that appears on a click.
priv struct BuildPlan {
  /// The click, from 1.
  click : Int32
  /// The shape, by its index in the slide's shapes.
  shape : Int32
  /// The paragraph, when the shape's paragraphs appear on different clicks.
  paragraph : Int32?
}

///|
/// What a presentation package says about a page.
priv struct PageMarks {
  /// The logical slide the page shows.
  logical : Int64?
  /// Which of the logical slide's subslides the page is, from 0.
  overlay : Int64?
  /// The speaker notes, in the order they were written.
  notes : Array[String]
}

///|
/// The marks in a page's pdfpc metadata. Touying and polylux write
/// `(t: "LogicalSlide", v: n)` and `(t: "Overlay", v: k)` once per page,
/// and `(t: "Note", v: text)` for each note.
fn PageMarks::of(values : Array[@library.Value]) -> PageMarks {
  let mut logical = None
  let mut overlay = None
  let notes = []
  for value in values {
    guard value is Dict(dict) && entry(dict, "t") is Some(Str(kind)) else {
      continue
    }
    match (kind, entry(dict, "v")) {
      ("LogicalSlide", Some(Int(slide))) if logical is None =>
        logical = Some(slide)
      ("Overlay", Some(Int(step))) if overlay is None => overlay = Some(step)
      ("Note", Some(Str(note))) => notes.push(note)
      _ => ()
    }
  }
  { logical, overlay, notes, }
}

///|
/// Whether page `i` is a later subslide of the logical slide that page
/// `i - 1` shows. The logical slide is a counter that touying freezes on
/// some slides (a focus slide, an appendix), so a page that starts its
/// subslides over starts a slide too.
fn continues(marks : Array[PageMarks], i : Int32) -> Bool {
  guard i > 0 &&
    marks[i].logical is Some(_) &&
    marks[i].logical == marks[i - 1].logical else {
    return false
  }
  match (marks[i - 1].overlay, marks[i].overlay) {
    (Some(before), Some(step)) => step > before
    _ => true
  }
}

///|
fn entry(dict : @library.Dict, key : String) -> @library.Value? {
  guard dict.contains(key) else { None }
  try dict.get(key) catch {
    _ => None
  } noraise {
    value => Some(value)
  }
}

///|
/// The deck's slides from the pages' slides, one per page: their notes,
/// subslides merged if `merge`, the slide that shows each page, and the
/// sections.
fn present(
  pages : Array[PageModel],
  marks : Array[PageMarks],
  slides : Array[SlidePlan],
  merge : Bool,
) -> (Array[SlidePlan], Array[Int32], Array[SectionPlan]) {
  let deck = []
  let slide_of_page = []
  let mut start = 0
  while start < pages.length() {
    let mut end = start + 1
    if merge {
      // Only adjacent pages of the document: a selection of pages that
      // leaves a step out does not merge the steps around it.
      while end < pages.length() &&
            pages[end].index == pages[end - 1].index + 1 &&
            continues(marks, end) {
        end += 1
      }
    }
    let merged = if end - start > 1 {
      // A link to a page of the run goes to the slide it is merged into,
      // where it goes nowhere: `emit` drops it, and the steps are compared
      // without it. Links hold document pages; the run's pages are
      // adjacent ones.
      let first = pages[start].index
      let last = pages[end - 1].index
      let run = (link : LinkPlan) => {
        link is PageLink(page) && page >= first && page <= last
      }
      merge_subslides(
        slides[start:end].map(slide => {
          ..slide,
          shapes: slide.shapes.map(shape => shape.without_links(run)),
        }),
      )
    } else {
      None
    }
    match merged {
      Some(slide) => {
        // A note is on every subslide that it is visible on.
        let notes = []
        for mark in marks[start:end] {
          for note in mark.notes {
            if !notes.contains(note) {
              notes.push(note)
            }
          }
        }
        for _ in start..<end {
          slide_of_page.push(deck.length())
        }
        deck.push({ ..slide, notes: note_lines(notes), })
      }
      None =>
        for page in start..<end {
          slide_of_page.push(deck.length())
          deck.push({ ..slides[page], notes: note_lines(marks[page].notes), })
        }
    }
    start = end
  }
  (deck, slide_of_page, plan_sections(pages, marks, slide_of_page))
}

///|
/// The paragraphs of the notes: a note's lines, without white space at
/// their ends or blank lines around the note.
fn note_lines(notes : Array[String]) -> Array[String] {
  let lines = []
  for note in notes {
    let own = note.split("\n").map(line => line.trim_end().to_owned()).collect()
    while own.last() is Some("") {
      ignore(own.pop())
    }
    let first = own.search_by(line => line != "").unwrap_or(own.length())
    lines.append(own[first:].to_owned())
  }
  lines
}

// Sections.

///|
/// The deck's sections: headings of a level above the slides' titles. That
/// level is the outermost one, if some page has headings that are all
/// deeper: a slide with a title but no section heading, as most slides in a
/// talk with sections are. A section starts at the slide of its heading's
/// page; the slides before the first are PowerPoint's "Default Section".
/// The later subslides of a slide repeat its headings, if they show them,
/// and start no section.
fn plan_sections(
  pages : Array[PageModel],
  marks : Array[PageMarks],
  slide_of_page : Array[Int32],
) -> Array[SectionPlan] {
  let headings = pages.mapi((i, page) => {
    let found = []
    if !continues(marks, i) {
      page_headings(page.root, found)
    }
    found
  })
  let levels = headings.iter().flat_map(found => found.iter().map(h => h.0))
  guard levels.minimum() is Some(outer) else { return [] }
  let titled = headings
    .iter()
    .any(found => !found.is_empty() && found.iter().all(h => h.0 > outer))
  guard titled else { return [] }
  let sections : Array[SectionPlan] = []
  for page, found in headings {
    // Of several sections that start on one slide, the last has it.
    guard found.iter().filter(h => h.0 == outer).last() is Some((_, title)) else {
      continue
    }
    let start = slide_of_page[page]
    match sections.last() {
      Some(last) if last.start == start =>
        sections[sections.length() - 1] = { title, start, }
      _ => sections.push({ title, start, })
    }
  }
  if sections is [first, ..] && first.start > 0 {
    sections.insert(0, { title: "Default Section", start: 0, })
  }
  sections
}

///|
/// The headings in a block, drawn or hidden, with their levels; not those
/// in page furniture or a table, nor the rest of a heading that went on
/// from the page before.
fn page_headings(block : Block, out : Array[(Int64, String)]) -> Unit {
  for child in block.children {
    guard child is Sub(sub) &&
      !(sub.kind is (Artifact(_) | TableCell(_) | GridCell(_))) else {
      continue
    }
    if sub.kind is Heading &&
      !sub.continued &&
      sub.elem is Some(elem) &&
      @library.HeadingElem::of(elem) is Some(heading) {
      let title = squeezed(heading.body().plain_text())
      if title != "" {
        let level = heading.resolve_level(@library.StyleChain::empty())
        out.push((level.0, title))
      }
    }
    page_headings(sub, out)
  }
}

// Subslides.

///|
/// The subslides of a logical slide as one slide, or `None` if clicks
/// cannot show its steps.
///
/// The slide is its last step's. Each step must show what the step before
/// it showed, where it showed it, and more: whole shapes, or paragraphs
/// after a text's paragraphs. A shape that is there from the first step can
/// get its later paragraphs one click at a time; a shape that appears on a
/// click appears with all its text, since PowerPoint shows a shape's fill
/// before its first paragraph appears. Text that changes, moves or goes
/// away (`#only`, `#alternatives`, a cover that greys text out, a pause
/// within a paragraph) keeps the subslides apart.
fn merge_subslides(steps : ArrayView[SlidePlan]) -> SlidePlan? {
  let last = steps[steps.length() - 1]
  guard steps
    .iter()
    .all(step => {
      step.layout == last.layout && step.background == last.background
    }) else {
    return None
  }
  let shapes = last.shapes
  // How much of each of the last step's shapes a step shows: -1 for
  // nothing, otherwise its number of paragraphs.
  let shown : Array[Array[Int32]] = []
  for step in steps {
    let row = Array::make(shapes.length(), -1)
    // The step's shapes are the last step's in the same drawing order.
    let mut next = 0
    for shape in step.shapes {
      let mut matched = false
      for s in next..<shapes.length() {
        if shapes[s].covers(shape) is Some(count) {
          row[s] = count
          next = s + 1
          matched = true
          break
        }
      }
      guard matched else { return None }
    }
    if shown.last() is Some(before) {
      for s in 0..<shapes.length() {
        guard row[s] >= before[s] else { return None }
      }
    }
    shown.push(row)
  }
  let builds = []
  for s, shape in shapes {
    let count = shape.paragraph_count()
    guard shown[shown.length() - 1][s] == count else { return None }
    // The step that first shows the shape, and each of its paragraphs.
    let first = shown.search_by(row => row[s] >= 0).unwrap_or(0)
    let appears = Array::makei(count, i => {
      shown.search_by(row => row[s] > i).unwrap_or(0)
    })
    if appears.iter().all(step => step == first) {
      if first > 0 {
        builds.push({ click: first, shape: s, paragraph: None, })
      }
    } else if first == 0 {
      for i, step in appears {
        if step > 0 {
          builds.push({ click: step, shape: s, paragraph: Some(i), })
        }
      }
    } else {
      return None
    }
  }
  builds.sort_by((a, b) => {
    match a.click.compare(b.click) {
      0 =>
        match a.shape.compare(b.shape) {
          0 => a.paragraph.compare(b.paragraph)
          c => c
        }
      c => c
    }
  })
  Some({ ..last, builds, })
}

///|
/// The number of paragraphs of a shape's text.
fn ShapePlan::paragraph_count(self : ShapePlan) -> Int32 {
  match self {
    TextBox(text) => text.paragraphs.length()
    Geom({ text: Some(seat), .. }) => seat.text.paragraphs.length()
    Geom(_) | Picture(_) | Table(_) => 0
  }
}

///|
/// How many of the paragraphs of `self`, a shape of a later step, `part`
/// shows; `None` if `part` is not `self` as an earlier step shows it.
fn ShapePlan::covers(self : ShapePlan, part : ShapePlan) -> Int32? {
  match (self, part) {
    (TextBox(full), TextBox(part)) => full.covers(part)
    (Geom(full), Geom(part)) => {
      guard { ..full, order: 0, text: None, } ==
        { ..part, order: 0, text: None, } else {
        return None
      }
      match (full.text, part.text) {
        (_, None) => Some(0)
        (Some(whole), Some(seat)) => {
          // The text's box grows downwards as paragraphs appear.
          guard whole.left == seat.left &&
            whole.top == seat.top &&
            whole.right == seat.right else {
            return None
          }
          whole.text.covers(seat.text)
        }
        (None, Some(_)) => None
      }
    }
    (Picture(full), Picture(part)) =>
      if { ..full, order: 0, } == { ..part, order: 0, } {
        Some(0)
      } else {
        None
      }
    (Table(full), Table(part)) =>
      if full.unordered() == part.unordered() {
        Some(0)
      } else {
        None
      }
    _ => None
  }
}

///|
/// How many paragraphs `part` shows of `self`, a box of a later step: the
/// same box with fewer of its first paragraphs.
fn TextBoxPlan::covers(self : TextBoxPlan, part : TextBoxPlan) -> Int32? {
  let count = part.paragraphs.length()
  guard self.shell() == part.shell() && count <= self.paragraphs.length() else {
    return None
  }
  for i in 0..<count {
    guard self.linked(i) == part.linked(i) && self.places(part, i) else {
      return None
    }
  }
  Some(count)
}

///|
/// Whether paragraph `i` of `part` is where it is in `self`, a box of a
/// later step that may be wider: a box hugs a lone display equation, and
/// spans the column once text is under it. A paragraph keeps its aligned
/// edge, or its centre, and has at least its room; a justified or
/// right-to-left one keeps its box.
fn TextBoxPlan::places(
  self : TextBoxPlan,
  part : TextBoxPlan,
  i : Int32,
) -> Bool {
  // An EMU of rounding on each side.
  let tolerance = 2L
  let near = (a : Int64, b : Int64) => (a - b).abs() <= tolerance
  let paragraph = part.paragraphs[i]
  guard self.w >= part.w - tolerance else { return false }
  match paragraph.align {
    // A turned box grows about its centre, which moves.
    _ if paragraph.rtl || self.rotation != 0.0 =>
      near(self.x, part.x) && near(self.w, part.w)
    Justify => near(self.x, part.x) && near(self.w, part.w)
    Left => near(self.x, part.x)
    Right => near(self.x + self.w, part.x + part.w)
    Center => near(2L * self.x + self.w, 2L * part.x + part.w)
  }
}

///|
/// A box without its paragraphs, and without what depends on them or on
/// the place of its items in the page's drawing order.
fn TextBoxPlan::shell(self : TextBoxPlan) -> TextBoxPlan {
  {
    ..self.unordered(),
    // Where its paragraphs are is up to `places`.
    x: 0,
    w: 0,
    h: 0,
    text_bottom: 0,
    widest: 0.0,
    typst_wrapped: false,
    spare: (0L, 0L),
    filled: false,
    // Whether the box or its runs hold a link depends on all its text
    // (`lift_link`); `linked` compares runs with the box's link.
    link: None,
    paragraphs: [],
  }
}

///|
/// A paragraph of a box with the box's link on each run that shows text
/// and each equation, and no link on anything else, for comparing what a
/// click on it does.
fn TextBoxPlan::linked(self : TextBoxPlan, i : Int32) -> ParPlan {
  let paragraph = self.paragraphs[i]
  let own = (style : RunStyle) => {
    ..style,
    link: if style.link is None {
      self.link
    } else {
      style.link
    },
  }
  let pieces = paragraph.pieces.map(piece => {
    match piece {
      Run(text, style) if is_blank(text) => Run(text, { ..style, link: None, })
      Run(text, style) => Run(text, own(style))
      LineBreak(style) => LineBreak({ ..style, link: None, })
      Math(equation, style) => Math(equation, own(style))
    }
  })
  { ..paragraph, pieces, }
}

///|
/// The shape without the links that `drop` picks.
fn ShapePlan::without_links(
  self : ShapePlan,
  drop : (LinkPlan) -> Bool,
) -> ShapePlan {
  let keep = (link : LinkPlan?) => {
    if link is Some(l) && drop(l) {
      None
    } else {
      link
    }
  }
  let seat = (seat : Seat) => { ..seat, text: seat.text.without_links(drop), }
  match self {
    TextBox(text) => TextBox(text.without_links(drop))
    Geom(geom) =>
      Geom({ ..geom, link: keep(geom.link), text: geom.text.map(seat), })
    Picture(picture) => Picture({ ..picture, link: keep(picture.link), })
    Table(table) =>
      Table({
        ..table,
        cells: table.cells.map(cell => { ..cell, text: cell.text.map(seat), }),
      })
  }
}

///|
/// The box without the links that `drop` picks.
fn TextBoxPlan::without_links(
  self : TextBoxPlan,
  drop : (LinkPlan) -> Bool,
) -> TextBoxPlan {
  let keep = (style : RunStyle) => {
    if style.link is Some(l) && drop(l) {
      { ..style, link: None, }
    } else {
      style
    }
  }
  {
    ..self,
    link: if self.link is Some(l) && drop(l) {
      None
    } else {
      self.link
    },
    paragraphs: self.paragraphs.map(par => {
      ..par,
      pieces: par.pieces.map(piece => {
        match piece {
          Run(text, style) => Run(text, keep(style))
          LineBreak(style) => LineBreak(keep(style))
          Math(equation, style) => Math(equation, keep(style))
        }
      }),
    }),
  }
}

///|
/// A box without the place of its items in the page's drawing order.
fn TextBoxPlan::unordered(self : TextBoxPlan) -> TextBoxPlan {
  {
    ..self,
    drawn: { first: 0, last: 0, },
    surface: self.surface.map(_ => 0),
    // An index into the page's tables.
    cell: self.cell.map(_ => 0),
  }
}

///|
/// A table without the place of its items in the page's drawing order.
fn TablePlan::unordered(self : TablePlan) -> TablePlan {
  {
    ..self,
    order: 0,
    cells: self.cells.map(cell => {
      ..cell,
      text: cell.text.map(seat => { ..seat, text: seat.text.unordered(), }),
    }),
  }
}
