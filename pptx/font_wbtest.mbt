///|
test "static weights sharing a legacy family use the bold flag" {
  assert_true(
    needs_bold_flag(Some("PingFang SC"), "PingFang SC", 600, Some("Semibold")),
  )
  for style in ["SemiBOLD Italic", "Heavy", "BLACK", "Demi"] {
    assert_true(needs_bold_flag(Some("Example"), "Example", 600, Some(style)))
  }
  assert_false(needs_bold_flag(Some("Example"), "Example", 500, Some("Bold")))
  assert_false(needs_bold_flag(Some("Example"), "Example", 600, None))
  assert_false(
    needs_bold_flag(Some("Example Black"), "Example", 900, Some("Black")),
  )
  assert_false(
    needs_bold_flag(Some("PingFang SC"), "PingFang SC", 500, Some("Medium")),
  )
  assert_false(
    needs_bold_flag(Some("Inter SemiBold"), "Inter", 600, Some("SemiBold")),
  )
  assert_false(
    needs_bold_flag(Some("Display W6"), "Display W6", 600, Some("Regular")),
  )
  assert_false(needs_bold_flag(None, "Display", 700, Some("Bold")))
}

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
  let hints = {
    panose: None,
    pitch_family: 34,
    code_pages: Some(pages),
    symbol: false,
  }
  let pick = (hints : FontHints, slot : Slot, lang : String) => {
    charset_of(hints, slot, lang).map(c => c.to_string()).unwrap_or("-")
  }
  // The language's, also by its three-letter code, for East Asian and
  // complex scripts; Cantonese is traditional. Latin text is Latin 1
  // whatever its language (Serbian is written in two scripts).
  inspect(
    [
      pick(hints, Latin, "en"),
      pick(hints, Latin, "ru"),
      pick(hints, Latin, "rus"),
      pick(hints, EastAsian, "ja"),
      pick(hints, EastAsian, "zh"),
      pick(hints, EastAsian, "zh-TW"),
      pick(hints, EastAsian, "zho-TW"),
      pick(hints, EastAsian, "yue-HK"),
      pick(hints, Complex, "he"),
      pick(hints, Complex, "heb"),
      pick(hints, Complex, "ar"),
    ].join(" "),
    content="0 0 0 -128 -122 -120 -120 -120 -79 -79 -78",
  )
  // Without the language's, several of the slot's tell no script: Latin's.
  inspect(
    [
      pick(hints, EastAsian, "en"),
      pick(hints, EastAsian, "ko"),
      pick(hints, Complex, "hi"),
      pick(hints, Complex, "en"),
    ].join(" "),
    content="0 0 0 0",
  )
  // A font of one of the slot's is for it, whatever the language.
  let japanese = { ..hints, code_pages: Some((1U << 0) | (1U << 17)), }
  // Korean's two code pages are one script.
  let korean = {
    ..hints,
    code_pages: Some((1U << 0) | (1U << 19) | (1U << 21)),
  }
  inspect(
    [pick(japanese, EastAsian, "en"), pick(korean, EastAsian, "en")].join(" "),
    content="-128 -127",
  )
  // A font in the symbol encoding is the symbol character set in every
  // slot; a font with no code pages has none.
  let symbol = { ..hints, code_pages: Some(1U << 31), symbol: true, }
  inspect(
    [
      pick(symbol, Latin, "en"),
      pick(symbol, EastAsian, "ja"),
      pick({ ..hints, code_pages: Some(1U << 31), }, Latin, "en"),
      pick({ ..hints, code_pages: None, }, Latin, "en"),
    ].join(" "),
    content="2 2 - -",
  )
}

///|
test "a character is in the slot of its script, else of its language" {
  let slot = (c : Char, lang : String) => {
    match char_slot(c, lang) {
      Latin => "latin"
      EastAsian => "ea"
      Complex => "cs"
    }
  }
  inspect(
    [
      slot('a', "ja"),
      slot('甲', "en"),
      slot('١', "en"),
      slot('・', "ja"),
      slot('・', "en"),
      slot('•', "he"),
    ].join(" "),
    content="latin ea cs ea latin cs",
  )
}

///|
test "a circled number's font is for its language's slot, as `①` is" {
  // A Japanese font with Latin 1: the bullet's font is for Japanese, for a
  // circled number as for the character, and for Latin for a digit.
  let hints = {
    panose: None,
    pitch_family: 49,
    code_pages: Some((1U << 0) | (1U << 17)),
    symbol: false,
  }
  let style = {
    font: Some("Meiryo"),
    hints: Some(hints),
    lang: "ja",
    size: None,
    color: None,
  }
  let charset = (marker : Marker) => {
    match marker_properties(Some(marker)).bullet_font {
      Some(BulletFontTypeface(font)) =>
        font.charset.map(c => c.to_string()).unwrap_or("-")
      _ => "none"
    }
  }
  inspect(
    [
      charset(Bullet("①", style)),
      charset(Number(CircledPlain, 1, style)),
      charset(Number(ArabicPeriod, 1, style)),
    ].join(" "),
    content="-128 -128 0",
  )
}
