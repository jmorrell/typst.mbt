# PDF and PPTX source maps

Use the same project root as the application that will resolve the paths.
Without `--root` the CLI normally uses the input file's parent directory.

```sh
moon run cmd --target native -- compile --root . --source-map embed docs/main.typ report.pdf
moon run cmd --target native -- watch --root . --source-map sidecar slides/main.typ slides.pptx
```

Maps are opt-in. An embedded map travels with the document. A sidecar leaves
its bytes unchanged and is named by appending `.sourcemap.json` to the output
path, including the extension. Use it for PDF profiles that forbid JSON
attachments. Both formats reveal file names, content hashes and offsets, but
neither stores source text or compiler-local identifiers.

In sidecar mode the CLI checks the document, map and any `--deps` file against
one another and the inputs on every compilation. Use distinct regular files,
not symbolic links. Each file is published separately by renaming a temporary
file in the same directory (mode `0600` on POSIX, including replacements).
Existing outputs assume one writer. An interrupted
update can leave an older sidecar; always check the document digest.

## Finding and reading a map

- PDF: look up `typst.sourcemap.json` in the embedded files (PDF.js
  `getAttachments()`), MIME type `application/json`.
- PPTX: follow the internal `https://typst.app/relationships/sourcemap`
  relationship from `/ppt/presentation.xml` to `/ppt/typst.sourcemap.json`,
  content type `application/vnd.typst.sourcemap+json`.
- Sidecar: verify `output_sha256` against the complete PDF or PPTX bytes.
  Embedded maps omit this field to avoid a circular digest.

The wire format is UTF-8 JSON. Example of an embedded map for a file
`main.typ` containing just the three bytes `abc`:

```json
{
  "version": 1,
  "files": [{"path": "main.typ", "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"}],
  "sources": [{"file": 0, "start": 0, "end": 3}],
  "pages": [{"width": 200, "height": 120, "regions": [
    {"source": 0, "x": 10, "y": 10, "width": 16, "height": 12}
  ]}]
}
```

All indices are zero-based. Paths use `/`. Hashes are lowercase SHA-256 hex.
`[start, end)` counts UTF-8 bytes in the original file, including any BOM
and original line endings. A source can have several regions on several pages.
For literal Typst text, a wrapped run can reference just its part of the
source span when the glyph offsets and bytes match the source. Generated or
rewritten text can still reference the whole span.

Pages are in output order; regions are in drawing order. Coordinates are in
points from the top left, right and down. PDF includes bleed. A merged slide
uses its final build, scaled and centered in the deck. PPTX uses the planned
placements of shapes, cropped pictures and tables. Partially clipped text is
kept whole as in the exported slide. Text boxes approximate the original runs,
not PowerPoint's subsequent reflow. Only files and ranges referenced by an
output region are serialized.

A region without `trapezoids` is a rectangle. Otherwise its rectangle is the
bounding box of the **union** of its trapezoids, not the hit area. Each entry
is `[top, bottom, leftTop, rightTop, leftBottom, rightBottom]` in page points.
Interpolate both edges linearly from top to bottom. Top and left are inclusive,
bottom and right exclusive. A stroke can surround a hole, and the fill and
stroke can refer to different sources. Curves are flattened at export time;
text and images use run and placement regions, not a per-pixel mask.
PDF skips fully transparent bitmaps. A tiling with visible cell content maps
as a single paint on its host, not a separate source per repeated tile.

The `moonbitlang/typst/sourcemap` package has no compiler dependency. Call
`@sourcemap.decode(bytes)` for an attachment or
`@sourcemap.decode(bytes, document=output_bytes)` for a sidecar. Ignore a
missing map or a `None` result. Keep the decoded map for that document:

- `map.point(page, x, y)` returns all hits, frontmost first.
- `map.rectangle(page, x, y, width, height)` returns overlapping regions in drawing order.
- `map.reverse(path, start, end~)` returns `(page, region)` pairs for a source
  selection. Omit `end` for a cursor.

For a hit `r`, use `s = map.sources[r.source]` and `file = map.files[s.file]`.
Treat every map as untrusted. Resolve `file.path` only inside the authorized
workspace, including after following links. Check `file.matches(bytes)` and
that the range is in bounds and on UTF-8 boundaries before using it. A hash
checks freshness, not authorship or permission to open a file.

## Library export

With `moonbitlang/typst/sourcemap/export` imported as `@mapping`, pass the
compilation world to `@mapping.Request::new(world, Embed)` or use `Sidecar`.
Call `@pdf.pdf_with_source_map(document, options, request)` or
`@pptx.pptx_with_source_map(document, options, request)` while the same
source snapshots are available. The successful result has `document : Bytes`
and `sidecar : Bytes?`. Package files and `FileId::unique` inputs such as
stdin are omitted. For virtual inputs with ordinary interned paths, pass
`is_virtual` to the request so unresolved origins do not fall back to disk.

For a MoonBit EDSL `CompileReport`, supply the sources used to build the
program. For example, with a snapshot table keyed by compiler file and module:

```moonbit
let output = report.pdf_with_source_map(Embed, sources=(file, module_name) => {
  snapshots.get((file, module_name)) // (project_relative_path, source_text)?
}).unwrap()
```

`report.pptx_with_source_map` takes the same callback. Return `None` to skip
an origin. Locations refer to the argument or constructor call, not offsets
inside a decoded string literal or a generated markup snippet.
