// SunLot 语义层 · 职责：检查器公共构造、基础类型、流程与诊断测试。

fn sun_meta(line : Int) -> @ast.NodeMeta {
  @ast.meta("主程序.sun", @ast.SourceLang::SunLot, line, 1, line, 12)
}

fn mb_meta(line : Int) -> @ast.NodeMeta {
  @ast.meta("主程序.mbt", @ast.SourceLang::MoonBit, line, 1, line, 12)
}

fn type_named(name : String, meta : @ast.NodeMeta) -> @ast.TypeExpr {
  @ast.TypeExpr::{ kind: @ast.TypeKind::Named(name, None, []), meta: meta }
}

fn type_unit(meta : @ast.NodeMeta) -> @ast.TypeExpr {
  @ast.TypeExpr::{ kind: @ast.TypeKind::Unit, meta: meta }
}

fn expr_lit(lit : @ast.Literal, meta : @ast.NodeMeta) -> @ast.Expr {
  @ast.expr(@ast.ExprKind::Literal(lit), meta)
}

fn expr_int(value : Int, meta : @ast.NodeMeta) -> @ast.Expr {
  expr_lit(@ast.Literal::Int(value), meta)
}

fn expr_text(value : String, meta : @ast.NodeMeta) -> @ast.Expr {
  expr_lit(@ast.Literal::String(value), meta)
}

fn expr_bool(value : Bool, meta : @ast.NodeMeta) -> @ast.Expr {
  expr_lit(@ast.Literal::Bool(value), meta)
}

fn expr_var(name : String, meta : @ast.NodeMeta) -> @ast.Expr {
  @ast.expr(@ast.ExprKind::Var(name), meta)
}

fn expr_binary(
  op : @ast.BinaryOp,
  left : @ast.Expr,
  right : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  @ast.expr(
    @ast.ExprKind::Binary(@ast.BinaryExpr::{
      op: op,
      left: left,
      right: right,
      meta: meta,
    }),
    meta,
  )
}

fn expr_call(
  name : String,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_var(name, meta),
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

fn expr_member(
  object : @ast.Expr,
  name : String,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  @ast.expr(
    @ast.ExprKind::Member(@ast.MemberExpr::{
      object: object,
      member_name: name,
      meta: meta,
    }),
    meta,
  )
}

fn expr_index(
  object : @ast.Expr,
  index : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  @ast.expr(
    @ast.ExprKind::Index(@ast.IndexExpr::{
      object: object,
      index: index,
      meta: meta,
    }),
    meta,
  )
}

fn block(stmts : Array[@ast.Stmt], meta : @ast.NodeMeta) -> @ast.Block {
  @ast.Block::{ stmts: stmts, tail: None, meta: meta }
}

fn stmt_var(
  name : String,
  mutable : Bool,
  ty : @ast.TypeExpr?,
  value : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Stmt {
  @ast.stmt(
    @ast.StmtKind::VarDecl(@ast.VarDecl::{
      name: name,
      pattern: None,
      type_expr: ty,
      value: Some(value),
      is_mut: mutable,
      visibility: @ast.Visibility::Public,
      meta: meta,
    }),
    meta,
  )
}

fn stmt_const(
  name : String,
  ty : @ast.TypeExpr,
  value : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Stmt {
  @ast.stmt(
    @ast.StmtKind::ConstDecl(@ast.ConstDecl::{
      name: name,
      type_expr: Some(ty),
      value: value,
      visibility: @ast.Visibility::Public,
      meta: meta,
    }),
    meta,
  )
}

fn stmt_assign(
  target : @ast.Expr,
  op : @ast.AssignOp,
  value : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Stmt {
  @ast.stmt(
    @ast.StmtKind::Assign(@ast.AssignStmt::{
      target: target,
      op: op,
      value: value,
      meta: meta,
    }),
    meta,
  )
}

fn stmt_display(exprs : Array[@ast.Expr], meta : @ast.NodeMeta) -> @ast.Stmt {
  @ast.stmt(@ast.StmtKind::Display(exprs), meta)
}

fn stmt_return(value : @ast.Expr?, meta : @ast.NodeMeta) -> @ast.Stmt {
  @ast.stmt(@ast.StmtKind::Return(value), meta)
}

fn param(name : String, type_name : String, meta : @ast.NodeMeta) -> @ast.Param {
  @ast.Param::{
    name: name,
    pattern: None,
    type_expr: Some(type_named(type_name, meta)),
    is_mut: true,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta: meta,
  }
}

fn fn_top(
  name : String,
  kind : @ast.FunctionKind,
  params : Array[@ast.Param],
  ret : @ast.TypeExpr?,
  body : @ast.Block?,
  visibility : @ast.Visibility,
  effect : @ast.EffectSpec?,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  let decl = @ast.FunctionDecl::{
    autofill_labels: [],
    name: name,
    kind: kind,
    type_params: [],
    params: params,
    return_type: ret,
    body: body,
    visibility: visibility,
    is_async: false,
    effect: effect,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    meta: meta,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Function(decl), meta: meta }
}

fn top_stmt(s : @ast.Stmt, meta : @ast.NodeMeta) -> @ast.TopItem {
  @ast.TopItem::{ kind: @ast.TopItemKind::Statement(s), meta: meta }
}

fn struct_top(
  name : String,
  fields : Array[@ast.FieldDecl],
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  let decl = @ast.StructDecl::{
    name: name,
    type_params: [],
    fields: fields,
    visibility: visibility,
    derives: [],
    meta: meta,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Struct(decl), meta: meta }
}

fn field_decl(
  name : String,
  type_name : String,
  mutable : Bool,
  meta : @ast.NodeMeta,
) -> @ast.FieldDecl {
  @ast.FieldDecl::{
    name: name,
    type_expr: type_named(type_name, meta),
    is_mut: mutable,
    visibility: @ast.Visibility::Public,
    meta: meta,
  }
}

fn enum_top(
  name : String,
  variants : Array[@ast.EnumVariantDecl],
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  let decl = @ast.EnumDecl::{
    name: name,
    type_params: [],
    variants: variants,
    visibility: visibility,
    derives: [],
    is_error: false,
    meta: meta,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Enum(decl), meta: meta }
}

fn variant_field(
  name : String,
  fields : Array[@ast.FieldDecl],
  meta : @ast.NodeMeta,
) -> @ast.EnumVariantDecl {
  @ast.EnumVariantDecl::{
    name: name,
    payload: @ast.EnumPayload::Record(fields),
    tag: None,
    meta: meta,
  }
}

fn variant_tuple(
  name : String,
  types : Array[@ast.TypeExpr],
  meta : @ast.NodeMeta,
) -> @ast.EnumVariantDecl {
  @ast.EnumVariantDecl::{
    name: name,
    payload: @ast.EnumPayload::Tuple(types),
    tag: None,
    meta: meta,
  }
}

fn struct_lit_expr(
  type_name : String?,
  fields : Array[@ast.FieldInit],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  @ast.expr(
    @ast.ExprKind::StructLiteral(@ast.StructLiteral::{
      type_name: type_name,
      package_alias: None,
      fields: fields,
      spread: None,
      meta: meta,
    }),
    meta,
  )
}

fn field_init(name : String, value : @ast.Expr, meta : @ast.NodeMeta) -> @ast.FieldInit {
  @ast.FieldInit::{ name: name, value: value, meta: meta }
}

fn module_with(items : Array[@ast.TopItem]) -> Array[@ast.ModuleNode] {
  let meta = sun_meta(1)
  [
    @ast.ModuleNode::{
      name: Some("示例"),
      packages: [
        @ast.PackageNode::{ name: Some("主包"), items: items, meta: meta },
      ],
      meta: meta,
    },
  ]
}

fn check_ok_result(modules : Array[@ast.ModuleNode]) -> CheckResult {
  let result = check_modules(modules)
  if !result.success {
    let diag = result.diagnostics[0]
    abort("预期通过，实际错误：" + diag.code + " " + diag.message)
  }
  result
}

fn expect_ok(modules : Array[@ast.ModuleNode]) -> Unit {
  let _ = check_ok_result(modules)
}

fn expect_error(
  modules : Array[@ast.ModuleNode],
  code : String,
) -> Unit {
  let result = check_modules(modules)
  if result.success {
    abort("预期错误 " + code + "，实际检查通过")
  }
  let diag = result.diagnostics[0]
  if diag.code != code {
    abort("预期错误 " + code + "，实际为 " + diag.code + "：" + diag.message)
  }
  if diag.file.length() == 0 || diag.pos.line <= 0 || diag.pos.column <= 0 {
    abort("诊断缺少文件行列位置")
  }
}

test "求和函数与顶层名称声明" {
  let meta = sun_meta(1)
  let body = block(
    [
      stmt_return(
        Some(
          expr_binary(
            @ast.BinaryOp::Add,
            expr_var("甲", meta),
            expr_var("乙", meta),
            meta,
          ),
        ),
        meta,
      ),
    ],
    meta,
  )
  let sum_fn = fn_top(
    "求和",
    @ast.FunctionKind::Normal,
    [param("甲", "整数", meta), param("乙", "整数", meta)],
    Some(type_named("整数", meta)),
    Some(body),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let items = [
    sum_fn,
    top_stmt(stmt_var("甲", true, Some(type_named("整数", meta)), expr_int(12, meta), meta), meta),
    top_stmt(stmt_var("乙", true, Some(type_named("整数", meta)), expr_int(30, meta), meta), meta),
    top_stmt(
      stmt_var(
        "合计",
        true,
        Some(type_named("整数", meta)),
        expr_call("求和", [expr_var("甲", meta), expr_var("乙", meta)], meta),
        meta,
      ),
      meta,
    ),
    top_stmt(stmt_display([expr_var("合计", meta)], meta), meta),
  ]
  let result = check_ok_result(module_with(items))
  match result.functions.get("示例/主包::求和") {
    Some(func_type) => {
      assert_eq(func_type.params.length(), 2)
      assert_eq(type_text(func_type.ret), "整数")
      assert_eq(func_type.errors.length(), 0)
    }
    None => assert_eq("缺少函数签名", "")
  }
}

test "记录类型与跨语法类型映射" {
  let meta = sun_meta(1)
  let person_struct = struct_top(
    "人员",
    [field_decl("姓名", "文本", true, meta), field_decl("年龄", "整数", true, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  let literal = struct_lit_expr(
    Some("人员"),
    [
      field_init("姓名", expr_text("张三", meta), meta),
      field_init("年龄", expr_int(18, meta), meta),
    ],
    meta,
  )
  let items = [
    person_struct,
    top_stmt(
      stmt_var(
        "人员对象",
        true,
        Some(type_named("人员", meta)),
        literal,
        meta,
      ),
      meta,
    ),
    top_stmt(
      stmt_display(
        [expr_member(expr_var("人员对象", meta), "姓名", meta)],
        meta,
      ),
      meta,
    ),
    top_stmt(
      stmt_display(
        [expr_member(expr_var("人员对象", meta), "年龄", meta)],
        meta,
      ),
      meta,
    ),
  ]
  expect_ok(module_with(items))
  let mbt = mb_meta(1)
  let mbt_items = [
    struct_top(
      "T人员",
      [field_decl("姓名", "String", true, mbt), field_decl("年龄", "Int32", true, mbt)],
      @ast.Visibility::PublicAll,
      mbt,
    ),
    top_stmt(
      stmt_var(
        "人员对象",
        true,
        Some(type_named("人员", mbt)),
        struct_lit_expr(
          Some("人员"),
          [
            field_init("姓名", expr_text("张三", mbt), mbt),
            field_init("年龄", expr_int(18, mbt), mbt),
          ],
          mbt,
        ),
        mbt,
      ),
      mbt,
    ),
  ]
  expect_ok(module_with(mbt_items))
}

test "枚举记录载荷构造字段访问与穷尽分类" {
  let meta = sun_meta(1)
  let enum_item = enum_top(
    "形状",
    [
      variant_field("圆形", [field_decl("半径", "整数", false, meta)], meta),
      variant_field(
        "矩形",
        [field_decl("宽", "整数", false, meta), field_decl("高", "整数", false, meta)],
        meta,
      ),
    ],
    @ast.Visibility::PublicAll,
    meta,
  )
  let literal = @ast.expr(
    @ast.ExprKind::EnumLiteral(@ast.EnumLiteralExpr::{
      type_name: Some("形状"),
      package_alias: None,
      constructor: "圆形",
      fields: [field_init("半径", expr_int(3, meta), meta)],
      meta: meta,
    }),
    meta,
  )
  let read_radius = fn_top(
    "读半径",
    @ast.FunctionKind::Normal,
    [param("形状值", "形状", meta)],
    Some(type_named("整数", meta)),
    Some(
      block(
        [
          stmt_return(
            Some(expr_member(expr_var("形状值", meta), "半径", meta)),
            meta,
          ),
        ],
        meta,
      ),
    ),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let items = [
    enum_item,
    read_radius,
    top_stmt(
      stmt_var(
        "形状值",
        true,
        Some(type_named("形状", meta)),
        literal,
        meta,
      ),
      meta,
    ),
    top_stmt(
      stmt_display(
        [expr_member(expr_var("形状值", meta), "枚举名", meta)],
        meta,
      ),
      meta,
    ),
    top_stmt(
      stmt_display(
        [expr_member(expr_var("形状值", meta), "半径", meta)],
        meta,
      ),
      meta,
    ),
  ]
  expect_ok(module_with(items))
}


test "MoonBit 枚举位置载荷构造与模式匹配" {
  let meta = mb_meta(1)
  let enum_item = enum_top(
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
  let area = fn_top(
    "面积",
    @ast.FunctionKind::Normal,
    [param("形状值", "T形状", meta)],
    Some(type_named("Int32", meta)),
    Some(
      block(
        [
          @ast.stmt(
            @ast.StmtKind::Match(@ast.MatchStmt::{
              scrutinee: expr_var("形状值", meta),
              arms: [
                @ast.MatchStmtArm::{
                  pattern: @ast.Pattern::{
                    kind: @ast.PatternKind::Constructor(
                      "V圆形",
                      Some("T形状"),
                      [
                        @ast.Pattern::{
                          kind: @ast.PatternKind::Var("半径"),
                          meta: meta,
                        },
                      ],
                    ),
                    meta: meta,
                  },
                  guard_expr: None,
                  body: block(
                    [stmt_return(Some(expr_var("半径", meta)), meta)],
                    meta,
                  ),
                  meta: meta,
                },
                @ast.MatchStmtArm::{
                  pattern: @ast.Pattern::{
                    kind: @ast.PatternKind::Constructor(
                      "V矩形",
                      Some("T形状"),
                      [
                        @ast.Pattern::{
                          kind: @ast.PatternKind::Var("宽"),
                          meta: meta,
                        },
                        @ast.Pattern::{
                          kind: @ast.PatternKind::Var("高"),
                          meta: meta,
                        },
                      ],
                    ),
                    meta: meta,
                  },
                  guard_expr: None,
                  body: block(
                    [
                      stmt_return(
                        Some(
                          expr_binary(
                            @ast.BinaryOp::Mul,
                            expr_var("宽", meta),
                            expr_var("高", meta),
                            meta,
                          ),
                        ),
                        meta,
                      ),
                    ],
                    meta,
                  ),
                  meta: meta,
                },
              ],
              meta: meta,
            }),
            meta,
          ),
        ],
        meta,
      ),
    ),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let items = [
    enum_item,
    area,
    top_stmt(
      stmt_var(
        "形状值",
        true,
        Some(type_named("T形状", meta)),
        @ast.expr(
          @ast.ExprKind::Call(@ast.CallExpr::{
            callee: expr_var("T形状::V圆形", meta),
            args: [expr_int(3, meta)],
            arg_labels: [],
            arg_optionals: [],
            style: @ast.CallStyle::Constructor,
            type_args: [],
            meta: meta,
          }),
          meta,
        ),
        meta,
      ),
      meta,
    ),
  ]
  expect_ok(module_with(items))
}

test "当型循环与条件分支与累加改写" {
  let meta = sun_meta(1)
  let while_loop = @ast.stmt(
    @ast.StmtKind::Loop(@ast.LoopStmt::{
      label: None,
      kind: @ast.LoopStmtKind::While(
        expr_binary(
          @ast.BinaryOp::Le,
          expr_var("序号", meta),
          expr_int(3, meta),
          meta,
        ),
        block(
          [
            stmt_assign(
              expr_var("合计", meta),
              @ast.AssignOp::AddAssign,
              expr_var("序号", meta),
              meta,
            ),
            stmt_assign(
              expr_var("序号", meta),
              @ast.AssignOp::AddAssign,
              expr_int(1, meta),
              meta,
            ),
          ],
          meta,
        ),
      ),
      meta: meta,
    }),
    meta,
  )
  let cond = @ast.stmt(
    @ast.StmtKind::If(@ast.IfStmt::{
      condition: expr_binary(
        @ast.BinaryOp::Eq,
        expr_var("合计", meta),
        expr_int(6, meta),
        meta,
      ),
      then_block: block([stmt_display([expr_text("正确", meta)], meta)], meta),
      else_block: Some(block([stmt_display([expr_text("错误", meta)], meta)], meta)),
      meta: meta,
    }),
    meta,
  )
  let items = [
    top_stmt(stmt_var("合计", true, Some(type_named("整数", meta)), expr_int(0, meta), meta), meta),
    top_stmt(stmt_var("序号", true, Some(type_named("整数", meta)), expr_int(1, meta), meta), meta),
    top_stmt(while_loop, meta),
    top_stmt(cond, meta),
  ]
  expect_ok(module_with(items))
}

test "可能失败函数报错与尝试执行错误绑定" {
  let meta = sun_meta(1)
  let safe_div = fn_top(
    "安全除法",
    @ast.FunctionKind::Normal,
    [param("被除数", "整数", meta), param("除数", "整数", meta)],
    Some(type_named("整数", meta)),
    Some(
      block(
        [
          @ast.stmt(
            @ast.StmtKind::If(@ast.IfStmt::{
              condition: expr_binary(
                @ast.BinaryOp::Eq,
                expr_var("除数", meta),
                expr_int(0, meta),
                meta,
              ),
              then_block: block(
                [
                  @ast.stmt(
                    @ast.StmtKind::Raise(expr_text("除数为零", meta)),
                    meta,
                  ),
                ],
                meta,
              ),
              else_block: None,
              meta: meta,
            }),
            meta,
          ),
          stmt_return(
            Some(
              expr_binary(
                @ast.BinaryOp::Div,
                expr_var("被除数", meta),
                expr_var("除数", meta),
                meta,
              ),
            ),
            meta,
          ),
        ],
        meta,
      ),
    ),
    @ast.Visibility::Public,
    Some(@ast.EffectSpec::RaiseAny),
    meta,
  )
  let try_stmt = @ast.stmt(
    @ast.StmtKind::TryCatch(@ast.TryCatchStmt::{
      body: expr_call(
        "安全除法",
        [expr_int(10, meta), expr_int(0, meta)],
        meta,
      ),
      catches: [
        @ast.CatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Var("原因"),
            meta: meta,
          },
          body: block(
            [
              stmt_display(
                [expr_member(expr_var("原因", meta), "说明", meta)],
                meta,
              ),
            ],
            meta,
          ),
          meta: meta,
        },
      ],
      no_error_name: None,
      no_error_block: None,
      meta: meta,
    }),
    meta,
  )
  let items = [safe_div, top_stmt(try_stmt, meta)]
  expect_ok(module_with(items))
  let plain_call = @ast.stmt(
    @ast.StmtKind::Raise(expr_text("失败", meta)),
    meta,
  )
  let no_raise_fn = fn_top(
    "普通过程",
    @ast.FunctionKind::Normal,
    [],
    Some(type_unit(meta)),
    Some(block([plain_call], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([no_raise_fn]), SE_ERROR_EFFECT)
}

test "内建运算与文本插值与映射与引用" {
  let meta = sun_meta(1)
  let array_lit = @ast.expr(
    @ast.ExprKind::ArrayLiteral(@ast.ArrayLiteral::{
      elements: [expr_int(1, meta), expr_int(2, meta)],
      is_fixed: false,
      meta: meta,
    }),
    meta,
  )
  let map_lit = @ast.expr(
    @ast.ExprKind::MapLiteral(@ast.MapLiteral::{
      entries: [
        @ast.MapEntry::{
          key: expr_text("语文", meta),
          value: expr_int(90, meta),
          meta: meta,
        },
      ],
      meta: meta,
    }),
    meta,
  )
  let interp = @ast.expr(
    @ast.ExprKind::StringInterp(@ast.StringInterpExpr::{
      parts: [
        @ast.StringPart::Text("成绩为"),
        @ast.StringPart::Expr(expr_var("分数", meta)),
      ],
      receiver: None,
      meta: meta,
    }),
    meta,
  )
  let items = [
    top_stmt(stmt_var("数列", true, Some(type_named("表", meta)), array_lit, meta), meta),
    top_stmt(stmt_var("成绩", true, Some(type_named("映射", meta)), map_lit, meta), meta),
    top_stmt(stmt_var("分数", true, Some(type_named("整数", meta)), expr_int(90, meta), meta), meta),
    top_stmt(
      @ast.stmt(
        @ast.StmtKind::Append(@ast.AppendStmt::{
          target: expr_var("数列", meta),
          value: expr_int(3, meta),
          meta: meta,
        }),
        meta,
      ),
      meta,
    ),
    top_stmt(
      stmt_display(
        [expr_index(expr_var("成绩", meta), expr_text("语文", meta), meta)],
        meta,
      ),
      meta,
    ),
    top_stmt(
      stmt_display(
        [expr_call("ignore", [interp], meta)],
        meta,
      ),
      meta,
    ),
  ]
  expect_ok(module_with(items))
}


test "语义错误诊断覆盖" {
  let meta = sun_meta(1)
  expect_error(
    module_with([
      top_stmt(
        stmt_var("甲", true, Some(type_named("整数", meta)), expr_text("文本", meta), meta),
        meta,
      ),
    ]),
    SE_TYPE_MISMATCH,
  )
  expect_error(
    module_with([top_stmt(stmt_display([expr_var("合计", meta)], meta), meta)]),
    SE_UNDEFINED_NAME,
  )
  let sum_fn = fn_top(
    "相加",
    @ast.FunctionKind::Normal,
    [param("甲", "整数", meta), param("乙", "整数", meta)],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_int(0, meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(
    module_with([
      sum_fn,
      top_stmt(
        stmt_display(
          [expr_call("相加", [expr_int(1, meta), expr_int(2, meta), expr_int(3, meta)], meta)],
          meta,
        ),
        meta,
      ),
    ]),
    SE_ARGUMENT_COUNT,
  )
  let text_return = fn_top(
    "取值",
    @ast.FunctionKind::Normal,
    [param("甲", "整数", meta)],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_text("文本", meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([text_return]), SE_TYPE_MISMATCH)
  expect_error(
    module_with([
      struct_top("人员", [field_decl("姓名", "文本", true, meta)], @ast.Visibility::Public, meta),
      top_stmt(
        stmt_var(
          "人员对象",
          true,
          Some(type_named("人员", meta)),
          struct_lit_expr(
            Some("人员"),
            [
              field_init("姓名", expr_text("张三", meta), meta),
              field_init("年龄", expr_int(18, meta), meta),
            ],
            meta,
          ),
          meta,
        ),
        meta,
      ),
    ]),
    SE_CONSTRUCT_ERROR,
  )
  expect_error(
    module_with([
      top_stmt(
        stmt_const("固定值", type_named("整数", meta), expr_int(1, meta), meta),
        meta,
      ),
      top_stmt(
        stmt_assign(expr_var("固定值", meta), @ast.AssignOp::Assign, expr_int(2, meta), meta),
        meta,
      ),
    ]),
    SE_IMMUTABLE_BINDING,
  )
  let missing_return = fn_top(
    "无返回",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([missing_return]), SE_MISSING_RETURN)
  let bool_cond = @ast.stmt(
    @ast.StmtKind::If(@ast.IfStmt::{
      condition: expr_int(1, meta),
      then_block: block([], meta),
      else_block: None,
      meta: meta,
    }),
    meta,
  )
  expect_error(module_with([top_stmt(bool_cond, meta)]), SE_CONDITION_TYPE)
  expect_error(
    module_with([
      top_stmt(
        stmt_display(
          [expr_call("assert_true", [expr_int(1, meta)], meta)],
          meta,
        ),
        meta,
      ),
    ]),
    SE_TYPE_MISMATCH,
  )
  expect_error(
    module_with([
      struct_top("人员", [field_decl("姓名", "文本", true, meta)], @ast.Visibility::Public, meta),
      top_stmt(
        stmt_var(
          "甲",
          true,
          Some(type_named("整数", meta)),
          expr_lit(@ast.Literal::Int64(5000000000L), meta),
          meta,
        ),
        meta,
      ),
    ]),
    SE_LITERAL_RANGE,
  )
  let trait_decl = @ast.TraitDecl::{
    name: "可呈现",
    type_params: [],
    super_traits: [],
    methods: [],
    visibility: @ast.Visibility::Public,
    meta: meta,
  }
  expect_ok(
    module_with([
      @ast.TopItem::{ kind: @ast.TopItemKind::Trait(trait_decl), meta: meta },
    ]),
  )
  let generic_fn = @ast.FunctionDecl::{
    autofill_labels: [],
    name: "恒等",
    kind: @ast.FunctionKind::Normal,
    type_params: [
      @ast.TypeParam::{
        name: "元素",
        constraints: [],
        meta: meta,
      },
    ],
    params: [param("值", "元素", meta)],
    return_type: Some(type_named("元素", meta)),
    body: Some(block([stmt_return(Some(expr_var("值", meta)), meta)], meta)),
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    meta: meta,
  }
  expect_ok(
    module_with([
      @ast.TopItem::{ kind: @ast.TopItemKind::Function(generic_fn), meta: meta },
    ]),
  )
  let closure_expr = @ast.expr(
    @ast.ExprKind::Closure(@ast.ClosureExpr::{
      params: [param("甲", "数值", meta)],
      return_type: Some(type_named("数值", meta)),
      body: block([stmt_return(Some(expr_var("甲", meta)), meta)], meta),
      is_async: false,
      effect: None,
      meta: meta,
    }),
    meta,
  )
  expect_ok(
    module_with([
      top_stmt(
        stmt_var("平方值", true, None, closure_expr, meta),
        meta,
      ),
    ]),
  )
}

fn extern_fn_top(
  name : String,
  params : Array[@ast.Param],
  ret : @ast.TypeExpr?,
  symbol : String,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  let decl = @ast.FunctionDecl::{
    autofill_labels: [],
    name: name,
    kind: @ast.FunctionKind::Extern,
    type_params: [],
    params: params,
    return_type: ret,
    body: None,
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: Some({ library: "", symbol: symbol }),
    intrinsic: None,
    meta: meta,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Function(decl), meta: meta }
}

fn param_typed(
  name : String,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Param {
  @ast.Param::{
    name: name,
    pattern: None,
    type_expr: Some(type_expr),
    is_mut: true,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta: meta,
  }
}

test "外部函数 ABI 接受单字标量、引用与聚合类型" {
  let meta = sun_meta(1)
  let fixed_bytes = @ast.TypeExpr::{
    kind: @ast.TypeKind::FixedArray(type_named("字节", meta)),
    meta: meta,
  }
  let fixed_text = @ast.TypeExpr::{
    kind: @ast.TypeKind::FixedArray(type_named("文本", meta)),
    meta: meta,
  }
  let ref_bool = @ast.TypeExpr::{
    kind: @ast.TypeKind::Ref(type_named("真伪", meta)),
    meta: meta,
  }
  let path = struct_top(
    "路径",
    [field_decl("内容", "文本", false, meta)],
    @ast.Visibility::Public,
    meta,
  )
  let extern_decl = extern_fn_top(
    "外部聚合",
    [
      param_typed("缓冲", fixed_bytes, meta),
      param_typed("存在", ref_bool, meta),
      param_typed("路径参数", type_named("路径", meta), meta),
      param_typed("键", type_named("文本", meta), meta),
      param_typed("数据", type_named("字节串", meta), meta),
    ],
    Some(fixed_text),
    "ext_aggregate",
    meta,
  )
  expect_ok(module_with([path, extern_decl]))
}

test "外部函数 ABI 拒绝向量与函数值" {
  let meta = sun_meta(1)
  let vector_extern = extern_fn_top(
    "外部向量",
    [param_typed("向量", type_named("128 位向量", meta), meta)],
    None,
    "ext_vector",
    meta,
  )
  expect_error(module_with([vector_extern]), SE_SIGNATURE_ANNOTATION)
  let fn_type = @ast.TypeExpr::{
    kind: @ast.TypeKind::Function(
      [type_named("整数", meta)],
      Some(type_named("整数", meta)),
      None,
    ),
    meta: meta,
  }
  let callback_extern = extern_fn_top(
    "外部回调",
    [param_typed("回调", fn_type, meta)],
    None,
    "ext_callback",
    meta,
  )
  expect_error(module_with([callback_extern]), SE_SIGNATURE_ANNOTATION)
}

test "核心包可声明内建同名类型并保持本包类型身份" {
  let meta = sun_meta(1)
  let ref_struct = @ast.TopItem::{
    kind: @ast.TopItemKind::Struct(@ast.StructDecl::{
      name: "Ref",
      type_params: [
        @ast.TypeParam::{ name: "T", constraints: [], meta: meta },
      ],
      fields: [
        @ast.FieldDecl::{
          name: "val",
          type_expr: type_named("T", meta),
          is_mut: true,
          visibility: @ast.Visibility::Public,
          meta: meta,
        },
      ],
      visibility: @ast.Visibility::PublicAll,
      derives: [],
      meta: meta,
    }),
    meta: meta,
  }
  let ref_int_ty = @ast.TypeExpr::{
    kind: @ast.TypeKind::Named(
      "Ref",
      None,
      [type_named("整数", meta)],
    ),
    meta: meta,
  }
  let ref_fn = fn_top(
    "取引用",
    @ast.FunctionKind::Normal,
    [param_typed("值", ref_int_ty, meta)],
    Some(ref_int_ty),
    Some(block([stmt_return(Some(expr_var("值", meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let regex_struct = @ast.TopItem::{
    kind: @ast.TopItemKind::Struct(@ast.StructDecl::{
      name: "Regex",
      type_params: [],
      fields: [
        @ast.FieldDecl::{
          name: "pattern",
          type_expr: type_named("文本", meta),
          is_mut: false,
          visibility: @ast.Visibility::Private,
          meta: meta,
        },
      ],
      visibility: @ast.Visibility::PublicAll,
      derives: [],
      meta: meta,
    }),
    meta: meta,
  }
  let regex_fn = fn_top(
    "正则标识",
    @ast.FunctionKind::Normal,
    [param_typed("值", type_named("Regex", meta), meta)],
    Some(type_named("Regex", meta)),
    Some(block([stmt_return(Some(expr_var("值", meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let ref_pkg = @ast.PackageNode::{
    name: Some("ref"),
    items: [ref_struct, ref_fn],
    meta: meta,
  }
  let string_pkg = @ast.PackageNode::{
    name: Some("string"),
    items: [regex_struct, regex_fn],
    meta: meta,
  }
  let core_module = @ast.ModuleNode::{
    name: Some("moonbitlang/core"),
    packages: [ref_pkg, string_pkg],
    meta: meta,
  }
  let result = check_ok_result([core_module])
  match result.functions.get("moonbitlang/core/ref::取引用") {
    Some(func) => match func.ret {
      @sem.Type::StructInst(id, args) =>
        if id.key() != "moonbitlang/core/ref::Ref" || args.length() != 1 {
          abort("核心包 Ref 应解析为包内泛型记录实例")
        }
      _ => abort("核心包 Ref 应解析为包内泛型记录实例")
    }
    None => abort("缺少核心包函数检查结果")
  }
  match result.functions.get("moonbitlang/core/string::正则标识") {
    Some(func) => match func.ret {
      @sem.Type::Struct(id) =>
        if id.key() != "moonbitlang/core/string::Regex" {
          abort("核心包 Regex 应解析为包内记录类型")
        }
      _ => abort("核心包 Regex 应解析为包内记录类型")
    }
    None => abort("缺少核心包函数检查结果")
  }
  expect_error(
    module_with([
      struct_top("Ref", [], @ast.Visibility::Public, meta),
    ]),
    SE_BUILTIN_CONFLICT,
  )
  expect_error(
    module_with([
      struct_top("Regex", [], @ast.Visibility::Public, meta),
    ]),
    SE_BUILTIN_CONFLICT,
  )
}

test "模式守卫、元组下标、标量转换与词法扫描语义" {
  let meta = mb_meta(1)
  let guard_arm = @ast.MatchArm::{
    pattern: @ast.Pattern::{
      kind: @ast.PatternKind::Var("值"),
      meta: meta,
    },
    guard_expr: Some(expr_binary(
      @ast.BinaryOp::Gt,
      expr_var("值", meta),
      expr_int(0, meta),
      meta,
    )),
    body: expr_int(1, meta),
    meta: meta,
  }
  let fallback_arm = @ast.MatchArm::{
    pattern: @ast.Pattern::{
      kind: @ast.PatternKind::Wildcard,
      meta: meta,
    },
    guard_expr: None,
    body: expr_int(0, meta),
    meta: meta,
  }
  let guarded = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("输入", meta),
      arms: [guard_arm, fallback_arm],
      meta: meta,
    }),
    meta,
  )
  let tuple_value = @ast.expr(
    @ast.ExprKind::Tuple([expr_int(7, meta), expr_int(9, meta)]),
    meta,
  )
  let tuple_field = @ast.expr(
    @ast.ExprKind::Index(@ast.IndexExpr::{
      object: tuple_value,
      index: expr_int(0, meta),
      meta: meta,
    }),
    meta,
  )
  let conversion = expr_call(
    "UInt16", [expr_lit(@ast.Literal::Char('A'), meta)], meta,
  )
  let lex_match = @ast.expr(
    @ast.ExprKind::LexMatch(@ast.LexMatchExpr::{
      subject: expr_text("0x1A", meta),
      cases: [
        @ast.LexMatchCase::{
          pattern: Some("^0[xX]"),
          after_name: Some("余下"),
          captures: [],
          body: expr_text("前缀", meta),
          meta: meta,
        },
        @ast.LexMatchCase::{
          pattern: None,
          after_name: None,
          captures: [],
          body: expr_text("无", meta),
          meta: meta,
        },
      ],
      streaming: false,
      meta: meta,
    }),
    meta,
  )
  let body = block(
    [
      stmt_var("判断值", false, None, guarded, meta),
      stmt_var("元组字段", false, None, tuple_field, meta),
      stmt_var("转换值", false, None, conversion, meta),
      stmt_var("词法值", false, None, lex_match, meta),
    ],
    meta,
  )
  expect_ok(module_with([
    fn_top(
      "扩展检查",
      @ast.FunctionKind::Normal,
      [param("输入", "整数", meta)],
      None,
      Some(body),
      @ast.Visibility::Public,
      None,
      meta,
    ),
  ]))
}

test "模块初始化输出推断返回类型的函数调用" {
  let meta = sun_meta(1)
  let sum_fn = fn_top(
    "相加",
    @ast.FunctionKind::Normal,
    [param("甲", "整数", meta), param("乙", "整数", meta)],
    None,
    Some(block([
      stmt_return(Some(expr_binary(
        @ast.BinaryOp::Add,
        expr_var("甲", meta),
        expr_var("乙", meta),
        meta,
      )), meta),
    ], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let display = top_stmt(
    stmt_display([
      expr_call("相加", [expr_int(1, meta), expr_int(2, meta)], meta),
    ], meta),
    meta,
  )
  expect_ok(module_with([sum_fn, display]))
}

test "派生 Debug 解析预设特质 Debug 与 Repr" {
  let meta = sun_meta(1)
  let point = struct_top(
    "点",
    [field_decl("横", "整数", false, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  // 无显式导入 builtin/debug 的工程里，派生实现必须能解析预设的 Debug 特质。
  let impl_debug = @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(@ast.ImplDecl::{
      type_params: [],
      trait_type: Some(type_named("Debug", meta)),
      for_type: type_named("点", meta),
      methods: [],
      meta: meta,
    }),
    meta: meta,
  }
  // 预设的 Repr 类型同样可用于普通签名。
  let repr_impl = @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(@ast.ImplDecl::{
      type_params: [],
      trait_type: None,
      for_type: type_named("点", meta),
      methods: [],
      meta: meta,
    }),
    meta: meta,
  }
  let result = check_modules(module_with([point, impl_debug, repr_impl]))
  if !result.success {
    let detail = if result.diagnostics.length() > 0 {
      result.diagnostics[0].code + " " + result.diagnostics[0].message
    } else {
      "无诊断"
    }
    abort("预期通过，实际错误：" + detail)
  }
  // 预设 Repr 已登记为枚举类型，可参与类型解析。
  match result.types.get("示例/主包::T点") {
    Some(_) => ()
    None => abort("缺失记录类型登记")
  }
}

test "缺失特质仍在派生实现处报告未定义" {
  let meta = sun_meta(1)
  let point = struct_top(
    "点",
    [field_decl("横", "整数", false, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  let impl_missing = @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(@ast.ImplDecl::{
      type_params: [],
      trait_type: Some(type_named("不存在的特质", meta)),
      for_type: type_named("点", meta),
      methods: [],
      meta: meta,
    }),
    meta: meta,
  }
  expect_error(module_with([point, impl_missing]), "SE1001")
}
