///|
/// 判断接口摘要中是否包含指定公开函数名。
fn summary_has_function(summary : @sem.InterfaceSummary, name : String) -> Bool {
  for item in summary.functions {
    if item.name == name || item.symbol_name == name {
      return true
    }
  }
  false
}

///|
test "接口摘要生成 SUNI1 文本并可往返解析" {
  let source = "公开平方函数接受甲（整数），返回类型为整数：\n" +
    "    返回甲乘甲。\n" +
    "私有加法函数接受甲（整数）、乙（整数），返回甲加乙。\n"
  let text = match interface_text_from_source("库.sun", source, "示例/库") {
    Ok(value) => value
    Err(diagnostics) => {
      abort("接口摘要分析失败：" + diagnostics[0].message)
    }
  }
  assert_eq(text.has_prefix("5:SUNI1\n"), true)
  assert_eq(text.contains("平方"), true)
  let summary = match @iface.interface_summary_from_text(text) {
    Ok(value) => value
    Err(diagnostics) => {
      abort("接口摘要解析失败：" + diagnostics[0].message)
    }
  }
  assert_eq(summary.module_name, "示例")
  assert_eq(summary.package_name, "库")
  assert_eq(summary.package_path, "示例/库")
  assert_eq(summary.interface_version, "2")
  assert_eq(summary_has_function(summary, "平方"), true)
  assert_eq(summary_has_function(summary, "加法"), false)
  assert_eq(@iface.interface_summary_to_text(summary), text)
}

///|
test "SUNI1 文本可加载为语义模块并用于跨包检查" {
  let source = "公开平方函数接受甲（整数），返回类型为整数：\n" +
    "    返回甲乘甲。\n"
  let text = match interface_text_from_source("库.sun", source, "示例/库") {
    Ok(value) => value
    Err(diagnostics) => {
      abort("接口摘要分析失败：" + diagnostics[0].message)
    }
  }
  let binding = match @iface.load_interface_summary_text(text) {
    Ok(value) => value
    Err(diagnostics) => {
      abort("接口摘要加载失败：" + diagnostics[0].message)
    }
  }
  assert_eq(binding.package_path, "示例/库")
  let loaded = @iface.loaded_modules_from_interfaces([binding])
  assert_eq(loaded.length(), 1)
  assert_eq(loaded[0].name, Some("示例"))
  assert_eq(loaded[0].packages.length(), 1)
  assert_eq(loaded[0].packages[0].name, Some("库"))
}

///|
test "非法源码生成接口摘要返回语义诊断" {
  let result = interface_text_from_source(
    "错误.sun",
    "公开平方函数接受甲（整数），返回类型为整数：\n    返回“文本”。\n",
    "示例/错误",
  )
  match result {
    Ok(_) => abort("预期接口摘要生成失败")
    Err(diagnostics) => {
      assert_eq(diagnostics.length() > 0, true)
      assert_eq(diagnostics[0].severity, @pub.Severity::Error)
    }
  }
}
