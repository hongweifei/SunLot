///|
/// 工程与包清单读取：解析 `sun.mod`、`src/sun.pkg`，注入包导入声明，
/// 并按包路径解析 `moonbitlang/core/env` 等生态包目录的接口摘要。

///|
/// 构造合成源位置元信息（用于接口摘要与清单辅助节点）。
pub fn summary_meta(file : String, line : Int) -> @ast.NodeMeta {
  let safe_line = if line < 1 { 1 } else { line }
  @ast.meta(
    file,
    @ast.SourceLang::SunLot,
    safe_line,
    1,
    safe_line,
    1,
  )
}

///|
/// `sun.pkg` 中的一条包导入声明。
pub(all) struct SunPkgImport {
  path : String
  package_alias : String
  members : Array[(String, String)]
  line : Int
}

///|
/// 解析后的 `sun.pkg` 内容。
pub(all) struct SunPkgData {
  imports : Array[SunPkgImport]
  package_type : PackageType?
  backend : String?
}

///|
/// 工程上下文：清单路径、模块根、包名与包类型。
pub(all) struct ProjectConfig {
  project_root : String?
  package_file : String?
  package_name : String?
  package_type : PackageType?
  backend : String?
  imports : Array[SunPkgImport]
}

///|
/// 构造空工程上下文。
pub fn empty_project_config() -> ProjectConfig {
  {
    project_root: None,
    package_file: None,
    package_name: None,
    package_type: None,
    backend: None,
    imports: [],
  }
}

///|
/// 去除清单文本中的行注释，保留字符串内容与行结构。
pub fn strip_manifest_comments(text : String) -> String {
  let normalized = @pub.normalize_newlines(text)
  let builder = StringBuilder()
  for line in @pub.text_split_char(normalized, '\n') {
    let chars = line.to_array()
    let mut in_string = false
    let mut index = 0
    while index < chars.length() {
      let ch = chars[index]
      if ch == '"' {
        in_string = !in_string
        builder.write_char(ch)
        index = index + 1
        continue
      }
      if !in_string && ch == '/' && index + 1 < chars.length() &&
        chars[index + 1] == '/' {
        break
      }
      builder.write_char(ch)
      index = index + 1
    }
    builder.write_char('\n')
  }
  builder.to_string()
}

///|
/// 判断字符是否可出现在包别名中。
pub fn is_alias_char(ch : Char) -> Bool {
  ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n' && ch != ',' &&
  ch != '}' && ch != '{' && ch != ')' && ch != '(' && ch != '"' &&
  ch != ']' && ch != '['
}

///|
/// 判断字符是否为 ASCII 标识符组成字符。
fn is_ascii_word_char(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
  (ch >= '0' && ch <= '9') || ch == '_'
}

///|
/// 按顶层分隔符切分文本，忽略括号与字符串内部的分隔符。
pub fn split_top_level(text : String, separator : Char) -> Array[String] {
  let chars = text.to_array()
  let parts : Array[String] = []
  let mut start = 0
  let mut depth = 0
  let mut in_string = false
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '"' {
      in_string = !in_string
    } else if !in_string {
      if ch == '{' || ch == '[' || ch == '(' {
        depth = depth + 1
      } else if ch == '}' || ch == ']' || ch == ')' {
        if depth > 0 {
          depth = depth - 1
        }
      } else if ch == separator && depth == 0 {
        parts.push(String::from_array(chars[start:index]))
        start = index + 1
      }
    }
    index = index + 1
  }
  parts.push(String::from_array(chars[start:chars.length()]))
  parts
}

///|
/// 读取带双引号的字符串，返回 (字符串值, 下一个下标)。
fn read_quoted_string(
  chars : Array[Char],
  start : Int,
) -> Result[(String, Int), String] {
  if start >= chars.length() || chars[start] != '"' {
    return Err("此处应为带双引号的文本。")
  }
  let buffer = StringBuilder()
  let mut index = start + 1
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\\' && index + 1 < chars.length() {
      buffer.write_char(chars[index + 1])
      index = index + 2
      continue
    }
    if ch == '"' {
      return Ok((buffer.to_string(), index + 1))
    }
    buffer.write_char(ch)
    index = index + 1
  }
  Err("字符串缺少结束双引号。")
}

///|
/// 跳过空白字符。
pub fn skip_spaces(chars : Array[Char], start : Int) -> Int {
  let mut index = start
  while index < chars.length() &&
    (chars[index] == ' ' || chars[index] == '\t' || chars[index] == '\r' ||
    chars[index] == '\n') {
    index = index + 1
  }
  index
}

///|
/// 跳过空白后读取 `@别名`。
fn read_at_alias(chars : Array[Char], start : Int) -> Result[(String, Int), String] {
  let mut index = skip_spaces(chars, start)
  if index < chars.length() && chars[index] == '@' {
    index = index + 1
  } else {
    return Err("缺少包别名（应以 @ 开头）。")
  }
  let begin = index
  while index < chars.length() && is_alias_char(chars[index]) {
    index = index + 1
  }
  if index == begin {
    return Err("包别名为空。")
  }
  Ok((String::from_array(chars[begin:index]), index))
}

///|
/// 解析成员别名块：`"目标成员" @本地别名`。
fn parse_member_aliases(
  block_text : String,
) -> Result[Array[(String, String)], String] {
  let members : Array[(String, String)] = []
  for item in split_top_level(block_text, ',') {
    let trimmed = item.trim().to_owned()
    if trimmed.length() == 0 {
      continue
    }
    let chars = trimmed.to_array()
    let (target, next) = match read_quoted_string(chars, 0) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let mut index = skip_spaces(chars, next)
    if index + 1 < chars.length() && chars[index] == 'a' &&
      chars[index + 1] == 's' {
      index = skip_spaces(chars, index + 2)
    }
    match read_at_alias(chars, index) {
      Ok((local_alias, _)) => members.push((local_alias, target))
      Err(message) => return Err(message)
    }
  }
  Ok(members)
}

///|
/// 解析单条包导入项：`"包路径" @别名` 与可选成员别名块。
fn parse_import_item(
  item_text : String,
  line : Int,
) -> Result[SunPkgImport, String] {
  let chars = item_text.to_array()
  let start = skip_spaces(chars, 0)
  let (path, next) = match read_quoted_string(chars, start) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if path.length() == 0 {
    return Err("包导入缺少包路径。")
  }
  let mut index = skip_spaces(chars, next)
  let mut package_alias = ""
  let mut after_alias = index
  if index < chars.length() && chars[index] == '@' {
    match read_at_alias(chars, index) {
      Ok((parsed, next_index)) => {
        package_alias = parsed
        after_alias = next_index
      }
      Err(message) => return Err(message)
    }
  } else if index + 1 < chars.length() && chars[index] == 'a' &&
    chars[index + 1] == 's' {
    let after_as = skip_spaces(chars, index + 2)
    match read_at_alias(chars, after_as) {
      Ok((parsed, next_index)) => {
        package_alias = parsed
        after_alias = next_index
      }
      Err(message) => return Err(message)
    }
  } else {
    package_alias = @pub.path_last_segment(path)
  }
  if package_alias.length() == 0 {
    return Err("包导入缺少别名，请写成 `\"包路径\" @别名`。")
  }
  let mut members : Array[(String, String)] = []
  index = skip_spaces(chars, after_alias)
  if index < chars.length() && (chars[index] == '{' || chars[index] == '(') {
    let opener = chars[index]
    let closer = if opener == '{' { '}' } else { ')' }
    let mut depth = 1
    let begin = index + 1
    index = index + 1
    let mut in_string = false
    while index < chars.length() && depth > 0 {
      let ch = chars[index]
      if ch == '"' {
        in_string = !in_string
      } else if !in_string {
        if ch == opener {
          depth = depth + 1
        } else if ch == closer {
          depth = depth - 1
        }
      }
      index = index + 1
    }
    if depth != 0 {
      return Err("成员别名块缺少结束括号。")
    }
    let block_text = String::from_array(chars[begin:index - 1])
    match parse_member_aliases(block_text) {
      Ok(parsed) => members = parsed
      Err(message) => return Err(message)
    }
    index = skip_spaces(chars, index)
  }
  if index < chars.length() {
    return Err("包导入项存在多余内容。")
  }
  Ok({ path, package_alias, members, line })
}

///|
/// 按行号计算字符位置所在行。
fn line_at_offset(text : String, offset : Int) -> Int {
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
/// 解析 `sun.pkg` 文本：包导入（路径、别名、成员别名）与包类型。
pub fn parse_sun_pkg_text(text : String) -> Result[SunPkgData, String] {
  let cleaned = strip_manifest_comments(text)
  let chars = cleaned.to_array()
  let imports : Array[SunPkgImport] = []
  let mut package_type : PackageType? = None
  let mut backend_name : String? = None
  let mut index = 0
  while index < chars.length() {
    // 跳过字符串。
    if chars[index] == '"' {
      match read_quoted_string(chars, index) {
        Ok((_, next)) => {
          index = next
          continue
        }
        Err(message) => return Err(message)
      }
    }
    // 识别 import 关键字。
    if index + 6 <= chars.length() &&
      String::from_array(chars[index:index + 6]) == "import" &&
      (index == 0 || !is_alias_char(chars[index - 1])) &&
      (index + 6 == chars.length() || !is_alias_char(chars[index + 6])) {
      let mut cursor = skip_spaces(chars, index + 6)
      if cursor >= chars.length() || chars[cursor] != '{' {
        return Err("`import` 后应为 `{` 引入块。")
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
        return Err("`import` 引入块缺少结束花括号。")
      }
      let block_text = String::from_array(chars[block_start:cursor - 1])
      let block_line = line_at_offset(cleaned, index)
      for item_text in split_top_level(block_text, ',') {
        let trimmed = item_text.trim().to_owned()
        if trimmed.length() == 0 {
          continue
        }
        match parse_import_item(trimmed, block_line) {
          Ok(item) => imports.push(item)
          Err(message) => return Err(message)
        }
      }
      index = cursor
      continue
    }
    // 识别顶层 backend = "..." 配置。
    if index + 7 <= chars.length() &&
      String::from_array(chars[index:index + 7]) == "backend" &&
      (index == 0 || !is_ascii_word_char(chars[index - 1])) &&
      (index + 7 == chars.length() || !is_ascii_word_char(chars[index + 7])) {
      let mut cursor = skip_spaces(chars, index + 7)
      if cursor >= chars.length() || chars[cursor] != '=' {
        return Err("`backend` 配置应为 `backend = \"原生\"`。")
      }
      cursor = skip_spaces(chars, cursor + 1)
      let value = match read_quoted_string(chars, cursor) {
        Ok((text, next)) => {
          cursor = next
          text
        }
        Err(message) => return Err("`backend` 配置取值无效：" + message)
      }
      if value != @pub.canonical_backend_name() {
        return Err(
          "无法识别的后端「" + value + "」：可用后端为「原生」。",
        )
      }
      cursor = skip_spaces(chars, cursor)
      if cursor < chars.length() && chars[cursor] != '\n' {
        return Err("`backend` 配置行存在多余内容。")
      }
      backend_name = Some(value)
      index = cursor
      continue
    }
    // 识别 pkgtype(kind: "...")。
    if index + 7 <= chars.length() &&
      String::from_array(chars[index:index + 7]) == "pkgtype" &&
      (index == 0 || !is_alias_char(chars[index - 1])) {
      let mut cursor = skip_spaces(chars, index + 7)
      if cursor < chars.length() && chars[cursor] == '(' {
        let mut depth = 1
        let begin = cursor + 1
        cursor = begin
        let mut in_string = false
        while cursor < chars.length() && depth > 0 {
          let ch = chars[cursor]
          if ch == '"' {
            in_string = !in_string
          } else if !in_string {
            if ch == '(' {
              depth = depth + 1
            } else if ch == ')' {
              depth = depth - 1
            }
          }
          cursor = cursor + 1
        }
        if depth != 0 {
          return Err("`pkgtype` 缺少结束右括号。")
        }
        let content = String::from_array(chars[begin:cursor - 1])
        let content_chars = content.to_array()
        let mut pos = 0
        while pos < content_chars.length() {
          if pos + 4 <= content_chars.length() &&
            String::from_array(content_chars[pos:pos + 4]) == "kind" {
            let mut colon = skip_spaces(content_chars, pos + 4)
            if colon < content_chars.length() && content_chars[colon] == ':' {
              colon = skip_spaces(content_chars, colon + 1)
              match read_quoted_string(content_chars, colon) {
                Ok((value, _)) =>
                  match parse_package_type(value) {
                    Some(parsed) => package_type = Some(parsed)
                    None =>
                      return Err(
                        "无法识别的包类型「" + value + "」：应为 library、executable 或 foreign_library。",
                      )
                  }
                Err(message) => return Err(message)
              }
            }
            break
          }
          pos = pos + 1
        }
      }
      index = cursor
      continue
    }
    index = index + 1
  }
  Ok({ imports, package_type, backend: backend_name })
}
