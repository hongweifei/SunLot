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
  assert_eq(function_summary.param_kinds[0], "optional")
  assert_eq(function_summary.param_kinds[1], "labelled")
  assert_eq(function_summary.param_kinds[2], "labelled")
  match function_summary.param_types[0] {
    @sem.Type::Option(_) => ()
    _ => abort("可选参数应包装为 Option 类型")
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
