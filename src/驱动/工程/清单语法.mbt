///|
/// SunLot 清单区块 DSL：通用语法树、解析与按区块增删依赖的文本编辑。

///|
/// 清单条目值。
#derive(Eq, @debug.Debug)
pub(all) enum ManifestValue {
  StringValue(String)
  IntValue(Int)
  BoolValue(Bool)
  StringArrayValue(Array[String])
}

///|
/// 清单条目：键、值、行号与列号。
pub(all) struct ManifestEntry {
  key : String
  value : ManifestValue
  line : Int
  column : Int
}

///|
/// 清单区块：区块名、可选嵌套名称与条目。
pub(all) struct ManifestSection {
  name : String
  suffix : String?
  entries : Array[ManifestEntry]
  line : Int
}

///|
/// 解析后的清单文档。
pub(all) struct ManifestDocument {
  file : String
  sections : Array[ManifestSection]
}

///|
/// 清单解析错误。
pub(all) struct ManifestError {
  line : Int
  column : Int
  code : String
  message : String
}

///|
fn manifest_error(line : Int, column : Int, message : String) -> ManifestError {
  { line, column, code: "SJ1000", message }
}

///|
fn leading_spaces(line : String) -> Int {
  let chars = line.to_array()
  let mut count = 0
  while count < chars.length() && (chars[count] == ' ' || chars[count] == '\t') {
    count = count + 1
  }
  count
}

///|
fn trimmed_line(line : String) -> String {
  line.trim().to_owned()
}

///|
fn read_quoted(
  chars : Array[Char],
  start : Int,
) -> Result[(String, Int), ManifestError] {
  if start >= chars.length() || chars[start] != '"' {
    return Err(manifest_error(1, start + 1, "此处应为双引号字符串。"))
  }
  let builder = StringBuilder()
  let mut index = start + 1
  while index < chars.length() {
    let ch = chars[index]
    if ch == '"' {
      return Ok((builder.to_string(), index + 1))
    }
    if ch == '\\' {
      if index + 1 >= chars.length() {
        return Err(manifest_error(1, index + 1, "字符串转义不完整。"))
      }
      let escape = chars[index + 1]
      match escape {
        'n' => builder.write_char('\n')
        'r' => builder.write_char('\r')
        't' => builder.write_char('\t')
        '"' => builder.write_char('"')
        '\\' => builder.write_char('\\')
        _ => return Err(manifest_error(1, index + 1, "不支持的字符串转义。"))
      }
      index = index + 2
      continue
    }
    builder.write_char(ch)
    index = index + 1
  }
  Err(manifest_error(1, start + 1, "字符串缺少结束双引号。"))
}

///|
fn parse_value(
  chars : Array[Char],
  start : Int,
) -> Result[(ManifestValue, Int), ManifestError] {
  let mut index = start
  while index < chars.length() && (chars[index] == ' ' || chars[index] == '\t') {
    index = index + 1
  }
  if index >= chars.length() {
    return Err(manifest_error(1, index + 1, "缺少清单值。"))
  }
  if chars[index] == '"' {
    let (text, next) = match read_quoted(chars, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    return Ok((StringValue(text), next))
  }
  if chars[index] == '[' {
    let values : Array[String] = []
    let mut cursor = index + 1
    while true {
      while cursor < chars.length() && (chars[cursor] == ' ' || chars[cursor] == '\t') {
        cursor = cursor + 1
      }
      if cursor >= chars.length() {
        return Err(manifest_error(1, index + 1, "字符串数组缺少结束方括号。"))
      }
      if chars[cursor] == ']' {
        cursor = cursor + 1
        break
      }
      if chars[cursor] != '"' {
        return Err(manifest_error(1, cursor + 1, "字符串数组元素应使用双引号。"))
      }
      let (value, next) = match read_quoted(chars, cursor) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      values.push(value)
      cursor = next
      while cursor < chars.length() && (chars[cursor] == ' ' || chars[cursor] == '\t') {
        cursor = cursor + 1
      }
      if cursor < chars.length() && chars[cursor] == ',' {
        cursor = cursor + 1
        continue
      }
      if cursor < chars.length() && chars[cursor] == ']' {
        cursor = cursor + 1
        break
      }
      return Err(manifest_error(1, cursor + 1, "字符串数组缺少逗号或结束方括号。"))
    }
    return Ok((StringArrayValue(values), cursor))
  }
  let token_chars : Array[Char] = []
  while index < chars.length() && chars[index] != ' ' && chars[index] != '\t' {
    token_chars.push(chars[index])
    index = index + 1
  }
  let token = String::from_array(token_chars)
  if token == "真" {
    return Ok((BoolValue(true), index))
  }
  if token == "假" {
    return Ok((BoolValue(false), index))
  }
  let mut is_int = token.length() > 0
  for pos, ch in token.to_array() {
    if !((ch >= '0' && ch <= '9') || (ch == '-' && pos == 0)) {
      is_int = false
    }
  }
  if is_int {
    let mut value : Int64 = 0L
    let mut negative = false
    for pos, ch in token.to_array() {
      if ch == '-' && pos == 0 {
        negative = true
      } else {
        value = value * 10L + (ch.to_int() - '0'.to_int()).to_int64()
      }
    }
    let signed = if negative { 0L - value } else { value }
    return Ok((IntValue(signed.to_int()), index))
  }
  Err(manifest_error(1, start + 1, "清单值应为字符串、整数、布尔或字符串数组。"))
}

///|
/// 解析清单文本为区块文档。
pub fn parse_manifest_text(
  file : String,
  text : String,
) -> Result[ManifestDocument, ManifestError] {
  let sections : Array[ManifestSection] = []
  let lines = @pub.text_split_char(@pub.normalize_newlines(text), '\n')
  let mut current : ManifestSection? = None
  for line_index, raw in lines {
    let line_number = line_index + 1
    let trimmed = trimmed_line(raw)
    if trimmed.length() == 0 || trimmed.to_array()[0] == '#' {
      continue
    }
    if trimmed.to_array()[0] == '[' {
      if trimmed.to_array()[trimmed.length() - 1] != ']' {
        return Err(manifest_error(line_number, leading_spaces(raw) + 1, "区块标题缺少结束方括号。"))
      }
      let chars = trimmed.to_array()
      let header = String::from_array(chars[1:chars.length() - 1]).trim().to_owned()
      if header.length() == 0 {
        return Err(manifest_error(line_number, leading_spaces(raw) + 1, "区块名称不能为空。"))
      }
      let dot = header.find(".")
      let (name, suffix) = match dot {
        Some(index) => {
          let head = String::from_array(header.to_array()[0:index.to_int()])
          let tail = String::from_array(
            header.to_array()[index.to_int() + 1:header.to_array().length()],
          )
          if head.length() == 0 || tail.length() == 0 {
            return Err(manifest_error(line_number, leading_spaces(raw) + 1, "嵌套区块名称不完整。"))
          }
          (head, Some(tail))
        }
        None => (header, None)
      }
      if name == "导入" || name == "模块" || name == "包" || name == "工作区" {
        if suffix is Some(_) {
          return Err(manifest_error(line_number, leading_spaces(raw) + 1, "该区块不允许嵌套名称。"))
        }
      } else if name != "依赖" && name != "配置" {
        return Err(manifest_error(line_number, leading_spaces(raw) + 1, "未知区块「" + name + "」。"))
      }
      let section : ManifestSection = { name, suffix, entries: [], line: line_number }
      sections.push(section)
      current = Some(section)
      continue
    }
    let section = match current {
      Some(value) => value
      None => return Err(manifest_error(line_number, leading_spaces(raw) + 1, "条目必须位于区块内。"))
    }
    let absolute = line_index
    let content_start = leading_spaces(raw)
    let chars = raw.to_array()
    let mut cursor = content_start
    let mut key = ""
    if cursor < chars.length() && chars[cursor] == '"' {
      let (text, next) = match read_quoted(chars, cursor) {
        Ok(value) => value
        Err(error) => return Err({ ..error, line: line_number })
      }
      key = text
      cursor = next
    } else {
      let mut equal_at = -1
      while cursor < chars.length() {
        if chars[cursor] == '=' {
          equal_at = cursor
          break
        }
        cursor = cursor + 1
      }
      if section.name == "导入" && equal_at < 0 {
        key = trimmed_line(raw)
        if key.length() == 0 {
          return Err(manifest_error(line_number, content_start + 1, "导入路径不能为空。"))
        }
        let entries = section.entries
        entries.push({ key, value: StringValue(""), line: line_number, column: content_start + 1 })
        continue
      }
      if equal_at < 0 {
        return Err(manifest_error(line_number, content_start + 1, "条目缺少等号。"))
      }
      key = String::from_array(chars[content_start:equal_at]).trim().to_owned()
      cursor = equal_at
    }
    if key.length() == 0 {
      return Err(manifest_error(line_number, content_start + 1, "条目键不能为空。"))
    }
    while cursor < chars.length() && (chars[cursor] == ' ' || chars[cursor] == '\t') {
      cursor = cursor + 1
    }
    if cursor < chars.length() && chars[cursor] == '=' {
      cursor = cursor + 1
    } else if section.name == "导入" {
      let entries = section.entries
      entries.push({ key, value: StringValue(""), line: line_number, column: content_start + 1 })
      continue
    } else {
      return Err(manifest_error(line_number, content_start + 1, "条目缺少等号。"))
    }
    while cursor < chars.length() && (chars[cursor] == ' ' || chars[cursor] == '\t') {
      cursor = cursor + 1
    }
    let (value, next) = match parse_value(chars, cursor) {
      Ok(value) => value
      Err(error) => return Err({ ..error, line: line_number, column: content_start + error.column })
    }
    let mut tail = next
    while tail < chars.length() && (chars[tail] == ' ' || chars[tail] == '\t') {
      tail = tail + 1
    }
    if tail < chars.length() && chars[tail] != '#' {
      return Err(manifest_error(line_number, tail + 1, "清单值后存在多余内容。"))
    }
    section.entries.push({ key, value, line: line_number, column: content_start + 1 })
  }
  Ok({ file, sections })
}

///|
/// 查找指定名称的第一个区块。
pub fn find_section(
  document : ManifestDocument,
  name : String,
  suffix : String?,
) -> ManifestSection? {
  for section in document.sections {
    if section.name == name {
      match (section.suffix, suffix) {
        (Some(left), Some(right)) => if left == right { return Some(section) }
        (None, None) => return Some(section)
        _ => ()
      }
    }
  }
  None
}

///|
/// 查找指定名称与嵌套名的全部区块。
pub fn find_sections_named(
  document : ManifestDocument,
  name : String,
) -> Array[ManifestSection] {
  let result : Array[ManifestSection] = []
  for section in document.sections {
    if section.name == name {
      result.push(section)
    }
  }
  result
}

///|
/// 查找区块条目。
pub fn find_entry(section : ManifestSection, key : String) -> ManifestEntry? {
  for entry in section.entries {
    if entry.key == key {
      return Some(entry)
    }
  }
  None
}

///|
/// 在清单文本中写入或更新 `[依赖.<名称>]` 区块，保留其他区块、注释和顺序。
pub fn upsert_dependency_block(
  text : String,
  dependency_name : String,
  path : String,
) -> String {
  let lines = @pub.text_split_char(@pub.normalize_newlines(text), '\n')
  let output : Array[String] = []
  let header = "[依赖." + dependency_name + "]"
  let mut start = -1
  for index, line in lines {
    if trimmed_line(line) == header {
      start = index
      break
    }
  }
  if start >= 0 {
    let mut end = lines.length()
    for index in (start + 1)..<lines.length() {
      let trimmed = trimmed_line(lines[index])
      if trimmed.length() > 0 && trimmed.to_array()[0] == '[' {
        end = index
        break
      }
    }
    let mut replaced = false
    for index, line in lines {
      if index > start && index < end {
        let trimmed = trimmed_line(line)
        if trimmed.starts_with("路径") &&
          (trimmed.length() == 2 || trimmed.to_array()[2] == ' ' ||
          trimmed.to_array()[2] == '=') {
          output.push("路径 = " + @pub.json_quote(path))
          replaced = true
          continue
        }
      }
      output.push(line)
    }
    if !replaced {
      let before = output.length()
      let insert_at = start + 1
      let rebuilt : Array[String] = []
      for index, line in output {
        if index == insert_at {
          rebuilt.push("路径 = " + @pub.json_quote(path))
        }
        rebuilt.push(line)
      }
      ignore(before)
      return join_manifest_lines(rebuilt)
    }
    return join_manifest_lines(output)
  }
  let body = text.trim_end(chars="\n").to_owned()
  let prefix = if body.length() == 0 { "" } else { body + "\n\n" }
  prefix + header + "\n路径 = " + @pub.json_quote(path) + "\n"
}

///|
/// 从清单文本中移除以指定名称命名的依赖区块。
pub fn remove_dependency_block(text : String, dependency_name : String) -> String {
  let lines = @pub.text_split_char(@pub.normalize_newlines(text), '\n')
  let output : Array[String] = []
  let header = "[依赖." + dependency_name + "]"
  let mut skip = false
  for line in lines {
    let trimmed = trimmed_line(line)
    if trimmed == header {
      skip = true
      continue
    }
    if skip {
      if trimmed.length() > 0 && trimmed.to_array()[0] == '[' {
        skip = false
      } else {
        continue
      }
    }
    output.push(line)
  }
  join_manifest_lines(output)
}

///|
/// 将行数组拼回以换行结尾的清单文本。
fn join_manifest_lines(lines : Array[String]) -> String {
  let builder = StringBuilder()
  let mut trailing_blank = 0
  for line in lines {
    builder.write_string(line)
    builder.write_char('\n')
    if line.trim().to_owned().length() == 0 {
      trailing_blank = trailing_blank + 1
    } else {
      trailing_blank = 0
    }
  }
  let text = builder.to_string()
  // 保留一个结尾换行，去掉多余空行。
  let trimmed = text.trim_end(chars="\n").to_owned()
  if trimmed.length() == 0 {
    ""
  } else {
    trimmed + "\n"
  }
}
