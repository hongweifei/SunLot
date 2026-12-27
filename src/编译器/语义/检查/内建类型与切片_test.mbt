// SunLot 语义层 · 职责：FixedArray、V128、数组视图切片与静态内建调用测试。

///|
/// 构造静态类型限定调用，例如 FixedArray::make(3, 1) 或 V128::splat(0)。
fn it_static_call(
  type_name : String,
  method_name : String,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let callee = @ast.expr(
    @ast.ExprKind::Member(@ast.MemberExpr::{
      object: expr_var(type_name, meta),
      member_name: method_name,
      meta: meta,
    }),
    meta,
  )
  @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: callee,
      args: args,
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
}

///|
/// 构造带参数标签的方法调用表达式。
fn it_labelled_method_call(
  receiver : @ast.Expr,
  method_name : String,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let callee = @ast.expr(
    @ast.ExprKind::Member(@ast.MemberExpr::{
      object: receiver,
      member_name: method_name,
      meta: meta,
    }),
    meta,
  )
  let optionals : Array[Bool] = []
  for _ in 0..<args.length() {
    optionals.push(false)
  }
  @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: callee,
      args: args,
      arg_labels: labels,
      arg_optionals: optionals,
      style: @ast.CallStyle::Method,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
}

///|
/// 构造数组视图切片表达式。
fn it_slice(
  object : @ast.Expr,
  start_index : @ast.Expr?,
  end_index : @ast.Expr?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  @ast.expr(
    @ast.ExprKind::Slice(@ast.SliceExpr::{
      object: object,
      start_index: start_index,
      end_index: end_index,
      meta: meta,
    }),
    meta,
  )
}

///|
/// 构造返回空值的测试主函数。
fn it_main_function(stmts : Array[@ast.Stmt], meta : @ast.NodeMeta) -> @ast.TopItem {
  fn_top(
    "主程序",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block(stmts, meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
}

test "数组视图切片与定长数组和向量内建类型通过检查" {
  let meta = sun_meta(1)
  let values = expr_var("values", meta)
  let array_lit = @ast.expr(
    @ast.ExprKind::ArrayLiteral(@ast.ArrayLiteral::{
      elements: [expr_int(1, meta), expr_int(2, meta), expr_int(3, meta)],
      is_fixed: false,
      meta: meta,
    }),
    meta,
  )
  let view_type = type_named_args(
    "ArrayView",
    [type_named("Int32", meta)],
    meta,
  )
  let fixed_type = type_named_args(
    "FixedArray",
    [type_named("Int32", meta)],
    meta,
  )
  let body = block(
    [
      stmt_var("values", false, None, array_lit, meta),
      stmt_var("视图", false, Some(view_type), it_slice(
        values, None, Some(expr_int(2, meta)), meta,
      ), meta),
      stmt_var("视图长度", false, None, dc_method_call(
        expr_var("视图", meta), "length", [], meta,
      ), meta),
      stmt_var("固定表", false, Some(fixed_type), it_static_call(
        "FixedArray", "make", [expr_int(3, meta), expr_int(1, meta)], meta,
      ), meta),
      stmt_var("固定表长度", false, None, dc_method_call(
        expr_var("固定表", meta), "length", [], meta,
      ), meta),
      stmt_var("向量", false, Some(type_named("V128", meta)), it_static_call(
        "V128", "splat", [expr_int(0, meta)], meta,
      ), meta),
    ],
    meta,
  )
  expect_ok(module_with([
    fn_top(
      "主程序",
      @ast.FunctionKind::Normal,
      [],
      Some(type_unit(meta)),
      Some(body),
      @ast.Visibility::Public,
      None,
      meta,
    ),
  ]))
}

test "字节串与文本切片产生只读视图" {
  let meta = sun_meta(1)
  let bytes = expr_var("字节数据", meta)
  let bytes_lit = @ast.expr(
    @ast.ExprKind::Literal(@ast.Literal::Bytes("AB")),
    meta,
  )
  let text_value = expr_text("甲乙", meta)
  let body = block(
    [
      stmt_var("字节数据", false, Some(type_named("Bytes", meta)), bytes_lit, meta),
      stmt_var(
        "字节视图",
        false,
        Some(type_named("BytesView", meta)),
        it_slice(bytes, Some(expr_int(0, meta)), None, meta),
        meta,
      ),
      stmt_var(
        "文本视图",
        false,
        Some(type_named("StringView", meta)),
        it_slice(text_value, None, Some(expr_int(1, meta)), meta),
        meta,
      ),
      stmt_var("字节视图长度", false, None, dc_method_call(
        expr_var("字节视图", meta), "length", [], meta,
      ), meta),
      stmt_var("文本视图长度", false, None, dc_method_call(
        expr_var("文本视图", meta), "length", [], meta,
      ), meta),
    ],
    meta,
  )
  expect_ok(module_with([
    fn_top(
      "主程序",
      @ast.FunctionKind::Normal,
      [],
      Some(type_unit(meta)),
      Some(body),
      @ast.Visibility::Public,
      None,
      meta,
    ),
  ]))
}

test "字节串自数组接受表与定长表实参" {
  let meta = sun_meta(1)
  let fixed_type = type_named_args(
    "FixedArray",
    [type_named("字节", meta)],
    meta,
  )
  let array_type = type_named_args(
    "Array",
    [type_named("字节", meta)],
    meta,
  )
  let array_value = @ast.expr(
    @ast.ExprKind::ArrayLiteral(@ast.ArrayLiteral::{
      elements: [
        expr_lit(@ast.Literal::Byte(65), meta),
        expr_lit(@ast.Literal::Byte(66), meta),
      ],
      is_fixed: false,
      meta: meta,
    }),
    meta,
  )
  let body = block(
    [
      stmt_var(
        "定长字节",
        false,
        Some(fixed_type),
        it_static_call(
          "FixedArray",
          "make",
          [expr_int(3, meta), expr_lit(@ast.Literal::Byte(65), meta)],
          meta,
        ),
        meta,
      ),
      stmt_var(
        "定长字节串",
        false,
        Some(type_named("字节串", meta)),
        it_static_call(
          "Bytes",
          "from_array",
          [expr_var("定长字节", meta)],
          meta,
        ),
        meta,
      ),
      stmt_var("表字节", false, Some(array_type), array_value, meta),
      stmt_var(
        "表字节串",
        false,
        Some(type_named("字节串", meta)),
        it_static_call(
          "Bytes",
          "from_array",
          [expr_var("表字节", meta)],
          meta,
        ),
        meta,
      ),
    ],
    meta,
  )
  expect_ok(module_with([it_main_function(body.stmts, meta)]))
}

test "向量与视图内建调用拒绝错误实参" {
  let meta = sun_meta(1)
  let invalid_vector = fn_top(
    "主程序",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block([
      stmt_var(
        "向量",
        false,
        Some(type_named("V128", meta)),
        expr_text("文本", meta),
        meta,
      ),
    ], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([invalid_vector]), SE_TYPE_MISMATCH)
  let invalid_splat = fn_top(
    "主程序",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block([
      stmt_var(
        "向量",
        false,
        Some(type_named("V128", meta)),
        it_static_call("V128", "splat", [expr_text("文本", meta)], meta),
        meta,
      ),
    ], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([invalid_splat]), SE_TYPE_MISMATCH)
  let invalid_slice = fn_top(
    "主程序",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block([
      stmt_var(
        "结果",
        false,
        None,
        it_slice(expr_int(1, meta), None, None, meta),
        meta,
      ),
    ], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([invalid_slice]), SE_TYPE_MISMATCH)
}

///|
/// 覆盖内建类型解析、静态方法与视图方法登记。
test "类型限定构造子成员调用不按值名称解析" {
  let meta = mb_meta(1)
  let shape_enum = enum_top(
    "T形状",
    [
      variant_tuple("V圆形", [type_named("Int32", meta)], meta),
      variant_tuple(
        "V矩形",
        [type_named("Int32", meta), type_named("Int32", meta)],
        meta,
      ),
    ],
    @ast.Visibility::PublicAll,
    meta,
  )
  let callee = expr_member(expr_var("T形状", meta), "V圆形", meta)
  let value = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: callee,
      args: [expr_int(3, meta)],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Constructor,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
  let main = fn_top(
    "主程序",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block([
      stmt_var(
        "形状值", true, Some(type_named("T形状", meta)), value, meta,
      ),
    ], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_ok(module_with([shape_enum, main]))
}

test "静态定长数组调用输出内建标识与元素类型" {
  let meta = mb_meta(1)
  let fixed_type = type_named_args(
    "FixedArray",
    [type_named("Int32", meta)],
    meta,
  )
  let main = fn_top(
    "主程序",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block([
      stmt_var(
        "固定表",
        false,
        Some(fixed_type),
        it_static_call(
          "FixedArray", "make", [expr_int(3, meta), expr_int(1, meta)], meta,
        ),
        meta,
      ),
    ], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let output = dc_analyze([main])
  let mut found = false
  for node in output.checked_declarations.nodes {
    match node.call_resolution() {
      Some(resolution) => if resolution.callee_symbol_key == "%fixedarray.make" {
        assert_eq(type_text(node.ty), "定长表[整数]")
        found = true
      }
      None => ()
    }
  }
  assert_eq(found, true)
}

test "语义输出类型表登记视图与向量内建类型" {
  let output = dc_analyze([])
  match output.type_table.get("V128") {
    Some(ty) => assert_eq(type_text(ty), "128 位向量")
    None => abort("类型表缺少 V128")
  }
  match output.type_table.get("ArrayView") {
    Some(ty) => assert_eq(type_text(ty), "表视图[T]")
    None => abort("类型表缺少 ArrayView")
  }
  match output.type_table.get("ArrayViewMut") {
    Some(ty) => assert_eq(type_text(ty), "可变表视图[T]")
    None => abort("类型表缺少 ArrayViewMut")
  }
  match output.type_table.get("BytesView") {
    Some(ty) => assert_eq(type_text(ty), "字节视图")
    None => abort("类型表缺少 BytesView")
  }
}

test "内建类型与内建方法登记覆盖新类型" {
  assert_eq(resolve_builtin_scalar_type("V128"), Some(V128))
  assert_eq(resolve_builtin_scalar_type("BytesView"), Some(BytesView))
  assert_eq(resolve_builtin_scalar_type("StringView"), Some(StringView))
  assert_eq(resolve_builtin_generic("ArrayView"), Some(BuiltinGeneric::ArrayViewKind))
  assert_eq(resolve_builtin_generic("ArrayViewMut"), Some(BuiltinGeneric::ArrayViewMutKind))
  assert_eq(resolve_builtin_generic("MutArrayView"), Some(BuiltinGeneric::ArrayViewMutKind))
  assert_eq(resolve_builtin_function("FixedArray::make"), Some(BuiltinFunction::FixedArrayMake))
  assert_eq(resolve_builtin_function("V128::splat"), Some(BuiltinFunction::V128Splat))
  assert_eq(resolve_builtin_function("%arrayview.get"), Some(BuiltinFunction::ArrayViewGet))
  assert_eq(resolve_builtin_function("%mutarrayview.set"), Some(BuiltinFunction::MutArrayViewSet))
  assert_eq(resolve_builtin_method("表视图", "length"), Some(BuiltinFunction::ArrayViewLength))
  assert_eq(resolve_builtin_method("可变表视图", "set"), Some(BuiltinFunction::MutArrayViewSet))
  match lookup_builtin_type_rule("%fixedarray.make") {
    Some(rule) => {
      assert_eq(rule.params, "整数, T")
      assert_eq(rule.result, "定长表[T]")
      assert_eq(rule.error_effect, false)
    }
    None => abort("定长数组新建规则缺失")
  }
  match lookup_builtin_type_rule("%arrayview.unsafe_get") {
    Some(rule) => assert_eq(rule.error_effect, true)
    None => abort("表视图越界读取规则缺失")
  }
  match lookup_builtin_type_rule("%mutarrayview.set") {
    Some(rule) => assert_eq(rule.error_effect, true)
    None => abort("可变表视图写入规则缺失")
  }
  match lookup_builtin_type_rule("V128::splat") {
    Some(rule) => {
      assert_eq(rule.params, "数值")
      assert_eq(rule.result, "128 位向量")
    }
    None => abort("向量广播规则缺失")
  }
}

test "向量构造与广播内建函数可作为函数值使用" {
  let meta = sun_meta(1)
  let make_type = @ast.TypeExpr::{
    kind: @ast.TypeKind::Function(
      [type_named("Int64", meta), type_named("Int64", meta)],
      Some(type_named("V128", meta)),
      None,
    ),
    meta: meta,
  }
  let splat_type = @ast.TypeExpr::{
    kind: @ast.TypeKind::Function([type_named("Double", meta)], Some(type_named("V128", meta)), None),
    meta: meta,
  }
  let stmts = [
    stmt_var("构造", false, Some(make_type), expr_var("V128::make", meta), meta),
    stmt_var("广播", false, Some(splat_type), expr_var("V128::splat", meta), meta),
  ]
  expect_ok(module_with([it_main_function(stmts, meta)]))
}

test "数值标量方法的通用类型规则" {
  let meta = sun_meta(1)
  // 正例：按接收者类别允许转换、按位重解释与位运算方法。
  let positive : Array[(String, String, String)] = [
    ("Int32", "to_byte", "Byte"),
    ("Int32", "to_uint64", "UInt64"),
    ("Int32", "reinterpret_as_uint", "UInt32"),
    ("UInt32", "to_byte", "Byte"),
    ("UInt32", "to_uint16", "UInt16"),
    ("UInt32", "reinterpret_as_int", "Int32"),
    ("Int64", "reinterpret_as_uint64", "UInt64"),
    ("Int64", "to_uint", "UInt32"),
    ("Float", "to_uint64", "UInt64"),
    ("Float", "to_uint", "UInt32"),
    ("Float", "to_double", "Double"),
    ("Float", "reinterpret_as_uint", "UInt32"),
    ("Double", "reinterpret_as_uint64", "UInt64"),
    ("Bool", "to_int", "Int32"),
    ("Int16", "to_double", "Double"),
  ]
  for item in positive {
    let source_expr = if item.0 == "Float" || item.0 == "Double" {
      expr_lit(@ast.Literal::Float(1.5), meta)
    } else if item.0 == "Int64" {
      expr_lit(@ast.Literal::Int64(-1L), meta)
    } else if item.0 == "UInt32" {
      expr_lit(@ast.Literal::UInt(1), meta)
    } else if item.0 == "Bool" {
      expr_lit(@ast.Literal::Bool(true), meta)
    } else if item.0 == "Char" {
      expr_lit(@ast.Literal::Char('A'), meta)
    } else if item.0 == "Int16" {
      expr_lit(@ast.Literal::Int(1), meta)
    } else {
      expr_lit(@ast.Literal::Int(-1), meta)
    }
    let call = dc_method_call(expr_var("源", meta), item.1, [], meta)
    let stmts : Array[@ast.Stmt] = [
      stmt_var("源", false, Some(type_named(item.0, meta)), source_expr, meta),
      stmt_var("结果", false, Some(type_named(item.2, meta)), call, meta),
    ]
    expect_ok(module_with([
      fn_top("主程序", @ast.FunctionKind::Normal, [], Some(type_unit(meta)),
        Some(block(stmts, meta)), @ast.Visibility::Public, None, meta),
    ]))
  }
  // 负例：宽度不一致的按位重解释与不存在的转换必须被拒绝。
  let negative : Array[(String, String)] = [
    ("Int32", "reinterpret_as_uint64"),
    ("Float", "reinterpret_as_uint64"),
    ("Float", "to_byte"),
    ("Int32", "to_float"),
    ("Float", "reinterpret_as_int64"),
  ]
  for item in negative {
    let source_expr = if item.0 == "Float" {
      expr_lit(@ast.Literal::Float(1.5), meta)
    } else {
      expr_lit(@ast.Literal::Int(-1), meta)
    }
    let call = dc_method_call(expr_var("源", meta), item.1, [], meta)
    let stmts : Array[@ast.Stmt] = [
      stmt_var("源", false, Some(type_named(item.0, meta)), source_expr, meta),
      stmt_var("结果", false, None, call, meta),
    ]
    expect_error(module_with([
      fn_top("主程序", @ast.FunctionKind::Normal, [], Some(type_unit(meta)),
        Some(block(stmts, meta)), @ast.Visibility::Public, None, meta),
    ]), SE_UNSUPPORTED)
  }
}

///|
/// 标量方法测试的统一主函数包装与正负断言。
fn it_scalar_check(
  stmts : Array[@ast.Stmt],
  expect_success : Bool,
  code : String,
  meta : @ast.NodeMeta,
) -> Unit {
  let modules = module_with([
    fn_top("主程序", @ast.FunctionKind::Normal, [], Some(type_unit(meta)),
      Some(block(stmts, meta)), @ast.Visibility::Public, None, meta),
  ])
  if expect_success {
    expect_ok(modules)
  } else {
    expect_error(modules, code)
  }
}

test "浮点标量方法允许与整数取负拒绝" {
  let meta = sun_meta(1)
  let unary_float : Array[(String, String, String)] = [
    ("Float", "round", "Float"),
    ("Double", "round", "Double"),
    ("Float", "signum", "Float"),
    ("Double", "signum", "Double"),
    ("Float", "is_pos_inf", "Bool"),
    ("Float", "is_neg_inf", "Bool"),
    ("Float", "to_be_bytes", "Bytes"),
    ("Float", "to_le_bytes", "Bytes"),
    ("Double", "is_pos_inf", "Bool"),
    ("Double", "is_neg_inf", "Bool"),
  ]
  for item in unary_float {
    let ty = item.0
    let lit = expr_lit(@ast.Literal::Float(1.5), meta)
    let call = dc_method_call(expr_var("源", meta), item.1, [], meta)
    it_scalar_check([
      stmt_var("源", false, Some(type_named(ty, meta)), lit, meta),
      stmt_var("结果", false, Some(type_named(item.2, meta)), call, meta),
    ], true, "", meta)
  }
  let binary_float : Array[String] = [
    "mod", "add", "sub", "mul", "div", "total_compare",
  ]
  for method in binary_float {
    let lit = expr_lit(@ast.Literal::Float(1.5), meta)
    let other = expr_lit(@ast.Literal::Float(2.5), meta)
    let call = dc_method_call(expr_var("源", meta), method, [other], meta)
    it_scalar_check([
      stmt_var("源", false, Some(type_named("Double", meta)), lit, meta),
      stmt_var("结果", false, None, call, meta),
    ], true, "", meta)
  }
  // 标签参数：clamp(min~, max~)、lerp(target~, t~) 必须按标签传入。
  let labelled_positive : Array[(String, String, Array[String?])] = [
    ("clamp", "Float", [Some("min"), Some("max")]),
    ("clamp", "Double", [Some("min"), Some("max")]),
    ("lerp", "Float", [Some("target"), Some("t")]),
    ("lerp", "Double", [Some("target"), Some("t")]),
  ]
  for item in labelled_positive {
    let ty = item.1
    let first = expr_lit(@ast.Literal::Float(0.0), meta)
    let second = expr_lit(@ast.Literal::Float(2.0), meta)
    let lit = expr_lit(@ast.Literal::Float(1.5), meta)
    let call = it_labelled_method_call(
      expr_var("源", meta), item.0, [first, second], item.2, meta,
    )
    it_scalar_check([
      stmt_var("源", false, Some(type_named(ty, meta)), lit, meta),
      stmt_var("结果", false, None, call, meta),
    ], true, "", meta)
  }
  // is_close 支持 1 个位置实参并省略两个默认标签参数。
  let is_close_ok = it_labelled_method_call(
    expr_var("源", meta), "is_close",
    [expr_lit(@ast.Literal::Float(1.5), meta)], [None], meta,
  )
  it_scalar_check([
    stmt_var(
      "源", false, Some(type_named("Float", meta)),
      expr_lit(@ast.Literal::Float(1.5), meta), meta,
    ),
    stmt_var("结果", false, Some(type_named("Bool", meta)), is_close_ok, meta),
  ], true, "", meta)
  // 整数取负需等待整数接收者方法的降级支持，语义层不得提前允许。
  // 负例。
  let lit = expr_lit(@ast.Literal::Float(1.5), meta)
  let positional_clamp = dc_method_call(
    expr_var("源", meta), "clamp",
    [expr_lit(@ast.Literal::Float(0.0), meta),
     expr_lit(@ast.Literal::Float(2.0), meta)], meta,
  )
  it_scalar_check([
    stmt_var("源", false, Some(type_named("Float", meta)), lit, meta),
    stmt_var("结果", false, None, positional_clamp, meta),
  ], false, SE_ARGUMENT_COUNT, meta)
  let unknown_label = it_labelled_method_call(
    expr_var("源", meta), "clamp",
    [expr_lit(@ast.Literal::Float(0.0), meta),
     expr_lit(@ast.Literal::Float(2.0), meta)],
    [Some("min"), Some("high")], meta,
  )
  it_scalar_check([
    stmt_var("源", false, Some(type_named("Double", meta)), lit, meta),
    stmt_var("结果", false, None, unknown_label, meta),
  ], false, SE_ARGUMENT_COUNT, meta)
  let missing_label = it_labelled_method_call(
    expr_var("源", meta), "clamp",
    [expr_lit(@ast.Literal::Float(0.0), meta)], [Some("min")], meta,
  )
  it_scalar_check([
    stmt_var("源", false, Some(type_named("Float", meta)), lit, meta),
    stmt_var("结果", false, None, missing_label, meta),
  ], false, SE_ARGUMENT_COUNT, meta)
  let wrong_arg = dc_method_call(
    expr_var("源", meta), "add",
    [expr_text("x", meta)], meta,
  )
  it_scalar_check([
    stmt_var("源", false, Some(type_named("Float", meta)), lit, meta),
    stmt_var("结果", false, None, wrong_arg, meta),
  ], false, SE_TYPE_MISMATCH, meta)
  let round_with_arg = dc_method_call(
    expr_var("源", meta), "round",
    [expr_lit(@ast.Literal::Float(1.0), meta)], meta,
  )
  it_scalar_check([
    stmt_var("源", false, Some(type_named("Float", meta)), lit, meta),
    stmt_var("结果", false, None, round_with_arg, meta),
  ], false, SE_ARGUMENT_COUNT, meta)
  let unsupported : Array[(String, String, String)] = [
    ("UInt32", "neg", "1U"),
    ("Byte", "neg", "1"),
    ("Int16", "neg", "1"),
    ("Float", "unknown_method", "1.5"),
  ]
  for item in unsupported {
    let source_expr = if item.0 == "UInt32" {
      expr_lit(@ast.Literal::UInt(1), meta)
    } else if item.0 == "Float" {
      expr_lit(@ast.Literal::Float(1.5), meta)
    } else {
      expr_lit(@ast.Literal::Int(1), meta)
    }
    let call = dc_method_call(expr_var("源", meta), item.1, [], meta)
    it_scalar_check([
      stmt_var("源", false, Some(type_named(item.0, meta)), source_expr, meta),
      stmt_var("结果", false, None, call, meta),
    ], false, SE_UNSUPPORTED, meta)
  }
}

test "十六进制浮点与宽整数字面量按期望类型检查" {
  let meta = sun_meta(1)
  let stmts : Array[@ast.Stmt] = [
    stmt_var(
      "宽无符号",
      false,
      Some(type_named("UInt64", meta)),
      expr_lit(@ast.Literal::UInt64(0xFFFF_FFFF_0000_0000UL), meta),
      meta,
    ),
    stmt_var(
      "最大无符号",
      false,
      Some(type_named("UInt64", meta)),
      expr_lit(@ast.Literal::UInt64(18446744073709551615UL), meta),
      meta,
    ),
    stmt_var(
      "最大有符号",
      false,
      Some(type_named("Int64", meta)),
      expr_lit(@ast.Literal::Int64(9223372036854775807L), meta),
      meta,
    ),
    stmt_var(
      "十六进制双精度",
      false,
      Some(type_named("Double", meta)),
      expr_lit(@ast.Literal::Float(3.0), meta),
      meta,
    ),
    stmt_var(
      "十六进制单精度",
      false,
      Some(type_named("Float", meta)),
      expr_lit(@ast.Literal::Float(0.125), meta),
      meta,
    ),
  ]
  expect_ok(module_with([
    fn_top(
      "主程序",
      @ast.FunctionKind::Normal,
      [],
      Some(type_unit(meta)),
      Some(block(stmts, meta)),
      @ast.Visibility::Public,
      None,
      meta,
    ),
  ]))
}
