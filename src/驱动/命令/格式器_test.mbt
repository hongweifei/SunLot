///|
fn parse_sample_ast(file : String, source : String) -> @ast.PackageNode {
  try {
    @entry.parse_source(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
test "SunLot 格式化幂等且往返 AST 结构等价" {
  let source = "如果甲大于零：\n  输出“正”，\n      输出“继续”。\n输出“结束”。\n"
  let formatted = match format_source_text("样例.sun", source) {
    Ok(text) => text
    Err(diag) => abort(@pub.format_diagnostic(diag))
  }
  let second = match format_source_text("样例.sun", formatted) {
    Ok(text) => text
    Err(diag) => abort(@pub.format_diagnostic(diag))
  }
  assert_eq(second, formatted)
  let original_ast = parse_sample_ast("样例.sun", source)
  let formatted_ast = parse_sample_ast("样例.sun", formatted)
  assert_true(
    @ast.equal_package_ignoring_meta(original_ast, formatted_ast),
  )
}

///|
test "格式化公开接口输出规范文本并校验差异" {
  let source = "甲（整数）为三。\n输出“合计为［甲］。”\n"
  let formatted = "甲（整数）为3。\n输出“合计为［甲］。”\n"
  assert_eq(format_source_text("格式.sun", source), Ok(formatted))
  assert_eq(format_check_text("格式.sun", formatted), Ok(""))
  let diff = match format_check_text("格式.sun", source) {
    Ok(text) => text
    Err(diag) => abort(@pub.format_diagnostic(diag))
  }
  assert_true(diff.contains("存在规范格式差异"))
  let moon = "fn add(a : Int, b : Int) -> Int {\n    a + b\n}\n"
  assert_eq(format_source_text("格式.mbt", moon), Ok(moon))
  assert_eq(format_check_text("格式.mbt", moon), Ok(""))
  assert_eq(format_source_text("格式.moon", moon), Ok(moon))
  assert_eq(format_check_text("格式.moon", moon), Ok(""))
}

///|
test "MoonBit 格式化保留原始排版并统一换行" {
  let source = "fn f() {\r\n  // 注释\r\n}\r\n"
  let expected = "fn f() {\n  // 注释\n}\n"
  assert_eq(format_source_text("主程序.mbt", source), Ok(expected))
  assert_eq(format_source_text("主程序.mbt", expected), Ok(expected))
  assert_eq(format_source_text("主程序.moon", source), Ok(expected))
  assert_eq(format_check_text("主程序.moon", expected), Ok(""))
}

///|
test "格式差异检查按行输出中文差异且无差异返回空文本" {
  let source = "如果甲大于零：\n输出“甲”。\n"
  let diff = match format_check_text("样例.sun", source) {
    Ok(text) => text
    Err(diag) => abort(@pub.format_diagnostic(diag))
  }
  assert_true(diff.contains("文件「样例.sun」存在规范格式差异"))
  assert_true(diff.contains("第 2 行"))
  assert_true(diff.contains("- 原文：输出“甲”。"))
  assert_true(diff.contains("+ 规范：    输出“甲”。"))
  assert_eq(format_check_text("样例.sun", "输出“甲”。\n"), Ok(""))
}

///|
test "格式化与差异检查的语法错误返回源码诊断" {
  let syntax_error = match format_source_text("错误.sun", "输出“缺少句号”") {
    Ok(_) => abort("预期语法错误")
    Err(diag) => diag
  }
  assert_true(syntax_error.code.has_prefix("SL"))
  let check_error = match format_check_text("错误.mbt", "fn f( {") {
    Ok(_) => abort("预期语法错误")
    Err(diag) => diag
  }
  assert_true(check_error.code.has_prefix("SL"))
  let unknown = match format_source_text("说明.txt", "输出“你好”。") {
    Ok(_) => abort("预期未知扩展名配置错误")
    Err(diag) => diag
  }
  assert_eq(unknown.code, @driver.SF_CONFIG_ERROR)
  assert_true(unknown.message.contains(".moon"))
}
