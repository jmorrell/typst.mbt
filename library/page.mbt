// Port of the castable value types of `typst-library/src/layout/page.rs`
// (`Margin`, `Binding`, `PageRanges`, `PageRange`, `Parity`, `Paper`) and
// the `PageElem` field hooks.

// PageElem hooks

///|
fn page_elem_init(e : Element) -> Unit {
  // The page constructor is special: It doesn't create a page element.
  // Instead, it just ensures that the passed content lives in a separate
  // page and styles it. Because no element node is produced, `show` rules
  // can't match `page`; use `set` rules instead.
  e.hooks().construct = Some((engine, args) => {
    let styles = e.set_fields(engine, args)
    let body : Content = args.expect("body")
    Content::sequence([
      pagebreak_shared_weak(),
      // We put an effectless, invisible non-tag element on the page. This has
      // two desirable consequences:
      // - The page is kept even if the body is empty
      // - The page doesn't inherit shared styles from the body
      Content::new(flush_elem(), []),
      body,
      pagebreak_shared_boundary(),
    ]).styled_with_map(styles)
  })
}

///|
/// A weak page break (upstream `PagebreakElem::shared_weak`).
fn pagebreak_shared_weak() -> Content {
  Content::new(pagebreak_elem(), []).with_field(pagebreak_elem_weak, Bool(true))
}

///|
/// A weak boundary page break (upstream `PagebreakElem::shared_boundary`).
fn pagebreak_shared_boundary() -> Content {
  pagebreak_shared_weak().with_field(pagebreak_elem_boundary, Bool(true))
}

///|
/// Get the globally shared weak pagebreak element.
pub fn PagebreakElem::shared_weak() -> Content {
  pagebreak_shared_weak()
}

///|
/// Get the globally shared boundary pagebreak element.
pub fn PagebreakElem::shared_boundary() -> Content {
  pagebreak_shared_boundary()
}

///|
fn page_elem_paper_default() -> Value {
  Paper::a4().into_value()
}

///|
fn page_elem_width_default() -> Value {
  (Custom(Length::from_abs(Paper::a4().width())) : Smart[Length]).into_value()
}

///|
fn page_elem_height_default() -> Value {
  (Custom(Length::from_abs(Paper::a4().height())) : Smart[Length]).into_value()
}

///|
fn page_elem_width_parse(
  _engine : Engine,
  args : Args,
  locals : ParseLocals,
) -> Value? raise SourceError {
  let paper : Paper? = args.named_or_find("paper")
  locals.set("paper", paper.map(paper => paper.into_value()))
  let width : Smart[Length]? = args.named("width")
  match width {
    Some(width) => Some(width.into_value())
    None =>
      paper.map(paper => {
        let width : Smart[Length] = Custom(Length::from_abs(paper.width()))
        width.into_value()
      })
  }
}

///|
fn page_elem_height_parse(
  _engine : Engine,
  args : Args,
  locals : ParseLocals,
) -> Value? raise SourceError {
  let height : Smart[Length]? = args.named("height")
  match height {
    Some(height) => Some(height.into_value())
    None =>
      match locals.get("paper") {
        Some(Str(name)) =>
          Paper::from_name(name).map(paper => {
            let height : Smart[Length] = Custom(
              Length::from_abs(paper.height()),
            )
            height.into_value()
          })
        _ => None
      }
  }
}

///|
fn page_elem_margin_fold(inner : Value, outer : Value) -> Value {
  fold_with((Ty::new() : Ty[Smart[Margin[Smart[Rel[Length]]]]]), inner, outer)
}

///|
fn page_elem_bleed_default() -> Value {
  (Margin::splat(None) : Margin[Rel[Length]]).into_value()
}

// Margin

///|
/// Specification of the page's margins.
#derive(Eq, Hash, Debug)
pub(all) struct Margin[T] {
  /// The margins for each side.
  sides : Sides[T?]
  /// Whether to swap `left` and `right` to make them `inside` and `outside`
  /// (when to swap depends on the binding).
  two_sided : Bool?
}

///|
/// Create an instance with four equal components.
pub fn[T] Margin::splat(value : T?) -> Margin[T] {
  { sides: Sides::splat(value), two_sided: None, }
}

///|
pub impl[T : Fold] Fold for Margin[T] with fn fold(self, outer) {
  {
    sides: self.sides.fold(outer.sides),
    two_sided: Fold::fold(self.two_sided, outer.two_sided),
  }
}

///|
pub impl[T : Reflect] Reflect for Margin[T] with fn input() {
  T::input().union_with(Type(Type::dict()))
}

///|
pub impl[T : Reflect] Reflect for Margin[T] with fn output() {
  T::input().union_with(Type(Type::dict()))
}

///|
pub impl[T : Reflect] Reflect for Margin[T] with fn castable(value) {
  T::castable(value) || value is Dict(_)
}

///|
pub impl[T : IntoValue + Eq] IntoValue for Margin[T] with fn into_value(self) {
  let two_sided = self.two_sided.unwrap_or(false)
  if !two_sided && self.sides.is_uniform() && self.sides.left is Some(left) {
    return IntoValue::into_value(left)
  }
  let dict = Dict::new()
  let handle = (key : String, component : T?) => {
    if component is Some(c) {
      dict.insert(key, IntoValue::into_value(c))
    }
  }
  handle("top", self.sides.top)
  handle("bottom", self.sides.bottom)
  if two_sided {
    handle("inside", self.sides.left)
    handle("outside", self.sides.right)
  } else {
    handle("left", self.sides.left)
    handle("right", self.sides.right)
  }
  Dict(dict)
}

///|
pub extend Margin with IntoValue::{into_value}

///|
pub impl[T : FromValue] FromValue for Margin[T] with fn from_value(value) {
  if castable_of((Ty::new() : Ty[T]), value) {
    let v = T::from_value(value)
    return Margin::splat(Some(v))
  }
  if value is Dict(dict) {
    let dict = dict.copy()
    let take : (String) -> T? raise HintedError = key => {
      dict_take_cast(dict, key)
    }
    let rest = take("rest")
    let x = take("x") |> opt_or(rest)
    let y = take("y") |> opt_or(rest)
    let top = take("top") |> opt_or(y)
    let bottom = take("bottom") |> opt_or(y)
    let outside = take("outside")
    let inside = take("inside")
    let left = take("left")
    let right = take("right")
    let implicitly_two_sided = outside is Some(_) || inside is Some(_)
    let implicitly_not_two_sided = left is Some(_) || right is Some(_)
    if implicitly_two_sided && implicitly_not_two_sided {
      bail(
        "`inside` and `outside` are mutually exclusive with `left` and `right`",
      )
    }

    // - If 'implicitly_two_sided' is false here, then
    //   'implicitly_not_two_sided' will be guaranteed to be true
    //    due to the previous two 'if' conditions.
    // - If both are false, this means that this margin change does not
    //   affect lateral margins, and thus shouldn't make a difference on
    //   the 'two_sided' attribute of this margin.
    let two_sided = if implicitly_two_sided || implicitly_not_two_sided {
      Some(implicitly_two_sided)
    } else {
      None
    }
    dict.finish([
      "left", "top", "right", "bottom", "outside", "inside", "x", "y", "rest",
    ])
    return {
      sides: {
        left: inside |> opt_or(left) |> opt_or(x),
        top,
        right: outside |> opt_or(right) |> opt_or(x),
        bottom,
      },
      two_sided,
    }
  }
  raise HintedError(
    input_of((Ty::new() : Ty[T])).union_with(Type(Type::dict())).error(value),
  )
}

///|
pub extend Margin with FromValue::{from_value}

// Binding

///|
/// Specification of the page's binding (upstream `Binding`).
#derive(Eq, Hash, Debug)
pub(all) enum PageBinding {
  /// Bound on the left, as customary in LTR languages.
  Left
  /// Bound on the right, as customary in RTL languages.
  Right
}

///|
/// Whether to swap left and right margin for the page with this number.
pub fn PageBinding::swap(self : PageBinding, number : Int32) -> Bool {
  match self {
    // Left-bound must swap on even pages
    // (because it is correct on the first page).
    Left => number % 2 == 0
    // Right-bound must swap on odd pages
    // (because it is wrong on the first page).
    Right => number % 2 == 1
  }
}

///|
pub impl Reflect for PageBinding with fn input() {
  Type(Type::alignment())
}

///|
pub impl Reflect for PageBinding with fn output() {
  Type(Type::alignment())
}

///|
pub impl Reflect for PageBinding with fn castable(v) {
  v is Dyn(Alignment(_))
}

///|
pub extend PageBinding with Reflect::{output, input, castable}

///|
pub impl IntoValue for PageBinding with fn into_value(self) {
  match self {
    Left => Dyn(Alignment(alignment_left))
    Right => Dyn(Alignment(alignment_right))
  }
}

///|
pub impl FromValue for PageBinding with fn from_value(v) {
  match v {
    Dyn(Alignment(H(Left))) => Left
    Dyn(Alignment(H(Right))) => Right
    Dyn(Alignment(_)) => bail("must be `left` or `right`")
    v => raise HintedError(PageBinding::input().error(v))
  }
}

// PageRanges

///|
/// A list of page ranges to be exported.
#derive(Eq, Hash, Debug)
pub(all) struct PageRanges(Array[PageRange])

///|
pub impl Reflect for PageRanges with fn input() {
  PageRange::input().union_with(Type(Type::array()))
}

///|
pub impl Reflect for PageRanges with fn output() {
  PageRanges::input()
}

///|
pub impl Reflect for PageRanges with fn castable(v) {
  PageRange::castable(v) || v is Array(_)
}

///|
pub extend PageRanges with Reflect::{output, input, castable}

///|
pub impl IntoValue for PageRanges with fn into_value(self) {
  Array(Arr::from_array(self.0.map(range => range.into_value())))
}

///|
pub impl FromValue for PageRanges with fn from_value(v) {
  if PageRange::castable(v) {
    return PageRanges([PageRange::from_value(v)])
  }
  match v {
    Array(array) => PageRanges(array.items.map(v => PageRange::from_value(v)))
    v => raise HintedError(PageRanges::input().error(v))
  }
}

///|
/// Check if a page, given its number, should be included when exporting
/// the document while restricting the exported pages to these page ranges.
pub fn PageRanges::includes_page(self : PageRanges, page : Int32) -> Bool {
  self.0.any(range => {
    match (range.start, range.end) {
      (Some(start), Some(end)) => start <= page && page <= end
      (Some(start), None) => start <= page
      (None, Some(end)) => page <= end
      (None, None) => true
    }
  })
}

///|
/// A range of pages to export.
///
/// The range is one-indexed. For example, `1..=3` indicates the first,
/// second and third pages should be exported.
#derive(Eq, Hash, Debug)
pub(all) struct PageRange {
  start : Int32?
  end : Int32?
}

///|
pub impl Reflect for PageRange with fn input() {
  CastInfo::Type(Type::int()).union_with(Type(Type::dict()))
}

///|
pub impl Reflect for PageRange with fn output() {
  PageRange::input()
}

///|
pub impl Reflect for PageRange with fn castable(v) {
  v is (Int(_) | Dict(_))
}

///|
pub extend PageRange with Reflect::{output, input, castable}

///|
pub impl IntoValue for PageRange with fn into_value(self) {
  let nr = (n : Int32?) => {
    match n {
      Some(n) => Value::Int(n.to_int64())
      None => Value::None
    }
  }
  Dict(Dict::from_pairs([("from", nr(self.start)), ("to", nr(self.end))]))
}

///|
pub extend PageRange with IntoValue::{into_value}

///|
pub impl FromValue for PageRange with fn from_value(v) {
  match v {
    Int(nr) => {
      let nr = parse_page_number(nr)
      { start: Some(nr), end: Some(nr), }
    }
    Dict(dict) => {
      let dict = dict.copy()
      let parse_nr : (String) -> Int32? raise HintedError = key => {
        if dict.contains(key) {
          let nr : Int64 = FromValue::from_value(dict.take(key))
          Some(parse_page_number(nr))
        } else {
          None
        }
      }
      let start = parse_nr("from")
      let end = parse_nr("to")
      dict.finish(["from", "to"])
      if start is None && end is None {
        bail("page range must not be empty")
      }
      if start is Some(s) && end is Some(e) && s > e {
        bail("start of page range cannot be larger than end")
      }
      { start, end, }
    }
    v => raise HintedError(PageRange::input().error(v))
  }
}

///|
pub extend PageRange with FromValue::{from_value}

///|
fn parse_page_number(nr : Int64) -> Int32 raise HintedError {
  if nr < 1L {
    bail("page numbers start at one")
  }
  if nr > 0x7FFFFFFFL {
    bail("not a valid page number")
  }
  nr.to_int()
}

// Parity

///|
/// Whether something should be even or odd.
#derive(Eq, Hash, Debug)
pub(all) enum Parity {
  /// Next page will be an even page.
  Even
  /// Next page will be an odd page.
  Odd
}

///|
let parity_names : ReadOnlyArray[String] = ["even", "odd"]

///|
pub impl Reflect for Parity with fn input() {
  str_names_input(parity_names)
}

///|
pub impl Reflect for Parity with fn output() {
  Parity::input()
}

///|
pub impl Reflect for Parity with fn castable(v) {
  str_names_find(parity_names, v) is Some(_)
}

///|
pub extend Parity with Reflect::{output, input, castable}

///|
pub impl IntoValue for Parity with fn into_value(self) {
  match self {
    Even => Str("even")
    Odd => Str("odd")
  }
}

///|
pub impl FromValue for Parity with fn from_value(v) {
  match str_names_find(parity_names, v) {
    Some(0) => Even
    Some(_) => Odd
    None => raise HintedError(Parity::input().error(v))
  }
}

///|
/// Whether the given number matches the parity.
pub fn Parity::matches(self : Parity, number : Int32) -> Bool {
  match self {
    Even => number % 2 == 0
    Odd => number % 2 == 1
  }
}

// Paper

///|
/// Specification of a paper.
#derive(Eq, Hash, Debug)
pub(all) struct Paper {
  /// The name of the paper.
  name : String
  /// The width of the paper in millimeters.
  width : Double
  /// The height of the paper in millimeters.
  height : Double
}

///|
/// The width of the paper.
pub fn Paper::width(self : Paper) -> Abs {
  Abs::mm(self.width)
}

///|
/// The height of the paper.
pub fn Paper::height(self : Paper) -> Abs {
  Abs::mm(self.height)
}

///|
/// The A4 paper.
pub fn Paper::a4() -> Paper {
  { name: "a4", width: 210.0, height: 297.0, }
}

///|
/// The paper with the given name (as matched by the cast).
pub fn Paper::from_name(name : String) -> Paper? {
  for p in papers()[:] {
    if p.0 == name {
      return Some({ name: p.0, width: p.1, height: p.2, })
    }
  }
  None
}

///|
pub impl Reflect for Paper with fn input() {
  str_names_input(papers().map(p => p.0))
}

///|
pub impl Reflect for Paper with fn output() {
  Paper::input()
}

///|
pub impl Reflect for Paper with fn castable(v) {
  v is Str(name) && Paper::from_name(name) is Some(_)
}

///|
pub extend Paper with Reflect::{output, input, castable}

///|
pub impl IntoValue for Paper with fn into_value(self) {
  Str(self.name)
}

///|
pub extend Paper with IntoValue::{into_value}

///|
pub impl FromValue for Paper with fn from_value(v) {
  if v is Str(name) && Paper::from_name(name) is Some(paper) {
    return paper
  }
  raise HintedError(Paper::input().error(v))
}

///|
// All paper sizes in mm.
//
// Resources:
// - https://papersizes.io/
// - https://en.wikipedia.org/wiki/Paper_size
// - https://www.theedkins.co.uk/jo/units/oldunits/print.htm
// - https://vintagepaper.co/blogs/news/traditional-paper-sizes
let papers_packed : Bytes = b"k\x02a0\x00\x00\x00\x00\x00H\x8a@\x00\x00\x00\x00\x00\x94\x92@\x02a1\x00\x00\x00\x00\x00\x90\x82@\x00\x00\x00\x00\x00H\x8a@\x02a2\x00\x00\x00\x00\x00@z@\x00\x00\x00\x00\x00\x90\x82@\x02a3\x00\x00\x00\x00\x00\x90r@\x00\x00\x00\x00\x00@z@\x02a4\x00\x00\x00\x00\x00@j@\x00\x00\x00\x00\x00\x90r@\x02a5\x00\x00\x00\x00\x00\x80b@\x00\x00\x00\x00\x00@j@\x02a6\x00\x00\x00\x00\x00@Z@\x00\x00\x00\x00\x00\x80b@\x02a7\x00\x00\x00\x00\x00\x80R@\x00\x00\x00\x00\x00@Z@\x02a8\x00\x00\x00\x00\x00\x00J@\x00\x00\x00\x00\x00\x80R@\x02a9\x00\x00\x00\x00\x00\x80B@\x00\x00\x00\x00\x00\x00J@\x03a10\x00\x00\x00\x00\x00\x00:@\x00\x00\x00\x00\x00\x80B@\x03a11\x00\x00\x00\x00\x00\x002@\x00\x00\x00\x00\x00\x00:@\x06iso-b1\x00\x00\x00\x00\x00\x18\x86@\x00\x00\x00\x00\x00@\x8f@\x06iso-b2\x00\x00\x00\x00\x00@\x7f@\x00\x00\x00\x00\x00\x18\x86@\x06iso-b3\x00\x00\x00\x00\x00\x10v@\x00\x00\x00\x00\x00@\x7f@\x06iso-b4\x00\x00\x00\x00\x00@o@\x00\x00\x00\x00\x00\x10v@\x06iso-b5\x00\x00\x00\x00\x00\x00f@\x00\x00\x00\x00\x00@o@\x06iso-b6\x00\x00\x00\x00\x00@_@\x00\x00\x00\x00\x00\x00f@\x06iso-b7\x00\x00\x00\x00\x00\x00V@\x00\x00\x00\x00\x00@_@\x06iso-b8\x00\x00\x00\x00\x00\x00O@\x00\x00\x00\x00\x00\x00V@\x06iso-c3\x00\x00\x00\x00\x00@t@\x00\x00\x00\x00\x00\xa0|@\x06iso-c4\x00\x00\x00\x00\x00\xa0l@\x00\x00\x00\x00\x00@t@\x06iso-c5\x00\x00\x00\x00\x00@d@\x00\x00\x00\x00\x00\xa0l@\x06iso-c6\x00\x00\x00\x00\x00\x80\x5c@\x00\x00\x00\x00\x00@d@\x06iso-c7\x00\x00\x00\x00\x00@T@\x00\x00\x00\x00\x00\x80\x5c@\x06iso-c8\x00\x00\x00\x00\x00\x80L@\x00\x00\x00\x00\x00@T@\x06din-d3\x00\x00\x00\x00\x00\x00q@\x00\x00\x00\x00\x00\x10x@\x06din-d4\x00\x00\x00\x00\x00\x00h@\x00\x00\x00\x00\x00\x00q@\x06din-d5\x00\x00\x00\x00\x00\x00a@\x00\x00\x00\x00\x00\x00h@\x06din-d6\x00\x00\x00\x00\x00\x00X@\x00\x00\x00\x00\x00\x00a@\x06din-d7\x00\x00\x00\x00\x00\x00Q@\x00\x00\x00\x00\x00\x00X@\x06din-d8\x00\x00\x00\x00\x00\x00H@\x00\x00\x00\x00\x00\x00Q@\x06sis-g5\x00\x00\x00\x00\x00 e@\x00\x00\x00\x00\x00\xe0m@\x06sis-e5\x00\x00\x00\x00\x00\xc0\x5c@\x00\x00\x00\x00\x00\x80k@\x06ansi-a\x00\x00\x00\x00\x00\x00k@\x00\x00\x00\x00\x00pq@\x06ansi-b\x00\x00\x00\x00\x00pq@\x00\x00\x00\x00\x00\x00{@\x06ansi-c\x00\x00\x00\x00\x00\x00{@\x00\x00\x00\x00\x00x\x81@\x06ansi-d\x00\x00\x00\x00\x00x\x81@\x00\x00\x00\x00\x00\x00\x8b@\x06ansi-e\x00\x00\x00\x00\x00\x00\x8b@\x00\x00\x00\x00\x00x\x91@\x06arch-a\x00\x00\x00\x00\x00\xa0l@\x00\x00\x00\x00\x00\x10s@\x06arch-b\x00\x00\x00\x00\x00\x10s@\x00\x00\x00\x00\x00\x90|@\x06arch-c\x00\x00\x00\x00\x00\x90|@\x00\x00\x00\x00\x00\x10\x83@\x06arch-d\x00\x00\x00\x00\x00\x10\x83@\x00\x00\x00\x00\x00\x90\x8c@\x07arch-e1\x00\x00\x00\x00\x00\xd0\x87@\x00\x00\x00\x00\x00\xac\x90@\x06arch-e\x00\x00\x00\x00\x00\x90\x8c@\x00\x00\x00\x00\x00\x0c\x93@\x06jis-b0\x00\x00\x00\x00\x00\x18\x90@\x00\x00\x00\x00\x00\xc0\x96@\x06jis-b1\x00\x00\x00\x00\x00\xc0\x86@\x00\x00\x00\x00\x00\x18\x90@\x06jis-b2\x00\x00\x00\x00\x00\x18\x80@\x00\x00\x00\x00\x00\xc0\x86@\x06jis-b3\x00\x00\x00\x00\x00\xc0v@\x00\x00\x00\x00\x00\x18\x80@\x06jis-b4\x00\x00\x00\x00\x00\x10p@\x00\x00\x00\x00\x00\xc0v@\x06jis-b5\x00\x00\x00\x00\x00\xc0f@\x00\x00\x00\x00\x00\x10p@\x06jis-b6\x00\x00\x00\x00\x00\x00`@\x00\x00\x00\x00\x00\xc0f@\x06jis-b7\x00\x00\x00\x00\x00\xc0V@\x00\x00\x00\x00\x00\x00`@\x06jis-b8\x00\x00\x00\x00\x00\x00P@\x00\x00\x00\x00\x00\xc0V@\x06jis-b9\x00\x00\x00\x00\x00\x80F@\x00\x00\x00\x00\x00\x00P@\x07jis-b10\x00\x00\x00\x00\x00\x00@@\x00\x00\x00\x00\x00\x80F@\x07jis-b11\x00\x00\x00\x00\x00\x006@\x00\x00\x00\x00\x00\x00@@\x06sac-d0\x00\x00\x00\x00\x00\xe0\x87@\x00\x00\x00\x00\x00\xa0\x90@\x06sac-d1\x00\x00\x00\x00\x00\xa0\x80@\x00\x00\x00\x00\x00\xc0\x87@\x06sac-d2\x00\x00\x00\x00\x00\xc0w@\x00\x00\x00\x00\x00\x80\x80@\x06sac-d3\x00\x00\x00\x00\x00\x80p@\x00\x00\x00\x00\x00\x80w@\x06sac-d4\x00\x00\x00\x00\x00\x80g@\x00\x00\x00\x00\x00@p@\x06sac-d5\x00\x00\x00\x00\x00@`@\x00\x00\x00\x00\x00\x00g@\x06sac-d6\x00\x00\x00\x00\x00\x00W@\x00\x00\x00\x00\x00\x80_@\x08iso-id-1ffffffU@=\x0a\xd7\xa3p\xfdJ@\x08iso-id-2\x00\x00\x00\x00\x00\x80R@\x00\x00\x00\x00\x00@Z@\x08iso-id-3\x00\x00\x00\x00\x00\x00V@\x00\x00\x00\x00\x00@_@\x07asia-f4\x00\x00\x00\x00\x00@j@\x00\x00\x00\x00\x00\xa0t@\x10jp-shiroku-ban-4\x00\x00\x00\x00\x00\x80p@\x00\x00\x00\x00\x00\xb0w@\x10jp-shiroku-ban-5\x00\x00\x00\x00\x00\xa0g@\x00\x00\x00\x00\x00`p@\x10jp-shiroku-ban-6\x00\x00\x00\x00\x00\xc0_@\x00\x00\x00\x00\x00\x80g@\x09jp-kiku-4\x00\x00\x00\x00\x00`l@\x00\x00\x00\x00\x00 s@\x09jp-kiku-5\x00\x00\x00\x00\x00\xe0b@\x00\x00\x00\x00\x00`l@\x10jp-business-card\x00\x00\x00\x00\x00\xc0V@\x00\x00\x00\x00\x00\x80K@\x10cn-business-card\x00\x00\x00\x00\x00\x80V@\x00\x00\x00\x00\x00\x00K@\x10eu-business-card\x00\x00\x00\x00\x00@U@\x00\x00\x00\x00\x00\x80K@\x0cfr-telli\xc3\xa8re\x00\x00\x00\x00\x00@u@\x00\x00\x00\x00\x00\x80{@\x15fr-couronne-\xc3\xa9criture\x00\x00\x00\x00\x00\x80v@\x00\x00\x00\x00\x00\xc0|@\x14fr-couronne-\xc3\xa9dition\x00\x00\x00\x00\x00 w@\x00\x00\x00\x00\x00`}@\x09fr-raisin\x00\x00\x00\x00\x00@\x7f@\x00\x00\x00\x00\x00P\x84@\x09fr-carr\xc3\xa9\x00\x00\x00\x00\x00 |@\x00\x00\x00\x00\x00\x80\x81@\x09fr-j\xc3\xa9sus\x00\x00\x00\x00\x00\x80\x81@\x00\x00\x00\x00\x00\xc0\x87@\x08uk-briefffffffy@fffffnu@\x08uk-draft\x00\x00\x00\x00\x00\xc0o@ffffffy@\x0buk-foolscapffffffi@33333\xa3t@\x09uk-quartoffffffi@\x00\x00\x00\x00\x00\xc0o@\x08uk-crown\x00\x00\x00\x00\x00\xc0\x7f@\x00\x00\x00\x00\x00\xd0w@\x09uk-book-a\x00\x00\x00\x00\x00\xc0[@\x00\x00\x00\x00\x00@f@\x09uk-book-b\x00\x00\x00\x00\x00 `@\x00\x00\x00\x00\x00\xc0h@\x09us-letter\xcd\xcc\xcc\xcc\xcc\xfcj@fffffvq@\x08us-legal\xcd\xcc\xcc\xcc\xcc\xfcj@\x9a\x99\x99\x99\x999v@\x0aus-tabloidfffffvq@\xcd\xcc\xcc\xcc\xcc\xfcz@\x0cus-executive\xcd\xcc\xcc\xcc\xcc\x04g@33333\xabp@\x11us-foolscap-folio\xcd\xcc\xcc\xcc\xcc\xfcj@fffffnu@\x0cus-statementfffffva@\xcd\xcc\xcc\xcc\xcc\xfcj@\x09us-ledger\xcd\xcc\xcc\xcc\xcc\xfcz@fffffvq@\x09us-oficio\xcd\xcc\xcc\xcc\xcc\xfcj@\xf6(\x5c\x8f\xc2Eu@\x0dus-gov-letterffffffi@33333\xabp@\x0cus-gov-legal\xcd\xcc\xcc\xcc\xcc\xfcj@33333\xa3t@\x10us-business-card\x9a\x99\x99\x99\x999V@ffffffI@\x09us-digestfffffva@\xcd\xcc\xcc\xcc\xcc\xfcj@\x08us-trade\xcd\xcc\xcc\xcc\xcc\x0cc@33333\x93l@\x11newspaper-compact\x00\x00\x00\x00\x00\x80q@\x00\x00\x00\x00\x00\xe0z@\x12newspaper-berliner\x00\x00\x00\x00\x00\xb0s@\x00\x00\x00\x00\x00`}@\x14newspaper-broadsheet\x00\x00\x00\x00\x00\xd0w@\x00\x00\x00\x00\x00\x10\x82@\x11presentation-16-9\x00\x00\x00\x00\x00\x90r@\x00\x00\x00\x00\x00\xe2d@\x10presentation-4-3\x00\x00\x00\x00\x00\x80q@\x00\x00\x00\x00\x00@j@"

///|
let papers_cell : Ref[ReadOnlyArray[(String, Double, Double)]?] = { val: None, }

///|
fn papers() -> ReadOnlyArray[(String, Double, Double)] {
  match papers_cell.val {
    Some(arr) => arr
    None => {
      let b = papers_packed
      let n = b[0].to_int()
      let out : Array[(String, Double, Double)] = Array(capacity=n)
      let mut p = 1
      for _ in 0..<n {
        let len = b[p].to_int()
        p += 1
        let name = @utf8.decode_lossy(b[p:p + len])
        p += len
        let mut w_bits : UInt64 = 0
        for i in 0..<8 {
          w_bits = w_bits | (b[p + i].to_uint64() << (i * 8))
        }
        p += 8
        let mut h_bits : UInt64 = 0
        for i in 0..<8 {
          h_bits = h_bits | (b[p + i].to_uint64() << (i * 8))
        }
        p += 8
        out.push((name, w_bits.reinterpret_as_double(), h_bits.reinterpret_as_double()))
      }
      let arr = ReadOnlyArray::from_array(out[:])
      papers_cell.val = Some(arr)
      arr
    }
  }
}

///|
/// Upstream `LocalName for PageElem`.
fn page_elem_local_name_key() -> String {
  "page"
}
