// Outlines: leader dots and indented entries (docs/pptx-export-plan.md §3.2).
#set page(width: 16cm, height: 9cm, margin: 1cm)
#set text(font: "Aptos", size: 16pt)

// 1: Typst's outline, three levels, numbered.
#set heading(numbering: "1.1")
#outline(depth: 3)

#pagebreak()
// 2: entries made by hand as touying's outlines make them: a box that
// fills the line with dots, indented by level.
#for (level, body, page) in ((1, [Introduction], 2), (2, [Pauses and lists], 3), (2, [Two columns], 5), (1, [Conclusion], 9), (2, [Summary], 10)) {
  block(above: 0.6em, below: 0.6em, pad(left: (level - 1) * 1.5em)[
    #body#box(width: 1fr, inset: (x: .2em), repeat[.])#page
  ])
}

#pagebreak()
= Introduction
== Background
=== Earlier work
== Method
= Results
