// Port of `typst-layout/src/inline/shaping.rs`, plus the rustybuzz-facing
// text helpers of `typst-library/src/text/mod.rs` (`features`, `language`)
// and `FontInstance::rusty` (a cached shaping face per font instance).

///|
let shy_char : Char = '\u{ad}'

///|
let hyphen_char : Char = '-'

// ---------------------------------------------------------------------------
// Shaping faces and plans.

///|
/// The cached rustybuzz faces of all font instances (upstream stores the
/// face in the `FontInstance`).
let rusty_faces : Map[@library.FontInstance, @shape.Face] = Map([])

///|
let last_rusty_face : Ref[(@library.FontInstance, @shape.Face)?] = { val: None, }

///|
/// A reference to the underlying `rustybuzz` face of a font instance
/// (upstream `FontInstance::rusty`).
pub fn rusty(font : @library.FontInstance) -> @shape.Face {
  if last_rusty_face.val is Some((cached_font, cached_face)) &&
    physical_equal(cached_font, font) {
    return cached_face
  }
  match rusty_faces.get(font) {
    Some(face) => {
      last_rusty_face.val = Some((font, face))
      face
    }
    None => {
      let base = font.font()
      let face = @shape.Face::from_slice(base.data()[:], base.index()).unwrap()
      for entry in font.variations().0 {
        let (tag, value) = entry
        face.set_variation(@otf.Tag::from_str(tag.0), value.get())
      }
      // (A function of its key; a cache that is full starts again: a
      // document can make font instances without end, by variations.)
      if rusty_faces.length() >= 64 {
        rusty_faces.clear()
        last_rusty_face.val = None
      }
      rusty_faces[font] = face
      last_rusty_face.val = Some((font, face))
      face
    }
  }
}

///|
#derive(Eq, Hash)
priv struct PlanKeyNoFeat {
  font : @library.FontInstance
  direction : @shape.Direction
  script : @shape.Script
  language : @shape.Language?
}

///|
let shape_plans_no_features : Map[PlanKeyNoFeat, @shape.ShapePlan] = Map([])

///|
let last_no_feat_plan : Ref[(PlanKeyNoFeat, @shape.ShapePlan)?] = { val: None, }

///|
#derive(Eq, Hash)
priv struct PlanKey {
  font : @library.FontInstance
  direction : @shape.Direction
  script : @shape.Script
  language : @shape.Language?
  features : Array[@shape.Feature]
}

///|
let shape_plans : Map[PlanKey, @shape.ShapePlan] = Map([])

///|
/// Create a shape plan (memoized like upstream's `#[comemo::memoize]`).
pub fn create_shape_plan(
  font : @library.FontInstance,
  direction : @shape.Direction,
  script : @shape.Script,
  language : @shape.Language?,
  features : ArrayView[@shape.Feature],
) -> @shape.ShapePlan {
  if features.is_empty() {
    if last_no_feat_plan.val is Some((k, plan)) &&
      physical_equal(k.font, font) &&
      k.direction == direction &&
      k.script == script &&
      k.language == language {
      return plan
    }
    let key : PlanKeyNoFeat = { font, direction, script, language, }
    match shape_plans_no_features.get(key) {
      Some(plan) => {
        last_no_feat_plan.val = Some((key, plan))
        plan
      }
      None => {
        let plan = @shape.ShapePlan::new(
          rusty(font),
          direction,
          Some(script),
          language,
          empty_features,
        )
        if shape_plans_no_features.length() >= 512 {
          shape_plans_no_features.clear()
          last_no_feat_plan.val = None
        }
        shape_plans_no_features[key] = plan
        last_no_feat_plan.val = Some((key, plan))
        plan
      }
    }
  } else {
    let owned = features.to_owned()
    let key = { font, direction, script, language, features: owned, }
    match shape_plans.get(key) {
      Some(plan) => plan
      None => {
        let plan = @shape.ShapePlan::new(
          rusty(font),
          direction,
          Some(script),
          language,
          owned,
        )
        // (A function of its key, which has the features of the text: a
        // cache that is full starts again.)
        if shape_plans.length() >= 512 {
          shape_plans.clear()
        }
        shape_plans[key] = plan
        plan
      }
    }
  }
}

///|
fn ot_tag(s : String) -> @otf.Tag {
  @otf.Tag::from_str(s)
}

///|
let tag_kern : @otf.Tag = @otf.Tag::from_str("kern")

///|
let tag_smcp : @otf.Tag = @otf.Tag::from_str("smcp")

///|
let tag_c2sc : @otf.Tag = @otf.Tag::from_str("c2sc")

///|
let tag_salt : @otf.Tag = @otf.Tag::from_str("salt")

///|
let tag_liga : @otf.Tag = @otf.Tag::from_str("liga")

///|
let tag_clig : @otf.Tag = @otf.Tag::from_str("clig")

///|
let tag_dlig : @otf.Tag = @otf.Tag::from_str("dlig")

///|
let tag_hlig : @otf.Tag = @otf.Tag::from_str("hlig")

///|
let tag_lnum : @otf.Tag = @otf.Tag::from_str("lnum")

///|
let tag_onum : @otf.Tag = @otf.Tag::from_str("onum")

///|
let tag_pnum : @otf.Tag = @otf.Tag::from_str("pnum")

///|
let tag_tnum : @otf.Tag = @otf.Tag::from_str("tnum")

///|
let tag_zero : @otf.Tag = @otf.Tag::from_str("zero")

///|
let tag_frac : @otf.Tag = @otf.Tag::from_str("frac")

///|
let tag_ssty : @otf.Tag = @otf.Tag::from_str("ssty")

///|
let tag_subs : @otf.Tag = @otf.Tag::from_str("subs")

///|
let tag_sups : @otf.Tag = @otf.Tag::from_str("sups")

///|
let empty_features : Array[@shape.Feature] = []

///|
/// Collect the OpenType features to apply.
///
/// Callers must not mutate the returned array when it may be empty (the shared
/// empty array is returned to avoid allocating on the common path).
pub fn features(styles : @library.StyleChain) -> Array[@shape.Feature] {
  let mut tags = empty_features

  // Features that are on by default in Harfbuzz are only added if disabled.
  if !@library.TextElem::kerning_in(styles) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_kern, 0))
  }

  // Features that are off by default in Harfbuzz are only added if enabled.
  if @library.TextElem::smallcaps_in(styles) is Some(sc) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_smcp, 1))
    if sc == All {
      tags.push(@shape.Feature::new(tag_c2sc, 1))
    }
  }
  match @library.TextElem::alternates_in(styles).0 {
    0L => ()
    v => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(
        @shape.Feature::new(tag_salt, v.reinterpret_as_uint64().to_uint()),
      )
    }
  }
  for set in @library.TextElem::stylistic_set_in(styles).sets() {
    let tens = (set / 10 + '0'.to_int()).unsafe_to_char()
    let ones = (set % 10 + '0'.to_int()).unsafe_to_char()
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(ot_tag("ss\{tens}\{ones}"), 1))
  }
  if !@library.TextElem::ligatures_in(styles) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_liga, 0))
    tags.push(@shape.Feature::new(tag_clig, 0))
  }
  if @library.TextElem::discretionary_ligatures_in(styles) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_dlig, 1))
  }
  if @library.TextElem::historical_ligatures_in(styles) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_hlig, 1))
  }
  match @library.TextElem::number_type_in(styles) {
    Auto => ()
    Custom(Lining) => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(@shape.Feature::new(tag_lnum, 1))
    }
    Custom(OldStyle) => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(@shape.Feature::new(tag_onum, 1))
    }
  }
  match @library.TextElem::number_width_in(styles) {
    Auto => ()
    Custom(Proportional) => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(@shape.Feature::new(tag_pnum, 1))
    }
    Custom(Tabular) => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(@shape.Feature::new(tag_tnum, 1))
    }
  }
  if @library.TextElem::slashed_zero_in(styles) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_zero, 1))
  }
  if @library.TextElem::fractions_in(styles) {
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(@shape.Feature::new(tag_frac, 1))
  }
  match @library.EquationElem::size_in(styles) {
    Script => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(@shape.Feature::new(tag_ssty, 1))
    }
    ScriptScript => {
      if physical_equal(tags, empty_features) {
        tags = []
      }
      tags.push(@shape.Feature::new(tag_ssty, 2))
    }
    _ => ()
  }
  for pair in @library.TextElem::features_in(styles).0 {
    let (tag, value) = pair
    if physical_equal(tags, empty_features) {
      tags = []
    }
    tags.push(
      @shape.Feature::new(
        ot_tag(tag.0),
        value.reinterpret_as_uint64().to_uint(),
      ),
    )
  }
  tags
}

///|
fn language_from_parts(
  lang : @library.Lang,
  region : @library.Region?,
) -> @shape.Language {
  let mut bcp = lang.as_str()
  if region is Some(region) {
    bcp = bcp + "-" + region.as_str()
  }
  @shape.Language::from_str(bcp).unwrap()
}

///|
/// Process the language and region of a style chain into a
/// rustybuzz-compatible BCP 47 language.
pub fn language(styles : @library.StyleChain) -> @shape.Language {
  language_from_parts(
    @library.TextElem::lang_in(styles),
    @library.TextElem::region_in(styles),
  )
}

// ---------------------------------------------------------------------------
// Shaped text.

///|
/// The result of shaping text.
///
/// This type contains owned or borrowed shaped text runs, which can be
/// measured, used to reshape substrings more quickly and converted into a
/// frame.
priv struct ShapedText {
  /// The start of the text in the full text.
  base : Int32
  /// The text that was shaped.
  text : Utf8Slice
  /// The text direction.
  dir : @library.Dir
  /// Its bidi embedding level, whose parity is `dir`'s, for exporters (not
  /// upstream; see `@library.Mark::BidiLevel`): the one it was shaped at,
  /// and in a line the one it was reordered at (`collect_range`).
  mut level : Int32
  /// The text language.
  lang : @library.Lang
  /// The text region.
  region : @library.Region?
  /// The text's style properties.
  styles : @library.StyleChain
  /// The font variant.
  variant : @library.FontVariant
  /// The shaped glyphs.
  glyphs : Glyphs
  /// Room removed before the opening punctuation at a line start, for
  /// Mark::CjkSpacing. Set only on the line's own copy (not upstream).
  mut cjk_start : @library.Abs
}

///|
/// Clone the shaped text. The glyphs are shared copy-on-write.
fn ShapedText::clone(self : ShapedText) -> ShapedText {
  { ..self, glyphs: self.glyphs.clone(), }
}

///|
/// A copy-on-write collection of glyphs.
///
/// At the edges of the collection, there can be _trimmed_ glyphs for
/// end-of-line whitespace that should not affect layout, but should be
/// emitted into the PDF to keep things accessible.
///
/// These glyphs are not visible through `kept()` as they should be ignored
/// in almost all circumstances. They are only visible when explicitly
/// accessing [`all`](Self::all) glyphs.
priv struct Glyphs {
  /// All glyphs, including the trimmed ones.
  mut inner : ArrayView[ShapedGlyph]
  /// Whether `inner` is owned (may be mutated in place).
  mut owned : Bool
  /// The range of untrimmed glyphs.
  mut kept_start : Int32
  mut kept_end : Int32
}

///|
/// Create a borrowed glyph collection from an existing slice.
///
/// This happens after reshaping.
fn Glyphs::from_slice(glyphs : ArrayView[ShapedGlyph]) -> Glyphs {
  { inner: glyphs, owned: false, kept_start: 0, kept_end: glyphs.length(), }
}

///|
/// Create an owned glyph collection from an vector.
///
/// This happens after initial shaping.
fn Glyphs::from_vec(glyphs : Array[ShapedGlyph]) -> Glyphs {
  { inner: glyphs[:], owned: true, kept_start: 0, kept_end: glyphs.length(), }
}

///|
/// Share the glyphs copy-on-write (upstream `Cow::clone`).
fn Glyphs::clone(self : Glyphs) -> Glyphs {
  {
    inner: self.inner,
    owned: false,
    kept_start: self.kept_start,
    kept_end: self.kept_end,
  }
}

///|
/// Clone the internal glyph data to make it modifiable.
fn Glyphs::to_mut(self : Glyphs) -> ArrayView[ShapedGlyph] {
  if !self.owned {
    self.inner = self.inner.map(g => g.copy())[:]
    self.owned = true
  }
  self.inner[self.kept_start:self.kept_end]
}

///|
/// Trims glyphs with `range_start >= layout` from the start and end without
/// allocating a closure.
fn Glyphs::trim_from(self : Glyphs, layout : Int32) -> Unit {
  let inner = self.inner
  let len = inner.length()
  let mut start = 0
  while start < len && inner.unsafe_get(start).range_start >= layout {
    start += 1
  }
  let mut end = len
  while end > start && inner.unsafe_get(end - 1).range_start >= layout {
    end -= 1
  }
  self.kept_start = start
  self.kept_end = end
}

///|
/// Accesses all glyphs, not just the untrimmed ones.
fn Glyphs::all(self : Glyphs) -> ArrayView[ShapedGlyph] {
  self.inner
}

///|
/// Returns only the kept (untrimmed) glyphs (upstream `Deref`).
fn Glyphs::kept(self : Glyphs) -> ArrayView[ShapedGlyph] {
  self.inner[self.kept_start:self.kept_end]
}

///|
/// Whether this contains neither kept nor trimmed glyphs.
fn Glyphs::is_fully_empty(self : Glyphs) -> Bool {
  self.inner.length() == 0
}

///|
/// A single glyph resulting from shaping.
priv struct ShapedGlyph {
  /// The font the glyph is contained in.
  font : @library.FontInstance
  /// The glyph's index in the font.
  glyph_id : Int32
  /// The advance width of the glyph.
  mut x_advance : @library.Em
  /// The horizontal offset of the glyph.
  mut x_offset : @library.Em
  /// The vertical offset of the glyph.
  y_offset : @library.Em
  /// The part of `y_offset` that synthesizes a sub- or superscript, not
  /// the font's (not upstream; see `Mark::OwnText`).
  script_shift : @library.Em
  /// The font size for the glyph.
  size : @library.Abs
  /// The adjustability of the glyph.
  mut adjustability : Adjustability
  /// The byte range of this glyph's cluster in the full inline layout. A
  /// cluster is a sequence of one or multiple glyphs that cannot be
  /// separated and must always be treated as a union.
  range_start : Int32
  range_end : Int32
  /// Whether splitting the shaping result before this glyph would yield the
  /// same results as shaping the parts to both sides of `text_index`
  /// separately.
  safe_to_break : Bool
  /// The first char in this glyph's cluster.
  c : Char
  /// Whether this glyph is justifiable for CJK scripts.
  mut is_justifiable : Bool
  /// The script of the glyph.
  script : String
  /// The tracking `track_and_space` added to the advance. Not upstream:
  /// `own_texts` compares glyphs as the font set them.
  mut tracking : @library.Em
  /// Signed spacing after this glyph for Mark::CjkSpacing (not upstream).
  /// A CJK-Latin gap uses the ideograph's size on either side. Punctuation
  /// compression uses the punctuation's own size.
  mut cjk_after : @library.Abs
}

///|
fn ShapedGlyph::copy(self : ShapedGlyph) -> ShapedGlyph {
  { ..self, adjustability: self.adjustability, }
}

///|
/// Upstream stores the left/right pairs as `(Em, Em)` tuples; they are
/// flattened into a value type here so that the per-glyph adjustability does
/// not allocate (tuples are boxed). `.0`/`.1` become `_left`/`_right`.
#valtype
priv struct Adjustability {
  /// The left and right stretchability
  stretch_left : @library.Em
  stretch_right : @library.Em
  /// The left and right shrinkability
  shrink_left : @library.Em
  shrink_right : @library.Em
}

///|
fn Adjustability::default() -> Adjustability {
  {
    stretch_left: @library.Em::zero(),
    stretch_right: @library.Em::zero(),
    shrink_left: @library.Em::zero(),
    shrink_right: @library.Em::zero(),
  }
}

///|
/// Whether the glyph is a space.
fn ShapedGlyph::is_space(self : ShapedGlyph) -> Bool {
  is_space(self.c)
}

///|
/// Whether the glyph is justifiable.
fn ShapedGlyph::is_justifiable(self : ShapedGlyph) -> Bool {
  // GB style is not relevant here.
  self.is_justifiable
}

///|
/// Whether the glyph is part of Chinese or Japanese script (i.e. CJ, not
/// CJK).
fn ShapedGlyph::is_cj_script(self : ShapedGlyph) -> Bool {
  is_cj_script(self.c, self.script)
}

///|
fn ShapedGlyph::is_cjk_punctuation(self : ShapedGlyph) -> Bool {
  if self.c.to_int() < 0x00B7 {
    return false
  }
  self.is_cjk_left_aligned_punctuation(Gb) ||
  self.is_cjk_right_aligned_punctuation() ||
  self.is_cjk_center_aligned_punctuation(Gb)
}

///|
/// See <https://www.w3.org/TR/clreq/#punctuation_width_adjustment>
fn ShapedGlyph::is_cjk_left_aligned_punctuation(
  self : ShapedGlyph,
  style : CjkPunctStyle,
) -> Bool {
  is_cjk_left_aligned_punctuation(
    self.c,
    self.x_advance,
    self.adjustability.stretch_right,
    style,
  )
}

///|
/// See <https://www.w3.org/TR/clreq/#punctuation_width_adjustment>
fn ShapedGlyph::is_cjk_right_aligned_punctuation(self : ShapedGlyph) -> Bool {
  is_cjk_right_aligned_punctuation(
    self.c,
    self.x_advance,
    self.adjustability.stretch_left,
  )
}

///|
/// See <https://www.w3.org/TR/clreq/#punctuation_width_adjustment>
fn ShapedGlyph::is_cjk_center_aligned_punctuation(
  self : ShapedGlyph,
  style : CjkPunctStyle,
) -> Bool {
  is_cjk_center_aligned_punctuation(self.c, style)
}

///|
/// Whether the glyph is a western letter or number.
fn ShapedGlyph::is_letter_or_number(self : ShapedGlyph) -> Bool {
  let cp = self.c.to_int()
  if cp < 0x80 {
    return (cp >= 'A' && cp <= 'Z') ||
      (cp >= 'a' && cp <= 'z') ||
      (cp >= '0' && cp <= '9') ||
      cp is ('#' | '$' | '%' | '&')
  }
  @unicode.script(self.c) is ("Latin" | "Greek" | "Cyrillic")
}

///|
/// The glyph-independent part of the justification limits of a shaping run,
/// resolved once per run instead of once per glyph (performance; upstream
/// resolves them in `base_adjustability`).
priv struct ResolvedJustificationLimits {
  /// `(spacing.max + tracking.max - 1)` in `Em`.
  space_stretch : @library.Rel[@library.Em]
  /// `(1 - spacing.min - tracking.min)` in `Em`.
  space_shrink : @library.Rel[@library.Em]
  /// `tracking.max` in `Em`.
  track_stretch : @library.Em
  /// `-tracking.min` in `Em`.
  track_shrink : @library.Em
}

///|
fn ResolvedJustificationLimits::new(
  limits : @library.JustificationLimits,
  font_size : @library.Abs,
) -> ResolvedJustificationLimits {
  // To a space, both the spacing and tracking limits apply, just like
  // `text.tracking` and `text.spacing` both apply to spaces.
  let spacing = limits.spacing_limits()
  let tracking = limits.tracking_limits()
  let max = spacing.max + @library.Rel::from_abs(tracking.max)
  let min = spacing.min + @library.Rel::from_abs(tracking.min)
  let to_em = (length : @library.Length) => {
    @library.Em::from_length(length, font_size)
  }
  {
    space_stretch: (max - @library.Rel::one()).map(to_em),
    space_shrink: (@library.Rel::one() - min).map(to_em),
    track_stretch: to_em(tracking.max),
    track_shrink: to_em(-tracking.min),
  }
}

///|
/// The amount by which the glyph's advance width is allowed to be shrunk or
/// stretched to improve justification.
fn ShapedGlyph::base_adjustability(
  self : ShapedGlyph,
  style : CjkPunctStyle,
  limits : ResolvedJustificationLimits,
  stretchable : Bool,
) -> Adjustability {
  let width = self.x_advance

  // Do not ever shrink away more than three quarters of the glyph. As the
  // width approaches zero, justification gets increasingly expensive and
  // if negative it may not terminate.
  let zero = @library.Em::zero()
  if self.is_space() {
    {
      stretch_left: zero,
      stretch_right: em_max(limits.space_stretch.relative_to(width), zero),
      shrink_left: zero,
      shrink_right: em_min(
        limits.space_shrink.relative_to(width),
        width.times(0.75),
      ),
    }
  } else if self.is_cjk_left_aligned_punctuation(style) {
    { ..Adjustability::default(), shrink_right: width.div_by(2.0), }
  } else if self.is_cjk_right_aligned_punctuation() {
    { ..Adjustability::default(), shrink_left: width.div_by(2.0), }
  } else if self.is_cjk_center_aligned_punctuation(style) {
    {
      ..Adjustability::default(),
      shrink_left: width.div_by(4.0),
      shrink_right: width.div_by(4.0),
    }
  } else if stretchable {
    {
      stretch_left: zero,
      stretch_right: em_max(limits.track_stretch, zero),
      shrink_left: zero,
      shrink_right: em_min(limits.track_shrink, width.times(0.75)),
    }
  } else {
    Adjustability::default()
  }
}

///|
/// Shrink the width of glyph on the left side.
fn ShapedGlyph::shrink_left(self : ShapedGlyph, amount : @library.Em) -> Unit {
  self.x_offset = self.x_offset - amount
  self.x_advance = self.x_advance - amount
  self.adjustability = {
    ..self.adjustability,
    shrink_left: self.adjustability.shrink_left - amount,
  }
}

///|
/// Shrink the width of glyph on the right side.
fn ShapedGlyph::shrink_right(self : ShapedGlyph, amount : @library.Em) -> Unit {
  self.x_advance = self.x_advance - amount
  self.adjustability = {
    ..self.adjustability,
    shrink_right: self.adjustability.shrink_right - amount,
  }
}

///|
/// `Em::min` (Rust's `Ord::min` returns the first value on ties).
fn em_min(a : @library.Em, b : @library.Em) -> @library.Em {
  if b < a {
    b
  } else {
    a
  }
}

///|
/// `Em::max` (Rust's `Ord::max` returns the second value on ties).
fn em_max(a : @library.Em, b : @library.Em) -> @library.Em {
  if b >= a {
    b
  } else {
    a
  }
}

///|
/// Build the shaped text's frame.
///
/// The `justification` defines how much extra advance width each
/// [justifiable glyph](ShapedGlyph::is_justifiable) will get.
fn ShapedText::build(
  self : ShapedText,
  engine : @library.Engine,
  spans : SpanMapper,
  justification_ratio : Double,
  extra_justification : @library.Abs,
  line_end : Int32,
) -> @library.Frame {
  let (top, bottom) = self.measure(engine)
  let size = @library.Axes::new(self.width(), top + bottom)
  let mut offset = @library.Abs::zero()
  let frame = @library.Frame::soft(size)
  frame.set_baseline(top)
  let size = @library.TextElem::size_in(self.styles).resolve(self.styles)
  let shift = @library.TextElem::baseline_in(self.styles).resolve(self.styles)
  let decos = @library.TextElem::deco_in(self.styles)
  let fill = @library.TextElem::fill_in(self.styles)
  let stroke = @library.TextElem::stroke_in(self.styles).map(s => {
    s.resolve(self.styles).unwrap_or_default()
  })
  let span_offset = @library.TextElem::span_offset_in(self.styles).0
  let mut i = 0
  let all = self.glyphs.all()
  // The text of each item that is its own, where items share clusters
  // (not upstream; see `Mark::OwnText`).
  let owns = own_texts(all)
  let mut group_index = 0
  let mut gstart = 0
  while gstart < all.length() {
    // Group by font, y offset and size.
    let first = all[gstart]
    let mut gend = gstart + 1
    while gend < all.length() &&
          all[gend].font == first.font &&
          all[gend].y_offset == first.y_offset &&
          all[gend].size == first.size {
      gend += 1
    }
    let group = all[gstart:gend]
    let font = first.font
    let y_offset = first.y_offset
    let glyph_size = first.size
    let mut range_start = first.range_start
    let mut range_end = first.range_end
    for glyph in group {
      range_start = @cmp.minimum(range_start, glyph.range_start)
      range_end = @cmp.maximum(range_end, glyph.range_end)
    }
    let pos = @library.Point::new(offset, top + shift - y_offset.at(size))
    let glyphs : Array[@library.Glyph] = []
    if gstart == 0 && !self.cjk_start.is_zero() {
      frame.push(pos, Mark(CjkSpacing(0, -self.cjk_start)))
    }
    let mut frame_width = frame.size().x
    for shaped in group {
      // Whether the glyph is _not_ trimmed end-of-line whitespace.
      // Trimmed whitespace has its advance width and offset zeroed out and
      // is not taken into account for justification.
      let kept = i >= self.glyphs.kept_start && i < self.glyphs.kept_end
      // (Two variables instead of a boxed tuple.)
      let mut x_advance = @library.Em::zero()
      let mut x_offset = @library.Em::zero()
      if kept {
        // Punctuation stays compressed even at a break. Only a CJK-Latin
        // gap disappears there or shrinks further under justification.
        if shaped.cjk_after < @library.Abs::zero() {
          frame.push(
            pos,
            Mark(CjkSpacing(glyphs.length() + 1, shaped.cjk_after)),
          )
        } else if !shaped.cjk_after.is_zero() && shaped.range_end < line_end {
          let gap = shaped.cjk_after.times(
            1.0 + 0.5 * f64_min(0.0, justification_ratio),
          )
          frame.push(pos, Mark(CjkSpacing(glyphs.length() + 1, gap)))
        }
        let adjustability_left = if justification_ratio < 0.0 {
          shaped.adjustability.shrink_left
        } else {
          shaped.adjustability.stretch_left
        }
        let adjustability_right = if justification_ratio < 0.0 {
          shaped.adjustability.shrink_right
        } else {
          shaped.adjustability.stretch_right
        }
        let justification_left = adjustability_left.times(justification_ratio)
        let mut justification_right = adjustability_right.times(
          justification_ratio,
        )
        if shaped.is_justifiable() {
          justification_right = justification_right +
            @library.Em::from_abs(extra_justification, glyph_size)
        }
        // `frame.size_mut().x += ..`, applied to the frame after the
        // group's glyphs (no allocation per glyph; nothing reads the size in
        // between).
        frame_width = frame_width +
          (
            justification_left.at(glyph_size) +
            justification_right.at(glyph_size)
          )
        x_advance = shaped.x_advance + justification_left + justification_right
        x_offset = shaped.x_offset + justification_left
      }
      i += 1

      // We may not be able to reach the offset completely if it exceeds
      // u16, but better to have a roughly correct span offset than nothing.
      let { span, offset: sub, } = spans.span_at(shaped.range_start)
      let sub = saturating_u16(
        sub.to_uint64() + span_offset.reinterpret_as_uint64(),
      )
      glyphs.push({
        id: shaped.glyph_id.to_uint16(),
        x_advance,
        x_offset,
        y_advance: @library.Em::zero(),
        y_offset: @library.Em::zero(),
        range_start: saturating_u16(
          (shaped.range_start - range_start).to_uint64(),
        ),
        range_end: saturating_u16((shaped.range_end - range_start).to_uint64()),
        span,
        span_offset: sub,
      })
    }
    frame.set_size({ ..frame.size(), x: frame_width, })
    let item : @library.TextItem = {
      font,
      size: glyph_size,
      lang: self.lang,
      region: self.region,
      fill,
      stroke,
      text: self.text
      .slice(range_start - self.base, range_end - self.base)
      .to_string(),
      glyphs,
    }
    let width = item.width()
    // The underline's stroke, for exporters (not upstream; see
    // `@library.Mark`), before `OwnText`, which is right before its text.
    if underline_stroke(decos, item) is Some(stroke) {
      frame.push(pos, Mark(Underline(stroke)))
    }
    // The bidi level shaping set it at and where its text starts, for
    // exporters (not upstream; see `@library.Mark`).
    if self.level != 0 {
      frame.push(pos, Mark(BidiLevel(self.level, range_start)))
    }
    // How far the font raised the item off its run's baseline (a mark
    // over a letter, a glyph of a cascading word): not a script's shift,
    // which raises the run.
    let rise = (y_offset - first.script_shift).at(size)
    match owns {
      Some(owns) if owns[group_index] is Some((own_start, own_end)) =>
        frame.push(
          pos,
          Mark(OwnText(own_start - range_start, own_end - range_start, rise)),
        )
      _ if !rise.is_zero() =>
        frame.push(pos, Mark(OwnText(0, range_end - range_start, rise)))
      _ => ()
    }
    group_index += 1
    if decos.is_empty() {
      frame.push(pos, Text(item))
    } else {
      // Apply line decorations.
      frame.push(pos, Text(item))
      for deco in decos {
        decorate(frame, deco, item, width, shift, pos)
      }
    }
    offset = offset + width
    gstart = gend
  }
  // The shift, for exporters (not upstream; see `@library.Mark`).
  if !shift.is_zero() {
    frame.prepend(@library.Point::zero(), Mark(Start(Shift(shift))))
    frame.push(@library.Point::with_x(frame.width()), Mark(End(Shift(shift))))
  }
  modify_text(frame, self.styles)
  frame
}

///|
/// The text that each item `ShapedText::build` makes of these glyphs has
/// of its own, where items share clusters: `None` for an item whose text
/// is all its own, and empty if none is (not upstream; see
/// `Mark::OwnText`). The build groups the glyphs into items by font,
/// vertical offset and size, and an item has the text of all its glyphs'
/// clusters, so a cluster whose glyphs differ (a letter and its raised
/// accent; a base and marks that fallback shaped again, whose clusters
/// overlap) is the text of several items. Each byte is the own text of
/// the item with the glyph over it that advances most (a mark may move
/// back or on a little), of the glyphs the font has (a tofu shows no
/// character), the first of those if several do: the one whose room it
/// takes. `None` if no item shares a cluster, without allocating: this is
/// every run's path.
fn own_texts(all : ArrayView[ShapedGlyph]) -> Array[(Int32, Int32)?]? {
  let same = (a : ShapedGlyph, b : ShapedGlyph) => {
    a.font == b.font && a.y_offset == b.y_offset && a.size == b.size
  }
  // Items share text only where the glyphs on both sides of a change of
  // item have text in common: a cluster, or overlapping clusters where
  // fallback shaped part of one again.
  let mut shared = false
  for k in 1..<all.length() {
    let (a, b) = (all[k - 1], all[k])
    if a.range_start < b.range_end && b.range_start < a.range_end && !same(a, b) {
      shared = true
      break
    }
  }
  guard shared else { return None }
  // The item of each glyph, and of each byte of the text the item whose
  // glyph over it advances most, and how much.
  let items : Array[Int32] = Array::make(all.length(), 0)
  let mut lo = all[0].range_start
  let mut hi = all[0].range_end
  for k, glyph in all {
    if k > 0 {
      items[k] = items[k - 1] + (if same(all[k - 1], glyph) { 0 } else { 1 })
    }
    lo = @cmp.minimum(lo, glyph.range_start)
    hi = @cmp.maximum(hi, glyph.range_end)
  }
  let owner : Array[Int32] = Array::make(hi - lo, -1)
  let most : Array[Double] = Array::make(hi - lo, 0.0)
  // Without the tracking that `track_and_space` gave a cluster's last
  // glyph (a raised accent after a narrow letter).
  // A glyph the font has comes before a tofu (the `.notdef` glyph of a
  // font that has none for a mark), which shows no character.
  let real : Array[Bool] = Array::make(hi - lo, false)
  for k, glyph in all {
    let advance = (glyph.x_advance - glyph.tracking).get()
    let shows = glyph.glyph_id != 0
    for b in glyph.range_start..<glyph.range_end {
      if owner[b - lo] < 0 ||
        (shows && !real[b - lo]) ||
        (shows == real[b - lo] && advance > most[b - lo]) {
        owner[b - lo] = items[k]
        most[b - lo] = advance
        real[b - lo] = shows
      }
    }
  }
  let count = items[all.length() - 1] + 1
  let ranges : Array[(Int32, Int32)?] = Array::make(count, None)
  let whole : Array[(Int32, Int32)?] = Array::make(count, None)
  let widen = (range : (Int32, Int32)?, start : Int32, end : Int32) => {
    match range {
      Some((s, e)) => Some((@cmp.minimum(s, start), @cmp.maximum(e, end)))
      None => Some((start, end))
    }
  }
  for k, glyph in all {
    let item = items[k]
    whole[item] = widen(whole[item], glyph.range_start, glyph.range_end)
  }
  for b in 0..<(hi - lo) {
    if owner[b] >= 0 {
      ranges[owner[b]] = widen(ranges[owner[b]], lo + b, lo + b + 1)
    }
  }
  Some(
    Array::makei(count, i => {
      match (ranges[i], whole[i]) {
        (Some(own), Some(all)) if own == all => None
        (Some(own), _) => Some(own)
        (None, Some((start, _))) => Some((start, start))
        (None, None) => None
      }
    }),
  )
}

///|
fn saturating_u16(v : UInt64) -> UInt16 {
  if v > 65535UL {
    65535
  } else {
    v.to_int().to_uint16()
  }
}

///|
/// Computes the width of a run of glyphs relative to the font size,
/// accounting for their individual scaling factors and other font metrics.
fn ShapedText::width(self : ShapedText) -> @library.Abs {
  let mut sum = abs_sum_start()
  let inner = self.glyphs.inner
  let end = self.glyphs.kept_end
  for i in self.glyphs.kept_start..<end {
    let g = inner.unsafe_get(i)
    sum = sum + g.x_advance.at(g.size)
  }
  sum
}

///|
/// The starting value of Rust's float `Sum` (`-0.0`).
fn abs_sum_start() -> @library.Abs {
  @library.Abs::raw(-0.0)
}

///|
/// Measure the top and bottom extent of this text.
fn ShapedText::measure(
  self : ShapedText,
  engine : @library.Engine,
) -> (@library.Abs, @library.Abs) {
  let mut top = @library.Abs::zero()
  let mut bottom = @library.Abs::zero()
  let size = @library.TextElem::size_in(self.styles).resolve(self.styles)
  let top_edge = @library.TextElem::top_edge_in(self.styles)
  let bottom_edge = @library.TextElem::bottom_edge_in(self.styles)

  // Expand top and bottom by reading the font's vertical metrics.
  // (Upstream uses an `expand` closure; it is inlined here because the
  // closure and its captured mutable variables were allocated per call.)
  if self.glyphs.is_fully_empty() {
    // When there are no glyphs, we just use the vertical metrics of the
    // first available font.
    let world = engine.world
    let variations = @library.TextElem::variations_in(self.styles)
    for family in @library.families(self.styles) {
      if world.book().select(family.as_str(), self.variant) is Some(id) &&
        world.font(id) is Some(font) {
        let font = font.instantiate(self.variant, size, variations)
        let e = font.edges(top_edge, bottom_edge, size, Zero)
        top = top.max(e.top)
        bottom = bottom.max(e.bottom)
        break
      }
    }
  } else {
    for g in self.glyphs.kept() {
      let e = g.font.glyph_edges(
        top_edge,
        bottom_edge,
        size,
        g.glyph_id.to_uint16(),
      )
      top = top.max(e.top)
      bottom = bottom.max(e.bottom)
    }
  }
  (top, bottom)
}

///|
/// How many glyphs are in the text where we can insert additional space
/// when encountering underfull lines.
fn ShapedText::justifiables(self : ShapedText) -> Int32 {
  let mut count = 0
  let inner = self.glyphs.inner
  let end = self.glyphs.kept_end
  for i in self.glyphs.kept_start..<end {
    if inner.unsafe_get(i).is_justifiable() {
      count += 1
    }
  }
  count
}

///|
/// Whether the last glyph is a CJK character which should not be justified
/// on line end.
fn ShapedText::cjk_justifiable_at_last(self : ShapedText) -> Bool {
  if self.glyphs.kept_end > self.glyphs.kept_start {
    let g = self.glyphs.inner.unsafe_get(self.glyphs.kept_end - 1)
    g.is_cj_script() || g.is_cjk_punctuation()
  } else {
    false
  }
}

///|
/// The stretchability of the text.
fn ShapedText::stretchability(self : ShapedText) -> @library.Abs {
  let mut sum = abs_sum_start()
  let inner = self.glyphs.inner
  let end = self.glyphs.kept_end
  for i in self.glyphs.kept_start..<end {
    let g = inner.unsafe_get(i)
    let a = g.adjustability
    sum = sum + (a.stretch_left + a.stretch_right).at(g.size)
  }
  sum
}

///|
/// The shrinkability of the text
fn ShapedText::shrinkability(self : ShapedText) -> @library.Abs {
  let mut sum = abs_sum_start()
  let inner = self.glyphs.inner
  let end = self.glyphs.kept_end
  for i in self.glyphs.kept_start..<end {
    let g = inner.unsafe_get(i)
    let a = g.adjustability
    sum = sum + (a.shrink_left + a.shrink_right).at(g.size)
  }
  sum
}

///|
/// Reshape a range of the shaped text, reusing information from this
/// shaping process if possible.
///
/// The text `range` is relative to the whole inline layout.
fn ShapedText::reshape(
  self : ShapedText,
  engine : @library.Engine,
  start : Int32,
  end : Int32,
) -> ShapedText {
  let text = self.text.slice(start - self.base, end - self.base)
  match self.slice_safe_to_break(start, end) {
    Some(glyphs) =>
      {
        base: start,
        text,
        dir: self.dir,
        level: self.level,
        lang: self.lang,
        region: self.region,
        styles: self.styles,
        variant: self.variant,
        glyphs: Glyphs::from_slice(glyphs),
        cjk_start: @library.Abs::zero(),
      }
    None => {
      let reshaped = shape(
        engine,
        start,
        text,
        self.styles,
        self.dir,
        self.lang,
        self.region,
      )
      // When the end of a Latin run survives a break, the ideograph in
      // the next run still carries the gap. Keep its export mark here.
      if end == self.base + self.text.len() &&
        self.glyphs.kept().last() is Some(last) &&
        !last.cjk_after.is_zero() &&
        last.is_letter_or_number() &&
        reshaped.glyphs.to_mut().last() is Some(tail) {
        tail.cjk_after = last.cjk_after
      }
      { ..reshaped, level: self.level, }
    }
  }
}

///|
/// Derive an empty text run with the same properties as this one.
fn ShapedText::empty(self : ShapedText) -> ShapedText {
  { ..self, text: empty_slice, glyphs: Glyphs::from_slice([][:]), }
}

///|
let hyphen_slice : Utf8Slice = Utf8Slice::from_string("-")

///|
let shy_slice : Utf8Slice = Utf8Slice::from_string("\u{ad}")

///|
/// Creates shaped text containing a hyphen.
///
/// If `soft` is true, the item will map to plain text as a soft hyphen.
/// Otherwise, it will map to a normal hyphen.
fn ShapedText::hyphen(
  engine : @library.Engine,
  fallback : Bool,
  base : ShapedText,
  pos : Int32,
  soft : Bool,
) -> ShapedText? {
  let world = engine.world
  let book = world.book()
  // The `chain` of font ids is walked lazily like upstream's (`filter`,
  // `map`, `chain`, `flatten` + `find_map`): families are only selected
  // until one provides the hyphen, the fallback only after all of them.
  let families = @library.families(base.styles)
  let mut next_family = 0
  let mut fallback_tried = false
  while true {
    let id = if next_family < families.length() {
      let family = families[next_family]
      next_family += 1
      let covered = match family.covers() {
        None => true
        Some(c) => c.is_match("-")
      }
      guard covered && book.select(family.as_str(), base.variant) is Some(id) else {
        continue
      }
      id
    } else if fallback && !fallback_tried {
      fallback_tried = true
      guard book.select_fallback(None, base.variant, "-") is Some(id) else {
        break
      }
      id
    } else {
      break
    }
    let size = @library.TextElem::size_in(base.styles).resolve(base.styles)
    let variations = @library.TextElem::variations_in(base.styles)
    guard world.font(id) is Some(font) else { continue }
    let font = font.instantiate(base.variant, size, variations)
    guard font.ttf() is Some(ttf) else { continue }
    guard ttf.glyph_index('-') is Some(glyph_id) else { continue }
    guard ttf.glyph_hor_advance(glyph_id) is Some(advance) else { continue }
    let x_advance = font.to_em(advance.to_int().to_double())
    let (c, text) = if soft {
      (shy_char, shy_slice)
    } else {
      (hyphen_char, hyphen_slice)
    }
    return Some({
      base: pos,
      text,
      dir: base.dir,
      level: base.level,
      lang: base.lang,
      region: base.region,
      styles: base.styles,
      variant: base.variant,
      cjk_start: @library.Abs::zero(),
      glyphs: Glyphs::from_vec([
        {
          font,
          glyph_id: glyph_id.0.to_int(),
          x_advance,
          x_offset: @library.Em::zero(),
          y_offset: @library.Em::zero(),
          script_shift: @library.Em::zero(),
          size,
          adjustability: Adjustability::default(),
          range_start: pos,
          range_end: pos + text.len(),
          safe_to_break: true,
          c,
          is_justifiable: false,
          script: "Common",
          tracking: @library.Em::zero(),
          cjk_after: @library.Abs::zero(),
        },
      ]),
    })
  }
  None
}

///|
/// Find the subslice of glyphs that represent the given text range if both
/// sides are safe to break.
fn ShapedText::slice_safe_to_break(
  self : ShapedText,
  start : Int32,
  end : Int32,
) -> ArrayView[ShapedGlyph]? {
  let (start, end) = if !self.dir.is_positive() {
    (end, start)
  } else {
    (start, end)
  }
  guard self.find_safe_to_break(start) is Some(left) else { return None }
  guard self.find_safe_to_break(end) is Some(right) else { return None }
  let kept_start = self.glyphs.kept_start
  Some(self.glyphs.inner[kept_start + left:kept_start + right])
}

///|
/// Find the glyph offset matching the text index that is most towards the
/// start of the text and safe-to-break.
fn ShapedText::find_safe_to_break(
  self : ShapedText,
  text_index : Int32,
) -> Int32? {
  let ltr = self.dir.is_positive()
  let inner = self.glyphs.inner
  let kept_start = self.glyphs.kept_start
  let len = self.glyphs.kept_end - kept_start

  // Handle edge cases.
  if text_index == self.base {
    return Some(if ltr { 0 } else { len })
  } else if text_index == self.base + self.text.len() {
    return Some(if ltr { len } else { 0 })
  }

  // Find any glyph with the text index.
  let mut lo = 0
  let mut hi = len
  let mut found = -1
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let s = inner.unsafe_get(kept_start + mid).range_start
    if ltr {
      if s < text_index {
        lo = mid + 1
      } else if s > text_index {
        hi = mid
      } else {
        found = mid
        break
      }
    } else if text_index < s {
      lo = mid + 1
    } else if text_index > s {
      hi = mid
    } else {
      found = mid
      break
    }
  }
  let mut idx = if found >= 0 {
    found
  } else {
    let idx = lo
    // Handle the special case where we break before a '\n'
    //
    // For example: (assume `a` is a CJK character with three bytes)
    // text:  " a     \n b  "
    // index:   0 1 2 3  4 5
    // text_index:    ^
    // glyphs:  0     .  1
    //
    // We will get found = Err(1), because '\n' does not have a glyph. But
    // it's safe to break here. Thus the following condition:
    // - glyphs[0].end == text_index == 3
    // - text[3] == '\n'
    return if idx > 0 &&
      inner.unsafe_get(kept_start + idx - 1).range_end == text_index &&
      self.text.char_at(text_index - self.base) == '\n'.to_int() {
      Some(idx)
    } else {
      None
    }
  }

  // Search for the start-most glyph with the text index. This means we take
  // empty range glyphs at the start and leave those at the end for the next
  // line.
  while true {
    let next = if ltr { idx - 1 } else { idx + 1 }
    if next < 0 || next >= len {
      break
    }
    if inner.unsafe_get(kept_start + next).range_start != text_index {
      break
    }
    idx = next
  }

  // RTL needs offset one because the left side of the range should be
  // exclusive and the right side inclusive, contrary to the normal
  // behaviour of ranges.
  if inner.unsafe_get(kept_start + idx).safe_to_break {
    Some(idx + (if ltr { 0 } else { 1 }))
  } else {
    None
  }
}

///|
/// Group a range of text by BiDi level and script, shape the runs and
/// generate items for them.
fn shape_range(
  items : Array[(Int32, Int32, InlineItem)],
  engine : @library.Engine,
  text : Utf8Slice,
  bidi : @bidi.BidiInfo,
  start : Int32,
  end : Int32,
  styles : @library.StyleChain,
) -> Unit {
  let script = @library.TextElem::script_in(styles)
  let lang = @library.TextElem::lang_in(styles)
  let region = @library.TextElem::region_in(styles)
  let process = (a : Int32, b : Int32, level : @bidi.Level) => {
    let dir : @library.Dir = if level.is_ltr() { LTR } else { RTL }
    let shaped = {
      ..shape(engine, a, text.slice(a, b), styles, dir, lang, region),
      level: level.number(),
    }
    items.push((a, b, Text(shaped)))
  }
  let mut prev_level = @bidi.Level::ltr()
  let mut prev_script = "Unknown"
  let mut cursor = start

  // Group by embedding level and script. If the text's script is explicitly
  // set (rather than inferred from the glyphs), we keep the script at an
  // unchanging `Script::Unknown` so that only level changes cause breaks.
  for i in start..<end {
    let c = text.char_at(i)
    if c < 0 {
      continue
    }
    let level = bidi.levels[i]
    let curr_script = match script {
      Auto =>
        if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') {
          "Latin"
        } else {
          @unicode.script(char_of(c))
        }
      Custom(_) => "Unknown"
    }
    if level != prev_level || !is_compatible(curr_script, prev_script) {
      if cursor < i {
        process(cursor, i, prev_level)
      }
      cursor = i
      prev_level = level
      prev_script = curr_script
    } else if is_generic_script(prev_script) {
      prev_script = curr_script
    }
  }
  process(cursor, end, prev_level)
}

///|
/// Whether this is not a specific script.
fn is_generic_script(script : String) -> Bool {
  script is ("Unknown" | "Common" | "Inherited")
}

///|
/// Whether these script can be part of the same shape run.
fn is_compatible(a : String, b : String) -> Bool {
  is_generic_script(a) || is_generic_script(b) || a == b
}

///|
/// Shape text into [`ShapedText`].
fn shape(
  engine : @library.Engine,
  base : Int32,
  text : Utf8Slice,
  styles : @library.StyleChain,
  dir : @library.Dir,
  lang : @library.Lang,
  region : @library.Region?,
) -> ShapedText {
  let size = @library.TextElem::size_in(styles).resolve(styles)
  let shift_settings = @library.TextElem::shift_settings_in(styles)
  let ctx : ShapingContext = {
    world: engine.world,
    size,
    glyphs: [],
    used: [],
    styles,
    language: language_from_parts(lang, region),
    script_setting: @library.TextElem::script_in(styles),
    variant: @library.variant(styles),
    features: features(styles),
    variations: @library.TextElem::variations_in(styles),
    fallback: @library.TextElem::fallback_in(styles),
    dir,
    shift_settings,
  }
  if !text.is_empty() {
    shape_segment(ctx, base, text, FamilyIter::new(@library.families(styles)))
  }
  track_and_space(ctx)
  calculate_adjustability(ctx, lang, region)
  {
    base,
    text,
    dir,
    level: if dir.is_positive() {
      0
    } else {
      1
    },
    lang,
    region,
    styles,
    variant: ctx.variant,
    glyphs: Glyphs::from_vec(ctx.glyphs),
    cjk_start: @library.Abs::zero(),
  }
}

///|
/// An iterator over font families that can be cloned and advanced by
/// reference (upstream `impl Iterator<Item = &FontFamily> + Clone`).
pub struct FamilyIter {
  priv list : Array[@library.FontFamily]
  priv mut pos : Int32
}

///|
pub fn FamilyIter::new(list : Array[@library.FontFamily]) -> FamilyIter {
  { list, pos: 0, }
}

///|
pub fn FamilyIter::next(self : FamilyIter) -> @library.FontFamily? {
  if self.pos < self.list.length() {
    let family = self.list[self.pos]
    self.pos += 1
    Some(family)
  } else {
    None
  }
}

///|
pub fn FamilyIter::clone(self : FamilyIter) -> FamilyIter {
  { list: self.list, pos: self.pos, }
}

///|
/// Holds shaping results and metadata common to all shaped segments.
priv struct ShapingContext {
  world : @library.TrackedWorld
  glyphs : Array[ShapedGlyph]
  used : Array[@library.FontInstance]
  styles : @library.StyleChain
  language : @shape.Language
  script_setting : @library.Smart[@library.WritingScript]
  size : @library.Abs
  variant : @library.FontVariant
  features : Array[@shape.Feature]
  variations : @library.FontVariations
  fallback : Bool
  dir : @library.Dir
  shift_settings : @library.ShiftSettings?
}

///|
/// Shared state of text and math shaping contexts (upstream
/// `SharedShapingContext`).
pub(open) trait SharedShapingContext {
  fn world(Self) -> @library.TrackedWorld
  /// Font families that have been used with unlimited coverage.
  ///
  /// These font families are considered exhausted and will not be used
  /// again, even if they are declared again (e.g., during fallback after
  /// normal selection).
  fn used(Self) -> Array[@library.FontInstance]
  fn first(Self) -> @library.FontInstance?
  fn variant(Self) -> @library.FontVariant
  fn fallback(Self) -> Bool
  /// The text size (for optical size axis in variable fonts).
  fn size(Self) -> @library.Abs
  /// Custom font variations from the style chain.
  fn variations(Self) -> @library.FontVariations
}

///|
impl SharedShapingContext for ShapingContext with fn world(self) {
  self.world
}

///|
impl SharedShapingContext for ShapingContext with fn used(self) {
  self.used
}

///|
impl SharedShapingContext for ShapingContext with fn first(self) {
  self.used.get(0)
}

///|
impl SharedShapingContext for ShapingContext with fn variant(self) {
  self.variant
}

///|
impl SharedShapingContext for ShapingContext with fn fallback(self) {
  self.fallback
}

///|
impl SharedShapingContext for ShapingContext with fn size(self) {
  self.size
}

///|
impl SharedShapingContext for ShapingContext with fn variations(self) {
  self.variations
}

///|
/// Select the next font for shaping `text` from `families` (advancing it),
/// falling back to the font book if enabled. Shapes tofus with
/// `shape_tofus` if no font is found.
pub fn[C : SharedShapingContext] get_font_and_covers(
  ctx : C,
  text : StringView,
  families : FamilyIter,
  shape_tofus : (C, StringView, @library.FontInstance) -> Unit,
) -> (@library.FontInstance, @library.Regex?)? {
  // Find the next available family.
  let world = ctx.world()
  let book = world.book()
  let mut selection : @library.FontInstance? = None
  let mut covers : @library.Regex? = None
  while families.next() is Some(family) {
    selection = match book.select(family.as_str(), ctx.variant()) {
      Some(id) =>
        match world.font(id) {
          Some(font) => {
            let font = font.instantiate(
              ctx.variant(),
              ctx.size(),
              ctx.variations(),
            )
            if ctx.used().contains(font) {
              None
            } else {
              Some(font)
            }
          }
          None => None
        }
      None => None
    }
    if selection is Some(_) {
      covers = family.covers()
      break
    }
  }

  // Do font fallback if the families are exhausted and fallback is enabled.
  if selection is None && ctx.fallback() {
    let first = ctx.first().map(font => font.font().info())
    selection = match book.select_fallback(first, ctx.variant(), text) {
      Some(id) =>
        match world.font(id) {
          Some(font) => {
            let font = font.instantiate(
              ctx.variant(),
              ctx.size(),
              ctx.variations(),
            )
            if ctx.used().contains(font) {
              None
            } else {
              Some(font)
            }
          }
          None => None
        }
      None => None
    }
  }

  // Extract the font id or shape notdef glyphs if we couldn't find any font.
  guard selection is Some(font) else {
    if ctx.used().get(0) is Some(font) {
      shape_tofus(ctx, text, font)
    }
    return None
  }

  // This font has been exhausted and will not be used again.
  if covers is None {
    ctx.used().push(font)
  }
  Some((font, covers))
}

///|
/// A shaping buffer kept for reuse (not upstream, which creates a buffer per
/// shaped run: the buffer and its glyph slots were a large share of all
/// allocations). It is taken while in use, so nested shaping (font
/// fallback) creates its own.
let spare_shaping_buffer : Ref[@shape.UnicodeBuffer?] = { val: None, }

///|
/// A fresh shaping buffer (`UnicodeBuffer::new()`), reusing the spare one.
fn take_shaping_buffer() -> @shape.UnicodeBuffer {
  match spare_shaping_buffer.val {
    Some(buffer) => {
      spare_shaping_buffer.val = None
      buffer
    }
    None => @shape.UnicodeBuffer::new()
  }
}

///|
/// Keep a shaped buffer for reuse. Its glyph infos and positions must not be
/// used anymore.
fn recycle_shaping_buffer(buffer : @shape.GlyphBuffer) -> Unit {
  spare_shaping_buffer.val = Some(buffer.recycle())
}

///|
/// Shape text with font fallback using the `families` iterator.
fn shape_segment(
  ctx : ShapingContext,
  base : Int32,
  text : Utf8Slice,
  families : FamilyIter,
) -> Unit {
  // Don't try shaping newlines, tabs, or default ignorables.
  let mut all_ignorable = true
  for i in 0..<text.len() {
    let c = text.char_at(i)
    if c < 0 {
      continue
    }
    if c >= 0x20 && c < 0x7F {
      all_ignorable = false
      break
    }
    if !(c == '\n' || c == '\t' || @unicode.is_default_ignorable(char_of(c))) {
      all_ignorable = false
      break
    }
  }
  if all_ignorable {
    return
  }
  let text_str = text.view()
  guard get_font_and_covers(ctx, text_str, families, (ctx, _, font) => {
      shape_tofus(ctx, base, text, font)
    })
    is Some((font, covers)) else {
    return
  }

  // Fill the buffer with our text.
  let buffer = take_shaping_buffer()
  buffer.push_str(text_str)
  buffer.set_language(ctx.language)
  if ctx.script_setting is Custom(script) &&
    @shape.Script::from_iso15924_tag(ot_tag(script.as_str())) is Some(script) {
    buffer.set_script(script)
  }
  buffer.set_direction(
    match ctx.dir {
      LTR => LeftToRight
      RTL => RightToLeft
      _ => abort("vertical text layout")
    },
  )
  buffer.guess_segment_properties()

  // By default, Harfbuzz will create zero-width space glyphs for default
  // ignorables. This is probably useful for GUI apps that want noticeable
  // effects on the cursor for those, but for us it's not useful and hurts
  // text extraction.
  buffer.set_flags(@shape.BUFFER_FLAG_REMOVE_DEFAULT_IGNORABLES)
  let (script_shift, script_compensation, scale, shift_feature) = match
    ctx.shift_settings {
    None => (@library.Em::zero(), @library.Em::zero(), @library.Em::one(), None)
    Some(settings) => determine_shift(text, font, settings)
  }
  let mut pushed_shift = false
  let mut temp_features : Array[@shape.Feature]? = None
  if shift_feature is Some(feat) {
    // Avoid mutating the shared empty features array.
    if ctx.features.is_empty() {
      temp_features = Some([feat])
    } else {
      ctx.features.push(feat)
      pushed_shift = true
    }
  }

  // Prepare the shape plan. This plan depends on direction, script,
  // language, and features, but is independent from the text and can thus
  // be memoized.
  let plan_features : ArrayView[@shape.Feature] = match temp_features {
    Some(f) => f[:]
    None => ctx.features[:]
  }
  let plan = create_shape_plan(
    font,
    buffer.direction(),
    buffer.script(),
    buffer.language(),
    plan_features,
  )
  if pushed_shift {
    ctx.features.pop() |> ignore
  }

  // Shape!
  let buffer = @shape.shape_with_plan(rusty(font), plan, buffer)
  let infos = buffer.glyph_infos()
  let pos = buffer.glyph_positions()
  let infos_len = infos.length()
  ctx.glyphs.reserve_capacity(ctx.glyphs.length() + infos_len)
  let ltr = ctx.dir.is_positive()

  // Collect the shaped glyphs, doing fallback and shaping parts again with
  // the next font if necessary.
  let mut i = 0
  while i < infos_len {
    let info = infos.unsafe_get(i)
    let cluster = info.cluster.reinterpret_as_int()
    let covered = match covers {
      None => true
      Some(cov) => {
        let c = text.char_at(cluster)
        let end = cluster + utf8_char_len(c)
        cov.is_match(text.slice(cluster, end).to_string())
      }
    }

    // Add the glyph to the shaped output.
    if info.glyph_id != 0 && covered {
      // Each glyph in the same cluster should be assigned the full text
      // range. This is necessary because only this way krilla can properly
      // assign `ActualText` attributes in complex shaping scenarios.

      // The start of the glyph's text range.
      let start = base + cluster

      // Determine the end of the glyph's text range.
      let mut k = i
      let step = if ltr { 1 } else { -1 }
      let mut end = 0
      while true {
        // If we've reached the end of the glyphs, the `end` of the range
        // should be the end of the full text.
        let next = k + step
        if next < 0 || next >= infos_len {
          end = base + text.len()
          break
        }
        let next_info = infos.unsafe_get(next)

        // If the cluster doesn't match anymore, we've reached the end.
        if next_info.cluster != info.cluster {
          end = base + next_info.cluster.reinterpret_as_int()
          break
        }
        k = next
      }
      let cp = text.char_at(cluster)
      let c = char_of(cp)
      let script = if (cp >= 'A' && cp <= 'Z') || (cp >= 'a' && cp <= 'z') {
        "Latin"
      } else {
        @unicode.script(c)
      }
      let gp = pos.unsafe_get(i)
      let x_advance = if gp.x_advance == 0 {
        @library.Em::zero()
      } else {
        font.to_em(gp.x_advance.to_double())
      }
      let x_offset = (if gp.x_offset == 0 {
          @library.Em::zero()
        } else {
          font.to_em(gp.x_offset.to_double())
        }) +
        script_compensation
      let y_offset = (if gp.y_offset == 0 {
          @library.Em::zero()
        } else {
          font.to_em(gp.y_offset.to_double())
        }) +
        script_shift
      ctx.glyphs.push({
        font,
        glyph_id: info.glyph_id.reinterpret_as_int(),
        // TODO: Don't ignore y_advance.
        x_advance,
        x_offset,
        y_offset,
        script_shift,
        size: scale.at(ctx.size),
        adjustability: Adjustability::default(),
        range_start: start,
        range_end: end,
        safe_to_break: !info.unsafe_to_break(),
        c,
        is_justifiable: is_justifiable(
          c,
          script,
          x_advance,
          @library.Em::zero(),
          @library.Em::zero(),
        ),
        script,
        tracking: @library.Em::zero(),
        cjk_after: @library.Abs::zero(),
      })
    } else {
      // First, search for the end of the tofu sequence.
      let k = i
      while i + 1 < infos_len {
        let next_info = infos.unsafe_get(i + 1)
        let next_covered = match covers {
          None => true
          Some(cov) => {
            let next_cluster = next_info.cluster.reinterpret_as_int()
            let c = text.char_at(next_cluster)
            let end = next_cluster + utf8_char_len(c)
            cov.is_match(text.slice(next_cluster, end).to_string())
          }
        }
        if next_info.glyph_id == 0 || !next_covered {
          i += 1
        } else {
          break
        }
      }

      // Then, determine the start and end text index for the tofu
      // sequence.
      //
      // Examples:
      // Everything is shown in visual order. Tofus are written as "_".
      // We want to find out that the tofus span the text `2..6`.
      // Note that the clusters are longer than 1 char.
      //
      // Left-to-right:
      // Text:     h a l i h a l l o
      // Glyphs:   A   _   _   C   E
      // Clusters: 0   2   4   6   8
      //              k=1 i=2
      //
      // Right-to-left:
      // Text:     O L L A H I L A H
      // Glyphs:   E   C   _   _   A
      // Clusters: 8   6   4   2   0
      //                  k=2 i=3
      let start = infos[if ltr { k } else { i }].cluster.reinterpret_as_int()
      let last = if ltr { i + 1 } else { k - 1 }
      let end = if last >= 0 && last < infos.length() {
        infos[last].cluster.reinterpret_as_int()
      } else {
        text.len()
      }

      // Trim half-baked cluster.
      let remove_start = base + start
      let remove_end = base + end
      while ctx.glyphs.last() is Some(g) &&
            g.range_start >= remove_start &&
            g.range_start < remove_end {
        ctx.glyphs.pop() |> ignore
      }

      // Recursively shape the tofu sequence with the next family.
      shape_segment(ctx, base + start, text.slice(start, end), families.clone())
    }
    i += 1
  }
  recycle_shaping_buffer(buffer)
  ctx.used.pop() |> ignore
}

///|
/// Returns a `(script_shift, script_compensation, scale, feature)`
/// quadruplet describing how to produce scripts.
///
/// Those values determine how the rendered text should be transformed to
/// display sub-/super-scripts. If the OpenType feature can be used, the
/// rendered text should not be transformed in any way, and so those values
/// are neutral (`(0, 0, 1, None)`). If scripts should be synthesized, those
/// values determine how to transform the rendered text to display scripts
/// as expected.
fn determine_shift(
  text : Utf8Slice,
  font : @library.FontInstance,
  settings : @library.ShiftSettings,
) -> (@library.Em, @library.Em, @library.Em, @shape.Feature?) {
  if settings.typographic && typographic_shift_supported(text, font, settings) {
    // If we can use the OpenType feature, we can keep the text as is.
    let tag = match settings.kind {
      Sub => tag_subs
      Super => tag_sups
    }
    return (
      @library.Em::zero(),
      @library.Em::zero(),
      @library.Em::one(),
      Some(@shape.Feature::new(tag, 1)),
    )
  }
  // Reunite the cases where `typographic` is `false` or where using the
  // OpenType feature would not work.
  let script_metrics = settings.kind.read_metrics(font.metrics())
  (
    match settings.shift {
      Custom(v) => v
      Auto => script_metrics.vertical_offset
    },
    script_metrics.horizontal_offset,
    match settings.size {
      Custom(v) => v
      Auto => script_metrics.height
    },
    None,
  )
}

///|
/// If typographic scripts are enabled (i.e., we want to use the OpenType
/// feature instead of synthesizing if possible), we add "subs"/"sups" to
/// the feature list if supported by the font.
fn typographic_shift_supported(
  text : Utf8Slice,
  font : @library.FontInstance,
  settings : @library.ShiftSettings,
) -> Bool {
  guard font.ttf() is Some(ttf) else { return false }
  guard ttf.tables().gsub is Some(gsub) else { return false }
  let tag = match settings.kind {
    Sub => tag_subs
    Super => tag_sups
  }
  guard gsub.features.find(tag) is Some(feature) else {
    return false
  }
  let lookups = feature.lookup_indices
  for i in 0..<text.len() {
    let cp = text.char_at(i)
    if cp < 0 {
      continue
    }
    let c = char_of(cp)
    guard rusty(font).ttf().glyph_index(c) is Some(gid) else { return false }
    let mut any = false
    for li in 0..<lookups.len().to_int() {
      guard lookups.get(li.to_uint16()) is Some(index) else { continue }
      guard gsub.lookups.get(index) is Some(lookup) else { continue }
      let iter : @otf.LookupSubtablesIter[@otf.SubstitutionSubtable] = lookup.subtables.into_iter()
      while iter.next() is Some(subtable) {
        if subtable.coverage().contains(gid) {
          any = true
          break
        }
      }
      if any {
        break
      }
    }
    if !any {
      return false
    }
  }
  true
}

///|
/// Shape the text with tofus from the given font.
fn shape_tofus(
  ctx : ShapingContext,
  base : Int32,
  text : Utf8Slice,
  font : @library.FontInstance,
) -> Unit {
  let x_advance = font.x_advance(0).unwrap_or(@library.Em::zero())
  let add_glyph = (cluster : Int32, c : Int32) => {
    let start = base + cluster
    let end = start + utf8_char_len(c)
    let c = char_of(c)
    let script = @unicode.script(c)
    ctx.glyphs.push({
      font,
      glyph_id: 0,
      x_advance,
      x_offset: @library.Em::zero(),
      y_offset: @library.Em::zero(),
      script_shift: @library.Em::zero(),
      size: ctx.size,
      adjustability: Adjustability::default(),
      range_start: start,
      range_end: end,
      safe_to_break: true,
      c,
      is_justifiable: is_justifiable(
        c,
        script,
        x_advance,
        @library.Em::zero(),
        @library.Em::zero(),
      ),
      script,
      tracking: @library.Em::zero(),
      cjk_after: @library.Abs::zero(),
    })
  }
  // `text.char_indices()` (reversed for RTL) without collecting them.
  if ctx.dir.is_positive() {
    for i in 0..<text.len() {
      let c = text.char_at(i)
      if c >= 0 {
        add_glyph(i, c)
      }
    }
  } else {
    for i = text.len() - 1; i >= 0; i = i - 1 {
      let c = text.char_at(i)
      if c >= 0 {
        add_glyph(i, c)
      }
    }
  }
}

///|
/// Apply tracking and spacing to the shaped glyphs.
fn track_and_space(ctx : ShapingContext) -> Unit {
  let tracking = @library.Em::from_abs(
    @library.TextElem::tracking_in(ctx.styles).resolve(ctx.styles),
    ctx.size,
  )
  let spacing = @library.TextElem::spacing_in(ctx.styles)
    .resolve(ctx.styles)
    .map(abs => @library.Em::from_abs(abs, ctx.size))
  let has_tracking = !tracking.is_zero()
  let has_spacing = spacing.rel.get() != 1.0 || !spacing.abs.is_zero()
  let glyphs = ctx.glyphs
  let len = glyphs.length()
  for i in 0..<len {
    let glyph = glyphs.unsafe_get(i)
    // Make non-breaking space same width as normal space.
    if glyph.c == '\u{00A0}' {
      glyph.x_advance = glyph.x_advance -
        nbsp_delta(glyph.font).unwrap_or(@library.Em::zero())
    }
    if has_spacing && glyph.is_space() {
      glyph.x_advance = spacing.relative_to(glyph.x_advance)
    }
    if has_tracking &&
      i + 1 < len &&
      glyph.range_start != glyphs.unsafe_get(i + 1).range_start {
      glyph.x_advance = glyph.x_advance + tracking
      glyph.tracking = tracking
    }
  }
}

///|
/// Calculate stretchability and shrinkability of each glyph, and CJK
/// punctuation adjustments according to Chinese Layout Requirements.
fn calculate_adjustability(
  ctx : ShapingContext,
  lang : @library.Lang,
  region : @library.Region?,
) -> Unit {
  let style = cjk_punct_style(lang, region)
  let limits = ResolvedJustificationLimits::new(
    @library.ParElem::justification_limits_in(ctx.styles),
    ctx.size,
  )
  let glyphs = ctx.glyphs
  let len = glyphs.length()
  let mut any_cjk_punct = false
  for i in 0..<len {
    let glyph = glyphs.unsafe_get(i)
    if !any_cjk_punct && glyph.c.to_int() >= 0x00B7 {
      any_cjk_punct = true
    }
    // Do not apply adjustability to a glyph if there is another one in the
    // same cluster.
    let stretchable = i + 1 >= len ||
      glyph.range_start != glyphs.unsafe_get(i + 1).range_start
    glyph.adjustability = glyph.base_adjustability(style, limits, stretchable)
  }
  if !any_cjk_punct {
    return
  }
  for i, glyph in glyphs {
    // CNS style needs not further adjustment.
    if glyph.is_cjk_punctuation() && style == Cns {
      continue
    }

    // Now we apply consecutive punctuation adjustment, specified in Chinese
    // Layout Requirements, section 3.1.6.1 Punctuation Adjustment Space, and
    // Japanese Layout Requirements, section 3.1 Line Composition Rules for
    // Punctuation Marks
    guard glyphs.get(i + 1) is Some(next) else { continue }
    let width = glyph.x_advance
    let delta = width.div_by(2.0)
    if glyph.is_cjk_punctuation() &&
      next.is_cjk_punctuation() &&
      glyph.adjustability.shrink_right + next.adjustability.shrink_left >= delta {
      let left_delta = em_min(glyph.adjustability.shrink_right, delta)
      glyph.shrink_right(left_delta)
      next.shrink_left(delta - left_delta)
      // DrawingML puts both halves of this adjustment after the first
      // character, even if layout took space from the second one.
      glyph.cjk_after = -(left_delta.at(glyph.size) +
        (delta - left_delta).at(next.size))
    }
  }
}

///|
/// Difference between non-breaking and normal space.
fn nbsp_delta(font : @library.FontInstance) -> @library.Em? {
  guard font.ttf() is Some(ttf) else { return None }
  guard ttf.glyph_index(' ') is Some(space) else { return None }
  guard ttf.glyph_index('\u{00A0}') is Some(nbsp) else { return None }
  guard font.x_advance(nbsp.0) is Some(a) else { return None }
  guard font.x_advance(space.0) is Some(b) else { return None }
  Some(a - b)
}

///|
/// The CJK punctuation that can appear at the beginning or end of a line.
let begin_punct_pat : ReadOnlyArray[Char] = [
  '“', '‘', '《', '〈', '（', '『', '「', '【', '〖', '〔', '［', '｛',
  '｟', '〘', '〝',
]

///|
let end_punct_pat : ReadOnlyArray[Char] = [
  '”', '’', '，', '．', '。', '、', '：', '；', '》', '〉', '）', '』',
  '」', '】', '〗', '〕', '］', '｝', '｠', '〙', '〟', '？', '！',
]

///|
#derive(Eq)
priv enum CjkPunctStyle {
  /// Standard GB/T 15834-2011, used mostly in mainland China.
  Gb
  /// Standard by Taiwan Ministry of Education, used in Taiwan and Hong Kong.
  Cns
  /// Standard JIS X 4051, used in Japan.
  Jis
}

///|
fn cjk_punct_style(
  lang : @library.Lang,
  region : @library.Region?,
) -> CjkPunctStyle {
  match (lang.as_str(), region.map(r => r.as_str())) {
    ("zh", Some("TW" | "HK")) => Cns
    ("ja", _) => Jis
    // zh-CN, zh-SG, zh-MY use GB-style punctuation,
    _ => Gb
  }
}

///|
/// Whether the glyph is a space.
fn is_space(c : Char) -> Bool {
  c == ' ' || (c.to_int() >= 0x00A0 && (c == '\u{00A0}' || c == '　'))
}

///|
/// Whether the glyph is part of Chinese or Japanese script (i.e. CJ, not
/// CJK).
fn is_of_cj_script(c : Char) -> Bool {
  if c.to_int() < 0x2E80 {
    return false
  }
  is_cj_script(c, @unicode.script(c))
}

///|
/// Whether the glyph is part of Chinese or Japanese script (i.e. CJ, not
/// CJK). The function is dedicated to typesetting Chinese or Japanese,
/// which do not have spaces between words, so K is not checked here.
fn is_cj_script(c : Char, script : String) -> Bool {
  if c.to_int() < 0x2E80 {
    return false
  }
  // U+30FC: Katakana-Hiragana Prolonged Sound Mark
  script is ("Hiragana" | "Katakana" | "Han") || c == '\u{30FC}'
}

///|
/// See <https://www.w3.org/TR/clreq/#punctuation_width_adjustment>
///
/// `stretch_right` is `stretchability.1` (the pair is flattened to avoid
/// allocating a tuple per glyph).
fn is_cjk_left_aligned_punctuation(
  c : Char,
  x_advance : @library.Em,
  stretch_right : @library.Em,
  style : CjkPunctStyle,
) -> Bool {
  if c.to_int() < 0x2019 {
    return false
  }
  // CJK quotation marks shares codepoints with latin quotation marks.
  // But only the CJK ones have full width.
  if c is ('”' | '’') && x_advance + stretch_right == @library.Em::one() {
    return true
  }
  if style is (Gb | Jis) && c is ('，' | '。' | '．' | '、' | '：' | '；') {
    return true
  }
  if style is Gb && c is ('？' | '！') {
    // In GB style, exclamations and question marks are also left aligned
    // and can be adjusted. Note that they are not adjustable in other
    // styles.
    return true
  }

  // See CLReq appendix A.3 https://www.w3.org/TR/clreq/#table_of_bracket_indication_punctuation_marks
  // and JLReq appendix A.2 https://www.w3.org/TR/jlreq/?lang=ja#cl-02
  c
  is ('》'
  | '）'
  | '』'
  | '」'
  | '】'
  | '〗'
  | '〕'
  | '〉'
  | '］'
  | '｝'
  | '｠'
  | '〙'
  | '〟')
}

///|
/// See <https://www.w3.org/TR/clreq/#punctuation_width_adjustment>
///
/// `stretch_left` is `stretchability.0`.
fn is_cjk_right_aligned_punctuation(
  c : Char,
  x_advance : @library.Em,
  stretch_left : @library.Em,
) -> Bool {
  if c.to_int() < 0x2018 {
    return false
  }
  // CJK quotation marks shares codepoints with latin quotation marks.
  // But only the CJK ones have full width.
  if c is ('“' | '‘') && x_advance + stretch_left == @library.Em::one() {
    return true
  }
  // See CLReq appendix A.3 https://www.w3.org/TR/clreq/#table_of_bracket_indication_punctuation_marks
  // and JLReq appendix A.1 https://www.w3.org/TR/jlreq/?lang=ja#cl-01
  c
  is ('《'
  | '（'
  | '『'
  | '「'
  | '【'
  | '〖'
  | '〔'
  | '〈'
  | '［'
  | '｛'
  | '｟'
  | '〘'
  | '〝')
}

///|
/// See <https://www.w3.org/TR/clreq/#punctuation_width_adjustment>
fn is_cjk_center_aligned_punctuation(c : Char, style : CjkPunctStyle) -> Bool {
  let cp = c.to_int()
  if cp < 0x00B7 {
    return false
  }
  if cp < 0x3001 {
    return c == '\u{00B7}'
  }
  if style is Cns && c is ('，' | '。' | '．' | '、' | '：' | '；') {
    return true
  }

  // U+30FB: Katakana Middle Dot
  c == '\u{30FB}'
}

///|
/// Whether the glyph is justifiable.
///
/// Quotations in latin script and CJK are unfortunately the same codepoint
/// (U+2018, U+2019, U+201C, U+201D), but quotations in Chinese must be
/// fullwidth. This heuristics can therefore fail for monospace latin fonts.
/// However, since monospace fonts are usually not justified this edge case
/// should be rare enough.
///
/// The `stretchability` pair is passed flattened.
fn is_justifiable(
  c : Char,
  script : String,
  x_advance : @library.Em,
  stretch_left : @library.Em,
  stretch_right : @library.Em,
) -> Bool {
  if c.to_int() < 0x00B7 {
    return c == ' ' || c == '\u{00A0}'
  }
  // punctuation style is not relevant here.
  let style = Gb
  is_space(c) ||
  is_cj_script(c, script) ||
  is_cjk_left_aligned_punctuation(c, x_advance, stretch_right, style) ||
  is_cjk_right_aligned_punctuation(c, x_advance, stretch_left) ||
  is_cjk_center_aligned_punctuation(c, style)
}
