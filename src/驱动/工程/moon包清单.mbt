///|
/// MoonBit 包清单 `moon.pkg` 的只读解析：普通导入块、`for "test"`/`for "wbtest"`
/// 测试导入块、`pkgtype` 包类型与 `is-main` 旧字段，以及 `targets` 条件编译表。
///
/// 这里是生态包清单解析的唯一定义处：工程加载与生态接口都经由本文件读取
/// `moon.pkg`，避免同一清单出现第二套解析路径。

///|
/// 解析后的 MoonBit 包清单。
pub(all) struct MoonPkgData {
  imports : Array[SunPkgImport]
  test_imports : Array[SunPkgImport]
  package_type : PackageType?
  backend : String?
}

///|
/// 统计文本前 offset 个字符所处的行号。
fn moon_pkg_line_at(text : String, offset : Int) -> Int {
  let chars = text.to_array()
  let mut line = 1
  let mut index = 0
  while index < offset && index < chars.length() {
    if chars[index] == '\n' {
      line = line + 1
    }
    index = index + 1
  }
  line
}

///|
/// 从 `}` 之后读取导入块后缀，判断该块是否仅用于测试目标。
fn moon_pkg_import_suffix_is_test(trailer : String) -> Bool {
  let trimmed = trailer.trim().to_owned()
  if !@pub.text_starts_with(trimmed, "for") {
    return false
  }
  let chars = trimmed.to_array()
  let mut inside = false
  let mut depth = 0
  let mut buffer : Array[Char] = []
  for ch in chars {
    if ch == '"' {
      if inside {
        let value = String::from_array(buffer)
        if value == "test" || value == "wbtest" {
          return true
        }
        buffer = []
      }
      inside = !inside
      continue
    }
    if inside {
      buffer.push(ch)
    } else if ch == '(' {
      depth = depth + 1
    } else if ch == ')' {
      depth = depth - 1
    }
  }
  let _ = depth
  false
}

///|
/// 解析一条导入项文本，失败时返回中文原因。
fn moon_pkg_import_item(
  item_text : String,
  line : Int,
) -> Result[SunPkgImport, String] {
  match parse_moon_pkg_import_item(item_text, line) {
    Ok(item) => Ok(item)
    Err(message) => Err(message)
  }
}

///|
/// 收集全部导入块，按 `for` 后缀区分普通导入与测试导入。
fn moon_pkg_collect_imports(
  text : String,
) -> Result[(Array[SunPkgImport], Array[SunPkgImport]), String] {
  let cleaned = strip_manifest_comments(text)
  let chars = cleaned.to_array()
  let regular : Array[SunPkgImport] = []
  let tests : Array[SunPkgImport] = []
  let mut index = 0
  while index < chars.length() {
    if chars[index] == '"' {
      // 跳过字符串，避免把字符串里的 import 字样当作关键字。
      match read_quoted_string(chars, index) {
        Ok((_, next)) => {
          index = next
          continue
        }
        Err(message) => return Err(message)
      }
    }
    if index + 6 <= chars.length() &&
      String::from_array(chars[index:index + 6]) == "import" &&
      (index == 0 || !is_alias_char(chars[index - 1])) &&
      (index + 6 == chars.length() || !is_alias_char(chars[index + 6])) {
      let mut cursor = skip_spaces(chars, index + 6)
      if cursor >= chars.length() || chars[cursor] != '{' {
        return Err("`import` 后应为 `{` 导入块。")
      }
      let block_start = cursor + 1
      let mut depth = 1
      let mut in_string = false
      cursor = block_start
      while cursor < chars.length() && depth > 0 {
        let ch = chars[cursor]
        if ch == '"' {
          in_string = !in_string
        } else if !in_string {
          if ch == '{' {
            depth = depth + 1
          } else if ch == '}' {
            depth = depth - 1
          }
        }
        cursor = cursor + 1
      }
      if depth != 0 {
        return Err("`import` 导入块缺少结束花括号。")
      }
      let block_text = String::from_array(chars[block_start:cursor - 1])
      let block_line = moon_pkg_line_at(cleaned, index)
      // 读取 `}` 之后的同行后缀，识别 `for "test"`。
      let mut trailer_end = cursor
      while trailer_end < chars.length() && chars[trailer_end] != '\n' {
        trailer_end = trailer_end + 1
      }
      let trailer = String::from_array(chars[cursor:trailer_end])
      let is_test = moon_pkg_import_suffix_is_test(trailer)
      for item_text in split_top_level(block_text, ',') {
        let trimmed = item_text.trim().to_owned()
        if trimmed.length() == 0 {
          continue
        }
        let item = match moon_pkg_import_item(trimmed, block_line) {
          Ok(value) => value
          Err(message) => return Err(message)
        }
        if is_test {
          tests.push(item)
        } else {
          regular.push(item)
        }
      }
      index = cursor
      continue
    }
    index = index + 1
  }
  Ok((regular, tests))
}

///|
/// 解析 `is-main: true` 旧字段；仅在出现该写法时返回可执行。
fn moon_pkg_is_main_declared(text : String) -> Bool {
  let cleaned = strip_manifest_comments(text)
  let mut found = false
  for line in @pub.text_split_char(cleaned, '\n') {
    let trimmed = line.trim().to_owned()
    if !trimmed.contains("is-main") && !trimmed.contains("is_main") {
      continue
    }
    if trimmed.contains("true") {
      found = true
    }
  }
  found
}

///|
/// 解析 `pkgtype(kind: "...")` 中的包类型。
fn moon_pkg_type_of(text : String) -> PackageType? {
  let cleaned = strip_manifest_comments(text)
  let chars = cleaned.to_array()
  let mut result : PackageType? = None
  let mut index = 0
  while index < chars.length() {
    if chars[index] == '"' {
      match read_quoted_string(chars, index) {
        Ok((_, next)) => {
          index = next
          continue
        }
        Err(_) => index = index + 1
      }
      continue
    }
    if index + 4 <= chars.length() &&
      String::from_array(chars[index:index + 4]) == "kind" &&
      (index == 0 || !is_alias_char(chars[index - 1])) {
      let mut cursor = skip_spaces(chars, index + 4)
      if cursor < chars.length() && chars[cursor] == ':' {
        cursor = skip_spaces(chars, cursor + 1)
        if cursor < chars.length() && chars[cursor] == '"' {
          match read_quoted_string(chars, cursor) {
            Ok((value, _)) =>
              result = match value {
                "library" => Some(PackageType::Library)
                "executable" => Some(PackageType::Executable)
                "foreign_library" => Some(PackageType::ForeignLibrary)
                _ => result
              }
            Err(_) => ()
          }
        }
      }
    }
    index = index + 1
  }
  result
}

///|
/// 解析 `moon.pkg` 文本：普通导入、测试导入、包类型与后端字段。
pub fn parse_moon_pkg_text(text : String) -> Result[MoonPkgData, String] {
  let (imports, test_imports) = match moon_pkg_collect_imports(text) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let package_type = match moon_pkg_type_of(text) {
    Some(kind) => Some(kind)
    None => if moon_pkg_is_main_declared(text) {
      Some(PackageType::Executable)
    } else {
      None
    }
  }
  let backend = match manifest_field_value(text, "backend") {
    Some(value) => Some(value)
    None => None
  }
  Ok({ imports, test_imports, package_type, backend })
}

///|
/// 判断目标条件表是否排除指定源文件：
/// `"file.mbt": ["not", "native"]` 排除原生后端，`"file.mbt": ["js"]` 只保留 js。
pub fn moon_pkg_target_file_excluded(text : String, file_name : String) -> Bool {
  let cleaned = strip_manifest_comments(text)
  let mut in_targets = false
  let mut depth = 0
  for line in @pub.text_split_char(cleaned, '\n') {
    let trimmed = line.trim().to_owned()
    if trimmed.contains("targets:") && !in_targets {
      in_targets = true
      depth = 0
      for ch in trimmed.to_array() {
        if ch == '{' {
          depth = depth + 1
        } else if ch == '}' {
          depth = depth - 1
        }
      }
      if trimmed.contains("}") && depth <= 0 {
        in_targets = false
      }
      continue
    }
    if !in_targets {
      continue
    }
    for ch in trimmed.to_array() {
      if ch == '{' {
        depth = depth + 1
      } else if ch == '}' {
        depth = depth - 1
      }
    }
    if depth <= 0 {
      in_targets = false
    }
    let quote_positions : Array[Int] = []
    let chars = trimmed.to_array()
    for index in 0..<chars.length() {
      if chars[index] == '"' {
        quote_positions.push(index)
      }
    }
    if quote_positions.length() < 2 {
      continue
    }
    let start = quote_positions[0] + 1
    let end = quote_positions[1]
    let candidate = String::from_array(chars[start:end])
    if candidate != file_name {
      continue
    }
    let mut bracket_start = -1
    let mut bracket_end = -1
    for index in 0..<chars.length() {
      if chars[index] == '[' && bracket_start < 0 {
        bracket_start = index
      }
      if chars[index] == ']' {
        bracket_end = index
      }
    }
    if bracket_start < 0 || bracket_end <= bracket_start {
      continue
    }
    let tokens : Array[String] = []
    let mut token_chars : Array[Char] = []
    let mut inside = false
    for ch in chars[(bracket_start + 1):bracket_end] {
      if ch == '"' {
        if inside {
          tokens.push(String::from_array(token_chars))
          token_chars = []
        }
        inside = !inside
      } else if inside {
        token_chars.push(ch)
      }
    }
    if tokens.length() == 0 {
      continue
    }
    if tokens[0] == "not" {
      let mut has_native = false
      for token in tokens {
        if token == "native" {
          has_native = true
        }
      }
      return has_native
    }
    let mut has_native_or_any = false
    for token in tokens {
      if token == "native" || token == "any" {
        has_native_or_any = true
      }
    }
    return !has_native_or_any
  }
  false
}
