///|
/// An `fvar` table with `axes` (tag, default) and `instances` (subfamily
/// name ID, coordinates).
fn fvar_of(
  axes : Array[(String, Double)],
  instances : Array[(Int32, Array[Double])],
) -> Bytes {
  let out : Array[Byte] = []
  let u16 = (n : Int32) => {
    out.push((n >> 8).to_byte())
    out.push(n.to_byte())
  }
  let fixed = (v : Double) => {
    let n = (v * 65536.0).to_int()
    u16(n >> 16)
    u16(n & 0xFFFF)
  }
  u16(1)
  u16(0)
  u16(16)
  u16(2)
  u16(axes.length())
  u16(20)
  u16(instances.length())
  u16(4 + 4 * axes.length())
  for axis in axes {
    for c in axis.0 {
      out.push(c.to_int().to_byte())
    }
    fixed(0.0)
    fixed(axis.1)
    fixed(1000.0)
    u16(0)
    u16(256)
  }
  for instance in instances {
    u16(instance.0)
    u16(0)
    for c in instance.1 {
      fixed(c)
    }
  }
  Bytes::from_array(out)
}

///|
test "a variable font's named instance is the one its variations select" {
  let fvar = fvar_of([("wght", 400.0), ("opsz", 20.0)], [
    (300, [300.0, 8.0]),
    (301, [600.0, 8.0]),
    (302, [400.0, 20.0]),
    (303, [600.0, 20.0]),
  ])
  let pick = (set : Array[(String, Double)]) => {
    match instance_of(fvar[:], set) {
      Some({ subfamily, weight: Some(weight), }) =>
        "\{subfamily} at \{weight.to_int()}"
      Some({ subfamily, weight: None, }) => "\{subfamily}"
      None => "none"
    }
  }
  inspect(
    [
      // Optical size is the default, whatever the text's size.
      pick([("wght", 600.0), ("opsz", 11.0)]),
      // Unset axes are at their defaults.
      pick([("opsz", 30.0)]),
      // A weight with no instance.
      pick([("wght", 500.0)]),
      // A later variation wins.
      pick([("wght", 500.0), ("wght", 600.0)]),
    ].join(", "),
    content="303 at 600, 302 at 400, none, 303 at 600",
  )
  // A table cut short has no instances.
  inspect(instance_of(fvar[:30], [("wght", 600.0)]) is None, content="true")
}

///|
test "a named instance's legacy family takes the instance's name, less regular, bold and italic" {
  let face = (subfamily : String, weight : Double?) => {
    let (family, bold, italic) = instance_face(
      "Family", subfamily, weight, false,
    )
    "\{family}\{if bold { " +b" } else { "" }}\{if italic { " +i" } else { "" }}"
  }
  inspect(
    [
      face("Regular", Some(400.0)),
      face("SemiBold", Some(600.0)),
      face("Bold", Some(700.0)),
      face("Bold Italic", Some(700.0)),
      face("Light Italic", Some(300.0)),
      face("Condensed Bold", Some(700.0)),
      face("Extra Bold", Some(800.0)),
      face("Display Condensed", Some(400.0)),
    ].join(", "),
    content="Family, Family SemiBold, Family +b, Family +b +i, Family Light +i, Family Condensed +b, Family Extra Bold, Family Display Condensed",
  )
}
