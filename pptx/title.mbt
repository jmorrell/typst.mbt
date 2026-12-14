// Slide titles (plan §3.3): the text box that is a slide's title becomes
// the title placeholder of its layout, so PowerPoint's outline, slide
// sorter and accessibility tools see the slide's title.
//
// - The document's title (`title()`) becomes a title slide's title.
// - Otherwise a slide's title is its topmost heading, if no other text of
//   the slide is above it.
// - Touying hides the slide's real heading (`place(hide(heading))`) and
//   draws the title as plain text in the page's header. The hidden headings
//   still have their tags: the box whose text is a hidden heading's, the
//   last one first, perhaps after its number, is the title, wherever it is.

///|
/// The layouts of the slides.
#derive(Eq)
priv enum LayoutPlan {
  Blank
  /// A slide with a title.
  TitleOnly
  /// A title slide: its title is the document's.
  TitleSlide
}

///|
/// Make a page's title box the slide's title placeholder, and give the
/// slide the layout that has it. `hidden` are the texts of the page's
/// hidden headings (`hidden_headings`). Also the hidden heading that the
/// title shows, if it shows one.
fn plan_title(
  hidden : Array[String],
  boxes : Array[TextBoxPlan],
) -> (LayoutPlan, String?) {
  let shown = shown_heading(hidden, boxes)
  let title = if shown is Some((k, _)) {
    Some((k, Title))
  } else if boxes.search_by(box => box.role == DocTitle && box.titles())
    is Some(k) {
    Some((k, CenterTitle))
  } else {
    top_heading(boxes).map(k => (k, Title))
  }
  let layout = match title {
    Some((k, placeholder)) => {
      boxes[k] = boxes[k].as_title(placeholder)
      match placeholder {
        Title => TitleOnly
        CenterTitle => TitleSlide
      }
    }
    None => Blank
  }
  (layout, shown.map(found => found.1))
}

///|
/// The box as a slide's title placeholder. LibreOffice wraps the text of a
/// placeholder at its width even where the box says not to, so a box of
/// one paragraph of Typst (in parts or not) that hugs its text gets 1em
/// more on the side its lines would grow to: a title box made by hand is
/// wider than its text anyway.
fn TextBoxPlan::as_title(
  self : TextBoxPlan,
  placeholder : Placeholder,
) -> TextBoxPlan {
  let box = { ..self, placeholder: Some(placeholder), }
  guard !self.wrap && self.one_paragraph() && self.paragraphs is [par, ..] else {
    return box
  }
  let more = emu(self.em())
  match (par.align, par.rtl) {
    (Left, _) | (Justify, false) => { ..box, w: box.w + more, }
    (Right, _) | (Justify, true) => { ..box, x: box.x - more, w: box.w + more, }
    (Center, _) => { ..box, x: box.x - more / 2L, w: box.w + more, }
  }
}

///|
/// The size of the box's largest text, in points.
fn TextBoxPlan::em(self : TextBoxPlan) -> Double {
  self.paragraphs.fold(init=0.0, (m, par) => {
    par.pieces.fold(init=m, (m, piece) => {
      match piece {
        Run(_, style) | LineBreak(style) | Math(_, style) =>
          @cmp.maximum(m, style.size)
      }
    })
  })
}

///|
/// Whether a box can be a title: one paragraph, not turned and not page
/// furniture.
fn TextBoxPlan::titles(self : TextBoxPlan) -> Bool {
  self.one_paragraph() && !self.artifact
}

///|
/// One paragraph of Typst, not turned and not in a table's cell: a
/// heading in a cell heads the cell, not the slide.
fn TextBoxPlan::one_paragraph(self : TextBoxPlan) -> Bool {
  // The parts of one paragraph of Typst are one (`parted`).
  self.paragraphs.iter().filter(par => !par.continues).count() == 1 &&
  self.rotation == 0.0 &&
  self.cell is None
}

///|
/// The topmost heading box, if no other text is above it or beside it (a
/// heading of a column).
fn top_heading(boxes : Array[TextBoxPlan]) -> Int32? {
  let mut top : Int32? = None
  for k, box in boxes {
    guard box.role == Heading && box.titles() else { continue }
    match top {
      Some(t) if boxes[t].text_top <= box.text_top => ()
      _ => top = Some(k)
    }
  }
  guard top is Some(t) else { return None }
  // Text above the title or beside it starts above where the title's
  // text ends, its last baseline (a heading's lines beside the title's).
  // Where text is, not its box: PowerPoint's line spacing may set a box's
  // top well above its text (`set_lines`, a large pitch).
  let title = boxes[t]
  let above = boxes
    .iter()
    .any(box => {
      !physical_equal(box, title) &&
      !box.artifact &&
      !box.number &&
      box.text_top < title.text_bottom
    })
  if above {
    None
  } else {
    top
  }
}

///|
/// The box that shows a hidden heading's text, and the heading: touying's
/// slide title. The page's last hidden heading is the slide's, and those
/// before it are its section's. The box may number the heading.
fn shown_heading(
  headings : Array[String],
  boxes : Array[TextBoxPlan],
) -> (Int32, String)? {
  for heading in headings.rev_iter() {
    let found = boxes.search_by(box => {
      box.one_paragraph() &&
      shows(
        squeezed(resolve_breaks(box.text(breaks="\u{1}"), heading)),
        heading,
      )
    })
    if found is Some(k) {
      return Some((k, heading))
    }
  }
  None
}

///|
/// Whether a box's text is a heading's text, perhaps after its number
/// ("1.2 Title").
fn shows(text : String, heading : String) -> Bool {
  guard text != heading else { return true }
  guard text.has_suffix(" " + heading) else { return false }
  let number = text.clamped_view(
    start=0,
    end=text.length() - heading.length() - 1,
  )
  number.iter().any(c => c is ('0'..<='9')) &&
  number.iter().all(c => c is ('0'..<='9' | '.' | '-' | ')' | '(' | ' '))
}

///|
/// A box's text with breaks (`\u{1}`) as the heading has them, each a
/// space or nothing: a line break in a heading's text is a space in its
/// plain text, but a stack's children run on (a title over a subtitle with
/// a break of its own). Read from the end, before the heading's number,
/// spaces as `squeezed` has them: breaks and spaces together (a no-break
/// space before a break) are one space, and those that end the text none.
fn resolve_breaks(text : String, heading : String) -> String {
  let chars : Array[Char] = text.iter().collect()
  let goal : Array[Char] = squeezed(heading).iter().collect()
  let blank = (c : Char) => {
    c is (' ' | '\t' | '\n' | '\u{A0}' | '\u{2028}' | '\u{1}')
  }
  let out = []
  let mut j = goal.length() - 1
  let mut i = chars.length() - 1
  while i >= 0 {
    let c = chars[i]
    if c is ('\u{AD}' | '\u{200B}') {
      out.push(c)
      i -= 1
    } else if blank(c) {
      // The run of spaces and breaks, with what squeezes away in it.
      let mut start = i
      while start > 0 &&
            (
              blank(chars[start - 1]) ||
              chars[start - 1] is ('\u{AD}' | '\u{200B}')
            ) {
        start -= 1
      }
      let given = chars[start:i + 1].iter().any(c => blank(c) && c != '\u{1}')
      let space = given || j < 0 || goal[j] == ' '
      if space {
        out.push(' ')
        if j >= 0 && goal[j] == ' ' {
          j -= 1
        } else if given && i < chars.length() - 1 {
          j = -1
        }
      }
      i = start - 1
    } else {
      out.push(c)
      if j >= 0 && goal[j] == c {
        j -= 1
      } else {
        j = -1
      }
      i -= 1
    }
  }
  out.rev_in_place()
  String::from_array(out)
}

///|
/// The texts of the headings in a block that draw nothing.
fn hidden_headings(block : Block, out : Array[String]) -> Unit {
  for child in block.children {
    guard child is Sub(sub) else { continue }
    if sub.kind is Heading &&
      !sub.has_leaves() &&
      sub.elem is Some(elem) &&
      @library.HeadingElem::of(elem) is Some(heading) {
      let text = plain(heading.body().plain_text())
      if text != "" {
        out.push(text)
      }
    }
    hidden_headings(sub, out)
  }
}

///|
/// The text of a box, as `plain` has it, with `breaks` for each line
/// break: a heading's plain text has a space for a given one (`\`) and
/// none between the paragraphs of a stack in it, which are also lines of
/// one paragraph in the box.
fn TextBoxPlan::text(self : TextBoxPlan, breaks~ : String = " ") -> String {
  let out = StringBuilder()
  for k, par in self.paragraphs {
    // Paragraphs a size parts are lines of one (`ParPlan::continues`).
    if k > 0 {
      out.write_string(if par.continues { breaks } else { " " })
    }
    for piece in par.pieces {
      match piece {
        Run(text, _) => out.write_string(text)
        LineBreak(_) => out.write_string(breaks)
        Math(equation, _) => out.write_string(linear(equation.formula))
      }
    }
  }
  plain(out.to_string())
}

///|
/// Text without its invisible characters, with each run of white space as
/// one space, in lower case and with straight quotes, for comparing what
/// two texts read: a heading's plain text has straight quotes where the
/// page shows curly ones, and a theme may show it in capitals.
fn plain(text : String) -> String {
  let folded = StringBuilder()
  for c in text.to_lower() {
    folded.write_char(
      match c {
        '\u{2018}' | '\u{2019}' | '\u{201A}' | '\u{201B}' => '\''
        '\u{201C}' | '\u{201D}' | '\u{201E}' | '\u{201F}' => '"'
        c => c
      },
    )
  }
  squeezed(folded.to_string())
}

///|
/// Text without its invisible characters and with each run of white space
/// as one space, without space at its ends.
fn squeezed(text : String) -> String {
  let out = StringBuilder()
  let mut space = false
  for c in text {
    match c {
      '\u{AD}' | '\u{200B}' => ()
      ' ' | '\t' | '\n' | '\u{A0}' | '\u{2028}' => space = true
      c => {
        if space && !out.is_empty() {
          out.write_char(' ')
        }
        space = false
        out.write_char(c)
      }
    }
  }
  out.to_string()
}
