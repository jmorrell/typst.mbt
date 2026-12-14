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
  let (family, bold, italic) = match font.ttf() {
    Some(ttf) =>
      (
        name_of(ttf, @otf.name_id_family).unwrap_or(info.family),
        ttf.is_bold(),
        ttf.is_italic(),
      )
    None =>
      (
        info.family,
        info.variant.weight.to_number() >= 600,
        !(info.variant.style is Normal),
      )
  }
  let @library.FontVariations(variations) = font.variations()
  let set = variations.map(variation => {
    let (@library.OpenTypeTag(tag), value) = variation
    (tag, value.get().to_double())
  })
  // A named instance of a variable font has a legacy family of its own,
  // as Windows lists it.
  if font.ttf() is Some(ttf) &&
    !set.is_empty() &&
    named_face(ttf, set) is Some((family, bold, italic)) {
    return { family, bold, italic, cap_height, odd_weight: false, }
  }
  // Otherwise its legacy name names its default instance; the weight,
  // italic and slant axes give the instance's flags.
  let mut bold = bold
  let mut italic = italic
  let mut odd_weight = false
  for variation in set {
    match variation {
      ("wght", weight) => {
        bold = weight >= 600.0
        odd_weight = weight != 400.0 && weight != 700.0
      }
      ("ital", value) => italic = value >= 0.5
      ("slnt", value) => italic = value != 0.0
      _ => ()
    }
  }
  { family, bold, italic, cap_height, odd_weight, }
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
/// font that the variations `set` select, as Windows lists it: the
/// typographic family (name ID 16, else 1) with the names its style table
/// (`STAT`) gives the instance's coordinates, in the table's order and
/// less the elidable ones, a weight of 400 or 700 and italic, which are
/// flags. Without a style table, the instance's own name stands for them.
fn named_face(
  ttf : @otf.Face,
  set : Array[(String, Double)],
) -> (String, Bool, Bool)? {
  guard ttf.raw_face().table(@otf.Tag::from_str("fvar")) is Some(fvar) &&
    instance_of(fvar, set) is Some(instance) &&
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
  let bold = weight == Some(700.0)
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
        "wght" => !(weight is Some(400.0 | 700.0))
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
/// axes' tags (a combination of axes has the tag of none), in the table's
/// order, less the elidable ones; `None` where an axis of the table has no
/// name for its coordinate.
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
  let tag_of = (k : UInt16) => {
    axes.get(k.to_int()).map(axis => axis.tag.to_string())
  }
  let coord = (k : UInt16) => {
    tag_of(k).bind(tag => instance.tags.search(tag).map(i => instance.coords[i]))
  }
  let at = (value : @otf.Fixed) => value.0.to_double()
  // Per axis of the table: the name, and whether it is elidable. A value
  // of several axes names them all; a single value names its own.
  let named : Array[(UInt16, Bool)?] = Array::make(axes.length(), None)
  let it = stat.subtables()
  while it.next() is Some(subtable) {
    guard !subtable.is_older_sibling() else { continue }
    match subtable {
      Format4({ values, .. }) => {
        let all = values
          .iter()
          .all(v => coord(v.axis_index) == Some(at(v.value)))
        if all {
          for v in values.iter() {
            if v.axis_index.to_int() < named.length() {
              named[v.axis_index.to_int()] = Some(
                (subtable.name_id(), subtable.is_elidable()),
              )
            }
          }
        }
      }
      Format1({ axis_index, value, .. }) | Format3({ axis_index, value, .. }) =>
        if coord(axis_index) == Some(at(value)) &&
          axis_index.to_int() < named.length() &&
          named[axis_index.to_int()] is None {
          named[axis_index.to_int()] = Some(
            (subtable.name_id(), subtable.is_elidable()),
          )
        }
      Format2({ axis_index, range_min_value, range_max_value, .. }) =>
        if coord(axis_index) is Some(v) &&
          v >= at(range_min_value) &&
          v <= at(range_max_value) &&
          axis_index.to_int() < named.length() &&
          named[axis_index.to_int()] is None {
          named[axis_index.to_int()] = Some(
            (subtable.name_id(), subtable.is_elidable()),
          )
        }
    }
  }
  let order = (0)
    .until(axes.length())
    .filter(k => coord(k.to_uint16()) is Some(_))
    .collect()
  order.sort_by_key(k => axes[k].ordering)
  let out = []
  let seen : Array[UInt16] = []
  for k in order {
    guard named[k] is Some((id, elidable)) else { return None }
    guard !elidable && !seen.contains(id) else { continue }
    seen.push(id)
    guard name_of(ttf, id) is Some(name) else { return None }
    out.push((axes[k].tag.to_string(), name))
  }
  Some(out)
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
/// The named instance of a variable font (its `fvar` table) that the
/// variations `set` select, within each axis's range, axes that are not
/// set at their defaults. An optical size is the default one if an
/// instance has it, as PowerPoint does not set it by size, else Typst's.
fn instance_of(
  fvar : BytesView,
  set : Array[(String, Double)],
) -> NamedInstance? {
  let u16 = (at : Int32) => {
    guard at >= 0 && at <= fvar.length() - 2 else { return None }
    Some((fvar[at].to_int() << 8) | fvar[at + 1].to_int())
  }
  // A 16.16 number, as a whole count of 1/65536.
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
  // Each axis's tag, and the coordinates wanted: by Typst's optical size
  // and by the default one.
  let tags = []
  let wanted = []
  let defaults = []
  for k in 0..<axis_count {
    let at = axes_at + k * axis_size
    guard fixed(at + 4) is Some(min) &&
      fixed(at + 8) is Some(default) &&
      fixed(at + 12) is Some(max) else {
      return None
    }
    let tag = String::from_array(
      (0).until(4).map(i => fvar[at + i].to_char()).collect(),
    )
    let value = match set.rev_iter().find_first(v => v.0 == tag) {
      Some((_, v)) => (v * 65536.0).round().to_int()
      None => default
    }
    let value = @cmp.maximum(min, @cmp.minimum(max, value))
    tags.push(tag)
    wanted.push(value)
    defaults.push(if tag == "opsz" { default } else { value })
  }
  let instances_at = axes_at + axis_count * axis_size
  let find = (coords : Array[Int32]) => {
    for i in 0..<instance_count {
      let at = instances_at + i * instance_size
      guard u16(at) is Some(subfamily) else { return None }
      let found = []
      for k in 0..<axis_count {
        guard fixed(at + 4 + 4 * k) is Some(c) else { return None }
        found.push(c)
      }
      if found == coords {
        return Some({
          subfamily: subfamily.to_uint16(),
          tags,
          coords: found.map(c => c.to_double() / 65536.0),
        })
      }
    }
    None
  }
  match find(defaults) {
    Some(instance) => Some(instance)
    None => find(wanted)
  }
}
