///|
test "fonts tell PowerPoint what to substitute them with" {
  // A serif, a sans serif and a monospaced font: their PANOSE digits, the
  // pitch and family GDI has for them, and the character set of each slot.
  let fonts = [..@assets_fonts.fonts(), ..@edsl_fonts.sans()]
  let out = []
  for data in fonts {
    let ttf = @otf.Face::parse(data[:], 0) catch { _ => continue }
    let name = @library.find_name(ttf, @otf.name_id_full_name).unwrap_or("?")
    guard name
      is ("Libertinus Serif Regular"
      | "DejaVu Sans Mono"
      | "IBM Plex Sans Regular"
      | "NewComputerModern10-Regular") else {
      continue
    }
    match hints_of(ttf) {
      Some(hints) => {
        let charsets = [
          charset_of(hints, Latin, "en"),
          charset_of(hints, EastAsian, "ja"),
          charset_of(hints, Complex, "he"),
        ].map(c => c.map(c => c.to_string()).unwrap_or("-"))
        out.push(
          "\{name}: panose \{hints.panose.unwrap_or("-")}, pitchFamily \{hints.pitch_family}, charset \{charsets.join("/")}",
        )
      }
      None => out.push("\{name}: none")
    }
  }
  out.sort()
  inspect(
    out.join("\n"),
    content=(
      #|Libertinus Serif Regular: panose -, pitchFamily 18, charset 0/0/-79
      #|DejaVu Sans Mono: panose 020B0609030804020204, pitchFamily 49, charset 0/0/-78
      #|IBM Plex Sans Regular: panose 020B0503050203000203, pitchFamily 34, charset 0/0/0
      #|NewComputerModern10-Regular: panose 00000500000000000000, pitchFamily 2, charset 0/0/0
    ),
  )
}

///|
test "a run's character set is the one of its slot and language" {
  // Latin 1, Cyrillic, Hebrew, Arabic, Japanese, Simplified and Traditional
  // Chinese.
  let pages = (1U << 0) |
    (1U << 2) |
    (1U << 5) |
    (1U << 6) |
    (1U << 17) |
    (1U << 18) |
    (1U << 20)
  let hints = { panose: None, pitch_family: 34, code_pages: Some(pages), }
  let pick = (slot : Slot, lang : String) => {
    charset_of(hints, slot, lang).map(c => c.to_string()).unwrap_or("-")
  }
  inspect(
    [
      pick(Latin, "ru"),
      pick(EastAsian, "ja"),
      pick(EastAsian, "zh"),
      pick(EastAsian, "zh-TW"),
      pick(EastAsian, "ko"),
      pick(EastAsian, "en"),
      pick(Complex, "he"),
      pick(Complex, "ar"),
      pick(Complex, "en"),
    ].join(" "),
    content="0 -128 -122 -120 -128 -128 -79 -78 -78",
  )
  // A symbol font is the symbol character set; a font with no code pages
  // has none.
  debug_inspect(
    [
      charset_of({ ..hints, code_pages: Some(1U << 31), }, Latin, "en"),
      charset_of({ ..hints, code_pages: None, }, Latin, "en"),
    ],
    content="[Some(2), None]",
  )
}
