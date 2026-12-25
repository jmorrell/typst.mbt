// Port of `typst-layout/src/inline/linebreak.rs` (line selection). The
// break opportunities themselves (`breakpoints`, `Breakpoint`, `Trim`) live
// in the `linebreak` package.

// Cost parameters.
//
// We choose higher costs than the Knuth-Plass paper (which would be 50)
// because it hyphenates way to eagerly in Typst otherwise. Could be related
// to the ratios coming out differently since Typst doesn't have the concept
// of glue, so things work a bit differently.

///|
const DEFAULT_HYPH_COST : Double = 135.0

///|
const DEFAULT_RUNT_COST : Double = 100.0

// Other parameters.

///|
const MIN_RATIO : Double = -1.0

///|
const MIN_APPROX_RATIO : Double = -0.5

///|
const BOUND_EPS : Double = 1.0e-3

///|
/// Breaks the text into lines.
fn linebreak(
  engine : @library.Engine,
  p : Preparation,
  width : @library.Abs,
) -> Array[Line] {
  match p.config.linebreaks {
    Simple => linebreak_simple(engine, p, width)
    Optimized => linebreak_optimized(engine, p, width)
  }
}

///|
/// Performs line breaking in simple first-fit style. This means that we
/// build lines greedily, always taking the longest possible line. This may
/// lead to very unbalanced line, but is fast and simple.
fn linebreak_simple(
  engine : @library.Engine,
  p : Preparation,
  width : @library.Abs,
) -> Array[Line] {
  let lines : Array[Line] = []
  let mut start = 0
  let mut last : (Line, Int32)? = None
  let (ends, kinds) = ensure_breakpoints(p)
  let cache = ItemMetricsCache::new(p.items.length())
  let bp_len = ends.length()
  for bi in 0..<bp_len {
    let end = ends.unsafe_get(bi)
    let breakpoint = kinds.unsafe_get(bi)
    // Compute the line and its size.
    let mut attempt = line(
      engine,
      p,
      start,
      end,
      breakpoint,
      lines.last(),
      cache~,
    )

    // If the line doesn't fit anymore, we push the last fitting attempt
    // into the stack and rebuild the line from the attempt's end. The
    // resulting line cannot be broken up further.
    if !width.fits(attempt.width) && last is Some((last_attempt, last_end)) {
      last = None
      lines.push(last_attempt)
      start = last_end
      attempt = line(engine, p, start, end, breakpoint, lines.last(), cache~)
    }

    // Finish the current line if there is a mandatory line break (i.e. due
    // to "\n") or if the line doesn't fit horizontally already since then
    // no shorter line will be possible.
    if breakpoint == Mandatory || !width.fits(attempt.width) {
      lines.push(attempt)
      start = end
      last = None
    } else {
      last = Some((attempt, end))
    }
  }
  if last is Some((line, _)) {
    lines.push(line)
  }
  lines
}

///|
/// Performs line breaking in optimized Knuth-Plass style. Here, we use more
/// context to determine the line breaks than in the simple first-fit style.
/// For example, we might choose to cut a line short even though there is
/// still a bit of space to improve the fit of one of the following lines.
/// The Knuth-Plass algorithm is based on the idea of "cost". A line which
/// has a very tight or very loose fit has a higher cost than one that is
/// just right. Ending a line with a hyphen incurs extra cost and endings two
/// successive lines with hyphens even more.
///
/// To find the layout with the minimal total cost the algorithm uses
/// dynamic programming: For each possible breakpoint, it determines the
/// optimal layout _up to that point_. It walks over all possible start
/// points for a line ending at that point and finds the one for which the
/// cost of the line plus the cost of the optimal layout up to the start
/// point (already computed and stored in dynamic programming table) is
/// minimal. The final result is simply the layout determined for the last
/// breakpoint at the end of text.
fn linebreak_optimized(
  engine : @library.Engine,
  p : Preparation,
  width : @library.Abs,
) -> Array[Line] {
  let metrics = CostMetrics::compute(p)
  let cache = ItemMetricsCache::new(p.items.length())

  // Determines the exact costs of a likely good layout through Knuth-Plass
  // with approximate metrics. We can use this cost as an upper bound to
  // prune the search space in our proper optimization pass below.
  let upper_bound = linebreak_optimized_approximate(
    engine, p, width, metrics, cache,
  )

  // Using the upper bound, perform exact optimized linebreaking.
  linebreak_optimized_bounded(engine, p, width, metrics, upper_bound, cache)
}

///|
/// An entry in the dynamic programming table for inline layout
/// optimization.
priv struct BoundedEntry {
  pred : Int32
  total : Double
  line : Line
  end : Int32
}

///|
/// Performs line breaking in optimized Knuth-Plass style, but with an upper
/// bound on the cost. This allows us to skip many parts of the search
/// space.
fn linebreak_optimized_bounded(
  engine : @library.Engine,
  p : Preparation,
  width : @library.Abs,
  metrics : CostMetrics,
  upper_bound : Double,
  cache : ItemMetricsCache,
) -> Array[Line] {
  // Dynamic programming table.
  let table : Array[BoundedEntry] = [
    { pred: 0, total: 0.0, line: Line::empty(), end: 0, },
  ]
  let mut active = 0
  let mut prev_end = 0
  let upper_eps = upper_bound + BOUND_EPS
  let min_ratio = metrics.min_ratio
  let half_font_size = p.config.font_size.div_by(2.0).to_raw()
  let (ends, kinds) = ensure_breakpoints(p)
  let bp_len = ends.length()
  let text = p.text
  let mut scratch = Items::new()
  for bi in 0..<bp_len {
    let end = ends.unsafe_get(bi)
    let breakpoint = kinds.unsafe_get(bi)
    let trim_end = trim_end_for_breakpoint(text, end, breakpoint)
    // Find the optimal predecessor (`best`, kept in locals to not allocate
    // an entry per candidate).
    let mut best_line : Line? = None
    let mut best_pred = 0
    let mut best_total = 0.0

    // A lower bound for the cost of all following line attempts.
    let mut has_lower_bound = false
    let mut line_lower_bound = 0.0
    let table_len = table.length()
    for pred_index in active..<table_len {
      let pred = table.unsafe_get(pred_index)
      let start = pred.end
      let unbreakable = prev_end == start

      // If the minimum cost we've established for the line is already too
      // much, skip this attempt.
      if has_lower_bound && pred.total + line_lower_bound > upper_eps {
        continue
      }

      // Build the line, reusing `scratch` (swapped out only when kept).
      let attempt = line_with_trim_into(
        engine,
        p,
        start,
        end,
        breakpoint,
        trim_end,
        Some(pred.line),
        scratch,
        cache~,
      )

      // Determine the cost of the line and its stretch ratio.
      let line_cost = ratio_and_cost(
        half_font_size,
        metrics,
        width,
        pred.line,
        attempt,
        breakpoint,
        unbreakable,
        cache,
      )
      let line_ratio = cache.last_ratio

      // If the line is overfull, we adjust the set of active candidate line
      // starts. This is the case if
      // - justification is on, but we'd need to shrink too much
      // - justification is off and the line just doesn't fit
      //
      // If this is the earliest breakpoint in the active set
      // (active == i), remove it from the active set. If there is an
      // earlier one (active < i), then the logically shorter line was in
      // fact longer (can happen with negative spacing) and we can't trim
      // the active set just yet.
      if line_ratio < min_ratio && active == pred_index {
        active += 1
      }

      // The total cost of this line and its chain of predecessors.
      let total = pred.total + line_cost

      // If the line is already underfull (`line_ratio > 0`), any shorter
      // slice of the line will be even more underfull. So it'll only get
      // worse from here and further attempts would also have a cost
      // exceeding `bound`. There is one exception: When the line has
      // negative spacing, we can't know for sure, so we don't assign the
      // lower bound in that case.
      if line_ratio > 0.0 &&
        !has_lower_bound &&
        !attempt.has_negative_width_items() {
        has_lower_bound = true
        line_lower_bound = line_cost
      }

      // If the cost already exceeds the upper bound, we don't need to
      // integrate this result into the table.
      if total > upper_eps {
        continue
      }

      // If this attempt is better than what we had before, take it!
      let better = best_line is None || best_total >= total
      if better {
        scratch = match best_line {
          Some(prev_best) => prev_best.items
          None => Items::new()
        }
        best_line = Some(attempt)
        best_pred = pred_index
        best_total = total
      }
    }

    // If this is a mandatory break, all breakpoints before this one become
    // inactive since no line can span over the mandatory break.
    if breakpoint == Mandatory {
      active = table.length()
    }
    if best_line is Some(line) {
      table.push({ pred: best_pred, total: best_total, line, end, })
    }
    prev_end = end
  }

  // Retrace the best path.
  let lines = []
  let mut idx = table.length() - 1

  // This should only happen if our bound was faulty. Which shouldn't
  // happen!
  if table[idx].end != p.text.len() {
    return linebreak_optimized_bounded(
      engine, p, width, metrics, @double.infinity, cache,
    )
  }
  while idx != 0 {
    let entry = table.unsafe_get(idx)
    lines.push(entry.line)
    idx = entry.pred
  }
  lines.rev_in_place()
  lines
}

///|
/// An entry in the approximate dynamic programming table.
priv struct ApproxEntry {
  pred : Int32
  total : Double
  end : Int32
  unbreakable : Bool
  breakpoint : @linebreak.Breakpoint
}

///|
/// Trim trailing whitespace ending at `end`, returning the absolute byte
/// offset within `text` (without allocating a closure or slice).
fn trim_end_whitespace_pos(text : Utf8Slice, end : Int32) -> Int32 {
  let base = text.start
  if text.src.ascii {
    let s = text.src.s
    let mut pos = end
    while pos > 0 {
      let cp = s.code_unit_at(base + pos - 1).to_int()
      if !(cp == 0x20 || (cp >= 0x09 && cp <= 0x0D)) {
        break
      }
      pos -= 1
    }
    return pos
  }
  let cps = text.src.cps
  let mut pos = end
  while pos > 0 {
    let mut j = pos - 1
    while j > 0 && cps.unsafe_get(base + j) < 0 {
      j -= 1
    }
    let cp = cps.unsafe_get(base + j)
    let is_ws = if cp < 0x80 {
      cp == 0x20 || (cp >= 0x09 && cp <= 0x0D)
    } else {
      @unicode.is_whitespace(char_of(cp))
    }
    if !is_ws {
      break
    }
    pos = j
  }
  pos
}

///|
/// Runs the normal Knuth-Plass algorithm, but instead of building proper
/// lines (which is costly) to determine costs, it determines approximate
/// costs using cumulative arrays.
///
/// This results in a likely good inline layouts, for which we then compute
/// the exact cost. This cost is an upper bound for proper optimized
/// linebreaking. We can use it to heavily prune the search space.
fn linebreak_optimized_approximate(
  engine : @library.Engine,
  p : Preparation,
  width : @library.Abs,
  metrics : CostMetrics,
  cache : ItemMetricsCache,
) -> Double {
  // Determine the cumulative estimation metrics.
  let estimates = Estimates::compute(p)
  let widths = estimates.widths.summed
  let stretchability = estimates.stretchability.summed
  let shrinkability = estimates.shrinkability.summed
  let justifiables = estimates.justifiables.summed
  let config_justify = p.config.justify
  let min_ratio = metrics.min_ratio
  let half_font_size = p.config.font_size.div_by(2.0).to_raw()
  let approx_hyph = metrics.approx_hyphen_width

  // Dynamic programming table.
  let table : Array[ApproxEntry] = [
    { pred: 0, total: 0.0, end: 0, unbreakable: false, breakpoint: Mandatory, },
  ]
  let mut active = 0
  let mut prev_end = 0
  let (ends, kinds) = ensure_breakpoints(p)
  let bp_len = ends.length()
  let text = p.text
  for bi in 0..<bp_len {
    let end = ends.unsafe_get(bi)
    let breakpoint = kinds.unsafe_get(bi)
    let is_hyph = breakpoint.is_hyphen()
    let justify = config_justify && breakpoint != Mandatory
    let end_ws_pos = trim_end_whitespace_pos(text, end)
    // Find the optimal predecessor (`best`, kept in locals to not allocate
    // an entry per candidate).
    let mut has_best = false
    let mut best_pred = 0
    let mut best_total = 0.0
    let mut best_unbreakable = false
    let table_len = table.length()
    for pred_index in active..<table_len {
      let pred = table.unsafe_get(pred_index)
      let start = pred.end
      let unbreakable = prev_end == start

      // We don't really know whether the line naturally ends with a dash
      // here, so we can miss that case, but it's ok, since all of this
      // just an estimate.
      let consecutive_dash = pred.breakpoint.is_hyphen() && is_hyph

      // Estimate how much the line's spaces would need to be stretched to
      // make it the desired width. We trim at the end to not take into
      // account trailing spaces. This is, again, only an approximation of
      // the real behaviour of `line`.
      let trimmed_end = if end_ws_pos > start { end_ws_pos } else { start }
      let est_w = (if trimmed_end == 0 {
          @library.Abs::zero()
        } else {
          widths.unsafe_get(trimmed_end - 1)
        }) -
        (if start == 0 {
          @library.Abs::zero()
        } else {
          widths.unsafe_get(start - 1)
        }) +
        (if is_hyph { approx_hyph } else { @library.Abs::zero() })
      let est_stretch = (if trimmed_end == 0 {
          @library.Abs::zero()
        } else {
          stretchability.unsafe_get(trimmed_end - 1)
        }) -
        (if start == 0 {
          @library.Abs::zero()
        } else {
          stretchability.unsafe_get(start - 1)
        })
      let est_shrink = (if trimmed_end == 0 {
          @library.Abs::zero()
        } else {
          shrinkability.unsafe_get(trimmed_end - 1)
        }) -
        (if start == 0 {
          @library.Abs::zero()
        } else {
          shrinkability.unsafe_get(start - 1)
        })
      let est_just = (if trimmed_end == 0 {
          0
        } else {
          justifiables.unsafe_get(trimmed_end - 1)
        }) -
        (if start == 0 { 0 } else { justifiables.unsafe_get(start - 1) })
      let line_ratio = raw_ratio(
        half_font_size, width, est_w, est_stretch, est_shrink, est_just,
      )

      // Determine the line's cost.
      let line_cost = raw_cost(
        metrics, breakpoint, line_ratio, justify, unbreakable, consecutive_dash,
        true,
      )

      // Adjust the set of active breakpoints.
      // See `linebreak_optimized` for details.
      if line_ratio < min_ratio && active == pred_index {
        active += 1
      }

      // The total cost of this line and its chain of predecessors.
      let total = pred.total + line_cost

      // If this attempt is better than what we had before, take it!
      let better = !has_best || best_total >= total
      if better {
        has_best = true
        best_pred = pred_index
        best_total = total
        best_unbreakable = unbreakable
      }
    }

    // If this is a mandatory break, all breakpoints before this one become
    // inactive.
    if breakpoint == Mandatory {
      active = table.length()
    }
    if has_best {
      table.push({
        pred: best_pred,
        total: best_total,
        end,
        unbreakable: best_unbreakable,
        breakpoint,
      })
    }
    prev_end = end
  }

  // Retrace the best path.
  let indices = []
  let mut idx = table.length() - 1
  while idx != 0 {
    indices.push(idx)
    idx = table[idx].pred
  }
  let mut pred = Line::empty()
  let mut scratch = Items::new()
  let mut start = 0
  let mut exact = 0.0

  // The cost that we optimized was only an approximate cost, so the layout
  // we got here is only likely to be good, not guaranteed to be the best.
  // We now computes its exact cost as that gives us a sound upper bound for
  // the proper optimization pass.
  for k = indices.length() - 1; k >= 0; k = k - 1 {
    let { end, breakpoint, unbreakable, .. } = table.unsafe_get(
      indices.unsafe_get(k),
    )
    let trim_end = trim_end_for_breakpoint(text, end, breakpoint)
    let attempt = line_with_trim_into(
      engine,
      p,
      start,
      end,
      breakpoint,
      trim_end,
      Some(pred),
      scratch,
      cache~,
    )
    let line_cost = ratio_and_cost(
      half_font_size, metrics, width, pred, attempt, breakpoint, unbreakable,
      cache,
    )
    let ratio = cache.last_ratio

    // If approximation produces a valid layout without too much shrinking,
    // exact layout is guaranteed to find the same layout. If, however, the
    // line is overfull, we do not have this guarantee. Then, our bound
    // becomes useless and actively harmful (it could be lower than what
    // optimal layout produces). Thus, we immediately bail with an infinite
    // bound in this case.
    if ratio < min_ratio {
      return @double.infinity
    }
    scratch = pred.items
    pred = attempt
    start = end
    exact += line_cost
  }
  exact
}

///|
/// Compute the stretch ratio (stored in `cache.last_ratio`) and return the
/// cost of a line without heap-allocating a result struct.
fn ratio_and_cost(
  half_font_size : Double,
  metrics : CostMetrics,
  available_width : @library.Abs,
  pred : Line,
  attempt : Line,
  breakpoint : @linebreak.Breakpoint,
  unbreakable : Bool,
  cache : ItemMetricsCache,
) -> Double {
  let mut delta = available_width - attempt.width
  if delta.approx_eq(@library.Abs::zero()) {
    delta = @library.Abs::zero()
  }
  let adjustability = if delta >= @library.Abs::zero() {
    attempt.stretchability_cached(cache)
  } else {
    attempt.shrinkability_cached(cache)
  }
  let mut ratio = delta.to_raw() /
    adjustability.max(@library.Abs::zero()).to_raw()
  if ratio.is_nan() {
    ratio = 0.0
  }
  if ratio > 1.0 {
    let justifiables = attempt.justifiables_cached(cache)
    let extra_stretch = (delta - adjustability).div_by(
      (if justifiables > 1 { justifiables } else { 1 }).to_double(),
    )
    ratio = 1.0 + extra_stretch.to_raw() / half_font_size
  }
  let ratio = f64_clamp(ratio, MIN_RATIO - 1.0, 10.0)
  cache.last_ratio = ratio
  raw_cost(
    metrics,
    breakpoint,
    ratio,
    attempt.justify,
    unbreakable,
    pred.dash is Some(_) && attempt.dash is Some(_),
    false,
  )
}

///|
/// Determine the stretch ratio for a line given raw metrics.
///
/// - A ratio less than [`CostMetrics::min_ratio`] indicates an overfull
///   line.
/// - A negative ratio indicates a line that needs shrinking.
/// - A ratio of zero indicates a perfect line.
/// - A positive ratio indicates a line that needs stretching.
fn raw_ratio(
  half_font_size : Double,
  available_width : @library.Abs,
  line_width : @library.Abs,
  stretchability : @library.Abs,
  shrinkability : @library.Abs,
  justifiables : Int32,
) -> Double {
  // Determine how much the line's spaces would need to be stretched to make
  // it the desired width.
  let mut delta = available_width - line_width

  // Avoid possible floating point errors in previous calculation.
  if delta.approx_eq(@library.Abs::zero()) {
    delta = @library.Abs::zero()
  }

  // Determine how much stretch or shrink is natural.
  let adjustability = if delta >= @library.Abs::zero() {
    stretchability
  } else {
    shrinkability
  }

  // Observations:
  // - `delta` is negative for a line that needs shrinking and positive for
  //   a line that needs stretching.
  // - `adjustability` must be non-negative to make sense.
  // - `ratio` inherits the sign of `delta`.
  let mut ratio = delta.to_raw() /
    adjustability.max(@library.Abs::zero()).to_raw()

  // The most likely cause of a NaN result is that `delta` was zero. This
  // often happens with monospace fonts and CJK texts. It means that the
  // line already fits perfectly, so `ratio` should be zero then.
  if ratio.is_nan() {
    ratio = 0.0
  }

  // If the ratio exceeds 1, we should stretch above the natural
  // stretchability using justifiables.
  if ratio > 1.0 {
    // We should stretch the line above its stretchability. Now calculate
    // the extra amount. Also, don't divide by zero.
    let extra_stretch = (delta - adjustability).div_by(
      (if justifiables > 1 { justifiables } else { 1 }).to_double(),
    )
    // Normalize the amount by half the em size.
    ratio = 1.0 + extra_stretch.to_raw() / half_font_size
  }

  // The min value must be < MIN_RATIO, but how much smaller doesn't matter
  // since overfull lines have hard-coded huge costs anyway.
  //
  // The max value is clamped to 10 since it doesn't really matter whether a
  // line is stretched 10x or 20x.
  f64_clamp(ratio, MIN_RATIO - 1.0, 10.0)
}

///|
/// Rust's `f64::clamp`.
fn f64_clamp(x : Double, min : Double, max : Double) -> Double {
  let mut x = x
  if x < min {
    x = min
  }
  if x > max {
    x = max
  }
  x
}

///|
/// Scalar construction (NaN becomes zero).
fn scalar_new(x : Double) -> Double {
  if x.is_nan() {
    0.0
  } else {
    x
  }
}

///|
/// Compute the cost of a line given raw metrics.
///
/// This mostly follows the formula in the Knuth-Plass paper, but there are
/// some adjustments.
fn raw_cost(
  metrics : CostMetrics,
  breakpoint : @linebreak.Breakpoint,
  ratio : Double,
  justify : Bool,
  unbreakable : Bool,
  consecutive_dash : Bool,
  approx : Bool,
) -> Double {
  // Determine the stretch/shrink cost of the line.
  let badness = if ratio < metrics.min_ratio_for(approx) {
    // Overfull line always has maximum cost.
    1_000_000.0
  } else if breakpoint != Mandatory || justify || ratio < 0.0 {
    // If the line shall be justified or needs shrinking, it has normal
    // badness with cost 100|ratio|^3. We limit the ratio to 10 as to not
    // get to close to our maximum cost.
    let r = scalar_new(ratio.abs())
    100.0 * scalar_new(r * (r * r))
  } else {
    // If the line shouldn't be justified and doesn't need shrink, we don't
    // pay any cost.
    0.0
  }

  // Compute penalties.
  let mut penalty = 0.0

  // Penalize runts (lone words before a mandatory break / at the end).
  if unbreakable && breakpoint == Mandatory {
    penalty += metrics.runt_cost
  }

  // Penalize hyphenation.
  if breakpoint is Hyphen(l, r) {
    // We penalize hyphenations close to the edges of the word (< LIMIT
    // chars) extra. For each step of distance from the limit, we add 15% to
    // the cost.
    let limit = 5
    let steps = (if l < limit { limit - l } else { 0 }) +
      (if r < limit { limit - r } else { 0 })
    let extra = 0.15 * steps.to_double()
    penalty += (1.0 + extra) * metrics.hyph_cost
  }

  // Penalize two consecutive dashes extra (not necessarily hyphens).
  // Knuth-Plass does this separately after the squaring, with a higher
  // cost, but I couldn't find any explanation as to why.
  if consecutive_dash {
    penalty += metrics.hyph_cost
  }

  // From the Knuth-Plass Paper: $ (1 + beta_j + pi_j)^2 $.
  //
  // We add one to minimize the number of lines when everything else is more
  // or less equal.
  let base = scalar_new(1.0 + badness + penalty)
  scalar_new(base * base)
}

///|
/// Convert a library language tag to a hypher language if it is 2 ASCII bytes.
fn lang_to_hypher(lang : @library.Lang) -> @hypher.Lang? {
  let s = lang.as_str()
  if utf8_str_len(s) != 2 {
    return None
  }
  @hypher.Lang::from_iso(s)
}

///|
/// Ensure breakpoints are computed and return `(ends, kinds)`.
fn ensure_breakpoints(
  p : Preparation,
) -> (Array[Int32], Array[@linebreak.Breakpoint]) {
  match p.breakpoints {
    Some(all) => all
    None => {
      let est_bps = p.text.len() / 4 + 4
      let ends = Array(capacity=est_bps)
      let kinds = Array(capacity=est_bps)
      let hyphenate = p.config.hyphenate != Some(false)
      let cj = p.config.lang is Some(lang) && lang.as_str() is ("zh" | "ja")
      let fixed_lang = p.config.lang.map(lang_to_hypher)
      let fixed_hyph = p.config.hyphenate
      let mut last_lang_styles : @library.StyleChain? = None
      let mut last_lang : @hypher.Lang? = None
      let mut last_hyph_styles : @library.StyleChain? = None
      let mut last_hyph = false
      @linebreak.breakpoints(
        p.text.to_string(),
        cj~,
        hyphenate~,
        lang_at=offset => {
          match fixed_lang {
            Some(l) => l
            None => {
              let (_, _, item) = p.get(offset)
              guard item.text() is Some(text) else { return None }
              let styles = text.styles
              if last_lang_styles is Some(s) && physical_equal(s, styles) {
                last_lang
              } else {
                let l = lang_to_hypher(@library.TextElem::lang_in(styles))
                last_lang_styles = Some(styles)
                last_lang = l
                l
              }
            }
          }
        },
        hyphenate_at=offset => {
          match fixed_hyph {
            Some(v) => v
            None => {
              let (_, _, item) = p.get(offset)
              match item.text() {
                Some(text) => {
                  let styles = text.styles
                  if last_hyph_styles is Some(s) && physical_equal(s, styles) {
                    last_hyph
                  } else {
                    let h = match @library.TextElem::hyphenate_in(styles) {
                      Custom(v) => v
                      Auto => p.config.justify
                    }
                    last_hyph_styles = Some(styles)
                    last_hyph = h
                    h
                  }
                }
                None => false
              }
            }
          }
        },
        (end, breakpoint) => {
          ends.push(end)
          kinds.push(breakpoint)
        },
      )
      let all = (ends, kinds)
      p.breakpoints = Some(all)
      all
    }
  }
}

///|
/// Resolved metrics relevant for cost computation.
priv struct CostMetrics {
  min_ratio : Double
  min_approx_ratio : Double
  approx_hyphen_width : @library.Abs
  hyph_cost : Double
  runt_cost : Double
}

///|
/// Compute shared metrics for inline layout optimization.
fn CostMetrics::compute(p : Preparation) -> CostMetrics {
  {
    // When justifying, we may stretch spaces below their natural width.
    min_ratio: if p.config.justify {
      MIN_RATIO
    } else {
      0.0
    },
    min_approx_ratio: if p.config.justify {
      MIN_APPROX_RATIO
    } else {
      0.0
    },
    // Approximate hyphen width for estimates.
    approx_hyphen_width: @library.Em::new(0.33).at(p.config.font_size),
    // Costs.
    hyph_cost: DEFAULT_HYPH_COST * p.config.costs.hyphenation().get(),
    runt_cost: DEFAULT_RUNT_COST * p.config.costs.runt().get(),
  }
}

///|
/// The minimum line ratio we allow for shrinking. For approximate layout,
/// we allow less because otherwise we get an invalid layout fairly often,
/// which makes our bound useless.
fn CostMetrics::min_ratio_for(self : CostMetrics, approx : Bool) -> Double {
  if approx {
    self.min_approx_ratio
  } else {
    self.min_ratio
  }
}

///|
/// Estimated line metrics.
///
/// Allows to get a quick estimate of a metric for a line between two byte
/// positions.
priv struct Estimates {
  widths : CumulativeVec
  stretchability : CumulativeVec
  shrinkability : CumulativeVec
  justifiables : CumulativeIntVec
}

///|
/// Compute estimations for approximate Knuth-Plass layout.
fn Estimates::compute(p : Preparation) -> Estimates {
  let cap = p.text.len()
  let widths = CumulativeVec::with_capacity(cap)
  let stretchability = CumulativeVec::with_capacity(cap)
  let shrinkability = CumulativeVec::with_capacity(cap)
  let justifiables = CumulativeIntVec::with_capacity(cap)
  for entry in p.items {
    let (start, end, item) = entry
    if item is Text(shaped) {
      for g in shaped.glyphs.kept() {
        let byte_len = g.range_end - g.range_start
        let a = g.adjustability
        widths.push(byte_len, g.x_advance.at(g.size))
        stretchability.push(
          byte_len,
          (a.stretch_left + a.stretch_right).at(g.size),
        )
        shrinkability.push(
          byte_len,
          (a.shrink_left + a.shrink_right).at(g.size),
        )
        justifiables.push(byte_len, if g.is_justifiable() { 1 } else { 0 })
      }
    } else {
      widths.push(end - start, item.natural_width())
    }
    widths.adjust(end)
    stretchability.adjust(end)
    shrinkability.adjust(end)
    justifiables.adjust(end)
  }
  { widths, stretchability, shrinkability, justifiables, }
}

///|
/// An accumulative array of a metric.
priv struct CumulativeVec {
  mut total : @library.Abs
  summed : Array[@library.Abs]
}

///|
/// Create a new instance with the given capacity.
fn CumulativeVec::with_capacity(capacity : Int32) -> CumulativeVec {
  let total = @library.Abs::zero()
  let summed = Array(capacity=capacity + 1)
  summed.push(total)
  { total, summed, }
}

///|
/// Adjust to cover the given byte length.
fn CumulativeVec::adjust(self : CumulativeVec, len : Int32) -> Unit {
  if len < self.summed.length() {
    self.summed.truncate(len)
  } else {
    while self.summed.length() < len {
      self.summed.push(self.total)
    }
  }
}

///|
/// Adds a new segment with the given byte length and metric.
fn CumulativeVec::push(
  self : CumulativeVec,
  byte_len : Int32,
  metric : @library.Abs,
) -> Unit {
  let total = self.total + metric
  self.total = total
  if byte_len == 1 {
    self.summed.push(total)
  } else {
    for _ in 0..<byte_len {
      self.summed.push(total)
    }
  }
}

///|
/// An accumulative array of an integer metric.
priv struct CumulativeIntVec {
  mut total : Int32
  summed : Array[Int32]
}

///|
fn CumulativeIntVec::with_capacity(capacity : Int32) -> CumulativeIntVec {
  let summed = Array(capacity=capacity + 1)
  summed.push(0)
  { total: 0, summed, }
}

///|
fn CumulativeIntVec::adjust(self : CumulativeIntVec, len : Int32) -> Unit {
  if len < self.summed.length() {
    self.summed.truncate(len)
  } else {
    while self.summed.length() < len {
      self.summed.push(self.total)
    }
  }
}

///|
fn CumulativeIntVec::push(
  self : CumulativeIntVec,
  byte_len : Int32,
  metric : Int32,
) -> Unit {
  let total = self.total + metric
  self.total = total
  if byte_len == 1 {
    self.summed.push(total)
  } else {
    for _ in 0..<byte_len {
      self.summed.push(total)
    }
  }
}
