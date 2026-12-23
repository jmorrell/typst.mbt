///|
/// A colour as `#rrggbb`, with `/aa` when it is not opaque.
fn rgba_str(c : Rgba) -> String {
  let hex = (n : Int32) => {
    let s = n.to_string(radix=16)
    if s.length() < 2 {
      "0" + s
    } else {
      s
    }
  }
  let alpha = if c.a == 255 { "" } else { "/" + hex(c.a) }
  "#\{hex(c.r)}\{hex(c.g)}\{hex(c.b)}\{alpha}"
}

///|
fn FillPlan::describe(self : FillPlan) -> String {
  let stops = (stops : Array[StopPlan]) => {
    stops.map(s => "\{rgba_str(s.color)} \{num(s.position)}%").join(", ")
  }
  match self {
    SolidPlan(c) => rgba_str(c)
    LinearPlan(angle, s) => "linear \{angle}deg [\{stops(s)}]"
    RadialPlan(cx, cy, s) => "radial at \{cx},\{cy} [\{stops(s)}]"
  }
}

///|
async test "a radial gradient past the box is cut at its corner" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(rect(width: 60pt, height: 60pt, fill: gradient.radial(white, red, radius: 100%, space: rgb)))
        #|#place(dx: 80pt, rect(width: 60pt, height: 60pt, fill: gradient.linear((red, 0%), (red, 50%), (blue, 50%), (blue, 100%))))
      ),
    ),
    content=(
      #|rect 20,20 60x60 fill radial at 0.5,0.5 [#ffffff 0%, #ff7971 100%]
      #|rect 100,20 60x60 fill linear 0deg [#ff4136 0%, #ff4136 50%, #0074d9 50%, #0074d9 100%]
      #|
    ),
  )
}

///|
async test "flat fills and a user stop away from the midpoint keep their stops" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(rect(width: 60pt, height: 40pt, fill: gradient.linear(black, black)))
        #|#place(dx: 80pt, rect(width: 60pt, height: 40pt, fill: gradient.linear((black, 0%), (white, 30%), (blue, 100%), space: rgb)))
      ),
    ),
    content=(
      #|rect 20,20 60x40 fill linear 0deg [#000000 0%, #000000 100%]
      #|rect 100,20 60x40 fill linear 0deg [#000000 0%, #ffffff 30%, #0074d9 100%]
      #|
    ),
  )
}

///|
async test "a tiling of lines fills with its average colour" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#rect(width: 60pt, height: 40pt, fill: tiling(size: (5pt, 5pt))[#place(line(start: (0%, 100%), end: (100%, 0%), stroke: 1pt + blue))])
      ),
    ),
    content=(
      #|rect 20,20 60x40 fill #0074d9/48
      #|warning: PowerPoint has no equivalent of a tiling (the shape is filled with the tiling's average colour)
      #|
    ),
  )
}

///|
async test "an odd dash array repeats, and caps close gaps narrower than the line" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(line(length: 100pt, stroke: (thickness: 2pt, dash: (4pt, 1pt, 6pt), cap: "round")))
      ),
    ),
    content=(
      #|line 20,20 100x0 stroke #000000 2 dash 3,0,4,1,1.5,2
      #|
    ),
  )
}
