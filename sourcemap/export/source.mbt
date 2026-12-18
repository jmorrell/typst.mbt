///|
priv struct ProjectFile {
  path : String
  bytes : Bytes
  mut ranges : Map[@syntax.Span, (Int32, Int32)]?
}

///|
fn Collector::load(self : Collector, id : @syntax.FileId) -> ProjectFile? {
  guard id.root() is Project else { return None }
  let path = id.vpath()
  guard path.file_name() is Some(name) else { return None }
  // CLI pseudo-files and the EDSL's origin listing and markup fragments.
  if name.has_prefix("<") && name.has_suffix(">") {
    return None
  }
  let bytes = self.request.world.file(id) catch { _ => return None }
  Some({ path: path.get_without_slash(), bytes, ranges: None, })
}

///|
/// Looking up each number with Source::range would build and scan the root's
/// children once per distinct span, quadratic for a long markup document.
fn ProjectFile::index(
  self : ProjectFile,
  world : &@library.World,
  id : @syntax.FileId,
) -> Map[@syntax.Span, (Int32, Int32)] {
  let ranges : Map[@syntax.Span, (Int32, Int32)] = Map([])
  let source = world.source(id) catch { _ => return ranges }
  guard source.id() == id else { return ranges }
  // FileStore strips a leading BOM. A custom world may have retained it.
  let text = @utf8.encode(source.text())
  let offset = if self.bytes == text {
    0
  } else if self.bytes.strip_prefix(b"\xef\xbb\xbf") is Some(rest) &&
    rest == text[:] {
    3
  } else {
    return ranges
  }
  fn visit(node : @syntax.SyntaxNode, start : Int32) -> Unit {
    ranges[node.span()] = (start, start + node.len())
    let mut at = start
    for child in node.children() {
      visit(child, at)
      at += child.len()
    }
  }
  visit(source.root(), offset)
  ranges
}

///|
fn Collector::resolve(self : Collector, span : @syntax.Span) -> Int32? {
  self.spans.get_or_init(span, () => self.resolve_uncached(span))
}

///|
fn Collector::resolve_uncached(self : Collector, span : @syntax.Span) -> Int32? {
  guard span.id() is Some(id) else { return None }
  if self.request.origin is Some(resolve) && resolve(span) is Some(origin) {
    let (text, index) = self.origins.get_or_init(origin.path, () => {
      (origin.text, self.builder.file(origin.path, @utf8.encode(origin.text)))
    })
    guard index is Some(file) &&
      (physical_equal(text, origin.text) || text == origin.text) else {
      return None
    }
    return self.builder.source(file, origin.start, origin.end)
  }
  guard self.files.get_or_init(id, () => self.load(id)) is Some(file) else {
    return None
  }
  let (start, end) = match span.get() {
    Detached => return None
    // Direct ranges already address raw file bytes, not parsed text.
    Range(start~, end~, ..) => (start, end)
    Number(..) => {
      let ranges = match file.ranges {
        Some(ranges) => ranges
        None => {
          let ranges = file.index(self.request.world, id)
          file.ranges = Some(ranges)
          ranges
        }
      }
      guard ranges.get(span) is Some(range) else { return None }
      range
    }
  }
  guard self.builder.file(file.path, file.bytes) is Some(index) else {
    return None
  }
  self.builder.source(index, start, end)
}
