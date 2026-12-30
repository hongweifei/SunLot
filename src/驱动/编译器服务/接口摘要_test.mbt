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
test "接口摘要生成 SUNI2 文本并可往返解析" {
  let source = "公开平方函数接受甲（整数），返回类型为整数：\n" +
    "    返回甲乘甲。\n" +
    "私有加法函数接受甲（整数）、乙（整数），返回甲加乙。\n"
  let text = match interface_text_from_source("库.sun", source, "示例/库") {
    Ok(value) => value
    Err(diagnostics) => {
      abort("接口摘要分析失败：" + diagnostics[0].message)
    }
  }
  assert_eq(text.has_prefix("5:SUNI2\n"), true)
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
test "接口摘要构造链接签名保留参数标签、方法元数据与方法键" {
  let summary : @sem.InterfaceSummary = {
    module_name: "示例",
    package_name: "库",
    package_path: "示例/库",
    interface_version: "2",
    dependencies: [],
    functions: [{
      name: "调用",
      symbol_name: "调用",
      type_params: [],
      param_types: [@sem.Type::Int(@sem.IntType::{
        signedness: @sem.IntSignedness::Signed,
        width: @sem.IntWidth::Bits32,
      })],
      param_labels: [Some("flag")],
      param_kinds: ["default"],
      return_type: @sem.Type::Unit,
      error_effects: [@sem.Type::ErrorType],
      signature: "调用",
      intrinsic: None,
      extern_name: None,
    }],
    values: [],
    types: [],
    error_types: [],
    traits: [],
    impls: [{
      trait_name: None,
      trait_package: None,
      type_params: [],
      trait_arguments: [],
      for_type: @sem.Type::Text,
      methods: [{
        name: "长度",
        type_params: [],
        param_types: [@sem.Type::Text],
        param_labels: [None],
        param_kinds: ["positional"],
        return_type: @sem.Type::Int(@sem.IntType::{
          signedness: @sem.IntSignedness::Signed,
          width: @sem.IntWidth::Bits32,
        }),
        error_effects: [],
        signature: "长度",
        intrinsic: None,
        extern_name: None,
      }],
      signature: "固有实现",
    }],
    digest: "fnv1a64-0",
  }
  let signatures = match link_signatures_from_summary(summary) {
    Ok(value) => value
    Err(diagnostics) => abort("链接签名构造失败：" + diagnostics[0].message)
  }
  let call = match signatures.get("示例/库::调用") {
    Some(value) => value
    None => abort("缺少函数链接签名")
  }
  assert_eq(call.param_labels, [Some("flag")])
  assert_eq(call.param_kinds, ["default"])
  assert_eq(call.fallible, true)
  assert_eq(call.param_defaults.length(), 1)
  assert_true(call.param_defaults[0] is None)
  assert_true(call.param_default_exprs[0] is None)
  let method = match signatures.get("示例/库::#impl:String::长度") {
    Some(value) => value
    None => abort("缺少方法链接签名")
  }
  assert_eq(method.param_labels, [None])
  assert_eq(method.param_kinds, ["positional"])
}

///|
test "链接签名按规范接收者基名生成实现方法键" {
  let id : @sem.NamedTypeId = {
    pkg: "示例/库",
    name: "T盒",
    display_name: "盒",
  }
  let summary : @sem.InterfaceSummary = {
    module_name: "示例",
    package_name: "库",
    package_path: "示例/库",
    interface_version: "2",
    dependencies: [],
    functions: [],
    values: [],
    types: [],
    error_types: [],
    traits: [],
    impls: [
      {
        trait_name: None,
        trait_package: None,
        type_params: [],
        trait_arguments: [],
        for_type: @sem.Type::Int(@sem.IntType::{
          signedness: @sem.IntSignedness::Signed,
          width: @sem.IntWidth::Bits32,
        }),
        methods: [{
          name: "绝对值",
          type_params: [],
          param_types: [],
          param_labels: [],
          param_kinds: [],
          return_type: @sem.Type::Unit,
          error_effects: [],
          signature: "绝对值",
          intrinsic: None,
          extern_name: None,
        }],
        signature: "固有实现",
      },
      {
        trait_name: None,
        trait_package: None,
        type_params: [],
        trait_arguments: [],
        for_type: @sem.Type::ArrayViewMut(@sem.Type::Text),
        methods: [{
          name: "置",
          type_params: [],
          param_types: [],
          param_labels: [],
          param_kinds: [],
          return_type: @sem.Type::Unit,
          error_effects: [],
          signature: "置",
          intrinsic: None,
          extern_name: None,
        }],
        signature: "固有实现",
      },
      {
        trait_name: None,
        trait_package: None,
        type_params: [],
        trait_arguments: [],
        for_type: @sem.Type::Struct(id),
        methods: [{
          name: "读取",
          type_params: [],
          param_types: [],
          param_labels: [],
          param_kinds: [],
          return_type: @sem.Type::Unit,
          error_effects: [],
          signature: "读取",
          intrinsic: None,
          extern_name: None,
        }],
        signature: "固有实现",
      },
      {
        trait_name: None,
        trait_package: None,
        type_params: [],
        trait_arguments: [],
        for_type: @sem.Type::Tuple([@sem.Type::Text, @sem.Type::Unit]),
        methods: [{
          name: "比较",
          type_params: [],
          param_types: [],
          param_labels: [],
          param_kinds: [],
          return_type: @sem.Type::Unit,
          error_effects: [],
          signature: "比较",
          intrinsic: None,
          extern_name: None,
        }],
        signature: "固有实现",
      },
    ],
    digest: "fnv1a64-0",
  }
  let signatures = match link_signatures_from_summary(summary) {
    Ok(value) => value
    Err(diagnostics) => abort("链接签名构造失败：" + diagnostics[0].message)
  }
  assert_true(signatures.get("示例/库::#impl:Int32::绝对值") is Some(_))
  assert_true(signatures.get("示例/库::#impl:MutArrayView::置") is Some(_))
  assert_true(signatures.get("示例/库::#impl:盒::读取") is Some(_))
  assert_true(signatures.get("示例/库::#impl:Tuple2::比较") is Some(_))
}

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
