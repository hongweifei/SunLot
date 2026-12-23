///|
/// SunLot 规范格式化基础：注释/指令保留、缩进与基础语法文本。

///|
priv struct SourceTrivia {
  line : Int
  text : String
}

///|
priv struct FormatContext {
  trivia : Array[SourceTrivia]
  mut next_trivia : Int
  known_functions : Array[String]
  field_names : Array[String]
}

///|
fn indent_text(level : Int) -> String {
  let builder = StringBuilder()
  for _ in 0..<level {
    builder.write_string("    ")
  }
  builder.to_string()
}

///|
fn line_text(level : Int, content : String) -> String {
  indent_text(level) + content
}

///|
fn trim_right_space(text : String) -> String {
  let chars = text.to_array()
  let mut end = chars.length()
  while end > 0 && (chars[end - 1] == ' ' || chars[end - 1] == '\t') {
    end = end - 1
  }
  String::from_array(chars[0:end])
}

///|
fn formatter_failure_text(meta : @ast.NodeMeta, message : String) -> String {
  let diag = @pub.diagnostic_full(
    meta.file,
    meta.span,
    @pub.Severity::Error,
    @pub.Stage::Internal,
    @pub.SL_SYNTAX,
    "格式化失败：" + message,
    "",
    [],
  )
  @pub.format_diagnostic(diag)
}

///|
fn normalize_newlines(text : String) -> String {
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
fn split_lines(text : String) -> Array[String] {
  let normalized = normalize_newlines(text)
  let lines : Array[String] = []
  let chars = normalized.to_array()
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
fn line_comment_start(line : String) -> Int {
  let chars = line.to_array()
  let mut quote_kind = 0
  let mut paren_depth = 0
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if quote_kind != 0 {
      if ch == '\\' {
        index = index + 2
        continue
      }
      if (quote_kind == 1 && ch == '”') ||
        (quote_kind == 2 && ch == '’') {
        quote_kind = 0
      }
      index = index + 1
      continue
    }
    if ch == '“' {
      quote_kind = 1
      index = index + 1
      continue
    }
    if ch == '‘' {
      quote_kind = 2
      index = index + 1
      continue
    }
    if ch == '（' || ch == '［' {
      paren_depth = paren_depth + 1
      index = index + 1
      continue
    }
    if ch == '）' || ch == '］' {
      if paren_depth > 0 {
        paren_depth = paren_depth - 1
      }
      index = index + 1
      continue
    }
    if paren_depth == 0 && ch == '#' {
      return index
    }
    if paren_depth == 0 && ch == '/' && index + 1 < chars.length() &&
      chars[index + 1] == '/' {
      return index
    }
    index = index + 1
  }
  -1
}

///|
fn collect_trivia(source : String) -> Array[SourceTrivia] {
  let result : Array[SourceTrivia] = []
  let lines = split_lines(source)
  for index, line in lines {
    let start = line_comment_start(line)
    if start >= 0 {
      let chars = line.to_array()
      let text = trim_right_space(String::from_array(chars[start:chars.length()]))
      if text.length() > 0 {
        result.push({ line: index + 1, text: text })
      }
    }
  }
  result
}

///|
fn collect_known_functions(pkg : @ast.PackageNode) -> Array[String] {
  let names : Array[String] = []
  for item in pkg.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => names.push(decl.name)
      @ast.TopItemKind::Impl(decl) =>
        for method in decl.methods {
          names.push(method.name)
        }
      _ => ()
    }
  }
  names
}

///|
fn format_context_of(pkg : @ast.PackageNode, original_text : String) -> FormatContext {
  {
    trivia: collect_trivia(original_text),
    next_trivia: 0,
    known_functions: collect_known_functions(pkg),
    field_names: [],
  }
}

///|
fn is_known_function(ctx : FormatContext, name : String) -> Bool {
  for known in ctx.known_functions {
    if known == name {
      return true
    }
  }
  false
}

///|
fn remember_field(ctx : FormatContext, name : String) -> Unit {
  if name.length() == 0 {
    return
  }
  for existing in ctx.field_names {
    if existing == name {
      return
    }
  }
  ctx.field_names.push(name)
}

///|
fn is_known_field(ctx : FormatContext, name : String) -> Bool {
  for known in ctx.field_names {
    if known == name {
      return true
    }
  }
  false
}

///|
fn flush_trivia_before(
  ctx : FormatContext,
  lines : Array[String],
  source_line : Int,
  level : Int,
) -> Unit {
  while ctx.next_trivia < ctx.trivia.length() &&
    ctx.trivia[ctx.next_trivia].line < source_line {
    lines.push(line_text(level, ctx.trivia[ctx.next_trivia].text))
    ctx.next_trivia = ctx.next_trivia + 1
  }
}

///|
fn flush_remaining_trivia(
  ctx : FormatContext,
  lines : Array[String],
  level : Int,
) -> Unit {
  while ctx.next_trivia < ctx.trivia.length() {
    lines.push(line_text(level, ctx.trivia[ctx.next_trivia].text))
    ctx.next_trivia = ctx.next_trivia + 1
  }
}
