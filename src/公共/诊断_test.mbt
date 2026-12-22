///|
fn diag_contains(text : String, needle : String) -> Bool {
  let haystack = text.to_array()
  let target = needle.to_array()
  if target.length() == 0 {
    return true
  }
  if target.length() > haystack.length() {
    return false
  }
  let mut start = 0
  while start <= haystack.length() - target.length() {
    let mut offset = 0
    let mut matched = true
    while offset < target.length() {
      if haystack[start + offset] != target[offset] {
        matched = false
      }
      offset = offset + 1
    }
    if matched {
      return true
    }
    start = start + 1
  }
  false
}

///|
test "诊断位置、跨度与源行提取" {
  let pos = position(2, 3)
  assert_eq(pos.line, 2)
  assert_eq(pos.column, 3)
  let region = span(1, 2, 3, 4)
  assert_eq(region.start.line, 1)
  assert_eq(region.start.column, 2)
  assert_eq(region.end.line, 3)
  assert_eq(region.end.column, 4)
  let source = "第一行\n第二行内容\r\n第三行"
  assert_eq(source_line_text(source, 1), "第一行")
  assert_eq(source_line_text(source, 2), "第二行内容")
  assert_eq(source_line_text(source, 3), "第三行")
  assert_eq(source_line_text(source, 4), "")
  assert_eq(source_line_text("单行", 1), "单行")
}

test "错误码分区与阶段判定" {
  let table = diagnostic_code_table()
  assert_eq(table.length(), 6)
  let mut saw_lexical = false
  let mut saw_syntax = false
  for entry in table {
    assert_eq(entry.summary.length() > 0, true)
    assert_eq(diag_contains(entry.summary, "。"), true)
    let prefix = entry.code.to_array()
    assert_eq(prefix.length(), 6)
    if entry.stage == Stage::Lexical {
      saw_lexical = true
      assert_eq(prefix[2], '1')
    }
    if entry.stage == Stage::Syntax {
      saw_syntax = true
      assert_eq(prefix[2], '2')
    }
  }
  assert_eq(saw_lexical, true)
  assert_eq(saw_syntax, true)
  assert_eq(SL_UNCLOSED_LITERAL, "SL1001")
  assert_eq(SL_INVALID_ESCAPE, "SL1002")
  assert_eq(SL_INVALID_CHARACTER, "SL1003")
  assert_eq(SL_INVALID_NUMBER, "SL1004")
  assert_eq(SL_SYNTAX, "SL2001")
  assert_eq(SL_UNSUPPORTED_SYNTAX, "SL2002")
  assert_eq(stage_for_code("SL1004"), Stage::Lexical)
  assert_eq(stage_for_code("SL2001"), Stage::Syntax)
  assert_eq(stage_for_code("SE1001"), Stage::Name)
  assert_eq(stage_for_code("SE2001"), Stage::Type)
  assert_eq(stage_for_code("SE3001"), Stage::Module)
  assert_eq(stage_for_code("SF1001"), Stage::Io)
  assert_eq(stage_for_code("SI1001"), Stage::Internal)
  assert_eq(stage_for_code("SB1001"), Stage::Internal)
  assert_eq(stage_for_code("SR1001"), Stage::Runtime)
  assert_eq(stage_for_code("X"), Stage::Internal)
}

test "诊断构造与统一文本渲染" {
  let source = "甲为三。"
  let diag = diagnostic("示例.sun", source, position(1, 2), SL_SYNTAX, "此处应为句号。")
  assert_eq(diag.file, "示例.sun")
  assert_eq(diag.pos.line, 1)
  assert_eq(diag.end_pos.column, 3)
  assert_eq(diag.severity, Severity::Error)
  assert_eq(diag.stage, Stage::Syntax)
  assert_eq(diag.source_line, "甲为三。")
  assert_eq(diag.notes.length(), 0)
  assert_eq(
    format_diagnostic(diag),
    "示例.sun:1:2: 错误[SL2001]：此处应为句号。\n" +
    "1 | 甲为三。\n" +
    "  |  ^",
  )
  let line_diag = diagnostic_with_line(
    "模块.sun",
    position(4, 1),
    SL_UNCLOSED_LITERAL,
    "字符串字面量缺少右引号。",
    "输出“未闭合",
  )
  assert_eq(line_diag.stage, Stage::Lexical)
  assert_eq(line_diag.end_pos.line, 4)
  assert_eq(line_diag.end_pos.column, 2)
  let note : DiagnosticNote = {
    file: "说明.sun",
    span: span(2, 1, 2, 5),
    message: "请在此处补充右引号。",
  }
  let full = diagnostic_full(
    "模块.sun",
    span(1, 3, 1, 8),
    Severity::Warning,
    Stage::Syntax,
    SL_UNSUPPORTED_SYNTAX,
    "该构造缺少语法定义。",
    "输出“未闭合",
    [note],
  )
  assert_eq(full.severity, Severity::Warning)
  assert_eq(full.pos.column, 3)
  assert_eq(full.end_pos.column, 8)
  assert_eq(full.notes.length(), 1)
  assert_eq(diag_contains(format_diagnostic(full), "警告[SL2002]"), true)
}

test "诊断 JSON 字段、顺序与转义" {
  let simple = diagnostic(
    "示例.sun",
    "甲为三。",
    position(1, 1),
    SL_SYNTAX,
    "缺少句号。",
  )
  assert_eq(
    diagnostic_json(simple),
    "{" +
    "\"severity\":\"error\",\"code\":\"SL2001\",\"file\":\"示例.sun\"," +
    "\"line\":1,\"column\":1,\"endLine\":1,\"endColumn\":2," +
    "\"message\":\"缺少句号。\",\"notes\":[]" +
    "}",
  )
  let note : DiagnosticNote = {
    file: "a\"b.sun",
    span: span(2, 3, 2, 4),
    message: "第一行\n第二行\\结束。",
  }
  let rich = diagnostic_full(
    "目录\\示例.sun",
    span(1, 2, 1, 5),
    Severity::Hint,
    Stage::Syntax,
    SL_UNSUPPORTED_SYNTAX,
    "引号\"与反斜线\\需要转义。",
    "",
    [note],
  )
  let json = diagnostic_json(rich)
  assert_eq(diag_contains(json, "\"severity\":\"hint\""), true)
  assert_eq(diag_contains(json, "\"code\":\"SL2002\""), true)
  assert_eq(diag_contains(json, "\"file\":\"目录\\\\示例.sun\""), true)
  assert_eq(diag_contains(json, "\"message\":\"引号\\\"与反斜线\\\\需要转义。\""), true)
  assert_eq(diag_contains(json, "\"notes\":[{\"file\":\"a\\\"b.sun\""), true)
  assert_eq(diag_contains(json, "\"message\":\"第一行\\n第二行\\\\结束。\""), true)
  assert_eq(diag_contains(json, "\"endLine\":1,\"endColumn\":5"), true)
  let many = diagnostics_json([simple, rich])
  assert_eq(diag_contains(many, "\"code\":\"SL2001\""), true)
  assert_eq(diag_contains(many, "\"code\":\"SL2002\""), true)
  assert_eq(diag_contains(many, "},{"), true)
}

test "错误抛出与格式错误分派" {
  let captured : (Diagnostic, Error)? = try {
    let _ : Int = raise_error(
      "捕获.sun",
      position(2, 4),
      SL_INVALID_NUMBER,
      "数字字面量书写不规范。",
      "甲为九十九点。",
    )
    None
  } catch {
    error =>
      match error {
        CompileError(diag) => Some((diag, error))
      }
  }
  match captured {
    Some(pair) => {
      let (diag, error) = pair
      assert_eq(diag.code, SL_INVALID_NUMBER)
      assert_eq(diag.pos.line, 2)
      assert_eq(diag.source_line, "甲为九十九点。")
      assert_eq(format_error(error), format_diagnostic(diag))
    }
    None => assert_true(false)
  }
  let captured_source : Diagnostic? = try {
    let _ : Unit = raise_error_in_source(
      "捕获源.sun",
      "输出甲",
      position(1, 3),
      SL_SYNTAX,
      "语句缺少收束标点，应以句号、问号或叹号结束。",
    )
    None
  } catch {
    CompileError(diag) => Some(diag)
  }
  match captured_source {
    Some(diag) => {
      assert_eq(diag.code, SL_SYNTAX)
      assert_eq(diag.source_line, "输出甲")
      assert_eq(diag.file, "捕获源.sun")
    }
    None => assert_true(false)
  }
}
