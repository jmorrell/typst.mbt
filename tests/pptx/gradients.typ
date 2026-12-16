// Compare each strip against Typst's PDF at the same size. The solid
// squares at both ends show the endpoint colours on the same background.
#set page(width: 600pt, height: 320pt, margin: 0pt, fill: white)
#let navy = rgb("0c2862")
#let ink = rgb("031039")
#let strips = (
  gradient.linear(navy, ink),
  gradient.linear(navy, navy),
  gradient.linear(black, white, space: rgb),
  gradient.linear(red, blue, space: rgb),
  gradient.linear(rgb("ff000040"), rgb("0000ffbf"), space: rgb),
  gradient.linear(rgb("0c286200"), ink, space: rgb),
  gradient.linear((navy, 0%), (blue, 30%), (ink, 100%), space: rgb),
  gradient.linear((red, 0%), (red, 50%), (blue, 50%), (blue, 100%)),
)
#for (i, g) in strips.enumerate() {
  let swatch(x, width, paint) = place(top + left, dx: x, dy: i * 40pt,
    rect(width: width, height: 40pt, fill: paint, stroke: none))
  swatch(0pt, 40pt, g.sample(0%))
  swatch(40pt, 520pt, g)
  swatch(560pt, 40pt, g.sample(100%))
}
