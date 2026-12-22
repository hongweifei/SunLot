///|
/// 双前端统一入口：按源文件扩展名分派 SunLot 中文前端与 MoonBit 前端，
/// 汇总为统一包语法树并返回诊断列表。

///|
pub(all) struct SourceFileInput {
  file : String
  source : String
}

///|
pub(all) struct ParsedSource {
  file : String
  lang : @ast.SourceLang
  package : @ast.PackageNode
}

///|
pub(all) struct ParseConfig {
  max_diagnostics_per_file : Int
  continue_on_error : Bool
}

///|
pub fn default_parse_config() -> ParseConfig {
  { max_diagnostics_per_file: 200, continue_on_error: true }
}

///|
pub(all) struct ParseOutput {
  package : @ast.PackageNode
  diagnostics : Array[@pub.Diagnostic]
  files : Array[ParsedSource]
  success : Bool
}

///|
fn path_has_suffix(path : String, suffix : String) -> Bool {
  let path_chars = path.to_array()
  let suffix_chars = suffix.to_array()
  if suffix_chars.length() > path_chars.length() {
    return false
  }
  let offset = path_chars.length() - suffix_chars.length()
  let mut index = 0
  while index < suffix_chars.length() {
    if path_chars[offset + index] != suffix_chars[index] {
      return false
    }
    index = index + 1
  }
  true
}

///|
/// 按路径扩展名判定源语言；未知扩展名返回 None。
pub fn source_lang_of(file : String) -> @ast.SourceLang? {
  if path_has_suffix(file, ".sun") {
    Some(@ast.SourceLang::SunLot)
  } else if path_has_suffix(file, ".mbt") {
    Some(@ast.SourceLang::MoonBit)
  } else {
    None
  }
}

///|
fn unsupported_extension_diagnostic(
  file : String,
  source : String,
) -> @pub.Diagnostic {
  @pub.diagnostic(
    file,
    source,
    @pub.position(1, 1),
    @pub.SL_UNSUPPORTED_SYNTAX,
    "无法识别源文件「\{file}」的扩展名：应为「.sun」或「.mbt」。",
  )
}

///|
/// 解析单个源文件，返回统一语法树包节点；失败时抛出统一诊断错误。
pub fn parse_source(
  file : String,
  source : String,
) -> @ast.PackageNode raise @pub.CompileError {
  if path_has_suffix(file, ".sun") {
    @parse.parse_program(file, source)
  } else if path_has_suffix(file, ".mbt") {
    @mbt.parse_mbt(file, source)
  } else {
    raise @pub.CompileError(unsupported_extension_diagnostic(file, source))
  }
}

///|
fn package_meta_placeholder(package_name : String) -> @ast.NodeMeta {
  {
    file: package_name,
    lang: @ast.SourceLang::SunLot,
    span: @pub.span(1, 1, 1, 1),
  }
}

///|
/// 包级统一解析入口：按清单顺序解析源文件，汇总统一语法树并收集诊断。
/// 词法或语法错误通过诊断列表返回，调用方接收诊断值。
pub fn parse_package(
  package_name : String,
  files : Array[SourceFileInput],
  config : ParseConfig,
) -> ParseOutput {
  let diagnostics : Array[@pub.Diagnostic] = []
  let parsed_files : Array[ParsedSource] = []
  let items : Array[@ast.TopItem] = []
  let mut first_meta : @ast.NodeMeta? = None
  if files.length() == 0 {
    let file_label = if package_name.length() > 0 {
      package_name
    } else {
      "<源包>"
    }
    diagnostics.push(
      @pub.diagnostic(
        file_label,
        "",
        @pub.position(1, 1),
        @pub.SL_SYNTAX,
        "源包「\{package_name}」不包含任何源文件：请提供至少一个「.sun」或「.mbt」文件。",
      ),
    )
  }
  let mut running = true
  for input in files {
    if !running {
      continue
    }
    let lang = match source_lang_of(input.file) {
      Some(value) => value
      None => {
        diagnostics.push(unsupported_extension_diagnostic(input.file, input.source))
        if !config.continue_on_error {
          running = false
        }
        continue
      }
    }
    let result : Result[@ast.PackageNode, @pub.Diagnostic] = try {
      Ok(parse_source(input.file, input.source))
    } catch {
      @pub.CompileError(diag) => Err(diag)
    }
    match result {
      Ok(node) => {
        if first_meta is None {
          first_meta = Some(node.meta)
        }
        for item in node.items {
          items.push(item)
        }
        parsed_files.push({
          file: input.file,
          lang: lang,
          package: node,
        })
      }
      Err(diag) => {
        let limit = config.max_diagnostics_per_file
        let mut file_diag_count = 0
        for existing in diagnostics {
          if existing.file == input.file {
            file_diag_count = file_diag_count + 1
          }
        }
        if limit == 0 || file_diag_count < limit {
          diagnostics.push(diag)
        } else if file_diag_count == limit {
          diagnostics.push(
            @pub.diagnostic_full(
              input.file,
              @pub.span(1, 1, 1, 1),
              @pub.Severity::Warning,
              @pub.Stage::Syntax,
              @pub.SL_SYNTAX,
              "文件「\{input.file}」的诊断数量达到上限 \{limit} 条，其余诊断已省略。",
              "",
              [],
            ),
          )
        }
        if !config.continue_on_error {
          running = false
        }
      }
    }
  }
  let meta = match first_meta {
    Some(value) => value
    None => package_meta_placeholder(package_name)
  }
  let package_node : @ast.PackageNode = {
    name: Some(package_name),
    items: items,
    meta: meta,
  }
  let mut has_error = false
  for diag in diagnostics {
    if diag.severity == @pub.Severity::Error {
      has_error = true
    }
  }
  {
    package: package_node,
    diagnostics: diagnostics,
    files: parsed_files,
    success: !has_error,
  }
}

///|
/// 规范格式差异项：按行记录原文与格式化结果。
pub(all) struct FormatDiff {
  line : Int
  original : String
  formatted : String
}

///|
/// 以统一语法树生成规范 `.sun` 文本；MoonBit 语法面保留原始排版与必要空格。
pub fn format_package(
  package_node : @ast.PackageNode,
  original_text : String,
) -> String {
  @fmt.format_package(package_node, original_text)
}

///|
/// 解析单个源文件并返回规范格式化文本。
pub fn format_source(
  file : String,
  source : String,
) -> String raise @pub.CompileError {
  let package_node = parse_source(file, source)
  @fmt.format_package(package_node, source)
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
/// 检查单个 SunLot 源文本与规范格式的差异。
pub fn check_format_diff(
  original_text : String,
) -> Array[FormatDiff] raise @pub.CompileError {
  check_format_diff_for_file("输入.sun", original_text)
}

///|
/// 按文件扩展名解析并检查源文本与规范格式的差异。
pub fn check_format_diff_for_file(
  file : String,
  original_text : String,
) -> Array[FormatDiff] raise @pub.CompileError {
  let formatted = format_source(file, original_text)
  compute_format_diffs(original_text, formatted)
}
