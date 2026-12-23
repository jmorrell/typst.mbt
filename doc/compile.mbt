// Compiling and exporting (docs/edsl-design.md, section 14).

///|
/// A document: a sequence of content and rules.
pub struct Document {
  priv content : Content
  /// The directory of the document, relative to the project root.
  priv dir : String
}

///|
#callsite(autofill(loc, args_loc))
/// `dir` is the directory of the document, relative to the project root
/// (default: the root): relative paths in its arguments and in its
/// `Markup` fragments resolve against it, as they would in a Typst file in
/// that directory.
pub fn Document::Document(
  children : Array[&IntoContent],
  dir~ : String = "",
  loc~ : SourceLoc,
  args_loc~ : ArgsLoc,
) -> Document {
  {
    content: Content::of(
      NSeq(snapshot(children), Site::new("Document", loc, args_loc)),
    ),
    dir,
  }
}

///|
pub impl IntoContent for Document with fn into_content(self) {
  self.content
}

///|
/// Whether a diagnostic is an error or a warning.
#derive(Eq)
pub(all) enum Severity {
  Error
  Warning
}

///|
/// A range of a project or package file: a Typst source imported by
/// `Markup`, or a data file.
pub struct FileLocation {
  /// The path within the project or package, without a leading slash.
  path : String
  /// The package (`@namespace/name:version`), for package files.
  package_spec : String?
  /// The byte range in the file, if it could be resolved.
  range : (Int32, Int32)?
  /// One-based line and column of the start (0 if unknown).
  line : Int32
  column : Int32
}

///|
/// Where a diagnostic points.
pub(all) enum Location {
  /// A constructor call of the EDSL program (and possibly an argument or a
  /// range of a `Markup`/`Equation` source string).
  Edsl(Origin)
  /// A range of a file of the world.
  File(FileLocation)
}

///|
/// The location as text.
pub fn Location::describe(self : Location) -> String {
  match self {
    Edsl(origin) => origin.describe()
    File(file) => {
      let name = match file.package_spec {
        Some(spec) => "\{spec}/\{file.path}"
        None => file.path
      }
      if file.line > 0 {
        "\{name}:\{file.line}:\{file.column}"
      } else {
        name
      }
    }
  }
}

///|
/// A point of a diagnostic's trace: what was being done, and where.
pub struct TracePoint {
  description : String
  location : Location?
}

///|
/// A hint of a diagnostic.
pub struct Hint {
  message : String
  location : Location?
}

///|
/// An error or warning of a compilation or export, with its locations
/// resolved when the report was built (they do not depend on a world or on
/// file ids afterwards).
pub struct Diagnostic {
  severity : Severity
  message : String
  hints : Array[Hint]
  /// Where the problem is.
  location : Location?
  trace : Array[TracePoint]
  /// The engine's diagnostic. Its spans refer to files of the world and to
  /// the virtual files of the report's [Origins].
  raw : @library.SourceDiagnostic
}

///|
/// The diagnostic as text: the message, its location, hints and trace.
pub fn Diagnostic::render(self : Diagnostic) -> String {
  let out = StringBuilder()
  out.write_string(
    match self.severity {
      Error => "error: "
      Warning => "warning: "
    },
  )
  out.write_string(self.message)
  if self.location is Some(location) {
    out.write_string("\n  at ")
    out.write_string(location.describe())
  }
  for hint in self.hints {
    out.write_string("\n  hint: ")
    out.write_string(hint.message)
    if hint.location is Some(location) {
      out.write_string(" (")
      out.write_string(location.describe())
      out.write_string(")")
    }
  }
  for point in self.trace {
    out.write_string("\n  ")
    out.write_string(point.description)
    if point.location is Some(location) {
      out.write_string(" at ")
      out.write_string(location.describe())
    }
  }
  out.to_string()
}

///|
/// Resolves diagnostic spans while the world is available.
priv struct Resolver {
  origins : Origins
  world : &@library.World
}

///|
/// The location of a span: an origin for spans of the session's virtual
/// files, a file range for spans of the world's files.
async fn Resolver::locate(
  self : Resolver,
  span : @syntax.DiagSpan,
) -> Location? noraise {
  if self.origins.resolve_range(span) is Some(origin) {
    return Some(Edsl(origin))
  }
  guard span.id() is Some(id) else { return None }
  let package_spec = match id.root() {
    Project => Option::None
    Package(spec) => Some("@\{spec.namespace_}/\{spec.name}:\{spec.version}")
  }
  let path = id.vpath().get_without_slash()
  // The byte range: numbered spans through the parsed source, raw ranges
  // (data files) directly.
  let mut range : (Int32, Int32)? = None
  let mut lines : @syntax.Lines? = None
  match span.get() {
    Number(num~, sub_range~, ..) =>
      try self.world.source(id) catch {
        _ => ()
      } noraise {
        source => {
          range = source.range(num, sub_range)
          lines = Some(source.lines())
        }
      }
    Range(start~, end~, ..) => {
      range = Some((start, end))
      try self.world.file(id) catch {
        _ => ()
      } noraise {
        bytes =>
          try @utf8.decode(bytes) catch {
            _ => ()
          } noraise {
            text => lines = Some(@syntax.Lines::new(text))
          }
      }
    }
    Detached => ()
  }
  let (line, column) = match (range, lines) {
    (Some((start, _)), Some(lines)) =>
      match lines.byte_to_line_column(start) {
        Some((line, column)) => (line + 1, column + 1)
        None => (0, 0)
      }
    _ => (0, 0)
  }
  Some(File({ path, package_spec, range, line, column, }))
}

///|
async fn Resolver::diagnostic(
  self : Resolver,
  raw : @library.SourceDiagnostic,
) -> Diagnostic noraise {
  let hints : Array[Hint] = []
  for hint in raw.hints {
    hints.push({ message: hint.v, location: self.locate(hint.span), })
  }
  let location = self.locate(raw.span)
  let trace : Array[TracePoint] = []
  for point in raw.trace {
    trace.push({
      description: point.v.to_string(),
      location: self.locate(@syntax.DiagSpan::from_span(point.span)),
    })
  }
  {
    severity: match raw.severity {
      Error => Error
      Warning => Warning
    },
    message: raw.message,
    hints,
    location,
    trace,
    raw,
  }
}

///|
async fn Resolver::diagnostics(
  self : Resolver,
  raw : Array[@library.SourceDiagnostic],
) -> Array[Diagnostic] noraise {
  let out = Array(capacity=raw.length())
  for d in raw {
    out.push(self.diagnostic(d))
  }
  out
}

///|
/// Raised by `unwrap` on a failed report.
pub suberror DocError {
  DocError(Array[Diagnostic])
}

///|
pub impl @builtin.Show for DocError with fn output(self, logger) {
  let DocError(errors) = self
  logger.write_string(errors.map(e => e.render()).join("\n"))
}

///|
/// The result of a compilation: the output or the errors, the warnings,
/// and the origins all diagnostics and spans refer to. The origins are an
/// immutable snapshot owned by the report, on success and on failure.
pub struct CompileReport[T] {
  priv output : T?
  /// The errors (empty iff there is an output).
  errors : Array[Diagnostic]
  /// The engine's warnings (upstream's).
  warnings : Array[Diagnostic]
  /// The findings of the EDSL's lints (`lint.mbt`): what compiles but is
  /// probably not what was meant. Empty with `lints=false`. The lints of
  /// the description tree do not depend on whether the compilation
  /// succeeded.
  lints : Array[Lint]
  origins : Origins
  /// Resolves the diagnostics of exports started from this report.
  priv resolver : Resolver
}

///|
/// The compiled output, if the compilation succeeded.
pub fn[T] CompileReport::output(self : CompileReport[T]) -> T? {
  self.output
}

///|
/// The compiled output; raises the errors otherwise.
pub fn[T] CompileReport::unwrap(self : CompileReport[T]) -> T raise DocError {
  match self.output {
    Some(output) => output
    None => raise DocError(self.errors)
  }
}

///|
/// The result of an export: like [CompileReport], with the warnings of the
/// compilation followed by those of the export.
pub struct ExportReport[T] {
  priv output : T?
  errors : Array[Diagnostic]
  warnings : Array[Diagnostic]
  origins : Origins
}

///|
pub fn[T] ExportReport::output(self : ExportReport[T]) -> T? {
  self.output
}

///|
pub fn[T] ExportReport::unwrap(self : ExportReport[T]) -> T raise DocError {
  match self.output {
    Some(output) => output
    None => raise DocError(self.errors)
  }
}

///|
/// Initial lowering: runs in the evaluator's environment (`eval_source`),
/// without an introspector and without context.
async fn Document::lower_initial(
  self : Document,
  session : Session,
  world : @library.TrackedWorld,
  library : @library.Library,
  traced : @library.Traced,
  sink : @library.Sink,
) -> @library.Content raise @library.SourceError {
  let engine : @library.Engine = {
    world,
    library,
    introspector: @library.Introspector::empty(),
    traced,
    sink,
    route: @library.Route::extend_(@library.Route::root()).with_id(
      session.registry.origins,
    ),
  }
  let lower : Lowering = {
    session,
    engine,
    context: @library.Context::none(),
    keys: [],
    pieces: Option::None,
    containers: [],
    stack: 0,
  }
  lower.check_text(self.dir, @syntax.Span::detached())
  if virtual_file(self.dir, "<edsl-origins>") is Option::None {
    raise @library.SourceError([
      @library.SourceDiagnostic::error_at(
        @syntax.Span::detached(),
        "the document's directory is not a path inside the project: \{self.dir}",
      ),
    ])
  }
  lower.content(self.content, @syntax.Span::detached())
}

///|
/// Build the report of a session.
async fn[T] Session::report(
  self : Session,
  result : Result[T, Array[@library.SourceDiagnostic]],
  sink : @library.Sink,
  lints : Array[Lint],
) -> CompileReport[T] noraise {
  let origins = self.registry.freeze()
  let resolver : Resolver = { origins, world: self.base, }
  let warnings = resolver.diagnostics(@typst.deduplicate(sink.warnings()))
  match result {
    Ok(output) =>
      { output: Some(output), errors: [], warnings, lints, origins, resolver, }
    Err(errors) =>
      {
        output: None,
        errors: resolver.diagnostics(errors),
        warnings,
        lints,
        origins,
        resolver,
      }
  }
}

///|
/// The lints of a document that need no layout (`lints`: whether lints
/// run at all).
fn Document::lints(self : Document, lints : Bool) -> Array[Lint] {
  if lints {
    self.lint_tree()
  } else {
    []
  }
}

///|
/// What the engine keeps of the last compilations of a process, in calls
/// of `@library.evict` without a hit: `typst watch`'s number.
let kept_compilations : Int32 = 10

///|
/// Called when a compilation or a lowering of `doc` is done, as `typst
/// watch` calls `@library.evict(10)` after a recompilation.
///
/// The engine keeps what a compilation computed for the process and finds
/// it in a later one (`library/memo.mbt`): the layout of content that is
/// equal with its origins, the calls of Typst functions, the evaluations
/// of files and packages, decoded images. A script that compiles one
/// document does not notice. A process that compiles many would keep all
/// of them, so every compilation of `doc` makes what is kept older by one,
/// and what no compilation found for ten of them goes. What involves a
/// callback (a host function is in its key) ends with its compilation, and
/// what read a file that changes during a session (the origin listing, a
/// snippet) is never kept (`doc/volatile_test.mbt`). `@library.evict(0)`
/// drops everything at once.
fn compilation_done() -> Unit {
  @library.evict(kept_compilations)
}

///|
/// Compile to any output of the engine. The EDSL's lints run by default
/// (`CompileReport::lints`); `lints=false` turns them off. Here they are
/// the lints of the description tree: the lints that read the pages need
/// a paged document and are made by `compile_paged`.
pub async fn[T : @library.Output] Document::compile(
  self : Document,
  world : &@library.World,
  lints~ : Bool = true,
) -> CompileReport[T] noraise {
  let session = Session::new(world, dir=self.dir, lints~)
  let session_world : SessionWorld = { session, }
  let sink = @library.Sink::new()
  let traced = @library.Traced::new()
  let evaluate = async fn(
    world,
    library,
  ) -> @library.Content raise @library.SourceError {
    self.lower_initial(session, world, library, traced, sink)
  }
  let result : Result[T, Array[@library.SourceDiagnostic]] = try
    @typst.compile_with(session_world, traced, sink, evaluate, volatile_files=id => {
      session.registry.changes(id)
    })
  catch {
    @library.SourceError(errors) => Err(@typst.deduplicate(errors))
  } noraise {
    output => Ok(output)
  }
  compilation_done()
  session.report(result, sink, self.lints(lints))
}

///|
/// Lower the document to engine content without laying it out: what the
/// compiler would lay out. For tests and tools; callbacks in the content
/// stay bound to this lowering's origins.
pub async fn Document::lower(
  self : Document,
  world : &@library.World,
  lints~ : Bool = true,
) -> CompileReport[@library.Content] noraise {
  let session = Session::new(world, dir=self.dir, lints~)
  let session_world : SessionWorld = { session, }
  let sink = @library.Sink::new()
  let traced = @library.Traced::new()
  // A lowering without a compilation is a scope of its world, like a
  // compilation (`library/tracked_world.mbt`).
  let world = session.tracked(session_world)
  let result : Result[@library.Content, Array[@library.SourceDiagnostic]] = try
    world.scoped(() => {
      self.lower_initial(
        session,
        world,
        session_world.session.base.library(),
        traced,
        sink,
      )
    })
  catch {
    @library.SourceError(errors) => Err(@typst.deduplicate(errors))
  } noraise {
    output => Ok(output)
  }
  compilation_done()
  session.report(result, sink, self.lints(lints))
}

///|
/// Compile to a paged document (for PDF, SVG and PNG export). Its report
/// also has the lints that read the pages (`lint_frames.mbt`: missing
/// glyphs, content outside the page or outside a container of a fixed
/// size), if the compilation succeeded.
pub async fn Document::compile_paged(
  self : Document,
  world : &@library.World,
  lints~ : Bool = true,
) -> CompileReport[@layout.PagedDocument] noraise {
  let report : CompileReport[@layout.PagedDocument] = self.compile(
    world,
    lints~,
  )
  if lints && report.output is Some(document) {
    report.lints.append(lint_pages(document, report.origins, report.resolver))
  }
  report
}

///|
/// An export report for a failed compilation.
fn[T, U] CompileReport::failed(self : CompileReport[T]) -> ExportReport[U] {
  {
    output: None,
    errors: self.errors,
    warnings: self.warnings,
    origins: self.origins,
  }
}

///|
async fn[T] CompileReport::export_paged(
  self : CompileReport[@layout.PagedDocument],
  run : async (@layout.PagedDocument) -> @library.Warned[
    Result[T, Array[@library.SourceDiagnostic]],
  ] noraise,
) -> ExportReport[T] noraise {
  guard self.output is Some(document) else { return self.failed() }
  let warned = run(document)
  let warnings = self.warnings.copy()
  warnings.append(self.resolver.diagnostics(warned.warnings))
  match warned.output {
    Ok(output) =>
      { output: Some(output), errors: [], warnings, origins: self.origins, }
    Err(errors) =>
      {
        output: None,
        errors: self.resolver.diagnostics(errors),
        warnings,
        origins: self.origins,
      }
  }
}

///|
/// Export to PDF. Explicit options override the document's settings.
pub async fn CompileReport::pdf(
  self : CompileReport[@layout.PagedDocument],
  options~ : @pdf.PdfOptions = @pdf.PdfOptions::default(),
) -> ExportReport[Bytes] noraise {
  self.export_paged(document => @pdf.pdf(document, options))
}

///|
/// Export to an editable PowerPoint deck, one slide per page.
pub async fn CompileReport::pptx(
  self : CompileReport[@layout.PagedDocument],
  options~ : @pptx.PptxOptions = @pptx.PptxOptions::default(),
) -> ExportReport[Bytes] noraise {
  self.export_paged(document => @pptx.pptx(document, options))
}

///|
priv struct SourceSnapshot {
  path : String
  text : String
  lines : Array[Array[Int32]]
}

///|
fn SourceSnapshot::new(path : String, text : String) -> SourceSnapshot {
  // MoonBit columns count Unicode scalars. Unlike Typst, only LF starts a
  // new line; a literal U+2028 in a string still occupies one column.
  let bytes = @utf8.encode(text)
  let lines = []
  let mut columns = []
  for i, byte in bytes {
    if byte == b'\n' {
      if i == 0 || bytes[i - 1] != b'\r' {
        columns.push(i)
      }
      lines.push(columns)
      columns = []
    } else if (byte & b'\xc0') != b'\x80' {
      columns.push(i)
    }
  }
  columns.push(bytes.length())
  lines.push(columns)
  { path, text, lines, }
}

///|
fn SourceSnapshot::byte(
  self : SourceSnapshot,
  line : Int32,
  column : Int32,
) -> Int32? {
  guard line > 0 && column > 0 else { return None }
  self.lines.get(line - 1).bind(columns => columns.get(column - 1))
}

///|
fn Resolver::source_map(
  self : Resolver,
  mode : @sourcemap.Mode,
  sources : (String, String) -> (String, String)?,
) -> @mapping.Request {
  let files : Map[(String, String), SourceSnapshot?] = Map([])
  fn locate(o : Origin) -> @mapping.Origin? {
    let file = files.get_or_init((o.file, o.module_name), () => {
      guard sources(o.file, o.module_name) is Some((path, text)) else {
        return None
      }
      Some(SourceSnapshot::new(path, text))
    })
    guard file is Some(file) else { return None }
    guard file.byte(o.start_line, o.start_column) is Some(start) else {
      return None
    }
    guard file.byte(o.end_line, o.end_column) is Some(end) && start < end else {
      return None
    }
    Some({ path: file.path, text: file.text, start, end, })
  }
  // A snippet's offsets are in decoded markup. Resolve its enclosing call
  // just once, without parsing the snippet again to locate every glyph.
  let snippets : Map[@syntax.FileId, Int32] = Map([])
  for snippet in self.origins.snippets {
    snippets[snippet.id] = snippet.entry
  }
  let calls : Map[Int32, @mapping.Origin?] = Map([])
  @mapping.Request::new(
    self.world,
    mode,
    is_virtual=id => id == self.origins.file || snippets.contains(id),
    origin=span => {
      guard span.id() is Some(id) else { return None }
      if id == self.origins.file {
        return self.origins.resolve(span).bind(locate)
      }
      guard snippets.get(id) is Some(entry) else { return None }
      calls.get_or_init(entry, () => {
        locate(self.origins.origin_of(entry, None, None))
      })
    },
  )
}

///|
/// Export PDF with an embedded or separate source map. As for `review_text`,
/// `sources(file, module_name)` looks up the compiler's source location.
/// Return `(project_relative_path, source_text)` from the compilation snapshot
/// or `None` to omit this file. The map does not include the source text.
pub async fn CompileReport::pdf_with_source_map(
  self : CompileReport[@layout.PagedDocument],
  mode : @sourcemap.Mode,
  sources~ : (String, String) -> (String, String)?,
  options~ : @pdf.PdfOptions = @pdf.PdfOptions::default(),
) -> ExportReport[@sourcemap.Output] noraise {
  self.export_paged(document => {
    @pdf.pdf_with_source_map(
      document,
      options,
      self.resolver.source_map(mode, sources),
    )
  })
}

///|
/// Export PowerPoint with an embedded or separate source map.
/// `sources(file, module_name)` follows `pdf_with_source_map`.
pub async fn CompileReport::pptx_with_source_map(
  self : CompileReport[@layout.PagedDocument],
  mode : @sourcemap.Mode,
  sources~ : (String, String) -> (String, String)?,
  options~ : @pptx.PptxOptions = @pptx.PptxOptions::default(),
) -> ExportReport[@sourcemap.Output] noraise {
  self.export_paged(document => {
    @pptx.pptx_with_source_map(
      document,
      options,
      self.resolver.source_map(mode, sources),
    )
  })
}

///|
/// Export every page to SVG.
pub fn CompileReport::svg_pages(
  self : CompileReport[@layout.PagedDocument],
  options~ : @svg.SvgOptions = @svg.SvgOptions::default(),
) -> ExportReport[Array[String]] {
  guard self.output is Some(document) else { return self.failed() }
  let options = options.resolve(@svg.SvgFormatOptions::get(document.options()))
  let pages = document.pages().map(page => @svg.svg(page, options))
  {
    output: Some(pages),
    errors: [],
    warnings: self.warnings,
    origins: self.origins,
  }
}

///|
/// Export every page to PNG.
pub async fn CompileReport::png_pages(
  self : CompileReport[@layout.PagedDocument],
  ppi? : Double,
) -> ExportReport[Array[Bytes]] noraise {
  guard self.output is Some(document) else { return self.failed() }
  let options : @render.RenderOptions = {
    render_bleed: false,
    format: { ppi, },
  }
  let options = options.resolve(
    @render.PngFormatOptions::get(document.options()),
  )
  let pages : Array[Bytes] = []
  for page in document.pages() {
    let pixmap = @render.render(page, options) catch {
      @render.RenderPanic(message) => {
        let error = @library.SourceDiagnostic::error(
          @syntax.DiagSpan::detached(),
          message,
        )
        return {
          output: None,
          errors: [self.resolver.diagnostic(error)],
          warnings: self.warnings,
          origins: self.origins,
        }
      }
    }
    pages.push(pixmap.encode_png())
  }
  {
    output: Some(pages),
    errors: [],
    warnings: self.warnings,
    origins: self.origins,
  }
}
