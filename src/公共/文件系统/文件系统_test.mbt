///|
/// 文件系统路径规范化测试：短路径保持原样，Windows 长绝对路径带扩展长度前缀，
/// 前缀幂等，非 Windows 平台不改写路径。

///|
test "相对路径与短路径保持原样" {
  assert_eq(filesystem_path("src/main.sun"), "src/main.sun")
  assert_eq(filesystem_path("./a/b"), "./a/b")
  assert_eq(filesystem_path(""), "")
}

///|
#cfg(platform="windows")
test "Windows 短绝对路径保持原样" {
  assert_eq(filesystem_path("C:/Projects/SunLot"), "C:/Projects/SunLot")
}

///|
#cfg(platform="windows")
test "Windows 超过 260 字符的路径使用扩展长度前缀且幂等" {
  let builder = StringBuilder()
  builder.write_string("C:/")
  for _ in 0..<260 {
    builder.write_char('a')
  }
  let long_path = builder.to_string()
  let converted = filesystem_path(long_path)
  assert_true(converted.has_prefix("\\\\?\\C:\\"))
  assert_true(converted.length() > 260)
  assert_eq(filesystem_path(converted), converted)
}

///|
#cfg(platform="windows")
test "Windows 长 UNC 路径转换为扩展 UNC 前缀" {
  let builder = StringBuilder()
  builder.write_string("//server/share/")
  for _ in 0..<260 {
    builder.write_char('b')
  }
  let converted = filesystem_path(builder.to_string())
  assert_true(converted.has_prefix("\\\\?\\UNC\\server\\share\\"))
  assert_eq(filesystem_path(converted), converted)
}

///|
#cfg(platform="windows")
test "Windows 长路径规范化点段与父目录段" {
  let builder = StringBuilder()
  builder.write_string("C:/root/")
  for _ in 0..<160 {
    builder.write_string("dir/")
  }
  builder.write_string("../leaf")
  let converted = filesystem_path(builder.to_string())
  assert_true(converted.has_prefix("\\\\?\\C:\\root\\"))
  assert_true(converted.has_suffix("\\leaf"))
  assert_false(converted.contains(".."))
  assert_false(converted.contains("/"))
}

///|
#cfg(not(platform="windows"))
test "非 Windows 平台路径保持原样" {
  let builder = StringBuilder()
  builder.write_string("/")
  for _ in 0..<300 {
    builder.write_char('c')
  }
  let path = builder.to_string()
  assert_eq(filesystem_path(path), path)
}
