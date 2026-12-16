// The final word just misses, exactly fits, then has room to spare.
// Use the measured text width so this boundary follows the actual font.
// The separate footer exposes an unexpected extra line.
#set page(width: 540pt, height: 280pt, margin: 30pt)
#set text(font: "Calibri", size: 24pt)
#let message = [Flight 218 departs from *Gate Eleven*]
#context {
  let fit = measure(message).width
  for delta in (-1pt, 0pt, 1pt) {
    page[
      #block(width: fit + delta, message)
      #place(bottom + left)[Boarding closes at 14:05]
    ]
  }
}
