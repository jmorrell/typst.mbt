// Repeated rows amplify a fraction of a point of growth. The last
// rule and the text above it should stay level with the Typst PDF.
#set page(width: 360pt, height: 400pt, margin: 20pt)
#set text(font: "Calibri", size: 24pt)
#table(
  columns: (1fr, 90pt),
  rows: (31pt,) * 10,
  align: horizon,
  stroke: (x: none, y: 0.5pt),
  inset: (x: 4pt, y: 2pt),
  ..range(10).map(i => ([Item #(i + 1)], [#(120 - i)])).flatten(),
)

#pagebreak()
#set text(font: "Arial", size: 16pt)
#set par(leading: 0.28em)
#table(
  columns: (1fr, 90pt),
  rows: (36pt,) * 9,
  align: horizon,
  stroke: none,
  inset: (x: 5pt, y: 3pt),
  ..range(9).map(i => ([Departure \ Platform #(i + 1)], [East])).flatten(),
)
