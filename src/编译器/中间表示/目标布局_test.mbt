/// 目标布局契约测试：仅保留小端目标布局事实，无端序抽象面。

test "目标布局：默认与四字节布局契约" {
  let layout = default_target_layout()
  assert_true(layout.is_valid())
  assert_true(layout.is_supported_native())
  assert_eq(layout.pointer_bytes, 8)
  assert_eq(layout.pointer_align, 8)
  assert_eq(layout.stack_align, 16)

  let compact = target_layout_from_params(32, 16)
  assert_eq(compact.pointer_bytes, 4)
  assert_eq(compact.pointer_align, 4)
  assert_true(compact.is_valid())
  assert_true(!compact.is_supported_native())

  let wide = target_layout_from_params(64, 16)
  assert_eq(wide.pointer_bytes, 8)
  assert_eq(wide.pointer_align, 8)
  assert_true(wide.is_supported_native())
}
