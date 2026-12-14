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
  let found = Warnings::new()
  let output = convert(document, options, found)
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
  try emit(plan) catch {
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
/// A warning as the error that `strict` makes of it.
fn strict_error(
  warning : @library.SourceDiagnostic,
) -> @library.SourceDiagnostic {
  { ..warning.clone(), severity: Error, }.with_hint(
    "strict PPTX export turns warnings into errors",
  )
}
