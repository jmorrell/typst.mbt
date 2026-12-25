///|
test "HTML maps follow the parsed DOM, not the serialized bytes" {
  let world : DummyWorld = { library: test_library, }
  let file = @library.World::main(world)
  let a = @syntax.Span::from_range(file, 0, 5)
  let b = @syntax.Span::from_range(file, 5, 6)
  fn origin(span : @syntax.Span) -> @mapping.Origin? {
    let (start, end) = if span == a { (0, 5) } else { (5, 6) }
    Some({ path: "a</script>.typ", text: "😀&x", start, end, })
  }
  fn el(tag : @library.HtmlTag, children : Array[HtmlNode]) -> HtmlNode {
    Element(HtmlElement::new(tag).with_children(children))
  }
  let body = el(@library.tag_body, [
    el(@library.tag_p, [Text("😀&", a), Text("x", b)]),
    el(@library.tag_table, [
      el(@library.tag_tr, [el(@library.tag_td, [Text("rewritten", b)])]),
    ]),
    el(@library.HtmlTag::constant("BODY"), [
      el(@library.HtmlTag::constant("TABLE"), [
        el(@library.tag_tr, [el(@library.tag_td, [Text("x", a)])]),
      ]),
    ]),
  ])
  let doc = HtmlDocument::new(
    {
      nodes: [
        el(@library.tag_html, [
          el(@library.tag_head, []),
          body,
          el(@library.tag_p, [Text("tail", a)]),
        ]),
      ],
      root_index: 0,
    },
    @library.DocumentInfo::new(),
    @library.DocumentFormatOptions::new(),
  )
  let options : HtmlOptions = { format: { pretty: Some(true), }, }
  let plain = html(doc, options)
  let output = html_with_source_map(
    doc,
    options,
    @mapping.Request::new(world, Sidecar, origin~),
  )
  assert_true(output.document == @utf8.encode(plain))
  let map = @sourcemap.decode_html(
    output.sidecar.unwrap(),
    document=output.document,
  ).unwrap()
  assert_eq(map.lookup([1, 0], offset=2).unwrap().source, 0)
  assert_eq(map.lookup([1, 0], offset=3).unwrap().source, 1)
  // A newline precedes the implicit tbody, not its first row.
  let cell = map.lookup([3, 1, 0, 1, 0], offset=8).unwrap()
  assert_eq(map.sources[cell.source].start, 5)
  // The repeated BODY is ignored, but TABLE still gains an implicit tbody.
  assert_eq(map.lookup([5, 0, 0, 0, 0], offset=0).unwrap().source, 0)
  // Content after </body> continues in the same body, past its trailing whitespace.
  assert_eq(map.lookup([7, 0], offset=0).unwrap().source, 0)
  assert_eq(map.reverse("a</script>.typ", 5).length(), 2)
  let embedded = html_with_source_map(
    doc,
    options,
    @mapping.Request::new(world, Embed, origin~),
  )
  assert_true(embedded.sidecar is None)
  let marker = "<head><script type=\"application/json\" data-typst-sourcemap>"
  let (_, rest) = @utf8.decode(embedded.document).split_once(marker).unwrap()
  let (data, tail) = rest.split_once("</script>").unwrap()
  assert_true(tail.has_prefix("</head>"))
  assert_false(data.contains_char('<'))
  let embedded_map = @sourcemap.decode_html(@utf8.encode(data)).unwrap()
  assert_eq(embedded_map.files[0].path, "a</script>.typ")
  assert_eq(embedded_map.nodes.length(), map.nodes.length())
}
