// Links (plan §3.4): text in a link gets a hyperlink on its runs, and a
// shape or picture in one a click action, as PowerPoint links them.

///|
/// Where a link goes.
#derive(Eq)
priv enum LinkPlan {
  /// A web address, or any other URL.
  UrlLink(String)
  /// A page, by its index in the document: the link goes to the slide
  /// that shows it, which `emit` knows once subslides are merged.
  PageLink(Int32)
}

///|
/// What links point to, for a document whose pages are the deck's slides,
/// seen from one of them.
priv struct Links {
  /// Where an element is in the document.
  position : (@library.Location) -> @library.PagedPosition?
  pages : Int32
  /// The page the links are on.
  here : Int32
}

///|
fn Links::new(document : @layout.PagedDocument) -> Links {
  let introspector = document.paged_introspector()
  {
    position: loc => introspector.position(loc),
    pages: document.pages().length(),
    here: -1,
  }
}

///|
/// The links as seen from a page, by its index.
fn Links::on(self : Links, page : Int32) -> Links {
  { ..self, here: page, }
}

///|
/// The index of a page, numbered from 1; `None` for a page that is not in
/// the document.
fn Links::page(self : Links, page : Int64) -> Int32? {
  if page >= 1L && page <= self.pages.to_int64() {
    Some(page.to_int() - 1)
  } else {
    None
  }
}

///|
/// The innermost link of what is in `block`, given `outer`, the link
/// around it.
fn Links::within(self : Links, block : Block, outer : LinkPlan?) -> LinkPlan? {
  match block.kind {
    Inline(Link) =>
      match self.target(block) {
        Some(link) => Some(link)
        None => outer
      }
    _ => outer
  }
}

///|
/// Where a link block goes: layout marks each frame of the link's content
/// with its destination. A link inside it marks its own frames, and the
/// marks of a link's frames can come before those of the outer link's, so
/// they are not looked at.
fn Links::target(self : Links, block : Block) -> LinkPlan? {
  fn find(block : Block) -> @library.Destination? {
    for child in block.children {
      match child {
        Leaf({ item: Link(dest, _), .. }) => return Some(dest)
        Leaf(_) | Sub({ kind: Inline(Link), .. }) => ()
        Sub(sub) => if find(sub) is Some(dest) { return Some(dest) }
      }
    }
    None
  }

  find(block).bind(dest => self.resolve(dest))
}

///|
/// A URL with the characters a URI cannot hold percent-encoded, as UTF-8:
/// spaces, non-ASCII letters and the like, which Typst allows in a link and
/// a relationship's target does not. A `%` is kept: the URL may be encoded
/// already.
fn uri_escaped(url : String) -> String {
  fn safe(c : Char) -> Bool {
    c is ('!'..<='~') &&
    !(c is ('"' | '<' | '>' | '\\' | '^' | '`' | '{' | '|' | '}'))
  }

  if url.all(safe) {
    return url
  }
  let hex = b"0123456789ABCDEF"
  let out = StringBuilder()
  for byte in @utf8.encode(url) {
    if safe(byte.to_char()) {
      out.write_char(byte.to_char())
    } else {
      let n = byte.to_int()
      out.write_char('%')
      out.write_char(hex[n >> 4].to_char())
      out.write_char(hex[n & 15].to_char())
    }
  }
  out.to_string()
}

///|
/// The text of a box without its link, and the link, when all its text is
/// one link: a button, a caption or a line that is a link is then clicked
/// as a whole, as a person links a shape in PowerPoint, and its text keeps
/// its colour (PowerPoint draws linked text in the theme's hyperlink
/// colour). `None` when some text is not in that link.
fn TextBoxPlan::lift_link(self : TextBoxPlan) -> (TextBoxPlan, LinkPlan)? {
  let mut link = None
  for par in self.paragraphs {
    for piece in par.pieces {
      let style = match piece {
        Run(text, style) if !is_blank(text) => style
        Math(_, style) => style
        _ => continue
      }
      match (style.link, link) {
        (None, _) => return None
        (Some(l), None) => link = Some(l)
        (Some(l), Some(first)) => if l != first { return None }
      }
    }
  }
  guard link is Some(link) else { return None }
  let unlinked = (style : RunStyle) => { ..style, link: None, }
  let paragraphs = self.paragraphs.map(par => {
    ..par,
    pieces: par.pieces.map(piece => {
      match piece {
        Run(text, style) => Run(text, unlinked(style))
        LineBreak(style) => LineBreak(unlinked(style))
        Math(equation, style) => Math(equation, unlinked(style))
      }
    }),
  })
  Some(({ ..self, paragraphs, }, link))
}

///|
fn is_blank(text : String) -> Bool {
  // The marks around text read in another direction (`close_mark`) show
  // nothing either.
  text.iter().all(c => c.is_whitespace() || c is ('\u{200E}' | '\u{200F}'))
}

///|
/// The page or URL of a destination; `None` for a position on no page,
/// and for the page the link is on: a jump there goes nowhere, and a
/// footnote's marker and its entry, a reference to a figure beside it or an
/// outline on its own slide would only look like links. Dropping it here
/// lets an outer link hold (`within`), and keeps a subslide's footnote
/// alike on each page. A link to another page that the same slide shows,
/// once subslides are merged, is dropped when the deck is written
/// (`Writer::slide`).
fn Links::resolve(self : Links, dest : @library.Destination) -> LinkPlan? {
  let page = match dest {
    Url(url) => return Some(UrlLink(uri_escaped(url.0)))
    Position(position) => Some(position.page.get())
    Location(loc) => (self.position)(loc).map(p => p.page.get())
  }
  match page.bind(page => self.page(page)) {
    Some(page) if page != self.here => Some(PageLink(page))
    _ => None
  }
}
