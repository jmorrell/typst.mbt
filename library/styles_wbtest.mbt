///|
test "StyleChain bloom filter lookup, shadowing, fold, and metadata" {
  let empty = StyleChain::empty()
  assert_eq(empty.recipe_count(), 0)
  assert_false(empty.has(text_elem(), text_elem_size))
  assert_false(empty.has(text_elem(), text_elem_lang))
  let r1 = Recipe::new(
    None,
    Style(Styles::new()),
    @syntax.Span::detached(),
  )
  let r2 = Recipe::new(
    None,
    Style(Styles::new()),
    @syntax.Span::detached(),
  )
  let s10 = TextSize(Length::from_abs(Abs::pt(10.0)))
  let s14 = TextSize(Length::from_abs(Abs::pt(14.0)))
  let root = StyleChain::new(
    Styles::from_array([TextElem::set_size(s10), Recipe(r1)]),
  )
  assert_eq(root.recipe_count(), 1)
  assert_true(root.has(text_elem(), text_elem_size))
  assert_false(root.has(text_elem(), text_elem_fill))
  let mid = root.chain_one(Recipe(r2))
  assert_eq(mid.recipe_count(), 2)
  assert_true(mid.has(text_elem(), text_elem_size))
  let top = mid.chain(
    Styles::from_array([
      TextElem::set_size(s14),
      TextElem::set_kerning(false),
    ]),
  )
  assert_eq(top.recipe_count(), 2)
  assert_eq(TextElem::size_in(top).resolve(top).to_raw(), Abs::pt(14.0).to_raw())
  assert_eq(TextElem::kerning_in(top), false)
  // Pop restores outer shadowed value and recipe count.
  assert_eq(
    TextElem::size_in(top.pop()).resolve(top.pop()).to_raw(),
    Abs::pt(10.0).to_raw(),
  )
  assert_eq(TextElem::kerning_in(top.pop()), true)
  // Check to_map and suffix order match chain order (outermost first).
  let map = top.to_map()
  assert_eq(map.items.length(), 5)
  assert_true(map.items[0] is Property(_))
  assert_true(map.items[1] is Recipe(_))
  assert_true(map.items[2] is Recipe(_))
  assert_true(map.items[3] is Property(_))
  assert_true(map.items[4] is Property(_))
  let suf = top.suffix(1)
  assert_eq(suf.items.length(), 3)
  assert_true(suf.items[0] is Recipe(_))
  // Fresh copy retains bloom metadata and matches lookup semantics.
  let cloned = top.fresh()
  assert_eq(cloned.recipe_count(), 2)
  assert_eq(
    TextElem::size_in(cloned).resolve(cloned).to_raw(),
    Abs::pt(14.0).to_raw(),
  )
}
