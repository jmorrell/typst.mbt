// Equations as PowerPoint's: OMML structures (ECMA-376 Part 1, §22.1)
// read from the math elements of an equation's body.
//
// Typst lays an equation out from the same elements (`resolve_equation`),
// so the structures follow its decisions: which attachments are limits,
// which letters are upright, bold or double-struck, where a fraction's
// parentheses go. Only the frame knows the styles from outside the
// equation, and show rules may change what is drawn, so the formula is
// checked against the characters Typst drew (`MathCheck`); an equation it
// does not match stays text.

///|
/// An equation in PowerPoint's structures, each of which an OMML element
/// writes (see `omml.mbt`).
#derive(Eq)
priv enum Formula {
  /// Pieces side by side.
  Row(Array[Formula])
  Chars(MathRun)
  Frac(Formula, Formula, FracKind)
  /// Attachments to the right of a base (`m:sSub`, `m:sSup`, `m:sSubSup`).
  Scripts(Formula, sub~ : Formula?, sup~ : Formula?)
  /// Attachments to the left of a base (`m:sPre`).
  PreScripts(Formula, sub~ : Formula?, sup~ : Formula?)
  /// Limits under and over a base (`m:limLow`, `m:limUpp`).
  Limits(Formula, under~ : Formula?, over~ : Formula?)
  /// A large operator, its limits under and over it or beside it, and what
  /// it applies to (`m:nary`).
  Nary(String, sub~ : Formula?, sup~ : Formula?, limits~ : Bool, Formula)
  /// An operator's name and what it applies to (`m:func`).
  Func(Formula, Formula)
  /// Parts between delimiters, with a separator between them (`m:d`).
  /// An empty delimiter is none. `settable`: the element whose default
  /// delimiters they are, which set rules from outside the equation may
  /// change.
  Delim(
    open~ : String,
    close~ : String,
    sep~ : String,
    Array[Formula],
    settable~ : Settable,
  )
  /// A root with its index (`m:rad`).
  Radical(Formula?, Formula)
  /// Rows of cells (`m:m`).
  Matrix(Array[Array[Formula]], ParAlign)
  /// Lines aligned at their alignment points (`m:eqArr`).
  Aligned(Array[Formula])
  /// An accent over a base (`m:acc`).
  Accent(String, Formula)
  /// A line over or under a base (`m:bar`).
  Bar(Formula, top~ : Bool)
  /// A stretched character over or under a base (`m:groupChr`).
  Brace(String, Formula, top~ : Bool)
  /// Lines struck through a base (`m:borderBox`): rising, falling.
  Cancel(Formula, up~ : Bool, down~ : Bool)
  /// Where the lines of `Lines` align.
  AlignPoint
  /// A formula Typst sets at another size than what is around it (a
  /// fraction's parts, scripts, cells, `script(..)`): an argument says so
  /// (`m:argSz`), a piece of a row is a box that does (`m:box`).
  Sized(@library.MathSize, Formula)
  /// A formula Typst lays out and does not draw (`hide`): a phantom, which
  /// takes its room (`m:phant` with `m:show` off).
  Hidden(Formula)
}

///|
#derive(Eq)
priv enum FracKind {
  Bar
  Skewed
  Linear
  /// A binomial's.
  NoBar
}

///|
/// Text of an equation in one look.
#derive(Eq)
priv struct MathRun {
  text : String
  look : MathLook
  /// The colour that the equation sets; `None` for the equation's.
  color : Rgba?
  /// The characters Typst draws for it (`to_style`).
  drawn : String
}

///|
/// How an equation's text is set.
#derive(Eq)
priv enum MathLook {
  /// Characters that look alike in every style: operators, punctuation.
  Any
  /// OMML's default: letters in italic, the rest upright.
  Default
  Styled(MathFace, bold~ : Bool, italic~ : Bool)
  /// Text rather than math (`m:nor`): upright and spaced as written.
  Text
  /// A style OMML has none of (Arabic letter forms, Hebrew): the
  /// characters of the style, upright.
  Literal
}

///|
/// The element whose default delimiters a `Delim` has, if any.
#derive(Eq)
priv enum Settable {
  Fixed
  Mat
  Vec
  Cases
}

///|
/// OMML's scripts (`m:scr`).
#derive(Eq)
priv enum MathFace {
  Roman
  Script
  Fraktur
  DoubleStruck
  SansSerif
  Monospace
}

///|
/// The look of two runs as one, if they can be one. A character that no
/// style changes joins only a run in OMML's default look: an operator in a
/// normal-text (`m:nor`) or bold run would not be spaced, or drawn, as Typst
/// draws it.
fn MathLook::merge(self : MathLook, other : MathLook) -> MathLook? {
  match (self, other) {
    (Any, Any | Default) | (Default, Any) => Some(other.or_default(self))
    (Any, _) | (_, Any) => None
    (a, b) if a == b => Some(a)
    _ => None
  }
}

///|
fn MathLook::or_default(self : MathLook, other : MathLook) -> MathLook {
  if self is Default {
    Default
  } else {
    other
  }
}

///|
/// The look of a character in Typst's style, and the character that look
/// shows.
fn math_look(c : Char, style : @library.MathStyle) -> (MathLook, String) {
  let styled = @library.to_style(c, style)
  let plain = c.to_string()
  // A character that no style changes.
  if styled == plain &&
    @library.to_style(c, Italic) == plain &&
    @library.to_style(c, Bold) == plain &&
    @library.to_style(c, DoubleStruck) == plain {
    return (Any, plain)
  }
  // OMML's default shows what Typst's italic does: Latin letters and
  // lowercase Greek in italic, the rest as it is. (Word sets capital Greek
  // upright.)
  let italic = @library.to_style(c, Italic)
  if styled == italic &&
    (italic == plain || c is ('a'..<='z' | 'A'..<='Z' | 'α'..<='ω')) {
    return (Default, plain)
  }
  let look : MathLook = match style {
    Plain => Styled(Roman, bold=false, italic=false)
    Bold => Styled(Roman, bold=true, italic=false)
    Italic => Styled(Roman, bold=false, italic=true)
    BoldItalic => Styled(Roman, bold=true, italic=true)
    Script | Chancery | Roundhand => Styled(Script, bold=false, italic=false)
    BoldScript | BoldChancery | BoldRoundhand =>
      Styled(Script, bold=true, italic=false)
    Fraktur => Styled(Fraktur, bold=false, italic=false)
    BoldFraktur => Styled(Fraktur, bold=true, italic=false)
    SansSerif => Styled(SansSerif, bold=false, italic=false)
    SansSerifBold => Styled(SansSerif, bold=true, italic=false)
    SansSerifItalic => Styled(SansSerif, bold=false, italic=true)
    SansSerifBoldItalic => Styled(SansSerif, bold=true, italic=true)
    Monospace => Styled(Monospace, bold=false, italic=false)
    DoubleStruck => Styled(DoubleStruck, bold=false, italic=false)
    // OMML has no italic double-struck letters.
    DoubleStruckItalic => Literal
    Isolated | Initial | Tailed | Stretched | Looped | Hebrew => Literal
  }
  // OMML styles Latin letters and digits, and Greek in its roman faces;
  // other characters are as Typst styled them (`bb(pi)`, `planck`).
  let ascii = c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9')
  let greek = c
    is ('Α'..<='Ω' | 'α'..<='ω' | 'ϑ' | 'ϕ' | 'ϖ' | 'ϰ' | 'ϱ' | 'ϵ')
  match look {
    Styled(Roman, ..) if ascii || greek => (look, plain)
    Styled(_, ..) if ascii => (look, plain)
    _ => (Literal, styled)
  }
}

///|
/// A piece of a row while it is read: what it is, its class, and whether
/// it is an operator that takes what follows it.
priv struct Atom {
  node : Formula
  class : @unicode.MathClass?
  head : Head
  /// Whether a space in the source beside it is kept (upstream's
  /// `MathItem::is_spaced`): text, unlike a symbol, is spaced.
  spaced : Bool
}

///|
priv enum Head {
  NoHead
  /// A line break.
  Break
  /// A large operator (`Formula::Nary` with an empty operand).
  NaryHead
  /// An operator's name (`op`), which takes the piece after it.
  FuncHead
  /// Weak spacing, which a row's edges and other weak spacing absorb.
  WeakSpace
  /// Spacing that is not weak.
  FixedSpace
  /// A space in the source, in script size or not: kept only between
  /// pieces that Typst spaces (`keeps_space`).
  SourceSpace(script~ : Bool)
}

///|
/// Reads an equation's body.
priv struct MathReader {
  /// The elements without a structure in OMML, by name, and what OMML
  /// cannot show and the equation leaves out, for a warning; each where it
  /// is in the equation (`MathReader::here`).
  flags : Array[(Int32, Flag)]
  /// The pieces of the equation's own row, while they are read.
  mut top : Array[Atom]?
  /// Where layout drew the glyphs of a source span, across the slide.
  layout : (@syntax.Span) -> DrawnExtent?
  /// A space in the source, in em: the math font's (`space_width`).
  space : Double
  /// The size of a fraction's text, in points on the slide, by its source:
  /// its bar is the math font's `FractionRuleThickness` of it.
  fraction : (@syntax.Span) -> Double?
  /// The text, symbols, delimiters and fractions read, by their source,
  /// each with the size the formula sets it at, whether it is a
  /// fraction's bar, and the text size set on it in the equation, in
  /// points, if any (`text(size: ..)`): what `MathReader::drawn_size`
  /// reads.
  read : Array[(@syntax.Span, @library.MathSize, Bool, Double?)]
}

///|
/// Why an equation has no formula.
priv enum Unread {
  /// It holds an element without a structure in OMML, by name.
  Unsupported(String)
  /// Its lines are not the rows layout breaks it into across regions
  /// (`@library.MarkKind::EquationPart`).
  Rows
}

///|
/// What the reader notes of an equation.
priv enum Flag {
  /// An element without a structure in OMML, by name.
  Unsupported(String)
  /// What OMML cannot show and the equation leaves out.
  Lost(String)
}

///|
/// Note `flag` where the reader is: before the piece of the equation's
/// row that is being read. `lines` turns that into the row.
fn MathReader::note(self : MathReader, flag : Flag) -> Unit {
  self.flags.push((self.top.map(top => top.length()).unwrap_or(0), flag))
}

///|
/// The pieces of `out` from `start` on became one piece: what was noted in
/// them is in it.
fn MathReader::regroup(
  self : MathReader,
  out : Array[Atom],
  start : Int32,
) -> Unit {
  guard self.top is Some(top) && physical_equal(top, out) else { return }
  // Notes are in the order of where they are: those in the pieces are the
  // last.
  let mut i = self.flags.length() - 1
  while i >= 0 && self.flags[i].0 > start {
    self.flags[i] = (start, self.flags[i].1)
    i -= 1
  }
}

///|
/// Where glyphs are, across the slide, in points.
priv struct DrawnExtent {
  mut left : Double
  mut right : Double
  /// In how many text items.
  mut items : Int32
  /// The smallest and largest size its glyphs are drawn at, in points on
  /// the slide.
  mut sizes : (Double, Double)
}

///|
/// An equation as read for PowerPoint (`read_equation`).
priv struct EquationRead {
  formula : Formula
  /// The style Typst set it in (`EquationPlan::style`).
  style : @library.MathSize
  /// The size of its text, in points on the slide, as most of what it
  /// draws says (`MathReader::drawn_size`).
  size : Double?
  /// What OMML cannot show and the equation leaves out, for a warning.
  lost : Array[String]
  /// The sources of its fractions with a bar.
  fractions : Set[@syntax.Span]
}

///|
/// The formula of an equation, the style it is set in, the size of its
/// text and what it leaves out; or why it has none (`Unread`).
///
/// An equation is set in its own style, display or text, unless a style
/// from outside it set the other (`#show math.equation: math.display`,
/// or `math.inline` on a display one), which the equation does not hold:
/// then what it draws is at the sizes that style sets, not its own's
/// (`MathReader::drawn_size`). Where neither holds for all of it, a part
/// has a text size of its own (`text(size: ..)`), which OMML has not: the
/// equation takes the style more of it agrees with (its own, of as many),
/// at the size most of it says, with a warning. `scales` are its math
/// font's script scales (`EquationPlan::scales`).
///
/// `rows`: of an equation broken across regions, the rows `first..end` of
/// all of them that this region holds (`@library.MarkKind::EquationPart`),
/// and `drawn_rows` what each row draws (`equation_rows`).
fn read_equation(
  equation : @library.EquationElem,
  display : Bool,
  layout : (@syntax.Span) -> DrawnExtent?,
  space~ : Double,
  fraction~ : (@syntax.Span) -> Double?,
  scales~ : (Double, Double),
  rows~ : (Int32, Int32, Int32)? = None,
  drawn_rows~ : Array[String]? = None,
) -> Result[EquationRead, Unread] {
  let read = (size : @library.MathSize) => {
    let reader = { flags: [], top: None, layout, space, fraction, read: [], }
    let chain = @library.StyleChain::empty().chain_one(
      @library.EquationElem::set_size(size),
    )
    let lines = reader.lines(equation.body(), chain, top=true)
    (reader, lines, reader.drawn_size(scales))
  }
  let own : @library.MathSize = if display { Display } else { Text }
  let (reader, lines, (size, agree, all)) = read(own)
  let lost = []
  let (reader, lines, size, style) = if agree == all {
    (reader, lines, size, own)
  } else {
    // The style more of what it draws agrees with; a part with a size of
    // its own agrees with neither.
    let other : @library.MathSize = if display { Text } else { Display }
    let (outside, other_lines, (other_size, other_agree, _)) = read(other)
    if other_agree < all {
      lost.push("text sizes of their own")
    }
    if other_agree > agree {
      (outside, other_lines, other_size, other)
    } else {
      (reader, lines, size, own)
    }
  }
  // A part with a text size of its own says nothing of the equation's
  // (`MathReader::drawn_size`), and OMML has none.
  if reader.own_sizes().iter().any(own => own) &&
    !lost.contains("text sizes of their own") {
    lost.push("text sizes of their own")
  }
  // The rows that a region holds of an equation broken across regions, if
  // they are layout's: what is noted elsewhere is another part's.
  let (first, end) = match rows {
    None => (0, lines.length())
    Some((first, end, all)) if all == lines.length() &&
      rows_drawn(lines, drawn_rows) &&
      0 <= first &&
      first < end &&
      end <= all => (first, end)
    // An element without a structure leaves out rows of its own.
    Some(_) =>
      return Err(
        match reader.flags.search_by(entry => entry.1 is Unsupported(_)) {
          Some(i) if reader.flags[i].1 is Unsupported(name) => Unsupported(name)
          _ => Rows
        },
      )
  }
  for entry in reader.flags {
    guard first <= entry.0 && entry.0 < end else { continue }
    match entry.1 {
      Unsupported(name) => return Err(Unsupported(name))
      Lost(what) => if !lost.contains(what) { lost.push(what) }
    }
  }
  let formula = match lines[first:end] {
    [line] => line
    lines => Aligned(lines.to_owned())
  }
  let fractions = Set::from_iter(
    reader.read.iter().filter_map(r => if r.2 { Some(r.0) } else { None }),
  )
  Ok({ formula, style, size, lost, fractions, })
}

///|
/// Whether the reader's lines are layout's rows, as what each row draws
/// tells, on every page (`equation_rows`): the count of rows is not
/// enough, as layout may break where the reader does not (a fence around a
/// line break, an equation in it), and with as many rows one region could
/// show another's. Every line must tell: one that holds what the reader
/// cannot read (`context`) may hold breaks of its own.
fn rows_drawn(lines : Array[Formula], drawn : Array[String]?) -> Bool {
  guard drawn is Some(drawn) && drawn.length() == lines.length() else {
    return false
  }
  lines
  .mapi((i, line) => match_drawn(line, drawn[i]) is Some(_))
  .iter()
  .all(ok => ok)
}

///|
/// Which of what was read has a text size of its own: one set in the
/// equation that the rest has not (`text(size: ..)` on a part). A size
/// set on all of it (`#set text(size: ..)` at its start) is the
/// equation's; of sizes set on parts of it all, the one most have is.
fn MathReader::own_sizes(self : MathReader) -> Array[Bool] {
  let same = (a : Double?, b : Double?) => {
    match (a, b) {
      (None, None) => true
      (Some(a), Some(b)) => (a - b).abs() <= 1.0e-6 * a.abs()
      _ => false
    }
  }
  let sets = self.read.map(r => r.3)
  let base = if sets.iter().any(s => s is None) {
    None
  } else {
    // By thousandths of a point; of as many, the first.
    let counts : Map[Int64, Int32] = Map([])
    let mut best : (Double?, Int32) = (None, 0)
    for set in sets {
      let key = (set.unwrap_or(0.0) * 1000.0).round().to_int64()
      let n = counts.get(key).unwrap_or(0) + 1
      counts[key] = n
      if n > best.1 {
        best = (set, n)
      }
    }
    best.0
  }
  sets.map(set => !same(set, base))
}

///|
/// The size of the text that Typst drew the text, symbols, delimiters and
/// fractions read at, as most of them say, how many say it and how many
/// say anything: each is at
/// the formula's size for it (`MathReader::read_at`), one size in display and
/// text style, `scales` of it in scripts and scripts of scripts
/// (upstream's `scaled_font_size`). A fraction is at the size of its bar
/// (`MathReader::fraction`); what is drawn at more than one size, or not
/// drawn, or has a text size of its own set in the equation, says
/// nothing.
fn MathReader::drawn_size(
  self : MathReader,
  scales : (Double, Double),
) -> (Double?, Int32, Int32) {
  let sizes : Array[Double] = []
  let own = self.own_sizes()
  for k, read in self.read {
    let (span, size, bar, _) = read
    guard !own[k] else { continue }
    let drawn = if bar {
      (self.fraction)(span)
    } else {
      match (self.layout)(span) {
        Some({ sizes: (low, high), .. }) if high - low <= 1.0e-6 * high =>
          Some(high)
        _ => None
      }
    }
    let factor = match size {
      Display | Text => 1.0
      Script => scales.0
      ScriptScript => scales.1
    }
    if drawn is Some(drawn) && factor > 0.0 {
      sizes.push(drawn / factor)
    }
  }
  guard sizes is [first, ..] else { return (None, 0, 0) }
  let same = (a : Double, b : Double) => (a - b).abs() <= 1.0e-3 * a
  if sizes.iter().all(b => same(first, b)) {
    return (Some(first), sizes.length(), sizes.length())
  }
  // The size most say; of as many, the one said first.
  let order = Array::makei(sizes.length(), i => i)
  order.sort_by((i, j) => sizes[i].compare(sizes[j]))
  let mut best = (order[0], 0)
  let mut start = 0
  for k in 1..<=order.length() {
    if k == order.length() || !same(sizes[order[start]], sizes[order[k]]) {
      let group = order[start:k]
      let earliest = group.fold(init=group[0], (m, i) => @cmp.minimum(m, i))
      let count = k - start
      if count > best.1 || (count == best.1 && earliest < best.0) {
        best = (earliest, count)
      }
      start = k
    }
  }
  (Some(sizes[best.0]), best.1, sizes.length())
}

///|
/// Note text, a symbol, the delimiters or slash of an element or a
/// fraction's bar read at `chain`'s size, which Typst drew with `span`
/// (`MathReader::drawn_size`).
fn MathReader::read_at(
  self : MathReader,
  span : @syntax.Span,
  chain : @library.StyleChain,
  bar~ : Bool = false,
) -> Unit {
  if !span.is_detached() {
    // As set, before Typst scales it down for scripts
    // (`TextSize::resolve`): parts of one size at different levels are
    // alike.
    let set = if chain.has(@library.text_elem(), @library.text_elem_size) {
      Some(@library.TextElem::size_in(chain).0.resolve(chain).to_pt())
    } else {
      None
    }
    self.read.push((span, size_in(chain), bar, set))
  }
}

///|
/// An `lr`'s pieces as Typst resolves them (`resolve_lr`): its body, out
/// of an equation or an inner `lr`, its pieces without spaces at the
/// ends, and its delimiters, any at either end when there is more than
/// one piece (`children[first:end]` is between them).
priv struct LrParts {
  body : @library.Content
  children : Array[(@library.Content, @library.StyleChain)]
  first : Int32
  end : Int32
  open : String
  close : String
}

///|
/// The pieces of an `lr` with `body` (`LrParts`).
fn lr_parts(body : @library.Content, chain : @library.StyleChain) -> LrParts {
  let mut body = body
  while @library.EquationElem::of(body) is Some(equation) {
    body = equation.body()
  }
  if @library.LrElem::of(body) is Some(inner) {
    body = inner.body()
  }
  let children = []
  flatten(body, chain, children)
  // Spaces between the pieces are resolved with them (`resolve_spaces`);
  // at the ends, they are not between pieces.
  let space = (entry : (@library.Content, @library.StyleChain)) => {
    entry.0.is_(@library.space_elem())
  }
  while children.last() is Some(last) && space(last) {
    children.pop() |> ignore
  }
  while children.get(0) is Some(head) && space(head) {
    children.remove(0) |> ignore
  }
  let symbol = (entry : (@library.Content, @library.StyleChain)) => {
    match @library.SymbolElem::of(entry.0) {
      Some(symbol) if symbol.text().char_length() == 1 => Some(symbol.text())
      _ => None
    }
  }
  let class = (text : String) => {
    first_char(text).bind(@unicode.default_math_class)
  }
  let mut open = ""
  let mut close = ""
  let mut first = 0
  let mut end = children.length()
  // As Typst does: any delimiter at either end (`lr(]a, b[)`), when there
  // is more than one piece.
  let delimiter = (c : @library.Content) => {
    match symbol((c, chain)) {
      Some(s) if class(s) is Some(Opening | Closing | Fence) => Some(s)
      _ => None
    }
  }
  if children.length() >= 2 {
    if delimiter(children[0].0) is Some(s) {
      open = s
      first = 1
    }
    if end > first && delimiter(children[end - 1].0) is Some(s) {
      close = s
      end -= 1
    }
  }
  { body, children, first, end, open, close, }
}

///|
/// The lines of content, at its line breaks.
/// `top`: the content is the equation's, whose notes (`MathReader::read_at`)
/// become the rows they are in.
fn MathReader::lines(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
  top~ : Bool = false,
) -> Array[Formula] {
  let atoms = []
  if top {
    self.top = Some(atoms)
  }
  self.atoms(content, chain, atoms)
  let lines = formula_lines(trim_end(atoms))
  if top {
    self.top = None
    // The line breaks before each piece.
    let before = [0]
    for atom in atoms {
      before.push(
        before[before.length() - 1] + (if atom.head is Break { 1 } else { 0 }),
      )
    }
    for i, entry in self.flags {
      let row = before[@cmp.minimum(entry.0, atoms.length())]
      self.flags[i] = (row, entry.1)
      // An element that is no atom (`box`) is in a row of its own after a
      // line break at the end, as in layout.
      while row >= lines.length() {
        lines.push(Row([]))
      }
    }
  }
  lines
}

///|
/// Atoms split at their line breaks.
fn formula_lines(atoms : ArrayView[Atom]) -> Array[Formula] {
  let lines = []
  let line = []
  for atom in atoms {
    if atom.head is Break {
      lines.push(assemble(line))
      line.clear()
    } else {
      line.push(atom)
    }
  }
  lines.push(assemble(line))
  lines
}

///|
/// Atoms without a line break at the end, which makes no line, as in
/// Typst (`preprocess`): spaces and weak spacing at the end go first, and
/// a space before it, which no spaced piece follows, goes with it.
fn trim_end(atoms : ArrayView[Atom]) -> ArrayView[Atom] {
  let mut atoms = atoms
  while atoms is [.. rest, { head: SourceSpace(_) | WeakSpace, .. }] {
    atoms = rest
  }
  if atoms is [.. rest, { head: Break, .. }] {
    atoms = rest
    while atoms is [.. rest, { head: SourceSpace(_), .. }] {
      atoms = rest
    }
  }
  atoms
}

///|
/// The formula of content: its lines, stacked (`m:eqArr`) if it has more
/// than one, as in a subscript under a sum.
fn MathReader::formula(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
) -> Formula {
  match self.lines(content, chain) {
    [line] => line
    lines => Aligned(lines)
  }
}

///|
/// The formula of content that Typst sets in `chain` inside a structure
/// set in `around` (a fraction's part, a script, ...): `Sized` where the
/// sizes differ.
fn MathReader::part(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
  around~ : @library.StyleChain,
) -> Formula {
  sized(self.formula(content, chain), chain, around~)
}

///|
/// The size Typst sets math at in `chain`.
fn size_in(chain : @library.StyleChain) -> @library.MathSize {
  @library.EquationElem::size_in(chain)
}

///|
/// A formula without the sizes Typst sets it at.
fn unsized(formula : Formula) -> Formula {
  match formula {
    Sized(_, formula) => unsized(formula)
    formula => formula
  }
}

///|
/// A formula set in `chain`, inside what is set in `around`.
fn sized(
  formula : Formula,
  chain : @library.StyleChain,
  around~ : @library.StyleChain,
) -> Formula {
  let size = size_in(chain)
  if size == size_in(around) {
    formula
  } else {
    at_size(size, formula)
  }
}

///|
/// A formula at `size`, unless a part of it set inside says its own: the
/// size is Typst's, not a step from what is around it.
fn at_size(size : @library.MathSize, formula : Formula) -> Formula {
  match formula {
    Sized(_, _) => formula
    // What is hidden stays a hidden piece of the row: a phantom has the
    // size inside, so neighbouring pieces join (`join_runs`) and an
    // operator takes its operand (`with_operand`) whatever their sizes.
    Hidden(inner) => Hidden(at_size(size, inner))
    formula => Sized(size, formula)
  }
}

///|
/// The atoms of content set in `chain` inside what is set in `around`,
/// appended to `out`. At another size (`script(..)`, `display(..)`) each
/// piece is marked with it (`at_size`), as Typst's styles are on each item:
/// line breaks, alignment points and operators stay pieces of the row,
/// and `join_runs` joins neighbours of one size. A large operator is
/// marked too; it takes its operand after (`with_operand`).
fn MathReader::sized_atoms(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
  around~ : @library.StyleChain,
  out : Array[Atom],
) -> Unit {
  let start = out.length()
  self.atoms(content, chain, out)
  let size = size_in(chain)
  guard size != size_in(around) else { return }
  for i in start..<out.length() {
    let atom = out[i]
    match atom {
      { head: Break, .. } | { node: AlignPoint, .. } => ()
      _ => out[i] = { ..atom, node: at_size(size, atom.node), }
    }
  }
}

///|
/// The formula of a cell of a matrix, a vector or cases: Typst ignores line
/// breaks in cells, with a warning of its own.
fn MathReader::cell(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
) -> Formula {
  let atoms = []
  self.atoms(content, chain, atoms)
  assemble(atoms.filter(a => !(a.head is Break)))
}

///|
/// A row of atoms: operators take their operands, and runs in one look
/// join.
fn assemble(atoms : Array[Atom]) -> Formula {
  let atoms = resolve_spaces(atoms)
  // As Typst does: no weak spacing at a row's edges, nor two in a row.
  let kept = []
  for i, atom in atoms {
    if !(atom.head is WeakSpace) ||
      (i > 0 && i < atoms.length() - 1 && !(atoms[i - 1].head is WeakSpace)) {
      kept.push(atom)
    }
  }
  let atoms = kept
  let (nodes, _) = assemble_from(atoms, 0, false)
  join_runs(nodes)
}

///|
/// A row's spaces from the source, as Typst resolves them (upstream's
/// `preprocess`): a space is kept, once, only between two pieces that
/// `keeps_space`, right after the first; spacing of its own cancels it.
fn resolve_spaces(atoms : Array[Atom]) -> Array[Atom] {
  let out : Array[Atom] = []
  // The last piece, where it is in `out`, and its class: a sign that
  // follows a piece is a binary operator.
  let mut last : (Int32, @unicode.MathClass?)? = None
  let mut space : (Atom, Bool)? = None
  for atom in atoms {
    match atom.head {
      SourceSpace(script~) => {
        if last is Some(_) {
          space = Some((atom, script))
        }
        continue
      }
      // Explicit spacing disables automatic spacing.
      WeakSpace | FixedSpace | Break => {
        last = None
        space = None
      }
      // Alignment points are resolved later.
      _ if atom.node is AlignPoint => ()
      _ => {
        let class = match (last, atom.class) {
          (Some((_, Some(Normal | Alphabetic | Closing | Fence))), Some(Vary)) =>
            Some(@unicode.MathClass::Binary)
          (_, class) => class
        }
        if (last, space) is (Some((at, lclass)), Some((space, script))) &&
          keeps_space(lclass, out[at].spaced, class, atom.spaced, script) {
          out.insert(at + 1, space)
        }
        space = None
        last = Some((out.length(), class))
      }
    }
    out.push(atom)
  }
  out
}

///|
/// Whether a space between two pieces, of these classes, stays: where
/// Typst spaces neither by their classes (upstream's `spacing`) and either
/// is spaced (`MathItem::is_spaced`).
fn keeps_space(
  l : @unicode.MathClass?,
  l_spaced : Bool,
  r : @unicode.MathClass?,
  r_spaced : Bool,
  script : Bool,
) -> Bool {
  match (l, r) {
    (_, Some(Punctuation)) => false
    (Some(Punctuation), _) if !script => false
    (Some(Opening), _) | (_, Some(Closing)) => false
    (Some(Relation), Some(Relation)) => false
    (Some(Relation), _) | (_, Some(Relation)) if !script => false
    (Some(Binary), _) | (_, Some(Binary)) if !script => false
    (Some(Large), _) | (_, Some(Large)) => false
    _ => l_spaced || r_spaced || l is Some(Fence) || r is Some(Fence)
  }
}

///|
/// Nodes as a row, with neighbouring runs of one colour and look joined,
/// neighbours at one size one piece at it (`MathReader::sized_atoms`), and
/// neighbouring hidden pieces one phantom: PowerPoint spaces an operator by
/// its neighbours in the phantom, as Typst does in the row.
fn join_runs(nodes : Array[Formula]) -> Formula {
  let grouped : Array[Formula] = []
  let mut i = 0
  while i < nodes.length() {
    match nodes[i] {
      Sized(size, _) => {
        let inner = []
        while nodes.get(i) is Some(Sized(s, f)) && s == size {
          inner.push(f)
          i += 1
        }
        grouped.push(Sized(size, join_runs(inner)))
      }
      Hidden(_) => {
        let inner = []
        while nodes.get(i) is Some(Hidden(f)) {
          inner.push(f)
          i += 1
        }
        grouped.push(Hidden(join_runs(inner)))
      }
      node => {
        grouped.push(node)
        i += 1
      }
    }
  }
  let row = []
  for node in grouped {
    match (row.last(), node) {
      (Some(Chars(a)), Chars(b)) if a.color == b.color &&
        a.look.merge(b.look) is Some(look) =>
        row[row.length() - 1] = Chars({
          ..a,
          text: a.text + b.text,
          look,
          drawn: a.drawn + b.drawn,
        })
      _ => row.push(node)
    }
  }
  match row {
    [one] => one
    row => Row(row)
  }
}

///|
/// The nodes of atoms from `start`; an operand stops before a relation, a
/// binary operator or punctuation. Returns where it stopped.
fn assemble_from(
  atoms : Array[Atom],
  start : Int32,
  operand : Bool,
) -> (Array[Formula], Int32) {
  let nodes = []
  let mut i = start
  while i < atoms.length() {
    let atom = atoms[i]
    // A sign that starts the operand is unary; an alignment point or a
    // line break ends it.
    if operand &&
      (
        atom.class is Some(Relation | Binary | Punctuation) ||
        (atom.class is Some(Vary) && i > start) ||
        atom.node is AlignPoint ||
        atom.head is Break
      ) {
      break
    }
    match atom.head {
      Break => i += 1
      NaryHead => {
        let (body, next) = assemble_from(atoms, i + 1, true)
        nodes.append(with_operand(atom.node, body))
        i = next
      }
      FuncHead =>
        match atoms.get(i + 1) {
          Some({ node, class, head: NoHead, .. }) if !(class
            is Some(Relation | Binary | Vary | Punctuation | Closing)) &&
            !(node is AlignPoint) => {
            // A function hidden with its argument is one hidden piece.
            nodes.push(
              match (atom.node, node) {
                (Hidden(name), Hidden(arg)) => Hidden(Func(name, arg))
                (name, arg) => Func(name, arg)
              },
            )
            i += 2
          }
          _ => {
            nodes.push(atom.node)
            i += 1
          }
        }
      NoHead | WeakSpace | FixedSpace | SourceSpace(_) => {
        nodes.push(atom.node)
        i += 1
      }
    }
  }
  (nodes, i)
}

///|
/// A large operator with its operand. One given a size of its own
/// (`MathReader::sized_atoms`) is set at it with an operand at that size
/// (`script(sum x)`, or none); else it keeps the size around it, as
/// `m:nary` gives its sign no size apart from its operand's, and its
/// limits keep theirs. A hidden operator takes the hidden start of its
/// operand; what is shown of it follows.
fn with_operand(head : Formula, body : Array[Formula]) -> Array[Formula] {
  guard head is Hidden(head) else { return [operand_of(head, join_runs(body))] }
  let mut n = 0
  while n < body.length() && body[n] is Hidden(_) {
    n += 1
  }
  let hidden = body[:n].map(f => if f is Hidden(f) { f } else { f })
  [Hidden(operand_of(head, join_runs(hidden))), ..body[n:]]
}

///|
/// A large operator with an operand (`with_operand`).
fn operand_of(head : Formula, body : Formula) -> Formula {
  match head {
    Nary(op, sub~, sup~, limits~, _) => Nary(op, sub~, sup~, limits~, body)
    Sized(size, Nary(op, sub~, sup~, limits~, _)) =>
      match at_one_size(size, body) {
        Some(body) => Sized(size, Nary(op, sub~, sup~, limits~, body))
        None => {
          let mark = (f : Formula?) => f.map(f => at_size(size, f))
          Nary(op, sub=mark(sub), sup=mark(sup), limits~, body)
        }
      }
    head => Row([head, body])
  }
}

///|
/// A formula all of whose pieces are at `size`, without it: a hidden piece
/// has its size inside (`at_size`), and `join_runs` keeps hidden pieces
/// apart from shown ones. `None` if a piece is at another size.
fn at_one_size(size : @library.MathSize, formula : Formula) -> Formula? {
  match formula {
    Sized(s, inner) if s == size => Some(inner)
    Hidden(inner) => at_one_size(size, inner).map(f => Formula::Hidden(f))
    Row(nodes) => {
      let inner = []
      for node in nodes {
        guard at_one_size(size, node) is Some(node) else { return None }
        inner.push(node)
      }
      Some(Row(inner))
    }
    // An operator's name and its argument, pieces of the row joined.
    Func(name, arg) =>
      match (at_one_size(size, name), at_one_size(size, arg)) {
        (Some(name), Some(arg)) => Some(Func(name, arg))
        _ => None
      }
    _ => None
  }
}

///|
/// The atoms of the body of an element that layout resolves into one item
/// (`limits`, `scripts`, `stretch`), appended to `out`: its pieces are of
/// the row, but its line breaks are its own lines, not the row's.
fn MathReader::wrapped(
  self : MathReader,
  body : @library.Content,
  chain : @library.StyleChain,
  out : Array[Atom],
) -> Unit {
  let start = out.length()
  self.atoms(body, chain, out)
  guard out[start:].iter().any(atom => atom.head is Break) else { return }
  let kept = trim_end(out[start:])
  // A line break at the end leaves the pieces as they are.
  guard kept.iter().any(atom => atom.head is Break) else {
    out.truncate(start + kept.length())
    self.regroup(out, out.length())
    return
  }
  let lines = formula_lines(kept)
  out.truncate(start)
  self.regroup(out, start)
  out.push({ node: Aligned(lines), class: None, head: NoHead, spaced: false, })
}

///|
/// The atoms of content, appended to `out`.
fn MathReader::atoms(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
  out : Array[Atom],
) -> Unit {
  let atom = (node : Formula, class : @unicode.MathClass?) => {
    out.push({ node, class, head: NoHead, spaced: false, })
  }
  if content.is_(@library.sequence_elem()) {
    for child in @library.SequenceElem::children(content) {
      self.atoms(child, chain, out)
    }
  } else if content.is_(@library.styled_elem()) {
    let inner = chain.chain(@library.StyledElem::styles(content))
    self.sized_atoms(
      @library.StyledElem::child(content),
      inner,
      around=chain,
      out,
    )
  } else if @library.HideElem::of(content) is Some(hide) {
    // Typst lays the body out as ever, spaced by its classes, and draws
    // none of it (`HideElem`'s show rule styles it hidden).
    let start = out.length()
    self.atoms(hide.body(), chain, out)
    // Its items stay in the row: an alignment point or a line break draws
    // nothing, and still aligns and breaks. What is hidden already stays
    // as it is.
    for i in start..<out.length() {
      if !(out[i].node is (AlignPoint | Hidden(_))) && !(out[i].head is Break) {
        out[i] = { ..out[i], node: Hidden(out[i].node), }
      }
    }
  } else if @library.EquationElem::of(content) is Some(equation) {
    self.atoms(equation.body(), chain, out)
  } else if @library.SymbolElem::of(content) is Some(symbol) {
    self.read_at(content.span(), chain)
    self.symbol(symbol.text(), chain, out)
  } else if @library.TextElem::of(content) is Some(text) {
    self.read_at(content.span(), chain)
    let lines = text_lines(text.text())
    let text = lines.join(" ")
    out.push({
      node: self.text(text, chain),
      class: Some(Normal),
      head: NoHead,
      // Text of more than one line is not spaced (upstream's
      // `MultilineItem`).
      spaced: lines.length() == 1 && !is_number(text),
    })
  } else if content.is_(@library.space_elem()) {
    // As wide as Typst draws it: the math font's space.
    let space = math_space(self.space)
    let script = @library.EquationElem::size_in(chain)
      is (Script | ScriptScript)
    out.push({
      node: Chars({ text: space, look: Any, color: color_in(chain), drawn: "", }),
      class: None,
      head: SourceSpace(script~),
      spaced: false,
    })
  } else if content.is_(@library.linebreak_elem()) {
    out.push({ node: Row([]), class: None, head: Break, spaced: false, })
  } else if content.is_(@library.align_point_elem()) {
    atom(AlignPoint, None)
  } else if @library.HElem::of(content) is Some(h) {
    match h.amount() {
      Rel(rel) if rel.rel.is_zero() => {
        // The size of the equation's text is the layout's: an absolute
        // amount is in the equation's own `text` size.
        let size = @library.TextElem::size_in(chain).resolve(chain).to_pt()
        let space = math_space(rel.abs.em.get() + rel.abs.abs.to_pt() / size)
        if space != "" {
          out.push({
            node: Chars({
              text: space,
              look: Any,
              color: color_in(chain),
              drawn: space,
            }),
            class: None,
            head: if h.weak(chain) {
              WeakSpace
            } else {
              FixedSpace
            },
            spaced: false,
          })
        }
      }
      _ => ()
    }
  } else if @library.MathAttachElem::of(content) is Some(attach) {
    out.push(self.attach(attach, chain))
  } else if @library.PrimesElem::of(content) is Some(primes) {
    atom(primes_run(primes.count().0.to_int(), chain), Some(Normal))
  } else if @library.FracElem::of(content) is Some(frac) {
    // A vertical fraction draws its bar with its source, the others
    // their slash.
    self.read_at(content.span(), chain, bar=frac.style(chain) is Vertical)
    atom(self.frac(frac, chain), Some(Normal))
  } else if @library.BinomElem::of(content) is Some(binom) {
    // Its parentheses have its source.
    self.read_at(content.span(), chain)
    let lower = binom.lower().map(c => self.formula(c, denominator(chain)))
    let lower = match lower {
      [one] => one
      lower => {
        let row = []
        for i, part in lower {
          if i > 0 {
            row.push(
              Chars({
                text: ",",
                look: Any,
                color: color_in(chain),
                drawn: ",",
              }),
            )
          }
          row.push(part)
        }
        Row(row)
      }
    }
    let lower = sized(lower, denominator(chain), around=chain)
    let upper = self.part(binom.upper(), numerator(chain), around=chain)
    let frac = Frac(upper, lower, NoBar)
    atom(
      Delim(open="(", close=")", sep="", [frac], settable=Fixed),
      Some(Normal),
    )
  } else if @library.LrElem::of(content) is Some(lr) {
    atom(self.lr(lr.body(), chain), Some(Normal))
  } else if @library.MidElem::of(content) is Some(mid) {
    // A separator in `lr` (see `MathReader::lr`), elsewhere its body.
    self.atoms(mid.body(), chain, out)
  } else if @library.RootElem::of(content) is Some(root) {
    // Its radical sign has its source.
    self.read_at(content.span(), chain)
    let index = root
      .index(chain)
      .map(i => {
        self.part(
          i,
          chain.chain_one(@library.EquationElem::set_size(ScriptScript)),
          around=chain,
        )
      })
    atom(Radical(index, self.formula(root.radicand(), chain)), Some(Normal))
  } else if @library.OpElem::of(content) is Some(op) {
    let name = upright(self.formula(op.text(), chain))
    out.push({ node: name, class: Some(Large), head: FuncHead, spaced: false, })
  } else if @library.ClassElem::of(content) is Some(class) {
    let start = out.length()
    self.atoms(class.body(), chain, out)
    // The class is the body's, as one piece, spaced if the piece is.
    if out.length() > start {
      let spaced = out[start:] is [one] && one.spaced
      let body = assemble(out[start:].to_owned())
      out.truncate(start)
      self.regroup(out, start)
      out.push({ node: body, class: Some(class.class()), head: NoHead, spaced, })
    }
  } else if @library.LimitsElem::of(content) is Some(limits) {
    self.wrapped(limits.body(), chain, out)
  } else if @library.ScriptsElem::of(content) is Some(scripts) {
    self.wrapped(scripts.body(), chain, out)
  } else if @library.StretchElem::of(content) is Some(stretch) {
    self.wrapped(stretch.body(), chain, out)
  } else if @library.AccentElem::of(content) is Some(accent) {
    // Its accent has its source.
    self.read_at(content.span(), chain)
    let base = self.formula(accent.base(), chain)
    let c = accent.accent().0.to_string()
    atom(
      if accent.accent().is_bottom() {
        Limits(
          base,
          under=Some(Chars({ text: c, look: Any, color: None, drawn: c, })),
          over=None,
        )
      } else {
        Accent(c, base)
      },
      Some(Normal),
    )
  } else if @library.MathOverlineElem::of(content) is Some(line) {
    atom(Bar(self.formula(line.body(), chain), top=true), Some(Normal))
  } else if @library.MathUnderlineElem::of(content) is Some(line) {
    atom(Bar(self.formula(line.body(), chain), top=false), Some(Normal))
  } else if self.brace(content, chain) is Some(node) {
    // Its brace has its source.
    self.read_at(content.span(), chain)
    atom(node, Some(Normal))
  } else if @library.CancelElem::of(content) is Some(cancel) {
    let body = self.formula(cancel.body(), chain)
    let (up, down) = if cancel.cross(chain) {
      (true, true)
    } else if cancel.inverted(chain) {
      (false, true)
    } else {
      (true, false)
    }
    if cancel.angle(chain) is Custom(_) {
      self.note(Lost("cancel lines at an angle"))
    }
    atom(Cancel(body, up~, down~), Some(Normal))
  } else if @library.MatElem::of(content) is Some(mat) {
    // Its delimiters have its source.
    self.read_at(content.span(), chain)
    let cells = denominator(chain)
    let rows = mat
      .rows()
      .map(row => row.map(c => sized(self.cell(c, cells), cells, around=chain)))
    if mat.augment(chain) is Some(_) {
      self.note(Lost("augmentation lines"))
    }
    let settable = if mat.delim_local() is None { Mat } else { Fixed }
    atom(
      delimited(
        mat.delim(chain),
        Matrix(rows, align_of(mat.align(chain))),
        settable,
      ),
      Some(Normal),
    )
  } else if @library.VecElem::of(content) is Some(vec) {
    // Its delimiters have its source.
    self.read_at(content.span(), chain)
    let cells = denominator(chain)
    let rows = vec
      .children()
      .map(c => [sized(self.cell(c, cells), cells, around=chain)])
    let settable = if vec.delim_local() is None { Vec } else { Fixed }
    atom(
      delimited(
        vec.delim(chain),
        Matrix(rows, align_of(vec.align(chain))),
        settable,
      ),
      Some(Normal),
    )
  } else if @library.CasesElem::of(content) is Some(cases) {
    // Its brace has its source.
    self.read_at(content.span(), chain)
    let cells = denominator(chain)
    let lines = cases.children().map(c => self.cell(c, cells))
    // Typst starts the rows at the left; OMML centres an equation array's
    // rows unless they align, so without alignment points of their own,
    // they align at their starts.
    let lines = if lines.iter().any(has_align_point) {
      lines
    } else {
      lines.map(line => Row([AlignPoint, line]))
    }
    let lines = Aligned(lines.map(line => sized(line, cells, around=chain)))
    let delim = cases.delim(chain)
    let (open, close) = (
      delim.open().map(c => c.to_string()).unwrap_or(""),
      delim.close().map(c => c.to_string()).unwrap_or(""),
    )
    let settable = if cases.delim_local() is None { Cases } else { Fixed }
    let node = if cases.reverse(chain) {
      Delim(open="", close~, sep="", [lines], settable~)
    } else {
      Delim(open~, close="", sep="", [lines], settable~)
    }
    atom(node, Some(Normal))
  } else {
    self.note(Unsupported(content.func().name()))
  }
}

///|
/// The atoms of a symbol: a large operator takes what follows.
fn MathReader::symbol(
  self : MathReader,
  text : String,
  chain : @library.StyleChain,
  out : Array[Atom],
) -> Unit {
  ignore(self)
  let variant = @library.EquationElem::variant_in(chain)
  let bold = @library.EquationElem::bold_in(chain)
  let italic = @library.EquationElem::italic_in(chain)
  let color = color_in(chain)
  for cluster in @unicode.graphemes(text) {
    if cluster.iter().all(@unicode.is_default_ignorable) {
      continue
    }
    guard first_char(cluster) is Some(c) else { continue }
    let class = @unicode.default_math_class(c)
    let style = @library.MathStyle::select(c, variant, bold, italic)
    // A styled operator (`bb(sum)`, drawn as ⅀) has no `m:nary` form.
    if class is Some(Large) &&
      nary_operator(c) &&
      @library.to_style(c, style) == c.to_string() {
      out.push({
        node: Nary(
          cluster.to_owned(),
          sub=None,
          sup=None,
          limits=@library.MathLimits::for_char(c).active(chain),
          Row([]),
        ),
        class,
        head: NaryHead,
        spaced: false,
      })
      continue
    }
    out.push({
      node: styled(cluster, variant, bold, italic, color),
      class,
      head: NoHead,
      spaced: false,
    })
  }
}

///|
/// Text in an equation: a number is math, other text is text.
fn MathReader::text(
  self : MathReader,
  text : String,
  chain : @library.StyleChain,
) -> Formula {
  ignore(self)
  let color = color_in(chain)
  let number = is_number(text)
  let variant = @library.EquationElem::variant_in(chain)
  let bold = @library.EquationElem::bold_in(chain)
  let italic = match @library.EquationElem::italic_in(chain) {
    Some(italic) => Some(italic)
    None => Some(false)
  }
  if !number &&
    variant is (None | Some(Plain)) &&
    !bold &&
    italic == Some(false) {
    return Chars({ text, look: Text, color, drawn: text, })
  }
  styled(text, variant, bold, italic, color)
}

///|
/// The lines of text in an equation: Typst strips a single trailing
/// newline.
fn text_lines(text : String) -> Array[String] {
  let lines = text.split("\n").map(s => s.to_owned()).to_array()
  if lines.last() is Some("") {
    lines.pop() |> ignore
  }
  lines
}

///|
/// Whether text in an equation is a number, which Typst neither spaces nor
/// sets as text: digits with at most one dot.
fn is_number(text : String) -> Bool {
  let digits = text.iter().filter(c => c is ('0'..<='9')).count()
  let dots = text.iter().filter(c => c == '.').count()
  digits > 0 && dots <= 1 && digits + dots == text.length()
}

///|
/// A run of text in Typst's math style: what OMML shows, and what Typst
/// draws.
fn styled(
  text : StringView,
  variant : @library.MathVariant?,
  bold : Bool,
  italic : Bool?,
  color : Rgba?,
) -> Formula {
  // Characters in different looks (`cal("A1")`) are runs of their own.
  let runs = []
  for c in text {
    let style = @library.MathStyle::select(c, variant, bold, italic)
    let (look, shown) = math_look(c, style)
    let drawn = @library.to_style(c, style)
    match runs.last() {
      Some(Chars(run)) if run.look.merge(look) is Some(look) =>
        runs[runs.length() - 1] = Chars({
          ..run,
          text: run.text + shown,
          look,
          drawn: run.drawn + drawn,
        })
      _ => runs.push(Chars({ text: shown, look, color, drawn, }))
    }
  }
  match runs {
    [one] => one
    runs => Row(runs)
  }
}

///|
/// A large operator that OMML's `m:nary` draws.
fn nary_operator(c : Char) -> Bool {
  c
  is ('∏'
  | '∐'
  | '∑'
  | '⋀'
  | '⋁'
  | '⋂'
  | '⋃'
  | '⨀'
  | '⨁'
  | '⨂'
  | '⨄'
  | '⨆') ||
  c is ('∫'..<='∳') ||
  c is ('⨋'..<='⨜')
}

///|
/// The styles of a fraction's numerator, as Typst's.
fn numerator(chain : @library.StyleChain) -> @library.StyleChain {
  chain.chain_one(@library.style_for_numerator(chain))
}

///|
/// The styles of a fraction's denominator and a matrix's cells, as Typst's.
fn denominator(chain : @library.StyleChain) -> @library.StyleChain {
  chain.chain(@library.style_for_denominator(chain))
}

///|
/// The styles of a superscript and an upper limit, as Typst's.
fn superscript(chain : @library.StyleChain) -> @library.StyleChain {
  chain.chain_one(@library.style_for_superscript(chain))
}

///|
/// The styles of a subscript and a lower limit, as Typst's.
fn subscript(chain : @library.StyleChain) -> @library.StyleChain {
  chain.chain(@library.style_for_subscript(chain))
}

///|
/// The colour that a `text` rule in the equation sets.
fn color_in(chain : @library.StyleChain) -> Rgba? {
  guard chain.has(@library.text_elem(), @library.text_elem_fill) else {
    return None
  }
  match @library.TextElem::fill_in(chain) {
    Solid(color) => Some(rgba(color))
    _ => None
  }
}

///|
fn primes_run(count : Int32, chain : @library.StyleChain) -> Formula {
  let text = match count {
    1 => "′"
    2 => "″"
    3 => "‴"
    4 => "⁗"
    n => "′".repeat(@cmp.maximum(n, 0))
  }
  Chars({ text, look: Any, color: color_in(chain), drawn: text, })
}

///|
/// Spacing as Unicode's spaces, which OMML keeps: the nearest to `em`.
fn math_space(em : Double) -> String {
  let buf = StringBuilder()
  let mut rest = em
  while rest >= 0.9 {
    buf.write_char('\u{2003}')
    rest -= 1.0
  }
  let spaces : Array[(Double, Char)] = [
    (1.0 / 24.0, '\u{200A}'),
    (1.0 / 6.0, '\u{2009}'),
    (2.0 / 9.0, '\u{205F}'),
    (5.0 / 18.0, '\u{2005}'),
    (1.0 / 3.0, '\u{2004}'),
    (0.5, '\u{2002}'),
  ]
  if rest >= 0.03 {
    let mut best = spaces[0]
    for space in spaces {
      if (space.0 - rest).abs() < (best.0 - rest).abs() {
        best = space
      }
    }
    buf.write_char(best.1)
  }
  buf.to_string()
}

///|
fn align_of(align : @library.HAlignment) -> ParAlign {
  match align {
    Start | Left => Left
    End | Right => Right
    Center => Center
  }
}

///|
/// Content between a pair of delimiters, unless it has none.
fn delimited(
  pair : @library.DelimiterPair,
  node : Formula,
  settable : Settable,
) -> Formula {
  let open = pair.open().map(c => c.to_string()).unwrap_or("")
  let close = pair.close().map(c => c.to_string()).unwrap_or("")
  if open == "" && close == "" {
    node
  } else {
    Delim(open~, close~, sep="", [node], settable~)
  }
}

///|
fn MathReader::frac(
  self : MathReader,
  frac : @library.FracElem,
  chain : @library.StyleChain,
) -> Formula {
  let (num, den) = (numerator(chain), denominator(chain))
  match frac.style(chain) {
    Vertical =>
      Frac(
        self.part(frac.num(), num, around=chain),
        self.part(frac.denom(), den, around=chain),
        Bar,
      )
    Skewed =>
      Frac(
        self.part(frac.num(), num, around=chain),
        self.part(frac.denom(), den, around=chain),
        Skewed,
      )
    Horizontal => {
      // Layout puts back the parentheses that the fraction took off.
      let part = (content : @library.Content, deparenthesized : Bool) => {
        let part = self.formula(content, chain)
        if deparenthesized {
          Delim(open="(", close=")", sep="", [part], settable=Fixed)
        } else {
          part
        }
      }
      Frac(
        part(frac.num(), frac.num_deparenthesized(chain)),
        part(frac.denom(), frac.denom_deparenthesized(chain)),
        Linear,
      )
    }
  }
}

///|
/// The parts of `lr` between its delimiters, at its `mid` separators.
fn MathReader::lr(
  self : MathReader,
  body : @library.Content,
  chain : @library.StyleChain,
) -> Formula {
  let { body, children, first, end, open, close, } = lr_parts(body, chain)
  if open == "" && close == "" {
    return self.formula(body, chain)
  }
  // Typst draws them at the size around them.
  if open != "" {
    self.read_at(children[0].0.span(), children[0].1)
  }
  if close != "" {
    self.read_at(children[end].0.span(), children[end].1)
  }
  // The separators, if they are all one character.
  let mids = children[first:end]
    .iter()
    .filter_map(entry => {
      @library.MidElem::of(entry.0).map(mid => mid.body().plain_text())
    })
    .to_array()
  let sep = match mids {
    [] => ""
    [s, ..] as all if all.iter().all(m => m == s) && s.char_length() == 1 => s
    _ => ""
  }
  // A separator of one symbol or letter is drawn at the size around it;
  // one with a style of its own (`mid(script(|))`) says nothing of it.
  if sep != "" {
    for entry in children[first:end] {
      if @library.MidElem::of(entry.0) is Some(mid) &&
        (
          @library.SymbolElem::of(mid.body()) is Some(_) ||
          @library.TextElem::of(mid.body()) is Some(_)
        ) {
        self.read_at(mid.body().span(), entry.1)
      }
    }
  }
  let parts = []
  let part = []
  for entry in children[first:end] {
    if sep != "" && @library.MidElem::of(entry.0) is Some(_) {
      parts.push(part.copy())
      part.clear()
    } else {
      part.push(entry)
    }
  }
  parts.push(part)
  Delim(
    open~,
    close~,
    sep~,
    parts.map(part => {
      let atoms = []
      for entry in part {
        self.sized_atoms(entry.0, entry.1, around=chain, atoms)
      }
      assemble(atoms)
    }),
    settable=Fixed,
  )
}

///|
/// The children of content in sequences, with the styles around each,
/// spaces among them.
fn flatten(
  content : @library.Content,
  chain : @library.StyleChain,
  out : Array[(@library.Content, @library.StyleChain)],
) -> Unit {
  if content.is_(@library.sequence_elem()) {
    for child in @library.SequenceElem::children(content) {
      flatten(child, chain, out)
    }
  } else if content.is_(@library.styled_elem()) {
    flatten(
      @library.StyledElem::child(content),
      chain.chain(@library.StyledElem::styles(content)),
      out,
    )
  } else {
    out.push((content, chain))
  }
}

///|
/// A brace, bracket, parenthesis or shell over or under content, with its
/// annotation.
fn MathReader::brace(
  self : MathReader,
  content : @library.Content,
  chain : @library.StyleChain,
) -> Formula? {
  let (body, annotation, c, top) = if @library.OverbraceElem::of(content)
    is Some(e) {
    (e.body(), e.annotation(chain), "⏞", true)
  } else if @library.UnderbraceElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⏟", false)
  } else if @library.OverbracketElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⎴", true)
  } else if @library.UnderbracketElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⎵", false)
  } else if @library.OverparenElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⏜", true)
  } else if @library.UnderparenElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⏝", false)
  } else if @library.OvershellElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⏠", true)
  } else if @library.UndershellElem::of(content) is Some(e) {
    (e.body(), e.annotation(chain), "⏡", false)
  } else {
    return None
  }
  let brace = Brace(c, self.formula(body, chain), top~)
  let annotation = annotation.map(a => {
    self.part(
      a,
      if top {
        superscript(chain)
      } else {
        subscript(chain)
      },
      around=chain,
    )
  })
  Some(
    match annotation {
      None => brace
      Some(a) if top => Limits(brace, under=None, over=Some(a))
      Some(a) => Limits(brace, under=Some(a), over=None)
    },
  )
}

///|
/// An attachment: scripts, pre-scripts and limits, merged as Typst merges
/// nested attachments.
fn MathReader::attach(
  self : MathReader,
  elem : @library.MathAttachElem,
  chain : @library.StyleChain,
) -> Atom {
  let sup_chain = superscript(chain)
  let sub_chain = subscript(chain)
  let mut t = elem.t(sup_chain)
  let mut b = elem.b(sub_chain)
  let mut tl = elem.tl(sup_chain)
  let mut bl = elem.bl(sub_chain)
  let mut tr = elem.tr(sup_chain)
  let mut br = elem.br(sub_chain)
  let mut base = elem.base()
  // Typst merges the attachments of nested attachments into the innermost
  // where they don't collide (`resolve_inner_attach`).
  while true {
    while @library.EquationElem::of(base) is Some(equation) {
      base = equation.body()
    }
    guard @library.MathAttachElem::of(base) is Some(inner) else { break }
    let inner_slots = [
      inner.t(sup_chain),
      inner.b(sub_chain),
      inner.tl(sup_chain),
      inner.bl(sub_chain),
      inner.tr(sup_chain),
      inner.br(sub_chain),
    ]
    let slots = [t, b, tl, bl, tr, br]
    guard slots
      .iter()
      .zip(inner_slots.iter())
      .all(p => p.0 is None || p.1 is None) else {
      break
    }
    let merged = slots.mapi((i, slot) => {
      if slot is None {
        inner_slots[i]
      } else {
        slot
      }
    })
    t = merged[0]
    b = merged[1]
    tl = merged[2]
    bl = merged[3]
    tr = merged[4]
    br = merged[5]
    base = inner.base()
  }
  // The base's atom, and whether its attachments are limits.
  let atoms = []
  self.atoms(base, chain, atoms)
  let atoms = atoms.filter(a => !(a.head is Break))
  let (atom, limits) = match atoms {
    [one] => {
      // Layout shows what styles from outside the equation decided, where
      // it put the top and bottom attachments. The corner ones are beside
      // the base either way, and a top or bottom one stays over or under
      // it when its corner is taken, unless a top one joins primes there
      // (`resolve_attach`).
      let attachments = []
      match (t, tr) {
        (Some(a), None) => attachments.push(a)
        (Some(a), Some(c)) if c.is_(@library.primes_elem()) =>
          attachments.push(a)
        _ => ()
      }
      if (b, br) is (Some(a), None) {
        attachments.push(a)
      }
      let limits = match self.drawn_limits(base, attachments) {
        Some(limits) => limits
        None => limits_of(base, one, chain)
      }
      (one, limits)
    }
    atoms =>
      (
        {
          node: assemble(atoms),
          class: Some(Normal),
          head: NoHead,
          spaced: false,
        },
        false,
      )
  }
  // As Typst does: a top attachment beside the base goes to its right,
  // after primes.
  if !limits {
    match (t, tr) {
      (Some(top), Some(right)) if right.is_(@library.primes_elem()) => {
        tr = Some(right.add(top))
        t = None
      }
      (Some(top), None) => {
        tr = Some(top)
        t = None
      }
      _ => ()
    }
    if br is None {
      br = b
      b = None
    }
  }
  let script = (c : @library.Content?, part) => {
    c.map(c => self.part(c, part, around=chain))
  }
  let (t, b) = (script(t, sup_chain), script(b, sub_chain))
  let (tr, br) = (script(tr, sup_chain), script(br, sub_chain))
  let (tl, bl) = (script(tl, sup_chain), script(bl, sub_chain))
  // A large operator: its limits are OMML's.
  if atom.node is Nary(op, _, ..) && tl is None && bl is None {
    let node = if limits {
      Nary(op, sub=b, sup=t, limits=true, Row([]))
    } else {
      Nary(op, sub=br, sup=tr, limits=false, Row([]))
    }
    if (limits && tr is None && br is None) ||
      (!limits && t is None && b is None) {
      return { ..atom, node, }
    }
  }
  let mut node = atom.node
  if t is Some(_) || b is Some(_) {
    node = Limits(node, under=b, over=t)
  }
  if tr is Some(_) || br is Some(_) {
    node = Scripts(node, sub=br, sup=tr)
  }
  if tl is Some(_) || bl is Some(_) {
    node = PreScripts(node, sub=bl, sup=tl)
  }
  // An operator's name with limits still takes what follows it. Text with
  // attachments is no longer spaced (upstream's `ScriptsItem`).
  let attached = [t, b, tr, br, tl, bl].iter().any(part => part is Some(_))
  {
    ..atom,
    node,
    head: if atom.head is FuncHead {
      FuncHead
    } else {
      NoHead
    },
    spaced: atom.spaced && !attached,
  }
}

///|
/// Whether an attachment to a base is a limit (`MathLimits::active`).
fn limits_of(
  base : @library.Content,
  atom : Atom,
  chain : @library.StyleChain,
) -> Bool {
  let mut base = base
  let mut chain = chain
  while true {
    if base.is_(@library.styled_elem()) {
      chain = chain.chain(@library.StyledElem::styles(base))
      base = @library.StyledElem::child(base)
    } else if @library.EquationElem::of(base) is Some(equation) {
      base = equation.body()
    } else if @library.StretchElem::of(base) is Some(stretch) {
      base = stretch.body()
    } else if base.is_(@library.sequence_elem()) &&
      @library.SequenceElem::children(base).filter(c => {
        !c.is_(@library.space_elem())
      })
      is [one] {
      base = one
    } else {
      break
    }
  }
  let limits : @library.MathLimits = if @library.LimitsElem::of(base) is Some(l) {
    if l.inline(chain) {
      Always
    } else {
      Display
    }
  } else if @library.ScriptsElem::of(base) is Some(_) {
    Never
  } else if @library.OpElem::of(base) is Some(op) {
    if op.limits(chain) {
      Display
    } else {
      Never
    }
  } else if @library.ClassElem::of(base) is Some(class) {
    @library.MathLimits::for_class(class.class())
  } else {
    // A hidden base is a group (its tags are items of their own), which
    // has no limits (`MathItem::wrap`).
    match unsized(atom.node) {
      Chars({ text, .. }) | Nary(text, _, ..) if text.char_length() == 1 =>
        @library.MathLimits::for_char(first_char(text).unwrap())
      _ => Never
    }
  }
  limits.active(chain)
}

///|
/// Whether layout drew attachments as limits, centred under and over
/// their base, or as scripts beside it, if their glyphs show it.
fn MathReader::drawn_limits(
  self : MathReader,
  base : @library.Content,
  attachments : Array[@library.Content],
) -> Bool? {
  let extent = (contents : Array[@library.Content], once : Bool) => {
    let spans = []
    contents.each(c => leaf_spans(c, spans))
    let mut out : (Double, Double)? = None
    for span in spans {
      match (self.layout)(span) {
        // Content drawn twice (a variable used twice) is not one place.
        Some(e) if once && e.items > 1 => return None
        Some(e) =>
          out = match out {
            None => Some((e.left, e.right))
            Some((l, r)) =>
              Some((@cmp.minimum(l, e.left), @cmp.maximum(r, e.right)))
          }
        None => if once { return None }
      }
    }
    out
  }
  // What is hidden is not drawn: the glyphs do not show where it is. An
  // attachment that is all shown tells.
  let hidden = (c : @library.Content) => {
    !c.traverse(c => @library.HideElem::of(c) is None)
  }
  let shown = attachments.filter(a => !hidden(a))
  guard !hidden(base) &&
    !shown.is_empty() &&
    extent([base], true) is Some((left, right)) &&
    extent(shown, false) is Some((a_left, a_right)) else {
    return None
  }
  let centre = (left + right) / 2.0
  Some(((a_left + a_right) / 2.0 - centre).abs() < (right - left) / 4.0 + 0.5)
}

///|
/// The spans of the symbols and text in content, which its glyphs carry.
fn leaf_spans(content : @library.Content, out : Array[@syntax.Span]) -> Unit {
  if content.is_(@library.sequence_elem()) {
    @library.SequenceElem::children(content).each(c => leaf_spans(c, out))
  } else if content.is_(@library.styled_elem()) {
    leaf_spans(@library.StyledElem::child(content), out)
  } else if @library.EquationElem::of(content) is Some(e) {
    leaf_spans(e.body(), out)
  } else if @library.LimitsElem::of(content) is Some(e) {
    leaf_spans(e.body(), out)
  } else if @library.ScriptsElem::of(content) is Some(e) {
    leaf_spans(e.body(), out)
  } else if @library.ClassElem::of(content) is Some(e) {
    leaf_spans(e.body(), out)
  } else if @library.OpElem::of(content) is Some(e) {
    leaf_spans(e.text(), out)
  } else if (
      content.is_(@library.symbol_elem()) || content.is_(@library.text_elem())
    ) &&
    !content.span().is_detached() {
    out.push(content.span())
  }
}

///|
fn first_char(s : StringView) -> Char? {
  for c in s {
    return Some(c)
  }
  None
}

///|
/// An operator's name, upright as math rather than set as text.
fn upright(name : Formula) -> Formula {
  match name {
    // A name with a space (`limsup`) stays normal text, which keeps it.
    Chars({ look: Text, text, .. } as run) if !text.contains(" ") =>
      Chars({ ..run, look: Styled(Roman, bold=false, italic=false), })
    Row(nodes) => Row(nodes.map(upright))
    Sized(size, name) => Sized(size, upright(name))
    Hidden(name) => Hidden(upright(name))
    other => other
  }
}

///|
/// The formula of an equation if it shows the characters that Typst drew,
/// in any order and leaving out spaces. Set rules from outside the
/// equation that change the delimiters of matrices, vectors or cases
/// (`set math.mat(delim: "[")`) show in what Typst drew, and the formula
/// takes them.
fn match_drawn(formula : Formula, drawn : String) -> Formula? {
  let got = drawn_chars(drawn)
  let expected = drawn_chars(chars_of(formula))
  if expected == got {
    return Some(formula)
  }
  let (missing, extra) = difference(expected, got)
  let pairs : Array[(Settable, String, String, Int32)] = []
  settable_pairs(formula, pairs)
  for pair in pairs {
    let (kind, open, close, count) = pair
    let delims = drawn_chars((open + close).repeat(count))
    guard delims == missing else { continue }
    // The delimiters Typst drew instead: an opening and a closing one, the
    // same fence on both sides, or none. The repaired formula must show
    // what Typst drew.
    let (new_open, new_close) = match extra.length() {
      0 => ("", "")
      _ => {
        let distinct = []
        for c in extra {
          if !distinct.contains(c) {
            distinct.push(c)
          }
        }
        let class = (c : Char) => @unicode.default_math_class(c)
        // Typst takes only these as delimiters (`MathDelimiter::char`).
        guard distinct
          .iter()
          .all(c => class(c) is Some(Opening | Closing | Fence)) else {
          continue
        }
        match distinct {
          [fence] if open != "" && close != "" =>
            (fence.to_string(), fence.to_string())
          // One side: an opening delimiter on the left, a closing one on
          // the right (`cases(reverse: true)`), a fence where it was.
          [one] if open == "" || close == "" => {
            let one = one.to_string()
            match class(one.get_char(0).unwrap()) {
              Some(Opening) => (one, "")
              Some(Closing) => ("", one)
              _ if open == "" => ("", one)
              _ => (one, "")
            }
          }
          [a, b] if class(a) is Some(Opening) && class(b) is Some(Closing) =>
            (a.to_string(), b.to_string())
          [a, b] if class(b) is Some(Opening) && class(a) is Some(Closing) =>
            (b.to_string(), a.to_string())
          _ => continue
        }
      }
    }
    let repaired = with_delims(formula, kind, new_open, new_close)
    if drawn_chars(chars_of(repaired)) == got {
      return Some(repaired)
    }
  }
  None
}

///|
fn chars_of(formula : Formula) -> String {
  let out = StringBuilder()
  formula_chars(formula, out)
  out.to_string()
}

///|
/// The characters of text that are drawn, sorted.
fn drawn_chars(text : String) -> Array[Char] {
  // Layout draws a dotless letter as the letter with the font's `dtls`
  // feature.
  let out = text
    .iter()
    .filter(c => !math_blank(c))
    .map(c => {
      match c {
        'ı' => 'i'
        'ȷ' => 'j'
        '𝚤' => '𝑖'
        '𝚥' => '𝑗'
        c => c
      }
    })
    .to_array()
  out.sort()
  out
}

///|
/// What sorted `a` has that sorted `b` has not, and the other way round.
fn difference(a : Array[Char], b : Array[Char]) -> (Array[Char], Array[Char]) {
  let only_a = []
  let only_b = []
  let mut i = 0
  let mut j = 0
  while i < a.length() || j < b.length() {
    if j >= b.length() || (i < a.length() && a[i] < b[j]) {
      only_a.push(a[i])
      i += 1
    } else if i >= a.length() || b[j] < a[i] {
      only_b.push(b[j])
      j += 1
    } else {
      i += 1
      j += 1
    }
  }
  (only_a, only_b)
}

///|
/// The delimiters of a formula that set rules may change, with how many
/// times each pair is there.
fn settable_pairs(
  formula : Formula,
  out : Array[(Settable, String, String, Int32)],
) -> Unit {
  let opt = (f : Formula?) => if f is Some(f) { settable_pairs(f, out) }
  match formula {
    Delim(open~, close~, parts, settable~, ..) => {
      if settable != Fixed {
        match out.search_by(p => p.0 == settable) {
          Some(i) => out[i] = (settable, open, close, out[i].3 + 1)
          None => out.push((settable, open, close, 1))
        }
      }
      parts.each(p => settable_pairs(p, out))
    }
    Row(nodes) | Aligned(nodes) => nodes.each(n => settable_pairs(n, out))
    Sized(_, formula) => settable_pairs(formula, out)
    // Typst draws none of its delimiters.
    Hidden(_) => ()
    Matrix(rows, _) => rows.each(row => row.each(c => settable_pairs(c, out)))
    Chars(_) | AlignPoint => ()
    Frac(a, b, _) | Func(a, b) => {
      settable_pairs(a, out)
      settable_pairs(b, out)
    }
    Scripts(base, sub~, sup~) | PreScripts(base, sub~, sup~) => {
      settable_pairs(base, out)
      opt(sub)
      opt(sup)
    }
    Limits(base, under~, over~) => {
      settable_pairs(base, out)
      opt(under)
      opt(over)
    }
    Nary(_, sub~, sup~, body, ..) => {
      opt(sub)
      opt(sup)
      settable_pairs(body, out)
    }
    Radical(index, body) => {
      opt(index)
      settable_pairs(body, out)
    }
    Accent(_, base) | Bar(base, ..) | Brace(_, base, ..) | Cancel(base, ..) =>
      settable_pairs(base, out)
  }
}

///|
/// The formula with the settable delimiters `open` and `close` replaced.
fn with_delims(
  formula : Formula,
  kind : Settable,
  new_open : String,
  new_close : String,
) -> Formula {
  let go = (f : Formula) => with_delims(f, kind, new_open, new_close)
  let opt = (f : Formula?) => f.map(go)
  match formula {
    Delim(open=o, close=c, sep~, parts, settable~) => {
      let parts = parts.map(go)
      if settable == kind {
        match parts {
          // Delimiters set to none.
          [part] if new_open == "" && new_close == "" => part
          parts => Delim(open=new_open, close=new_close, sep~, parts, settable~)
        }
      } else {
        Delim(open=o, close=c, sep~, parts, settable~)
      }
    }
    Row(nodes) => Row(nodes.map(go))
    Aligned(nodes) => Aligned(nodes.map(go))
    Sized(size, formula) => Sized(size, go(formula))
    Hidden(formula) => Hidden(go(formula))
    Matrix(rows, align) => Matrix(rows.map(row => row.map(go)), align)
    Chars(_) | AlignPoint => formula
    Frac(a, b, kind) => Frac(go(a), go(b), kind)
    Func(a, b) => Func(go(a), go(b))
    Scripts(base, sub~, sup~) => Scripts(go(base), sub=opt(sub), sup=opt(sup))
    PreScripts(base, sub~, sup~) =>
      PreScripts(go(base), sub=opt(sub), sup=opt(sup))
    Limits(base, under~, over~) =>
      Limits(go(base), under=opt(under), over=opt(over))
    Nary(op, sub~, sup~, limits~, body) =>
      Nary(op, sub=opt(sub), sup=opt(sup), limits~, go(body))
    Radical(index, body) => Radical(opt(index), go(body))
    Accent(c, base) => Accent(c, go(base))
    Bar(base, top~) => Bar(go(base), top~)
    Brace(c, base, top~) => Brace(c, go(base), top~)
    Cancel(base, up~, down~) => Cancel(go(base), up~, down~)
  }
}

///|
fn math_blank(c : Char) -> Bool {
  c is (' ' | '\t' | '\n' | '\u{A0}' | '\u{205F}' | '\u{3000}') ||
  c is ('\u{2000}'..<='\u{200B}')
}

///|
/// The characters that Typst draws for a formula.
fn formula_chars(formula : Formula, out : StringBuilder) -> Unit {
  formula_glyphs(formula, Text, (chars, _) => out.write_string(chars))
}

///|
/// The characters that Typst draws for a formula, run by run, each with
/// the size it draws them at, from `size`, the size around the formula:
/// a part marked with another (`Formula::Sized`) is drawn at that.
fn formula_glyphs(
  formula : Formula,
  size : @library.MathSize,
  out : (String, @library.MathSize) -> Unit,
) -> Unit {
  let go = (f : Formula) => formula_glyphs(f, size, out)
  let opt = (f : Formula?) => if f is Some(f) { go(f) }
  match formula {
    Row(nodes) => nodes.each(go)
    Chars(run) => out(run.drawn, size)
    Sized(inner, formula) => formula_glyphs(formula, inner, out)
    Hidden(_) | AlignPoint => ()
    Frac(num, den, kind) => {
      go(num)
      go(den)
      // The slash is drawn at the size around the parts.
      match kind {
        Linear => out("/", size)
        Skewed => out("\u{2044}", size)
        Bar | NoBar => ()
      }
    }
    Scripts(base, sub~, sup~) | PreScripts(base, sub~, sup~) => {
      go(base)
      opt(sub)
      opt(sup)
    }
    Limits(base, under~, over~) => {
      go(base)
      opt(under)
      opt(over)
    }
    Nary(op, sub~, sup~, body, ..) => {
      out(op, size)
      opt(sub)
      opt(sup)
      go(body)
    }
    Func(name, body) => {
      go(name)
      go(body)
    }
    Delim(open~, close~, sep~, parts, ..) => {
      out(open, size)
      out(close, size)
      for i, part in parts {
        if i > 0 {
          out(sep, size)
        }
        go(part)
      }
    }
    Radical(index, body) => {
      out("√", size)
      opt(index)
      go(body)
    }
    Matrix(rows, _) => rows.each(row => row.each(go))
    Aligned(lines) => lines.each(go)
    Accent(c, base) | Brace(c, base, ..) => {
      out(c, size)
      go(base)
    }
    Bar(base, ..) | Cancel(base, ..) => go(base)
  }
}

///|
/// Whether PowerPoint leaves `MathLeading` above an equation: whether its
/// top line stacks. A display equation's lines of their own are lines of
/// its paragraph (`display_lines`), so only its first counts.
fn Formula::top_stacks(self : Formula, display~ : Bool) -> Bool {
  if display {
    display_lines(self)[0].stacks(display=true)
  } else {
    self.stacks(display=false)
  }
}

///|
/// Whether PowerPoint stacks parts of a formula one over another: a
/// fraction's or a binomial's, the rows of a matrix or of an equation
/// array (`m:eqArr`), a subscript and a superscript together, a limit or
/// a brace (with its label or without) over or under its base, an accent
/// or a bar over or under it, a root's sign over its radicand, and in a
/// display equation a large operator's limits over and under it. Its math
/// layout leaves `math_leading` above such a formula's ink, and the line
/// grows to fit it. It leaves none above a lone script, a linear fraction
/// or an operator's limits beside it, which inline it sets beside the
/// operator even as `undOvr` (measured in PowerPoint 16.115 at 16 to
/// 40pt). Over a limit, a brace's label or an accent it leaves about half
/// (0.07em at 40pt), and over a subscript and a superscript together up
/// to 1.7pt less at 16 and 32pt, which the whole leading overestimates. A
/// skewed fraction and the forms under a base were not measured: they are
/// taken as their measured kin.
fn Formula::stacks(self : Formula, display~ : Bool) -> Bool {
  let any = (formulas : Array[Formula]) => {
    formulas.iter().any(f => f.stacks(display~))
  }
  let opt = (f : Formula?) => f is Some(f) && f.stacks(display~)
  match self {
    Chars(_) | AlignPoint => false
    Frac(num, den, Linear) => num.stacks(display~) || den.stacks(display~)
    // One row stacks nothing.
    Matrix(rows, _) => rows.length() > 1 || rows.iter().any(any)
    // An equation array's rows; a display equation's lines of their own
    // are its paragraph's (`display_lines`).
    Aligned(lines) => lines.length() > 1 || any(lines)
    Frac(_, _, Bar | NoBar | Skewed)
    | Limits(_, ..)
    | Brace(_, _, ..)
    | Accent(_, _)
    | Bar(_, ..)
    | Radical(_, _)
    | Scripts(_, sub=Some(_), sup=Some(_))
    | PreScripts(_, sub=Some(_), sup=Some(_)) => true
    Nary(_, sub~, sup~, limits~, body) =>
      (display && limits && (sub is Some(_) || sup is Some(_))) ||
      opt(sub) ||
      opt(sup) ||
      body.stacks(display~)
    Row(nodes) => any(nodes)
    Delim(parts, ..) => any(parts)
    Scripts(base, sub~, sup~) | PreScripts(base, sub~, sup~) =>
      base.stacks(display~) || opt(sub) || opt(sup)
    Func(name, body) => name.stacks(display~) || body.stacks(display~)
    // A phantom takes the room of what it hides.
    Cancel(base, ..) | Sized(_, base) | Hidden(base) => base.stacks(display~)
  }
}

///|
/// How many levels smaller than its text Typst draws a formula's largest
/// glyphs: 0 at the size of its text (display and text style, which Typst
/// sets alike), 1 in scripts, 2 in scripts of scripts; `None` if it draws
/// none (spacing draws no glyph). `size` is the size around it. A
/// fraction's parts, scripts and limits are marked with their size where
/// it differs (`Formula::Sized`), so an inline fraction alone draws all its
/// glyphs a level smaller; the slash of a skewed or linear one is at the
/// size around it (`formula_glyphs`).
fn Formula::glyph_level(self : Formula, size : @library.MathSize) -> Int32? {
  let level : Ref[Int32?] = { val: None, }
  formula_glyphs(self, size, (chars, at) => {
    guard chars.iter().any(c => !math_blank(c)) else { return }
    let here = match at {
      Display | Text => 0
      Script => 1
      ScriptScript => 2
    }
    level.val = Some(@cmp.minimum(level.val.unwrap_or(here), here))
  })
  level.val
}

///|
/// Where an equation's sources are in its structure, for finding its
/// lines (`split_lines`). Typst breaks an inline equation only between the
/// pieces of its top-level row (`MathRun::into_par_items`: a fenced body's
/// pieces are in the row, `math/fenced.rs`, and a horizontal fraction is
/// its numerator, a slash and its denominator), so a piece is on one line.
/// An inline equation of several rows is one frame, and a display
/// equation's rows are lines of their own in PowerPoint (`display_lines`)
/// unless they align: an equation array is one line.
priv struct EquationShape {
  /// The pieces each source is in, in the order they are drawn: content
  /// drawn twice (`#let`) has one source in two places.
  places : Map[@syntax.Span, Array[Int32]]
  /// The pieces, by number.
  pieces : Array[RowPiece]
  /// Whether it is one line, as an inline equation or an equation array.
  whole : Bool
  /// How many rows it has.
  rows : Int32
}

///|
/// A piece of an equation's top-level row (`EquationShape`).
priv struct RowPiece {
  /// Its source, which a fraction's bar has.
  span : @syntax.Span
  /// The row (between top-level line breaks) it is in.
  row : Int32
  /// Whether its glyph may be off the line's baseline: a fence's
  /// delimiter or separator, which Typst may stretch about the axis, or a
  /// large operator, centred on it.
  off : Bool
  /// The source of its base, if that is text on its baseline (a letter
  /// or a symbol, not a large operator, under scripts or limits).
  base : @syntax.Span?
  /// Its class as Typst resolves it (`process.rs`): a variable operator
  /// (`+`, `-`) is binary after an operand, else stays variable.
  mut class : @unicode.MathClass
  /// Whether it is in script size, where Typst adds no space around
  /// operators.
  script : Bool
  /// Whether Typst may break the line after it (`MathRun::into_par_items`):
  /// a binary operator not before a closing delimiter, a relation not
  /// before another or a closing delimiter.
  mut breaks : Bool
  /// The space between it and the next piece of its row, in em
  /// (`math_spacing_between`): medium around a binary operator, thick
  /// around a relation, thin after punctuation and around a large
  /// operator; none in script size, or after a horizontal fraction's
  /// slash.
  mut after : Double
}

///|
/// Where the sources of an equation's body are (`EquationShape`).
fn equation_shape(body : @library.Content, whole~ : Bool) -> EquationShape {
  let places : Map[@syntax.Span, Array[Int32]] = Map([])
  let pieces : Array[RowPiece] = []
  let slashes : Array[Int32] = []
  // The pieces explicit spacing (`h`) comes before, which stops automatic
  // spacing (`preprocess`).
  let spaced : Set[Int32] = Set([])
  let mut row = 0
  let piece = (
    content : @library.Content,
    chain : @library.StyleChain,
    off : Bool,
    base : @syntax.Span?,
    deep : Bool,
    class : @unicode.MathClass,
  ) => {
    let id = pieces.length()
    pieces.push({
      span: content.span(),
      row,
      off,
      base,
      class,
      script: size_in(chain) is (Script | ScriptScript),
      breaks: false,
      after: 0.0,
    })
    let place = (span : @syntax.Span) => {
      if !span.is_detached() {
        match places.get(span) {
          Some(ids) => ids.push(id)
          None => places[span] = [id]
        }
      }
    }
    if deep {
      content.traverse(c => {
        place(c.span())
        true
      })
      |> ignore
    } else {
      place(content.span())
    }
  }
  // As the formula is read (`MathReader::atoms`): styles from inside
  // the equation, an `lr`'s pieces as Typst resolves them (`lr_parts`).
  fn visit(
    content : @library.Content,
    chain : @library.StyleChain,
    fence : Bool,
  ) -> Unit {
    if content.is_(@library.sequence_elem()) {
      @library.SequenceElem::children(content).each(c => visit(c, chain, fence))
    } else if content.is_(@library.styled_elem()) {
      visit(
        @library.StyledElem::child(content),
        chain.chain(@library.StyledElem::styles(content)),
        fence,
      )
    } else if @library.EquationElem::of(content) is Some(equation) {
      visit(equation.body(), chain, fence)
    } else if @library.LrElem::of(content) is Some(lr) {
      let { body, children, first, end, open, close, } = lr_parts(
        lr.body(),
        chain,
      )
      if open == "" && close == "" {
        visit(body, chain, fence)
      } else {
        for k, entry in children {
          let (child, inner) = entry
          // Its delimiters and separators.
          if k < first || k >= end || @library.MidElem::of(child) is Some(_) {
            piece(child, chain, true, None, true, piece_class(child))
          } else {
            visit(child, inner, false)
          }
        }
      }
    } else if content.is_(@library.linebreak_elem()) {
      row += 1
    } else if content.is_(@library.space_elem()) ||
      content.is_(@library.align_point_elem()) {
      // A source space is kept only between spaced items, and alignment
      // is resolved later: neither is an item of the row.
      ()
    } else if @library.HElem::of(content) is Some(_) {
      spaced.insert(pieces.length())
    } else if @library.FracElem::of(content) is Some(frac) &&
      frac.style(chain) is Horizontal {
      // Its numerator and denominator are one item each
      // (`resolve_horizontal_frac`).
      piece(frac.num(), chain, false, None, true, Normal)
      piece(content, chain, false, None, false, Binary)
      piece(frac.denom(), chain, false, None, true, Normal)
      // Its slash has no space around it.
      slashes.push(pieces.length() - 2)
    } else {
      let large = @library.SymbolElem::of(content) is Some(symbol) &&
        symbol
        .text()
        .iter()
        .any(c => @unicode.default_math_class(c) is Some(Large))
      piece(
        content,
        chain,
        fence || large,
        piece_base(content),
        true,
        piece_class(content),
      )
    }
  }
  visit(body, @library.StyleChain::empty(), false)
  // A final linebreak starts no row (`preprocess` strips it).
  let rows = pieces.fold(init=1, (n, p) => @cmp.maximum(n, p.row + 1))
  // The piece before and after each in its row, as `preprocess` and
  // `into_par_items` see them: explicit spacing between is a space.
  let before = (id : Int32) => {
    if id > 0 && pieces[id - 1].row == pieces[id].row && !spaced.contains(id) {
      Some(pieces[id - 1].class)
    } else {
      None
    }
  }
  let after = (id : Int32) => {
    if id + 1 < pieces.length() && pieces[id + 1].row == pieces[id].row {
      Some(
        if spaced.contains(id + 1) {
          @unicode.MathClass::Space
        } else {
          pieces[id + 1].class
        },
      )
    } else {
      None
    }
  }
  for id, piece in pieces {
    if piece.class is Vary &&
      before(id) is Some(Normal | Alphabetic | Closing | Fence) {
      piece.class = Binary
    }
  }
  for id, piece in pieces {
    let next = after(id)
    // An inline equation of several rows is one frame
    // (`MathRun::is_multiline`).
    piece.breaks = rows == 1 &&
      (match piece.class {
        Binary => !(next is Some(Closing))
        Relation => !(next is Some(Relation | Closing))
        _ => false
      })
    piece.after = match next {
      Some(Space) | None => 0.0
      _ if slashes.contains(id) => 0.0
      Some(class) =>
        math_spacing(piece.class, piece.script, class, pieces[id + 1].script)
    }
  }
  { places, pieces, whole, rows, }
}

///|
/// The automatic space between two items of a row of these classes, in em,
/// where neither is spaced text (`math_spacing_between` in `process.rs`):
/// none in script size but around large operators.
fn math_spacing(
  left : @unicode.MathClass,
  left_script : Bool,
  right : @unicode.MathClass,
  right_script : Bool,
) -> Double {
  let thin = 1.0 / 6.0
  let medium = 2.0 / 9.0
  let thick = 5.0 / 18.0
  match (left, right) {
    (_, Punctuation) => 0.0
    (Punctuation, _) if !left_script => thin
    (Opening, _) | (_, Closing) => 0.0
    (Relation, Relation) => 0.0
    (Relation, _) if !left_script => thick
    (_, Relation) if !right_script => thick
    (Binary, _) if !left_script => medium
    (_, Binary) if !right_script => medium
    (Large, Opening | Fence) => 0.0
    (Large, _) | (_, Large) => thin
    _ => 0.0
  }
}

///|
/// The class Typst gives a piece of a row before resolving it
/// (`MathClass` of its item): a letter's or symbol's own, an attachment's
/// base's, a `class` element's; others are normal.
fn piece_class(content : @library.Content) -> @unicode.MathClass {
  let mut base = content
  while true {
    if base.is_(@library.styled_elem()) {
      base = @library.StyledElem::child(base)
    } else if @library.MathAttachElem::of(base) is Some(attach) {
      base = attach.base()
    } else if @library.LimitsElem::of(base) is Some(limits) {
      base = limits.body()
    } else if @library.ScriptsElem::of(base) is Some(scripts) {
      base = scripts.body()
    } else {
      break
    }
  }
  if @library.ClassElem::of(base) is Some(class) {
    return class.class()
  }
  if @library.OpElem::of(base) is Some(_) {
    return Large
  }
  let text = match @library.SymbolElem::of(base) {
    Some(symbol) => symbol.text()
    None =>
      match @library.TextElem::of(base) {
        Some(text) => text.text()
        None => return Normal
      }
  }
  match text.iter().next() {
    Some(c) if text.char_length() == 1 =>
      @unicode.default_math_class(c).unwrap_or(Normal)
    _ => Normal
  }
}

///|
/// The piece of a row an item's glyphs are in, where their sources tell
/// it alone (`EquationShape::places`).
fn EquationShape::piece_of(self : EquationShape, item : Item) -> Int32? {
  for glyph in item.source.glyphs {
    guard self.places.get(glyph.span) is Some(ids) else { continue }
    if ids.iter().all(id => id == ids[0]) {
      return Some(ids[0])
    }
  }
  None
}

///|
/// The source of a piece's base, if it is a letter or a symbol on the
/// baseline under scripts or limits (`RowPiece::base`).
fn piece_base(content : @library.Content) -> @syntax.Span? {
  guard @library.MathAttachElem::of(content) is Some(attach) else {
    return None
  }
  let mut base = attach.base()
  while true {
    if base.is_(@library.styled_elem()) {
      base = @library.StyledElem::child(base)
    } else if @library.LimitsElem::of(base) is Some(limits) {
      base = limits.body()
    } else if @library.ScriptsElem::of(base) is Some(scripts) {
      base = scripts.body()
    } else {
      break
    }
  }
  if @library.TextElem::of(base) is Some(_) {
    return Some(base.span())
  }
  guard @library.SymbolElem::of(base) is Some(symbol) &&
    symbol
    .text()
    .iter()
    .all(c => !(@unicode.default_math_class(c) is Some(Large))) else {
    return None
  }
  Some(base.span())
}
