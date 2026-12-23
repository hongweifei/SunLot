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
