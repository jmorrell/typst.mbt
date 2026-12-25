// Port of `hayagriva/src/csl/archive.rs` (the handwritten parts; the style
// list and the embedded data are generated into `archive_gen.mbt` by
// `oracle/src/bin/gen_csl_archive.rs`).

///|
fn read_u32_le(b : Bytes, off : Int32) -> Int32 {
  b[off].to_int() |
  (b[off + 1].to_int() << 8) |
  (b[off + 2].to_int() << 16) |
  (b[off + 3].to_int() << 24)
}

///|
fn unpack_style_xml(style : ArchivedStyle) -> String {
  let idx = style.index()
  let chunk = idx / STYLE_CHUNK_SIZE
  let slot = idx % STYLE_CHUNK_SIZE
  let raw = @flate.inflate_exact(style_chunk_compressed(chunk)[:]) catch {
    e => abort("archived style inflate failed: \{e}")
  }
  let n = read_u32_le(raw, 0)
  let mut off = 4 + 4 * n
  for i in 0..<slot {
    off += read_u32_le(raw, 4 + 4 * i)
  }
  let len = read_u32_le(raw, 4 + 4 * slot)
  @utf8.decode(raw.exact_view(start=off, end=off + len)) catch {
    _ => abort("archived style utf8 decode failed")
  }
}

///|
fn unpack_all_locales_xml() -> Array[String] {
  let raw = @flate.inflate_exact(locales_chunk_compressed()[:]) catch {
    e => abort("archived locales inflate failed: \{e}")
  }
  let n = read_u32_le(raw, 0)
  let out = Array(capacity=n)
  let mut off = 4 + 4 * n
  for i in 0..<n {
    let len = read_u32_le(raw, 4 + 4 * i)
    let xml = @utf8.decode(raw.exact_view(start=off, end=off + len)) catch {
      _ => abort("archived locale utf8 decode failed")
    }
    out.push(xml)
    off += len
  }
  out
}

///|
let style_cache : Map[ArchivedStyle, @citationberg.Style] = Map([])

///|
/// Retrieve the style.
pub fn ArchivedStyle::get(self : ArchivedStyle) -> @citationberg.Style {
  match style_cache.get(self) {
    Some(s) => s
    None => {
      let style = match @citationberg.Style::from_xml(unpack_style_xml(self)) {
        Ok(s) => s
        Err(e) => abort("archived style failed to parse: \{e}")
      }
      style_cache.set(self, style)
      style
    }
  }
}

///|
let locales_cache : Ref[Array[@citationberg.Locale]?] = { val: None, }

///|
/// Retrieve all CSL locales.
pub fn locales() -> Array[@citationberg.Locale] {
  match locales_cache.val {
    Some(l) => l
    None => {
      let res = unpack_all_locales_xml().map(xml => {
        match @citationberg.LocaleFile::from_xml(xml) {
          Ok(f) => f.to_locale()
          Err(e) => abort("archived locale failed to parse: \{e}")
        }
      })
      locales_cache.val = Some(res)
      res
    }
  }
}
