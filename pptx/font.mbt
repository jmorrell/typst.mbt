// Fonts as PowerPoint names and measures them.

///|
/// A font face as a run selects it.
///
/// PowerPoint, like GDI, groups faces by their legacy family name (name ID
/// 1) and picks one with the bold and italic flags, so a static "Inter
/// SemiBold" is the family "Inter SemiBold" with neither flag.
priv struct Face {
  family : String
  bold : Bool
  italic : Bool
  /// The cap height, in em.
  cap_height : Double
  /// The instance's weight from its variations, for a variable font not at
  /// one of the weights its flags can show.
  odd_weight : Bool
  /// What PowerPoint picks a substitute by where the family is not
  /// installed.
  hints : FontHints?
}

///|
/// What PowerPoint matches a substitute by when a run's typeface is not
/// installed: the `panose`, `pitchFamily` and `charset` of a `CT_TextFont`,
/// from the font's OS/2 table.
#derive(Eq)
priv struct FontHints {
  /// The PANOSE classification, as 20 hexadecimal digits; `None` where the
  /// font leaves it unset (all zero).
  panose : String?
  /// The pitch (fixed or variable) and family (roman, swiss, modern,
  /// script, decorative), as GDI's `LOGFONT` has them.
  pitch_family : Int32
  /// The Windows code pages the font covers (`ulCodePageRange1`); `None`
  /// before OS/2 version 1, which has none.
  code_pages : UInt32?
  /// Whether the font maps its characters in the Windows symbol encoding,
  /// as shaping takes them where its `cmap` has such a table.
  symbol : Bool
}

///|
/// A font's substitution hints, from its OS/2 table: the PANOSE digits,
/// the family from them (else from the IBM family class), fixed pitch from
/// the `post` table or PANOSE, and the code pages; and whether its `cmap`
/// is in the symbol encoding. A pictorial or symbolic font (Wingdings) is
/// of no family, as Windows has it.
fn hints_of(ttf : @otf.Face) -> FontHints? {
  guard ttf.raw_face().table(@otf.Tag::from_str("OS/2")) is Some(os2) &&
    os2.length() >= 42 else {
    return None
  }
  let byte = (at : Int32) => os2[at].to_int()
  let digits = (32).until(42).map(byte).collect()
  let panose = if digits.iter().all(d => d == 0) {
    None
  } else {
    Some(
      digits
      .map(d => {
        let hex = "0123456789ABCDEF"
        "\{hex[d >> 4].to_int().unsafe_to_char()}\{hex[d & 15].to_int().unsafe_to_char()}"
      })
      .join(""),
    )
  }
  let (kind, serif, proportion) = (digits[0], digits[1], digits[3])
  // The high byte of `sFamilyClass`.
  let class = byte(30)
  let by_class = match class {
    1..<=5 | 7 => FF_ROMAN
    8 => FF_SWISS
    9 => FF_DECORATIVE
    10 => FF_SCRIPT
    _ => 0
  }
  let fixed = ttf.is_monospaced() || (kind == 2 && proportion == 9)
  let family = if fixed {
    FF_MODERN
  } else {
    match kind {
      // Latin text: sans from its serif style (normal, obtuse and
      // perpendicular sans, flared, rounded), else serif.
      2 =>
        match serif {
          11..<=15 => FF_SWISS
          2..<=10 => FF_ROMAN
          _ => by_class
        }
      3 => FF_SCRIPT
      4 => FF_DECORATIVE
      // Pictorial.
      5 => 0
      _ => by_class
    }
  }
  let version = (byte(0) << 8) | byte(1)
  let code_pages = if version >= 1 && os2.length() >= 82 {
    Some(
      ((byte(78) << 24) | (byte(79) << 16) | (byte(80) << 8) | byte(81)).reinterpret_as_uint(),
    )
  } else {
    None
  }
  let symbol = match ttf.tables().cmap {
    Some(cmap) =>
      cmap.subtables
      .iter()
      .any(subtable => {
        subtable.platform_id is Windows && subtable.encoding_id.to_int() == 0
      })
    None => false
  }
  Some({
    panose,
    pitch_family: family | (if fixed { 1 } else { 2 }),
    code_pages,
    symbol,
  })
}

///|
/// GDI's font families (`FF_*`).
const FF_ROMAN = 0x10

///|
const FF_SWISS = 0x20

///|
const FF_MODERN = 0x30

///|
const FF_SCRIPT = 0x40

///|
const FF_DECORATIVE = 0x50

///|
/// The Windows character set of a code page bit of `ulCodePageRange1`, as
/// `CT_TextFont` writes it: a signed byte.
let charsets : ReadOnlyArray[(Int32, Int32)] = [
  (0, 0), // Latin 1
  (1, 238), // Latin 2
  (2, 204), // Cyrillic
  (3, 161), // Greek
  (4, 162), // Turkish
  (5, 177), // Hebrew
  (6, 178), // Arabic
  (7, 186), // Baltic
  (8, 163), // Vietnamese
  (16, 222), // Thai
  (17, 128), // Japanese
  (18, 134), // Simplified Chinese
  (19, 129), // Korean
  (20, 136), // Traditional Chinese
  (21, 130), // Korean Johab
]

///|
/// The character set a slot's font is for: the symbol one for a font in
/// the symbol encoding; else, among the code pages the font covers, the
/// one of the run's language for East Asian and complex scripts; else
/// the slot's one (a Japanese font, Korean's two counting as one), or the
/// first of Latin's for Latin; else the first of Latin's; `None` where
/// the font names no code page.
fn charset_of(hints : FontHints, slot : Slot, lang : String) -> Int32? {
  if hints.symbol {
    return Some(2)
  }
  guard hints.code_pages is Some(pages) else { return None }
  let covers = (bit : Int32) => ((pages >> bit) & 1U) != 0U
  let set = (bit : Int32) => {
    charsets
    .iter()
    .find_first(c => c.0 == bit)
    .map(c => if c.1 > 127 { c.1 - 256 } else { c.1 })
  }
  let parts = lang.split("-").map(p => p.to_owned()).collect()
  let primary = language_alias(parts.get(0).unwrap_or("").to_lower())
  // Text has a language and a region, no script.
  let traditional = primary == "yue" ||
    parts[1:].iter().any(p => p is ("TW" | "HK" | "MO"))
  let own = match (slot, primary) {
    (EastAsian, "ja") => [17]
    (EastAsian, "ko") => [19, 21]
    (EastAsian, "zh" | "yue") => if traditional { [20] } else { [18] }
    (Complex, "he" | "yi") => [5]
    (Complex, "ar" | "fa" | "ur" | "ps" | "sd" | "ug") => [6]
    (Complex, "th") => [16]
    _ => []
  }
  let latin = [0, 1, 2, 3, 4, 7, 8]
  for bit in own {
    if covers(bit) {
      return set(bit)
    }
  }
  // Korean's two code pages are one script.
  let covered = (match slot {
    Latin => latin
    EastAsian => [17, 18, 20, if covers(19) { 19 } else { 21 }]
    Complex => [6, 5, 16]
  }).filter(covers)
  // Several Chinese, Japanese and Korean pages, or Arabic and Hebrew,
  // tell no script; nor does a language for Latin (Serbian is written
  // in two).
  if covered.length() == 1 || (slot is Latin && covered.length() > 0) {
    return set(covered[0])
  }
  match latin.iter().find_first(covers) {
    Some(bit) => set(bit)
    None => None
  }
}

///|
/// The two-letter code of a three-letter language code, where it has one
/// a character set is chosen by; Cantonese stays `yue`.
fn language_alias(code : String) -> String {
  match code {
    "zho" | "chi" | "cmn" | "wuu" | "hak" | "nan" => "zh"
    "jpn" => "ja"
    "kor" => "ko"
    "heb" => "he"
    "yid" => "yi"
    "ara" | "arb" => "ar"
    "fas" | "per" | "pes" => "fa"
    "urd" => "ur"
    "pus" | "pbt" => "ps"
    "snd" => "sd"
    "uig" => "ug"
    "tha" => "th"
    code => code
  }
}

///|
/// The slot of a run PowerPoint sets a character in, by its script; a
/// character of no script (`・`) is in its language's.
fn char_slot(c : Char, lang : String) -> Slot {
  match @unicode.script(c) {
    "Common" | "Inherited" =>
      match
        language_alias(
          lang.split("-").next().unwrap_or("").to_lower().to_owned(),
        ) {
        "ja" | "ko" | "zh" | "yue" => EastAsian
        "he" | "yi" | "ar" | "fa" | "ur" | "ps" | "sd" | "ug" | "th" => Complex
        _ => Latin
      }
    "Han" | "Hiragana" | "Katakana" | "Hangul" | "Bopomofo" | "Yi" => EastAsian
    "Arabic"
    | "Hebrew"
    | "Syriac"
    | "Thaana"
    | "Nko"
    | "Thai"
    | "Lao"
    | "Khmer"
    | "Myanmar"
    | "Devanagari"
    | "Bengali"
    | "Gurmukhi"
    | "Gujarati"
    | "Oriya"
    | "Tamil"
    | "Telugu"
    | "Kannada"
    | "Malayalam"
    | "Sinhala"
    | "Tibetan" => Complex
    _ => Latin
  }
}

///|
/// A run's three typeface slots.
priv enum Slot {
  Latin
  EastAsian
  Complex
}

///|
fn face_of(font : @library.FontInstance) -> Face {
  { ..face_named(font), hints: font.ttf().bind(hints_of), }
}

///|
/// A font's face, as PowerPoint names it, without its hints.
fn face_named(font : @library.FontInstance) -> Face {
  let info = font.font().info()
  let metrics = font.metrics()
  let cap_height = metrics.cap_height.get()
  guard font.ttf() is Some(ttf) else {
    return {
      family: info.family,
      bold: info.variant.weight.to_number() >= 600,
      italic: !(info.variant.style is Normal),
      cap_height,
      odd_weight: false,
      hints: None,
    }
  }
  let family = name_of(ttf, @otf.name_id_family).unwrap_or(info.family)
  let face = {
    family,
    bold: ttf.is_bold(),
    italic: ttf.is_italic(),
    cap_height,
    odd_weight: false,
    hints: None,
  }
  // Shaping ignores variations of a font that is not variable.
  guard ttf.is_variable() &&
    ttf.raw_face().table(@otf.Tag::from_str("fvar")).bind(Fvar::parse)
    is Some(fvar) else {
    return face
  }
  let @library.FontVariations(variations) = font.variations()
  let coords = fvar.coords(
    variations.map(variation => {
      let (@library.OpenTypeTag(tag), value) = variation
      (tag, value.get().to_double())
    }),
  )
  // A named instance of a variable font has a legacy family of its own,
  // as Windows lists it.
  if named_face(ttf, fvar, coords) is Some((family, bold, italic)) {
    return { ..face, family, bold, italic, }
  }
  // Otherwise regular or bold (from a weight of 600): the named instance there,
  // else the default instance's legacy family, with the weight, italic and
  // slant axes giving the flags.
  let at = (tag : String) => {
    fvar.tags.search(tag).map(k => coords[k].to_double() / 65536.0)
  }
  let italic = face.italic ||
    at("ital") is Some(1.0) ||
    (at("slnt") is Some(slant) && slant != 0.0)
  guard at("wght") is Some(weight) else { return { ..face, italic, } }
  let bold = weight >= 600.0
  let odd_weight = weight != 400.0 && weight != 700.0
  let nearest = coords.copy()
  nearest[fvar.tags.search("wght").unwrap()] = (if bold { 700 } else { 400 }) *
    65536
  match named_face(ttf, fvar, nearest) {
    Some((family, bold, italic)) =>
      { ..face, family, bold, italic, odd_weight, }
    None => { ..face, bold, italic, odd_weight, }
  }
}

///|
/// A name of a font, in English where it has one.
fn name_of(ttf : @otf.Face, id : UInt16) -> String? {
  for entry in ttf.names().iter() {
    if entry.name_id == id &&
      entry.platform_id is Windows &&
      entry.language_id == 0x409 &&
      entry.to_string() is Some(name) {
      return Some(name)
    }
  }
  @library.find_name(ttf, id)
}

///|
/// The legacy family, bold and italic of the named instance of a variable
/// font at `coords`, as Windows lists it: the typographic family (name ID
/// 16, else 1) with the names its style table (`STAT`) gives the
/// instance's coordinates, in the table's order and less the elidable
/// ones, a weight of 400 or 700 and italic, which are flags. `None` where
/// the names cannot tell the instance (a weight they do not name). A font
/// without a style table has only its default instance, as Windows lists
/// it: the file's legacy family and flags.
fn named_face(
  ttf : @otf.Face,
  fvar : Fvar,
  coords : Array[Int32],
) -> (String, Bool, Bool)? {
  guard fvar.instance(coords) is Some(instance) else { return None }
  // Without a style table, the default instance is the file's face.
  guard ttf.tables().stat is Some(stat) else {
    guard instance.default && name_of(ttf, @otf.name_id_family) is Some(family) else {
      return None
    }
    return Some((family, ttf.is_bold(), ttf.is_italic()))
  }
  guard (match name_of(ttf, @otf.name_id_typographic_family) {
      Some(name) => Some(name)
      None => name_of(ttf, @otf.name_id_family)
    })
    is Some(base) else {
    return None
  }
  let coord = (tag : String) => {
    instance.tags.search(tag).map(k => instance.coords[k])
  }
  let italic = ttf.is_italic() ||
    coord("ital") is Some(1.0) ||
    (coord("slnt") is Some(slant) && slant != 0.0)
  let weight = coord("wght")
  let bold = match weight {
    Some(weight) => weight == 700.0
    None => ttf.is_bold()
  }
  guard style_names(ttf, stat, instance, italic) is Some(names) else {
    return None
  }
  // A weight that is no flag needs a name.
  if weight is Some(w) &&
    w != 400.0 &&
    w != 700.0 &&
    !names.iter().any(n => n.axes.contains("wght")) {
    return None
  }
  let kept = names.filter_map(n => n.name)
  let family = if kept.is_empty() { base } else { base + " " + kept.join(" ") }
  Some((family, bold, italic))
}

///|
/// A name the style table gives an instance: the tags of the axes it
/// names, and the name, `None` if it is elidable or a flag tells it.
priv struct StyleName {
  axes : Array[String]
  name : String?
}

///|
/// The names the style table gives an instance's coordinates, in the
/// table's axis order (then the table's order); `None` where a name is
/// missing. A weight of 400 or 700 and italic (`italic`) are flags, and
/// their names are left out. A value of several axes (format 4), the most
/// specific first, names them together and sorts by the first of its
/// axes, unless it names a flag; another axis takes its own value, else
/// the range whose nominal value it is, else a range that holds it, else
/// none.
fn style_names(
  ttf : @otf.Face,
  stat : @otf.StatTable,
  instance : NamedInstance,
  italic : Bool,
) -> Array[StyleName]? {
  let axes = []
  for k in 0..<stat.axes.len().to_int() {
    guard stat.axes.get(k.to_uint16()) is Some(axis) else { return None }
    axes.push(axis)
  }
  let at = (value : @otf.Fixed) => value.0.to_double()
  let subtables = []
  let it = stat.subtables()
  while it.next() is Some(subtable) {
    if !subtable.is_older_sibling() {
      subtables.push(subtable)
    }
  }
  // An axis the font does not vary on (the width of a family split into
  // files) is at its one value, if the table's values give it one.
  let fixed = axes.mapi((k, _) => {
    let values : Array[Double] = []
    let add = (axis_index : UInt16, value : @otf.Fixed) => {
      if axis_index.to_int() == k && !values.contains(at(value)) {
        values.push(at(value))
      }
    }
    for subtable in subtables {
      match subtable {
        Format1({ axis_index, value, .. })
        | Format3({ axis_index, value, .. })
        | Format2({ axis_index, nominal_value: value, .. }) =>
          add(axis_index, value)
        Format4({ values: pairs, .. }) =>
          for pair in pairs.iter() {
            add(pair.axis_index, pair.value)
          }
      }
    }
    if values.length() == 1 {
      Some(values[0])
    } else {
      None
    }
  })
  let coord = (k : Int32) => {
    guard axes.get(k) is Some(axis) else { return None }
    match instance.tags.search(axis.tag.to_string()) {
      Some(i) => Some(instance.coords[i])
      None => fixed[k]
    }
  }
  // Whether a flag tells axis `k`'s value.
  let flagged = (k : Int32) => {
    match (axes[k].tag.to_string(), coord(k)) {
      ("wght", Some(400.0 | 700.0)) => true
      ("ital" | "slnt", _) => italic
      _ => false
    }
  }
  // The names chosen: the order they sort by, then the table's, the axes,
  // the name ID and whether it is left out.
  let chosen : Array[(Int32, Int32, Array[Int32], UInt16, Bool)] = []
  let taken = Array::make(axes.length(), false)
  let combined = []
  for index, subtable in subtables {
    guard subtable is Format4({ values, .. }) &&
      values.len() > 0 &&
      values
      .iter()
      .all(v => {
        let k = v.axis_index.to_int()
        k < axes.length() && !flagged(k) && coord(k) == Some(at(v.value))
      }) else {
      continue
    }
    combined.push(
      (index, subtable, values.iter().map(v => v.axis_index.to_int()).collect()),
    )
  }
  combined.sort_by((a, b) => {
    match b.2.length().compare(a.2.length()) {
      0 => a.0.compare(b.0)
      c => c
    }
  })
  for entry in combined {
    let (index, subtable, indices) = entry
    guard indices.iter().all(k => !taken[k]) else { continue }
    for k in indices {
      taken[k] = true
    }
    let order = indices.fold(init=0x7fffffff, (m, k) => {
      @cmp.minimum(m, axes[k].ordering.to_int())
    })
    chosen.push(
      (order, index, indices, subtable.name_id(), subtable.is_elidable()),
    )
  }
  for k in 0..<axes.length() {
    guard !taken[k] && coord(k) is Some(v) else { continue }
    let single = (subtable : @otf.StatAxisValueSubtable) => {
      match subtable {
        Format1({ axis_index, .. }) | Format3({ axis_index, .. }) =>
          axis_index.to_int() == k && subtable.value().map(at) == Some(v)
        _ => false
      }
    }
    let range = (subtable : @otf.StatAxisValueSubtable) => {
      subtable is Format2({ axis_index, range_min_value, range_max_value, .. }) &&
      axis_index.to_int() == k &&
      v >= at(range_min_value) &&
      v <= at(range_max_value)
    }
    // A range whose nominal value is the coordinate wins at a boundary.
    let nominal = (subtable : @otf.StatAxisValueSubtable) => {
      range(subtable) &&
      subtable is Format2({ nominal_value, .. }) &&
      at(nominal_value) == v
    }
    let find = (pred : (@otf.StatAxisValueSubtable) -> Bool) => {
      for index, subtable in subtables {
        if pred(subtable) {
          return Some((index, subtable))
        }
      }
      None
    }
    let found = match find(single) {
      Some(found) => Some(found)
      None =>
        match find(nominal) {
          Some(found) => Some(found)
          None => find(range)
        }
    }
    if found is Some((index, subtable)) {
      chosen.push(
        (
          axes[k].ordering.to_int(),
          index,
          [k],
          subtable.name_id(),
          subtable.is_elidable() || flagged(k),
        ),
      )
    }
  }
  chosen.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      c => c
    }
  })
  let out = []
  for entry in chosen {
    let (_, _, indices, id, left_out) = entry
    let name = if left_out {
      None
    } else {
      guard name_of(ttf, id) is Some(name) else { return None }
      Some(name)
    }
    out.push({ axes: indices.map(k => axes[k].tag.to_string()), name, })
  }
  Some(out)
}

///|
/// A variable font's axes and named instances (its `fvar` table), with
/// coordinates as 16.16 numbers, whole counts of 1/65536.
priv struct Fvar {
  tags : Array[String]
  mins : Array[Int32]
  defaults : Array[Int32]
  maxs : Array[Int32]
  /// Each named instance's coordinates.
  instances : Array[Array[Int32]]
}

///|
fn Fvar::parse(fvar : BytesView) -> Fvar? {
  let u16 = (at : Int32) => {
    guard at >= 0 && at <= fvar.length() - 2 else { return None }
    Some((fvar[at].to_int() << 8) | fvar[at + 1].to_int())
  }
  let fixed = (at : Int32) => {
    guard at >= 0 && at <= fvar.length() - 4 else { return None }
    Some(
      (fvar[at].to_int() << 24) |
      (fvar[at + 1].to_int() << 16) |
      (fvar[at + 2].to_int() << 8) |
      fvar[at + 3].to_int(),
    )
  }
  guard u16(0) is Some(1) &&
    u16(2) is Some(0) &&
    u16(4) is Some(axes_at) &&
    u16(8) is Some(axis_count) &&
    u16(10) is Some(axis_size) &&
    u16(12) is Some(instance_count) &&
    u16(14) is Some(instance_size) &&
    axes_at >= 16 &&
    axis_count > 0 &&
    axis_size >= 20 &&
    instance_size >= 4 + 4 * axis_count else {
    return None
  }
  let (tags, mins, defaults, maxs) = ([], [], [], [])
  for k in 0..<axis_count {
    let at = axes_at + k * axis_size
    guard fixed(at + 4) is Some(min) &&
      fixed(at + 8) is Some(default) &&
      fixed(at + 12) is Some(max) else {
      return None
    }
    tags.push(
      String::from_array(
        (0).until(4).map(i => fvar[at + i].to_char()).collect(),
      ),
    )
    mins.push(min)
    defaults.push(default)
    maxs.push(max)
  }
  let instances_at = axes_at + axis_count * axis_size
  let instances = []
  for i in 0..<instance_count {
    let at = instances_at + i * instance_size
    let coords = []
    for k in 0..<axis_count {
      guard fixed(at + 4 + 4 * k) is Some(c) else { return None }
      coords.push(c)
    }
    instances.push(coords)
  }
  Some({ tags, mins, defaults, maxs, instances, })
}

///|
/// The coordinates the variations `set` select: on each axis the last
/// value set, else the default, within the axis's range, as shaping
/// takes them.
fn Fvar::coords(self : Fvar, set : Array[(String, Double)]) -> Array[Int32] {
  self.tags.mapi((k, tag) => {
    let value = match set.rev_iter().find_first(v => v.0 == tag) {
      Some((_, v)) => (v * 65536.0).round().to_int()
      None => self.defaults[k]
    }
    @cmp.maximum(self.mins[k], @cmp.minimum(self.maxs[k], value))
  })
}

///|
/// A named instance of a variable font: its axes' tags and coordinates,
/// and whether it is the default instance.
priv struct NamedInstance {
  tags : Array[String]
  coords : Array[Double]
  default : Bool
}

///|
/// The named instance at `coords`. An optical size is the default one if
/// an instance has it, as PowerPoint does not set it by size, else the
/// one given. The default instance is named even without a record of its
/// own. Coordinates are as precise as the style table's (`@otf.Fixed`).
fn Fvar::instance(self : Fvar, coords : Array[Int32]) -> NamedInstance? {
  // Typst's values are as precise as a `Float`, a 16.16 number more so.
  let at = (c : Int32) => Float::from_int(c) / 65536.0
  let same = (a : Array[Int32], b : Array[Int32]) => {
    a.length() == b.length() &&
    a.iter().zip(b.iter()).all(pair => at(pair.0) == at(pair.1))
  }
  let find = (coords : Array[Int32]) => {
    let found = if same(coords, self.defaults) {
      Some(self.defaults)
    } else {
      self.instances.iter().find_first(instance => same(coords, instance))
    }
    found.map(found => {
      tags: self.tags,
      coords: found.map(c => at(c).to_double()),
      default: same(found, self.defaults),
    })
  }
  let defaults = coords.mapi((k, c) => {
    if self.tags[k] == "opsz" {
      self.defaults[k]
    } else {
      c
    }
  })
  match find(defaults) {
    Some(instance) => Some(instance)
    None => find(coords)
  }
}
