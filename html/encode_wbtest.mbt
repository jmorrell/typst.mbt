///|
test "raw HTML closing tags preserve case and require a delimiter" {
  let tag = @library.HtmlTag::constant("script")
  for delimiter in ["\t", "\n", "\u{c}", "\r", " ", ">", "/"] {
    let text = "</scrip😀></scripted></</ScRipt" + delimiter
    assert_eq(find_closing_tag(text, tag), Some("</ScRipt"))
  }
  assert_eq(find_closing_tag("</script", tag), None)
}
