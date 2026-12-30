/// 泛型方法键后缀：`base` 已带包路径时，键就是 `base + "::" + 方法`，
/// 后缀必须能被 `text_ends_with` 命中，不能再加前导 `::`。
test "降级：泛型方法键后缀对已带包路径的类型成立" {
  let key = "moonbitlang/core/list::List::iter"
  let suffix = generic_method_key_suffix("moonbitlang/core/list::List", "iter")
  assert_true(@pub.text_ends_with(key, suffix))

  let bare = generic_method_key_suffix("List", "iter")
  assert_eq(bare, "List::iter")
}
