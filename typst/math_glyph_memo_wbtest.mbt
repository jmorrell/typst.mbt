// The math glyphs of `layout/math_glyph.mbt`: `GlyphFragment::planned` and
// `GlyphFragment::base` are memoized like upstream's
// (`typst-layout/src/math/fragment/glyph.rs:104` and `:142`), through a
// `StyledMemo` (`library/memo_styled.mbt`). What is tested here is that a
// glyph is planned once for its styles and arguments and found again by
// the other places that ask for it, that what is found is what a
// compilation without memoization gives (spans included: the pages are
// hashed with their glyphs), and that an entry is not found with other
// fonts.

///|
/// A world with the embedded fonts, or those of them that `keep` keeps.
priv struct MathWorld {
  main : @syntax.Source
  library : @library.Library
  book : @library.FontBook
  fonts : Array[@library.Font]
}

///|
impl @library.World for MathWorld with fn library(self) {
  self.library
}

///|
impl @library.World for MathWorld with fn main(self) {
  self.main.id()
}

///|
impl @library.World for MathWorld with fn source(self, id) {
  if id == self.main.id() {
    return self.main
  }
  raise @library.FileError::NotFound(id.vpath().get_without_slash())
}

///|
impl @library.World for MathWorld with fn file(_, id) {
  raise @library.FileError::NotFound(id.vpath().get_without_slash())
}

///|
impl @library.World for MathWorld with fn book(self) {
  self.book
}

///|
impl @library.World for MathWorld with fn font(self, index) {
  self.fonts.get(index)
}

///|
impl @library.World for MathWorld with fn today(_, _) {
  None
}

///|
fn math_world(
  text : String,
  keep~ : (@library.Font) -> Bool = _ => true,
) -> MathWorld {
  let fonts = []
  for data in @assets_fonts.fonts() {
    for font in @library.Font::iter(data) {
      if keep(font) {
        fonts.push(font)
      }
    }
  }
  {
    main: @syntax.Source::detached(text),
    library: library([]),
    book: @library.FontBook::from_fonts(fonts),
    fonts,
  }
}

///|
/// The hashes of the pages of the world's document.
async fn math_page_hashes(world : MathWorld) -> Array[@library.U128] {
  let warned : @library.Warned[
    Result[@layout.PagedDocument, Array[@library.SourceDiagnostic]],
  ] = compile(world)
  guard warned.output is Ok(document) else { fail("the document compiles") }
  document.pages().map(page => @library.hash128(page))
}

///|
/// The glyph plans that `f` found in the store and that it computed.
async fn math_glyph_delta(f : async () -> Unit) -> (Int32, Int32) {
  let before = @layout.math_glyph_memo_stats()
  f()
  let after = @layout.math_glyph_memo_stats()
  (after.0 - before.0, after.1 - before.1)
}

///|
/// The page hashes of a compilation without memoization.
async fn math_reference(world : MathWorld) -> Array[@library.U128] {
  @library.set_layout_memo_enabled(false)
  defer @library.set_layout_memo_enabled(true)
  math_page_hashes(world)
}

///|
async test "math glyphs: planned once per styles and arguments, found elsewhere" {
  @library.evict(0)
  // Twelve `x`, eleven `+` and two stretched parentheses in one size, and
  // the same in a script size: a handful of plans.
  let text = "$x + x + x + x + x + x + x + x + x + x + x + x$\n" +
    "$lr((x + x)) quad 2^(x + x + x)$\n"
  let world = math_world(text)
  let pages = []
  let first = math_glyph_delta(() => pages.push(math_page_hashes(world)))
  let (found, computed) = first
  assert_true(found + computed >= 30)
  assert_true(computed <= 12)
  assert_true(found >= 20)
  // What is found is what is computed without the store, the spans of the
  // glyphs included.
  let off = math_glyph_delta(() => pages.push(math_reference(world)))
  assert_eq(off.0, 0)
  assert_true(off.1 >= 30)
  assert_eq(pages[0], pages[1])
}

///|
async test "math glyphs: an entry is not found with other fonts" {
  @library.evict(0)
  let text = "$x + y = z$"
  let world = math_world(text)
  let first = math_page_hashes(world)
  // Without the math fonts the glyphs fall back to New Computer Modern
  // (the book and the fonts are other answers of the world): the plans are
  // computed again and the pages are those of a compilation from scratch.
  let other = math_world(text, keep=font => {
    !font.info().family.has_prefix("New Computer Modern Math")
  })
  let (_, computed) = math_glyph_delta(() => {
    let pages = math_page_hashes(other)
    assert_eq(pages, math_reference(other))
    assert_true(pages != first)
  })
  assert_true(computed >= 5)
  // The first world again: its entries are still valid for it.
  let again = math_glyph_delta(() => assert_eq(math_page_hashes(world), first))
  assert_eq(again.1, 0)
}
