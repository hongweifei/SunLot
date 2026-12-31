// SunLot 语义层 · 职责：检查器泛型记录、泛型枚举、特质实现与自引用测试。

fn type_named_args(
  name : String,
  args : Array[@ast.TypeExpr],
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr {
  @ast.TypeExpr::{ kind: @ast.TypeKind::Named(name, None, args), meta: meta }
}

fn type_param(name : String, meta : @ast.NodeMeta) -> @ast.TypeParam {
  @ast.TypeParam::{ name: name, constraints: [], meta: meta }
}

fn type_self(meta : @ast.NodeMeta) -> @ast.TypeExpr {
  @ast.TypeExpr::{ kind: @ast.TypeKind::SelfType, meta: meta }
}

fn block_tail(expr : @ast.Expr, meta : @ast.NodeMeta) -> @ast.Block {
  @ast.Block::{ stmts: [], tail: Some(expr), meta: meta }
}

fn fn_decl_node(
  name : String,
  type_params : Array[@ast.TypeParam],
  params : Array[@ast.Param],
  ret : @ast.TypeExpr?,
  body : @ast.Block?,
  effect : @ast.EffectSpec?,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::Function(@ast.FunctionDecl::{
      autofill_labels: [],
      name: name,
      kind: @ast.FunctionKind::Normal,
      type_params: type_params,
      params: params,
      return_type: ret,
      body: body,
      visibility: @ast.Visibility::Public,
      is_async: false,
      effect: effect,
      extern_platform: None,
    extern_name: None,
    intrinsic: None,
      meta: meta,
    }),
    meta: meta,
  }
}

fn struct_generic_top(
  name : String,
  params : Array[@ast.TypeParam],
  fields : Array[@ast.FieldDecl],
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::Struct(@ast.StructDecl::{
      name: name,
      type_params: params,
      fields: fields,
      visibility: @ast.Visibility::PublicAll,
      derives: [],
      meta: meta,
    }),
    meta: meta,
  }
}

fn enum_generic_top(
  name : String,
  params : Array[@ast.TypeParam],
  variants : Array[@ast.EnumVariantDecl],
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::Enum(@ast.EnumDecl::{
      name: name,
      type_params: params,
      variants: variants,
      visibility: @ast.Visibility::PublicAll,
      derives: [],
      is_error: false,
      meta: meta,
    }),
    meta: meta,
  }
}

test "泛型记录字段替换与一致性检查" {
  let meta = sun_meta(1)
  let box_struct = struct_generic_top(
    "盒子",
    [type_param("T", meta)],
    [field_decl("内容", "T", false, meta)],
    meta,
  )
  let read_ok = fn_decl_node(
    "取内容",
    [],
    [
      @ast.Param::{
        name: "盒",
        pattern: None,
        type_expr: Some(type_named_args("盒子", [type_named("整数", meta)], meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_member(expr_var("盒", meta), "内容", meta)), meta)], meta)),
    None,
    meta,
  )
  let good_lit = struct_lit_expr(
    Some("盒子"),
    [field_init("内容", expr_int(7, meta), meta)],
    meta,
  )
  let items = [
    box_struct,
    read_ok,
    top_stmt(
      stmt_var(
        "整数盒",
        true,
        Some(type_named_args("盒子", [type_named("整数", meta)], meta)),
        good_lit,
        meta,
      ),
      meta,
    ),
  ]
  expect_ok(module_with(items))
  expect_ok(
    module_with([
      box_struct,
      top_stmt(
        stmt_var(
          "推断盒",
          true,
          None,
          struct_lit_expr(
            Some("盒子"),
            [field_init("内容", expr_text("文本", meta), meta)],
            meta,
          ),
          meta,
        ),
        meta,
      ),
    ]),
  )
  let bad_lit = struct_lit_expr(
    Some("盒子"),
    [field_init("内容", expr_int(7, meta), meta)],
    meta,
  )
  expect_error(
    module_with([
      box_struct,
      top_stmt(
        stmt_var(
          "文本盒",
          true,
          Some(type_named_args("盒子", [type_named("文本", meta)], meta)),
          bad_lit,
          meta,
        ),
        meta,
      ),
    ]),
    SE_TYPE_MISMATCH,
  )
  let read_bad = fn_decl_node(
    "读文本",
    [],
    [
      @ast.Param::{
        name: "盒",
        pattern: None,
        type_expr: Some(type_named_args("盒子", [type_named("整数", meta)], meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("文本", meta)),
    Some(block([stmt_return(Some(expr_member(expr_var("盒", meta), "内容", meta)), meta)], meta)),
    None,
    meta,
  )
  expect_error(module_with([box_struct, read_bad]), SE_TYPE_MISMATCH)
}


test "泛型枚举构造、字面量与模式替换" {
  let meta = sun_meta(1)
  let option_enum = enum_generic_top(
    "选项箱",
    [type_param("T", meta)],
    [
      variant_tuple("装箱", [type_named("T", meta)], meta),
      @ast.EnumVariantDecl::{
        name: "空箱",
        payload: @ast.EnumPayload::Unit,
        tag: None,
        meta: meta,
      },
    ],
    meta,
  )
  let int_option = type_named_args("选项箱", [type_named("整数", meta)], meta)
  let text_option = type_named_args("选项箱", [type_named("文本", meta)], meta)
  let match_expr = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("箱", meta),
      arms: [
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Constructor(
              "装箱",
              Some("选项箱"),
              [
                @ast.Pattern::{
                  kind: @ast.PatternKind::Var("内容"),
                  meta: meta,
                },
              ],
            ),
            meta: meta,
          },
          guard_expr: None,
          body: expr_var("内容", meta),
          meta: meta,
        },
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Constructor("空箱", Some("选项箱"), []),
            meta: meta,
          },
          guard_expr: None,
          body: expr_int(0, meta),
          meta: meta,
        },
      ],
      meta: meta,
    }),
    meta,
  )
  let unwrap = fn_decl_node(
    "拆箱",
    [],
    [
      @ast.Param::{
        name: "箱",
        pattern: None,
        type_expr: Some(int_option),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(match_expr), meta)], meta)),
    None,
    meta,
  )
  let literal_option = @ast.expr(
    @ast.ExprKind::EnumLiteral(@ast.EnumLiteralExpr::{
      type_name: Some("选项箱"),
      package_alias: None,
      constructor: "装箱",
      fields: [field_init("值", expr_int(9, meta), meta)],
      meta: meta,
    }),
    meta,
  )
  let items = [
    option_enum,
    unwrap,
    top_stmt(
      stmt_var("整数选项", true, Some(int_option), expr_call("装箱", [expr_int(5, meta)], meta), meta),
      meta,
    ),
    top_stmt(
      stmt_var("字面量选项", true, Some(int_option), literal_option, meta),
      meta,
    ),
  ]
  expect_ok(module_with(items))
  expect_ok(
    module_with([
      option_enum,
      top_stmt(
        stmt_var("推断选项", true, None, expr_call("装箱", [expr_text("文本", meta)], meta), meta),
        meta,
      ),
    ]),
  )
  expect_error(
    module_with([
      option_enum,
      top_stmt(
        stmt_var("错误选项", true, Some(text_option), expr_call("装箱", [expr_int(5, meta)], meta), meta),
        meta,
      ),
    ]),
    SE_TYPE_MISMATCH,
  )
  let explicit_good = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_var("装箱", meta),
      args: [expr_int(5, meta)],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Constructor,
      type_args: [type_named("整数", meta)],
      meta: meta,
    }),
    meta,
  )
  expect_ok(
    module_with([
      option_enum,
      top_stmt(stmt_var("显式选项", true, Some(int_option), explicit_good, meta), meta),
    ]),
  )
  let explicit_bad = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_var("装箱", meta),
      args: [expr_int(5, meta)],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Constructor,
      type_args: [type_named("文本", meta)],
      meta: meta,
    }),
    meta,
  )
  expect_error(
    module_with([option_enum, top_stmt(stmt_var("错型选项", true, Some(text_option), explicit_bad, meta), meta)]),
    SE_TYPE_MISMATCH,
  )
}

test "泛型特质实现签名替换与泛型函数约束" {
  let meta = sun_meta(1)
  let trait_decl = @ast.TraitDecl::{
    name: "容器",
    type_params: [type_param("T", meta)],
    super_traits: [],
    methods: [
      @ast.MethodSig::{
        name: "取出",
        type_params: [],
        params: [
          @ast.Param::{
            name: "自身",
            pattern: None,
            type_expr: Some(type_self(meta)),
            is_mut: false,
            kind: @ast.ParamKind::Positional,
            label: None,
            default_value: None,
            meta: meta,
          },
        ],
        return_type: Some(type_named("T", meta)),
        effect: None,
        meta: meta,
      },
    ],
    visibility: @ast.Visibility::Public,
    meta: meta,
  }
  let box_struct = struct_top(
    "整数盒",
    [field_decl("值", "整数", false, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  let impl_good = @ast.ImplDecl::{
    type_params: [],
    trait_type: Some(type_named_args("容器", [type_named("整数", meta)], meta)),
    for_type: type_named("整数盒", meta),
    methods: [
      @ast.FunctionDecl::{
        autofill_labels: [],
        name: "取出",
        kind: @ast.FunctionKind::Normal,
        type_params: [],
        params: [
          @ast.Param::{
            name: "自身",
            pattern: None,
            type_expr: Some(type_self(meta)),
            is_mut: false,
            kind: @ast.ParamKind::Positional,
            label: None,
            default_value: None,
            meta: meta,
          },
        ],
        return_type: Some(type_named("整数", meta)),
        body: Some(block([stmt_return(Some(expr_member(expr_var("自身", meta), "值", meta)), meta)], meta)),
        visibility: @ast.Visibility::Public,
        is_async: false,
        effect: None,
        extern_platform: None,
    extern_name: None,
    intrinsic: None,
        meta: meta,
      },
    ],
    meta: meta,
  }
  expect_ok(
    module_with([
      @ast.TopItem::{ kind: @ast.TopItemKind::Trait(trait_decl), meta: meta },
      box_struct,
      @ast.TopItem::{ kind: @ast.TopItemKind::Impl(impl_good), meta: meta },
    ]),
  )
  let impl_bad = @ast.ImplDecl::{
    type_params: [],
    trait_type: Some(type_named_args("容器", [type_named("文本", meta)], meta)),
    for_type: type_named("整数盒", meta),
    methods: [
      @ast.FunctionDecl::{
        autofill_labels: [],
        name: "取出",
        kind: @ast.FunctionKind::Normal,
        type_params: [],
        params: [
          @ast.Param::{
            name: "自身",
            pattern: None,
            type_expr: Some(type_self(meta)),
            is_mut: false,
            kind: @ast.ParamKind::Positional,
            label: None,
            default_value: None,
            meta: meta,
          },
        ],
        return_type: Some(type_named("整数", meta)),
        body: Some(block([stmt_return(Some(expr_member(expr_var("自身", meta), "值", meta)), meta)], meta)),
        visibility: @ast.Visibility::Public,
        is_async: false,
        effect: None,
        extern_platform: None,
    extern_name: None,
    intrinsic: None,
        meta: meta,
      },
    ],
    meta: meta,
  }
  expect_error(
    module_with([
      @ast.TopItem::{ kind: @ast.TopItemKind::Trait(trait_decl), meta: meta },
      box_struct,
      @ast.TopItem::{ kind: @ast.TopItemKind::Impl(impl_bad), meta: meta },
    ]),
    SE_TYPE_MISMATCH,
  )
  let comparable_trait = @ast.TraitDecl::{
    name: "可比较",
    type_params: [],
    super_traits: [],
    methods: [],
    visibility: @ast.Visibility::Public,
    meta: meta,
  }
  let impl_int = @ast.ImplDecl::{
    type_params: [],
    trait_type: Some(type_named("可比较", meta)),
    for_type: type_named("整数", meta),
    methods: [],
    meta: meta,
  }
  let max_fn = fn_decl_node(
    "取甲",
    [
      @ast.TypeParam::{
        name: "元素",
        constraints: [type_named("可比较", meta)],
        meta: meta,
      },
    ],
    [param("甲", "元素", meta), param("乙", "元素", meta)],
    Some(type_named("元素", meta)),
    Some(block([stmt_return(Some(expr_var("甲", meta)), meta)], meta)),
    None,
    meta,
  )
  let call_good = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_var("取甲", meta),
      args: [expr_int(1, meta), expr_int(2, meta)],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [type_named("整数", meta)],
      meta: meta,
    }),
    meta,
  )
  let call_bad = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_var("取甲", meta),
      args: [expr_text("甲", meta), expr_text("乙", meta)],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [type_named("文本", meta)],
      meta: meta,
    }),
    meta,
  )
  let common = [
    @ast.TopItem::{ kind: @ast.TopItemKind::Trait(comparable_trait), meta: meta },
    @ast.TopItem::{ kind: @ast.TopItemKind::Impl(impl_int), meta: meta },
    max_fn,
  ]
  expect_ok(module_with(common + [top_stmt(stmt_var("结果", true, Some(type_named("整数", meta)), call_good, meta), meta)]))
  expect_error(
    module_with(common + [top_stmt(stmt_var("结果", true, Some(type_named("文本", meta)), call_bad, meta), meta)]),
    SE_TYPE_MISMATCH,
  )
  let call_wrong_arity = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_var("取甲", meta),
      args: [expr_int(1, meta), expr_int(2, meta)],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [type_named("整数", meta), type_named("文本", meta)],
      meta: meta,
    }),
    meta,
  )
  expect_error(
    module_with(common + [top_stmt(stmt_var("结果", true, None, call_wrong_arity, meta), meta)]),
    SE_ARGUMENT_COUNT,
  )
  let inferred_good = expr_call("取甲", [expr_int(1, meta), expr_int(2, meta)], meta)
  expect_ok(
    module_with(common + [top_stmt(stmt_var("推断结果", true, Some(type_named("整数", meta)), inferred_good, meta), meta)]),
  )
  let inferred_bad = expr_call("取甲", [expr_text("甲", meta), expr_text("乙", meta)], meta)
  expect_error(
    module_with(common + [top_stmt(stmt_var("推断坏结果", true, Some(type_named("文本", meta)), inferred_bad, meta), meta)]),
    SE_TYPE_MISMATCH,
  )
}


test "泛型记录自引用字段实例化" {
  let meta = sun_meta(1)
  let link_struct = struct_generic_top(
    "链表",
    [type_param("T", meta)],
    [
      field_decl("值", "T", false, meta),
      @ast.FieldDecl::{
        name: "下一项",
        type_expr: @ast.TypeExpr::{
          kind: @ast.TypeKind::Option(
            type_named_args("链表", [type_named("T", meta)], meta),
          ),
          meta: meta,
        },
        is_mut: false,
        visibility: @ast.Visibility::Public,
        meta: meta,
      },
    ],
    meta,
  )
  let int_link = type_named_args("链表", [type_named("整数", meta)], meta)
  let head = struct_lit_expr(
    Some("链表"),
    [
      field_init("值", expr_int(1, meta), meta),
      field_init("下一项", expr_call("无值", [], meta), meta),
    ],
    meta,
  )
  expect_ok(
    module_with([
      link_struct,
      top_stmt(stmt_var("节点头", true, Some(int_link), head, meta), meta),
    ]),
  )
}
