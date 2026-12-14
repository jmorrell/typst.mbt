// Text in columns (docs/pptx-export-plan.md §3.2): each column's text has
// its column's width, so PowerPoint wraps its lines where Typst did and
// does not pull a word up across the gutter.
#set page(width: 16cm, height: 9cm, margin: 1cm)
#set text(font: "Calibri", size: 14pt)
// 1: a page in two columns, a paragraph flowing from the first into the
// second.
#page(columns: 2)[
  #lorem(70)
]
// 2: a `columns` element: a list, and a centred line and text in the
// second column; text across the page below it.
#columns(2)[
  - First point of the list
  - Second point, a little longer than the first one
  - Third point
  #colbreak()
  #align(center)[A centred line]
  Text in the second column, long enough to wrap a few times within it.
]
Text below the columns, across the whole width of the page.
