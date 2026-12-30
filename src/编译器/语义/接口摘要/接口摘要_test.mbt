// SunLot 语义层 · 职责：接口摘要编码、解码与加载往返测试。

///|
/// 构造最小接口摘要，供元数据校验用例共享。
fn metadata_test_summary(
  labels : Array[String?],
  kinds : Array[String],
  param_types : Array[Type],
) -> InterfaceSummary {
  {
    module_name: "示例",
    package_name: "库",
    package_path: "示例/库",
    interface_version: "2",
    dependencies: [],
    functions: [{
      name: "选取",
      symbol_name: "选取",
      type_params: ["T"],
      param_types,
      param_labels: labels,
      param_kinds: kinds,
      return_type: Type::GenericParam("T"),
      error_effects: [],
      signature: "选取",
      intrinsic: None,
      extern_name: None,
    }],
    values: [],
    types: [],
    error_types: [],
    traits: [],
    impls: [],
    digest: "fnv1a64-0",
  }
}

///|
test "接口摘要校验拒绝参数元数据缺失或不一致" {
  let mismatched = metadata_test_summary(
    [None],
    ["positional", "positional"],
    [Type::Text],
  )
  assert_true(validate_interface_summary(mismatched).length() > 0)
  match load_interface_summary(mismatched) {
    Ok(_) => abort("参数元数据长度不一致时应拒绝加载")
    Err(diagnostics) => assert_eq(diagnostics[0].severity, @pub.Severity::Error)
  }
  let unknown_kind = metadata_test_summary(
    [None],
    ["nonsense"],
    [Type::Text],
  )
  assert_true(validate_interface_summary(unknown_kind).length() > 0)
  let optional_not_wrapped = metadata_test_summary(
    [Some("x")],
    ["optional"],
    [Type::Text],
  )
  assert_true(validate_interface_summary(optional_not_wrapped).length() > 0)
  let duplicate_labels = metadata_test_summary(
    [Some("x"), Some("x")],
    ["labelled", "labelled"],
    [Type::Text, Type::Text],
  )
  assert_true(validate_interface_summary(duplicate_labels).length() > 0)
}

///|
test "接口摘要往返保留标签、可选默认元数据与泛型错误效应" {
  let summary : InterfaceSummary = {
    module_name: "示例",
    package_name: "库",
    package_path: "示例/库",
    interface_version: "2",
    dependencies: ["moonbitlang/core/builtin"],
    functions: [{
      name: "调用",
      symbol_name: "调用",
      type_params: ["T"],
      param_types: [
        Type::Int(IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits32 }),
        Type::Bool,
        Type::Option(Type::Text),
      ],
      param_labels: [None, Some("flag"), Some("name")],
      param_kinds: ["positional", "default", "optional"],
      return_type: Type::GenericParam("T"),
      error_effects: [Type::GenericParam("__raise_polymorphic__")],
      signature: "调用",
      intrinsic: None,
      extern_name: None,
    }],
    values: [],
    types: [{
      name: "盒子",
      symbol_name: "盒子",
      kind: "记录",
      type_params: ["T"],
      derives: ["Eq", "debug::Debug"],
      visibility: @ast.Visibility::Public,
      fields: [],
      variants: [],
      base_type: None,
      alias_target: None,
      signature: "记录 盒子[T] { }",
    }],
    error_types: [],
    traits: [],
    impls: [{
      trait_name: Some("Compare"),
      trait_package: Some("moonbitlang/core/builtin"),
      type_params: ["T"],
      trait_arguments: [],
      for_type: Type::StructInst(
        NamedTypeId::{ pkg: "示例/库", name: "盒子", display_name: "盒子" },
        [Type::GenericParam("T")],
      ),
      methods: [],
      signature: "实现 Compare[T] for 盒子[T]",
    }],
    digest: "fnv1a64-0",
  }
  assert_eq(validate_interface_summary(summary).length(), 0)
  let text = interface_summary_to_text(summary)
  let parsed = match interface_summary_from_text(text) {
    Ok(value) => value
    Err(diagnostics) => abort("接口摘要解析失败：" + diagnostics[0].message)
  }
  assert_eq(parsed.functions[0].param_labels, summary.functions[0].param_labels)
  assert_eq(parsed.functions[0].param_kinds, summary.functions[0].param_kinds)
  assert_eq(parsed.functions[0].error_effects.length(), 1)
  assert_eq(parsed.types[0].derives, summary.types[0].derives)
  assert_eq(parsed.impls[0].type_params, summary.impls[0].type_params)
  assert_eq(interface_summary_to_text(parsed), text)
}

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
      intrinsic: Some("%demo.value"),
      extern_name: Some({ library: "", symbol: "%demo.value" }),
    }],
    values: [],
    types: [],
    error_types: [],
    traits: [],
    impls: [],
    digest: "fnv1a64-0",
  }
  let text = interface_summary_to_text(summary)
  assert_eq(text.has_prefix("5:SUNI2\n"), true)
  let parsed = match interface_summary_from_text(text) {
    Ok(value) => value
    Err(diagnostics) => abort("接口摘要解析失败：" + diagnostics[0].message)
  }
  assert_eq(parsed.package_path, "示例/库")
  assert_eq(parsed.functions.length(), 1)
  assert_eq(parsed.functions[0].intrinsic, Some("%demo.value"))
  match parsed.functions[0].extern_name {
    Some(name) => {
      assert_eq(name.library, "")
      assert_eq(name.symbol, "%demo.value")
    }
    None => assert_true(false)
  }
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
  // 消费包一侧重建出的声明保留原语符号，供降级分派读取。
  let mut intrinsic_seen = false
  let mut extern_seen = false
  for item in modules[0].packages[0].items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => {
        assert_eq(decl.intrinsic, Some("%demo.value"))
        match decl.extern_name {
          Some(name) => {
            assert_eq(name.symbol, "%demo.value")
            extern_seen = true
          }
          None => assert_true(false)
        }
        intrinsic_seen = true
      }
      _ => ()
    }
  }
  assert_true(intrinsic_seen)
  assert_true(extern_seen)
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
      intrinsic: None,
      extern_name: None,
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
