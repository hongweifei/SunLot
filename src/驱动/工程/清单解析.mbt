///|
/// 工程与包清单读取：解析 `sun.mod` 与 `src/sun.pkg`。

///|
/// `sun.pkg` 中的一条包导入声明。
pub(all) struct SunPkgImport {
  path : String
  package_alias : String
  members : Array[(String, String)]
  line : Int
}

///|
/// 工程上下文：清单路径、模块根、包名与包类型。
pub(all) struct ProjectConfig {
  /// 包清单路径；无清单的包为 None。
  package_file : String?
  /// 包类型；来自 `sun.pkg` 区块、`moon.pkg` 的 `pkgtype` 与目录默认值。
  package_type : PackageType?
  /// 包导入声明：`sun.pkg` 的 `[导入]` 与 `moon.pkg` 的 `import` 区块合并结果。
  imports : Array[SunPkgImport]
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
/// 解析 `moon.pkg` 的一条导入项：`"包路径" @别名`，可选 `*` 通配标记。
fn parse_moon_pkg_import_item(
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
  if index < chars.length() && chars[index] == '@' {
    index = index + 1
    let begin = index
    while index < chars.length() && is_alias_char(chars[index]) {
      index = index + 1
    }
    if index == begin {
      return Err("包别名为空。")
    }
    package_alias = String::from_array(chars[begin:index])
    index = skip_spaces(chars, index)
    // `@别名 *`：通配标记，与别名同等生效，不属于额外语义。
    if index < chars.length() && chars[index] == '*' {
      index = skip_spaces(chars, index + 1)
    }
  } else if index < chars.length() && chars[index] == '*' {
    index = skip_spaces(chars, index + 1)
  } else if index + 1 < chars.length() && chars[index] == 'a' &&
    chars[index + 1] == 's' {
    // `as @别名` 是 MoonBit 已移除的旧写法：直接拒绝，不做兼容。
    return Err("不接受旧写法 `as @别名`；请写成双引号包路径加 @别名。")
  } else {
    package_alias = @pub.path_last_segment(path)
  }
  if package_alias.length() == 0 {
    return Err("包导入缺少别名，请写成 `\"包路径\" @别名`。")
  }
  if index < chars.length() {
    return Err("包导入项存在多余内容。")
  }
  Ok({ path, package_alias, members: [], line })
}

///|
/// 判断字符是否可出现在包别名中。
pub fn is_alias_char(ch : Char) -> Bool {
  ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n' && ch != ',' &&
  ch != '}' && ch != '{' && ch != ')' && ch != '(' && ch != '"' &&
  ch != ']' && ch != '['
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
