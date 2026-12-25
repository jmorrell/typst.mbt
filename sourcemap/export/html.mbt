///|
/// Collect DOM locations against the same source snapshots as paged export.
struct HtmlCollector {
  origins : Collector
  nodes : Array[@sourcemap.HtmlNode]
}

///|
pub fn HtmlCollector::new(request : Request) -> HtmlCollector {
  { origins: Collector::new(request), nodes: [], }
}

///|
/// `path` is a stable snapshot of childNodes indices from document.body.
/// Only text locations have a half-open UTF-16 interval.
pub fn HtmlCollector::add(
  self : HtmlCollector,
  span : @syntax.Span,
  path : ArrayView[Int32],
  target~ : @sourcemap.HtmlTarget = Element,
) -> Unit {
  guard self.origins.resolve(span) is Some(source) else { return }
  self.nodes.push({ source, path, target, })
}

///|
pub fn HtmlCollector::mode(self : HtmlCollector) -> @sourcemap.Mode {
  self.origins.request.mode
}

///|
pub fn HtmlCollector::embedded(self : HtmlCollector) -> Bytes {
  self.origins.builder.encode_html(self.nodes[:])
}

///|
pub fn HtmlCollector::sidecar(
  self : HtmlCollector,
  document : Bytes,
) -> @sourcemap.Output {
  self.origins.builder.html_sidecar(self.nodes[:], document)
}
