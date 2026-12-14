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
  // Otherwise the nearest of regular and bold: the named instance there,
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
/// ones, a weight of 400 or 700 and italic, which are flags. Without a
/// style table, the instance's own name stands for them.
fn named_face(
  ttf : @otf.Face,
  fvar : Fvar,
  coords : Array[Int32],
) -> (String, Bool, Bool)? {
  guard fvar.instance(coords) is Some(instance) &&
    (match name_of(ttf, @otf.name_id_typographic_family) {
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
  let names = match ttf.tables().stat {
    Some(stat) => style_names(ttf, stat, instance)
    None =>
      name_of(ttf, instance.subfamily).map(subfamily => {
        subfamily
        .split(" ")
        .filter(w => w != "")
        .map(w => {
          // Without a style table, the words name no axis.
          let tag = match w {
            "Italic" | "Oblique" => "ital"
            "Regular" => "wght"
            "Bold" => if bold { "wght" } else { "" }
            _ => ""
          }
          (tag, w.to_owned())
        })
        .collect()
      })
  }
  guard names is Some(names) else { return None }
  let kept = names
    .filter(n => {
      match n.0 {
        "wght" => !(weight is (None | Some(400.0 | 700.0)))
        "ital" | "slnt" => !italic
        _ => true
      }
    })
    .map(n => n.1)
  let family = if kept.is_empty() { base } else { base + " " + kept.join(" ") }
  Some((family, bold, italic))
}

///|
/// The names the style table gives an instance's coordinates, with their
/// axes' tags, in the table's axis order, less the elidable ones; `None`
/// where a name is missing. A value of several axes (format 4), the most
/// specific first, names them together, has no tag and sorts by the first
/// of its axes; another axis takes its own value, else the range that
/// holds its coordinate, else none.
fn style_names(
  ttf : @otf.Face,
  stat : @otf.StatTable,
  instance : NamedInstance,
) -> Array[(String, String)]? {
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
  // files) is at its one value, if the table gives one.
  let fixed = axes.mapi((k, _) => {
    let values = subtables.filter_map(subtable => {
      match subtable {
        Format1({ axis_index, value, .. })
        | Format3({ axis_index, value, .. }) =>
          if axis_index.to_int() == k {
            Some(at(value))
          } else {
            None
          }
        _ => None
      }
    })
    if values.length() == 1 {
      Some(values[0])
    } else {
      None
    }
  })
  let coord = (k : UInt16) => {
    guard axes.get(k.to_int()) is Some(axis) else { return None }
    match instance.tags.search(axis.tag.to_string()) {
      Some(i) => Some(instance.coords[i])
      None => fixed[k.to_int()]
    }
  }
  // The names chosen: the order they sort by, the tag, the name ID and
  // whether it is elidable.
  let chosen : Array[(Int32, String, UInt16, Bool)] = []
  let taken = Array::make(axes.length(), false)
  let combined = subtables.filter_map(subtable => {
    guard subtable is Format4({ values, .. }) &&
      values.len() > 0 &&
      values.iter().all(v => coord(v.axis_index) == Some(at(v.value))) else {
      None
    }
    Some((subtable, values.iter().map(v => v.axis_index.to_int()).collect()))
  })
  combined.sort_by((a, b) => b.1.length().compare(a.1.length()))
  for entry in combined {
    let (subtable, indices) = entry
    guard indices.iter().all(k => k < axes.length() && !taken[k]) else {
      continue
    }
    for k in indices {
      taken[k] = true
    }
    let order = indices.fold(init=0x7fffffff, (m, k) => {
      @cmp.minimum(m, axes[k].ordering.to_int())
    })
    chosen.push((order, "", subtable.name_id(), subtable.is_elidable()))
  }
  for k in 0..<axes.length() {
    guard !taken[k] && coord(k.to_uint16()) is Some(v) else { continue }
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
    let found = match subtables.iter().find_first(single) {
      Some(subtable) => Some(subtable)
      None =>
        match subtables.iter().find_first(nominal) {
          Some(subtable) => Some(subtable)
          None => subtables.iter().find_first(range)
        }
    }
    if found is Some(subtable) {
      chosen.push(
        (
          axes[k].ordering.to_int(),
          axes[k].tag.to_string(),
          subtable.name_id(),
          subtable.is_elidable(),
        ),
      )
    }
  }
  chosen.sort_by((a, b) => a.0.compare(b.0))
  let out = []
  for entry in chosen {
    let (_, tag, id, elidable) = entry
    guard !elidable else { continue }
    guard name_of(ttf, id) is Some(name) else { return None }
    out.push((tag, name))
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
  /// Each named instance's subfamily name ID and coordinates.
  instances : Array[(UInt16, Array[Int32])]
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
    guard u16(at) is Some(subfamily) else { return None }
    let coords = []
    for k in 0..<axis_count {
      guard fixed(at + 4 + 4 * k) is Some(c) else { return None }
      coords.push(c)
    }
    instances.push((subfamily.to_uint16(), coords))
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
/// A named instance of a variable font: its subfamily's name ID, and its
/// axes' tags and coordinates.
priv struct NamedInstance {
  subfamily : UInt16
  tags : Array[String]
  coords : Array[Double]
}

///|
/// The named instance at `coords`. An optical size is the default one if
/// an instance has it, as PowerPoint does not set it by size, else the
/// one given.
fn Fvar::instance(self : Fvar, coords : Array[Int32]) -> NamedInstance? {
  let find = (coords : Array[Int32]) => {
    self.instances
    .iter()
    .find_first(instance => instance.1 == coords)
    .map(instance => {
      subfamily: instance.0,
      tags: self.tags,
      coords: instance.1.map(c => c.to_double() / 65536.0),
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
