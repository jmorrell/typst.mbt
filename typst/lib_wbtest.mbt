// Tests for the convergence loop of `compile` with synthetic outputs.

///|
/// A world with a main source and, for some tests, other sources next to it.
priv struct TestWorld {
  main : @syntax.Source
  library : @library.Library
  files : Map[@syntax.FileId, @syntax.Source]
}

///|
impl @library.World for TestWorld with fn library(self) {
  self.library
}

///|
impl @library.World for TestWorld with fn main(self) {
  self.main.id()
}

///|
impl @library.World for TestWorld with fn source(self, id) {
  if id == self.main.id() {
    return self.main
  }
  match self.files.get(id) {
    Some(source) => source
    None => raise @library.FileError::NotFound("?")
  }
}

///|
impl @library.World for TestWorld with fn file(_, _) {
  raise @library.FileError::AccessDenied
}

///|
impl @library.World for TestWorld with fn today(_, _) {
  None
}

///|
fn test_world(
  text : String,
  files~ : Array[(String, String)] = [],
) -> TestWorld {
  let sources = Map([])
  for file in files {
    let vpath = @syntax.VirtualPath::new(file.0) catch {
      _ => abort("invalid path")
    }
    let id = @syntax.RootedPath::new(Project, vpath).intern()
    sources[id] = @syntax.Source::new(id, file.1)
  }
  {
    main: @syntax.Source::detached(text),
    library: library([]),
    files: sources,
  }
}

///|
/// An introspector backend that knows `n` labelled elements.
priv struct CountBackend(Int32)

///|
impl @library.IntrospectorBackend for CountBackend with fn query(_, _) {
  []
}

///|
impl @library.IntrospectorBackend for CountBackend with fn query_first(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn query_unique(_, _) {
  @library.bail("selector does not match any element")
}

///|
impl @library.IntrospectorBackend for CountBackend with fn query_label(_, _) {
  @library.bail("no label")
}

///|
impl @library.IntrospectorBackend for CountBackend with fn query_labelled(self) {
  Array::makei(self.0, _ => @library.TextElem::packed("x"))
}

///|
impl @library.IntrospectorBackend for CountBackend with fn query_count_before(
  _,
  _,
  _,
) {
  0
}

///|
impl @library.IntrospectorBackend for CountBackend with fn label_count(_, _) {
  0
}

///|
impl @library.IntrospectorBackend for CountBackend with fn locator(_, _, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn pages(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn page(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn position(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn page_numbering(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn page_supplement(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn anchor(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn document(_, _) {
  None
}

///|
impl @library.IntrospectorBackend for CountBackend with fn path(_, _) {
  None
}

///|
/// How many times a test output was created.
let creations : Ref[Int32] = { val: 0, }

///|
/// Observes the number of labelled elements `seen` and produces a document
/// with `min(seen + 1, cap)` of them, so it converges after `cap + 1`
/// creations (or never, if that exceeds the iteration limit).
priv struct CountDoc {
  n : Int32
}

///|
fn count_doc_create(engine : @library.Engine, cap : Int32) -> CountDoc {
  creations.val += 1
  let seen = engine.introspector.query_labelled().length()
  { n: if seen + 1 < cap { seen + 1 } else { cap }, }
}

///|
/// Converges after three creations.
priv struct Capped(CountDoc)

///|
impl @library.Output for Capped with fn target() {
  Paged
}

///|
impl @library.Output for Capped with fn create(engine, _, _) {
  Capped(count_doc_create(engine, 2))
}

///|
impl @library.Output for Capped with fn introspector(self) {
  @library.Introspector::new(CountBackend(self.0.n))
}

///|
/// Never converges.
priv struct Growing(CountDoc)

///|
impl @library.Output for Growing with fn target() {
  Paged
}

///|
impl @library.Output for Growing with fn create(engine, _, _) {
  Growing(count_doc_create(engine, 100))
}

///|
impl @library.Output for Growing with fn introspector(self) {
  @library.Introspector::new(CountBackend(self.0.n))
}

///|
/// Produces a delayed error in every iteration.
// The unit payload is never inspected (`Output` only has static methods).
#warnings("-unused_constructor")
priv struct Delaying(Unit)

///|
impl @library.Output for Delaying with fn target() {
  Paged
}

///|
impl @library.Output for Delaying with fn create(engine, content, _) {
  creations.val += 1
  engine.sink.delayed_error(
    @library.SourceDiagnostic::error_at(content.span(), "delayed"),
  )
  Delaying(())
}

///|
impl @library.Output for Delaying with fn introspector(_) {
  @library.Introspector::empty()
}

///|
/// Requires the HTML feature.
// The unit payload is never inspected (`Output` only has static methods).
#warnings("-unused_constructor")
priv struct HtmlLike(Unit)

///|
impl @library.Output for HtmlLike with fn target() {
  Html
}

///|
impl @library.Output for HtmlLike with fn create(engine, _, styles) {
  ignore(engine)
  assert_true(@library.TargetElem::target_in(styles) == Html) catch {
    _ => abort("wrong target")
  }
  HtmlLike(())
}

///|
impl @library.Output for HtmlLike with fn introspector(_) {
  @library.Introspector::empty()
}

///|
async test "compile converges once the introspector stabilizes" {
  creations.val = 0
  let warned : @library.Warned[Result[Capped, Array[@library.SourceDiagnostic]]] = compile(
    test_world("Hello"),
  )
  guard warned.output is Ok(Capped(doc)) else { fail("expected ok") }
  inspect(doc.n, content="2")
  inspect(creations.val, content="3")
  inspect(warned.warnings.length(), content="0")
}

///|
async test "compile gives up after five iterations" {
  creations.val = 0
  let warned : @library.Warned[
    Result[Growing, Array[@library.SourceDiagnostic]],
  ] = compile(test_world("Hello"))
  guard warned.output is Ok(Growing(doc)) else { fail("expected ok") }
  inspect(doc.n, content="5")
  inspect(creations.val, content="5")
}

///|
async test "compile promotes delayed errors of the final iteration only" {
  creations.val = 0
  let warned : @library.Warned[
    Result[Delaying, Array[@library.SourceDiagnostic]],
  ] = compile(test_world("Hello"))
  guard warned.output is Err(errors) else { fail("expected err") }
  inspect(creations.val, content="1")
  @debug.debug_inspect(
    errors.map(e => e.message),
    content=(
      #|["delayed"]
    ),
  )
}

///|
async test "compile checks the html feature" {
  let world = test_world("Hello")
  let warned : @library.Warned[
    Result[HtmlLike, Array[@library.SourceDiagnostic]],
  ] = compile(world)
  guard warned.output is Ok(_) else { fail("expected ok") }
  @debug.debug_inspect(
    warned.warnings.map(w => w.message),
    content=(
      #|["html export is under active development and incomplete"]
    ),
  )
  let world = {
    ..world,
    library: { ..world.library, features: @library.Features::none(), },
  }
  let warned : @library.Warned[
    Result[HtmlLike, Array[@library.SourceDiagnostic]],
  ] = compile(world)
  guard warned.output is Err(errors) else { fail("expected err") }
  @debug.debug_inspect(
    errors.map(e => e.message),
    content=(
      #|["html export is only available when `--features html` is passed"]
    ),
  )
}

///|
async test "compile reports evaluation errors" {
  let warned : @library.Warned[Result[Capped, Array[@library.SourceDiagnostic]]] = compile(
    test_world("#nope #nope"),
  )
  guard warned.output is Err(errors) else { fail("expected err") }
  @debug.debug_inspect(
    errors.map(e => e.message),
    content=(
      #|["unknown variable `nope`"]
    ),
  )
}

///|
/// A world whose main file is not a source: reading it fails with `error`.
/// It may have a file of the same name with the extension `.typ`.
priv struct WrongMainWorld {
  library : @library.Library
  main : @syntax.FileId
  error : @library.FileError
  typ : @syntax.Source?
}

///|
impl @library.World for WrongMainWorld with fn library(self) {
  self.library
}

///|
impl @library.World for WrongMainWorld with fn main(self) {
  self.main
}

///|
impl @library.World for WrongMainWorld with fn source(self, id) {
  if id == self.main {
    raise self.error
  }
  match self.typ {
    Some(typ) if id == typ.id() => typ
    _ => raise @library.FileError::NotFound(id.vpath().get_without_slash())
  }
}

///|
impl @library.World for WrongMainWorld with fn file(_, _) {
  raise @library.FileError::AccessDenied
}

///|
impl @library.World for WrongMainWorld with fn today(_, _) {
  None
}

///|
async test "a main file that cannot be read is reported with hints" {
  let id = (path : String) => {
    let vpath = @syntax.VirtualPath::new(path) catch {
      _ => abort("invalid path")
    }
    @syntax.RootedPath::new(Project, vpath).intern()
  }
  let report = (world : WrongMainWorld) => {
    let warned : @library.Warned[
      Result[Capped, Array[@library.SourceDiagnostic]],
    ] = compile(world)
    guard warned.output is Err(errors) else { fail("expected err") }
    errors
    .map(error => [error.message, ..error.hints.map(hint => hint.v)].join("; "))
    .join(" | ")
  }
  let library = library([])
  // The source of the main file and that of its `.typ` sibling are asked
  // of the tracked world of the compilation, like every other source.
  inspect(
    report({
      library,
      main: id("paper.pdf"),
      error: InvalidUtf8,
      typ: Some(@syntax.Source::new(id("paper.typ"), "Hello")),
    }),
    content="file is not valid UTF-8; a file with the `.pdf` extension is not usually a Typst file; check if you meant to use the `.typ` extension instead",
  )
  inspect(
    report({ library, main: id("paper.pdf"), error: InvalidUtf8, typ: None, }),
    content="file is not valid UTF-8; a file with the `.pdf` extension is not usually a Typst file",
  )
  inspect(
    report({ library, main: id("paper"), error: InvalidUtf8, typ: None, }),
    content="file is not valid UTF-8; a file without an extension is not usually a Typst file",
  )
  inspect(
    report({ library, main: id("paper.typ"), error: InvalidUtf8, typ: None, }),
    content="file is not valid UTF-8",
  )
  inspect(
    report({
      library,
      main: id("paper.typ"),
      error: NotFound("paper.typ"),
      typ: None,
    }),
    content="file not found (searched at paper.typ)",
  )
}
