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
fn pptx_case(body : String) -> String {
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
test "the export of plain documents passes" {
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
test "numbers PowerPoint draws count as the page's" {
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
test "equations count as their plain letters" {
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
test "tables, shapes and links pass" {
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
test "the lints see a broken slide" {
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
test "the lints see the root group's id taken, and missing parts" {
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
test "notes slides are linted too" {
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
/// Each run's typeface and flags in the deck exported from `body` with the
/// dev assets' `fonts`, then the export's warnings; `None` without the dev
/// assets.
fn pptx_faces(fonts : Array[String], body : String) -> String? {
  let dir = cargo_checkout_files("typst-dev-assets-")
  guard dir != "" else { return None }
  let data = []
  for font in fonts {
    data.push(@fs.read_file_to_bytes(dir + "/fonts/" + font)) catch {
      _ => return None
    }
  }
  let world : SourceWorld = {
    docs: @doc.DocWorld::in_memory(fonts=data),
    main: TestWorld::main_source("pptx/fonts.typ", body),
  }
  let warned : @library.Warned[
    Result[@layout.PagedDocument, Array[@library.SourceDiagnostic]],
  ] = @typst.compile(world)
  guard warned.output is Ok(document) else { return Some("compile error") }
  let exported = @pptx.pptx(document, @pptx.PptxOptions::default())
  guard exported.output is Ok(bytes) else { return Some("export failed") }
  let deck = @opc.Package::open(bytes.to_fixedarray()) catch {
    _ => return Some("the file does not open")
  }
  // A run in a theme font names the font the theme gives.
  let theme = deck.require_part("/ppt/theme/theme1.xml").text() catch {
      _ => ""
    }
  let theme_font = (collection : String) => {
    match theme.split("<a:\{collection}>").drop(1).next() {
      Some(rest) =>
        pptx_elements(rest.to_owned(), "a:latin")
        .get(0)
        .bind(latin => pptx_attr(latin, "typeface"))
        .unwrap_or("?")
      None => "?"
    }
  }
  let out = []
  for part in (pptx_slide_parts(deck) catch { _ => [] }) {
    let xml = deck.require_part(part).text() catch { _ => "" }
    for run in xml.split("<a:r>").drop(1) {
      let run = run.to_owned()
      let props = pptx_elements(run, "a:rPr")
      let latin = pptx_elements(run, "a:latin")
      guard props is [props, ..] && latin is [latin, ..] else { continue }
      let face = match pptx_attr(latin, "typeface") {
        Some("+mn-lt") => theme_font("minorFont") + " (theme)"
        Some("+mj-lt") => theme_font("majorFont") + " (theme)"
        Some(face) => face
        None => "?"
      }
      let bold = if pptx_attr(props, "b") is Some("1") { " +b" } else { "" }
      let italic = if pptx_attr(props, "i") is Some("1") { " +i" } else { "" }
      out.push("\{face}\{bold}\{italic}")
    }
  }
  for warning in exported.warnings {
    out.push("warning: \{warning.message}")
  }
  Some(out.join("\n"))
}

///|
test "a variable font's named instances keep their legacy families" {
  guard pptx_faces(
      [
        "Cantarell-VF.otf", "SourceSerif4Variable-Roman.otf", "SourceSerif4Variable-Italic.otf",
        "MonaSansVF[wdth,wght,opsz,ital].ttf", "Fraunces[SOFT,WONK,opsz,wght].ttf",
        "Fraunces-Italic[SOFT,WONK,opsz,wght].ttf", "RobotoFlex-VariableFont_GRAD,XOPQ,XTRA,YOPQ,YTAS,YTDE,YTFI,YTLC,YTUC,opsz,slnt,wdth,wght.ttf",
      ],
      (
        #|#set text(font: "Cantarell")
        #|#text(weight: 300)[Light] #text(weight: 700)[Bold] #text(weight: 800)[Extra]
        #|#text(variations: (wght: 900))[Heavy]
        #|
        #|#text(weight: 500)[Medium]
        #|
        #|#set text(font: "Source Serif 4")
        #|#text(weight: 600)[Semibold] #text(weight: 400)[Regular] #text(weight: 600, style: "italic")[Semibold Italic]
        #|
        #|#set text(font: "Mona Sans", size: 20pt)
        #|#text(weight: 600)[Semibold] #text(style: "italic")[Italic] #text(weight: 700, stretch: 87.5%)[Bold]
        #|
        #|#text(stretch: 75%)[Condensed] #text(size: 72pt, stretch: 75%)[Display]
        #|
        #|#set text(font: "Fraunces", size: 11pt)
        #|#text(weight: 600)[SemiBold] #text(weight: 600, style: "italic")[SemiBold Italic]
        #|
        #|#set text(font: "Roboto Flex")
        #|#text(weight: 600)[SemiBold] #text(weight: 450, variations: (slnt: 5))[Upright] #text(weight: 650)[Bold]
        #|
        #|#text(variations: (wght: 1000))[ExtraBlack]
        #|
        #|#text(font: "Mona Sans", weight: 200, size: 20pt, variations: (opsz: 0))[Default]
        #|#text(font: "Mona Sans", weight: 200, size: 72pt)[Heading]
      ),
    )
    is Some(faces) else {
    return
  }
  inspect(
    faces,
    content=(
      #|Cantarell Light
      #|Cantarell
      #|Cantarell +b
      #|Cantarell
      #|Cantarell Extra Bold
      #|Cantarell
      #|Cantarell Extra Bold
      #|Cantarell
      #|Source Serif 4 Variable Semibold
      #|Source Serif 4 Variable
      #|Source Serif 4 Variable Semibold +i
      #|Mona Sans VF Display SemiBold
      #|Mona Sans VF Display
      #|Mona Sans VF Display +i
      #|Mona Sans VF Display
      #|Mona Sans VF SemiCondensed +b
      #|Mona Sans VF Condensed
      #|Mona Sans VF Display
      #|Mona Sans VF Condensed Display
      #|Fraunces 9pt SemiBold
      #|Fraunces 9pt
      #|Fraunces 9pt SemiBold +i
      #|Roboto Flex SemiBold
      #|Roboto Flex (theme)
      #|Roboto Flex (theme) +b
      #|Roboto Flex (theme) +b
      #|Mona Sans VF Display ExtraLight
      #|Roboto Flex (theme)
      #|Mona Sans VF Display ExtraLight
      #|warning: PowerPoint shows a variable font only at its named instances
    ),
  )
}

///|
test "a weight a variable font's names do not tell warns" {
  // Roboto Flex has an instance at 1000, but its style table names no
  // weight there: bold, with the warning.
  guard pptx_faces(
      [
        "RobotoFlex-VariableFont_GRAD,XOPQ,XTRA,YOPQ,YTAS,YTDE,YTFI,YTLC,YTUC,opsz,slnt,wdth,wght.ttf",
      ],
      "#text(font: \"Roboto Flex\", variations: (wght: 1000))[ExtraBlack]",
    )
    is Some(faces) else {
    return
  }
  inspect(
    faces,
    content=(
      #|Roboto Flex (theme) +b
      #|warning: PowerPoint shows a variable font only at its named instances
    ),
  )
}

///|
test "marks in items of their own count once" {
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
test "a cascading Nastaliq word stays on its line" {
  // Noto Nastaliq Urdu raises each glyph of a word a little more than the
  // last (`Mark::OwnText`): the word is one line, as Typst draws it.
  let font = @fs.read_file_to_bytes(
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
