///|
fn discovery_test_root() -> String {
  let cwd = match @env.current_dir() {
    Some(value) => value
    None => "."
  }
  @pub.path_join(@pub.path_join(cwd, "_build"), "_驱动工程发现测试_" + @random.uint64().to_string())
}

///|
test "新区块清单按源目录发现 .sun、.mbt 与 .moon 源文件" {
  let root = discovery_test_root()
  let _ = @driver.remove_directory_tree(root)
  let source_root = @pub.path_join(root, "源码")
  match @driver.ensure_directory(source_root) {
    Err(diag) => abort("创建测试源目录失败：" + @pub.diagnostic_json(diag))
    Ok(_) => ()
  }
  let module_text = "# 模块清单\n[模块]\n名称 = \"发现工程\"\n版本 = \"0.1.0\"\n" +
    "许可证 = \"Apache-2.0\"\n描述 = \"源目录发现测试\"\n源目录 = \"源码\"\n"
  let package_text = "# 包清单\n[包]\n类型 = \"可执行\"\n"
  let sun_source = "#语言 中文\n输出“发现”。\n"
  let mbt_source = "pub fn 辅助值() -> Int32 { return 1 }\n"
  let moon_source = "pub fn 扩展值() -> Int32 { return 2 }\n"
  let files = [
    (@pub.path_join(root, "sun.mod"), module_text),
    (@pub.path_join(source_root, "sun.pkg"), package_text),
    (@pub.path_join(source_root, "主程序.sun"), sun_source),
    (@pub.path_join(source_root, "辅助.mbt"), mbt_source),
    (@pub.path_join(source_root, "扩展.moon"), moon_source),
  ]
  for (path, content) in files {
    match @driver.write_text_file(path, content) {
      Err(diag) => abort("写入测试源文件失败：" + @pub.diagnostic_json(diag))
      Ok(_) => ()
    }
  }
  let project = match load_sun_project(root) {
    Ok(value) => value
    Err(diag) => abort("加载测试工程失败：" + @pub.diagnostic_json(diag))
  }
  assert_eq(project.module_name, "发现工程")
  assert_eq(project.packages.length(), 1)
  assert_eq(project.packages[0].package_name, "发现工程")
  assert_eq(project.packages[0].files.length(), 3)
  assert_eq(project.main_package, "发现工程")
  let _ = @driver.remove_directory_tree(root)
}
