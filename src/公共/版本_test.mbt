///|
/// 版本号是否为三段十进制数字。
fn is_version_text(text : String) -> Bool {
  let chars = text.to_array()
  let mut segments = 0
  let mut digits = 0
  for ch in chars {
    let code = ch.to_int()
    if code == 46 {
      if digits == 0 {
        return false
      }
      segments = segments + 1
      digits = 0
    } else if code >= 48 && code <= 57 {
      digits = digits + 1
    } else {
      return false
    }
  }
  segments == 2 && digits > 0
}

///|
test "版本输出包含版本号、目标列表与构建标识" {
  let text = version_text()
  assert_eq(text.has_prefix("sun " + COMPILER_VERSION + "\n"), true)
  assert_eq(text.contains("目标列表："), true)
  for name in target_names() {
    assert_eq(text.contains(name), true)
  }
  assert_eq(text.contains("构建标识：" + compiler_build_id()), true)
  assert_eq(compiler_build_id().length() > 0, true)
  let table = target_list_text()
  for index, name in target_names() {
    if index > 0 {
      assert_eq(table.contains("、" + name), true)
    } else {
      assert_eq(table.has_prefix(name), true)
    }
  }
}

///|
test "版本号与构建标识符合发布格式" {
  assert_eq(is_version_text(COMPILER_VERSION), true)
  assert_eq(is_version_text("0.1"), false)
  assert_eq(is_version_text("0.1.0.1"), false)
  assert_eq(is_version_text("v0.1.0"), false)
  assert_eq(is_version_text(""), false)
  let prefix = "sunlot/" + COMPILER_VERSION + "+"
  let build_id = compiler_build_id()
  assert_true(build_id.has_prefix(prefix))
  let is_dev = build_id.contains("+开发.")
  let is_release = build_id.contains("+发布.")
  assert_true(is_dev || is_release)
  assert_true(build_id.length() > prefix.length() + 3)
}
