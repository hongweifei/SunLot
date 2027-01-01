/// 语义输出到中间表示降级单元测试。

fn lower_test_meta() -> @ast.NodeMeta {
  @ast.meta("测试.sun", @ast.SourceLang::SunLot, 1, 1, 1, 1)
}

fn lower_test_type(name : String) -> @ast.TypeExpr {
  { kind: @ast.TypeKind::Named(name, None, []), meta: lower_test_meta() }
}

///|
/// 测试用最小运行库声明：调用栈跟踪与诊断钩子。
fn lower_test_runtime_decl(name : String, params : Array[(String, String)], ret : String?) -> @ast.TopItem {
  let meta = lower_test_meta()
  let ast_params : Array[@ast.Param] = []
  for entry in params {
    let (param_name, ty_name) = entry
    ast_params.push({
      name: param_name,
      pattern: None,
      type_expr: Some(lower_test_type(ty_name)),
      is_mut: false,
      kind: @ast.ParamKind::Positional,
      label: None,
      default_value: None,
      meta,
    })
  }
  let return_type = match ret {
    Some(ty) => Some(lower_test_type(ty))
    None => None
  }
  { kind: @ast.TopItemKind::Function({
      name,
      kind: @ast.FunctionKind::Normal,
      type_params: [],
      params: ast_params,
      return_type,
      body: None,
      visibility: @ast.Visibility::Public,
      is_async: false,
      effect: None,
      extern_platform: None,
      extern_name: None,
      intrinsic: None,
      autofill_labels: [],
      meta,
    }), meta }
}

fn lower_test_runtime() -> Array[@ast.TopItem] {
  [
    lower_test_runtime_decl("运行库_设置位置", [
      ("文件", "文本"), ("行", "整数"), ("列", "整数"),
    ], Some("空")),
    lower_test_runtime_decl("运行库_调用栈进入", [("名称", "文本")], Some("空")),
    lower_test_runtime_decl("运行库_调用栈离开", [], Some("空")),
    lower_test_runtime_decl("运行库_运行错误于", [
      ("退出码", "整数"), ("代码", "文本"), ("文本", "文本"),
    ], Some("空")),
    lower_test_runtime_decl("运行库_资源不足", [("说明", "文本")], Some("空")),
    lower_test_runtime_decl("运行库_错误转文本", [("错误值", "地址")], Some("文本")),
    lower_test_runtime_decl("运行库_中止", [("消息", "文本")], Some("空")),
    lower_test_runtime_decl("运行库_未捕获错误", [("错误值", "地址")], Some("空")),
    lower_test_runtime_decl("写出错误", [("源文本", "文本")], Some("空")),
    lower_test_runtime_decl("写出错误文本", [("源文本", "文本")], Some("空")),
    lower_test_runtime_decl("写出换行到句柄", [("句柄", "整数")], Some("空")),
    lower_test_runtime_decl("运行库_设置退出码", [("状态", "整数")], Some("空")),
    lower_test_runtime_decl("运行库_正常结束", [], Some("空")),
  ]
}

test "降级：函数、参数与算术表达式生成合法 IR 模块" {
  let meta = lower_test_meta()
  let ty = lower_test_type("整数")
  let p1 : @ast.Param = {
    name: "甲",
    pattern: None,
    type_expr: Some(ty),
    is_mut: false,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta,
  }
  let p2 : @ast.Param = {
    name: "乙",
    pattern: None,
    type_expr: Some(ty),
    is_mut: false,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta,
  }
  let left : @ast.Expr = { kind: @ast.ExprKind::Var("甲"), meta }
  let right : @ast.Expr = { kind: @ast.ExprKind::Var("乙"), meta }
  let bin : @ast.BinaryExpr = { op: @ast.BinaryOp::Add, left, right, meta }
  let sum : @ast.Expr = { kind: @ast.ExprKind::Binary(bin), meta }
  let ret_stmt : @ast.Stmt = { kind: @ast.StmtKind::Return(Some(sum)), meta }
  let block : @ast.Block = { stmts: [ret_stmt], tail: None, meta }
  let func : @ast.FunctionDecl = {
    name: "相加",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [p1, p2],
    return_type: Some(ty),
    body: Some(block),
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta,
  }
  let item : @ast.TopItem = { kind: @ast.TopItemKind::Function(func), meta }
  let package_node : @ast.PackageNode = { name: Some("测试"), items: [item], meta }
  let output = match @check.analyze_package_parts(package_node, "模块", "测试", [], @builtin.builtin_type_rules()) {
    Ok(o) => o
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(module) => {
      assert_true(module.functions.length() >= 2)
      assert_true(module.entry_func >= 0)
      assert_true(module.find_function("相加") >= 0)
      assert_true(@verify.校验(module).通过)
    }
    Err(diags) => {
      assert_true(diags.length() == 0)
    }
  }
}

test "降级：记录与枚举声明建立类型描述" {
  let meta = lower_test_meta()
  let int_ty = lower_test_type("整数")
  let field : @ast.FieldDecl = {
    name: "值",
    type_expr: int_ty,
    is_mut: false,
    visibility: @ast.Visibility::Public,
    meta,
  }
  let struct_decl : @ast.StructDecl = {
    name: "记录",
    type_params: [],
    fields: [field],
    visibility: @ast.Visibility::Public,
    derives: [],
    meta,
  }
  let variant : @ast.EnumVariantDecl = {
    name: "空",
    payload: @ast.EnumPayload::Unit,
    tag: None,
    meta,
  }
  let enum_decl : @ast.EnumDecl = {
    name: "选项",
    type_params: [],
    variants: [variant],
    visibility: @ast.Visibility::Public,
    derives: [],
    is_error: false,
    meta,
  }
  let item1 : @ast.TopItem = { kind: @ast.TopItemKind::Struct(struct_decl), meta }
  let item2 : @ast.TopItem = { kind: @ast.TopItemKind::Enum(enum_decl), meta }
  let package_node : @ast.PackageNode = { name: Some("测试"), items: [item1, item2], meta }
  let output = match @check.analyze_package_parts(package_node, "模块", "测试", [], @builtin.builtin_type_rules()) {
    Ok(o) => o
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(module) => {
      assert_true(module.types.length() == 2)
      assert_true(module.types[0].name == "记录")
      assert_true(module.types[1].name == "选项")
    }
    Err(diags) => assert_true(diags.length() == 0)
  }
}

test "测试清单：从语义测试声明生成清单与 JSON" {
  let meta = lower_test_meta()
  let body : @ast.Block = { stmts: [], tail: None, meta }
  let package_node : @ast.PackageNode = { name: Some("测试"), items: [], meta }
  let tests : Array[@sem.TestDeclarationInput] = [
    @sem.test_declaration_input("加法交换律", body, meta),
  ]
  let output = match @check.analyze_package_parts_with_tests(
    package_node, "模块", "测试", [], @builtin.builtin_type_rules(), tests,
  ) {
    Ok(o) => o
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let manifest = @lower.生成测试清单(output, "linux-x86_64", "测试", [], "target/测试")
  assert_true(manifest.schema_version == "1")
  assert_true(manifest.tests.length() == 1)
  assert_true(manifest.tests[0].name == "加法交换律")
  assert_true(manifest.tests[0].matched)
  assert_true(manifest.tests[0].run_entry.symbol == "测试入口:加法交换律")
  let json = @lower.test_manifest_to_json(manifest)
  assert_true(json.length() > 0)
  assert_true(json.contains("\"schemaVersion\": \"1\""))
  assert_true(json.contains("测试入口:加法交换律"))
}

fn lower_test_function(
  name : String,
  kind : @ast.FunctionKind,
  params : Array[@ast.Param],
  return_type : @ast.TypeExpr?,
  body : @ast.Block?,
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
) -> @ast.FunctionDecl {
  {
    name,
    kind,
    type_params: [],
    params,
    return_type,
    body,
    visibility,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta,
  }
}

test "降级：包限定 @env.exit 映射到运行库退出" {
  let meta = lower_test_meta()
  let int_ty = lower_test_type("整数")
  let unit_ty = lower_test_type("空")
  let empty_block : @ast.Block = { stmts: [], tail: None, meta }
  let exit_param : @ast.Param = {
    name: "状态",
    pattern: None,
    type_expr: Some(int_ty),
    is_mut: false,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta,
  }
  let env_exit = lower_test_function(
    "exit",
    @ast.FunctionKind::Normal,
    [exit_param],
    Some(unit_ty),
    Some(empty_block),
    @ast.Visibility::Public,
    meta,
  )
  let env_pkg : @ast.PackageNode = {
    name: Some("env"),
    items: [@ast.TopItem::{ kind: @ast.TopItemKind::Function(env_exit), meta }],
    meta,
  }
  let env_mod : @ast.ModuleNode = {
    name: Some("moonbitlang/core"),
    packages: [env_pkg],
    meta,
  }
  let import_decl : @ast.ImportDecl = {
    path: "moonbitlang/core/env",
    package_alias: Some("env"),
    member_aliases: [],
    kind: @ast.ImportKind::Normal,
    meta,
  }
  let import_item : @ast.TopItem = {
    kind: @ast.TopItemKind::Import(import_decl),
    meta,
  }
  let runtime_exit = lower_test_function(
    "退出",
    @ast.FunctionKind::Normal,
    [exit_param],
    Some(unit_ty),
    Some(empty_block),
    @ast.Visibility::Private,
    meta,
  )
  let runtime_item : @ast.TopItem = {
    kind: @ast.TopItemKind::Function(runtime_exit),
    meta,
  }
  let package_ref : @ast.Expr = { kind: @ast.ExprKind::PackageRef("env"), meta }
  let member : @ast.MemberExpr = {
    object: package_ref,
    member_name: "exit",
    meta,
  }
  let callee : @ast.Expr = { kind: @ast.ExprKind::Member(member), meta }
  let arg : @ast.Expr = {
    kind: @ast.ExprKind::Literal(@ast.Literal::Int(7)),
    meta,
  }
  let call : @ast.CallExpr = {
    callee,
    args: [arg],
    arg_labels: [],
    arg_optionals: [],
    style: @ast.CallStyle::Direct,
    type_args: [],
    meta,
  }
  let call_expr : @ast.Expr = { kind: @ast.ExprKind::Call(call), meta }
  let stmt : @ast.Stmt = { kind: @ast.StmtKind::Evaluate(call_expr), meta }
  let package_node : @ast.PackageNode = {
    name: Some("测试"),
    items: [
      import_item,
      runtime_item,
      @ast.TopItem::{ kind: @ast.TopItemKind::Statement(stmt), meta },
    ],
    meta,
  }
  let output = match @check.analyze_package_parts(
    package_node, "模块", "测试", [env_mod], @builtin.builtin_type_rules(),
  ) {
    Ok(o) => o
    Err(diags) => {
      println("包限定调用语义失败：" + diags[0].message)
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(module) => {
      assert_true(@verify.校验(module).通过)
      let entry = module.find_function("程序入口")
      let exit_idx = module.find_function("退出")
      assert_true(entry >= 0)
      assert_true(exit_idx >= 0)
      // 设置退出码只登记正常关闭码，不再直接调用进程退出。
      let set_exit_idx = module.find_function("运行库_设置退出码")
      assert_true(set_exit_idx >= 0)
      let mut found = false
      for block in module.functions[entry.to_int()].blocks {
        for instr in block.instrs {
          match instr.kind {
            @ir.Call(func=idx, ..) => if idx == set_exit_idx { found = true }
            @ir.TailCall(func=idx, ..) => if idx == set_exit_idx { found = true }
            _ => ()
          }
        }
      }
      assert_true(found)
    }
    Err(diags) => {
      println("包限定调用降级失败：" + diags[0].message)
      assert_true(false)
    }
  }
}

test "降级：未知包限定调用返回 SI 诊断" {
  let meta = lower_test_meta()
  let unit_ty = lower_test_type("空")
  let empty_block : @ast.Block = { stmts: [], tail: None, meta }
  let foo_decl = lower_test_function(
    "foo",
    @ast.FunctionKind::Normal,
    [],
    Some(unit_ty),
    Some(empty_block),
    @ast.Visibility::Public,
    meta,
  )
  let dep_pkg : @ast.PackageNode = {
    name: Some("dep"),
    items: [@ast.TopItem::{ kind: @ast.TopItemKind::Function(foo_decl), meta }],
    meta,
  }
  let dep_mod : @ast.ModuleNode = {
    name: Some("示例"),
    packages: [dep_pkg],
    meta,
  }
  let import_decl : @ast.ImportDecl = {
    path: "示例/dep",
    package_alias: Some("dep"),
    member_aliases: [],
    kind: @ast.ImportKind::Normal,
    meta,
  }
  let import_item : @ast.TopItem = {
    kind: @ast.TopItemKind::Import(import_decl),
    meta,
  }
  let package_ref : @ast.Expr = { kind: @ast.ExprKind::PackageRef("dep"), meta }
  let member : @ast.MemberExpr = {
    object: package_ref,
    member_name: "foo",
    meta,
  }
  let callee : @ast.Expr = { kind: @ast.ExprKind::Member(member), meta }
  let call : @ast.CallExpr = {
    callee,
    args: [],
    arg_labels: [],
    arg_optionals: [],
    style: @ast.CallStyle::Direct,
    type_args: [],
    meta,
  }
  let call_expr : @ast.Expr = { kind: @ast.ExprKind::Call(call), meta }
  let stmt : @ast.Stmt = { kind: @ast.StmtKind::Evaluate(call_expr), meta }
  let package_node : @ast.PackageNode = {
    name: Some("测试"),
    items: [
      import_item,
      @ast.TopItem::{ kind: @ast.TopItemKind::Statement(stmt), meta },
    ],
    meta,
  }
  let output = match @check.analyze_package_parts(
    package_node, "模块", "测试", [dep_mod], @builtin.builtin_type_rules(),
  ) {
    Ok(o) => o
    Err(diags) => {
      println("未知包限定调用语义失败：" + diags[0].message)
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(_) => assert_true(false)
    Err(diags) => {
      assert_true(diags.length() > 0)
      assert_true(diags[0].code == "SI1002")
      assert_true(diags[0].message.contains("包限定调用"))
    }
  }
}

test "降级：输出语句拼接值后只写出一次换行" {
  let meta = lower_test_meta()
  let text_ty = lower_test_type("文本")
  let unit_ty = lower_test_type("空")
  let empty_block : @ast.Block = { stmts: [], tail: None, meta }
  let text_param : @ast.Param = {
    name: "文本值",
    pattern: None,
    type_expr: Some(text_ty),
    is_mut: false,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta,
  }
  let write_text = lower_test_function(
    "写出文本",
    @ast.FunctionKind::Normal,
    [text_param],
    Some(unit_ty),
    Some(empty_block),
    @ast.Visibility::Private,
    meta,
  )
  let write_newline = lower_test_function(
    "写出换行",
    @ast.FunctionKind::Normal,
    [],
    Some(unit_ty),
    Some(empty_block),
    @ast.Visibility::Private,
    meta,
  )
  let display_empty : @ast.Stmt = {
    kind: @ast.StmtKind::Display([]),
    meta,
  }
  let arg1 : @ast.Expr = {
    kind: @ast.ExprKind::Literal(@ast.Literal::String("甲")),
    meta,
  }
  let arg2 : @ast.Expr = {
    kind: @ast.ExprKind::Literal(@ast.Literal::String("乙")),
    meta,
  }
  let display_two : @ast.Stmt = {
    kind: @ast.StmtKind::Display([arg1, arg2]),
    meta,
  }
  let package_node : @ast.PackageNode = {
    name: Some("测试"),
    items: [
      @ast.TopItem::{ kind: @ast.TopItemKind::Function(write_text), meta },
      @ast.TopItem::{ kind: @ast.TopItemKind::Function(write_newline), meta },
      @ast.TopItem::{ kind: @ast.TopItemKind::Statement(display_empty), meta },
      @ast.TopItem::{ kind: @ast.TopItemKind::Statement(display_two), meta },
    ],
    meta,
  }
  let output = match @check.analyze_package_parts(
    package_node, "模块", "测试", [], @builtin.builtin_type_rules(),
  ) {
    Ok(o) => o
    Err(diags) => {
      println("输出语句语义失败：" + diags[0].message)
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(module) => {
      assert_true(@verify.校验(module).通过)
      let entry = module.find_function("程序入口")
      let text_idx = module.find_function("写出文本")
      let newline_idx = module.find_function("写出换行")
      let mut text_calls = 0
      let mut newline_calls = 0
      for block in module.functions[entry.to_int()].blocks {
        for instr in block.instrs {
          match instr.kind {
            @ir.Call(func=idx, ..) => {
              if idx == text_idx {
                text_calls = text_calls + 1
              }
              if idx == newline_idx {
                newline_calls = newline_calls + 1
              }
            }
            _ => ()
          }
        }
      }
      assert_true(text_calls == 2)
      assert_true(newline_calls == 2)
    }
    Err(diags) => {
      println("输出语句降级失败：" + diags[0].message)
      assert_true(false)
    }
  }
}

test "降级：MoonBit 主函数接入程序入口" {
  let meta = lower_test_meta()
  let unit_ty = lower_test_type("空")
  let empty_block : @ast.Block = { stmts: [], tail: None, meta }
  let main_decl = lower_test_function(
    "main",
    @ast.FunctionKind::Main,
    [],
    Some(unit_ty),
    Some(empty_block),
    @ast.Visibility::Private,
    meta,
  )
  let package_node : @ast.PackageNode = {
    name: Some("测试"),
    items: [@ast.TopItem::{ kind: @ast.TopItemKind::Function(main_decl), meta }],
    meta,
  }
  let output = match @check.analyze_package_parts(
    package_node, "模块", "测试", [], @builtin.builtin_type_rules(),
  ) {
    Ok(o) => o
    Err(diags) => {
      println("主函数语义失败：" + diags[0].message)
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(module) => {
      assert_true(@verify.校验(module).通过)
      let entry = module.find_function("程序入口")
      let main_idx = module.find_function("main")
      assert_true(entry >= 0)
      assert_true(main_idx >= 0)
      let mut found = false
      for block in module.functions[entry.to_int()].blocks {
        for instr in block.instrs {
          match instr.kind {
            @ir.Call(func=idx, ..) => if idx == main_idx { found = true }
            _ => ()
          }
        }
      }
      assert_true(found)
    }
    Err(diags) => {
      println("主函数降级失败：" + diags[0].message)
      assert_true(false)
    }
  }
}

/// 降级测试共用辅助函数。

test "降级：状态循环尾表达式的跳出语句保留循环上下文" {
  let meta = lower_test_meta()
  let unit_ty = lower_test_type("空")
  let int_ty = lower_test_type("整数")
  let binding_init : @ast.Expr = {
    kind: @ast.ExprKind::Literal(@ast.Literal::Int(1)),
    meta,
  }
  let binding : @ast.LoopBinding = {
    name: "计数",
    type_expr: Some(int_ty),
    init: binding_init,
    meta,
  }
  let condition : @ast.Expr = {
    kind: @ast.ExprKind::Literal(@ast.Literal::Bool(true)),
    meta,
  }
  let break_stmt : @ast.Stmt = { kind: @ast.StmtKind::Break, meta }
  let then_block : @ast.Block = {
    stmts: [break_stmt],
    tail: None,
    meta,
  }
  let if_expr : @ast.Expr = {
    kind: @ast.ExprKind::IfExpr({
      condition,
      then_block,
      else_block: None,
      meta,
    }),
    meta,
  }
  let loop_body : @ast.Block = {
    stmts: [],
    tail: Some(if_expr),
    meta,
  }
  let loop_expr : @ast.Expr = {
    kind: @ast.ExprKind::ForLoop({
      bindings: [binding],
      condition: None,
      steps: [],
      body: loop_body,
      else_block: None,
      label: None,
      meta,
    }),
    meta,
  }
  let loop_stmt : @ast.Stmt = {
    kind: @ast.StmtKind::ExprStmt(loop_expr),
    meta,
  }
  let body : @ast.Block = { stmts: [loop_stmt], tail: None, meta }
  let func = lower_test_function(
    "状态循环测试",
    @ast.FunctionKind::Normal,
    [],
    Some(unit_ty),
    Some(body),
    @ast.Visibility::Public,
    meta,
  )
  let item : @ast.TopItem = {
    kind: @ast.TopItemKind::Function(func),
    meta,
  }
  let package_node : @ast.PackageNode = {
    name: Some("测试"),
    items: [item],
    meta,
  }
  let output = match @check.analyze_package_parts(
    package_node, "模块", "测试", [], @builtin.builtin_type_rules(),
  ) {
    Ok(o) => o
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match @lower.降级(@sem.lowering_input(output).with_runtime_declarations(lower_test_runtime()), @lower.default_target_params(), @lower.default_lower_options()) {
    Ok(module) => {
      assert_true(module.find_function("状态循环测试") >= 0)
      assert_true(@verify.校验(module).通过)
    }
    Err(diags) => assert_eq(diags.length(), 0)
  }
}
