///|
/// Intern files and ranges in first-use order. The bytes stay here for
/// checking boundaries and never become part of the wire representation.
struct SourceTable {
  files : Array[(String, Bytes)]
  paths : Map[String, Int32]
  sources : Array[Source]
  indices : Map[Source, Int32]
}

///|
pub fn SourceTable::new() -> SourceTable {
  { files: [], paths: {}, sources: [], indices: {}, }
}

///|
pub fn SourceTable::file(
  self : SourceTable,
  path : String,
  bytes : Bytes,
) -> Int32? {
  if self.paths.get(path) is Some(index) {
    let previous = self.files[index].1
    return if physical_equal(previous, bytes) || previous == bytes {
      Some(index)
    } else {
      None
    }
  }
  guard relative_path(path) else { return None }
  let index = self.files.length()
  self.files.push((path, bytes))
  self.paths[path] = index
  Some(index)
}

///|
fn boundary(bytes : Bytes, i : Int32) -> Bool {
  i == bytes.length() || (bytes[i] & b'\xc0') != b'\x80'
}

///|
pub fn SourceTable::source(
  self : SourceTable,
  file : Int32,
  start : Int32,
  end : Int32,
) -> Int32? {
  guard self.files.get(file) is Some((_, bytes)) &&
    start >= 0 &&
    start < end &&
    end <= bytes.length() &&
    boundary(bytes, start) &&
    boundary(bytes, end) else {
    return None
  }
  let source : Source = { file, start, end, }
  if self.indices.get(source) is Some(index) {
    return Some(index)
  }
  let index = self.sources.length()
  self.sources.push(source)
  self.indices[source] = index
  Some(index)
}

///|
pub struct Builder {
  priv table : SourceTable
  priv pages : Array[PageBuilder]
}

///|
pub fn SourceTable::paged(self : SourceTable) -> Builder {
  { table: self, pages: [], }
}

///|
pub fn Builder::new() -> Builder {
  SourceTable::new().paged()
}

///|
pub fn Builder::file(self : Builder, path : String, bytes : Bytes) -> Int32? {
  self.table.file(path, bytes)
}

///|
pub fn Builder::source(
  self : Builder,
  file : Int32,
  start : Int32,
  end : Int32,
) -> Int32? {
  self.table.source(file, start, end)
}

///|
pub struct PageBuilder {
  priv width : Double
  priv height : Double
  priv regions : Array[Region]
  priv sources : Array[Source]
}

///|
pub fn Builder::page(
  self : Builder,
  width : Double,
  height : Double,
) -> PageBuilder {
  guard! positive(width) && positive(height)
  let page : PageBuilder = {
    width,
    height,
    regions: [],
    sources: self.table.sources,
  }
  self.pages.push(page)
  page
}

///|
/// Intersect with the visible output page after the exporter's transform.
pub fn PageBuilder::add(
  self : PageBuilder,
  source : Int32,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Unit {
  guard source >= 0 &&
    source < self.sources.length() &&
    x.is_finite() &&
    y.is_finite() &&
    positive(width) &&
    positive(height) else {
    return
  }
  let right = Double::min(x + width, self.width)
  let bottom = Double::min(y + height, self.height)
  let x = Double::max(x, 0.0)
  let y = Double::max(y, 0.0)
  guard right > x && bottom > y else { return }
  self.regions.push({
    source,
    x,
    y,
    width: right - x,
    height: bottom - y,
    trapezoids: None,
  })
}

///|
/// One hit per painted path, not one per scan band. The exporter clips
/// the path before decomposition, so no piece may leave the page.
pub fn PageBuilder::add_path(
  self : PageBuilder,
  source : Int32,
  parts : ArrayView[Trapezoid],
) -> Unit {
  guard source >= 0 &&
    source < self.sources.length() &&
    region_from_parts(source, parts, self.width, self.height) is Some(region) else {
    return
  }
  self.regions.push(region)
}

///|
fn region_from_parts(
  source : Int32,
  parts : ArrayView[Trapezoid],
  width : Double,
  height : Double,
) -> Region? {
  guard !parts.is_empty() else { return None }
  let mut x = width
  let mut y = height
  let mut right = 0.0
  let mut bottom = 0.0
  for Trapezoid(top, base, a, b, c, d) in parts {
    guard 0.0 <= top &&
      top < base &&
      base <= height &&
      0.0 <= a &&
      a <= b &&
      b <= width &&
      0.0 <= c &&
      c <= d &&
      d <= width &&
      (a < b || c < d) else {
      return None
    }
    x = Double::min(x, Double::min(a, c))
    y = Double::min(y, top)
    right = Double::max(right, Double::max(b, d))
    bottom = Double::max(bottom, base)
  }
  let trapezoids = match parts {
    [Trapezoid(_, _, a, b, c, d)] if a == c && b == d => None
    _ => Some(parts)
  }
  Some({ source, x, y, width: right - x, height: bottom - y, trapezoids, })
}

///|
/// A span can be resolved before its run is clipped away or omitted. Only
/// surviving output may disclose a range, file name or digest in the map.
fn[T] SourceTable::collect(
  self : SourceTable,
  build : ((Int32) -> Int32) -> Array[T],
) -> (ArrayView[File], ArrayView[Source], ArrayView[T]) {
  let files : Array[File] = []
  let sources : Array[Source] = []
  let file_ids = Array::make(self.files.length(), -1)
  let source_ids = Array::make(self.sources.length(), -1)
  fn remap(index : Int32) -> Int32 {
    if source_ids[index] < 0 {
      let source = self.sources[index]
      let file = source.file
      if file_ids[file] < 0 {
        let (path, bytes) = self.files[file]
        file_ids[file] = files.length()
        files.push({ path, sha256: digest(bytes), })
      }
      source_ids[index] = sources.length()
      sources.push({ ..source, file: file_ids[file], })
    }
    source_ids[index]
  }
  let items = build(remap)
  (files[:], sources[:], items[:])
}

///|
pub fn Builder::encode(self : Builder, document? : Bytes) -> Bytes {
  let (files, sources, pages) = self.table.collect(remap => {
    self.pages.map(p => Page::{
      width: p.width,
      height: p.height,
      regions: p.regions.map(region => {
        let source = remap(region.source)
        if source == region.source {
          region
        } else {
          { ..region, source, }
        }
      })[:],
    })
  })
  let payload : Payload = {
    version: 1,
    files,
    sources,
    pages,
    output_sha256: document.map(digest),
  }
  @utf8.encode(Json(payload).stringify())
}

///|
pub fn Builder::sidecar(self : Builder, document : Bytes) -> Output {
  { document, sidecar: Some(self.encode(document~)), }
}
