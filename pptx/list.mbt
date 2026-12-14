// Lists (plan §3.4): bullet and numbered list items as paragraphs with
// PowerPoint's own bullets and numbers.
//
// The collector puts a list item's label into the item's first paragraph
// (see `Collector::walk`), so its lines and indents are measured with it:
// the first line starts at the label, the others at the margin. Here the
// label becomes the paragraph's marker: its character for a bullet list, or
// an automatic number when every label of the list reads as a number in one
// of PowerPoint's schemes. Any other label stays text, followed by a tab
// that takes the text to the margin.

///|
/// The bullet or number of a paragraph in a list.
#derive(Eq)
priv enum Marker {
  /// A list item's paragraph after its first.
  NoMarker
  /// A bullet character.
  Bullet(String, MarkerStyle)
  /// An automatic number in a scheme, counting from the number where the
  /// paragraph's numbering starts.
  Number(NumberScheme, Int32, MarkerStyle)
}

///|
/// How a marker differs from the text after it; `None` where it does not.
#derive(Eq)
priv struct MarkerStyle {
  font : String?
  /// What PowerPoint picks a substitute for `font` by.
  hints : FontHints?
  /// The marker's language, with `hints`.
  lang : String
  /// The size, in percent of the text's.
  size : Double?
  color : Rgba?
}

///|
/// The numbering schemes of PowerPoint that Typst's numbering patterns can
/// produce.
#derive(Eq)
priv enum NumberScheme {
  /// 1, 2, 3
  ArabicPlain
  /// 1., 2., 3.
  ArabicPeriod
  /// 1), 2), 3)
  ArabicParenR
  /// (1), (2), (3)
  ArabicParenBoth
  AlphaLcPeriod
  AlphaLcParenR
  AlphaLcParenBoth
  AlphaUcPeriod
  AlphaUcParenR
  AlphaUcParenBoth
  RomanLcPeriod
  RomanLcParenR
  RomanLcParenBoth
  RomanUcPeriod
  RomanUcParenR
  RomanUcParenBoth
  /// ①, ②, ③
  CircledPlain
}

///|
/// How a label writes its number.
priv enum Digits {
  Arabic
  RomanLower
  AlphaLower
  RomanUpper
  AlphaUpper
  Circled
}

///|
/// What surrounds a label's number.
#derive(Eq)
priv enum Punct {
  Plain
  Period
  ParenRight
  ParenBoth
}

///|
fn scheme_of(digits : Digits, punct : Punct) -> NumberScheme? {
  match (digits, punct) {
    (Arabic, Plain) => Some(ArabicPlain)
    (Arabic, Period) => Some(ArabicPeriod)
    (Arabic, ParenRight) => Some(ArabicParenR)
    (Arabic, ParenBoth) => Some(ArabicParenBoth)
    (AlphaLower, Period) => Some(AlphaLcPeriod)
    (AlphaLower, ParenRight) => Some(AlphaLcParenR)
    (AlphaLower, ParenBoth) => Some(AlphaLcParenBoth)
    (AlphaUpper, Period) => Some(AlphaUcPeriod)
    (AlphaUpper, ParenRight) => Some(AlphaUcParenR)
    (AlphaUpper, ParenBoth) => Some(AlphaUcParenBoth)
    (RomanLower, Period) => Some(RomanLcPeriod)
    (RomanLower, ParenRight) => Some(RomanLcParenR)
    (RomanLower, ParenBoth) => Some(RomanLcParenBoth)
    (RomanUpper, Period) => Some(RomanUcPeriod)
    (RomanUpper, ParenRight) => Some(RomanUcParenR)
    (RomanUpper, ParenBoth) => Some(RomanUcParenBoth)
    (Circled, Plain) => Some(CircledPlain)
    (AlphaLower | AlphaUpper | RomanLower | RomanUpper, Plain)
    | (Circled, Period | ParenRight | ParenBoth) => None
  }
}

///|
/// The punctuation around a label's number and the number's text.
fn split_label(label : String) -> (Punct, String) {
  let chars = label.trim(chars=" \u{A0}").to_owned().to_array()
  let n = chars.length()
  let inner = (start : Int32, end : Int32) => {
    String::from_array(chars[start:end].to_owned())
  }
  match chars {
    ['(', .., ')'] if n > 2 => (ParenBoth, inner(1, n - 1))
    [.., ')'] if n > 1 => (ParenRight, inner(0, n - 1))
    [.., '.'] if n > 1 => (Period, inner(0, n - 1))
    _ => (Plain, inner(0, n))
  }
}

///|
/// The value of a number written in `digits`. Letters go from `a` to `z`
/// only: after `z`, Typst counts `aa`, `ab` and PowerPoint `aa`, `bb`.
fn number_value(text : String, digits : Digits) -> Int32? {
  let chars = text.to_array()
  match digits {
    Arabic => {
      guard chars.length() is (1..<=9) && chars.all(c => c is ('0'..<='9')) else {
        return None
      }
      // Only the canonical spelling: "01" would show as "1".
      guard chars[0] != '0' || chars.length() == 1 else { return None }
      Some(chars.fold(init=0, (n, c) => n * 10 + (c.to_int() - '0'.to_int())))
    }
    AlphaLower | AlphaUpper => {
      let base = if digits is AlphaLower { 'a' } else { 'A' }
      guard chars is [c] && (c.to_int() - base.to_int()) is (0..<=25) else {
        return None
      }
      Some(c.to_int() - base.to_int() + 1)
    }
    RomanLower | RomanUpper => {
      let value = roman_value(text.to_lower())
      // Only the canonical spelling, in the case asked for.
      guard value is Some(n) &&
        (if digits is RomanUpper {
          to_roman(n).to_upper()
        } else {
          to_roman(n)
        }) ==
        text else {
        return None
      }
      value
    }
    Circled =>
      // ① to ⑩: PowerPoint's scheme may stop there.
      if chars is [c] && (c.to_int() - 0x2460) is (0..<=9) {
        Some(c.to_int() - 0x2460 + 1)
      } else {
        None
      }
  }
}

///|
/// The value of lowercase Roman numerals, read left to right.
fn roman_value(text : String) -> Int32? {
  let value = (c : Char) => {
    match c {
      'i' => 1
      'v' => 5
      'x' => 10
      'l' => 50
      'c' => 100
      'd' => 500
      'm' => 1000
      _ => 0
    }
  }
  let chars = text.to_array()
  let mut total = 0
  for i, c in chars {
    let v = value(c)
    guard v > 0 else { return None }
    if i + 1 < chars.length() && value(chars[i + 1]) > v {
      total -= v
    } else {
      total += v
    }
  }
  if total > 0 && total < 4000 {
    Some(total)
  } else {
    None
  }
}

///|
/// A number in lowercase Roman numerals, from 1 to 3999.
fn to_roman(n : Int32) -> String {
  let numerals = [
    (1000, "m"),
    (900, "cm"),
    (500, "d"),
    (400, "cd"),
    (100, "c"),
    (90, "xc"),
    (50, "l"),
    (40, "xl"),
    (10, "x"),
    (9, "ix"),
    (5, "v"),
    (4, "iv"),
    (1, "i"),
  ]
  let out = StringBuilder()
  let mut rest = n
  for numeral in numerals {
    let (value, text) = numeral
    while rest >= value {
      out.write_string(text)
      rest -= value
    }
  }
  out.to_string()
}

///|
/// The scheme that numbers a list's labels, and each label's number.
///
/// Every label must read as a number in the scheme, and the numbers must
/// increase. Where labels read in more than one scheme (`i`, `c`), the
/// scheme that counts in steps of one wins, then the one whose first
/// number is smallest.
fn numbering(labels : Array[String]) -> (NumberScheme, Array[Int32])? {
  let split = labels.map(split_label)
  guard split is [(punct, _), ..] && split.all(s => s.0 == punct) else {
    return None
  }
  let mut best : (NumberScheme, Array[Int32], Bool)? = None
  for
    digits in [Arabic, RomanLower, AlphaLower, RomanUpper, AlphaUpper, Circled] {
    guard scheme_of(digits, punct) is Some(scheme) else { continue }
    let values = []
    for s in split {
      guard number_value(s.1, digits) is Some(n) else { break }
      values.push(n)
    }
    // DrawingML numbers from 1 to 32767.
    guard values.length() == labels.length() &&
      values.all(n => n >= 1 && n <= 32767) &&
      (1).until(values.length()).all(i => values[i] > values[i - 1]) else {
      continue
    }
    let steps = (1)
      .until(values.length())
      .all(i => values[i] == values[i - 1] + 1)
    let better = match best {
      None => true
      Some((_, kept, kept_steps)) =>
        (steps && !kept_steps) || (steps == kept_steps && values[0] < kept[0])
    }
    if better {
      best = Some((scheme, values, steps))
    }
  }
  best.map(b => (b.0, b.1))
}

///|
/// The text of a label, in reading order.
fn label_text(label : Array[Item]) -> String {
  label.map(item => run_text(item.text)).join("").trim(chars=" ").to_owned()
}

///|
/// A numbered paragraph's scheme, its own number and its marker's style;
/// the numbering's start comes when the paragraph's box is known
/// (`number_starts`).
priv struct Numbered {
  scheme : NumberScheme
  number : Int32
  style : MarkerStyle
}

///|
/// Give the paragraphs in lists their markers, and those in term lists
/// their hanging indent. A label stays text, with a tab to the margin,
/// unless it is a single bullet character or one of its list's numbers in
/// the face of the text after it; so does the label of an item without
/// text, which PowerPoint would not show.
fn plan_markers(paragraphs : Array[Paragraph]) -> Array[Paragraph] {
  let paragraphs = align_terms(align_markers(paragraphs))
  // Each numbered list's labels, numbered together.
  let numbers : Array[(NumberScheme, Int32)?] = Array::make(
    paragraphs.length(),
    None,
  )
  let lists = group_indices(
    paragraphs,
    par => {
      match (par.list, par.label) {
        (Some({ list, kind: Numbered, .. }), [_, ..]) => Some(list)
        _ => None
      }
    },
    physical_equal,
  )
  for list in lists {
    if numbering(list.map(i => label_text(paragraphs[i].label)))
      is Some((scheme, values)) {
      for k, i in list {
        numbers[i] = Some((scheme, values[k]))
      }
    }
  }
  paragraphs.mapi((i, par) => {
    let plan = par.plan
    // A label outside a list (the walker lost its list) still stays text.
    guard par.list is Some(list) else {
      return if par.label is [_, ..] { label_as_text(par) } else { par }
    }
    guard par.label is [first, ..] else {
      return { ..par, plan: { ..plan, marker: Some(NoMarker), }, }
    }
    let label = run_style(first)
    let text = label_text(par.label)
    // PowerPoint draws a marker in the face of the text after it.
    let marks = match plan.pieces.iter().find_first(p => p is Run(_, _)) {
      Some(Run(_, after)) =>
        label.bold == after.bold && label.italic == after.italic
      _ => false
    }
    let style = marker_style(first, plan.pieces)
    match (list.kind, numbers[i]) {
      (Numbered, Some((scheme, number))) if marks =>
        {
          ..par,
          plan: { ..plan, marker: None, },
          numbered: Some({ scheme, number, style, }),
        }
      (Bullet, _) if marks && text.iter().count() == 1 =>
        { ..par, plan: { ..plan, marker: Some(Bullet(text, style)), }, }
      _ => label_as_text(par)
    }
  })
}

///|
/// A paragraph whose label is text before its own, with a tab that takes
/// the text to the margin.
fn label_as_text(par : Paragraph) -> Paragraph {
  let plan = par.plan
  let pieces = []
  let tab = if plan.pieces.is_empty() { "" } else { "\t" }
  // A label whose own paragraph is in another direction than its
  // paragraph's (`Tip:` in English in an Arabic list) is marked at its
  // ends as words are, to keep its punctuation on its side; one in the
  // list's is not, whatever the language of its words (`Tip` in English
  // and a colon in Arabic).
  let style = run_style(par.label[0])
  let mark = if par.label_rtl == plan.rtl {
    None
  } else if plan.rtl {
    Some("\u{200E}")
  } else {
    Some("\u{200F}")
  }
  if mark is Some(mark) {
    push_run(pieces, mark, mark_style(style))
  }
  push_run(pieces, label_text(par.label), style)
  if mark is Some(mark) {
    push_run(pieces, mark, mark_style(style))
  }
  if tab != "" {
    push_run(pieces, tab, style)
  }
  for piece in plan.pieces {
    match piece {
      Run(text, style) => push_run(pieces, text, style)
      LineBreak(_) | Math(_, _) => pieces.push(piece)
    }
  }
  { ..par, plan: { ..plan, marker: Some(NoMarker), pieces, }, }
}

///|
/// Give the paragraphs of each level of a list one indent: the widest
/// label's. Typst aligns numbers at their end by default, PowerPoint at
/// their start. Only paragraphs whose text starts at one margin, from one
/// side, share it: an item whose text Typst sets elsewhere (right-aligned
/// text in another direction than its list's) keeps its own.
fn align_markers(paragraphs : Array[Paragraph]) -> Array[Paragraph] {
  let indents = paragraphs.map(par => par.plan.indent)
  let levels = group_indices(
    paragraphs,
    par => {
      match (par.list, par.label) {
        (Some({ list, .. }), [_, ..]) =>
          Some((list, par.plan.level, par.plan.margin, par.plan.rtl))
        _ => None
      }
    },
    // Margins apart by rounding are one.
    (a, b) => {
      physical_equal(a.0, b.0) &&
      a.1 == b.1 &&
      (a.2 - b.2).abs() <= emu(position_tolerance) &&
      a.3 == b.3
    },
  )
  for level in levels {
    let indent = level.fold(init=indents[level[0]], (m, i) => {
      @cmp.minimum(m, indents[i])
    })
    for i in level {
      indents[i] = indent
    }
  }
  paragraphs.mapi((i, par) => {
    ..par,
    plan: { ..par.plan, indent: indents[i], },
  })
}

///|
/// The indices of the paragraphs with a key, grouped by key in the order
/// each key first appears.
fn[K] group_indices(
  paragraphs : Array[Paragraph],
  key : (Paragraph) -> K?,
  same : (K, K) -> Bool,
) -> Array[Array[Int32]] {
  let keys : Array[K] = []
  let groups : Array[Array[Int32]] = []
  for i, par in paragraphs {
    guard key(par) is Some(k) else { continue }
    match keys.search_by(other => same(other, k)) {
      Some(g) => groups[g].push(i)
      None => {
        keys.push(k)
        groups.push([i])
      }
    }
  }
  groups
}

///|
/// Give the one-line items of a term list the hanging indent of its
/// wrapped ones, so that they hang too when they wrap in PowerPoint.
fn align_terms(paragraphs : Array[Paragraph]) -> Array[Paragraph] {
  paragraphs.map(par => {
    guard par.container.kind is List(Terms) &&
      par.lines == 1 &&
      par.plan.margin == 0L &&
      paragraphs
      .iter()
      .find_first(other => {
        physical_equal(other.container, par.container) && other.plan.indent < 0L
      })
      is Some(hanging) else {
      return par
    }
    let margin = hanging.plan.margin
    { ..par, plan: { ..par.plan, margin, indent: par.plan.indent - margin, }, }
  })
}

///|
/// How a label's first item differs from the text after it.
fn marker_style(label : Item, pieces : Array[Piece]) -> MarkerStyle {
  let mark = run_style(label)
  guard pieces.iter().find_first(p => p is Run(_, _)) is Some(Run(_, text)) else {
    return {
      font: Some(mark.font),
      hints: mark.hints,
      lang: mark.lang,
      size: None,
      color: Some(mark.color),
    }
  }
  let percent = (mark.size / text.size * 100.0 * 10.0).round() / 10.0
  {
    font: if mark.font != text.font {
      Some(mark.font)
    } else {
      None
    },
    hints: if mark.font != text.font {
      mark.hints
    } else {
      None
    },
    lang: if mark.font != text.font {
      mark.lang
    } else {
      ""
    },
    // PowerPoint's bullets are 25% to 400% of the text's size.
    size: if (percent - 100.0).abs() < 0.5 {
      None
    } else {
      Some(@cmp.maximum(25.0, @cmp.minimum(400.0, percent)))
    },
    color: if mark.color != text.color {
      Some(mark.color)
    } else {
      None
    },
  }
}

///|
/// Where the numbering of each numbered paragraph of a box starts.
/// PowerPoint counts on through the paragraphs of a box at the same level
/// with the same scheme and start; deeper levels don't interrupt the
/// count. Elsewhere a paragraph starts a new count at its own number.
fn number_starts(paragraphs : ArrayView[Paragraph]) -> Array[Int32?] {
  // Per level, the scheme, start and next number of the count.
  let counts : Array[(NumberScheme, Int32, Int32)?] = Array::make(9, None)
  paragraphs
  .iter()
  .map(par => {
    let level = par.plan.level
    let (start, keep) = match par.numbered {
      Some({ scheme, number, .. }) => {
        let start = match counts[level] {
          Some((kept, start, next)) if kept == scheme && next == number => start
          _ => number
        }
        counts[level] = Some((scheme, start, number + 1))
        (Some(start), level + 1)
      }
      None => (None, if par.list is Some(_) { level } else { 0 })
    }
    for k in keep..<counts.length() {
      counts[k] = None
    }
    start
  })
  .to_array()
}
