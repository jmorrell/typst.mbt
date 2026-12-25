///|
pub let attachment_name : String = "typst.sourcemap.json"

///|
#derive(Eq)
pub(all) enum Mode {
  Embed
  Sidecar
}

///|
pub struct Output {
  document : Bytes
  sidecar : Bytes?
}

///|
pub fn Output::plain(document : Bytes) -> Output {
  { document, sidecar: None, }
}

///|
fn digest(bytes : Bytes) -> String {
  @crypto.bytes_to_hex_string(@crypto.sha256(bytes))
}

///|
/// Only portable workspace-relative paths, never URLs, drive names or
/// parent references. The host still has to enforce its workspace boundary.
fn relative_path(path : String) -> Bool {
  !path.contains_any(chars="\\:\u{0}") &&
  path.split("/").all(part => !part.is_empty() && part != "." && part != "..")
}

///|
#derive(ToJson, FromJson)
pub struct File {
  path : String
  sha256 : String
}

///|
/// Check the actual file bytes before applying offsets, including any BOM.
pub fn File::matches(self : File, bytes : Bytes) -> Bool {
  self.sha256 == digest(bytes)
}

///|
/// `file` indexes the file table. Offsets delimit a half-open byte range.
#derive(ToJson, FromJson, Hash, Eq)
pub struct Source {
  file : Int32
  start : Int32
  end : Int32
}

///|
/// A horizontal slice: top, bottom, then the left and right X at each end.
/// The two sloping edges are linear between the ends.
pub(all) struct Trapezoid(Double, Double, Double, Double, Double, Double)

///|
pub impl ToJson for Trapezoid with fn to_json(self) {
  let Trapezoid(top, bottom, a, b, c, d) = self
  Json((top, bottom, a, b, c, d))
}

///|
pub impl @json.FromJson for Trapezoid with fn from_json(json, path) {
  let (top, bottom, a, b, c, d) = @json.FromJson::from_json(json, path)
  Trapezoid(top, bottom, a, b, c, d)
}

///|
fn Trapezoid::edges(self : Trapezoid, y : Double) -> (Double, Double) {
  let Trapezoid(top, bottom, a, b, c, d) = self
  if y == bottom {
    return (c, d)
  }
  let t = (y - top) / (bottom - top)
  (a + t * (c - a), b + t * (d - b))
}

///|
fn Trapezoid::contains(self : Trapezoid, x : Double, y : Double) -> Bool {
  guard self.0 <= y && y < self.1 else { return false }
  let (l, r) = self.edges(y)
  l <= x && x < r
}

///|
fn Trapezoid::overlaps(
  self : Trapezoid,
  x : Double,
  y : Double,
  right : Double,
  bottom : Double,
) -> Bool {
  let lo = Double::max(self.0, y)
  let hi = Double::min(self.1, bottom)
  guard lo < hi else { return false }
  // The projection of this convex slice onto X is a single interval.
  let (a, b) = self.edges(lo)
  let (c, d) = self.edges(hi)
  Double::min(a, c) < right && x < Double::max(b, d)
}

///|
/// Top-left origin, in output points. `source` indexes the source table.
#derive(ToJson, FromJson)
pub struct Region {
  source : Int32
  x : Double
  y : Double
  width : Double
  height : Double
  trapezoids : ArrayView[Trapezoid]?
}

///|
#derive(ToJson, FromJson)
pub struct Page {
  width : Double
  height : Double
  regions : ArrayView[Region]
}

///|
#derive(ToJson, FromJson)
priv struct Payload {
  version : Int32
  files : ArrayView[File]
  sources : ArrayView[Source]
  pages : ArrayView[Page]
  output_sha256 : String?
}

///|
/// A decoded map, indexed once per document. Indices are zero-based.
pub struct SourceMap {
  files : ArrayView[File]
  sources : ArrayView[Source]
  pages : ArrayView[Page]
  priv by_file : Map[String, Array[(Int32, Region)]]
}

///|
fn[T : @json.FromJson] parse_payload(data : Bytes) -> T? {
  try {
    let json = @json.parse(@utf8.decode(data), reject_duplicate_keys=true)
    Some(@json.from_json(json))
  } catch {
    _ => None
  }
}

///|
/// A sidecar must be bound to the supplied document, an embedded map must
/// omit the binding. Neither a missing nor a mismatched digest is a hit.
fn[T] index_files(
  files : ArrayView[File],
  sources : ArrayView[Source],
  output_sha256 : String?,
  document : Bytes?,
) -> Map[String, Array[T]]? {
  match (output_sha256, document) {
    (None, None) => ()
    (Some(hash), Some(bytes)) if hash == digest(bytes) => ()
    _ => return None
  }
  let by_file : Map[String, Array[T]] = Map([])
  for file in files {
    guard relative_path(file.path) &&
      !by_file.contains(file.path) &&
      file.sha256.length() == 64 &&
      file.sha256.iter().all(c => c is ('0'..<='9' | 'a'..<='f')) else {
      return None
    }
    by_file[file.path] = []
  }
  for source in sources {
    guard source.file >= 0 &&
      source.file < files.length() &&
      source.start >= 0 &&
      source.start < source.end else {
      return None
    }
  }
  Some(by_file)
}

///|
/// Supply `document` for a sidecar, omit it for an embedded map.
pub fn decode(data : Bytes, document? : Bytes) -> SourceMap? {
  let payload : Payload? = parse_payload(data)
  guard payload is Some({ version: 1, files, sources, pages, output_sha256, }) &&
    index_files(files, sources, output_sha256, document) is Some(by_file) else {
    return None
  }
  for i, page in pages {
    guard positive(page.width) && positive(page.height) else { return None }
    for r in page.regions {
      guard r.source >= 0 &&
        r.source < sources.length() &&
        r.x >= 0 &&
        r.y >= 0 &&
        positive(r.width) &&
        positive(r.height) &&
        r.width <= page.width - r.x &&
        r.height <= page.height - r.y else {
        return None
      }
      if r.trapezoids is Some(parts) {
        guard region_from_parts(r.source, parts, page.width, page.height)
          is Some(bounds) &&
          (bounds.x, bounds.y, bounds.width, bounds.height) ==
          (r.x, r.y, r.width, r.height) else {
          return None
        }
      }
      let file = files[sources[r.source].file]
      by_file[file.path].push((i, r))
    }
  }
  Some({ files, sources, pages, by_file, })
}

///|
fn positive(n : Double) -> Bool {
  n > 0.0 && n.is_finite()
}

///|
/// All hits, frontmost first. Adjacent regions share no edge pixels.
pub fn SourceMap::point(
  self : SourceMap,
  page : Int32,
  x : Double,
  y : Double,
) -> Array[Region] {
  guard self.pages.get(page) is Some(p) else { return [] }
  p.regions
  .rev_iter()
  .filter(r => {
    r.x <= x &&
    x < r.x + r.width &&
    r.y <= y &&
    y < r.y + r.height &&
    (match r.trapezoids {
      None => true
      Some(parts) => parts.any(t => t.contains(x, y))
    })
  })
  .collect()
}

///|
/// Regions with positive-area overlap, in drawing order.
pub fn SourceMap::rectangle(
  self : SourceMap,
  page : Int32,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Array[Region] {
  guard self.pages.get(page) is Some(p) && positive(width) && positive(height) else {
    return []
  }
  let (right, bottom) = (x + width, y + height)
  p.regions.filter(r => {
    r.x < right &&
    x < r.x + r.width &&
    r.y < bottom &&
    y < r.y + r.height &&
    (match r.trapezoids {
      None => true
      Some(parts) => parts.any(t => t.overlaps(x, y, right, bottom))
    })
  })
}

///|
fn Source::overlaps(self : Source, start : Int32, end : Int32?) -> Bool {
  start < self.end &&
  (match end {
    Some(end) => start < end && self.start < end
    None => self.start <= start
  })
}

///|
/// Output page and region for each hit on `[start, end)`. Omit `end` to
/// query a cursor at `start` instead of a selection.
pub fn SourceMap::reverse(
  self : SourceMap,
  path : String,
  start : Int32,
  end? : Int32,
) -> Array[(Int32, Region)] {
  guard start >= 0 && self.by_file.get(path) is Some(hits) else { return [] }
  hits.filter(hit => self.sources[hit.1.source].overlaps(start, end))
}
