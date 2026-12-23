// Block-tree snapshots (plan §6.2): small documents and the tree the
// walker recovers from their frames and tags.

///|
async fn tree(markup : String) -> String {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let out = StringBuilder()
  for i, page in walk(report.unwrap()) {
    out.write_string("page \{i + 1}\n")
    dump(page.root, 1, out)
  }
  out.to_string()
}

///|
fn dump(
  block : Block,
  depth : Int32,
  out : StringBuilder,
  deco~ : Decorations = Decorations::none(),
) -> Unit {
  let deco = deco.within(block.kind)
  let text = StringBuilder()
  let flush = () => {
    let s = text.to_string()
    if s != "" {
      out.write_string("  ".repeat(depth) + "\"\{s}\"\n")
      text.reset()
    }
  }
  if !block.marks.is_empty() {
    out.write_string("  ".repeat(depth) + "<room \{block.marks.length()}>\n")
  }
  for i, child in block.children {
    match child {
      Sub(sub) => {
        flush()
        let more = if sub.continued { " (continued)" } else { "" }
        out.write_string("  ".repeat(depth) + kind_name(sub.kind) + more + "\n")
        dump(sub, depth + 1, out, deco~)
      }
      Leaf({ item: Text(item), .. }) => text.write_string(item.text)
      // Decorations become properties of the text.
      Leaf({ item: Shape(_, _), .. }) if deco.draws_at(block.children, i) => ()
      Leaf({ item: Shape(_, _), .. }) => {
        flush()
        out.write_string("  ".repeat(depth) + "<shape>\n")
      }
      Leaf({ item: Image(_, _, _), .. }) => {
        flush()
        out.write_string("  ".repeat(depth) + "<image>\n")
      }
      Leaf({ item: Link(_, _), .. }) => {
        flush()
        out.write_string("  ".repeat(depth) + "<link>\n")
      }
      Leaf(_) => ()
    }
  }
  flush()
}

///|
fn kind_name(kind : BlockKind) -> String {
  match kind {
    Root => "root"
    Detached(_) => "detached"
    Artifact(a) =>
      "artifact(" +
      (match a {
        Header => "header"
        Footer => "footer"
        Watermark => "watermark"
        Background => "background"
        PageNumber => "page-number"
        Repeat => "repeat"
        Other => "other"
      }) +
      ")"
    DocTitle => "title"
    Heading => "heading"
    Par => "par"
    List(Bullet) => "list"
    List(Numbered) => "enum"
    List(Terms) => "terms"
    List(Bibliography) => "bibliography"
    ItemLabel => "label"
    ItemBody => "body"
    TermLabel => "term"
    TermBody => "description"
    BibEntry => "bib-entry"
    Outline => "outline"
    OutlineEntry => "outline-entry"
    Figure => "figure"
    Caption => "caption"
    Image => "image"
    Equation(_) => "equation"
    Marked(EquationNumber) => "equation-number"
    Marked(EquationPart(first~, end~, rows~)) =>
      "equation-part \{first}..\{end} of \{rows}"
    Marked(EquationRow(row)) => "equation-row \{row}"
    Marked(Line(index, _, _, _, _)) => "line \{index}"
    Marked(Shift(shift)) => "shift \{shift.to_pt()}"
    Marked(EquationPiece(piece)) => "equation-piece \{piece}"
    Marked(Column(width)) => "column \{width.to_pt()}"
    Table => "table"
    TableCell(false) => "cell"
    TableCell(true) => "cell(repeated)"
    Grid => "grid"
    GridCell(false) => "grid-cell"
    GridCell(true) => "grid-cell(repeated)"
    Quote(_) => "quote"
    Code(true) => "raw-block"
    Code(false) => "raw"
    CodeLine => "raw-line"
    Footnote => "footnote"
    FootnoteEntry => "footnote-entry"
    Placed => "place"
    Inline(Underline) => "underline"
    Inline(Overline) => "overline"
    Inline(Strike) => "strike"
    Inline(Highlight) => "highlight"
    Inline(Sub) => "sub"
    Inline(Super) => "super"
    Inline(Link) => "link"
  }
}

///|
async test "headings and paragraphs" {
  inspect(
    tree(
      (
        #|= Intro
        #|Some *bold* text.
        #|
        #|Second paragraph.
      ),
    ),
    content=(
      #|page 1
      #|  heading
      #|    "Intro"
      #|  par
      #|    "Some bold text."
      #|  par
      #|    "Second paragraph."
      #|
    ),
  )
}

///|
async test "nested lists, enums and terms" {
  inspect(
    tree(
      (
        #|- One
        #|  - Inner
        #|- Two
        #|
        #|+ First
        #|+ Second
        #|
        #|/ Term: Description
      ),
    ),
    content=(
      #|page 1
      #|  list
      #|    label
      #|      "•"
      #|    body
      #|      par
      #|        "One"
      #|      list
      #|        label
      #|          "‣"
      #|        body
      #|          "Inner"
      #|    label
      #|      "•"
      #|    body
      #|      "Two"
      #|  enum
      #|    label
      #|      "1."
      #|    body
      #|      "First"
      #|    label
      #|      "2."
      #|    body
      #|      "Second"
      #|  terms
      #|    description
      #|      term
      #|        "Term"
      #|      artifact(other)
      #|      "Description"
      #|
    ),
  )
}

///|
async test "a table with a header and a span" {
  inspect(
    tree(
      (
        #|#table(
        #|  columns: 2,
        #|  table.header[A][B],
        #|  table.cell(colspan: 2)[Wide],
        #|  [c], [d],
        #|)
      ),
    ),
    content=(
      #|page 1
      #|  table
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell
      #|      "A"
      #|    cell
      #|      "B"
      #|    cell
      #|      "Wide"
      #|    cell
      #|      "c"
      #|    cell
      #|      "d"
      #|
    ),
  )
}

///|
async test "figures, images, equations and raw" {
  inspect(
    tree(
      (
        #|#figure(rect(width: 10pt), caption: [A box])
        #|Inline $x^2$ and display:
        #|$ a + b $
        #|```rust
        #|fn main() {}
        #|```
      ),
    ),
    content=(
      #|page 1
      #|  figure
      #|    <shape>
      #|    caption
      #|      "Figure 1: A box"
      #|  par
      #|    "Inline "
      #|    equation
      #|      equation-piece 0
      #|        <room 1>
      #|        "𝑥2"
      #|    " and display:"
      #|  equation
      #|    equation-row 0
      #|      "𝑎+𝑏"
      #|  raw-block
      #|    raw-line
      #|      "fn main() {}"
      #|
    ),
  )
}

///|
async test "an equation's number and hidden pieces are what layout marks" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, columns: 2)
        #|#set math.equation(numbering: n => [(#n#hide[!])])
        #|$ a + #hide[$b c$] $
        #|#show math.equation: set block(breakable: true)
        #|$ x \ #hide[$y \ w$] \ z $
      ),
    ),
    content=(
      #|page 1
      #|  equation
      #|    equation-row 0
      #|      "𝑎+"
      #|      artifact(other)
      #|        <room 2>
      #|    equation-number
      #|      "(1"
      #|      artifact(other)
      #|        <room 1>
      #|      ")"
      #|  equation
      #|    equation-part 0..2 of 4
      #|      equation-row 0
      #|        "𝑥"
      #|      equation-row 1
      #|        artifact(other)
      #|          <room 1>
      #|      equation-number
      #|        "(2"
      #|        artifact(other)
      #|          <room 1>
      #|        ")"
      #|    equation-part 2..4 of 4
      #|      equation-row 2
      #|        artifact(other) (continued)
      #|          <room 1>
      #|      equation-row 3
      #|        "𝑧"
      #|      equation-number
      #|        "(2"
      #|        artifact(other)
      #|          <room 1>
      #|        ")"
      #|
    ),
  )
}

///|
async test "a paragraph broken across pages continues on the next page" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, width: 80pt, margin: 5pt)
        #|- #lorem(12)
      ),
    ),
    content=(
      #|page 1
      #|  list
      #|    label
      #|      "•"
      #|    body
      #|      "Lorem ipsum dolor sit amet, "
      #|page 2
      #|  list (continued)
      #|    body (continued)
      #|      "consectetur adipiscing elit, sed do "
      #|page 3
      #|  list (continued)
      #|    body (continued)
      #|      "eiusmod tempor."
      #|
    ),
  )
}

///|
async test "footnotes and floats are detached where they are placed" {
  inspect(
    tree(
      (
        #|#set page(height: 200pt)
        #|Text#footnote[Note.] here.
        #|#place(top, float: true)[Floating]
      ),
    ),
    content=(
      #|page 1
      #|  par
      #|    "Text"
      #|    footnote
      #|      super
      #|        link
      #|          "1"
      #|          <link>
      #|    " here."
      #|  place
      #|    "Floating"
      #|  artifact(other)
      #|    <shape>
      #|  footnote (continued)
      #|    footnote-entry
      #|      super
      #|        link
      #|          "1"
      #|          <link>
      #|      "Note."
      #|
    ),
  )
}

///|
async test "headers, footers and page numbers are artifacts" {
  inspect(
    tree(
      (
        #|#set page(height: 120pt, header: [Head], numbering: "1")
        #|Body
      ),
    ),
    content=(
      #|page 1
      #|  artifact(header)
      #|    "Head"
      #|  par
      #|    "Body"
      #|  artifact(footer)
      #|    "1"
      #|
    ),
  )
}

///|
async test "a hidden heading keeps its tag, as touying titles do" {
  inspect(
    tree(
      (
        #|#place(hide[= Slide title])
        #|#text(size: 20pt)[Slide title]
      ),
    ),
    content=(
      #|page 1
      #|  place
      #|    artifact(other)
      #|      heading
      #|        <room 1>
      #|  par
      #|    "Slide title"
      #|
    ),
  )
}

///|
async test "links and overlapping styled spans across a paragraph break" {
  inspect(
    tree(
      (
        #|#link("https://typst.app")[Typst] and
        #|#underline[bold
        #|
        #|across]
      ),
    ),
    content=(
      #|page 1
      #|  par
      #|    link
      #|      "Typst"
      #|      <link>
      #|    " and "
      #|    underline
      #|      "bold"
      #|  underline (continued)
      #|    par
      #|      "across"
      #|
    ),
  )
}

///|
async test "untagged shapes stay in their block" {
  inspect(
    tree(
      (
        #|#rect(fill: red)[Boxed]
        #|#circle(radius: 5pt)
        #|#line(length: 10pt)
      ),
    ),
    content=(
      #|page 1
      #|  <shape>
      #|  "Boxed"
      #|  <shape>
      #|  <shape>
      #|
    ),
  )
}

///|
async test "a table cell broken across pages resumes its open blocks" {
  inspect(
    tree(
      (
        #|#set page(height: 70pt, width: 120pt, margin: 5pt)
        #|#table(
        #|  columns: 2,
        #|  [A],
        #|  [- #lorem(8)],
        #|)
      ),
    ),
    content=(
      #|page 1
      #|  table
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell
      #|      "A"
      #|    cell
      #|      list
      #|        label
      #|          "•"
      #|        body
      #|          "Lorem ipsum dolor sit amet, "
      #|page 2
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell (continued)
      #|      list (continued)
      #|        body (continued)
      #|          "consectetur adipiscing elit."
      #|
    ),
  )
}

///|
async test "a regex show rule inside a paragraph" {
  inspect(
    tree(
      (
        #|#show "abc": underline
        #|xx abc yy
      ),
    ),
    content=(
      #|page 1
      #|  par
      #|    "xx "
      #|    underline
      #|      "abc"
      #|    " yy"
      #|
    ),
  )
}

///|
async test "a footnote inside underlined text across a page break" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, width: 90pt, margin: 5pt)
        #|#underline[Text#footnote[Note.] #lorem(16)]
      ),
    ),
    content=(
      #|page 1
      #|  par
      #|    underline
      #|      "Text"
      #|      footnote
      #|        super
      #|          link
      #|            "1"
      #|            <link>
      #|      " Lorem ipsum dolor sit "
      #|      artifact(other)
      #|        <shape>
      #|  footnote (continued)
      #|    footnote-entry
      #|      super
      #|        link
      #|          "1"
      #|          <link>
      #|      "Note."
      #|page 2
      #|  par (continued)
      #|    underline (continued)
      #|      "amet, consectetur adipiscing elit, sed do eiusmod "
      #|page 3
      #|  par (continued)
      #|    underline (continued)
      #|      "tempor incididunt ut labore et."
      #|
    ),
  )
}

///|
async test "a float inside underlined text in a list across a page break" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, width: 90pt, margin: 5pt)
        #|- #underline[#lorem(10) #place(top, float: true)[F] #lorem(5)]
      ),
    ),
    content=(
      #|page 1
      #|  list
      #|    label
      #|      "•"
      #|    body
      #|      underline
      #|        par
      #|          "Lorem ipsum dolor sit amet, consectetur "
      #|page 2
      #|  list (continued)
      #|    body (continued)
      #|      underline (continued)
      #|        par (continued)
      #|          "adipiscing elit, sed do."
      #|  place (continued)
      #|    "F"
      #|    <shape>
      #|page 3
      #|  list (continued)
      #|    body (continued)
      #|      underline (continued)
      #|        place
      #|        par
      #|          "Lorem ipsum dolor sit amet."
      #|
    ),
  )
}

///|
async test "blocks inside underlined text keep their structure" {
  inspect(
    tree(
      (
        #|#underline[#grid(columns: 2, [a], [b])]
        #|
        #|#underline[```
        #|x
        #|```]
        #|
        #|#underline[a $x$ b]
      ),
    ),
    content=(
      #|page 1
      #|  underline
      #|    grid
      #|      grid-cell
      #|        "a"
      #|      grid-cell
      #|        "b"
      #|  underline
      #|    raw-block
      #|      raw-line
      #|        "x"
      #|  par
      #|    underline
      #|      "a "
      #|      equation
      #|        equation-piece 0
      #|          <room 1>
      #|          "𝑥"
      #|      " b"
      #|
    ),
  )
}

///|
async test "a table inside underlined text across pages" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, width: 90pt, margin: 5pt)
        #|#underline[#table(columns: 1, lorem(8))]
      ),
    ),
    content=(
      #|page 1
      #|  underline
      #|    table
      #|      <shape>
      #|      <shape>
      #|      <shape>
      #|      <shape>
      #|      cell
      #|        "Lorem ipsum dolor sit amet, "
      #|page 2
      #|  underline (continued)
      #|    table (continued)
      #|      <shape>
      #|      <shape>
      #|      <shape>
      #|      <shape>
      #|      cell (continued)
      #|        "consectetur adipiscing elit."
      #|
    ),
  )
}

///|
async test "a repeated table header is marked on later pages" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, width: 90pt, margin: 5pt)
        #|#table(columns: 1, table.header[H], [a], [b], [c], [d], [e])
      ),
    ),
    content=(
      #|page 1
      #|  table
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell
      #|      "H"
      #|    cell
      #|      "a"
      #|page 2
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell(repeated)
      #|      "H"
      #|    cell
      #|      "b"
      #|page 3
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell(repeated)
      #|      "H"
      #|    cell
      #|      "c"
      #|page 4
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell(repeated)
      #|      "H"
      #|    cell
      #|      "d"
      #|page 5
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell(repeated)
      #|      "H"
      #|    cell
      #|      "e"
      #|
    ),
  )
}

///|
async test "page furniture stays apart from a paragraph across pages" {
  inspect(
    tree(
      (
        #|#set page(height: 70pt, width: 90pt, margin: 15pt, header: [H], numbering: "1")
        #|#underline[#lorem(12)]
      ),
    ),
    content=(
      #|page 1
      #|  artifact(header)
      #|    "H"
      #|  par
      #|    underline
      #|      "Lorem ipsum dolor sit amet, "
      #|  artifact(footer)
      #|    "1"
      #|page 2
      #|  par (continued)
      #|    underline (continued)
      #|      "consectetur adipiscing elit, sed do "
      #|  artifact(header)
      #|    "H"
      #|  artifact(footer)
      #|    "2"
      #|page 3
      #|  par (continued)
      #|    underline (continued)
      #|      "eiusmod tempor."
      #|  artifact(header)
      #|    "H"
      #|  artifact(footer)
      #|    "3"
      #|
    ),
  )
}

///|
async test "nested tables broken across pages" {
  inspect(
    tree(
      (
        #|#set page(height: 60pt, width: 110pt, margin: 5pt)
        #|#table(columns: 1, table(columns: 1, [- #lorem(10)]))
      ),
    ),
    content=(
      #|page 1
      #|  table
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell
      #|      table
      #|        <shape>
      #|        <shape>
      #|        <shape>
      #|        <shape>
      #|        cell
      #|          list
      #|            label
      #|              "•"
      #|            body
      #|              "Lorem ipsum dolor sit amet, "
      #|page 2
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell (continued)
      #|      table (continued)
      #|        <shape>
      #|        <shape>
      #|        <shape>
      #|        <shape>
      #|        cell (continued)
      #|          list (continued)
      #|            body (continued)
      #|              "consectetur "
      #|page 3
      #|  table (continued)
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    <shape>
      #|    cell (continued)
      #|      table (continued)
      #|        <shape>
      #|        <shape>
      #|        <shape>
      #|        <shape>
      #|        cell (continued)
      #|          list (continued)
      #|            body (continued)
      #|              "adipiscing elit, sed do."
      #|
    ),
  )
}

///|
async test "a footnote entry broken across pages" {
  inspect(
    tree(
      (
        #|#set page(height: 70pt, width: 90pt, margin: 5pt)
        #|A#footnote[#lorem(20)]
      ),
    ),
    content=(
      #|page 1
      #|  par
      #|    "A"
      #|    footnote
      #|      super
      #|        link
      #|          "1"
      #|          <link>
      #|  artifact(other)
      #|    <shape>
      #|  footnote (continued)
      #|    footnote-entry
      #|      super
      #|        link
      #|          "1"
      #|          <link>
      #|      "Lorem ipsum dolor sit amet, consectetur "
      #|page 2
      #|  artifact(other)
      #|    <shape>
      #|  footnote (continued)
      #|    footnote-entry (continued)
      #|      "adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magnam aliquam quaerat."
      #|
    ),
  )
}

///|
async test "a bibliography broken across pages keeps its entries in it" {
  // Typst lays a bibliography out in a grid, whose cells are not blocks;
  // a broken grid places its cells apart, naming a cell as their parent.
  let files : Map[String, Bytes] = {
    "/refs.bib": (
      #|@book{k, title={Computer Modern Typefaces}, author={Knuth, Donald E.},
      #|  publisher={Addison-Wesley}, year={1986},
      #|  url={https://www.worldcat.org/oclc/13157596}}
    )
    |> @utf8.encode,
  }
  let report = @doc.Document([
    @doc.Markup(
      (
        #|#set page(width: 120pt, height: 140pt, margin: 10pt)
        #|#cite(<k>)
        #|#bibliography("/refs.bib", style: "ieee")
      ),
    ),
  ]).compile_paged(@doc.DocWorld::in_memory(files~))
  let out = StringBuilder()
  for i, page in walk(report.unwrap()) {
    out.write_string("page \{i + 1}\n")
    dump(page.root, 1, out)
  }
  inspect(
    out.to_string(),
    content=(
      #|page 1
      #|  par
      #|    link
      #|      "[1]"
      #|      <link>
      #|  heading
      #|    "Bibliography"
      #|  bibliography
      #|    label
      #|      link
      #|        "[1]"
      #|        <link>
      #|    bib-entry
      #|      "D. E. Knuth, Computer Modern Typefaces. Addison-Wesley, 1986. [Online].  "
      #|page 2
      #|  bibliography (continued)
      #|    bib-entry (continued)
      #|      "Available: "
      #|      link
      #|        "https://"
      #|        <link>
      #|        "www.worldcat."
      #|        <link>
      #|        "org/oclc/"
      #|        <link>
      #|        "13157596"
      #|        <link>
      #|
    ),
  )
}

///|
async test "an equation in a number has a number of its own" {
  // What is open in the equation where its number starts goes on after
  // it, past the number's own equation and its number.
  inspect(
    tree(
      (
        #|#set page(height: 60pt, columns: 2)
        #|#show math.equation: set block(breakable: true)
        #|#set math.equation(numbering: n => box(width: 30pt, math.equation(
        #|  block: true, numbering: "[1]", [#n])))
        #|$ a \ b \ #underline[$c \ d$] \ e $
      ),
    ),
    content=(
      #|page 1
      #|  equation
      #|    equation-part 0..3 of 5
      #|      equation-row 0
      #|        "𝑎"
      #|      equation-row 1
      #|        "𝑏"
      #|      equation-row 2
      #|        underline
      #|          "𝑐"
      #|      equation-number
      #|        equation
      #|          equation-row 0
      #|            "1"
      #|          equation-number
      #|            "[2]"
      #|    equation-part 3..5 of 5
      #|      equation-row 3
      #|        underline (continued)
      #|          "𝑑"
      #|      equation-row 4
      #|        "𝑒"
      #|      equation-number
      #|        equation
      #|          equation-row 0
      #|            "1"
      #|          equation-number
      #|            "[2]"
      #|
    ),
  )
}

///|
async test "a shifted text's items are what its shift mark encloses" {
  // `MarkKind::Shift`: only a text whose baseline shift is not zero has
  // one; the text beside it, and text shifted by zero, have none. The mark
  // changes no frame upstream makes: the `paged`, SVG and PDF stages
  // compare upstream's shifted texts (`text/shift.typ`,
  // `layout/inline/baseline.typ`) with the marks left out.
  let report = @doc.Document([
    @doc.Markup(
      "A #text(baseline: -2pt)[up] #text(baseline: 0pt)[B] #text(baseline: 3pt)[down]",
    ),
  ]).compile_paged(@doc.DocWorld::in_memory())
  let page = walk(report.unwrap())[0]
  inspect(page.shifts.map(y => y.to_string()).join(" "), content="0 -2 0 0 0 3")
}

///|
async test "a column of a page or a `columns` element is what its marks enclose" {
  // Layout inlines a column's frame (the first always: the frame around
  // the columns is still empty), so only its marks tell where it is: from
  // where, how wide (`PageModel::columns`).
  let report = @doc.Document([
    @doc.Markup(
      (
        #|#set page(width: 300pt, height: 80pt, margin: 10pt, columns: 2)
        #|Left #colbreak() Right
        #|#pagebreak()
        #|#set page(columns: 1)
        #|Across #columns(3)[A #colbreak() B #colbreak() C]
      ),
    ),
  ]).compile_paged(@doc.DocWorld::in_memory())
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let out = StringBuilder()
  for i, page in walk(report.unwrap()) {
    out.write_string("page \{i + 1}\n")
    fn leaves(block : Block) -> Unit {
      for child in block.children {
        match child {
          Sub(sub) => leaves(sub)
          Leaf({ item: Text(text), pos, region, order, }) => {
            let x = pos.transform(region.ts).x.to_pt()
            let column = match page.columns[order] {
              Some(c) => {
                let x0 = @library.Point::with_x(c.x).transform(c.region.ts).x
                "column \{x0.to_pt()} \{c.width.to_pt()} wide"
              }
              None => "no column"
            }
            out.write_string("  \"\{text.text}\" at \{x}: \{column}\n")
          }
          Leaf(_) => ()
        }
      }
    }
    leaves(page.root)
  }
  inspect(
    out.to_string(),
    content=(
      #|page 1
      #|  "Left" at 10: column 10 134.4 wide
      #|  "Right" at 155.6: column 155.6 134.4 wide
      #|page 2
      #|  "Across" at 10: no column
      #|  "A" at 10: column 10 85.86666666666667 wide
      #|  "B" at 107.06666666666668: column 107.06666666666668 85.86666666666667 wide
      #|  "C" at 204.13333333333335: column 204.13333333333335 85.86666666666667 wide
      #|
    ),
  )
}
