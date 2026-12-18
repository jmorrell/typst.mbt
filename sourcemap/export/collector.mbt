///|
/// A resolved EDSL origin. `path` is relative to the project root; offsets
/// refer to the UTF-8 encoding of the supplied source snapshot.
pub(all) struct Origin {
  path : String
  text : String
  start : Int32
  end : Int32
}

///|
/// The world must still describe the compilation that produced the pages.
/// The optional resolver takes precedence over world files for EDSL spans.
pub struct Request {
  priv world : &@library.World
  mode : @sourcemap.Mode
  priv origin : ((@syntax.Span) -> Origin?)?
  priv is_virtual : (@syntax.FileId) -> Bool
}

///|
pub fn Request::new(
  world : &@library.World,
  mode : @sourcemap.Mode,
  origin? : (@syntax.Span) -> Origin?,
  is_virtual~ : (@syntax.FileId) -> Bool = _ => false,
) -> Request {
  { world, mode, origin, is_virtual, }
}

///|
/// A collector belongs to one export, not to the request or the document:
/// two exports can select different pages and apply different transforms.
pub struct Collector {
  priv request : Request
  priv builder : @sourcemap.Builder
  priv spans : Map[@syntax.Span, Int32?]
  priv files : Map[@syntax.FileId, ProjectFile?]
  priv origins : Map[String, (String, Int32?)]
}

///|
pub fn Collector::new(request : Request) -> Collector {
  {
    request,
    builder: @sourcemap.Builder::new(),
    spans: {},
    files: {},
    origins: {},
  }
}

///|
pub fn Collector::embedded(self : Collector) -> Bytes? {
  match self.request.mode {
    Embed => Some(self.builder.encode())
    Sidecar => None
  }
}

///|
pub fn Collector::finish(self : Collector, bytes : Bytes) -> @sourcemap.Output {
  match self.request.mode {
    Embed => @sourcemap.Output::plain(bytes)
    Sidecar => self.builder.sidecar(bytes)
  }
}
