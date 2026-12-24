///|
test "sun.pkg 区块 DSL 解析包类型与导入名" {
  let root = @pub.path_join(
    @pub.path_join(
      match @env.current_dir() {
        Some(value) => value
        None => "."
      },
      "_build",
    ),
    "_包配置测试_" + @random.uint64().to_string(),
  )
  let _ = @driver.remove_directory_tree(root)
  let path = @pub.path_join(root, "sun.pkg")
  let text = "# 包清单\n[包]\n类型 = \"可执行\"\n\n[导入]\n" +
    "\"moonbit-community/starter/rabbit\" = \"兔子\"\n" +
    "\"moonbitlang/core/env\" = \"env\"\n"
  match @driver.write_text_file(path, text) {
    Err(diag) => abort("写入包清单失败：" + @pub.diagnostic_json(diag))
    Ok(_) => ()
  }
  let manifest = match load_package_manifest(path) {
    Ok(value) => value
    Err(diag) => abort("预期解析成功，实际诊断：" + @pub.diagnostic_json(diag))
  }
  assert_eq(manifest.package_type, PackageType::Executable)
  assert_eq(manifest.imports.length(), 2)
  assert_eq(manifest.imports[0].path, "moonbit-community/starter/rabbit")
  assert_eq(manifest.imports[0].alias, "兔子")
  assert_eq(manifest.imports[1].path, "moonbitlang/core/env")
  assert_eq(manifest.imports[1].alias, "env")
  let _ = @driver.remove_directory_tree(root)
}

///|
test "sun.pkg 缺省导入名取包路径末段并拒绝重复别名" {
  let manifest = match parse_package_manifest_text(
    "包清单",
    "[包]\n类型 = \"库\"\n\n[导入]\n\"moonbitlang/core/env\" = \"\"\n",
  ) {
    Ok(value) => value
    Err(diag) => abort("预期解析成功，实际诊断：" + @pub.diagnostic_json(diag))
  }
  assert_eq(manifest.package_type, PackageType::Library)
  assert_eq(manifest.imports[0].alias, "env")
  let duplicate = match parse_package_manifest_text(
    "包清单",
    "[包]\n类型 = \"库\"\n\n[导入]\n\"甲/乙\" = \"同名\"\n\"丙/丁\" = \"同名\"\n",
  ) {
    Ok(_) => ""
    Err(diag) => diag.message
  }
  assert_true(duplicate.contains("重复"))
}

///|
test "sun.pkg 拒绝未知区块、缺失包类型与非法类型" {
  let unknown_section = match parse_package_manifest_text(
    "包清单",
    "[包]\n类型 = \"可执行\"\n\n[依赖]\n\"甲\" = \"乙\"\n",
  ) {
    Ok(_) => ""
    Err(diag) => diag.message
  }
  assert_true(unknown_section.contains("不允许区块"))
  let missing_type = match parse_package_manifest_text("包清单", "[包]\n") {
    Ok(_) => ""
    Err(diag) => diag.message
  }
  assert_true(missing_type.contains("缺少必填字段"))
  let bad_type = match parse_package_manifest_text(
    "包清单",
    "[包]\n类型 = \"未知\"\n",
  ) {
    Ok(_) => ""
    Err(diag) => diag.message
  }
  assert_true(bad_type.contains("包类型应为"))
}
