// Stage 3: the slide model as a PPTX file, through office.mbt.

///|
fn emit(
  plan : DeckPlan,
  attachment : Bytes?,
) -> Bytes raise @presentation.PptxError {
  let deck = @presentation.Presentation::new()
  deck.set_slide_size_mut(Custom(Emu(plan.width), Emu(plan.height)))
  if plan.master_background is Some(fill) {
    deck.set_master_background_mut(0, background(fill))
  }
  // Create every slide before filling any, so that links to later slides
  // resolve (§3.5).
  add_slides(deck, plan.slides)
  if plan.fonts is Some(fonts) {
    deck.set_theme_fonts_mut(
      major=@theme.FontCollection::of_typefaces(
        fonts.major,
        ea=fonts.major,
        cs=fonts.major,
      ),
      minor=@theme.FontCollection::of_typefaces(
        fonts.minor,
        ea=fonts.minor,
        cs=fonts.minor,
      ),
    )
  }
  for i, slide in plan.slides {
    let writer = { fonts: plan.fonts, slides: plan.slide_of_page, here: i, }
    let current = deck.slide_at(i)
    let first_id = current.next_shape_id()
    let shapes = []
    for j, shape in slide.shapes {
      let id = first_id + j
      shapes.push(
        match shape {
          TextBox(text) => text_box(text, id, writer)
          Geom(geom) => geom_shape(geom, id, writer)
          Picture(picture) => picture_shape(deck, i, picture, id, writer)
          Table(table) => table_frame(table, id, writer)
        },
      )
    }
    let filled : @slide.Slide = {
      ..current,
      background: slide.background.map(background),
      shapes: [..current.shapes, ..shapes],
    }
    deck.update_slide_mut(
      i,
      if slide.builds.is_empty() {
        filled
      } else {
        filled.with_animations(timeline(slide.builds, first_id))
      },
    )
    if !slide.notes.is_empty() {
      deck.set_notes_mut(i, slide.notes.join("\n"))
    }
  }
  if !plan.sections.is_empty() {
    deck.set_sections_mut(
      plan.sections.map(section => {
        title: section.title,
        start: section.start,
      }),
    )
  }
  deck.set_core_properties_mut(core_properties(plan.properties))
  if attachment is Some(bytes) {
    embed_source_map(deck.opc_package(), bytes) catch {
      error => raise @presentation.PptxError::OpcFailure(error.to_string())
    }
  }
  Bytes::from_array(deck.save())
}

///|
fn embed_source_map(
  pkg : @opc.Package,
  bytes : Bytes,
) -> Unit raise @opc.OpcError {
  let name = "/ppt/" + @sourcemap.attachment_name
  let mime = "application/vnd.typst.sourcemap+json"
  pkg.add_part(@opc.Part::new(name, mime, bytes.to_fixedarray()))
  pkg.set_content_types(pkg.content_types().with_override(name, mime))
  pkg.regenerate_content_types_part()
  let source = "/ppt/presentation.xml"
  let rels = pkg
    .relationships_for(source)
    .with_relationship({
      id: "rIdTypstSourceMap",
      rel_type: "https://typst.app/relationships/sourcemap",
      target: @sourcemap.attachment_name,
      target_mode: Internal,
    })
  let part = @opc.Part::new(
    @opc.rels_path_for(source),
    @opc.rels_content_type,
    rels.serialize(),
  )
  guard! pkg.replace_part(part)
}

///|
/// The clicks of a slide: what appears on a click appears at once, in
/// drawing order. `first_id` is the id of the slide's first shape.
fn timeline(builds : Array[BuildPlan], first_id : Int32) -> @slide.Timeline {
  let mut timeline = @slide.Timeline::new()
  let mut click = 0
  for build in builds {
    let id = first_id + build.shape
    let effect : @slide.AnimEffect = Entrance(Appear)
    timeline = if build.click != click {
      click = build.click
      timeline.on_click(effect, id, paragraph?=build.paragraph)
    } else {
      timeline.with_previous(effect, id, paragraph?=build.paragraph)
    }
  }
  timeline
}

///|
/// Add the slides, each on its layout, a run of slides on one layout at a
/// time. Layout 0 of the default template is "Blank"; office.mbt adds the
/// others with a first slide on them.
fn add_slides(
  deck : @presentation.Presentation,
  slides : Array[SlidePlan],
) -> Unit raise @presentation.PptxError {
  let mut start = 0
  while start < slides.length() {
    let layout = slides[start].layout
    let mut end = start + 1
    while end < slides.length() && slides[end].layout == layout {
      end += 1
    }
    let (kind, added) : (@slide_master.SlideLayoutType, Int32) = match layout {
      Blank => (Blank, 0)
      TitleOnly => {
        ignore(deck.add_title_only_slide_mut())
        (TitleOnly, 1)
      }
      TitleSlide => {
        ignore(deck.add_title_slide_mut())
        (Title, 1)
      }
    }
    if end - start > added {
      ignore(deck.add_slides_mut(layout_index(deck, kind), end - start - added))
    }
    start = end
  }
}

///|
/// The index of the deck's layout of a type.
fn layout_index(
  deck : @presentation.Presentation,
  kind : @slide_master.SlideLayoutType,
) -> Int32 raise @presentation.PptxError {
  guard deck.slide_layouts().search_by(l => l.layout_type == kind)
    is Some(index) else {
    raise @presentation.PptxError::Malformed("no layout of the slide's type")
  }
  index
}

///|
fn background(fill : FillPlan) -> @slide.Background {
  Properties(@slide.BackgroundProperties::of_fill(fill_of(fill)))
}

///|
fn fill_of(fill : FillPlan) -> @oxml.Fill {
  let gradient = (stops : Array[StopPlan], direction) => {
    @oxml.Fill::GradientFill({
      stops: stops.map(stop => {
        position: Percentage(stop.position),
        color: color_of(stop.color),
      }),
      direction,
      rotate_with_shape: Some(true),
      flip: None,
      extension: [],
    })
  }
  match fill {
    SolidPlan(color) => SolidFill(color_of(color))
    // Not scaled: the angle is as it looks, as Typst's is.
    LinearPlan(angle, stops) => gradient(stops, Linear(Angle(angle), false))
    // The focus is the point the gradient radiates from.
    RadialPlan(cx, cy, stops) =>
      gradient(
        stops,
        PathCircle(
          Some({
            left: Percentage(cx * 100.0),
            top: Percentage(cy * 100.0),
            right: Percentage((1.0 - cx) * 100.0),
            bottom: Percentage((1.0 - cy) * 100.0),
          }),
        ),
      )
  }
}

///|
fn color_of(color : Rgba) -> @oxml.Color {
  let rgb = @oxml.Color::srgb(@units.RgbColor::new(color.r, color.g, color.b))
  if color.a == 255 {
    rgb
  } else {
    rgb.with_alpha(Percentage(color.a.to_double() * 100.0 / 255.0))
  }
}

///|
/// A translucent colour as it shows on white. PowerPoint draws a highlight
/// opaque, whatever its alpha, and Typst's default one is translucent.
fn over_white(color : Rgba) -> Rgba {
  let mix = (c : Int32) => {
    (255.0 - (255 - c).to_double() * color.a.to_double() / 255.0)
    .round()
    .to_int()
  }
  { r: mix(color.r), g: mix(color.g), b: mix(color.b), a: 255, }
}

///|
fn core_properties(properties : PropertiesPlan) -> @presentation.CoreProperties {
  let mut core = @presentation.CoreProperties::new()
  if properties.title is Some(title) {
    core = core.with_title(title)
  }
  if properties.creator is Some(creator) {
    core = core.with_creator(creator).with_last_modified_by(creator)
  }
  if properties.description is Some(description) {
    core = core.with_description(description)
  }
  if properties.keywords is Some(keywords) {
    core = core.with_keywords(keywords)
  }
  if properties.created is Some(created) {
    core = core.with_created(created).with_modified(created)
  }
  core
}

///|
fn text_box(plan : TextBoxPlan, id : Int32, writer : Writer) -> @slide.Shape {
  let box = @slide.AutoShape::textbox(
    id~,
    name="TextBox \{id - 1}",
    x=Emu(plan.x),
    y=Emu(plan.y),
    cx=Emu(plan.w),
    cy=Emu(plan.h),
    "",
  )
  let box = {
    ..box,
    transform: box.transform.map(t => turned(t, plan.rotation)),
    text_body: Some(text_body(plan, writer, (0L, 0L, 0L, 0L))),
    hyperlink: writer.click(plan.link),
  }
  AutoShape(
    match plan.placeholder {
      None => box
      // The layout's geometry: a placeholder is not a text box (`txBox`).
      Some(placeholder) =>
        {
          ..as_placeholder(box, placeholder, id),
          geometry: None,
          extension: [],
        }
    },
  )
}

///|
/// A shape as a placeholder of the slide's layout.
fn as_placeholder(
  shape : @slide.AutoShape,
  placeholder : Placeholder,
  id : Int32,
) -> @slide.AutoShape {
  let kind = match placeholder {
    Title => "title"
    CenterTitle => "ctrTitle"
  }
  {
    ..shape,
    name: "Title \{id - 1}",
    placeholder: Some({ ph_type: kind, idx: 0, }),
  }
}

///|
fn turned(transform : @slide.Transform, rotation : Double) -> @slide.Transform {
  if rotation == 0.0 {
    transform
  } else {
    transform.with_rotation(Angle(rotation))
  }
}

///|
/// A box's text as a shape's text body, `insets` in from the shape's left,
/// top, right and bottom edges.
fn text_body(
  plan : TextBoxPlan,
  writer : Writer,
  insets : (Int64, Int64, Int64, Int64),
) -> @slide.TextBody {
  let (left, top, right, bottom) = insets
  let properties = @slide.BodyProperties::default()
    .with_wrap(if plan.wrap { WrapSquare } else { WrapNone })
    .with_insets(
      left=Emu(left),
      top=Emu(top),
      right=Emu(right),
      bottom=Emu(bottom),
    )
    // A display equation alone, which PowerPoint may set taller or
    // shorter than Typst, is centred where Typst centred it: the box is
    // its line (`math_line`).
    .with_anchor(
      if plan.paragraphs is [par] && par.display_math() {
        AnchorCenter
      } else {
        AnchorTop
      },
    )
    .with_auto_fit(NoAutoFit)
  {
    body_properties: Some(properties),
    list_style: None,
    paragraphs: plan.paragraphs.mapi((i, par) => {
      // PowerPoint ignores the space before a display equation, but not the
      // space after the paragraph above it.
      let (before, after) = (
        if par.display_math() {
          0.0
        } else {
          par.space_before
        },
        match plan.paragraphs.get(i + 1) {
          Some(next) if next.display_math() => next.space_before
          _ => 0.0
        },
      )
      paragraph(
        { ..par, space_before: before, },
        writer,
        placeholder=plan.placeholder is Some(_),
        space_after=after,
      )
    }),
    extension: [],
  }
}

///|
/// A table: its grid, its cells with their spans, text, fills, borders
/// and margins. It takes no table style: everything it shows is its own.
fn table_frame(plan : TablePlan, id : Int32, writer : Writer) -> @slide.Shape {
  let n_rows = plan.rows.length()
  let n_cols = plan.cols.length()
  // The cell that covers each slot.
  let owner = Array::makei(n_rows, _ => Array::make(n_cols, -1))
  for k, cell in plan.cells {
    for r in cell.row..<(cell.row + cell.rows) {
      for c in cell.col..<(cell.col + cell.cols) {
        owner[r][c] = k
      }
    }
  }
  // An empty slot's paragraph is as small as PowerPoint allows, with no
  // margins, so that it keeps no row from being as low as the table's (a
  // gutter's).
  let empty : @slide.TableCell = {
    ..@slide.TableCell::empty(),
    text_body: Some({
      body_properties: Some(@slide.BodyProperties::default()),
      list_style: None,
      paragraphs: [
        {
          ..@slide.Paragraph::of_text(""),
          content: [],
          end_run_properties: Some({
            ..@slide.RunProperties::default(),
            font_size: Some(Pt(1.0)),
          }),
        },
      ],
      extension: [],
    }),
  }
  let slot = (r : Int32, c : Int32) => {
    let sides = plan.borders[r][c]
    let properties = @slide.TableCellProperties::default()
      .with_borders(
        left=line_of(sides.left),
        right=line_of(sides.right),
        top=line_of(sides.top),
        bottom=line_of(sides.bottom),
      )
      .with_margins(
        left=Some(Emu(0)),
        right=Some(Emu(0)),
        top=Some(Emu(0)),
        bottom=Some(Emu(0)),
      )
    guard owner[r][c] is k && k >= 0 else {
      return { ..empty, properties: Some(properties), }
    }
    let cell = plan.cells[k]
    // A slot that a cell's span covers. As PowerPoint writes them, those
    // in the cell's first row span its rows, and those in its first
    // column its columns.
    guard cell.row == r && cell.col == c else {
      return {
        ..empty,
        grid_span: if c == cell.col {
          cell.cols
        } else {
          1
        },
        row_span: if r == cell.row {
          cell.rows
        } else {
          1
        },
        h_merge: c > cell.col,
        v_merge: r > cell.row,
        properties: Some(properties),
      }
    }
    // PowerPoint draws a merged cell's borders from its first slot alone:
    // they are those of the merged area's edges, the first line along each
    // (a line may cover only part of an edge).
    let (last_row, last_col) = (r + cell.rows - 1, c + cell.cols - 1)
    let rows = r.until(last_row, inclusive=true).to_array()
    let cols = c.until(last_col, inclusive=true).to_array()
    let edge = (slots : Array[Int32], side : (Int32) -> StrokePlan?) => {
      line_of(
        slots.iter().map(side).find_first(s => s is Some(_)).unwrap_or(None),
      )
    }
    let properties = properties.with_borders(
      left=edge(rows, k => plan.borders[k][c].left),
      right=edge(rows, k => plan.borders[k][last_col].right),
      top=edge(cols, k => plan.borders[r][k].top),
      bottom=edge(cols, k => plan.borders[last_row][k].bottom),
    )
    let properties = match cell.fill {
      Some(fill) => properties.with_fill(fill_of(fill))
      None => properties.with_fill(NoFill)
    }
    let properties = properties.with_anchor(
      match cell.anchor {
        AnchorTop => AnchorTop
        AnchorMiddle => AnchorCenter
        AnchorBottom => AnchorBottom
      },
    )
    let (properties, text_body) = match cell.text {
      Some(seat) =>
        (
          properties.with_margins(
            left=Some(Emu(seat.left)),
            right=Some(Emu(seat.right)),
            top=Some(Emu(seat.top)),
            bottom=Some(Emu(seat.bottom)),
          ),
          Some({
            ..text_body(seat.text, writer, (0L, 0L, 0L, 0L)),
            body_properties: Some(@slide.BodyProperties::default()),
          }),
        )
      None => (properties, empty.text_body)
    }
    {
      ..empty,
      grid_span: cell.cols,
      row_span: cell.rows,
      text_body,
      properties: Some(properties),
    }
  }
  let rows = plan.rows.mapi((r, height) => {
    @slide.TableRow::of_cells(
      (0).until(n_cols).map(c => slot(r, c)).to_array(),
      height=Emu(height),
    )
  })
  let table = @slide.Table::of_rows(rows, col_widths=plan.cols.map(w => Emu(w)))
  let properties : @slide.TableProperties = {
    ..@slide.TableProperties::default().with_style(NoStyleNoGrid),
    first_row: if plan.header {
      Some(true)
    } else {
      None
    },
    last_row: if plan.footer {
      Some(true)
    } else {
      None
    },
  }
  GraphicFrame(
    @slide.GraphicFrame::of_table(
      id~,
      name="Table \{id - 1}",
      x=Emu(plan.x),
      y=Emu(plan.y),
      cx=Emu(plan.cols.fold(init=0L, (a, b) => a + b)),
      cy=Emu(plan.rows.fold(init=0L, (a, b) => a + b)),
      { ..table, properties: Some(properties), },
    ),
  )
}

///|
/// A rectangle, an ellipse, a line or a freeform, and the text in it.
fn geom_shape(plan : GeomPlan, id : Int32, writer : Writer) -> @slide.Shape {
  let at = plan.at
  let transform = turned(
    @slide.Transform::new(
      offset={ x: Emu(at.x), y: Emu(at.y), },
      extent={ cx: Emu(at.w), cy: Emu(at.h), },
      flip_h=at.flip_h,
      flip_v=at.flip_v,
    ),
    at.rotation,
  )
  let (geometry, name) : (@slide.Geometry, String) = match plan.kind {
    RectGeom => (Preset(Rect, []), "Rectangle")
    RoundRectGeom(adj) =>
      (
        Preset(RoundRect, [{ name: "adj", fmla: "val \{adj}", }]),
        "Rounded Rectangle",
      )
    EllipseGeom => (Preset(Ellipse, []), "Oval")
    LineGeom => (Preset(Line, []), "Straight Connector")
    CustomGeom(ops) =>
      (
        Custom({
          adjust_values: [],
          guides: [],
          connection_sites: [],
          // Text goes in the whole shape, as in PowerPoint's freeforms.
          rect: Some({
            l: GuideRef("l"),
            t: GuideRef("t"),
            r: GuideRef("r"),
            b: GuideRef("b"),
          }),
          paths: [
            {
              w: Emu(at.w),
              h: Emu(at.h),
              fill: if plan.fill is Some(_) {
                PathFillNorm
              } else {
                PathFillNone
              },
              stroke: plan.stroke is Some(_),
              extrusion_ok: false,
              commands: ops.map(path_command),
              extension: [],
            },
          ],
          extension: [],
        }),
        "Freeform",
      )
  }
  let stroke = line_of(plan.stroke)
  // A line a person draws is a connector.
  if plan.kind is LineGeom && plan.text is None {
    return Connector({
      id,
      name: "\{name} \{id - 1}",
      transform: Some(transform),
      geometry: Some(geometry),
      stroke: Some(stroke),
      effects: None,
      start: None,
      end: None,
      hyperlink: writer.click(plan.link),
      extension: [],
    })
  }
  let shape : @slide.AutoShape = {
    id,
    name: "\{name} \{id - 1}",
    placeholder: None,
    transform: Some(transform),
    geometry: Some(geometry),
    fill: Some(
      match plan.fill {
        Some(fill) => fill_of(fill)
        None => NoFill
      },
    ),
    stroke: Some(stroke),
    effects: None,
    text_body: plan.text.map(seat => {
      text_body(
        seat.text,
        writer,
        (seat.left, seat.top, seat.right, seat.bottom),
      )
    }),
    hyperlink: writer.click(plan.link),
    extension: [],
  }
  AutoShape(
    match plan.text {
      Some({ text: { placeholder: Some(placeholder), .. }, .. }) =>
        as_placeholder(shape, placeholder, id)
      _ => shape
    },
  )
}

///|
/// A picture, its media embedded in the slide.
fn picture_shape(
  deck : @presentation.Presentation,
  slide : Int32,
  plan : PicturePlan,
  id : Int32,
  writer : Writer,
) -> @slide.Shape raise @presentation.PptxError {
  let at = plan.at
  let name = "Picture \{id - 1}"
  let (x, y, cx, cy) : (@units.Emu, @units.Emu, @units.Emu, @units.Emu) = (
    Emu(at.x),
    Emu(at.y),
    Emu(at.w),
    Emu(at.h),
  )
  let picture = match plan.media {
    Raster(bytes, ..) => {
      let rid = deck.embed_image_mut(slide, bytes.to_fixedarray())
      @slide.Picture::of_image(id~, name~, rid, x~, y~, cx~, cy~)
    }
    Vector(svg~, fallback~) => {
      let (png_embed_id, svg_embed_id) = deck.embed_svg_image_mut(
        slide,
        svg_bytes=svg.to_fixedarray(),
        fallback_bytes=fallback.to_fixedarray(),
      )
      @slide.Picture::of_svg_image(
        id~,
        name~,
        png_embed_id~,
        svg_embed_id~,
        x~,
        y~,
        cx~,
        cy~,
      )
    }
  }
  let crop = plan.crop
  let picture = if crop == { left: 0.0, top: 0.0, right: 0.0, bottom: 0.0, } {
    picture
  } else {
    picture.with_crop(
      left=Percentage(crop.left),
      top=Percentage(crop.top),
      right=Percentage(crop.right),
      bottom=Percentage(crop.bottom),
    )
  }
  let geometry : @slide.Geometry? = match plan.kind {
    RoundRectGeom(adj) =>
      Some(Preset(RoundRect, [{ name: "adj", fmla: "val \{adj}", }]))
    EllipseGeom => Some(Preset(Ellipse, []))
    _ => picture.geometry
  }
  Picture({
    ..picture,
    transform: Some(
      turned(
        @slide.Transform::new(
          offset={ x, y, },
          extent={ cx, cy, },
          flip_h=at.flip_h,
          flip_v=at.flip_v,
        ),
        at.rotation,
      ),
    ),
    geometry,
    hyperlink: writer.click(plan.link),
  })
}

///|
/// What a slide's shapes are written with.
priv struct Writer {
  /// The theme's fonts, which runs in them refer to.
  fonts : ThemeFonts?
  /// The slide that shows each page.
  slides : Array[Int32]
  /// The slide being written.
  here : Int32
}

///|
/// The slide that shows a page, for a link to it; `None` for a page that
/// is not exported, and for the slide being written, where a jump goes
/// nowhere.
fn Writer::slide(self : Writer, page : Int32) -> Int32? {
  guard self.slides.get(page) is Some(slide) && slide >= 0 && slide != self.here else {
    None
  }
  Some(slide)
}

///|
/// What clicking a shape or picture does.
fn Writer::click(self : Writer, link : LinkPlan?) -> @slide.ShapeHyperlink? {
  match link {
    Some(UrlLink(url)) => Some(@slide.ShapeHyperlink::external(url))
    Some(PageLink(page)) =>
      self.slide(page).map(@slide.ShapeHyperlink::to_slide)
    None => None
  }
}

///|
/// Where a run's link goes.
fn Writer::hyperlink(
  self : Writer,
  link : LinkPlan?,
) -> @slide.HyperlinkTarget? {
  match link {
    Some(UrlLink(url)) => Some(ExternalUrl(url))
    Some(PageLink(page)) => self.slide(page).map(slide => InternalSlide(slide))
    None => None
  }
}

///|
fn path_command(op : PathOp) -> @slide.PathCommand {
  let point = (x : Int64, y : Int64) => @slide.PathPoint::{
    x: Literal(Emu(x)),
    y: Literal(Emu(y)),
  }
  match op {
    MoveOp(x, y) => MoveTo(point(x, y))
    LineOp(x, y) => LnTo(point(x, y))
    CubicOp(ax, ay, bx, by, x, y) =>
      CubicBezTo(point(ax, ay), point(bx, by), point(x, y))
    CloseOp => Close
  }
}

///|
/// A shape's outline; an explicit `noFill` when it has none, so that no
/// theme or style draws one.
fn line_of(stroke : StrokePlan?) -> @oxml.Stroke {
  let none : @oxml.Stroke = {
    width: None,
    cap: None,
    compound: None,
    alignment: None,
    fill: Some(NoFill),
    dash: None,
    join: None,
    head_end: None,
    tail_end: None,
    extension: [],
  }
  guard stroke is Some(stroke) else { return none }
  {
    ..none,
    width: Some(Emu(stroke.width)),
    cap: Some(
      match stroke.cap {
        Butt => CapFlat
        Round => CapRound
        Square => CapSquare
      },
    ),
    fill: Some(fill_of(stroke.paint)),
    // In percent of the line's width.
    dash: Some(
      match stroke.dash {
        None => DashSolid
        Some(lengths) =>
          DashCustom(
            (0)
            .until(lengths.length() / 2)
            .map(k => @oxml.DashStop::{
              dash: @units.Percentage(lengths[2 * k] * 100.0),
              space: @units.Percentage(lengths[2 * k + 1] * 100.0),
            })
            .collect(),
          )
      },
    ),
    join: Some(
      match stroke.join {
        Miter => JoinMiter(Some(Percentage(stroke.miter_limit * 100.0)))
        Round => JoinRound
        Bevel => JoinBevel
      },
    ),
  }
}

///|
fn paragraph(
  plan : ParPlan,
  writer : Writer,
  placeholder~ : Bool,
  space_after~ : Double = 0.0,
) -> @slide.Paragraph {
  let run = (style : RunStyle) => {
    run_properties(style, writer, full=placeholder)
  }
  // PowerPoint sets an equation alone on its line as a display equation,
  // centred in the box (a table cell): a zero-width space after it keeps
  // it in the line, where Typst has it.
  let display = plan.display_math()
  let inline : Array[Piece] = []
  for k, piece in plan.pieces {
    inline.push(piece)
    if !display &&
      piece is Math(_, style) &&
      (k == 0 || plan.pieces[k - 1] is LineBreak(_)) &&
      (k + 1 == plan.pieces.length() || plan.pieces[k + 1] is LineBreak(_)) {
      // Nothing to click.
      inline.push(Run("\u{200B}", { ..style, link: None, }))
    }
  }
  // PowerPoint (16.115) draws a paragraph's number in the font of its first
  // run, whatever `buFont` says (it draws a bullet character in it): where
  // the number's font is another, or the paragraph starts with no run (an
  // equation, a break), a zero-width space in the number's font leads, as
  // large as the first text, the size the marker's is relative to. It has
  // none of that text's spacing, decorations or link.
  let pieces = match plan.marker {
    Some(Number(_, _, marker)) => {
      let leads = plan.pieces.get(0) is Some(Run(_, _))
      let text = match plan.pieces.iter().find_first(p => p is Run(_, _)) {
        Some(run) => Some(run)
        None => plan.pieces.get(0)
      }
      match text.map(Piece::style) {
        Some(style) if marker.font is Some(_) || !leads => {
          let space = {
            ..style,
            font: marker.font.unwrap_or(style.font),
            hints: if marker.font is Some(_) {
              marker.hints
            } else {
              style.hints
            },
            tracking: 0.0,
            baseline: 0,
            underline: false,
            strike: false,
            highlight: None,
            link: None,
          }
          [Run("\u{200B}", space), ..inline]
        }
        _ => inline
      }
    }
    _ => inline
  }
  let content : Array[@slide.ParagraphContent] = pieces.map(piece => {
    match piece {
      Run(text, style) =>
        RunContent({ properties: run(style), text, extension: [], })
      // A break has no text to click: it takes the look of the line before
      // it but not its link, as the paragraph's end does below.
      LineBreak(style) => Break(run({ ..style, link: None, }))
      Math(equation, style) => {
        let text = MathText::new(
          size=style.size,
          color=style.color,
          lang=style.lang,
          display=plan.display_math(),
          scales=equation.scales,
        )
        let omml = omml_of(equation.formula, text, align=plan.align)
        MathContent(
          @slide.MathZone::new(
            omml,
            linear(equation.formula),
            properties=run(style),
          ),
        )
      }
    }
  })
  // The paragraph's end takes the last piece's look, but not its link:
  // PowerPoint keeps no hyperlink there, and text typed after the link
  // would take the link's hidden underline.
  let last = match pieces.last() {
    Some(Run(_, style) | LineBreak(style) | Math(_, style)) =>
      Some(run({ ..style, link: None, }))
    None => None
  }
  // A list's levels have margins of their own in the master's styles.
  let indents = placeholder || plan.marker is Some(_)
  let marker = match plan.marker {
    None if placeholder => Some(NoMarker)
    marker => marker
  }
  {
    properties: {
      ..marker_properties(marker),
      alignment: match plan.align {
        Left => set(false, AlignLeft, AlignLeft, full=placeholder)
        Center => Some(AlignCenter)
        Right => Some(AlignRight)
        Justify => Some(AlignJustify)
      },
      margin_left: set(
        plan.margin != 0L,
        Emu(plan.margin),
        Emu(0L),
        full=indents,
      ),
      indent: set(plan.indent != 0L, Emu(plan.indent), Emu(0L), full=indents),
      // DrawingML's limit; planning splits paragraphs before their lines
      // are that far apart.
      line_spacing: Some(
        if plan.percent is Some(percent) {
          Percent(Percentage(percent))
        } else {
          Points(Pt(@cmp.minimum(1584.0, plan.line_spacing)))
        },
      ),
      space_before: set(
        plan.space_before != 0.0,
        Points(Pt(plan.space_before)),
        Points(Pt(0.0)),
        full=placeholder,
      ),
      space_after: set(
        space_after != 0.0,
        Points(Pt(space_after)),
        Points(Pt(0.0)),
        full=placeholder,
      ),
      rtl: set(plan.rtl, true, false, full=placeholder),
      level: plan.level,
    },
    content,
    end_run_properties: last,
    extension: [],
  }
}

///|
/// The bullet properties of a paragraph's marker.
fn marker_properties(marker : Marker?) -> @slide.ParagraphProperties {
  let none = @slide.ParagraphProperties::default()
  let styled = (bullet : @slide.Bullet, style : MarkerStyle) => {
    // The slot of a bullet's character, as for a run's.
    let slot = match bullet {
      Char(mark) =>
        match mark.iter().next() {
          Some(c) => char_slot(c, style.lang)
          None => Latin
        }
      // Circled numbers are of no script, as `①` is.
      AutoNum(CircleNumDbPlain, _) => char_slot('①', style.lang)
      _ => Latin
    }
    {
      ..none,
      bullet: Some(bullet),
      bullet_font: style.font.map(typeface => {
        @slide.BulletFont::BulletFontTypeface(
          text_font(typeface, style.hints, slot, style.lang),
        )
      }),
      bullet_size: style.size.map(size => {
        @slide.BulletSize::BulletSizePercent(Percentage(size))
      }),
      bullet_color: style.color.map(color => {
        @slide.BulletColor::BulletColorOf(color_of(color))
      }),
    }
  }
  match marker {
    None => none
    Some(NoMarker) => { ..none, bullet: Some(BulNone), }
    Some(Bullet(mark, style)) => styled(Char(text_presentation(mark)), style)
    Some(Number(scheme, start, style)) =>
      styled(AutoNum(auto_number(scheme), start), style)
  }
}

///|
/// A bullet character as PowerPoint draws it. PowerPoint (16.115) draws no
/// bullet that may be an emoji (`▪`, `✔`, `♦`, `▶`), in any font, unless
/// the character asks to be text (U+FE0E, the text presentation selector);
/// it draws the other bullets as they are.
fn text_presentation(mark : String) -> String {
  match mark.iter().last() {
    Some(c) if @unicode.is_extended_pictographic(c) => mark + "\u{FE0E}"
    _ => mark
  }
}

///|
fn auto_number(scheme : NumberScheme) -> @slide.AutoNumType {
  match scheme {
    ArabicPlain => ArabicPlain
    ArabicPeriod => ArabicPeriod
    ArabicParenR => ArabicParenR
    ArabicParenBoth => ArabicParenBoth
    AlphaLcPeriod => AlphaLcPeriod
    AlphaLcParenR => AlphaLcParenR
    AlphaLcParenBoth => AlphaLcParenBoth
    AlphaUcPeriod => AlphaUcPeriod
    AlphaUcParenR => AlphaUcParenR
    AlphaUcParenBoth => AlphaUcParenBoth
    RomanLcPeriod => RomanLcPeriod
    RomanLcParenR => RomanLcParenR
    RomanLcParenBoth => RomanLcParenBoth
    RomanUcPeriod => RomanUcPeriod
    RomanUcParenR => RomanUcParenR
    RomanUcParenBoth => RomanUcParenBoth
    CircledPlain => CircleNumDbPlain
  }
}

///|
/// A run's properties. A run in a theme font refers to the theme (`+mn-lt`
/// for the body font, `+mj-lt` for the heading font), so that changing the
/// theme's fonts restyles it. The font is set for all three scripts: Typst
/// drew every character of the run with it.
///
/// A link keeps the run's colour (`ahyp:hlinkClr val="tx"`), where
/// PowerPoint would draw it in the theme's hyperlink colour. PowerPoint
/// underlines hyperlinked text too, ignoring `u="none"`, but draws that
/// underline with the run's underline fill: a link Typst doesn't underline
/// gets an underline without fill.
fn run_properties(
  style : RunStyle,
  writer : Writer,
  full~ : Bool,
) -> @slide.RunProperties {
  let hyperlink_target = writer.hyperlink(style.link)
  let linked = hyperlink_target is Some(_)
  let (latin, ea, cs) = match writer.fonts {
    Some(fonts) if fonts.minor == style.font =>
      (
        @slide.TextFont::new("+mn-lt"),
        @slide.TextFont::new("+mn-ea"),
        @slide.TextFont::new("+mn-cs"),
      )
    Some(fonts) if fonts.major == style.font =>
      (
        @slide.TextFont::new("+mj-lt"),
        @slide.TextFont::new("+mj-ea"),
        @slide.TextFont::new("+mj-cs"),
      )
    _ =>
      (
        text_font(style.font, style.hints, Latin, style.lang),
        text_font(style.font, style.hints, EastAsian, style.lang),
        text_font(style.font, style.hints, Complex, style.lang),
      )
  }
  {
    ..@slide.RunProperties::default(),
    lang: style.lang,
    // PowerPoint's sizes go from 1 to 4000 points.
    font_size: Some(Pt(@cmp.maximum(1.0, @cmp.minimum(4000.0, style.size)))),
    // Typst kerns text of every size. Without a size set here, viewers
    // differ: PowerPoint's own text kerns from 12pt only.
    kerning: Some(Pt(1.0)),
    character_spacing: set(
      style.tracking != 0.0,
      Pt(style.tracking),
      Pt(0.0),
      full~,
    ),
    bold: set(style.bold, true, false, full~),
    italic: set(style.italic, true, false, full~),
    underline: set(style.underline, UlSingle, UlNone, full~),
    strikethrough: set(style.strike, StSingle, StNoStrike, full~),
    caps: set(false, CapsAll, CapsNone, full~),
    baseline: set(
      style.baseline != 0,
      Percentage(style.baseline.to_double()),
      Percentage(0.0),
      full~,
    ),
    latin: Some(latin),
    east_asian: Some(ea),
    complex_script: Some(cs),
    fill: Some(SolidFill(color_of(style.color))),
    highlight: style.highlight.map(c => color_of(over_white(c))),
    underline_line: match style.underline_width {
      Some(width) if style.underline =>
        Some(
          UnderlineLineOf({
            ..line_of(None),
            width: Some(Emu(emu(width))),
            fill: None,
          }),
        )
      _ => None
    },
    underline_fill: match style.underline_color {
      Some(color) if style.underline =>
        Some(UnderlineFillOf(SolidFill(color_of(color))))
      _ if linked && !style.underline => Some(UnderlineFillOf(NoFill))
      _ => None
    },
    hyperlink_color: if linked {
      Some(HlinkColorText)
    } else {
      None
    },
    hyperlink_target,
  }
}

///|
/// A property's value: `value` where `differs`, else `default` if the
/// shape sets every property (a placeholder, which would otherwise take its
/// layout's and master's), else nothing.
fn[T] set(differs : Bool, value : T, default : T, full~ : Bool) -> T? {
  if differs {
    Some(value)
  } else if full {
    Some(default)
  } else {
    None
  }
}

///|
/// A typeface for a run's slot, with what PowerPoint picks a substitute by
/// where it is not installed (`FontHints`): the character set is the one
/// for the slot and the run's language among those the font covers.
fn text_font(
  typeface : String,
  hints : FontHints?,
  slot : Slot,
  lang : String,
) -> @slide.TextFont {
  match hints {
    None => @slide.TextFont::new(typeface)
    Some(hints) =>
      {
        typeface,
        panose: hints.panose,
        pitch_family: Some(hints.pitch_family),
        charset: charset_of(hints, slot, lang),
      }
  }
}
