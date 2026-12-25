<!-- moonhub-migration -->

> This repository is now hosted on [MoonHub](https://moonhub-dev.mooncakes.io/moonbitlang/typst.mbt). Please use MoonHub for development, issues, and merge requests.

# typst.mbt

A port of the [Typst](https://github.com/typst/typst) typesetting engine to
MoonBit. See [PLAN.md](PLAN.md) for scope, architecture and status.

## Layout

| Path | Contents |
| --- | --- |
| `syntax/` | Port of `typst-syntax`: lexer, parser, syntax nodes, spans, `Lines`, paths and file ids (`path.rs`), packages and manifests (`package.rs`) |
| `syntax/ast/` | Typed AST over the syntax tree (`ast.rs`) |
| `unicode/` | Unicode property tables generated from the Rust crates upstream uses |
| `codecs/` | Image codecs upstream gets from crates: PNG decode/encode (`png`, `fdeflate`), JPEG/GIF/WebP headers (`zune-jpeg`, `gif`, `image-webp`), EXIF (`kamadak-exif`), inflate |
| `svg/` | Port of `typst-svg` |
| `oracle/` | Rust crate dumping upstream reference outputs (goldens) |
| `tests/runner/` | Differential runner comparing the port against the goldens |
| `tests/packages/` | Documents that use real packages of the Typst package registry (pinned in `manifest.tsv`), for the `packages` stage |
| `kit/`, `kit/platform/` | Port of `typst-kit` (files, packages, fonts, diagnostics) and OS access for native and wasm |
| `internal/cli/`, `cli/` | Port of `typst-cli`: the `typst` command line |
| `typst_assets/fonts/` | The fonts embedded into the CLI (generated) |
| `doc/fonts/` | IBM Plex Sans, the sans-serif family of the EDSL's worlds (generated the same way; the CLI does not load it) |
| `scripts/` | `upstream.sh` (pinned checkout), `goldens.sh` (regenerate goldens) |

## Command-line interface

`internal/cli/` is a port of `typst-cli` (on `kit/`, a port of
`typst-kit`) that compiles documents from the file system. As of 0.2.0,
`cli` is the only entry point. If you used `cmd`, replace it with `cli`
in `moonx`, `moon run` and `moon build` commands. Arguments are unchanged.

Supported backends are `native` and `wasm` (the wasm build runs in
`moonrun`). `wasm-gc` is no longer supported. Without a checkout, `moonx
moonbitlang/typst/cli -- compile input.typ output.pdf` runs it on wasm from
mooncakes.io:

```sh
moon run cli --target native --release -- compile input.typ output.pdf
moon run cli --target wasm -- compile input.typ 'page-{p}.svg'
moon run cli --target native -- compile --format html --features html in.typ
moon run cli --target native -- eval 'query(heading).len()' --in input.typ
moon run cli --target native -- fonts --variants
moon run cli --target native --release -- watch input.typ output.pdf
```

Supported: `compile`/`c` (PDF, PNG, SVG, PPTX, HTML, bundle; `--root`, `--input`,
`--font-path`, `--ignore-system-fonts`, `--ignore-embedded-fonts`,
`--pages`, `--ppi`, `--pretty`, `--pdf-creator`, `--pdf-standard`, `--pdf-tagged`, `--source-map`,
`--creation-timestamp`/`SOURCE_DATE_EPOCH`, `--features`, `--deps`,
`--diagnostic-format`, `-` for stdin/stdout), `watch`/`w` (native and wasm;
`--no-fullscreen`), `eval`, `query`, `fonts`,
`info`, `init` (templates from local package directories) and the
environment variables of upstream. Packages are served from the package
data (`@local`, …) and cache directories; downloading packages from Typst
Universe, `update`, `completions`, `--open`, `--timings` and the HTTP
server of `watch` for HTML export (pass `--no-serve`) are
not supported; `--jobs` is accepted for compatibility and has no effect
(compilation is single-threaded).

The embedded fonts are those of upstream (Libertinus Serif, New Computer Modern, DejaVu Sans Mono). Font discovery uses `async/fs` on both backends, reading only the relevant tables of large fonts. On wasm, the local time zone is UTC and only text can be written to stdout.

[examples/pptx](examples/pptx) has slide decks that use real packages, to
show what the PPTX export gives PowerPoint.

To set the PDF `/Creator` metadata field, pass `--pdf-creator "My App"` to `compile` or `watch`. Pass `--pdf-creator ""` to omit the field.

For source navigation in a PDF, PPTX or HTML document, pass `--source-map embed` to `compile` or `watch`. Use `--source-map sidecar` to write a separate `<output>.sourcemap.json` instead. Both expose project-relative file names and source digests, not source text. See [document source maps](docs/sourcemap.md) for the wire format, library APIs and viewer queries.

`watch` recompiles when a file that the last compilation read changes (sources, imported and included files, data files, images, package files), is replaced, removed or created, like upstream's, and prints the same status. Like upstream, a recompilation reuses what the previous one computed where its inputs did not change (`docs/incremental-design.md`). It watches files through [`moonbitlang/core/async`](https://github.com/moonbitlang/core/tree/main/async), on the CLI's async event loop, which also runs font discovery.

On macOS a watched file is an open file (kqueue): the native build raises its limit of open files to the hard limit, the wasm build runs with the limit of the shell (`ulimit -n`). On Linux every directory with watched files takes an inotify instance (`fs.inotify.max_user_instances`). The directory of a watched file must be readable. Both backends watch a symbolic link and its target. On Linux, changing where the link points may go unnoticed, and the watcher may continue watching the old target.

## Documents as MoonBit code (experimental)

The `doc` package builds documents with typed MoonBit constructors and
compiles them with the same engine, without Typst markup. The API is
experimental and may change between releases; the design is in
`docs/edsl-design.md`.

```moonbit
fn report() -> @doc.Document {
  @doc.Document([
    @doc.SetPage(paper="a5", margin=@doc.Sides(all=@doc.Cm(1.8))),
    @doc.SetHeading(numbering=@doc.Numbering("1.")),
    @doc.Heading("Build times"),
    (
      $|Running text is a multiline string; inline elements such as
      $|\{@doc.Emph("emphasis")} and \{@doc.Raw("code")} are interpolated.
    )
    |> @doc.Prose,
    @doc.Equation("sum_(k=1)^n k = (n(n+1))/2", block=true),
  ])
}

async fn run() -> Unit raise {
  let world = @system.world(root=".", system_fonts=false, today=(2026, 10, 5))
  let compiled = report().compile_paged(world)
  @system.write("report.pdf", compiled.pdf().unwrap())
}
```

Import `moonbitlang/typst/doc` and `moonbitlang/typst/doc/system` (file
and font access). Plain strings are literal text and are never parsed as
markup; `Markup(..)` and `Equation(..)` are the explicit escape hatches.
Besides Typst's embedded fonts the worlds of the EDSL have a sans-serif
family, IBM Plex Sans (`SetText(font=["IBM Plex Sans"])`).

`compiled.review_html()` writes a self-contained preview page for
reviewing a document: clicking or selecting rendered text shows the MoonBit
call that produced it (file, line, and the source characters for string
literals and `Prose` blocks), a comment can be attached, and the packaged
feedback copied for the author. `Keyed(key, ..)` names the data row of
loop-built content. See `docs/edsl-review.md`.

## Testing

```sh
scripts/upstream.sh            # checkout upstream at UPSTREAM_REV
scripts/goldens.sh             # needs Rust; or `scripts/goldens.sh syntax ast`
moon run tests/runner --target native -- syntax [filter] [-v]
moon run tests/runner --target native -- ast [filter] [-v]
```

The stages (`scripts/ci/stages.tsv` lists them with their case counts, and
`moonx scripts/ci/stages.mbtx` runs them all): `syntax`, `ast`, `reparse`, `eval`,
`realize`, `html`, `bundle`, `paged` (laid-out frames), `svg`, `svg-replay`,
`pdf-semantic`, `pdf-semantic-replay`, `pdftags`, `render`, `font`, `shape`,
`shape-hb`, `break`, `usvg`, `usvg-images`, `resvg`, `wasm-validate`,
`wasm-spec`, `edsl`, `pptx`, `packages` and `recompile`. Most of them run on upstream's own test
suite (some on the suites of the crates upstream uses). `packages` compiles documents that use real packages of the
Typst package registry (touying, cetz, fletcher, codly, glossarium, mitex,
cmarker, templates, ...; see [tests/packages](tests/packages/README.md)) and
compares frames, SVG and diagnostics with upstream:

```sh
scripts/packages.sh            # fetch the pinned packages into .repos/typst-packages
scripts/goldens.sh packages    # needs Rust
moon run tests/runner --target native --release -- packages [filter] [-v]
moon build cli --target native --release
moonx scripts/packages_cli.mbtx  # the same through the two CLIs (needs an upstream `typst`
                                 # in .repos/typst/target/release): stderr, PNG pixels, times
```
