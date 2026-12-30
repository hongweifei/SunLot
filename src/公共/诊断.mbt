///|
/// 源位置：行号与列号均从 1 开始，列按 Unicode 标量计数。
#derive(Debug, Eq)
pub(all) struct SourcePos {
  line : Int
  column : Int
}

///|
/// 源位置区段：起点包含，终点落在区段之外。
#derive(Debug, Eq)
pub(all) struct Span {
  start : SourcePos
  end : SourcePos
}

///|
/// 诊断严重程度。
#derive(Debug, Eq)
pub(all) enum Severity {
  Error
  Warning
  Hint
}

///|
/// 诊断所属阶段。
#derive(Debug, Eq)
pub(all) enum Stage {
  Lexical
  Syntax
  Name
  Type
  Module
  Io
  Internal
  Runtime
}

///|
/// 诊断附注：关联声明、候选或修改建议的源位置与中文说明。
#derive(Debug, Eq)
pub(all) struct DiagnosticNote {
  file : String
  span : Span
  message : String
}

///|
/// 前端与全编译器共享的诊断信息。
#derive(Debug, Eq)
pub(all) struct Diagnostic {
  file : String
  pos : SourcePos
  end_pos : SourcePos
  code : String
  message : String
  source_line : String
  severity : Severity
  stage : Stage
  notes : Array[DiagnosticNote]
}

///|
/// 前端统一错误类型，携带一条结构化诊断信息。
#derive(Debug)
pub(all) suberror CompileError {
  CompileError(Diagnostic)
}

///|
/// 词法错误码：位于 SL1000 至 SL1999 分区。
pub const SL_UNCLOSED_LITERAL : String = "SL1001"

///|
/// 转义序列错误码。
pub const SL_INVALID_ESCAPE : String = "SL1002"

///|
/// 非法字符错误码。
pub const SL_INVALID_CHARACTER : String = "SL1003"

///|
/// 数字字面量错误码。
pub const SL_INVALID_NUMBER : String = "SL1004"

///|
/// 语法结构错误码：位于 SL2000 至 SL2999 分区。
pub const SL_SYNTAX : String = "SL2001"

///|
/// 当前语法面映射范围之外构造的错误码。
pub const SL_UNSUPPORTED_SYNTAX : String = "SL2002"

///|
/// 诊断码表中的一项。
#derive(Debug, Eq)
pub(all) struct DiagnosticCodeInfo {
  code : String
  stage : Stage
  summary : String
}

///|
/// 前端错误码表，覆盖词法与语法分区。
pub fn diagnostic_code_table() -> Array[DiagnosticCodeInfo] {
  [
    {
      code: SL_UNCLOSED_LITERAL,
      stage: Stage::Lexical,
      summary: "字符串或字符字面量未闭合，或字符串字面量跨行。",
    },
    {
      code: SL_INVALID_ESCAPE,
      stage: Stage::Lexical,
      summary: "转义序列不完整或包含无法识别的转义字符。",
    },
    {
      code: SL_INVALID_CHARACTER,
      stage: Stage::Lexical,
      summary: "源文件包含当前词法规则不接受的字符。",
    },
    {
      code: SL_INVALID_NUMBER,
      stage: Stage::Lexical,
      summary: "数字字面量书写不规范或超出目标整数范围。",
    },
    {
      code: SL_SYNTAX,
      stage: Stage::Syntax,
      summary: "语法结构错误：缺少标点、名称、类型或完整语句结构。",
    },
    {
      code: SL_UNSUPPORTED_SYNTAX,
      stage: Stage::Syntax,
      summary: "当前版本尚未映射该语法面构造。",
    },
  ]
}

///|
pub fn position(line : Int, column : Int) -> SourcePos {
  { line: line, column: column }
}

///|
pub fn span(
  start_line : Int,
  start_column : Int,
  end_line : Int,
  end_column : Int,
) -> Span {
  {
    start: { line: start_line, column: start_column },
    end: { line: end_line, column: end_column },
  }
}

///|
/// 按字符序列计算每行首个标量的下标。
fn source_line_starts_of(chars : Array[Char]) -> Array[Int] {
  let starts : Array[Int] = [0]
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\n' {
      starts.push(index + 1)
    } else if ch == '\r' {
      if index + 1 < chars.length() && chars[index + 1] == '\n' {
        index = index + 1
      }
      starts.push(index + 1)
    }
    index = index + 1
  }
  starts
}

///|
/// 返回源文本每行首个标量在字符序列中的下标，第 0 项对应第 1 行。
/// 行分隔符按 `\n`、`\r\n` 与单独的 `\r` 处理。
pub fn source_line_starts(source : String) -> Array[Int] {
  source_line_starts_of(source.to_array())
}

///|
/// 取指定行（从 1 起）的文本，不含行分隔符；行号越界时返回空文本。
pub fn source_line_text(source : String, line : Int) -> String {
  let chars = source.to_array()
  let starts = source_line_starts_of(chars)
  let target = if line < 1 { 1 } else { line }
  if target > starts.length() {
    return ""
  }
  let mut index = starts[target - 1]
  let start = index
  while index < chars.length() &&
    chars[index] != '\n' &&
    chars[index] != '\r' {
    index = index + 1
  }
  String::from_array(chars[start:index])
}

///|
/// 根据错误码前缀判定诊断阶段。
pub fn stage_for_code(code : String) -> Stage {
  let chars = code.to_array()
  if chars.length() < 2 {
    return Stage::Internal
  }
  let prefix = String::from_array(chars[0:2])
  let group = chars[2]
  if prefix == "SL" {
    if group == '1' {
      Stage::Lexical
    } else {
      Stage::Syntax
    }
  } else if prefix == "SE" {
    if group == '1' {
      Stage::Name
    } else if group == '2' {
      Stage::Type
    } else if group == '3' {
      Stage::Module
    } else {
      Stage::Module
    }
  } else if prefix == "SF" {
    Stage::Io
  } else if prefix == "SI" || prefix == "SB" {
    Stage::Internal
  } else if prefix == "SR" {
    Stage::Runtime
  } else {
    Stage::Internal
  }
}

///|
fn default_end_position(pos : SourcePos) -> SourcePos {
  { line: pos.line, column: pos.column + 1 }
}

///|
/// 构造一条诊断信息。源行文本由源文本按行号提取。
pub fn diagnostic(
  file : String,
  source : String,
  pos : SourcePos,
  code : String,
  message : String,
) -> Diagnostic {
  {
    file: file,
    pos: pos,
    end_pos: default_end_position(pos),
    code: code,
    message: message,
    source_line: source_line_text(source, pos.line),
    severity: Severity::Error,
    stage: stage_for_code(code),
    notes: [],
  }
}

///|
/// 构造一条已经带有源行文本的诊断信息。
pub fn diagnostic_with_line(
  file : String,
  pos : SourcePos,
  code : String,
  message : String,
  source_line : String,
) -> Diagnostic {
  {
    file: file,
    pos: pos,
    end_pos: default_end_position(pos),
    code: code,
    message: message,
    source_line: source_line,
    severity: Severity::Error,
    stage: stage_for_code(code),
    notes: [],
  }
}

///|
/// 构造带有完整跨度、严重程度、阶段与附注的诊断信息。
pub fn diagnostic_full(
  file : String,
  span : Span,
  severity : Severity,
  stage : Stage,
  code : String,
  message : String,
  source_line : String,
  notes : Array[DiagnosticNote],
) -> Diagnostic {
  {
    file: file,
    pos: span.start,
    end_pos: span.end,
    code: code,
    message: message,
    source_line: source_line,
    severity: severity,
    stage: stage,
    notes: notes,
  }
}

///|
/// 以后端捕获的源行文本就地抛出前端错误。
pub fn[T] raise_error(
  file : String,
  pos : SourcePos,
  code : String,
  message : String,
  source_line : String,
) -> T raise CompileError {
  raise CompileError(
    diagnostic_with_line(file, pos, code, message, source_line),
  )
}

///|
/// 以源文本构造诊断并就地抛出前端错误。
pub fn[T] raise_error_in_source(
  file : String,
  source : String,
  pos : SourcePos,
  code : String,
  message : String,
) -> T raise CompileError {
  raise CompileError(diagnostic(file, source, pos, code, message))
}

///|
/// 按统一格式渲染诊断：位置与错误代码、说明、源码片段与指示符。
pub fn format_diagnostic(diag : Diagnostic) -> String {
  let line_label = diag.pos.line.to_string()
  let column_label = diag.pos.column.to_string()
  let blank_gutter = " ".repeat(line_label.length()) + " | "
  let caret_indent = " ".repeat(if diag.pos.column > 1 {
    diag.pos.column - 1
  } else {
    0
  })
  let severity_label = match diag.severity {
    Severity::Error => "错误"
    Severity::Warning => "警告"
    Severity::Hint => "提示"
  }
  diag.file +
  ":" +
  line_label +
  ":" +
  column_label +
  ": " +
  severity_label +
  "[" +
  diag.code +
  "]：" +
  diag.message +
  "\n" +
  line_label +
  " | " +
  diag.source_line +
  "\n" +
  blank_gutter +
  caret_indent +
  "^"
}

///|
/// 渲染任意错误值：本模块的 CompileError 使用统一格式，其余错误转成文本。
pub fn format_error(error : Error) -> String {
  match error {
    CompileError(diag) => format_diagnostic(diag)
    other => "错误：\{other.to_string()}。"
  }
}

///|
fn severity_json(severity : Severity) -> String {
  match severity {
    Severity::Error => "error"
    Severity::Warning => "warning"
    Severity::Hint => "hint"
  }
}

///|
fn json_escape(text : String) -> String {
  let mut result = ""
  for ch in text.to_array() {
    if ch == '"' {
      result = result + "\\\""
    } else if ch == '\\' {
      result = result + "\\\\"
    } else if ch == '\n' {
      result = result + "\\n"
    } else if ch == '\r' {
      result = result + "\\r"
    } else if ch == '\t' {
      result = result + "\\t"
    } else {
      result = result + String::from_array([ch])
    }
  }
  result
}

///|
/// 将单条诊断序列化为工具链诊断 JSON，字段顺序为 severity、code、file、line、column、endLine、endColumn、message、notes。
pub fn diagnostic_json(diag : Diagnostic) -> String {
  let notes_parts : Array[String] = []
  for note in diag.notes {
    notes_parts.push(
      "{\"file\":\"" +
      json_escape(note.file) +
      "\",\"line\":" +
      note.span.start.line.to_string() +
      ",\"column\":" +
      note.span.start.column.to_string() +
      ",\"endLine\":" +
      note.span.end.line.to_string() +
      ",\"endColumn\":" +
      note.span.end.column.to_string() +
      ",\"message\":\"" +
      json_escape(note.message) +
      "\"}",
    )
  }
  let notes_json = match notes_parts.length() {
    0 => "[]"
    _ => {
      let mut joined = "["
      let mut index = 0
      while index < notes_parts.length() {
        if index > 0 {
          joined = joined + ","
        }
        joined = joined + notes_parts[index]
        index = index + 1
      }
      joined + "]"
    }
  }
  "{" +
  "\"severity\":\"" +
  severity_json(diag.severity) +
  "\",\"code\":\"" +
  json_escape(diag.code) +
  "\",\"file\":\"" +
  json_escape(diag.file) +
  "\",\"line\":" +
  diag.pos.line.to_string() +
  ",\"column\":" +
  diag.pos.column.to_string() +
  ",\"endLine\":" +
  diag.end_pos.line.to_string() +
  ",\"endColumn\":" +
  diag.end_pos.column.to_string() +
  ",\"message\":\"" +
  json_escape(diag.message) +
  "\",\"notes\":" +
  notes_json +
  "}"
}

///|
/// 将诊断列表序列化为 JSON 数组。
pub fn diagnostics_json(diags : Array[Diagnostic]) -> String {
  let mut result = "["
  let mut index = 0
  while index < diags.length() {
    if index > 0 {
      result = result + ","
    }
    result = result + diagnostic_json(diags[index])
    index = index + 1
  }
  result + "]"
}
