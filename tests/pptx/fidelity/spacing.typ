// Line spacing and first baselines (docs/pptx-export-plan.md §3.2): each
// page sets one Office font at 12, 24 and 48pt with Typst's default
// leading (exact spacing in the deck), then with wider leading.
#set page(width: 16cm, height: 9cm, margin: 1cm)
#let sample(font) = page[
  #set text(font: font)
  #par(text(size: 12pt)[#font at 12pt, first line \ second line with descenders gjpqy])
  #par(text(size: 24pt)[#font 24pt Hxg \ second line gjp])
  #par(text(size: 48pt)[Hxgjp \ Hxgjp])
]
#sample("Aptos")
#sample("Calibri")
#sample("Cambria")
#sample("Times New Roman")
#sample("Arial")
#sample("Consolas")
#sample("Verdana")

// Wider leading.
#set text(font: "Calibri", size: 18pt)
#par(leading: 1em)[Leading 1em, first line \ second line \ third line]
#par(leading: 1.5em)[Leading 1.5em, first line \ second line \ third line]

// A paragraph that wraps where PowerPoint wraps it again.
#pagebreak()
#set text(font: "Aptos", size: 16pt)
#lorem(60)

// Relative spacing: a paragraph holding an inline equation is spaced as a
// percentage of PowerPoint's 1.2em single line. Scripts fit in the line.
#pagebreak()
#show math.equation: set text(font: "Cambria Math")
#for (font, size) in (("Aptos", 16pt), ("Times New Roman", 20pt), ("Verdana", 14pt)) [
  #set text(font: font, size: size)
  #font with $x^2 + y_1$ inline, \
  then $e^(i pi)$ on the second line.

]

// A fraction is taller than the line: Typst lets it reach into the leading,
// PowerPoint grows the line.
#pagebreak()
#for (font, size) in (("Aptos", 16pt), ("Times New Roman", 20pt)) [
  #set text(font: font, size: size)
  #font with $a/b$ inline, \
  then the second line.

]

// One-line paragraphs, each with an inline structure: where PowerPoint puts
// each line follows from how far the line above reaches below its baseline
// and this one above (docs/pptx-export-plan.md §3.2).
#pagebreak()
#set text(font: "Aptos", size: 16pt)
Fraction $a/b$ alone.

Binomial $binom(n, k)$ here.

Matrix $mat(1, 0; 0, 1)$ inline.

Scripts $x_i^2$ together.

Nested $1/(1 + 1/x)$ deep.
