///|
test "list punctuation requires a nonempty label and trims only space and NBSP" {
  for
    (label, punct, text) in [
      (" 1. ", Period, "1"),
      ("\u{A0}(😀)\u{A0}", ParenBoth, "😀"),
      ("a)", ParenRight, "a"),
      ("\t1.\t", Plain, "\t1.\t"),
      ("", Plain, ""),
      (")", Plain, ")"),
      (".", Plain, "."),
      ("()", ParenRight, "("),
      ("( )", ParenBoth, " "),
    ] {
    let (actual, body) = split_label(label)
    assert_true(actual == punct)
    assert_eq(body, text)
  }
}

///|
test "list numbers keep canonical spellings and scheme boundaries" {
  for
    (label, scheme, value) in [
      ("0", Arabic, Some(0)),
      ("01", Arabic, None),
      ("999999999", Arabic, Some(999999999)),
      ("1000000000", Arabic, None),
      ("١", Arabic, None),
      ("z", AlphaLower, Some(26)),
      ("A", AlphaUpper, Some(1)),
      ("a", AlphaUpper, None),
      ("aa", AlphaLower, None),
      ("iv", RomanLower, Some(4)),
      ("iv", RomanUpper, None),
      ("⑩", Circled, Some(10)),
      ("⑪", Circled, None),
    ] {
    assert_eq(number_value(label, scheme), value)
  }
}
