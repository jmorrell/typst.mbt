// The `pdf-semantic-replay` stage: tests the PDF exporter independently of
// layout. Like `svg-replay`, it decodes upstream's laid-out document from
// the `paged` goldens, exports it to PDF and compares the result with the
// `pdf-semantic` goldens.
//
// The decoded document has no document info and no introspection data
// (headings, element positions; a link to a location goes to the first
// page), and of the format options only `pdf.pages` is decoded (it selects
// the exported pages). So only the page content is compared (see
// [pdf_replay_canonicalize]): pages, text, paths, images, shadings and
// annotation rectangles with their URI targets. Documents with export errors
// upstream (which depend on the PDF standard and tagging options) are
// skipped.

///|
/// Decode a document from its `typst-frame-v1` records and export it.
async fn pdf_replay_report(rel : String, tc : TestCase) -> String {
  let golden = paged_golden(rel).get(tc.name).unwrap_or("")
  let records = []
  for line in golden.split("\n") {
    if line.is_empty() {
      continue
    }
    let json = @json.parse(line.to_owned()) catch {
      _ => return "<unsupported: malformed frame record>\n"
    }
    guard json is Array(fields) && fields.length() > 0 else {
      return "<unsupported: malformed frame record>\n"
    }
    records.push(fields)
  }
  ignore(load_image_assets())
  let decoder = FrameDecoder::new(rel, tc, svg_fonts=true)
  for rec in records {
    if rec[0] is String("diagnostics") && rec[1] is String("err") {
      return "<error>\n"
    }
  }
  if records.is_empty() {
    return "<unsupported: missing paged golden>\n"
  }
  let doc = decoder.document(records) catch {
    Unsupported(msg) => return "<unsupported: \{msg}>\n"
  }
  // Export errors depend on the PDF standard and tagging options, which the
  // decoded document lacks.
  if pdf_semantic_golden(rel)
    .get(tc.name)
    .unwrap_or("")
    .has_prefix("export-error") {
    return "export-error\n"
  }
  doc.info_mut().title = Some(tc.name)
  let pages = decode_pdf_pages(records) catch {
    Unsupported(msg) => return "<unsupported: \{msg}>\n"
  }
  // The decoded frames have no introspection tags, so the logical tree
  // can't be built; export untagged.
  let warned = make_live(doc, untagged=true, pages~)
  match warned.output {
    Err(_) => "export-error\n"
    Ok(bytes) => {
      if pdf_save_dir.val is Some(dir) {
        let path = "\{dir}/\{rel.unsafe_substring(start=0, end=rel.length() - 4)}/\{tc.name}.pdf"
        ensure_parent_dir(path)
        @fs.write_binary(path, bytes) catch {
          _ => ()
        }
      }
      pdf_extract(bytes)
    }
  }
}

///|
/// Keep the page content lines of a dump (see the module docs).
fn pdf_replay_canonicalize(dump : String) -> String {
  if dump.has_prefix("<") {
    return dump
  }
  let out = StringBuilder()
  let mut export_error = false
  for line in dump.split("\n") {
    let line = line.to_owned()
    if line == "export-error" {
      export_error = true
    }
    if line.has_prefix("page ") ||
      line.has_prefix("  text ") ||
      line.has_prefix("  path ") ||
      line.has_prefix("  image ") ||
      line.has_prefix("  shading ") {
      out.write_string(line)
      out.write_char('\n')
    } else if line.has_prefix("  annot ") {
      // Keep the subtype, rectangle and URI targets.
      let line = match line.find(" contents ") {
        Some(i) => line.unsafe_substring(start=0, end=i)
        None => line
      }
      match line.find("] ") {
        Some(i) => {
          let head = line.unsafe_substring(start=0, end=i + 1)
          let target = line.unsafe_substring(start=i + 2, end=line.length())
          out.write_string(head)
          if target.has_prefix("uri ") {
            out.write_string(" \{target}")
          }
          out.write_char('\n')
        }
        None => {
          out.write_string(line)
          out.write_char('\n')
        }
      }
    }
  }
  if export_error {
    "<skipped: export error>\n"
  } else {
    out.to_string()
  }
}

///|
/// The `pdf.pages` format option of the `document` record: `None` for all
/// pages. The option is recorded as the repr of its value, an array of
/// `(from: n, to: n)` dictionaries whose bounds may be `none`.
fn decode_pdf_pages(
  records : Array[Array[Json]],
) -> @library.PageRanges? raise Unsupported {
  for rec in records {
    guard rec[0] is String("document") && rec[2] is Array(formats) else {
      continue
    }
    for format in formats {
      guard format is Array([String("pdf"), Array(fields)]) else { continue }
      for field in fields {
        guard field is Array([String("pages"), String(repr), ..]) else {
          continue
        }
        return parse_page_ranges(repr)
      }
    }
  }
  None
}

///|
fn parse_page_ranges(repr : String) -> @library.PageRanges? raise Unsupported {
  let s = String::from_iter(repr.iter().filter(c => !c.is_whitespace()))
  if s == "none" {
    return None
  }
  // `Array::repr` elides the items after the 40th.
  guard s.has_prefix("(") && s.has_suffix(")") && !s.contains("..") else {
    raise Unsupported("page range \{repr}")
  }
  let bound = (v : StringView) => {
    if v == "none" {
      return None
    }
    let n = @string.parse_int(v) catch {
      _ => raise Unsupported("page range \{repr}")
    }
    Some(n)
  }
  let ranges = []
  let mut rest = s[1:s.length() - 1]
  while rest.find("(from:") is Some(i) {
    guard rest[:i] is ("" | ",") else {
      raise Unsupported("page range \{repr}")
    }
    let tail = rest[i + 6:]
    guard tail.find(")") is Some(j) else {
      raise Unsupported("page range \{repr}")
    }
    guard tail[:j].split(",to:").to_array() is [from, to] else {
      raise Unsupported("page range \{repr}")
    }
    let range : @library.PageRange = { start: bound(from), end: bound(to), }
    ranges.push(range)
    rest = tail[j + 1:]
  }
  guard rest.iter().all(c => c == ',') else {
    raise Unsupported("page range \{repr}")
  }
  Some(@library.PageRanges(ranges))
}
