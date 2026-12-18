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
  let plan = plan_deck(
    document.info(),
    pages,
    options,
    warnings,
    rows~,
    mapping=collector is Some(_),
  )
  let attachment = if collector is Some(map) {
    for slide in plan.slides {
      plan.map_slide(map, slide)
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
/// A box draws all its text together, even when other shapes were drawn
/// between its runs in the frame. Seated text draws over its host.
fn DeckPlan::map_slide(
  self : DeckPlan,
  map : @mapping.Collector,
  slide : SlidePlan,
) -> Unit {
  let target = map.begin_page(
    self.width.to_double() / emu_per_pt,
    self.height.to_double() / emu_per_pt,
  )
  for shape in slide.shapes {
    match shape {
      Geom(geom) => {
        let span = geom.origin.0
        let pad = geom.stroke
          .map(s => s.width.to_double() / emu_per_pt / 2.0)
          .unwrap_or(0.0)
        if geom.outline.0 is Some(stroke) &&
          stroke != span &&
          !stroke.is_detached() {
          map.add_box(target, span, geom.at.bounds())
          map.add_box(target, stroke, geom.at.bounds(pad~))
        } else {
          map.add_box(target, span, geom.at.bounds(pad~))
        }
      }
      Picture(picture) =>
        map.add_box(target, picture.origin.0, picture.at.bounds())
      Table(table) => map.add_box(target, table.origin.0, table.at().bounds())
      TextBox(_) => ()
    }
    for box in shape.texts() {
      for paragraph in box.paragraphs {
        guard paragraph.origins.0 is Some(runs) else { continue }
        for run in runs {
          map.add_text(target, run.text, run.transform)
        }
      }
    }
  }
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
