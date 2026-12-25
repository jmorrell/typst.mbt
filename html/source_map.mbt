///|
/// Export an HTML document with an embedded or separate DOM source map.
pub fn html_with_source_map(
  document : HtmlDocument,
  options : HtmlOptions,
  request : @mapping.Request,
) -> @sourcemap.Output raise @library.SourceError {
  let map = @mapping.HtmlCollector::new(request)
  let root = document.root()
  let trace : HtmlTrace = {
    cursor: Some(DomCursor::new(map, root.tag, [])),
    mode: request.mode,
    head_end: None,
  }
  let html = html_impl(Writer::for_document(document, options, trace~), root)
  match request.mode {
    Sidecar => map.sidecar(@utf8.encode(html))
    Embed => {
      guard! trace.head_end is Some(at)
      // JSON in a script is raw text, not entity-decoded HTML. Escaping '<'
      // rules out both script end tags and the tokenizer's escaped states.
      let json = map.embedded_json().replace_all(old="<", new="\\u003c")
      let script = "<script type=\"application/json\" data-typst-sourcemap>\{json}</script>"
      @sourcemap.Output::plain(
        @utf8.encode("\{html[:at]}\{script}\{html[at:]}"),
      )
    }
  }
}

///|
/// Observe the ordinary encoder without changing either the DOM or its output.
priv struct HtmlTrace {
  mut cursor : DomCursor?
  mode : @sourcemap.Mode
  mut head_end : Int32?
}

///|
fn HtmlTrace::enter(
  self : HtmlTrace,
  w : Writer,
  node : HtmlNode,
) -> DomCursor? raise @library.SourceError {
  if self.mode == Embed && self.head_end is None {
    if w.level == 1 && starts_body(node) {
      // A custom root can omit the head tags entirely.
      self.head_end = Some(w.buf.to_string().length())
    } else if node is Element(e) &&
      dom_tag(e.tag) == @library.tag_script &&
      e.attrs
      .pairs()
      .iter()
      .any(p => p.0.resolve().to_lower() == "data-typst-sourcemap") {
      @library.bail_at(
        e.span,
        "cannot embed source map: a script with `data-typst-sourcemap` already exists",
        hints=["use `--source-map sidecar` to write the source map separately"],
      )
    }
  }
  let parent = self.cursor
  self.cursor = parent.bind(p => p.visit(node))
  parent
}

///|
fn HtmlTrace::close(
  self : HtmlTrace,
  w : Writer,
  element : HtmlElement,
) -> Unit {
  if self.mode == Embed &&
    self.head_end is None &&
    (
      w.level == 0 ||
      (w.level == 1 && dom_tag(element.tag) == @library.tag_head)
    ) {
    self.head_end = Some(w.buf.to_string().length())
  }
}

///|
/// HTML tokenization folds ASCII tag names, independently of the spelling
/// preserved by the encoder. Typst tag names contain only ASCII.
fn dom_tag(tag : @library.HtmlTag) -> @library.HtmlTag {
  let name = tag.resolve()
  if name.iter().any(c => c.is_ascii_uppercase()) {
    @library.HtmlTag::constant(name.to_lower())
  } else {
    tag
  }
}

///|
fn starts_body(node : HtmlNode) -> Bool {
  match node {
    Tag(_) => false
    Element(e) => {
      let tag = dom_tag(e.tag)
      tag != @library.tag_head && !tag.is_metadata_content()
    }
    Text(t, _) => !t.trim(chars=" \t\r\n\u{c}").is_empty()
    Frame(_) => true
  }
}

///|
/// The HTML parser merges adjacent text, including indentation inserted by
/// the writer. `index` stays on the pending text node until an element starts.
priv struct DomCursor {
  map : @mapping.HtmlCollector
  tag : @library.HtmlTag
  path : Array[Int32]
  mut index : Int32
  mut offset : Int32
  mut after_cr : Bool
  mut implicit : DomCursor?
}

///|
fn DomCursor::new(
  map : @mapping.HtmlCollector,
  tag : @library.HtmlTag,
  path : Array[Int32],
) -> DomCursor {
  { map, tag, path, index: 0, offset: 0, after_cr: false, implicit: None, }
}

///|
fn DomCursor::next_element(self : DomCursor) -> Array[Int32] {
  if self.offset > 0 {
    self.index += 1
    self.offset = 0
    self.after_cr = false
  }
  let path = [..self.path, self.index]
  self.index += 1
  path
}

///|
/// Indentation advances the same cursor as source text, but has no span.
/// HTML input preprocessing collapses CRLF even across source spans.
fn DomCursor::text(
  self : DomCursor,
  text : String,
  span? : @syntax.Span,
) -> Unit {
  if self.implicit is Some(parent) {
    return parent.text(text, span?)
  }
  guard self.tag != @library.tag_html && !text.is_empty() else { return }
  let start = self.offset
  self.offset += text.length()
  if self.after_cr && text.has_prefix("\n") {
    self.offset -= 1
  }
  if text.contains_char('\r') {
    for i in 1..<text.length() {
      if text[i - 1] == '\r' && text[i] == '\n' {
        self.offset -= 1
      }
    }
  }
  self.after_cr = text.has_suffix("\r")
  if span is Some(span) && start < self.offset {
    self.map.add(
      span,
      [..self.path, self.index],
      target=Text(start, self.offset),
    )
  }
}

///|
fn DomCursor::visit(self : DomCursor, node : HtmlNode) -> DomCursor? {
  if self.tag == @library.tag_html && self.implicit is None {
    // The path root is the body, not the document's metadata. A custom
    // <html> can omit the body start tag.
    guard starts_body(node) else { return None }
    let body = DomCursor::new(self.map, @library.tag_body, [])
    if node is Element(e) && dom_tag(e.tag) == @library.tag_body {
      self.map.add(e.span, [])
      return Some(body)
    }
    self.implicit = Some(body)
  }
  // In particular, Typst emits rows directly under <table> for tables
  // without headers or footers. Browsers group those rows in a tbody.
  if self.tag == @library.tag_table && node is Element(e) {
    let tag = dom_tag(e.tag)
    let group = if tag == @library.tag_tr {
      Some(@library.tag_tbody)
    } else if tag == @library.tag_col {
      Some(@library.tag_colgroup)
    } else {
      None
    }
    if group != self.implicit.map(c => c.tag) {
      self.implicit = group.map(tag => {
        DomCursor::new(self.map, tag, self.next_element())
      })
    }
  }
  let parent = self.implicit.unwrap_or(self)
  match node {
    Tag(_) => None
    Text(_, _) => Some(parent)
    Frame(frame) => {
      parent.map.add(frame.span, parent.next_element())
      None
    }
    Element(e) => {
      let tag = dom_tag(e.tag)
      // A custom <BODY> may be wrapped by a generated <body>. The browser
      // ignores repeated document tags and keeps inserting into the parent.
      if tag == @library.tag_body ||
        tag == @library.tag_html ||
        tag == @library.tag_head {
        return Some(parent)
      }
      let path = parent.next_element()
      parent.map.add(e.span, path)
      // Template children live in a DocumentFragment, not in childNodes.
      if tag == @library.tag_template ||
        tag == @library.tag_noscript ||
        tag.is_raw() {
        None
      } else {
        Some(DomCursor::new(parent.map, tag, path))
      }
    }
  }
}
