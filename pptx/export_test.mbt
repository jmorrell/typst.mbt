// End-to-end: Typst markup, compiled and exported, then reopened with
// office.mbt.

///|
async fn export_markup(
  markup : String,
  options~ : @pptx.PptxOptions = @pptx.PptxOptions::default(),
  files~ : Map[String, Bytes] = {},
  fonts~ : Array[Bytes] = [],
) -> (@presentation.Presentation?, Array[String], Array[String]) {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(files~, fonts~),
  )
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let exported = report.pptx(options~)
  let deck = match exported.output() {
    Some(bytes) => Some(@presentation.Presentation::open(bytes.to_fixedarray()))
    None => None
  }
  (
    deck,
    exported.warnings.map(w => w.message),
    exported.errors.map(e => e.message),
  )
}

///|
fn background(deck : @presentation.Presentation, slide : Int32) -> String raise {
  match deck.slide_at(slide).background {
    None => "inherit"
    Some(Properties(p)) => @debug.to_string(p.fill)
    Some(StyleReference(i, _)) => "style \{i}"
  }
}

///|
async test "every page becomes a slide of the page's size" {
  let (deck, warnings, errors) = export_markup(
    (
      #|#set page(width: 960pt, height: 540pt)
      #|#pagebreak()
      #|#pagebreak()
    ),
  )
  guard deck is Some(deck) else { fail("no deck: " + errors.join(" | ")) }
  inspect(deck.slide_count(), content="3")
  inspect(deck.slide_w(), content="Emu(12192000)")
  inspect(deck.slide_h(), content="Emu(6858000)")
  debug_inspect(warnings, content="[]")
}

///|
async test "a shared page fill becomes the master background" {
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 960pt, height: 540pt, fill: rgb("#102030"))
      #|#pagebreak()
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let master = match deck.master_background(0) {
    Some(Properties(p)) => @debug.to_string(p.fill)
    _ => "other"
  }
  inspect(
    master,
    content=(
      #|Some(SolidFill({ base: Srgb({ r: 16, g: 32, b: 48 }), transforms: [], extension: [] }))
    ),
  )
  inspect(background(deck, 0), content="inherit")
  inspect(background(deck, 1), content="inherit")
}

///|
async test "page fills that differ stay on their slides" {
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 960pt, height: 540pt, fill: rgb("#102030"))
      #|#pagebreak()
      #|#set page(fill: none)
      #|#pagebreak()
      #|#set page(fill: rgb("#ff000080"))
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(deck.slide_count(), content="3")
  inspect(
    background(deck, 0),
    content=(
      #|Some(SolidFill({ base: Srgb({ r: 16, g: 32, b: 48 }), transforms: [], extension: [] }))
    ),
  )
  inspect(background(deck, 1), content="inherit")
  inspect(
    background(deck, 2),
    content=(
      #|Some(
      #|  SolidFill(
      #|    {
      #|      base: Srgb({ r: 255, g: 0, b: 0 }),
      #|      transforms: [Alpha(Percentage(50.196))],
      #|      extension: [],
      #|    },
      #|  ),
      #|)
    ),
  )
}

///|
async test "two-stop linear fills keep Typst's midpoint in the editable gradient" {
  let (deck, warnings, errors) = export_markup(
    (
      #|#set page(width: 360pt, height: 200pt, margin: 10pt)
      #|#let dark = gradient.linear(rgb("0c2862"), rgb("031039"), angle: 90deg)
      #|#rect(width: 300pt, height: 40pt, fill: dark)
      #|#rect(width: 300pt, height: 40pt, fill: gradient.linear(black, white, space: rgb))
      #|#rect(width: 300pt, height: 40pt, fill: gradient.linear(rgb("ff000040"), rgb("0000ffbf"), space: rgb))
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  debug_inspect(warnings, content="[]")
  debug_inspect(errors, content="[]")
  let xml = slide_xml(deck, 0)
  let stops = xml
    .split("<a:gsLst>")
    .drop(1)
    .map(s => between(s.to_owned(), "", "</a:gsLst>"))
    .collect()
  inspect(stops.length(), content="3")
  // The Oklab midpoint differs from the arithmetic mean of the RGB bytes.
  inspect(
    stops[0],
    content=(
      #|<a:gs pos="0"><a:srgbClr val="0C2862"/></a:gs><a:gs pos="50000"><a:srgbClr val="061C4D"/></a:gs><a:gs pos="100000"><a:srgbClr val="031039"/></a:gs>
    ),
  )
  inspect(
    between(stops[1], "<a:gs pos=\"50000\">", "</a:gs>"),
    content=(
      #|<a:srgbClr val="808080"/>
    ),
  )
  inspect(
    between(stops[2], "<a:gs pos=\"50000\">", "</a:gs>"),
    content=(
      #|<a:srgbClr val="800080"><a:alpha val="50196"/></a:srgbClr>
    ),
  )
}

///|
async test "a gradient page fill is a gradient background, a tiling its average" {
  // Typst interpolates in Oklab and PowerPoint in sRGB: the gradient gets
  // stops between red and blue. A tiling without fills has no average and
  // leaves the master's background.
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 960pt, height: 540pt, fill: gradient.linear(red, blue, angle: 90deg))
      #|#pagebreak()
      #|#set page(fill: tiling(size: (10pt, 10pt))[#rect(width: 5pt, height: 10pt, fill: blue, stroke: none)])
      #|#pagebreak()
      #|#set page(fill: tiling(size: (10pt, 10pt))[x])
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let bg = between(slide_xml(deck, 0), "<p:bg>", "</p:bg>")
  inspect(
    [
      between(bg, "<a:gsLst>", "<a:gs pos=\"12500\">"),
      (bg.split("<a:gs ").count() - 1).to_string() + " stops",
      "<a:lin" + between(bg, "<a:lin", "/>") + "/>",
    ].join("\n"),
    content=(
      #|<a:gs pos="0"><a:srgbClr val="FF4136"/></a:gs>
      #|10 stops
      #|<a:lin ang="5400000" scaled="0"/>
    ),
  )
  inspect(
    background(deck, 1),
    content=(
      #|Some(
      #|  SolidFill(
      #|    {
      #|      base: Srgb({ r: 0, g: 116, b: 217 }),
      #|      transforms: [Alpha(Percentage(50.196))],
      #|      extension: [],
      #|    },
      #|  ),
      #|)
    ),
  )
  inspect(background(deck, 2), content="inherit")
  debug_inspect(
    warnings,
    content=(
      #|["PowerPoint has no equivalent of a tiling"]
    ),
  )
}

///|
async test "content that the export cannot carry is reported once per kind" {
  let (deck, warnings, _) = export_markup(
    (
      #|Some text. #rect() #rect()
      #|#pagebreak()
      #|$ a + #box[b] $
      #|$ c + #box[d] $
    ),
  )
  inspect(deck is Some(_), content="true")
  debug_inspect(
    warnings,
    content=(
      #|["PowerPoint's equations cannot hold `box`"]
    ),
  )
}

///|
async test "strict export turns warnings into errors" {
  let (deck, warnings, errors) = export_markup(
    "$ a #box[b] $",
    options=@pptx.PptxOptions::new(strict=true),
  )
  inspect(deck is Some(_), content="false")
  debug_inspect(warnings, content="[]")
  debug_inspect(
    errors,
    content=(
      #|["PowerPoint's equations cannot hold `box`"]
    ),
  )
}

///|
async test "document metadata goes into the core properties" {
  let (deck, _, _) = export_markup(
    (
      #|#set document(
      #|  title: "Quarterly review",
      #|  author: ("Ada", "Grace"),
      #|  description: "Numbers",
      #|  keywords: ("q4", "review"),
      #|  date: datetime(year: 2026, month: 12, day: 11),
      #|)
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let core = deck.core_properties()
  debug_inspect(
    [
      core.title,
      core.creator,
      core.description,
      core.keywords,
      core.created,
      core.modified,
      core.last_modified_by,
    ],
    content=(
      #|[
      #|  Some("Quarterly review"),
      #|  Some("Ada, Grace"),
      #|  Some("Numbers"),
      #|  Some("q4, review"),
      #|  Some("2026-12-11"),
      #|  Some("2026-12-11"),
      #|  Some("Ada, Grace"),
      #|]
    ),
  )
}

///|
async test "an auto date uses the timestamp option, and none is written without it" {
  let (deck, _, _) = export_markup("")
  guard deck is Some(deck) else { fail("no deck") }
  debug_inspect(deck.core_properties().created, content="None")
  let time = @library.Datetime::from_ymd_hms(2026, 12, 11, 9, 30, 0).unwrap()
  let (deck, _, _) = export_markup(
    "",
    options=@pptx.PptxOptions::new(
      timestamp=@pptx.Timestamp::new_local(time, 60).unwrap(),
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  debug_inspect(
    deck.core_properties().created,
    content="Some(\"2026-12-11T09:30:00+01:00\")",
  )
  // An explicit `none` date wins over the timestamp.
  let (deck, _, _) = export_markup(
    "#set document(date: none)",
    options=@pptx.PptxOptions::new(timestamp=@pptx.Timestamp::new_utc(time)),
  )
  guard deck is Some(deck) else { fail("no deck") }
  debug_inspect(deck.core_properties().created, content="None")
}

///|
async test "the same document gives the same bytes" {
  let compile = () => {
    @doc.Document([
      @doc.Markup(
        (
          #|#set page(fill: rgb("#102030"))
          #|#set document(title: "Same")
          #|#pagebreak()
        ),
      ),
    ])
    .compile_paged(@doc.DocWorld::in_memory())
    .pptx()
    .output()
  }
  inspect(compile() == compile(), content="true")
}

///|
async test "warnings point at the content and strict errors keep the location" {
  let report = @doc.Document([@doc.Markup("$ a #box[b] $\n\n#rect()")]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  let lenient = report.pptx()
  inspect(
    lenient.warnings.length(),
    content=(
      #|1
    ),
  )
  inspect(lenient.warnings[0].location is Some(_), content="true")
  let strict = report.pptx(options=@pptx.PptxOptions::new(strict=true))
  inspect(
    strict.errors.length(),
    content=(
      #|1
    ),
  )
  let error = strict.errors[0]
  inspect(error.severity is Error, content="true")
  inspect(
    error.location.map(l => l.describe()) ==
    lenient.warnings[0].location.map(l => l.describe()),
    content="true",
  )
  debug_inspect(
    error.hints.map(h => h.message),
    content=(
      #|[
      #|  "the equation is text",
      #|  "strict PPTX export turns warnings into errors",
      #|]
    ),
  )
}

///|
async test "semibold uses either its named family or the bold flag, never both" {
  // Simulate PingFang SC without requiring macOS fonts. In a private copy
  // of the bundled Semibold face, point the Windows legacy name records
  // (1, 2) at the typographic family and style (16, 17). Its OS/2 bold
  // flag stays clear in both cases.
  let font = @doc.typst_fonts()
    .iter()
    .find_first(f => f.post_script_name() == Some("LibertinusSerif-Semibold"))
    .unwrap()
  let data = font.data()
  let shared = data.to_array()
  let record = (n : Int32) => {
    data.find(Bytes::from_array([0, 3, 0, 1, 4, 9, 0, n.to_byte()])).unwrap() +
    8
  }
  for id in [1, 2] {
    let legacy = record(id)
    let typographic = record(id + 15)
    for i in 0..<4 {
      shared[legacy + i] = data[typographic + i]
    }
  }
  let markup =
    #|#set text(font: "Libertinus Serif")
    #|Regular #text(weight: "semibold")[Heavy]
  for linked in [false, true] {
    let fonts = if linked { [Bytes::from_array(shared)] } else { [] }
    let (deck, warnings, _) = export_markup(markup, fonts~)
    debug_inspect(warnings, content="[]")
    guard deck is Some(deck) else { fail("no deck") }
    let xml = slide_xml(deck, 0)
    let runs = xml.split("<a:r>").drop(1).map(s => s.to_owned()).collect()
    assert_eq(runs.length(), 2)
    assert_true(runs[0].contains("<a:t>Regular"))
    assert_false(runs[0].contains(" b=\"1\""))
    assert_true(runs[1].contains("<a:t>Heavy</a:t>"))
    assert_eq(runs[1].contains(" b=\"1\""), linked)
    assert_eq(
      runs[1].contains("typeface=\"Libertinus Serif Semibold\""),
      !linked,
    )
  }
}

///|
async test "content that draws nothing gives no warning" {
  let (_, warnings, _) = export_markup(
    (
      #|#hide[Hidden words]
      #|#place(hide[= Slide title])
    ),
  )
  debug_inspect(warnings, content="[]")
}

///|
/// A slide's XML.
fn slide_xml(deck : @presentation.Presentation, slide : Int32) -> String raise {
  @utf8.decode(Bytes::from_array(deck.slide_at(slide).serialize()))
}

///|
/// The text body of a shape, as written.
fn text_body_xml(xml : String, name : String) -> String {
  let start = xml.find("name=\"\{name}\"").unwrap_or(0)
  let rest = xml[start:].to_owned()
  let body = rest.find("<p:txBody>").unwrap_or(0)
  let end = rest.find("</p:txBody>").unwrap_or(rest.length())
  rest[body:end + "</p:txBody>".length()].to_owned()
}

///|
async test "text outside nested clips is omitted in the clip's coordinates" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 420pt, height: 320pt, margin: 40pt)
      #|#rotate(25deg, origin: top + left, block(width: 180pt, height: 40pt, clip: true)[
      #|  #place(top + left, dy: 8pt)[Visible]
      #|  #place(top + left, dy: 55pt, box(width: 110pt, height: 24pt, clip: true)[Hidden])
      #|])
      #|#block(height: 20pt, clip: true)[First \ #v(30pt) Second]
      #|After
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  for shown in ["Visible", "First", "After"] {
    assert_true(xml.contains(shown))
  }
  for hidden in ["Hidden", "Second"] {
    assert_false(xml.contains(hidden))
  }
  debug_inspect(warnings, content="[]")
}

///|
async test "disjoint clips, stroked words and their spaces leave no stray runs" {
  let (deck, warnings, _) = export_markup(
    (
      #|#block(width: 40pt, height: 40pt, clip: true)[
      #|  #place(top + left, dx: 50pt, box(width: 40pt, height: 40pt, clip: true)[
      #|    #place(top + left, dx: -20pt, box(width: 90pt)[Invisible])
      #|  ])
      #|  #place(top + left, dy: 60pt, box(width: 140pt)[*Hidden* *Text*])
      #|  #place(top + left, dy: 80pt)[#text(stroke: 0.5pt + black)[Ink]]
      #|]
      #|#block(width: 0pt, height: 0pt, clip: true)[Empty]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  assert_false(slide_xml(deck, 0).contains("<a:t>"))
  debug_inspect(warnings, content="[]")
}

///|
async test "a visible underline survives its hidden text, but a hidden underline does not" {
  let (deck, warnings, _) = export_markup(
    (
      #|#block(width: 80pt, height: 20pt, clip: true)[
      #|  #place(dy: -14pt)[#underline(offset: 16pt, evade: false)[Text]]
      #|  #place(dy: 40pt)[#underline(evade: false)[Hidden]]
      #|]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  debug_inspect(warnings, content="[]")
  assert_false(slide_xml(deck, 0).contains("<a:t>"))
  assert_eq(deck.slide_at(0).shapes.length(), 1)
}

///|
async test "a nonbreaking space between styled runs passes strict export" {
  let (deck, _, errors) = export_markup(
    "#block(clip: true)[*a*~*b*]",
    options=@pptx.PptxOptions::new(strict=true),
  )
  debug_inspect(errors, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  assert_true(slide_xml(deck, 0).contains("\u{A0}"))
}

///|
async test "a rounded corner can clip a run inside the rectangle" {
  let (deck, warnings, _) = export_markup(
    (
      #|#block(width: 100pt, height: 100pt, radius: 50pt, clip: true)[
      #|  #place(top + left)[x]
      #|]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  assert_true(slide_xml(deck, 0).contains("<a:t>x</a:t>"))
  debug_inspect(warnings, content="[\"PowerPoint does not clip text\"]")
}

///|
async test "a partial clip keeps editable text and reports it once, also in strict mode" {
  let markup =
    #|#let cut = block(width: 30pt, height: 40pt, clip: true)[
    #|  #place(top + left, box(width: 140pt)[Overlapping])
    #|]
    #|#cut
    #|#cut
  let (deck, warnings, _) = export_markup(markup)
  guard deck is Some(deck) else { fail("no deck") }
  assert_true(slide_xml(deck, 0).contains("Overlapping"))
  debug_inspect(warnings, content="[\"PowerPoint does not clip text\"]")
  let (strict, _, errors) = export_markup(
    markup,
    options=@pptx.PptxOptions::new(strict=true),
  )
  assert_true(strict is None)
  assert_eq(errors, warnings)
}

///|
async test "text becomes text boxes that PowerPoint can edit" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#show heading: set text(font: "New Computer Modern")
      #|= Title
      #|Body text with *bold* and #text(font: "DejaVu Sans Mono")[mono]. \
      #|Next line.
    ),
  )
  debug_inspect(warnings, content="[]")
  let deck = deck.unwrap()
  let shapes = deck.slide_at(0).shapes.map(shape => {
    guard shape is AutoShape(auto) else { return "other" }
    let text = auto.text_body.map(body => {
      body.paragraphs.map(p => p.plain_text()).join(" | ")
    })
    "\{auto.name} \{auto.is_text_box()} \{text.unwrap_or("")}"
  })
  debug_inspect(
    shapes,
    content=(
      #|[
      #|  "Title 1 false Title",
      #|  "TextBox 2 true Body text with bold and mono.\nNext line.",
      #|]
    ),
  )
  let theme = deck.themes()[0].font_scheme
  inspect(
    "\{theme.major_font.latin} / \{theme.minor_font.latin}",
    content=(
      #|NewComputerModern10 / Libertinus Serif
    ),
  )
  inspect(
    text_body_xml(slide_xml(deck, 0), "TextBox 2"),
    content=(
      #|<p:txBody><a:bodyPr wrap="square" lIns="0" tIns="0" rIns="0" bIns="0" anchor="t"><a:noAutofit/></a:bodyPr><a:lstStyle/><a:p><a:pPr><a:lnSpc><a:spcPts val="1400"/></a:lnSpc></a:pPr><a:r><a:rPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr><a:t>Body text with </a:t></a:r><a:r><a:rPr lang="en" sz="1100" kern="100" b="1"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr><a:t>bold</a:t></a:r><a:r><a:rPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr><a:t> and </a:t></a:r><a:r><a:rPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="DejaVu Sans Mono" panose="020B0609030804020204" pitchFamily="49" charset="0"/><a:ea typeface="DejaVu Sans Mono" panose="020B0609030804020204" pitchFamily="49" charset="0"/><a:cs typeface="DejaVu Sans Mono" panose="020B0609030804020204" pitchFamily="49" charset="-78"/></a:rPr><a:t>mono</a:t></a:r><a:r><a:rPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr><a:t>.</a:t></a:r><a:br><a:rPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr></a:br><a:r><a:rPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr><a:t>Next line.</a:t></a:r><a:endParaRPr lang="en" sz="1100" kern="100"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:endParaRPr></a:p></p:txBody>
    ),
  )
}

///|
async test "an underline keeps its stroke's colour and thickness" {
  // As layout draws it: set on the element or by a set rule, folded (a
  // thickness keeps the set rule's paint), a thickness in em at the
  // underline's size. Where it is PowerPoint's own (the text's colour,
  // the font's thickness), nothing is written; a hidden underline draws
  // nothing and does not warn.
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#underline(stroke: 1.5pt + red)[red] #underline(stroke: blue)[blue]
      #|#underline(stroke: 2pt)[thick] #underline[plain]
      #|#underline(stroke: 0.1em)[small #text(size: 30pt)[large]]
      #|#hide[#underline(stroke: gradient.linear(red, blue))[hidden]]
      #|#set underline(stroke: green)
      #|#underline[set] #text(size: 20pt)[#underline(stroke: 0.1em)[em]]
    ),
  )
  debug_inspect(warnings, content="[]")
  let xml = slide_xml(deck.unwrap(), 0)
  inspect(
    xml
    .split("<a:r>")
    .drop(1)
    .filter(r => r.contains(" u=\"sng\""))
    .map(r => {
      let r = r.to_owned()
      let text = between(r, "<a:t>", "</a:t>")
      let line = if r.contains("<a:uLn") {
        "<a:uLn" + between(r, "<a:uLn", "/>") + "/>"
      } else {
        ""
      }
      let fill = if r.contains("<a:uFill>") {
        "<a:uFill>" + between(r, "<a:uFill>", "</a:uFill>") + "</a:uFill>"
      } else {
        ""
      }
      "\{text}: \{line}\{fill}"
    })
    .join("\n"),
    content=(
      #|red: <a:uLn w="19050"/><a:uFill><a:solidFill><a:srgbClr val="FF4136"/></a:solidFill></a:uFill>
      #|blue: <a:uFill><a:solidFill><a:srgbClr val="0074D9"/></a:solidFill></a:uFill>
      #|thick: <a:uLn w="25400"/>
      #|plain: 
      #|small : <a:uLn w="13970"/>
      #|large: <a:uLn w="13970"/>
      #|set: <a:uFill><a:solidFill><a:srgbClr val="2ECC40"/></a:solidFill></a:uFill>
      #|em: <a:uLn w="25400"/><a:uFill><a:solidFill><a:srgbClr val="2ECC40"/></a:solidFill></a:uFill>
    ),
  )
}

///|
async test "an underline is where layout draws it, on each run it underlines" {
  // Layout says which text it underlines and with what: a line wrapped
  // under a background underline, a descender the line evades, lowered
  // text keep the stroke; a show rule that replaces the underline leaves
  // none, nor does gradient text with an underline of its own paint, nor
  // a line of no thickness, which leaves the one around it. Text whose
  // marks are raised apart is written once, underlined. In an equation,
  // text is underlined but not glyphs.
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 140pt, height: 300pt, margin: 10pt)
      #|#underline(background: true, stroke: 2pt + red)[A longer first line \ Short]
      #|
      #|#underline(stroke: 2pt + red)[a#text(fill: blue)[g]b]
      #|
      #|#underline(stroke: red + 2pt, evade: false)[up #text(baseline: 2pt)[down]]
      #|
      #|#[#show underline: it => it.body
      #|#underline(stroke: red)[replaced]]
      #|
      #|#text(fill: gradient.linear(red, blue))[#underline[grad]]
      #|
      #|#underline(stroke: 0pt)[none]
      #|
      #|#underline(stroke: 2pt + red)[#text(lang: "ar")[ثنائي]]
      #|
      #|#underline(stroke: 2pt + red)[p̂ hat]
      #|
      #|#underline(stroke: 2pt + red)[outer #underline(stroke: 0pt)[inner]]
      #|
      #|#underline(stroke: 2pt + red)[$x + #box[boxed]$]
    ),
  )
  debug_inspect(
    warnings,
    content=(
      #|[
      #|  "PPTX export does not support gradients on text yet",
      #|  "PowerPoint's equations cannot hold `box`",
      #|  "PowerPoint cannot raise or lower text in a line without making it smaller",
      #|]
    ),
  )
  let xml = slide_xml(deck.unwrap(), 0)
  inspect(
    xml
    .split("<a:r>")
    .drop(1)
    .map(r => {
      let r = r.to_owned()
      let text = between(r, "<a:t>", "</a:t>")
      let u = if r.contains(" u=\"sng\"") { "u" } else { "-" }
      let line = if r.contains("<a:uLn") {
        " <a:uLn" + between(r, "<a:uLn", "/>") + "/>"
      } else {
        ""
      }
      let fill = if r.contains("<a:uFill>") {
        " " + between(between(r, "<a:uFill>", "</a:uFill>"), "val=\"", "\"")
      } else {
        ""
      }
      "\{text}: \{u}\{line}\{fill}"
    })
    .join("\n"),
    content=(
      #|A longer first line: u <a:uLn w="25400"/> FF4136
      #|Short: u <a:uLn w="25400"/> FF4136
      #|a: u <a:uLn w="25400"/> FF4136
      #|g: u <a:uLn w="25400"/> FF4136
      #|b: u <a:uLn w="25400"/> FF4136
      #|up down: u <a:uLn w="25400"/> FF4136
      #|replaced: -
      #|grad: u
      #|none: -
      #|ثنائي: u <a:uLn w="25400"/> FF4136
      #|p̂ hat: u <a:uLn w="25400"/> FF4136
      #|outer inner: u <a:uLn w="25400"/> FF4136
      #|𝑥: -
      #| : -
      #|+: -
      #| : -
      #|boxed: u <a:uLn w="25400"/> FF4136
    ),
  )
}

///|
async test "text properties stay within DrawingML's ranges" {
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 21.37pt)
      #|#set par(hanging-indent: 1em)
      #|#highlight[Highlighted] text that wraps. #lorem(40)
      #|#rotate(360deg)[Full turn] #rotate(-90deg)[Quarter turn]
    ),
  )
  let xml = slide_xml(deck.unwrap(), 0)
  let found = (pattern : String) => {
    let values = []
    let mut rest = xml[:]
    while rest.find(pattern) is Some(i) {
      let after = rest[i + pattern.length():]
      let end = after.find("\"").unwrap_or(0)
      values.push(after[:end].to_owned())
      rest = after
    }
    values
  }
  // PowerPoint draws a highlight opaque: Typst's translucent yellow, on
  // white.
  debug_inspect(
    found("<a:highlight><a:srgbClr val=\""),
    content=(
      #|["FFFE69"]
    ),
  )
  debug_inspect(
    found(" rot=\""),
    content=(
      #|["16200000"]
    ),
  )
  debug_inspect(
    found(" marL=\""),
    content=(
      #|["139700"]
    ),
  )
  debug_inspect(
    found(" indent=\""),
    content=(
      #|["-139700"]
    ),
  )
}

///|
/// The text between the first `before` in `text` and the `after` that
/// follows it.
fn between(text : String, before : String, after : String) -> String {
  guard text.find(before) is Some(at) else { return "" }
  let start = at + before.length()
  let rest = text.clamped_view(start~, end=text.length())
  let end = start + rest.find(after).unwrap_or(rest.length())
  text.clamped_view(start~, end~).to_owned()
}

///|
/// Editable runs with their signed spacing in hundredths of a point.
async fn cjk_runs(body : String) -> String {
  let (deck, _, _) = export_markup(
    "#set text(lang: \"zh\", size: 24pt)\n" + body,
  )
  slide_xml(deck.unwrap(), 0)
  .split("<a:r>")
  .drop(1)
  .map(r => {
    let run = r.to_owned()
    let text = between(run, "<a:t>", "</a:t>")
    let spc = between(run, " spc=\"", "\"")
    if spc == "" {
      text
    } else if spc.has_prefix("-") {
      "[\{text}\{spc}]"
    } else {
      "[\{text}+\{spc}]"
    }
  })
  .join("")
}

///|
async test "a mixed-font title keeps Latin and Chinese on one baseline" {
  // Force the font change with bundled faces. Separate text boxes would
  // let PowerPoint position each run according to its own font metrics.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 540pt, height: 160pt, margin: 24pt)
      #|#set text(size: 42pt, weight: "bold", lang: "zh")
      #|#align(center)[#text(font: "DejaVu Sans Mono")[AI ]时代的软件需求]
    ),
  )
  guard deck.unwrap().slide_at(0).shapes
    is [AutoShape({ text_body: Some({ paragraphs: [p], .. }), .. })] else {
    fail("expected a single title paragraph")
  }
  guard p.content is [RunContent(latin), RunContent(han)] else {
    fail("expected two editable runs")
  }
  assert_eq(p.plain_text(), "AI 时代的软件需求")
  assert_true(latin.properties.latin != han.properties.latin)
  assert_true(
    latin.properties.baseline is None && han.properties.baseline is None,
  )
}

///|
async test "CJK punctuation keeps the compression chosen by layout" {
  // This bundled font's fallback advance is half an em. The shrink is
  // half that advance, so a hard-coded half-em correction would fail.
  inspect(cjk_runs("#align(center)[对吗？]"), content="对吗[？-600]")
  inspect(cjk_runs("#align(right)[对吗？]"), content="对吗[？-600]")
  inspect(cjk_runs("对吗？接着读"), content="对吗？接着读")
  inspect(
    cjk_runs("对吗？#linebreak()是的。"),
    content="对吗[？-600]是的[。-600]",
  )
  inspect(cjk_runs("对吗#text(size: 16pt)[？]"), content="对吗[？-400]")
  inspect(cjk_runs("真的！？"), content="真的[！？-600]")
  inspect(cjk_runs("真的？？？"), content="真的[？？？-600]")
  inspect(
    cjk_runs("出发！！下一站"),
    content="出发[！-600]！下一站",
  )
  inspect(
    cjk_runs("#align(center)[起点#linebreak()（换乘站）]"),
    content="起点（换乘站）",
  )
  inspect(cjk_runs("AI时代。"), content="A[I+600]时代[。-600]")
  inspect(
    cjk_runs("#set text(cjk-latin-spacing: none)\nAI时代。"),
    content="AI时代[。-600]",
  )
  inspect(cjk_runs("#set text(region: \"TW\")\n对吗？"), content="对吗？")
  inspect(cjk_runs("#set text(lang: \"ja\")\n東京？"), content="東京？")
  inspect(cjk_runs("Ready?"), content="Ready?")
}

///|
async test "CJK-Latin spacing stays on the preceding character without inserting spaces" {
  let runs = cjk_runs
  inspect(runs("AI时代 全球10%"), content="A[I+600]时代 全[球+600]10%")
  inspect(runs("A中B"), content="[A中+600]B")
  inspect(runs("#set text(cjk-latin-spacing: none)\nA中B"), content="A中B")
  inspect(runs("AI 时代 10%"), content="AI 时代 10%")
  inspect(runs("AI #linebreak()时代"), content="AI时代")
  inspect(runs("#block(width: 30pt)[AI时代]"), content="AI时代")
  inspect(runs("#block(width: 30pt)[时代AI]"), content="时代AI")
  inspect(
    runs("#set text(tracking: 4pt, cjk-latin-spacing: none)\n全球10"),
    content="全球10",
  )
  inspect(runs("#set text(tracking: 1pt)\n全球10"), content="全[球+600]10")
  inspect(runs("#text(size: 32pt)[中]AI"), content="[中+800]AI")
  inspect(
    runs("#block(width: 120pt)[A中B #linebreak(justify: true)X]"),
    content="[A中+600]BX",
  )
  inspect(
    runs(
      "#set text(cjk-latin-spacing: none)\n#block(width: 120pt)[A中B #linebreak(justify: true)X]",
    ),
    content="A中BX",
  )
  inspect(
    runs(
      "#set par(justify: true)\n#context block(width: measure([A中B]).width - 3pt)[A中B]",
    ),
    content="[A中+450]B",
  )
  // Breaking the styled run at a hyphenation point requires reshaping.
  inspect(
    runs(
      "#set text(lang: \"en\", size: 15pt, hyphenate: true)\n#block(width: 45pt)[#text(fill: red)[different]中]",
    ),
    content="differ\u{AD}en[t+375]中",
  )
}

///|
/// The type of each slide's layout, as its part names it.
fn layout_types(deck : @presentation.Presentation) -> Array[String] raise {
  let parts = deck.opc_package()
  let types = []
  for i in 1..<=deck.slide_count() {
    let rels = parts.require_part("/ppt/slides/_rels/slide\{i}.xml.rels").text()
    let target = between(rels, "../slideLayouts/", "\"")
    let layout = parts.require_part("/ppt/slideLayouts/" + target).text()
    types.push(between(layout, "type=\"", "\""))
  }
  types
}

///|
async test "slide titles go in the title placeholder of their layout" {
  // Pages with a title and pages without, in runs, keep their order.
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 225pt, margin: 20pt)
      #|#title[The deck]
      #|#pagebreak()
      #|Text first.
      #|= Not a title
      #|#pagebreak()
      #|= One
      #|Body.
      #|#pagebreak()
      #|= Two
      #|#pagebreak()
      #|No title here.
      #|#pagebreak()
      #|= Three
    ),
  )
  debug_inspect(warnings, content="[]")
  let deck = deck.unwrap()
  debug_inspect(
    layout_types(deck),
    content=(
      #|["title", "blank", "titleOnly", "titleOnly", "blank", "titleOnly"]
    ),
  )
  let titles = deck
    .slides()
    .map(slide => {
      slide.shapes.map(shape => {
        guard shape is AutoShape(auto) else { return "other" }
        let text = auto.text_body
          .map(body => body.paragraphs.map(p => p.plain_text()).join(" | "))
          .unwrap_or("")
        match auto.placeholder {
          Some(ph) => "\{auto.name} <\{ph.ph_type}> \{text}"
          None => "\{auto.name} \{text}"
        }
      })
    })
  debug_inspect(
    titles,
    content=(
      #|[
      #|  ["Title 1 <ctrTitle> The deck"],
      #|  ["TextBox 1 Text first.", "TextBox 2 Not a title"],
      #|  ["Title 1 <title> One", "TextBox 2 Body."],
      #|  ["Title 1 <title> Two"],
      #|  ["TextBox 1 No title here."],
      #|  ["Title 1 <title> Three"],
      #|]
    ),
  )
}

///|
async test "a title placeholder sets what its layout and master would" {
  // Neither bold nor italic, left aligned, no space around and no bullet,
  // and no geometry of its own: PowerPoint places it by its transform.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 225pt, margin: 20pt)
      #|#show heading: set text(weight: "regular")
      #|= Plain title
    ),
  )
  let xml = slide_xml(deck.unwrap(), 0)
  let shape = between(xml, "name=\"Title 1\"", "</p:sp>")
  inspect(
    between(shape, "<p:nvPr>", "</p:nvPr>") +
    "\n" +
    shape.contains("prstGeom").to_string() +
    "\n" +
    text_body_xml(xml, "Title 1"),
    content=(
      #|<p:ph type="title"/>
      #|false
      #|<p:txBody><a:bodyPr wrap="square" lIns="0" tIns="0" rIns="0" bIns="0" anchor="t"><a:noAutofit/></a:bodyPr><a:lstStyle/><a:p><a:pPr marL="0" indent="0" algn="l" rtl="0"><a:lnSpc><a:spcPts val="2000"/></a:lnSpc><a:spcBef><a:spcPts val="0"/></a:spcBef><a:spcAft><a:spcPts val="0"/></a:spcAft><a:buNone/></a:pPr><a:r><a:rPr lang="en" sz="1540" spc="0" kern="100" b="0" i="0" u="none" strike="noStrike" baseline="0" cap="none"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:rPr><a:t>Plain title</a:t></a:r><a:endParaRPr lang="en" sz="1540" spc="0" kern="100" b="0" i="0" u="none" strike="noStrike" baseline="0" cap="none"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:endParaRPr></a:p></p:txBody>
    ),
  )
}

///|
async test "list markers become bullets and numbers PowerPoint keeps counting" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|- #text(fill: red)[Red] item
      #|  - Nested
      #|#set enum(numbering: "a)")
      #|+ First
      #|+ Second
    ),
  )
  debug_inspect(warnings, content="[]")
  let xml = slide_xml(deck.unwrap(), 0)
  inspect(
    ["TextBox 1", "TextBox 2"]
    .map(name => paragraph_properties(xml, name))
    .join("\n"),
    content=(
      #|<a:pPr marL="118885" indent="-118885"><a:lnSpc><a:spcPts val="1400"/></a:lnSpc><a:buClr><a:srgbClr val="000000"/></a:buClr><a:buChar char="•"/></a:pPr>
      #|<a:pPr lvl="1" marL="241122" indent="-122237"><a:lnSpc><a:spcPts val="1400"/></a:lnSpc><a:buChar char="‣"/></a:pPr>
      #|<a:pPr marL="180353" indent="-180353"><a:lnSpc><a:spcPts val="1400"/></a:lnSpc><a:buAutoNum type="alphaLcParenR"/></a:pPr>
      #|<a:pPr marL="180353" indent="-180353"><a:lnSpc><a:spcPts val="1400"/></a:lnSpc><a:buAutoNum type="alphaLcParenR"/></a:pPr>
    ),
  )
}

///|
async test "a bullet's font carries the hints of its character's slot" {
  // An Arabic digit in a font of its own: the bullet's font is for Arabic,
  // as a run's complex-script font would be.
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#list(marker: text(font: "DejaVu Sans Mono", lang: "ar")[١])[First]
      #|#list(marker: text(font: "DejaVu Sans Mono")[--])[Second]
    ),
  )
  debug_inspect(warnings, content="[]")
  let xml = slide_xml(deck.unwrap(), 0)
  inspect(
    xml
    .split("<a:buFont")
    .drop(1)
    .map(f => "<a:buFont" + between(f.to_owned(), "", "/>") + "/>")
    .join("\n"),
    content=(
      #|<a:buFont typeface="DejaVu Sans Mono" panose="020B0609030804020204" pitchFamily="49" charset="-78"/>
      #|<a:buFont typeface="DejaVu Sans Mono" panose="020B0609030804020204" pitchFamily="49" charset="0"/>
    ),
  )
}

///|
/// The paragraph properties of a shape's text, one paragraph a line.
fn paragraph_properties(xml : String, name : String) -> String {
  text_body_xml(xml, name)
  .split("<a:pPr")
  .drop(1)
  .map(p => "<a:pPr" + between(p.to_owned(), "", "</a:pPr>") + "</a:pPr>")
  .join("\n")
}

///|
async test "centred text seated in a card keeps its centre" {
  // A card with more room on one side (beside an accent stripe) holds its
  // centred, wrapped text only if the text loses as much room on both
  // sides: else every line moves.
  let (deck, _, errors) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#set text(48pt)
      #|#rect(width: 300pt, height: 200pt, radius: 32pt, fill: yellow, inset: (left: 24pt, right: 10pt, y: 32pt))[
      #|  #align(center)[Launch event in London]
      #|]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(errors.length(), content="0")
  let xml = slide_xml(deck, 0)
  let number = (text : String) => {
    text.iter().fold(init=0, (n, c) => n * 10 + (c.to_int() - '0'.to_int()))
  }
  // The shape with the text: the card's, seated.
  let xml = xml
    .split("<p:sp>")
    .filter(sp => sp.contains("Launch"))
    .map(sp => sp.to_owned())
    .collect()
    .join("")
  let body = between(xml, "<a:bodyPr", ">")
  let inset = (name : String) => number(between(body, name + "=\"", "\""))
  let off = between(xml, "<a:off x=\"", "\"")
  let ext = between(xml, "<a:ext cx=\"", "\"")
  let centre = number(off) + (number(ext) + inset("lIns") - inset("rIns")) / 2
  // The text's centre is the room's in the card (20pt + 157pt), within
  // a quarter point; both insets lose as much.
  inspect((centre - 177 * 12700).abs() < 3175, content="true")
  inspect(inset("lIns") - 177800 + inset("rIns"), content="0")
}

///|
async test "shapes are PowerPoint's shapes, with their text and in drawing order" {
  let (deck, warnings, errors) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#block(fill: luma(230), stroke: 1pt + blue, inset: 8pt, radius: 6pt)[In a block]
      #|#place(dx: 200pt, dy: 0pt, circle(radius: 20pt, fill: gradient.linear(red, blue, space: rgb)))
      #|#place(dx: 250pt, dy: 0pt, line(end: (40pt, 30pt), stroke: (thickness: 2pt, dash: "dashed", cap: "round")))
      #|#place(dx: 300pt, dy: 0pt, polygon(fill: green, (0pt, 0pt), (30pt, 0pt), (15pt, 25pt)))
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(errors.length(), content="0")
  debug_inspect(
    warnings,
    content=(
      #|[]
    ),
  )
  let xml = slide_xml(deck, 0)
  let tree = between(xml, "<p:spTree>", "</p:spTree>")
  // Each shape's name and geometry, in order.
  let names = tree
    .split("<p:cNvPr ")
    .drop(1)
    .map(s => between(s.to_owned(), "name=\"", "\""))
    .collect()
  inspect(
    names.join(", "),
    content=(
      #|, Rounded Rectangle 1, Oval 2, Straight Connector 3, Freeform 4
    ),
  )
  let block = between(tree, "<p:sp>", "</p:sp>")
  inspect(
    between(block, "<a:prstGeom", "</a:prstGeom>"),
    content=(
      #| prst="roundRect"><a:avLst><a:gd name="adj" fmla="val 23668"/></a:avLst>
    ),
  )
  inspect(
    between(block, "<a:ln", "</a:ln>"),
    content=(
      #| w="12700" cap="flat"><a:solidFill><a:srgbClr val="0074D9"/></a:solidFill><a:prstDash val="solid"/><a:miter lim="400000"/>
    ),
  )
  inspect(
    between(block, "<a:bodyPr", ">"),
    content=(
      #| wrap="none" lIns="81141" tIns="33365" rIns="81141" bIns="43041" anchor="t"
    ),
  )
  let line = between(tree, "<p:cxnSp>", "</p:cxnSp>")
  inspect(
    between(line, "<a:ln", "</a:ln>"),
    content=(
      #| w="25400" cap="rnd"><a:solidFill><a:srgbClr val="000000"/></a:solidFill><a:custDash><a:ds d="250000" sp="50000"/></a:custDash><a:miter lim="400000"/>
    ),
  )
  inspect(
    between(tree, "<a:custGeom>", "</a:custGeom>"),
    content=(
      #|<a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/><a:rect l="l" t="t" r="r" b="b"/><a:pathLst><a:path w="381000" h="317500" stroke="0" extrusionOk="0"><a:moveTo><a:pt x="0" y="0"/></a:moveTo><a:lnTo><a:pt x="381000" y="0"/></a:lnTo><a:lnTo><a:pt x="190500" y="317500"/></a:lnTo><a:close/></a:path></a:pathLst>
    ),
  )
}

///|
async test "a title in a coloured bar is a title placeholder filled as the bar" {
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 960pt, height: 540pt, margin: (x: 0pt, top: 0pt, bottom: 40pt))
      #|#block(width: 100%, fill: navy, inset: (x: 40pt, y: 20pt))[#text(fill: white)[= Results]]
      #|#pad(x: 40pt)[Body text.]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let title = between(slide_xml(deck, 0), "<p:sp>", "</p:sp>")
  inspect(
    between(title, "<p:nvPr>", "</p:nvPr>"),
    content=(
      #|<p:ph type="title"/>
    ),
  )
  inspect(
    between(title, "<p:spPr>", "</p:spPr>"),
    content=(
      #|<a:xfrm><a:off x="0" y="0"/><a:ext cx="12192000" cy="634149"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="001F3F"/></a:solidFill><a:ln><a:noFill/></a:ln>
    ),
  )
}

///|
async test "radial fills, mirrored shapes and open freeforms are PowerPoint's own" {
  let (deck, _, errors) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#place(rect(width: 60pt, height: 40pt, fill: gradient.radial(white, red, center: (30%, 40%), space: rgb)))
      #|#place(dx: 100pt, scale(x: -100%, rect(width: 60pt, height: 30pt, fill: blue)))
      #|#place(dx: 200pt, curve(stroke: 2pt + green, curve.move((0pt, 0pt)), curve.cubic((10pt, -20pt), (30pt, 20pt), (40pt, 0pt))))
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(errors.length(), content="0")
  let xml = slide_xml(deck, 0)
  let shapes = between(xml, "<p:spTree>", "</p:spTree>")
    .split("<p:sp>")
    .drop(1)
    .map(s => s.to_owned())
    .collect()
  // Typst's radius is half the box's, PowerPoint's path reaches the
  // farthest corner from the focus.
  inspect(
    between(shapes[0], "<a:gradFill", "</a:gradFill>"),
    content=(
      #| rotWithShape="1"><a:gsLst><a:gs pos="0"><a:srgbClr val="FFFFFF"/></a:gs><a:gs pos="54233"><a:srgbClr val="FF4136"/></a:gs></a:gsLst><a:path path="circle"><a:fillToRect l="30000" t="40000" r="70000" b="60000"/></a:path>
    ),
  )
  inspect(
    between(shapes[1], "<a:xfrm", "</a:xfrm>"),
    content=(
      #| flipH="1"><a:off x="1524000" y="254000"/><a:ext cx="762000" cy="381000"/>
    ),
  )
  // Control points may lie outside the box, which is the curve's.
  inspect(
    between(shapes[2], "<a:xfrm>", "</a:pathLst>"),
    content=(
      #|<a:off x="2794000" y="180677"/><a:ext cx="508000" cy="146647"/></a:xfrm><a:custGeom><a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/><a:rect l="l" t="t" r="r" b="b"/><a:pathLst><a:path w="508000" h="146647" fill="none" extrusionOk="0"><a:moveTo><a:pt x="0" y="73323"/></a:moveTo><a:cubicBezTo><a:pt x="127000" y="-180677"/><a:pt x="381000" y="327323"/><a:pt x="508000" y="73323"/></a:cubicBezTo></a:path>
    ),
  )
}

///|
async test "pictures embed their media once, cropped, rounded and linked" {
  let (deck, warnings, errors) = export_markup(
    (
      #|#set page(width: 400pt, height: 300pt, margin: 20pt)
      #|#let dot = bytes((255, 0, 0, 0, 0, 255))
      #|#let img(..args) = image(dot, format: (encoding: "rgb8", width: 2, height: 1), ..args)
      #|#box(clip: true, radius: 4pt, img(width: 40pt))
      #|#link("https://typst.app", img(width: 40pt, height: 40pt, fit: "cover"))
      #|#image(bytes("<svg xmlns='http://www.w3.org/2000/svg' width='20' height='10'><rect width='20' height='10' fill='green'/></svg>"), width: 40pt)
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(errors.length(), content="0")
  debug_inspect(warnings, content="[]")
  let xml = slide_xml(deck, 0)
  let pictures = xml.split("<p:pic>").drop(1).map(s => s.to_owned()).collect()
  inspect(pictures.length(), content="3")
  // One image, embedded once.
  let embed = (pic : String) => between(pic, "r:embed=\"", "\"")
  inspect(embed(pictures[0]) == embed(pictures[1]), content="true")
  inspect(
    between(pictures[0], "<p:cNvPr", ">"),
    content=(
      #| id="2" name="Picture 1"/
    ),
  )
  inspect(
    between(pictures[0], "<a:prstGeom", "</a:prstGeom>"),
    content=(
      #| prst="roundRect"><a:avLst><a:gd name="adj" fmla="val 20000"/></a:avLst>
    ),
  )
  inspect(
    between(pictures[1], "<a:srcRect", "/>"),
    content=(
      #| l="25000" t="0" r="25000" b="0"
    ),
  )
  inspect(
    between(pictures[1], "<a:hlinkClick", ">"),
    content=(
      #| r:id="rId5"/
    ),
  )
  debug_inspect(
    deck.hyperlink_target(
      0,
      between(pictures[1], "<a:hlinkClick r:id=\"", "\""),
    ),
    content=(
      #|Some(ExternalUrl("https://typst.app"))
    ),
  )
  inspect(
    between(pictures[2], "<a:blip ", "</a:blip>"),
    content=(
      #|r:embed="rId3"><a:extLst><a:ext uri="{96DAC541-7B7A-43D3-8B79-37D633B846F1}"><asvg:svgBlip xmlns:asvg="http://schemas.microsoft.com/office/drawing/2016/SVG/main" r:embed="rId4"/></a:ext></a:extLst>
    ),
  )
}

///|
async test "a table is a graphic frame with PowerPoint's table, spans and borders" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|#table(
      #|  columns: (60pt, 60pt, 60pt),
      #|  fill: (x, y) => if y == 0 { blue },
      #|  table.header(table.cell(rowspan: 2)[A], table.cell(colspan: 2)[B]),
      #|  [c], [d],
      #|)
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let frame = between(xml, "<p:graphicFrame>", "<a:tblGrid>")
  inspect(
    [
      between(frame, "<p:cNvPr ", "/>"),
      between(frame, "<p:xfrm>", "</p:xfrm>"),
      between(frame, "<a:tblPr", "</a:tblPr>"),
      between(xml, "<a:tblGrid>", "</a:tblGrid>"),
    ].join("\n"),
    content=(
      #|id="2" name="Table 1"
      #|<a:off x="254000" y="254000"/><a:ext cx="2286000" cy="564845"/>
      #| firstRow="1"><a:tableStyleId>{2D5ABB26-0587-4C30-8999-92F81FD0307C}</a:tableStyleId>
      #|<a:gridCol w="762000"/><a:gridCol w="762000"/><a:gridCol w="762000"/>
    ),
  )
  // Each slot: its spans or merges, its text and its fill.
  let rows = xml
    .split("<a:tr ")
    .drop(1)
    .map(row => {
      row
      .to_owned()
      .split("</a:tc>")
      .filter(cell => cell.contains("<a:tc"))
      .map(cell => {
        let attrs = between(cell.to_owned(), "<a:tc", ">")
        let text = cell
          .split("<a:t>")
          .drop(1)
          .map(t => between(t.to_owned(), "", "</a:t>"))
          .collect()
          .join("")
        let fill = if cell.contains(
            "<a:srgbClr val=\"0074D9\"/></a:solidFill></a:tcPr>",
          ) {
          " blue"
        } else {
          ""
        }
        "[\{attrs.trim()}|\{text}\{fill}]"
      })
      .collect()
      .join(" ")
    })
  inspect(
    rows.collect().join("\n"),
    content=(
      #|[rowSpan="2"|A blue] [gridSpan="2"|B blue] [hMerge="1"|]
      #|[vMerge="1"|] [|] [|]
      #|[|c] [|d] [|]
    ),
  )
}

///|
async test "a table's cells carry PowerPoint's merges, margins, anchors and borders" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|#table(
      #|  columns: (60pt, 60pt, 60pt),
      #|  rows: (20pt, 20pt, 30pt),
      #|  inset: 8pt,
      #|  stroke: (x, y) => if y == 2 { (top: 2pt + red) },
      #|  table.cell(colspan: 2, rowspan: 2, align: horizon)[Big], [r0], [r1],
      #|  table.cell(align: bottom)[a], [], [c],
      #|)
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  // Each slot: its attributes, its margins and anchor, and its borders. A
  // merged cell's first slot has the borders of its area's edges, the only
  // ones PowerPoint draws for it.
  let rows = xml
    .split("<a:tr ")
    .drop(1)
    .map(row => {
      row
      .to_owned()
      .split("</a:tc>")
      .filter(cell => cell.contains("<a:tc"))
      .map(cell => {
        let cell = cell.to_owned()
        let attrs = between(cell, "<a:tc", ">").trim()
        let pr = between(cell, "<a:tcPr", ">")
        let lines = ["L", "R", "T", "B"]
          .filter(side => cell.contains("<a:ln\{side} w=\"25400\""))
          .join("")
        "[\{attrs}|\{pr.trim()}|\{lines}]"
      })
      .collect()
      .join("\n")
    })
  inspect(
    rows.collect().join("\n--\n"),
    content=(
      #|[gridSpan="2" rowSpan="2"|marL="101600" marT="101600" marR="101600" marB="114452" anchor="ctr"|B]
      #|[rowSpan="2" hMerge="1"|marL="0" marT="0" marR="0" marB="0"|]
      #|[|marL="101600" marT="53823" marR="101600" marB="24917" anchor="t"|]
      #|--
      #|[gridSpan="2" vMerge="1"|marL="0" marT="0" marR="0" marB="0"|B]
      #|[hMerge="1" vMerge="1"|marL="0" marT="0" marR="0" marB="0"|B]
      #|[|marL="101600" marT="53823" marR="101600" marB="24917" anchor="t"|B]
      #|--
      #|[|marL="101600" marT="101600" marR="101600" marB="66675" anchor="b"|T]
      #|[|marL="0" marT="0" marR="0" marB="0" anchor="t"|T]
      #|[|marL="101600" marT="53823" marR="101600" marB="101600" anchor="t"|T]
    ),
  )
  // An empty cell's paragraph is a 1pt end mark, with no run.
  let last_row = xml.split("<a:tr ").collect()[3].to_owned()
  let empty = last_row.split("</a:tc>").collect()[1].to_owned()
  inspect(
    between(empty, "<a:txBody>", "</a:txBody>"),
    content=(
      #|<a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr sz="100"/></a:p>
    ),
  )
}

///|
async test "a merged cell has the lines along its edges, even part of one" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|#table(
      #|  columns: (60pt, 60pt, 60pt),
      #|  stroke: none,
      #|  [a], [b], [c],
      #|  table.cell(colspan: 2)[wide], [d],
      #|  table.hline(start: 1, end: 2, stroke: 2pt),
      #|  table.vline(x: 2, start: 1, stroke: 2pt),
      #|)
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let last_row = xml.split("<a:tr ").collect()[2].to_owned()
  let wide = last_row.split("</a:tc>").collect()[0].to_owned()
  // The line under the second column and the one at the span's right are
  // the merged cell's, as PowerPoint draws only those of its first slot.
  inspect(
    ["L", "R", "T", "B"]
    .filter(side => wide.contains("<a:ln\{side} w=\"25400\""))
    .join(""),
    content="RB",
  )
}

///|
async test "a link in a table's cell is a hyperlink" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|#table(columns: 2, [Docs], [See #link("https://typst.app")[typst.app].])
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let cell = between(slide_xml(deck, 0), "<a:t>Docs</a:t>", "</a:tbl>")
  debug_inspect(
    deck.hyperlink_target(0, between(cell, "<a:hlinkClick r:id=\"", "\"")),
    content=(
      #|Some(ExternalUrl("https://typst.app"))
    ),
  )
}

///|
async test "a link keeps its colour and has no underline Typst didn't draw" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|Go to #text(fill: rgb("#1b4b8f"), link("https://typst.app")[the site]),
      #|or #underline(link("https://typst.app")[here]).
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let site = between(xml, "<a:t>Go to </a:t>", "<a:t>the site</a:t>")
  // The run's own colour, an underline without fill, and the colour
  // extension in the hyperlink.
  inspect(
    between(site, "<a:solidFill>", "</a:solidFill>"),
    content="<a:srgbClr val=\"1B4B8F\"/>",
  )
  inspect(site.contains("<a:uFill><a:noFill/></a:uFill>"), content="true")
  inspect(
    between(site, "<a:extLst>", "</a:extLst>"),
    content=(
      #|<a:ext uri="{A12FA001-AC4F-418D-AE19-62706E023703}"><ahyp:hlinkClr xmlns:ahyp="http://schemas.microsoft.com/office/drawing/2018/hyperlinkcolor" val="tx"/></a:ext>
    ),
  )
  // Typst's underline is kept, so its fill is left alone.
  let here = between(xml, "<a:t>, or </a:t>", "<a:t>here</a:t>")
  inspect(here.contains("u=\"sng\""), content="true")
  inspect(here.contains("uFill"), content="false")
  inspect(here.contains("val=\"tx\""), content="true")
  // Text that isn't a link has neither.
  let plain = between(xml, "<a:r>", "<a:t>Go to </a:t>")
  inspect(
    plain.contains("uFill") || plain.contains("hlinkClr"),
    content="false",
  )
}

///|
async test "a paragraph that ends in a link ends without its link properties" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|See #link("https://typst.app")[the site]
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  inspect(xml.contains("<a:endParaRPr"), content="true")
  let end = between(xml, "<a:endParaRPr", "</a:p>")
  inspect(end.contains("uFill"), content="false")
  inspect(end.contains("hlinkClick"), content="false")
  // The link itself keeps both.
  let link = between(xml, "<a:t>See </a:t>", "<a:t>the site</a:t>")
  inspect(link.contains("<a:uFill><a:noFill/></a:uFill>"), content="true")
  inspect(link.contains("val=\"tx\""), content="true")
}

///|
async test "a line break after a link has no link properties" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|See #link("https://typst.app")[the site] \
      #|next line
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  inspect(xml.contains("<a:br>"), content="true")
  let br = between(xml, "<a:br>", "</a:br>")
  inspect(br.contains("uFill"), content="false")
  inspect(br.contains("hlinkClick"), content="false")
  // Only the link's own run refers to it.
  inspect(xml.split("<a:hlinkClick").count() - 1, content="1")
}

///|
async test "an equation is PowerPoint's, with its text for other viewers" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 20pt)
      #|#set text(fill: rgb("#1b4b8f"))
      #|Area $A = pi r^2$ here.
      #|$ x = (-b plus.minus sqrt(b^2 - 4 a c)) / (2 a) $
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  // One shape, written twice: with its equations, and with their text.
  inspect(xml.split("<mc:AlternateContent").count() - 1, content="1")
  let choice = between(xml, "<mc:Choice", "</mc:Choice>")
  let fallback = between(xml, "<mc:Fallback>", "</mc:Fallback>")
  inspect(choice.split("<a14:m>").count() - 1, content="2")
  inspect(
    choice.contains("<m:oMathPara>"),
    content=(
      #|false
    ),
  )
  // A run of an equation: Cambria Math at the size and colour of its text.
  inspect(
    between(choice, "<m:r>", "</m:r>"),
    content=(
      #|<a:rPr lang="en" sz="1100" b="0" i="1"><a:solidFill><a:srgbClr val="1B4B8F"/></a:solidFill><a:latin typeface="Cambria Math"/><a:cs typeface="Cambria Math"/></a:rPr><m:t>A=π</m:t>
    ),
  )
  inspect(fallback.contains("a14:m"), content="false")
  inspect(
    fallback
    .split("<a:t>")
    .drop(1)
    .map(t => between(t.to_owned(), "", "</a:t>"))
    .collect()
    .join(" | "),
    content=(
      #|Area  | 𝐴 = 𝜋𝑟² |  here. | 𝑥 = (−𝑏±√(𝑏²−4𝑎𝑐))/(2𝑎)
    ),
  )
}

///|
async test "merged subslides appear on clicks, with notes, sections and links" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 200pt, height: 300pt, margin: 10pt)
      #|#let mark(n) = [#metadata((t: "NewSlide")) <pdfpc>#metadata((t: "LogicalSlide", v: n)) <pdfpc>]
      #|#let upto(step, at, body) = if step >= at { body } else { hide(body) }
      #|#for step in (1, 2, 3) {
      #|  mark(1)
      #|  [= Intro]
      #|  [== Plan]
      #|  link((page: 3, x: 0pt, y: 0pt))[First.]
      #|  parbreak()
      #|  upto(step, 2)[Second.]
      #|  upto(step, 3)[#rect(fill: red)[Box]]
      #|  [#metadata((t: "Note", v: "Go slowly.")) <pdfpc>]
      #|  pagebreak(weak: true)
      #|}
      #|#mark(2)
      #|== Next
      #|#link((page: 2, x: 0pt, y: 0pt))[Back.]
    ),
    options=@pptx.PptxOptions::new(merge_subslides=true),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  inspect(deck.slide_count(), content="2")
  debug_inspect(
    deck.sections(),
    content=(
      #|[{ title: "Intro", start: 0 }]
    ),
  )
  // Notes slides are in the package's order: one per slide here.
  let notes = deck
    .notes_slides()
    .map(notes => {
      let xml = @utf8.decode(Bytes::from_array(notes.serialize()))
      between(xml, "<a:t>", "</a:t>")
    })
  debug_inspect(notes, content="[\"Go slowly.\"]")
  let first = slide_xml(deck, 0)
  inspect(
    between(first, "<p:cNvPr id=\"4\"", "</p:sp>").contains(
      "<a:t>Second.</a:t>",
    ),
    content="true",
  )
  // The second paragraph of the text, then the box, each on a click.
  inspect(
    first.contains("<p:bldP spid=\"4\" grpId=\"1\" build=\"p\"/>"),
    content="true",
  )
  inspect(
    between(first, "<p:pRg ", "/>"),
    content=(
      #|st="1" end="1"
    ),
  )
  inspect(first.contains("<p:spTgt spid=\"5\"/>"), content="true")
  // A link to another page of the slide goes nowhere; one from the next
  // slide goes to it.
  inspect(first.contains("hlinkClick"), content="false")
  let second = slide_xml(deck, 1)
  debug_inspect(
    deck.hyperlink_target(1, between(second, "<a:hlinkClick r:id=\"", "\"")),
    content=(
      #|Some(InternalSlide(0))
    ),
  )
}

///|
async test "selected pages become the slides, and links to the others go nowhere" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 200pt, height: 120pt, margin: 10pt)
      #|One.
      #|#pagebreak()
      #|Two.
      #|#pagebreak()
      #|#link((page: 1, x: 0pt, y: 0pt))[Back to one.]
      #|#link((page: 2, x: 0pt, y: 0pt))[Back to two.]
    ),
    options=@pptx.PptxOptions::new(
      pages=@library.PageRanges([{ start: Some(2), end: None, }]),
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  inspect(deck.slide_count(), content="2")
  let second = slide_xml(deck, 1)
  // Only the link to page 2, now slide 1, is left.
  inspect(second.split("<a:hlinkClick ").count() - 1, content="1")
  debug_inspect(
    deck.hyperlink_target(1, between(second, "<a:hlinkClick r:id=\"", "\"")),
    content=(
      #|Some(InternalSlide(0))
    ),
  )
}

///|
/// The pdfpc marks of a step of a logical slide, as touying writes them.
let step_marks : String =
  #|#let mark(n, step) = [#metadata((t: "NewSlide")) <pdfpc>#metadata((t: "Overlay", v: step - 1)) <pdfpc>#metadata((t: "LogicalSlide", v: n)) <pdfpc>]
  #|#set page(width: 200pt, height: 120pt, margin: 10pt)

///|
async test "selected pages and merged steps: links keep their pages" {
  // Pages 1, 3, 4 and 5: the steps on pages 4 and 5 link to page 3, which
  // is exported, and stay links once merged.
  let (deck, warnings, _) = export_markup(
    step_marks +
    "\n" +
    (
      #|#mark(1, 1) One.
      #|#pagebreak()
      #|#mark(2, 1) Two.
      #|#pagebreak()
      #|#mark(3, 1) Three.
      #|#pagebreak()
      #|#mark(4, 1) Four. #link((page: 3, x: 0pt, y: 0pt))[Back.]
      #|#pagebreak()
      #|#mark(4, 2) Four. #link((page: 3, x: 0pt, y: 0pt))[Back.]
      #|
      #|More.
    ),
    options=@pptx.PptxOptions::new(
      merge_subslides=true,
      pages=@library.PageRanges([
        { start: Some(1), end: Some(1), },
        { start: Some(3), end: None, },
      ]),
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  inspect(deck.slide_count(), content="3")
  let merged = slide_xml(deck, 2)
  inspect(merged.split("<a:hlinkClick ").count() - 1, content="1")
  debug_inspect(
    deck.hyperlink_target(2, between(merged, "<a:hlinkClick r:id=\"", "\"")),
    content=(
      #|Some(InternalSlide(1))
    ),
  )
}

///|
async test "steps are not merged across a page left out" {
  // Three steps that merge, each adding a paragraph.
  let markup = step_marks +
    "\n" +
    (
      #|#mark(1, 1) A.
      #|#pagebreak()
      #|#mark(1, 2) A.
      #|
      #|B.
      #|#pagebreak()
      #|#mark(1, 3) A.
      #|
      #|B.
      #|
      #|C.
    )
  let slides = (pages : @library.PageRanges?) => {
    let (deck, _, _) = export_markup(
      markup,
      options=@pptx.PptxOptions::new(merge_subslides=true, pages?),
    )
    deck.unwrap().slide_count()
  }
  inspect(slides(None), content="1")
  // Without the middle step, the first and the last stay apart.
  inspect(
    slides(
      Some(
        @library.PageRanges([
          { start: Some(1), end: Some(1), },
          { start: Some(3), end: Some(3), },
        ]),
      ),
    ),
    content="2",
  )
}

///|
async test "a link to a page after the selection goes nowhere" {
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 200pt, height: 120pt, margin: 10pt)
      #|#link((page: 2, x: 0pt, y: 0pt))[Ahead.]
      #|#pagebreak()
      #|Two.
    ),
    options=@pptx.PptxOptions::new(
      pages=@library.PageRanges([{ start: Some(1), end: Some(1), }]),
    ),
  )
  debug_inspect(warnings, content="[]")
  guard deck is Some(deck) else { fail("no deck") }
  inspect(deck.slide_count(), content="1")
  inspect(slide_xml(deck, 0).contains("hlinkClick"), content="false")
}

///|
async test "an equation broken across pages is told by all its rows" {
  // Its rows on pages left out still tell which lines the selected page
  // holds: the part there is an equation.
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 200pt, height: 40pt, margin: 10pt)
      #|#show math.equation: set block(breakable: true)
      #|$ a + b \ c + d $
    ),
    options=@pptx.PptxOptions::new(
      pages=@library.PageRanges([{ start: Some(1), end: Some(1), }]),
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(deck.slide_count(), content="1")
  inspect(slide_xml(deck, 0).contains("m:oMath"), content="true")
  inspect(warnings.iter().any(w => w.contains("which lines")), content="false")
}

///|
async test "a selection of no pages" {
  // A deck without slides, which PowerPoint opens, as `--pages` past the
  // end exports no images for PNG.
  let (deck, warnings, errors) = export_markup(
    (
      #|#set page(width: 200pt, height: 120pt)
      #|One.
    ),
    options=@pptx.PptxOptions::new(
      pages=@library.PageRanges([{ start: Some(5), end: Some(6), }]),
    ),
  )
  debug_inspect(
    (warnings, errors),
    content=(
      #|([], [])
    ),
  )
  debug_inspect(
    deck.map(deck => deck.slide_count()),
    content=(
      #|Some(0)
    ),
  )
}

///|
async test "pages left out are not reported on" {
  let markup =
    #|#set page(width: 200pt, height: 200pt)
    #|#overline[One.]
    #|#pagebreak()
    #|Two.
  let (_, all, _) = export_markup(markup)
  inspect(all.length() > 0, content="true")
  let (_, selected, _) = export_markup(
    markup,
    options=@pptx.PptxOptions::new(
      pages=@library.PageRanges([{ start: Some(2), end: None, }]),
    ),
  )
  debug_inspect(selected, content="[]")
}

///|
async test "text of a negative size gets a box of a positive size" {
  // Typst draws it turned; PowerPoint takes no negative sizes.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 200pt, height: 120pt)
      #|#set text(-10pt)
      #|Turned.
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  inspect(xml.contains("cy=\"-") || xml.contains("cx=\"-"), content="false")
  inspect(xml.contains("<a:t>Turned.</a:t>"), content="true")
}

///|
async test "a bibliography's labels stay text before its entries" {
  let files : Map[String, Bytes] = {
    "/refs.bib": (
      #|@article{a, title={First}, author={Ann}, journal={J}, year={2020}}
      #|@article{b, title={Second}, author={Bob}, journal={J}, year={2021}}
    )
    |> @utf8.encode,
  }
  let (deck, warnings, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt)
      #|See @a and @b.
      #|#bibliography("refs.bib", title: none)
    ),
    files~,
  )
  guard deck is Some(deck) else { fail("no deck") }
  debug_inspect(warnings, content="[]")
  let xml = slide_xml(deck, 0)
  // Each entry hangs from its label, as a person types a reference list.
  inspect(xml.contains("<a:t>[1]\tAnn, “First,” </a:t>"), content="true")
  inspect(xml.contains("<a:t>[2]\tBob, “Second,” </a:t>"), content="true")
  inspect(xml.contains("indent=\"-"), content="true")
}

///|
async test "the space above a display equation is the space after the paragraph above" {
  // PowerPoint ignores the space before a display equation (measured in
  // PowerPoint 16.115), so a gap above one is written below the paragraph
  // above it, whether that is text or another equation.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt)
      #|Before.
      #|$ x = vec(1, 2) $
      #|$ y = 1 / 2 $
      #|After.
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let main = match xml.find("<mc:Fallback>") {
    Some(at) => xml.exact_view(start=0, end=at).to_owned()
    None => xml
  }
  let spacing = main
    .split("<a:p>")
    .drop(1)
    .map(p => {
      let p = p.to_owned()
      let kind = if p.contains("m:oMathPara") { "equation" } else { "text" }
      let before = if p.contains("<a:spcBef>") { " before" } else { "" }
      let after = if p.contains("<a:spcAft>") { " after" } else { "" }
      let line = if p.contains("<a:spcPct") { " relative" } else { " exact" }
      kind + line + before + after
    })
    .collect()
  inspect(
    spacing.join("\n"),
    content=(
      #|text exact after
      #|equation relative after
      #|equation relative
      #|text exact before
    ),
  )
}

///|
async test "text in an equation's scripts is set at their size" {
  // Normal text is written at the size Typst sets it, which PowerPoint
  // keeps: smaller in scripts, inline fractions, a root's degree and an
  // inline matrix's cells; not in a display fraction. Typst scales by its
  // math font's factors, New Computer Modern Math's 70% and 50%;
  // PowerPoint scales math, not text, by Cambria Math's 73% and 60%, so
  // levels match Typst's, not point sizes.
  let (deck, _, _) = export_markup(
    (
      #|#set text(size: 20pt)
      #|$x_"max" + e^(x_"max") + ("p")/2 + root("r", 2) + mat("m", 1)$
      #|$ ("q")/2 $
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let sizes = xml
    .split("<m:r>")
    .drop(1)
    .filter_map(r => {
      let r = r.to_owned()
      guard r.contains("<m:nor/>") || r.contains("<m:t>x</m:t>") else {
        return None
      }
      let sz = between(r, "sz=\"", "\"")
      let t = between(r, "<m:t>", "</m:t>")
      Some("\{t} \{sz}")
    })
    .collect()
  inspect(
    sizes.join("\n"),
    content=(
      #|x 2000
      #|max 1400
      #|x 2000
      #|max 1000
      #|p 1400
      #|r 1000
      #|m 1400
      #|q 2000
    ),
  )
}

///|
async test "a display equation alone in its box is centred in it" {
  // PowerPoint sets an equation to heights of its own; centred in a box of
  // Typst's ink, it stays beside its number.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt)
      #|#set math.equation(numbering: "(1)")
      #|$ x = a / b $
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let anchors = xml
    .split("<p:sp>")
    .drop(1)
    .map(sp => {
      let sp = sp.to_owned()
      let what = if sp.contains("m:oMathPara") { "equation" } else { "text" }
      "\{what} \{between(sp, "anchor=\"", "\"")}"
    })
    .collect()
  inspect(
    anchors.join("\n"),
    // The equation, its plain-text fallback for other viewers, and its
    // number.
    content=(
      #|equation ctr
      #|text ctr
      #|text t
    ),
  )
}

///|
async test "an empty line's breaks are at its line's largest text" {
  // As the empty line is set (`set_lines`): the equation before the break
  // is smaller than the line's text.
  let (deck, _, _) = export_markup(
    (
      #|#set text(size: 20pt)
      #|A #text(size: 10pt)[$x$]\ \ B
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let sizes = xml
    .split("<a:br>")
    .drop(1)
    .map(r => {
      between(between("<" + r.to_owned(), "<", "</a:br>"), "sz=\"", "\"")
    })
    .collect()
  inspect(sizes.join(" "), content="2000 2000 2000 2000")
}

///|
async test "breaks after an equation alone are at its text's size" {
  // The fraction's parts are smaller; the empty line between is set at
  // the equation's size, as the paragraph's spacing counts it.
  let (deck, _, _) = export_markup(
    (
      #|#set text(size: 20pt)
      #|$a/b$ \ \ $c/d$
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let sizes = xml
    .split("<a:br>")
    .drop(1)
    .map(r => {
      between(between("<" + r.to_owned(), "<", "</a:br>"), "sz=\"", "\"")
    })
    .collect()
  inspect(
    sizes.join(" "),
    content=(
      #|2000 2000 2000 2000
    ),
  )
}

///|
async test "an empty line's breaks are at the size it was told by" {
  // The line's break is at its text's size, the empty line's at the size
  // of the line below, whose top edge told it (`line_spacing`).
  let (deck, _, _) = export_markup(
    (
      #|#set text(size: 16pt)
      #|#text(size: 12pt)[Note:] \ \ First line $x$
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let sizes = xml
    .split("<a:br>")
    .drop(1)
    .map(r => {
      between(between("<" + r.to_owned(), "<", "</a:br>"), "sz=\"", "\"")
    })
    .collect()
  inspect(
    sizes.join(" "),
    content=(
      #|1200 1600 1200 1600
    ),
  )
}

///|
async test "an empty line's break is at the size layout set it at" {
  // The empty line is at the paragraph's 16pt, the lines beside it at 24pt:
  // layout tells its size (`@library.MarkKind::Line`).
  let (deck, _, _) = export_markup(
    (
      #|#set text(size: 16pt)
      #|Intro $x$ \ #text(size: 24pt)[Result] \ \ #text(size: 24pt)[Summary]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  let sizes = xml
    .split("<a:br>")
    .drop(1)
    .map(r => {
      between(between("<" + r.to_owned(), "<", "</a:br>"), "sz=\"", "\"")
    })
    .collect()
  inspect(
    sizes.join(" "),
    content=(
      #|1600 2400 1600 1600 2400 1600
    ),
  )
}

///|
async test "an empty line's break is at its size, turned or with other edges" {
  // Layout tells an empty line's size (`@library.MarkKind::Line`): 16pt
  // here, beside 24pt equations, in turned text, with its edges at its
  // bounds.
  let out = []
  for
    markup in [
      "#set text(size: 16pt)\n#text(size: 24pt)[$x$] \\ \\ #text(size: 24pt)[$y$]",
      "#rotate(90deg, reflow: true)[#set text(size: 16pt); Some rotated $x$ \\ \\ Next line]",
      "#set text(size: 16pt, top-edge: \"bounds\")\nA $x$ \\ B \\ \\ C",
    ] {
    let (deck, _, _) = export_markup(markup)
    guard deck is Some(deck) else { fail("no deck") }
    let xml = slide_xml(deck, 0)
    let sizes = xml
      .split("<a:br>")
      .drop(1)
      .map(r => {
        between(between("<" + r.to_owned(), "<", "</a:br>"), "sz=\"", "\"")
      })
      .collect()
    out.push(sizes.join(" "))
  }
  inspect(
    out.join("\n"),
    content=(
      #|2400 1600 2400 1600
      #|1600 1600 1600 1600
      #|1600 1600 1600 1600 1600 1600
    ),
  )
}

///|
async test "a marker is drawn as Typst draws it" {
  // PowerPoint draws a number in the font of its paragraph's first run, so
  // a zero-width space in the number's font leads where the text's first
  // run is in another, or where no run comes first (an equation, a break),
  // with none of the text's spacing or decorations; it draws a bullet that may be an emoji only as text
  // (U+FE0E), and the others as they are.
  let (deck, _, _) = export_markup(
    (
      #|#set text(font: "Libertinus Serif")
      #|+ `code` first
      #|+ plain second
      #|+ $x$ is positive
      #|+ #text(tracking: 4pt)[`spaced`] out
      #|+ \ broken
      #|+ #underline[`lined`] code
      #|#list(marker: [▪])[square]
      #|#list(marker: [✔])[check]
      #|#list(marker: [•])[dot]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  // The fallback for viewers without math repeats the shape.
  let xml = slide_xml(deck, 0)
    .split("<mc:Fallback>")
    .mapi((k, part) => {
      if k == 0 {
        part.to_owned()
      } else {
        part.to_owned().split("</mc:Fallback>").drop(1).collect().join("")
      }
    })
    .collect()
    .join("")
  inspect(
    xml
    .split("<a:p>")
    .drop(1)
    .map(p => {
      let p = p.to_owned()
      let bullet = if p.contains("<a:buChar") {
        let c = between(p, "<a:buChar char=\"", "\"")
        c
        .iter()
        .map(c => "U+" + c.to_int().to_string(radix=16))
        .collect()
        .join(" ")
      } else {
        "number"
      }
      let first = between(p, "<a:t>", "</a:t>")
      let run = between(p, "<a:r>", "</a:r>")
      let font = between(run, "<a:latin typeface=\"", "\"")
      let font = if run.contains(" spc=") { font + ", spaced" } else { font }
      let font = if run.contains(" u=\"sng\"") {
        font + ", underlined"
      } else {
        font
      }
      "\{bullet}: first run \{first.iter().map(c => if c == '\u{200B}' { "ZWSP" } else { c.to_string() }).collect().join("")} in \{font}"
    })
    .join("\n"),
    content=(
      #|number: first run ZWSP in +mn-lt
      #|number: first run plain second in +mn-lt
      #|number: first run ZWSP in +mn-lt
      #|number: first run ZWSP in +mn-lt
      #|number: first run ZWSP in +mn-lt
      #|number: first run ZWSP in +mn-lt
      #|U+25aa U+fe0e: first run square in +mn-lt
      #|U+2714 U+fe0e: first run check in +mn-lt
      #|U+2022: first run dot in +mn-lt
    ),
  )
}

///|
async test "an inline equation alone on its line stays inline" {
  // PowerPoint would set it as a display equation, centred in its cell: a
  // zero-width space with no link follows an equation alone on its line,
  // and none follows one with text beside it or a display equation.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 300pt)
      #|#table(columns: (1fr, 1fr), [$x^2 + y^2$], [Text])
      #|
      #|#table(columns: (1fr, 1fr), [$a$ and text], [#link("https://example.org")[$b$]])
      #|
      #|#table(columns: (1fr, 1fr), [$ c $], [$d$ \ $e$])
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  // The fallback for viewers without math repeats each table.
  let xml = slide_xml(deck, 0)
    .split("<mc:Fallback>")
    .mapi((k, part) => {
      if k == 0 {
        part.to_owned()
      } else {
        part.to_owned().split("</mc:Fallback>").drop(1).collect().join("")
      }
    })
    .collect()
    .join("")
  inspect(
    xml
    .split("<a:tc>")
    .drop(1)
    .map(cell => {
      let cell = cell.to_owned()
      let spaces = cell.split("<a:t>\u{200B}</a:t>").count() - 1
      let linked = cell
        .split("<a:r>")
        .filter(r => r.contains("\u{200B}") && r.contains("hlinkClick"))
        .count()
      let display = cell.contains("m:oMathPara")
      "spaces \{spaces}, linked \{linked}, display \{display}"
    })
    .join("\n"),
    content=(
      #|spaces 1, linked 0, display false
      #|spaces 0, linked 0, display false
      #|spaces 0, linked 0, display false
      #|spaces 1, linked 0, display false
      #|spaces 0, linked 0, display true
      #|spaces 2, linked 0, display false
    ),
  )
}

///|
async test "text reads in the order of the levels layout set it at" {
  // Typst sets a span in another direction (`text(lang:)`) as an embedding,
  // its brackets with it: they read in its order, though a bracket alone
  // has no direction of its own. An equation or a box in a span is where
  // it is in it, and so is the text of a box with a paragraph read the
  // other way. Numbers read left to right where the text around them
  // reads right to left, in either paragraph. Layout draws a line's items
  // in its order, texts laid out right to left from the right: spacing
  // (negative, an indent, before a highlight or a shape), hidden text, an
  // accent past its letter and a ligature's empty mark change nothing;
  // nor do paragraphs side by side, read as drawn, each in its order.
  // Spacing between texts in both directions is a space, also between
  // equations, and between a mark and the next letter. An equation shown
  // as text reads as its parts were set in a row, right-to-left text in it
  // in its order. Where PowerPoint's bidi algorithm, which has no
  // embeddings and reads a box as its text, would draw items in another
  // order than Typst (two boxes that Typst sets apart, as text read the
  // other way around them does not join them; numbers in boxes; an
  // equation after a number in Arabic; words parted by hidden text; a
  // number before an English word in Arabic), a mark keeps them apart. A box's words and a stack's child are one
  // object between gaps, also in a box; a box's fill makes no gap but
  // where it is between drawn neighbours, measured there.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: auto)
      #|Word: #text(lang: "ar")[(سَلَامٌ)].
      #|
      #|Peace #text(lang: "ar")[(سلام)] and book #text(lang: "ar")[«كتاب»].
      #|
      #|#text(lang: "ar")[كلمة #text(lang: "en")[(Typst)] هنا]
      #|
      #|- Translation: #text(lang: "ar")[بعد 3 أيام]
      #|
      #|#text(lang: "ar")[السعر 5 USD]
      #|
      #|#text(lang: "ar")[التقرير#h(0.5em)#text(lang: "en")[2026 Report]]
      #|
      #|#text(lang: "ar")[الصفحات 3، 6، 9]
      #|
      #|#text(lang: "ar")[العام 202#strong[6]]
      #|
      #|The Arabic phrase: #text(lang: "ar")[قبل $3$ أيام].
      #|
      #|Example: #text(lang: "he")[לפני #box[3] ימים].
      #|
      #|#text(lang: "ar")[المسافة 3#h(0.3em)km و 1#h(0.5em)2#h(0.5em)3]
      #|
      #|EN #h(1fr) #text(lang: "he")[מדריך Typst למתחילים]
      #|
      #|#block(width: 96pt)[Translation: #text(lang: "ar")[سلام *عليكم*]]
      #|
      #|#[#set text(lang: "ar"); #text(lang: "en")[#strong[Typst] ]هو نظام تنضيد.]
      #|
      #|#text(lang: "ar")[#strong[سلام] ]is Arabic for peace.
      #|
      #|#block(width: 90pt)[#set text(lang: "ar"); نص #text(lang: "en")[#strong[Hello] #emph[world] today]]
      #|
      #|Example: قيمة $1$ هنا.
      #|
      #|#text(lang: "ar")[قبل #hide[$x/y$] بعد]
      #|
      #|#text(lang: "ar")[النسخة i#strong[OS]#h(-0.15em) الجديدة]
      #|
      #|#[#set text(lang: "ar"); #par(first-line-indent: (amount: 1em, all: true), hanging-indent: 2em)[Knuth, *Donald* — كتاب]]
      #|
      #|See #text(lang: "ar")[قبل $"نص" + x$ بعد].
      #|
      #|#text(lang: "ar")[النص #text(lang: "en")[#box[Foo #text(lang: "ar")[سلام] Bar]] هنا]
      #|
      #|- #text(lang: "ar")[المسافة 3#h(0.3em)km]
      #|
      #|- Example: قيمة $1$ هنا.
      #|
      #|#text(lang: "ar")[النسخة Windows#h(0.3em)11 الجديدة]
      #|
      #|Price: #text(lang: "ar")[السعر 3#h(0.3em)USD اليوم].
      #|
      #|#text(lang: "ar")[الطول 3#h(0.3em)$"km"$ الجديد و 3#box[km] و 2$pi$]
      #|
      #|#block(width: 90pt)[Translation: #text(lang: "he")[לפני $3$ ימים] in English.]
      #|
      #|#text(lang: "ar")[المسافة 3#h(0.3em)#highlight[km] و 1#h(0.5em)#underline(background: true)[2]]
      #|
      #|#text(lang: "ar")[الرمز 1#box(width: 4pt, height: 4pt, fill: red)2]
      #|
      #|#text(lang: "ar")[مثال #box[3#box[km]] و #box[3#h(0.3em)km] و #box[2$pi$] اليوم]
      #|
      #|Distance: #box[#set text(lang: "ar"); المسافة 3#box[km] هنا].
      #|
      #|See #box[#set text(lang: "ar"); قبل $3$ أيام] here.
      #|
      #|#text(lang: "ar")[#box[#set text(lang: "en"); Foo #text(lang: "ar")[سلام] Bar]$pi$]
      #|
      #|#text(lang: "ar")[الأرقام 1#hide[+]2#hide[=]3]
      #|
      #|#par(hanging-indent: 2em)[#text(lang: "ar")[سلام *عليكم*]]
      #|
      #|#[#set text(lang: "ar"); #par(hanging-indent: 2em)[Knuth, *Donald* — كتاب]]
      #|
      #|#text(lang: "ar")[سلام#h(-2em)Hello *world*]
      #|
      #|Terms: שלום#hide[vs]עולם.
      #|
      #|See #box[#set text(lang: "ar"); $1$#h(0.5em)$2$] here.
      #|
      #|#text(lang: "ar")[مثال 1: #box[$1$#h(0.5em)$2$]]
      #|
      #|ab אב#h(float.inf * 1pt)ef
      #|
      #|#par(first-line-indent: (amount: 1em, all: true), hanging-indent: 3em)[שלום *עולם* – hello]
      #|
      #|#text(lang: "ar")[جرّب i#strong[OS]#h(-0.25em)!]
      #|
      #|Hello#h(0.3em)أهلاً and Hello#hide[x]أهلاً
      #|
      #|#text(lang: "ar")[2$hat(f)$ هنا و 3$tilde(f)$]
      #|
      #|Hello #h(-0.2em)قبل *ا* world
      #|
      #|#text(lang: "ar")[قبل #box[i #strong[OS]]#h(-0.5em) بعد]
      #|
      #|See $#box[قبل] #box[بعد]$ here.
      #|
      #|#text(lang: "ar")[الرمز 12#h(0.3em)#strong[3]4]
      #|
      #|#text(lang: "ar")[النص #box[#text(lang: "en")[Type مرحبا here]]]
      #|
      #|#text(lang: "ar")[#box[#stack(dir: ltr, spacing: 4pt, [abc], [def])] نص]
      #|
      #|#text(lang: "ar")[اضغط #box(fill: yellow, inset: 2pt)[Save] #box(fill: aqua, inset: 2pt)[Cancel] هنا]
      #|
      #|#text(lang: "ar")[اضغط Click #box[Save] #box[Cancel] now هنا]
      #|
      #|Estimate $hat(p/q) approx #highlight[0.5]$.
      #|
      #|Compare: #text(lang: "ar")[قارن $1/2$#h(0.5em)$3/4$ هنا].
      #|
      #|#text(lang: "ar")[#stack(dir: rtl, spacing: 4pt, [المسافة 3#h(0.3em)km], [السعر 5 USD])]
      #|
      #|#text(lang: "ar")[/ عُنْوَانٌ: مُقَدِّمَةٌ هنا]
      #|
      #|#text(lang: "ar")[#stack(dir: rtl, spacing: 6pt, [99 USD], [Windows 11])]
      #|
      #|#text(lang: "ar")[اضغط #box[#box(fill: yellow)[Save] #box(fill: aqua)[Cancel]] هنا]
      #|
      #|#text(lang: "ar")[التحديث 2 #box[Beta] Android 15]
      #|
      #|#text(lang: "ar")[الحالة #box[Build *42*]#h(0.5em)#box[Passed]]
      #|
      #|See $#text(lang: "he")[שָׁלוֹם עוֹלָם] + #highlight[x]$ here.
      #|
      #|This is #text(lang: "ar")[قبل #box(fill: yellow, inset: 2pt)[مهم] بعد] in English.
      #|
      #|#text(lang: "ar")[اضغط #box(fill: yellow)[Save]، #box(fill: aqua)[Cancel] هنا]
      #|
      #|#text(lang: "ar")[مثال 1 #box(fill: yellow, inset: 2pt)[Save] 2 هنا]
      #|
      #|#text(lang: "ar")[التحديث Windows #text(fill: red)[11] #box[Beta] Android 15 هنا]
      #|
      #|#text(lang: "ar")[اضغط هنا \
      #|#box(fill: yellow)[Save] #box(fill: aqua)[Cancel] \
      #|اضغط هنا]
      #|
      #|#text(lang: "ar")[#box(fill: yellow)[12]:#box(fill: aqua)[10]]
      #|
      #|#text(lang: "ar")[الحالة #box[#box[Build *42*]#h(0.5em)#box[Passed]] هنا]
      #|
      #|#text(lang: "ar")[الحالة #box[#stack(dir: rtl, spacing: 6pt, [99 USD], [Windows 11])] هنا]
      #|
      #|#text(lang: "ar")[الحالة #box[#text(lang: "en")[Result $1/2$]]#h(0.5em)#box[Done]]
      #|
      #|#text(lang: "ar")[$ a + #text(lang: "ar")[أول ثاني] + #highlight[x] $]
      #|
      #|Press #box(fill: yellow)[#text(lang: "ar")[حفظ]] 2026 here
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  // The fallback for viewers without math repeats the shape. An
  // equation's text is shown where it is.
  let xml = slide_xml(deck, 0)
    .replace_all(old="<m:t>", new="<a:t>")
    .replace_all(old="</m:t>", new="</a:t>")
    .split("<mc:Fallback>")
    .mapi((k, part) => {
      if k == 0 {
        part.to_owned()
      } else {
        part.to_owned().split("</mc:Fallback>").drop(1).collect().join("")
      }
    })
    .collect()
    .join("")
  inspect(
    xml
    .split("<a:p>")
    .drop(1)
    .map(p => {
      let p = p.to_owned()
      let dir = if p.contains(" rtl=\"1\"") { "rtl" } else { "ltr" }
      let texts = p
        .split("<a:t>")
        .drop(1)
        .map(t => t.split("</a:t>").next().unwrap_or("").to_owned())
        .collect()
      "\{dir}: \{texts.join("")}"
    })
    .join("\n"),
    content=(
      #|ltr: Word: (سَلَامٌ).
      #|ltr: Peace (سلام) and book «كتاب».
      #|rtl: كلمة (Typst) هنا
      #|ltr: Translation: بعد 3 أيام
      #|rtl: السعر 5 USD
      #|rtl: التقرير ‎2026 Report
      #|rtl: الصفحات 3، 6، 9
      #|rtl: العام 2026
      #|ltr: The Arabic phrase: قبل 3 أيام.
      #|ltr: Example: לפני 3 ימים.
      #|rtl: المسافة 3 km و 1 2 3
      #|ltr: EN
      #|ltr: מדריך Typst למתחילים
      #|ltr: Translation: سلام عليكم
      #|rtl: Typst هو نظام تنضيد.
      #|ltr: سلام is Arabic for peace.
      #|rtl: نص Hello world today
      #|ltr: Example: قيمة 1 هنا.
      #|rtl: قبل  بعد
      #|rtl: النسخة iOS الجديدة
      #|rtl: Knuth, Donald — كتاب
      #|ltr: See قبل نص+x بعد.
      #|rtl: النص Foo سلام Bar هنا
      #|rtl: المسافة 3 km
      #|ltr: Example: قيمة 1 هنا.
      #|rtl: النسخة Windows 11 الجديدة
      #|ltr: Price: السعر 3 USD اليوم.
      #|rtl: الطول 3 km الجديد و 3‏km و 2π
      #|ltr: Translation: לפני 3 ימים in English.
      #|rtl: المسافة 3 km و 1 2
      #|rtl: الرمز 1 ‏2
      #|rtl: مثال 3‏km و 3 km و 2π اليوم
      #|ltr: Distance: المسافة 3km هنا.
      #|ltr: See قبل 3 أيام here.
      #|rtl: Foo سلام Barπ
      #|rtl: الأرقام 1 2 3
      #|ltr: سلام عليكم
      #|rtl: Knuth, Donald — كتاب
      #|rtl: سلامHello world
      #|ltr: Terms: שלום ‎עולם.
      #|ltr: See 1 2 here.
      #|rtl: مثال 1: 1 2
      #|ltr: ab אבef
      #|ltr: שלום עולם – hello
      #|rtl: جرّب iOS!
      #|ltr: Hello أهلاً and Hello أهلاً
      #|rtl: 2f هنا و 3f
      #|ltr: Hello قبل ا world
      #|rtl: قبل i OS بعد
      #|ltr: See قبل ‎بعد here.
      #|rtl: الرمز 12‏34
      #|rtl: النص Type مرحبا here
      #|rtl: abc def نص
      #|rtl: اضغط Save Cancel هنا
      #|rtl: اضغط Click Save Cancel now هنا
      #|ltr: Estimate 𝑝̂/𝑞 ≈ 0.5.
      #|ltr: Compare: قارن 12 34 هنا.
      #|rtl: المسافة 3 km السعر 5 USD
      #|rtl: عُنْوَانٌ مُقَدِّمَةٌ هنا
      #|rtl: Windows 11 99 USD
      #|rtl: اضغط Save Cancel هنا
      #|rtl: التحديث 2 Beta Android 15
      #|rtl: الحالة Build 42 Passed
      #|ltr: See שָׁלוֹם עוֹלָם+ x here.
      #|ltr: This is قبل مهم بعد in English.
      #|rtl: اضغط Save، Cancel هنا
      #|rtl: مثال 1 Save 2 هنا
      #|rtl: التحديث Windows 11 Beta Android 15 هنا
      #|rtl: اضغط هناSave Cancel
      #|rtl: اضغط هنا
      #|rtl: 12:‏10
      #|rtl: الحالة Build 42 Passed هنا
      #|rtl: الحالة Windows 11 99 USD هنا
      #|rtl: الحالة Result 12 Done
      #|rtl: 𝑎 +أول ثاني+ x
      #|ltr: Press حفظ 2026 here
    ),
  )
}

///|
async test "a paragraph's direction is its language's, whatever words it quotes" {
  // Layout sets a paragraph in the direction of its language (or `dir`),
  // not of most of its text: an English list item that ends in an Arabic
  // phrase keeps its bullet on the left, and an Arabic paragraph with an
  // English word is right to left. A list label, paragraphs side by side,
  // boxes in a line and an equation with a boxed word in it do not decide
  // it. Paragraphs that
  // share a PowerPoint paragraph each read in their own direction.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: auto)
      #|- Peace: #text(lang: "ar")[سَلَامٌ]
      #|- Hello: #text(lang: "ar")[مَرْحَبًا بِكُمْ]
      #|
      #|Word: #text(lang: "ar")[سَلَامٌ].
      #|
      #|#text(lang: "ar")[مرحبا بكم في Typst اليوم]
      #|
      #|#text(dir: rtl)[Latin text set right to left.]
      #|
      #|- #text(lang: "ar")[مرحبا بكم في Typst اليوم]
      #|
      #|#stack(spacing: 60pt, [Welcome], [#text(lang: "ar")[مرحبا بكم في Typst اليوم]])
      #|
      #|#box[#text(lang: "ar")[سلام]]#h(6pt)#box[Welcome to Typst]
      #|
      #|$ #box(stroke: 0.5pt, inset: 2pt)[#text(lang: "ar")[سعر]] = x + y + 100 $
      #|
      #|#stack(spacing: 0.5em, [Many English words come first here], [#text(lang: "ar")[مرحبا بكم في Typst اليوم]])
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let xml = slide_xml(deck, 0)
  inspect(
    xml
    .split("<a:p>")
    .drop(1)
    .map(p => {
      let p = p.to_owned()
      let dir = if p.contains(" rtl=\"1\"") { "rtl" } else { "ltr" }
      let texts = p
        .split("<a:t>")
        .drop(1)
        .map(t => t.split("</a:t>").next().unwrap_or("").to_owned())
        .collect()
      let text = texts
        .join("|")
        .replace_all(old="\u{200E}", new="<lrm>")
        .replace_all(old="\u{200F}", new="<rlm>")
      "\{dir}: \{text}"
    })
    .join("\n"),
    content=(
      #|ltr: Peace: |سَلَامٌ
      #|ltr: Hello: |مَرْحَبًا| |بِكُمْ
      #|ltr: Word: |سَلَامٌ|.
      #|rtl: مرحبا| |بكم| |في| |Typst| |اليوم
      #|rtl: Latin text set right to left.
      #|rtl: مرحبا| |بكم| |في| |Typst| |اليوم
      #|ltr: Welcome
      #|rtl: مرحبا| |بكم| |في| |Typst| |اليوم
      #|ltr: سلام| |Welcome to Typst
      #|ltr: سعر| |=| |𝑥| |+| |𝑦| |+| |100
      #|ltr: Many English words come first here|<rlm>|مرحبا| |بكم| |في| |Typst| |اليوم|<rlm>
    ),
  )
}

///|
async test "a list item is on its label's side" {
  // Typst places a list's labels by the list's direction, whatever the
  // direction of an item's body (code in an Arabic list) or of a marker's
  // own text (code). An item whose text reads in one direction is on its
  // label's side, and the label reads in its own paragraph's direction (an
  // automatic number); its text reads in its own paragraph's, which may be
  // another (`text(lang:)` around all of it), marked with its own at its
  // ends, where PowerPoint would set punctuation by the paragraph's. An
  // item with letters read against its own paragraph's direction (words
  // in both, a number before a word read the other way) is in that
  // direction, which PowerPoint can only read it in: its own paragraph's
  // or a box's that holds all of it, not one around its list or a box
  // among its words, on any of its lines; a space beside a box (and an
  // image) has no direction, and keeps its place in its own paragraph
  // where it ends the line (a wrap), else on the side it is drawn on (after
  // a shape), nor does an equation PowerPoint shows (one shown as text
  // has letters). The mark that ends a span goes before the spaces and an
  // image's room after it. The label's room is no space in the item. A text marker whose own paragraph is in
  // another direction than its paragraph is marked, not one in it with
  // words in another language.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: auto)
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  - `git status`
      #|  + `git status`
      #|  + `git log`
      #|  + التالي
      #|]
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  #set list(marker: [`>`])
      #|  - مرحبا
      #|]
      #|#box(width: 100%)[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  - مرحبا بكم
      #|  - عالم
      #|]
      #|- `git status`
      #|- #text(lang: "ar")[مرحبا Typst]
      #|- #text(lang: "ar")[Typst مرحبا]
      #|- #text(lang: "ar")[مرحبا بكم.]
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  - `--help`
      #|  - `main()`
      #|]
      #|#box(width: 100%)[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  - مرحبا Typst اليوم
      #|  - `--help`
      #|]
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  #show raw: box.with(inset: (x: 3pt))
      #|  - الأمر `git status`
      #|  - `one` `مرحبا` `two`
      #|  - #text(lang: "en")[2026: مرحبا]
      #|  - #text(lang: "en")[٢٠٢٦ Hello]
      #|  - `echo "مرحبا" > out.txt`
      #|  - #box[#text(lang: "en")[Hello مرحبا everyone!]]
      #|]
      #|- #box[#text(lang: "ar")[مرحبا Typst اليوم]]
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  #set list(marker: [$ star $])
      #|  - #text(lang: "en")[Hello مرحبا everyone!]
      #|]
      #|- #box[#text(lang: "ar")[مرحبا Typst اليوم!]] #box(width: 8pt, height: 8pt, fill: red)
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  - #box[#text(lang: "en")[Type مرحبا here]] \ #box[#text(lang: "en")[Click OK]]
      #|  - #box[#text(lang: "en")[Compute المساحة below:]] \ $A = pi r^2$
      #|  #set list(marker: [Tip:])
      #|  - نص
      #|  #set list(marker: [#text(lang: "en")[Tip:]])
      #|  - نص
      #|]
      #|#block(width: 140pt, text(size: 14pt)[- #box[#text(lang: "ar")[مرحبا بالجميع!]] apples and bananas])
      #|#block(width: 140pt, text(size: 14pt)[- #box[#text(lang: "ar")[مرحبا بالجميع!]] #box(width: 8pt, height: 8pt, fill: red) apples and bananas])
      #|#block[
      #|  #set text(lang: "ar")
      #|  #set align(right)
      #|  - #box[#text(lang: "en")[Compute المساحة below:]] $x$
      #|  #set list(marker: [#text(lang: "en")[Tip]:])
      #|  - مثال لنص طويل هنا
      #|]
      #|- #text(lang: "ar")[احسب $x + #box(stroke: 0.5pt, inset: 2pt)[y]$ الآن]
      #|#block[
      #|  #set text(lang: "ar")
      #|  - *Hello* world.
      #|  + *Typst* 0.12: نظام تنضيد
      #|]
      #|- #box(width: 8pt, height: 8pt, fill: red) #box[#text(lang: "ar")[مرحبا بالجميع!]]
      #|#box(width: 8pt, height: 8pt, fill: red) #box[#text(lang: "ar")[مرحبا بالجميع!]]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let attr = (p : String, name : String) => {
    p
    .split(" \{name}=\"")
    .drop(1)
    .next()
    .map(v => v.split("\"").next().unwrap_or("").to_owned())
    .unwrap_or("-")
  }
  inspect(
    slide_xml(deck, 0)
    .split("<a:p>")
    .drop(1)
    .map(p => {
      let p = p.to_owned()
      let bullet = if p.contains("<a:buAutoNum") {
        "auto \{attr(p, "type")}"
      } else if p.contains("<a:buChar") {
        "char \{attr(p, "char")}"
      } else {
        "none"
      }
      let texts = p
        .split("<a:t>")
        .drop(1)
        .map(t => t.split("</a:t>").next().unwrap_or("").to_owned())
        .collect()
      let text = texts
        .join("")
        .replace_all(old="\u{200E}", new="<lrm>")
        .replace_all(old="\u{200F}", new="<rlm>")
      "rtl \{attr(p, "rtl")} marL \{attr(p, "marL")} \{bullet}: \{text}"
    })
    .join("\n"),
    content=(
      #|rtl 1 marL 2183345 char •: <lrm>git status<lrm>
      #|rtl 1 marL 0 auto arabicPeriod: ​<lrm>git status<lrm>
      #|rtl 1 marL 2230005 auto arabicPeriod: ​<lrm>git log<lrm>
      #|rtl 1 marL 2230005 auto arabicPeriod: ​التالي
      #|rtl 1 marL 0 char &gt;: مرحبا
      #|rtl 1 marL 0 none: •	مرحبا بكمعالم
      #|rtl - marL 118885 char •: git status
      #|rtl 1 marL 0 char •: مرحبا Typst
      #|rtl 1 marL 0 char •: Typst مرحبا
      #|rtl - marL 2164346 char •: <rlm>مرحبا بكم.<rlm>
      #|rtl 1 marL 0 char •: <lrm>--help<lrm>
      #|rtl 1 marL 0 char •: <lrm>main()<lrm>
      #|rtl 1 marL 0 none: •	مرحبا Typst اليوم<lrm>--help<lrm>
      #|rtl 1 marL 118885 char •: الأمر git status
      #|rtl 1 marL 156985 char •: one مرحبا two
      #|rtl - marL 0 char •: 2026: مرحبا
      #|rtl - marL 0 char •: ٢٠٢٦ Hello
      #|rtl - marL 0 char •: echo &quot;مرحبا&quot; &gt; out.txt
      #|rtl - marL 0 char •: Hello مرحبا everyone!
      #|rtl 1 marL 0 char •: مرحبا Typst اليوم
      #|rtl - marL 0 char ⋆: Hello مرحبا everyone!
      #|rtl 1 marL 0 char •: مرحبا Typst اليوم!
      #|rtl - marL 533528 char •: Type مرحبا here Click OK
      #|rtl - marL 9891 char •: Compute المساحة below:<rlm><rlm>
      #|rtl - marL 533528 char •: Type مرحبا here Click OK
      #|rtl - marL 9891 char •: Compute المساحة below:<rlm>𝐴 = 𝜋𝑟²<rlm>
      #|rtl 1 marL 296583 none: Tip:	نص
      #|rtl 1 marL 296583 none: <lrm>Tip:<lrm>	نص
      #|rtl - marL 151308 char •: <rlm>مرحبا بالجميع!<rlm> apples and bananas
      #|rtl - marL 151308 char •: <rlm>مرحبا بالجميع!<rlm>   apples and bananas
      #|rtl 1 marL 0 char •: Compute المساحة below: 
      #|rtl 1 marL 0 char •: Compute المساحة below: 𝑥
      #|rtl 1 marL 1406481 none: Tip:	مثال لنص طويل هنا
      #|rtl 1 marL 0 char •: احسب 𝑥 + y الآن
      #|rtl 1 marL 1382857 none: •	Hello world.
      #|rtl 1 marL 0 none: 1.	Typst 0.12: نظام تنضيد
      #|rtl - marL 0 none: •
      #|rtl 1 marL 1563011 none: مرحبا بالجميع!
      #|rtl 1 marL - none: مرحبا بالجميع!
    ),
  )
}

///|
async test "directional marks bracket each span of text read in another direction" {
  // One span across lines PowerPoint wraps itself, closed before a forced
  // break and opened again after it; a mark is a run of its own, with no
  // link, tracking or decoration of the text beside it, and the closing
  // one in the style of the text it closes, which the paragraph's end
  // takes. Words in both directions are in their own paragraph's
  // direction, unmarked. A box whose text is all one link stays a link; a
  // text label keeps its own run; a display equation is not marked.
  let show = (markup : String) => {
    let (deck, _, _) = export_markup(markup)
    guard deck is Some(deck) else { return "no deck" }
    let xml = slide_xml(deck, 0)
    // A box's link is on its shape's properties.
    let boxed = if xml
      .split("<p:cNvPr")
      .drop(1)
      .any(part => {
        part.to_owned().split(">").nth(1) is Some(tag) &&
        tag.has_prefix("<a:hlinkClick")
      }) {
      "linked box\n"
    } else {
      ""
    }
    boxed +
    xml
    .split("<a:p>")
    .drop(1)
    .map(p => {
      let runs = p
        .split("<a:r>")
        .drop(1)
        .map(r => {
          let r = r.to_owned()
          let text = between(r, "<a:t>", "</a:t>")
            .replace_all(old="\u{200E}", new="<lrm>")
            .replace_all(old="\u{200F}", new="<rlm>")
            .replace_all(old="\u{AD}", new="<shy>")
          let link = if r.contains("hlinkClick") { "@" } else { "" }
          let spc = if r.contains(" spc=") { "~" } else { "" }
          let under = if r.contains(" u=") { "_" } else { "" }
          "\{link}\{spc}\{under}\{text}"
        })
        .collect()
      let breaks = p.split("<a:br>").count() - 1
      let end = between(p.to_owned(), "<a:endParaRPr", ">")
      let size = between(end, "sz=\"", "\"")
      "\{runs.join("|")} (\{breaks} br, end \{size})"
    })
    .filter(p => !p.has_prefix(" ("))
    .join("\n")
  }
  inspect(
    [
      for
        source in [
          (
            #|#set page(width: 140pt, height: auto, margin: 10pt)
            #|#set text(lang: "ar")
            #|#set align(right)
            #|- #text(lang: "en")[Hello world, hello world, hello world!]
          ),
          (
            #|#set page(width: 300pt, height: auto)
            #|#set text(lang: "ar")
            #|#set align(right)
            #|- #text(lang: "en")[inter#sym.hyph.soft;national \ #link("https://typst.app")[#underline[linked]] (#text(tracking: 2pt)[spaced])]
          ),
          (
            #|#set text(lang: "ar")
            #|#set align(right)
            #|- #text(lang: "en")[Hello مرحبا everyone!]
            #|- #text(lang: "en")[Buy #text(fill: red, size: 16pt)[tickets]]
          ),
          (
            #|#set list(marker: [Note:])
            #|- #text(dir: rtl)[שלום עולם!]
          ),
          (
            #|#set text(lang: "ar")
            #|#set align(right)
            #|- #link("https://example.com")[`--help`]
          ),
          (
            #|#set text(lang: "ar")
            #|$ #text(lang: "en")[Note] \ x + y $
          ),
        ] => show(source)
    ].join("\n"),
    content=(
      #|<lrm>|Hello world, hello world, hello world!|<lrm> (0 br, end 1903)
      #|<lrm>|inter<shy>national|<lrm>|<lrm>|@_linked| (|~spaced)|<lrm> (1 br, end 1100)
      #|Hello |مرحبا| everyone! (0 br, end 1100)
      #|<lrm>|Buy |tickets|<lrm> (0 br, end 1600)
      #|Note:	|<rlm>|שלום עולם!|<rlm> (0 br, end 1100)
      #|linked box
      #|<lrm>|--help|<lrm> (0 br, end 880)
      #|Note ; 𝑥 + 𝑦 (0 br, end 1100)
    ),
  )
}

///|
async test "list items whose margins differ by rounding share an indent" {
  // The numbers of one level align at the widest's start.
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 300pt, height: 200pt, margin: 10pt)
      #|#set text(lang: "ar", size: 33pt)
      #|#set enum(start: 99)
      #|+ مرحبا
      #|+ مثال
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  inspect(
    slide_xml(deck, 0)
    .split("<a:pPr")
    .drop(1)
    .map(p => between(p.to_owned(), " indent=\"", "\""))
    .collect()
    .join(" "),
    content=(
      #|-886396 -886396
    ),
  )
}

///|
async test "a run's language is the direction PowerPoint reads it in" {
  // PowerPoint sets a run in a right-to-left language as one right-to-left
  // unit: English words and numbers in Arabic take an English language,
  // or the runs of a styled number would read right to left one after the
  // other; spaces and gaps Typst reads right to left keep Arabic, or
  // PowerPoint would set them with the English word before them; a space
  // ending a line is English only between English words before it and at
  // the next line's start, digits before it after a Latin word. A mark
  // goes in no Arabic run, where it would make a unit of its own, also
  // one that opens or closes a span, and may start the line. Checked in PowerPoint 16
  // (scripts/pptx_powerpoint.sh).
  let (deck, _, _) = export_markup(
    (
      #|#set page(width: 420pt, height: auto)
      #|#text(lang: "ar")[النسخة Windows#h(0.3em)#text(fill: red)[11] الجديدة]
      #|
      #|#text(lang: "ar")[السعر 5 USD و 3، 6]
      #|
      #|Translation: #text(lang: "ar")[بعد 3 أيام]
      #|
      #|#block(width: 76pt, text(lang: "ar")[Windows 11 (#text(fill: red)[Pro])])
      #|
      #|#block(width: 76pt, text(lang: "ar")[نظام Windows وهو جيد])
      #|
      #|#text(lang: "ar")[التقرير الجديد #text(lang: "en")[2026 *Report*]]
      #|
      #|#text(lang: "ar")[#text(lang: "en")[5 USD] فقط]
      #|
      #|#block(width: 101pt, text(lang: "ar")[اشتراك Pro بسعر 5 USD شهريا])
      #|
      #|- #text(lang: "ar")[مرحبا 5 أيام]
    ),
  )
  guard deck is Some(deck) else { fail("no deck") }
  let lines = []
  for paragraph in slide_xml(deck, 0).split("<a:p>").drop(1) {
    let runs = []
    for run in paragraph.split("<a:r>").drop(1) {
      let run = run.to_owned()
      runs.push(
        between(run, "lang=\"", "\"") +
        ":" +
        between(run, "<a:t>", "</a:t>")
        .replace_all(old="\u{200E}", new="<lrm>")
        .replace_all(old="\u{200F}", new="<rlm>"),
      )
    }
    lines.push(runs.join("|"))
  }
  inspect(
    lines.join("\n"),
    content=(
      #|ar:النسخة|ar: |en:Windows|en: |en:11|ar: |ar:الجديدة
      #|ar:السعر|ar: |en:5|ar: |en:USD|ar: |ar:و|ar: |en:3|ar:،|ar: |en:6
      #|en:Translation: |ar:بعد|ar: 3 |ar:أيام
      #|en:Windows 11 (|en:Pro|en:)
      #|ar:نظام|ar: |en:Windows|ar: |ar:وهو|ar: |ar:جيد
      #|ar:التقرير|ar: |ar:الجديد|ar: |en:<lrm>2026 |en:Report
      #|en:<lrm>5 USD|ar: |ar:فقط
      #|ar:اشتراك|ar: |en:Pro|ar: |ar:بسعر|ar: |en:5|ar: |en:USD|ar: |ar:شهريا
      #|en:<rlm>|ar:مرحبا|ar: |en:5|ar: |ar:أيام|en:<rlm>
    ),
  )
}

///|
async test "a forced break stays where the next word would not have fitted" {
  // Layout marks the lines that a mandatory break ends: such a line is
  // full (its box is as wide as its widest line, or the next word is
  // larger) and its text could break there, yet PowerPoint, setting text
  // a little wider, must not wrap it elsewhere: also a break in a box
  // after text on its line, and a paragraph's end before the next
  // paragraph of its box (a stack's), or the start of a paragraph after
  // a display equation. Lines read in their order: the end of a line of
  // Hebrew is its left, but a paragraph that goes on from a line to the
  // next tells first (a box that wraps beside a number). A soft hyphen
  // shows at no such break. A line that wraps in Typst keeps wrapping. A
  // box with mandatory breaks stays as narrow as its text, and a card's
  // text in its card, also beside an accent stripe: the room it gets
  // beyond its lines is not text. A stack of a title's lines in the
  // header, hidden as the heading, is the title, also in lines of
  // different sizes.
  let show = (markup : String) => {
    let (deck, _, _) = export_markup(markup)
    guard deck is Some(deck) else { return "no deck" }
    let xml = slide_xml(deck, 0)
    let pars = xml
      .split("<a:p>")
      .drop(1)
      .map(p => {
        let text = StringBuilder()
        for piece in p.split("<a:t>").drop(1) {
          let piece = piece.to_owned()
          text.write_string(
            between("<" + piece, "<", "</a:t>").replace_all(old="<", new=""),
          )
          if piece.contains("<a:br>") {
            text.write_string("|")
          }
        }
        text.to_string()
      })
      .filter(t => t != "")
      .collect()
    let wrap = between(xml, "wrap=\"", "\"")
    let shapes = xml.split("<p:sp>").count() - 1
    let title = if xml.contains("type=\"title\"") { " [title]" } else { "" }
    "\{wrap}: \{pars.join(" / ")} (\{shapes})\{title}"
  }
  inspect(
    [
      for
        source in [
          "#set text(lang: \"ja\", size: 20pt)\n#box[東京都 \\ 大阪府 \\ 京都府]",
          "#box[Alpha \\ Gamma \\ Delta]", "#align(center, text(size: 40pt)[Thank you! \\ #text(size: 0.6em)[Questions?]])",
          "#set page(width: 200pt)\nA paragraph that wraps over more than one line by itself.",
          "#set text(lang: \"ja\", size: 20pt)\n会場：#box[東京 \\ 大阪]",
          "#set text(lang: \"ja\", size: 20pt)\n#box[#stack(spacing: 4pt, [東京都], [大阪府])]",
          "#box[co\u{ad}#linebreak()operate]", "#box[co\u{ad} \\ \\ operate]", "#set text(lang: \"he\")\n#box[מקום:] #box(width: 35pt)[תל אביב יפו חיפה]",
          "#set text(lang: \"he\")\nמקום: #box[תל- \\ אביב]", "#box[#stack(spacing: 4pt, [?], [$ 1 + 2 = 3 $], [答])]",
          "#set text(lang: \"he\")\n#box[2026] #box(width: 35pt)[London—Paris]",
          "#set text(lang: \"he\")\n2026 #box[London \\ —Paris]", "#set text(24pt)\n#let card = rect(width: 160pt, fill: red, inset: (x: 4pt, y: 12pt))[Phase 1 - \\ A survey of the proposal]\n#stack(dir: ltr, card, card)",
          "#set text(lang: \"ja\")\n#let t = box(stack(spacing: 5pt, [研究背景], [調査結果]))\n#set page(margin: (top: 60pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#set text(lang: \"ja\")\n#let t = box(stack(spacing: 4pt, text(12pt)[第一部の研究背景], text(24pt)[調査結果], text(12pt)[詳細説明について]))\n#set page(margin: (top: 100pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#set text(lang: \"ja\")\n#let t = box(stack(spacing: 4pt, text(24pt)[市場調査レポート], text(16pt)[調査方法 \\ 調査結果]))\n#set page(margin: (top: 100pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#let t = box(stack(spacing: 4pt, [Quarterly report –], [Results~\\ Outlook]))\n#set page(margin: (top: 80pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#let t = box(stack(spacing: 4pt, [Quarterly report –], [Q4~], [~]))\n#set page(margin: (top: 80pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#let t = box(stack(spacing: 4pt, [Chapter 1], [Part 1~], [Part 2]))\n#set page(margin: (top: 80pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#let t = box[~ \\ Hello]\n#set page(margin: (top: 80pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#let t = box[Quarterly results~\\ Outlook]\n#set page(margin: (top: 80pt), header: t)\n#place(hide(heading(t)))\nBody",
          "#set text(24pt)\n#rect(width: 172pt, height: 100pt, fill: yellow, inset: (x: 10pt, y: 12pt))[#place(top + right, dx: 10pt, dy: -12pt, rect(width: 8pt, height: 100pt, fill: red))\nPhase 1 - \\ A survey of the proposal]",
        ] => show(source)
    ].join("\n"),
    content=(
      #|none: 東京都|大阪府|京都府 (1)
      #|square: Alpha|Gamma|Delta (1)
      #|square: Thank you!|Questions? (1)
      #|square: A paragraph that wraps over more than one line by itself. (1)
      #|none: 会場：東京|大阪 (1)
      #|none: 東京都|大阪府 (1)
      #|none: co|operate (1)
      #|none: co|operate (1)
      #|square: מקום: תל אביב יפו חיפה (1)
      #|square: מקום: תל-|אביב (1)
      #|none: ?|​|答 / ?|1 + 2 = 3​|答 (2)
      #|square: 2026 London—Paris (1)
      #|square: 2026 London|—Paris (1)
      #|square: Phase 1 -|A survey of the proposal / Phase 1 -|A survey of the proposal (2)
      #|none: 研究背景|調査結果 / Body (2) [title]
      #|none: 第一部の研究背景 / 調査結果|詳細説明について / Body (2) [title]
      #|none: 市場調査レポート|調査方法 / 調査結果 / Body (2) [title]
      #|none: Quarterly report –|Results  / Outlook / Body (2) [title]
      #|none: Quarterly report –|Q4 |  / Body (2) [title]
      #|square: Chapter 1|Part 1 |Part 2 / Body (2) [title]
      #|square:  |Hello / Body (2) [title]
      #|square: Quarterly results |Outlook / Body (2) [title]
      #|square: Phase 1 -|A survey of the proposal (2)
    ),
  )
}
