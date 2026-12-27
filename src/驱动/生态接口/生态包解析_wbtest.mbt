test "mbti 接口摘要解析标签、可选参数与外部特质" {
  let text =
    "package \"moonbitlang/core/sample\"\n" +
    "import {\n  \"moonbitlang/core/builtin\",\n}\n" +
    "pub fn pick(x? : Int32, y~ : Bool, z~ : Int32) -> Int32\n" +
    "pub impl Show for Int32\n"
  let (parsed, reports) = @mbti_parser.parse_string(text, name="sample.mbti")
  assert_eq(reports.length(), 0)
  let summary = try mbti_to_summary("moonbitlang/core/sample", parsed) catch {
    _ => abort("接口摘要解析失败")
  }
  assert_eq(summary.functions.length(), 1)
  let function_summary = summary.functions[0]
  assert_eq(function_summary.name, "pick")
  assert_eq(function_summary.param_labels.length(), 3)
  assert_eq(function_summary.param_labels[0], Some("x"))
  assert_eq(function_summary.param_labels[1], Some("y"))
  assert_eq(function_summary.param_labels[2], Some("z"))
  assert_eq(function_summary.param_kinds[0], "optional")
  assert_eq(function_summary.param_kinds[1], "labelled")
  assert_eq(function_summary.param_kinds[2], "labelled")
  // `.mbti` 的 `x? : Int32` 是调用点可选参数，形参承载类型为 Option[Int32]。
  match function_summary.param_types[0] {
    @sem.Type::Option(inner) =>
      match inner {
        @sem.Type::Int(_) => ()
        _ => abort("可选参数 Option 的内层类型应为 Int32")
      }
    _ => abort("可选参数类型应映射为 Option[Int32]")
  }
  assert_eq(summary.impls.length(), 1)
  assert_eq(summary.impls[0].trait_name, Some("Show"))
  assert_eq(
    summary.impls[0].trait_package, Some("moonbitlang/core/builtin"),
  )
}

///|
/// 当前核心接口形状回归：`int` 仅导出常量与废弃值，`result` 为空包；
/// 绝对值与结果构造子分别位于 builtin 的 Int32 方法及 Result 枚举中。
test "mbti 解析当前核心 int/result 接口与 builtin 方法形状" {
  let int_text =
    "// Generated using `moon info`, DON'T EDIT IT\n" +
    "package \"moonbitlang/core/int\"\n\n" +
    "// Values\n" +
    "pub const MAX_VALUE : Int32 = 2147483647\n\n" +
    "pub const MIN_VALUE : Int32 = -2147483648\n\n" +
    "#deprecated\n" +
    "pub let max_value : Int32\n\n" +
    "#deprecated\n" +
    "pub let min_value : Int32\n\n" +
    "// Errors\n\n// Types and methods\n\n// Type aliases\n\n// Traits\n"
  let (int_parsed, int_reports) = @mbti_parser.parse_string(
    int_text, name="int.mbti",
  )
  assert_eq(int_reports.length(), 0)
  let int_summary = try mbti_to_summary("moonbitlang/core/int", int_parsed) catch {
    _ => abort("当前核心 int 接口摘要解析失败")
  }
  assert_eq(int_summary.functions.length(), 0)
  assert_eq(int_summary.values.length(), 4)
  let mut has_max = false
  let mut has_min = false
  let mut has_deprecated_max = false
  let mut has_deprecated_min = false
  for value in int_summary.values {
    if value.name == "MAX_VALUE" {
      has_max = true
    }
    if value.name == "MIN_VALUE" {
      has_min = true
    }
    if value.name == "max_value" {
      has_deprecated_max = true
    }
    if value.name == "min_value" {
      has_deprecated_min = true
    }
  }
  assert_true(has_max && has_min && has_deprecated_max && has_deprecated_min)
  let result_text =
    "// Generated using `moon info`, DON'T EDIT IT\n" +
    "package \"moonbitlang/core/result\"\n\n" +
    "// Values\n\n// Errors\n\n// Types and methods\n\n" +
    "// Type aliases\n\n// Traits\n"
  let (result_parsed, result_reports) = @mbti_parser.parse_string(
    result_text, name="result.mbti",
  )
  assert_eq(result_reports.length(), 0)
  let result_summary = try mbti_to_summary(
    "moonbitlang/core/result", result_parsed,
  ) catch {
    _ => abort("当前核心 result 接口摘要解析失败")
  }
  assert_eq(result_summary.functions.length(), 0)
  assert_eq(result_summary.values.length(), 0)
  assert_eq(result_summary.types.length(), 0)
  let builtin_text =
    "// Generated using `moon info`, DON'T EDIT IT\n" +
    "package \"moonbitlang/core/builtin\"\n\n" +
    "// Types and methods\n" +
    "pub fn Int32::abs(Int32) -> Int32\n\n" +
    "pub(all) enum Result[T, E] {\n  Err(E)\n  Ok(T)\n}\n"
  let (builtin_parsed, builtin_reports) = @mbti_parser.parse_string(
    builtin_text, name="builtin.mbti",
  )
  assert_eq(builtin_reports.length(), 0)
  let builtin_summary = try mbti_to_summary(
    "moonbitlang/core/builtin", builtin_parsed,
  ) catch {
    _ => abort("当前核心 builtin 接口摘要解析失败")
  }
  let mut has_int_abs = false
  for implementation in builtin_summary.impls {
    for method in implementation.methods {
      if method.name == "abs" {
        has_int_abs = true
      }
    }
  }
  assert_true(has_int_abs)
  let mut result_type_leaked = false
  for ty in builtin_summary.types {
    if ty.name == "Result" {
      result_type_leaked = true
    }
  }
  assert_true(!result_type_leaked)
}

///|
test "mbti 保留派生名、实现类型参数、方法与错误效应" {
  let text =
    "package \"moonbitlang/core/sample\"\n" +
    "import {\n  \"moonbitlang/core/builtin\",\n  \"moonbitlang/core/debug\",\n}\n" +
    "#derive(Eq, @debug.Debug)\n" +
    "pub(all) struct Box[T](T)\n" +
    "pub fn[T : Compare] Box::compare(Box[T], Box[T]) -> Int32\n" +
    "pub impl[T : Compare] Compare for Box[T]\n" +
    "pub trait Ordered : Eq {\n" +
    "  fn less(Self, Self) -> Bool\n" +
    "}\n" +
    "pub fn fetch(x~ : Int32, y? : Bool) -> Int32 raise\n"
  let (parsed, reports) = @mbti_parser.parse_string(text, name="sample.mbti")
  assert_eq(reports.length(), 0)
  let summary = try mbti_to_summary("moonbitlang/core/sample", parsed) catch {
    _ => abort("接口摘要解析失败")
  }
  assert_eq(@iface.validate_interface_summary(summary).length(), 0)
  assert_eq(summary.types[0].derives, ["Eq", "debug::Debug"])
  let fetch = summary.functions[0]
  assert_eq(fetch.param_labels, [Some("x"), Some("y")])
  assert_eq(fetch.param_kinds, ["labelled", "optional"])
  assert_eq(fetch.error_effects.length(), 1)
  match fetch.error_effects[0] {
    @sem.Type::ErrorType => ()
    _ => abort("默认 raise 应保留 ErrorType 错误效应")
  }
  let mut found_impl_type_params = false
  let mut found_method = false
  let mut found_inherent_method = false
  for implementation in summary.impls {
    if implementation.type_params == ["T"] {
      found_impl_type_params = true
    }
    if implementation.trait_name == Some("Compare") &&
      implementation.type_params == ["T"] {
      assert_eq(
        implementation.trait_package, Some("moonbitlang/core/builtin"),
      )
    }
    for method in implementation.methods {
      if method.name == "compare" {
        found_method = true
        assert_eq(method.param_kinds, ["positional", "positional"])
      }
      if method.name == "compare" && implementation.trait_name is None {
        found_inherent_method = true
      }
    }
  }
  assert_true(found_impl_type_params)
  assert_true(found_method)
  assert_true(found_inherent_method)
  let trait_summary = summary.traits[0]
  assert_eq(trait_summary.name, "Ordered")
  assert_eq(trait_summary.methods.length(), 1)
  assert_eq(trait_summary.methods[0].param_kinds, ["positional", "positional"])
  assert_true(trait_summary.signature.contains("Eq"))
}

///|
test "mbti 解析 raise 中的本包不透明错误类型" {
  let text =
    "package \"moonbitlang/core/sample\"\n" +
    "import {\n  \"moonbitlang/core/builtin\",\n}\n" +
    "pub fn parse(StringView) -> Int32 raise ParserError\n" +
    "type ParserError\n" +
    "pub fn ParserError::to_string(Self) -> String\n"
  let (parsed, reports) = @mbti_parser.parse_string(text, name="sample.mbti")
  assert_eq(reports.length(), 0)
  let summary = try mbti_to_summary("moonbitlang/core/sample", parsed) catch {
    _ => abort("接口摘要解析失败")
  }
  assert_eq(@iface.validate_interface_summary(summary).length(), 0)
  let parse_fn = summary.functions[0]
  assert_eq(parse_fn.error_effects.length(), 1)
  match parse_fn.error_effects[0] {
    @sem.Type::NamedError(id) => assert_eq(id.name, "ParserError")
    _ => abort("raise 的本包错误类型应解析为 NamedError")
  }
  assert_eq(summary.error_types.length(), 1)
  assert_eq(summary.error_types[0].name, "ParserError")
}

///|
test "外部嵌套类型保留原始显示名与规范接收者基名" {
  let text =
    "package \"moonbitlang/core/debug\"\n" +
    "import {\n  \"moonbitlang/core/builtin\",\n  \"moonbitlang/core/json\",\n}\n" +
    "pub impl Debug for @json.JsonDecodeError\n" +
    "type Repro\n" +
    "pub impl Debug for Repro\n"
  let (parsed, reports) = @mbti_parser.parse_string(text, name="debug.mbti")
  assert_eq(reports.length(), 0)
  let summary = try mbti_to_summary("moonbitlang/core/debug", parsed) catch {
    _ => abort("接口摘要解析失败")
  }
  let mut debug_json_target = false
  for implementation in summary.impls {
    if implementation.trait_name == Some("Debug") &&
      @sem.impl_receiver_base(implementation.for_type) == "JsonDecodeError" {
      match implementation.for_type {
        @sem.Type::Enum(id) =>
          if id.display_name == "JsonDecodeError" {
            debug_json_target = true
          }
        _ => ()
      }
    }
  }
  assert_true(debug_json_target)
  let mut opaque_single_arity = 0
  for item in summary.types {
    if item.kind == "不透明类型" && item.name.contains("Repro") {
      opaque_single_arity = opaque_single_arity + 1
    }
  }
  assert_eq(opaque_single_arity, 1)
}

test "mbti 跳过内建标量抽象声明并保留核心包同名记录类型" {
  let scalar_text =
    "package \"moonbitlang/core/int16\"\n" +
    "pub const MAX_VALUE : Int16 = 32767\n" +
    "pub type Int16\n"
  let (scalar_parsed, scalar_reports) = @mbti_parser.parse_string(
    scalar_text, name="int16.mbti",
  )
  assert_eq(scalar_reports.length(), 0)
  let scalar_summary = try mbti_to_summary(
    "moonbitlang/core/int16", scalar_parsed,
  ) catch {
    _ => abort("核心 int16 接口摘要解析失败")
  }
  match scalar_summary.values[0].ty {
    @sem.Type::Int(int_type) =>
      if int_type.width == @sem.IntWidth::Bits16 &&
        int_type.signedness == @sem.IntSignedness::Signed {
        ()
      } else {
        abort("Int16 应保持为有符号十六位内建标量")
      }
    _ => abort("Int16 应保持为有符号十六位内建标量")
  }
  let mut leaked = false
  for ty in scalar_summary.types {
    if ty.name == "Int16" {
      leaked = true
    }
  }
  assert_true(!leaked)
  let ref_text =
    "package \"moonbitlang/core/ref\"\n" +
    "pub(all) struct Ref[T] {\n  mut val : T\n}\n" +
    "pub fn[T] Ref::Ref(T) -> Self[T]\n"
  let (ref_parsed, ref_reports) = @mbti_parser.parse_string(
    ref_text, name="ref.mbti",
  )
  assert_eq(ref_reports.length(), 0)
  let ref_summary = try mbti_to_summary(
    "moonbitlang/core/ref", ref_parsed,
  ) catch {
    _ => abort("核心 ref 接口摘要解析失败")
  }
  assert_eq(ref_summary.types.length(), 1)
  assert_eq(ref_summary.types[0].name, "Ref")
  assert_eq(ref_summary.types[0].kind, "记录")
}

test "mbti 类型再导出登记为类型别名并保留内建容器形状" {
  let text =
    "package \"moonbitlang/core/sample\"\n" +
    "import {\n  \"moonbitlang/core/builtin\",\n}\n" +
    "pub fn make() -> ArrayView[Int32]\n" +
    "pub using @builtin {type ArrayView as View}\n"
  let (parsed, reports) = @mbti_parser.parse_string(text, name="sample.mbti")
  assert_eq(reports.length(), 0)
  let summary = try mbti_to_summary("moonbitlang/core/sample", parsed) catch {
    _ => abort("接口摘要解析失败")
  }
  assert_eq(@iface.validate_interface_summary(summary).length(), 0)
  let mut found_alias = false
  for ty in summary.types {
    if ty.name == "View" {
      found_alias = true
      assert_eq(ty.kind, "类型别名")
      match ty.alias_target {
        Some(@sem.Type::ArrayView(_)) => ()
        _ => abort("View 应指向内建数组视图类型")
      }
    }
  }
  assert_true(found_alias)
}
