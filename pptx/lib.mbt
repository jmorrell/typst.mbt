// Exporting Typst documents to editable PowerPoint decks.
//
// There is no upstream for this backend; `docs/pptx-export-plan.md` is its
// design. The export runs in three stages with plain data between them
// (§0.1 of the plan):
//
// - `walk` (walk.mbt): frames and tags -> what each page holds;
// - `plan` (plan.mbt): pages -> the slide model, with positions in EMU;
// - `emit` (emit.mbt): slide model -> office.mbt calls and the file.
//
// Only `emit` uses office.mbt types.

///|
/// Export a document into a PPTX file.
///
/// Every page becomes a slide, or each page that `PptxOptions::new(pages=..)`
/// selects. Returns the bytes of the file, or the errors that stopped the
/// export. With `PptxOptions::strict`, everything that
/// would be a warning is an error instead.
pub fn pptx(
  document : @layout.PagedDocument,
  options : PptxOptions,
) -> @library.Warned[Result[Bytes, Array[@library.SourceDiagnostic]]] {
  export_deck(document, options, None)
}

///|
/// Map the final build of each exported slide in slide coordinates, before
/// any text reflow by the viewer.
pub fn pptx_with_source_map(
  document : @layout.PagedDocument,
  options : PptxOptions,
  request : @mapping.Request,
) -> @library.Warned[
  Result[@sourcemap.Output, Array[@library.SourceDiagnostic]],
] {
  let collector = @mapping.Collector::new(request)
  let { output, warnings, } = export_deck(document, options, Some(collector))
  { output: output.map(bytes => collector.finish(bytes)), warnings, }
}

///|
fn export_deck(
  document : @layout.PagedDocument,
  options : PptxOptions,
  collector : @mapping.Collector?,
) -> @library.Warned[Result[Bytes, Array[@library.SourceDiagnostic]]] {
  let found = Warnings::new()
  let output = convert(document, options, found, collector)
  let warnings = found.diagnostics()
  if options.strict && output is Ok(_) && !warnings.is_empty() {
    let errors = warnings.map(strict_error)
    return { output: Err(errors), warnings: [], }
  }
  { output, warnings, }
}

///|
fn convert(
  document : @layout.PagedDocument,
  options : PptxOptions,
  warnings : Warnings,
  collector : @mapping.Collector?,
) -> Result[Bytes, Array[@library.SourceDiagnostic]] {
  // Links reach every page, so every page is walked; only the exported
  // ones are planned, and so reported on.
  let pages = walk(document)
  // An equation broken across pages is told by all its rows.
  let rows = equation_rows(pages)
  let pages = match options.pages {
    Some(ranges) => pages.filter(page => ranges.includes_page(page.index + 1))
    None => pages
  }
  let plan = plan_deck(document.info(), pages, options, warnings, rows~)
  let attachment = if collector is Some(map) {
    for i, page in pages {
      // merge_subslides keeps the last step's shapes and adds timing to
      // them. Earlier steps would duplicate regions on that same slide.
      if i + 1 < pages.length() &&
        plan.slide_of_page[page.index] == plan.slide_of_page[pages[i + 1].index] {
        continue
      }
      plan.map_slide(map, page)
    }
    map.embedded()
  } else {
    None
  }
  try emit(plan, attachment) catch {
    error =>
      Err([
        @library.SourceDiagnostic::error(
          @syntax.DiagSpan::detached(),
          "failed to write PPTX: \{error}",
        ),
      ])
  } noraise {
    bytes => Ok(bytes)
  }
}

///|
/// Recover origins by the walker's drawing order, without putting spans in
/// the plans whose visual equality determines whether builds can merge.
fn DeckPlan::map_slide(
  self : DeckPlan,
  map : @mapping.Collector,
  page : PageModel,
) -> Unit {
  let slide = self.slides[self.slide_of_page[page.index]]
  let fit = page_fit(page.size, self.width, self.height)
  let target = map.begin_page(
    self.width.to_double() / emu_per_pt,
    self.height.to_double() / emu_per_pt,
  )
  let scale = @library.Ratio::new(fit.scale)
  let transform = @library.Transform::translate(
    @library.Abs::pt(fit.dx),
    @library.Abs::pt(fit.dy),
  ).pre_concat(@library.Transform::scale(scale, scale))
  let spans : Map[Int32, @syntax.Span] = Map([])
  let tables : Map[Int32, @syntax.Span] = Map([])
  let runs : Array[Placed?] = Array::make(page.lines.length(), None)
  fn visit(block : Block, equation : Bool, table : @syntax.Span?) -> Unit {
    // As in Collector::number_ctx, a number is outside the formula. It
    // can itself contain another equation with its own clipping rules.
    let equation = match block.kind {
      Equation(_) | Marked(EquationPart(..)) => true
      Marked(EquationNumber) => false
      _ => equation
    }
    // A table's planned order is the first item it owns, which may not be
    // its first leaf. Nested tables are not exported as native tables.
    let table = if table is None && block.kind is Table {
      Some(block.span())
    } else {
      table
    }
    for child in block.children {
      if table is Some(span) && child is Leaf(placed) {
        tables[placed.order] = span
      }
      match child {
        Sub(sub) => visit(sub, equation, table)
        Leaf({ item: Shape(_, span) | Image(_, _, span), order, .. }) =>
          spans[order] = span.or(block.span())
        Leaf({ item: Text(text), region, pos, order, } as placed) => {
          // As in Collector::item, a partially clipped text run is emitted
          // whole. Equations keep even the runs outside a group clip.
          if !equation &&
            clip_visibility(region, pos, fit, () => text_ink(text)) is Hidden {
            continue
          }
          runs[order] = Some(placed)
        }
        Leaf(_) => ()
      }
    }
  }
  visit(page.root, false, None)
  // A table is below the content at its first drawing order. Shapes and
  // cropped pictures have their actual, possibly rotated, slide placement.
  let mut next = 0
  fn text_before(order : Int32) -> Unit {
    while next < order && next < runs.length() {
      let run = runs[next]
      next += 1
      guard run is Some({ item: Text(text), pos, region, .. }) else { continue }
      let ts = region.ts.pre_concat(@library.Transform::translate(pos.x, pos.y))
      map.add_text(target, text, transform.pre_concat(ts))
    }
  }
  for shape in slide.shapes {
    let order = shape.order()
    text_before(order)
    match shape {
      Geom(geom) =>
        if spans.get(order) is Some(span) {
          let pad = geom.stroke
            .map(s => s.width.to_double() / emu_per_pt / 2.0)
            .unwrap_or(0.0)
          map.add_box(target, span, geom.at.bounds(pad~))
        }
      Picture(picture) =>
        if spans.get(order) is Some(span) {
          map.add_box(target, span, picture.at.bounds())
        }
      Table(table) =>
        if tables.get(order) is Some(span) {
          map.add_box(target, span, table.at().bounds())
        }
      TextBox(_) => ()
    }
  }
  text_before(runs.length())
}

///|
/// A warning as the error that `strict` makes of it.
fn strict_error(
  warning : @library.SourceDiagnostic,
) -> @library.SourceDiagnostic {
  { ..warning.clone(), severity: Error, }.with_hint(
    "strict PPTX export turns warnings into errors",
  )
}
