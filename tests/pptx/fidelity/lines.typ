// PowerPoint lays text out in whole points (docs/pptx-export-plan.md §3.2):
// pages 1–3 are twelve-line paragraphs at pitches of 14.45, 15.71 and
// 16.55pt, which PowerPoint rounds; pages 4–8 are display equations between
// two lines of text, whose lines PowerPoint sizes itself (§3.4); page 9 is
// a table of rows too low for PowerPoint's lines, which would grow them;
// page 10 is text at the bottom and the middle of rows taller than it.
#set page(width: 16cm, height: 9cm, margin: 1cm)
#set text(font: "Calibri", size: 14pt)
#let twelve = range(12).map(i => [Line #(i + 1) of twelve]).join[ \ ]

#for leading in (0.4em, 0.49em, 0.55em) {
  page(margin: 0.5cm, par(leading: leading, twelve))
}

#set text(size: 20pt)
#show math.equation: set text(font: "Cambria Math")
#for eq in ($ x $, $ x^2 $, $ 1/2 $, $ (x) $, $ sum_(i=1)^n i $) {
  page[Line above: #eq Line below.]
}

#set text(size: 16pt)
#table(
  columns: (1fr, auto),
  inset: (x: 5pt, y: 2pt),
  stroke: none,
  ..range(8).map(i => ([Row #(i + 1) in a short table], [#(i + 1)])).flatten(),
)

#pagebreak()
#table(
  columns: 1fr,
  rows: (32pt, 32pt, 32pt, 32pt, 52pt),
  stroke: none,
  align: (x, y) => if calc.odd(y) { horizon } else { bottom },
  [Bottom row],
  [Middle row],
  text(24pt)[Bottom at 24],
  text(24pt)[Middle at 24],
  [Two lines \ at the bottom],
)
