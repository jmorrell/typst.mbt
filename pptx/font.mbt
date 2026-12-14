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
  let (family, bold, italic) = match font.ttf() {
    Some(ttf) =>
      (
        @library.find_name(ttf, @otf.name_id_family).unwrap_or(info.family),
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
  let named = match font.ttf() {
    Some(ttf) if !set.is_empty() =>
      ttf
      .raw_face()
      .table(@otf.Tag::from_str("fvar"))
      .bind(fvar => instance_of(fvar, set))
      .bind(instance => {
        let base = match
          @library.find_name(ttf, @otf.name_id_typographic_family) {
          Some(name) => Some(name)
          None => @library.find_name(ttf, @otf.name_id_family)
        }
        match (base, @library.find_name(ttf, instance.subfamily)) {
          (Some(base), Some(subfamily)) =>
            Some(
              instance_face(base, subfamily, instance.weight, ttf.is_italic()),
            )
          _ => None
        }
      })
    _ => None
  }
  let cap_height = metrics.cap_height.get()
  if named is Some((family, bold, italic)) {
    return { family, bold, italic, cap_height, odd_weight: false, }
  }
  // Otherwise its legacy name names its default instance; the weight axis
  // gives the instance's weight.
  let mut bold = bold
  let mut odd_weight = false
  for variation in set {
    if variation is ("wght", weight) {
      bold = weight >= 600.0
      odd_weight = weight != 400.0 && weight != 700.0
    }
  }
  { family, bold, italic, cap_height, odd_weight, }
}

///|
/// A named instance of a variable font: its subfamily's name ID, and its
/// weight if the font has a weight axis.
priv struct NamedInstance {
  subfamily : UInt16
  weight : Double?
}

///|
/// The named instance of a variable font (its `fvar` table) that the
/// variations `set` select, axes that are not set at their defaults. An
/// optical size is the default one: PowerPoint does not set it by size.
fn instance_of(
  fvar : BytesView,
  set : Array[(String, Double)],
) -> NamedInstance? {
  let u16 = (at : Int32) => {
    guard at >= 0 && at + 2 <= fvar.length() else { return None }
    Some((fvar[at].to_int() << 8) | fvar[at + 1].to_int())
  }
  let fixed = (at : Int32) => {
    guard at >= 0 && at + 4 <= fvar.length() else { return None }
    let bits = (fvar[at].to_int() << 24) |
      (fvar[at + 1].to_int() << 16) |
      (fvar[at + 2].to_int() << 8) |
      fvar[at + 3].to_int()
    Some(bits.to_double() / 65536.0)
  }
  guard u16(4) is Some(axes_at) &&
    u16(8) is Some(axis_count) &&
    u16(10) is Some(axis_size) &&
    u16(12) is Some(instance_count) &&
    u16(14) is Some(instance_size) &&
    axis_size >= 20 &&
    instance_size >= 4 + 4 * axis_count else {
    return None
  }
  // Each axis's tag and the value the variations give it.
  let tags = []
  let wanted = []
  for k in 0..<axis_count {
    let at = axes_at + k * axis_size
    guard fixed(at + 8) is Some(default) && at + 4 <= fvar.length() else {
      return None
    }
    let tag = String::from_array(
      (0).until(4).map(i => fvar[at + i].to_char()).collect(),
    )
    let value = if tag == "opsz" {
      default
    } else {
      set
      .rev_iter()
      .find_first(v => v.0 == tag)
      .map(v => v.1)
      .unwrap_or(default)
    }
    tags.push(tag)
    wanted.push(value)
  }
  let instances_at = axes_at + axis_count * axis_size
  for i in 0..<instance_count {
    let at = instances_at + i * instance_size
    guard u16(at) is Some(subfamily) else { return None }
    let coords = []
    for k in 0..<axis_count {
      guard fixed(at + 4 + 4 * k) is Some(c) else { return None }
      coords.push(c)
    }
    // Fixed 16.16 coordinates: within its precision.
    if coords.iter().zip(wanted.iter()).all(p => (p.0 - p.1).abs() < 1.0e-3) {
      let weight = tags.search("wght").map(k => coords[k])
      return Some({ subfamily: subfamily.to_uint16(), weight, })
    }
  }
  None
}

///|
/// The legacy family, bold and italic of a named instance as Windows lists
/// it: the family and the instance's name less its regular, bold (at weight
/// 700) and italic, which are flags.
fn instance_face(
  base : String,
  subfamily : String,
  weight : Double?,
  italic : Bool,
) -> (String, Bool, Bool) {
  let words = subfamily
    .split(" ")
    .filter(word => word != "")
    .map(word => word.to_owned())
    .collect()
  let italic = italic || words.iter().any(w => w == "Italic" || w == "Oblique")
  let words = words.filter(w => {
    w != "Italic" && w != "Oblique" && w != "Regular"
  })
  let bold = words.last() is Some("Bold") &&
    (weight is None || weight is Some(700.0))
  if bold {
    words.pop() |> ignore
  }
  let family = if words.is_empty() {
    base
  } else {
    base + " " + words.join(" ")
  }
  (family, bold, italic)
}
