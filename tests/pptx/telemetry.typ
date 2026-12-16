// A panoramic chart made of editable shapes and text. Check colour interpolation
// against the two solid endpoint swatches and inspect labels at both ends.
#let low = rgb("031039")
#let high = rgb("0c2862")
#let sample = (4, 2, 8, 5, 6, 11, 9, 7, 3, 5, 8, 12)
#let panel(w, h) = page(width: w, height: h, margin: 0pt)[
  #set text(size: 14pt, fill: white)
  #place(top + left, rect(
    width: w, height: h, stroke: none,
    fill: gradient.linear(high, low, angle: 90deg),
  ))
  #place(top + left, dx: 16pt, dy: 12pt)[*Hourly load*]
  #place(top + right, dx: -16pt, dy: 12pt)[UTC]
  #for (i, value) in sample.enumerate() {
    let pitch = (w - 32pt) / sample.len()
    let x = 16pt + i * pitch
    let bar = (h - 90pt) * value / calc.max(..sample)
    place(bottom + left, dx: x, dy: -28pt, box(width: pitch)[
      #align(center)[
        #value
        #v(4pt)
        #rect(width: pitch * 62%, height: bar, fill: aqua, stroke: none)
      ]
    ])
  }
  #place(bottom + left, dx: 16pt, dy: -10pt, rect(
    width: (w - 32pt) / 2, height: 6pt, fill: high, stroke: none,
  ))
  #place(bottom + right, dx: -16pt, dy: -10pt, rect(
    width: (w - 32pt) / 2, height: 6pt, fill: low, stroke: none,
  ))
]
#panel(720pt, 240pt)
