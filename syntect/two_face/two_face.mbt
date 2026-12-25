// Port of `two-face` 0.4.5's `syntax` module: the extra syntax definitions
// (on top of syntect's defaults) used by Typst's raw blocks.
//
// The syntax set is generated from the crate's packed dump by
// `oracle/src/bin/gen_syntect.rs` into `syntaxes_gen.mbt`.

///|
let extra_no_newlines_cell : Ref[@syntect.SyntaxSet?] = Ref(None)

///|
fn read_u32_le(b : Bytes, off : Int32) -> Int32 {
  b[off].to_int() |
  (b[off + 1].to_int() << 8) |
  (b[off + 2].to_int() << 16) |
  (b[off + 3].to_int() << 24)
}

///|
fn inflate_utf8(comp : Bytes) -> String {
  let raw = @flate.inflate_exact(comp[:]) catch {
    e => abort("syntect data inflate failed: \{e}")
  }
  @utf8.decode(raw[:]) catch {
    _ => abort("syntect data utf8 decode failed")
  }
}

///|
fn unpack_context(idx : Int32) -> String {
  let chunk = idx / SYNTAX_CTX_CHUNK_SIZE
  let slot = idx % SYNTAX_CTX_CHUNK_SIZE
  let raw = @flate.inflate_exact(syntax_context_chunk_compressed(chunk)[:]) catch {
    e => abort("syntect context inflate failed: \{e}")
  }
  let n = read_u32_le(raw, 0)
  let mut off = 4 + 4 * n
  for i in 0..<slot {
    off += read_u32_le(raw, 4 + 4 * i)
  }
  let len = read_u32_le(raw, 4 + 4 * slot)
  @utf8.decode(raw.exact_view(start=off, end=off + len)) catch {
    _ => abort("syntect context utf8 decode failed")
  }
}

///|
/// Akin to `SyntaxSet::load_defaults_nonewlines()`, but with extra syntax
/// definitions (the `fancy-regex` flavour of the dump).
///
/// The set is decoded once and shared; the contexts of each syntax are
/// decoded on first use.
pub fn extra_no_newlines() -> @syntect.SyntaxSet {
  match extra_no_newlines_cell.val {
    Some(set) => set
    None => {
      let header = inflate_utf8(syntax_header_compressed())
      let set = @syntect.SyntaxSet::from_compact(header, unpack_context)
      extra_no_newlines_cell.val = Some(set)
      set
    }
  }
}
