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
}

///|
fn face_of(font : @library.FontInstance) -> Face {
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
    }
  }
  let family = name_of(ttf, @otf.name_id_family).unwrap_or(info.family)
  let face = {
    family,
    bold: ttf.is_bold(),
    italic: ttf.is_italic(),
    cap_height,
    odd_weight: false,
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
