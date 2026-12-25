///|
test "merged DOM text uses UTF-16; reverse keeps whole UTF-8 source spans" {
  let builder = @sourcemap.SourceTable::new()
  let hidden = builder.file("hidden.typ", b"x").unwrap()
  let unused = builder.source(hidden, 0, 1).unwrap()
  let bytes = @utf8.encode("🙂a")
  let file = builder.file("main.typ", bytes).unwrap()
  let first = builder.source(file, 0, 4).unwrap()
  let second = builder.source(file, 4, 5).unwrap()
  let whole = builder.source(file, 0, 5).unwrap()
  let paged = builder.paged()
  paged.page(20, 20).add(second, 1, 1, 2, 2)
  let nodes : Array[@sourcemap.HtmlNode] = [
    { source: unused, path: [-1], target: Element, },
    { source: whole, path: [1], target: Element, },
    { source: first, path: [1, 0], target: Text(2, 4), },
    { source: second, path: [1, 0], target: Text(4, 5), },
    { source: first, path: [2], target: Text(0, 1), },
  ]
  let data = @utf8.encode(builder.html_json(nodes[:]))
  let map = @sourcemap.decode_html(data).unwrap()
  assert_eq(map.files.length(), 1)
  assert_true(map.files[0].matches(bytes))
  assert_eq(map.sources.map(s => (s.file, s.start, s.end)), [
    (0, 0, 5),
    (0, 0, 4),
    (0, 4, 5),
  ])
  assert_eq(map.lookup([1, 0], offset=3).unwrap().source, 1)
  assert_eq(map.lookup([1, 0], offset=4).unwrap().source, 2)
  assert_eq(map.lookup([1, 0], offset=1).unwrap().source, 0)
  assert_eq(map.lookup([1, 3, 0]).unwrap().source, 0)
  assert_true(map.lookup([2], offset=1) is None)
  assert_eq(map.reverse("main.typ", 0, end=4).map(n => n.source), [0, 1, 1])
  assert_eq(map.reverse("main.typ", 4).map(n => n.source), [0, 2])
  assert_true(map.reverse("main.typ", 4, end=4).is_empty())
  assert_true(@sourcemap.decode(data) is None)
  let page_map = @sourcemap.decode(paged.encode()).unwrap()
  assert_eq(page_map.sources.map(s => (s.file, s.start, s.end)), [(0, 4, 5)])
  assert_eq(page_map.reverse("main.typ", 4)[0].1.source, 0)
}

///|
test "HTML sidecars require the original document and do not share page payloads" {
  let builder = @sourcemap.SourceTable::new()
  let document = b"<body></body>"
  let sidecar = builder.html_sidecar([], document).sidecar.unwrap()
  assert_true(@sourcemap.decode_html(sidecar, document~) is Some(_))
  assert_true(@sourcemap.decode_html(sidecar, document=b"stale") is None)
  assert_true(@sourcemap.decode_html(sidecar) is None)
  assert_true(
    @sourcemap.decode_html(@utf8.encode(builder.html_json([])), document~)
    is None,
  )
  assert_true(@sourcemap.decode_html(builder.paged().encode()) is None)
}

///|
test "reject ambiguous or malformed DOM locations" {
  let invalid : Array[Json] = [
    { "source": 1, "path": [0] },
    { "source": 0, "path": [-1] },
    { "source": 0, "path": [0], "start": 1 },
    { "source": 0, "path": [0], "start": 1, "end": 1 },
    { "source": 0, "path": [1, 0] },
    { "source": 0, "path": [1], "start": 1, "end": 3 },
  ]
  for node in invalid {
    let data : Json = {
      "version": 1,
      "files": [
        {
          "path": "main.typ",
          "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        },
      ],
      "sources": [{ "file": 0, "start": 0, "end": 3 }],
      "nodes": [{ "source": 0, "path": [1], "start": 0, "end": 2 }, node],
    }
    assert_true(@sourcemap.decode_html(@utf8.encode(data.stringify())) is None)
  }
}
