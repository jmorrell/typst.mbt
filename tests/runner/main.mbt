// Differential test runner: compares the MoonBit port against reference
// outputs dumped by the Rust oracle (see `scripts/goldens.sh`).
//
// Usage: moon run tests/runner -- <syntax|ast|reparse|eval|html|bundle|realize|paged|svg|svg-replay|pdf-semantic|pdf-semantic-replay|pdf-extract-check|pdftags|pdftags-check|font|break|shape|shape-hb|usvg|usvg-images|resvg|edsl|packages|recompile> [filter] [--verbose]

///|
let suite_dir = ".repos/typst/tests/suite"

///|
let golden_dir = "tests/golden"

///|
/// Whether to print each test's name before running it (to find tests that
/// crash the runner).
let trace_tests : Ref[Bool] = Ref(false)

///|
/// `--check-reads`: every memoized result is computed a second time from
/// scratch, and the world reads its entry keeps must be what that run
/// asked of the world (`@library.set_memo_check`). The entries checked and
/// the cases in which one differed.
let read_check : Ref[Bool] = Ref(false)

///|
let read_check_entries : Ref[Int32] = Ref(0)

///|
let read_check_differ : Ref[Int32] = Ref(0)

///|
let read_check_cases : Ref[Int32] = Ref(0)

///|
/// What the read check found since the last call, for the case `name`:
/// prints the entries that differ (the first few) and returns their
/// number.
fn read_check_drain(name : String) -> Int32 {
  if !read_check.val {
    return 0
  }
  let (entries, failures) = @library.take_memo_check_report()
  read_check_entries.val += entries
  if failures.is_empty() {
    return 0
  }
  read_check_differ.val += failures.length()
  read_check_cases.val += 1
  for i, failure in failures {
    if i == 5 {
      println("READS \{name}: and \{failures.length() - 5} more")
      break
    }
    println("READS \{name}: \{failure}")
  }
  failures.length()
}

///|
async fn main {
  upstream_revision.val = read("UPSTREAM_REV").trim().to_owned()
  font_manifest_sha.val = sha256_hex(
    @utf8.encode(read("tests/golden/fonts.json"))[:],
  )
  let args = @env.args()
  let stage = args.get(1).unwrap_or("syntax")
  let verbose = args.contains("--verbose") || args.contains("-v")
  dump_actual.val = args.contains("--dump")
  trace_tests.val = args.contains("--trace")
  read_check.val = args.contains("--check-reads")
  keep_memo.val = args.contains("--keep-memo")
  @library.set_memo_check(read_check.val)
  for a in args {
    if a.has_prefix("--upstream-pdfs=") {
      upstream_pdf_dir.val = Some(a.unsafe_substring(start=16, end=a.length()))
    }
    if a.has_prefix("--edsl-dump=") {
      edsl_dump_dir.val = Some(a.unsafe_substring(start=12, end=a.length()))
    }
    if a.has_prefix("--save-pdf=") {
      pdf_save_dir.val = Some(a.unsafe_substring(start=11, end=a.length()))
    }
  }
  bundle_stub_binary.val = args.contains("--stub-binary")
  let filter = args[2:].iter().find_first(a => !a.has_prefix("-"))
  match stage {
    "syntax" =>
      run_stage("syntax", (_, tc) => syntax_report(tc.body), filter, verbose)
    "ast" => run_stage("ast", (_, tc) => ast_report(tc.body), filter, verbose)
    "reparse" =>
      run_stage("reparse", (_, tc) => reparse_report(tc.body), filter, verbose)
    "eval" =>
      run_stage("eval", (rel, tc) => eval_report(rel, tc), filter, verbose)
    "realize" =>
      run_stage(
        "realize",
        (rel, tc) => realize_report(rel, tc),
        filter,
        verbose,
      )
    // Like the oracle, only the tests that upstream compiles to a paged
    // document.
    "paged" =>
      run_stage(
        "paged",
        (rel, tc) => paged_report(rel, tc),
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
      )
    "font" => run_font_stage(filter, verbose)
    // Like the oracle, only tests that target HTML.
    "html" =>
      run_stage("html", (rel, tc) => html_report(rel, tc), filter, verbose, select=tc => {
        tc.attrs.split(" ").any(a => a == "html")
      })
    // Like the oracle, only tests that target bundles. `--stub-binary`
    // replaces the PDF and PNG exporters by stubs (see `bundle_stage.mbt`).
    "bundle" =>
      run_stage(
        "bundle",
        (rel, tc) => bundle_report(rel, tc),
        filter,
        verbose,
        select=tc => tc.attrs.split(" ").any(a => a == "bundle"),
        canonicalize=canonicalize_bundle,
      )
    "break" => run_break_stage(filter, verbose)
    // Like `paged`, but rendered to a raster image like the upstream test
    // harness (see `render_stage.mbt`).
    "render" => {
      for a in args {
        if a == "--tsk-log" {
          @skia.trace_hook.val = Some(line => println(line))
        }
        if a.has_prefix("--raw=") {
          render_raw_dir.val = Some(a.to_string()[6:].to_owned())
        }
      }
      run_stage(
        "render",
        render_report,
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
      )
      report_render_refs(verbose)
    }
    // Like `paged`, but exported to SVG and compared after canonically
    // renaming the hash-derived `<defs>` IDs.
    "svg" =>
      run_stage(
        "svg",
        (rel, tc) => svg_report(rel, tc),
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        canonicalize=canonicalize_svg_ids,
      )
    // The SVG export of upstream's laid-out documents (decoded from the
    // `paged` goldens), independently of layout.
    "svg-replay" =>
      run_stage(
        "svg",
        svg_replay_report,
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        canonicalize=canonicalize_svg_ids,
        dump_name="svg-replay",
      )
    // Export to PDF and compare the extracted semantics (see
    // `oracle/src/pdf_semantic.rs`).
    "pdf-semantic" =>
      run_stage(
        "pdf-semantic",
        pdf_semantic_report,
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        canonicalize=canonicalize_internal_errors,
        matches=pdf_semantic_matches,
      )
    // Export upstream's laid-out documents (decoded from the `paged`
    // goldens) to PDF, independently of layout.
    "pdf-semantic-replay" =>
      run_stage(
        "pdf-semantic",
        pdf_replay_report,
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        canonicalize=pdf_replay_canonicalize,
        matches=pdf_semantic_matches,
        dump_name="pdf-semantic-replay",
      )
    // Check the MoonBit extractor against the oracle's on upstream's PDFs
    // (saved by the oracle with `ORACLE_SAVE_PDF=<dir>`; pass the
    // directory as `--upstream-pdfs=<dir>`).
    "pdf-extract-check" =>
      run_stage(
        "pdf-semantic",
        pdf_extract_check_report,
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        dump_name="pdf-extract-check",
      )
    // Export the `pdftags` test cases to PDF and format their tag trees
    // (see `oracle/src/pdftags.rs`).
    "pdftags" =>
      run_stage(
        "pdftags",
        (rel, tc) => pdftags_report(rel, tc),
        filter,
        verbose,
        select=tc => is_pdftags(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        canonicalize=canonicalize_internal_errors,
      )
    // Check the MoonBit tag tree formatter against the oracle's on
    // upstream's PDFs (see `pdf-extract-check`).
    "pdftags-check" =>
      run_stage(
        "pdftags",
        pdftags_check_report,
        filter,
        verbose,
        select=tc => is_pdftags(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        dump_name="pdftags-check",
      )
    "shape" => run_shape_stage(filter, verbose)
    "usvg" => run_usvg_stage(filter, verbose)
    "resvg" => {
      for a in args {
        if a.has_prefix("--raw=") {
          resvg_raw_dir.val = Some(a.to_string()[6:].to_owned())
        }
      }
      run_resvg_stage(filter, verbose)
    }
    // The usvg trees of the SVG images placed by the paged tests; tests
    // without SVG images have no golden entry.
    "usvg-images" =>
      run_stage(
        "usvg-images",
        (rel, tc) => usvg_images_report(rel, tc),
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => {
          text.has_prefix("// SKIP") || !text.to_lower().contains("svg")
        },
        missing="",
      )
    "shape-hb" => run_shape_hb_stage(filter, verbose)
    // wasmparser validation like wasmi's module parser (see
    // `wasm_validate_stage.mbt`).
    "wasm-validate" => run_wasm_validate_stage(filter, verbose)
    // The WebAssembly spec test suite replayed with the wasmi port (see
    // `wasm_spec_stage.mbt`).
    "wasm-spec" => run_wasm_spec_stage(filter, verbose)
    // Documents that use real packages (see `packages_stage.mbt`): frames
    // and SVG like `paged` and `svg`.
    "packages" => run_packages_stage(filter, verbose, args.contains("--times"))
    // Like `paged`, but exported to PPTX, opened again and checked against
    // the frames (see `pptx_stage.mbt`). There are no goldens.
    "pptx" =>
      run_stage(
        "pptx",
        (rel, tc) => pptx_report(rel, tc),
        filter,
        verbose,
        select=tc => is_paged(tc.attrs),
        skip_file=text => text.has_prefix("// SKIP"),
        matches=(_, actual) => actual == "ok\n",
        missing="ok\n",
      )
    // The twins of the EDSL (`doc/twins`) against their Typst sources (see
    // `edsl_stage.mbt`).
    "edsl" => run_edsl_stage(filter, verbose)
    // One world compiled again after every edit of its files, against
    // compilations from scratch (see `recompile_stage.mbt`).
    "recompile" => run_recompile_stage(args, filter, verbose)
    // The upstream suite converted to the EDSL (docs/edsl-convert.md):
    // generate the conversions, and compare them with the Typst path.
    "edsl-convert" => {
      let mut failed : Map[Int32, String] = Map([])
      for a in args {
        if a.has_prefix("--failed=") {
          failed = read_failed(a.unsafe_substring(start=9, end=a.length()))
        }
      }
      run_edsl_convert(
        filter,
        args.contains("--baseline"),
        args.contains("--prose"),
        failed,
      )
    }
    "edsl-suite" => run_edsl_suite(filter, verbose)
    _ => {
      println("unknown stage: \{stage}")
      @env.exit(2)
    }
  }
  if read_check.val {
    read_check_drain("after the stage") |> ignore
    println(
      "read check: \{read_check_entries.val} entries checked, \{read_check_differ.val} differ in \{read_check_cases.val} cases",
    )
  }
}

///|
/// Whether the stages leave what the engine keeps where it is from one
/// case to the next (`--keep-memo`).
let keep_memo : Ref[Bool] = Ref(false)

///|
/// Called before every compilation of a stage that compares with what
/// upstream gives for a compilation from scratch.
///
/// The engine keeps what a compilation computed for the process
/// (`library/memo.mbt`), so a case would find what the cases before it
/// left: `@library.evict(0)` drops everything, and every case is a first
/// compilation, whatever ran before it and whatever the filter is. (The
/// `recompile` stage is the one that tests what is kept, and does not
/// call this.) With `--keep-memo` it is `@library.evict(10)` instead, what
/// a watching compiler calls between two compilations: the cases of a
/// stage then share the stores like the compilations of a host with many
/// worlds, and a result that is taken for a document it is not valid for
/// shows as a case that fails. That run depends on the order of the cases
/// and uses more memory; it is a soak, not a gate.
fn runner_slate() -> Unit {
  @library.evict(if keep_memo.val { 10 } else { 0 })
}

///|
async fn run_stage(
  stage : String,
  report : async (String, TestCase) -> String,
  filter : String?,
  verbose : Bool,
  select~ : (TestCase) -> Bool = _ => true,
  skip_file~ : (String) -> Bool = _ => false,
  canonicalize? : (String) -> String,
  dump_name~ : String = stage,
  matches? : (String, String) -> Bool,
  missing~ : String = "<missing golden>",
) -> Unit {
  let mut passed = 0
  // With `canonicalize`, both sides are compared after canonicalization;
  // byte-identical outputs are counted separately.
  let mut raw_passed = 0
  let mut failed = 0
  let failures = []
  for file in typ_files(suite_dir) {
    let rel = file.unsafe_substring(
      start=suite_dir.length() + 1,
      end=file.length(),
    )
    let golden_path = golden_dir +
      "/\{stage}/" +
      rel.unsafe_substring(start=0, end=rel.length() - 4) +
      ".txt"
    let text = read(file)
    if skip_file(text) {
      continue
    }
    let golden = split_golden(read(golden_path))
    let dump = StringBuilder()
    for tc in split_tests(text) {
      if !select(tc) || (filter is Some(f) && !tc.name.contains(f)) {
        continue
      }
      if trace_tests.val {
        println("TRACE \{rel} :: \{tc.name}")
      }
      runner_slate()
      let actual = report(rel, tc)
      let unrecorded = read_check_drain("\{rel} :: \{tc.name}")
      dump.write_string("=== \{tc.name}\n\{actual}")
      let expected = golden.get(tc.name).unwrap_or(missing)
      if actual == expected {
        raw_passed += 1
      }
      let (expected, actual) = match canonicalize {
        Some(f) => (f(expected), f(actual))
        None => (expected, actual)
      }
      let ok = match matches {
        Some(m) => m(expected, actual)
        None => actual == expected
      }
      if ok && unrecorded == 0 {
        passed += 1
      } else {
        failed += 1
        failures.push((rel, tc.name, expected, actual))
      }
    }
    if dump_actual.val && dump.to_string() != "" {
      let out = "_build/actual/\{dump_name}/" +
        rel.unsafe_substring(start=0, end=rel.length() - 4) +
        ".txt"
      ensure_parent_dir(out)
      @fs.write_text(out, dump.to_string()) catch {
        _ => ()
      }
    }
  }
  for f in failures {
    let (rel, name, expected, actual) = f
    ignore(expected)
    println("FAIL \{rel} :: \{name}")
    if verbose {
      println(first_diff(expected, actual))
    }
  }
  println("\{dump_name}: \{passed} passed, \{failed} failed")
  if canonicalize is Some(_) {
    println(
      "\{dump_name}: \{raw_passed} byte-identical before canonicalization",
    )
  }
}

///|
/// The syntax tree followed by the diagnostics, in the oracle's format.
fn syntax_report(text : String) -> String {
  let source = @syntax.Source::detached(text)
  let root = source.root()
  let buf = StringBuilder()
  buf.write_string(root.debug_tree())
  buf.write_char('\n')
  let (errors, warnings) = root.errors_and_warnings()
  for diag in errors {
    write_diag(buf, source, diag)
  }
  for diag in warnings {
    write_diag(buf, source, diag)
  }
  buf.to_string()
}

///|
fn write_diag(
  buf : StringBuilder,
  source : @syntax.Source,
  diag : @syntax.SyntaxDiagnostic,
) -> Unit {
  let kind = if diag.is_error { "error" } else { "warning" }
  buf.write_string(
    "\{kind} \{range_of(source, diag.span)} \{@unicode.rust_debug_str(diag.message)}\n",
  )
  for hint in diag.hints {
    buf.write_string(
      "  hint \{range_of(source, hint.span)} \{@unicode.rust_debug_str(hint.v)}\n",
    )
  }
}

///|
fn range_of(source : @syntax.Source, span : @syntax.DiagSpan) -> String {
  match span.get() {
    Detached => "-"
    Number(num~, sub_range~, ..) =>
      match source.range(num, sub_range) {
        Some((s, e)) => "\{s}..\{e}"
        None => "?"
      }
    Range(start~, end~, ..) => "\{start}..\{end}"
  }
}

///|
/// Split a golden file into per-test sections.
fn split_golden(text : String) -> Map[String, String] {
  let out = Map([])
  let mut name : String? = None
  let buf = StringBuilder()
  for line in text.split("\n") {
    if line.has_prefix("=== ") {
      if name is Some(n) {
        out[n] = buf.to_string()
      }
      buf.reset()
      name = Some(line.to_owned().unsafe_substring(start=4, end=line.length()))
    } else {
      buf.write_string(line.to_owned())
      buf.write_char('\n')
    }
  }
  if name is Some(n) {
    // The file ends with a newline, so the last split piece is empty.
    let s = buf.to_string()
    out[n] = s.unsafe_substring(start=0, end=s.length() - 1)
  }
  out
}

///|
fn first_diff(expected : String, actual : String) -> String {
  let e = expected.split("\n").map(s => s.to_owned()).collect()
  let a = actual.split("\n").map(s => s.to_owned()).collect()
  let n = if e.length() < a.length() { e.length() } else { a.length() }
  for i in 0..<n {
    if e[i] != a[i] {
      let lo = if i > 3 { i - 3 } else { 0 }
      let buf = StringBuilder()
      for j in lo..<i {
        buf.write_string("    \{e[j]}\n")
      }
      buf.write_string("  - \{e[i]}\n  + \{a[i]}")
      return buf.to_string()
    }
  }
  "  (length differs: expected \{e.length()} lines, got \{a.length()})"
}

///|
async fn read(path : String) -> String {
  @utf8.decode_lossy(@fs.read_binary(path)) catch {
    _ => ""
  }
}

///|
/// All `.typ` files below `dir`, sorted.
async fn typ_files(dir : String) -> Array[String] {
  let out = []
  async fn walk(dir : String) {
    let entries = @fs.readdir(dir) catch { _ => [] }
    entries.sort()
    for entry in entries {
      let path = dir + "/" + entry
      let is_dir = (@fs.kind(path) == @fs.Directory) catch { _ => false }
      if is_dir {
        walk(path)
      } else if path.has_suffix(".typ") {
        out.push(path)
      }
    }
  }

  walk(dir)
  out.sort()
  out
}

///|
let dump_actual : Ref[Bool] = Ref(false)

///|
async fn ensure_parent_dir(path : String) -> Unit {
  let parts = path.split("/").map(p => p.to_owned()).collect()
  let mut dir = ""
  for i in 0..<(parts.length() - 1) {
    dir = if dir.is_empty() { parts[i] } else { dir + "/" + parts[i] }
    if !@fs.exists(dir) {
      @fs.mkdir(dir) catch {
        _ => ()
      }
    }
  }
}
