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
    (304, [1000.0, 30.0]),
  ])
  let pick = (fvar : Bytes, set : Array[(String, Double)]) => {
    match Fvar::parse(fvar[:]).bind(fvar => fvar.instance(fvar.coords(set))) {
      Some(i) => {
        let coords = i.coords.map(c => c.to_string()).join("/")
        "at \{coords}"
      }
      None => "none"
    }
  }
  inspect(
    [
      // Optical size is the default, whatever the text's size.
      pick(fvar, [("wght", 600.0), ("opsz", 11.0)]),
      // Unset axes are at their defaults.
      pick(fvar, [("opsz", 9.0)]),
      // A weight with no instance.
      pick(fvar, [("wght", 500.0)]),
      // A later variation wins.
      pick(fvar, [("wght", 500.0), ("wght", 600.0)]),
      // Within the axis's range.
      pick(fvar, [("wght", 1200.0), ("opsz", 30.0)]),
    ].join(", "),
    content=(
      #|at 600/20, at 400/20, none, at 600/20, at 1000/30
    ),
  )
  // No instance at the default optical size: Typst's.
  let display = fvar_of([("wght", 400.0), ("opsz", 0.0)], [
    (300, [400.0, 20.0]),
    (301, [600.0, 20.0]),
  ])
  inspect(
    pick(display, [("wght", 600.0), ("opsz", 20.0)]),
    content=(
      #|at 600/20
    ),
  )
  // A table cut short, with no axes or of another version has none.
  inspect(
    [
      pick(fvar[:30].to_owned(), [("wght", 600.0)]),
      pick(fvar_of([], [(300, [])]), []),
      pick(
        Bytes::makei(fvar.length(), i => if i == 1 { b'\x02' } else { fvar[i] }),
        [("wght", 600.0)],
      ),
      pick(
        Bytes::makei(fvar.length(), i => if i == 3 { b'\x01' } else { fvar[i] }),
        [("wght", 600.0)],
      ),
    ].join(", "),
    content="none, none, none, none",
  )
  // A value as precise as Typst's matches the instance it rounds to.
  let fine = fvar_of([("wght", 400.0)], [(300, [43004723.0 / 65536.0])])
  inspect(
    pick(fine, [("wght", Float::from_double(656.2).to_double())]),
    content=(
      #|at 656.2000122070312
    ),
  )
  // The default instance is named without a record of its own.
  let light = fvar_of([("wght", 200.0)], [(300, [400.0])])
  inspect(
    [
      pick(light, []),
      pick(light, [("wght", 400.0)]),
      pick(light, [("wght", 300.0)]),
    ].join(", "),
    content=(
      #|at 200, at 400, none
    ),
  )
}
