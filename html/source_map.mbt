///|
/// Export an HTML document with an embedded or separate DOM source map.
pub fn html_with_source_map(
  document : HtmlDocument,
  options : HtmlOptions,
  request : @mapping.Request,
) -> @sourcemap.Output raise @library.SourceError {
  let map = @mapping.HtmlCollector::new(request)
  let bytes = @utf8.encode(encode_html_document(document, options, Some(map)))
  match request.mode {
    Embed => @sourcemap.Output::plain(bytes)
    Sidecar => map.sidecar(bytes)
  }
}

///|
priv enum MapSlot {
  Disabled
  Pending(@mapping.HtmlCollector)
  Reserved(@mapping.HtmlCollector, StringBuilder)
}

///|
fn Writer::reserve_map(self : Writer, map : @mapping.HtmlCollector) -> Unit {
  self.slot = Reserved(map, self.buf)
  self.buf = StringBuilder()
}

///|
fn embed_html_map(
  prefix : StringBuilder,
  map : @mapping.HtmlCollector,
  suffix : StringBuilder,
) -> String {
  // JSON in a script is raw text, not entity-decoded HTML. Escaping every
  // '<' also rules out script end tags and the tokenizer's escaped states.
  prefix.write_string("<script type=\"application/json\" data-typst-sourcemap>")
  prefix.write_string(
    @utf8.decode_lossy(map.embedded()).replace_all(old="<", new="\\u003c"),
  )
  prefix.write_string("</script>")
  prefix.write_string(suffix.to_string())
  prefix.to_string()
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
fn DomCursor::indent(self : DomCursor, level : Int32) -> Unit {
  let parent = self.implicit.unwrap_or(self)
  if parent.tag != @library.tag_html {
    parent.offset += 2 * level + (if parent.after_cr { 0 } else { 1 })
    parent.after_cr = false
  }
}

///|
fn DomCursor::text(
  self : DomCursor,
  text : String,
  span : @syntax.Span,
) -> Unit {
  guard !text.is_empty() else { return }
  // HTML input preprocessing collapses CRLF even across source spans.
  // Entity escaping, on the other hand, does not change DOM lengths.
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
  if start < self.offset {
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
    Text(t, span) => {
      parent.text(t, span)
      None
    }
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
