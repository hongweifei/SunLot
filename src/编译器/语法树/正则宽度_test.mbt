// SunLot 语法树 · 职责：正则片段宽度判定的表驱动测试。

///|
test "正则片段单字符判定" {
  let cases : Array[(String, Bool)] = [
    ("a", true),
    ("[abc]", true),
    ("\\d", true),
    ("^.$", true),
    ("a*", false),
    ("a|b", false),
    ("(ab)", false),
    ("\\x41", true),
  ]
  let mut accepted = 0
  for (pattern, expected) in cases {
    let actual = regex_fragment_single_char(pattern)
    assert_eq(actual, expected)
    if actual {
      accepted += 1
    }
  }
  // 交叉校验：8 例中恰有 5 例被判为单字符。
  assert_eq(accepted, 5)
}
