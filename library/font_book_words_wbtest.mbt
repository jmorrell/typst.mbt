///|
test "shared_prefix_words splits like unicode-segmentation" {
  assert_eq(shared_prefix_words("Noto Sans CJK SC", "Noto Serif CJK SC"), 1)
  assert_eq(
    shared_prefix_words("New Computer Modern", "New Computer Modern Math"),
    3,
  )
  // Ideographs are words of their own (UAX #29: no rule joins them), so two
  // CJK families can share a prefix of words.
  assert_eq(shared_prefix_words("思源宋体", "思源黑体"), 2)
  // A katakana run is one word, and the ideographs after it are words.
  assert_eq(shared_prefix_words("ヒラギノ角ゴ", "ヒラギノ明朝"), 1)
  // Mid-word apostrophes, including U+2019, join letters.
  assert_eq(shared_prefix_words("Rock’n Roll", "Rock’n Pop"), 1)
}
