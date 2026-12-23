// Shapes for focused documents: their geometry, placement, paint and the
// text inside them, in drawing order. Lengths are in points.

///|
async fn shapes(markup : String, files? : Map[String, Bytes]) -> String {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(files?),
  )
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let document = report.unwrap()
  let warnings = Warnings::new()
  let plan = plan_deck(
    document.info(),
    walk(document),
    PptxOptions::default(),
    warnings,
  )
  let out = StringBuilder()
  for i, slide in plan.slides {
    if plan.slides.length() > 1 {
      out.write_string("slide \{i + 1}\n")
    }
    for shape in slide.shapes {
      match shape {
        TextBox(text) => out.write_string("text \{quoted(text)}\n")
        Geom(geom) => dump_geom(geom, out)
        Picture(picture) => dump_picture(picture, out)
        Table(table) => dump_table(table, out)
      }
    }
  }
  for warning in warnings.diagnostics() {
    let hints = warning.hints.map(h => " (\{h.v})").join("")
    out.write_string("warning: \{warning.message}\{hints}\n")
  }
  out.to_string()
}

///|
/// A box's text, quoted.
fn quoted(text : TextBoxPlan) -> String {
  let s = text.paragraphs
    .map(par => {
      par.pieces
      .filter_map(piece => {
        match piece {
          Run(run, _) => Some(run)
          Math(equation, _) => Some("$" + linear(equation.formula) + "$")
          _ => None
        }
      })
      .join("")
    })
    .join("/")
  "\"\{s}\""
}

///|
fn kind_text(kind : GeomKind) -> String {
  match kind {
    RectGeom => "rect"
    RoundRectGeom(adj) => "roundRect \{adj}"
    EllipseGeom => "ellipse"
    LineGeom => "line"
    CustomGeom(ops) => {
      let path = ops
        .map(op => {
          match op {
            MoveOp(x, y) => "M\{pt(x)},\{pt(y)}"
            LineOp(x, y) => "L\{pt(x)},\{pt(y)}"
            CubicOp(_, _, _, _, x, y) => "C\{pt(x)},\{pt(y)}"
            CloseOp => "Z"
          }
        })
        .join(" ")
      "custom [\{path}]"
    }
  }
}

///|
/// Where a shape is, its turn and flips.
fn placement_text(at : Placement) -> String {
  let rotation = if at.rotation == 0.0 {
    ""
  } else {
    " rot " + num(at.rotation)
  }
  let flips = (if at.flip_h { " flipH" } else { "" }) +
    (if at.flip_v { " flipV" } else { "" })
  "\{pt(at.x)},\{pt(at.y)} \{pt(at.w)}x\{pt(at.h)}\{rotation}\{flips}"
}

///|
fn link_text(link : LinkPlan?) -> String {
  match link {
    Some(UrlLink(url)) => " link \{url}"
    Some(PageLink(page)) => " link page \{page + 1}"
    None => ""
  }
}

///|
/// A PNG's width and height in pixels, from its header.
fn png_size(png : Bytes) -> String {
  let be = (at : Int32) => {
    (png[at].to_int() << 24) |
    (png[at + 1].to_int() << 16) |
    (png[at + 2].to_int() << 8) |
    png[at + 3].to_int()
  }
  "\{be(16)}x\{be(20)}px"
}

///|
fn dump_picture(picture : PicturePlan, out : StringBuilder) -> Unit {
  let media = match picture.media {
    Raster(bytes, ..) =>
      if bytes.length() >= 4 && bytes[0:4] == b"\x89PNG"[:] {
        "png"
      } else if bytes.length() >= 2 && bytes[0:2] == b"\xFF\xD8"[:] {
        "jpeg"
      } else if bytes.length() >= 3 && bytes[0:3] == b"GIF"[:] {
        "gif"
      } else {
        "raster"
      }
    // With the size of the PNG that stands in for it.
    Vector(fallback~, ..) => "svg \{png_size(fallback)}"
  }
  let kind = match picture.kind {
    RectGeom => ""
    kind => " " + kind_text(kind)
  }
  let { left, top, right, bottom, } = picture.crop
  let crop = if left == 0.0 && top == 0.0 && right == 0.0 && bottom == 0.0 {
    ""
  } else {
    " crop \{num(left)} \{num(top)} \{num(right)} \{num(bottom)}"
  }
  out.write_string(
    "picture \{media}\{kind} \{placement_text(picture.at)}\{crop}\{link_text(picture.link)}\n",
  )
}

///|
fn dump_geom(geom : GeomPlan, out : StringBuilder) -> Unit {
  let fill = match geom.fill {
    Some(fill) => " fill " + fill.describe()
    None => ""
  }
  let stroke = match geom.stroke {
    Some(s) => {
      let dash = match s.dash {
        Some(d) => " dash " + d.map(num).join(",")
        None => ""
      }
      " stroke \{s.paint.describe()} \{pt(s.width)}\{dash}"
    }
    None => ""
  }
  out.write_string(
    "\{kind_text(geom.kind)} \{placement_text(geom.at)}\{fill}\{stroke}\{link_text(geom.link)}\n",
  )
  if geom.text is Some(seat) {
    let wrap = if seat.text.wrap { "" } else { " nowrap" }
    let placeholder = if seat.text.placeholder is Some(_) {
      " [title]"
    } else {
      ""
    }
    out.write_string(
      "  text \{quoted(seat.text)} inset \{pt(seat.left)} \{pt(seat.top)} \{pt(seat.right)} \{pt(seat.bottom)}\{wrap}\{placeholder}\n",
    )
  }
}

///|
async test "rectangles, rounded rectangles and ellipses are preset shapes" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(rect(width: 50pt, height: 30pt, fill: red, stroke: none))
        #|#place(dx: 60pt, rect(width: 50pt, height: 30pt, radius: 5pt, fill: blue, stroke: 2pt))
        #|#place(dx: 120pt, ellipse(width: 50pt, height: 30pt, fill: green))
        #|#place(dx: 180pt, circle(radius: 15pt, stroke: 1pt + red))
        #|#place(dy: 40pt, rect(width: 50pt, height: 30pt, radius: 50%, fill: gray, stroke: none))
      ),
    ),
    content=(
      #|rect 10,10 50x30 fill #ff4136
      #|roundRect 13333 70,10 50x30 fill #0074d9 stroke #000000 2
      #|ellipse 130,10 50x30 fill #2ecc40
      #|ellipse 190,10 30x30 stroke #ff4136 1
      #|roundRect 50000 10,50 50x30 fill #aaaaaa
      #|
    ),
  )
}

///|
async test "lines become connectors that run either way" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(dx: 100pt, dy: 50pt, line(length: 50pt))
        #|#place(dx: 100pt, dy: 50pt, line(end: (-40pt, 30pt), stroke: 2pt + blue))
        #|#place(dx: 100pt, dy: 50pt, line(angle: 90deg, length: 20pt, stroke: (dash: "dashed")))
      ),
    ),
    content=(
      #|line 110,60 50x0 stroke #000000 1
      #|line 70,60 40x30 flipH stroke #0074d9 2
      #|line 110,60 0x20 stroke #000000 1 dash 3,3
      #|
    ),
  )
}

///|
async test "a line of no length is what its caps draw" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(dx: 100pt, dy: 50pt, line(length: 0pt, stroke: 4pt))
        #|#place(dx: 100pt, dy: 50pt, line(length: 0pt, stroke: (thickness: 4pt, cap: "round")))
        #|#place(dx: 100pt, dy: 50pt, line(length: 0pt, stroke: (thickness: 4pt, cap: "square", paint: red)))
        #|#place(dx: 100pt, dy: 50pt, rect(width: 0pt, height: 0pt, fill: blue))
      ),
    ),
    content=(
      #|ellipse 108,58 4x4 fill #000000
      #|rect 108,58 4x4 fill #ff4136
      #|
    ),
  )
}

///|
async test "polygons and paths are freeforms" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(polygon(fill: red, (0pt, 0pt), (40pt, 0pt), (20pt, 30pt)))
        #|#place(dx: 60pt, curve(stroke: 1pt, curve.move((0pt, 0pt)), curve.cubic(none, (40pt, 0pt), (40pt, 40pt))))
      ),
    ),
    content=(
      #|custom [M0,0 L40,0 L20,30 Z] 10,10 40x30 fill #ff4136
      #|custom [M0,0 C40,40] 70,10 40x40 stroke #000000 1
      #|
    ),
  )
}

///|
async test "a turned or scaled shape keeps its kind, a skewed one is a freeform" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(rotate(30deg, rect(width: 50pt, height: 20pt, fill: red)))
        #|#place(dx: 100pt, scale(x: 200%, rect(width: 20pt, height: 20pt, radius: 4pt, fill: blue)))
        #|#place(dy: 80pt, skew(ax: 20deg, rect(width: 50pt, height: 20pt, fill: green)))
      ),
    ),
    content=(
      #|rect 10,10 50x20 rot 30 fill #ff4136
      #|custom [M8,0 L32,0 C40,4 L40,16 C32,20 L8,20 C0,16 L0,4 C8,0 Z] 100,10 40x20 fill #0074d9
      #|custom [M0,0 L50,0 L57.28,20 L7.28,20 Z] 6.36,90 57.28x20 fill #2ecc40
      #|
    ),
  )
}

///|
async test "gradients are gradients, with stops where sRGB would differ" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(rect(width: 50pt, height: 30pt, fill: gradient.linear(red, blue, space: rgb)))
        #|#place(dx: 60pt, rect(width: 50pt, height: 30pt, fill: gradient.linear(white, black, angle: 45deg)))
        #|#place(dx: 120pt, circle(radius: 15pt, fill: gradient.radial(white, red, radius: 50%, space: rgb)))
        #|#place(dx: 180pt, circle(radius: 15pt, fill: gradient.radial(white, red, focal-center: (30%, 30%), space: rgb)))
        #|#place(dy: 40pt, rect(width: 50pt, height: 30pt, fill: gradient.conic(red, blue, space: rgb)))
      ),
    ),
    content=(
      #|rect 10,10 50x30 fill linear 0deg [#ff4136 0%, #805b87 50%, #0074d9 100%]
      #|rect 70,10 50x30 fill linear 45deg [#ffffff 0%, #aeaeae 25%, #636363 50%, #222222 75%, #060606 87.5%, #010101 93.75%, #000000 100%]
      #|ellipse 130,10 30x30 fill radial at 0.5,0.5 [#ffffff 0%, #ff4136 70.71%]
      #|ellipse 190,10 30x30 fill radial at 0.5,0.5 [#ffffff 0%, #ff4136 70.71%]
      #|rect 10,50 50x30 fill linear 0deg [#ff4136 0%, #0074d9 100%]
      #|warning: PowerPoint has no radial gradient with a focal point (the gradient radiates from its centre)
      #|warning: PowerPoint has no conic gradient (the conic gradient becomes a linear one with the same colours)
      #|
    ),
  )
}

///|
async test "strokes keep their width, dash, cap and join" {
  // Typst's round and square caps reach into the gaps; PowerPoint's are
  // part of the dash: a dotted line of 3pt with round caps is solid.
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(rect(width: 50pt, height: 30pt, stroke: (thickness: 2pt, dash: "dash-dotted")))
        #|#place(dx: 60pt, rect(width: 50pt, height: 30pt, stroke: (thickness: 1pt, dash: (3pt, 1pt, 1pt))))
        #|#place(dx: 120pt, scale(200%, origin: top + left, rect(width: 20pt, height: 10pt, stroke: (thickness: 1pt, dash: "dotted"))))
        #|#place(dy: 60pt, line(length: 100pt, stroke: (thickness: 1pt, dash: "dotted", cap: "round")))
        #|#place(dy: 80pt, line(length: 100pt, stroke: (thickness: 3pt, dash: "dotted", cap: "round")))
        #|#place(dy: 100pt, line(length: 100pt, stroke: (thickness: 2pt, dash: "dashed", cap: "square")))
      ),
    ),
    content=(
      #|rect 10,10 50x30 stroke #000000 2 dash 1.5,1,1,1
      #|rect 70,10 50x30 stroke #000000 1 dash 3,1,1,3,1,1
      #|rect 130,10 40x20 stroke #000000 2 dash 1,2
      #|line 10,70 100x0 stroke #000000 1 dash 2,1
      #|line 10,90 100x0 stroke #000000 3
      #|line 10,110 100x0 stroke #000000 2 dash 2.5,0.5
      #|
    ),
  )
}

///|
async test "a block's fill holds its text, inset as it is" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#block(fill: luma(230), inset: 8pt, radius: 4pt)[Inside a block]
        #|#rect(width: 100%, fill: yellow, stroke: red)[First /]
        #|#box(fill: aqua, inset: 3pt)[In a box] after it
      ),
    ),
    content=(
      #|roundRect 17213 10,10 77.8x23.24 fill #e6e6e6
      #|  text "Inside a block" inset 6.83 3.07 6.83 3.83 nowrap
      #|rect 10,46.44 280x17.24 fill #ffdc00 stroke #ff4136 1
      #|  text "First /" inset 5 1.24 5 2
      #|rect 10,76.88 42.15x13.24 fill #7fdbff
      #|text "In a box after it"
      #|
    ),
  )
}

///|
async test "a shape with two boxes, or covered between, holds no text" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#block(fill: luma(230), inset: 8pt)[#grid(columns: 2, gutter: 20pt, [Left], [Right])]
        #|#block(fill: luma(230), inset: 8pt)[#place(rect(width: 30pt, height: 10pt, fill: red)) Covered]
        #|#rect(stroke: (bottom: 1pt), inset: 4pt)[Underlined side]
      ),
    ),
    content=(
      #|rect 10,10 77.61x23.24 fill #e6e6e6
      #|text "Left"
      #|text "Right"
      #|rect 10,46.44 53.43x23.24 fill #e6e6e6
      #|rect 18,54.44 30x10 fill #ff4136
      #|text "Covered"
      #|line 10,98.11 78.72x0 stroke #000000 1
      #|text "Underlined side"
      #|
    ),
  )
}

///|
async test "decorations stay with their text and shapes drawn later are on top" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#underline[Under] #highlight[High] #strike[Struck]
        #|
        #|Behind #place(dx: 0pt, dy: -12pt, rect(width: 40pt, height: 10pt, fill: red.transparentize(50%)))
      ),
    ),
    content=(
      #|text "Under High Struck/Behind"
      #|rect 10,25.68 40x10 fill #ff4136/80
      #|
    ),
  )
}

///|
async test "text in an ellipse or a rounded rectangle keeps its place in the text rectangle" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#circle(radius: 40pt, fill: blue)[#set align(center + horizon); Walk]
        #|#rect(width: 200pt, height: 40pt, radius: 20pt, fill: aqua)[#set align(center + horizon); A pill]
      ),
    ),
    content=(
      #|ellipse 10,10 80x80 fill #0074d9
      #|  text "Walk" inset 7.2 20.9 7.2 21.67
      #|roundRect 50000 10,103.2 200x40 fill #7fdbff
      #|  text "A pill" inset 7.2 6.76 7.2 7.52
      #|
    ),
  )
}

///|
async test "a heading in a coloured bar is the slide's title, drawn as the bar" {
  inspect(
    shapes(
      (
        #|#set page(width: 400pt, height: 225pt, margin: (x: 0pt, top: 0pt, bottom: 20pt))
        #|#block(width: 100%, fill: navy, inset: (x: 20pt, y: 12pt))[#text(fill: white)[= Results]]
        #|#pad(x: 20pt)[Body text.]
      ),
    ),
    content=(
      #|rect 0,0 400x33.93 fill #001f3f
      #|  text "Results" inset 20 6.93 20 7 [title]
      #|text "Body text."
      #|
    ),
  )
}

///|
async test "a turned shape holds its turned text" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#rotate(-8deg, rect(width: 120pt, fill: yellow, inset: 10pt)[A sticky note, turned eight degrees.])
      ),
    ),
    content=(
      #|rect 20,20 120x41.63 rot 352 fill #ffdc00
      #|  text "A sticky note, turned eight degrees." inset 10 6.43 7.25 7.19
      #|
    ),
  )
}

///|
async test "a shape that reaches past its clip is drawn whole, with a warning" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#box(width: 60pt, height: 40pt, clip: true, fill: aqua)[#circle(radius: 40pt, fill: red)]
        #|#box(width: 60pt, height: 40pt, clip: true, radius: 6pt)[#rect(width: 30pt, height: 20pt, fill: blue)]
      ),
    ),
    content=(
      #|rect 10,10 60x40 fill #7fdbff
      #|ellipse 10,10 80x80 fill #ff4136
      #|rect 72.75,10 30x20 fill #0074d9
      #|warning: PowerPoint does not clip shapes (a shape that reaches past the frame that clips it is drawn whole)
      #|
    ),
  )
}

///|
async test "a fill drawn in the middle of a paragraph stays under its text" {
  // The box is drawn over whatever is drawn among its text, and text with
  // a fill drawn over it in between stays out of its shape.
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|Use #box(fill: luma(220), inset: 2pt)[`code`] here.
        #|
        #|#rect(fill: yellow)[Use #box(fill: aqua)[x] here]
      ),
    ),
    content=(
      #|rect 29.23,10 25.19x10.69 fill #dcdcdc
      #|text "Use code here."
      #|rect 10,33.89 57.12x17.24 fill #ffdc00
      #|rect 34.23,38.89 5.39x7.24 fill #7fdbff
      #|text "Use x here"
      #|
    ),
  )
}

///|
async test "text over part of a shape or over the page's background stays a text box" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(rect(width: 100%, height: 100%, fill: navy.lighten(80%)))
        #|#place(center + horizon, circle(radius: 30pt, fill: blue.lighten(60%)))
        #|= A title on the background
        #|#v(40pt)
        #|#align(center)[A long centred paragraph that wraps over two lines across the circle in the middle.]
      ),
    ),
    content=(
      #|rect 10,10 280x180 fill #ccd2d9
      #|ellipse 120,70 60x60 fill #99c7f0
      #|text "A title on the background"
      #|text "A long centred paragraph that wraps over two lines across the circle in the middle."
      #|
    ),
  )
  // Its lines break where Typst broke them, not at the circle.
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#place(center + horizon, circle(radius: 30pt, fill: blue.lighten(60%)))
        #|#v(70pt)
        #|#align(center)[A long centred paragraph that wraps over two lines across the circle.]
      ),
    ),
    content=(
      #|box 17.03,76.43 265.94x28
      #|  par center spacing 14
      #|    "A long centred paragraph that wraps over two lines across the circle." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "paragraphs of a shape share its column, centred ones too" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#rect(width: 200pt, fill: yellow)[#align(center)[*Note*] \ A body paragraph long enough to wrap in the note.]
        #|#grid(columns: (100pt, 100pt), fill: luma(230), inset: 6pt, align: center, [One], [Two])
      ),
    ),
    content=(
      #|rect 10,10 200x66.31 fill #ffdc00
      #|  text "Note/A body paragraph long enough to wrap in the note." inset 5 1.1 5 2.21
      #|rect 10,89.51 100x19.24 fill #e6e6e6
      #|  text "One" inset 7.2 2.24 7.2 3
      #|rect 110,89.51 100x19.24 fill #e6e6e6
      #|  text "Two" inset 7.2 2.24 7.2 3
      #|
    ),
  )
}

///|
async test "turns compare as PowerPoint stores them, and mirrors flip" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 300pt, margin: 20pt)
        #|#rotate(1rad, rect(width: 120pt, fill: yellow, inset: 10pt)[Turned a radian])
        #|#v(40pt)
        #|#scale(x: -100%, rect(width: 60pt, height: 30pt, fill: gradient.linear(red, blue, angle: 90deg, space: rgb)))
      ),
    ),
    content=(
      #|rect 20,20 120x27.24 rot 57.3 fill #ffdc00
      #|  text "Turned a radian" inset 10 6.24 10 7
      #|rect 20,100.44 60x30 flipH fill linear 90deg [#ff4136 0%, #805b87 50%, #0074d9 100%]
      #|
    ),
  )
}

///|
async test "a freeform keeps its turn, and its box is its curve's" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(rotate(30deg, polygon(fill: red, (0pt, 0pt), (40pt, 0pt), (20pt, 30pt))))
        #|#place(dx: 100pt, dy: 40pt, curve(fill: blue, curve.move((0pt, 0pt)), curve.cubic((0pt, -40pt), (40pt, -40pt), (40pt, 0pt)), curve.close(mode: "straight")))
        #|#place(dx: 200pt, curve(stroke: 1pt, curve.move((0pt, 0pt)), curve.line((10pt, 0pt)), curve.line((10pt, 10pt)), curve.line((10pt, 0pt)), curve.close(mode: "straight")))
      ),
    ),
    content=(
      #|custom [M0,0 L40,0 L20,30 Z] 20,20 40x30 rot 30 fill #ff4136
      #|custom [M0,30 C40,30 Z] 120,30 40x30 fill #0074d9
      #|custom [M0,0 L10,0 L10,10 L10,0 Z] 220,20 10x10 stroke #000000 1
      #|
    ),
  )
}

///|
async test "corners of different radii are a freeform, a thick stroke a ring" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(rect(width: 60pt, height: 40pt, radius: (top-left: 10pt, bottom-right: 4pt), fill: red))
        #|#place(dx: 80pt, rect(width: 60pt, height: 40pt, radius: 8pt, stroke: 2pt + blue))
        #|#place(dx: 160pt, rect(width: 60pt, height: 40pt, radius: 2pt, stroke: 6pt + green))
      ),
    ),
    content=(
      #|custom [M0,10 C10,0 L60,0 L60,36 C56,40 L0,40 Z] 20,20 60x40 fill #ff4136
      #|roundRect 17500 100,20 60x40 stroke #0074d9 2
      #|custom [M6,6 L2,0 L64,0 C66,2 L66,44 C64,46 L2,46 C0,44 L0,2 C2,0 L6,6 L6,40 L60,40 L60,6 Z] 177,17 66x46 fill #2ecc40
      #|
    ),
  )
}

///|
async test "what an equation's number draws is drawn" {
  // The number is not part of the equation (`Block::numbers`).
  inspect(
    shapes(
      (
        #|#set page(width: 220pt, height: 80pt, margin: 10pt)
        #|#set math.equation(numbering: n => box(fill: red, inset: 2pt)[(#n)])
        #|$ a = b $
      ),
    ),
    content=(
      #|text "$𝑎 = 𝑏$"
      #|rect 191.94,10 18.06x11.51 fill #ff4136
      #|text "(1)"
      #|
    ),
  )
}
