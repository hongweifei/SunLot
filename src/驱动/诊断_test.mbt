///|
fn sample_diag(
  file : String,
  line : Int32,
  severity : @pub.Severity,
  code : String,
  message : String,
) -> @pub.Diagnostic {
  make_diagnostic(
    file,
    @pub.span(line, 2, line, 5),
    severity,
    @pub.Stage::Syntax,
    code,
    message,
    [],
  )
}

///|
test "诊断排序去重与退出码映射" {
  let first = sample_diag("b.sun", 3, @pub.Severity::Error, "SL2001", "语法错误")
  let second = sample_diag("a.sun", 2, @pub.Severity::Error, "SE2001", "语义错误")
  let duplicate = sample_diag("a.sun", 2, @pub.Severity::Error, "SE2001", "语义错误")
  let warning = sample_diag("a.sun", 1, @pub.Severity::Warning, "SL2002", "提示")
  let sorted = sort_and_dedup_diagnostics([warning, first, second, duplicate])
  assert_eq(sorted.length(), 3)
  assert_eq(sorted[0].code, "SL2002")
  assert_eq(sorted[1].code, "SE2001")
  assert_eq(sorted[2].code, "SL2001")
  assert_eq(exit_code_of_diagnostics([first]), 1)
  assert_eq(exit_code_of_diagnostics([config_error("配置错误")]), 3)
  assert_eq(exit_code_of_diagnostics([input_error("a.sun", SF_READ_SOURCE, "读取失败")]), 4)
  assert_eq(exit_code_of_diagnostics([internal_error("SI1001", "内部错误", None)]), 2)
}

///|
test "诊断 JSON 包含规范字段" {
  let diag = sample_diag("main.sun", 4, @pub.Severity::Error, "SE2004", "类型不匹配")
  let text = @pub.diagnostic_json(diag)
  assert_true(text.contains("\"severity\":\"error\""))
  assert_true(text.contains("\"code\":\"SE2004\""))
  assert_true(text.contains("\"file\":\"main.sun\""))
  assert_true(text.contains("\"line\":4"))
  assert_true(text.contains("\"column\":2"))
  assert_true(text.contains("\"endLine\":4"))
  assert_true(text.contains("\"endColumn\":5"))
  assert_true(text.contains("\"notes\":[]"))
}
