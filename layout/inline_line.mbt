// Port of `typst-layout/src/inline/line.rs`.

///|
let line_separator : Char = '\u{2028}' // We use LS to distinguish justified breaks.

///|
/// A layouted line, consisting of a sequence of layouted inline items that
/// are mostly borrowed from the preparation phase. This type enables you to
/// measure the size of a line in a range before committing to building the
/// line's frame.
///
/// At most two inline items must be created individually for this line:
/// The first and last one since they may be broken apart by the start or
/// end of the line, respectively. But even those can partially reuse
/// previous results when the break index is safe-to-break per rustybuzz.
priv struct Line {
  /// The items the line is made of.
  items : Items
  /// The exact natural width of the line.
  width : @library.Abs
  /// Whether the line should be justified.
  justify : Bool
  /// Whether the line ends with a hyphen or dash, either naturally or
  /// through hyphenation.
  dash : Dash?
  /// Whether a mandatory break ends the line (not upstream): a forced
  /// break, a newline or the paragraph's end, for exporters
  /// (`@library.Mark`).
  mandatory : Bool
  /// End of the text kept on this line, for export marks.
  kept_end : Int32
}

///|
/// Create an empty line.
fn Line::empty() -> Line {
  {
    items: Items::new(),
    width: @library.Abs::zero(),
    justify: false,
    dash: None,
    mandatory: false,
    kept_end: 0,
  }
}

///|
/// How many glyphs are in the text where we can insert additional space
/// when encountering underfull lines.
fn Line::justifiables(self : Line) -> Int32 {
  let mut count = 0
  let arr = self.items.items
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(shaped) {
      count += shaped.justifiables()
    }
  }

  // CJK character at line end should not be adjusted.
  if self.items.trailing_text() is Some(s) && s.cjk_justifiable_at_last() {
    count -= 1
  }
  count
}

///|
/// How much the line can stretch.
fn Line::stretchability(self : Line) -> @library.Abs {
  let mut sum = abs_sum_start()
  let arr = self.items.items
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(s) {
      sum = sum + s.stretchability()
    }
  }
  sum
}

///|
/// How much the line can shrink.
fn Line::shrinkability(self : Line) -> @library.Abs {
  let mut sum = abs_sum_start()
  let arr = self.items.items
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(s) {
      sum = sum + s.shrinkability()
    }
  }
  sum
}

///|
/// Whether the line has items with negative width.
fn Line::has_negative_width_items(self : Line) -> Bool {
  // (A loop instead of `iter().any(..)`, which allocates the iterator and
  // the closure per call.)
  let arr = self.items.items
  for i in 0..<arr.length() {
    let negative = match arr.unsafe_get(i) {
      Absolute(amount, _) => amount < @library.Abs::zero()
      Frame(frame) => frame.width() < @library.Abs::zero()
      _ => false
    }
    if negative {
      return true
    }
  }
  false
}

///|
/// The sum of fractions in the line.
fn Line::fr(self : Line) -> @library.Fr {
  let mut sum = @library.Fr::new(-0.0)
  let arr = self.items.items
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Fractional(fr, _) {
      sum = sum + fr
    }
  }
  sum
}

///|
/// A dash at the end of a line.
#derive(Eq)
priv enum Dash {
  /// A soft hyphen added to break a word.
  Soft
  /// A regular hyphen, present in a compound word, e.g. beija-flor.
  Hard
  /// Another kind of dash. Only relevant for cost computation.
  Other
}

///|
/// The end byte offset after trimming trailing chars for `breakpoint`
/// (without allocating a closure).
fn trim_end_for_breakpoint(
  text : Utf8Slice,
  end : Int32,
  breakpoint : @linebreak.Breakpoint,
) -> Int32 {
  match breakpoint {
    Normal => {
      let base = text.start
      if text.src.ascii {
        let s = text.src.s
        let mut e = end
        while e > 0 {
          let cp = s.code_unit_at(base + e - 1).to_int()
          if !(cp == 0x20 || (cp >= 0x09 && cp <= 0x0D)) {
            break
          }
          e -= 1
        }
        return e
      }
      let cps = text.src.cps
      let mut e = end
      while e > 0 {
        let mut j = e - 1
        while j > 0 && cps.unsafe_get(base + j) < 0 {
          j -= 1
        }
        let cp = cps.unsafe_get(base + j)
        let trim = if cp < 0x80 {
          cp == 0x20 || (cp >= 0x09 && cp <= 0x0D)
        } else {
          let ch = char_of(cp)
          @unicode.is_whitespace(ch) || @unicode.is_default_ignorable(ch)
        }
        if !trim {
          break
        }
        e = j
      }
      e
    }
    Mandatory => {
      let base = text.start
      if text.src.ascii {
        let s = text.src.s
        let mut e = end
        while e > 0 {
          let cp = s.code_unit_at(base + e - 1).to_int()
          if !(cp == 0x0A || cp == 0x0D || cp == 0x0B || cp == 0x0C) {
            break
          }
          e -= 1
        }
        return e
      }
      let cps = text.src.cps
      let mut e = end
      while e > 0 {
        let mut j = e - 1
        while j > 0 && cps.unsafe_get(base + j) < 0 {
          j -= 1
        }
        let cp = cps.unsafe_get(base + j)
        let trim = if cp < 0x80 {
          cp == 0x0A || cp == 0x0D || cp == 0x0B || cp == 0x0C
        } else {
          @linebreak.line_break(cp)
          is (MandatoryBreak | CarriageReturn | LineFeed | NextLine)
        }
        if !trim {
          break
        }
        e = j
      }
      e
    }
    Hyphen(_, _) => end
  }
}

///|
/// Clamp a precomputed `trim_end` to a candidate line starting at `start`.
fn trim_from_end(
  start : Int32,
  end : Int32,
  breakpoint : @linebreak.Breakpoint,
  trim_end : Int32,
) -> @linebreak.Trim {
  match breakpoint {
    Normal => {
      layout: if trim_end > start { trim_end } else { start },
      shaping: end,
    }
    Mandatory => {
      let pos = if trim_end > start { trim_end } else { start }
      { layout: pos, shaping: pos, }
    }
    Hyphen(_, _) => { layout: end, shaping: end, }
  }
}

///|
/// Per-`linebreak` lazy cache of `width`, `stretchability`, `shrinkability`,
/// and `justifiables` for unmodified items borrowed from `p.items`. Avoids
/// re-scanning every glyph of unchanged `ShapedText` runs on every Knuth-Plass
/// candidate line.
priv struct ItemMetricsCache {
  flags : FixedArray[Byte]
  width : FixedArray[Double]
  stretch : FixedArray[Double]
  shrink : FixedArray[Double]
  just : FixedArray[Int32]
  /// Out-slot for `ratio_and_cost` so returning `(ratio, cost)` does not
  /// heap-allocate a struct on every Knuth-Plass candidate line.
  mut last_ratio : Double
}

///|
fn ItemMetricsCache::new(n : Int32) -> ItemMetricsCache {
  {
    flags: FixedArray::make(n, b'\x00'),
    width: FixedArray::make(n, 0.0),
    stretch: FixedArray::make(n, 0.0),
    shrink: FixedArray::make(n, 0.0),
    just: FixedArray::make(n, 0),
    last_ratio: 0.0,
  }
}

///|
fn line_natural_width(
  items : Items,
  cache : ItemMetricsCache?,
) -> @library.Abs {
  let mut width = abs_sum_start()
  let arr = items.items
  match cache {
    None =>
      for i in 0..<arr.length() {
        width = width + arr.unsafe_get(i).natural_width()
      }
    Some(c) => {
      let idxs = items.idxs
      let owned = items.owned
      for i in 0..<arr.length() {
        let item = arr.unsafe_get(i)
        if !owned.unsafe_get(i) && item is Text(shaped) {
          let item_idx = (idxs.unsafe_get(i) - 1) >> 1
          let f = c.flags.unsafe_get(item_idx)
          if (f & b'\x01') != b'\x00' {
            width = width + @library.Abs::raw(c.width.unsafe_get(item_idx))
          } else {
            let w = shaped.width()
            c.width.unsafe_set(item_idx, w.to_raw())
            c.flags.unsafe_set(item_idx, f | b'\x01')
            width = width + w
          }
        } else {
          width = width + item.natural_width()
        }
      }
    }
  }
  width
}

///|
fn Line::stretchability_cached(
  self : Line,
  cache : ItemMetricsCache,
) -> @library.Abs {
  let mut sum = abs_sum_start()
  let arr = self.items.items
  let idxs = self.items.idxs
  let owned = self.items.owned
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(s) {
      if !owned.unsafe_get(i) {
        let item_idx = (idxs.unsafe_get(i) - 1) >> 1
        let f = cache.flags.unsafe_get(item_idx)
        if (f & b'\x02') != b'\x00' {
          sum = sum + @library.Abs::raw(cache.stretch.unsafe_get(item_idx))
        } else {
          let v = s.stretchability()
          cache.stretch.unsafe_set(item_idx, v.to_raw())
          cache.flags.unsafe_set(item_idx, f | b'\x02')
          sum = sum + v
        }
      } else {
        sum = sum + s.stretchability()
      }
    }
  }
  sum
}

///|
fn Line::shrinkability_cached(
  self : Line,
  cache : ItemMetricsCache,
) -> @library.Abs {
  let mut sum = abs_sum_start()
  let arr = self.items.items
  let idxs = self.items.idxs
  let owned = self.items.owned
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(s) {
      if !owned.unsafe_get(i) {
        let item_idx = (idxs.unsafe_get(i) - 1) >> 1
        let f = cache.flags.unsafe_get(item_idx)
        if (f & b'\x04') != b'\x00' {
          sum = sum + @library.Abs::raw(cache.shrink.unsafe_get(item_idx))
        } else {
          let v = s.shrinkability()
          cache.shrink.unsafe_set(item_idx, v.to_raw())
          cache.flags.unsafe_set(item_idx, f | b'\x04')
          sum = sum + v
        }
      } else {
        sum = sum + s.shrinkability()
      }
    }
  }
  sum
}

///|
fn Line::justifiables_cached(self : Line, cache : ItemMetricsCache) -> Int32 {
  let mut count = 0
  let arr = self.items.items
  let idxs = self.items.idxs
  let owned = self.items.owned
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(s) {
      if !owned.unsafe_get(i) {
        let item_idx = (idxs.unsafe_get(i) - 1) >> 1
        let f = cache.flags.unsafe_get(item_idx)
        if (f & b'\x08') != b'\x00' {
          count += cache.just.unsafe_get(item_idx)
        } else {
          let v = s.justifiables()
          cache.just.unsafe_set(item_idx, v)
          cache.flags.unsafe_set(item_idx, f | b'\x08')
          count += v
        }
      } else {
        count += s.justifiables()
      }
    }
  }
  if self.items.trailing_text() is Some(s) && s.cjk_justifiable_at_last() {
    count -= 1
  }
  count
}

///|
/// Create a line which spans the given range.
fn line(
  engine : @library.Engine,
  p : Preparation,
  start : Int32,
  end : Int32,
  breakpoint : @linebreak.Breakpoint,
  pred : Line?,
  cache? : ItemMetricsCache,
) -> Line {
  let trim_end = trim_end_for_breakpoint(p.text, end, breakpoint)
  line_with_trim_into(
    engine,
    p,
    start,
    end,
    breakpoint,
    trim_end,
    pred,
    Items::new(),
    cache?,
  )
}

///|
fn first_char_in_range(
  text : Utf8Slice,
  start : Int32,
  end : Int32,
) -> Int32? {
  let base = text.start
  if text.src.ascii {
    return if start < end {
      Some(text.src.s.code_unit_at(base + start).to_int())
    } else {
      None
    }
  }
  let cps = text.src.cps
  for i = start; i < end; i = i + 1 {
    let cp = cps.unsafe_get(base + i)
    if cp >= 0 {
      return Some(cp)
    }
  }
  None
}

///|
fn last_char_in_range(
  text : Utf8Slice,
  start : Int32,
  end : Int32,
) -> Int32? {
  let base = text.start
  if text.src.ascii {
    return if start < end {
      Some(text.src.s.code_unit_at(base + end - 1).to_int())
    } else {
      None
    }
  }
  let cps = text.src.cps
  for i = end - 1; i >= start; i = i - 1 {
    let cp = cps.unsafe_get(base + i)
    if cp >= 0 {
      return Some(cp)
    }
  }
  None
}

///|
/// Like [line], reusing `items` (which must be cleared by the caller or will
/// be cleared here) to avoid per-candidate array allocations.
fn line_with_trim_into(
  engine : @library.Engine,
  p : Preparation,
  start : Int32,
  end : Int32,
  breakpoint : @linebreak.Breakpoint,
  trim_end : Int32,
  pred : Line?,
  items : Items,
  cache? : ItemMetricsCache,
) -> Line {
  // The last char in the line's full text (without building a slice).
  let last = last_char_in_range(p.text, start, end)

  // Whether the line is justified.
  let justify = last == Some(line_separator.to_int()) ||
    (p.config.justify && breakpoint != Mandatory)

  // Process dashes.
  let dash = if breakpoint.is_hyphen() || last == Some(shy_char.to_int()) {
    Some(Soft)
  } else {
    match last {
      Some(c) if c == hyphen_char.to_int() => Some(Hard)
      Some(c) if c == '–'.to_int() || c == '—'.to_int() => Some(Other)
      _ => None
    }
  }

  // Trim the line at the end, if necessary for this breakpoint.
  let trim = trim_from_end(start, end, breakpoint, trim_end)
  let trimmed_start = start
  let trimmed_end = trim.layout

  // Collect the items for the line.
  items.clear()
  collect_items(items, engine, p, start, end, trim)

  // Add a hyphen at the line start, if a previous dash should be repeated.
  if pred is Some(pred) &&
    pred.dash == Some(Hard) &&
    pred.items.trailing_text() is Some(pred_text) &&
    should_repeat_hyphen(pred_text.lang, p.text.slice(start, end)) &&
    items.leading_text_indexed() is Some((base_idx, base)) &&
    ShapedText::hyphen(engine, p.config.fallback, base, trim.shaping, false)
    is Some(hyphen) {
    items.prepend(Text(hyphen), base_idx - 1)
  }

  // Add a hyphen at the line end, if we ended on a soft hyphen.
  if dash == Some(Soft) &&
    items.trailing_text_indexed() is Some((base_idx, base)) &&
    ShapedText::hyphen(engine, p.config.fallback, base, trim.shaping, true)
    is Some(hyphen) {
    items.push_owned(Text(hyphen), base_idx + 1)
  }

  // Ensure that there is no weak spacing at the start and end of the line.
  trim_weak_spacing(items)

  // Deal with CJ characters at line boundaries.
  // Use the trimmed range for robust boundary checks.
  adjust_cj_at_line_boundaries(p, trimmed_start, trimmed_end, items)

  // Deal with stretchability of glyphs at the end of the line.
  adjust_glyph_stretch_at_line_end(p, items)

  // Compute the line's width (reusing cached widths for unmodified items).
  let width = line_natural_width(items, cache)
  {
    items,
    width,
    justify,
    dash,
    mandatory: breakpoint == Mandatory,
    kept_end: trimmed_end,
  }
}

///|
/// Collects / reshapes all items for the line with the given `range`.
///
/// The `trim` defines an end position to which text items are trimmed. For
/// example, the `range` may span "hello\n", but the `trim` specifies that
/// the linebreak is trimmed.
///
/// We do not factor the `trim` directly into the `range` because we still
/// want to keep non-text items after the trim (e.g. tags).
fn collect_items(
  items : Items,
  engine : @library.Engine,
  p : Preparation,
  start : Int32,
  end : Int32,
  trim : @linebreak.Trim,
) -> Unit {
  // Collect the items for each consecutively ordered run.
  let fallback = if p.bidi is None || start == end {
    // `reorder` calls `f` once for the whole range; done directly so that
    // the closure and `Ref` are not allocated for every candidate line.
    let from = items.items.length()
    let fb = collect_range(engine, p, start, end, trim, items, None, None)
    if p.config.dir == RTL {
      items.reorder(from)
    }
    fb
  } else {
    let mut fb : (Int32, InlineItem)? = None
    reorder(p, start, end, (s, e, rtl, level) => {
      let from = items.items.length()
      fb = collect_range(engine, p, s, e, trim, items, fb, level)
      if rtl {
        items.reorder(from)
      }
    })
    fb
  }

  // Add fallback text to expand the line height, if necessary.
  if !items_have_text(items) && fallback is Some((idx, fallback)) {
    items.push_owned(fallback, idx)
  }
}

///|
/// `items.items.iter().any(item => item is Text(_))` without allocating
/// the iterator and the closure.
fn items_have_text(items : Items) -> Bool {
  let arr = items.items
  for i in 0..<arr.length() {
    if arr.unsafe_get(i) is Text(_) {
      return true
    }
  }
  false
}

///|
/// Trims weak spacing from the start and end of the line.
fn trim_weak_spacing(items : Items) -> Unit {
  // Trim weak spacing at the start of the line.
  let arr = items.items
  let mut prefix = 0
  while prefix < arr.length() && arr.unsafe_get(prefix) is Absolute(_, true) {
    prefix += 1
  }
  if prefix > 0 {
    items.idxs.drain(0, prefix) |> ignore
    arr.drain(0, prefix) |> ignore
    items.owned.drain(0, prefix) |> ignore
  }

  // Trim weak spacing at the end of the line.
  while arr.last() is Some(Absolute(_, true)) {
    items.idxs.pop() |> ignore
    arr.pop() |> ignore
    items.owned.pop() |> ignore
  }
}

///|
/// Calls `f` for the BiDi-reordered ranges of a line, with their level
/// where there is bidirectional text (not upstream; for exporters, see
/// `@library.Mark::BidiLevel`).
fn reorder(
  p : Preparation,
  start : Int32,
  end : Int32,
  f : (Int32, Int32, Bool, Int32?) -> Unit,
) -> Unit {
  // If there is nothing bidirectional going on, skip reordering.
  guard p.bidi is Some(bidi) else { f(start, end, p.config.dir == RTL, None) }

  // The bidi crate panics for empty lines.
  if start == end {
    f(start, end, p.config.dir == RTL, None)
    return
  }

  // Find the paragraph that contains the line.
  let para = bidi.paragraphs
    .iter()
    .find_first(para => para.range.contains(start))
    .unwrap()

  // Compute the reordered ranges in visual order (left to right).
  let (levels, runs) = bidi.visual_runs(para, { start, end, })

  // Call `f` for each run.
  for run in runs {
    let rtl = levels[run.start].is_rtl()
    f(run.start, run.end, rtl, Some(levels[run.start].number()))
  }
}

///|
/// Collects / reshapes all items for the given `subrange` with continuous
/// direction.
///
/// `level` is the subrange's bidi level, after Unicode's rule L1 resets
/// whitespace at the line's end to the paragraph's (not upstream; for
/// exporters, see `@library.Mark::BidiLevel`).
fn collect_range(
  engine : @library.Engine,
  p : Preparation,
  start : Int32,
  end : Int32,
  trim : @linebreak.Trim,
  items : Items,
  prev_fallback : (Int32, InlineItem)?,
  level : Int32?,
) -> (Int32, InlineItem)? {
  let mut fallback = prev_fallback
  // `p.slice(start, end)` without collecting the indices or boxing `Option`.
  let first = if start == 0 {
    0
  } else if start >= 0 && start < p.indices.length() {
    p.indices.unsafe_get(start)
  } else {
    0
  }
  let p_items = p.items
  let p_len = p_items.length()
  for i in first..<p_len {
    let (sub_start, sub_end, item) = p_items.unsafe_get(i)
    if !(sub_start < end || sub_end <= end) {
      break
    }
    let idx = logical_index_from_item_index(i)

    // All non-text items are just kept, they can't be split.
    guard item is Text(orig_shaped) else {
      items.push_raw(idx, item, false)
      continue
    }

    // The intersection range of the item, the subrange, and the line's
    // trimming.
    let sliced_start = @cmp.maximum(start, sub_start)
    let sliced_end = @cmp.minimum(@cmp.minimum(end, sub_end), trim.shaping)

    // Whether the item is split by the line.
    let split = sub_start < sliced_start || sliced_end < sub_end
    if sliced_start >= sliced_end {
      // When there is no text, still keep this as a fallback item, which
      // we can use to force a non-zero line-height when the line doesn't
      // contain any other text.
      fallback = Some((idx, Text(orig_shaped.empty())))
      continue
    }
    let mut shaped = if split {
      // When the item is split in half, reshape it.
      orig_shaped.reshape(engine, sliced_start, sliced_end)
    } else {
      // When the item is fully contained, just keep it.
      orig_shaped
    }
    let mut is_owned = split

    // Trim end-of-line whitespace glyphs (only when any edge glyph is
    // trimmed or the item was already trimmed, avoiding a clone on interior
    // words).
    if trim.layout < end {
      let glyphs = shaped.glyphs
      let inner = glyphs.inner
      let n = inner.length()
      if n > 0 &&
        (
          inner.unsafe_get(0).range_start >= trim.layout ||
          inner.unsafe_get(n - 1).range_start >= trim.layout ||
          glyphs.kept_start != 0 ||
          glyphs.kept_end != n
        ) {
        if !is_owned {
          shaped = shaped.clone()
          is_owned = true
        }
        // Make sure not to trim glyphs that have overlapping ranges, for
        // example due to zero width spaces included in the cluster.
        // Otherwise these glyphs would protrude into the margin.
        shaped.glyphs.trim_from(trim.layout)
      }
    }
    // The level it is reordered at: whitespace that ends the line is at the
    // paragraph's.
    if level is Some(level) && orig_shaped.level != level {
      if !is_owned {
        shaped = shaped.clone()
        is_owned = true
      }
      shaped.level = level
    }
    items.push_raw(idx, Text(shaped), is_owned)
  }
  fallback
}

///|
/// Add spacing around punctuation marks for CJ glyphs at line boundaries.
///
/// See Requirements for Chinese Text Layout, Section 3.1.6.3 Compression of
/// punctuation marks at line start or line end.
///
/// The `range` should only contain regular texts, with linebreaks trimmed.
fn adjust_cj_at_line_boundaries(
  p : Preparation,
  start : Int32,
  end : Int32,
  items : Items,
) -> Unit {
  let first = first_char_in_range(p.text, start, end)
  if first is Some(c) &&
    (
      (c >= 0x2018 && begin_punct_pat.contains(char_of(c))) ||
      (p.config.cjk_latin_spacing && c >= 0x2E80 && is_of_cj_script(char_of(c)))
    ) {
    adjust_cj_at_line_start(p, items)
  }
  let last = last_char_in_range(p.text, start, end)
  if last is Some(c) &&
    (
      (c >= 0x2019 && end_punct_pat.contains(char_of(c))) ||
      (p.config.cjk_latin_spacing && c >= 0x2E80 && is_of_cj_script(char_of(c)))
    ) {
    adjust_cj_at_line_end(p, items)
  }
}

///|
/// Remove stretchability from the last glyph in the line to avoid trailing
/// space after a glyph due to glyph-level justification.
fn adjust_glyph_stretch_at_line_end(p : Preparation, items : Items) -> Unit {
  guard p.config.justification_limits.tracking is Some(glyph_limits) else {
    return
  }
  if glyph_limits.min.is_zero() && glyph_limits.max.is_zero() {
    return
  }

  // This is not perfect (ignores clusters and is not particularly fast),
  // but it is good enough for now. The adjustability handling in general
  // needs a cleanup.
  guard items.trailing_text_mut() is Some(shaped) else { return }
  guard shaped.glyphs.to_mut().last() is Some(glyph) else { return }
  glyph.adjustability = Adjustability::default()
}

///|
/// Add spacing around punctuation marks for CJ glyphs at the line start.
fn adjust_cj_at_line_start(p : Preparation, items : Items) -> Unit {
  guard items.leading_text_mut() is Some(shaped) else { return }
  guard shaped.glyphs.kept().get(0) is Some(glyph) else { return }
  if glyph.is_cjk_right_aligned_punctuation() {
    // If the first glyph is a CJK punctuation, we want to shrink it.
    let glyph = shaped.glyphs.to_mut()[0]
    let shrink = glyph.adjustability.shrink_left
    glyph.shrink_left(shrink)
    shaped.cjk_start = shrink.at(glyph.size)
  } else if p.config.cjk_latin_spacing &&
    glyph.is_cj_script() &&
    glyph.x_offset > @library.Em::zero() {
    // If the first glyph is a CJK character adjusted by
    // [`add_cjk_latin_spacing`], restore the original width.
    let glyph = shaped.glyphs.to_mut()[0]
    let shrink = glyph.x_offset
    glyph.x_advance = glyph.x_advance - shrink
    glyph.x_offset = @library.Em::zero()
    glyph.adjustability = {
      ..glyph.adjustability,
      shrink_left: @library.Em::zero(),
    }
  }
}

///|
/// Add spacing around punctuation marks for CJ glyphs at the line end.
fn adjust_cj_at_line_end(p : Preparation, items : Items) -> Unit {
  guard items.trailing_text_mut() is Some(shaped) else { return }
  guard shaped.glyphs.kept().last() is Some(glyph) else { return }

  // Deal with CJK punctuation at line ends.
  let style = cjk_punct_style(shaped.lang, shaped.region)
  if glyph.is_cjk_left_aligned_punctuation(style) {
    // If the last glyph is a CJK punctuation, we want to shrink it.
    let shrink = glyph.adjustability.shrink_right
    let punct = shaped.glyphs.to_mut().last().unwrap()
    punct.shrink_right(shrink)
    punct.cjk_after = punct.cjk_after - shrink.at(punct.size)
  } else if p.config.cjk_latin_spacing &&
    glyph.is_cj_script() &&
    glyph.x_advance - glyph.x_offset > @library.Em::one() {
    // If the last glyph is a CJK character adjusted by
    // [`add_cjk_latin_spacing`], restore the original width.
    let shrink = glyph.x_advance - glyph.x_offset - @library.Em::one()
    let glyph = shaped.glyphs.to_mut().last().unwrap()
    glyph.x_advance = glyph.x_advance - shrink
    glyph.adjustability = {
      ..glyph.adjustability,
      shrink_right: @library.Em::zero(),
    }
  }
}

///|
/// Whether a hyphen should be repeated at the start of the line in the
/// given language, when the following text is the given one.
fn should_repeat_hyphen(
  lang : @library.Lang,
  following_text : Utf8Slice,
) -> Bool {
  match lang.as_str() {
    // - Lower Sorbian: see https://dolnoserbski.de/ortografija/psawidla/K3
    // - Czech: see https://prirucka.ujc.cas.cz/?id=164
    // - Croatian: see http://pravopis.hr/pravilo/spojnica/68/
    // - Polish: see https://www.ortograf.pl/zasady-pisowni/lacznik-zasady-pisowni
    // - Portuguese: see https://www2.senado.leg.br/bdsf/bitstream/handle/id/508145/000997415.pdf (Base XX)
    // - Slovak: see https://www.zones.sk/studentske-prace/gramatika/10620-pravopis-rozdelovanie-slov/
    "dsb" | "cs" | "hr" | "pl" | "pt" | "sk" => true

    // In Spanish the hyphen is required only if the word next to hyphen is
    // not capitalized. Otherwise, the hyphen must not be repeated.
    //
    // See § 4.1.1.1.2.e on the "Ortografía de la lengua española"
    // https://www.rae.es/ortografía/como-signo-de-división-de-palabras-a-final-de-línea
    "es" =>
      match following_text.first_char() {
        Some(c) => !@unicode.is_uppercase(char_of(c))
        None => false
      }
    _ => false
  }
}

///|
/// Apply the current baseline shift and italic compensation to a frame.
fn apply_shift(
  world : @library.TrackedWorld,
  frame : @library.Frame,
  styles : @library.StyleChain,
) -> Unit {
  let mut baseline = @library.TextElem::baseline_in(styles).resolve(styles)
  let mut compensation = @library.Abs::zero()
  if @library.TextElem::shift_settings_in(styles) is Some(scripts) {
    let variant = @library.variant(styles)
    let size = @library.TextElem::size_in(styles).resolve(styles)
    let variations = @library.TextElem::variations_in(styles)
    let mut font : @library.FontInstance? = None
    for family in @library.families(styles) {
      if world.book().select(family.as_str(), variant) is Some(id) &&
        world.font(id) is Some(f) {
        font = Some(f.instantiate(variant, size, variations))
        break
      }
    }
    let font_metrics = match font {
      None => scripts.kind.default_metrics()
      Some(f) => scripts.kind.read_metrics(f.metrics())
    }
    let shift = match scripts.shift {
      Custom(v) => v
      Auto => font_metrics.vertical_offset
    }
    baseline = baseline - shift.at(size)
    compensation = compensation + font_metrics.horizontal_offset.at(size)
  }
  frame.translate(@library.Point::new(compensation, baseline))
}

///|
/// Commit to a line and build its frame.
fn commit(
  engine : @library.Engine,
  p : Preparation,
  line : Line,
  index : Int32,
  width : @library.Abs,
  full : @library.Abs,
  locator : @library.SplitLocator,
) -> @library.Frame raise @library.SourceError {
  let mut remaining = width - line.width - p.config.hanging_indent
  let mut offset = @library.Abs::zero()

  // We always build the line from left to right. In an LTR paragraph, we
  // must thus add the hanging indent to the offset. In an RTL paragraph,
  // the hanging indent arises naturally due to the line width.
  if p.config.dir == LTR {
    offset = offset + p.config.hanging_indent
  }

  // Handle hanging punctuation to the left.
  if line.items.leading_text() is Some(text) &&
    text.glyphs.kept().get(0) is Some(glyph) &&
    !text.dir.is_positive() &&
    @library.TextElem::overhang_in(text.styles) &&
    (line.items.items.length() > 1 || text.glyphs.kept().length() > 1) {
    let amount = overhang(glyph)
    offset = offset - amount
    remaining = remaining + amount
  }

  // Handle hanging punctuation to the right.
  if line.items.trailing_text() is Some(text) &&
    text.glyphs.kept().last() is Some(glyph) &&
    text.dir.is_positive() &&
    @library.TextElem::overhang_in(text.styles) &&
    (line.items.items.length() > 1 || text.glyphs.kept().length() > 1) {
    let amount = overhang(glyph)
    remaining = remaining + amount
  }

  // Determine how much additional space is needed. The justification_ratio
  // is for the first step justification, extra_justification is for the
  // last step. For more info on multi-step justification, see Procedures
  // for Inter- Character Space Expansion in W3C document Chinese Layout
  // Requirements.
  let fr = line.fr()
  let mut justification_ratio = 0.0
  let mut extra_justification = @library.Abs::zero()
  let shrinkability = line.shrinkability()
  let stretchability = line.stretchability()
  if remaining < @library.Abs::zero() && shrinkability > @library.Abs::zero() {
    // Attempt to reduce the length of the line, using shrinkability.
    justification_ratio = f64_max(
      remaining.to_raw() / shrinkability.to_raw(),
      -1.0,
    )
    remaining = (remaining + shrinkability).min(@library.Abs::zero())
  } else if line.justify && @library.is_zero(fr) {
    // Attempt to increase the length of the line, using stretchability.
    if stretchability > @library.Abs::zero() {
      justification_ratio = f64_min(
        remaining.to_raw() / stretchability.to_raw(),
        1.0,
      )
      remaining = (remaining - stretchability).max(@library.Abs::zero())
    }
    let justifiables = line.justifiables()
    if justifiables > 0 && remaining > @library.Abs::zero() {
      // Underfull line, distribute the extra space.
      extra_justification = remaining.div_by(justifiables.to_double())
      remaining = @library.Abs::zero()
    }
  }
  let mut top = @library.Abs::zero()
  let mut bottom = @library.Abs::zero()

  // Build the frames and determine the height and baseline.
  let frames : Array[(@library.Abs, @library.Frame, Int32)] = []
  let push = (frame : @library.Frame, idx : Int32) => {
    let width = frame.width()
    top = top.max(frame.baseline())
    bottom = bottom.max(frame.size().y - frame.baseline())
    frames.push((offset, frame, idx))
    offset = offset + width
  }
  for i in 0..<line.items.items.length() {
    let idx = line.items.idxs.unsafe_get(i)
    match line.items.items.unsafe_get(i) {
      Absolute(v, _) => offset = offset + v
      Fractional(v, elem) => {
        let amount = v.share(fr, remaining)
        if elem is Some((elem, loc, styles)) {
          let region = @library.Axes::new(amount, full)
          let frame = layout_and_modify(styles, styles => {
            layout_box(elem, engine, loc.relayout(), styles, region)
          })
          apply_shift(engine.world, frame, styles)
          push(frame, idx)
        } else {
          offset = offset + amount
        }
      }
      Text(shaped) => {
        let frame = shaped.build(
          engine,
          p.spans,
          justification_ratio,
          extra_justification,
          line.kept_end,
        )
        push(frame, idx)
      }
      Frame(frame) => push(frame.clone(), idx)
      Tag(tag) => {
        let frame = @library.Frame::soft(@library.Axes::zero_size())
        frame.push(@library.Point::zero(), Tag(tag))
        frames.push((offset, frame, idx))
      }
      Skip(_) => ()
    }
  }

  // Remaining space is distributed now.
  if !@library.is_zero(fr) {
    remaining = @library.Abs::zero()
  }
  let size = @library.Axes::new(width, top + bottom)
  let output = @library.Frame::soft(size)
  output.set_baseline(top)
  if p.config.numbering_marker is Some(marker) {
    add_par_line_marker(output, marker, engine, locator, top)
  }

  // Ensure that the final frame's items are in logical order rather than in
  // visual order. This is important because it affects the order of
  // elements during introspection and thus things like counters.
  frames.sort_by_key(entry => entry.2)

  // Construct the line's frame.
  // The line's items, for exporters (not upstream; see `@library.Mark`),
  // its baseline, the size of its text if it draws nothing, the
  // paragraph's direction, and whether a mandatory break ends it.
  let mut empty = None
  let mut drawn = false
  for i in 0..<line.items.items.length() {
    match line.items.items.unsafe_get(i) {
      Text(shaped) =>
        if shaped.glyphs.kept().length() > 0 {
          drawn = true
        } else if empty is None {
          empty = Some(
            @library.TextElem::size_in(shaped.styles).resolve(shaped.styles),
          )
        }
      Frame(_) | Fractional(_, Some(_)) => drawn = true
      _ => ()
    }
  }
  let empty = if drawn { None } else { empty }
  output.push(
    @library.Point::zero(),
    Mark(Start(Line(index, top, empty, p.config.dir, line.mandatory))),
  )
  for entry in frames {
    let (offset, frame, _) = entry
    let x = offset + p.config.align.position(remaining)
    let y = top - frame.baseline()
    output.push_frame(@library.Point::new(x, y), frame)
  }
  output.push(
    @library.Point::new(width, top + bottom),
    Mark(End(Line(index, top, empty, p.config.dir, line.mandatory))),
  )
  output
}

///|
/// Adds a paragraph line marker to a paragraph line's output frame if line
/// numbering is not `None` at this point. Ensures other style properties,
/// namely number margin, number align and number clearance, are stored in
/// the marker as well.
///
/// The `top` parameter is used to ensure the marker, and thus the line's
/// number in the margin, is aligned to the line's baseline.
fn add_par_line_marker(
  output : @library.Frame,
  marker : @library.Content,
  engine : @library.Engine,
  locator : @library.SplitLocator,
  top : @library.Abs,
) -> Unit {
  // Elements in tags must have a location for introspection to work. We do
  // the work here instead of going through all of the realization process
  // just for this, given we don't need to actually place the marker as we
  // manually search for it in the frame later (when building a root flow,
  // where line numbers can be displayed), so we just need it to be in a tag
  // and to be valid (to have a location).
  let key = @library.hash128(marker)
  let loc = locator.next_location(engine, key, marker.span())
  let marker = marker.located(loc)

  // Create start and end tags through which we can search for this line's
  // marker later. The 'x' coordinate is not important, just the 'y'
  // coordinate, as that's what is used for line numbers. We will place the
  // tags among other subframes in the line such that it is aligned with
  // the line's general baseline. However, the line number will still need
  // to manually adjust its own 'y' position based on its own baseline.
  let pos = @library.Point::with_y(top)
  let flags : @library.TagFlags = { introspectable: false, tagged: false, }
  output.push(pos, Tag(Start(marker, flags)))
  output.push(pos, Tag(End(loc, key, flags)))
}

///|
/// How much a glyph should hang into the end margin.
fn overhang(glyph : ShapedGlyph) -> @library.Abs {
  // Note: Binary search is not currently worth it, but can be used if this
  // grows larger.
  for entry in font_overhang_table(glyph.font) {
    let (id, factor) = entry
    if id == glyph.glyph_id {
      return glyph.x_advance.at(glyph.size).times(factor)
    }
  }
  @library.Abs::zero()
}

///|
let overhang_tables : Map[@library.FontInstance, Array[(Int32, Double)]] = Map([])

///|
let overhang_tables_registered : Ref[Bool] = { val: false, }

///|
/// Generates a sorted table with overhang ratios indexed by glyph ID for a
/// particular font.
fn font_overhang_table(font : @library.FontInstance) -> Array[(Int32, Double)] {
  match overhang_tables.get(font) {
    Some(table) => table
    None => {
      let table = []
      if font.ttf() is Some(ttf) {
        for entry in default_overhang_table[:] {
          let (c, factor) = entry
          if ttf.glyph_index(c) is Some(id) {
            table.push((id.0.to_int(), factor))
          }
        }
      }
      // A stable sort keeps the table order among glyphs with equal IDs.
      stable_sort_by(table, (a, b) => a.0.compare(b.0))
      if !overhang_tables_registered.val {
        overhang_tables_registered.val = true
        @library.register_evictor(max_age => {
          if max_age == 0 {
            overhang_tables.clear()
          }
        })
      }
      // (A function of its key; a cache that is full starts again: a
      // document can make font instances without end, by variations.)
      if overhang_tables.length() >= 256 {
        overhang_tables.clear()
      }
      overhang_tables[font] = table
      table
    }
  }
}

///|
/// How much a character should hang into the end margin.
///
/// For more discussion, see:
/// <https://recoveringphysicist.com/21/>
let default_overhang_table : ReadOnlyArray[(Char, Double)] = [
  // Dashes.
  ('–', 0.2),
  ('—', 0.2),
  ('-', 0.55),
  ('\u{ad}', 0.55),
  // Punctuation.
  ('.', 0.8),
  (',', 0.8),
  (';', 0.3),
  (':', 0.3),
  // Arabic
  ('\u{60C}', 0.4),
  ('\u{6D4}', 0.4),
]

///|
/// A collection of owned or borrowed inline items, stored as parallel arrays
/// to avoid per-item tuple and wrapper allocations during linebreaking.
priv struct Items {
  idxs : Array[Int32]
  items : Array[InlineItem]
  owned : Array[Bool]
}

///|
/// Create empty items.
fn Items::new() -> Items {
  { idxs: [], items: [], owned: [], }
}

///|
/// Clear items while retaining backing array capacity for reuse.
fn Items::clear(self : Items) -> Unit {
  self.idxs.clear()
  self.items.clear()
  self.owned.clear()
}

///|
/// Push a new item with explicit ownership.
fn Items::push_raw(
  self : Items,
  idx : Int32,
  item : InlineItem,
  is_owned : Bool,
) -> Unit {
  self.idxs.push(idx)
  self.items.push(item)
  self.owned.push(is_owned)
}

///|
/// Push a new owned item.
fn Items::push_owned(self : Items, item : InlineItem, idx : Int32) -> Unit {
  self.push_raw(idx, item, true)
}

///|
/// Insert a new owned item at the start of the line.
fn Items::prepend(self : Items, item : InlineItem, idx : Int32) -> Unit {
  self.idxs.insert(0, idx)
  self.items.insert(0, item)
  self.owned.insert(0, true)
}

///|
/// The position of the first unskippable item.
fn Items::leading_pos(self : Items) -> Int32? {
  let items = self.items
  for i in 0..<items.length() {
    if !items.unsafe_get(i).is_skippable() {
      return Some(i)
    }
  }
  None
}

///|
/// The position of the last unskippable item.
fn Items::trailing_pos(self : Items) -> Int32? {
  let items = self.items
  for i = items.length() - 1; i >= 0; i = i - 1 {
    if !items.unsafe_get(i).is_skippable() {
      return Some(i)
    }
  }
  None
}

///|
/// Access the first unskippable item, if it is text.
fn Items::leading_text(self : Items) -> ShapedText? {
  guard self.leading_pos() is Some(i) else { return None }
  self.items.unsafe_get(i).text()
}

///|
/// Access the first unskippable item alongside its index, if it is text.
fn Items::leading_text_indexed(self : Items) -> (Int32, ShapedText)? {
  guard self.leading_pos() is Some(i) else { return None }
  guard self.items.unsafe_get(i).text() is Some(text) else { return None }
  Some((self.idxs.unsafe_get(i), text))
}

///|
/// Access the first unskippable item mutably, if it is text.
fn Items::leading_text_mut(self : Items) -> ShapedText? {
  guard self.leading_pos() is Some(i) else { return None }
  self.text_mut_at(i)
}

///|
/// Access the last unskippable item, if it is text.
fn Items::trailing_text(self : Items) -> ShapedText? {
  guard self.trailing_pos() is Some(i) else { return None }
  self.items.unsafe_get(i).text()
}

///|
/// Access the last unskippable item alongside its index, if it is text.
fn Items::trailing_text_indexed(self : Items) -> (Int32, ShapedText)? {
  guard self.trailing_pos() is Some(i) else { return None }
  guard self.items.unsafe_get(i).text() is Some(text) else { return None }
  Some((self.idxs.unsafe_get(i), text))
}

///|
/// Access the last unskippable item mutably, if it is text.
fn Items::trailing_text_mut(self : Items) -> ShapedText? {
  guard self.trailing_pos() is Some(i) else { return None }
  self.text_mut_at(i)
}

///|
fn Items::text_mut_at(self : Items, i : Int32) -> ShapedText? {
  guard self.items.unsafe_get(i) is Text(text) else { return None }
  if !self.owned.unsafe_get(i) {
    let text = text.clone()
    self.items[i] = Text(text)
    self.owned[i] = true
    Some(text)
  } else {
    Some(text)
  }
}

///|
/// Reorder the items starting at the given index to RTL.
fn Items::reorder(self : Items, from : Int32) -> Unit {
  let mut i = from
  let mut j = self.items.length() - 1
  while i < j {
    self.idxs.swap(i, j)
    self.items.swap(i, j)
    self.owned.swap(i, j)
    i += 1
    j -= 1
  }
}

///|
/// We use indices to remember the logical (as opposed to visual) order of
/// items. During line building, the items are stored in visual
/// (BiDi-reordered) order. When committing to a line and building its
/// frame, we sort by logical index.
///
/// Normal items have their position in `p.items` times two plus one, so
/// that there is always a space before the first, between two and after
/// the last one (for hyphens, `idx - 1` and `idx + 1`).
fn logical_index_from_item_index(i : Int32) -> Int32 {
  2 * i + 1
}
