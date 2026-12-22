///|
/// 工程依赖与 MoonBit 生态包元数据辅助。

///|
/// 本地路径依赖描述。
pub(all) struct LocalDependency {
  declared_name : String
  module_name : String
  directory : String
  source_root : String
  module_version : String
  kind : String
  features : Array[String]
  manifest_path : String
}

///|
/// 从 MoonBit 生态包的 `moon.mod` 文本中读取字符串字段（只读使用）。
pub fn manifest_field_value(text : String, field_name : String) -> String? {
  for line in @pub.text_split_char(@pub.normalize_newlines(text), '\n') {
    let chars = line.to_array()
    let mut start = 0
    while start < chars.length() &&
      (chars[start] == ' ' || chars[start] == '\t' || chars[start] == '\r') {
      start = start + 1
    }
    if start >= chars.length() {
      continue
    }
    let trimmed = String::from_array(chars[start:chars.length()])
    if !@pub.text_starts_with(trimmed, field_name) {
      continue
    }
    let rest = trimmed.to_array()
    let mut cursor = field_name.length()
    if cursor >= rest.length() || rest[cursor] != ' ' {
      continue
    }
    while cursor < rest.length() && (rest[cursor] == ' ' || rest[cursor] == '\t') {
      cursor = cursor + 1
    }
    if cursor >= rest.length() || rest[cursor] != '=' {
      continue
    }
    cursor = cursor + 1
    while cursor < rest.length() && (rest[cursor] == ' ' || rest[cursor] == '\t') {
      cursor = cursor + 1
    }
    let raw = String::from_array(rest[cursor:rest.length()]).trim().to_owned()
    if raw.length() == 2 && raw.to_array()[0] == '"' && raw.to_array()[1] == '"' {
      continue
    }
    if raw.length() >= 2 && raw.to_array()[0] == '"' &&
      raw.to_array()[raw.length() - 1] == '"' {
      return Some(String::from_array(raw.to_array()[1:raw.length() - 1]))
    }
  }
  None
}

///|
/// 判断路径是否为绝对路径。
pub fn is_absolute_path(path : String) -> Bool {
  if @pub.text_starts_with(path, "/") || @pub.text_starts_with(path, "\\") {
    return true
  }
  let chars = path.to_array()
  chars.length() >= 2 && chars[1] == ':'
}

///|
/// 读取 MoonBit 生态包文件中的字段。
pub fn read_manifest_field(file : String, field_name : String) -> String? {
  if !@fs.path_exists(file) {
    return None
  }
  let text = try @fs.read_file_to_string(file) catch { _ => "" }
  manifest_field_value(text, field_name)
}
