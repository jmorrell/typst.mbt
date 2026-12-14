// Raised and lowered text (docs/pptx-export-plan.md §3.2): page 1 is
// subscripts, superscripts and a footnote marker, which PowerPoint raises
// and lowers itself; page 2 is words that `text(baseline:)` raises and
// lowers, which the export sets on the line's baseline with a warning
// (DrawingML has no shift that keeps a run's size); page 3 is a line all
// raised, on its own baseline, and a fraction in a raised box between two
// lines, whose line keeps the text's height.
#set page(width: 16cm, height: 9cm, margin: 1cm)
#set text(font: "Calibri", size: 20pt)
#show math.equation: set text(font: "Cambria Math")

Water is H#sub[2]O and energy is E = mc#super[2], \
with a note#footnote[A footnote.] and x#super(typographic: false)[n] \
in the lines of one paragraph.

#pagebreak()
A plain line above. \
Na#text(baseline: -0.5em)[+] ions and a #text(baseline: 0.3em)[lowered] word \
A plain line below.

#pagebreak()
#text(baseline: -0.3em)[A line all raised]

A line above. \
Text A #box(baseline: -0.95em)[$a/b$] B \
A line below.
