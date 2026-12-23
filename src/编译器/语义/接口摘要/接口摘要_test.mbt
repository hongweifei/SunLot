// SunLot 语义层 · 职责：接口摘要编码、解码与加载往返测试。

///|
test "接口摘要结构与文本可往返加载" {
  let summary : InterfaceSummary = {
    module_name: "示例",
    package_name: "库",
    package_path: "示例/库",
    interface_version: "2",
    dependencies: [],
    functions: [{
      name: "恒等",
      symbol_name: "恒等",
      type_params: ["T"],
      param_types: [Type::GenericParam("T")],
      param_labels: [None],
      param_kinds: ["positional"],
      return_type: Type::GenericParam("T"),
      error_effects: [],
      signature: "恒等<T>(T) -> T",
    }],
    values: [],
    types: [],
    error_types: [],
    traits: [],
    impls: [],
    digest: "fnv1a64-0",
  }
  let text = interface_summary_to_text(summary)
  assert_eq(text.has_prefix("5:SUNI1\n"), true)
  let parsed = match interface_summary_from_text(text) {
    Ok(value) => value
    Err(diagnostics) => abort("接口摘要解析失败：" + diagnostics[0].message)
  }
  assert_eq(parsed.package_path, "示例/库")
  assert_eq(parsed.functions.length(), 1)
  assert_eq(interface_summary_to_text(parsed), text)
  let binding = match load_interface_summary_text(text) {
    Ok(value) => value
    Err(diagnostics) => abort("接口摘要加载失败：" + diagnostics[0].message)
  }
  assert_eq(binding.package_path, "示例/库")
  let modules = loaded_modules_from_interfaces([binding])
  assert_eq(modules.length(), 1)
  assert_eq(modules[0].name, Some("示例"))
  assert_eq(modules[0].packages[0].name, Some("库"))
}

test "接口摘要可往返视图与128位向量类型" {
  let summary : InterfaceSummary = {
    module_name: "示例",
    package_name: "库",
    package_path: "示例/库",
    interface_version: "2",
    dependencies: [],
    functions: [{
      name: "切片",
      symbol_name: "切片",
      type_params: [],
      param_types: [Type::Array(Type::Text), Type::Bytes, Type::Text],
      param_labels: [None, None, None],
      param_kinds: ["positional", "positional", "positional"],
      return_type: Type::ArrayView(Type::Text),
      error_effects: [Type::BytesView, Type::StringView, Type::V128],
      signature: "切片(表[文本], 字节串, 文本) -> 表视图[文本]",
    }],
    values: [],
    types: [],
    error_types: [],
    traits: [],
    impls: [],
    digest: "fnv1a64-0",
  }
  let text = interface_summary_to_text(summary)
  let parsed = match interface_summary_from_text(text) {
    Ok(value) => value
    Err(diagnostics) => abort("接口摘要解析失败：" + diagnostics[0].message)
  }
  assert_eq(parsed.functions.length(), 1)
  assert_eq(type_equal(parsed.functions[0].return_type, Type::ArrayView(Type::Text)), true)
  assert_eq(type_equal(parsed.functions[0].error_effects[0], Type::BytesView), true)
  assert_eq(type_equal(parsed.functions[0].error_effects[1], Type::StringView), true)
  assert_eq(type_equal(parsed.functions[0].error_effects[2], Type::V128), true)
}
