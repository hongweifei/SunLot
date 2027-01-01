/// 生态源码默认参数元数据：字面量常量折叠与非字面量表达式保留。

fn default_meta() -> @ast.NodeMeta {
  @ast.meta("默认测试.mbt", @ast.SourceLang::MoonBit, 1, 1, 1, 1)
}

fn default_int_type() -> @ast.TypeExpr {
  {
    kind: @ast.TypeKind::Named("Int32", None, []),
    meta: default_meta(),
  }
}

fn default_param(name : String, value : @ast.Expr) -> @ast.Param {
  {
    name,
    pattern: None,
    type_expr: Some(default_int_type()),
    is_mut: false,
    kind: @ast.ParamKind::Default,
    label: Some(name),
    default_value: Some(value),
    meta: default_meta(),
  }
}

///|
test "生态源码默认参数：常量初值与字面量折叠为静态默认值" {
  let meta = default_meta()
  let items : Array[@ast.TopItem] = [
    {
      kind: @ast.TopItemKind::VarDecl({
        name: "base",
        pattern: None,
        type_expr: Some(default_int_type()),
        value: Some({
          kind: @ast.ExprKind::Literal(@ast.Literal::Int(5)),
          meta,
        }),
        is_mut: false,
        visibility: @ast.Visibility::Public,
        meta,
      }),
      meta,
    },
  ]
  let constants = collect_default_constants(items)
  match constants.get("base") {
    Some(@sem.LinkedDefaultValue::Int(value)) => assert_eq(value, 5L)
    _ => abort("顶层不可变初值应参与常量折叠")
  }
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Binary({
      op: @ast.BinaryOp::Add,
      left: { kind: @ast.ExprKind::Var("base"), meta },
      right: { kind: @ast.ExprKind::Literal(@ast.Literal::Int(1)), meta },
      meta,
    }),
    meta,
  }
  let decl : @ast.FunctionDecl = {
    name: "sum",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [default_param("y", expr)],
    return_type: Some(default_int_type()),
    body: None,
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta,
  }
  let (labels, kinds, defaults, exprs) = source_param_metadata(decl, constants)
  assert_eq(labels, [Some("y")])
  assert_eq(kinds, ["default"])
  match defaults[0] {
    Some(@sem.LinkedDefaultValue::Int(value)) => assert_eq(value, 6L)
    _ => abort("默认表达式应折叠为 6")
  }
  assert_true(exprs[0] is Some(_))
}

///|
test "生态源码默认参数：非字面量保留表达式且不伪造默认值" {
  let meta = default_meta()
  let call_expr : @ast.Expr = {
    kind: @ast.ExprKind::Call({
      callee: { kind: @ast.ExprKind::Var("compute"), meta },
      args: [],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [],
      meta,
    }),
    meta,
  }
  let decl : @ast.FunctionDecl = {
    name: "sum",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [default_param("y", call_expr)],
    return_type: Some(default_int_type()),
    body: None,
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta,
  }
  let (_, _, defaults, exprs) = source_param_metadata(decl, Map([]))
  assert_true(defaults[0] is None)
  assert_true(exprs[0] is Some(_))
}

///|
test "生态源码默认参数：位置与标签参数不携带默认元数据" {
  let meta = default_meta()
  let positional : @ast.Param = {
    name: "x",
    pattern: None,
    type_expr: Some(default_int_type()),
    is_mut: false,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta,
  }
  let labelled : @ast.Param = {
    name: "z",
    pattern: None,
    type_expr: Some(default_int_type()),
    is_mut: false,
    kind: @ast.ParamKind::Labelled,
    label: Some("z"),
    default_value: None,
    meta,
  }
  let decl : @ast.FunctionDecl = {
    name: "sum",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [positional, labelled],
    return_type: Some(default_int_type()),
    body: None,
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta,
  }
  let (labels, kinds, defaults, exprs) = source_param_metadata(decl, Map([]))
  assert_eq(labels, [None, Some("z")])
  assert_eq(kinds, ["positional", "labelled"])
  assert_true(defaults[0] is None && defaults[1] is None)
  assert_true(exprs[0] is None && exprs[1] is None)
}
