///|
test "解析 sun.pkg 包导入、别名、成员别名与包类型" {
  let text = "// 包清单\nimport {\n" +
    "  \"moonbit-community/starter/rabbit\" @兔子,\n" +
    "  \"moonbitlang/core/env\" @env { \"exit\" @退出 },\n" +
    "}\n" +
    "pkgtype(kind: \"executable\")\n"
  let data = match parse_sun_pkg_text(text) {
    Ok(value) => value
    Err(message) => abort("预期解析成功，实际错误：" + message)
  }
  assert_eq(data.imports.length(), 2)
  assert_eq(data.imports[0].path, "moonbit-community/starter/rabbit")
  assert_eq(data.imports[0].package_alias, "兔子")
  assert_eq(data.imports[0].members.length(), 0)
  assert_eq(data.imports[1].path, "moonbitlang/core/env")
  assert_eq(data.imports[1].package_alias, "env")
  assert_eq(data.imports[1].members.length(), 1)
  assert_eq(data.imports[1].members[0], ("退出", "exit"))
  assert_eq(data.package_type, Some(PackageType::Executable))
}

///|
test "sun.pkg 缺省别名与语法错误诊断" {
  let data = match parse_sun_pkg_text(
    "import { \"moonbitlang/core/env\", }\npkgtype(kind: \"library\")",
  ) {
    Ok(value) => value
    Err(message) => abort("预期解析成功，实际错误：" + message)
  }
  assert_eq(data.imports[0].package_alias, "env")
  assert_eq(data.package_type, Some(PackageType::Library))
  let missing_path = match parse_sun_pkg_text("import { @env }") {
    Ok(_) => ""
    Err(message) => message
  }
  assert_eq(missing_path.contains("带双引号"), true)
  let bad_kind = match parse_sun_pkg_text(
    "import { \"甲/乙\" @乙 }\npkgtype(kind: \"unknown\")",
  ) {
    Ok(_) => ""
    Err(message) => message
  }
  assert_eq(bad_kind.contains("无法识别的包类型"), true)
}

///|
test "解析 sun.pkg 后端配置并拒绝非法后端" {
  let data = match parse_sun_pkg_text(
    "pkgtype(kind: \"executable\")\nbackend = \"原生\"\n",
  ) {
    Ok(value) => value
    Err(message) => abort("预期解析成功，实际错误：" + message)
  }
  assert_eq(data.backend, Some("原生"))
  let missing = match parse_sun_pkg_text("pkgtype(kind: \"executable\")\n") {
    Ok(value) => value
    Err(message) => abort("预期解析成功，实际错误：" + message)
  }
  assert_eq(missing.backend, None)
  let invalid = match parse_sun_pkg_text(
    "backend = \"LLVM\"\n",
  ) {
    Ok(_) => ""
    Err(message) => message
  }
  assert_eq(invalid.contains("可用后端为「原生」"), true)
  let malformed = match parse_sun_pkg_text(
    "backend(\"原生\")\n",
  ) {
    Ok(_) => ""
    Err(message) => message
  }
  assert_eq(malformed.contains("backend = \"原生\""), true)
}
