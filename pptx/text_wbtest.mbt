// Text boxes for focused documents: where each box goes, how its
// paragraphs are set and how their runs are styled. Lengths are in points.

///|
fn boxes(markup : String, files? : Map[String, Bytes]) -> String raise {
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
test "a paragraph keeps its words and wraps where Typst did" {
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
test "a forced line break is kept, a soft one is left to PowerPoint" {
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
test "a forced break between letters stays forced where the next word would not fit" {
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
test "hyphenation and breaks without a space are soft" {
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
test "alignment comes from where the lines are" {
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
test "a paragraph that starts with an inline box wraps in its column" {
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
test "a ragged line that reaches the column's end is not justified" {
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
test "first-line and hanging indents" {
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
test "paragraphs of a block share a box and headings have their own" {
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
test "runs carry the face, size, colour and language" {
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
test "tracking becomes character spacing, and kerning is not tracking" {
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
test "decorations become run properties" {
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
test "subscripts and superscripts keep the size of the text around them" {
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
test "text in a block uses the block's width; a box that hugs does not wrap" {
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
test "turned and scaled text" {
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
test "right-to-left paragraphs" {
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
      #|    "abc def ghi jkl mno pqr stu vwx yz abc def ghi jkl mno pqr stu" Libertinus Serif 11 #000000 he
      #|
    ),
  )
}

///|
test "equations are PowerPoint's: inline in their paragraph, display ones centred" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|Inline $x^2 + a/b$ math.
        #|$ sum_(i=1)^n i = (n(n+1))/2 $
      ),
    ),
    content=(
      #|box 10,6.72 180x52.14
      #|  par left spacing 14.39 as 109%
      #|    "Inline " Libertinus Serif 11 #000000 en
      #|    inline "𝑥² + 𝑎/𝑏" NewComputerModernMath 11 #000000 en
      #|    " math." Libertinus Serif 11 #000000 en
      #|  par center spacing 29.75 as 100% before 8
      #|    display "∑ᵢ₌₁ⁿ 𝑖 = (𝑛(𝑛+1))/2" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "a slide's title is its topmost heading or the text of its hidden heading" {
  // Touying hides the slide's heading and draws its title in the header:
  // the header's box with the heading's text is the title. A heading
  // below other text is not a title.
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
      #|
    ),
  )
}

///|
test "a hidden heading's title matches whatever its quotes, case or number" {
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
test "list items get PowerPoint's bullets and numbers" {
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
test "a label without a paragraph in its list's box stays text" {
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
      #|  par left spacing 14 indent -13.03 no-marker
      #|    "1." Libertinus Serif 11 #000000 en
      #|box 10,23.39 200x14
      #|  par left spacing 14 margin 72.23 no-marker
      #|    "Figure 1: A box" Libertinus Serif 11 #000000 en
      #|box 10,37.78 200x28
      #|  par left spacing 14 indent -13.03 no-marker
      #|    "2." Libertinus Serif 11 #000000 en
      #|  par left spacing 14 indent -13.03 no-marker
      #|    "3." Libertinus Serif 11 #000000 en
      #|box 10,52.16 200x28
      #|  par left spacing 14 margin 22.4 indent -9.36 level 1 bullet "•"
      #|    "Nested first" Libertinus Serif 11 #000000 en
      #|  par left spacing 14 indent -13.03 no-marker
      #|    "4." Libertinus Serif 11 #000000 en
      #|cell 0,0: box 28.03,71.55 17.83x14
      #|  par left spacing 14 no-marker
      #|    "Cell" Libertinus Serif 11 #000000 en
      #|box 10,92.81 200x14
      #|  par left spacing 14 indent -13.03 no-marker
      #|    "5." Libertinus Serif 11 #000000 en
      #|box 10,92.81 200x28.93
      #|  par center spacing 14.66 as 100% margin 12.42 no-marker
      #|    display "𝑥²" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14 before 1 margin 13.03 indent -13.03 number ArabicPeriod from 6
      #|    "Last" Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
test "labels that PowerPoint numbers differently stay text" {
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
test "a term starts its description's first line" {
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
test "table cells, headers and footers get boxes of their own" {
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
test "a page of another size is scaled and centred on the slide" {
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
test "gradient and stroked text degrade with a warning" {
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
test "a line ending in punctuation stays centred" {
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
test "page margins need not be round numbers and margins are never negative" {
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
test "text in grid cells keeps to its cell" {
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
test "a cell inlined into its row keeps to its lines, not the row's width" {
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
test "stacked pieces of an equation read in a line" {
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
      #|box 10,8.04 180x50.07
      #|  par left spacing 14.39 as 109%
      #|    "A half is " Libertinus Serif 11 #000000 en
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " of it." Libertinus Serif 11 #000000 en
      #|  par left spacing 14.39 as 109% before 5
      #|    "Sum " Libertinus Serif 11 #000000 en
      #|    inline "∑ᵢ₌₁ⁿ 𝑥" NewComputerModernMath 11 #000000 en
      #|    " here." Libertinus Serif 11 #000000 en
      #|box 10,63.31 36.57x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "(𝑎+𝑏)/𝑐 + 𝑥" NewComputerModernMath 11 #000000 en
      #|box 10,84.03 39.6x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑥ᵢ² + √𝑦" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "an inline box's inset is no space, and a gap's space is plain and as wide as Typst's" {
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
test "a gap that starts a line is a no-break space as wide as it, a right-to-left word none" {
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
test "inline equations and quotes continue the text around them" {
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
test "runs against the paragraph's direction keep their reading order" {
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
      #|    "Hello" Libertinus Serif 11 #000000 he bold
      #|    " World סוף" Libertinus Serif 11 #000000 he
      #|
    ),
  )
}

///|
test "parts of a line set apart get boxes of their own" {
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
test "text in a block or cell keeps inside its inset" {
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
test "CJK text keeps to its block, breaking between ideographs" {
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
test "loose text far apart is not one paragraph" {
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
test "a word wider than its block widens the box, which keeps its lines" {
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
test "raised and lowered text stays on its line" {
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
      #|
    ),
  )
}

///|
test "a hyphen repeated at the start of a line is dropped" {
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
test "a justified paragraph with a forced break stays justified" {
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
test "empty lines between forced breaks are kept" {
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
test "turned text in a line is a box of its own, and the line keeps its place" {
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
test "scripts take the size of the text next to them" {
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
test "formatting across paragraphs" {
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
test "a heading's number keeps its space; an outline's dots are not spaced" {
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
test "a centred heading spans its column and wraps" {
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
test "a title slide whose lines are all centred" {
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
test "a wide leading is not taken for empty lines" {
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
test "an inline equation that layout breaks stays in order" {
  inspect(
    boxes(
      (
        #|#set page(width: 200pt, height: 150pt, margin: 10pt)
        #|#set par(first-line-indent: (amount: 1em, all: true))
        #|Some words before $a + b + c + d + e + f + g = h$ after.
      ),
    ),
    content=(
      #|box 10,6.52 180x29.32
      #|  par left spacing 14.66 as 111.06% indent 11
      #|    "Some words before " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 + 𝑏 + 𝑐 + 𝑑 + 𝑒 + 𝑓 + 𝑔 = ℎ" NewComputerModernMath 11 #000000 en
      #|    " after." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
test "paragraphs laid out far apart get their own boxes" {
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
test "a right-to-left paragraph that starts with code" {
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
test "a justified paragraph with a hanging indent" {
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
test "margins of different widths keep the line breaks" {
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
test "hyphenated left-aligned text wraps at its soft hyphens" {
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
test "a link inside a link is the inner one's, and the rest the outer one's" {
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
test "a box whose text is all one link is clicked as a whole, and links to its own slide are dropped" {
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#place(bottom + right, link("https://typst.app")[The Typst site])
        #|Text with a footnote.#footnote[A note.] See @fig.
        #|#figure(rect(width: 10pt, height: 10pt), caption: [A square]) <fig>
      ),
    ),
    content=(
      #|box 216.27,146.35 63.73x14 nowrap link https://typst.app
      #|  par left spacing 14
      #|    "The Typst site" Libertinus Serif 11 #000000 en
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
test "links are on their runs, and point to URLs or slides" {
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
test "a display equation's number stays text beside it" {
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
      #|  par center spacing 14.66 as 100% before 8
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
test "a display equation rebuilt at one call site keeps its number apart" {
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
      #|box 14.29,8.35 191.43x27.25
      #|  par center spacing 27.25 as 100%
      #|    display "(a¦(1/2))" NewComputerModernMath 11 #000000 en
      #|box 195.94,13.26 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "an inline fraction has its text's size; tall delimiters keep a display equation centred" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 160pt, margin: 10pt)
        #|Half is $1/2$ here.
        #|$ x = vec(a, b, c) $
      ),
    ),
    content=(
      #|box 10,6.72 200x65.03
      #|  par left spacing 14.39 as 109%
      #|    "Half is " Libertinus Serif 11 #000000 en
      #|    inline "1/2" NewComputerModernMath 11 #000000 en
      #|    " here." Libertinus Serif 11 #000000 en
      #|  par center spacing 42.64 as 100% before 8
      #|    display "𝑥 = (𝑎; 𝑏; 𝑐)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "a code block is monospace text in its block, a paragraph per line" {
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
test "a line of code that Typst wrapped wraps in PowerPoint too" {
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
test "a rebuilt equation's number of several pieces stays apart" {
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
      #|box 14.29,8.35 191.43x21.92
      #|  par center spacing 21.92 as 100%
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
test "the number of an equation of several lines has a box of its own" {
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
      #|box 10,8.35 200x38.87
      #|  par center spacing 38.87 as 100%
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
test "a rebuilt equation's number of several runs stays apart" {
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
      #|box 14.29,8.35 191.43x21.92
      #|  par center spacing 21.92 as 100%
      #|    display "(a¦b)" NewComputerModernMath 11 #000000 en
      #|box 182.94,11.61 27.06x15 nowrap
      #|  par left spacing 15
      #|    "Eq. α" NewComputerModernMath 11 #000000 en
      #|box 14.29,41.82 191.43x21.92
      #|  par center spacing 21.92 as 100%
      #|    display "(c¦d)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "numbers on the left, right to left, or as equations stay apart" {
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
      #|box 19.05,8.35 181.9x21.92
      #|  par center spacing 21.92 as 100%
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
      #|box 19.05,62.78 181.9x21.8
      #|  par center spacing 21.8 as 100% rtl
      #|    display "(e¦f)" NewComputerModernMath 11 #000000 ar
      #|box 195.94,66.03 14.06x15 nowrap
      #|  par right spacing 15 rtl
      #|    "(3)" NewComputerModernMath 11 #000000 ar
      #|
    ),
  )
}

///|
test "the number of an equation that stays text has a box of its own" {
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
      #|box 14.29,7.51 191.43x12.93
      #|  par center spacing 14.66 as 100%
      #|    "𝑎" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -1.21
      #|    "+" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -1.21
      #|    "b" NewComputerModernMath 11 #000000 en
      #|box 195.94,6.51 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 14.29,33.28 191.43x19.86
      #|  par center spacing 19.86 as 100%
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
test "what a show rule or context makes in an equation is not its number" {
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
      #|box 19.05,7.51 181.9x12.93
      #|  par center spacing 14.66 as 100%
      #|    "𝑎" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "y" NewComputerModernMath 11 #000000 en
      #|box 195.94,6.51 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 19.05,30.6 181.9x12.93
      #|  par center spacing 14.66 as 100%
      #|    "a" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "b" NewComputerModernMath 11 #000000 en
      #|box 195.94,29.6 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(2)" NewComputerModernMath 11 #000000 en
      #|box 19.05,55.57 181.9x19.85
      #|  par center spacing 19.85 as 100%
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
test "an equation's number is what layout marks as its number" {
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
      #|box 26.19,4.86 167.62x94.65
      #|  par center spacing 14.66 as 100%
      #|    "𝑎" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.6
      #|    "y" NewComputerModernMath 11 #000000 en
      #|  par center spacing 14.66 as 100% before 10
      #|    "a" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "=" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 0
      #|    "b" NewComputerModernMath 11 #000000 en
      #|  par center spacing 19.85 as 100% before 12
      #|    display "a ; b" NewComputerModernMath 11 #000000 en
      #|  par center spacing 14.66 as 100% before 14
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
test "an equation's number needs no span of its own" {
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
      #|box 26.19,117.51 167.62x21.92
      #|  par center spacing 21.92 as 100%
      #|    display "(a¦b)" NewComputerModernMath 11 #000000 en
      #|box 204.5,120.77 5.5x15 nowrap
      #|  par left spacing 15
      #|    "6" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "a breakable equation has a number in each region" {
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
      #|box 10,38.35 200x33.67
      #|  par left spacing 33.67 as 100% indent 45.09
      #|    display "𝑎; 𝑏; 𝑐" NewComputerModernMath 11 #000000 en
      #|box 91.94,48.77 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|box 10,8.35 200x21.54
      #|  par center spacing 21.54 as 100% margin 104
      #|    display "𝑑; 𝑒" NewComputerModernMath 11 #000000 en
      #|box 195.94,12.7 14.06x15 nowrap
      #|  par left spacing 15
      #|    "(1)" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "hidden pieces of a one-line equation are on its line" {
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
      #|box 10,6.72 200x14.59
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
test "spacing at an equation's ends is the equation's" {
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
      #|box 10,6.72 200x76.83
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
      #|  par left spacing 14.66 as 111.08% before 6
      #|    inline " 𝑥" NewComputerModernMath 11 #000000 en
      #|    "B" Libertinus Serif 11 #000000 en
      #|  par left spacing 14.39 as 109% before 7
      #|    "A " Libertinus Serif 11 #000000 en
      #|    inline "𝑥 =  " NewComputerModernMath 11 #000000 en
      #|    "B " Libertinus Serif 11 #000000 en
      #|    inline "𝑎 +   " NewComputerModernMath 11 #000000 en
      #|    "foo " Libertinus Serif 11 #000000 en
      #|    inline "𝑦 =   " NewComputerModernMath 11 #000000 en
      #|    "C A" Libertinus Serif 11 #000000 en
      #|    inline "𝑥 =  " NewComputerModernMath 11 #000000 en
      #|    "B" Libertinus Serif 11 #000000 en
      #|box 10,86.35 18.49x20.75 nowrap
      #|  par left spacing 10.26 as 111.08%
      #|    inline " (1/2)/3" NewComputerModernMath 7.7 #000000 en
      #|
    ),
  )
}

///|
test "each region's part of a broken equation is an equation of its own" {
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
        #|$ a \ b \ #underline[$c \ d$] \ e $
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
      #|box 11.61,9.7 232.26x39.1
      #|  par left spacing 14.09 as 100% margin 52.82 indent -0.45
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en underline
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(1)" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,9.7 232.26x25.01
      #|  par center spacing 14.09 as 100% margin 120.77
      #|    "𝑑" NewComputerModernMath 12.77 #000000 en underline
      #|    <br>
      #|    "𝑒" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,14.52 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(1)" NewComputerModernMath 12.77 #000000 en
      #|slide 2
      #|box 11.61,5.26 232.26x15.4
      #|  par left spacing 17.03 as 100% indent 52.36
      #|    display "𝑎" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(2)" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,8.48 232.26x15.4
      #|  par center spacing 17.03 as 100% margin 120.77
      #|    display "𝑑" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,7.48 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(2)" NewComputerModernMath 12.77 #000000 en
      #|slide 3
      #|box 11.61,9.7 232.26x39.1
      #|  par left spacing 14.09 as 100% margin 52.82 indent -0.45
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(3)" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,8.34 232.26x15.4
      #|  par center spacing 17.03 as 100% margin 120.77
      #|    "d" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,7.34 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(3)" NewComputerModernMath 12.77 #000000 en
      #|slide 4
      #|box 11.61,9.7 232.26x42.99
      #|  par left spacing 42.99 as 100% indent 39.81
      #|    display "𝑥 + 𝑎; 1/2" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,38.62 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(4)" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,9.7 232.26x27.83
      #|  par center spacing 27.83 as 100% margin 120.77
      #|    display "2/1" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,15.77 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(4)" NewComputerModernMath 12.77 #000000 en
      #|slide 5
      #|slide 6
      #|box 11.61,8.93 111.48x37.06 heading
      #|  par center spacing 37.06 as 100%
      #|    display "𝑝; 𝑞" NewComputerModernMath 17.88 #000000 en
      #|box 100.24,16.91 22.86x24 nowrap
      #|  par left spacing 24
      #|    "(5)" NewComputerModernMath 17.88 #000000 en
      #|box 132.39,8.93 111.48x30.51 heading
      #|  par center spacing 30.51 as 100%
      #|    display "𝑟; 𝑠" NewComputerModernMath 17.88 #000000 en
      #|box 221.02,13.63 22.86x24 nowrap
      #|  par left spacing 24
      #|    "(5)" NewComputerModernMath 17.88 #000000 en
      #|slide 7
      #|box 11.61,9.7 232.26x39.1
      #|  par left spacing 39.1 as 100% indent 52.36
      #|    display "𝑎; 𝑏; 𝑐" NewComputerModernMath 12.77 #000000 en
      #|box 106.77,21.57 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(6)" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,8.48 232.26x15.4
      #|  par center spacing 17.03 as 100% margin 120.77
      #|    display "𝑑" NewComputerModernMath 12.77 #000000 en
      #|box 227.55,7.48 16.33x17 nowrap
      #|  par left spacing 17
      #|    "(6)" NewComputerModernMath 12.77 #000000 en
      #|slide 8
      #|box 11.61,9.7 232.26x25.01
      #|  par center spacing 25.01 as 100% margin 120.77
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
test "a hidden piece of an equation of several rows is on the row it spans" {
  inspect(
    boxes(
      (
        #|#set page(width: 220pt, height: 120pt, margin: 10pt)
        #|$ a \ b + #hide[$(1000000)/2$] $
      ),
    ),
    content=(
      #|box 14.29,8.35 191.43x29.47
      #|  par center spacing 22.04 as 100%
      #|    display "𝑎; 𝑏 +" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "the number of an equation that shows nothing has a box of its own" {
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
test "the number of an equation in a heading has a box of its own" {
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
      #|box 10,-2.94 200x60.98 heading [title]
      #|  par left spacing 30.49 as 164.99% margin 82.25 indent -82.25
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
test "the number of an equation in a grid cell hugs it" {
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
test "hidden pieces of an equation take their room" {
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
      #|box 10,8.11 200x91.56
      #|  par center spacing 14.66 as 100%
      #|    display "+ 𝑐²" NewComputerModernMath 11 #000000 en
      #|  par center spacing 14.66 as 100% before 10
      #|    display "𝑎 = 𝑏" NewComputerModernMath 11 #000000 en
      #|  par left spacing 14.39 as 109% before 8
      #|    "A" Libertinus Serif 11 #000000 en
      #|    inline "𝑥" NewComputerModernMath 11 #000000 en
      #|    "B" Libertinus Serif 11 #000000 en
      #|  par center spacing 24.31 as 100% before 8
      #|    display "𝑎 = 𝑏; 𝑐 = 𝑑" NewComputerModernMath 11 #000000 en
      #|
    ),
  )
}

///|
test "a part's rows are layout's, by where their text comes from" {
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
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 2
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 3
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 4
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 5
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 6
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 7
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 8
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 9
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 10
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 11
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 12
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 13
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 14
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 15
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 16
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "2/1" NewComputerModernMath 18 #000000 en
      #|slide 17
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "(𝑎" NewComputerModernMath 18 #000000 en
      #|slide 18
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "𝑏)" NewComputerModernMath 18 #000000 en
      #|slide 19
      #|box 8.57,13.66 342.86x39.26
      #|  par center spacing 39.26 as 100%
      #|    "sin/cos" NewComputerModernMath 18 #000000 en
      #|slide 20
      #|box 8.57,13.66 342.86x35.5
      #|  par center spacing 35.5 as 100%
      #|    "cos/sin" NewComputerModernMath 18 #000000 en
      #|slide 21
      #|box 8.57,12.83 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "(" NewComputerModernMath 18 #000000 en
      #|slide 22
      #|box 8.57,13.48 342.86x32.8
      #|  par center spacing 25.36 as 100% margin 7.19
      #|    "‘" NewComputerModernMath 18 #000000 en
      #|    <br>
      #|    "′" NewComputerModernMath 18 #000000 en
      #|slide 23
      #|box 8.57,7.32 342.86x21.8
      #|  par center spacing 23.99 as 100%
      #|    "𝑎" NewComputerModernMath 18 #000000 en
      #|slide 24
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
      #|    "1/2" NewComputerModernMath 18 #000000 en
      #|slide 25
      #|box 8.57,13.66 342.86x39.22
      #|  par center spacing 39.22 as 100%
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
test "what an equation cannot show is told, wherever it is" {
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
      #|box 9.52,8.35 200.95x45.41
      #|  par center spacing 21.48 as 100%
      #|    "ad" NewComputerModernMath 11 #000000 en
      #|  par center spacing 14.66 as 100% before 11
      #|    display "𝑎" NewComputerModernMath 11 #000000 en
      #|box 192.88,39.42 17.12x15 nowrap
      #|  par left spacing 15
      #|    "(1" NewComputerModernMath 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking -0.59
      #|    ")" NewComputerModernMath 11 #000000 en
      #|slide 2
      #|box 10,5.48 17.58x10.26 nowrap
      #|  par left spacing 10.26 as 111.08%
      #|    inline " 1/2" NewComputerModernMath 7.7 #000000 en
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
test "a part that draws only what PowerPoint cannot hold is told" {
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
      #|box 11.61,9.7 232.26x39.1
      #|  par left spacing 39.1 as 100% indent 52.36
      #|    display "𝑎; 𝑏; 𝑐" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,33.36 232.26x15.4
      #|  par center spacing 17.03 as 100% margin 120.77
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|slide 2
      #|box 11.61,9.7 232.26x42.18
      #|  par left spacing 14.09 as 100% margin 52.27 indent 0.65
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    inline "𝑑" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,9.7 232.26x43.24
      #|  par center spacing 15.01 as 100% margin 120.77
      #|    "A-" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "B+" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑐" NewComputerModernMath 12.77 #000000 en
      #|slide 3
      #|box 11.61,8.34 232.26x15.4
      #|  par left spacing 17.03 as 100% indent 52.19
      #|    "d" NewComputerModernMath 12.77 #000000 en
      #|slide 4
      #|box 11.61,8.93 232.26x37.06 heading
      #|  par left spacing 23 as 100%
      #|    "𝑝" NewComputerModernMath 17.88 #000000 en
      #|    <br>
      #|    "𝑞" NewComputerModernMath 17.88 #000000 en
      #|box 11.61,8.93 232.26x34.82 heading
      #|  par center spacing 24.04 as 100% margin 18.55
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
test "what draws nothing tells nothing" {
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
      #|box 11.61,34.03 232.26x25.01
      #|  par left spacing 17.31 as 100% margin 52.91 indent -0.55
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,9.7 232.26x24.87
      #|  par center spacing 17.17 as 100% margin 120.77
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
test "an equation drawn as what it does not read is told" {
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
test "an inline equation's spacing is its own on any line, in any direction" {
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
      #|    inline "𝑥 =   " NewComputerModernMath 11 #000000 he
      #|    "ב" Libertinus Serif 11 #000000 he
      #|box 10,27.23 16.82x18.07 nowrap
      #|  par left spacing 14.66 as 111.08%
      #|    inline "𝑎 +  (1/2)/3" NewComputerModernMath 11 #000000 en
      #|slide 2
      #|box 10,6.86 41.29x43.17
      #|  par left spacing 14.39 as 109.02%
      #|    "A" Libertinus Serif 11 #000000 en
      #|    " " NewComputerModernMath 11 #000000 en tracking 1.35
      #|    inline "𝑎 +" NewComputerModernMath 11 #000000 en
      #|    <br>
      #|    " foo" Libertinus Serif 11 #000000 en
      #|slide 3
      #|box 10,6.52 9.04x14.66 nowrap
      #|  par left spacing 14.66 as 111.08%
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
test "what a wrapped piece cannot show is in its row" {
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
      #|box 11.61,9.7 232.26x46.09
      #|  par left spacing 38.39 as 100% margin 52.91 indent -0.55
      #|    "𝑎" NewComputerModernMath 12.77 #000000 en
      #|    <br>
      #|    "𝑏" NewComputerModernMath 12.77 #000000 en
      #|box 11.61,9.7 232.26x25.01
      #|  par center spacing 25.01 as 100% margin 120.77
      #|    display "𝑐; 𝑑" NewComputerModernMath 12.77 #000000 en
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|warning: PowerPoint's equations cannot hold `box` (the equation is text)
      #|
    ),
  )
}

///|
test "marks that Typst gives items of their own are written once" {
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
      #|    "ָ" Libertinus Serif 11 #ff4136 he
      #|    "ב" Libertinus Serif 11 #000000 he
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
fn gathered(markup : String) -> Array[Array[Item]] raise {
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
    entries: [],
    open: None,
    side: None,
    drawn_over: false,
    last_par: None,
    equations: [],
    drawings: [],
    rules: [],
    rooms: [],
    rows: equation_rows(pages),
    label: None,
  }
  let ctx = {
    deco: Decorations::none(),
    underline: false,
    strike: false,
    highlight: None,
    script: 0,
    equation: 0,
    display: false,
    row: -1,
    number: false,
    cell: None,
    code: false,
    backdrop: false,
    artifact: false,
    list: None,
    label: false,
    link: None,
    repeat: None,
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
test "an item that keeps only its room sits on its text's baseline" {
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
test "an accent with no text of its own keeps its ink in an equation" {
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
      #|box 14.29,7.23 171.43x61.24
      #|box 14.29,5.8 171.43x55.05
    ),
  )
}

///|
test "text with raised accents of their own stays together" {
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
      #|box 10,117.76 280x115.56
      #|  par center spacing 26.16 as 100%
      #|    display "(p ̂)₁" Libertinus Serif 20 #000000 en
      #|  par center spacing 61.24 as 100% before 30
      #|    display "p̂x/𝑛" Libertinus Serif 28 #000000 en
      #|
    ),
  )
}

///|
test "pointed text keeps its order, its superscripts and its letters' font" {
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
test "an outline's dots keep Typst's pitch, and its entries their indent" {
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
test "only a repeat's copies take its room, after each copy" {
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
      #|    ". 3" Libertinus Serif 11 #000000 he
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
test "a repeat's copies keep their pitch whatever they hold" {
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
test "a short leader in a card stays where it is" {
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
      #|box 10,42.15 220x41.42 nowrap
      #|  par left spacing 20.71 as 156.89% margin 20 indent -20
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
test "leaders keep their pitch: short tracked copies, narrow gaps, shapes" {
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
test "a break PowerPoint is given keeps its hyphens" {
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
test "a leader's room goes where nothing else takes it" {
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
      #|    "2" Libertinus Serif 11 #000000 ar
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
test "a leader beside an image, in a card or with an equation that breaks" {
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
      #|box 10,71.88 142.75x73.3 link page 2
      #|  par left spacing 14.66 as 111.06%
      #|    "Boundary conditions for the recurrence " Libertinus Serif 11 #000000 en
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃" NewComputerModernMath 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en
      #|    "................" Libertinus Serif 11 #000000 en tracking 1.89
      #|    ". ⁠2" Libertinus Serif 11 #000000 en
      #|  par left spacing 14.66 as 111.06%
      #|    "Recurrence " Libertinus Serif 11 #000000 en
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃ + 𝑎ₙ₋₄" NewComputerModernMath 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en
      #|    "........" Libertinus Serif 11 #000000 en tracking 1.75
      #|    ". ⁠2" Libertinus Serif 11 #000000 en
      #|slide 2
      #|box 10,4.53 216.33x61.59 heading [title]
      #|  par left spacing 20.53 as 111.09%
      #|    "Boundary conditions for the recurrence " Libertinus Serif 15.4 #000000 en bold
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃" NewComputerModernMath 15.4 #000000 en
      #|box 10,75.91 240x41.06 heading
      #|  par left spacing 20.53 as 111.09%
      #|    "Recurrence " Libertinus Serif 15.4 #000000 en bold
      #|    inline "𝑎ₙ = 𝑎ₙ₋₁ + 𝑎ₙ₋₂ + 𝑎ₙ₋₃ + 𝑎ₙ₋₄" NewComputerModernMath 15.4 #000000 en
      #|
    ),
  )
}

///|
test "a leader of pointed letters keeps its pitch" {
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
