///|
/// Collect DOM locations against the same source snapshots as paged export.
struct HtmlCollector {
  resolver : Resolver
  nodes : Array[@sourcemap.HtmlNode]
}

///|
pub fn HtmlCollector::new(request : Request) -> HtmlCollector {
  { resolver: Resolver::new(request), nodes: [], }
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
  guard self.resolver.resolve(span) is Some(source) else { return }
  self.nodes.push({ source, path, target, })
}

///|
pub fn HtmlCollector::embedded_json(self : HtmlCollector) -> String {
  self.resolver.table.html_json(self.nodes[:])
}

///|
pub fn HtmlCollector::sidecar(
  self : HtmlCollector,
  document : Bytes,
) -> @sourcemap.Output {
  self.resolver.table.html_sidecar(self.nodes[:], document)
}
