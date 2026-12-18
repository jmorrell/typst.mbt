// Stage 2: the slide model.
//
// Positions and sizes are in EMU (English Metric Units, 12700 per point).
// The model holds no office.mbt types, so changes to that API stay in
// `emit`.

///|
let emu_per_pt : Double = 12700.0

///|
/// PowerPoint's smallest slide side, 1 in.
let min_slide_emu : Int64 = 914_400L

///|
/// PowerPoint's largest slide side, 56 in.
let max_slide_emu : Int64 = 51_206_400L

///|
priv struct DeckPlan {
  /// The slide width in EMU.
  width : Int64
  /// The slide height in EMU.
  height : Int64
  /// A background shared by every slide, set on the master.
  master_background : FillPlan?
  slides : Array[SlidePlan]
  properties : PropertiesPlan
  /// The theme's fonts; `None` keeps the template's.
  fonts : ThemeFonts?
  /// The slide that shows each page of the document, by its index; -1 for
  /// a page that is not exported.
  slide_of_page : Array[Int32]
  /// Where the deck's sections start, in order.
  sections : Array[SectionPlan]
}

///|
/// Provenance is not part of the visual equality used to merge subslides.
priv struct Origin[T](T)

///|
impl[T] Eq for Origin[T] with fn equal(_, _) {
  true
}

///|
priv struct SlidePlan {
  /// The slide's own background; `None` shows the master's.
  background : FillPlan?
  layout : LayoutPlan
  /// The slide's shapes, in drawing order.
  shapes : Array[ShapePlan]
  /// The speaker notes, a paragraph each.
  notes : Array[String]
  /// What appears on clicks, in order, when the slide is the subslides of
  /// a page.
  builds : Array[BuildPlan]
}

///|
/// A shape on a slide.
priv enum ShapePlan {
  /// A text box, or a placeholder of the slide's layout.
  TextBox(TextBoxPlan)
  /// A rectangle, an ellipse, a line or a freeform, perhaps with text in
  /// it.
  Geom(GeomPlan)
  /// An image the author put on the page.
  Picture(PicturePlan)
  /// A table, with its cells' text.
  Table(TablePlan)
}

///|
/// The text of a shape, if it has any.
fn ShapePlan::text(self : ShapePlan) -> TextBoxPlan? {
  match self {
    TextBox(text) => Some(text)
    Geom(geom) => geom.text.map(seat => seat.text)
    Picture(_) | Table(_) => None
  }
}

///|
/// All the text of a shape: a table's is in its cells.
fn ShapePlan::texts(self : ShapePlan) -> Array[TextBoxPlan] {
  match self {
    Table(table) => table.cells.filter_map(cell => cell.text.map(s => s.text))
    _ => self.text().map(text => [text]).unwrap_or([])
  }
}

///|
fn ShapePlan::is_table(self : ShapePlan) -> Bool {
  self is Table(_)
}

///|
fn ShapePlan::order(self : ShapePlan) -> Int32 {
  match self {
    // Over whatever is drawn among its text.
    TextBox(text) => text.drawn.last
    Geom(geom) => geom.order
    Picture(picture) => picture.order
    Table(table) => table.order
  }
}

///|
/// The theme's fonts, as PowerPoint names them (see `Face`).
priv struct ThemeFonts {
  /// The heading font.
  major : String
  /// The body font.
  minor : String
}

///|
/// The document metadata, as the core properties hold it.
priv struct PropertiesPlan {
  title : String?
  creator : String?
  description : String?
  keywords : String?
  /// A W3CDTF date or date and time.
  created : String?
}

///|
fn plan_deck(
  info : @library.DocumentInfo,
  pages : Array[PageModel],
  options : PptxOptions,
  warnings : Warnings,
  rows? : EquationRows,
  mapping~ : Bool = false,
) -> DeckPlan {
  let (width, height) = plan_sizes(pages, warnings)
  let fills = plan_fills(pages, warnings)
  let shared = !fills.is_empty() &&
    fills[0] is Some(_) &&
    fills.iter().all(fill => fill == fills[0])
  let master_background = if shared { fills[0] } else { None }
  let fits = pages.map(page => page_fit(page.size, width, height))
  let media = Media::new(shown_sizes(pages, fits))
  let columns = table_columns(pages)
  // What the rows of broken equations draw, on every page walked.
  let rows = rows.unwrap_or_else(() => equation_rows(pages))
  let marks = pages.map(page => PageMarks::of(page.pdfpc))
  // The hidden heading that the first subslide of a slide shows as its
  // title. Touying hides the heading on that subslide only, and hides what
  // comes after a pause, headings too: the later subslides show its title.
  let mut slide_title = None
  let slides = pages.mapi((i, page) => {
    let fit = fits[i]
    let geoms = plan_shapes(page, fit, warnings)
    let tables = plan_tables(page, fit, columns, geoms, warnings)
    let pictures = plan_pictures(page, fit, media, warnings)
    let boxes = plan_text(
      page,
      fit,
      geoms,
      tables.slots,
      rows,
      warnings,
      mapping,
    )
    let seated = seat_cells(boxes, tables, geoms, pictures)
    let later = continues(marks, i)
    let hidden = if later {
      slide_title.map(title => [title]).unwrap_or([])
    } else {
      let own = []
      hidden_headings(page.root, own)
      own
    }
    let (layout, title) = plan_title(hidden, boxes)
    if !later {
      slide_title = title
    }
    let hosted = hosts(geoms, boxes, pictures, tables.plans, seated)
    let shapes = []
    for i, box in boxes {
      if seated[i] {
        continue
      }
      match hosted[i] {
        Some((k, seat)) => {
          let geom = geoms[k]
          geoms[k] = match seat.text.lift_link() {
            Some((text, link)) if geom.link is None || geom.link == Some(link) =>
              { ..geom, link: Some(link), text: Some({ ..seat, text, }), }
            _ => { ..geom, text: Some(seat), }
          }
        }
        None =>
          shapes.push(
            TextBox(
              match box.lift_link() {
                Some((box, link)) => { ..box, link: Some(link), }
                None => box
              },
            ),
          )
      }
    }
    for geom in geoms {
      shapes.push(Geom(geom))
    }
    for picture in pictures {
      shapes.push(Picture(picture))
    }
    for table in tables.plans {
      shapes.push(Table(table))
    }
    // Later shapes on top. The order of a page's items is unique, but a
    // table is under what its first item is: a shape in a cell.
    shapes.sort_by((a, b) => {
      match a.order().compare(b.order()) {
        0 => b.is_table().compare(a.is_table())
        c => c
      }
    })
    {
      background: if shared {
        None
      } else {
        fills[i]
      },
      layout,
      shapes,
      notes: [],
      builds: [],
    }
  })
  let (slides, slide_of_kept, sections) = present(
    pages,
    marks,
    slides,
    options.merge_subslides,
  )
  let documented = pages.fold(init=0, (n, page) => {
    @cmp.maximum(n, page.index + 1)
  })
  let slide_of_page = Array::make(documented, -1)
  for k, page in pages {
    slide_of_page[page.index] = slide_of_kept[k]
  }
  {
    width,
    height,
    master_background,
    slides,
    properties: plan_properties(info, options),
    fonts: theme_fonts(slides),
    slide_of_page,
    sections,
  }
}

///|
/// How a page fits on a slide: scaled to fit and centred.
fn page_fit(size : @library.Size, width : Int64, height : Int64) -> PageFit {
  let (w, h) = page_emu(size)
  let scale = @cmp.minimum(width.to_double() / w, height.to_double() / h)
  {
    scale,
    dx: (width.to_double() - w * scale) / 2.0 / emu_per_pt,
    dy: (height.to_double() - h * scale) / 2.0 / emu_per_pt,
  }
}

///|
/// The theme fonts: the fonts of most heading and body text.
///
/// Runs in these fonts refer to the theme, so that changing the theme's
/// fonts in PowerPoint restyles the deck.
fn theme_fonts(slides : Array[SlidePlan]) -> ThemeFonts? {
  let heading : Map[String, Int32] = Map([])
  let body : Map[String, Int32] = Map([])
  for slide in slides {
    for shape in slide.shapes {
      for text in shape.texts() {
        let counts = if text.role == Body { body } else { heading }
        for par in text.paragraphs {
          for piece in par.pieces {
            if piece is Run(run, style) {
              counts[style.font] = counts.get(style.font).unwrap_or(0) +
                run.length()
            }
          }
        }
      }
    }
  }
  let most = (counts : Map[String, Int32]) => {
    let mut best = None
    for font, count in counts {
      match best {
        Some((_, n)) if n >= count => ()
        _ => best = Some((font, count))
      }
    }
    best.map(b => b.0)
  }
  match (most(heading), most(body)) {
    (Some(major), Some(minor)) => Some({ major, minor, })
    (Some(font), None) | (None, Some(font)) =>
      Some({ major: font, minor: font, })
    (None, None) => None
  }
}

///|
/// The slide size, in EMU.
///
/// The first page sets it, scaled into PowerPoint's limits when needed. A
/// deck has one slide size, so pages of another size are reported, and
/// their content is scaled to fit and centred (`page_fit`).
fn plan_sizes(pages : Array[PageModel], warnings : Warnings) -> (Int64, Int64) {
  guard !pages.is_empty() else {
    // PowerPoint's default 4:3 slide.
    return (9_144_000L, 6_858_000L)
  }
  let min = min_slide_emu.to_double()
  let max = max_slide_emu.to_double()
  let (w0, h0) = page_emu(pages[0].size)
  // Scale the whole deck into PowerPoint's limits.
  let mut s = 1.0
  if w0 > max || h0 > max {
    s = @cmp.minimum(max / w0, max / h0)
    warnings.once(
      @syntax.Span::detached(),
      "the pages are larger than PowerPoint's largest slide (56 in)",
      hint="the slides are scaled down to fit",
    )
  } else if w0 < min || h0 < min {
    let up = @cmp.maximum(min / w0, min / h0)
    if w0 * up <= max && h0 * up <= max {
      s = up
      warnings.once(
        @syntax.Span::detached(),
        "the pages are smaller than PowerPoint's smallest slide (1 in)",
        hint="the slides are scaled up to fit",
      )
    }
  }
  let width = clamp_slide(w0 * s)
  let height = clamp_slide(h0 * s)
  if width.to_double() != (w0 * s).round() ||
    height.to_double() != (h0 * s).round() {
    warnings.once(
      @syntax.Span::detached(),
      "the pages' aspect ratio is outside what PowerPoint supports (1:56 to 56:1)",
      hint="the slides have the nearest supported shape and the pages are scaled to fit",
    )
  }
  let resized = []
  for page in pages {
    let (w, h) = page_emu(page.size)
    if (w - w0).abs() > 1.0 || (h - h0).abs() > 1.0 {
      resized.push(page.index + 1)
    }
  }
  if !resized.is_empty() {
    let shown = resized[:@cmp.minimum(resized.length(), 5)]
      .iter()
      .map(n => n.to_string())
      .collect()
      .join(", ")
    let list = if resized.length() > 5 {
      "\{shown}, … (\{resized.length()} pages)"
    } else {
      shown
    }
    let which = if resized.length() == 1 {
      "page \{list} is"
    } else {
      "pages \{list} are"
    }
    warnings.once(
      @syntax.Span::detached(),
      "a PPTX deck has one slide size, but the pages have different sizes",
      hint="\{which} scaled to fit the size of page \{pages[0].index + 1}",
    )
  }
  (width, height)
}

///|
/// The size of a page in EMU, at least one EMU on each side.
fn page_emu(size : @library.Size) -> (Double, Double) {
  (
    @cmp.maximum(size.x.to_pt() * emu_per_pt, 1.0),
    @cmp.maximum(size.y.to_pt() * emu_per_pt, 1.0),
  )
}

///|
fn clamp_slide(emu : Double) -> Int64 {
  let emu = emu.round().to_int64()
  if emu < min_slide_emu {
    min_slide_emu
  } else if emu > max_slide_emu {
    max_slide_emu
  } else {
    emu
  }
}

///|
/// The background of each page.
fn plan_fills(
  pages : Array[PageModel],
  warnings : Warnings,
) -> Array[FillPlan?] {
  pages.map(page => {
    page.fill.bind(fill => {
      plan_paint(
        fill,
        @syntax.Span::detached(),
        warnings,
        what="slide background",
      )
    })
  })
}

///|
fn plan_properties(
  info : @library.DocumentInfo,
  options : PptxOptions,
) -> PropertiesPlan {
  // An explicit date has no time zone; the timestamp option has one.
  let created = match info.date {
    Custom(date) => date.bind(d => w3cdtf(d, None))
    Auto => options.timestamp.bind(t => w3cdtf(t.datetime, Some(t.offset)))
  }
  {
    title: info.title,
    creator: if !info.author.is_empty() {
      Some(info.author.join(", "))
    } else {
      None
    },
    description: info.description,
    keywords: if !info.keywords.is_empty() {
      Some(info.keywords.join(", "))
    } else {
      None
    },
    created,
  }
}

///|
/// A date as W3CDTF.
///
/// W3CDTF needs a time zone whenever it has a time. With `offset` (minutes
/// east of UTC) the time is written with it. Without one (Typst datetimes
/// carry no time zone), only the date is written rather than claiming UTC.
fn w3cdtf(date : @library.Datetime, offset : Int32?) -> String? {
  guard date.year() is Some(year) &&
    year >= 0 &&
    year <= 9999 &&
    date.month() is Some(month) &&
    date.day() is Some(day) else {
    return None
  }
  let ymd = "\{pad(year, 4)}-\{pad(month, 2)}-\{pad(day, 2)}"
  match (offset, date.hour(), date.minute(), date.second()) {
    (Some(offset), Some(h), Some(m), Some(s)) => {
      let zone = if offset == 0 {
        "Z"
      } else {
        let sign = if offset < 0 { "-" } else { "+" }
        let o = offset.abs()
        "\{sign}\{pad(o / 60, 2)}:\{pad(o % 60, 2)}"
      }
      Some("\{ymd}T\{pad(h, 2)}:\{pad(m, 2)}:\{pad(s, 2)}\{zone}")
    }
    _ => Some(ymd)
  }
}

///|
fn pad(n : Int32, width : Int32) -> String {
  let s = n.to_string()
  "0".repeat(width - s.length()) + s
}
