///|
test "split keeps empty fields and respects UTF-16 boundaries" {
  assert_eq(@unscanny.split("", ","), [""])
  assert_eq(@unscanny.split("😀a😀😀", "😀"), ["", "a", "", ""])
  assert_eq(@unscanny.split("", ""), ["", ""])
  assert_eq(@unscanny.split("a😀", ""), ["", "a", "😀", ""])
}
