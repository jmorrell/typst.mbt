// The slide model for pages built by hand: sizes, placement and
// backgrounds.

///|
fn page(width : Double, height : Double, fill? : @library.Paint) -> PageModel {
  {
    index: 0,
    size: @library.Axes::new(@library.Abs::pt(width), @library.Abs::pt(height)),
    fill,
    root: Block::new(Root, None),
    links: Links::none(),
    pdfpc: [],
    lines: [],
    extents: Map([]),
    downs: [],
    shifts: [],
    underlines: [],
    levels: [],
    objects: [],
    spaces: [],
  }
}

///|
/// Plans the pages as a document's, numbered in order.
fn plan_pages(pages : Array[PageModel]) -> (DeckPlan, Array[String]) {
  let warnings = Warnings::new()
  let plan = plan_deck(
    (Default::default() : @library.DocumentInfo),
    pages.mapi((i, page) => { ..page, index: i, }),
    PptxOptions::default(),
    warnings,
  )
  let messages = warnings
    .diagnostics()
    .map(w => {
      let hints = w.hints.map(h => " (\{h.v})").join("")
      "\{w.message}\{hints}"
    })
  (plan, messages)
}

///|
fn sizes(plan : DeckPlan) -> String {
  "\{plan.width}x\{plan.height}"
}

///|
fn fill_str(fill : FillPlan?) -> String {
  match fill {
    None => "none"
    Some(fill) => fill.describe()
  }
}

///|
test "a 16:9 page keeps its size, at 12700 EMU per point" {
  let (plan, warnings) = plan_pages([page(960.0, 540.0), page(960.0, 540.0)])
  inspect(sizes(plan), content="12192000x6858000")
  debug_inspect(warnings, content="[]")
}

///|
test "pages over 56 in scale the deck down" {
  let (plan, warnings) = plan_pages([page(8064.0, 4536.0)])
  inspect(sizes(plan), content="51206400x28803600")
  debug_inspect(
    warnings,
    content=(
      #|["the pages are larger than PowerPoint's largest slide (56 in) (the slides are scaled down to fit)"]
    ),
  )
}

///|
test "pages under 1 in scale the deck up" {
  let (plan, warnings) = plan_pages([page(36.0, 18.0)])
  inspect(
    sizes(plan),
    content=(
      #|1828800x914400
    ),
  )
  inspect(warnings.length(), content="1")
}

///|
test "pages of another size are reported" {
  let (plan, warnings) = plan_pages([
    page(960.0, 540.0),
    page(540.0, 540.0),
    page(960.0, 540.0),
  ])
  inspect(sizes(plan), content="12192000x6858000")
  debug_inspect(
    warnings,
    content=(
      #|["a PPTX deck has one slide size, but the pages have different sizes (page 2 is scaled to fit the size of page 1)"]
    ),
  )
}

///|
test "a background shared by every page goes on the master" {
  let blue = @library.Paint::Solid(
    @library.Color::from_u8(0x10, 0x20, 0x30, 255),
  )
  let (plan, _) = plan_pages([
    page(960.0, 540.0, fill=blue),
    page(960.0, 540.0, fill=blue),
  ])
  inspect(
    fill_str(plan.master_background),
    content=(
      #|#102030
    ),
  )
  debug_inspect(
    plan.slides.map(s => fill_str(s.background)),
    content=(
      #|["none", "none"]
    ),
  )
}

///|
test "different backgrounds stay on their slides" {
  let blue = @library.Paint::Solid(
    @library.Color::from_u8(0x10, 0x20, 0x30, 128),
  )
  let (plan, _) = plan_pages([page(960.0, 540.0, fill=blue), page(960.0, 540.0)])
  inspect(fill_str(plan.master_background), content="none")
  debug_inspect(
    plan.slides.map(s => fill_str(s.background)),
    content=(
      #|["#102030/80", "none"]
    ),
  )
}

///|
test "dates are W3CDTF, with a time only when the zone is known" {
  let date = @library.Datetime::from_ymd(2026, 12, 11)
  let time = @library.Datetime::from_ymd_hms(2026, 1, 2, 3, 4, 5)
  debug_inspect(
    [
      date.bind(d => w3cdtf(d, None)),
      time.bind(d => w3cdtf(d, None)),
      time.bind(d => w3cdtf(d, Some(0))),
      time.bind(d => w3cdtf(d, Some(330))),
      time.bind(d => w3cdtf(d, Some(-90))),
      @library.Datetime::from_hms(3, 4, 5).bind(d => w3cdtf(d, Some(0))),
      @library.Datetime::from_ymd(7, 1, 1).bind(d => w3cdtf(d, None)),
    ],
    content=(
      #|[
      #|  Some("2026-12-11"),
      #|  Some("2026-01-02"),
      #|  Some("2026-01-02T03:04:05Z"),
      #|  Some("2026-01-02T03:04:05+05:30"),
      #|  Some("2026-01-02T03:04:05-01:30"),
      #|  None,
      #|  Some("0007-01-01"),
      #|]
    ),
  )
}

///|
test "a timestamp offset is under a day" {
  let time = @library.Datetime::from_ymd_hms(2026, 1, 2, 3, 4, 5).unwrap()
  inspect(Timestamp::new_local(time, 24 * 60) is None, content="true")
  inspect(
    Timestamp::new_local(time, -(23 * 60 + 59)) is Some(_),
    content="true",
  )
}

///|
test "an empty document plans a 4:3 deck without slides" {
  let (plan, warnings) = plan_pages([])
  inspect(sizes(plan), content="9144000x6858000")
  inspect(plan.slides.length(), content="0")
  debug_inspect(warnings, content="[]")
}

///|
test "an aspect ratio PowerPoint cannot hold is reported" {
  // Scaling up would push the height past 56 in, so the width is clamped.
  let (plan, warnings) = plan_pages([page(36.0, 4000.0)])
  inspect(sizes(plan), content="914400x50800000")
  debug_inspect(
    warnings,
    content=(
      #|["the pages' aspect ratio is outside what PowerPoint supports (1:56 to 56:1) (the slides have the nearest supported shape and the pages are scaled to fit)"]
    ),
  )
  // Scaling down pushes the height under 1 in, so it is clamped.
  let (plan, warnings) = plan_pages([page(8064.0, 72.0)])
  inspect(sizes(plan), content="51206400x914400")
  inspect(warnings.length(), content="2")
}

///|
test "many resized pages are listed briefly" {
  let pages = [page(960.0, 540.0)]
  for _ in 0..<7 {
    pages.push(page(540.0, 540.0))
  }
  let (_, warnings) = plan_pages(pages)
  debug_inspect(
    warnings,
    content=(
      #|["a PPTX deck has one slide size, but the pages have different sizes (pages 2, 3, 4, 5, 6, … (7 pages) are scaled to fit the size of page 1)"]
    ),
  )
}

///|
/// Links in a deck without pages to point to.
fn Links::none() -> Links {
  { position: _ => None, pages: 0, here: -1, }
}

///|
test "resized pages are named by their page in the document" {
  // Pages 2 to 4 of a document, as `--pages 2-4` selects them.
  let warnings = Warnings::new()
  let pages = [page(960.0, 540.0), page(540.0, 540.0), page(960.0, 540.0)].mapi((
      i,
      page,
    ) => { ..page, index: i + 1, },
  )
  ignore(
    plan_deck(
      (Default::default() : @library.DocumentInfo),
      pages,
      PptxOptions::default(),
      warnings,
    ),
  )
  debug_inspect(
    warnings.diagnostics().map(w => w.hints.map(h => h.v).join("")),
    content=(
      #|["page 3 is scaled to fit the size of page 2"]
    ),
  )
}
