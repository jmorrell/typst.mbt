///|
/// A world with `main` as its main file and the EDSL's in-memory world for
/// the rest: its fonts need no test data.
priv struct SourceWorld {
  docs : @doc.DocWorld
  main : @syntax.Source
}

///|
impl @library.World for SourceWorld with fn library(self) {
  @library.World::library(self.docs)
}

///|
impl @library.World for SourceWorld with fn main(self) {
  self.main.id()
}

///|
impl @library.World for SourceWorld with fn source(self, id) {
  if id == self.main.id() {
    self.main
  } else {
    @library.World::source(self.docs, id)
  }
}

///|
impl @library.World for SourceWorld with fn file(self, id) {
  @library.World::file(self.docs, id)
}

///|
impl @library.World for SourceWorld with fn book(self) {
  @library.World::book(self.docs)
}

///|
impl @library.World for SourceWorld with fn font(self, index) {
  @library.World::font(self.docs, index)
}

///|
impl @library.World for SourceWorld with fn today(self, offset) {
  @library.World::today(self.docs, offset)
}

///|
/// What the `pptx` stage says of a document.
async fn pptx_case(body : String) -> String noraise {
  let world : SourceWorld = {
    docs: @doc.DocWorld::in_memory(),
    main: TestWorld::main_source("pptx/case.typ", body),
  }
  let warned : @library.Warned[
    Result[@layout.PagedDocument, Array[@library.SourceDiagnostic]],
  ] = @typst.compile(world)
  match warned.output {
    Ok(document) => pptx_check(document)
    Err(errors) => "compile error: \{errors.map(e => e.message).join("; ")}"
  }
}

///|
async test "the export of plain documents passes" {
  inspect(
    pptx_case(
      (
        #|= Title
        #|Some text, with *strong* and _emphasis_.
        #|#pagebreak()
        #|- one
        #|  - nested
        #|- two
      ),
    ),
    content="ok\n",
  )
}

///|
async test "only wholly clipped text is absent from the reopened package" {
  inspect(
    pptx_case(
      (
        #|#block(width: 50pt, height: 30pt, clip: true)[
        #|  #place(top + left, box(width: 150pt)[Partly visible text])
        #|  #place(top + left, dy: 50pt)[#text(stroke: 0.5pt + black)[Hidden]]
        #|  #place(top + left, dx: 60pt, box(width: 50pt, height: 30pt, clip: true)[
        #|    #place(top + left, dx: -30pt, box(width: 100pt)[Disjoint])
        #|  ])
        #|]
        #|Outside
      ),
    ),
    content="ok\n",
  )
}

///|
async test "a clipped equation is exported as one editable expression" {
  inspect(
    pptx_case("#block(width: 15pt, height: 20pt, clip: true)[$a + b + c$]"),
    content="ok\n",
  )
}

///|
async test "opposite turns between text and its clip cancel" {
  inspect(
    pptx_case(
      (
        #|#block(width: 40pt, height: 20pt, clip: true)[
        #|  #rotate(45deg, rotate(-45deg, place(dy: 22pt)[Hidden]))
        #|]
      ),
    ),
    content="ok\n",
  )
}

///|
async test "numbers PowerPoint draws count as the page's" {
  inspect(
    pptx_case(
      (
        #|+ first
        #|+ second
        #|  + inner
        #|  + inner
        #|+ third
        #|#set enum(numbering: "a)")
        #|+ x
        #|+ y
        #|#set enum(numbering: "I.")
        #|+ x
        #|+ y
        #|+ z
        #|+ w
      ),
    ),
    content="ok\n",
  )
}

///|
async test "equations count as their plain letters" {
  inspect(
    pptx_case(
      (
        #|$ x^2 + bb(R) + cal(A) + alpha_1 = sum_(i=0)^n f(i) $
        #|and $a b$ inline.
      ),
    ),
    content="ok\n",
  )
}

///|
async test "tables, shapes and links pass" {
  inspect(
    pptx_case(
      (
        #|#table(columns: 2, [a], [b], [c], [d 12])
        #|#rect(fill: red)[boxed]
        #|#link("https://typst.app")[site]
      ),
    ),
    content="ok\n",
  )
}

///|
async test "marks in items of their own count once" {
  // Shaping gives the circumflex and the Arabic vowel marks items of their
  // own, which repeat the text of their clusters.
  let body = "x\u{0302} and #text(font: \"DejaVu Sans Mono\", lang: \"ar\")[مَرْحَبًا]"
  inspect(pptx_case(body), content="ok\n")
  let world : SourceWorld = {
    docs: @doc.DocWorld::in_memory(),
    main: TestWorld::main_source("pptx/case.typ", body),
  }
  let warned : @library.Warned[
    Result[@layout.PagedDocument, Array[@library.SourceDiagnostic]],
  ] = @typst.compile(world)
  let document = warned.output.unwrap()
  let drawn = PptxText::new()
  ignore(drawn.frame(document.pages()[0].frame))
  let plain = PptxText::new()
  plain.add("x\u{0302} and مَرْحَبًا")
  inspect(drawn.compare(plain).unwrap_or("same"), content="same")
}

///|
test "the oracle sees what a slide lacks" {
  let drawn = PptxText::new()
  drawn.add("Hello 42")
  let shown = PptxText::new()
  shown.slide(
    (
      #|<p:txBody><a:p><a:r><a:t>Hel&amp;o 4</a:t></a:r></a:p>
      #|<a:p><a:pPr><a:buAutoNum type="romanUcPeriod" startAt="3"/></a:pPr><a:r><a:t>Z</a:t></a:r></a:p></p:txBody>
    ),
  )
  inspect(
    drawn.compare(shown).unwrap_or("same"),
    content=(
      #|text lost "2l", text added "IIIZ"
    ),
  )
}

///|
test "automatic numbers" {
  inspect(
    [1, 2, 26, 27, 28].map(n => auto_number("alphaLcParenR", n)).join(" "),
    content=(
      #|a b z aa bb
    ),
  )
  inspect(
    [4, 9, 14, 1994].map(n => auto_number("romanUcPeriod", n)).join(" "),
    content=(
      #|IV IX XIV MCMXCIV
    ),
  )
  inspect(auto_number("circleNumDbPlain", 3), content="③")
}

///|
test "mathematical letters" {
  inspect(
    String::from_array(
      "𝐀𝑧𝔅ℝ𝛂𝟗ℎ".iter().map(plain_letter).collect(),
    ),
    content=(
      #|AzBRα9h
    ),
  )
}

///|
test "relationship targets" {
  inspect(
    pptx_part_name("/ppt/slides/", "../media/image1.png"),
    content="/ppt/media/image1.png",
  )
  inspect(
    pptx_part_name("/ppt/", "slides/slide1.xml"),
    content="/ppt/slides/slide1.xml",
  )
}

///|
async test "the lints see a broken slide" {
  let docs = @doc.DocWorld::in_memory()
  let world : SourceWorld = {
    docs,
    main: TestWorld::main_source("pptx/case.typ", "Text"),
  }
  let document = @typst.compile(world).output.unwrap()
  let bytes = @pptx.pptx(document, @pptx.PptxOptions::default()).output.unwrap()
  let deck = @opc.Package::open(bytes.to_fixedarray())
  let name = pptx_slide_parts(deck)[0]
  let xml = deck.part_by_name(name).unwrap().text()
  inspect(pptx_lint(deck, name, xml, 0).join("\n"), content="")
  // A second shape with the first's id, a picture whose image is not in the
  // relationships, and a shape of negative width.
  let broken = xml.replace(
    old="</p:spTree>",
    new=(
      #|<p:pic><p:nvPicPr><p:cNvPr id="2" name="Picture"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>
      #|<p:blipFill><a:blip r:embed="rId99"/></p:blipFill>
      #|<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="-5" cy="10"/></a:xfrm></p:spPr></p:pic></p:spTree>
    ),
  )
  inspect(
    pptx_lint(deck, name, broken, 0).join("\n"),
    content=(
      #|shape id 2 is used twice
      #|r:embed="rId99" has no relationship
      #|a shape of size -5 x 10
      #|1 pictures for 0 images
    ),
  )
}

///|
/// The letters and digits that a slide's XML shows.
fn shown_text(xml : String) -> String {
  let shown = PptxText::new()
  shown.slide(xml)
  let empty = PptxText::new()
  empty.compare(shown).unwrap_or("nothing")
}

///|
test "numbering restarts where its start changes, and empty paragraphs end it" {
  // Items 1, 2, then 5, 6 of one list: a new `startAt` restarts.
  inspect(
    shown_text(
      (
        #|<p:txBody>
        #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>a</a:t></a:r></a:p>
        #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>b</a:t></a:r></a:p>
        #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod" startAt="5"/></a:pPr><a:r><a:t>c</a:t></a:r></a:p>
        #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod" startAt="5"/></a:pPr><a:r><a:t>d</a:t></a:r></a:p>
        #|</p:txBody>
      ),
    ),
    content=(
      #|text added "1256abcd"
    ),
  )
  // An empty paragraph is not numbered, and restarts the numbers.
  inspect(
    shown_text(
      (
        #|<p:txBody>
        #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>a</a:t></a:r></a:p>
        #|<a:p/>
        #|<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>b</a:t></a:r></a:p>
        #|</p:txBody>
      ),
    ),
    content=(
      #|text added "11ab"
    ),
  )
}

///|
test "letter bullets count, and fallbacks do not" {
  inspect(
    shown_text(
      (
        #|<p:txBody><a:p><a:pPr><a:buChar char="x"/></a:pPr><a:r><a:t>a</a:t></a:r></a:p>
        #|<a:p><a:pPr><a:buChar char="&#x2022;"/></a:pPr><a:r><a:t>b</a:t></a:r></a:p></p:txBody>
        #|<mc:AlternateContent><mc:Choice><a:t>c</a:t></mc:Choice>
        #|<mc:Fallback><mc:Fallback><a:t>z</a:t></mc:Fallback><a:t>z</a:t></mc:Fallback></mc:AlternateContent>
        #|<mc:Fallback/><a:t>d &amp; e & f</a:t>
      ),
    ),
    content=(
      #|text added "abcdefx"
    ),
  )
}

///|
test "phantoms count only where they show their content" {
  // A phantom shows its content unless `m:show` is off; one inside a hidden
  // one shows nothing either.
  inspect(
    shown_text(
      (
        #|<m:oMath><m:r><m:t>a</m:t></m:r>
        #|<m:phant><m:phantPr><m:show m:val="0"/></m:phantPr><m:e><m:r><m:t>b</m:t></m:r>
        #|<m:phant><m:e><m:r><m:t>c</m:t></m:r></m:e></m:phant></m:e></m:phant>
        #|<m:phant><m:phantPr><m:show m:val="on"/><m:zeroWid/></m:phantPr><m:e><m:r><m:t>d</m:t></m:r></m:e></m:phant>
        #|<m:phant><m:e><m:phant><m:phantPr><m:show m:val="off"/></m:phantPr><m:e><m:r><m:t>e</m:t></m:r></m:e></m:phant>
        #|<m:r><m:t>f</m:t></m:r></m:e></m:phant></m:oMath>
      ),
    ),
    content=(
      #|text added "adf"
    ),
  )
}

///|
async test "the lints see the root group's id taken, and missing parts" {
  let docs = @doc.DocWorld::in_memory()
  let world : SourceWorld = {
    docs,
    main: TestWorld::main_source("pptx/case.typ", "Text"),
  }
  let document = @typst.compile(world).output.unwrap()
  let bytes = @pptx.pptx(document, @pptx.PptxOptions::default()).output.unwrap()
  let deck = @opc.Package::open(bytes.to_fixedarray())
  let name = pptx_slide_parts(deck)[0]
  let xml = deck.part_by_name(name).unwrap().text()
  // A shape with the slide tree's id, and a fallback that hides nothing
  // after it.
  let broken = xml.replace(
    old="</p:spTree>",
    new=(
      #|<mc:AlternateContent><mc:Fallback/></mc:AlternateContent>
      #|<p:sp><p:nvSpPr><p:cNvPr id="1" name="Again"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
      #|<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></a:xfrm></p:spPr></p:sp></p:spTree>
    ),
  )
  inspect(
    pptx_lint(deck, name, broken, 0).join("\n"),
    content=(
      #|shape id 1 is used twice
      #|a shape of size 0 x 0
    ),
  )
  // A relationship whose part is gone.
  let rels = deck.relationships_for(name)
  let layout = rels.items()[0]
  ignore(deck.remove_part(pptx_part_name(pptx_dir(name), layout.target)))
  inspect(
    pptx_lint(deck, name, xml, 0).join("\n"),
    content=(
      #|rId1 targets /ppt/slideLayouts/slideLayout1.xml, which is missing
    ),
  )
}

///|
async test "notes slides are linted too" {
  let docs = @doc.DocWorld::in_memory()
  let world : SourceWorld = {
    docs,
    main: TestWorld::main_source(
      "pptx/case.typ", "#metadata((t: \"NewSlide\")) <pdfpc>#metadata((t: \"Note\", v: \"Said.\")) <pdfpc>Text",
    ),
  }
  let document = @typst.compile(world).output.unwrap()
  inspect(pptx_check(document), content="ok\n")
  // A notes slide whose second shape has the first's id.
  let bytes = @pptx.pptx(document, @pptx.PptxOptions::default()).output.unwrap()
  let deck = @opc.Package::open(bytes.to_fixedarray())
  let notes = deck
    .parts()
    .filter(part => part.name.has_prefix("/ppt/notesSlides/notesSlide"))
  inspect(notes.length(), content="1")
  let part = notes[0]
  let broken = part.text().replace(old="id=\"3\"", new="id=\"2\"")
  ignore(
    deck.replace_part(
      @opc.Part::new(
        part.name,
        part.content_type,
        @utf8.encode(broken).to_fixedarray(),
      ),
    ),
  )
  inspect(
    pptx_check_deck(document, deck).join("\n"),
    content="notes 1: shape id 2 is used twice",
  )
}

///|
async test "a cascading Nastaliq word stays on its line" {
  // Noto Nastaliq Urdu raises each glyph of a word a little more than the
  // last (`Mark::OwnText`): the word is one line, as Typst draws it.
  let font = @fs.read_binary(
    rustybuzz_dir + "/tests/fonts/in-house/NotoNastaliqUrdu-Regular.ttf",
  ) catch {
    _ => return
  }
  let world : SourceWorld = {
    docs: @doc.DocWorld::in_memory(fonts=[font]),
    main: TestWorld::main_source(
      "pptx/nastaliq.typ",
      (
        #|#set page(width: 400pt, height: 225pt, margin: 20pt)
        #|#set text(lang: "ur", font: "Noto Nastaliq Urdu", size: 24pt)
        #|تقسیم
      ),
    ),
  }
  let document = @typst.compile(world).output.unwrap()
  inspect(pptx_check(document), content="ok\n")
  let bytes = @pptx.pptx(document, @pptx.PptxOptions::default()).output.unwrap()
  let deck = @opc.Package::open(bytes.to_fixedarray())
  let xml = deck.require_part("/ppt/slides/slide1.xml").text()
  let texts = xml
    .split("<a:t>")
    .drop(1)
    .map(t => t.split("</a:t>").next().unwrap_or("").to_owned())
    .collect()
  debug_inspect(
    (texts, xml.contains("<a:br"), xml.split("<p:sp>").count() - 1),
    content=(
      #|(["تقسیم"], false, 1)
    ),
  )
}
