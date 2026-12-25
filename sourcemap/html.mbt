///|
/// Follow `childNodes` from `document.body`.
pub(all) struct HtmlNode {
  source : Int32
  path : ArrayView[Int32]
  target : HtmlTarget
}

///|
pub(all) enum HtmlTarget {
  Element
  /// A half-open range of UTF-16 code units in one DOM text node.
  Text(Int32, Int32)
}

///|
#derive(ToJson, FromJson)
priv struct WireNode {
  source : Int32
  path : ArrayView[Int32]
  start : Int32?
  end : Int32?
}

///|
pub impl ToJson for HtmlNode with fn to_json(self) {
  let (start, end) = match self.target {
    Element => (None, None)
    Text(a, b) => (Some(a), Some(b))
  }
  Json(WireNode::{ source: self.source, path: self.path, start, end, })
}

///|
pub impl @json.FromJson for HtmlNode with fn from_json(json, context) {
  let wire : WireNode = @json.FromJson::from_json(json, context)
  let target : HtmlTarget = match (wire.start, wire.end) {
    (None, None) => Element
    (Some(start), Some(end)) => Text(start, end)
    _ => raise context.error("expected both HTML text offsets or neither")
  }
  { source: wire.source, path: wire.path, target, }
}

///|
#derive(ToJson, FromJson)
priv struct HtmlPayload {
  version : Int32
  files : ArrayView[File]
  sources : ArrayView[Source]
  nodes : ArrayView[HtmlNode]
  output_sha256 : String?
}

///|
pub struct HtmlMap {
  files : ArrayView[File]
  sources : ArrayView[Source]
  nodes : ArrayView[HtmlNode]
  priv by_file : Map[String, Array[HtmlNode]]
  priv dom : DomIndex
}

///|
priv struct TextRun {
  start : Int32
  end : Int32
  node : HtmlNode
}

///|
priv enum DomTarget {
  Element(HtmlNode?)
  Text(Array[TextRun])
}

///|
/// A flat trie. An unmapped prefix is still an element, never a text node.
/// Child indices come from untrusted maps and need not be dense.
priv struct DomIndex {
  children : Map[(Int32, Int32), Int32]
  targets : Array[DomTarget]
}

///|
fn DomIndex::new() -> DomIndex {
  { children: Map([]), targets: [Element(None)], }
}

///|
fn HtmlNode::valid(self : HtmlNode) -> Bool {
  guard self.path.all(i => i >= 0) else { return false }
  match self.target {
    Element => true
    Text(start, end) => !self.path.is_empty() && start >= 0 && start < end
  }
}

///|
fn DomIndex::add(self : DomIndex, node : HtmlNode) -> Bool {
  guard node.valid() else { return false }
  let run = match node.target {
    Element => None
    Text(start, end) => Some(TextRun::{ start, end, node, })
  }
  let mut id = 0
  for i, child in node.path {
    guard self.targets[id] is Element(_) else { return false }
    let edge = (id, child)
    match self.children.get(edge) {
      Some(next) => id = next
      None => {
        id = self.targets.length()
        self.children[edge] = id
        self.targets.push(
          if i + 1 == node.path.length() && run is Some(_) {
            Text([])
          } else {
            Element(None)
          },
        )
      }
    }
  }
  match (self.targets[id], run) {
    (Element(None), None) => self.targets[id] = Element(Some(node))
    (Text(runs), Some(run)) => {
      if runs.last() is Some(prev) && prev.end > run.start {
        return false
      }
      runs.push(run)
    }
    _ => return false
  }
  true
}

///|
/// Encode locations from a DOM traversal. The producer supplies each element
/// once and disjoint text runs at each path, in document order.
pub fn SourceTable::html_json(
  self : SourceTable,
  nodes : ArrayView[HtmlNode],
  document? : Bytes,
) -> String {
  let (files, sources, nodes) = self.collect(remap => {
    nodes.filter_map(node => {
      guard self.sources.get(node.source) is Some(_) && node.valid() else {
        return None
      }
      let source = remap(node.source)
      Some(if source == node.source { node } else { { ..node, source, } })
    })
  })
  let payload : HtmlPayload = {
    version: 1,
    files,
    sources,
    nodes,
    output_sha256: document.map(digest),
  }
  Json(payload).stringify()
}

///|
pub fn SourceTable::html_sidecar(
  self : SourceTable,
  nodes : ArrayView[HtmlNode],
  document : Bytes,
) -> Output {
  { document, sidecar: Some(@utf8.encode(self.html_json(nodes, document~))), }
}

///|
/// Supply the unchanged HTML bytes for a sidecar. A viewer must still check
/// node kinds and text bounds against its live DOM before creating ranges.
pub fn decode_html(data : Bytes, document? : Bytes) -> HtmlMap? {
  let payload : HtmlPayload? = parse_payload(data)
  guard payload is Some({ version: 1, files, sources, nodes, output_sha256, }) &&
    index_files(files, sources, output_sha256, document) is Some(by_file) else {
    return None
  }
  let dom = DomIndex::new()
  for node in nodes {
    guard sources.get(node.source) is Some(source) && dom.add(node) else {
      return None
    }
    by_file[files[source.file].path].push(node)
  }
  Some({ files, sources, nodes, by_file, dom, })
}

///|
/// Prefer the text run containing `offset` (UTF-16), otherwise return the
/// closest mapped element at or above `path`. Omit `offset` for an element.
pub fn HtmlMap::lookup(
  self : HtmlMap,
  path : ArrayView[Int32],
  offset? : Int32,
) -> HtmlNode? {
  guard path.all(i => i >= 0) && offset.unwrap_or(0) >= 0 else { return None }
  let mut id = 0
  let mut ancestor = None
  for child in path {
    guard self.dom.targets[id] is Element(hit) else { return None }
    if hit is Some(_) {
      ancestor = hit
    }
    guard self.dom.children.get((id, child)) is Some(next) else {
      return ancestor
    }
    id = next
  }
  match self.dom.targets[id] {
    Element(Some(node)) => Some(node)
    Element(None) => ancestor
    Text(runs) => {
      guard offset is Some(offset) else { return ancestor }
      match
        runs.binary_search_by(run => {
          if offset < run.start {
            1
          } else if offset >= run.end {
            -1
          } else {
            0
          }
        }) {
        Ok(i) => Some(runs[i].node)
        Err(_) => ancestor
      }
    }
  }
}

///|
/// All mapped locations in output order overlapping the UTF-8 byte range
/// `[start, end)`, or containing the cursor at `start` when `end` is absent.
pub fn HtmlMap::reverse(
  self : HtmlMap,
  path : String,
  start : Int32,
  end? : Int32,
) -> Array[HtmlNode] {
  guard start >= 0 && self.by_file.get(path) is Some(hits) else { return [] }
  hits.filter(node => self.sources[node.source].overlaps(start, end))
}
