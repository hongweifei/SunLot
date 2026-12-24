///|
/// MoonBit 清单解析与包管理编辑的单元测试：版本化依赖、工作区成员、包导入、
/// 旧格式与畸形清单的快速失败，以及保留注释的依赖增删。

///|
fn moon_parse_ok(text : String) -> MoonModuleManifest {
  match parse_moon_mod_text("moon.mod", text) {
    Ok(value) => value
    Err(diag) => abort("预期解析成功：" + @pub.diagnostic_json(diag))
  }
}

///|
fn moon_parse_error(text : String) -> @pub.Diagnostic {
  match parse_moon_mod_text("moon.mod", text) {
    Ok(_) => abort("预期解析失败但成功返回")
    Err(diag) => diag
  }
}

///|
test "moon.mod 解析版本化注册表依赖与模块字段" {
  let text =
    "// 注释保留\n" +
    "name = \"acme/app\"\n\n" +
    "version = \"0.2.0\"\n\n" +
    "import {\n" +
    "  \"moonbitlang/x@0.5.10\",\n" +
    "  \"moonbitlang/parser@0.4.10\",\n" +
    "}\n\n" +
    "source = \"src\"\n" +
    "license = \"Apache-2.0\"\n" +
    "preferred_target = \"native\"\n" +
    "supported_targets = [\"native\", \"wasm\"]\n"
  let manifest = moon_parse_ok(text)
  assert_eq(manifest.name, "acme/app")
  assert_eq(manifest.version, "0.2.0")
  assert_eq(manifest.source_dir, "src")
  assert_eq(manifest.license, "Apache-2.0")
  assert_eq(manifest.preferred_target, Some("native"))
  assert_eq(manifest.supported_targets.length(), 2)
  assert_eq(manifest.dependencies.length(), 2)
  assert_eq(manifest.dependencies[0].module_name, "moonbitlang/x")
  assert_eq(manifest.dependencies[0].version, "0.5.10")
  assert_eq(manifest.dependencies[1].module_name, "moonbitlang/parser")
  assert_eq(manifest.dependencies[1].version, "0.4.10")
}

///|
test "moon.mod 缺少 source 时源码根为模块根" {
  let manifest = moon_parse_ok("name = \"acme/app\"\n")
  assert_eq(manifest.source_dir, ".")
  assert_eq(manifest.dependencies.length(), 0)
  assert_eq(moon_module_source_root("根", manifest), "根")
}

///|
test "moon.mod 拒绝缺版本、重复、旧 deps 与 JSON 清单" {
  let no_version = moon_parse_error(
    "name = \"acme/app\"\nimport {\n  \"moonbitlang/x\",\n}\n",
  )
  assert_true(no_version.message.contains("缺少版本"))
  let duplicate = moon_parse_error(
    "name = \"acme/app\"\nimport {\n  \"moonbitlang/x@0.5.10\",\n  \"moonbitlang/x@0.6.0\",\n}\n",
  )
  assert_true(duplicate.message.contains("重复"))
  let legacy_deps = moon_parse_error(
    "name = \"acme/app\"\ndeps = {}\n",
  )
  assert_true(legacy_deps.message.contains("deps"))
  let json = moon_parse_error("{\n  \"name\": \"acme/app\"\n}\n")
  assert_true(json.message.contains("JSON"))
  let options = moon_parse_error(
    "name = \"acme/app\"\noptions(deps: {})\n",
  )
  assert_true(options.message.contains("options"))
  let bad_version = moon_parse_error(
    "name = \"acme/app\"\nversion = \"1.0\"\n",
  )
  assert_true(bad_version.message.contains("语义化版本"))
  let local_path = moon_parse_error(
    "name = \"acme/app\"\nimport {\n  \"../本地@0.1.0\",\n}\n",
  )
  assert_true(local_path.message.contains("本地路径"))
}

///|
test "moon.mod 缺少必填 name 与多个 import 区块快速失败" {
  let no_name = moon_parse_error("version = \"0.1.0\"\n")
  assert_true(no_name.message.contains("name"))
  let twice = moon_parse_error(
    "name = \"acme/app\"\nimport {\n  \"moonbitlang/x@0.5.10\",\n}\nimport {\n}\n",
  )
  assert_true(twice.message.contains("重复"))
}

///|
test "moon.work 解析成员并拒绝未知字段与重复成员" {
  let workspace = match parse_moon_work_text(
    "moon.work",
    "members = [\n  \"应用\",\n  \"库\",\n]\n",
  ) {
    Ok(value) => value
    Err(diag) => abort("预期解析成功：" + @pub.diagnostic_json(diag))
  }
  assert_eq(workspace.members.length(), 2)
  assert_eq(workspace.members[0], "应用")
  assert_eq(workspace.members[1], "库")
  let duplicate = match parse_moon_work_text(
    "moon.work",
    "members = [\"应用\", \"应用\"]\n",
  ) {
    Ok(_) => ""
    Err(diag) => diag.message
  }
  assert_true(duplicate.contains("重复"))
  let unknown = match parse_moon_work_text(
    "moon.work",
    "members = []\nprofile = \"release\"\n",
  ) {
    Ok(_) => ""
    Err(diag) => diag.message
  }
  assert_true(unknown.contains("不支持字段"))
}

///|
test "moon.pkg 解析普通导入、测试导入与包类型" {
  let text =
    "import {\n" +
    "  \"moonbitlang/core/builtin\" @b,\n" +
    "  \"moonbitlang/x/fs\" @fs,\n" +
    "}\n\n" +
    "import {\n" +
    "  \"moonbitlang/core/random\" @random,\n" +
    "} for \"test\"\n\n" +
    "pkgtype(kind: \"executable\")\n"
  let data = match parse_moon_pkg_text(text) {
    Ok(value) => value
    Err(message) => abort("预期解析成功：" + message)
  }
  assert_eq(data.imports.length(), 2)
  assert_eq(data.imports[0].path, "moonbitlang/core/builtin")
  assert_eq(data.imports[1].package_alias, "fs")
  assert_eq(data.test_imports.length(), 1)
  assert_eq(data.test_imports[0].path, "moonbitlang/core/random")
  assert_eq(data.package_type, Some(PackageType::Executable))
}

///|
test "moon.pkg is-main 旧字段与 targets 条件排除" {
  let data = match parse_moon_pkg_text("options(\"is-main\": true)\n") {
    Ok(value) => value
    Err(message) => abort("预期解析成功：" + message)
  }
  assert_eq(data.package_type, Some(PackageType::Executable))
  let pkg_text =
    "options(\n  targets: {\n    \"甲乙.mbt\": [ \"not\", \"native\" ],\n" +
    "    \"丙丁.mbt\": [ \"js\" ],\n  },\n)\n"
  assert_eq(moon_pkg_target_file_excluded(pkg_text, "甲乙.mbt"), true)
  assert_true(moon_pkg_target_file_excluded(pkg_text, "丙丁.mbt"))
  assert_eq(moon_pkg_target_file_excluded(pkg_text, "戊己.mbt"), false)
}

///|
test "moon.mod 依赖增删保留注释与字段顺序" {
  let original =
    "// 顶部注释\n" +
    "name = \"acme/app\"\n\n" +
    "version = \"0.1.0\"\n\n" +
    "source = \"src\"\n\n" +
    "import {\n" +
    "  \"moonbitlang/x@0.5.10\",\n" +
    "}\n"
  let added = match insert_moon_import(original, "moonbitlang/parser", "0.4.10") {
    Ok(value) => value
    Err(message) => abort("预期插入成功：" + message)
  }
  assert_true(added.contains("// 顶部注释"))
  assert_true(added.contains("\"moonbitlang/parser@0.4.10\","))
  let manifest = moon_parse_ok(added)
  assert_eq(manifest.dependencies.length(), 2)
  let removed = match remove_moon_import(added, "moonbitlang/parser") {
    Ok(value) => value
    Err(message) => abort("预期移除成功：" + message)
  }
  assert_eq(removed.contains("moonbitlang/parser"), false)
  assert_eq(moon_parse_ok(removed).dependencies.length(), 1)
  let missing = match remove_moon_import(original, "moonbitlang/parser") {
    Ok(_) => ""
    Err(message) => message
  }
  assert_true(missing.contains("不存在"))
  let duplicate = match insert_moon_import(original, "moonbitlang/x", "0.6.0") {
    Ok(_) => ""
    Err(message) => message
  }
  assert_true(duplicate.contains("已存在"))
}

///|
test "moon.mod 追加 import 区块并移除清空后的空区块" {
  let text = "name = \"acme/app\"\n\nversion = \"0.1.0\"\n"
  let added = match insert_moon_import(text, "moonbitlang/x", "0.5.10") {
    Ok(value) => value
    Err(message) => abort("预期插入成功：" + message)
  }
  let manifest = moon_parse_ok(added)
  assert_eq(manifest.dependencies.length(), 1)
  let removed = match remove_moon_import(added, "moonbitlang/x") {
    Ok(value) => value
    Err(message) => abort("预期移除成功：" + message)
  }
  assert_eq(removed.contains("import"), false)
  assert_eq(moon_parse_ok(removed).dependencies.length(), 0)
}

///|
test "注册表依赖参数解析与语义化版本比较" {
  let (name, version) = match parse_add_module_argument("moonbitlang/x@0.5.10") {
    Ok(value) => value
    Err(message) => abort("预期解析成功：" + message)
  }
  assert_eq(name, "moonbitlang/x")
  assert_eq(version, Some("0.5.10"))
  let (bare, none) = match parse_add_module_argument("moonbitlang/x") {
    Ok(value) => value
    Err(message) => abort("预期解析成功：" + message)
  }
  assert_eq(bare, "moonbitlang/x")
  assert_eq(none, None)
  assert_true(compare_semver("0.5.10", "0.4.38") > 0)
  assert_true(compare_semver("0.4.38", "0.5.10") < 0)
  assert_eq(compare_semver("0.5.10", "0.5.10"), 0)
  assert_true(compare_semver("1.0.0", "0.9.9") > 0)
}

///|
test "未安装注册表依赖给出精确诊断" {
  let manifest = moon_parse_ok(
    "name = \"acme/app\"\nimport {\n  \"moonbitlang/x@0.5.10\",\n}\n",
  )
  let roots = empty_package_roots("空工程")
  let missing = missing_installed_modules(manifest, roots)
  assert_eq(missing.length(), 1)
  assert_eq(missing[0], "moonbitlang/x@0.5.10")
  let diagnostic = missing_dependency_diagnostic("moon.mod", missing)
  assert_true(diagnostic.message.contains("moonbitlang/x@0.5.10"))
  assert_true(diagnostic.message.contains(".mooncakes"))
}
