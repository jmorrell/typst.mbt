// Text boxes for focused documents: where each box goes, how its
// paragraphs are set and how their runs are styled. Lengths are in points.

///|
test "clip decisions use stroke extents and a font box for missing outlines" {
  let font = @doc.typst_fonts()[0].instantiate_with(
    @library.FontVariations::default(),
  )
  let face = font.ttf().unwrap()
  let glyph : @library.Glyph = {
    id: face.glyph_index('A').unwrap().0,
    x_advance: @library.Em::new(0.5),
    y_advance: @library.Em::zero(),
    x_offset: @library.Em::zero(),
    y_offset: @library.Em::zero(),
    range_start: 0,
    range_end: 1,
    span: @syntax.Span::detached(),
    span_offset: 0,
  }
  let text : @library.TextItem = {
    font,
    size: @library.Abs::pt(12.0),
    fill: Solid(@library.color_black),
    stroke: None,
    lang: @library.Lang("en"),
    region: None,
    text: "A",
    glyphs: [glyph],
  }
  let size = @library.Axes::splat(@library.Abs::pt(40.0))
  let region : Region = {
    ts: @library.Transform::identity(),
    size,
    page: false,
    hard: true,
    turned: false,
    clip: Some(@library.Curve::rect(size)),
    parent: None,
  }
  let at = (run : @library.TextItem, y : Double) => {
    clip_visibility(region, point(5.0, y), { scale: 1.0, dx: 0.0, dy: 0.0, }, () => {
      text_ink(run)
    })
  }
  assert_true(at(text, 20.0) is Visible)
  assert_true(at(text, 42.0) is Partial)
  assert_true(at(text, 80.0) is Hidden)
  let stroke = @library.FixedStroke::from_pair(
    Solid(@library.color_black),
    @library.Abs::pt(4.0),
  )
  let below = 41.0 - text_ink(text).1
  assert_true(at(text, below) is Hidden)
  assert_true(at({ ..text, stroke: Some(stroke), }, below) is Partial)
  // Use an actual outline-less glyph to exercise the missing-bounds path.
  let blank = { ..glyph, id: face.glyph_index(' ').unwrap().0, }
  let unknown = { ..text, glyphs: [blank], }
  assert_false(unknown.bbox().min.is_finite())
  assert_true(at(unknown, 20.0) is Visible)
  assert_true(at(unknown, 42.0) is Partial)
  assert_true(at(unknown, 80.0) is Hidden)
}

///|
async fn boxes(markup : String, files? : Map[String, Bytes]) -> String {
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
        Table(table) =>
          for cell in table.cells {
            if cell.text is Some(seat) {
              out.write_string("cell \{cell.row},\{cell.col}: ")
              dump_box(seat.text, out)
            }
          }
        _ => if shape.text() is Some(text) { dump_box(text, out) }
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
fn dump_box(text : TextBoxPlan, out : StringBuilder) -> Unit {
  let at = "\{pt(text.x)},\{pt(text.y)} \{pt(text.w)}x\{pt(text.h)}"
  let rotation = if text.rotation == 0.0 {
    ""
  } else {
    " rot " + num(text.rotation)
  }
  let wrap = if text.wrap { "" } else { " nowrap" }
  let role = match text.role {
    Body => ""
    Heading => " heading"
    DocTitle => " title"
  }
  let placeholder = match text.placeholder {
    None => ""
    Some(Title) => " [title]"
    Some(CenterTitle) => " [centre title]"
  }
  out.write_string(
    "box \{at}\{rotation}\{wrap}\{role}\{placeholder}\{link_text(text.link)}\n",
  )
  for par in text.paragraphs {
    let align = match par.align {
      Left => "left"
      Center => "center"
      Right => "right"
      Justify => "justify"
    }
    if par.percent is Some(percent) {
      out.write_string(
        "  par \{align} spacing \{num(par.line_spacing)} as \{num(percent)}%",
      )
    } else {
      out.write_string("  par \{align} spacing \{num(par.line_spacing)}")
    }
    if par.space_before != 0.0 {
      out.write_string(" before \{num(par.space_before)}")
    }
    if par.margin != 0L {
      out.write_string(" margin \{pt(par.margin)}")
    }
    if par.indent != 0L {
      out.write_string(" indent \{pt(par.indent)}")
    }
    if par.rtl {
      out.write_string(" rtl")
    }
    if par.level != 0 {
      out.write_string(" level \{par.level}")
    }
    match par.marker {
      None => ()
      Some(NoMarker) => out.write_string(" no-marker")
      Some(Bullet(mark, style)) =>
        out.write_string(" bullet \{repr(mark)}\{marker_str(style)}")
      Some(Number(scheme, start, style)) =>
        out.write_string(
          " number \{@debug.to_string(auto_number(scheme))} from \{start}\{marker_str(style)}",
        )
    }
    out.write_string("\n")
    for piece in par.pieces {
      match piece {
        // Soft hyphens and zero-width spaces are shown, as they are
        // invisible.
        Run(run, style) => {
          let run = run
            .replace_all(old="\u{AD}", new="{shy}")
            .replace_all(old="\u{200B}", new="{zwsp}")
          out.write_string("    \{repr(run)} \{style_str(style)}\n")
        }
        LineBreak(_) => out.write_string("    <br>\n")
        Math(equation, style) => {
          let kind = if equation.display { "display" } else { "inline" }
          out.write_string(
            "    \{kind} \{repr(linear(equation.formula))} \{style_str(style)}\n",
          )
        }
      }
    }
  }
}

///|
fn marker_str(style : MarkerStyle) -> String {
  let parts = []
  if style.font is Some(font) {
    parts.push(" font \{font}")
  }
  if style.size is Some(size) {
    parts.push(" size \{num(size)}%")
  }
  if style.color is Some(color) {
    parts.push(" color \{hex(color)}")
  }
  parts.join("")
}

///|
fn style_str(style : RunStyle) -> String {
  let parts = [style.font, num(style.size), hex(style.color), style.lang]
  if style.bold {
    parts.push("bold")
  }
  if style.italic {
    parts.push("italic")
  }
  if style.underline {
    parts.push("underline")
  }
  if style.strike {
    parts.push("strike")
  }
  if style.baseline != 0 {
    parts.push("baseline \{style.baseline}")
  }
  match style.link {
    Some(UrlLink(url)) => parts.push("link \{url}")
    Some(PageLink(page)) => parts.push("link page \{page + 1}")
    None => ()
  }
  if style.highlight is Some(color) {
    parts.push("highlight \{hex(color)}")
  }
  if style.tracking != 0.0 {
    parts.push("tracking \{num(style.tracking)}")
  }
  parts.join(" ")
}

///|
fn repr(s : String) -> String {
  "\"" + s.replace_all(old="\"", new="\\\"") + "\""
}

///|
fn hex(c : Rgba) -> String {
  let h = (n : Int32) => {
    let digits = "0123456789abcdef"
    "\{digits[n / 16:n / 16 + 1]}\{digits[n % 16:n % 16 + 1]}"
  }
  let alpha = if c.a == 255 { "" } else { h(c.a) }
  "#\{h(c.r)}\{h(c.g)}\{h(c.b)}\{alpha}"
}

///|
/// EMU as points, to two decimals.
fn pt(emu : Int64) -> String {
  num(emu.to_double() / emu_per_pt)
}

///|
/// A number to two decimals, without trailing zeros.
fn num(x : Double) -> String {
  let c = (x * 100.0).round().to_int64()
  let sign = if c < 0L { "-" } else { "" }
  let c = c.abs()
  let frac = c % 100L
  if frac == 0L {
    "\{sign}\{c / 100L}"
  } else if frac % 10L == 0L {
    "\{sign}\{c / 100L}.\{frac / 10L}"
  } else if frac < 10L {
    "\{sign}\{c / 100L}.0\{frac}"
  } else {
    "\{sign}\{c / 100L}.\{frac}"
  }
}

///|
async test "a paragraph keeps its words and wraps where Typst did" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#lorem(12)
      ),
    ),
    content=(
      #|box 10,6.63 180.66x42
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a forced line break is kept, a soft one is left to PowerPoint" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|First line \
        #|second line, which is long enough to wrap at the edge of the page.
      ),
    ),
    content=(
      #|box 10,6.63 182.75x42
      #|  par left spacing 14
      #|    "First line" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "second line, which is long enough to wrap at the edge of the page." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a forced break between letters stays forced where the next word would not fit" {
  // In a cell the column is the widest line, so the next word never fits;
  // PowerPoint could not break between the letters anyway.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#table(columns: 2, [Alice Smith \ CEO], [b])
      ),
    ),
    content=(
      #|cell 0,0: box 15,11.43 52.31x28
      #|  par left spacing 14
      #|    "Alice Smith" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "CEO" Libertinus Serif 11 #000000 en
      #|cell 0,1: box 77.31,11.24 5.42x14
      #|  par left spacing 14
      #|    "b" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "hyphenation and breaks without a space are soft" {
  inspect(
    boxes(
      (
        #|#set page(width: 120pt, height: 150pt, margin: 10pt)
        #|#set text(hyphenate: true)
        #|#set par(justify: true)
        #|Extraordinarily incomprehensible characteristically.
        #|
        #|#set par(justify: false)
        #|aaaaaaaaaa#sym.zws;bbbbbbbbbbbb#sym.zws;cccccccc
      ),
    ),
    content=(
      #|box 10,6.63 100x91
      #|  par justify spacing 14
      #|    "Extraordinarily in{shy}comprehensible char{shy}acteristically." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "aaaaaaaaaa{zwsp}bbbbbbbbbbbb{zwsp}ccccc{shy}ccc" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "alignment comes from where the lines are" {
  // The justified paragraph needs a wider box, which would move the
  // centred and right-aligned ones: it gets a box of its own.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 200pt, margin: 10pt)
        #|#align(center)[Centered text that wraps around onto a second line here]
        #|
        #|#align(center)[Centered text whose last line ends with a period.]
        #|
        #|#align(right)[Right-aligned text that also wraps onto a second line]
        #|
        #|#set par(justify: true)
        #|#lorem(20)
      ),
    ),
    content=(
      #|box 10,6.43 180x98
      #|  par center spacing 14
      #|    "Centered text that wraps around onto a second line here" Libertinus Serif 11 #000000 en
      #|  par center spacing 14 before 7
      #|    "Centered text whose last line ends with a period." Libertinus Serif 11 #000000 en
      #|  par right spacing 14 before 7
      #|    "Right-aligned text that also wraps onto a second line" Libertinus Serif 11 #000000 en
      #|box 10,111.3 181.16x56
      #|  par justify spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magnam aliquam quaerat." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a paragraph that starts with an inline box wraps in its column" {
  // The box is a frame of its own; the paragraph's frame holds all its
  // text. Loose text goes on out of the box on the same line.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#box(stroke: 0.5pt)[Note:] #lorem(20)
        #|#table(columns: 1, stroke: none, [#box(stroke: .5pt)[New] feature text])
      ),
    ),
    content=(
      #|box 10,6.82 182.75x56
      #|  par left spacing 14
      #|    "Note: Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magnam aliquam quaerat." Libertinus Serif 11 #000000 en
      #|cell 0,0: box 15,74.84 75.02x14
      #|  par left spacing 14
      #|    "New feature text" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a ragged line that reaches the column's end is not justified" {
  // Only stretched or shrunk spaces show that layout justified a line.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: (left: 19.36pt, rest: 10pt))
        #|New feature text that goes on to wrap onto the next line
      ),
    ),
    content=(
      #|box 19.36,6.43 173.32x28
      #|  par left spacing 14
      #|    "New feature text that goes on to wrap onto the next line" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "first-line and hanging indents" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set par(first-line-indent: (amount: 12pt, all: true))
        #|#lorem(16)
        #|
        #|#set par(first-line-indent: 0pt, hanging-indent: 12pt)
        #|#lorem(16)
      ),
    ),
    content=(
      #|box 10,6.63 180.66x105
      #|  par left spacing 14 indent 12
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7 margin 12 indent -12
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "paragraphs of a block share a box and headings have their own" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|= A heading
        #|First paragraph.
        #|
        #|Second paragraph, a little longer so that it wraps onto a line.
        #|
        #|#text(size: 16pt)[Bigger.]
      ),
    ),
    content=(
      #|box 10,4.93 180x20 heading [title]
      #|  par left spacing 20
      #|    "A heading" Libertinus Serif 15.4 #000000 en bold
      #|box 10,24.42 184x81
      #|  par left spacing 14
      #|    "First paragraph." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Second paragraph, a little longer so that it wraps onto a line." Libertinus Serif 11 #000000 en
      #|  par left spacing 21 before 11
      #|    "Bigger." Libertinus Serif 16 #000000 en
      #|
    ),
  )
}

///|
async test "runs carry the face, size, colour and language" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 150pt, margin: 10pt)
        #|#set text(lang: "de", region: "at")
        #|Plain *strong* _emph_ *_both_* #text(fill: rgb("#ff000080"))[red]
        #|#text(size: 14pt)[big] `mono` #text(font: "DejaVu Sans Mono")[dejavu]
      ),
    ),
    content=(
      #|box 10,5.21 280x18
      #|  par left spacing 18
      #|    "Plain " Libertinus Serif 11 #000000 de-AT
      #|    "strong" Libertinus Serif 11 #000000 de-AT bold
      #|    " " Libertinus Serif 11 #000000 de-AT
      #|    "emph" Libertinus Serif 11 #000000 de-AT italic
      #|    " " Libertinus Serif 11 #000000 de-AT
      #|    "both" Libertinus Serif 11 #000000 de-AT bold italic
      #|    " " Libertinus Serif 11 #000000 de-AT
      #|    "red" Libertinus Serif 11 #ff000080 de-AT
      #|    " " Libertinus Serif 11 #000000 de-AT
      #|    "big" Libertinus Serif 14 #000000 de-AT
      #|    " " Libertinus Serif 11 #000000 de-AT
      #|    "mono" DejaVu Sans Mono 8.8 #000000 en-AT
      #|    " " Libertinus Serif 11 #000000 de-AT
      #|    "dejavu" DejaVu Sans Mono 11 #000000 de-AT
      #|
    ),
  )
}

///|
async test "tracking becomes character spacing, and kerning is not tracking" {
  // Layout adds tracking to every glyph but the last; kerned pairs change
  // by different amounts. A hyphen is too short to tell and keeps the
  // tracking of its line.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#text(tracking: -0.3pt)[Tight text here] and normal text. AVATAR Wave Toyota
        #|
        #|#set par(justify: true)
        #|#text(tracking: 0.5pt)[#lorem(25)]
      ),
    ),
    content=(
      #|box 10,6.43 180x120
      #|  par left spacing 14
      #|    "Tight text here" Libertinus Serif 11 #000000 en tracking -0.3
      #|    " and normal text. AVATAR Wave Toyota" Libertinus Serif 11 #000000 en
      #|  par justify spacing 14 before 8
      #|    "Lorem ipsum dolor sit amet, con{shy}sectetur adipiscing elit, sed do eius{shy}mod tempor incididunt ut labore et dolore magnam aliquam quaerat voluptatem. Ut enim aeque dolea{shy}mus." Libertinus Serif 11 #000000 en tracking 0.5
      #|
    ),
  )
}

///|
async test "decorations become run properties" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 150pt, margin: 10pt)
        #|#underline[under] #strike[struck] #highlight[high]
        #|#highlight(fill: blue)[blue] #overline[over] #underline[a #highlight[b] c]
      ),
    ),
    content=(
      #|box 10,6.24 280x14
      #|  par left spacing 14
      #|    "under" Libertinus Serif 11 #000000 en underline
      #|    " " Libertinus Serif 11 #000000 en
      #|    "struck" Libertinus Serif 11 #000000 en strike
      #|    " " Libertinus Serif 11 #000000 en
      #|    "high" Libertinus Serif 11 #000000 en highlight #fffd11a1
      #|    " " Libertinus Serif 11 #000000 en
      #|    "blue" Libertinus Serif 11 #000000 en highlight #0074d9
      #|    " over " Libertinus Serif 11 #000000 en
      #|    "a " Libertinus Serif 11 #000000 en underline
      #|    "b" Libertinus Serif 11 #000000 en underline highlight #fffd11a1
      #|    " c" Libertinus Serif 11 #000000 en underline
      #|warning: PowerPoint has no overline (the text is not overlined)
      #|
    ),
  )
}

///|
async test "subscripts and superscripts keep the size of the text around them" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 150pt, margin: 10pt)
        #|H#sub[2]O and x#super[2] use the font's glyphs;
        #|#set sub(typographic: false)
        #|#set super(typographic: false)
        #|H#sub[2]O and x#super[2] are synthesized.
      ),
    ),
    content=(
      #|box 10,6.24 280x14
      #|  par left spacing 14
      #|    "H" Libertinus Serif 11 #000000 en
      #|    "2" Libertinus Serif 11 #000000 en baseline -25
      #|    "O and x" Libertinus Serif 11 #000000 en
      #|    "2" Libertinus Serif 11 #000000 en baseline 30
      #|    " use the font’s glyphs; H" Libertinus Serif 11 #000000 en
      #|    "2" Libertinus Serif 11 #000000 en baseline -25
      #|    "O and x" Libertinus Serif 11 #000000 en
      #|    "2" Libertinus Serif 11 #000000 en baseline 30
      #|    " are synthesized." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "text in a block uses the block's width; a box that hugs does not wrap" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#block(width: 120pt)[#lorem(8)]
        #|#place(top + right, dx: -5pt)[Placed]
        #|#box[In a box]
      ),
    ),
    content=(
      #|box 10,6.63 122.75x42
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit." Libertinus Serif 11 #000000 en
      #|box 155.72,6.24 29.28x14 nowrap
      #|  par left spacing 14
      #|    "Placed" Libertinus Serif 11 #000000 en
      #|box 10,55.45 180x14
      #|  par left spacing 14
      #|    "In a box" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "turned and scaled text" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 200pt, margin: 10pt)
        #|#place(center + horizon, rotate(30deg)[Turned])
        #|#place(top + left, scale(200%, reflow: true)[Scaled])
        #|#place(bottom + left, skew(ax: 20deg)[Skewed])
      ),
    ),
    content=(
      #|box 83.89,92.67 32.59x14 rot 30 nowrap
      #|  par left spacing 14
      #|    "Turned" Libertinus Serif 11 #000000 en
      #|box 10,2.48 57.07x29 nowrap
      #|  par left spacing 29
      #|    "Scaled" Libertinus Serif 22 #000000 en
      #|box 8.68,179 34.5x14 nowrap
      #|  par right spacing 14
      #|    "Skewed" Libertinus Serif 11 #000000 en
      #|warning: PPTX export does not support skewed, stretched or mirrored text (the text is only turned and scaled)
      #|
    ),
  )
}

///|
async test "right-to-left paragraphs" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set text(lang: "he")
        #|abc def ghi jkl mno pqr stu vwx yz abc def ghi jkl mno pqr stu
      ),
    ),
    content=(
      #|box 7.25,6.43 182.75x28
      #|  par right spacing 14 rtl
      #|    "abc def ghi jkl mno pqr stu vwx yz abc def ghi jkl mno pqr stu" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "equations are PowerPoint's: inline in their paragraph, display ones centred" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|Inline $x^2 + a/b$ math.
        #|$ sum_(i=1)^n i = (n(n+1))/2 $
      ),
    ),
    content=(
      #|box 10,5.81 180x52.61
      #|  par left spacing 14.39 as 109%
      #|    "Inline " Libertinus Serif 11 #000000 en
      #|    inline "𝑥² + 𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|    " math." Libertinus Serif 11 #000000 en
      #|  par center spacing 29.71 as 100% before 7
      #|    display "∑ᵢ₌₁ⁿ 𝑖 = (𝑛(𝑛+1))/2" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a slide's title is its topmost heading or the text of its hidden heading" {
  // Touying hides the slide's heading and draws its title in the header:
  // the header's box with the heading's text is the title. A heading
  // below other text is not a title, nor a heading of a column beside
  // another, padded or not. A paragraph in parts (`parted`) is one.
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 170pt, margin: (top: 50pt, rest: 20pt),
        #|  header: context [#text(size: 20pt)[Hidden title] #h(1fr) Section])
        #|#place(hide(heading[Hidden title]))
        #|Body of the slide.
        #|#pagebreak()
        #|#set page(header: none, margin: 20pt)
        #|Some text first.
        #|= A heading
        #|#pagebreak()
        #|#title[Deck]
        #|#pagebreak()
        #|#grid(columns: (1fr, 1fr))[= Pros][#pad(top: 6pt)[= Cons]]
        #|#pagebreak()
        #|#grid(columns: (1fr, 1fr), align: horizon)[= Total \ cost of \ ownership][= Revenue]
        #|#pagebreak()
        #|#show math.equation: set text(size: 20pt)
        #|= Identity
        #|$ x = y $
        #|#pagebreak()
        #|#set math.equation(numbering: "(1)")
        #|= Identity
        #|$ x = y $
        #|#pagebreak()
        #|#place(hide(heading[ANNUAL REPORT 2026]))
        #|#text(40pt)[ANNUAL \ REPORT] \ 2026
      ),
    ),
    content=(
      #|slide 1
      #|box 20,15 117.32x26 nowrap [title]
      #|  par left spacing 26
      #|    "Hidden title" Libertinus Serif 20 #000000 en
      #|box 247,24 33x14 nowrap
      #|  par left spacing 14
      #|    "Section" Libertinus Serif 11 #000000 en
      #|box 20,46.24 260x14
      #|  par left spacing 14
      #|    "Body of the slide." Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 20,16.24 260x14
      #|  par left spacing 14
      #|    "Some text first." Libertinus Serif 11 #000000 en
      #|box 20,41.97 260x20 heading
      #|  par left spacing 20
      #|    "A heading" Libertinus Serif 15.4 #000000 en bold
      #|slide 3
      #|box 20,14.06 260x24 title [centre title]
      #|  par left spacing 24
      #|    "Deck" Libertinus Serif 18.7 #000000 en bold
      #|slide 4
      #|box 20,14.93 30.98x20 nowrap heading
      #|  par left spacing 20
      #|    "Pros" Libertinus Serif 15.4 #000000 en bold
      #|box 150,20.93 35.42x20 nowrap heading
      #|  par left spacing 20
      #|    "Cons" Libertinus Serif 15.4 #000000 en bold
      #|slide 5
      #|box 20,14.88 73.97x60 nowrap heading
      #|  par left spacing 20
      #|    "Total" Libertinus Serif 15.4 #000000 en bold
      #|    <br>
      #|    "cost of" Libertinus Serif 15.4 #000000 en bold
      #|    <br>
      #|    "ownership" Libertinus Serif 15.4 #000000 en bold
      #|box 150,34.88 60.23x20 nowrap heading
      #|  par left spacing 20
      #|    "Revenue" Libertinus Serif 15.4 #000000 en bold
      #|slide 6
      #|box 20,14.93 260x20 heading [title]
      #|  par left spacing 20
      #|    "Identity" Libertinus Serif 15.4 #000000 en bold
      #|box 20,28.02 260x24.33
      #|  par center spacing 26.66 as 100%
      #|    display "𝑥 = 𝑦" NewComputerModernMath 20 #000000 en
      #|slide 7
      #|box 20,14.93 260x20 heading [title]
      #|  par left spacing 20
      #|    "Identity" Libertinus Serif 15.4 #000000 en bold
      #|box 20,32.84 260x24.33
      #|  par center spacing 26.66 as 100%
      #|    display "𝑥 = 𝑦" NewComputerModernMath 20 #000000 en
      #|box 254.44,31.84 25.56x27 nowrap
      #|  par left spacing 27
      #|    "(1)" NewComputerModernMath 20 #000000 en
      #|slide 8
      #|box 20,21.32 260x76 [title]
      #|  par left spacing 33
      #|    "ANNUAL" Libertinus Serif 40 #000000 en
      #|  par left spacing 14 before 15
      #|    "REPORT" Libertinus Serif 40 #000000 en
      #|    <br>
      #|    "2026" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a hidden heading's title matches whatever its quotes, case or number" {
  // The page's last hidden heading is the slide's; its text may be shown
  // with curly quotes, in capitals or after its number. Headings side by
  // side are columns', not the slide's title.
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 170pt, margin: (top: 50pt, rest: 20pt))
        #|#set page(header: context [#text(9pt)[Methods] #h(1fr) #text(20pt)[2.1 Don't "panic"]])
        #|#place(hide(heading[Methods]))
        #|#place(hide(heading(level: 2)[Don't "panic"]))
        #|Body.
        #|#pagebreak()
        #|#set page(header: context upper[Shouting title])
        #|#place(hide(heading[Shouting title]))
        #|Body.
        #|#pagebreak()
        #|#set page(header: none, margin: 20pt)
        #|#grid(columns: (1fr, 1fr))[= Pros][= Cons]
      ),
    ),
    content=(
      #|slide 1
      #|box 20,26 31.92x12 nowrap
      #|  par left spacing 12
      #|    "Methods" Libertinus Serif 9 #000000 en
      #|box 141.04,15 158.96x26 nowrap [title]
      #|  par left spacing 26
      #|    "2.1 Don’t “panic”" Libertinus Serif 20 #000000 en
      #|box 20,46.24 260x14
      #|  par left spacing 14
      #|    "Body." Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 20,24 260x14 [title]
      #|  par left spacing 14
      #|    "SHOUTING TITLE" Libertinus Serif 11 #000000 en
      #|box 20,46.24 260x14
      #|  par left spacing 14
      #|    "Body." Libertinus Serif 11 #000000 en
      #|slide 3
      #|box 20,14.93 30.98x20 nowrap heading
      #|  par left spacing 20
      #|    "Pros" Libertinus Serif 15.4 #000000 en bold
      #|box 150,14.93 35.42x20 nowrap heading
      #|  par left spacing 20
      #|    "Cons" Libertinus Serif 15.4 #000000 en bold
      #|
    ),
  )
}

///|
async test "list items get PowerPoint's bullets and numbers" {
  // The label becomes the first paragraph's marker, with a hanging indent
  // to the item's text; nested lists go a level down; the paragraphs of an
  // item after its first have no marker. Numbers count on across deeper
  // levels and start again after an interruption.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 400pt, margin: 10pt)
        #|- One
        #|  - Inner one
        #|  - Inner two
        #|- Two, with an item long enough that it wraps onto a second line.
        #|
        #|  And a second paragraph.
        #|
        #|+ First
        #|  + Nested
        #|+ Second
        #|
        #|#set enum(numbering: "(a)")
        #|+ Alpha
        #|+ Beta
        #|
        #|#enum(numbering: "i.", start: 3)[Three][Four]
        #|
        #|#enum(numbering: "Step 1:")[Plan][Do]
        #|
        #|#list(marker: text(red, size: 1.5em)[--])[Dash]
        #|#list(marker: text(blue)[◆])[Diamond]
      ),
    ),
    content=(
      #|box 10,6.24 202.75x92
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "One" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 18.99 indent -9.62 level 1 bullet "‣"
      #|    "Inner one" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 margin 18.99 indent -9.62 level 1 bullet "‣"
      #|    "Inner two" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Two, with an item long enough that it wraps onto a second line." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7 margin 9.36 no-marker
      #|    "And a second paragraph." Libertinus Serif 11 #000000 en
      #|box 10,104.67 200x43
      #|  par left spacing 14 margin 13.03 indent -13.03 number ArabicPeriod from 1
      #|    "First" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 26.07 indent -13.03 level 1 number ArabicPeriod from 1
      #|    "Nested" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 margin 13.03 indent -13.03 number ArabicPeriod from 1
      #|    "Second" Libertinus Serif 11 #000000 en
      #|box 10,153.88 200x28
      #|  par left spacing 14 margin 17.61 indent -17.61 number AlphaLcParenBoth from 1
      #|    "Alpha" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 17.61 indent -17.61 number AlphaLcParenBoth from 1
      #|    "Beta" Libertinus Serif 11 #000000 en
      #|box 10,188.71 200x28
      #|  par left spacing 14 margin 16.86 indent -16.86 number RomanLcPeriod from 3
      #|    "Three" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 16.86 indent -16.86 number RomanLcPeriod from 3
      #|    "Four" Libertinus Serif 11 #000000 en
      #|box 10,223.53 200x28
      #|  par left spacing 14 margin 35.4 indent -35.4 no-marker
      #|    "Step 1:	Plan" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 35.4 indent -35.4 no-marker
      #|    "Step 2:	Do" Libertinus Serif 11 #000000 en
      #|box 10,255.98 200x22
      #|  par left spacing 22 margin 14.54 indent -14.54 bullet "–" size 150% color #ff4136
      #|    "Dash" Libertinus Serif 11 #000000 en
      #|box 10,282.42 200x14
      #|  par left spacing 14 margin 12.83 indent -12.83 bullet "◆" color #0074d9
      #|    "Diamond" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a label without a paragraph in its list's box stays text" {
  // An empty item, or one that starts with a figure, a table, a display
  // equation or a nested list: the label is a paragraph of its own, as
  // PowerPoint shows no marker on an empty paragraph.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 300pt, margin: 10pt)
        #|+ #figure(rect(height: 10pt), caption: [A box])
        #|+
        #|+ - Nested first
        #|+ #table(stroke: none)[Cell]
        #|+ $ x^2 $
        #|+ Last
      ),
    ),
    content=(
      #|box 10,6.24 200x14
      #|  par left spacing 14 no-marker
      #|    "1." Libertinus Serif 11 #000000 en
      #|box 10,23.39 200x14
      #|  par left spacing 14 margin 72.23 no-marker
      #|    "Figure 1: A box" Libertinus Serif 11 #000000 en
      #|box 10,37.78 200x28
      #|  par left spacing 14 no-marker
      #|    "2." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 no-marker
      #|    "3." Libertinus Serif 11 #000000 en
      #|box 10,52.16 200x28
      #|  par left spacing 14 margin 22.4 indent -9.36 level 1 bullet "•"
      #|    "Nested first" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 no-marker
      #|    "4." Libertinus Serif 11 #000000 en
      #|cell 0,0: box 28.03,71.55 17.83x14
      #|  par left spacing 14 no-marker
      #|    "Cell" Libertinus Serif 11 #000000 en
      #|box 10,92.81 200x14
      #|  par left spacing 14 no-marker
      #|    "5." Libertinus Serif 11 #000000 en
      #|box 10,93.81 200x27.93
      #|  par center spacing 14.66 as 100% margin 12.42 no-marker
      #|    display "𝑥²" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 1 margin 13.03 indent -13.03 number ArabicPeriod from 6
      #|    "Last" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "labels that PowerPoint numbers differently stay text" {
  // Numbers from 0, with leading zeros, past z, counting down, or in a
  // face unlike the text after them; a marker scaled unlike its text
  // stays with it. Upper-case Roman numerals and a single letter that
  // could be Roman are numbered.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 400pt, margin: 10pt)
        #|#enum(start: 0)[Zero][One]
        #|#enum(numbering: n => "0" + str(n) + ".")[Padded]
        #|#enum(numbering: "a.", start: 26)[Z][AA]
        #|#enum(reversed: true)[Two][One]
        #|#enum(numbering: "I.")[First][Second]
        #|#enum(numbering: "a.", start: 3)[C]
        #|#enum[*Bold* first]
        #|#list(marker: scale(80%)[•])[Scaled marker]
        #|#enum[One][Two][Five]
        #|- Outer
        #|  + A
        #|  #enum[Again]
      ),
    ),
    content=(
      #|box 10,6.24 200x28
      #|  par left spacing 14 margin 13.03 indent -13.03 no-marker
      #|    "0.	Zero" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 13.03 indent -13.03 no-marker
      #|    "1.	One" Libertinus Serif 11 #000000 en
      #|box 10,41.06 200x14
      #|  par left spacing 14 margin 18.15 indent -18.15 no-marker
      #|    "01.	Padded" Libertinus Serif 11 #000000 en
      #|box 10,61.5 200x28
      #|  par left spacing 14 margin 17.97 indent -17.97 no-marker
      #|    "z.	Z" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 17.97 indent -17.97 no-marker
      #|    "aa.	AA" Libertinus Serif 11 #000000 en
      #|box 10,96.33 200x28
      #|  par left spacing 14 margin 13.03 indent -13.03 no-marker
      #|    "2.	Two" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 13.03 indent -13.03 no-marker
      #|    "1.	One" Libertinus Serif 11 #000000 en
      #|box 10,131.15 200x28
      #|  par left spacing 14 margin 14.45 indent -14.45 number RomanUcPeriod from 1
      #|    "First" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 14.45 indent -14.45 number RomanUcPeriod from 1
      #|    "Second" Libertinus Serif 11 #000000 en
      #|box 10,165.98 200x14
      #|  par left spacing 14 margin 12.63 indent -12.63 number AlphaLcPeriod from 3
      #|    "C" Libertinus Serif 11 #000000 en
      #|box 10,186.42 200x14
      #|  par left spacing 14 margin 13.03 indent -13.03 no-marker
      #|    "1.	" Libertinus Serif 11 #000000 en
      #|    "Bold" Libertinus Serif 11 #000000 en bold
      #|    " first" Libertinus Serif 11 #000000 en
      #|box 10,206.86 200x14
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•" size 80%
      #|    "Scaled marker" Libertinus Serif 11 #000000 en
      #|box 10,227.29 200x43
      #|  par left spacing 14 margin 13.03 indent -13.03 number ArabicPeriod from 1
      #|    "One" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 13.03 indent -13.03 number ArabicPeriod from 1
      #|    "Two" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 margin 13.03 indent -13.03 number ArabicPeriod from 1
      #|    "Five" Libertinus Serif 11 #000000 en
      #|box 10,276.51 200x28
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Outer" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 22.4 indent -13.03 level 1 number ArabicPeriod from 1
      #|    "A" Libertinus Serif 11 #000000 en
      #|box 10,311.33 200x14
      #|  par left spacing 14 margin 22.4 indent -13.03 level 1 number ArabicPeriod from 1
      #|    "Again" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a term starts its description's first line" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 150pt, margin: 10pt)
        #|/ Term: A description long enough to wrap onto a second line here.
        #|/ Other: Short.
      ),
    ),
    content=(
      #|box 10,6.43 202.75x43
      #|  par left spacing 14 margin 22 indent -22
      #|    "Term" Libertinus Serif 11 #000000 en bold
      #|    " " Libertinus Serif 11 #000000 en tracking 3.85
      #|    "A description long enough to wrap onto a second line here." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 margin 22 indent -22
      #|    "Other" Libertinus Serif 11 #000000 en bold
      #|    " " Libertinus Serif 11 #000000 en tracking 3.85
      #|    "Short." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "table cells, headers and footers get boxes of their own" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 20pt, header: [Head], footer: context counter(page).display())
        #|#table(columns: 2, [a], [b], [c], [d])
        #|- One
        #|- Two
      ),
    ),
    content=(
      #|box 20,3 160x14
      #|  par left spacing 14
      #|    "Head" Libertinus Serif 11 #000000 en
      #|cell 0,0: box 25,21.24 5.03x14
      #|  par left spacing 14
      #|    "a" Libertinus Serif 11 #000000 en
      #|cell 0,1: box 40.03,21.24 5.57x14
      #|  par left spacing 14
      #|    "b" Libertinus Serif 11 #000000 en
      #|cell 1,0: box 25,38.48 5.03x14
      #|  par left spacing 14
      #|    "c" Libertinus Serif 11 #000000 en
      #|cell 1,1: box 40.03,38.48 5.57x14
      #|  par left spacing 14
      #|    "d" Libertinus Serif 11 #000000 en
      #|box 20,63.91 160x28
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "One" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Two" Libertinus Serif 11 #000000 en
      #|box 20,132.24 160x14
      #|  par left spacing 14
      #|    "1" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a page of another size is scaled and centred on the slide" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|First
        #|#set page(width: 100pt, height: 100pt)
        #|Second
      ),
    ),
    content=(
      #|slide 1
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "First" Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 60,6.24 80x14
      #|  par left spacing 14
      #|    "Second" Libertinus Serif 11 #000000 en
      #|warning: a PPTX deck has one slide size, but the pages have different sizes (page 2 is scaled to fit the size of page 1)
      #|
    ),
  )
}

///|
async test "gradient and stroked text degrade with a warning" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#text(fill: gradient.linear(red, blue))[Gradient]
        #|#text(stroke: 0.5pt + red)[Stroked]
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "Gradient" Libertinus Serif 11 #a37095 en
      #|    " Stroked" Libertinus Serif 11 #000000 en
      #|warning: PPTX export does not support gradients on text yet (the text has the gradient's middle colour)
      #|warning: PPTX export does not support stroked text yet (the text is drawn without its stroke)
      #|
    ),
  )
}

///|
async test "a line ending in punctuation stays centred" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#align(center)[Words that wrap right after this comma, and then go on for a while.]
      ),
    ),
    content=(
      #|box 16.48,6.43 167.04x28
      #|  par center spacing 14
      #|    "Words that wrap right after this comma, and then go on for a while." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "page margins need not be round numbers and margins are never negative" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 13.37pt)
        #|#lorem(12)
        #|
        #|#lorem(10)
      ),
    ),
    content=(
      #|box 13.37,10 176.01x77
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "text in grid cells keeps to its cell" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#grid(columns: (1fr, 1fr), gutter: 10pt)[Short left text that wraps onto lines][Right]
      ),
    ),
    content=(
      #|box 10,6.43 84.82x28
      #|  par left spacing 14
      #|    "Short left text that wraps onto lines" Libertinus Serif 11 #000000 en
      #|box 105,6.24 24.33x14 nowrap
      #|  par left spacing 14
      #|    "Right" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a cell inlined into its row keeps to its lines, not the row's width" {
  // Layout inlines the first cell of a row into the row's frame, which is
  // as wide as the grid; the cell beside it has a frame of its own.
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#grid(columns: (1.2fr, 1fr), gutter: 20pt,
        #|  [#set par(justify: true)
        #|   Typst lays out text with care: it hyphenates, justifies, and hangs punctuation into the margin. The export reads where every line landed.],
        #|  [#set text(size: 14pt, style: "italic")
        #|   "Typography is what language looks like."
        #|   #v(6pt)
        #|   #align(right, text(size: 9pt, style: "normal")[— Ellen Lupton])],
        #|)
        #|#grid(columns: (1fr, 1fr), gutter: 10pt)[Text beside an empty cell, which leaves no frame][]
      ),
    ),
    content=(
      #|box 20,17.01 130.91x70
      #|  par justify spacing 14
      #|    "Typst lays out text with care: it hyphenates, justifies, and hangs punctuation into the margin. The export reads where every line landed." Libertinus Serif 11 #000000 en
      #|box 170.91,15.16 109.09x82
      #|  par left spacing 18
      #|    "“Typography is what language looks like.”" Libertinus Serif 14 #000000 en italic
      #|  par right spacing 12 before 16
      #|    "— Ellen Lupton" Libertinus Serif 9 #000000 en
      #|box 20,103.64 118.83x28
      #|  par left spacing 14
      #|    "Text beside an empty cell, which leaves no frame" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "stacked pieces of an equation read in a line" {
  // A fraction (pieces above and below its bar) reads num/den, limits
  // become a subscript and a superscript, and a line of an equation alone
  // sits on its baseline, not on its numerator's. Scripts and a radical's
  // bar make no fraction.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|A half is $display(1/2)$ of it.
        #|
        #|Sum $display(sum_(i=1)^n) x$ here.
        #|
        #|$(a+b)/c + x$
        #|
        #|$x_i^2 + sqrt(y)$
      ),
    ),
    content=(
      #|box 10,1.23 180x57.71
      #|  par left spacing 14.39 as 109%
      #|    "A half is " Libertinus Serif 11 #000000 en
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " of it." Libertinus Serif 11 #000000 en
      #|  par left spacing 14.39 as 109% before 1
      #|    "Sum " Libertinus Serif 11 #000000 en
      #|    inline "∑ᵢ₌₁ⁿ 𝑥" NewComputerModernMath 11 #000000 en
      #|    " here." Libertinus Serif 11 #000000 en
      #|box 10,61.76 36.57x16.84 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎+𝑏)/𝑐 + 𝑥" NewComputerModernMath 11 #000000 en
      #|box 10,83.03 39.6x16.05 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑥ᵢ² + √𝑦" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline box's inset is no space, and a gap's space is plain and as wide as Typst's" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#show raw: box.with(inset: (x: 3pt))
        #|call `f`(x) now
        #|
        #|Name#h(0.5em)#underline[Value]
      ),
    ),
    content=(
      #|box 10,6.24 180x34
      #|  par left spacing 14
      #|    "call " Libertinus Serif 11 #000000 en
      #|    "f" DejaVu Sans Mono 8.8 #000000 en
      #|    "(x) now" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Name" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 2.75
      #|    "Value" Libertinus Serif 11 #000000 en underline
      #|
    ),
  )
}

///|
async test "a gap that starts a line is a no-break space as wide as it, a right-to-left word none" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|First \
        #|#h(1fr) pushed right \
        #|#h(2em) indented \
        #|#text(fill: red)[שלום] עולם end \
        #|last
      ),
    ),
    content=(
      #|box 10,7.01 180x70
      #|  par left spacing 14
      #|    "First" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    " " Libertinus Serif 11 #000000 en tracking 120.22
      #|    "pushed right" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    " " Libertinus Serif 11 #000000 en tracking 19.25
      #|    "indented" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "שלום" Libertinus Serif 11 #ff4136 en
      #|    " עולם end" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "last" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "inline equations and quotes continue the text around them" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#block(stroke: 1pt)[Let $x$ be real, as #quote[they] say.]
      ),
    ),
    content=(
      #|box 10,6.72 180x14.39
      #|  par left spacing 14.39 as 109%
      #|    "Let " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    " be real, as “they” say." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "runs against the paragraph's direction keep their reading order" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|English with *שלום* עולם inside.
        #|
        #|#text(lang: "he")[שלום *Hello* World סוף]
      ),
    ),
    content=(
      #|box 10,6.24 180x34
      #|  par left spacing 14
      #|    "English with " Libertinus Serif 11 #000000 en
      #|    "שלום" Libertinus Serif 11 #000000 en bold
      #|    " עולם inside." Libertinus Serif 11 #000000 en
      #|  par right spacing 14 before 6 rtl
      #|    "שלום " Libertinus Serif 11 #000000 he
      #|    "Hello" Libertinus Serif 11 #000000 en bold
      #|    " World" Libertinus Serif 11 #000000 en
      #|    " סוף" Libertinus Serif 11 #000000 he
      #|
    ),
  )
}

///|
async test "parts of a line set apart get boxes of their own" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt, footer: [Author #h(1fr) 2026])
        #|Body.
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "Body." Libertinus Serif 11 #000000 en
      #|box 10,139.24 32.14x14 nowrap
      #|  par left spacing 14
      #|    "Author" Libertinus Serif 11 #000000 en
      #|box 169.54,139.24 20.46x14 nowrap
      #|  par left spacing 14
      #|    "2026" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "text in a block or cell keeps inside its inset" {
  // A frame includes its inset; the lines show where the column is inside.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 250pt, margin: 10pt)
        #|#block(width: 150pt, inset: 6pt)[#set par(justify: true); #lorem(20)]
        #|#block(width: 150pt, inset: 6pt, align(center)[Centred text in an inset block that wraps])
        #|#table(columns: (1fr, 1fr), [#lorem(8)], [#set par(justify: true); #lorem(12)])
      ),
    ),
    content=(
      #|box 16,13.01 141.39x70
      #|  par justify spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magnam ali{shy}quam quaerat." Libertinus Serif 11 #000000 en
      #|box 17.22,102.42 135.55x28
      #|  par center spacing 14
      #|    "Centred text in an inset block that wraps" Libertinus Serif 11 #000000 en
      #|cell 0,0: box 15,148.64 82.75x56
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit." Libertinus Serif 11 #000000 en
      #|cell 0,1: box 105,148.83 80x70
      #|  par justify spacing 14
      #|    "Lorem ipsum do{shy}lor sit amet, con{shy}sectetur adipisc{shy}ing elit, sed do eiusmod tempor." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "CJK text keeps to its block, breaking between ideographs" {
  // No space shows these breaks (the bundled fonts have no CJK glyphs, so
  // layout uses their fallback advances); the block's width keeps them.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set text(lang: "zh")
        #|#set par(justify: true)
        #|#block(width: 100pt)[好的排版在每一种语言里都很重要。好的排版在每一种语言里都很重要。好的排版]
      ),
    ),
    content=(
      #|box 10,6.43 100.06x28
      #|  par justify spacing 14
      #|    "好的排版在每一种语言里都很重要。好的排版在每一种语言里都很重要。好的排版" Libertinus Serif 11 #000000 zh
      #|
    ),
  )
}

///|
async test "loose text far apart is not one paragraph" {
  // One paragraph would need a line spacing as tall as the gap, which puts
  // its box's top far above the slide.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#stack(spacing: 1fr, [Top], [Bottom])
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "Top" Libertinus Serif 11 #000000 en
      #|box 10,129 180x14
      #|  par left spacing 14
      #|    "Bottom" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "content placed in an inline box off its line is apart from its paragraph" {
  // A diagram's labels on a canvas in a line of text: each is where it is
  // placed, a box of its own, not a line of the paragraph or of the label
  // beside it; the paragraph goes on after the canvas. Placed text on the
  // line (a badge, badges side by side, a custom list number, also in
  // content placed as a whole) stays in its paragraph, which keeps its
  // title and its list's indent and numbering, and so does a line of its
  // own before the paragraph's next. A circuit's gate label beside a wire
  // is apart from the label at the wire's start, a little off its
  // baseline (quill's, scaled). Badges in boxes of their own stay on their
  // line at any size, also in a box of a heading's lines, and so do a
  // label's subscript and a badge in a label, also in a diagram's node.
  // Labels in a box that draws nothing else (a badge of two sizes, a
  // section label over a title) are on no canvas: text of the line, also
  // with its text's decorations, its own fill set out of it, or an accent
  // (a dot, a bar) beside labels centred on one row or text of the box's
  // own. A diagram's labels in a heading are no title.
  let page = "#set page(width: 400pt, height: 150pt, margin: 20pt)\n#set text(size: 20pt)\n"
  inspect(
    boxes(
      page +
      (
        #|Before #box(width: 150pt, height: 60pt, {
        #|  place(top + left, move(dy: 12pt, box(inset: 4pt)[Source]))
        #|  place(top + left, move(dx: 65pt, box(inset: 4pt)[edit]))
        #|  place(dx: 50pt, dy: 26pt, line(length: 15pt))
        #|}) after.
      ),
    ) +
    boxes(page + "See #box(width: 0.75em, height: 0.65em)[#place[X]] here.") +
    boxes(page + "See #box(width: 0.75em, height: 1em)[#place[X]] here.") +
    boxes(
      page +
      "= Release #box(width: 1em, height: 1em, fill: yellow, radius: 50%)[#place(center + horizon)[#text(0.8em)[2]]]",
    ) +
    boxes(page + "= Release #box(width: 1.1em, height: 0.65em)[#place[$x^2$]]") +
    boxes(
      page +
      "= Release #box(width: 1em, height: 1em, fill: yellow, radius: 50%)[#place(center + horizon)[2]]",
    ) +
    boxes(
      page + "- #box(width: 2em, height: 0.65em)[#place[Tip]] first\n\n- second",
    ) +
    boxes(
      page +
      "#set enum(numbering: n => box(width: 1em, height: 1em)[#place[#n.]])\n+ First\n+ Second",
    ) +
    boxes(
      page +
      "#let badge(n) = box(width: 1em, height: 1em, fill: yellow, radius: 50%)[#place(center + horizon)[#text(0.8em)[#n]]]\n= Release #badge(1) #badge(2)\n\nSee #badge[A] and #badge[B] here.",
    ) +
    boxes(
      page +
      "#place[= Release #box(width: 1em, height: 1em, fill: yellow, radius: 50%)[#place(center + horizon)[#text(0.8em)[2]]]]",
    ) +
    boxes(
      page +
      "#set enum(numbering: n => box(width: 1em, height: 1em)[#place[#n.]])\n#place[\n+ First\n+ Second\n]",
    ) +
    boxes(
      page +
      "= #box(width: 1em, height: 1em)[#place(center + horizon)[1]] \\ Welcome",
    ) +
    boxes(
      page +
      (
        #|#align(center, box(width: 160pt, height: 70pt, {
        #|  place(dx: 0pt, dy: 10pt)[$|0〉$]
        #|  place(dx: 30pt, dy: 14pt, line(length: 80pt))
        #|  place(dx: 70pt, dy: 6pt, box(stroke: 1pt, fill: white, inset: 5pt)[$H$])
        #|  place(dx: 0pt, dy: 45pt)[$|0〉$]
        #|  place(dx: 30pt, dy: 49pt, line(length: 80pt))
        #|}))
      ),
    ) +
    boxes(
      page +
      (
        #|#let badge(n) = box(width: 1em, height: 1em)[#place(center + horizon)[#n]]
        #|= Release #badge[1] #badge[#text(0.8em)[10]]
        #|
        #|= #box(width: 10em)[#badge[1] \ Welcome]
        #|
        #|See #box(width: 120pt, height: 30pt, { place[GND]; place(dx: 70pt)[V#sub[CC]] })
        #|
        #|See #box(width: 200pt, height: 40pt)[#place(dx: 10pt, dy: 20pt)[Step #badge(1) done]] here.
      ),
    ) +
    boxes(
      page +
      (
        #|#let badge(n) = box(width: 1em, height: 1em, fill: yellow, radius: 50%)[#place(center + horizon)[#text(0.8em)[#n]]]
        #|#let change = box(width: 2.6em, height: 1em)[#place(left + horizon)[42]#place(right + horizon)[#text(.75em)[+5%]]]
        #|= Sales #change
        #|
        #|= #box(width: 100%, height: 2em)[#place(top + left)[#text(.7em, blue)[SECTION 01]] #align(bottom)[Introduction]]
        #|
        #|#box(width: 240pt, height: 50pt, {
        #|  place(dx: 0pt, dy: 10pt)[Node A]
        #|  place(dx: 110pt, dy: 14pt)[#badge[1] Node B]
        #|  place(dx: 70pt, dy: 20pt, line(length: 35pt))
        #|})
      ),
    ) +
    boxes(
      page +
      (
        #|= Sales #box(width: 2.6em, height: 1em)[#place(left + horizon)[#underline[42]]#place(right + horizon)[#text(.75em)[+5%]]]
        #|
        #|= Sales #box(width: 2.6em, height: 1em, fill: yellow, outset: 2pt)[#place(left + horizon)[42]#place(right + horizon)[#text(.75em)[+5%]]]
      ),
    ) +
    boxes(
      page +
      (
        #|= Status #box(width: 4em, height: 1em, fill: luma(240), radius: 4pt)[#place(left + horizon, dx: 4pt)[#circle(radius: 3pt, fill: green)]#place(left + horizon, dx: 14pt)[OK]#place(right + horizon, dx: -4pt)[#text(.7em)[99%]]]
      ),
    ) +
    boxes(
      page +
      (
        #|= #box(width: 100%, height: 2.2em)[#place(left, rect(width: 3pt, height: 2.2em, fill: blue))#place(top + left, dx: 8pt)[#text(.6em)[CHAPTER 1]]#align(bottom)[#h(8pt)Overview]]
      ),
    ) +
    boxes(
      page +
      (
        #|= #box(width: 120pt, height: 50pt, {
        #|  place(dx: 0pt, dy: 30pt)[A]
        #|  place(dx: 40pt, dy: 0pt)[f]
        #|  place(dx: 15pt, dy: 38pt, line(length: 60pt))
        #|  place(dx: 100pt, dy: 30pt)[B]
        #|}) Linear maps
      ),
    ),
    content=(
      #|box 20,60 360x26
      #|  par left spacing 26
      #|    "Before" Libertinus Serif 20 #000000 en
      #|box 78.2,29.16 150x26
      #|  par left spacing 26 indent 4
      #|    "Source" Libertinus Serif 20 #000000 en
      #|box 78.2,17.16 150x26
      #|  par left spacing 26 indent 69
      #|    "edit" Libertinus Serif 20 #000000 en
      #|box 20,60 360x26
      #|  par left spacing 26 indent 208.2
      #|    " after." Libertinus Serif 20 #000000 en
      #|box 20,13.16 360x26
      #|  par left spacing 26
      #|    "See X here." Libertinus Serif 20 #000000 en
      #|box 20,20 360x26
      #|  par left spacing 26
      #|    "See X here." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 131.35x36 heading [title]
      #|  par left spacing 36
      #|    "Release " Libertinus Serif 28 #000000 en bold
      #|    "2" Libertinus Serif 22.4 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,11 134.15x36.26 heading [title]
      #|  par left spacing 36.26 as 107.92%
      #|    "Release " Libertinus Serif 28 #000000 en bold
      #|    inline "𝑥²" NewComputerModernMath 28 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 131.35x36 heading [title]
      #|  par left spacing 36
      #|    "Release 2" Libertinus Serif 28 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,13.16 360x63
      #|  par left spacing 26 margin 17.02 indent -17.02 bullet "•"
      #|    "Tip first" Libertinus Serif 20 #000000 en
      #|  par left spacing 26 before 11 margin 17.02 indent -17.02 bullet "•"
      #|    "second" Libertinus Serif 20 #000000 en
      #|box 20,20 360x59
      #|  par left spacing 26 margin 30 indent -30 number ArabicPeriod from 1
      #|    "First" Libertinus Serif 20 #000000 en
      #|  par left spacing 26 before 7 margin 30 indent -30 number ArabicPeriod from 1
      #|    "Second" Libertinus Serif 20 #000000 en
      #|box 20,21 166.35x36 heading [title]
      #|  par left spacing 36
      #|    "Release " Libertinus Serif 28 #000000 en bold
      #|    "1" Libertinus Serif 22.4 #000000 en bold
      #|    " " Libertinus Serif 28 #000000 en bold
      #|    "2" Libertinus Serif 22.4 #000000 en bold
      #|box 20,63 360x26
      #|  par left spacing 26
      #|    "See " Libertinus Serif 20 #000000 en
      #|    "A" Libertinus Serif 16 #000000 en
      #|    " and " Libertinus Serif 20 #000000 en
      #|    "B" Libertinus Serif 16 #000000 en
      #|    " here." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 131.35x36 heading [title]
      #|  par left spacing 36
      #|    "Release " Libertinus Serif 28 #000000 en bold
      #|    "2" Libertinus Serif 22.4 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,20 360x59
      #|  par left spacing 26 margin 30 indent -30 number ArabicPeriod from 1
      #|    "First" Libertinus Serif 20 #000000 en
      #|  par left spacing 26 before 7 margin 30 indent -30 number ArabicPeriod from 1
      #|    "Second" Libertinus Serif 20 #000000 en
      #|box 20,12.14 360x82 heading [title]
      #|  par left spacing 41 indent 6.8
      #|    "1" Libertinus Serif 28 #000000 en bold
      #|    <br>
      #|    "Welcome" Libertinus Serif 28 #000000 en bold
      #|box 120,23.67 25.56x26.66 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "|0〉" NewComputerModernMath 20 #000000 en
      #|box 195,24.67 18.18x26.66 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "𝐻" NewComputerModernMath 20 #000000 en
      #|box 120,58.67 25.56x26.66 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "|0〉" NewComputerModernMath 20 #000000 en
      #|slide 1
      #|box 20,21 166.35x36 heading [title]
      #|  par left spacing 36
      #|    "Release 1 " Libertinus Serif 28 #000000 en bold
      #|    "10" Libertinus Serif 22.4 #000000 en bold
      #|slide 2
      #|box 20,12.14 280x82 heading [title]
      #|  par left spacing 41 indent 6.8
      #|    "1" Libertinus Serif 28 #000000 en bold
      #|    <br>
      #|    "Welcome" Libertinus Serif 28 #000000 en bold
      #|box 20,109.26 74.42x26 nowrap
      #|  par left spacing 26
      #|    "See GND" Libertinus Serif 20 #000000 en
      #|box 122.72,92.42 28.54x26 nowrap
      #|  par left spacing 26
      #|    "V" Libertinus Serif 20 #000000 en
      #|    "CC" Libertinus Serif 20 #000000 en baseline -25
      #|slide 3
      #|box 20,40 148.04x26 nowrap
      #|  par left spacing 26
      #|    "See Step 1 done" Libertinus Serif 20 #000000 en
      #|box 252.72,40 45.12x26 nowrap
      #|  par left spacing 26
      #|    " here." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|slide 1
      #|box 20,21 360x36 heading [title]
      #|  par left spacing 36
      #|    "Sales 42" Libertinus Serif 28 #000000 en bold
      #|    " " Libertinus Serif 21 #000000 en bold tracking 3.32
      #|    "+5%" Libertinus Serif 21 #000000 en bold
      #|slide 2
      #|box 20,0.82 360x86 heading [title]
      #|  par left spacing 43
      #|    "SECTION 01" Libertinus Serif 19.6 #0074d9 en bold
      #|    <br>
      #|    "Introduction" Libertinus Serif 28 #000000 en bold
      #|slide 3
      #|box 20,23.16 240x26
      #|  par left spacing 26
      #|    "Node A" Libertinus Serif 20 #000000 en
      #|box 20,34 240x26
      #|  par left spacing 26 indent 116.28
      #|    "1" Libertinus Serif 16 #000000 en
      #|    " Node B" Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 360x36 heading [title]
      #|  par left spacing 36
      #|    "Sales " Libertinus Serif 28 #000000 en bold
      #|    "42" Libertinus Serif 28 #000000 en bold underline
      #|    " " Libertinus Serif 21 #000000 en bold tracking 3.32
      #|    "+5%" Libertinus Serif 21 #000000 en bold
      #|box 20,85 360x36 heading
      #|  par left spacing 36
      #|    "Sales 42" Libertinus Serif 28 #000000 en bold
      #|    " " Libertinus Serif 21 #000000 en bold tracking 3.32
      #|    "+5%" Libertinus Serif 21 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 196.03x36 heading [title]
      #|  par left spacing 36
      #|    "Status OK" Libertinus Serif 28 #000000 en bold
      #|    " " Libertinus Serif 19.6 #000000 en bold tracking 15.42
      #|    "99%" Libertinus Serif 19.6 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 28,-7.28 344x102 heading [title]
      #|  par left spacing 51
      #|    "CHAPTER 1" Libertinus Serif 16.8 #000000 en bold
      #|    <br>
      #|    "Overview" Libertinus Serif 28 #000000 en bold
      #|box 20,41.06 120x36 heading
      #|  par left spacing 36
      #|    "A" Libertinus Serif 28 #000000 en bold
      #|box 20,14.03 284x64 heading
      #|  par left spacing 32 margin 100 indent -60
      #|    "f" Libertinus Serif 28 #000000 en bold
      #|    <br>
      #|    "B Linear maps" Libertinus Serif 28 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|
    ),
  )
}

///|
async test "a word wider than its block widens the box, which keeps its lines" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#block(width: 60pt, align(center)[Supercalifragilisticexpialidocious])
        #|#block(width: 60pt)[Supercalifragilisticexpialidocious and more words]
      ),
    ),
    content=(
      #|box -34.12,6.24 148.24x14 nowrap
      #|  par left spacing 14
      #|    "Supercalifragilisticexpialidocious" Libertinus Serif 11 #000000 en
      #|box 10,27.06 148.24x42 nowrap
      #|  par left spacing 14
      #|    "Supercalifragilisticexpialidocious" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "and more" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "words" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "raised and lowered text stays on its line" {
  // On the line's baseline, with a warning: DrawingML's baseline offset
  // makes text a superscript or a subscript, smaller (`shifted`).
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|x#text(baseline: -0.7em)[up] y#text(baseline: 0.7em)[down] z
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "xup ydown z" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|
    ),
  )
}

///|
async test "a hyphen repeated at the start of a line is dropped" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set text(lang: "pt")
        #|#block(width: 22pt)[e-mail]
      ),
    ),
    content=(
      #|box 10,6.43 26.07x28
      #|  par left spacing 14
      #|    "e-mail" Libertinus Serif 11 #000000 pt
      #|
    ),
  )
}

///|
async test "a justified paragraph with a forced break stays justified" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set par(justify: true)
        #|#lorem(12) \
        #|#lorem(12)
      ),
    ),
    content=(
      #|box 10,6.82 181.16x56
      #|  par justify spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "empty lines between forced breaks are kept" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|One \ \ two \ three
      ),
    ),
    content=(
      #|box 10,6.82 180x56
      #|  par left spacing 14
      #|    "One" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    <br>
      #|    "two" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "three" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "turned text in a line is a box of its own, and the line keeps its place" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|Before #box(rotate(30deg)[turned]) after.
        #|#rotate(360deg)[Full turn]
      ),
    ),
    content=(
      #|box 10,6.24 32.01x14 nowrap
      #|  par left spacing 14
      #|    "Before" Libertinus Serif 11 #000000 en
      #|box 42.2,6.29 29.93x14 rot 30 nowrap
      #|  par left spacing 14
      #|    "turned" Libertinus Serif 11 #000000 en
      #|box 71.94,6.24 25.11x14 nowrap
      #|  par left spacing 14
      #|    " after." Libertinus Serif 11 #000000 en
      #|box 10,26.68 39.1x14 nowrap
      #|  par left spacing 14
      #|    "Full turn" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "scripts take the size of the text next to them" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|Big #text(size: 8pt)[x#super[2]] text.
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "Big " Libertinus Serif 11 #000000 en
      #|    "x" Libertinus Serif 8 #000000 en
      #|    "2" Libertinus Serif 8 #000000 en baseline 30
      #|    " text." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "formatting across paragraphs" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#highlight[One.
        #|
        #|Two] continues.
        #|
        #|#underline[Three.
        #|
        #|Four] continues.
      ),
    ),
    content=(
      #|box 10,6.24 180x75
      #|  par left spacing 14
      #|    "One." Libertinus Serif 11 #000000 en highlight #fffd11a1
      #|  par left spacing 14 before 6
      #|    "Two" Libertinus Serif 11 #000000 en highlight #fffd11a1
      #|    " continues." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Three." Libertinus Serif 11 #000000 en underline
      #|  par left spacing 14 before 6
      #|    "Four" Libertinus Serif 11 #000000 en underline
      #|    " continues." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a heading's number keeps its space; an outline's dots are not spaced" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set heading(numbering: "1.")
        #|#outline(title: none)
        #|= Introduction
        #|Name#h(0.8em)Value
      ),
    ),
    content=(
      #|box 10,6.24 180x14 nowrap
      #|  par left spacing 14
      #|    "1." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 2.75
      #|    "Introduction " Libertinus Serif 11 #000000 en
      #|    "......................." Libertinus Serif 11 #000000 en tracking 1.82
      #|    ". ⁠1" Libertinus Serif 11 #000000 en
      #|box 10,31.97 180x20 heading
      #|  par left spacing 20
      #|    "1." Libertinus Serif 15.4 #000000 en bold
      #|    " " Libertinus Serif 15.4 #000000 en bold tracking 0.77
      #|    "Introduction" Libertinus Serif 15.4 #000000 en bold
      #|box 10,51.46 180x14
      #|  par left spacing 14
      #|    "Name" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.05
      #|    "Value" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a centred heading spans its column and wraps" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#show heading: set align(center)
        #|= Results
        #|Body text under the heading.
      ),
    ),
    content=(
      #|box 10,4.93 180x20 heading [title]
      #|  par center spacing 20
      #|    "Results" Libertinus Serif 15.4 #000000 en bold
      #|box 10,24.42 180x14
      #|  par left spacing 14
      #|    "Body text under the heading." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a title slide whose lines are all centred" {
  inspect(
    boxes(
      (
        #|#set page(width: 400pt, height: 225pt, margin: 30pt)
        #|#set align(center + horizon)
        #|#text(size: 24pt)[A Title for the Talk]
        #|
        #|The Speaker
      ),
    ),
    content=(
      #|box 26.79,79.38 346.43x62
      #|  par center spacing 31
      #|    "A Title for the Talk" Libertinus Serif 24 #000000 en
      #|  par center spacing 14 before 17
      #|    "The Speaker" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a wide leading is not taken for empty lines" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set par(leading: 2em)
        #|#lorem(12)
      ),
    ),
    content=(
      #|box 10,-4.52 180.66x87
      #|  par left spacing 29
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline equation that layout breaks stays in order" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set par(first-line-indent: (amount: 1em, all: true))
        #|Some words before $a + b + c + d + e + f + g = h$ after.
      ),
    ),
    content=(
      #|box 10,6.52 182.75x29.33
      #|  par left spacing 14.66 as 111.08% indent 11
      #|    "Some words before " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 + 𝑏 + 𝑐 + 𝑑 + 𝑒 + 𝑓 + 𝑔 = ℎ" NewComputerModernMath 11 #000000 en
      #|    " after." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "paragraphs laid out far apart get their own boxes" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 200pt, margin: 10pt)
        #|Top text.
        #|#v(1fr)
        #|Bottom text.
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "Top text." Libertinus Serif 11 #000000 en
      #|box 10,179 180x14
      #|  par left spacing 14
      #|    "Bottom text." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a right-to-left paragraph that starts with code" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set text(lang: "he")
        #|`print` מדפיס את הטקסט על המסך.
      ),
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par right spacing 14 rtl
      #|    "print" DejaVu Sans Mono 8.8 #000000 en
      #|    " מדפיס את הטקסט על המסך." Libertinus Serif 11 #000000 he
      #|
    ),
  )
}

///|
async test "a justified paragraph with a hanging indent" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set par(justify: true, hanging-indent: 12pt)
        #|#lorem(24)
      ),
    ),
    content=(
      #|box 10,7.01 182.45x70
      #|  par justify spacing 14 margin 12 indent -12
      #|    "Lorem ipsum dolor sit amet, consecte{shy}tur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magnam aliquam quaerat voluptatem. Ut enim aeque." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "margins of different widths keep the line breaks" {
  // Both paragraphs have the same first line: it shows one edge, not two.
  // With the right margin unknown, the box reaches the widest line.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: (left: 40pt, right: 10pt, y: 10pt))
        #|#lorem(14)
        #|
        #|#lorem(10)
      ),
    ),
    content=(
      #|box 40,6.82 140.26x105
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do." Libertinus Serif 11 #000000 en
      #|
    ),
  )
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: (left: 10pt, right: 40pt, y: 10pt))
        #|#lorem(14)
        #|
        #|#lorem(10)
      ),
    ),
    content=(
      #|box 10,6.82 149.78x105
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "hyphenated left-aligned text wraps at its soft hyphens" {
  inspect(
    boxes(
      (
        #|#set page(width: 100pt, height: 150pt, margin: 10pt)
        #|#set text(hyphenate: true)
        #|Incomprehensibilities characterization
      ),
    ),
    content=(
      #|box 10,6.63 82.75x42
      #|  par left spacing 14
      #|    "Incomprehensi{shy}bilities character{shy}ization" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a link inside a link is the inner one's, and the rest the outer one's" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#outline(title: none)
        #|#link("https://a.org")[#link("https://b.org")[B] and A]
        #|#pagebreak()
        #|= Intro to #link("https://typst.app")[Typst]
      ),
    ),
    content=(
      #|slide 1
      #|box 20,16.24 260x14 nowrap
      #|  par left spacing 14
      #|    "Intro to " Libertinus Serif 11 #000000 en link page 2
      #|    "Typst" Libertinus Serif 11 #000000 en link https://typst.app
      #|    " " Libertinus Serif 11 #000000 en link page 2
      #|    "............................................." Libertinus Serif 11 #000000 en link page 2 tracking 1.69
      #|    ". ⁠2" Libertinus Serif 11 #000000 en link page 2
      #|box 20,36.68 260x14
      #|  par left spacing 14
      #|    "B" Libertinus Serif 11 #000000 en link https://b.org
      #|    " and A" Libertinus Serif 11 #000000 en link https://a.org
      #|slide 2
      #|box 20,14.93 260x20 heading [title]
      #|  par left spacing 20
      #|    "Intro to " Libertinus Serif 15.4 #000000 en bold
      #|    "Typst" Libertinus Serif 15.4 #000000 en bold link https://typst.app
      #|
    ),
  )
}

///|
async test "a box whose text is all one link is clicked as a whole, and links to its own slide are dropped" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(bottom + right, link("https://typst.app")[The Typst site])
        #|#place(top + right, [#link("https://typst.app")[See] #link("https://example.com")[$x$]])
        #|Text with a footnote.#footnote[A note.] See @fig.
        #|#figure(rect(width: 10pt, height: 10pt), caption: [A square]) <fig>
      ),
    ),
    content=(
      #|box 216.27,146.35 63.73x14 nowrap link https://typst.app
      #|  par left spacing 14
      #|    "The Typst site" Libertinus Serif 11 #000000 en
      #|box 255.71,16.72 24.29x14.39 nowrap
      #|  par left spacing 14.39 as 109%
      #|    "See" Libertinus Serif 11 #000000 en link https://typst.app
      #|    " " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en link https://example.com
      #|box 20,16.24 260x14
      #|  par left spacing 14
      #|    "Text with a footnote." Libertinus Serif 11 #000000 en
      #|    "1" Libertinus Serif 11 #000000 en baseline 30
      #|    " See Figure 1." Libertinus Serif 11 #000000 en
      #|box 20,53.83 260x14
      #|  par center spacing 14
      #|    "Figure 1: A square" Libertinus Serif 11 #000000 en
      #|box 20,171 260x12
      #|  par left spacing 12 indent 9.35
      #|    "1" Libertinus Serif 9.35 #000000 en baseline 30
      #|    "A note." Libertinus Serif 9.35 #000000 en
      #|
    ),
  )
}

///|
test "a URL's spaces and other letters a URI cannot hold are encoded" {
  inspect(
    uri_escaped("https://example.com/a b/über?q=\"x\"&r=%20#{y}"),
    content="https://example.com/a%20b/%C3%BCber?q=%22x%22&r=%20#%7By%7D",
  )
}

///|
async test "links are on their runs, and point to URLs or slides" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|See #link("https://typst.app")[the Typst site] or #link(<later>)[the next slide].
        #|#pagebreak()
        #|= Later <later>
        #|Back to #link((page: 1, x: 0pt, y: 0pt))[the start].
      ),
    ),
    content=(
      #|slide 1
      #|box 20,16.24 260x14
      #|  par left spacing 14
      #|    "See " Libertinus Serif 11 #000000 en
      #|    "the Typst site" Libertinus Serif 11 #000000 en link https://typst.app
      #|    " or " Libertinus Serif 11 #000000 en
      #|    "the next slide" Libertinus Serif 11 #000000 en link page 2
      #|    "." Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 20,14.93 260x20 heading [title]
      #|  par left spacing 20
      #|    "Later" Libertinus Serif 15.4 #000000 en bold
      #|box 20,34.42 260x14
      #|  par left spacing 14
      #|    "Back to " Libertinus Serif 11 #000000 en
      #|    "the start" Libertinus Serif 11 #000000 en link page 1
      #|    "." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a display equation's number stays text beside it" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)")
        #|Before.
        #|$ E = m c^2 $
        #|After.
      ),
    ),
    content=(
      #|box 10,6.24 200x35.93
      #|  par left spacing 14
      #|    "Before." Libertinus Serif 11 #000000 en
      #|  par center spacing 14.66 as 100% before 9
      #|    display "𝐸 = 𝑚𝑐²" NewComputerModernMath 11 #000000 en
      #|box 195.94,28.54 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 10,49.1 200x14
      #|  par left spacing 14
      #|    "After." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a display equation rebuilt at one call site keeps its number apart" {
  // A package that rebuilds the equation and its content (touying) gives
  // the content the equation's span, which layout gives the number too:
  // the formula tells the number's text, drawn last, from the content's.
  // Binomial parentheses are drawn with their element's span, the closing
  // one just before the number.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#let call(f, ..args) = f(..args)
        #|#call(math.equation, block: true, numbering: "(1)",
        #|  call(math.binom, [a], call(math.frac, [1], [2])))
      ),
    ),
    content=(
      #|box 14.29,8.39 191.43x27.21
      #|  par center spacing 27.21 as 100%
      #|    display "(a¦(1/2))" NewComputerModernMath 11 #000000 en
      #|box 195.94,13.26 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline fraction has its text's size; tall delimiters keep a display equation centred" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 160pt, margin: 10pt)
        #|Half is $1/2$ here.
        #|$ x = vec(a, b, c) $
      ),
    ),
    content=(
      #|box 10,5.45 200x65.8
      #|  par left spacing 14.39 as 109%
      #|    "Half is " Libertinus Serif 11 #000000 en
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " here." Libertinus Serif 11 #000000 en
      #|  par center spacing 42.61 as 100% before 7
      #|    display "𝑥 = (𝑎; 𝑏; 𝑐)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a code block is monospace text in its block, a paragraph per line" {
  let markup =
    #|#set page(width: 300pt, height: 200pt, margin: 10pt)
    #|#show raw.where(block: true): block.with(fill: luma(240), inset: 8pt, radius: 4pt, width: 100%)
    #|```rust
    #|fn main() {
    #|	let x = 1; // one
    #|}
    #|```
    #|Inline `let y` too.
  // The tab is the spaces Typst lays it out as (`raw.tab-size`). The
  // lines Typst kept whole stay whole: a viewer without the font draws
  // the code wider.
  inspect(
    shapes(markup),
    content=(
      #|roundRect 8421 10,10 280x47.5 fill #f0f0f0
      #|  text "fn main() {/  let x = 1; // one/}" inset 6.83 4.51 6.83 3.64 nowrap
      #|text "Inline let y too."
      #|
    ),
  )
  inspect(
    boxes(markup),
    content=(
      #|box 18,15.69 264x37 nowrap
      #|  par left spacing 12
      #|    "fn" DejaVu Sans Mono 8.8 #d73948 en
      #|    " " DejaVu Sans Mono 8.8 #000000 en
      #|    "main" DejaVu Sans Mono 8.8 #4b69c6 en
      #|    "() {" DejaVu Sans Mono 8.8 #000000 en
      #|  par left spacing 12
      #|    "  " DejaVu Sans Mono 8.8 #000000 en
      #|    "let" DejaVu Sans Mono 8.8 #d73948 en
      #|    " x " DejaVu Sans Mono 8.8 #000000 en
      #|    "=" DejaVu Sans Mono 8.8 #d73948 en
      #|    " " DejaVu Sans Mono 8.8 #000000 en
      #|    "1" DejaVu Sans Mono 8.8 #b60157 en
      #|    "; " DejaVu Sans Mono 8.8 #000000 en
      #|    "// one" DejaVu Sans Mono 8.8 #74747c en
      #|  par left spacing 12 before 1
      #|    "}" DejaVu Sans Mono 8.8 #000000 en
      #|box 10,66.94 280x14
      #|  par left spacing 14
      #|    "Inline " Libertinus Serif 11 #000000 en
      #|    "let y" DejaVu Sans Mono 8.8 #000000 en
      #|    " too." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a line of code that Typst wrapped wraps in PowerPoint too" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 200pt, margin: 10pt)
        #|#show raw.where(block: true): block.with(fill: luma(240), inset: 8pt, width: 100%)
        #|```
        #|let x = 1 // a comment that is far too long for one line
        #|```
      ),
    ),
    content=(
      #|rect 10,10 180x35.09 fill #f0f0f0
      #|  text "let x = 1 // a comment that is far too long for one line" inset 8 5.89 5.8 5.2
      #|
    ),
  )
}

///|
async test "a rebuilt equation's number of several pieces stays apart" {
  // A numbering function's pieces are texts of their own, after the
  // content's.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: n => [(#text(blue)[#n])])
        #|#let call(f, ..args) = f(..args)
        #|#call(math.equation, block: true, call(math.binom, [a], [b]))
      ),
    ),
    content=(
      #|box 14.29,8.39 191.43x21.88
      #|  par center spacing 21.88 as 100%
      #|    display "(a¦b)" NewComputerModernMath 11 #000000 en
      #|box 195.94,11.61 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(" NewComputerModernMath 11 #000000 en
      #|    "1" NewComputerModernMath 11 #0074d9 en
      #|    ")" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "the number of an equation of several lines has a box of its own" {
  // Layout centres the number beside the lines, in the equation's frame:
  // it is not a line of the equation's paragraph, nor of the next one.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)")
        #|$ a &= 1/2 \
        #|  b &= c $
        #|After.
      ),
    ),
    content=(
      #|box 10,8.39 200x38.84
      #|  par center spacing 38.84 as 100%
      #|    display "𝑎 = 1/2; 𝑏 = 𝑐" NewComputerModernMath 11 #000000 en
      #|box 195.94,21.37 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 10,56.66 200x14
      #|  par left spacing 14
      #|    "After." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a rebuilt equation's number of several runs stays apart" {
  // Latin and Greek are shaped apart, and so are scripts a font lacks: each
  // run has the equation's span.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#let call(f, ..args) = f(..args)
        #|#call(math.equation, block: true, numbering: "Eq. α1",
        #|  call(math.binom, [a], [b]))
        #|#call(math.equation, block: true, numbering: n => none,
        #|  call(math.binom, [c], [d]))
      ),
    ),
    content=(
      #|box 14.29,8.39 191.43x21.88
      #|  par center spacing 21.88 as 100%
      #|    display "(a¦b)" NewComputerModernMath 11 #000000 en
      #|box 182.94,11.61 27.06x15 nowrap
      #|  par left spacing 15
      #|    "Eq. α" NewComputerModernMath 11 #000000 en
      #|box 14.29,41.86 191.43x21.88
      #|  par center spacing 21.88 as 100%
      #|    display "(c¦d)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "numbers on the left, right to left, or as equations stay apart" {
  // Layout adds the number after the content wherever it puts it; right
  // to left, the bidi algorithm splits "(1)" into three runs.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 160pt, margin: 10pt)
        #|#let call(f, ..args) = f(..args)
        #|#set math.equation(numbering: "(1)", number-align: left + top)
        #|#call(math.equation, block: true, call(math.binom, [a], [b]))
        #|#set math.equation(numbering: n => $(#n)$, number-align: right)
        #|$ c = d $
        #|#set text(lang: "ar")
        #|#set math.equation(numbering: "(1)")
        #|#call(math.equation, block: true, call(math.binom, [e], [f]))
      ),
    ),
    content=(
      #|box 19.05,8.39 181.9x21.88
      #|  par center spacing 21.88 as 100%
      #|    display "(a¦b)" NewComputerModernMath 11 #000000 en
      #|box 10,11.61 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 19.05,41.11 181.9x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑐 = 𝑑" NewComputerModernMath 11 #000000 en
      #|box 195.94,40.11 14.06x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(2)" NewComputerModernMath 11 #000000 en
      #|box 19.05,62.82 181.9x21.76
      #|  par center spacing 21.76 as 100% rtl
      #|    display "(e¦f)" NewComputerModernMath 11 #000000 en
      #|box 195.94,66.03 14.06x15 nowrap
      #|  par right spacing 15 rtl
      #|    "(" NewComputerModernMath 11 #000000 ar
      #|    "3" NewComputerModernMath 11 #000000 en
      #|    ")" NewComputerModernMath 11 #000000 ar
      #|
    ),
  )
}

///|
async test "the number of an equation that stays text has a box of its own" {
  // PowerPoint's equations cannot hold a box: the spans tell the number.
  // A numbering is not taken for delimiters a set rule left out.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)")
        #|$ a + #box[b] $
        #|#set math.equation(numbering: "1")
        #|#set math.cases(delim: none)
        #|#let call(f, ..args) = f(..args)
        #|#call(math.equation, block: true, call(math.cases, [a], [b]))
      ),
    ),
    content=(
      #|box 14.29,6.51 191.43x15
      #|  par center spacing 15
      #|    "𝑎" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -1.21
      #|    "+" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -1.21
      #|    "b" NewComputerModernMath 11 #000000 en
      #|box 195.94,6.51 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 14.29,33.31 191.43x19.82
      #|  par center spacing 19.82 as 100%
      #|    display "a ; b" NewComputerModernMath 11 #000000 en
      #|box 204.5,35.43 5.5x15 nowrap
      #|  par left spacing 15
      #|    "2" NewComputerModernMath 11 #000000 en
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
async test "what a show rule or context makes in an equation is not its number" {
  // Their glyphs have spans of their own, as a numbering function's do;
  // the number is apart, a line of its own. A rebuilt equation's number in
  // runs of several colours keeps them all, not taken for delimiters.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 160pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)")
        #|#show "x": [y]
        #|$ a = x $
        #|$ #context [a = b] $
        #|#set math.equation(numbering: n => [(#text(blue)[#n])])
        #|#set math.cases(delim: none)
        #|#let call(f, ..args) = f(..args)
        #|#call(math.equation, block: true, call(math.cases, [a], [b]))
      ),
    ),
    content=(
      #|box 19.05,6.51 181.9x15
      #|  par center spacing 15
      #|    "𝑎" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "y" NewComputerModernMath 11 #000000 en
      #|box 195.94,6.51 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 19.05,29.6 181.9x15
      #|  par center spacing 15
      #|    "a" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "b" NewComputerModernMath 11 #000000 en
      #|box 195.94,29.6 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(2)" NewComputerModernMath 11 #000000 en
      #|box 19.05,55.61 181.9x19.82
      #|  par center spacing 19.82 as 100%
      #|    display "a ; b" NewComputerModernMath 11 #000000 en
      #|box 195.94,57.73 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(" NewComputerModernMath 11 #000000 en
      #|    "3" NewComputerModernMath 11 #0074d9 en
      #|    ")" NewComputerModernMath 11 #000000 en
      #|warning: PPTX export could not match an equation to its layout (the equation is text; rules from outside it, such as show rules, may change it)
      #|warning: PowerPoint's equations cannot hold `context` (the equation is text)
      #|
    ),
  )
}

///|
async test "an equation's number is what layout marks as its number" {
  // A numbering that shows nothing leaves all to the equation; one in
  // several runs, raised, spaced or with an equation, is all number, from
  // a helper too; what a show rule leaves of the formula stays its; a
  // hidden number takes no room in the equation.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 300pt, margin: 10pt)
        #|#set math.equation(numbering: _ => none)
        #|#show "x": [y]
        #|$ a = x $
        #|$ #context [a = b] $
        #|#let call(f, ..args) = f(..args)
        #|#set math.cases(delim: none)
        #|#call(math.equation, block: true, call(math.cases, [a], [b]))
        #|#set math.equation(numbering: "1")
        #|#show math.frac: it => it.num
        #|$ 2/1 $
        #|#set math.mat(delim: "[")
        #|#set math.equation(numbering: n => [Eq.#h(0.2em)\(#n#super[a])])
        #|$ mat(1, 2) $
        #|#set math.equation(numbering: n => $(#n + 1)$)
        #|$ mat(3, 4) $
        #|#let open = [(]
        #|#let fmt(n) = [#open#n)]
        #|#set math.equation(numbering: n => fmt(n))
        #|$ c = d $
        #|#set math.equation(numbering: n => hide[(#n)])
        #|$ e = f $
      ),
    ),
    content=(
      #|box 26.19,3.86 167.62x95.82
      #|  par center spacing 15
      #|    "𝑎" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "y" NewComputerModernMath 11 #000000 en
      #|  par center spacing 15 before 8
      #|    "a" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "b" NewComputerModernMath 11 #000000 en
      #|  par center spacing 19.82 as 100% before 11
      #|    display "a ; b" NewComputerModernMath 11 #000000 en
      #|  par center spacing 15 before 12
      #|    "2" NewComputerModernMath 11 #000000 en
      #|box 204.5,85.1 5.5x15 nowrap
      #|  par left spacing 15
      #|    "4" NewComputerModernMath 11 #000000 en
      #|box 26.19,107.55 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "[1, 2]" NewComputerModernMath 11 #000000 en
      #|box 173.54,106.55 36.46x15 nowrap
      #|  par left spacing 15
      #|    "Eq." NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -1.45
      #|    "(5" NewComputerModernMath 11 #000000 en
      #|    "a" NewComputerModernMath 11 #000000 en baseline 30
      #|    ")" NewComputerModernMath 11 #000000 en
      #|box 26.19,131.75 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "[3, 4]" NewComputerModernMath 11 #000000 en
      #|box 177,130.75 33x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(6 + 1)" NewComputerModernMath 11 #000000 en
      #|box 26.19,155.33 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑐 = 𝑑" NewComputerModernMath 11 #000000 en
      #|box 195.94,154.33 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(7)" NewComputerModernMath 11 #000000 en
      #|box 26.19,176.41 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑒 = 𝑓" NewComputerModernMath 11 #000000 en
      #|warning: PPTX export could not match an equation to its layout (the equation is text; rules from outside it, such as show rules, may change it)
      #|warning: PowerPoint's equations cannot hold `context` (the equation is text)
      #|
    ),
  )
}

///|
async test "an equation's number needs no span of its own" {
  // Text a numbering function makes from a string, content it shares with
  // the equation, a function with arguments, a rule drawn in it, and a
  // rebuilt equation's number made by a function.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 220pt, margin: 10pt)
        #|#set math.equation(numbering: n => text(blue, numbering("(1)", n)))
        #|$ a = b $
        #|#let tail = [7]
        #|#set math.equation(numbering: n => tail)
        #|$ x = #tail $
        #|#let fmt(prefix, n) = [#prefix (#n)]
        #|#set math.equation(numbering: fmt.with([Eq.]))
        #|$ c = d $
        #|#set math.equation(numbering: n => underline[(#n)])
        #|$ e = f $
        #|#set math.equation(numbering: n => block[(#n)])
        #|$ g = h $
        #|#let call(f, ..args) = f(..args)
        #|#call(math.equation, block: true, numbering: n => str(n), call(math.binom, [a], [b]))
      ),
    ),
    content=(
      #|box 26.19,7.63 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑎 = 𝑏" NewComputerModernMath 11 #000000 en
      #|box 195.94,6.63 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #0074d9 en
      #|box 26.19,28.47 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑥 = 7" NewComputerModernMath 11 #000000 en
      #|box 204.5,27.47 5.5x15 nowrap
      #|  par left spacing 15
      #|    "7" NewComputerModernMath 11 #000000 en
      #|box 26.19,49.54 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑐 = 𝑑" NewComputerModernMath 11 #000000 en
      #|box 175.93,48.54 34.07x15 nowrap
      #|  par left spacing 15
      #|    "Eq. (3)" NewComputerModernMath 11 #000000 en
      #|box 26.19,70.62 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑒 = 𝑓" NewComputerModernMath 11 #000000 en
      #|box 195.94,69.62 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(4)" NewComputerModernMath 11 #000000 en underline
      #|box 26.19,93.71 167.62x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑔 = ℎ" NewComputerModernMath 11 #000000 en
      #|box 195.94,92.71 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(5)" NewComputerModernMath 11 #000000 en
      #|box 26.19,117.55 167.62x21.88
      #|  par center spacing 21.88 as 100%
      #|    display "(a¦b)" NewComputerModernMath 11 #000000 en
      #|box 204.5,120.77 5.5x15 nowrap
      #|  par left spacing 15
      #|    "6" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a breakable equation has a number in each region" {
  // Layout numbers each region the equation is in; each is a number.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 90pt, margin: 10pt, columns: 2)
        #|#set math.equation(numbering: "(1)")
        #|#show math.equation: set block(breakable: true)
        #|#v(30pt)
        #|$ a \ b \ c \ d \ e $
      ),
    ),
    content=(
      #|box 10,34.86 96x39.97
      #|  par center spacing 13.52 as 100%
      #|    display "𝑎; 𝑏; 𝑐" NewComputerModernMath 11 #000000 en
      #|box 91.94,48.77 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 114,7.63 96x25.06
      #|  par center spacing 12.13 as 100%
      #|    display "𝑑; 𝑒" NewComputerModernMath 11 #000000 en
      #|box 195.94,12.7 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "hidden pieces of a one-line equation are on its line" {
  // A hidden numerator or limit is far from the baseline; the text after
  // the equation stays on the line, at its place.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 80pt, margin: 10pt)
        #|A $#hide[$1 + 2 + 3 + 4$]/2$ B $lim_(#hide[$x -> infinity$]) f$ C
      ),
    ),
    content=(
      #|box 10,5.37 200x16.27
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "/2" NewComputerModernMath 11 #000000 en
      #|    " B " Libertinus Serif 11 #000000 en
      #|    inline "lim 𝑓" NewComputerModernMath 11 #000000 en
      #|    " C" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "spacing at an equation's ends is the equation's" {
  // Shown or hidden, spacing at the end of an equation is in PowerPoint's
  // equation, and no space beside it stands for it again; nor beside a
  // picture, after a hidden piece.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 130pt, margin: 10pt)
        #|A $x#hide[#h(0.5em)]$B $x#h(0.5em)$C $#h(0.5em)y$D
        #|
        #|A $x#hide[$y y y y$]$#box(circle(radius: 3pt, fill: green))B
        #|
        #|$#h(1em)x$B
        #|
        #|A $x=#h(0.5em)$B $a + #h(2em)$foo $y=#h(0.5em)#h(0.5em)$C
        #|A$x=#hide[$y$]#h(0.5em)$B
        #|
        #|$#h(1em) frac(1/2, 3)$
      ),
    ),
    content=(
      #|box 10,6.72 200x76.55
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    "B " Libertinus Serif 11 #000000 en
      #|    inline "𝑥 " NewComputerModernMath 11 #000000 en
      #|    "C " Libertinus Serif 11 #000000 en
      #|    inline " 𝑦" NewComputerModernMath 11 #000000 en
      #|    "D" Libertinus Serif 11 #000000 en
      #|  par left spacing 14.39 as 109% before 6
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    "B" Libertinus Serif 11 #000000 en
      #|  par left spacing 14.39 as 109% before 7
      #|    inline " 𝑥" NewComputerModernMath 11 #000000 en
      #|    "B" Libertinus Serif 11 #000000 en
      #|  par left spacing 14.39 as 109% before 6
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥 =  " NewComputerModernMath 11 #000000 en
      #|    "B " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 +   " NewComputerModernMath 11 #000000 en
      #|    "foo " Libertinus Serif 11 #000000 en
      #|    inline "𝑦 =   " NewComputerModernMath 11 #000000 en
      #|    "C A" Libertinus Serif 11 #000000 en
      #|    inline "𝑥 =  " NewComputerModernMath 11 #000000 en
      #|    "B" Libertinus Serif 11 #000000 en
      #|box 10,85.37 18.49x20.5 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline " (1/2)/3" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "each region's part of a broken equation is an equation of its own" {
  // A tag that spans a line break spans the regions too: it goes on in the
  // next part, and the number takes nothing from it. A line that holds
  // what the reader cannot read tells nothing of its row (`context` may
  // break it): the whole equation is text, its rows lines of their own.
  // Lines that
  // layout does not break at (in `limits`) are no rows of their own. In a
  // heading, each part is a paragraph of its own.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 62pt, margin: 10pt, columns: 2)
        #|#show math.equation: set block(breakable: true)
        #|#set math.equation(numbering: "(1)")
        #|$ a \ b \ #underline[$"c" \ "d"$] \ e $
        #|#colbreak()
        #|$ a \ #hide[$b \ c$] \ d $
        #|#colbreak()
        #|$ a \ b \ c \ #box[d] $
        #|#colbreak()
        #|$ x + limits(a \ 1/2) \ 2/1 $
        #|#colbreak()
        #|= #v(20pt) $ p \ q \ r \ s $
        #|#colbreak()
        #|$ a \ b \ c \ d \ #h(1em, weak: true) $
        #|#colbreak()
        #|#v(40pt) $ limits(a \ b) $
      ),
    ),
    content=(
      #|slide 1
      #|box 11.61,8 111.48x42
      #|  par center spacing 14
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "c" NewComputerModernMath 12.77 #000000 en underline
      #|box 106.77,21.61 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(1)" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,9.52 111.48x28
      #|  par center spacing 14
      #|    "d" NewComputerModernMath 12.77 #000000 en underline
      #|    <br>
      #|    "𝑒" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,14.52 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(1)" NewComputerModernMath 12.77 #000000 en
      #|slide 2
      #|box 11.61,5.26 111.48x46.8
      #|  par center spacing 15.7 as 100%
      #|    display "𝑎" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(2)" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,8.48 111.48x15.4
      #|  par center spacing 17.03 as 100%
      #|    display "𝑑" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,7.48 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(2)" NewComputerModernMath 12.77 #000000 en
      #|slide 3
      #|box 11.61,7.96 111.48x42
      #|  par center spacing 14
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(3)" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,7.34 111.48x17
      #|  par center spacing 17
      #|    "d" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,7.34 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(3)" NewComputerModernMath 12.77 #000000 en
      #|slide 4
      #|box 11.61,9.74 111.48x42.94
      #|  par center spacing 42.94 as 100%
      #|    display "𝑥 + 𝑎; 1/2" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,38.62 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(4)" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,9.74 111.48x27.79
      #|  par center spacing 27.79 as 100%
      #|    display "2/1" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,15.77 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(4)" NewComputerModernMath 12.77 #000000 en
      #|slide 5
      #|slide 6
      #|box 11.61,2.52 111.48x44.76 heading
      #|  par center spacing 23 as 100%
      #|    display "𝑝; 𝑞" NewComputerModernMath 17.88 #000000 en
      #|box 100.24,16.91 22.86x24 nowrap
      #|  par left spacing 24
      #|    "(5)" NewComputerModernMath 17.88 #000000 en
      #|box 132.39,2.52 111.48x41.49 heading
      #|  par center spacing 19.73 as 100%
      #|    display "𝑟; 𝑠" NewComputerModernMath 17.88 #000000 en
      #|box 221.02,13.63 22.86x24 nowrap
      #|  par left spacing 24
      #|    "(5)" NewComputerModernMath 17.88 #000000 en
      #|slide 7
      #|box 11.61,5.26 111.48x46.8
      #|  par center spacing 15.7 as 100%
      #|    display "𝑎; 𝑏; 𝑐" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(6)" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,8.48 111.48x15.4
      #|  par center spacing 17.03 as 100%
      #|    display "𝑑" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,7.48 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(6)" NewComputerModernMath 12.77 #000000 en
      #|slide 8
      #|box 132.39,5.26 111.48x32.71
      #|  par center spacing 17.31 as 100%
      #|    display "𝑎; 𝑏" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,14.52 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(7)" NewComputerModernMath 12.77 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|warning: PowerPoint's equations cannot hold `underline` (the equation is text)
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
async test "a hidden piece of an equation of several rows is on the row it spans" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|$ a \ b + #hide[$(1000000)/2$] $
      ),
    ),
    content=(
      #|box 14.29,4.86 191.43x39.59
      #|  par center spacing 22.04 as 100%
      #|    display "𝑎; 𝑏 +" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "the number of an equation that shows nothing has a box of its own" {
  // A subslide before the equation's (touying's `#pause`) hides all of it.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)")
        #|$ #hide[$a = b$] $
      ),
    ),
    content=(
      #|box 195.94,6.63 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "the number of an equation in a heading has a box of its own" {
  // The heading goes on after it.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)", number-align: right)
        #|= Head $ a = b $ end
      ),
    ),
    content=(
      #|box 10,-2.93 200x60.98 heading [title]
      #|  par left spacing 30.49 as 164.98% margin 82.25 indent -82.25
      #|    "Head" Libertinus Serif 15.4 #000000 en bold
      #|    <br>
      #|    display "𝑎 = 𝑏" NewComputerModernMath 15.4 #000000 en
      #|box 190.32,34.42 19.68x21 nowrap
      #|  par left spacing 21
      #|    "(1)" NewComputerModernMath 15.4 #000000 en
      #|box 10,53.77 200x20 heading
      #|  par left spacing 20
      #|    "end" Libertinus Serif 15.4 #000000 en bold
      #|
    ),
  )
}

///|
async test "the number of an equation in a grid cell hugs it" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|#set math.equation(numbering: "(1)")
        #|#grid(columns: (1fr, 1fr), [$ a = b $], [Text.])
      ),
    ),
    content=(
      #|box 47.32,7.63 25.36x12.93 nowrap
      #|  par left spacing 14.66 as 100%
      #|    display "𝑎 = 𝑏" NewComputerModernMath 11 #000000 en
      #|box 95.94,6.63 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 110,6.24 22x14 nowrap
      #|  par left spacing 14
      #|    "Text." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "hidden pieces of an equation take their room" {
  // A display equation is centred with what it hides, and an inline one
  // is as wide: no space stands for what it hides. A row that is all
  // hidden widens none of the others.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 200pt, margin: 10pt)
        #|$ #hide[$a = b$] + c^2 $
        #|$ a = b #hide[$+ c^2$] $
        #|A$x#hide[$1 + 2 + 3 + 4 + 5 + 6$]$B
        #|$ a &= b \ c &= d \ #hide[$e e e e e e e e e e$] &#hide[$= f$] $
      ),
    ),
    content=(
      #|box 10,9.11 200x107.68
      #|  par center spacing 14.66 as 100%
      #|    display "+ 𝑐²" NewComputerModernMath 11 #000000 en
      #|  par center spacing 14.66 as 100% before 10
      #|    display "𝑎 = 𝑏" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14.39 as 109% before 8
      #|    "A" Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    "B" Libertinus Serif 11 #000000 en
      #|  par center spacing 41.43 as 100% before 8
      #|    display "𝑎 = 𝑏; 𝑐 = 𝑑" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a part's rows are layout's, by where their text comes from" {
  // A fence around a line break is rows of its own in layout, and what
  // layout ignores at the end makes no row: the reader's lines may be as
  // many and still other rows, and a region would show another's
  // fraction, whatever its source (a `let`, an operator's name). What each
  // row draws tells. Each shows its text.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 44pt, margin: 10pt)
        #|#show math.equation: set block(breakable: true)
        #|$ (a \ b) \ 1/2 \ 2/1 \ #h(1em, weak: true) $
        #|#let one = $1$
        #|#let two = $2$
        #|$ (a \ b) \ one/two \ two/one \ #sym.wj $
        #|#let pair = $a \ b$
        #|$ (pair) \ one/two \ two/one \ #context [] $
        #|$ (pair) \ 1/2 \ 2/1 \ #context [] $
        #|$ (a \ b) \ sin/cos \ cos/sin \ #context [] $
        #|$ #math.lr[( \ #hide[a] '] \ ' \ #context [] $
        #|$ a #context { linebreak() } 1/2 \ 2/1 \ #context [] $
      ),
    ),
    content=(
      #|slide 1
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 2
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 3
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 4
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 5
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 6
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 7
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 8
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 9
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 10
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 11
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 12
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 13
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 14
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 15
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 16
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 17
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 18
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 19
      #|box 8.57,22.38 342.86x24
      #|  par center spacing 24
      #|    "sin/cos" NewComputerModernMath 18 #000000 en
      #|slide 20
      #|box 8.57,18.61 342.86x24
      #|  par center spacing 24
      #|    "cos/sin" NewComputerModernMath 18 #000000 en
      #|slide 21
      #|box 8.57,11.83 342.86x24
      #|  par center spacing 24
      #|    "(" NewComputerModernMath 18 #000000 en
      #|slide 22
      #|box 8.57,9.84 342.86x50
      #|  par center spacing 25 margin 7.19
      #|    "‘" NewComputerModernMath 18 #000000 en
      #|    <br>
      #|    "′" NewComputerModernMath 18 #000000 en
      #|slide 23
      #|box 8.57,6.32 342.86x24
      #|  par center spacing 24
      #|    "𝑎" NewComputerModernMath 18 #000000 en
      #|slide 24
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 25
      #|box 8.57,22.54 342.86x24
      #|  par center spacing 24
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|warning: PPTX export could not tell which lines of an equation are in which column or page (the equation is text)
      #|warning: PowerPoint's equations cannot hold `context` (the equation is text)
      #|warning: PowerPoint's equations cannot hold `smartquote` (the equation is text)
      #|
    ),
  )
}

///|
async test "what an equation cannot show is told, wherever it is" {
  // An element that is no piece of the formula is in its row after a line
  // break at the end. A hidden piece of a number is in it. Spacing at the
  // start of an equation alone in its paragraph is the equation's, even
  // with no glyph on its baseline.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 80pt, margin: 10pt)
        #|#math.equation(block: true, [a] + linebreak() + box[d])
        #|#set math.equation(numbering: n => [(#n#hide[!])])
        #|$ a $
        #|$#h(1em)frac(1,2)$
      ),
    ),
    content=(
      #|slide 1
      #|box 9.52,3.82 200.95x49.93
      #|  par center spacing 15
      #|    "a" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    "d" NewComputerModernMath 11 #000000 en
      #|  par center spacing 14.66 as 100% before 7
      #|    display "𝑎" NewComputerModernMath 11 #000000 en
      #|box 192.88,39.42 17.12x15 nowrap
      #|  par left spacing 15
      #|    "(1" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.59
      #|    ")" NewComputerModernMath 11 #000000 en
      #|slide 2
      #|box 10,5.22 17.58x16.5 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline " 1/2" NewComputerModernMath 11 #000000 en
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
async test "a part that draws only what PowerPoint cannot hold is told" {
  // An equation in a row is what the row draws. Rows of an equation that
  // is text break where layout's do, whatever their text, in a heading too.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 62pt, margin: 10pt, columns: 2)
        #|#show math.equation: set block(breakable: true)
        #|$ a \ b \ c \ #box(width: 1em, height: 1em, fill: red) $
        #|$ a \ b \ c \ #box[$d$] $
        #|$ "A-" \ "B+" \ c \ #box[d] $
        #|= #v(20pt) $ p \ q \ r \ #box[s] $
      ),
    ),
    content=(
      #|slide 1
      #|box 11.61,5.26 111.48x46.8
      #|  par center spacing 15.7 as 100%
      #|    display "𝑎; 𝑏; 𝑐" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,32.36 111.48x17
      #|  par center spacing 17
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|slide 2
      #|box 11.61,7.99 111.48x46.89
      #|  par center spacing 14.09 as 101.96%
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    inline "𝑑" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,10.78 111.48x45
      #|  par center spacing 15
      #|    "A-" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "B+" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|slide 3
      #|box 11.61,7.34 111.48x17
      #|  par center spacing 17
      #|    "d" NewComputerModernMath 12.77 #000000 en
      #|slide 4
      #|box 11.61,2.52 111.48x46 heading
      #|  par left spacing 23
      #|    "𝑝" NewComputerModernMath 17.88 #000000 en
      #|    <br>
      #|    "𝑞" NewComputerModernMath 17.88 #000000 en
      #|box 132.39,1.54 111.48x48 heading
      #|  par left spacing 24 margin 1.11 indent -1.11
      #|    "𝑟" NewComputerModernMath 17.88 #000000 en
      #|    <br>
      #|    "s" NewComputerModernMath 17.88 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
async test "what draws nothing tells nothing" {
  // Hidden equations (touying's later subslides) are no equations, and
  // the equation whose parts draw it tells nothing of its own.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 62pt, margin: 10pt, columns: 2)
        #|#show math.equation: set block(breakable: true)
        #|#hide[$ #box(width: 1em, height: 1em, fill: red) $]
        #|#hide[#show "x": box(width: 1em, height: 1em, fill: red); $ x $]
        #|#hide[$ (a \ b) \ c \ d $]
        #|$ a \ b \ c \ #box[d] $
      ),
    ),
    content=(
      #|slide 1
      #|slide 2
      #|box 11.61,28.75 111.48x34
      #|  par center spacing 17
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,4.34 111.48x34
      #|  par center spacing 17
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "d" NewComputerModernMath 12.77 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
async test "an equation drawn as what it does not read is told" {
  // A show rule draws a box for the equation's text: its formula is not
  // what layout drew.
  inspect(
    boxes(
      (
        #|#show "x": box(width: 1em, height: 1em, fill: red)
        #|$ x $
        #|$ overline(#hide[$x$]) $
      ),
    ),
    content=(
      #|warning: PPTX export could not match an equation to its layout (the equation is text; rules from outside it, such as show rules, may change it)
      #|warning: PPTX export cannot place an equation that draws no text (what it draws is left out)
      #|
    ),
  )
}

///|
async test "an inline equation's spacing is its own on any line, in any direction" {
  // Layout isolates an equation left to right: the spacing after an
  // operator is to its right in right-to-left text too. A piece alone on
  // its line is on it, though its baseline is no glyph's.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 90pt, margin: 10pt)
        #|#text(lang: "he", dir: rtl)[א $x=#h(2em)$ב]
        #|
        #|#block(width: 20pt)[$a + #h(1em) frac(1/2, 3)$]
        #|
        #|#block(width: 40pt)[A#h(5pt)$a + #hide[bbbb]$ foo]
        #|
        #|#pagebreak()
        #|$x$ #h(4em) foo
        #|
        #|A $x$ and #box(scale(120%, reflow: true)[$y$])
      ),
    ),
    content=(
      #|slide 1
      #|box 10,6.72 200x14.39
      #|  par right spacing 14.39 as 109% rtl
      #|    "א " Libertinus Serif 11 #000000 he
      #|    inline "𝑥 =   " NewComputerModernMath 11 #000000 en
      #|    "ב" Libertinus Serif 11 #000000 he
      #|box 10,27.28 19.57x31.66
      #|  par left spacing 15.04 as 100%
      #|    inline "𝑎 +  (1/2)/3" NewComputerModernMath 11 #000000 en
      #|slide 2
      #|box 10,6.69 41.29x43.58
      #|  par left spacing 14.39 as 110.04%
      #|    "A" Libertinus Serif 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 1.35
      #|    inline "𝑎 +" NewComputerModernMath 11 #000000 en
      #|    " foo" Libertinus Serif 11 #000000 en
      #|slide 3
      #|box 10,6.72 9.04x14.39 nowrap
      #|  par left spacing 14.39 as 109%
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|box 63.04,6.51 14.58x14 nowrap
      #|  par left spacing 14
      #|    "foo" Libertinus Serif 11 #000000 en
      #|box 10,28.94 200x14.39
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    " and" Libertinus Serif 11 #000000 en
      #|box 48.74,26.53 6.84x17.6 nowrap
      #|  par left spacing 17.6 as 111.08%
      #|    inline "𝑦" NewComputerModernMath 13.2 #000000 en
      #|
    ),
  )
}

///|
async test "what a wrapped piece cannot show is in its row" {
  // The box after the line break in `limits` is no piece of the formula:
  // it is in the first row, where layout draws it, not the next.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 62pt, margin: 10pt, columns: 2)
        #|#show math.equation: set block(breakable: true)
        #|$ limits(a \ #box(width: 1em, height: 1em, fill: red)) \ b \ c \ d $
      ),
    ),
    content=(
      #|box 11.61,25.56 111.48x34
      #|  par center spacing 17
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|box 132.39,5.26 111.48x32.71
      #|  par center spacing 17.31 as 100%
      #|    display "𝑐; 𝑑" NewComputerModernMath 12.77 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
async test "marks that Typst gives items of their own are written once" {
  // Shaping raises a combining circumflex, Arabic and Hebrew points into
  // items of their own, each with the text of its cluster: layout marks
  // the text that is an item's own (`Mark::OwnText`), and the cluster's
  // text is written once, with the letter it is on. So with tracking,
  // which gives the mark an advance, and in an equation's text. Text
  // that only shares a source position is no cluster: a point coloured
  // apart, letters from one expression, spaces a line's end trims.
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 220pt, margin: 10pt)
        #|x̂ q̇ in Libertinus
        #|
        #|#text(font: "DejaVu Sans Mono", lang: "ar")[مَرْحَبًا]
        #|
        #|#text(lang: "he")[לָֽנוּ]
        #|
        #|#text(tracking: 1pt)[x̂y] and $"x̂"$ and #text(tracking: 0.25em)[x̂y]
        #|
        #|#text(tracking: 1pt)[x\u{0302}\u{0361} y] #text(lang: "he")[לָֽ א]
        #|
        #|#text(lang: "ar", font: ("Libertinus Serif", "DejaVu Sans Mono"), fallback: false)[اللّٰه]
        #|
        #|#block(width: 55pt)[#set text(tracking: 1pt); alpha x\u{0302} \ beta]
        #|#text(tracking: 0.35em)[aaa l\u{0302}bb] #text(tracking: 2pt)[abc x\u{0302}\u{0302}\u{0302} y]
        #|#text(lang: "he", tracking: 0.35em)[יָד] #text(tracking: -0.35em)[l\u{0302}] #super[#text(lang: "he", tracking: 0.45em)[איָ]]
        #|
        #|#let show-char(c) = [*#c*]
        #|Letter #show-char("a") and accent #show-char("\u{0302}").
        #|
        #|#text(lang: "he")[#for c in "ב\u{05B8}".codepoints() {
        #|  text(fill: if c == "ב" { black } else { red })[#c]
        #|}]
        #|
        #|#block(width: 60pt)[#for w in ("alpha", "beta", "gamma", "delta") [*#w* ]]
      ),
    ),
    content=(
      #|slide 1
      #|box 10,6.24 180x119.39
      #|  par left spacing 14
      #|    "x̂ q̇ in Libertinus" Libertinus Serif 11 #000000 en
      #|  par right spacing 16 before 7 rtl
      #|    "مَرْحَبًا" DejaVu Sans Mono 11 #000000 ar
      #|  par right spacing 14 before 5 rtl
      #|    "לָֽנוּ" Libertinus Serif 11 #000000 he
      #|  par left spacing 14.39 as 109% before 7
      #|    "x̂y and " Libertinus Serif 11 #000000 en
      #|    inline "x̂" NewComputerModernMath 11 #000000 en
      #|    " and x̂y" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "x̂͡ y " Libertinus Serif 11 #000000 en
      #|    "לָֽ א" Libertinus Serif 11 #000000 he
      #|  par right spacing 16 before 6 rtl
      #|    "اللّٰه" DejaVu Sans Mono 11 #000000 ar
      #|box 10,131.57 55x28
      #|  par left spacing 14
      #|    "alpha x̂" Libertinus Serif 11 #000000 en tracking 1
      #|    <br>
      #|    "beta" Libertinus Serif 11 #000000 en tracking 1
      #|box 10,166.21 180x34
      #|  par left spacing 14
      #|    "aaa l̂bb " Libertinus Serif 11 #000000 en tracking 3.85
      #|    "abc x̂̂̂ y " Libertinus Serif 11 #000000 en tracking 2
      #|    "יָד" Libertinus Serif 11 #000000 he tracking 2
      #|    " l̂ " Libertinus Serif 11 #000000 en tracking 2
      #|    "איָ" Libertinus Serif 11 #000000 he baseline 30 tracking 2
      #|  par left spacing 14 before 6
      #|    "Letter " Libertinus Serif 11 #000000 en
      #|    "a" Libertinus Serif 11 #000000 en bold
      #|    " and accent " Libertinus Serif 11 #000000 en
      #|    "̂" Libertinus Serif 11 #000000 en bold
      #|    "." Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 10,6.24 180x14
      #|  par right spacing 14 rtl
      #|    "ב" Libertinus Serif 11 #000000 he
      #|    "ָ" Libertinus Serif 11 #ff4136 he
      #|box 10,26.92 62.75x42
      #|  par left spacing 14
      #|    "alpha" Libertinus Serif 11 #000000 en bold
      #|    " " Libertinus Serif 11 #000000 en
      #|    "beta" Libertinus Serif 11 #000000 en bold
      #|    " " Libertinus Serif 11 #000000 en
      #|    "gamma" Libertinus Serif 11 #000000 en bold
      #|    " " Libertinus Serif 11 #000000 en
      #|    "delta" Libertinus Serif 11 #000000 en bold
      #|
    ),
  )
}

///|
/// The items of the first page's units, as the collector gathers them.
async fn gathered(markup : String) -> Array[Array[Item]] {
  let (document, _) = planned(markup)
  let pages = walk(document)
  let page = pages[0]
  let warnings = Warnings::new()
  let (width, height) = plan_sizes(pages, warnings)
  let collector = {
    fit: page_fit(page.size, width, height),
    warnings,
    faces: Map([]),
    links: page.links,
    underlines: page.underlines,
    levels: page.levels,
    cjk: page.cjk,
    entries: [],
    open: None,
    side: None,
    drawn_over: false,
    last_par: None,
    equations: [],
    drawings: [],
    pieces: [],
    piece_ids: Map([]),
    row_pieces: Map([]),
    rules: [],
    rooms: [],
    rows: equation_rows(pages),
    label: None,
  }
  let ctx = {
    deco: Decorations::none(),
    strike: false,
    highlight: None,
    script: 0,
    equation: 0,
    display: false,
    row: -1,
    piece: -1,
    number: false,
    cell: None,
    code: false,
    backdrop: false,
    artifact: false,
    list: None,
    label: false,
    link: None,
    repeat: None,
    placed: None,
  }
  collector.walk(page.root, page.root, ctx)
  collector.close()
  collector.entries.filter_map(entry => {
    match entry {
      Unit(unit) => Some(unit.items)
      Barrier => None
    }
  })
}

///|
async test "an item that keeps only its room sits on its text's baseline" {
  // Shaping set the raised accent apart (`Mark::OwnText`): its item is on
  // the baseline of its letter, where PowerPoint sets the text, and its
  // ink is where Typst drew it.
  let items = gathered(
      (
        #|#set text(size: 20pt, tracking: 2pt)
        #|x\u{0302}y
      ),
    )[0]
  guard items is [base, mark, after] && mark.text == "" else {
    fail("no mark of its own")
  }
  guard item_ink(base) is Some((base_top, _)) &&
    item_ink(mark) is Some((mark_top, mark_bottom)) else {
    fail("no ink")
  }
  debug_inspect(
    [
      mark.y == base.y,
      after.y == base.y,
      mark_top < base_top,
      mark_bottom < base.y,
    ],
    content="[true, true, true, true]",
  )
}

///|
async test "an accent with no text of its own keeps its ink in an equation" {
  // Its item keeps no text (`Mark::OwnText`), but the equation's box holds
  // it.
  let box_of = (body : String) => {
    boxes(
      "#set page(width: 200pt, height: 120pt, margin: 10pt)\n#set text(size: 28pt)\n$ #text(font: \"Libertinus Serif\")[" +
      body +
      "] / n $",
    )
    .split("\n")
    .filter(l => l.has_prefix("box"))
    .map(l => l.to_owned())
    .collect()
    .join(" | ")
  }
  inspect(
    box_of("p\u{0302}") + "\n" + box_of("p"),
    content=(
      #|box 14.29,7.33 171.43x61.14
      #|box 14.29,5.9 171.43x54.95
    ),
  )
}

///|
async test "text with raised accents of their own stays together" {
  // A raised accent's item (`Mark::OwnText`) is on its letter's baseline:
  // it does not leave a callout, split an item after a box or set the
  // baseline of a subscripted equation; with negative tracking, its ink
  // still counts in an equation.
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 400pt, margin: 10pt)
        #|#set text(size: 20pt)
        #|#rect(fill: luma(230), inset: 4pt)[p\u{0302} and x\u{0302} \ second line]
        #|- #box(fill: luma(230), inset: 2pt)[p\u{0302}] followed by text
        #|$ #text(font: "Libertinus Serif")[p\u{0302}]_1 $
        #|#set text(size: 28pt, tracking: -0.02em)
        #|$ #text(font: "Libertinus Serif")[p̂x] / n $
      ),
    ),
    content=(
      #|box 14,7.24 91.96x52 nowrap
      #|  par left spacing 26
      #|    "p̂ and x̂" Libertinus Serif 20 #000000 en
      #|    <br>
      #|    "second line" Libertinus Serif 20 #000000 en
      #|box 10,76.48 280x26
      #|  par left spacing 26 no-marker
      #|    "•" Libertinus Serif 20 #000000 en
      #|box 10,76.48 280x26
      #|  par left spacing 26 margin 19.02 no-marker
      #|    "p̂ followed by text" Libertinus Serif 20 #000000 en
      #|box 10,117.76 280x116.47
      #|  par center spacing 26.16 as 100%
      #|    display "(p ̂)₁" Libertinus Serif 20 #000000 en
      #|  par center spacing 61.14 as 100% before 31
      #|    display "p̂x/𝑛" Libertinus Serif 28 #000000 en
      #|
    ),
  )
}

///|
async test "pointed text keeps its order, its superscripts and its letters' font" {
  // A point whose cluster is another item's leaves its parenthesis right to
  // left; a superscript's accent sits on the script's baseline, not the
  // line's; a tofu for a mark no font has takes no letter from its font.
  inspect(
    boxes(
      (
        #|#set page(width: 400pt, height: 400pt, margin: 10pt)
        #|Word of the day: #text(lang: "he")[(כָּתַבְתָּֽ)].
        #|
        #|#set text(size: 20pt)
        #|A#super(baseline: -0.55em)[x\u{0302}] and more
        #|
        #|#text(font: ("DejaVu Sans Mono", "Libertinus Serif"), lang: "he")[ו\u{1AB0}ו]
      ),
    ),
    content=(
      #|box 10,6.24 380x93
      #|  par left spacing 14
      #|    "Word of the day: " Libertinus Serif 11 #000000 en
      #|    "(כָּתַבְתָּֽ)" Libertinus Serif 11 #000000 he
      #|    "." Libertinus Serif 11 #000000 en
      #|  par left spacing 26 before 14
      #|    "A" Libertinus Serif 20 #000000 en
      #|    "x̂" Libertinus Serif 20 #000000 en baseline 30
      #|    " and more" Libertinus Serif 20 #000000 en
      #|  par right spacing 26 before 13 rtl
      #|    "ו᪰ו" Libertinus Serif 20 #000000 he
      #|
    ),
  )
}

///|
async test "an outline's dots keep Typst's pitch, and its entries their indent" {
  // The dots fill each entry's line, which reaches the column's end at any
  // indent: the entries stay left-aligned, set in. The dots are spread to
  // fill the line, which the letter spacing of all but the last keeps. A
  // line that does not fill tells the alignment.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 140pt, margin: 10pt)
        #|#outline(title: none)
        #|= Introduction
        #|== Methods
        #|=== A deeper part
        #|#pagebreak()
        #|#set align(right)
        #|Filled #box(width: 1fr, repeat[.]) 2 \
        #|a line that tells
      ),
    ),
    content=(
      #|slide 1
      #|box 10,6.24 200x43 nowrap
      #|  par left spacing 14
      #|    "Introduction " Libertinus Serif 11 #000000 en
      #|    "................................" Libertinus Serif 11 #000000 en tracking 1.66
      #|    ". ⁠1" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 indent 13.2
      #|    "Methods " Libertinus Serif 11 #000000 en
      #|    "................................." Libertinus Serif 11 #000000 en tracking 1.66
      #|    ". ⁠1" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 indent 26.4
      #|    "A deeper part " Libertinus Serif 11 #000000 en
      #|    "........................" Libertinus Serif 11 #000000 en tracking 1.7
      #|    ". ⁠1" Libertinus Serif 11 #000000 en
      #|box 10,60.75 200x20 heading
      #|  par left spacing 20
      #|    "Introduction" Libertinus Serif 15.4 #000000 en bold
      #|box 10,87.1 200x17 heading
      #|  par left spacing 17
      #|    "Methods" Libertinus Serif 13.2 #000000 en bold
      #|box 10,112.04 200x14 heading
      #|  par left spacing 14
      #|    "A deeper part" Libertinus Serif 11 #000000 en bold
      #|slide 2
      #|box 10,6.43 200x28 nowrap
      #|  par right spacing 14
      #|    "Filled .................................................................... 2" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "a line that tells" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "only a repeat's copies take its room, after each copy" {
  // A body of two characters takes the room after its last; a wide gap
  // keeps the copies in one line; the room up to the copies is a space,
  // their box's inset included; right to left, the copy read last is the
  // leftmost. Equal neighbours that no `repeat` laid out (sizes, code
  // tokens, digits) keep their alignment and spacing.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 300pt, margin: 10pt)
        #|Two #box(width: 1fr, repeat(gap: 3pt)[-·]) 1
        #|
        #|Wide #box(width: 1fr, repeat(gap: 1.5em)[.]) 2
        #|
        #|Inset#box(width: 1fr, inset: (x: .2em), repeat[.])4
        #|
        #|#text(lang: "he")[שלום #box(width: 1fr, repeat(gap: 2pt)[.]) 3]
        #|
        #|#align(right)[#text(12pt)[A]#text(18pt)[A]#text(24pt)[A]]
        #|
        #|#align(right)[`f(g(h(x)))` and $1000$]
      ),
    ),
    content=(
      #|box 10,6.24 200x125.39 nowrap
      #|  par left spacing 14
      #|    "Two -" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-" Libertinus Serif 11 #000000 en
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.13
      #|    "-· 1" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Wide " Libertinus Serif 11 #000000 en
      #|    "........" Libertinus Serif 11 #000000 en tracking 17.96
      #|    ". 2" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Inset" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -0.55
      #|    "...................................................................." Libertinus Serif 11 #000000 en tracking 0.02
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -0.55
      #|    "4" Libertinus Serif 11 #000000 en
      #|  par right spacing 14 before 6 rtl
      #|    "שלום " Libertinus Serif 11 #000000 he
      #|    "....................................." Libertinus Serif 11 #000000 he tracking 2.07
      #|    ". " Libertinus Serif 11 #000000 he
      #|    "3" Libertinus Serif 11 #000000 en
      #|  par right spacing 31 before 3
      #|    "A" Libertinus Serif 12 #000000 en
      #|    "A" Libertinus Serif 18 #000000 en
      #|    "A" Libertinus Serif 24 #000000 en
      #|  par right spacing 14.39 as 109% before 2
      #|    "f(g(h(x)))" DejaVu Sans Mono 8.8 #000000 en
      #|    " and " Libertinus Serif 11 #000000 en
      #|    inline "1000" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a repeat's copies keep their pitch whatever they hold" {
  // Tracking is in the measured room, not added to it; a wrapped entry
  // breaks where Typst does, and its box does not wrap; spaces next to
  // the copies do not break, and that before them takes the box's inset;
  // a copy of several items keeps the room inside it; an image in a copy
  // is a space of its own; a filled line tells no alignment.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 400pt, margin: 10pt)
        #|#[#show outline.entry: set text(tracking: 1pt)
        #|#outline(title: none)]
        #|#outline(title: none)
        #|Test #box(width: 1fr, inset: (x: 4pt), repeat(gap: 2pt)[.]) 1
        #|
        #|Mid #box(width: 1fr, repeat(gap: 2pt)[.#h(4pt)·]) 2
        #|
        #|Dash #box(width: 1fr, repeat(gap: 3pt)[.#box(width: 6pt, height: 1pt, fill: black)]) 3
        #|
        #|#align(center)[Yes \ Signed \ Name #box(width: 1fr, repeat(gap: 3pt)[.])]
        #|#pagebreak()
        #|= Intro
        #|= A longer section title that needs a second line
      ),
    ),
    content=(
      #|slide 1
      #|box 10,6.24 200x43 nowrap link page 2
      #|  par left spacing 14
      #|    "Intro" Libertinus Serif 11 #000000 en tracking 1
      #|    " " Libertinus Serif 11 #000000 en
      #|    "......................................" Libertinus Serif 11 #000000 en tracking 1.76
      #|    "." Libertinus Serif 11 #000000 en
      #|    " ⁠2" Libertinus Serif 11 #000000 en tracking 1
      #|  par left spacing 14 before 1
      #|    "A longer section title that needs a" Libertinus Serif 11 #000000 en tracking 1
      #|    <br>
      #|    "second line" Libertinus Serif 11 #000000 en tracking 1
      #|    " " Libertinus Serif 11 #000000 en
      #|    ".............................." Libertinus Serif 11 #000000 en tracking 1.73
      #|    "." Libertinus Serif 11 #000000 en
      #|    " ⁠2" Libertinus Serif 11 #000000 en tracking 1
      #|box 10,49.4 200x43 nowrap link page 2
      #|  par left spacing 14
      #|    "Intro " Libertinus Serif 11 #000000 en
      #|    "........................................" Libertinus Serif 11 #000000 en tracking 1.7
      #|    ". ⁠2" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1
      #|    "A longer section title that needs a second" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "line " Libertinus Serif 11 #000000 en
      #|    "........................................." Libertinus Serif 11 #000000 en tracking 1.73
      #|    ". ⁠2" Libertinus Serif 11 #000000 en
      #|box 10,98.62 200x104 nowrap
      #|  par left spacing 14
      #|    "Test" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 4
      #|    "...................................." Libertinus Serif 11 #000000 en tracking 2.04
      #|    "." Libertinus Serif 11 #000000 en tracking 4
      #|    " 1" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Mid ." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "·" Libertinus Serif 11 #000000 en tracking 2.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "· 2" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Dash ." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.99
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    " 3" Libertinus Serif 11 #000000 en
      #|  par center spacing 14 before 7
      #|    "Yes" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Signed" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Name " Libertinus Serif 11 #000000 en
      #|    "..............................." Libertinus Serif 11 #000000 en tracking 3.02
      #|    "." Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 10,4.93 200x20 heading [title]
      #|  par left spacing 20
      #|    "Intro" Libertinus Serif 15.4 #000000 en bold
      #|box 10,34.64 203.85x40 heading
      #|  par left spacing 20
      #|    "A longer section title that needs a second line" Libertinus Serif 15.4 #000000 en bold
      #|
    ),
  )
}

///|
async test "a short leader in a card stays where it is" {
  // A fixed-width `repeat` that stops short of the column's end does not
  // make the line as wide as the card, nor is a box that starts with a
  // `repeat` page furniture; copies that are equations make the line
  // filled all the same.
  inspect(
    boxes(
      (
        #|#set page(width: 240pt, height: 160pt, margin: 10pt)
        #|#rect(width: 200pt, inset: 10pt)[
        #|  Label #box(width: 20pt, repeat[.])
        #|]
        #|#block[#box(width: 20pt, repeat[\*]) Note]
        #|#pad(left: 20pt)[Sub #box(width: 1fr, repeat[$dot.c$]) 2]
      ),
    ),
    content=(
      #|box 20,16.24 180x14 nowrap
      #|  par left spacing 14
      #|    "Label " Libertinus Serif 11 #000000 en
      #|    "......." Libertinus Serif 11 #000000 en tracking 0.09
      #|    "." Libertinus Serif 11 #000000 en
      #|box 10,42.14 220x41.43 nowrap
      #|  par left spacing 20.71 as 156.92% margin 20 indent -20
      #|    "***" Libertinus Serif 11 #000000 en tracking 1.25
      #|    "* Note" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Sub " Libertinus Serif 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    inline "·" NewComputerModernMath 11 #000000 en
      #|    " 2" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "leaders keep their pitch: short tracked copies, narrow gaps, shapes" {
  // An indented entry's box does not wrap; a short tracked copy keeps its
  // tracking inside; a gap inside a copy is kept however narrow; right to
  // left, a space that faces the copies takes their inset once; a shape
  // that starts a copy takes its room once; a leader in a table cell
  // stays a text box over the cell, which PowerPoint does not wrap.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 400pt, margin: 10pt)
        #|#[#set outline.entry(fill: repeat(gap: 3pt)[-·])
        #|#show outline.entry: set text(tracking: 1pt)
        #|#outline(title: none)]
        #|#[#set outline.entry(fill: repeat(gap: 3pt)[.#h(1pt)·])
        #|#outline(title: none)]
        #|#[#set outline.entry(fill: repeat(gap: 3pt)[#box(width: 6pt, height: 1pt, fill: black).])
        #|#outline(title: none)]
        #|#text(lang: "he")[שלום #box(width: 1fr, inset: (x: 4pt), repeat(gap: 2pt)[.]) פרק]
        #|#table(columns: (1fr,), inset: 0pt, [Report #box(width: 1fr, repeat[.]) 7])
        #|Inset#box(width: 1fr, inset: (x: 4pt), repeat(". "))4
        #|
        #|Report #box(width: 1fr, repeat(gap: 2pt)[.]) 7
        #|
        #|A longer section title that needs a second line and some more text to wrap in here.
        #|
        #|#text(tracking: 1pt)[Two #box(width: 1fr, repeat(gap: 3pt)[-☃]) 1]
        #|
        #|#[#set outline.entry(fill: repeat(justify: false, gap: 1.2em)[.])
        #|#outline(title: none)]
        #|#align(center)[#outline(title: none, target: heading.where(level: 3))]
        #|#pagebreak()
        #|= Test
        #|== Methods
        #|=== An indented entry long enough to wrap onto a second line here
      ),
    ),
    content=(
      #|slide 1
      #|box 10,6.24 200x28 nowrap link page 3
      #|  par left spacing 14
      #|    "Test" Libertinus Serif 11 #000000 en tracking 1
      #|    " " Libertinus Serif 11 #000000 en
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en
      #|    " ⁠3" Libertinus Serif 11 #000000 en tracking 1
      #|  par left spacing 14 indent 13.2
      #|    "Methods" Libertinus Serif 11 #000000 en tracking 1
      #|    " " Libertinus Serif 11 #000000 en
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.6
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en
      #|    " ⁠3" Libertinus Serif 11 #000000 en tracking 1
      #|box 36.4,35.4 173.6x42 nowrap link page 3
      #|  par left spacing 14
      #|    "An indented entry long enough" Libertinus Serif 11 #000000 en tracking 1
      #|    <br>
      #|    "to wrap onto a second line" Libertinus Serif 11 #000000 en tracking 1
      #|    <br>
      #|    "here" Libertinus Serif 11 #000000 en tracking 1
      #|    " " Libertinus Serif 11 #000000 en
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.43
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "·" Libertinus Serif 11 #000000 en
      #|    " ⁠3" Libertinus Serif 11 #000000 en tracking 1
      #|box 10,78.18 200x28 nowrap link page 3
      #|  par left spacing 14
      #|    "Test ." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.52
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "· ⁠3" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 indent 13.2
      #|    "Methods ." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 3.19
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "· ⁠3" Libertinus Serif 11 #000000 en
      #|box 36.4,107.15 173.6x28 nowrap link page 3
      #|  par left spacing 14
      #|    "An indented entry long enough to" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "wrap onto a second line here ." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 7.27
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "·" Libertinus Serif 11 #000000 en tracking 7.27
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking -1.75
      #|    "· ⁠3" Libertinus Serif 11 #000000 en
      #|box 10,135.73 200x28 nowrap link page 3
      #|  par left spacing 14
      #|    "Test " Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.43
      #|    ". ⁠3" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 indent 13.2
      #|    "Methods " Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 6.53
      #|    ". ⁠3" Libertinus Serif 11 #000000 en
      #|box 36.4,164.7 173.6x28 nowrap link page 3
      #|  par left spacing 14
      #|    "An indented entry long enough to" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "wrap onto a second line here " Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 7.15
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 7.15
      #|    ". ⁠3" Libertinus Serif 11 #000000 en
      #|box 10,199.33 200x14 nowrap
      #|  par right spacing 14 rtl
      #|    "שלום" Libertinus Serif 11 #000000 he
      #|    " " Libertinus Serif 11 #000000 he tracking 4
      #|    "................................." Libertinus Serif 11 #000000 he tracking 2.04
      #|    "." Libertinus Serif 11 #000000 he tracking 4
      #|    " פרק" Libertinus Serif 11 #000000 he
      #|box 10,219.77 200x14 nowrap
      #|  par left spacing 14
      #|    "Report " Libertinus Serif 11 #000000 en
      #|    "................................................................" Libertinus Serif 11 #000000 en tracking 0.03
      #|    ". 7" Libertinus Serif 11 #000000 en
      #|box 10,240.21 200x34 nowrap
      #|  par left spacing 14
      #|    "Inset" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 0.16
      #|    "." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 4
      #|    "4" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Report " Libertinus Serif 11 #000000 en
      #|    "..................................." Libertinus Serif 11 #000000 en tracking 2.06
      #|    ". 7" Libertinus Serif 11 #000000 en
      #|box 10,281.28 202.75x28
      #|  par left spacing 14
      #|    "A longer section title that needs a second line and some more text to wrap in here." Libertinus Serif 11 #000000 en
      #|box 10,317.03 200x14 nowrap
      #|  par left spacing 14
      #|    "Two " Libertinus Serif 11 #000000 en
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en tracking 4.09
      #|    "-" Libertinus Serif 11 #000000 en tracking 1
      #|    "☃" DejaVu Sans Mono 11 #000000 en
      #|    " 1" Libertinus Serif 11 #000000 en
      #|box 10,331.42 200x28 nowrap link page 3
      #|  par left spacing 14
      #|    "Test " Libertinus Serif 11 #000000 en
      #|    ".........." Libertinus Serif 11 #000000 en tracking 13.2
      #|    "." Libertinus Serif 11 #000000 en tracking 12.21
      #|    " ⁠3" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 indent 13.2
      #|    "Methods " Libertinus Serif 11 #000000 en
      #|    "........" Libertinus Serif 11 #000000 en tracking 13.2
      #|    "." Libertinus Serif 11 #000000 en tracking 9.79
      #|    " ⁠3" Libertinus Serif 11 #000000 en
      #|box 36.4,360.39 173.6x28 nowrap link page 3
      #|  par left spacing 14
      #|    "An indented entry long enough to" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "wrap onto a second line here " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 13.2
      #|    "." Libertinus Serif 11 #000000 en tracking 15.01
      #|    " ⁠3" Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 10,6.43 200x28 nowrap link page 3
      #|  par left spacing 14 margin 26.4 indent 9.97
      #|    "An indented entry long enough to" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "wrap onto a second line here " Libertinus Serif 11 #000000 en
      #|    "......." Libertinus Serif 11 #000000 en tracking 1.96
      #|    ". ⁠3" Libertinus Serif 11 #000000 en
      #|slide 3
      #|box 10,4.93 200x20 heading [title]
      #|  par left spacing 20
      #|    "Test" Libertinus Serif 15.4 #000000 en bold
      #|box 10,31.29 200x17 heading
      #|  par left spacing 17
      #|    "Methods" Libertinus Serif 13.2 #000000 en bold
      #|box 10,56.34 202.75x28 heading
      #|  par left spacing 14
      #|    "An indented entry long enough to wrap onto a second line here" Libertinus Serif 11 #000000 en bold
      #|
    ),
  )
}

///|
async test "a break PowerPoint is given keeps its hyphens" {
  // An entry with a leader breaks where Typst does: a repeated hyphen
  // stays, and a soft hyphen at the break shows.
  inspect(
    boxes(
      (
        #|#set page(width: 150pt, height: 300pt, margin: 10pt)
        #|#set text(lang: "pt")
        #|#outline(title: none)
        #|= Desenvolvimento técnico-científico
        #|= Internacionalização das apli\u{AD}cações
      ),
    ),
    content=(
      #|box 10,6.43 130x57 nowrap
      #|  par left spacing 14
      #|    "Desenvolvimento técnico-" Libertinus Serif 11 #000000 pt
      #|    <br>
      #|    "-científico " Libertinus Serif 11 #000000 pt
      #|    "................." Libertinus Serif 11 #000000 pt tracking 1.8
      #|    ". ⁠1" Libertinus Serif 11 #000000 pt
      #|  par left spacing 14 before 1
      #|    "Internacionalização das apli-" Libertinus Serif 11 #000000 pt
      #|    <br>
      #|    "cações " Libertinus Serif 11 #000000 pt
      #|    "....................." Libertinus Serif 11 #000000 pt tracking 1.76
      #|    ". ⁠1" Libertinus Serif 11 #000000 pt
      #|box 10,75.11 133.85x40 heading
      #|  par left spacing 20
      #|    "Desenvolvimento técnico-científico" Libertinus Serif 15.4 #000000 pt bold
      #|box 10,124.78 137.81x40 nowrap heading
      #|  par left spacing 20
      #|    "Internacionalização" Libertinus Serif 15.4 #000000 pt bold
      #|    <br>
      #|    "das apli{shy}cações" Libertinus Serif 15.4 #000000 pt bold
      #|
    ),
  )
}

///|
async test "a leader's room goes where nothing else takes it" {
  // A divider of its own keeps its distance from the text around it; a
  // copy's last grapheme takes the room whole; the room before a copy that
  // starts with a space goes on that space, not on the letter before it
  // (Arabic joins it, an underline would grow); a tracked title gives the
  // space before the copies none of its tracking.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 400pt, margin: 10pt)
        #|#stack([Agenda], 24pt, repeat(gap: 3pt)[.], 6pt, [Introduction])
        #|
        #|#box(width: 60pt, repeat(gap: 8pt)[❤️]) #box(width: 60pt, repeat(gap: 8pt)[e\u{0301}])
        #|
        #|#text(lang: "ar")[مقدمة#box(width: 1fr, inset: (x: 4pt), repeat(" ."))2]
        #|
        #|#underline[Title]#box(width: 1fr, inset: (x: 4pt), repeat(" ."))1
        #|
        #|#text(tracking: 2pt)[Intro #box(width: 1fr, inset: (x: 4pt), repeat(gap: 2pt)[.]) 2]
      ),
    ),
    content=(
      #|box 10,6.24 200x14
      #|  par left spacing 14
      #|    "Agenda" Libertinus Serif 11 #000000 en
      #|box 10,37.48 200x14 nowrap
      #|  par left spacing 14
      #|    "...................................." Libertinus Serif 11 #000000 en tracking 3.07
      #|    "." Libertinus Serif 11 #000000 en
      #|box 10,50.71 200x98 nowrap
      #|  par left spacing 14
      #|    "Introduction" Libertinus Serif 11 #000000 en
      #|  par left spacing 16 before 7
      #|    "❤️❤️❤️" DejaVu Sans Mono 11 #000000 en tracking 11.17
      #|    "❤️" DejaVu Sans Mono 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en
      #|    "éééé" Libertinus Serif 11 #000000 en tracking 8.85
      #|    "é" Libertinus Serif 11 #000000 en
      #|  par right spacing 16 before 5 rtl
      #|    "مقدمة" DejaVu Sans Mono 11 #000000 ar
      #|    " " Libertinus Serif 11 #000000 ar tracking 4
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " " Libertinus Serif 11 #000000 ar
      #|    "." Libertinus Serif 11 #000000 ar tracking 0.14
      #|    " ." Libertinus Serif 11 #000000 ar
      #|    " " Libertinus Serif 11 #000000 ar tracking 1.25
      #|    "2" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Title" Libertinus Serif 11 #000000 en underline
      #|    " " Libertinus Serif 11 #000000 en tracking 4
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.02
      #|    " ." Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 1.25
      #|    "1" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Intro" Libertinus Serif 11 #000000 en tracking 2
      #|    " " Libertinus Serif 11 #000000 en tracking 4
      #|    "................................" Libertinus Serif 11 #000000 en tracking 2.1
      #|    "." Libertinus Serif 11 #000000 en tracking 4
      #|    " 2" Libertinus Serif 11 #000000 en tracking 2
      #|
    ),
  )
}

///|
async test "a leader beside an image, in a card or with an equation that breaks" {
  // The room before a copy that starts with a space is the image's when
  // an image is before it; a card's single leader line stays at its inset,
  // not centred; an entry whose equation breaks wraps where PowerPoint
  // breaks the equation.
  inspect(
    boxes(
      (
        #|#set page(width: 260pt, height: 400pt, margin: 10pt)
        #|Ocean#h(3pt)#box(width: 10pt, height: 8pt, fill: blue)#box(width: 1fr, repeat(" ."))7
        #|
        #|#rect(width: 240pt, inset: 12pt, fill: luma(240))[Total #box(width: 1fr, repeat[.]) \$42]
        #|#block(width: 140pt)[#outline(title: none)]
        #|#pagebreak()
        #|= Boundary conditions for the recurrence $a_n = a_(n-1) + a_(n-2) + a_(n-3)$
        #|= Recurrence $a_n = a_(n-1) + a_(n-2) + a_(n-3) + a_(n-4)$
      ),
    ),
    content=(
      #|slide 1
      #|box 10,7 240x14 nowrap
      #|  par left spacing 14
      #|    "Ocean" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 10.25
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " " Libertinus Serif 11 #000000 en
      #|    "." Libertinus Serif 11 #000000 en tracking 0.06
      #|    " .7" Libertinus Serif 11 #000000 en
      #|box 10,39.44 240x14 nowrap
      #|  par left spacing 14 indent 12
      #|    "Total " Libertinus Serif 11 #000000 en
      #|    "......................................................................" Libertinus Serif 11 #000000 en tracking 0.01
      #|    ". $42" Libertinus Serif 11 #000000 en
      #|box 10,71.88 142.75x73.31 link page 2
      #|  par left spacing 14.66 as 111.08%
      #|    "Boundary conditions for the recurrence " Libertinus Serif 11 #000000 en
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃" NewComputerModernMath 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en
      #|    "................" Libertinus Serif 11 #000000 en tracking 1.89
      #|    ". ⁠2" Libertinus Serif 11 #000000 en
      #|  par left spacing 14.66 as 111.08%
      #|    "Recurrence " Libertinus Serif 11 #000000 en
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃ + 𝑎ₙ₋₄" NewComputerModernMath 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en
      #|    "........" Libertinus Serif 11 #000000 en tracking 1.75
      #|    ". ⁠2" Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 10,4.54 216.33x61.58 heading [title]
      #|  par left spacing 20.53 as 111.08%
      #|    "Boundary conditions for the recurrence " Libertinus Serif 15.4 #000000 en bold
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃" NewComputerModernMath 15.4 #000000 en
      #|box 10,75.91 243.85x41.06 heading
      #|  par left spacing 20.53 as 111.08%
      #|    "Recurrence " Libertinus Serif 15.4 #000000 en bold
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃ + 𝑎ₙ₋₄" NewComputerModernMath 15.4 #000000 en
      #|
    ),
  )
}

///|
async test "a leader of pointed letters keeps its pitch" {
  // A raised mark is an item of its own with no text: the room after each
  // copy goes on the copy's letter, from where it ends, in either
  // direction.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 400pt, margin: 10pt)
        #|#box(width: 60pt, repeat(gap: 8pt)[x\u{0302}])
        #|
        #|#text(lang: "he")[#box(width: 60pt, repeat(gap: 8pt)[לָ])]
        #|
        #|Title #box(width: 1fr, inset: (x: 4pt), repeat(gap: 4pt)[x\u{0302}]) 1
      ),
    ),
    content=(
      #|box 10,6.24 200x55 nowrap
      #|  par left spacing 14
      #|    "x̂x̂x̂x̂" Libertinus Serif 11 #000000 en tracking 8.26
      #|    "x̂" Libertinus Serif 11 #000000 en
      #|  par right spacing 14 before 6 rtl
      #|    "לָ" Libertinus Serif 11 #000000 he tracking 8.45
      #|    "לָלָלָ" Libertinus Serif 11 #000000 he tracking 8.46
      #|    "לָ" Libertinus Serif 11 #000000 he
      #|  par left spacing 14 before 7
      #|    "Title" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 4
      #|    "x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂x̂" Libertinus Serif 11 #000000 en tracking 4.31
      #|    "x̂" Libertinus Serif 11 #000000 en tracking 4
      #|    " 1" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a piece set apart keeps the reach of its fraction" {
  let first_box = (markup : String) => {
    let dump = boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\n" + markup,
    )
    dump.split("\n").next().unwrap().to_owned()
  }
  // The piece's line is as high as the paragraph's, which is not split.
  inspect(
    first_box("Half $a/b$ #h(1fr) end"),
    content=(
      #|box 10,6.37 29.1x15.01 nowrap
    ),
  )
  inspect(
    first_box("Half $a/b$ end"),
    content=(
      #|box 10,6.37 180x15.01
    ),
  )
}

///|
async test "a display fraction set apart from its number keeps its height" {
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  let numbered = boxes(page + "#set math.equation(numbering: \"(1)\")\n$ a/b $")
  inspect(
    numbered,
    content=(
      #|box 11.9,8.39 176.19x21.59
      #|  par center spacing 21.59 as 100%
      #|    display "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|box 175.94,11.31 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
  // As tall as without a number.
  inspect(
    boxes(page + "$ a/b $"),
    content=(
      #|box 11.9,8.39 176.19x21.59
      #|  par center spacing 21.59 as 100%
      #|    display "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a line holding only an inline fraction is as high as its text" {
  // The fraction's parts are smaller; PowerPoint sets the equation at the
  // size of the text, and the line with it.
  inspect(
    boxes("#set page(width: 200pt, height: 100pt, margin: 10pt)\nText \\ $a/b$"),
    content=(
      #|box 10,6.49 180x29.28
      #|  par left spacing 14.66 as 108.57%
      #|    "Text" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline fraction set apart from its text keeps its size and baseline" {
  // Its parts are smaller than its text, which is in the other piece; its
  // line's baseline is the text's, not its bar's.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\nStart #h(1fr) $a/b$",
    ),
    content=(
      #|box 10,6.51 21.41x14 nowrap
      #|  par left spacing 14
      #|    "Start" Libertinus Serif 11 #000000 en
      #|box 183.03,6.09 6.97x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline equation with no text beside it has its text's size" {
  // A fraction's parts are a level smaller than its text: Typst drew them
  // at the font's script scale, and the equation is written, and its
  // lines spaced, at the size of its text.
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  // On the baseline Typst set it on, below its bar, as beside text.
  inspect(
    boxes(page + "$a/b$"),
    content=(
      #|box 10,6.09 6.97x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
  // Its lines at Typst's pitch, not 159% of the parts' size.
  inspect(
    boxes(page + "$a/b$ \\ $c/d$"),
    content=(
      #|box 10,6.72 6.97x29.33 nowrap
      #|  par left spacing 14.66 as 106.47%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "𝑐/𝑑" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
  // As large as text set larger around it.
  inspect(
    boxes(page + "#text(size: 20pt)[$a/b$]"),
    content=(
      #|box 10,2.88 12.68x27.82 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 20 #000000 en
      #|
    ),
  )
}

///|
async test "a radical alone is on its letter's baseline, not its sign's" {
  // Typst raises the sign; the line's pitch is its text's.
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$overline(x)$ \\ $sqrt(x)$"),
    content=(
      #|box 10,6.59 15.45x29.26 nowrap
      #|  par left spacing 14.66 as 110.33%
      #|    inline "𝑥̅" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "√𝑥" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a raised piece set apart keeps its own baseline" {
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\nLeft #h(1fr) #text(baseline: -0.5em)[Right]",
    ),
    content=(
      #|box 10,6.24 17.28x14 nowrap
      #|  par left spacing 14
      #|    "Left" Libertinus Serif 11 #000000 en
      #|box 165.67,0.74 24.33x14 nowrap
      #|  par left spacing 14
      #|    "Right" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a skewed fraction's slash and spacing are at its text's size" {
  // The slash is drawn at the size of the text around the fraction;
  // spacing draws no glyph.
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  inspect(
    boxes(
      page + "$frac(a, b, style: \"skewed\")$ \\ $script(x) quad script(y)$",
    ),
    content=(
      #|box 10,6.52 20.52x29.33 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "𝑥 𝑦" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "lines far apart split around an inline fraction at its text's size" {
  // The fraction alone has its text's size: the gap is measured against
  // its single spacing, not its parts'.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n$a/b$ #v(20pt) \\ $c/d$ #v(60pt) \\ Text",
    ),
    content=(
      #|box 10,6.09 6.97x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|box 10,61.19 6.84x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑐/𝑑" NewComputerModernMath 11 #000000 en
      #|box 10,156.44 180x14
      #|  par left spacing 14
      #|    "Text" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "an equation turned by a show rule is placed by its piece" {
  // The piece layout marks is turned with its glyphs; its tags are
  // outside the turned group.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#show math.equation.where(block: false): it => box(rotate(90deg, reflow: true, it))\nA \\ $a/b$",
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "A" Libertinus Serif 11 #000000 en
      #|box 10.29,20.23 6.97x15.3 rot 90 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a display style from outside keeps an inline fraction's size" {
  // Its parts are at its text's size; its bar says so.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\n#show math.equation.where(block: false): math.display\n$a/b$",
    ),
    content=(
      #|box 10,1.2 8.02x23.98 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a fraction's bar with a text stroke still gives its size" {
  // With a text stroke, Typst draws the bar as a rectangle.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\n#set text(stroke: 0.5pt)\n#show math.equation.where(block: false): math.display\n$a/b$",
    ),
    content=(
      #|box 10,1.2 8.02x23.98 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|warning: PPTX export does not support stroked text yet (the text is drawn without its stroke)
      #|
    ),
  )
}

///|
async test "a fraction's bar is read in the equation's math font" {
  // The numerator is in a font with no MATH table, whose rule is thicker.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\n#set text(size: 20pt)\n#show math.equation.where(block: false): math.display\n$text(font: \"DejaVu Sans Mono\", 1)/2$",
    ),
    content=(
      #|box 10,-9.86 16.04x52.6 nowrap
      #|  par left spacing 28.2 as 117.48%
      #|    inline "1/2" DejaVu Sans Mono 20 #000000 en
      #|
    ),
  )
}

///|
async test "a turned fraction is one line, an overline as wide too" {
  // A fraction's parts are one line, a narrow numerator over a wide
  // denominator too: the piece layout marks, turned with its glyphs. An
  // overline over the whole denominator, or an underline under the whole
  // numerator, has parts above and below it too, and the fraction is
  // read at its own bar.
  let rule = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#show math.equation.where(block: false): it => box(rotate(90deg, reflow: true, it))\n"
  inspect(
    [
      for
        eq in [
          "$1/(x + y)$", "$1/overline(x + y)$", "$(x + y)/1$", "$underline(x + y)/1$",
        ] => boxes(rule + eq)
    ].join(""),
    content=(
      #|box 5.26,9.73 17.71x18.24 rot 90 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "1/(𝑥+𝑦)" NewComputerModernMath 11 #000000 en
      #|box 5.48,9.51 17.71x18.69 rot 90 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "1/(𝑥̅+̅𝑦̅)" NewComputerModernMath 11 #000000 en
      #|box 5.27,10.52 17.71x16.67 rot 90 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑥+𝑦)/1" NewComputerModernMath 11 #000000 en
      #|box 5.78,9.59 17.71x18.52 rot 90 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑥̲+̲𝑦̲)/1" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "lines split far apart and set apart keep a fraction's bar" {
  // The pieces are split as Typst drew them, before a fraction's parts are
  // read side by side.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\nA #v(60pt) \\ Left #h(1fr) $a/b$",
    ),
    content=(
      #|box 10,6.24 180x14
      #|  par left spacing 14
      #|    "A" Libertinus Serif 11 #000000 en
      #|box 10,101.34 17.28x14 nowrap
      #|  par left spacing 14
      #|    "Left" Libertinus Serif 11 #000000 en
      #|box 183.03,100.91 6.97x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a part with a text size of its own keeps the equation's size" {
  // The bar and the denominator say 20pt; the numerator's own 30pt is
  // left out, with a warning.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\n#set text(size: 20pt)\n$#text(size: 30pt)[1]/2$",
    ),
    content=(
      #|box 10,-2.71 15.95x35.16 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "1/2" NewComputerModernMath 20 #000000 en
      #|warning: PowerPoint's equations have no text sizes of their own (the equation leaves them out)
      #|
    ),
  )
}

///|
async test "text beside a tall inline equation is on its line" {
  // The equation's first glyph is far above its baseline; the piece
  // layout marks is on it.
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$display((1/2)/3)$Z") + boxes(page + "Z$display((1/2)/3)$"),
    content=(
      #|box 10,0.96 180x29.4
      #|  par left spacing 14.39 as 109%
      #|    inline "(1/2)/3" NewComputerModernMath 11 #000000 en
      #|    "Z" Libertinus Serif 11 #000000 en
      #|box 10,0.96 180x29.4
      #|  par left spacing 14.39 as 109%
      #|    "Z" Libertinus Serif 11 #000000 en
      #|    inline "(1/2)/3" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a fraction's parts are one piece of its row, however they are drawn" {
  // Typst breaks an equation only between the pieces of its row: a
  // denominator whose first glyph is far below the bar is on the line, an
  // underline's neighbour line is not.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$1/(x + mat(a; b; c))$") +
    boxes(page + "Left $1/(a+b+c+d+e+f)$ right") +
    boxes(page + "$ underline(a quad b) \\ f $"),
    content=(
      #|box 10,2.89 30.91x35.68 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "1/(𝑥+(𝑎; 𝑏; 𝑐))" NewComputerModernMath 11 #000000 en
      #|box 10,4.98 180x17.9
      #|  par left spacing 14.39 as 109%
      #|    "Left " Libertinus Serif 11 #000000 en
      #|    inline "1/(𝑎+𝑏+𝑐+𝑑+𝑒+𝑓)" NewComputerModernMath 11 #000000 en
      #|    " right" Libertinus Serif 11 #000000 en
      #|box 23.81,7.63 152.38x30.33
      #|  par center spacing 17.4 as 100%
      #|    display "𝑎̲ ̲𝑏̲; 𝑓" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline equation in a group of its own keeps its pieces" {
  // Layout wraps a line of more than five items in a group of its own,
  // which does not transform it: the pieces it marks stay one line.
  inspect(
    boxes(
      "#set page(width: 75pt, height: 100pt, margin: 10pt)\n$a + b + c + sqrt(1/2) sqrt(3/4)$",
    ),
    content=(
      #|box 10,6.95 56.38x30.22
      #|  par left spacing 14.66 as 100%
      #|    inline "𝑎 + 𝑏 + 𝑐 + √(1/2)√(3/4)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a display equation with a part's own text size keeps its size" {
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n#set text(size: 20pt)\n"
  inspect(
    boxes(page + "$ #text(size: 30pt)[1]/2 $") +
    boxes(page + "$(#text(size: 30pt)[1])$"),
    content=(
      #|box 11.9,7.07 176.19x50.17
      #|  par center spacing 50.17 as 100%
      #|    display "1/2" NewComputerModernMath 20 #000000 en
      #|warning: PowerPoint's equations have no text sizes of their own (the equation leaves them out)
      #|box 10,1.44 33.32x29.9 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "(1)" NewComputerModernMath 20 #000000 en
      #|warning: PowerPoint's equations have no text sizes of their own (the equation leaves them out)
      #|
    ),
  )
}

///|
async test "an equation's lines are found from its structure" {
  // A forced break before a fraction whose numerator is near the line
  // above; reused content (one source drawn in two rows); a fenced row
  // that Typst breaks inside; a wrapped tall equation after text.
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#set par(leading: 0.5em)\nI \\ $1/(a+b+c+d+e+f)$") +
    boxes(page + "#let f(t) = $1 + #t$\n$ #f($a$) \\ #f($b$) $") +
    boxes(page + "#let r = $x + y$\n$ #r \\ #r $") +
    boxes(narrow + "$(a+b+c+d+e+f+g+h+i+j)$") +
    boxes(narrow + "Z $display((1/2)/3) + a + b + c + d$") +
    boxes(narrow + "Z $mat(a; b; c; d) + a + b + c + d$") +
    boxes(page + "Z$1/(a+b+c+d+e+f)$"),
    content=(
      #|box 10,6.67 180x29.62
      #|  par left spacing 13.01 as 100%
      #|    "I" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    inline "1/(𝑎+𝑏+𝑐+𝑑+𝑒+𝑓)" NewComputerModernMath 11 #000000 en
      #|box 23.81,7.33 152.38x28.63
      #|  par center spacing 15.7 as 100%
      #|    display "1 + 𝑎; 1 + 𝑏" NewComputerModernMath 11 #000000 en
      #|box 23.81,6.41 152.38x28.75
      #|  par center spacing 15.82 as 100%
      #|    display "𝑥 + 𝑦; 𝑥 + 𝑦" NewComputerModernMath 11 #000000 en
      #|box 10,6.52 60.66x58.65
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎 + 𝑏 + 𝑐 + 𝑑 + 𝑒 + 𝑓 + 𝑔 + ℎ + 𝑖 + 𝑗)" NewComputerModernMath 11 #000000 en
      #|box 10,3.26 62.75x40.18
      #|  par left spacing 17.45 as 100%
      #|    "Z " Libertinus Serif 11 #000000 en
      #|    inline "(1/2)/3 + 𝑎 + 𝑏 + 𝑐 + 𝑑" NewComputerModernMath 11 #000000 en
      #|box 10,0.75 61.55x72.66
      #|  par left spacing 14.66 as 105.29%
      #|    "Z " Libertinus Serif 11 #000000 en
      #|    inline "(𝑎; 𝑏; 𝑐; 𝑑) + 𝑎 + 𝑏 + 𝑐 + 𝑑" NewComputerModernMath 11 #000000 en
      #|box 10,4.98 180x17.9
      #|  par left spacing 14.39 as 109%
      #|    "Z" Libertinus Serif 11 #000000 en
      #|    inline "1/(𝑎+𝑏+𝑐+𝑑+𝑒+𝑓)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a separator's own style is read with it" {
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$lr((a mid(script(|)) b))$") +
    boxes(page + "$lr((a mid(||) b))$") +
    boxes(
      page +
      "#show math.equation.where(block: false): math.display\n#set text(size: 20pt)\n$#text(size: 30pt)[1]/(a+b+c)$",
    ),
    content=(
      #|box 10,6.52 21.81x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎|𝑏)" NewComputerModernMath 11 #000000 en
      #|box 10,6.52 29.74x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎‖𝑏)" NewComputerModernMath 11 #000000 en
      #|box 10,-7.77 81.5x57.57 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "1/(𝑎+𝑏+𝑐)" NewComputerModernMath 20 #000000 en
      #|warning: PowerPoint's equations have no text sizes of their own (the equation leaves them out)
      #|
    ),
  )
}

///|
async test "a display equation's rows are its lines" {
  // Its rows overlap from left to right, and have baselines of their own;
  // rows that align are one equation array, one line.
  let page = "#set page(width: 200pt, height: 100pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$ x \\ x $") + boxes(page + "$ a &= b \\ &= c $"),
    content=(
      #|box 11.9,4.86 176.19x25.06
      #|  par center spacing 12.13 as 100%
      #|    display "𝑥; 𝑥" NewComputerModernMath 11 #000000 en
      #|box 11.9,8.39 176.19x21.5
      #|  par center spacing 21.5 as 100%
      #|    display "𝑎 = 𝑏; = 𝑐" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "reused content is told apart by where it is drawn" {
  // A fraction drawn on two lines, in one equation or two; a function's
  // fractions, whose element has one source; content reused in an
  // equation's rows (above).
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#let half = $1/2$\n#half \\ #half") +
    boxes(page + "#let f = $1/2$\n#f A \\ #f B") +
    boxes(
      narrow +
      "#let half(a, b) = math.frac(a, b)\n$half(1, a + b + c) + half(2, d + e + f)$",
    ),
    content=(
      #|box 10,6.36 6.58x29.71 nowrap
      #|  par left spacing 14.66 as 100%
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|box 10,6.36 180x29.71
      #|  par left spacing 14.66 as 100%
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " A" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|box 10,6.04 40.6x31.92
      #|  par left spacing 14.66 as 100%
      #|    inline "1/(𝑎+𝑏+𝑐) + 2/(𝑑+𝑒+𝑓)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an equation breaks where Typst may break it" {
  // An inline equation of several rows is one frame; a horizontal
  // fraction breaks after its slash; a fence's delimiters and a large
  // operator are off the baseline, which the pieces after them give.
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "A $a + b \\ c + d$ B") +
    boxes(narrow + "$frac(a + b + c, d + e + f, style: \"horizontal\")$") +
    boxes(narrow + "Z $(mat(a; b; c; d)) + e + f + g$") +
    boxes(narrow + "Z $mat(a; b; c; d) limits(=)^\"def\" x + y$") +
    boxes(page + "$ mat(a; b) \\ x $") +
    boxes(page + "Z#box(inset: 5pt)[$a/b$]"),
    content=(
      #|box 10,5.4 180x31.78
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 + 𝑏; 𝑐 + 𝑑" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|box 10,6.52 50.87x29.33
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎+𝑏+𝑐)/(𝑑+𝑒+𝑓)" NewComputerModernMath 11 #000000 en
      #|box 10,5.83 62.75x69.02
      #|  par left spacing 25.4 as 100%
      #|    "Z " Libertinus Serif 11 #000000 en
      #|    inline "((𝑎; 𝑏; 𝑐; 𝑑)) + 𝑒 + 𝑓 + 𝑔" NewComputerModernMath 11 #000000 en
      #|box 10,3.26 62.75x55.82
      #|  par left spacing 27.41 as 100%
      #|    "Z " Libertinus Serif 11 #000000 en
      #|    inline "(𝑎; 𝑏; 𝑐; 𝑑)=^def𝑥 + 𝑦" NewComputerModernMath 11 #000000 en
      #|box 23.81,7.91 152.38x43.35
      #|  par center spacing 22.42 as 100%
      #|    display "(𝑎; 𝑏); 𝑥" NewComputerModernMath 11 #000000 en
      #|box 10,11.37 180x15.01
      #|  par left spacing 14.39 as 109%
      #|    "Z" Libertinus Serif 11 #000000 en
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a part's own text size does not size the equation" {
  // Three parts at 30pt in a 20pt equation: the bar and the denominator
  // say 20pt.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 100pt, margin: 10pt)\n#set text(size: 20pt)\n$(#text(size: 30pt)[1] #text(size: 30pt)[2] #text(size: 30pt)[3])/4$",
    ),
    content=(
      #|box 10,-2.71 39.85x35.16 nowrap
      #|  par left spacing 26.66 as 111.08%
      #|    inline "123/4" NewComputerModernMath 20 #000000 en
      #|warning: PowerPoint's equations have no text sizes of their own (the equation leaves them out)
      #|
    ),
  )
}

///|
async test "reused content of different lengths says nothing of its place" {
  // One source drawn as one glyph in a row and five (or an assembled
  // radical) in the next: where it is drawn tells its row.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#let f(t) = [#t]\n$ #f(\"x\") \\ #f(\"yyyyy\") $") +
    boxes(page + "#let r(x) = $sqrt(#x)$\n$ #r($1$) \\ #r($mat(a; b; c; d)$) $"),
    content=(
      #|box 23.81,4.74 152.38x24.82
      #|  par center spacing 11.89 as 100%
      #|    display "x ; yyyyy" NewComputerModernMath 11 #000000 en
      #|box 23.81,8.77 152.38x78.06
      #|  par center spacing 41.08 as 100%
      #|    display "√1; √(𝑎; 𝑏; 𝑐; 𝑑)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a fraction's bar is the one that holds its parts" {
  // A function's fractions have one source: the bar of the one nested in
  // a numerator is not the other's, when the parts are read as text
  // (`linear_stacks`).
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  let half = "#let half(a, b) = math.frac(a, b)\n"
  inspect(
    boxes(narrow + half + "$half(1, 2)/3 + a + b + c + half(4, 5)$") +
    boxes(page + half + "$ half(1, 2)/3 \\ half(4, 5) $"),
    content=(
      #|box 10,3.17 58.82x33.54
      #|  par left spacing 14.66 as 100%
      #|    inline "(1/2)/3 + 𝑎 + 𝑏 + 𝑐 + 4/5" NewComputerModernMath 11 #000000 en
      #|box 23.81,8.58 152.38x56.62
      #|  par center spacing 29.83 as 100%
      #|    display "(1/2)/3; 4/5" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an equation's structure is read with its styles" {
  // A fraction set horizontal by a style around it breaks after its
  // slash; an `lr` is read as the formula reads it.
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(
      narrow +
      "#let h = { set math.frac(style: \"horizontal\"); math.frac($a+b+c$, $d+e+f$) }\n$#h$",
    ) +
    boxes(narrow + "Z $lr( ( mat(a; b; c; d) ) ) + e + f + g$") +
    boxes(page + "$lr(a + b)$"),
    content=(
      #|box 10,6.52 50.87x29.33
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎+𝑏+𝑐)/(𝑑+𝑒+𝑓)" NewComputerModernMath 11 #000000 en
      #|box 10,5.83 62.75x69.02
      #|  par left spacing 25.4 as 100%
      #|    "Z " Libertinus Serif 11 #000000 en
      #|    inline "((𝑎; 𝑏; 𝑐; 𝑑)) + 𝑒 + 𝑓 + 𝑔" NewComputerModernMath 11 #000000 en
      #|box 10,6.52 24.14x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎 + 𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a text size on all of an equation is its size" {
  // No part has a size of its own: no warning, and an outside display
  // style is still read.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#set text(size: 20pt)\n"
  inspect(
    boxes(page + "#text(size: 30pt)[$a/b$]") +
    boxes(
      page +
      "#show math.equation.where(block: false): math.display\n#text(size: 30pt)[$a/b$]",
    ),
    content=(
      #|box 10,-0.67 19.02x41.72 nowrap
      #|  par left spacing 39.99 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 30 #000000 en
      #|box 10,-14 21.87x65.4 nowrap
      #|  par left spacing 39.99 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 30 #000000 en
      #|
    ),
  )
}

///|
async test "an equation in a raised box keeps the text's line" {
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\nA #box(baseline: -0.95em)[$a/b$] B",
    ),
    content=(
      #|box 10,16.82 180x15.01
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|
    ),
  )
}

///|
async test "an equation's next piece up to a break is what keeps it off a line" {
  // A unary minus, and operators inside a fraction, are not breaks.
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(narrow + "$a = - b + c + d + e + f + g$") +
    boxes(narrow + "$a + (b + c)/d + e + f + g + h$"),
    content=(
      #|box 10,6.52 56.79x43.99
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎 = −𝑏 + 𝑐 + 𝑑 + 𝑒 + 𝑓 + 𝑔" NewComputerModernMath 11 #000000 en
      #|box 10,5.07 57.67x45.2
      #|  par left spacing 14.66 as 108.75%
      #|    inline "𝑎 + (𝑏+𝑐)/𝑑 + 𝑒 + 𝑓 + 𝑔 + ℎ" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a tall line's spacing is not counted twice" {
  // PowerPoint grows the matrix's line itself: Typst's pitch over it
  // would space it again. The box stays on the page.
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  let out = boxes(narrow + "Z $mat(a; b; c; d) limits(=)^\"def\" x + y$")
  inspect(out.contains(" as 100%\n"), content="true")
  inspect(out.contains("box 10,-"), content="false")
}

///|
async test "reused content is placed by where it is drawn across rows" {
  // A fraction drawn in two rows of a display equation, and an operator
  // drawn three times in a row: each is in the row and the piece layout
  // marks around it, wherever its source is.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  let narrow = "#set page(width: 80pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#let f = $123/456$\n$ #f \\ #f $") +
    boxes(
      narrow + "#let plus = $+$\nZ $mat(a; b; c; d) #plus e #plus f #plus g$",
    ),
    content=(
      #|box 23.81,8.77 152.38x53.5
      #|  par center spacing 29.71 as 100%
      #|    display "123/456; 123/456" NewComputerModernMath 11 #000000 en
      #|box 10,3.26 62.49x55.82
      #|  par left spacing 27.41 as 100%
      #|    "Z " Libertinus Serif 11 #000000 en
      #|    inline "(𝑎; 𝑏; 𝑐; 𝑑) + 𝑒 + 𝑓 + 𝑔" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a fraction in a fraction of the same source has the outer bar" {
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#let half(a, b) = math.frac(a, b)\nA $half(half(1, 2), 3)$ B",
    ),
    content=(
      #|box 10,2.8 180x20.12
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "(1/2)/3" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a text size set on all of an equation inside it is its size" {
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n$text(size: #30pt, a/b)$",
    ),
    content=(
      #|box 10,-5.09 19.02x41.72 nowrap
      #|  par left spacing 39.99 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 30 #000000 en
      #|
    ),
  )
}

///|
async test "layout marks the pieces an inline equation may break between" {
  // Typst breaks after a binary operator or a relation, unless a closing
  // delimiter or another relation follows; a minus after a relation or an
  // opening delimiter is unary. The spacing after a piece is what layout
  // gives the paragraph, in points of 18pt text: 18ths of an em.
  let pieces = (math : String) => {
    let report = @doc.Document([
      @doc.Markup("#set text(size: 18pt)\n$" + math + "$"),
    ]).compile_paged(@doc.DocWorld::in_memory())
    let out = []
    fn text_of(block : Block, buf : StringBuilder) -> Unit {
      for child in block.children {
        match child {
          Leaf({ item: Text(text), .. }) => buf.write_string(text.text)
          Sub(sub) => text_of(sub, buf)
          Leaf(_) => ()
        }
      }
    }
    fn find(block : Block) -> Unit {
      match block.kind {
        Marked(EquationPiece(n)) => {
          let buf = StringBuilder()
          text_of(block, buf)
          let after = block.marks.fold(init=0.0, (a, placed) => {
            match placed.item {
              Mark(InlineEquation(_, _, after, _)) => after.to_pt()
              _ => a
            }
          })
          let after = after.round().to_int()
          out.push(
            "\{n}:\{buf.to_string()}" +
            (if after > 0 { "+\{after}" } else { "" }),
          )
        }
        _ =>
          for child in block.children {
            if child is Sub(sub) {
              find(sub)
            }
          }
      }
    }
    find(walk(report.unwrap())[0].root)
    out.join(" ")
  }
  inspect(
    [
      pieces("a = - b + c"),
      pieces("a + (- b)"),
      pieces("a = = b"),
      pieces("(a +)"),
      pieces("x_(a + b) + 1"),
      pieces("a + #h(1em) - b"),
      pieces("abs(-x + y)"),
      pieces("a mid(|) b"),
    ].join("\n"),
    content=(
      #|0:𝑎=+5 1:−𝑏++4 2:𝑐
      #|0:𝑎++4 1:(−𝑏)
      #|0:𝑎==+5 1:𝑏
      #|0:(𝑎+)
      #|0:𝑥𝑎+𝑏++4 1:1
      #|0:𝑎++18 1:−𝑏
      #|0:|−𝑥++4 1:𝑦|
      #|0:𝑎|+5 1:𝑏
    ),
  )
}

///|
async test "a tall inline equation is no empty line" {
  // Typst puts the leading between the lines' extents: what an equation
  // adds beyond its text's edges (its room, past the slack layout lets it
  // reach into the leading) is no line. An empty line still is one.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  let mat = "$mat(delim: #none, a; b; c; d; e)$"
  inspect(
    boxes(page + "A \\ " + mat) +
    boxes(page + "A \\ \\ " + mat) +
    boxes("#set text(size: 20pt)\n$a/b$ \\ \\ $c/d$"),
    content=(
      #|box 10,7.14 180x57.76
      #|  par left spacing 28.47 as 100%
      #|    "A" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    inline "𝑎; 𝑏; 𝑐; 𝑑; 𝑒" NewComputerModernMath 11 #000000 en
      #|box 10,7.21 180x71.87
      #|  par left spacing 21.43 as 101.29%
      #|    "A" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    <br>
      #|    inline "𝑎; 𝑏; 𝑐; 𝑑; 𝑒" NewComputerModernMath 11 #000000 en
      #|box 70.87,64.6 12.68x79.79 nowrap
      #|  par left spacing 26.41 as 107.71%
      #|    inline "𝑎/𝑏" NewComputerModernMath 20 #000000 en
      #|    <br>
      #|    <br>
      #|    inline "𝑐/𝑑" NewComputerModernMath 20 #000000 en
      #|
    ),
  )
}

///|
async test "the spacing search reaches the line of the smallest text" {
  // PowerPoint spaces each line by its own text: Typst's pitch above a
  // line of smaller text is a larger percentage of it.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#set text(size: 20pt)\n#set par(leading: 1em)\nA $x$ \\ #text(size: 12pt)[B]",
    ),
    content=(
      #|box 10,-6.23 180x63.76
      #|  par left spacing 27.9 as 166.05%
      #|    "A " Libertinus Serif 20 #000000 en
      #|    inline "𝑥" NewComputerModernMath 20 #000000 en
      #|    <br>
      #|    "B" Libertinus Serif 12 #000000 en
      #|
    ),
  )
}

///|
async test "what is hidden says nothing of an equation's size" {
  // The hidden part is reused content drawn visible beside it, at another
  // level: the visible one is at the equation's size.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#let v = $x$\n$ #hide[$script(#v)$] #v $",
    ),
    content=(
      #|box 23.81,4.86 152.38x12.93
      #|  par center spacing 14.66 as 100%
      #|    display "𝑥" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "an equation array's hidden row is on its line" {
  // An equation array is one line: a row's hidden pieces are on it too,
  // so it is as wide as the same array shown.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#show math.equation: set align(left)\n"
  inspect(
    boxes(page + "$ a &= 1 \\ #hide[$123456$] &= 2 $") +
    boxes(page + "$ a &= 1 \\ 123456 &= 2 $"),
    content=(
      #|box 10,8.39 166.19x23.9
      #|  par left spacing 23.9 as 100%
      #|    display "𝑎 = 1; = 2" NewComputerModernMath 11 #000000 en
      #|box 10,8.39 166.19x23.9
      #|  par left spacing 23.9 as 100%
      #|    display "𝑎 = 1; 123456 = 2" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a display equation's hidden rows keep their room" {
  // PowerPoint keeps room for a hidden row (`m:phant`): the equation is
  // placed by its rows' baselines, as layout marks them, hidden or not,
  // and the text after it stays where it is, as with the rows shown.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    [
      for
        eq in [
          "$ a \\ b $", "$ #hide[$a$] \\ b $", "$ a \\ #hide[$b$] $", "$ a &= 1 \\ b &= 2 $",
          "$ #hide[$a$] &= 1 \\ b &= 2 $",
        ] => boxes(page + eq + "\nText")
    ].join(""),
    content=(
      #|box 10,4.86 180x48.84
      #|  par center spacing 14.9 as 100%
      #|    display "𝑎; 𝑏" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Text" Libertinus Serif 11 #000000 en
      #|box 10,4.86 180x48.84
      #|  par center spacing 14.9 as 100%
      #|    display "𝑏" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Text" Libertinus Serif 11 #000000 en
      #|box 10,4.86 180x48.84
      #|  par center spacing 14.9 as 100%
      #|    display "𝑎" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 7
      #|    "Text" Libertinus Serif 11 #000000 en
      #|box 10,8.39 180x46.96
      #|  par center spacing 23.96 as 100%
      #|    display "𝑎 = 1; 𝑏 = 2" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 9
      #|    "Text" Libertinus Serif 11 #000000 en
      #|box 10,8.39 180x46.96
      #|  par center spacing 23.96 as 100%
      #|    display "= 1; 𝑏 = 2" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 9
      #|    "Text" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "the spacing search reaches Typst's widest step" {
  // A line with a taller top edge is further from the line above than
  // the common pitch: the search goes up to that step.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n#set text(size: 20pt, top-edge: 0.7em)\nA $x$ \\ #text(top-edge: 1em)[B] \\ C",
    ),
    content=(
      #|box 10,3 180x90
      #|  par left spacing 27 as 125%
      #|    "A " Libertinus Serif 20 #000000 en
      #|    inline "𝑥" NewComputerModernMath 20 #000000 en
      #|    <br>
      #|    "B" Libertinus Serif 20 #000000 en
      #|    <br>
      #|    "C" Libertinus Serif 20 #000000 en
      #|
    ),
  )
}

///|
async test "an equation beside text is one line, its rows too" {
  // PowerPoint shows a display equation beside text (a heading's) as an
  // equation array in the paragraph's line: its rows are one line.
  inspect(
    boxes(
      "#set page(width: 200pt, height: 200pt, margin: 10pt)\n= Heading $ a = 1 \\ b = 2 $",
    ),
    content=(
      #|box 10,2.01 180x69.01 heading [title]
      #|  par left spacing 30.06 as 129.29% margin 11.31 indent -11.31
      #|    "Heading" Libertinus Serif 15.4 #000000 en bold
      #|    <br>
      #|    display "𝑎 = 1; 𝑏 = 2" NewComputerModernMath 15.4 #000000 en
      #|
    ),
  )
}

///|
async test "text after an inline equation with no break between goes with it" {
  // Typst breaks the equation where its last piece and the punctuation
  // after it do not fit: the box keeps the column, as with other text.
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#box(width: 60pt)[Notice ($a + b + c + d = e$), so]") +
    boxes(page + "#box(width: 60pt)[Consider $a + b + c + d = e$, which is]"),
    content=(
      #|box 10,6.52 62.75x43.99
      #|  par left spacing 14.66 as 111.08%
      #|    "Notice (" Libertinus Serif 11 #000000 en
      #|    inline "𝑎 + 𝑏 + 𝑐 + 𝑑 = 𝑒" NewComputerModernMath 11 #000000 en
      #|    "), so" Libertinus Serif 11 #000000 en
      #|box 10,6.4 59.53x58.29
      #|  par left spacing 14.66 as 110.39%
      #|    "Consider " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 + 𝑏 + 𝑐 + 𝑑 = 𝑒" NewComputerModernMath 11 #000000 en
      #|    ", which is" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a hidden part of an inline equation keeps its line's height" {
  // PowerPoint keeps room for it (`m:phant`), as Typst does: the lines are
  // placed as with the part shown, even where it is a piece of its own.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(
      page + "Before \\\nResult $x + #hide[$mat(a; b; c; d; e)$]$ \\\nAfter",
    ) +
    boxes(page + "Before \\\nResult $x + mat(a; b; c; d; e)$ \\\nAfter"),
    content=(
      #|box 10,5.7 180x79.87
      #|  par left spacing 30.83 as 100%
      #|    "Before" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Result " Libertinus Serif 11 #000000 en
      #|    inline "𝑥 +" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    "After" Libertinus Serif 11 #000000 en
      #|box 10,5.7 180x79.87
      #|  par left spacing 30.83 as 100%
      #|    "Before" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Result " Libertinus Serif 11 #000000 en
      #|    inline "𝑥 + (𝑎; 𝑏; 𝑐; 𝑑; 𝑒)" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    "After" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline fraction after text is as wide as its room" {
  // What keeps the fraction off the line before is its room's width, not
  // its parts' widths side by side.
  inspect(
    boxes(
      "#set page(width: 300pt, height: 200pt, margin: 10pt)\n#box(width: 82pt)[Then we take $1234/5678$ and more]",
    ),
    content=(
      #|box 10,7.22 82.97x28.63
      #|  par left spacing 14.66 as 101.24%
      #|    "Then we take " Libertinus Serif 11 #000000 en
      #|    inline "1234/5678" NewComputerModernMath 11 #000000 en
      #|    " and more" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "an inline equation's next line is told by its pieces" {
  // A fraction on the line after larger text starts at the line's start,
  // where its room does, though its numerator is centred further right.
  // The pieces of one equation share a line only at one baseline: a wrapped
  // equation after a large label goes on a line down.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#text(size: 20pt)[A] \\ $1/(a + b + c)$") +
    boxes(
      page +
      "#block(width: 120pt)[#text(size: 50pt)[1.] $a + b + c + d + e + f + g + h + i$]",
    ),
    content=(
      #|box 10,3.96 180x39.49
      #|  par left spacing 14.66 as 100%
      #|    "A" Libertinus Serif 20 #000000 en
      #|    <br>
      #|    inline "1/(𝑎+𝑏+𝑐)" NewComputerModernMath 11 #000000 en
      #|box 10,-7.22 128.13x73.2
      #|  par left spacing 14.66 as 100%
      #|    "1." Libertinus Serif 50 #000000 en
      #|    " " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 + 𝑏 + 𝑐 + 𝑑 + 𝑒 + 𝑓 + 𝑔 + ℎ + 𝑖" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a forced break between equations of different sizes stays" {
  // A line's extent is all below the line's before, however large its
  // text: an equation's room, or text after a fraction.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$1/2$ \\ #text(size: 36pt)[$x$]") +
    boxes(page + "#text(size: 36pt)[$x$] \\ $1/2$") +
    boxes(page + "$1/2$ \\ #text(size: 36pt)[Result]") +
    boxes(page + "#text(size: 36pt)[Result] \\ $1/2$"),
    content=(
      #|box 10,4.23 20.59x58.05 nowrap
      #|  par left spacing 31.74 as 100%
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "𝑥" NewComputerModernMath 36 #000000 en
      #|box 10,-1.41 20.59x58.05 nowrap
      #|  par left spacing 14.66 as 100%
      #|    inline "𝑥" NewComputerModernMath 36 #000000 en
      #|    <br>
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|box 10,3.78 180x58.05
      #|  par left spacing 30.84 as 100%
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    "Result" Libertinus Serif 36 #000000 en
      #|box 10,-2.31 180x58.05
      #|  par left spacing 14.66 as 100%
      #|    "Result" Libertinus Serif 36 #000000 en
      #|    <br>
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a hidden term a line wraps to goes on with its equation" {
  // The term draws no glyph: the line it wraps to still goes on with the
  // equation, and the punctuation after stays with it, as when shown.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "#block(width: 52pt)[$x + #hide[$12345678$]$,]") +
    boxes(page + "#block(width: 52pt)[$x + 12345678$,]"),
    content=(
      #|box 10,6.52 54.75x29.33
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑥 +" NewComputerModernMath 11 #000000 en
      #|    "," Libertinus Serif 11 #000000 en
      #|box 10,6.52 54.75x29.33
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑥 + 12345678" NewComputerModernMath 11 #000000 en
      #|    "," Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "an overline is ink of its line" {
  // Typst draws the bar apart from the glyphs (`math/line.rs`); its line is
  // as tall as its top.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "A $overline(1/2)$ B \\ C") + boxes(page + "A $1/2$ B \\ C"),
    content=(
      #|box 10,4.71 180x30.57
      #|  par left spacing 14.39 as 102.22%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "1̅/̅2̅" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "C" Libertinus Serif 11 #000000 en
      #|box 10,5.89 180x29.48
      #|  par left spacing 14.39 as 105.09%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "C" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "lines of different sizes are no empty lines" {
  // The gap to a line of larger text takes its larger top edge; an
  // equation in a raised box is on its line, the box's first.
  let page = "#set page(width: 200pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "A \\\n$x$ \\\n#text(size: 32pt)[$mat(a; b; c; d; e)$]") +
    boxes(page + "A \\\n$x$ \\\n#text(size: 32pt)[$x$]") +
    boxes(page + "$x$#box(baseline: -2pt)[$y$]"),
    content=(
      #|box 10,1.1 180x181.95
      #|  par left spacing 14.66 as 100%
      #|    "A" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "(𝑎; 𝑏; 𝑐; 𝑑; 𝑒)" NewComputerModernMath 32 #000000 en
      #|box 10,7.25 180x64.8
      #|  par left spacing 14.66 as 100%
      #|    "A" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    inline "𝑥" NewComputerModernMath 32 #000000 en
      #|box 10,8.52 11.99x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    inline "𝑦" NewComputerModernMath 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|
    ),
  )
}

///|
async test "empty lines between lines of different sizes" {
  // An empty line is a leading and a top edge at the size of the text at
  // the break: a smaller first line changes neither.
  let page = "#set page(width: 200pt, height: 300pt, margin: 10pt)\n"
  inspect(
    boxes(
      page +
      "#set text(size: 20pt)\n#text(size: 12pt)[Intro] \\ Alpha \\ \\ Beta",
    ) +
    boxes(
      page +
      "#set text(size: 16pt)\n#text(size: 12pt)[Note:] \\ First line \\ \\ Second line",
    ) +
    boxes(
      page + "#set text(size: 16pt)\n#text(size: 12pt)[Note:] \\ \\ First line",
    ) +
    boxes(
      page + "Call #text(font: \"DejaVu Sans Mono\")[foo()] \\ \\ Returns 0",
    ),
    content=(
      #|box 10,1.9 180x100
      #|  par left spacing 21
      #|    "Intro" Libertinus Serif 12 #000000 en
      #|  par left spacing 26 before 1
      #|    "Alpha" Libertinus Serif 20 #000000 en
      #|    <br>
      #|    <br>
      #|    "Beta" Libertinus Serif 20 #000000 en
      #|box 10,3.9 180x82
      #|  par left spacing 18
      #|    "Note:" Libertinus Serif 12 #000000 en
      #|  par left spacing 21 before 1
      #|    "First line" Libertinus Serif 16 #000000 en
      #|    <br>
      #|    <br>
      #|    "Second line" Libertinus Serif 16 #000000 en
      #|box 10,1.82 180x63
      #|  par left spacing 21
      #|    "Note:" Libertinus Serif 12 #000000 en
      #|    <br>
      #|    <br>
      #|    "First line" Libertinus Serif 16 #000000 en
      #|box 10,7.75 180x42
      #|  par left spacing 14
      #|    "Call " Libertinus Serif 11 #000000 en
      #|    "foo()" DejaVu Sans Mono 11 #000000 en
      #|    <br>
      #|    <br>
      #|    "Returns 0" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "items are on the lines layout set them on" {
  // Lowered text after an equation, a raised box starting a line, and a
  // paragraph flowing into the next column, where its lines start at the
  // column's top (`@library.MarkKind::Line`).
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "A $x$#text(baseline: 0.7em)[down] z") +
    boxes(page + "#box(baseline: -0.95em)[$a/b$] B") +
    boxes(page + "#box(baseline: -0.75em)[Label] $x$") +
    boxes(
      "#set page(width: 220pt, height: 60pt, margin: 10pt, columns: 2)\nLine one \\ Line two $x$ \\ Line three \\ Line four",
    ),
    content=(
      #|box 10,6.72 200x14.39
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    "down z" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,16.82 200x15.01
      #|  par left spacing 14.39 as 109%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,14.7 200x14.39
      #|  par left spacing 14.39 as 109%
      #|    "Label " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 12,7.49 115.2x35.19
      #|  par left spacing 17.6 as 111.08%
      #|    "Line one" Libertinus Serif 13.2 #000000 en
      #|    <br>
      #|    "Line two " Libertinus Serif 13.2 #000000 en
      #|    inline "𝑥" NewComputerModernMath 13.2 #000000 en
      #|box 136.8,7.82 115.2x34
      #|  par left spacing 17
      #|    "Line three" Libertinus Serif 13.2 #000000 en
      #|    <br>
      #|    "Line four" Libertinus Serif 13.2 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|
    ),
  )
}

///|
async test "empty lines are at the size of the text they were told by" {
  // The empty line is at 16pt, not at the 32pt of the line above it.
  inspect(
    boxes(
      "#set page(width: 220pt, height: 200pt, margin: 10pt)\n#set text(size: 16pt)\nIntro $x$ \\ #text(size: 32pt)[Result] \\ \\ Next",
    ),
    content=(
      #|box 10,4.78 200x96
      #|  par left spacing 31.46 as 100%
      #|    "Intro " Libertinus Serif 16 #000000 en
      #|    inline "𝑥" NewComputerModernMath 16 #000000 en
      #|    <br>
      #|    "Result" Libertinus Serif 32 #000000 en
      #|    <br>
      #|    <br>
      #|    "Next" Libertinus Serif 16 #000000 en
      #|
    ),
  )
}

///|
async test "a display equation's empty rows are its lines" {
  // Layout marks an empty row, and PowerPoint sets an empty line for it
  // (`<m:oMath/>`), as for the empty row between two.
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "$ \\ x $") + boxes(page + "$ x \\ \\ y $"),
    content=(
      #|box 23.81,0 172.38x24.94
      #|  par center spacing 12.01 as 100%
      #|    display "𝑥" NewComputerModernMath 11 #000000 en
      #|box 23.81,4.86 172.38x32.21
      #|  par center spacing 9.64 as 100%
      #|    display "𝑥; 𝑦" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "inline boxes on a line, and the lines of one" {
  // Two boxes' paragraphs are in one line of the paragraph around them;
  // one box's two lines are lines of their own, and so are a math text's
  // (`sin`) and the equation's other parts on its line.
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "= #box[Left]#h(1fr)#box[Right]") +
    boxes(page + "#box(fill: yellow)[Tag 1]#h(6pt)#box(fill: aqua)[Tag 2]") +
    boxes(page + "Note: #box(width: 4cm)[Line 1 \\ Line 2]") +
    boxes(page + "$sin x + cos y$ and more"),
    content=(
      #|box 10,4.93 27.01x20 nowrap heading
      #|  par left spacing 20
      #|    "Left" Libertinus Serif 15.4 #000000 en bold
      #|box 170.95,4.93 39.05x20 nowrap heading
      #|  par left spacing 20
      #|    "Right" Libertinus Serif 15.4 #000000 en bold
      #|box 10,6.24 200x14
      #|  par left spacing 14
      #|    "Tag 1" Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    "Tag 2" Libertinus Serif 11 #000000 en
      #|box 10,6.43 54.51x28 nowrap
      #|  par right spacing 14
      #|    "Note: Line 1" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Line 2" Libertinus Serif 11 #000000 en
      #|box 10,6.72 200x14.39
      #|  par left spacing 14.39 as 109%
      #|    inline "sin 𝑥 + cos 𝑦" NewComputerModernMath 11 #000000 en
      #|    " and more" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "lines in an inline box that are not where it is" {
  // A box's baseline is its first line's: its next paragraphs and blocks
  // are below, and a stack's lines are where it places them; two boxes of
  // two lines each are pieces of their own (`MarkedLine::anchor`).
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "Total: #box[Revenue#parbreak()Expenses]") +
    boxes(page + "#box[#block[Line 1]#block[Line 2]]") +
    boxes(page + "Note: #box(stack(dir: ttb, spacing: 4pt)[Title][Subtitle])") +
    boxes(
      page +
      "#box(width: 3cm)[Left 1 \\ Left 2]#h(1fr)#box(width: 3cm)[Right 1 \\ Right 2]",
    ),
    content=(
      #|box 10,2.46 200x40
      #|  par left spacing 20 margin 28.17 indent -28.17
      #|    "Total: Revenue" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Expenses" Libertinus Serif 11 #000000 en
      #|box 10,2.46 27.53x40 nowrap
      #|  par left spacing 20
      #|    "Line 1" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Line 2" Libertinus Serif 11 #000000 en
      #|box 10,17.48 200x14
      #|  par left spacing 14
      #|    "Note:" Libertinus Serif 11 #000000 en
      #|box 10,9.36 200x22
      #|  par left spacing 11 margin 26.97
      #|    "Title" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Subtitle" Libertinus Serif 11 #000000 en
      #|box 10,6.43 147.16x28
      #|  par left spacing 14
      #|    "Left 1" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Left 2" Libertinus Serif 11 #000000 en
      #|box 10,6.43 147.16x28
      #|  par right spacing 14
      #|    "Right 1" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Right 2" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "text in a column of a page or a `columns` element has the column" {
  // Layout inlines a column's frame into one around all the columns
  // (`@library.MarkKind::Column`): a box as wide as the page's text would
  // let PowerPoint pull a word up where Typst wrapped the line.
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 90pt, margin: (x: 10pt, y: 30pt), columns: 2)
        #|#set text(font: "DejaVu Sans Mono", size: 11pt)
        #|Abstract Summary Results Appendix
      ),
    ) +
    // Overflow: a word wider than its column keeps Typst's breaks.
    boxes(
      (
        #|#set page(width: 260pt, height: 200pt, margin: 30pt, columns: 2)
        #|#set text(font: "DejaVu Sans Mono", size: 11pt)
        #|Intro #colbreak()
        #|TransactionHistory is the main table
      ),
    ) +
    // An inset in a column (`pad`, a soft frame) narrows it; a placed
    // text hugs its lines; a turned frame keeps its space.
    boxes(
      (
        #|#set page(width: 220pt, height: 160pt, margin: 10pt, columns: 2)
        #|#set text(font: "DejaVu Sans Mono", size: 11pt)
        #|Left #colbreak()
        #|#pad(x: 18pt)[Daily team notes]
        #|#place(bottom + right)[Placed]
      ),
    ) +
    boxes(
      (
        #|#set page(width: 300pt, height: 160pt, margin: 10pt, columns: 2)
        #|#rotate(90deg, reflow: true)[#block(width: 60pt)[#align(center)[A turned label]]]
      ),
    ) +
    // Columns in a cell of a grid.
    boxes(
      (
        #|#set page(width: 300pt, height: 160pt, margin: 10pt)
        #|#set text(font: "DejaVu Sans Mono", size: 11pt)
        #|#grid(columns: (200pt, 40pt), [#columns(2)[Abstract Summary #colbreak() Results]], [X])
      ),
    ) +
    // The paragraphs in a column show its inset together, as on the page:
    // not a grid's cells, but a block or a heading in its own frame.
    boxes(
      (
        #|#set page(width: 220pt, height: 160pt, margin: 10pt, columns: 2)
        #|#set text(font: "DejaVu Sans Mono", size: 11pt)
        #|#pad(x: 18pt)[Daily team notes]
        #|#grid(columns: (1fr, 1fr), [Week], [Revenue])
        #|#colbreak()
        #|#block[Abstract Summary]
        #|#pad(x: 4pt)[Note]
        #|#place(bottom + right)[#block[Placed]]
      ),
    ) +
    boxes(
      (
        #|#set page(width: 300pt, height: 160pt, margin: 10pt, columns: 2)
        #|#set list(indent: 6pt)
        #|= Section Heading
        #|- First bullet
        #|- Second bullet
      ),
    ) +
    // A heading wrapped in a column.
    boxes(
      (
        #|#set page(width: 300pt, height: 160pt, margin: 10pt, columns: 2)
        #|= A heading that Typst wraps in its column
        #|Text under it.
      ),
    ) +
    // A list, and text after it, in the next column.
    boxes(
      (
        #|#set page(width: 300pt, height: 80pt, margin: 10pt, columns: 2)
        #|- First point of the list
        #|- Second point, a little longer than the first
        #|
        #|Text after the list, in the second column.
      ),
    ) +
    // A `columns` element, and a centred line in its second column.
    boxes(
      (
        #|#set page(width: 300pt, height: 120pt, margin: 10pt)
        #|#columns(2)[Text in a columns element, long enough to wrap a few times. #colbreak() #align(center)[Centred] Right column text.]
        #|Below the columns, across the page.
      ),
    ),
    content=(
      #|box 10,26.11 98.75x32
      #|  par left spacing 16
      #|    "Abstract Summary" DejaVu Sans Mono 11 #000000 en
      #|box 114,26.11 98.75x32
      #|  par left spacing 16
      #|    "Results Appendix" DejaVu Sans Mono 11 #000000 en
      #|box 30,26.36 96x16
      #|  par left spacing 16
      #|    "Intro" DejaVu Sans Mono 11 #000000 en
      #|box 134,25.86 119.21x48 nowrap
      #|  par left spacing 16
      #|    "TransactionHistory" DejaVu Sans Mono 11 #000000 en
      #|    <br>
      #|    "is the main" DejaVu Sans Mono 11 #000000 en
      #|    <br>
      #|    "table" DejaVu Sans Mono 11 #000000 en
      #|box 10,6.36 96x16
      #|  par left spacing 16
      #|    "Left" DejaVu Sans Mono 11 #000000 en
      #|box 132,5.86 35.86x48
      #|  par left spacing 16
      #|    "Daily team notes" DejaVu Sans Mono 11 #000000 en
      #|box 170.26,138 39.74x16 nowrap
      #|  par left spacing 16
      #|    "Placed" DejaVu Sans Mono 11 #000000 en
      #|box -10.18,26 62.75x28 rot 90
      #|  par center spacing 14
      #|    "A turned label" Libertinus Serif 11 #000000 en
      #|box 10,6.11 98.75x32
      #|  par left spacing 16
      #|    "Abstract Summary" DejaVu Sans Mono 11 #000000 en
      #|box 114,6.36 96x16
      #|  par left spacing 16
      #|    "Results" DejaVu Sans Mono 11 #000000 en
      #|box 210,6.36 6.62x16 nowrap
      #|  par left spacing 16
      #|    "X" DejaVu Sans Mono 11 #000000 en
      #|box 28,5.86 35.86x48
      #|  par left spacing 16
      #|    "Daily team notes" DejaVu Sans Mono 11 #000000 en
      #|box 10,58.93 26.49x16 nowrap
      #|  par left spacing 16
      #|    "Week" DejaVu Sans Mono 11 #000000 en
      #|box 58,58.93 46.36x16 nowrap
      #|  par left spacing 16
      #|    "Revenue" DejaVu Sans Mono 11 #000000 en
      #|box 114,6.11 98.75x53
      #|  par left spacing 16
      #|    "Abstract Summary" DejaVu Sans Mono 11 #000000 en
      #|  par left spacing 16 before 5 indent 4
      #|    "Note" DejaVu Sans Mono 11 #000000 en
      #|box 170.26,138 39.74x16 nowrap
      #|  par left spacing 16
      #|    "Placed" DejaVu Sans Mono 11 #000000 en
      #|box 10,4.93 134.4x20 heading [title]
      #|  par left spacing 20
      #|    "Section Heading" Libertinus Serif 15.4 #000000 en bold
      #|box 10,24.42 134.4x28
      #|  par left spacing 14 margin 15.36 indent -9.36 bullet "•"
      #|    "First bullet" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 15.36 indent -9.36 bullet "•"
      #|    "Second bullet" Libertinus Serif 11 #000000 en
      #|box 10,4.88 138.25x60 heading [title]
      #|  par left spacing 20
      #|    "A heading that Typst wraps in its column" Libertinus Serif 15.4 #000000 en bold
      #|box 10,64.31 134.4x14
      #|  par left spacing 14
      #|    "Text under it." Libertinus Serif 11 #000000 en
      #|box 10,6.24 137.15x43
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "First point of the list" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 margin 9.36 indent -9.36 bullet "•"
      #|    "Second point, a little longer than the first" Libertinus Serif 11 #000000 en
      #|box 155.6,6.43 137.15x28
      #|  par left spacing 14
      #|    "Text after the list, in the second column." Libertinus Serif 11 #000000 en
      #|box 10,6.63 137.15x42
      #|  par left spacing 14
      #|    "Text in a columns element, long enough to wrap a few times." Libertinus Serif 11 #000000 en
      #|box 155.6,6.24 134.4x34
      #|  par center spacing 14
      #|    "Centred" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 6
      #|    "Right column text." Libertinus Serif 11 #000000 en
      #|box 10,55.45 280x14
      #|  par left spacing 14
      #|    "Below the columns, across the page." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "a paragraph's line in the next column at the same height" {
  // Each column holds one line (`split_at_leaps`), the second lower with
  // larger text, but not below the first.
  let page = "#set page(width: 300pt, height: 90pt, margin: (x: 10pt, y: 36pt), columns: 2)\n"
  inspect(
    boxes(page + "Left $x$ \\ Right $y$") +
    boxes(page + "Left $x$ \\ #text(size: 16pt)[Right $y$]"),
    content=(
      #|box 10,32.72 134.4x14.39
      #|  par left spacing 14.39 as 109%
      #|    "Left " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|box 155.6,32.72 134.4x14.39
      #|  par left spacing 14.39 as 109%
      #|    "Right " Libertinus Serif 11 #000000 en
      #|    inline "𝑦" NewComputerModernMath 11 #000000 en
      #|box 10,32.72 134.4x14.39
      #|  par left spacing 14.39 as 109%
      #|    "Left " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|box 155.6,31.23 134.4x20.93
      #|  par left spacing 20.93 as 109%
      #|    "Right " Libertinus Serif 16 #000000 en
      #|    inline "𝑦" NewComputerModernMath 16 #000000 en
      #|
    ),
  )
}

///|
async test "layout tells how many empty lines are between" {
  // From the lines' indices (`marked_span`), whatever their sizes.
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(
      page + "#set text(size: 16pt)\n#text(size: 32pt)[Result] \\ \\ Next $x$",
    ) +
    boxes(
      page +
      "#set text(size: 16pt)\nIntro $x$ \\ #text(size: 24pt)[Result] \\ \\ #text(size: 24pt)[Summary]",
    ),
    content=(
      #|box 10,1.78 200x76.8
      #|  par left spacing 21.13 as 100%
      #|    "Result" Libertinus Serif 32 #000000 en
      #|    <br>
      #|    <br>
      #|    "Next " Libertinus Serif 16 #000000 en
      #|    inline "𝑥" NewComputerModernMath 16 #000000 en
      #|box 10,5.98 200x96
      #|  par left spacing 26.19 as 100%
      #|    "Intro " Libertinus Serif 16 #000000 en
      #|    inline "𝑥" NewComputerModernMath 16 #000000 en
      #|    <br>
      #|    "Result" Libertinus Serif 24 #000000 en
      #|    <br>
      #|    <br>
      #|    "Summary" Libertinus Serif 24 #000000 en
      #|
    ),
  )
}

///|
async test "a line that draws no text parts a paragraph" {
  // A box on a line of its own is no empty line (`Gap::empty`): the text
  // above and below it are pieces of their own.
  let page = "#set page(width: 220pt, height: 260pt, margin: 10pt)\n"
  inspect(
    boxes(
      page +
      "#set text(size: 20pt)\nA $x$ \\\n#box(width: 60pt, height: 60pt, fill: red) \\\nB",
    ) +
    boxes(
      page +
      "Line 1 \\ #box(width: 2cm, height: 1.5cm, fill: luma(220)) \\ Line 2 \\ Line 3",
    ),
    content=(
      #|box 10,4.04 200x26.16
      #|  par left spacing 26.16 as 109%
      #|    "A " Libertinus Serif 20 #000000 en
      #|    inline "𝑥" NewComputerModernMath 20 #000000 en
      #|box 10,102.82 200x26
      #|  par left spacing 26
      #|    "B" Libertinus Serif 20 #000000 en
      #|box 10,6.24 27.53x14 nowrap
      #|  par left spacing 14
      #|    "Line 1" Libertinus Serif 11 #000000 en
      #|box 10,70.49 27.53x28 nowrap
      #|  par left spacing 14
      #|    "Line 2" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Line 3" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "lines as layout set them: turned, custom edges, a column's tall top" {
  // Layout's extents are along the text's vertical, whatever its edges; a
  // tall equation at the next column's top is above the end of the line
  // before (`split_at_leaps`); the search reaches the percentage an empty
  // line of smaller text needs (`nearest_percent`).
  let page = "#set page(width: 220pt, height: 260pt, margin: 10pt)\n"
  inspect(
    boxes(
      page +
      "#rotate(90deg, reflow: true)[#set text(size: 16pt); Some rotated $x$ \\ \\ Next line]",
    ) +
    boxes(
      page +
      "#set text(size: 16pt, top-edge: \"ascender\", bottom-edge: \"descender\")\nA $x$ \\ B \\ \\ C",
    ) +
    boxes(
      "#set page(width: 300pt, height: 90pt, margin: (x: 10pt, y: 24pt), columns: 2)\nA \\ $mat(delim: #none, a; b; c; d; e)$",
    ) +
    boxes(
      page +
      "#set text(size: 16pt)\n#set par(leading: 20pt)\n#text(size: 24pt)[A $x$] \\ \\ #text(size: 24pt)[B]",
    ),
    content=(
      #|box -13.56,28.33 99.44x62.78 rot 90 nowrap
      #|  par left spacing 20.93 as 109%
      #|    "Some rotated " Libertinus Serif 16 #000000 en
      #|    inline "𝑥" NewComputerModernMath 16 #000000 en
      #|    <br>
      #|    <br>
      #|    "Next line" Libertinus Serif 16 #000000 en
      #|box 10,2.82 200x114.56
      #|  par left spacing 28.64 as 149.17%
      #|    "A " Libertinus Serif 16 #000000 en
      #|    inline "𝑥" NewComputerModernMath 16 #000000 en
      #|    <br>
      #|    "B" Libertinus Serif 16 #000000 en
      #|    <br>
      #|    <br>
      #|    "C" Libertinus Serif 16 #000000 en
      #|box 10,20.24 134.4x14
      #|  par left spacing 14
      #|    "A" Libertinus Serif 11 #000000 en
      #|box 155.6,14.81 4.77x49.5 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎; 𝑏; 𝑐; 𝑑; 𝑒" NewComputerModernMath 11 #000000 en
      #|box 10,-3.45 200x106.11
      #|  par left spacing 33.16 as 138.17%
      #|    "A " Libertinus Serif 24 #000000 en
      #|    inline "𝑥" NewComputerModernMath 24 #000000 en
      #|    <br>
      #|    <br>
      #|    "B" Libertinus Serif 24 #000000 en
      #|
    ),
  )
}

///|
async test "the line's baseline is layout's, however long a raised word" {
  // Layout tells the line's baseline (`laid_baseline`): a raised label,
  // short or long, moves neither the equation nor the box; nor does a
  // raised box against an equation, or a raised list marker.
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n#set text(size: 20pt)\n"
  inspect(
    boxes(page + "A $x$ #text(baseline: -0.5em)[R]") +
    boxes(page + "A $x$ #text(baseline: -0.5em)[Raised words]") +
    boxes(page + "#box(baseline: -0.75em)[Label]$x$") +
    boxes(page + "#set list(marker: text(baseline: -0.3em)[•])\n- First item"),
    content=(
      #|box 10,4.04 200x26.16
      #|  par left spacing 26.16 as 109%
      #|    "A " Libertinus Serif 20 #000000 en
      #|    inline "𝑥" NewComputerModernMath 20 #000000 en
      #|    " R" Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,4.04 200x26.16
      #|  par left spacing 26.16 as 109%
      #|    "A " Libertinus Serif 20 #000000 en
      #|    inline "𝑥" NewComputerModernMath 20 #000000 en
      #|    " Raised words" Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,18.54 55.42x26.16 nowrap
      #|  par left spacing 26.16 as 109%
      #|    "Label" Libertinus Serif 20 #000000 en
      #|    inline "𝑥" NewComputerModernMath 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,3.16 200x26
      #|  par left spacing 26 margin 17.02 indent -17.02 bullet "•"
      #|    "First item" Libertinus Serif 20 #000000 en
      #|
    ),
  )
}

///|
async test "text is raised or lowered by its shift, not by shaping" {
  // `Item::lift`: a symbol raised warns as a word does; a mark that shaping sets
  // over a letter does not; text all raised (a badge's) is on its own
  // baseline; an equation takes its text's shift.
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  inspect(
    boxes(page + "Na#text(baseline: -0.5em)[+] and x#text(baseline: -2pt)[2]") +
    boxes(page + "A\u{0301}E\u{0301} vi\u{0065}\u{0323}\u{0302}t") +
    boxes(page + "#text(baseline: -0.15em)[Tag]") +
    boxes(page + "A #text(baseline: -0.6em)[$x$] B"),
    content=(
      #|box 10,6.24 200x14
      #|  par left spacing 14
      #|    "Na+ and x2" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,6.24 200x14
      #|  par left spacing 14
      #|    "ÁÉ việt" Libertinus Serif 11 #000000 en
      #|box 10,4.59 200x14
      #|  par left spacing 14
      #|    "Tag" Libertinus Serif 11 #000000 en
      #|box 10,6.45 200x14.39
      #|  par left spacing 14.39 as 109%
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    " B" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|
    ),
  )
}

///|
/// How many heights layout set text at on a page, from its frames: more
/// than one on a line where shaping moves a mark.
async fn text_heights(markup : String) -> Int32 {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  let ys : Array[Double] = []
  fn visit(frame : @library.Frame, dy : Double) {
    for entry in frame.items() {
      match entry.1 {
        Group(group) => visit(group.frame, dy + entry.0.y.to_pt())
        Text(_) => {
          let y = dy + entry.0.y.to_pt()
          if !ys.iter().any(o => (o - y).abs() < 0.01) {
            ys.push(y)
          }
        }
        _ => ()
      }
    }
  }
  for page in report.unwrap().pages() {
    visit(page.frame, 0.0)
  }
  ys.length()
}

///|
async test "shaping's offsets, shifts apart, a shifted piece set apart" {
  // A mark that shaping moves off the line is no shift (`Item::lift`):
  // layout sets these marks apart, and no warning comes. Text shifted
  // apart on a line no item rests on warns; a raised fraction set apart by
  // a gap keeps its height (its ink is measured on its own baseline).
  let page = "#set page(width: 220pt, height: 200pt, margin: 10pt)\n"
  let marks = page + "q\u{0302}\u{0301} x\u{0301}\u{0300} b\u{0323}\u{0302}"
  inspect(text_heights(marks) > 1, content="true")
  inspect(boxes(marks).contains("warning"), content="false")
  inspect(
    boxes(page + "#text(baseline: -2pt)[x]#text(baseline: -8pt)[2]") +
    boxes(page + "Left#h(1fr)#box(baseline: 0.6em)[$a/b$]") +
    boxes(page + "Left#h(1fr)$a/b$"),
    content=(
      #|box 10,4.24 200x14
      #|  par left spacing 14
      #|    "x2" Libertinus Serif 11 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 10,6.24 17.28x14 nowrap
      #|  par left spacing 14
      #|    "Left" Libertinus Serif 11 #000000 en
      #|box 203.03,12.41 6.97x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|box 10,6.51 17.28x14 nowrap
      #|  par left spacing 14
      #|    "Left" Libertinus Serif 11 #000000 en
      #|box 203.03,6.09 6.97x15.3 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
async test "a paragraph is parted where its lines change size" {
  // Exact spacing gives every line one pitch, which a line of larger text
  // would overlap: the paragraph is parted where the gap between its
  // baselines changes, each part at its own pitch and the gap between them
  // space before, a line of larger text first in its part (`part_starts`),
  // where the parts stack in one box (`parted`). In a list item and a placed block
  // too; text in a cell, a heading and parts that would not stack stay
  // one paragraph.
  let page = "#set page(width: 300pt, height: 300pt, margin: 10pt)\n"
  inspect(
    boxes(page + "Revenue \\\n#text(48pt)[TOTAL] \\\nForecast") +
    boxes(page + "Revenue \\\n#text(48pt)[TOTAL] \\\nForecast \\\nNext") +
    boxes(page + "Revenue \\\nForecast \\\n#text(48pt)[TOTAL]") +
    boxes(page + "#text(48pt)[ANNUAL \\ REPORT] \\ 2026") +
    boxes(
      page +
      "- Revenue \\ #text(48pt)[TOTAL] \\ Forecast\n- Revenue \\ #text(48pt)[TOTAL] \\ Forecast",
    ) +
    boxes(
      page +
      "#table(columns: (160pt,), inset: 2pt, [Revenue \\ #text(24pt)[TOTAL] \\ Forecast], [Next row])",
    ) +
    // Larger lines in a row, then a smaller one; sizes going down, which
    // would not stack and stay one paragraph; a placed block; a numbered
    // list; lines with no space to break at.
    boxes(page + "#text(40pt)[ONE \\ TWO \\ THREE] \\ 2026") +
    boxes(page + "#text(48pt)[Title] \\ #text(16pt)[Subtitle] \\ 2026") +
    boxes(
      page +
      "#place(center + horizon)[#align(center)[Revenue \\ #text(48pt)[TOTAL] \\ Forecast]]",
    ) +
    boxes(page + "+ Revenue \\ #text(28pt)[TOTAL] \\ Forecast\n+ Costs") +
    boxes(
      page + "#set text(lang: \"ja\")\n売上 \\ #text(40pt)[合計] \\ 予測",
    ) +
    // A line made taller by an inline box parts the paragraph as a larger
    // line does, and a centred paragraph's parts are all centred.
    boxes(
      "#set page(width: 400pt, height: 300pt, margin: 24pt)\n#text(40pt)[ANNUAL \\ SALES \\ REPORT] \\\n#box(width: 32pt, height: 32pt, fill: black) Europe \\\n2026",
    ) +
    boxes(
      page +
      "#place(center + horizon)[#align(center)[#text(48pt)[ANNUAL \\ REPORT] \\ 2026]]",
    ) +
    // A list item's parts keep its margin, though its first line starts
    // after a swatch: the next item's bullet stays where it is.
    boxes(
      page +
      "- #box(width: 20pt, height: 7pt, fill: blue)Revenue \\\n  #text(28pt)[TOTAL] \\\n  Forecast\n- Costs",
    ) +
    boxes(
      page +
      "- #h(20pt)Revenue \\\n  #text(28pt)[TOTAL] \\\n  Forecast\n- Costs",
    ) +
    // A box that would take a parted paragraph's first part but not its
    // second (a leader's line, a wrapped one) takes none of them.
    boxes(
      "#set page(width: 150pt, height: 300pt, margin: 10pt)\nSoup #box(width: 1fr, repeat[.]) 8\n\nRevenue \\\n#text(28pt)[TOTAL] \\\nForecast text that wraps over the lines of this narrow column",
    ) +
    // A larger line after a smaller first starts a part, so the heading
    // above stays the slide's title.
    boxes(
      page +
      "= Results\nRegional winner \\\n#text(48pt)[Alex \\ Rivera] \\\nProduct design \\\nSingapore",
    ) +
    // Where a larger line wraps onto the first, the first part's pitch
    // would set its box into the heading: the paragraph stays whole.
    boxes(
      "#set page(width: 160pt, height: 300pt, margin: 10pt)\n= Results\nRegional winner #text(48pt)[Alex \\ Rivera] \\\nProduct design \\\nSingapore",
    ) +
    // A wide leading under a heading: the parted box reaches above the
    // heading's middle, its text does not, and the heading is the title.
    boxes(
      page +
      "#set par(leading: 2em)\n= Results\nRevenue \\\nExpenses \\\n#text(24pt)[Profit]",
    ) +
    // Text too short to show its tracking has that of the text before
    // it, in a part before too.
    boxes(
      page +
      "#set text(font: \"DejaVu Sans Mono\", tracking: 4pt)\nREGIONS \\ #text(36pt)[US] \\ #text(36pt)[UK]",
    ) +
    // A part's last line keeps a hyphen that Typst broke a word at.
    boxes(
      "#set page(width: 100pt, height: 150pt, margin: 10pt)\n#set text(hyphenate: true)\nExtras \\\nIncomprehensibilities #box(width: 1fr, repeat[.]) #text(18pt)[2]",
    ) +
    // A part that a soft break keeps of two sizes: the paragraph stays
    // whole.
    boxes(
      "#set page(width: 150pt, height: 200pt, margin: 10pt)\nSales \\ #text(36pt)[NORTH] compared with #text(36pt)[SOUTH]",
    ) +
    // Parts that would not share a box: a leader's line and a wrapped one.
    boxes(
      "#set page(width: 150pt, height: 300pt, margin: 10pt)\nSoup #box(width: 1fr, repeat[.]) 8 \\\n#text(18pt)[Mains] \\\nVegetarian \\\n#text(16pt)[Wild mushroom risotto with seasonal greens]",
    ) +
    // A heading's box stays one paragraph, the slide's title.
    boxes(page + "= Revenue \\ #text(36pt)[TOTAL] \\ Forecast") +
    // A soft break parts nothing.
    boxes(
      "#set page(width: 200pt, height: 300pt, margin: 10pt)\n#set par(justify: true)\nSome words to wrap here #text(24pt)[Large] and more words to wrap onto the lines below it.",
    ),
    content=(
      #|box 10,6.24 280x67
      #|  par left spacing 14
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 25
      #|    "TOTAL" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|box 10,6.24 280x81
      #|  par left spacing 14
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 25
      #|    "TOTAL" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Next" Libertinus Serif 11 #000000 en
      #|box 10,6.43 280x74
      #|  par left spacing 14
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|  par left spacing 39 before 7
      #|    "TOTAL" Libertinus Serif 48 #000000 en
      #|box 10,12.58 280x85
      #|  par left spacing 39
      #|    "ANNUAL" Libertinus Serif 48 #000000 en
      #|  par left spacing 14 before 18
      #|    "REPORT" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "2026" Libertinus Serif 11 #000000 en
      #|box 10,6.24 280x134
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 25 margin 9.36 no-marker
      #|    "TOTAL" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 1 margin 9.36 indent -9.36 bullet "•"
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 24 margin 9.36 no-marker
      #|    "TOTAL" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|cell 0,0: box 12,12.9 156x42
      #|  par left spacing 14
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "TOTAL" Libertinus Serif 24 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|cell 1,0: box 12,56.81 156x10
      #|  par left spacing 10
      #|    "Next row" Libertinus Serif 11 #000000 en
      #|box 10,11.56 280x109
      #|  par left spacing 33
      #|    "ONE" Libertinus Serif 40 #000000 en
      #|    <br>
      #|    "TWO" Libertinus Serif 40 #000000 en
      #|  par left spacing 14 before 15
      #|    "THREE" Libertinus Serif 40 #000000 en
      #|    <br>
      #|    "2026" Libertinus Serif 11 #000000 en
      #|box 10,32.62 280x42
      #|  par left spacing 14
      #|    "Title" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Subtitle" Libertinus Serif 16 #000000 en
      #|    <br>
      #|    "2026" Libertinus Serif 11 #000000 en
      #|box 76.56,116.06 146.88x67 nowrap
      #|  par center spacing 14
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par center spacing 14 before 25
      #|    "TOTAL" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|box 10,6.24 280x68
      #|  par left spacing 14 margin 13.03 indent -13.03 number ArabicPeriod from 1
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 12 margin 13.03 no-marker
      #|    "TOTAL" Libertinus Serif 28 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 13.03 indent -13.03 number ArabicPeriod from 2
      #|    "Costs" Libertinus Serif 11 #000000 en
      #|box 10,6.24 40x62 nowrap
      #|  par left spacing 14
      #|    "売上" Libertinus Serif 11 #000000 ja
      #|  par left spacing 14 before 20
      #|    "合計" Libertinus Serif 40 #000000 ja
      #|    <br>
      #|    "予測" Libertinus Serif 11 #000000 ja
      #|box 24,25.79 352x148
      #|  par left spacing 33
      #|    "ANNUAL" Libertinus Serif 40 #000000 en
      #|    <br>
      #|    "SALES" Libertinus Serif 40 #000000 en
      #|    <br>
      #|    "REPORT" Libertinus Serif 40 #000000 en
      #|  par left spacing 14 before 21 indent 32
      #|    " Europe" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "2026" Libertinus Serif 11 #000000 en
      #|box 55.39,110.23 189.22x85 nowrap
      #|  par center spacing 39
      #|    "ANNUAL" Libertinus Serif 48 #000000 en
      #|  par center spacing 14 before 18
      #|    "REPORT" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "2026" Libertinus Serif 11 #000000 en
      #|box 10,6.24 280x14
      #|  par left spacing 14 no-marker
      #|    "•" Libertinus Serif 11 #000000 en
      #|box 10,6.24 280x68
      #|  par left spacing 14 margin 9.36 indent 20 no-marker
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 12 margin 9.36 no-marker
      #|    "TOTAL" Libertinus Serif 28 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Costs" Libertinus Serif 11 #000000 en
      #|box 10,6.24 280x68
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 12 margin 9.36 no-marker
      #|    "TOTAL" Libertinus Serif 28 #000000 en
      #|    <br>
      #|    "Forecast" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 margin 9.36 indent -9.36 bullet "•"
      #|    "Costs" Libertinus Serif 11 #000000 en
      #|box 10,6.24 130x14 nowrap
      #|  par left spacing 14
      #|    "Soup ........................................ 8" Libertinus Serif 11 #000000 en
      #|box 10,26.68 130.15x82
      #|  par left spacing 14
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 before 12
      #|    "TOTAL" Libertinus Serif 28 #000000 en
      #|    <br>
      #|    "Forecast text that wraps over the lines of this narrow column" Libertinus Serif 11 #000000 en
      #|box 10,4.93 280x20 heading [title]
      #|  par left spacing 20
      #|    "Results" Libertinus Serif 15.4 #000000 en bold
      #|box 10,24.42 280x120
      #|  par left spacing 14
      #|    "Regional winner" Libertinus Serif 11 #000000 en
      #|  par left spacing 39 before 7
      #|    "Alex" Libertinus Serif 48 #000000 en
      #|  par left spacing 14 before 18
      #|    "Rivera" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Product design" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Singapore" Libertinus Serif 11 #000000 en
      #|box 10,4.93 140x20 heading [title]
      #|  par left spacing 20
      #|    "Results" Libertinus Serif 15.4 #000000 en bold
      #|box 10,49.54 152x70
      #|  par left spacing 14
      #|    "Regional winner " Libertinus Serif 11 #000000 en
      #|    "Alex" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Rivera" Libertinus Serif 48 #000000 en
      #|    <br>
      #|    "Product design" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Singapore" Libertinus Serif 11 #000000 en
      #|box 10,4.93 280x20 heading [title]
      #|  par left spacing 20
      #|    "Results" Libertinus Serif 15.4 #000000 en bold
      #|box 10,13.54 280x98
      #|  par left spacing 29
      #|    "Revenue" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Expenses" Libertinus Serif 11 #000000 en
      #|  par left spacing 38 before 2
      #|    "Profit" Libertinus Serif 24 #000000 en
      #|box 10,6.36 280x90
      #|  par left spacing 16
      #|    "REGIONS" DejaVu Sans Mono 11 #000000 en tracking 4
      #|  par left spacing 35 before 4
      #|    "US" DejaVu Sans Mono 36 #000000 en tracking 4
      #|    <br>
      #|    "UK" DejaVu Sans Mono 36 #000000 en tracking 4
      #|box 10,6.43 80x49 nowrap
      #|  par left spacing 14
      #|    "Extras" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Incomprehensi-" Libertinus Serif 11 #000000 en
      #|  par left spacing 19 before 2
      #|    "bilities " Libertinus Serif 11 #000000 en
      #|    "............." Libertinus Serif 11 #000000 en tracking 0.18
      #|    ". " Libertinus Serif 11 #000000 en
      #|    "2" Libertinus Serif 18 #000000 en
      #|box 10,-14.23 139x124
      #|  par left spacing 31
      #|    "Sales" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "NORTH" Libertinus Serif 36 #000000 en
      #|    " compared with " Libertinus Serif 11 #000000 en
      #|    "SOUTH" Libertinus Serif 36 #000000 en
      #|box 10,1.94 130x108 nowrap
      #|  par left spacing 18
      #|    "Soup ........................................ 8" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Mains" Libertinus Serif 18 #000000 en
      #|    <br>
      #|    "Vegetarian" Libertinus Serif 11 #000000 en
      #|    <br>
      #|    "Wild mushroom" Libertinus Serif 16 #000000 en
      #|    <br>
      #|    "risotto with" Libertinus Serif 16 #000000 en
      #|    <br>
      #|    "seasonal greens" Libertinus Serif 16 #000000 en
      #|box 10,11.55 280x60 heading [title]
      #|  par left spacing 20
      #|    "Revenue" Libertinus Serif 15.4 #000000 en bold
      #|    <br>
      #|    "TOTAL" Libertinus Serif 36 #000000 en bold
      #|    <br>
      #|    "Forecast" Libertinus Serif 15.4 #000000 en bold
      #|box 10,15.18 180x42
      #|  par justify spacing 14
      #|    "Some words to wrap here " Libertinus Serif 11 #000000 en
      #|    "Large" Libertinus Serif 24 #000000 en
      #|    " and more words to wrap onto the lines below it." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "labels placed on a canvas: headings, badges and highlights, rows, text after" {
  // A heading's canvas is its title's: a section label over a placed
  // title, a badge whose dot is drawn above its label, a highlighted label
  // and a highlight that reaches past its text leave the heading its
  // title. A box encloses a label only around its start, a highlight's
  // fill draws no canvas, and a box's fill in highlighted text stays.
  // Labels along a slope are on one row only with every label of the row,
  // text after a canvas goes on with its paragraph, not with the canvas's
  // last label, a short badge before a paragraph's text is of its line, and
  // a scaled badge is as tall as it is on the slide. A document title's
  // canvas is its own too; a badge is short beside the text of its whole
  // line of layout, and two labels of a short badge stay on its line.
  let page = "#set page(width: 400pt, height: 150pt, margin: 20pt)\n#set text(size: 20pt)\n"
  inspect(
    boxes(
      page +
      (
        #|= #box(width: 100%, height: 2.2em)[
        #|  #place(left, rect(width: 3pt, height: 2.2em, fill: blue))
        #|  #place(top + left, dx: 8pt)[#text(.6em)[CHAPTER 1]]
        #|  #place(bottom + left, dx: 8pt)[Overview]
        #|]
      ),
    ) +
    boxes(
      page +
      (
        #|= Status #box(width: 3.5em, height: 1em, fill: luma(240), radius: 4pt)[
        #|  #place(left + horizon, dx: 4pt)[#circle(radius: 3pt, fill: green) OK]
        #|  #place(right + horizon, dx: -4pt)[#text(.7em)[99%]]
        #|]
      ),
    ) +
    boxes(
      page +
      (
        #|= Status #box(width: 3.5em, height: 1em, fill: luma(240), radius: 4pt)[
        #|  #place(left + horizon, dx: 4pt)[#highlight[OK]]
        #|  #place(right + horizon, dx: -4pt)[#text(.7em)[99%]]
        #|]
      ),
    ) +
    boxes(
      page +
      (
        #|= Sales #box(width: 2.6em, height: 1em)[
        #|  #place(left + horizon)[#highlight(extent: 2pt)[42]]
        #|  #place(right + horizon)[#text(.75em)[+5%]]
        #|]
      ),
    ) +
    boxes(
      page +
      (
        #|#box(width: 200pt, height: 40pt, {
        #|  place(dx: 0pt, dy: 30pt, line(end: (200pt, -26pt)))
        #|  for i in range(5) { place(dx: i * 40pt, dy: 14pt - i * 4.5pt)[#str(i)] }
        #|})
      ),
    ) +
    boxes(
      page +
      (
        #|See #box(width: 100pt, height: 30pt, {
        #|  place(rect(width: 40pt, height: 26pt))
        #|  place(dx: 4pt, dy: 4pt)[A]
        #|  place(dx: 60pt, rect(width: 40pt, height: 26pt))
        #|  place(dx: 64pt, dy: 10pt)[B]
        #|}) next.
      ),
    ) +
    boxes(page + "#highlight[Press #box(fill: blue, inset: 4pt)[Enter] now]") +
    boxes(
      page +
      (
        #|#box(width: 2.4em, height: .9em)[#place(horizon, dx: .2em)[#text(.6em)[NOTE]]] This
        #|paragraph is long enough to wrap onto a second line here.
      ),
    ) +
    boxes(
      page +
      (
        #|#let badge = box(width: 2em, height: 1em)[
        #|  #place(left + horizon)[#circle(fill: green, radius: .12em)]
        #|  #place(left + horizon, dx: .4em)[OK]
        #|]
        #|#scale(70%, reflow: true)[= Status #badge today]
      ),
    ) +
    boxes(
      page +
      (
        #|First.
        #|#page(width: 800pt, height: 300pt)[Status #box(width: 3.5em, height: 1em)[
        #|  #place(left + horizon)[#box(fill: green, inset: 2pt)[OK]]
        #|  #place(right + horizon)[#text(.7em)[99%]]
        #|] today.]
      ),
    ) +
    boxes(
      page +
      (
        #|Status #box(width: 4.5em, height: 1em, fill: luma(240), radius: 4pt)[
        #|  #place(left + horizon, dx: 4pt)[#circle(radius: 3pt, fill: green)]
        #|  #place(left + horizon, dx: 14pt)[#highlight(extent: 2pt)[OK]]
        #|  #place(right + horizon, dx: -4pt)[#text(.7em)[99%]]
        #|] today in production when the paragraph is long enough to wrap.
      ),
    ) +
    boxes(
      page +
      (
        #|#title[#box(width: 100%, height: 2.2em)[
        #|  #place(left, rect(width: 3pt, height: 2.2em, fill: blue))
        #|  #place(top + left, dx: 8pt)[#text(.6em)[Q4 2026]]
        #|  #place(bottom + left, dx: 8pt)[Annual Review]
        #|]]
      ),
    ) +
    boxes(
      page +
      (
        #|Status #box(width: 3.5em, height: 1em)[
        #|  #place(left + horizon)[#box(fill: green, inset: 2pt)[OK]]
        #|  #place(right + horizon)[#text(.7em)[99%]]
        #|] today.
      ),
    ) +
    boxes(
      page +
      (
        #|#box(width: 1.6em, height: 1em)[
        #|  #place(horizon)[#circle(radius: .1em, fill: green)]
        #|  #place(horizon, dx: .4em)[#text(.6em)[OK]]
        #|]#text(.7em)[ v2.0] Deployment complete.
      ),
    ) +
    boxes(
      page +
      (
        #|#box(width: 2.5em, height: 1em)[
        #|  #place(left + horizon)[#box(fill: green, inset: 2pt)[#text(.75em)[OK]]]
        #|  #place(right + horizon)[#text(.65em)[99%]]
        #|] Deployment complete.
      ),
    ) +
    boxes(
      page +
      (
        #|Card #box(width: 6em, height: 2em)[#place(left + horizon)[#circle(radius: 3pt, fill: green)]#place(left + horizon, dx: 10pt)[#highlight(extent: 2pt)[#text(.8em)[OK]]]#place(right + horizon)[#text(.6em)[99%]]] here.
      ),
    ) +
    boxes(
      page +
      (
        #|See #box(width: 100pt, height: 60pt, {
        #|  place(rect(width: 40pt, height: 26pt))
        #|  place(dx: 4pt, dy: 4pt)[A]
        #|  place(dx: 60pt, dy: 30pt, rect(width: 40pt, height: 30pt))
        #|  place(dx: 64pt, dy: 33pt)[B]
        #|})#h(4pt)#box(width: 1.6em, height: 1em)[
        #|  #place(horizon)[#circle(radius: .1em, fill: green)]
        #|  #place(horizon, dx: .4em)[#text(.6em)[OK]]
        #|] Done.
      ),
    ),
    content=(
      #|box 28,-7.28 344x102 heading [title]
      #|  par left spacing 51
      #|    "CHAPTER 1" Libertinus Serif 16.8 #000000 en bold
      #|    <br>
      #|    "Overview" Libertinus Serif 28 #000000 en bold
      #|box 20,21 182.03x36 heading [title]
      #|  par left spacing 36
      #|    "Status OK" Libertinus Serif 28 #000000 en bold
      #|    " " Libertinus Serif 19.6 #000000 en bold tracking 11.42
      #|    "99%" Libertinus Serif 19.6 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 182.03x36 heading [title]
      #|  par left spacing 36
      #|    "Status " Libertinus Serif 28 #000000 en bold
      #|    "OK" Libertinus Serif 28 #000000 en bold highlight #fffd11a1
      #|    " " Libertinus Serif 19.6 #000000 en bold tracking 11.42
      #|    "99%" Libertinus Serif 19.6 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,21 360x36 heading [title]
      #|  par left spacing 36
      #|    "Sales " Libertinus Serif 28 #000000 en bold
      #|    "42" Libertinus Serif 28 #000000 en bold highlight #fffd11a1
      #|    " " Libertinus Serif 21 #000000 en bold tracking 3.32
      #|    "+5%" Libertinus Serif 21 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,27.16 9.3x26 nowrap
      #|  par left spacing 26
      #|    "0" Libertinus Serif 20 #000000 en
      #|box 60,22.66 9.3x26 nowrap
      #|  par left spacing 26
      #|    "1" Libertinus Serif 20 #000000 en
      #|box 100,18.16 9.3x26 nowrap
      #|  par left spacing 26
      #|    "2" Libertinus Serif 20 #000000 en
      #|box 140,13.66 9.3x26 nowrap
      #|  par left spacing 26
      #|    "3" Libertinus Serif 20 #000000 en
      #|box 50.7,9.16 138.6x26
      #|  par right spacing 26
      #|    "4" Libertinus Serif 20 #000000 en
      #|box 20,30 360x26
      #|  par left spacing 26
      #|    "See" Libertinus Serif 20 #000000 en
      #|box 56.72,17.16 32x26
      #|  par left spacing 26
      #|    "A" Libertinus Serif 20 #000000 en
      #|box 56.72,23.16 92x26
      #|  par left spacing 26 indent 60
      #|    "B" Libertinus Serif 20 #000000 en
      #|box 20,30 360x26
      #|  par left spacing 26 indent 132.72
      #|    " next." Libertinus Serif 20 #000000 en
      #|box 20,17.16 360x26
      #|  par left spacing 26
      #|    "Press Enter now" Libertinus Serif 20 #000000 en highlight #fffd11a1
      #|box 20,18.08 365x52
      #|  par left spacing 26 indent 4
      #|    "NOTE" Libertinus Serif 12 #000000 en
      #|    " This paragraph is long enough to wrap onto a second line here." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,20.6 172.32x25 nowrap heading [title]
      #|  par left spacing 25
      #|    "Status OK today" Libertinus Serif 19.6 #000000 en bold
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|slide 1
      #|box 20,13.16 360x26
      #|  par left spacing 26
      #|    "First." Libertinus Serif 20 #000000 en
      #|slide 2
      #|box 10,10 380x13
      #|  par left spacing 13
      #|    "Status OK" Libertinus Serif 10 #000000 en
      #|    " " Libertinus Serif 7 #000000 en tracking 6.89
      #|    "99%" Libertinus Serif 7 #000000 en
      #|    " today." Libertinus Serif 10 #000000 en
      #|warning: a PPTX deck has one slide size, but the pages have different sizes (page 2 is scaled to fit the size of page 1)
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,20.16 362.08x78
      #|  par left spacing 26
      #|    "Status " Libertinus Serif 20 #000000 en
      #|    "OK" Libertinus Serif 20 #000000 en highlight #fffd11a1
      #|    " " Libertinus Serif 14 #000000 en tracking 19.78
      #|    "99%" Libertinus Serif 14 #000000 en
      #|    " today in production when the paragraph is long enough to wrap." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 28,-14.02 344x124 title [centre title]
      #|  par left spacing 62
      #|    "Q4 2026" Libertinus Serif 20.4 #000000 en bold
      #|    <br>
      #|    "Annual Review" Libertinus Serif 34 #000000 en bold
      #|box 20,20 360x26
      #|  par left spacing 26
      #|    "Status OK" Libertinus Serif 20 #000000 en
      #|    " " Libertinus Serif 14 #000000 en tracking 13.78
      #|    "99%" Libertinus Serif 14 #000000 en
      #|    " today." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 28,20 344x26
      #|  par left spacing 26
      #|    "OK" Libertinus Serif 12 #000000 en
      #|    " v2.0" Libertinus Serif 14 #000000 en
      #|    " Deployment complete." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 22,20 356x26
      #|  par left spacing 26
      #|    "OK" Libertinus Serif 15 #000000 en
      #|    " " Libertinus Serif 13 #000000 en tracking 2.29
      #|    "99%" Libertinus Serif 13 #000000 en
      #|    " Deployment complete." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|box 20,40 360x26
      #|  par left spacing 26
      #|    "Card" Libertinus Serif 20 #000000 en
      #|box 74.46,29.26 21.42x21 nowrap
      #|  par left spacing 21
      #|    "OK" Libertinus Serif 16 #000000 en highlight #fffd11a1
      #|box 165.66,31.95 18.8x16 nowrap
      #|  par left spacing 16
      #|    "99%" Libertinus Serif 12 #000000 en
      #|box 20,40 360x26
      #|  par left spacing 26 indent 164.46
      #|    " here." Libertinus Serif 20 #000000 en
      #|box 20,60 360x26
      #|  par left spacing 26
      #|    "See" Libertinus Serif 20 #000000 en
      #|box 56.72,17.16 32x26
      #|  par left spacing 26
      #|    "A" Libertinus Serif 20 #000000 en
      #|box 116.72,46.16 32x26
      #|  par left spacing 26
      #|    "B" Libertinus Serif 20 #000000 en
      #|box 20,60 360x26
      #|  par left spacing 26 indent 144.72
      #|    "OK" Libertinus Serif 12 #000000 en
      #|    " Done." Libertinus Serif 20 #000000 en
      #|warning: PowerPoint cannot raise or lower text in a line without making it smaller (text raised or lowered on its line (`text(baseline:)`, a box's `baseline`) is set on the line's baseline)
      #|
    ),
  )
}

///|
/// The x of each text item of a page's frames in their order, marks left
/// out: what layout gives upstream's exporters.
async fn frame_order(markup : String) -> String {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  let xs : Array[String] = []
  fn visit(frame : @library.Frame, dx : Double) {
    for entry in frame.items() {
      match entry.1 {
        Group(group) => visit(group.frame, dx + entry.0.x.to_pt())
        Text(_) => xs.push(pt(((dx + entry.0.x.to_pt()) * 12700.0).to_int64()))
        _ => ()
      }
    }
  }
  for page in report.unwrap().pages() {
    visit(page.frame, 0.0)
  }
  xs.join(" ")
}

///|
async test "spacing marks leave the order of a line's frames as it was" {
  // Layout sorts a line's frames into logical order; the frames it adds
  // for spacing (`MarkKind::Bidi`) are merged in after, so ties among the
  // others (text that rule L1 split) resolve as without them.
  inspect(
    frame_order(
      "#set page(width: 160pt, height: auto, margin: 0pt)\nTest #for i in range(19) [א#h(0.1em)]ב אבגדהוזחטיכלמ",
    ),
    content=(
      #|0 142.59 136.2 129.81 123.42 117.03 110.64 104.25 97.86 91.46 85.07 78.68 72.29 65.9 59.51 53.12 46.73 40.34 33.95 27.55 21.31 147.88 0
    ),
  )
}
