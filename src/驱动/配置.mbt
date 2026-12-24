///|
/// 源文件、工程目录与构建产物的文件系统辅助操作。

///|
/// 读取文本文件；失败返回带中文说明的输入输出诊断。
pub fn read_text_file(
  path : String,
  code : String,
  purpose : String,
) -> Result[String, @pub.Diagnostic] {
  try {
    Ok(@fs.read_file_to_string(path))
  } catch {
    @fs.IOError(message) =>
      Err(
        input_error(
          path,
          code,
          "无法读取" + purpose + "「" + path + "」：" + message,
        ),
      )
  }
}

///|
/// 递归创建目录；路径已存在且为目录时视为成功。
pub fn ensure_directory(path : String) -> Result[Unit, @pub.Diagnostic] {
  if path.length() == 0 || path == "." || path == "/" {
    return Ok(())
  }
  if @fs.path_exists(path) {
    match (try @fs.is_dir(path) catch { _ => false }) {
      true => Ok(())
      false =>
        Err(
          input_error(
            path,
            SF_CREATE_DIR,
            "无法创建目录「" + path + "」：同名路径已存在且类型为文件。",
          ),
        )
    }
  } else {
    let parent = @pub.path_parent(path)
    if parent.length() > 0 && parent != path {
      match ensure_directory(parent) {
        Err(diag) => return Err(diag)
        Ok(_) => ()
      }
    }
    try {
      @fs.create_dir(path)
      Ok(())
    } catch {
      @fs.IOError(message) =>
        if @fs.path_exists(path) {
          Ok(())
        } else {
          Err(
            input_error(
              path,
              SF_CREATE_DIR,
              "无法创建目录「" + path + "」：" + message,
            ),
          )
        }
    }
  }
}

///|
/// 写出文本文件，按需创建父目录。
pub fn write_text_file(
  path : String,
  content : String,
) -> Result[Unit, @pub.Diagnostic] {
  let parent = @pub.path_parent(path)
  if parent.length() > 0 {
    match ensure_directory(parent) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
  }
  try {
    @fs.write_string_to_file(path, content)
    Ok(())
  } catch {
    @fs.IOError(message) =>
      Err(
        input_error(
          path,
          SF_WRITE_OUTPUT,
          "无法写出文件「" + path + "」：" + message,
        ),
      )
  }
}

///|
/// 写出二进制文件，按需创建父目录。
pub fn write_binary_file(
  path : String,
  content : Bytes,
) -> Result[Unit, @pub.Diagnostic] {
  let parent = @pub.path_parent(path)
  if parent.length() > 0 {
    match ensure_directory(parent) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
  }
  try {
    @fs.write_bytes_to_file(path, content)
    Ok(())
  } catch {
    @fs.IOError(message) =>
      Err(
        input_error(
          path,
          SF_WRITE_OUTPUT,
          "无法写出产物「" + path + "」：" + message,
        ),
      )
  }
}

///|
/// 判断路径是否指向 SunLot 源文件。
pub fn is_sunlot_source(path : String) -> Bool {
  @pub.text_ends_with(path, ".sun")
}

///|
/// 判断路径是否指向 MoonBit 语法源文件（`.mbt` 或 `.moon`）。
pub fn is_moonbit_source(path : String) -> Bool {
  @pub.text_ends_with(path, ".mbt") || @pub.text_ends_with(path, ".moon")
}

///|
/// 判断路径是否为受支持的源文件。
pub fn is_source_file(path : String) -> Bool {
  is_sunlot_source(path) || is_moonbit_source(path)
}

///|
/// 目录名是否属于应跳过的构建、隐藏或依赖目录。
pub fn skip_directory_name(name : String) -> Bool {
  if name.length() == 0 {
    return true
  }
  if name.to_array()[0] == '.' {
    return true
  }
  name == "_build" || name == "target" || name == "node_modules"
}

///|
/// 递归收集目录中的源文件，按路径字典序稳定排序。
fn collect_directory_sources(
  directory : String,
  output : Array[String],
) -> Result[Unit, @pub.Diagnostic] {
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(message) =>
      return Err(
        input_error(
          directory,
          SF_READ_SOURCE,
          "无法读取源码目录「" + directory + "」：" + message,
        ),
      )
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    let full = @pub.path_join(directory, name)
    let is_directory = try @fs.is_dir(full) catch { _ => false }
    if is_directory {
      if !skip_directory_name(name) {
        match collect_directory_sources(full, output) {
          Err(diag) => return Err(diag)
          Ok(_) => ()
        }
      }
    } else if is_source_file(name) {
      output.push(full)
    }
  }
  Ok(())
}

///|
/// 收集显式文件与目录中的源文件；目录按稳定顺序展开，重复路径按首次出现保留。
pub fn collect_source_paths(
  paths : Array[String],
) -> Result[Array[String], @pub.Diagnostic] {
  let collected : Array[String] = []
  for path in paths {
    if !@fs.path_exists(path) {
      return Err(
        input_error(
          path,
          SF_READ_SOURCE,
          "无法读取源文件或目录「" + path + "」：路径不存在。",
        ),
      )
    }
    let is_directory = try @fs.is_dir(path) catch {
      _ =>
        return Err(
          input_error(
            path,
            SF_READ_SOURCE,
            "无法判断路径「" + path + "」是否为目录。",
          ),
        )
    }
    if is_directory {
      match collect_directory_sources(path, collected) {
        Err(diag) => return Err(diag)
        Ok(_) => ()
      }
    } else if is_source_file(path) {
      collected.push(path)
    } else {
      return Err(
        input_error(
          path,
          SF_READ_SOURCE,
          "无法识别源文件「" + path + "」：仅支持 .sun、.mbt 或 .moon 文件。",
        ),
      )
    }
  }
  let result : Array[String] = []
  for path in collected {
    let mut exists = false
    for existing in result {
      if existing == path {
        exists = true
        break
      }
    }
    if !exists {
      result.push(path)
    }
  }
  Ok(result)
}

///|
/// 将包路径拆分为模块名与传给语义层的包名参数。
pub fn split_package_name(full_name : String) -> (String, String) {
  let chars = full_name.to_array()
  let mut last_slash = -1
  for index, ch in chars {
    if ch == '/' {
      last_slash = index
    }
  }
  if last_slash > 0 && last_slash < chars.length() - 1 {
    (String::from_array(chars[0:last_slash]), full_name)
  } else {
    (full_name, full_name)
  }
}

///|
/// 将路径转换为适合作为文件名主干的安全文本。
pub fn safe_file_stem(text : String) -> String {
  let builder = StringBuilder()
  for ch in text.to_array() {
    if (ch >= 'a' && ch <= 'z') ||
      (ch >= 'A' && ch <= 'Z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '-' || ch == '_' || ch == '.' {
      builder.write_char(ch)
    } else if ch == '/' || ch == '\\' || ch == ':' || ch == ' ' {
      builder.write_char('_')
    } else {
      builder.write_char(ch)
    }
  }
  let result = builder.to_string()
  if result == "." || result == ".." || result.length() == 0 {
    "工程"
  } else {
    result
  }
}

///|
/// 递归删除目录内容；目录缺失时返回成功。
pub fn remove_directory_tree(
  path : String,
) -> Result[Unit, @pub.Diagnostic] {
  if !@fs.path_exists(path) {
    return Ok(())
  }
  let is_directory = try @fs.is_dir(path) catch {
    _ => false
  }
  if !is_directory {
    try {
      @fs.remove_file(path)
      return Ok(())
    } catch {
      @fs.IOError(message) =>
        return Err(
          input_error(
            path,
            SF_WRITE_OUTPUT,
            "无法删除文件「" + path + "」：" + message,
          ),
        )
    }
  }
  let entries : Array[String] = try {
    @fs.read_dir(path).to_owned()
  } catch {
    @fs.IOError(message) =>
      return Err(
        input_error(
          path,
          SF_WRITE_OUTPUT,
          "无法读取目录「" + path + "」：" + message,
        ),
      )
  }
  for name in entries {
    match remove_directory_tree(@pub.path_join(path, name)) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
  }
  try {
    @fs.remove_dir(path)
    Ok(())
  } catch {
    @fs.IOError(message) =>
      Err(
        input_error(
          path,
          SF_WRITE_OUTPUT,
          "无法删除目录「" + path + "」：" + message,
        ),
      )
  }
}
