///|
/// 源文本规范格式化：统一换行、解析统一语法树并调用语法树格式化器，输出规范源文本与差异。

///|
/// 校验格式化源文件扩展名。
fn ensure_format_source(file : String) -> Result[Unit, @pub.Diagnostic] {
  if @driver.is_source_file(file) {
    Ok(())
  } else {
    Err(
      @driver.config_error(
        "无法格式化「" + file + "」：仅支持扩展名为 .sun、.mbt 或 .moon 的源文件。",
      ),
    )
  }
}

///|
/// 解析源文本并输出规范格式文本。
fn format_source_via_entry(
  file : String,
  source : String,
) -> Result[String, @pub.Diagnostic] {
  try {
    let package_node = @entry.parse_source(file, source)
    Ok(@fmt.format_package(package_node, source))
  } catch {
    @pub.CompileError(diag) => Err(diag)
  }
}

///|
/// 按文件扩展名解析并通过统一语法树格式化器输出规范源文本。
pub fn format_source_text(
  file : String,
  source : String,
) -> Result[String, @pub.Diagnostic] {
  match ensure_format_source(file) {
    Err(diag) => Err(diag)
    Ok(_) => format_source_via_entry(file, source)
  }
}

///|
/// 规范格式差异项：按行记录原文与格式化结果。
struct FormatDiff {
  line : Int
  original : String
  formatted : String
}

///|
fn normalize_diff_newlines(text : String) -> String {
  let builder = StringBuilder()
  let chars = text.to_array()
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\r' {
      if index + 1 < chars.length() && chars[index + 1] == '\n' {
        index = index + 1
      }
      builder.write_char('\n')
    } else {
      builder.write_char(ch)
    }
    index = index + 1
  }
  builder.to_string()
}

///|
fn split_diff_lines(text : String) -> Array[String] {
  let normalized = normalize_diff_newlines(text)
  let chars = normalized.to_array()
  let lines : Array[String] = []
  let mut start = 0
  for index, ch in chars {
    if ch == '\n' {
      lines.push(String::from_array(chars[start:index]))
      start = index + 1
    }
  }
  lines.push(String::from_array(chars[start:chars.length()]))
  lines
}

///|
fn compute_format_diffs(
  original_text : String,
  formatted_text : String,
) -> Array[FormatDiff] {
  let original_lines = split_diff_lines(original_text)
  let formatted_lines = split_diff_lines(formatted_text)
  let diffs : Array[FormatDiff] = []
  let length = if original_lines.length() > formatted_lines.length() {
    original_lines.length()
  } else {
    formatted_lines.length()
  }
  for index in 0..<length {
    let original = if index < original_lines.length() {
      original_lines[index]
    } else {
      ""
    }
    let formatted = if index < formatted_lines.length() {
      formatted_lines[index]
    } else {
      ""
    }
    if original != formatted {
      diffs.push({
        line: index + 1,
        original: original,
        formatted: formatted,
      })
    }
  }
  diffs
}

///|
/// 将格式差异项渲染为中文差异文本。
fn render_format_diffs(
  file : String,
  diffs : Array[FormatDiff],
) -> String {
  let builder = StringBuilder()
  builder.write_string("文件「" + file + "」存在规范格式差异：\n")
  for diff in diffs {
    builder.write_string("第 " + diff.line.to_string() + " 行：\n")
    builder.write_string("- 原文：" + diff.original + "\n")
    builder.write_string("+ 规范：" + diff.formatted + "\n")
  }
  builder.to_string()
}

///|
/// 按前端格式差异检查入口检查文件格式；差异为空时返回空文本，存在差异时返回中文差异文本。
pub fn format_check_text(
  file : String,
  source : String,
) -> Result[String, @pub.Diagnostic] {
  match ensure_format_source(file) {
    Err(diag) => Err(diag)
    Ok(_) =>
      match format_source_via_entry(file, source) {
        Err(diag) => Err(diag)
        Ok(formatted) => {
          let diffs = compute_format_diffs(source, formatted)
          if diffs.length() == 0 {
            Ok("")
          } else {
            Ok(render_format_diffs(file, diffs))
          }
        }
      }
  }
}
