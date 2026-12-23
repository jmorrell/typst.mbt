// Speaker notes, sections and subslides: the deck's slides with their
// shapes (numbered from 0), the clicks that show them, their notes, and
// the sections.

///|
/// Marks as touying and polylux write them: `mark(n, step: k)` on every
/// page of logical slide `n` (its subslide `k`, from 1, when given),
/// `note(text)` for a speaker note, and `upto(step, at, body)` for content
/// that a step shows from step `at` on and hides before, as `#pause` does.
let marks : String =
  #|#let mark(n, step: none) = [#metadata((t: "NewSlide")) <pdfpc>#metadata((t: "Idx", v: 0)) <pdfpc>#if step != none [#metadata((t: "Overlay", v: step - 1)) <pdfpc>]#metadata((t: "LogicalSlide", v: n)) <pdfpc>]
  #|#let note(text) = [#metadata((t: "Note", v: text)) <pdfpc>]
  #|#let upto(step, at, body) = if step >= at { body } else { hide(body) }
  #|#set page(width: 200pt, height: 120pt, margin: 10pt)

///|
async fn deck(markup : String, merge~ : Bool = false) -> String {
  let report = @doc.Document([@doc.Markup(marks + "\n" + markup)]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let document = report.unwrap()
  let warnings = Warnings::new()
  let plan = plan_deck(
    document.info(),
    walk(document),
    PptxOptions::new(merge_subslides=merge),
    warnings,
  )
  let out = StringBuilder()
  for i, slide in plan.slides {
    let pages = plan.slide_of_page
      .iter()
      .mapi((page, of) => (page, of))
      .filter(p => p.1 == i)
      .map(p => (p.0 + 1).to_string())
      .collect()
    out.write_string("slide \{i + 1} (pages \{pages.join(", ")})\n")
    for j, shape in slide.shapes {
      out.write_string("  #\{j} ")
      match shape {
        TextBox(text) => {
          out.write_string("text \{quoted(text)}")
          if text.placeholder is Some(_) {
            out.write_string(" [title]")
          }
        }
        Geom(geom) =>
          out.write_string(
            kind_text(geom.kind) +
            geom.text.map(seat => " " + quoted(seat.text)).unwrap_or(""),
          )
        Picture(_) => out.write_string("picture")
        Table(_) => out.write_string("table")
      }
      if shape.text() is Some(text) {
        out.write_string(link_text(text.link))
        for paragraph in text.paragraphs {
          for piece in paragraph.pieces {
            if piece is Run(_, { link: Some(link), .. }) {
              out.write_string(link_text(Some(link)))
              break
            }
          }
        }
      }
      out.write_string("\n")
    }
    for build in slide.builds {
      let paragraph = match build.paragraph {
        Some(p) => " paragraph \{p}"
        None => ""
      }
      out.write_string("  click \{build.click}: #\{build.shape}\{paragraph}\n")
    }
    for line in slide.notes {
      out.write_string("  note: \{repr(line)}\n")
    }
  }
  for section in plan.sections {
    out.write_string(
      "section \{repr(section.title)} at slide \{section.start + 1}\n",
    )
  }
  for warning in warnings.diagnostics() {
    out.write_string("warning: \{warning.message}\n")
  }
  out.to_string()
}

///|
async test "speaker notes are the slide's notes, a paragraph each line" {
  inspect(
    deck(
      (
        #|First. #note("Say hello.\n\n  Then  \nthe plan.\n\n")
        #|#note("Second note.")
        #|#pagebreak()
        #|Second.
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "First."
      #|  note: "Say hello."
      #|  note: ""
      #|  note: "  Then"
      #|  note: "the plan."
      #|  note: "Second note."
      #|slide 2 (pages 2)
      #|  #0 text "Second."
      #|
    ),
  )
}

///|
async test "other pdfpc metadata and metadata without the label are not notes" {
  inspect(
    deck(
      (
        #|#metadata((t: "Duration", v: 20)) <pdfpc>
        #|#metadata((t: "Note", v: "Unlabelled."))
        #|#metadata((t: "Note", v: [Content.])) <pdfpc>
        #|#metadata("Note") <pdfpc>
        #|Text.
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Text."
      #|
    ),
  )
}

///|
async test "headings above the slides' titles are sections" {
  inspect(
    deck(
      (
        #|Opening.
        #|#pagebreak()
        #|= Part one
        #|== First
        #|#pagebreak()
        #|== Second
        #|#pagebreak()
        #|#hide[= Part two]
        #|== Third
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Opening."
      #|slide 2 (pages 2)
      #|  #0 text "Part one" [title]
      #|  #1 text "First"
      #|slide 3 (pages 3)
      #|  #0 text "Second" [title]
      #|slide 4 (pages 4)
      #|  #0 text "Third" [title]
      #|section "Default Section" at slide 1
      #|section "Part one" at slide 2
      #|
    ),
  )
}

///|
async test "headings that title every slide are not sections" {
  // One level: every heading is a slide's title.
  inspect(
    deck(
      (
        #|= One
        #|#pagebreak()
        #|= Two
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "One" [title]
      #|slide 2 (pages 2)
      #|  #0 text "Two" [title]
      #|
    ),
  )
  // A subtitle under every title.
  inspect(
    deck(
      (
        #|= One
        #|== Sub
        #|#pagebreak()
        #|= Two
        #|== Sub
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "One" [title]
      #|  #1 text "Sub"
      #|slide 2 (pages 2)
      #|  #0 text "Two" [title]
      #|  #1 text "Sub"
      #|
    ),
  )
}

///|
/// A logical slide whose steps show a paragraph more each, then a slide of
/// its own.
let steps : String =
  #|#for step in (1, 2, 3) {
  #|  mark(1)
  #|  [= Plan]
  #|  [First.]
  #|  parbreak()
  #|  upto(step, 2)[Second.]
  #|  parbreak()
  #|  upto(step, 3)[Third. #note("Hidden, yet tagged.")]
  #|  note("Every step.")
  #|  pagebreak(weak: true)
  #|}
  #|#mark(2)
  #|Done.

///|
async test "subslides stay slides unless merging is asked for" {
  inspect(
    deck(steps),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Plan" [title]
      #|  #1 text "First."
      #|  note: "Hidden, yet tagged."
      #|  note: "Every step."
      #|slide 2 (pages 2)
      #|  #0 text "Plan" [title]
      #|  #1 text "First./Second."
      #|  note: "Hidden, yet tagged."
      #|  note: "Every step."
      #|slide 3 (pages 3)
      #|  #0 text "Plan" [title]
      #|  #1 text "First./Second./Third."
      #|  note: "Hidden, yet tagged."
      #|  note: "Every step."
      #|slide 4 (pages 4)
      #|  #0 text "Done."
      #|
    ),
  )
}

///|
async test "merged subslides show each step's paragraphs on a click" {
  inspect(
    deck(steps, merge=true),
    content=(
      #|slide 1 (pages 1, 2, 3)
      #|  #0 text "Plan" [title]
      #|  #1 text "First./Second./Third."
      #|  click 1: #1 paragraph 1
      #|  click 2: #1 paragraph 2
      #|  note: "Hidden, yet tagged."
      #|  note: "Every step."
      #|slide 2 (pages 4)
      #|  #0 text "Done."
      #|
    ),
  )
}

///|
async test "a shape that a step adds appears whole, with its text" {
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  [Top.]
        #|  upto(step, 2)[#rect(fill: red)[In a box. #parbreak() Two lines.]]
        #|  upto(step, 2)[#circle(radius: 5pt, fill: blue)]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1, 2)
      #|  #0 text "Top."
      #|  #1 rect "In a box./Two lines."
      #|  #2 ellipse
      #|  click 1: #1
      #|  click 1: #2
      #|
    ),
  )
}

///|
async test "steps that change, move or hide what was shown stay slides" {
  // `#alternatives`: the text changes.
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  if step == 1 [Red.] else [Blue.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Red."
      #|slide 2 (pages 2)
      #|  #0 text "Blue."
      #|
    ),
  )
  // A pause within a paragraph: PowerPoint shows whole paragraphs.
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  [First, ]
        #|  upto(step, 2)[then more.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "First,"
      #|slide 2 (pages 2)
      #|  #0 text "First, then more."
      #|
    ),
  )
  // `#only`: content that takes no room moves what is after it.
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  if step == 2 [Inserted.]
        #|  parbreak()
        #|  [Kept.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Kept."
      #|slide 2 (pages 2)
      #|  #0 text "Inserted./Kept."
      #|
    ),
  )
  // A cover that greys out what is to come.
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  [Now.]
        #|  parbreak()
        #|  if step == 1 { text(gray)[Next.] } else [Next.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Now./Next."
      #|slide 2 (pages 2)
      #|  #0 text "Now./Next."
      #|
    ),
  )
  // A shape that appears before its text does.
  inspect(
    deck(
      (
        #|#for step in (1, 2, 3) {
        #|  mark(1)
        #|  upto(step, 2)[#rect(fill: red)[#upto(step, 3)[Late.]]]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|slide 2 (pages 2)
      #|  #0 rect
      #|slide 3 (pages 3)
      #|  #0 rect "Late."
      #|
    ),
  )
}

///|
async test "links go to the slide that shows the page" {
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  link((page: 1, x: 0pt, y: 0pt))[Start.]
        #|  parbreak()
        #|  upto(step, 2)[Later.]
        #|  pagebreak(weak: true)
        #|}
        #|#mark(2)
        #|#link((page: 2, x: 0pt, y: 0pt))[Back.]
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1, 2)
      #|  #0 text "Start./Later."
      #|  click 1: #0 paragraph 1
      #|slide 2 (pages 3)
      #|  #0 text "Back." link page 2
      #|
    ),
  )
}

///|
async test "a display equation keeps its place as text appears under it" {
  // Alone, its box hugs it; with text under it, the box spans the column.
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  [$ x^2 = 4 $]
        #|  upto(step, 2)[So $x = 2$ or $x = -2$.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1, 2)
      #|  #0 text "$𝑥² = 4$/So $𝑥 = 2$ or $𝑥 = −2$."
      #|  click 1: #0 paragraph 1
      #|
    ),
  )
}

///|
async test "a slide's hidden title on its first subslide titles them all" {
  // Touying hides the slide's heading on its first subslide only, and
  // shows the title in the page's header.
  inspect(
    deck(
      (
        #|#set page(header: text(size: 16pt)[Plan])
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  if step == 1 { place(hide[= Plan]) }
        #|  [First.]
        #|  parbreak()
        #|  upto(step, 2)[Second.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1, 2)
      #|  #0 text "Plan" [title]
      #|  #1 text "First./Second."
      #|  click 1: #1 paragraph 1
      #|
    ),
  )
}

///|
async test "unmerged subslides each have the slide's title" {
  inspect(
    deck(
      (
        #|#set page(header: text(size: 16pt)[Plan])
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  if step == 1 { place(hide[= Plan]) }
        #|  [First.]
        #|  parbreak()
        #|  upto(step, 2)[Second.]
        #|  pagebreak(weak: true)
        #|}
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Plan" [title]
      #|  #1 text "First."
      #|slide 2 (pages 2)
      #|  #0 text "Plan" [title]
      #|  #1 text "First./Second."
      #|
    ),
  )
}

///|
async test "a slide counter that stays put does not merge slides" {
  // Touying freezes its counter on a focus slide and in an appendix: the
  // subslides start over on each slide.
  inspect(
    deck(
      (
        #|#mark(1, step: 1)
        #|First.
        #|#pagebreak()
        #|#mark(1, step: 1)
        #|First.
        #|
        #|Second.
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "First."
      #|slide 2 (pages 2)
      #|  #0 text "First./Second."
      #|
    ),
  )
}

///|
async test "a pause before a heading keeps the slide's title" {
  inspect(
    deck(
      (
        #|#set page(header: text(size: 16pt)[Plan])
        #|#for step in (1, 2, 3) {
        #|  mark(1, step: step)
        #|  if step == 1 { place(hide[== Plan]) }
        #|  [First.]
        #|  upto(step, 2)[=== Details]
        #|  upto(step, 3)[=== More]
        #|  pagebreak(weak: true)
        #|}
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Plan" [title]
      #|  #1 text "First."
      #|slide 2 (pages 2)
      #|  #0 text "Plan" [title]
      #|  #1 text "First."
      #|  #2 text "Details"
      #|slide 3 (pages 3)
      #|  #0 text "Plan" [title]
      #|  #1 text "First."
      #|  #2 text "Details"
      #|  #3 text "More"
      #|
    ),
  )
}

///|
async test "shapes that change their stacking do not merge" {
  inspect(
    deck(
      (
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  let blue = place(rect(width: 40pt, height: 40pt, fill: blue))
        #|  let red = place(dx: 10pt, dy: 10pt, rect(width: 20pt, height: 20pt, fill: red))
        #|  if step == 1 { blue; red } else { red; blue }
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 rect
      #|  #1 rect
      #|slide 2 (pages 2)
      #|  #0 rect
      #|  #1 rect
      #|
    ),
  )
}

///|
async test "a footnote on a slide with a pause merges" {
  // Touying restores counters on each subslide.
  inspect(
    deck(
      (
        #|#set page(height: 160pt)
        #|#for step in (1, 2) {
        #|  mark(1)
        #|  counter(footnote).update(0)
        #|  [First#footnote[A note.].]
        #|  parbreak()
        #|  upto(step, 2)[Second.]
        #|  pagebreak(weak: true)
        #|}
      ),
      merge=true,
    ),
    content=(
      #|slide 1 (pages 1, 2)
      #|  #0 text "First1./Second."
      #|  #1 line
      #|  #2 text "1A note."
      #|  click 1: #0 paragraph 1
      #|
    ),
  )
}

///|
async test "headings in page furniture start no section" {
  inspect(
    deck(
      (
        #|#mark(1)
        #|== Plan
        #|#pagebreak()
        #|#set page(header: [= Running head])
        #|#mark(2)
        #|== Next
        #|#pagebreak()
        #|#mark(3)
        #|== Last
      ),
    ),
    content=(
      #|slide 1 (pages 1)
      #|  #0 text "Plan" [title]
      #|slide 2 (pages 2)
      #|  #0 text "Running head"
      #|  #1 text "Next" [title]
      #|slide 3 (pages 3)
      #|  #0 text "Running head"
      #|  #1 text "Last" [title]
      #|
    ),
  )
}
