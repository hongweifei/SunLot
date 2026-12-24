///|
fn ecosystem_extension_test_root() -> String {
  let cwd = match @env.current_dir() {
    Some(value) => value
    None => "."
  }
  @pub.path_join(
    @pub.path_join(cwd, "_build"),
    "_生态接口扩展名测试_" + @pub.stable_hash64("生态扩展名测试").to_string(),
  )
}

///|
test "生态源码收集纳入 .moon 与 .sun 并排除测试与基准文件" {
  let root = ecosystem_extension_test_root()
  let _ = @driver.remove_directory_tree(root)
  let directory = @pub.path_join(
    root, "third_party/moonbitlang/itest/lib",
  )
  match @driver.ensure_directory(directory) {
    Err(diag) => abort("创建生态包测试目录失败：" + @pub.diagnostic_json(diag))
    Ok(_) => ()
  }
  let files = [
    ("lib.moon", "pub fn value() -> Int32 { return 1 }\n"),
    ("note.mbt", "pub fn note() -> Int32 { return 2 }\n"),
    ("extra.sun", "#语言 中文\n本模块公开求和。\n求和函数接受甲（整数）、乙（整数），返回甲加乙。\n"),
    ("lib_test.moon", "test \"should_skip\" { abort(\"不应收集\") }\n"),
    ("lib_wbtest.moon", "test \"should_skip_wb\" { abort(\"不应收集\") }\n"),
    ("lib_bench.moon", "test \"should_skip_bench\" { abort(\"不应收集\") }\n"),
    ("extra_test.sun", "测试“跳过”，如下：断言真。\n"),
    ("extra_bench.sun", "测试“跳过基准”，如下：断言真。\n"),
  ]
  for (name, content) in files {
    match @driver.write_text_file(@pub.path_join(directory, name), content) {
      Err(diag) => abort("写入生态包测试源文件失败：" + @pub.diagnostic_json(diag))
      Ok(_) => ()
    }
  }
  let module_root = @pub.path_join(root, "third_party/moonbitlang/itest")
  let roots = @proj.empty_project_roots(root)
  roots.register(
    "moonbitlang/itest", module_root, module_root, "0.1.0", "扩展名测试",
  )
  let info = match ecosystem_package_info(roots, "moonbitlang/itest/lib") {
    Ok(value) => value
    Err(diagnostics) => abort("解析生态包信息失败：" + @driver.diagnostics_text(diagnostics))
  }
  assert_eq(info.files.length(), 3)
  assert_eq(@pub.path_last_segment(info.files[0]), "extra.sun")
  assert_eq(@pub.path_last_segment(info.files[1]), "lib.moon")
  assert_eq(@pub.path_last_segment(info.files[2]), "note.mbt")
  let _ = @driver.remove_directory_tree(root)
}
