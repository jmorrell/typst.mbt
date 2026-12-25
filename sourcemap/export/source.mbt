///|
priv struct Resolver {
  request : Request
  table : @sourcemap.SourceTable
  spans : Map[@syntax.Span, Int32?]
  files : Map[@syntax.FileId, ProjectFile?]
  origins : Map[String, (String, Int32?)]
}

///|
fn Resolver::new(request : Request) -> Resolver {
  {
    request,
    table: @sourcemap.SourceTable::new(),
    spans: {},
    files: {},
    origins: {},
  }
}

///|
priv struct ProjectFile {
  path : String
  bytes : Bytes
  mut ranges : Map[@syntax.Span, NodeRange]?
}

///|
priv struct NodeRange {
  start : Int32
  end : Int32
  literal : Bool
}

///|
fn Resolver::load(self : Resolver, id : @syntax.FileId) -> ProjectFile? {
  // FileId::unique (e.g. stdin) is not addressable by its display path.
  guard id.root() is Project &&
    !(self.request.is_virtual)(id) &&
    id.get().intern() == id else {
    return None
  }
  let path = id.vpath()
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
) -> Map[@syntax.Span, NodeRange] {
  let ranges : Map[@syntax.Span, NodeRange] = Map([])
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
    ranges[node.span()] = {
      start,
      end: start + node.len(),
      literal: node.kind() is (Text | MathText),
    }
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
fn Resolver::resolve(self : Resolver, span : @syntax.Span) -> Int32? {
  self.spans.get_or_init(span, () => self.resolve_uncached(span))
}

///|
fn Resolver::resolve_uncached(self : Resolver, span : @syntax.Span) -> Int32? {
  guard span.id() is Some(id) else { return None }
  if self.request.origin is Some(resolve) && resolve(span) is Some(origin) {
    let (text, index) = self.origins.get_or_init(origin.path, () => {
      (origin.text, self.table.file(origin.path, @utf8.encode(origin.text)))
    })
    guard index is Some(file) &&
      (physical_equal(text, origin.text) || text == origin.text) else {
      return None
    }
    return self.table.source(file, origin.start, origin.end)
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
      (range.start, range.end)
    }
  }
  guard self.table.file(file.path, file.bytes) is Some(index) else {
    return None
  }
  self.table.source(index, start, end)
}

///|
/// Only literal text has the byte correspondence used by Typst IDE's
/// jump_from_click. A show rule can change even that text. Keep the whole
/// origin for generated content, saturated offsets and rewritten glyphs.
fn Resolver::glyph_source(
  self : Resolver,
  glyphs : ArrayView[@library.Glyph],
  text : Bytes,
  whole : Int32,
) -> Int32 {
  let span = glyphs[0].span
  guard span.id() is Some(id) &&
    self.files.get(id) is Some(Some(file)) &&
    file.ranges is Some(ranges) &&
    ranges.get(span) is Some({ literal: true, start, end, }) &&
    end - start <= 65535 else {
    return whole
  }
  let mut left = end
  let mut right = start
  for glyph in glyphs {
    let (a, b) = glyph.range()
    let offset = glyph.span_offset.to_int()
    guard glyph.span == span &&
      a < b &&
      b <= text.length() &&
      offset + (b - a) <= end - start else {
      return whole
    }
    let from = start + offset
    let to = from + (b - a)
    guard file.bytes[from:to] == text[a:b] else { return whole }
    if from < left {
      left = from
    }
    if to > right {
      right = to
    }
  }
  if left == start && right == end {
    return whole
  }
  guard self.table.file(file.path, file.bytes) is Some(index) else {
    return whole
  }
  self.table.source(index, left, right).unwrap_or(whole)
}
