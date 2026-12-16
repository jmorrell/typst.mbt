# PPTX export backend: plan

Status: revision 5; phase 0 released as `pptx@0.2.0`.

- Revision 3 rewrote the plan for native, editable output.
- Revision 4 adds the verified findings of a second Gemini 4 Neon (High)
  review through `agy`, and records what phase 0 delivered in office.mbt.
- Revision 5 fixes the delivery order (MVP first) and the foundation rules
  in §0.1.

## 0. Goal and principles

The exported deck should look like a person built it in PowerPoint:

- Text sits in real text boxes and placeholders as paragraphs that wrap.
- Slide titles go in the title placeholder.
- Lists use real bullets and numbering with indent levels.
- Tables are real tables.
- Shapes are preset shapes where possible.
- Equations are PowerPoint equations.
- Links are hyperlinks on text runs.
- Speaker notes are notes.

Rules:

1. **No rasterising or outlining as a fallback.** The only pictures are images
   the author put in the document (`image(...)`). If something has no native
   equivalent (clipping, tiling, conic gradients, skew), use the closest
   native construct and emit a warning. Never draw it as a picture.
2. **Structure first, then position.** Recover the document's structure from
   the frames plus their introspection `Tag`s. Use the laid-out frames only to
   place and size what PowerPoint draws.
3. **Editability beats pixel fidelity.** PowerPoint re-wraps and re-shapes the
   text. We use the same fonts, sizes and line spacing so the result stays
   close, but exact glyph positions are not a goal.

### 0.1 Delivery: MVP first, on a foundation sized for the full scope

Ship the MVP (phases 1–6 and the core of V) first. Build its foundation so
that phases 7–9 only add code and do not reshape what is already there:

1. **Three stages with plain data between them.**
   - `walk`: frames and tags → block tree.
   - `plan`: block tree → slide model (placeholders, boxes, positions, ids).
   - `emit`: slide model → office.mbt calls.

   The block tree and slide model are our own types, with no office.mbt types
   in them. Changes to the office.mbt API then touch only `emit`. Each stage
   has its own snapshot tests.
2. **A complete block vocabulary from day one.** The walker recognises every
   block kind in §3: `Table`, `Equation`, `Code` and subslides included.
   Until a later phase adds a dedicated emitter, `plan` degrades the block to
   native, editable content and emits a spanned warning:
   - a table becomes positioned text boxes;
   - an equation becomes a text run of its source text;
   - code becomes a monospace text box.

   A later phase then replaces that degradation without touching `walk`.
3. **Options are non-breaking to extend.** `PptxOptions` is a `pub` struct
   (not `pub(all)`) built by `PptxOptions::new(...)` with labelled optional
   arguments. Later options (`merge_subslides`, font-weight policy) add
   arguments, so existing callers keep compiling.
4. **Every degradation is a spanned warning.** `strict` turns warnings into
   errors, so a user can find out exactly what is not native.
5. **Deterministic output.** Shape ids, names, media part names and
   relationship ids depend only on the document, so the same input gives the
   same bytes. That makes golden tests and caching possible.
6. **Verification grows with the code.** The block-tree snapshots, the
   content oracle (§6.3) and the schema gate (§6.5) start in phase 1 and grow
   with every phase. They are not a separate phase at the end.

## 1. Difficulty

| Scope | Effort (engineer-days) | Difficulty |
| --- | --- | --- |
| **MVP:** structure walker, text boxes and paragraphs, titles, lists, shapes, author images, links, metadata, core verification | 25–36 | High |
| **Full:** MVP plus tables, equations (OMML), code blocks, notes, sections, subslide merging, full verification | 53–81 | Very high |

Revision 3 estimated 15–20 and 35–55 days. The review found those 35–50%
too low, for these reasons:

- **Tags cover less than assumed (§3.1).**
  - Shapes and containers emit no tags.
  - List items are marked by PDF marker tags, not item tags.
  - `ParElem` is missing in single-paragraph containers.
  - Tags carry no style chain.
- **Floats, footnotes and broken table cells.** Their content sits away from
  their tags, under `FrameParent`. Tags also nest out of order.
- **Text-box geometry (§3.2).** Paragraph width can't be read from frames, and
  PowerPoint places the first line differently from Typst.
- **Equations (§3.4).** They need a direct Typst-math-to-OMML converter,
  because the HTML backend's MathML can't be reused.
- **Touying (§3.3).** Titles are hidden headings with the visible title in
  the page header, and `#pause` often splits a paragraph.

Phase 0 (office.mbt) took about the estimated time and is done apart from the
release (§2.1).

## 2. Dependency and upstream work

Depend on `moonbitlang/pptx` (it pulls in `moonbitlang/ooxml` and
`Milky2018/xml`). The dependency graph doesn't overlap ours, and the library
packages build for wasm. Run `scripts/ci/package_smoke.sh` on native and wasm
as soon as the dependency is added. `ooxml/opc` uses the experimental
`core/archive/zip`.

### 2.1 Phase 0: office.mbt changes, to be released as `pptx@0.2.0`

The work is on office.mbt branch `claude/pptx-editable-export-apis`, with a
CHANGELOG entry. It includes API breaks, so the release is the minor version
0.2.0, not 0.1.6. pagelayout and office-lib already build against the
changes.

| Need | API now available |
| --- | --- |
| Text-box insets, wrap, anchor, autofit, rotation, vertical text | `BodyProperties::with_insets`/`with_wrap`/`with_anchor`/`with_auto_fit`/`with_rotation`/`with_vertical_text`, `TextBody::with_body_properties` |
| Text boxes that PowerPoint treats as text boxes | `AutoShape::textbox` writes `txBox="1"`; `AutoShape::is_text_box` |
| Translucent colours | `Color::with_alpha`, `Color::with_transform` |
| Radial gradients | `PathRect`/`PathCircle`/`PathShape` with `FillRect?` (`a:fillToRect`) |
| Dashed strokes | `DashStyle::DashCustom(Array[DashStop])` (`a:custDash`) |
| Bullets that look hand-made | `ParagraphProperties.bullet_color`/`bullet_size`/`bullet_font` (`TextFont`), written in schema order |
| Equations | `ParagraphContent::MathContent(MathZone)`: OMML in `a14:m` inside `mc:AlternateContent`, with fallback runs; `Shape::math_choice` reads them back |
| Images without O(K·M) cost | `Presentation::embed_image_mut`/`embed_svg_image_mut`: de-duplicated media and relationships; the caller adds the `Picture` |
| Document fonts as theme fonts | `Presentation::set_theme_fonts_mut`, `FontCollection::of_typefaces` |
| Shared page background | `Presentation::set_master_background_mut`/`master_background` |
| Notes | `Presentation::set_notes_paragraphs_mut`; `set_notes_mut` writes one paragraph per line |
| Verification of links | `Presentation::hyperlink_target`, `Shape::click_rid`; table-cell links are now resolved |

Fixes found on the way:

- Theme round trips wrote `a:fmtScheme` outside `a:themeElements`, which made
  PowerPoint offer a repair.
- Replayed XML rebound `mc`/`a14`/`p14` as `extN`, which broke
  `mc:Choice Requires`.
- `mc:AlternateContent` shapes moved out of the shape tree on re-write.

Each fix has a regression test. A demo deck that uses every new API passes
the OpenXML SDK validator (`pptx/sdk_validity`).

Not done, and not needed for the MVP:

- **Forward slide links.** `update_slide_mut` resolves a slide link only if
  the target slide exists. The exporter creates all slides first (§3.5).
- **`notes_slides()` order.** It returns notes in package order, not slide
  order. Verification maps notes through the slide relationships.
- **Missing setters.** `TableCellProperties` has no `anchor_ctr`,
  `vertical_text` or diagonal-border setters.
- **Placeholder geometry.** `TitleOnly`/`TitleSlide` layouts use 4:3
  placeholder geometry and have no name. The exporter positions title
  placeholders itself and sets their formatting in full (§3.3), but
  "Reset slide" moves a title to the layout's place. Follow-up: named
  layouts whose title placeholder takes the deck's title position and
  style.
- **Shape locks.** A placeholder's `p:cNvSpPr` cannot carry `a:spLocks`
  without the `ooxml/xml` module; PowerPoint's own titles have
  `noGrp="1"`. Follow-up: a placeholder builder with locks.
- **Right margin.** Paragraph properties have no `marR`.
- **Fonts.** Font embedding is unsupported, so decks rely on fonts installed
  where they are opened. A typeface a run names carries substitution
  hints (see run properties), so a missing one may be replaced by a
  similar font; theme fonts carry none (`FontCollection` has typefaces
  only).

## 3. Architecture

```
pptx/
  lib.mbt          pub fn pptx(document, options) -> Warned[Result[Bytes, Array[SourceDiagnostic]]]
  walk.mbt         frame + Tag walker -> per-page block tree (§3.1)
  blocks.mbt       Block types: Title, Par, List, Table, Figure/Image, Equation, Code, Shape, Artifact
  geometry.mbt     classify untagged shapes: rect, roundRect + adjust, ellipse, line, other
  text.mbt         text items -> paragraphs, with their formatting (§3.2)
  lines.mbt        paragraphs -> lines in drawing and reading order
  paragraph.mbt    lines -> columns, alignment, breaks; paragraphs -> boxes
  decorations.mbt  underline/strike/highlight shapes -> run properties
  font.mbt         font instances -> PowerPoint face names and metrics
  warnings.mbt     deduplicated warnings with spans
  emit.mbt         plans -> DrawingML
  title.mbt        heading / touying title -> title placeholder
  list.mbt         list/enum/terms -> bullets / autonum / levels
  table.mbt        table/grid -> a:tbl
  shape.mbt        classified shapes -> prstGeom or custGeom, text-in-shape
  paint.mbt        Paint/Stroke -> fill/ln (sRGB via to_rgb, gradient stop bisection)
  image.mbt        author images -> pictures: placement, EXIF turn, clip-as-crop
  media.mbt        image bytes PowerPoint reads (PNG/JPEG/GIF, SVG + PNG fallback)
  math.mbt         equation -> OMML (§3.4)
  link.mbt         Url / Position / Location -> run, shape or picture hyperlink
  present.mbt      speaker notes, subslides -> animations, sections
  assemble.mbt     slide creation, shape ids, media dedup, link resolution
```

### 3.1 Recovering structure

Walk each page's frames in order and keep the open elements from
`Tag::Start`/`Tag::End`, along with the transform and the enclosing frame.
Put each frame item into the innermost block that collects it.

The tags don't cover everything, so the walker needs more than a stack:

- **Shapes and containers emit no tags.**
  - `rect`, `ellipse`, `circle`, `line`, `polygon`, `curve`, `box`, `block`,
    `align`, `pad`, `stack` and `columns` have no tag capability.
  - Rounded rects, ellipses and polygons all become `Geometry::Curve`. So do
    table borders, underlines and fraction bars.
  - `geometry.mbt` therefore classifies shapes from their outline, sampled
    along each piece: an outline whose every point is on the shape and
    whose length goes around it once is
    - an ellipse (a circle is an ellipse, not a square with round corners);
    - a rectangle, or a rounded rectangle whose quarter arcs give `avLst`;
    - a line, for a single straight piece;
    - and anything else becomes `custGeom`.
  - A filled or stroked shape that holds exactly one text box becomes a
    shape with a text body. That match uses geometry, not tags (§3.4).
- **List items.** `list_like_grouping` detaches the item tags. Item
  boundaries come from the `PdfMarkerTag` `ListItemLabel`/`ListItemBody`
  (and `TermsItemLabel`/`TermsItemBody`) markers. Nesting depth comes from
  how the markers nest.
- **Paragraphs.** `ParElem` is left out in headings, tight list items,
  single-paragraph cells and single-paragraph boxes. Text inside a block tag
  with no `Par` still forms a paragraph.
- **No styles in tags.** Tags carry the element's own fields only: no list
  depth, alignment, direction, spacing or resolved lengths. Read those from
  the frames (x offsets, line positions) instead.
- **Tables.** `table.header`/`table.footer` emit no tags. Each cell's tag
  carries the resolved cell (column, row, spans, inset, alignment, kind);
  place rowspan cells by grid position, not frame order. Repeated header
  and footer cells (`is_repeated`) are the table's rows again on a later
  page (§3.4).
- **Out-of-order tags.** `Start A, Start B, End A, End B` happens with
  paragraph breaks inside styled spans and with regex show rules. Close tags
  by location, not by popping the stack.
- **Detached content.** Floats, footnote entries and page-broken cells put
  their content in `GroupItem`s with a `FrameParent` elsewhere on the page,
  or on a later page. Attach it to its parent by location. Broken cells
  suspend and resume their open tags (see `unfinished_stacks` in
  `pdf/tags_build.mbt`).
- **Artifacts.** Header, footer and background are wrapped in
  `ArtifactElem`, but `page.foreground` is not. Detect it by its place in the
  page frame.

`pdf/tags_build.mbt`, `tags_groups.mbt` and `tags_table.mbt` already solve
the last four points. Measure first: if their first pass can be called
without PDF-specific state, reuse it (saving about 5–8 days). Otherwise copy
its approach and keep PDF untouched.

### 3.2 Text boxes

Implemented in four steps, each in its own file:
- `text.mbt` collects each paragraph's text items, with what the formatting
  around them adds.
- `lines.mbt` splits them into lines in drawing and reading order.
- `paragraph.mbt` reads columns, alignment, spacing and breaks from the
  lines and stacks paragraphs into boxes.
- `emit.mbt` writes the DrawingML.

`font.mbt` names faces and `decorations.mbt` recognises decoration shapes.
Snapshot tests are in `text_wbtest.mbt`; `export_test.mbt` checks the written
XML.

- **Units and boxes.**
  - Text is collected per paragraph-like block: `Par`, heading, title, list
    and term labels, code lines, outline and bibliography entries.
  - Text outside such blocks forms a loose unit. The unit goes on while its
    items stay inside the smallest frame holding its text so far, or hold
    that frame and go on its last line: an inline box is inside that frame,
    and text after a box that starts the unit goes on out of it; another
    block is not. Frames are compared by the nearest hard frame, turned
    group or page (`Region::frame`). Layout inlines only soft
    frames (lines, cell contents), and only small ones, so soft frames come
    and go with the number of items and must not split a unit.
  - Inline elements are transparent: underline, links, sub/super, inline
    code, inline equations, inline quotes and footnote markers.
  - The rest of a paragraph split by an overlapping end tag (formatting
    across a paragraph break) goes back into that paragraph.
  - A shape or image separates paragraphs. A display equation is a
    paragraph of its own (§3.4); a list item's label before it stays a
    paragraph of its own, as before a figure.
  - Consecutive paragraphs share a box when they are in the same container,
    the same column and at the same angle, neither is a heading, and the
    space between them is at most two line spacings (and within
    DrawingML's 1584pt `spcBef`): paragraphs set apart by `v(1fr)` keep
    their places when the first is edited. A heading or title gets its own
    box.
  - Text turned or scaled unlike its paragraph (an inline `rotate`) gets a
    box of its own; `place` content is a block (`Placed`) of its own.
    Placed on a canvas in a paragraph (a fletcher, CeTZ or quill diagram
    in a line: an inline box that draws shapes besides its own fill and
    stroke, also set out of it, its text's decorations, a highlight's fill,
    and shapes in its labels' lines; not in a heading, whose canvas is its
    title's, nor in a document title), its text is
    the paragraph's, but on a line with text placed apart from it in the
    same frame, or with the paragraph's text, where the canvas is taller
    than the text of its line of layout (1.25 em, as large as on the
    slide), only on a baseline of the line (or,
    but in a node or a gate, the box drawn around a label's start, a
    quarter em off every label's of the line: sizes centred on a row, not
    labels along a slope), and in no paragraph with a line of the same
    line of layout's (of the deepest paragraph they share) that shares no
    placed content with its own: each label is a box of its own where
    it is placed, a badge in a node with the node's text. Text after a
    tall canvas whose labels are all its line has goes on with the
    paragraph.
    In a canvas no taller than the line's text (a badge in a heading,
    badges side by side, a custom list number) it is as text raised or
    lowered is, and so is text placed in a box that draws nothing else (a
    badge of two sizes, a section label over a title) and the box's own
    text beside a canvas's labels; content placed as a whole is not
    placed text of its paragraphs.
- **Lines.**
  - Items are sorted left to right, keeping an equation's pieces together:
    layout keeps a run against the paragraph's direction in reading order.
  - Layout marks each line of a paragraph with its index (`Line`), and an
    item is on the line it marks (`par_line`): raised and lowered text,
    boxes and an equation's pieces stay on their line. Of the lines of
    paragraphs laid out in a line, those where its items have their
    baselines are on it (an inline box's first line, a math text's); the
    others (a box's next lines and paragraphs, a stack's) are placed by
    geometry. The walker tells them from the frames (`MarkedLine::anchor`):
    a box's baseline is its first line's unless its frame has none. The
    line's baseline is layout's (the mark's, `laid_baseline`) where all
    its items are on paragraph lines and some of its text rests on it;
    text all raised (a badge's) is on its own. Where an item's text is,
    unless a script, comes from layout: its own paragraph line's baseline
    (an inline box's) and its text's baseline shift (the `Shift` mark), or
    an equation's piece's baseline (`Item::lift`), never from where
    shaping puts a mark. Text raised or lowered from the line is set on it
    with a warning: DrawingML's baseline offset makes a run a superscript
    or subscript, smaller (`shifted`). A
    paragraph flowing into the next column starts a box there
    (`split_at_leaps`: a paragraph's lines go down). A
    list item's label, a paragraph of its own, and a display equation's
    rows, which are on no paragraph line, are told by their place: an item starts a new line
    when it is a line down (0.9em), or left of the line's end and lower by
    0.3em; an equation's pieces stay together unless layout broke the
    equation there.
  - Reading order is layout's. A line's items are drawn in logical order
    (`commit` sorts them so), so the items of one paragraph's lines are
    read in the order drawn, but texts laid out right to left, whose
    glyphs and items are drawn from the right: texts drawn one after
    another that layout reordered go by where their text starts in their
    paragraph's (`Mark::BidiLevel`), as do the pieces of one text that a
    line's end splits (its trailing whitespace at the paragraph's level,
    rule L1). So spacing, negative or an indent, hidden text and an accent
    past its letter change nothing. A box with one paragraph is read where
    it is in the line, its paragraph so in turn; paragraphs side by side
    (a stack's children, in a box or not) are read as drawn, each as one
    item in the direction its text reads in: that undoes Unicode's rule
    L2 from each item's direction. Each is then read in its own order. An
    equation shown as text reads as `linear_stacks` set its parts in a
    row (`p̂/q`). An item's
    direction is its level's (a bracket at the edge of a span in another
    direction, `#text(lang: "ar")[(سلام)]` in English, reads with the span,
    and a number in Arabic text in English, at level 2, left to right);
    of text no paragraph has, from its glyphs, whose clusters run backwards
    in right-to-left text, or its first strong character, a neutral taking
    its neighbours' direction when those agree (N1), otherwise the
    paragraph's. Items next to each other in reading order have a space
    for the gap between them where they are next to each other on the
    line, an equation's items and a paragraph's in the deepest one two
    items share (a box's, a stack child's, also in a box) each as one
    object and items that show nothing (a ligature's or a diacritic's
    empty mark) as none; an image's room is a gap only between such
    neighbours too:
    `3#h(0.3em)km` in Arabic reads `3 km`, `Windows#h(0.3em)11`
    reads `Windows 11`, `$1/2$#h(0.5em)$3/4$` keeps its space in Arabic,
    and `2$pi$` reads `2π`. Where they are not next to each other (digits
    of two styles in Arabic text that the bidi algorithm reversed around
    `h` between them, `12#h(0.3em)#strong[3]4`), the space is lost.
  - PowerPoint 16 has no embeddings, and a run's language decides how it
    reads it (found in PowerPoint renders; `settle_order`): a run of
    letters or digits in a right-to-left language is one unit, set right
    to left inside, of the direction of its first letter outside, which
    the digits after it do not see; a space or punctuation beside it is of
    its own run's language's direction; spaces and punctuation of a run in
    a right-to-left language are right to left; other characters read as
    the bidi algorithm has them. So a run that layout set left to right in
    a right-to-left language takes an English language (`run_lang`), in a
    right-to-left paragraph, or at the paragraph's level in a
    left-to-right one: else `Windows #text(fill: red)[11]` in Arabic reads
    `11 Windows`. A space or gap that layout reads right to left keeps the
    right-to-left language, as a unit of its own, or PowerPoint would set
    it with the English word before it (`5 USD و` would read `5 USDو`).
  - Layout reads an inline box (and an equation) as one neutral
    character; PowerPoint reads the box's text and sets OMML left to
    right. After a line's text is set, it is read as PowerPoint would,
    and a mark (LRM or RLM) goes where it brings the most of the line's
    items (by their letters and digits; punctuation looks the same
    mirrored, and an item's own letters and digits) to Typst's order, as
    long as one does, in a run in no right-to-left language (where it
    would be a unit of its own): two English buttons in Arabic, `#box[Build 42]#h(0.5em)#box[Passed]`,
    would else read as one left-to-right run; so would numbers in boxes
    and words that hidden text parts. Boxes inside a span read against
    the line cannot always be set so (a `stack(dir: rtl)` of English and
    numbers in Arabic), nor can Latin words in Arabic quoted in a
    left-to-right paragraph (`Price: #text(lang: "ar")[السعر 3 USD]`),
    nor numbers in boxes joined by a colon in Arabic, nor numbers in
    boxes after an English word in Arabic (a mark does not keep that
    word's direction from them in PowerPoint), nor Arabic-Indic digits
    before an English word in an English span, nor lines that PowerPoint
    wraps elsewhere than Typst (Arabic in a narrow English list item, a
    date in Arabic quoted in English).
    The paragraph's direction is the one
    layout set it in (`Mark::Line`): its language's or `text(dir:)`,
    whatever words in other directions it quotes (an English list item
    ending in Arabic keeps its bullet on the left), of the deepest
    paragraph whose lines hold all its text but a list label's (boxes in a
    line are paragraphs of their own); each paragraph split off has its
    own. A list item is on its label's side, as Typst places labels by
    their list's direction (an item of inline code in an Arabic list, or a
    marker of code, has its bullet on the right; an item that is all
    `text(lang: "ar")` in an English list has its bullet on the left and
    its text right-aligned): right to left where the labels are right of
    the rest. A label reads in its own paragraph's direction (an automatic
    number in an Arabic list of code). PowerPoint sets what is at the ends
    of text read in another direction than its paragraph's (punctuation,
    brackets) by the paragraph's, so each span of lines read in another
    direction is marked with its own at its ends (U+200E or U+200F, runs
    of their own with no link, tracking or decoration, the closing one in
    the style of the text it closes): `` `--help` `` in an Arabic list, an
    Arabic sentence ending in a full stop in an English one. A span goes
    across the lines PowerPoint wraps itself and ends before a forced
    break, after the hyphen that the break shows, and before the spaces
    (and an image's room) that end it, which are the paragraph's: set on
    one line with what follows, PowerPoint would read them in the span's
    direction and move them. A display equation is
    not marked, and a box whose text is all one link stays a link. Marks
    fix only the ends: PowerPoint 16.115 has no embeddings (it shows LRE,
    RLE and PDF as glyphs), so a list item with letters read against its
    own paragraph's direction (`Hello مرحبا everyone!` or `2026: مرحبا`
    in English in an Arabic list) is in that direction, its label on the
    other side then. That is the deepest paragraph that holds all the
    text of a line of it, as the line reads in: its own or a box's that
    holds all of it, not one around its list (a box of a list in a line)
    nor a box among its words (a code pill); a space beside a box (an
    image after it) has no direction, and an equation PowerPoint shows
    needs none (one shown as text has its letters). A space beside a box
    that a line reads in, outside the box, keeps its place in its own
    paragraph where it ends the line (PowerPoint wraps there), else is set
    on the side it is drawn on (after a shape before the box). Where lines
    need both directions, the list stays on its labels' side. A text
    marker whose own paragraph is in another direction than its
    paragraph's (`text(lang: "en")[Tip:]` in an Arabic list) is marked at
    its ends; one in the list's is not, whatever the language of its words
    (`[#text(lang: "en")[Tip]:]`, whose colon is Arabic). A box whose
    text is all one link is linked as a whole only if its equations are
    in that link too. The
    items of a list level share one indent only where their text starts
    at one margin (within 0.5pt) from one side: an item whose text Typst
    right-aligns keeps its own. Where there is none (text on no line, a display equation's, or
    paragraphs that share a PowerPoint paragraph), it is the direction of
    the language of most of the text outside code; each line still reads
    in its own paragraph's direction.
  - Line spacing is the most common gap between adjacent baselines.
    Typst puts the leading between the lines' extents: the next line's
    top edge (the cap height of its largest text, `top_edge`) and what an
    inline equation's room reaches beyond its line's text edges, which
    layout has already trimmed by the 0.7 of the leading it lets the
    equation reach into (`equation_growth`). The leading is the least
    gap less those; what a gap has beyond it holds empty lines, each a
    leading and a top edge at the size of the line above or below (within
    5%), so a tall matrix or larger text is no empty line. Where the
    lines are of one paragraph, layout tells (`Line::gap`): its line
    marks sit at each line's corners and give an empty line's text size,
    so the indices count the empty lines (`marked_span`), the extents give
    the leading (`marked_leading`), and the empty lines are at the size
    of the first in the gap (one size a gap). A line between that draws
    no text (an image's) parts the paragraph. Elsewhere a paragraph of two
    lines takes Typst's default leading. Before empty lines, the break
    ending a line is at the size of its largest text and an empty line's
    at the size it is set at (`set_lines`); elsewhere a break is at the
    size of the text before it.
  - A one-line paragraph whose items are more than 1em apart (a footer's
    `h(1fr)`) is split into pieces with hugging boxes, so each part stays
    in place.
  - A paragraph is split where consecutive baselines are more than three
    single line spacings apart (`leap_lines`): loose text in a stack or
    around `v(1fr)`. Double spacing is about two. One paragraph would need
    a line spacing as tall as the gap, putting its box's top far above
    it; `spcPts` is also clamped at DrawingML's 1584pt.
  - A paragraph of text is parted where its lines change size
    (`parted`, `part_starts`). PowerPoint sets a paragraph's lines one
    pitch apart; Typst sets each line its top edge (the cap height of its
    largest text, or an inline box that is taller) and the leading below
    the one before, so one pitch overlaps a line of larger text or
    misplaces the lines after it. The parts follow the baselines' gaps
    (`line_gaps`). Each
    part is set at its own exact pitch, the gap between parts is space
    before, and a part of one line is spaced by the paragraph's leading
    and its top edge (`Whole::leading`). A part's first line is in no
    gap of it, so a larger line is best first in its part: where the gap
    above a line is smaller than the one above the line before (a smaller
    line after a larger), the line before goes first in the new part, and
    a line larger than its part's first starts a part, so that a large
    pitch does not set a small first line's box far above it. A part's
    last line keeps a hyphen Typst broke a word at (`end_line`). The parts
    are made after the paragraph is planned whole and
    keep its role, column, alignment, margin, tracking, surface and list
    item (`Whole`, `ParPlan::continues`
    joins them whatever the space between, and a box of them is one
    paragraph for a slide's title), and only where each part's lines after
    its first are one pitch apart (within `position_tolerance`; PowerPoint
    then rounds spacing to whole points), where they stack in one box, the
    box before them taking all of them or none, and where the first
    part's pitch is no more than its first line's own (its box would reach
    far above its text, into what is above); else the paragraph stays
    whole, at one pitch. Only a forced
    break between lines of text parts a paragraph: across a soft one
    PowerPoint would no longer reflow it as one, nor justify the line
    before. Headings and titles (which stay one paragraph of their own),
    text in a cell of PowerPoint's table (whose rows
    fit one paragraph's pitch) and lines with equations (spaced
    relatively, `nearest_percent`) are not parted.
- **Columns.**
  - Layout sizes a block without a set width (a heading, a stroked block,
    an inline box) to its content. So a paragraph's column is the smallest
    hard frame holding all its text (its first word can be an inline box),
    or a frame further out while the frames inside are just as wide as their
    text (a line spans their column) and the wider column keeps every
    break that PowerPoint could make itself (`settle`, `opportunity`),
    also where a mandatory break forces it. Text whose frames all hug it is in the page's column. A
    turned frame is never left, as the frames outside are in another
    space.
  - Layout lays each column of a page or a `columns` element out in a
    soft frame of its width and pushes it into one frame around all the
    columns, which inlines it (the first always, the others while small;
    a soft frame left as a group is no frame to `Region::frame` either),
    so the frames say nothing of each; a mark tells where it was
    (`@library.MarkKind::Column`, `LaidColumn`). For text all of which is
    in one column (`laid_column`), the frame the column was pushed into
    is a frame as wide as the column (`settle`, `Column::InColumn`): text
    in a frame inside it leaves that frame for the column only where the
    column keeps its breaks, and a turned frame is never left. The text
    in a column, as the page's, has the column inside an inset that its
    lines show together (a `pad`), and placed text is not in its flow and
    hugs its lines. Columns laid out in a cell of a grid are the cell's
    (`LaidColumn::cell`).
  - Neither the page's margins nor a block's or cell's inset is in the
    frames, and `block` and `box` have no tags to read them from.
    `inner_column` finds them from the lines inside: an edge that two
    lines share within 0.01pt and that no line passes (lines start at the
    left edge; justified and right-aligned lines end at the right one). A
    ragged right edge is not shared that precisely, and lines with the
    same text in the same place count once. An edge that no lines show is
    as far in as the other; with neither, both are the smallest gap
    between a line and the outer edge, but no further in than a cap when
    that line is centred: Typst's default margin (2.5/21 of the shorter
    side) on the page, 1em of the text in a frame. A line that passes the
    outer column holds a word Typst could not break and is no evidence.
    Whatever the edges, every other line is in the column and no word that
    Typst moved down would fit at the end of the line before, so the line
    breaks hold with margins of different widths. Text in the background
    or a watermark is left out of the page's margins.
  - Placed text whose frame layout inlined, pieces of lines and inline
    equations alone hug their lines.
  - Whether a cell's frame survives depends on what it holds
    (`Frame::should_inline`): layout inlines the first cell of every row
    into the row's frame, which is still empty, and any cell that holds
    little. A cell's frame is the smallest region holding the cell's
    start tag and all it draws, if nothing of another cell (text, shapes,
    images or the start tag of an empty cell) is inside it. Otherwise the
    column is the extent of the cell's lines without what hangs. In such a
    column the widest line reaches the end anyway, so justified needs two
    full lines. A cell of PowerPoint's table (§3.4) has its column exactly:
    the cell less its resolved inset.
  - A line that sticks out by more than 0.5em is text Typst could not
    break. The box widens to it, and every break in the paragraph becomes
    forced with no wrapping, so PowerPoint can't re-flow the other lines
    at the wider width.
  - PowerPoint neither shrinks spaces (Typst does, to justify a line, down
    to 2/3 by default) nor hangs punctuation into the margin. A box is
    widened by what its widest line needs beyond its column as PowerPoint
    sets it, on the side its alignment grows to, as long as that is less
    than the room that would let PowerPoint pull a word up from the next
    line.
  - Spaces that Typst stretched count as narrower, so a stretched line
    needs no widening.
  - A paragraph joins a box only if the box's widening moves none of its
    paragraphs: the edge a left- or right-aligned paragraph keeps, both
    edges of a justified one, and the middle of a centred one
    (`widens_alike`). Paragraphs have no `marR` in pptx 0.2.0 to make up
    for it.
  - A box of wrapping text gets up to 0.25em more room on its ragged side
    (`spare_em`), within the room that brings no word up: a viewer that
    measures text a little wider than Typst still fits each line. A
    shape's side or a cell's holds that room where its inset is narrower
    (a card's): the room is not text, so it overlaps no other shape.
    Centred text loses as much room on both sides, or it would move.
  - A box that hugs its lines gets `wrap="none"` unless Typst wrapped
    them.
- **Box settings.** Insets are 0, autofit is `none`, anchor is `top`, and the
  shape is a text box (`txBox="1"`).
- **Alignment and indents.**
  - Layout records CJK spacing at glyph boundaries. Compression has a
    negative sign. PowerPoint applies it as character spacing after the
    preceding grapheme, including a closing mark at the end of a line.
    An opening mark has no preceding character. The box gives back the
    room removed at its left edge that all its lines share. For centered
    lines, any remaining opening compression offsets closing compression
    on that same line. This keeps paired punctuation balanced when only
    one line of a paragraph has it.
  - These are read from where lines start and end in the column, within
    0.5pt. Lines are measured without hanging punctuation: upstream's
    overhang table, applied to the last glyph that has an advance, so not
    to a trimmed space.
  - Centred: every line is balanced and at least one is indented.
  - Justified: layout stretched or shrank the spaces of a line before the
    last (or most of its ideographs), the lines after the first start at
    one margin, at least one line before the last fills the column, and
    the others end in a forced break. A ragged line can end at the
    column's end by chance. With a margin (a hanging indent), the last line must stop short
    of the column's end, or the lines are right-aligned.
  - Right: every line ends at the column end and some start elsewhere.
    A line with a `repeat` (an outline entry's dots) reaches the
    column's end at any alignment, so it tells nothing about centred or
    right-aligned text, and such a last line does not stop a paragraph
    being justified. An
    indented outline entry is a left-aligned paragraph set in. A
    right-aligned line whose `repeat` has a fixed width is left-aligned
    and set in, which looks the same.
  - Otherwise left.
  - Left and justified paragraphs take `marL` from the smallest start of
    the lines after the first, clamped at 0, and `indent` from the first
    line's start, never past the box's edge.
  - RTL paragraphs set `rtl="1"` and swap left and right.
- **Line breaks.**
  - A break that layout made mandatory (a `\`, a newline: the line's
    `Mark::Line` says so) is forced, whatever the text shows: such a line
    is often full (a box as wide as its widest line, a larger word
    next), and PowerPoint, setting the text a little wider, would wrap it
    elsewhere. So is a break from a paragraph's end to the next paragraph
    of its box (a stack's next child) or to the start of a paragraph
    after a display equation, and one in an inline box after text on its
    line (each line is read from the paragraph line of the last item it
    reads, its left in right-to-left text, to the next line's first). A
    soft hyphen shows at none of these, as in Typst. A justified
    forced break (`linebreak(justify: true)`) stays ragged: DrawingML has
    no justified line break. Otherwise, a break the text shows (after a space, soft hyphen, hyphen or
    zero-width space) is soft. So is a break where the text has a line
    break opportunity (UAX #14, as between ideographs) or an equation goes
    on, and that either follows a full line in a justified paragraph or
    comes where the next line's first segment, up to its first break
    opportunity across items, would not have fitted. Any other break is
    forced (`<a:br>`). A forced break drops the spaces before it: a `\` takes the
    space before it along, so letters meet where Typst was told to break.
  - Whether the next word would have fitted is measured as PowerPoint sets
    the line: spaces whole, no hanging punctuation, and the space before
    the word.
  - An empty line is one extra forced break: as many as layout's line
    indices tell, else as the gaps tell (above).
  - Layout draws a hyphenated line's hyphen as a soft hyphen (U+00AD). It
    stays in the run, and so do soft hyphens in the text, so a viewer that
    honours them breaks where Typst did. The hyphen some languages repeat
    at the start of the next line is dropped.
  - A break inside an inline equation that stays text (after an
    operator) gets a space, so PowerPoint can break there; an equation
    PowerPoint shows is broken by PowerPoint itself, where the box
    wraps (§3.4).
  - A gap between two items of a line wider than 0.2em, with no space at
    either side, becomes a space as wide as the gap (`spc` makes up the
    difference): a heading's number (`h(0.3em)`), a term's separator, `h`.
    The gap of an item in an inline box the other is not in starts at the
    box's edge, as its inset is no space. The space keeps the next run's
    font but none of its decorations.
    The copies that `repeat` lays out (an outline's dots; the walker
    keeps the `repeat` as a block) are not spaced between copies,
    whatever their gap, and are not set apart. They keep the pitch Typst
    set them at, gap, justification and tracking included: the room after
    a copy is the letter spacing (`spc`, in hundredths of a point) of its
    last character, so the line ends where Typst's does; an image in a
    copy is a space of its own. The copies are the `repeat`'s items on
    the line, split by the period of their texts. A space next to them
    is a no-break space, and the one before them takes the room up to
    them (their box's inset). PowerPoint sets text a little wider or
    narrower than Typst, and only Typst's `repeat` takes up the
    difference, so a paragraph with such a line breaks where Typst does
    and its box does not wrap, nor shares one with a paragraph Typst
    wrapped, unless an equation goes on across one of its breaks
    (PowerPoint breaks an equation itself). Such a line tells no
    alignment, not even alone in a card; in a table cell it stays a
    text box over the cell, as PowerPoint wraps a cell's text. A `repeat` is never a gap that splits
    its line into boxes; one that is not on the line of the text around
    it (a divider between a stack's children) is a block. The room
    before the copies goes on a space: the text's last, or else the
    copy's first, never on a letter (Arabic joins it, a decoration would
    grow), and an image just before them keeps it; a copy's last grapheme takes the room whole. At a break
    PowerPoint is given, a soft hyphen becomes a hyphen and a hyphen
    that the language repeats stays. Tracking inside a copy
    and room between its items are kept however small. Copies that are
    equations keep no pitch: PowerPoint places each. DrawingML's tab
    stops have no leaders, so the dots stay text.
  - Typst wraps text against the paragraph's direction in directional
    embeddings (U+202A to U+202C), not always both in one item. They are
    dropped: runs are in reading order, and PowerPoint finds their
    direction from their letters.
  - Typst gives glyphs that shaping raises or lowers (a combining
    circumflex, Arabic and Hebrew points), or that come from another font,
    items of their own, each with the text of all its clusters (upstream's
    `ShapedText::build` groups a run's glyphs by font, vertical offset and
    size). Layout marks the text that is an item's own
    (`Mark::OwnText`, [export marks](export-marks.md)): each item keeps
    only its own text and its room, so a cluster is written once, with
    the letter whose room it takes, and PowerPoint places its marks.
- **Line spacing.**
  - `lnSpc` is in exact points: the most common gap between adjacent
    baselines. Single-line paragraphs use `0.65em + cap height`, Typst's
    default.
  - A paragraph holding an equation is spaced relatively instead
    (`ParPlan::percent`). PowerPoint sets equations in Cambria Math, to
    heights Typst cannot know, and an exact line does not hold one: the
    equation runs into the lines around it. Measured in PowerPoint 16.115
    (equations copied as PDF and their ink measured):
    - single spacing is 1.2em of a line's largest text for every font
      (Aptos, Calibri, Avenir Next, Georgia, Times New Roman, whose own
      line heights run from 1.14 to 1.37em), and a line holding an
      equation grows to fit it (`single_line_em`);
    - a display equation (`m:oMathPara`) ignores its own `spcBef`, even
      50pt, but the `spcAft` of the paragraph above it is kept, text or
      equation.

    - a display equation's line is 1.2em of Cambria Math at its size,
      its baseline 0.933em down, rounded to whole points: below it is
      Cambria Math's descent (0.222em) scaled to the line (measured from
      10 to 72pt). A formula that reaches higher grows the line to its
      extent, and one that reaches lower grows it to its ink
      (`math_line`); an equation of one row (`display_lines`) taller than
      a line about any baseline in it is set to its ink alone, as its
      stacked parts have no text on its baseline, while rows keep their
      baselines. The extent is the ink, and above a formula whose
      parts PowerPoint stacks (fractions, binomials, matrices, cases,
      roots, bars, a subscript and a superscript together, a display
      operator's limits; `Formula::stacks`; for a display equation, its
      first line, `Formula::top_stacks`) Cambria Math's `MathLeading`
      (300 of 2048 units, 0.146em; `math_leading`): its math layout sets
      that much aside above a stack, and the line grows to fit it. The
      line's top is that far above the ink within 0.5pt, at 20 and 40pt
      inline and from 10 to 72pt for display equations. It leaves none
      above a lone script, a linear fraction or an inline operator's
      limits (set beside the operator even as `undOvr`), and about half
      above a limit, a brace's label or an accent, which the export
      overestimates by 0.07em. The ink is that of Typst's layout, whose
      glyphs are in the paragraph's items: the paragraph's line holds
      the equation's fallback text, side by side. With it, equations
      between lines of text land within 1pt, where taking the
      line to start at the ink left a lone `x` 9pt low;
    - a paragraph with equations is spaced at the percentage, up to
      Typst's widest step over single spacing of its line of smallest
      text (PowerPoint spaces each line by its own), at which PowerPoint sets its
      lines nearest Typst's baselines (`nearest_percent`): PowerPoint
      grows a line to its equations before spacing it, so Typst's pitch
      between lines that an equation made taller would count the
      equation twice (measured: `equations` p1 2.2pt off, from 3.0pt;
      `spacing` p11 1.8pt, from 2.6pt). The percentages are those
      DrawingML holds (thousandths); between the points where the model
      below jumps (100%, and where a line's part below its baseline stops
      being a quarter of it) each baseline is linear in the percentage,
      so the spread of the errors is convex there and its least is
      found exactly, with the ends of each piece tried;
    - a line spaced at `m` times single spacing (`spcPct`, `m` over 1)
      is `m` times as high as the line single spaced, which reaches as
      far as its text (0.9em above the baseline and 0.3em below) and its
      equations' extents. Its part below the baseline stays as it is
      while that is at least a quarter of the line, and the line grows
      above alone (a fraction with a deep denominator). Otherwise the
      part is a quarter of the line, or what it was and a quarter of the
      growth, if that is more (`spaced_line`), so the part jumps where it
      falls under a quarter of the line (`1/2` at 32pt is 16.6pt below
      its baseline at 109% and 19.4pt at 120%, just past the quarter).
      Measured with Aptos and Calibri lines holding fractions, binomials,
      scripts, matrices, cases, limits, roots and accents, at 16, 20, 32
      and 40pt, spaced 100 to 200%: within 1pt, but for a subscript and a
      superscript together, whose line reaches up to 1.7pt less above its
      baseline at 16 and 32pt. At exactly 100% PowerPoint keeps the line as it is,
      so 101% can leave less room above the baseline. Not modelled: a
      line of text alone at 100% takes its font's own split (Calibri at
      40pt: 37 and 11pt, not 36 and 12). PowerPoint puts each baseline on
      whole points from the box's top (within 0.12pt), though its lines
      average unrounded (below); the model does not round, since rounding
      fits PowerPoint worse (0.57pt rms against 0.38pt, at 16 and 32pt)
      while its extents are up to 1pt off at 16pt;
    - an exact line doesn't hold a fraction either way: PowerPoint
      pushes the line above it down (6pt in one probe), so a paragraph
      with equations stays relative.

    So a display equation is single spaced; the emitter writes the space
    above it as the space after the paragraph above. A paragraph with
    inline equations gets the percentage of 1.2em, from 100% to Typst's
    widest step over its line of smallest text, that sets its lines nearest Typst's (`nearest_percent`,
    above). Each line holding an equation is set single spaced to its
    equations' extents, then spaced (`set_lines`, `line_math`), which
    places the paragraphs after it.
    The ink is read from the line's items before a fraction's parts are
    read into the line (`Line.equations`), where they take the bar's
    place: lines, and the pieces of lines set apart, are split as Typst
    drew them (`split_lines`), and each piece is read for runs after
    (`read_lines`). What is left is Typst's own: Typst lets a fraction reach into
    the leading, where PowerPoint grows the line, so a paragraph's lines
    cannot all keep their places. The export spreads the lines' errors
    least: the largest less the least, whichever lines they are at
    (`nearest_percent`, `spacing` p11).
  - Viewers put the first baseline at `box top + line height − descent`,
    where the descent is their own, not the font's. PowerPoint 16.115 puts
    it a quarter of the line's height above its bottom, with exact and
    percentage spacing alike (`line_descent`; its 100% line is 1.2em):
    measured with Aptos, Calibri, Times New Roman, Georgia, Consolas and
    Arial at 12, 24 and 48pt, spaced 1 to 2em, within 0.6pt. With it the
    sample decks' lines land within 0.6pt of Typst's, where 0.2em left
    them 2.5 to 4.5pt high. LibreOffice uses 0.2em for every font
    (measured with four fonts whose descenders run from 0.21 to 0.37em),
    so it sets the export's lines 0.05 to 0.1em lower than PowerPoint.
  - PowerPoint lays text out in whole points from the top of its box: it
    rounds an exact line spacing (14.45pt lines are 14pt apart, 16.55pt
    ones 17pt, averaged over 11 lines), `spcBef` and `spcAft` (10.25pt is
    10pt, 10.5pt 11pt), and the distance from a line's top to its
    baseline (three quarters of 21pt is 16pt). Relative spacing is not
    rounded so (within 0.14pt a line). The export writes the whole points
    (`whole_points`), which every viewer then sets alike, and keeps exact
    spacing: relative spacing would be exact in PowerPoint, but other
    viewers take a percentage of the font's own line height, not of
    1.2em. Down a paragraph the error adds up, so the paragraph is placed
    where it is as large at its first line as at its last (`set_lines`):
    a twelve-line paragraph is within ±2.5pt, where it drifted to 5.8pt.
  - `spcBef` is measured from where PowerPoint ends the paragraph above
    (whole-point lines, grown lines), so the error of one paragraph does
    not carry into the next. It is clamped at 0. In a list whose items
    Typst pitches 14.39pt apart, every few items get 1pt before them.
- **Run properties.**
  - The face is named by its legacy family (name ID 1) plus `b`/`i`. A
    static face with a separate legacy family (e.g. "Inter SemiBold")
    keeps its own bold flag. Where the legacy family matches Typst's
    family, a weight of 600 or more also sets `b` if the subfamily name
    contains “bold”, “heavy”, “black” or “demi”, ignoring case (for
    example, PingFang SC Semibold).
    A variable font's `wght`
    of 600 or more counts as bold; other weights warn.
  - A run that names its typeface (not a theme font) gives each slot's
    font the hints a viewer may pick a substitute by where it is not
    installed (best effort: Office documents that it ignores `panose`),
    from the font's OS/2 table: `panose` (its PANOSE digits, left out
    where all zero), `pitchFamily` (fixed pitch from the `post` table or
    PANOSE, else variable; the family from PANOSE, else the IBM family
    class: roman for serifs, swiss for sans, modern for fixed pitch,
    script, decorative, none for pictorial and symbolic fonts, as Windows
    has Wingdings) and `charset`. The character set is the symbol one for
    a font whose `cmap` is in the symbol encoding, which shaping maps
    characters through; else, from the font's code pages, the run's
    language's where the font covers it, for East Asian and complex
    scripts (two- or three-letter codes: Japanese, Korean, Chinese by
    region, Cantonese traditional; Hebrew, Arabic or Thai), else the
    slot's one where the font covers only one (a Japanese font; Korean's
    two count as one), Latin 1 first for Latin (a language does not tell
    Latin's: Serbian is written in two scripts), else Latin's. A bullet's
    font gets them too, for its character's slot (a character of no
    script, `・`, in its language's; an automatic circled number as `①`)
    and the marker's language. Theme
    fonts get none, nor does the theme.
  - Size, colour with alpha, and BCP-47 `lang` (`lang-REGION`) are written
    on every run. Adjacent pieces with equal style merge into one run.
  - Every run sets `kern="100"`: Typst kerns text of every size, PowerPoint's
    own text from 12pt. `text(kerning: false)` can't be told from a font
    without kerning pairs in the frames and is not kept.
  - Tracking becomes `spc`. Frames don't record it: it is the change from
    the font's advances that at least two thirds of an item's glyphs share
    (leaving out the last, spaces and ideographs), which kerning never
    gives. A hyphen alone is too short to tell and keeps its line's.
  - Underline, strike and highlight become run properties. Their shapes are
    recognised by adjacency: a horizontal line (or, in a highlight, a filled
    unstroked rect) next to a text item in the same region that spans the
    shape's x range. They are then skipped, so they aren't drawn twice.
    PowerPoint has no overline: it warns and is dropped. Text is
    underlined where layout says it is (`Mark::Underline`, before each
    text item it underlines), so a show rule that replaces an underline
    leaves none, nor one of no thickness (the one around it stays), and
    in an equation only text is underlined, not glyphs, as Typst draws it.
    The mark gives the stroke layout draws with (folded with its set rules,
    an em thickness at the underline's size, on each line and under a
    descender the line evades), kept as the run's underline fill
    (`uFill`) and line width (`uLn`, scaled with the text, at most
    DrawingML's 1584pt) where they are not what PowerPoint draws itself:
    the text's colour and the font's thickness. Its offset,
    extent, dash and evasion of descenders are not kept, nor a strike's
    stroke (DrawingML has none), nor an underline of text in an equation
    PowerPoint shows (`$"total" = x$`).
  - A highlight takes the fill of the first filled shape inside it, and its
    alpha is flattened over white, since PowerPoint draws highlights opaque.
  - Synthesised `sub`/`super` shrink the text, so the run is written at the
    size of the text next to it, with `baseline` −25% / +30% (PowerPoint's
    own). OpenType `subs`/`sups` keep their size. An equation that stays
    text (§3.4) is linearised: the pieces above and below a
    fraction's bar (a horizontal line in the equation), within its width,
    become `num/den`, with parentheses around a part that holds an
    operator, inner fractions first; smaller pieces over or under a piece
    on the baseline are its limits and follow it as a subscript and a
    superscript; other smaller raised or lowered pieces (exponents,
    indices) are written as `sub`/`super`. A lower limit stays on its
    equation's line when it is under the equation's pieces. A line of
    equations alone takes its baseline as `baseline` finds it: that of
    its largest text; else that of a piece of an equation in it, as
    layout marks it (below); else the one most of its largest pieces
    share.
  - Gradients on text use their middle colour, and tilings use black, both
    with a warning. Stroked text and skewed, stretched or mirrored text warn.
- **Theme fonts.** The heading font (major) is the family with the most
  characters in heading boxes, the body font (minor) the one with the most
  in other boxes; each falls back to the other. Runs in those fonts refer
  to the theme (`+mj-lt`/`+mn-lt` and the ea/cs slots), so changing the
  theme's fonts restyles them. Other fonts are named in all three slots.
- **Rotation.** Uniformly scaled and rotated text sets the size from the
  scale and `xfrm rot` from the angle, normalised to [0, 360°) after
  rounding to PowerPoint's 1/60000°. The box is built in the text's own
  space and its centre is rotated back into place.
- **Known limits.**
  - `text(dir:)` overriding the language's direction.
  - PowerPoint does not hyphenate by itself: an edited paragraph breaks
    only at the soft hyphens Typst used.
  - A fixed-width block whose widest line fills it exactly, and whose
    frame is the only evidence of its width, can't be told from a block
    sized to its content; a single such line takes the column around it.
  - A block with an inset asymmetric on the side no line shows gets the
    other side's inset there.
  - Each space that Typst shaped in a fallback font (Arabic or Hebrew
    words with Latin spaces) is a run of its own. One run with separate
    `latin`/`ea`/`cs` fonts, as a hand-made file has, needs the faces
    chosen per script slot (planned with phase 5's font work).
  - A centred page with no line at a margin gets Typst's default margins.
  - Text in a highlight that font fallback split, or a highlight with
    `extent`, `radius` or `stroke`, is not recognised as highlighted: its
    shape is drawn behind the text instead.

### 3.3 Slides, titles and layouts

- **Pages.** Each page becomes a slide, using the first page's size.
  - Mixed sizes are scaled to fit with a warning, or rejected.
  - Pages over 56 in are scaled down with a warning.
- **Slide model.** A slide has a layout and its shapes in drawing order
  (`ShapePlan`); a text box can be a placeholder of the layout. Phases 5
  and 6 add shapes and pictures to the same list, so that their stacking
  order is the page's.
- **Titles** (`title.mbt`). At most one text box per slide becomes a title
  placeholder, with its own position, size and formatting set in full, so
  that it looks the same whatever the layout and master hold:
  - The document's title (`title()`) becomes the `ctrTitle` of a "Title
    Slide" layout.
  - Otherwise the slide's topmost heading becomes the `title` of a "Title
    Only" layout, if no other text (headers and footers aside) is above it.
    A heading below text is not the slide's title.
  - Touying hides the real heading (`place(hide(heading))`): the tag stays,
    the text is gone, and the title is drawn as plain text in the page's
    header. The box whose text (white space collapsed, soft hyphens and
    zero-width spaces dropped) is the hidden heading's is the title,
    header or not. It is then one shape, in the placeholder.
  - A title is one paragraph, not turned. A heading with text or another
    heading beside it (in a column) is not the slide's title.
  - Text is above the heading or beside it where it starts above the
    heading's last baseline, both as Typst sets them
    (`TextBoxPlan::text_top`, `text_bottom`): a line's top edge, an inline
    equation's reach, a display equation's ink. Not where its box starts:
    PowerPoint's line spacing may set that well above its text. An
    equation's number is beside its equation, whose box is there too
    (unless the equation is hidden, when the number alone is not
    counted).
  - The comparison ignores case and curly quotes (a heading's plain text
    has straight ones), and the shown text may start with the heading's
    number ("2.1 Title"). A line break in the box reads as a space (a
    given `\`) or as nothing (between a stack's paragraphs, which a
    heading's plain text joins), each as the heading has it. Of several hidden headings, the last is the
    slide's; those before it are its sections'.
  - Touying's `title-slide()` has no heading and no `title()`: it stays text
    boxes until its structure is recognised.
  - Slides are added in page order, consecutive slides of one layout
    together. office.mbt's default template has only "Blank"; it adds the
    "Title Only" and "Title Slide" layouts with their first slide. Those
    layouts are unnamed and their placeholders sit where a 4:3 deck has
    them, so "Reset slide" moves a title there; named layouts whose title
    placeholder takes the deck's title position and style need office.mbt
    API (follow-up).
- **Other content.** All other text goes in free text boxes.
- **Backgrounds.** The page fill becomes the slide background. A solid fill
  shared by every page goes on the master (`set_master_background_mut`).

### 3.4 Other mappings

- **Lists** (`list.mbt`):
  - A list item's label goes into the item's first paragraph, so that its
    lines are measured with it: the first line starts at the label
    (`indent`), the others at the item's text (`marL`). The label then
    becomes the paragraph's marker; the item's later paragraphs have
    `buNone`. A list's items and nested lists share one box.
  - A bullet list's single-character label becomes `buChar`. A numbered
    list whose labels all read as increasing numbers in one of
    PowerPoint's schemes (`1`, `1.`, `1)`, `(1)`, `a.`…, `i.`…, `①`) gets
    `buAutoNum`; where labels read in two schemes (`i`, `c`), counting in
    steps of one wins, then the smaller first number. Letters stop at `z`:
    after it Typst counts `aa`, `ab` and PowerPoint `aa`, `bb`.
  - Any other label ("Step 1:", a multi-character marker) stays text, with
    a tab to the margin; a label that is a shape is drawn as a shape, and
    one that is an image waits for phase 6.
  - `startAt` follows PowerPoint's counting: paragraphs of a box at one
    level with one scheme and start count on, deeper levels don't
    interrupt, and any other paragraph at that level or above starts a
    new count at its own number.
  - The marker's font, size (25–400%) and colour are set where they differ
    from the text after it. PowerPoint (16.115) draws an automatic number
    in the font of its paragraph's first run whatever `buFont` says
    (measured: a number in Calibri before Consolas text came out in
    Consolas, and before text in a font it lacks, larger), so a
    zero-width space in the number's font leads such a paragraph, and
    one that starts with no run (an equation, a break), as large as the
    first text and with none of its spacing, decorations or link. Known
    limit: one who deletes it in PowerPoint gets the number in the text's
    font. It draws a bullet character in `buFont`, but none that may be
    an emoji (Extended_Pictographic: `▪`, `▫`, `▶`, `✔`, `♦`, `◾`), in any
    font, unless it asks to be text (U+FE0E, which such a bullet gets;
    one with no text variation, `★`, is drawn the same with it).
  - Typst aligns numbers at their end by default and PowerPoint at their
    start, so the paragraphs of one level of a list share the widest
    label's indent.
  - `lvl` is the nesting depth, up to 8.
  - A term and its separator start the description's first line: one
    paragraph with a bold term run and the hanging indent of its lines,
    which one-line items share, so that they hang when edited to wrap.
  - A label stays text when PowerPoint would draw it differently: its
    numbers outside 1–32767, not in PowerPoint's spelling (`01.`),
    decreasing, past `z`, or in a weight or slant unlike the text after
    it (PowerPoint draws a number in the first run's). The label of an
    item that has no paragraph in the list's box (empty, or starting with
    a figure, a table, an equation or another list) is a paragraph of its
    own, as PowerPoint shows no marker on an empty paragraph.
  - Two numbered lists one after the other at one level go in separate
    boxes: in one box PowerPoint would count on.
- **Tables** (`table.mbt`). A `table` becomes PowerPoint's table (a
  graphic frame with `a:tbl`); a `grid` is layout, not a table to the
  reader, and stays as laid out.
  - The grid comes from layout: each cell's start tag sits at its top
    left corner (`Block.start_at`), and the resolved cell knows its
    column and row; its spans are the `CellGrid`'s, which hold those set
    by set rules. A column starts where its cells do and ends where the
    next starts; a span ends at the next track a cell starts in, so a
    track no cell starts in joins the one before. Layout measures a
    table's columns once, so where they start is gathered from all its
    pages first (`table_columns`): on a page where a row span from an
    earlier one leaves a column with no cell starting in it, the column
    is where the other pages put it. Right to left, the columns are
    numbered from the right, on every page if on one. The table's right and bottom
    edges are its own frame's, when layout kept it as a group whose
    origin is the first cell's; otherwise as far as it draws sides, or
    its cells' content and insets reach (text to its baseline, Typst's
    default bottom edge; an empty cell to its inset). The end tag is no
    help: it follows the spacing below.
  - The table's lines and fills are collected with the page's shapes,
    with their links and backdrop, but never turned into rules (a thin
    fill column is the cells' fill); what the table does not take is. On
    a page it continues on, its tags span from the top of the page, so
    its leaves may include the fill and strokes of the block around it,
    drawn first: what reaches past its columns is not its, and the
    table is drawn where its first own item is, over the rest. A line along cells' sides is the
    border of the slots on both sides of the nearest grid line, where it
    covers most of a slot's side (less the half width it runs past each
    end). Of lines along one side the last drawn shows, and of fills
    over one cell. A fill over exactly one cell is its fill; a fill over slots no
    cell covers (a row span that ended on an earlier page) is an empty
    cell's. Anything else stays a shape. With a gutter, layout draws
    each cell's own sides and fills, so a side drawn inside a track's
    gap after a cell ends it there: the gutter becomes a thin column or
    row of its own, empty unless a cell spans it. Without visible sides
    a gutter is invisible and folds into the track before it.
  - A cell's text goes into the cell when its boxes are upright and on
    no shape drawn in the table (a card under the table is under the
    table), and no filled shape or picture drawn in the table before the
    text is under it (an inline box's fill: the table would cover the
    text). Boxes one above another in its column are stacked into one,
    the gaps between them space before paragraphs, unless a numbered
    list starts its count again in a later box. The column is the
    cell's inside its inset, widened to hold Typst's lines (an inset in
    em is of the cell's text size, not of its largest text). The margins are the
    box's distances from the cell's sides, so its baselines stay where
    Typst put them. PowerPoint treats the row height as a minimum.
    For bottom and middle anchors, the text extends a quarter em below
    the last baseline or three quarters of the exact pitch, whichever
    is lower (`ParPlan::reach`, measured on PowerPoint 16.115).
    The minimum height also has to hold both margins and the text down
    to the last baseline. On PowerPoint for Mac 16.78 the space required
    below the unrounded three quarters of the pitch varied by font.
    With 24pt text and 32pt spacing it was about 6.6pt for Arial, 6.85pt
    for Calibri and 7pt for PingFang SC. For exact spacing we budget
    a quarter of a single-spaced line there (7.2pt at 24pt), keeping at
    least the quarter em below the drawn baseline (`ParPlan::row_reach`).
    This is a conservative fit estimate. Reserve the difference below
    top-aligned text, above bottom-aligned text, or equally on each side
    of centred text. Use the same split when choosing the pitch and
    writing the margins. Percentage spacing keeps the original quarter em.
    With large text or a small inset that is more than Typst's room, and
    the row would grow, moving every row below (1pt by the fourth row of
    `tables` p3, 1.7pt a row in a tight table). So the text moves up as
    far as it must. PowerPoint puts the first baseline three quarters of
    a line below the text's top, where Typst's may be higher (cap height
    and inset): a paragraph spaced exactly gives up whole points of its
    spacing, as few as keep its first and last baselines nearest Typst's,
    the error balanced between them. In the final row, a top-aligned
    paragraph stays put if the row grows and no later row can move.
    When the desired baselines cannot fit, balance the largest baseline
    error against the estimated displacement of the bottom edge. For
    example, a single line needing 1.7pt more room can move up 0.85pt
    and leave 0.85pt to the edge. Other text (several paragraphs, a
    display equation) moves up as far as its top margin allows, and its
    row grows if that is not enough. No margin is negative. Boxes stacked
    in a cell are spaced from where PowerPoint ends the box above, as in
    a text box. On the side the text is
    not aligned to, the margin is no more than Typst's inset, so a cell
    asks for no more height than it needs (LibreOffice gives the last
    row of a row span the span's whole height). PowerPoint wraps text in
    a cell whatever the body says, so text Typst did not wrap gets the
    room on the side it is not aligned to, and a line wider than the
    cell stays a text box over it. Pictures and shapes in cells are drawn
    over the table; at a tie in drawing order the table is under them.
  - A heading in a cell heads the cell, never the slide: cells' text is
    not a title. The theme's fonts count the text in cells.
  - Empty slots (gutters, covered parts of spans, cells with no text)
    have a paragraph with no runs, a 1pt end mark and no margins, so
    they keep no row from being as low as the table's. Covered slots are
    written as PowerPoint writes a merge: those in a span's first row
    carry its `rowSpan`, those in its first column its `gridSpan`.
    PowerPoint draws a merged cell's borders from its first slot alone,
    so that slot has the borders of the merged area's edges: its right
    from the span's last column, its bottom from its last row.
  - The first row is flagged a header when all its cells are header
    cells; on later pages the repeated header is the table's first row
    again. The table takes no table style (`No Style, No Grid`):
    everything it shows is its own. Alignment `horizon`/`bottom` is the
    cell's anchor.
  - A table broken across pages is a table on each slide, of the rows
    there. The rest of a broken cell is a cell on its slide: layout puts
    its frame where the cell goes, as a group whose parent is the cell.
  - Known limits, each with a warning: a turned, mirrored or skewed
    table, a table in a cell of PowerPoint's table, and cells that make
    no grid (two in one slot) stay text boxes and lines. A hidden table
    draws nothing.
- **Shapes** (`shape.mbt`, classified as in §3.1):
  - `rect` and `roundRect` (with adjust), `ellipse`, a line as a straight
    connector (`cxnSp`, flipped to run either way), and `custGeom` with
    points relative to the shape box. A shape keeps its kind under
    rotation, scaling and mirroring (`flipH`); corners stay round only
    under a uniform scale. A `custGeom` keeps its rotation too, so it has
    a rotation handle, and its box is its path's, not its control
    points'; only a skewed shape has its points on the slide.
  - An outline is a preset when every point of it is on that shape and it
    goes around it once, enclosing its area: a path that doubles back is
    a freeform.
  - A filled bar no thicker than 4pt and four times as long is a line, as
    a border or a rule is drawn by hand.
  - Layout draws a rounded rectangle's fill and its stroke as two curves
    along one outline; drawn one after the other, they are one shape.
  - Shapes are in the slide's drawing order with the text boxes, each box
    at its last item: a shape drawn after text is on top of it, and an
    inline box's fill is under its line.
  - Decorations are run properties (§3.2); shapes in tables are drawn
    over the table. An equation's lines are its OMML's, or `num/den` in
    the runs of an equation kept as text.
- **Text in shapes:**
  - A paragraph is drawn on the last shape drawn before it whose box holds
    the glyphs of each of its items; the page's background and watermark
    hold none. Paragraphs on different shapes don't share a box.
  - The columns of the paragraphs on a shape are inferred once for the
    shape: the shape, less the least distance of their lines from either
    side, when that is the same on both sides. A column that reaches past
    the shape is the page's (the content of a `rect` or a `circle` is not
    a block); one as wide as the shape is a frame with its inset in it,
    which only lines nearer one side reveal; one inside the inset stays.
    Turns compare in PowerPoint's 1/60000 degree.
  - The shape takes the box as its text body when it is a rectangle, a
    rounded rectangle or an ellipse turned as the text and not mirrored,
    no other box overlaps it, no shape is drawn over the text in between,
    and the box fits from top to bottom. A title placeholder takes the
    shape's geometry and fill (a touying header bar), unless the shape is
    over three times the title's height (a full-page panel).
  - Insets are measured from the preset's text rectangle (smaller than the
    box for `ellipse` and `roundRect`), anchored at the top, so each line
    stays where Typst put it. The box narrows to the shape only where no
    line moves (from the right of left-aligned text, equally for centred
    text); text Typst wrapped is never narrowed, since PowerPoint fits
    whole spaces.
  - Lines Typst did not wrap take insets a person would set: the same on
    both sides of left- or right-aligned text where that leaves an em of
    room, PowerPoint's default 0.1in for centred text already as far from
    both sides, and a line alone centred in its shape is centred.
- **Paint** (`paint.mbt`, for shapes, lines and slide backgrounds):
  - Colours are converted with `color.to_rgb()` (sRGB plus alpha, through
    `Color::with_alpha`).
  - Linear and radial gradients get stops between Typst's where
    interpolating in sRGB would differ by more than 1% (the bisection of
    `svg/paint.mbt`, coarser), so a gradient in Oklab has a few stops, as
    one made by hand does.
  - If only two distinct endpoints remain in a linear gradient, keep
    Typst's sample at 50% too. PowerPoint for Mac 16.78 gives different
    interpolation in its clipboard PDF for two stops and for three.
    The extra sample keeps the midpoint in the chosen colour space and
    leaves gradients with user-defined interior stops alone.
  - A linear gradient's angle is the angle seen (`scaled="0"`), from
    corner to corner, as Typst corrects it for the aspect ratio. A radial
    gradient radiates from `fillToRect`'s point to the farthest corner, so
    its stops are scaled by its radius over that distance, and cut at the
    corner with the colour there when the radius reaches past it; a focal
    point is dropped with a warning. The bisection starts from the stops'
    own colours, so hard stops stay hard.
  - Conic gradients become a linear gradient at their angle, and a tiling
    the average colour of the solid fills and strokes in its cell and its
    groups, weighted by the area they cover. A gradient relative to
    the shape's parent spans the shape. All three get a warning.
  - Strokes keep width, cap, join, miter limit and dashes (`custDash`, in
    multiples of the width). Typst's round and square caps reach into the
    gaps, PowerPoint's are part of the dash, so dashes grow by a width and
    gaps shrink by one; a dash pattern's phase is dropped. A line's width
    is its thickness across the line, under a non-uniform scale too.
  - Known limits: the fill rule (Typst's even-odd and non-zero differ for
    a path whose subpaths overlap; `custGeom` has no fill rule, §6.6),
    and a rounded rectangle whose stroke is much thicker than its
    corners' radius, which layout draws as a filled ring, a `custGeom`.
- **Clipping:**
  - An image inside clips is cropped to them (`srcRect`), in the image's
    own frame, and takes the `roundRect` or `ellipse` geometry of the
    innermost rounded clip whose box is the visible part (a
    `box(clip: true, radius: ..)` around a photo, a round avatar).
  - A clip that is not a rectangle, a rounded rectangle or an ellipse
    (corners of different radii) crops to its box, and a clip turned
    against the image does not crop; both with a warning. So does a
    rounded clip that is not the whole visible part (a circle around a
    wide photo leaves a half disc), with a warning. A clip around what
    the clips inside it leave of the image cuts nothing and is passed
    over. Pictures hidden by their clips are left out.
  - A text run whose ink lies entirely outside a clip's bounds is omitted.
    A run crossing those bounds stays editable and draws whole, with a
    warning. Stroke joins expand the bounds. A run that may overlap a
    rounded corner is kept with a warning, as are clipped equation parts.
    If glyph bounds are unavailable, use the font's vertical extent and
    the run's advance. A visible decoration of a hidden run stays as a
    separate shape. Plain spaces need no partial-clip warning.
  - Shapes are not clipped (§3.4 Shapes), with a warning.
- **Images** (`image.mbt` places them, `media.mbt` prepares their bytes,
  once per image for the deck):
  - A picture is placed like a shape: turned, scaled and mirrored
    (`flipH`) as Typst draws it; a skewed image fills the box around it,
    with a warning.
  - PNG, JPEG and GIF are kept as they are. A JPEG's EXIF orientation
    becomes the picture's turn and flip, and the tag is set to upright,
    so every viewer shows the same pixels the same way; the media plan
    carries the turn, so the tag rewritten and the turn applied are one
    decision. A JPEG whose tag is not where Typst found it, and any other
    image with an orientation (PNG), is encoded as Typst shows it. EXIF
    reads stay in their segment; broken EXIF is no orientation.
  - An animated GIF animates in PowerPoint; Typst shows its first frame.
  - An image or a shape in a line of text (an inline `box`) keeps its
    room: a no-break space as wide as it (`spc`) stands where it is
    drawn, so the text wraps around it as Typst wraps it. A gap between
    words that no space glyph fills (`h`, a term's separator, a heading's
    number) is a space as wide as Typst made it, by `spc` too. A line
    after the first that starts past the paragraph's margin starts with a
    no-break space as wide as that lead, measured to its leftmost item:
    after an image, or, in a left-aligned or justified left-to-right
    paragraph, after `h` (`#h(1fr)` after `\`) or an inline box's inset,
    when the lead is more than 0.2em and the line doesn't start with an
    equation (its first item may lie inside it).
  - WebP and `Pixel` images are encoded to PNG, converted from their ICC
    profile to sRGB (`moxcms`). Pixelated images (`scaling:
    "pixelated"`) are enlarged with whole pixels, to 512 pixels at most
    16 times, as PowerPoint smooths what it scales.
  - SVG images are written out by usvg (references, styles and gradients
    resolved, text as outlines of the fonts Typst chose) as `svgBlip`,
    with a PNG rendered by `render` for viewers without SVG (2048 pixels
    on its longer side, as large as it may be shown). PDF images become
    SVG through `hayro_svg`, the same way.
  - Media goes through `embed_image_mut`, which de-duplicates by content.
  - Known limits: alt text (office.mbt's `Picture` has no `descr` yet).
    An image in an equation is left out (the equation is text, with a
    warning). Images in table cells are pictures over the table.
  - Verification note: LibreOffice's PDF export drops SVG gradients,
    also for an SVG file on its own; its screen rendering draws them.
- **Equations** (`math.mbt`, `omml.mbt`):
  - The MathML route is dropped. `html/mathml.mbt` needs an engine and style
    chain that a `PagedDocument` doesn't have. It also drops skewed
    fractions, bars, cancel, matrix augment and equation numbers, which OMML
    can express. Keeping the math layout items (`MathItem`) per equation
    during layout would tie export to layout caches; the equation's tag
    holds its element, and Typst resolves its items from the same elements.
  - `math.mbt` reads `EquationElem.body` into a `Formula`, OMML's
    structures as a tree, once the equation's text is collected (the
    collector's `EquationDrawing`). It follows `resolve_equation`'s
    decisions, with the library's own styles for scripts, fractions and
    cells (`style_for_*`):
    - attachments merge as Typst merges them, nested ones included; where
      layout drew them decides between limits (`m:limLow`/`m:limUpp`),
      centred under and over the base, and scripts (`m:sSub`/`m:sSup`/
      `m:sSubSup`; `m:sPre` for pre-scripts) beside it: each glyph carries
      the span of its symbol, so styles from outside the equation
      (`math.display` on inline equations, `set math.limits`) show. Without
      spans (`eval`, content drawn twice), `MathLimits` decides with the
      equation's size;
    - a large operator in `m:nary` takes what follows it up to a relation,
      a binary operator, punctuation, an alignment point or a line break
      as its operand, its limits under and
      over it (`undOvr`) or beside it (`subSup`); an `op` is `m:func` with
      the piece after it;
    - `lr` is `m:d`, with `mid` as its separator when they are one
      character; matrices and vectors are `m:m` in their delimiters, cases
      an `m:eqArr` after a brace, each row aligned at its start (`&`
      first, as Typst starts the rows at the left) unless the rows align
      themselves; PowerPoint 16.115 spaces a matrix's columns and the
      rows of matrices and equation arrays its own way, ignoring `cGp`,
      `cGpRule`, `cSp`, `rSp` and `rSpRule` (measured: columns wider than
      Typst's 0.5em, rows 1.17em apart at 24pt, the same with any of
      them), so none are written;
      fractions are `m:f` (`skw`, `lin` with
      the parentheses layout puts back, `noBar` for a binomial); roots,
      accents, over/underlines (`m:bar`), braces (`m:groupChr`, with the
      annotation as a limit; under a brace, below an empty `m:eqArr` row,
      as PowerPoint sets that limit into the brace) and cancel
      (`m:borderBox` strikes); line
      breaks in a sub-formula (a sum's stacked conditions) stack it in an
      `m:eqArr`;
    - letters keep Typst's style (`MathStyle::select`): OMML's default
      where it shows Typst's italic (Latin letters and lowercase Greek),
      else `m:sty`/`m:scr` where OMML styles the letter (Latin letters and
      digits, Greek in roman faces), else the character Typst styled
      (`bb(pi)`, `planck`, a styled operator as `bb(sum)`); quoted text is
      `m:nor`, and operators stay out of it and out of bold runs; spacing
      is Unicode's spaces, without weak spacing at a row's edges; a space
      in the source stays (the math font's space, as Typst draws it) where
      Typst keeps it:
      beside text or a fence, where neither piece's class spaces them; a
      `text` fill inside the equation colours its runs;
    - sizes are Typst's. Where Typst sets a part at another size than
      what is around it (a fraction's or binomial's parts, scripts and
      limits, a brace's label, cells, a root's index, `script(..)` and
      the like), the reader marks each of its pieces with that size from
      Typst's style chain (`Formula::Sized`, `MathReader::sized_atoms`),
      as Typst's styles are on each item: its line breaks, alignment
      points and operators stay pieces of the row, and neighbours of one
      size are one piece (`join_runs`); sizes set inside delimiters stay. A size is
      Typst's, not a step: a part set inside another keeps its own
      (`at_size`). The equation is written at the size of its text, as
      what it draws says: each piece of text, symbol, element's
      delimiters, accent, brace or radical sign (drawn with the element's
      source; `lr`'s delimiters and separators are symbols) and
      fraction (at the size its bar is the math font's
      `FractionRuleThickness` of; a bar drawn with a text stroke is a
      rectangle) is at the formula's size for it, one size in display
      and text style and the font's `ScriptPercentScaleDown` or
      `ScriptScriptPercentScaleDown` of it in scripts
      (`MathReader::drawn_size`), so the size is the one most of them
      say (of as many, the one said first). The scales are those of the
      equation's math font, the first glyph drawn in a font with a MATH
      table, as Typst's `ctx.font()`, else Typst's fallback constants; a
      part in another math font (`text(font: ..)`), which Typst lays out
      with that font's, is read with the first one's. A part with a text
      size of its own set in the equation (`text(size: ..)`), which OMML
      has not, says nothing of the equation's size and is at it, with a
      warning, in display equations too. A hidden part (`hide`) says
      nothing either: Typst draws none of it, and content reused there
      may be drawn elsewhere at another level. Where neither style holds for
      all the rest, the one more of it agrees with is taken. Without
      sources (`eval`), the largest glyphs that draw something give it,
      scaled up by their level (`Formula::glyph_level`). That needs no
      text beside the equation, which a fraction alone in its paragraph,
      or in a piece of a line set apart, does not have. The sizes are
      found once per page, and paragraph spacing, leaps between lines, a
      cell's descent, breaks after an equation and its run all take them.
    - a display style set on an inline equation from outside it
      (`#show math.equation: math.display`), or an inline one on a
      display equation (`math.inline`), which the equation does not hold,
      is read from what Typst drew (`read_equation`): where what it draws
      is not at the sizes its own style sets, relative to one another,
      and is at the other style's, the equation is read in that style
      (`EquationPlan::style`): an inline equation's fractions' and
      binomials' parts and a matrix's cells are a level up (`m:argSz` 1),
      as `display(..)` inside it sets them, a display one's a level down;
      The writer tracks the level PowerPoint
      sets each argument at and, where Typst's differs, writes `m:argSz`
      on the argument (`MathText::enter`), or puts a piece of a row in an
      `m:box` that does. PowerPoint's own levels, measured in PowerPoint
      16.115 at Cambria Math's factors (73%, 60%): scripts, limits and an
      `m:nary`'s limits a level smaller; a fraction's parts (`m:f` with a
      bar, `noBar` or `skw`) at the fraction's level in a display
      equation, nested or in a script, unlike TeX, and a level smaller in
      an inline one; a linear fraction's parts, matrix cells and
      equation-array rows at their level; a root's degree at
      script-script. `m:argSz` moves an argument that many levels from
      where PowerPoint would set it, up or down, to script-script at the
      smallest (measured: down on scripts, fractions, matrix cells and
      boxes, up on scripts, fractions and boxes). So a display
      equation's nested fractions and its fractions in scripts, an inline
      matrix's cells and cases' rows are written a level smaller, a
      bottom accent (a limit to PowerPoint) and an inline `display(..)`
      fraction's parts a level larger. An operator's name given a size of
      its own keeps it (`m:fName`'s `m:argSz`). A large operator given
      one is set at it with an operand at that size (`script(sum x)`, in
      an `m:box`); one whose operand is outside it keeps the size around
      it, as `m:nary` gives its sign no size apart from its operand's,
      and its limits keep theirs (`with_operand`).
      PowerPoint never scales `m:nor` text, under `m:argSz` neither, so
      text is written at its size in Typst (`MathText::scaled`), by
      Typst's math font's factors (New Computer Modern Math's 70% and
      50%, `EquationPlan::scales`). So levels match Typst's, and math
      glyphs' sizes match within Cambria Math's factors against the
      font's, while text matches in points;
    - a paragraph is a display equation when it is one alone, as
      PowerPoint shows it (`display_equation`, `ParPlan::display_math`);
      a display equation beside its number or set as text is the
      paragraph's text;
    - a box holding a display equation alone is its line as PowerPoint
      sets it (`math_line`), anchored at the middle: PowerPoint sets the
      equation to heights of its own, and centred it stays beside its
      number, a box of its own. Its line, like a line of text holding an
      inline equation, leaves Cambria Math's `MathLeading` above a
      formula whose parts PowerPoint stacks (§3.2, `Formula::stacks`);
    - a display equation's lines with alignment points are one `m:eqArr`
      (`&` in a run, Word's form); without, each line is an `m:oMath`.
  - The tag holds no style chain, so set rules from outside the equation
    and show rules reach only the layout. The formula must show the
    characters Typst drew for the equation (in any order, without
    spaces); delimiters that set rules changed for an element's default
    ones (`set math.mat(delim: "[")`, one element kind at a time, an
    opening delimiter on the left and a closing one on the right) are taken
    from the drawing. Any other difference, or an element OMML has no
    structure for (`box`, `context`, images), keeps the equation as text
    (linearised runs, §3.2) with a warning; so do warnings for what OMML
    leaves out only when the equation is OMML. A numbered equation's
    number is not part of it: layout lays the number out apart and adds
    it after the content in each region (`add_equation_number`), and
    marks it there (`Mark::Start(EquationNumber)` … `Mark::End`, see
    [export marks](export-marks.md)). The walker makes the marked items an
    `EquationNumber` block. Nothing is inferred from spans, characters or
    places, so show rules, `context`, numbering functions of any kind and
    rebuilt equations (touying) make no difference. The number is a
    paragraph of its own whose box hugs it, beside an equation of several
    lines, in a heading, in a grid cell or laid out as a block too. An
    equation in a number (a numbering may give one) stays an inline
    equation; what a number draws (a box's fill) is drawn, and what it
    hides is not the equation's.
  - A display equation broken across regions (columns, pages) is an
    equation in each, where Typst lays out its part: layout marks the rows
    each region holds of all its rows (`Mark::Start(EquationPart(..))`),
    and each part is the formula of those lines, with its number if it
    has one, in a heading too. The lines are the reader's only if they are
    as many as layout's rows (a line break at the end makes none, after
    spaces, weak spacing and what layout ignores, and an element that is
    no piece of the formula keeps its row), and each line draws what
    layout's row draws (`rows_drawn`): layout marks each row of a broken
    equation (`Mark::Start(EquationRow(..))`), and what each draws, on
    every page, is known before the pages are planned (`equation_rows`).
    Otherwise the equation is text. The count is not enough: layout may
    break where the reader does not (a fence around a line break, an
    equation in it), and with as many rows one region could show another's,
    whatever its source (a `let`, an operator's name). Every line must
    tell: one that holds what the reader cannot read may break where the
    reader does not (`context`), so the whole equation is text; its rows
    stay lines of their own, as layout marks them. A part
    that draws nothing but what PowerPoint cannot hold is told, and what draws nothing (hidden) tells nothing. An
    equation that draws no text has nothing to be placed by, and is told. A tag that spans a line break
    (touying's `#hide`) goes on in the next part, and the number takes
    nothing from it, nor from an equation in it.
  - `hide` in an equation is a phantom (`m:phant` with `m:show` off),
    which takes the room Typst lays the hidden piece out in and shows
    nothing: touying hides what a later subslide shows this way. Typst
    keeps a hidden piece's items in their row, so each is a phantom of its
    own, spaced by its class, with its size inside (`script(#hide[..])`
    and `#hide[$script(..)$]` are alike). Neighbouring ones are one
    `m:phant`, in which PowerPoint spaces operators as Typst does in the
    row (a phantom each, an `=` alone, loses its spacing). Alignment
    points and line breaks in it still align and break, and a hidden
    operator takes the hidden start of its operand. A hidden base is a
    group (its tags are items too), which has no limits: its attachments
    are scripts. Limits are judged from the top and bottom attachments
    that are all shown and whose corner is free (a top one also when it
    joins primes there). Hidden glyphs are not in the frame; layout marks
    each hidden frame with its size and baseline (`Mark::Hidden`), so the
    room is known glyph by glyph, on each line a break splits it into.
    It is that of the equation's line (`Line::marks`), wherever in it the
    piece is (a numerator, a limit), or, of an equation of several rows,
    of its row's line, as layout marks the row (a row that is all hidden
    has no line). So no space stands for it beside an
    inline equation, and a display equation is centred with it, and with
    rows that are all hidden, which have no line. The room is the
    equation's whichever paragraph its text goes to, and only where
    PowerPoint shows it as an equation. The fallback leaves out what is
    hidden, and the operators and separators of hidden scripts, indices
    and lines. Spacing at an inline equation's ends, shown or hidden, is
    in the equation: layout marks each piece it gives a line, with that
    spacing and the spacing after it that the paragraph holds as an item
    of its own (after an operator; `Mark::InlineEquation`), and no space
    beside it, nor one for a picture beside it, stands for it again.
    Known limit: the paragraph merges weak spacing after an operator to
    the widest (`$x=#h(1em)#h(1em)$`), and the formula holds both. The piece bounds the line
    too, so spacing at a paragraph's start is no indent, with or without
    a glyph on the baseline (a fraction alone). The rooms' heights tell
    how far an inline equation grows its line in Typst (`Line::reach`,
    `equation_growth`); a hidden part's height counts in its line's ink,
    as PowerPoint keeps room for it (`m:phant`), inline and in display
    equations.
  - Inline equations are one `MathContent` piece in the paragraph, where
    their first item is; a break that layout made inside one is
    PowerPoint's to make. Its size is that of its text
    (`equation_sizes`, as above), and its colour that of most of its
    glyphs. An equation's lines are layout's, as it marks them
    ([export marks](export-marks.md)): each piece of an inline equation
    that layout gives the paragraph (`Mark::Start(EquationPiece)`), which
    the paragraph may break a line between and never in, and each row of
    a display equation (`Mark::Start(EquationRow)`), with its baseline
    (`Context::piece`, `Collector::pieces`). A piece is on one line, at
    its baseline, wherever its glyphs are (a fraction's parts, a raised
    radical sign, a matrix whose assembled delimiters have their
    baselines at their bottom pieces): an inline equation of several rows
    is one piece. The pieces of a line have its baseline, where the
    paragraph aligns them; a piece a line down goes on the next line. A
    display equation's rows are lines of their own, unless they align: an
    equation array is one line, at its first row's baseline. A hidden row
    keeps its room (`m:phant`), so the paragraph is placed by its rows'
    baselines as layout marks them, hidden or not (`display_rows`). Nothing is
    inferred from sources, so content drawn twice (`#let`), show rules
    and rebuilt equations make no difference. An equation without marks
    has its limits and stacked parts told by where they are
    (`over_equation`), and a tall delimiter that is further right goes
    on its line.
    An equation raised with `text(baseline:)` keeps the line's baseline,
    where PowerPoint draws it too. A display equation is a paragraph of
    its own, `m:oMathPara` when nothing else is in it (`jc` `center` for
    several lines, which Typst centres each), centred in the column that
    ends where the box does and starts where a list item's or indented
    block's text does (within 0.25 em: layout centres the equation with
    the space around its fractions), else aligned to the margin it is at.
    Where Typst breaks an inline equation, PowerPoint breaks it too,
    after the same operator, when the box is as narrow as keeps the next
    piece off the line, with the spacing after the piece ending the line,
    which layout gives the paragraph and PowerPoint sets before the next
    piece: their rooms, as layout marks them (`Mark::InlineEquation`,
    `equation_segment`). Measured: `equations` p7 within 1pt.
    Whether PowerPoint breaks inside an equation's delimiters, where
    Typst breaks a fenced body, is not measured.
    PowerPoint sets an inline equation alone on its line as a display
    one, centred in the box (a table cell): a zero-width space after it
    keeps it inline. A delimiter assembled from
    pieces is as wide as its widest piece. Its line is as tall as the
    equation above its baseline, so that the box holds it.
  - Runs and structures carry DrawingML run properties as PowerPoint
    writes them: Cambria Math, the size of the equation's text
    (`equation_sizes`), its colour. The `mc:Fallback` run, for viewers without OMML
    (LibreOffice and Keynote read only it), is the equation as Typst draws
    its characters, with Unicode superscripts and subscripts where they
    have the script's characters, else close to UnicodeMath.
  - Verification: LibreOffice Impress shows only the fallback; LibreOffice
    Writer reads OMML in DOCX, so the deck's equations are checked by
    rendering them in a DOCX (it shows `&` and a `lim` under an `m:func`
    name, both PowerPoint's own forms, less well).
  - Known limits: cancel lines at an angle, matrix augmentation lines and
    `lr(size:)` are not kept. Other `set math.*` rules from outside the
    equation that keep its characters (`cancel(cross:)`, `mat(align:)`,
    `cases(gap:)`) are not seen. A display style set on an inline
    equation from outside it is read only from parts at another size
    (above), and OMML has no display style inline for its large
    operators: one with none moves only its limits (`$sum_i x$`), or reads
    its parts a level too large (`$mat(delim: #none, a)$`, whose one cell
    is at script size). `move` in a show rule moves an equation's glyphs inside
    its tags without a transform (`translate_visual`), which the layout
    does not tell: the equation stays on its line's baseline.
    A line
    break inside delimiters is not kept: Typst sets each line with its own
    part of the fence (`expand_multiline_fence`), which `m:d` cannot. A display
    equation kept as text is its runs in drawing order (a matrix reads by
    column). An absolute `h` in an equation is in em of the equation's own
    `text` size.
- **Code (`raw` blocks):** a monospace text box, with syntax colours as run
  colours and lines as paragraphs. A block with a fill or stroke is a shape
  that holds the code.
  - Code must not wrap where Typst did not: a box (or shape) whose text is
    all code lines (`Code(true)`) does not wrap, even where it is wider than
    its widest line. A line Typst wrapped still wraps.
  - Known limits: the code font is a name, with hints (fixed pitch,
    modern) unless it is a theme font, as in a deck of code only; a
    viewer without it may substitute a font that is not monospace, and
    fonts are not embedded. Wrapped code in an
    auto-width block with a fill is not seated in its shape: the column is
    moved to the page by `settle`, and the shape is drawn behind it.
- **Links** (`link.mbt`):
  - A link's destination is the one layout marks its frames with (the
    `Link` items inside its tagged block). Text inside gets a hyperlink
    on its runs, and shapes and pictures inside get a click action
    (`ShapeHyperlink`); the innermost link wins, and a space between
    runs is linked only when the text on both sides is.
  - A link's own destination is the mark of its own frames: a link
    inside it marks its frames, and is passed over.
  - URLs stay URLs, percent-encoded where a URI cannot hold a character.
    `Position` and `Location` targets (references, outline entries,
    footnotes, `link(<label>)`) are resolved through
    `paged_introspector()`, as in `pdf/link.mbt`, and become jumps to a
    page (`PageLink`), which emit maps to the slide that shows it. A
    target on no page, or on the link's own page (a footnote's marker and
    entry, an outline on its page), is dropped, so an outer link holds. A
    link to another page that merged subslides show goes nowhere: merging
    drops it, and emit drops any link to the slide being written.
  - A text box or a shape whose text is all one link is clicked as a
    whole, and its text keeps its colour: a button, a caption, a line
    that is a link.
  - `Links::page` maps a position to its page; `DeckPlan::slide_of_page`
    maps a page to its slide, which page selection (`--pages`) and merged
    subslides change.
  - A link run keeps Typst's look. PowerPoint draws hyperlinked text in the
    theme's hyperlink colour, underlined, whatever the run says. The colour
    is the run's own with the Office 2019 extension
    `ahyp:hlinkClr val="tx"` in `a:hlinkClick` (office.mbt's
    `with_hyperlink_color(HlinkColorText)`, since `pptx@0.3.0`). The underline can't be turned
    off: PowerPoint 16.115 ignores `u="none"` on hyperlinked text. It draws
    that underline with the run's underline fill, though, so a link Typst
    doesn't underline gets `<a:uFill><a:noFill/></a:uFill>`; an underlined
    link keeps `u="sng"` and the text's colour, or its stroke's paint
    where that is another (above). Measured in PowerPoint
    through the clipboard (`terms` p3, §6.6). Someone who underlines such a
    link in PowerPoint sees no underline until they set its colour.

### 3.5 Presentation features and assembly (`present.mbt`)

- **Assembly.** Create every slide before filling any, so slide links to later
  slides resolve.
- **Touying's marks.** The walker keeps each page's `<pdfpc>` metadata, in
  order. Touying starts every page with `(t: "NewSlide")`, `(t: "Idx")`,
  `(t: "Overlay", v: k)` and `(t: "LogicalSlide", v: n)`; notes are
  `(t: "Note", v: text)`. A page is a later subslide of the page before
  when both show logical slide `n` and its overlay is greater
  (`continues`): touying freezes its slide counter on some slides (a focus
  slide, an appendix), where the overlay starts over.
- **Notes.** A page's notes become its slide's notes, a paragraph per line:
  blank lines before and after each note are dropped, blank lines inside it
  are kept. Several notes on a page are kept in order.
  - Touying turns a note's content into markup text; that text is kept as
    it is (no bold or lists in notes).
  - Not handled: `show-notes-on-second-screen`, which draws the notes on a
    page twice as wide. The page is exported as it is.
- **Sections.** Headings, shown or hidden, are collected per page; not those
  in page furniture or a table, the rest of a heading continued from the
  page before, or those of a later subslide. If some
  page has headings, all of them deeper than the outermost level used, that
  level names sections: the last heading of that level on a page starts a
  section at its slide (a later one on the same slide replaces it). A deck
  of one heading level, or one where every slide repeats its section's
  heading, has no sections. Slides before the first section are in a
  "Default Section", as PowerPoint names it.
- **Titles of subslides.** Touying hides a slide's heading on its first
  subslide only, and hides what comes after a pause, headings too. A later
  subslide looks for the heading that its first subslide's title showed,
  not for its own hidden headings.
- **Subslides.** `#pause`/`#uncover` produce consecutive pages for one
  logical slide.
  - Merging them into one slide with appear animations is **opt-in**
    (`merge_subslides`). Without it, every page is a slide.
  - A run of subslides merges when the last page shows all that the others
    show: same layout and background, and the shapes of each step are
    shapes of the last step in the same drawing order (`covers`), each
    showing the same or fewer of its paragraphs, never fewer than at the
    step before. Links to pages of the run are left out first. A text box
    may grow wider when its paragraphs keep their place (a box that hugs a
    lone display equation spans the column once text is under it); the
    text in a shape may take more of its height.
  - A shape that appears whole at a step is built on that click; a shape
    shown from the first step whose paragraphs appear later has its
    paragraphs built (`build="p"`). PowerPoint animates whole shapes or
    paragraphs, not runs.
  - Otherwise the pages stay slides: a mid-paragraph `#pause`, `#only`
    (which moves content), `#alternatives`, colour-changing covers, shapes
    that change their stacking, a shape that appears on a click with only
    some of its text, and `#touying-equation`. The same applies to a shape
    whose click (a link its text lifts) changes from step to step.
  - The notes of a merged slide are the distinct notes of its pages, in
    order; links to any of its pages go to it.
- **Sections and metadata.** The document title, author, keywords and date go
  into the core properties.
- **Notes pages.** Since `pptx@0.2.1` the notes master has PowerPoint's
  slide-image and notes placeholders, sized for the deck's slides, with 12pt
  notes. Printed notes pages and notes exported to PDF show both, including
  in LibreOffice; with `pptx@0.2.0` they were blank there.

## 4. Integration

- The library function and `doc/` export ship first.
- The CLI (phase V, done):
  - `typst compile talk.typ talk.pptx`, or `--format pptx`; `-` writes to
    stdout like PDF and PNG.
  - `--pages` selects the slides; a link to a page left out goes nowhere.
  - `--creation-timestamp` sets the deck's dates, as for PDF.
  - `internal/cli/help_gen.mbt` stays upstream's scraped text. `port_help`
    (`internal/cli/clap.mbt`) adds `pptx` to the possible formats when the help is
    printed, so regenerating the help needs no change.
- Options: `page_size_policy`, `merge_subslides` (off by default), `strict`
  (warnings become errors).
- There is no "outlines" mode and no fallback DPI.

## 5. Phases

| # | Scope | Days | Difficulty |
| --- | --- | --- | --- |
| 0 | office.mbt APIs (§2.1). Done; released as `pptx@0.2.0` | 7–11 (spent) | Medium–High |
| 1 | Package, `Warned` API, slide sizes, backgrounds, dependency smoke test, assembly with slides created first | 2–3 | Easy |
| 2 | Structure walker (§3.1) with block-tree snapshot tests | 7–11 | Very hard |
| 3 | Text boxes, paragraphs and runs, theme fonts (§3.2) | 6–9 | Hard |
| 4 | Titles (including touying) and layouts, lists | 3–5 | Medium–High |
| 5 | Shape classification, shapes and paint, shapes that hold text | 5–7 | Medium–High |
| 6 | Images, clip-as-crop, links, metadata | 2–3 | Easy |
| 7 | Tables | 4–6 | Medium–High |
| 8 | Equations → OMML | 8–12 | Very hard |
| 9 | Code blocks, notes, sections, opt-in subslide merging | 4–6 | Hard |
| V | Verification harness and CI (§6) | 5–8 | Medium–High |

The MVP is phases 1–6 plus the core of V.

Each phase is reviewed independently before commit. Use a subagent, or
`agy --model claude-opus-5-5-high` in sandboxed read-only mode. Give the
reviewer the diff and the sources, not our conclusions.

## 6. Verification

Pixel comparison doesn't fit, because PowerPoint lays the text out itself.
Verification instead checks structure, content, placement and editability.

### 6.1 Gates (every commit)

```sh
moon fmt
moon check --target native --deny-warn
moon check --target wasm --deny-warn
moon test pptx --target native -j16
```

### 6.2 Block-tree snapshots

The walker (§3.1) is checked by `inspect` snapshots of the block tree for
small focused documents:

- headings, nested lists, enums with `start`, terms;
- tables with spans, repeated headers, rowspans and a cell broken across
  pages;
- figures with captions, floats, footnotes, inline and display math;
- links inside paragraphs, paragraphs split across pages, overlapping styled
  spans across a paragraph break;
- `place`d content, headers, footers and foreground;
- untagged shapes: rect, rounded rect, ellipse, polygon, and a filled box
  holding text;
- a touying slide with a hidden heading and a header title.

This is the main regression net.

### 6.3 Content and structure oracle (`pptx` stage, 2299-case paged corpus, no goldens)

Export each case, re-open it with `Presentation::open`, then check it
against **ground truth taken from the frames, independently of the walker**.
Comparing against the block tree would be circular: a block the walker
drops would be missing on both sides.

- **Text:** for each slide, the text boxes in reading order (plus table
  cells and equation text through `MathZone::plain_text`) equal the page's
  `FrameItem::Text` content, apart from whitespace normalisation.
  - Hidden frames and artifacts are left out only where the exporter drops
    them on purpose (for example a touying header title that moved to the
    placeholder).
  - Nothing is lost or duplicated.
- **Structure:**
  - the number of headings equals the number of titles plus heading
    paragraphs;
  - list items, levels and numbering match;
  - tables match in rows, columns, spans and cell text;
  - every equation is present as `MathContent`;
  - links match: URL or slide, through `hyperlink_target`.
- **Native output (lint):**
  - pictures appear only for author images;
  - no glyph outlines, so no `custGeom` inside text runs;
  - no decoration drawn both as a run property and as a shape;
  - no shapes of zero or negative size;
  - shape ids are unique, and every `r:id` resolves;
  - no slide is over 56 in;
  - every warning comes with a reason.
- **Placement:**
  - each block's `off`/`ext` matches its Typst bbox within a tolerance, after
    the first-line offset (§3.2) and in the slide's coordinates for rotated
    groups;
  - text boxes may be taller than their bbox, within the slack allowed;
  - no unintended overlap between text boxes.

**Implemented (phase V, `tests/runner/pptx_stage.mbt`).** The deck is
re-opened as a raw OPC package, not through the typed model, so the model
cannot hide anything.
- Text is compared as a multiset of letters and digits per page and slide,
  not in reading order. Reading order and drawing order differ on purpose,
  and spaces, punctuation and list markers are where the two sides
  legitimately differ. On the slide side it counts runs and OMML text,
  letter and digit `a:buChar` bullets, and the numbers PowerPoint draws for
  `a:buAutoNum`, rendered per scheme. Numbers continue per level of a text
  body while the scheme and its `startAt` stay the same. A shallower or an
  unnumbered paragraph, an empty one included, restarts them. It skips the
  `mc:Fallback` of equations, nested or empty ones included, and phantoms
  with `m:show` off, which show nothing. Mathematical
  alphanumerics count as their plain letters. On the page side, an item
  that shares clusters counts only its own text (`Mark::OwnText`). The
  runner independently excludes ink wholly outside a clipping frame's
  control-point bounds, checking the glyph box in frame coordinates.
- The lints that are implemented:
  - unique shape ids, the slide tree's own included, outside equation
    fallbacks, which repeat their shape as PowerPoint does;
  - every `r:embed`/`r:id`/`r:link` resolves, and every internal target
    part exists;
  - notes slides are linted like slides;
  - no shape of zero or negative size;
  - no more pictures than images;
  - a slide size between 1 and 56 in;
  - no warning without a message.
- Not yet: the structure counts (headings, list levels, table spans, links)
  and the placement checks. Both need ground truth from the frames
  (tags), and are follow-ups.
- `tests/runner/pptx_stage_wbtest.mbt` tests the oracle itself, on local
  documents in the EDSL's world, so it needs no test data. That includes
  slides with injected faults that each lint must catch.

- **First corpus run:** 2279 of 2299 passed. The 20 failures were real
  export bugs, all fixed: text of a negative size got a box of negative
  height; lines of no length became connectors of no size (now what their
  caps draw: a dot, a square or nothing); a bibliography's labels were
  dropped, as its entries were not a list, nor attached to it when its
  grid broke across pages (the walker now resolves an internal grid's
  cells to the block around them). The stage now passes in full and runs
  in CI (`scripts/ci/stages.tsv`), with no known failures.

Wire it without goldens, like the `recompile` and `edsl` stages. Run it in
release mode and record its time. Add its count to `scripts/ci/stages.tsv`.
Allowed failures go to `known_failures/pptx.txt`, only in listed
categories (expected degradations such as tiling or conic gradients), so a
regression can't hide there.

### 6.4 Fit check (text re-wrap risk)

Re-laying out the boxes with Typst's own engine would prove nothing: Typst
breaks lines optimally and PowerPoint greedily, and their line heights
differ. Instead:

- Lay out each exported text box with office.mbt's pagelayout DrawingML text
  layout (`pagelayout/pptx/text.mbt`). It models `spcPts`/`spcPct` line
  heights, bullets and greedy wrapping. Use it from the test harness only.
- Check that the line count matches Typst's and the text fits in the box.
- Add a cheap invariant for every box: width at least the widest Typst line,
  and height at least the measured text height plus the first-line offset.

PowerPoint can still differ. That is measured in §6.6.

### 6.5 Schema validation

office.mbt's OpenXML SDK validator (`scripts/validate_pptx.sh`, Office2021,
DocumentFormat.OpenXml 3.0.2, .NET 8 through `ensure_dotnet.sh`) must report
zero errors on:

- the touying decks;
- the showcase pages;
- one probe per feature.

It covers `mc:AlternateContent`/OMML.

**Decided and done (phase V):** the validator is vendored, pptx-only, as
`tests/pptx/validator`, and runs strictly, with no baseline of accepted
errors. CI needs only .NET 8 (`actions/setup-dotnet`), not a second
repository.
- `tests/pptx/*.typ` holds one probe per feature area: text and runs,
  lists, math, tables, shapes, images and links, code, and a deck with
  notes and sections.
- `scripts/ci/pptx_validate.sh` exports each probe with the CLI and
  validates it. A probe that exports with a diagnostic fails too. It also
  exports the deck probe in local time (a UTC offset in the dates) and with
  `--pages`. The `pptx` CI job runs it, and `required` depends on it.
- The validator's NuGet graph is pinned by `packages.lock.json` and
  restored in locked mode, with `setup-dotnet`'s cache.
- Not covered: merged subslides' `p:timing`, since the CLI has no option
  for merging. The touying decks of §6.6 were validated with office.mbt's
  validator in phase 9.
- A deck with an undeclared attribute injected fails it, so the check is
  live.

### 6.6 Real decks in real viewers

- **Corpus:** the 12 touying decks that compile (`error-heading-level.typ`
  fails on purpose), plus a few hand-written lecture and report decks.
- **Fonts:** the bundled fonts have no sans-serif face, and touying themes
  ask for sans fonts. Render the corpus with a pinned font set available to
  both our `render` stage and LibreOffice (for example the bundled fonts plus
  a pinned sans family). Otherwise LibreOffice substitutes fonts and the
  comparison measures that instead.
- **Automated:** LibreOffice headless with an isolated profile and the pinned
  fonts renders the decks to PNG. (Phase 3 used this by hand: with fonts
  both sides have, LibreOffice 26.8 breaks every line where Typst did,
  justified and hyphenated text included, and puts baselines within 1pt
  of Typst's once the descent is its own 0.2em (§3.2). It needs
  `FONTCONFIG_FILE` pointing at the system font folders, or it
  substitutes every font. Keynote's scripting stalls on its
  import dialog, so it stays manual.)
  - Compare against the `render` stage with a loose SSIM threshold and
    per-box overlap checks, to catch gross layout errors and overflowing
    text.
  - Report the line-break difference rate per deck.
  - `handout-notes.typ` is compared with second-screen notes off.
- **WPS Office (Mac, free):** `wpscli ppt2pdf <deck> -o <pdf>` renders a
  deck headlessly with WPS's own layout engine, closer to PowerPoint's than
  LibreOffice's (phase 9 used it by hand on the touying deck: text, lists,
  code, tables and the focus slide all match Typst's page). Its limits:
  - it is sandboxed and reads only folders such as `~/Downloads`;
  - it draws OMML only with a math font it has: name `Cambria Math` and it
    shows boxes, and even with its own `DejaVu Math TeX Gyre` it leaves out
    n-ary operators and radicals, so equations are checked elsewhere;
  - `--output-type notes-pages` prints an outline instead, so notes pages
    are checked with LibreOffice
    (`impress_pdf_Export:{"ExportOnlyNotesPages":...}`).
- **PowerPoint itself (macOS, opt-in, `scripts/pptx_powerpoint.sh`):**
  the measurements of §3.2 and §3.4, made by hand in PowerPoint 16.115,
  are now fixtures (`tests/pptx/fidelity/`). Each exports a PDF and a deck
  with PowerPoint's own fonts (`DFonts`). PowerPoint opens the deck and
  copies each slide to the clipboard as PDF (its scripted "save as PDF"
  hangs in the sandbox). Then each page's ink bands (lines, equations,
  rules) are compared with Typst's, their top and bottom within 1pt and
  their left and right ink within 2pt. It also writes a side-by-side PNG
  per fixture, and fails on a regression against the recorded
  `tests/pptx/fidelity/results.txt`. It needs PowerPoint, so it is not in
  CI. First run: 9 of 24 pages pass. Exact spacing was 1 to 2pt off for
  Cambria, Arial and Verdana, display equations sat 3 to 9pt low, and
  table rows grew. Measured there, whole-point layout (§3.2), the
  equation line (§3.4) and the row rule (tables) bring it to 15 of the
  24, and the `lines` fixture records them: 22 of 36 pages pass, 23 since
  links keep Typst's look (§3.4). The
  rest are PowerPoint's own math layout and the limits of whole points;
  `tests/pptx/README.md` lists them.
  The touying decks of the corpus run through it too, in fonts PowerPoint
  has: 186 of 354 pages passed at first. They found numbered and paused
  equations in touying falling back to text (fixed), and outlines and
  navigation drawn in PowerPoint's hyperlink colour, underlined (fixed,
  §3.4).
- **Merged subslides:** the merged slide must match the last page of its run,
  and the plan's builds are snapshot-tested (`present_wbtest.mbt`). That
  each click shows what the matching page shows is checked by hand in a
  slide show.
- **Manual, before each release:** open the decks in PowerPoint (Mac and
  Windows), Keynote and Google Slides. Checklist:
  - no repair prompt;
  - the title is in the title placeholder ("Reset slide" keeps it);
  - bullets indent and outdent with Tab, and keep their style;
  - table cells can be edited;
  - equations open in the equation editor;
  - links work;
  - notes are present;
  - changing the theme fonts restyles the text;
  - no text overflows;
  - hyphenated lines break at their soft hyphens, which are invisible
    elsewhere;
  - a justified line that ends in `<a:br>` is not stretched (else forced
    breaks in justified paragraphs become new paragraphs);
  - `marL`/`indent` of an `rtl="1"` paragraph apply at its right;
  - the first baseline is where §3.2 puts it (PowerPoint's descent is
    measured: a quarter of the line). Still to measure: a line with a
    subscript run, which in LibreOffice sits about 2pt higher at 18pt,
    probably because the lowered run's descent counts;
  - a line with a soft-hyphen break is spaced like the others
    (LibreOffice puts the line after one about 2pt lower);
  - numbering (§3.4): a box's paragraphs with one scheme and start at a
    level count on through deeper levels and restart after a `buNone`
    paragraph at that level, and `circleNumDbPlain` counts to 10 (or to
    20: then allow ⑪ to ⑳);
  - a bullet without `buFont` is drawn in the text's font, and a number
    takes the first run's weight and slant;
  - a label kept as text lines up the item's text at the margin through
    its tab;
  - a title placeholder keeps its look after "Reset slide" except for its
    position, and after applying another theme;
  - shapes (§3.4): a linear gradient with `scaled="0"` runs from corner to
    corner of a wide shape at the angle Typst draws; a radial gradient
    (`path="circle"`) reaches the corners and stretches with the shape;
    round-capped dashes keep their caps within the dash; text in an
    ellipse or a rounded rectangle starts at its text rectangle; which
    fill rule a `custGeom` path with overlapping subpaths uses (warn on
    the other).
- **Editability A/B (once per milestone):** for one touying deck, rebuild it
  by hand in PowerPoint and compare the shape counts, placeholders used and
  text-box counts with the exported deck.

### 6.7 Release and performance

- `scripts/ci/package_smoke.sh` calls the pptx export on native and wasm.
- Benchmark `bench/long.typ` (24 pages) and the 43-page deck from
  `moonx bench/mkdeck.mbtx` (generated in the benchmark step). Record export
  time, zip size, and shapes per slide (a lower count is more human-like).

## 7. Open decisions

1. ~~Release `pptx@0.2.0`.~~ Done: office.mbt #676 and #677.
2. ~~Subslide merging.~~ Decided in phase 9: opt-in, merging whole shapes
   and paragraphs (§3.5). A slide that cannot merge stays one slide per
   page without a warning: that is the export's normal output.
3. Weights other than regular and bold: use the full face name (exact, but
   depends on installed fonts) or round to regular/bold (portable)?
4. ~~Equations: keep `MathItem`s per equation during layout, or convert
   from `EquationElem.body`?~~ Decided in phase 8: from the body, checked
   against the layout (§3.4). Keeping items would make the export an output
   of layout, tied to its caches; the drawing settles what the body leaves
   open (limits, delimiters, the number). Revisit if styles from outside
   equations that keep their characters turn out to matter in real decks.
5. CLI timing. Recommendation: library and `doc/` first.
