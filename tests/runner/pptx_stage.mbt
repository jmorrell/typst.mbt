// The `pptx` stage (docs/pptx-export-plan.md §6.3): every paged test is
// exported to PPTX, the file is opened again, and what its slides say is
// checked against what Typst drew. There are no goldens: the truth is the
// document's frames, not the exporter's walker, so a block the walker drops
// shows as text the slide lacks.
//
// For each page and its slide:
//
// - **Text.** The letters and digits of the page's text items, as a
//   multiset, equal those the slide shows: its runs, its equations (the
//   OMML, not the fallback for other viewers) and the numbers PowerPoint
//   draws for its numbered paragraphs. Mathematical letters count as their
//   plain letters. An item that shares clusters with another, or is
//   raised apart, counts only its own text (`Mark::OwnText`). Order is not
//   compared: reading order and drawing order differ on purpose. Ink
//   entirely outside a clipping frame contributes no letters.
// - **Lint.** Shape ids are unique; every relationship a slide refers to
//   exists; no shape has a negative size or none at all; a slide has no
//   more pictures than the page has images; the slide size is one
//   PowerPoint accepts; every warning says something.
//
// A case passes with `ok`; otherwise the report lists what is wrong.

///|
async fn pptx_report(rel : String, tc : TestCase) -> String noraise {
  let source = TestWorld::main_source("tests/suite/" + rel, tc.body)
  let library = test_library()
  let library = match parse_features(tc.attrs) {
    Some(f) => { ..library, features: f, }
    None => library
  }
  let world : TestWorld = { main: source, library, }
  let warned : @library.Warned[
    Result[@layout.PagedDocument, Array[@library.SourceDiagnostic]],
  ] = @typst.compile(world)
  match warned.output {
    // Nothing to export: the `paged` stage checks the errors.
    Err(_) => "ok\n"
    Ok(document) => pptx_check(document)
  }
}

///|
/// What is wrong with the export of a document, or `ok`.
async fn pptx_check(document : @layout.PagedDocument) -> String noraise {
  let exported = @pptx.pptx(document, @pptx.PptxOptions::default())
  let issues = []
  for warning in exported.warnings {
    if warning.message.is_empty() {
      issues.push("a warning without a message")
    }
  }
  let bytes = match exported.output {
    Ok(bytes) => bytes
    Err(errors) =>
      return "export failed: \{errors.map(e => e.message).join("; ")}\n"
  }
  let deck = @opc.Package::open(bytes.to_fixedarray()) catch {
    error => return "the file does not open: \{error}\n"
  }
  issues.append(pptx_check_deck(document, deck))
  if issues.is_empty() {
    "ok\n"
  } else {
    issues.join("\n") + "\n"
  }
}

///|
/// What is wrong with the deck exported from a document.
fn pptx_check_deck(
  document : @layout.PagedDocument,
  deck : @opc.Package,
) -> Array[String] {
  let issues = []
  let slides = pptx_slide_parts(deck) catch {
    error => return ["no slide list: \{error}"]
  }
  let pages = document.pages()
  if slides.length() != pages.length() {
    issues.push("\{pages.length()} pages, but \{slides.length()} slides")
  } else {
    for i, page in pages {
      let name = slides[i]
      let xml = deck.part_by_name(name).map(part => part.text()) catch {
          _ => None
        }
      guard xml is Some(xml) else {
        issues.push("slide \{i + 1}: \{name} is missing")
        continue
      }
      let drawn = PptxText::new()
      let images = drawn.frame(page.frame)
      let shown = PptxText::new()
      shown.slide(xml)
      if drawn.compare(shown) is Some(difference) {
        issues.push("slide \{i + 1}: \{difference}")
      }
      for issue in pptx_lint(deck, name, xml, images) {
        issues.push("slide \{i + 1}: \{issue}")
      }
      // Its notes, whose shapes and relationships hold to the same rules.
      let notes = deck
        .relationships_for(name)
        .by_type(
          "http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide",
        ) catch {
          _ => []
        }
      for rel in notes {
        let part = pptx_part_name(pptx_dir(name), rel.target)
        let notes_xml = deck.part_by_name(part).map(p => p.text()) catch {
            _ => None
          }
        // A missing part is for the slide's relationship lint.
        guard notes_xml is Some(notes_xml) else {
          if deck.part_by_name(part) is Some(_) {
            issues.push("notes \{i + 1}: \{part} is not text")
          }
          continue
        }
        for issue in pptx_lint(deck, part, notes_xml, 0) {
          issues.push("notes \{i + 1}: \{issue}")
        }
      }
    }
  }
  if pptx_slide_size(deck) is Some(issue) {
    issues.push(issue)
  }
  issues
}

///|
/// The slides' part names, in the deck's order.
fn pptx_slide_parts(deck : @opc.Package) -> Array[String] raise {
  let presentation = "/ppt/presentation.xml"
  let xml = deck.require_part(presentation).text()
  let rels = deck.relationships_for(presentation)
  let names = []
  for element in pptx_elements(xml, "p:sldId") {
    guard pptx_attr(element, "r:id") is Some(id) && rels.by_id(id) is Some(rel) else {
      fail("slide \{element} has no relationship")
    }
    names.push(pptx_part_name("/ppt/", rel.target))
  }
  names
}

///|
/// The name of the part that a relationship of a part in `dir` targets.
fn pptx_part_name(dir : String, target : String) -> String {
  if target.has_prefix("/") {
    return target
  }
  let parts = dir
    .split("/")
    .filter(p => p != "")
    .map(p => p.to_owned())
    .collect()
  for step in target.split("/") {
    match step {
      ".." => ignore(parts.pop())
      "." | "" => ()
      _ => parts.push(step.to_owned())
    }
  }
  "/" + parts.join("/")
}

///|
/// The start tags of the elements named `name` in `xml`, from `<` to `>`.
fn pptx_elements(xml : String, name : String) -> Array[String] {
  let found = []
  let open = "<" + name
  let mut rest = xml[:]
  while rest.find(open) is Some(at) {
    let tail = rest[at:]
    guard tail.find(">") is Some(end) else { break }
    let element = tail[:end + 1]
    // `<a:t` is not `<a:tbl`.
    if element.length() > open.length() &&
      element[open.length()] is (' ' | '>' | '/') {
      found.push(element.to_owned())
    }
    rest = tail[end + 1:]
  }
  found
}

///|
/// The value of an attribute of a start tag.
fn pptx_attr(element : String, name : String) -> String? {
  let key = " " + name + "=\""
  guard element.find(key) is Some(at) else { None }
  let value = element[at + key.length():]
  guard value.find("\"") is Some(end) else { None }
  Some(value[:end].to_owned())
}

///|
/// The letters and digits of some text, as a multiset.
priv struct PptxText {
  counts : Map[Char, Int32]
}

///|
fn PptxText::new() -> PptxText {
  { counts: {}, }
}

///|
fn PptxText::add(self : PptxText, text : String) -> Unit {
  for c in text {
    let c = plain_letter(c)
    if @unicode.is_alphanumeric(c) {
      self.counts.set(c, self.counts.get(c).unwrap_or(0) + 1)
    }
  }
}

///|
/// The text a frame draws, and the number of images in it. Of an item
/// that shares clusters with another, or is raised apart, only its own text
/// counts (`Mark::OwnText`).
fn PptxText::frame(
  self : PptxText,
  frame : @library.Frame,
  hidden~ : ((Array[@library.Point]) -> Bool)? = None,
  equations~ : Array[@library.Location] = [],
) -> Int32 {
  let mut images = 0
  let mut own = None
  for entry in frame.items() {
    let own_text = own
    own = None
    match entry.1 {
      Group(group) => {
        let mask = pptx_mask(hidden, entry.0, group)
        images += self.frame(group.frame, hidden=mask, equations~)
      }
      // A native equation is kept as a whole even if a clip cuts it.
      Tag(Start(elem, flags)) if flags.tagged &&
        @library.EquationElem::of(elem) is Some(_) =>
        equations.push(elem.location().unwrap())
      Tag(End(loc, _, flags)) if flags.tagged && equations.last() == Some(loc) =>
        ignore(equations.pop())
      Mark(OwnText(start, end, _)) => own = Some((start, end))
      Text(text) => {
        if equations.is_empty() && hidden is Some(outside) {
          let box = text.bbox()
          let a = entry.0 + box.min
          let b = entry.0 + box.max
          let pad = match text.stroke {
            Some(s) =>
              @library.Point::splat(
                s.thickness
                .abs()
                .times(@cmp.maximum(1.0, s.miter_limit.get()) / 2.0),
              )
            None => @library.Point::zero()
          }
          if a.is_finite() &&
            b.is_finite() &&
            outside(pptx_corners(a.min(b) - pad, a.max(b) + pad)) {
            continue
          }
        }
        self.add(
          match own_text {
            Some((start, end)) => @syntax.utf8_slice(text.text, start, end)
            None => text.text
          },
        )
      }
      Image(_, _, _) => images += 1
      _ => ()
    }
  }
  images
}

///|
fn pptx_corners(
  a : @library.Point,
  b : @library.Point,
) -> Array[@library.Point] {
  [a, b, @library.Point::new(a.x, b.y), @library.Point::new(b.x, a.y)]
}

///|
/// Check ink against the frame tree independently of slide coordinates.
/// The control points enclose the clip. Intersect with that enclosure,
/// then transform the remaining corners into the parent's coordinates.
fn pptx_mask(
  parent : ((Array[@library.Point]) -> Bool)?,
  pos : @library.Point,
  group : @library.GroupItem,
) -> ((Array[@library.Point]) -> Bool)? {
  let map = (p : @library.Point) => pos + p.transform(group.transform)
  // Keep all four corners through turns between clips. Taking a bounding
  // box on every turn would enlarge the ink even if the turns cancel.
  guard group.clip is Some(clip) else {
    return parent.map(outside => points => outside(points.map(map)))
  }
  let mut lo = @library.Point::splat(@library.Abs::inf())
  let mut hi = @library.Point::splat(-@library.Abs::inf())
  for item in clip.items() {
    match item {
      Move(p) | Line(p) => {
        lo = lo.min(p)
        hi = hi.max(p)
      }
      Cubic(a, b, p) => {
        lo = lo.min(a).min(b).min(p)
        hi = hi.max(a).max(b).max(p)
      }
      Close => ()
    }
  }
  Some(points => {
    let a = points.fold(init=points[0], (p, q) => p.min(q)).max(lo)
    let b = points.fold(init=points[0], (p, q) => p.max(q)).min(hi)
    if lo.x >= hi.x || lo.y >= hi.y || a.x > b.x || a.y > b.y {
      return true
    }
    guard parent is Some(outside) else { return false }
    outside(pptx_corners(a, b).map(map))
  })
}

///|
/// The text a slide shows: its runs and its equations, the numbers of its
/// numbered paragraphs and its letter or digit bullets. The fallback that
/// `mc:AlternateContent` holds for viewers without equations is not
/// counted: it repeats the equation. Nor is a phantom's (`m:phant`) with
/// `m:show` off, which takes room and shows nothing.
fn PptxText::slide(self : PptxText, xml : String) -> Unit {
  // The depth of `mc:Fallback` elements: inside one, nothing counts.
  let mut fallback = 0
  // The phantoms the text is in: whether each shows its content.
  let phantoms : Array[Bool] = []
  let mut text = false
  // A paragraph's level and numbering scheme (its type and start).
  let mut level = 0
  let mut scheme : (String, Int32)? = None
  // The last number at each level of a text body, with its scheme:
  // PowerPoint continues a level's numbers while the scheme and its start
  // stay the same.
  let mut numbers : Array[(String, Int32, Int32)?] = []
  let int = (value : String?) => {
    value.bind(v => {
      try @string.parse_int(v) catch {
        _ => None
      } noraise {
        n => Some(n)
      }
    })
  }
  let mut at = 0
  while at < xml.length() {
    guard xml[at:].find("<") is Some(offset) else { break }
    let start = at + offset
    if text && fallback == 0 && phantoms.iter().all(shown => shown) {
      self.add(pptx_unescape(xml[at:start].to_owned()))
    }
    guard xml[start:].find(">") is Some(close) else { break }
    let tag = xml[start:start + close + 1].to_owned()
    at = start + close + 1
    let name = pptx_tag_name(tag)
    let empty = tag.has_suffix("/>")
    match name {
      "mc:Fallback" => if !empty { fallback += 1 }
      "/mc:Fallback" => if fallback > 0 { fallback -= 1 }
      _ if fallback > 0 => ()
      "m:phant" => if !empty { phantoms.push(true) }
      "/m:phant" => phantoms.pop() |> ignore
      // A phantom's own property; `m:show` is on unless it says off.
      "m:show" if phantoms.last() is Some(_) =>
        phantoms[phantoms.length() - 1] = !(pptx_attr(tag, "m:val")
          is Some("0" | "off" | "false"))
      "a:t" | "m:t" => text = !empty
      "/a:t" | "/m:t" => text = false
      "p:txBody" | "a:txBody" => numbers = Array::make(9, None)
      "a:p" => {
        level = 0
        scheme = None
        if empty {
          self.end_paragraph(numbers, level, scheme)
        }
      }
      "/a:p" => self.end_paragraph(numbers, level, scheme)
      "a:pPr" => level = int(pptx_attr(tag, "lvl")).unwrap_or(0)
      "a:buAutoNum" =>
        scheme = Some(
          (
            pptx_attr(tag, "type").unwrap_or("arabicPeriod"),
            int(pptx_attr(tag, "startAt")).unwrap_or(1),
          ),
        )
      "a:buChar" =>
        if pptx_attr(tag, "char") is Some(bullet) {
          self.add(pptx_unescape(bullet))
        }
      _ => ()
    }
  }
}

///|
/// Count the number PowerPoint draws for a paragraph that ends, and keep
/// the text body's numbering in step.
fn PptxText::end_paragraph(
  self : PptxText,
  numbers : Array[(String, Int32, Int32)?],
  level : Int32,
  scheme : (String, Int32)?,
) -> Unit {
  // Outside a text body (a table cell's `a:txBody` is one).
  guard numbers.length() == 9 else { return }
  let level = level.clamp(min=0, max=8)
  // A shallower paragraph restarts the deeper levels, and one that is not
  // numbered its own.
  for deeper in (level + 1)..<9 {
    numbers[deeper] = None
  }
  match scheme {
    Some((kind, from)) => {
      let n = match numbers[level] {
        Some((before, started, n)) if before == kind && started == from => n + 1
        _ => from
      }
      numbers[level] = Some((kind, from, n))
      self.add(auto_number(kind, n))
    }
    None => numbers[level] = None
  }
}

///|
/// The name of a tag: `name` for a start tag or an empty element, `/name`
/// for an end tag.
fn pptx_tag_name(tag : String) -> String {
  let inner = tag[1:tag.length() - 1]
  let inner = if inner.has_suffix("/") {
    inner[:inner.length() - 1]
  } else {
    inner
  }
  let end = inner.find(" ").unwrap_or(inner.length())
  inner[:end].to_owned()
}

///|
/// The number PowerPoint draws for the `n`th paragraph of an `a:buAutoNum`
/// scheme, without its punctuation.
fn auto_number(scheme : String, n : Int32) -> String {
  if scheme.has_prefix("alphaLc") {
    alpha_number(n)
  } else if scheme.has_prefix("alphaUc") {
    alpha_number(n).to_upper()
  } else if scheme.has_prefix("romanLc") {
    roman_number(n).to_lower()
  } else if scheme.has_prefix("romanUc") {
    roman_number(n)
  } else if scheme.has_prefix("circleNum") && n >= 1 && n <= 20 {
    Int32::unsafe_to_char(0x2460 + n - 1).to_string()
  } else {
    n.to_string()
  }
}

///|
/// a, b, ..., z, aa, bb, ...: PowerPoint repeats the letter.
fn alpha_number(n : Int32) -> String {
  guard n >= 1 else { "" }
  let letter = Int32::unsafe_to_char('a'.to_int() + (n - 1) % 26).to_string()
  letter.repeat((n - 1) / 26 + 1)
}

///|
fn roman_number(n : Int32) -> String {
  let numerals = [
    (1000, "M"),
    (900, "CM"),
    (500, "D"),
    (400, "CD"),
    (100, "C"),
    (90, "XC"),
    (50, "L"),
    (40, "XL"),
    (10, "X"),
    (9, "IX"),
    (5, "V"),
    (4, "IV"),
    (1, "I"),
  ]
  let out = StringBuilder()
  let mut rest = n
  for numeral in numerals {
    while rest >= numeral.0 {
      out.write_string(numeral.1)
      rest -= numeral.0
    }
  }
  out.to_string()
}

///|
fn pptx_unescape(text : String) -> String {
  guard text.contains("&") else { text }
  let out = StringBuilder()
  let mut rest = text[:]
  while rest.find("&") is Some(at) {
    out.write_view(rest[:at])
    let tail = rest[at:]
    // A bare `&` (not well-formed XML) stays as it is.
    guard tail.find(";") is Some(end) && end > 1 else {
      out.write_char('&')
      rest = tail[1:]
      continue
    }
    let entity = tail[1:end].to_owned()
    let decoded = match entity {
      "amp" => Some('&')
      "lt" => Some('<')
      "gt" => Some('>')
      "quot" => Some('"')
      "apos" => Some('\'')
      _ if entity.has_prefix("#x") =>
        try @string.parse_int(entity[2:], radix=16) catch {
          _ => None
        } noraise {
          n => n.to_char()
        }
      _ if entity.has_prefix("#") =>
        try @string.parse_int(entity[1:]) catch {
          _ => None
        } noraise {
          n => n.to_char()
        }
      _ => None
    }
    match decoded {
      Some(c) => {
        out.write_char(c)
        rest = tail[end + 1:]
      }
      // Not an entity: the `&` stays, and what follows is read again.
      None => {
        out.write_char('&')
        rest = tail[1:]
      }
    }
  }
  out.write_view(rest)
  out.to_string()
}

///|
/// A mathematical letter or digit as the plain one it styles (U+1D400 to
/// U+1D7FF and the letterlike symbols that fill its gaps).
fn plain_letter(c : Char) -> Char {
  let code = c.to_int()
  let latin = (index : Int32) => {
    Int32::unsafe_to_char(
      if index < 26 {
        'A'.to_int() + index
      } else {
        'a'.to_int() + index - 26
      },
    )
  }
  if code >= 0x1D400 && code < 0x1D6A4 {
    latin((code - 0x1D400) % 52)
  } else if code == 0x1D6A4 {
    'ı'
  } else if code == 0x1D6A5 {
    'ȷ'
  } else if code >= 0x1D6A8 && code < 0x1D7CA {
    let index = (code - 0x1D6A8) % 58
    let greek = match index {
      _ if index < 17 => 0x391 + index
      17 => 0x3F4
      _ if index < 25 => 0x391 + index
      25 => 0x2207
      _ if index < 51 => 0x3B1 + index - 26
      51 => 0x2202
      52 => 0x3F5
      53 => 0x3D1
      54 => 0x3F0
      55 => 0x3D5
      56 => 0x3F1
      _ => 0x3D6
    }
    Int32::unsafe_to_char(greek)
  } else if code >= 0x1D7CE && code <= 0x1D7FF {
    Int32::unsafe_to_char('0'.to_int() + (code - 0x1D7CE) % 10)
  } else {
    match c {
      'ℎ' => 'h'
      'ℬ' => 'B'
      'ℰ' => 'E'
      'ℱ' => 'F'
      'ℋ' | 'ℌ' | 'ℍ' => 'H'
      'ℐ' | 'ℑ' => 'I'
      'ℒ' => 'L'
      'ℳ' => 'M'
      'ℛ' | 'ℜ' | 'ℝ' => 'R'
      'ℯ' => 'e'
      'ℊ' => 'g'
      'ℴ' => 'o'
      'ℭ' | 'ℂ' => 'C'
      'ℨ' | 'ℤ' => 'Z'
      'ℕ' => 'N'
      'ℙ' => 'P'
      'ℚ' => 'Q'
      _ => c
    }
  }
}

///|
/// How the drawn text and the shown text differ: the letters and digits
/// only one of them has.
fn PptxText::compare(self : PptxText, shown : PptxText) -> String? {
  let lost = StringBuilder()
  let extra = StringBuilder()
  let chars = []
  for c, _ in self.counts {
    chars.push(c)
  }
  for c, _ in shown.counts {
    if !self.counts.contains(c) {
      chars.push(c)
    }
  }
  chars.sort()
  for c in chars {
    let drawn = self.counts.get(c).unwrap_or(0)
    let seen = shown.counts.get(c).unwrap_or(0)
    for _ in 0..<(drawn - seen) {
      lost.write_char(c)
    }
    for _ in 0..<(seen - drawn) {
      extra.write_char(c)
    }
  }
  let lost = lost.to_string()
  let extra = extra.to_string()
  guard lost != "" || extra != "" else { None }
  let parts = []
  if lost != "" {
    parts.push("text lost \{lost.escape()}")
  }
  if extra != "" {
    parts.push("text added \{extra.escape()}")
  }
  Some(parts.join(", "))
}

///|
/// What is wrong with a slide's parts, apart from its text.
fn pptx_lint(
  deck : @opc.Package,
  name : String,
  xml : String,
  images : Int32,
) -> Array[String] {
  let issues = []
  // The shapes, without the fallbacks of equations, which repeat their
  // shapes.
  let shapes = pptx_without_fallbacks(xml)
  // Without the slide tree's own group, whose extent is none.
  let drawn = match shapes.find("</p:grpSpPr>") {
    Some(at) => shapes[at:].to_owned()
    None => shapes
  }
  // Shape ids are unique, the slide tree's own among them.
  let ids = @hashset.HashSet([])
  for element in pptx_elements(shapes, "p:cNvPr") {
    if pptx_attr(element, "id") is Some(id) {
      if ids.contains(id) {
        issues.push("shape id \{id} is used twice")
      }
      ids.insert(id)
    }
  }
  // Every relationship it refers to exists.
  let rels = deck.relationships_for(name) catch {
    error => {
      issues.push("its relationships do not open: \{error}")
      return issues
    }
  }
  for attribute in ["r:embed", "r:id", "r:link"] {
    for at in pptx_attribute_values(xml, attribute) {
      if rels.by_id(at) is None {
        issues.push("\{attribute}=\"\{at}\" has no relationship")
      }
    }
  }
  // And every part it targets.
  for rel in rels.items() {
    if rel.target_mode is Internal {
      let target = pptx_part_name(pptx_dir(name), rel.target)
      if deck.part_by_name(target) is None {
        issues.push("\{rel.id} targets \{target}, which is missing")
      }
    }
  }
  // No shape without a size, or with a negative one.
  for element in pptx_elements(drawn, "a:ext") {
    // An `a:ext` of an extension list has no size.
    guard pptx_attr(element, "cx") is Some(cx) &&
      pptx_attr(element, "cy") is Some(cy) else {
      continue
    }
    if cx.has_prefix("-") || cy.has_prefix("-") || (cx == "0" && cy == "0") {
      issues.push("a shape of size \{cx} x \{cy}")
    }
  }
  // Pictures only for the author's images.
  let pictures = pptx_elements(shapes, "p:pic").length()
  if pictures > images {
    issues.push("\{pictures} pictures for \{images} images")
  }
  issues
}

///|
/// `xml` without the `mc:Fallback` elements of its `mc:AlternateContent`,
/// nested or empty ones included.
fn pptx_without_fallbacks(xml : String) -> String {
  guard xml.contains("<mc:Fallback") else { xml }
  let out = StringBuilder()
  let mut depth = 0
  let mut at = 0
  while xml[at:].find("<") is Some(offset) {
    let start = at + offset
    if depth == 0 {
      out.write_view(xml[at:start])
    }
    guard xml[start:].find(">") is Some(close) else {
      at = start
      break
    }
    let tag = xml[start:start + close + 1]
    at = start + close + 1
    match pptx_tag_name(tag.to_owned()) {
      "mc:Fallback" => if !tag.has_suffix("/>") { depth += 1 }
      "/mc:Fallback" => if depth > 0 { depth -= 1 }
      _ => if depth == 0 { out.write_view(tag) }
    }
  }
  if depth == 0 {
    out.write_view(xml[at:])
  }
  out.to_string()
}

///|
/// The folder of a part, for the targets of its relationships.
fn pptx_dir(part : String) -> String {
  match part.rev_find("/") {
    Some(at) => part[:at + 1].to_owned()
    None => "/"
  }
}

///|
/// The values of an attribute anywhere in `xml`.
fn pptx_attribute_values(xml : String, name : String) -> Array[String] {
  let found = []
  let key = " " + name + "=\""
  let mut rest = xml[:]
  while rest.find(key) is Some(at) {
    let value = rest[at + key.length():]
    guard value.find("\"") is Some(end) else { break }
    found.push(value[:end].to_owned())
    rest = value[end:]
  }
  found
}

///|
/// An issue with the slide size: PowerPoint takes 1 to 56 inches.
fn pptx_slide_size(deck : @opc.Package) -> String? {
  let xml = deck.part_by_name("/ppt/presentation.xml").map(part => part.text()) catch {
      _ => None
    }
  guard xml is Some(xml) && pptx_elements(xml, "p:sldSz") is [size, ..] else {
    return Some("no slide size")
  }
  let emu = (key : String) => {
    pptx_attr(size, key).bind(v => {
      try @string.parse_int64(v) catch {
        _ => None
      } noraise {
        n => Some(n)
      }
    })
  }
  let inch = 914400L
  match (emu("cx"), emu("cy")) {
    (Some(cx), Some(cy)) if cx >= inch &&
      cy >= inch &&
      cx <= 56L * inch &&
      cy <= 56L * inch => None
    _ => Some("a slide size PowerPoint does not take")
  }
}
