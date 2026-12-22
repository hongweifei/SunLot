// SunLot 语义层 · 职责：语义诊断码与标准中文诊断构造。

///|
/// 语义错误代码。语义错误统一使用 SE 前缀，并按模块边界规范分区：
/// 名称族 SE1xxx、类型族 SE2xxx、模块族 SE3xxx。
pub const SE_UNDEFINED_NAME : String = "SE1001"

///|
pub const SE_DUPLICATE_DEFINITION : String = "SE1002"

///|
pub const SE_BUILTIN_CONFLICT : String = "SE1003"

///|
pub const SE_ALIAS_CONFLICT : String = "SE1004"

///|
pub const SE_TYPE_MISMATCH : String = "SE2001"

///|
pub const SE_SIGNATURE_ANNOTATION : String = "SE2002"

///|
pub const SE_ARGUMENT_COUNT : String = "SE2003"

///|
pub const SE_OPERATOR_TYPE : String = "SE2004"

///|
pub const SE_CONDITION_TYPE : String = "SE2005"

///|
pub const SE_RETURN_TYPE : String = "SE2006"

///|
pub const SE_MISSING_RETURN : String = "SE2007"

///|
pub const SE_MEMBER_ERROR : String = "SE2008"

///|
pub const SE_CONSTRUCT_ERROR : String = "SE2009"

///|
pub const SE_PATTERN_TYPE : String = "SE2010"

///|
pub const SE_NON_EXHAUSTIVE : String = "SE2011"

///|
pub const SE_IMMUTABLE_BINDING : String = "SE2012"

///|
pub const SE_LOOP_CONTROL : String = "SE2013"

///|
pub const SE_LITERAL_RANGE : String = "SE2014"

///|
pub const SE_ASSIGN_TARGET : String = "SE2015"

///|
pub const SE_PATTERN_BINDING : String = "SE2016"

///|
pub const SE_UNSUPPORTED : String = "SE2017"

///|
pub const SE_DECLARATION : String = "SE2018"

///|
pub const SE_ERROR_EFFECT : String = "SE2019"

///|
pub const SE_MODULE_ERROR : String = "SE3001"

///|
pub const SE_CIRCULAR_IMPORT : String = "SE3002"

///|
pub const SE_VISIBILITY : String = "SE3003"

///|
/// 按模块边界第 4.3 节规范整理诊断文案：双引号统一为中文直角引号，并统一句号结尾。
fn normalize_diagnostic_message(message : String) -> String {
  let trimmed = message.trim_end()
  let builder = StringBuilder()
  let chars = trimmed.to_array()
  for index, ch in chars {
    if ch == '"' {
      let previous_is_open = index == 0 || chars[index - 1] == ' ' || chars[index - 1] == '(' || chars[index - 1] == ',' || chars[index - 1] == ':' || chars[index - 1] == '、'
      builder.write_char(if previous_is_open { '「' } else { '」' })
    } else if ch == '“' {
      builder.write_char('「')
    } else if ch == '”' {
      builder.write_char('」')
    } else {
      builder.write_char(ch)
    }
  }
  let result = builder.to_string()
  if result.length() == 0 {
    return result
  }
  let result_chars = result.to_array()
  let last = result_chars[result_chars.length() - 1]
  if last == '。' || last == '！' || last == '？' {
    result
  } else {
    result + "。"
  }
}

///|
/// 按消息内容选择模块族可见性错误码，私有成员访问统一使用 SE3xxx。
fn effective_code(code : String, message : String) -> String {
  if code == SE_MEMBER_ERROR && message.contains("不可见") {
    SE_VISIBILITY
  } else {
    code
  }
}

///|
/// 由统一语法树节点元信息构造语义诊断。语义层不持有源文本，源行文本留空并由驱动按文件与行号回填。
pub fn meta_diagnostic(
  meta : @ast.NodeMeta,
  code : String,
  message : String,
) -> @pub.Diagnostic {
  let normalized = normalize_diagnostic_message(message)
  @pub.diagnostic_with_line(
    meta.file,
    meta.span.start,
    effective_code(code, normalized),
    normalized,
    "",
  )
}

///|
/// 由节点元信息与显式源位置构造语义诊断，把错误定位到具体子节点或参数。
pub fn meta_diagnostic_at(
  meta : @ast.NodeMeta,
  pos : @pub.SourcePos,
  code : String,
  message : String,
) -> @pub.Diagnostic {
  let normalized = normalize_diagnostic_message(message)
  @pub.diagnostic_with_line(
    meta.file,
    pos,
    effective_code(code, normalized),
    normalized,
    "",
  )
}

///|
/// 语义层统一错误类型：携带一条结构化中文诊断。
#derive(Debug)
pub(all) suberror SemanticError {
  SemanticError(@pub.Diagnostic)
}

///|
/// 取节点起始位置。
pub fn node_pos(meta : @ast.NodeMeta) -> @pub.SourcePos {
  meta.span.start
}

///|
/// 取节点结束位置。
pub fn node_end_pos(meta : @ast.NodeMeta) -> @pub.SourcePos {
  meta.span.end
}
