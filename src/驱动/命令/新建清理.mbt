///|
/// `sun new` 工程模板创建与 `sun clean` 构建目录清理。

///|
/// 将文本写入工程清单字符串值时转义双引号与反斜杠。
fn manifest_quote(text : String) -> String {
  let builder = StringBuilder()
  for ch in text.to_array() {
    if ch == '"' || ch == '\\' {
      builder.write_char('\\')
    }
    builder.write_char(ch)
  }
  builder.to_string()
}

///|
/// 从新工程路径推导模块名：取路径最后一段，退化为“示例应用”。
fn new_project_module_name(path : String) -> String {
  let chars = @pub.normalize_slashes(path).to_array()
  let mut end = chars.length()
  while end > 0 && chars[end - 1] == '/' {
    end = end - 1
  }
  let trimmed = String::from_array(chars[0:end])
  let segment = @pub.path_last_segment(trimmed)
  if segment.length() == 0 || segment == "." || segment == ".." {
    "示例应用"
  } else {
    segment
  }
}

///|
/// 判断目录是否已存在且非空。
fn directory_has_entries(path : String) -> Bool {
  if !@fs.path_exists(path) {
    return false
  }
  let is_directory = try @fs.is_dir(path) catch { _ => false }
  if !is_directory {
    return true
  }
  let entries : Array[String] = try {
    @fs.read_dir(path).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.length() > 0
}

///|
/// 执行 `new`：创建 `sun.mod`、`src/sun.pkg`、`src/main.sun` 与 `.gitignore`。
pub fn handle_new(options : @driver.Options) -> CommandOutcome {
  let path = match options.path {
    Some(value) => value
    None => "."
  }
  if directory_has_entries(path) {
    return finalize_outcome(
      failure_outcome(@driver.config_error("无法创建工程「" + path + "」：目标目录已存在且非空。")),
      Map([]),
    )
  }
  match @driver.ensure_directory(path) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  let src = @pub.path_join(path, "src")
  match @driver.ensure_directory(src) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  let name = new_project_module_name(path)
  let mod_content = "# 模块清单\n[模块]\n名称 = \"" + manifest_quote(name) +
    "\"\n版本 = \"0.1.0\"\n许可证 = \"Apache-2.0\"\n描述 = \"SunLot 工程\"\n"
  let package_kind = if options.library { "库" } else { "可执行" }
  let pkg_content = "# 包清单\n[包]\n类型 = \"" + package_kind + "\"\n"
  let main_content = "#语言 中文\n输出“你好，SunLot！”。\n"
  let library_content = "#语言 中文\n本模块公开示例。\n示例函数返回一。\n"
  let gitignore_content = "_build/\n.tmp/\n"
  let files : Array[(String, String)] = if options.library {
    [
      (@pub.path_join(path, "sun.mod"), mod_content),
      (@pub.path_join(src, "sun.pkg"), pkg_content),
      (@pub.path_join(src, "lib.sun"), library_content),
      (@pub.path_join(path, ".gitignore"), gitignore_content),
    ]
  } else {
    [
      (@pub.path_join(path, "sun.mod"), mod_content),
      (@pub.path_join(src, "sun.pkg"), pkg_content),
      (@pub.path_join(src, "main.sun"), main_content),
      (@pub.path_join(path, ".gitignore"), gitignore_content),
    ]
  }
  for entry in files {
    let (file_path, content) = entry
    match @driver.write_text_file(file_path, content) {
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(_) => ()
    }
  }
  success_outcome("已创建 SunLot 工程：" + path + "\n")
}

///|
/// 执行 `clean`：删除工程根下的 `_build` 目录。
pub fn handle_clean(options : @driver.Options) -> CommandOutcome {
  let path = match options.path {
    Some(value) => value
    None => "."
  }
  let root = match @proj.resolve_project_location(path) {
    Ok(location) => location.root
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let build_directory = @pub.path_join(root, "_build")
  match @driver.remove_directory_tree(build_directory) {
    Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => success_outcome("已清理构建目录：" + build_directory + "\n")
  }
}
