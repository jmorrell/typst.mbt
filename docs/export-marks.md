# Export marks

Frames may carry marks (`@library.Mark`, the frame item `Mark`), which are
not upstream. A mark states structure that layout builds, where it builds
it, for an exporter that needs that structure and could otherwise only
infer it from the glyphs. The PPTX exporter is the first such exporter.

## Why

An editable export needs more than what is drawn. It must know which items
are an equation's number, or how much room a hidden piece takes. Typst's
frames do not record this, and upstream's exporters do not need it. The
PDF exporter's tagging, for example, keeps the number inside the formula.
Inferring such structure from spans, characters or geometry fails whenever
a show rule, a captured value, a rebuilt equation or a font changes what
the inference relies on. Only layout knows for sure, so layout states it.

## The contract

- **A mark changes nothing upstream does.**
  - It draws nothing. It is not introspectable: the introspector, queries
    and counters do not see it.
  - Renderers and PDF tagging skip it.
  - `Frame::hide` keeps it, as it keeps tags, but a `Hidden` mark: what
    is hidden takes the room of the whole frame now, which `modify_frame`
    marks. It drops `OwnText`, `Underline`, `BidiLevel` and `CjkSpacing`
    with their text. An `InlineEquation` mark stays with its piece.
  - A transform that layout skips on a frame with nothing else to group
    still moves its marks (`Frame::transform_marks`).
- **Layout decides as if there were no marks.**
  - `Frame::is_empty` and `Frame::content_len` leave marks out.
  - Inlining (`should_inline`), the empty-frame checks of grid and list
    layout, and the migratable flow items do the same.
  - So a frame inlines, groups and tests empty as upstream's does.
- **The frame dump leaves marks out.** Stages that compare frames with
  upstream (`paged`, the SVG and PDF stages) compare upstream's frames.
  Their counts and byte-identical counts must not change when a mark is
  added.
- **Marks are frame data.** They are cached and replayed with their
  frames, so incremental compilation needs nothing new. A frame's
  fingerprint and its equality leave them out: identities derived from it
  (the location of an element that holds a tiling) are upstream's, and so
  are the paints and strokes layout compares. So nothing that caches by a
  frame's fingerprint may depend on its marks.
- **A pair is balanced in its frame.**
  - `Start(kind)` and `End(kind)` come in pairs within one frame, and
    the marks between them are balanced too. An `End` ends the last open
    `Start` of its kind.
  - Tags between them need not be: a tag in an equation may span its line
    breaks, and so the regions it is broken across. An exporter takes the
    blocks open at a part's end on into the next part, and those open at
    a number's start on past it, one list for each number open (a
    numbering may hold a numbered equation; the PPTX walker does).
  - Inlining moves the items of a frame together, so a pair stays balanced
    in whatever frame it ends up in. One region's pair never reaches
    another's.
- **Marks go where their frame goes.** Where layout drops a frame as
  empty, its marks go with it. A mark is pushed into the frame whose
  structure it states, never into one that layout may discard.

## Marks

| Mark | Where | States |
| --- | --- | --- |
| `Start(EquationNumber)` … `End(EquationNumber)` | `add_equation_number`, around the number's frame | the items of a numbered equation's number, in each region |
| `Start(EquationPart(first~, end~, rows~))` … `End(..)` | `layout_equation_block`, around each region's frame of an equation broken across regions | the rows `first..end` of the `rows` that layout breaks the equation into; an empty region holds none |
| `Start(EquationRow(row))` … `End(..)` | `layout_equation_block`, in each row's frame of a display equation, on its baseline, before the regions' frames are built | the items of the row with that index among the equation's rows, and the row's baseline |
| `Start(EquationPiece(piece))` … `End(..)` | `layout_equation_inline`, around the items of each frame it gives the paragraph | the items of the piece with that index among the equation's pieces: the paragraph may break a line between pieces, never in one, and inlines a small piece's items into the line |
| `Start(Line(index, baseline, empty, dir, mandatory))` … `End(..)` | `commit`, around the items of each line of a paragraph (also of a math text that `layout_math_text` lays out as one), at the line's top left and bottom right corners | the items layout set on that line, the paragraph's line `index`, 0 for its first, the line's extent, and its `baseline` below its top: where the line's text is unless raised or lowered; `empty`: the size of its text if it draws nothing (an empty line, as tall as that text's edges); `dir`: the paragraph's direction, its language's or `text(dir:)`, whatever text in other directions it holds; `mandatory`: whether a mandatory break ends the line (a forced break, a newline or the paragraph's end), not the next word's width. A paragraph laid out in the line (an inline box's, a math text's) has its own lines inside |
| `Start(Column(width))` … `End(..)` | `page_contents`, at the top left and top right corners of each column's frame of a page or a `columns` element laid out in several, before the frame is pushed (and maybe inlined) into the frame of all of them | the items layout laid out in that column, `width` wide |
| `Hidden(size, baseline)` | `modify_frame`, after `Frame::hide` | content of that size and baseline was laid out here and hidden; its top left corner is at the mark |
| `Start(Shift(shift))` … `End(..)` | `ShapedText::build`, around the items of a shaped text whose baseline shift (`text(baseline:)`) is not zero | the items that the shift moves `shift` down; what shaping moves (a mark over a letter) is in their positions too, so an exporter tells a shifted text from a shaped one by this |
| `InlineEquation(size, baseline, after, shift)` | `layout_equation_inline`, in each frame it gives the paragraph | the room of that piece of the equation on its line, with the spacing at its ends; its top left corner is at the mark. `after`: the spacing after it that layout gives the paragraph as items of their own (after an operator), merged as the paragraph merges them, which a line's end trims. `shift`: how far below that baseline its glyphs are, the text's baseline shift (`text(baseline:)`) that each glyph takes |
| `OwnText(start, end, rise)` | `ShapedText::build`, before a text item that shares clusters with another item of the run, or that the font raised (a glyph of a cascading Nastaliq word) | the part of the next item's text, by UTF-8 offsets, that is its own: a cluster whose glyphs fall in several items (a letter and its raised accent, a base and a mark from a fallback font) is the own text of the item with the glyph of it that advances most, of those the font has (not tofu), the first of those (it may come later, right to left); empty if none of its text is its own, and the item keeps its room; all of it for a raised item that shares none. The item is drawn `rise` above its run's baseline (its glyphs' y offset, which layout puts in its position, without a synthesized sub- or superscript's shift, which raises the whole run) |
| `Underline(stroke)` | `ShapedText::build`, before each text item of a run that an underline decorates | the next item is underlined, with the `stroke` that `decorate` draws (its paint and thickness resolved, the innermost underline's of several that draws one: not of no thickness), also where evasion leaves no piece of the line under it; no mark where no underline applies (a show rule replaced it). `Frame::hide` drops it with its text |
| `BidiLevel(level, offset)` | `ShapedText::build`, before each text item of a run at a bidi level other than 0, after its `Underline` mark and before its `OwnText` mark | the next item is at that embedding level, right to left where it is odd, as the paragraph's direction, a span in another or the Unicode bidi algorithm resolved it (a number in Arabic text in English: 2), which a neutral character alone (a bracket at the edge of such a span) does not tell; in a line, the level of the visual run it is in (`collect_range`), so a line's trailing whitespace is at the paragraph's (rule L1). Its text starts at byte `offset` of its paragraph's text. A line's items are in logical order (`commit` sorts them so, as upstream does for introspection), but each text's glyphs and items are in visual order, and so are the pieces of one text that the line's end splits: the offsets give the reading order of right-to-left texts drawn one after another. `Frame::hide` drops it with its text |
| `CjkSpacing(boundary, gap)` | `ShapedText::build`, before the other marks of the next text item | Signed spacing after `boundary` glyphs. Zero means before the first glyph. A positive CJK-Latin gap uses the ideograph’s size and disappears at a break. A negative value records the space layout removed at a line edge or between punctuation marks. Tracking and justification stretch are separate. |

## Adding a mark

1. Add the variant or kind to `@library.Mark`, with what it states and
   where it is pushed.
2. Push it in layout, in the frame whose structure it states.
3. Handle it where the compiler asks: every match over frame items must
   decide. Skip it unless the code is an exporter that reads it.
4. Check parity: the `paged`, `svg`, `svg-replay`, `pdf-semantic`,
   `pdf-semantic-replay`, `pdftags`, `render` and `recompile` stages keep
   their counts.
5. Add it to the table above.
