///|
/// 驱动的诊断构造、排序去重、JSON 输出与退出码映射。

///|
/// 命令行或工程配置错误。
pub const SF_CONFIG_ERROR : String = "SF1000"

///|
/// 后端选择或注册表查找错误（未知、未注册或规范范围之外的后端标识）。
pub const SF_BACKEND_SELECTION : String = "SF1001"

///|
/// 后端标识注册冲突。
pub const SF_BACKEND_REGISTER_CONFLICT : String = "SF1002"

///|
/// 源文件读取失败。
pub const SF_READ_SOURCE : String = "SF1101"

///|
/// 输出文件写入失败。
pub const SF_WRITE_OUTPUT : String = "SF1102"

///|
/// 清单或接口文件读取失败。
pub const SF_READ_CONFIG : String = "SF1103"

///|
/// 目录创建失败。
pub const SF_CREATE_DIR : String = "SF1104"

///|
/// 依赖接口摘要读取失败。
pub const SF_READ_INTERFACE : String = "SF1105"

///|
/// 清单语法错误。
pub const SJ_MANIFEST_SYNTAX : String = "SJ1000"

///|
/// 清单字段错误。
pub const SJ_MANIFEST_FIELD : String = "SJ1001"

///|
/// 依赖或工作区解析错误。
pub const SJ_DEPENDENCY : String = "SJ2000"

///|
/// 工作区成员错误。
pub const SJ_WORKSPACE : String = "SJ2001"

///|
/// 配置档、后端或目标错误。
pub const SJ_PROFILE : String = "SJ3000"

///|
/// 锁文件错误。
pub const SJ_LOCK : String = "SJ4000"

///|
/// 未知目标三元组。
pub const SB_UNKNOWN_TARGET : String = "SB1001"

///|
/// 目标三元组位于所选后端能力范围之外。
pub const SB_TARGET_UNSUPPORTED : String = "SB1003"

///|
/// 目标三元组与输出格式、架构或启动 ABI 组合的一致校验失败。
pub const SB_CAPABILITY_MISMATCH : String = "SB1004"

///|
/// 合成位置使用缺省行列，适用于源位置缺省的诊断。
fn synthetic_span() -> @pub.Span {
  @pub.span(1, 1, 1, 1)
}

///|
/// 构造带完整跨度、严重程度、阶段、代码与附注的诊断。
pub fn make_diagnostic(
  file : String,
  span : @pub.Span,
  severity : @pub.Severity,
  stage : @pub.Stage,
  code : String,
  message : String,
  notes : Array[@pub.DiagnosticNote],
) -> @pub.Diagnostic {
  let normalized_notes : Array[@pub.DiagnosticNote] = []
  for note in notes {
    normalized_notes.push({
      file: note.file,
      span: note.span,
      message: normalize_message(note.message),
    })
  }
  @pub.diagnostic_full(
    file,
    span,
    severity,
    stage,
    code,
    normalize_message(message),
    "",
    normalized_notes,
  )
}

///|
/// 规范中文消息：去除尾部空白并确保以中文句末标点结束。
pub fn normalize_message(message : String) -> String {
  let trimmed = message.trim_end().to_owned()
  if trimmed.length() == 0 {
    return "错误。"
  }
  let chars = trimmed.to_array()
  let last = chars[chars.length() - 1]
  if last == '。' || last == '！' || last == '？' {
    trimmed
  } else {
    trimmed + "。"
  }
}

///|
/// 构造命令行或工程配置错误诊断。
pub fn config_error(message : String) -> @pub.Diagnostic {
  make_diagnostic(
    "<命令行>",
    synthetic_span(),
    @pub.Severity::Error,
    @pub.Stage::Io,
    SF_CONFIG_ERROR,
    message,
    [],
  )
}

///|
/// 构造后端选择配置错误诊断。
pub fn backend_selection_error(message : String) -> @pub.Diagnostic {
  make_diagnostic(
    "<命令行>",
    synthetic_span(),
    @pub.Severity::Error,
    @pub.Stage::Io,
    SF_BACKEND_SELECTION,
    message,
    [],
  )
}

///|
/// 构造文件读取错误诊断。
pub fn input_error(
  file : String,
  code : String,
  message : String,
) -> @pub.Diagnostic {
  make_diagnostic(
    file,
    synthetic_span(),
    @pub.Severity::Error,
    @pub.Stage::Io,
    code,
    message,
    [],
  )
}

///|
/// 构造带清单行列位置的配置诊断。
pub fn manifest_diagnostic(
  file : String,
  line : Int,
  column : Int,
  code : String,
  message : String,
) -> @pub.Diagnostic {
  make_diagnostic(
    file,
    @pub.span(line, column, line, column + 1),
    @pub.Severity::Error,
    @pub.Stage::Syntax,
    code,
    message,
    [],
  )
}

///|
/// 构造编译器内部错误诊断。
pub fn internal_error(
  code : String,
  message : String,
  note : String?,
) -> @pub.Diagnostic {
  let notes : Array[@pub.DiagnosticNote] = []
  match note {
    Some(text) =>
      notes.push({
        file: "<编译器>",
        span: synthetic_span(),
        message: normalize_message(text),
      })
    None => ()
  }
  make_diagnostic(
    "<编译器>",
    synthetic_span(),
    @pub.Severity::Error,
    @pub.Stage::Internal,
    code,
    message,
    notes,
  )
}

///|
/// 构造后端驱动内部错误诊断。
pub fn backend_diagnostic(
  code : String,
  message : String,
) -> @pub.Diagnostic {
  make_diagnostic(
    "<后端驱动>",
    synthetic_span(),
    @pub.Severity::Error,
    @pub.Stage::Internal,
    code,
    message,
    [],
  )
}

///|
/// 严重程度排序权重：错误在前，其次警告，最后提示。
fn severity_rank(severity : @pub.Severity) -> Int {
  match severity {
    @pub.Severity::Error => 0
    @pub.Severity::Warning => 1
    @pub.Severity::Hint => 2
  }
}

///|
/// 判断两条诊断是否属于同一去重键：文件、主要位置、错误码与消息。
fn same_diagnostic_key(left : @pub.Diagnostic, right : @pub.Diagnostic) -> Bool {
  left.file == right.file &&
  left.pos.line == right.pos.line &&
  left.pos.column == right.pos.column &&
  left.code == right.code &&
  left.message == right.message
}

///|
/// 诊断比较器：按文件、位置、严重程度与错误码稳定排序。
fn compare_diagnostic(left : @pub.Diagnostic, right : @pub.Diagnostic) -> Int {
  let file_cmp = @pub.lexical_compare_text(left.file, right.file)
  if file_cmp != 0 {
    return file_cmp
  }
  let line_cmp = left.pos.line.compare(right.pos.line)
  if line_cmp != 0 {
    return line_cmp
  }
  let column_cmp = left.pos.column.compare(right.pos.column)
  if column_cmp != 0 {
    return column_cmp
  }
  let severity_cmp = severity_rank(left.severity).compare(severity_rank(right.severity))
  if severity_cmp != 0 {
    return severity_cmp
  }
  let code_cmp = @pub.lexical_compare_text(left.code, right.code)
  if code_cmp != 0 {
    return code_cmp
  }
  @pub.lexical_compare_text(left.message, right.message)
}

///|
/// 排序并按（文件、主要位置、错误码、消息）去重；保持相同键首次出现的相对顺序。
pub fn sort_and_dedup_diagnostics(
  diagnostics : Array[@pub.Diagnostic],
) -> Array[@pub.Diagnostic] {
  let ordered = diagnostics.copy()
  ordered.mut_view().stable_sort_by(compare_diagnostic)
  let result : Array[@pub.Diagnostic] = []
  for diag in ordered {
    let mut duplicate = false
    for existing in result {
      if same_diagnostic_key(existing, diag) {
        duplicate = true
        break
      }
    }
    if !duplicate {
      result.push(diag)
    }
  }
  result
}

///|
/// 按文件与行号回填源行文本，供默认文本渲染使用。
pub fn backfill_source_lines(
  diagnostics : Array[@pub.Diagnostic],
  source_map : Map[String, String],
) -> Array[@pub.Diagnostic] {
  let result : Array[@pub.Diagnostic] = []
  for diag in diagnostics {
    let line_text = match source_map.get(diag.file) {
      Some(source) => @pub.source_line_text(source, diag.pos.line)
      None => diag.source_line
    }
    let message = normalize_message(diag.message)
    let notes : Array[@pub.DiagnosticNote] = []
    for note in diag.notes {
      notes.push({
        file: note.file,
        span: note.span,
        message: normalize_message(note.message),
      })
    }
    result.push({
      file: diag.file,
      pos: diag.pos,
      end_pos: diag.end_pos,
      code: diag.code,
      message: message,
      source_line: line_text,
      severity: diag.severity,
      stage: diag.stage,
      notes: notes,
    })
  }
  result
}

///|
/// 将诊断列表输出为每行一条的 JSON 文本（字段顺序固定）。
pub fn diagnostics_json_lines(
  diagnostics : Array[@pub.Diagnostic],
) -> String {
  let builder = StringBuilder()
  for diag in diagnostics {
    builder.write_string(@pub.diagnostic_json(diag))
    builder.write_char('\n')
  }
  builder.to_string()
}

///|
/// 将诊断列表输出为 JSON 数组文本。
pub fn diagnostics_json_array(
  diagnostics : Array[@pub.Diagnostic],
) -> String {
  @pub.diagnostics_json(diagnostics)
}

///|
/// 将诊断列表渲染为中文文本，每条包含位置、错误码、消息、源码片段与附注。
pub fn diagnostics_text(diagnostics : Array[@pub.Diagnostic]) -> String {
  let builder = StringBuilder()
  for diag in diagnostics {
    builder.write_string(@pub.format_diagnostic(diag))
    builder.write_char('\n')
    for note in diag.notes {
      builder.write_string(
        "附注：" +
        note.file +
        ":" +
        note.span.start.line.to_string() +
        ":" +
        note.span.start.column.to_string() +
        "：" +
        note.message +
        "\n",
      )
    }
  }
  builder.to_string()
}

///|
/// 按错误码前缀判断诊断类别并映射退出码：内部错误 2、配置错误 3、输入输出错误 4、用户源码错误 1。
pub fn exit_code_of_diagnostics(diagnostics : Array[@pub.Diagnostic]) -> Int {
  let mut has_internal = false
  let mut has_config = false
  let mut has_io = false
  let mut has_user_error = false
  for diag in diagnostics {
    if diag.severity == @pub.Severity::Error {
      if diag.code == SF_CONFIG_ERROR || diag.code == SF_BACKEND_SELECTION ||
        diag.code == SF_BACKEND_REGISTER_CONFLICT ||
        @pub.text_starts_with(diag.code, "SJ") {
        has_config = true
      } else if @pub.text_starts_with(diag.code, "SI") || @pub.text_starts_with(diag.code, "SB") {
        has_internal = true
      } else if @pub.text_starts_with(diag.code, "SF") {
        has_io = true
      } else {
        has_user_error = true
      }
    }
  }
  if has_internal {
    2
  } else if has_config {
    3
  } else if has_io {
    4
  } else if has_user_error {
    1
  } else {
    0
  }
}

///|
/// 将前端错误值转换为诊断；辨认失败时归为内部错误。
pub fn diagnostic_of_error(error : Error) -> @pub.Diagnostic {
  match error {
    @pub.CompileError(diag) => diag
    other => internal_error(
      "SI1001",
      "编译器内部错误：收到未归类的错误值。",
      Some(other.to_string()),
    )
  }
}
