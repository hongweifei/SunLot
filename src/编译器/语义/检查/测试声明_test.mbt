// SunLot 语义层 · 职责：测试声明检查与过滤行为测试。

///|
/// 判断测试声明检查结果是否包含指定名称。
fn api_has_test(tests : Array[TestDeclarationSummary], name : String) -> Bool {
  let mut found = false
  for item in tests {
    if item.name == name {
      found = true
    }
  }
  found
}

///|
/// 查找测试声明检查结果。
fn api_find_test(
  tests : Array[TestDeclarationSummary],
  name : String,
) -> TestDeclarationSummary? {
  let mut found : TestDeclarationSummary? = None
  for item in tests {
    if item.name == name {
      found = Some(item)
    }
  }
  found
}

test "测试声明名称唯一性、语句组与返回值约束" {
  let meta = sun_meta(1)
  let package_node = api_package_node("主包", [], meta)
  let normal_test = test_declaration_input(
    "加法交换律",
    block(
      [
        stmt_var("甲", true, Some(type_named("整数", meta)), expr_int(2, meta), meta),
        stmt_display(
          [
            expr_call(
              "assert_true",
              [
                expr_binary(
                  @ast.BinaryOp::Eq,
                  expr_binary(
                    @ast.BinaryOp::Add,
                    expr_var("甲", meta),
                    expr_int(3, meta),
                    meta,
                  ),
                  expr_binary(
                    @ast.BinaryOp::Add,
                    expr_int(3, meta),
                    expr_var("甲", meta),
                    meta,
                  ),
                  meta,
                ),
              ],
              meta,
            ),
          ],
          meta,
        ),
      ],
      meta,
    ),
    meta,
  )
  let success_return_test = test_declaration_input(
    "输入校验",
    {
      stmts: [],
      tail: Some(expr_call(
        "成功",
        [expr_lit(@ast.Literal::Unit, meta)],
        meta,
      )),
      meta: meta,
    },
    meta,
  )
  let failure_return_test = test_declaration_input(
    "失败返回",
    {
      stmts: [],
      tail: Some(expr_call("失败", [expr_text("说明", meta)], meta)),
      meta: meta,
    },
    meta,
  )
  let explicit_unit_return_test = test_declaration_input(
    "显式返回空",
    block(
      [stmt_return(Some(expr_lit(@ast.Literal::Unit, meta)), meta)],
      meta,
    ),
    meta,
  )
  let ignored_test = test_declaration_input_marked(
    "忽略示例",
    IgnoreTest,
    ["快速", "自定义"],
    block([stmt_display([expr_int(1, meta)], meta)], meta),
    meta,
  )
  let expected_failure_test = test_declaration_input_marked(
    "除零处理",
    ExpectFailureTest,
    [],
    block(
      [
        @ast.stmt(
          @ast.StmtKind::Raise(expr_text("预期失败", meta)),
          meta,
        ),
      ],
      meta,
    ),
    meta,
  )
  let tests = [
    normal_test,
    success_return_test,
    failure_return_test,
    explicit_unit_return_test,
    ignored_test,
    expected_failure_test,
  ]
  let result = analyze_package_parts_with_tests(
    package_node,
    "示例",
    "主包",
    [],
    builtin_type_rules(),
    tests,
  )
  let output = match result {
    Ok(found) => found
    Err(diagnostics) => abort(
      "测试声明检查应通过，实际错误：" + diagnostics[0].code + " " +
      diagnostics[0].message,
    )
  }
  assert_eq(output.test_declarations.length(), 6)
  assert_eq(api_has_test(output.test_declarations, "加法交换律"), true)
  assert_eq(api_has_test(output.test_declarations, "输入校验"), true)
  assert_eq(api_has_test(output.test_declarations, "失败返回"), true)
  assert_eq(api_has_test(output.test_declarations, "显式返回空"), true)
  assert_eq(api_has_test(output.test_declarations, "忽略示例"), true)
  assert_eq(api_has_test(output.test_declarations, "除零处理"), true)
  match api_find_test(output.test_declarations, "忽略示例") {
    Some(item) => {
      assert_eq(item.marker, IgnoreTest)
      assert_eq(item.filter_names.length(), 3)
      assert_eq(item.filter_names.contains("忽略示例"), true)
      assert_eq(item.filter_names.contains("快速"), true)
      assert_eq(item.marker == ExpectFailureTest, false)
    }
    None => abort("缺少忽略测试记录")
  }
  match api_find_test(output.test_declarations, "除零处理") {
    Some(item) => {
      assert_eq(item.marker, ExpectFailureTest)
      assert_eq(item.effects.length(), 1)
    }
    None => abort("缺少期望失败测试记录")
  }
  match api_find_test(output.test_declarations, "加法交换律") {
    Some(item) => {
      assert_eq(item.marker, NormalTest)
      assert_eq(item.filter_names.length(), 1)
      assert_eq(item.filter_names[0], "加法交换律")
      match output.checked_declarations.find_node(item.root_node_id) {
        Some(node) => assert_eq(node.kind, "测试体")
        None => abort("缺少测试体根节点")
      }
    }
    None => abort("缺少普通测试记录")
  }
  let duplicate_result = analyze_package_parts_with_tests(
    package_node,
    "示例",
    "主包",
    [],
    builtin_type_rules(),
    [
      test_declaration_input("重复测试", block([], meta), meta),
      test_declaration_input("重复测试", block([], meta), meta),
    ],
  )
  match duplicate_result {
    Ok(_) => abort("重复测试名称应报错")
    Err(diagnostics) => {
      assert_eq(diagnostics[0].code, SE_DUPLICATE_DEFINITION)
    }
  }
  let empty_name_result = analyze_package_parts_with_tests(
    package_node,
    "示例",
    "主包",
    [],
    builtin_type_rules(),
    [test_declaration_input("   ", block([], meta), meta)],
  )
  match empty_name_result {
    Ok(_) => abort("空白测试名称应报错")
    Err(diagnostics) => {
      assert_eq(diagnostics[0].code, SE_DECLARATION)
    }
  }
  let bad_return_result = analyze_package_parts_with_tests(
    package_node,
    "示例",
    "主包",
    [],
    builtin_type_rules(),
    [
      test_declaration_input(
        "错误返回",
        {
          stmts: [],
          tail: Some(expr_int(1, meta)),
          meta: meta,
        },
        meta,
      ),
    ],
  )
  match bad_return_result {
    Ok(_) => abort("测试语句组返回整数应报错")
    Err(diagnostics) => {
      assert_eq(diagnostics[0].code, SE_TYPE_MISMATCH)
    }
  }
  let bad_explicit_return = analyze_package_parts_with_tests(
    package_node,
    "示例",
    "主包",
    [],
    builtin_type_rules(),
    [
      test_declaration_input(
        "错误显式返回",
        block([stmt_return(Some(expr_int(1, meta)), meta)], meta),
        meta,
      ),
    ],
  )
  match bad_explicit_return {
    Ok(_) => abort("测试体返回整数应报错")
    Err(diagnostics) => {
      assert_eq(diagnostics[0].code, SE_TYPE_MISMATCH)
    }
  }
}

test "统一语法树测试声明节点检查与公开排除" {
  let meta = sun_meta(1)
  let ast_test = @ast.TopItem::{
    kind: @ast.TopItemKind::Test(@ast.TestDecl::{
      name: "语法树测试",
      filter: @ast.TestFilter::{ ignored: false, expects_failure: false },
      body: block([stmt_display([expr_int(1, meta)], meta)], meta),
      meta: meta,
    }),
    meta: meta,
  }
  let package_node = api_package_node("主包", [ast_test], meta)
  let result = analyze_package_parts(
    package_node, "示例", "主包", [], builtin_type_rules(),
  )
  let output = match result {
    Ok(found) => found
    Err(diagnostics) => abort(
      "语法树测试声明检查应通过，实际错误：" + diagnostics[0].code + " " +
      diagnostics[0].message,
    )
  }
  assert_eq(output.test_declarations.length(), 1)
  assert_eq(output.test_declarations[0].name, "语法树测试")
  assert_eq(output.test_declarations[0].marker, NormalTest)
  assert_eq(output.interface_summary.functions.length(), 0)
  assert_eq(output.interface_summary.values.length(), 0)
  let invalid_filter_test = @ast.TopItem::{
    kind: @ast.TopItemKind::Test(@ast.TestDecl::{
      name: "互斥标记",
      filter: @ast.TestFilter::{ ignored: true, expects_failure: true },
      body: block([], meta),
      meta: meta,
    }),
    meta: meta,
  }
  let invalid_result = analyze_package_parts(
    api_package_node("主包", [invalid_filter_test], meta),
    "示例",
    "主包",
    [],
    builtin_type_rules(),
  )
  match invalid_result {
    Ok(_) => abort("同时标记忽略与期望失败应报错")
    Err(diagnostics) => {
      assert_eq(diagnostics[0].code, SE_DECLARATION)
    }
  }
}
