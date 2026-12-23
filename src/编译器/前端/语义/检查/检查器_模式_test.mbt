// SunLot 语义层 · 职责：检查器细化类型、范围模式、错误多态与类型标注模式测试。

fn refined_top(
  name : String,
  base : @ast.TypeExpr,
  value_name : String,
  compile_time : Bool,
  body : @ast.Block,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::RefinedType(@ast.RefinedTypeDecl::{
      name: name,
      type_params: [],
      base_type: base,
      value_name: value_name,
      compile_time: compile_time,
      body: body,
      meta: meta,
    }),
    meta: meta,
  }
}

test "细化类型声明、谓词约束与类型标记" {
  let meta = sun_meta(1)
  let positive_body = block_tail(
    expr_binary(
      @ast.BinaryOp::Gt,
      expr_var("值", meta),
      expr_int(0, meta),
      meta,
    ),
    meta,
  )
  let positive = refined_top(
    "正数",
    type_named("整数", meta),
    "值",
    true,
    positive_body,
    meta,
  )
  let refined_var = stmt_var(
    "甲",
    true,
    Some(type_named("正数", meta)),
    expr_int(5, meta),
    meta,
  )
  let read_refined = fn_decl_node(
    "取正",
    [],
    [
      @ast.Param::{
        name: "数",
        pattern: None,
        type_expr: Some(type_named("正数", meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("正数", meta)),
    Some(block([stmt_return(Some(expr_var("数", meta)), meta)], meta)),
    None,
    meta,
  )
  expect_ok(module_with([positive, top_stmt(refined_var, meta), read_refined]))
  expect_error(
    module_with([
      positive,
      top_stmt(stmt_var("乙", true, Some(type_named("正数", meta)), expr_text("错", meta), meta), meta),
    ]),
    SE_TYPE_MISMATCH,
  )
  let bad_base = refined_top(
    "空细化",
    type_unit(meta),
    "值",
    false,
    block_tail(expr_bool(true, meta), meta),
    meta,
  )
  expect_error(module_with([bad_base]), SE_TYPE_MISMATCH)
  let bad_predicate = refined_top(
    "坏谓词",
    type_named("整数", meta),
    "值",
    false,
    block_tail(expr_int(1, meta), meta),
    meta,
  )
  expect_error(module_with([bad_predicate]), SE_TYPE_MISMATCH)
  let always_true = fn_decl_node(
    "总是真",
    [],
    [],
    Some(type_named("真伪", meta)),
    Some(block([stmt_return(Some(expr_bool(true, meta)), meta)], meta)),
    None,
    meta,
  )
  let runtime_only = refined_top(
    "非编译期",
    type_named("整数", meta),
    "值",
    true,
    block_tail(expr_call("总是真", [], meta), meta),
    meta,
  )
  expect_error(module_with([always_true, runtime_only]), SE_DECLARATION)
  let cycle_a = refined_top(
    "甲细化",
    type_named("乙细化", meta),
    "值",
    false,
    block_tail(expr_bool(true, meta), meta),
    meta,
  )
  let cycle_b = refined_top(
    "乙细化",
    type_named("甲细化", meta),
    "值",
    false,
    block_tail(expr_bool(true, meta), meta),
    meta,
  )
  expect_error(module_with([cycle_a, cycle_b]), SE_DECLARATION)
}


test "范围表达式、范围模式与表模式检查" {
  let meta = sun_meta(1)
  let range_expr = @ast.expr(
    @ast.ExprKind::Range(@ast.RangeExpr::{
      start: Some(expr_int(1, meta)),
      end: Some(expr_int(5, meta)),
      kind: @ast.RangeKind::Inclusive,
      meta: meta,
    }),
    meta,
  )
  expect_ok(
    module_with([
      top_stmt(stmt_var("范围值", true, None, range_expr, meta), meta),
    ]),
  )
  let bad_range = @ast.expr(
    @ast.ExprKind::Range(@ast.RangeExpr::{
      start: Some(expr_text("甲", meta)),
      end: Some(expr_text("乙", meta)),
      kind: @ast.RangeKind::Exclusive,
      meta: meta,
    }),
    meta,
  )
  expect_error(
    module_with([
      top_stmt(stmt_var("坏范围", true, None, bad_range, meta), meta),
    ]),
    SE_TYPE_MISMATCH,
  )
  let classify_match = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("数", meta),
      arms: [
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Range(
              Some(expr_int(1, meta)),
              Some(expr_int(5, meta)),
              @ast.RangeKind::Inclusive,
            ),
            meta: meta,
          },
          guard_expr: None,
          body: expr_int(1, meta),
          meta: meta,
        },
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Wildcard,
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
  let classify = fn_decl_node(
    "分类",
    [],
    [param("数", "整数", meta)],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(classify_match), meta)], meta)),
    None,
    meta,
  )
  expect_ok(module_with([classify]))
  let array_match = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("表值", meta),
      arms: [
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Array(
              [
                @ast.Pattern::{
                  kind: @ast.PatternKind::Var("首项"),
                  meta: meta,
                },
              ],
              true,
            ),
            meta: meta,
          },
          guard_expr: None,
          body: expr_var("首项", meta),
          meta: meta,
        },
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Array([], false),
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
  let head_fn = fn_decl_node(
    "取首项",
    [],
    [
      @ast.Param::{
        name: "表值",
        pattern: None,
        type_expr: Some(@ast.TypeExpr::{
          kind: @ast.TypeKind::Array(type_named("整数", meta)),
          meta: meta,
        }),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(array_match), meta)], meta)),
    None,
    meta,
  )
  expect_ok(module_with([head_fn]))
  let non_exhaustive_array = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("表值", meta),
      arms: [
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Array([], false),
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
  let head_bad = fn_decl_node(
    "取首项坏",
    [],
    [
      @ast.Param::{
        name: "表值",
        pattern: None,
        type_expr: Some(@ast.TypeExpr::{
          kind: @ast.TypeKind::Array(type_named("整数", meta)),
          meta: meta,
        }),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(non_exhaustive_array), meta)], meta)),
    None,
    meta,
  )
  expect_error(module_with([head_bad]), SE_NON_EXHAUSTIVE)
  let wrong_subject = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("数", meta),
      arms: [
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Array([], false),
            meta: meta,
          },
          guard_expr: None,
          body: expr_int(0, meta),
          meta: meta,
        },
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Wildcard,
            meta: meta,
          },
          guard_expr: None,
          body: expr_int(1, meta),
          meta: meta,
        },
      ],
      meta: meta,
    }),
    meta,
  )
  let wrong_fn = fn_decl_node(
    "错表模式",
    [],
    [param("数", "整数", meta)],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(wrong_subject), meta)], meta)),
    None,
    meta,
  )
  expect_error(module_with([wrong_fn]), SE_PATTERN_TYPE)
}

test "错误多态传播与闭合检查" {
  let meta = sun_meta(1)
  let read_error = fn_decl_node(
    "读错",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(
      block(
        [
          @ast.stmt(
            @ast.StmtKind::Raise(expr_text("失败", meta)),
            meta,
          ),
        ],
        meta,
      ),
    ),
    Some(@ast.EffectSpec::RaiseTypes([type_named("错误", meta)])),
    meta,
  )
  let forward = fn_decl_node(
    "传递错误",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block_tail(expr_call("读错", [], meta), meta)),
    Some(@ast.EffectSpec::RaisePolymorphic),
    meta,
  )
  let caller_ok = fn_decl_node(
    "调用者",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_call("传递错误", [], meta)), meta)], meta)),
    Some(@ast.EffectSpec::RaiseTypes([type_named("错误", meta)])),
    meta,
  )
  expect_ok(module_with([read_error, forward, caller_ok]))
  let caller_bad = fn_decl_node(
    "无声明调用者",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_call("传递错误", [], meta)), meta)], meta)),
    None,
    meta,
  )
  expect_error(module_with([read_error, forward, caller_bad]), SE_ERROR_EFFECT)
}

///|
/// 构造带类型标注的变量绑定模式。
fn typed_var_pattern(name : String, ty : String, meta : @ast.NodeMeta) -> @ast.Pattern {
  @ast.Pattern::{
    kind: @ast.PatternKind::Typed(
      @ast.Pattern::{ kind: @ast.PatternKind::Var(name), meta: meta },
      type_named(ty, meta),
    ),
    meta: meta,
  }
}

test "类型标注模式名称声明检查" {
  let meta = sun_meta(1)
  let good_decl = @ast.stmt(@ast.StmtKind::VarDecl(@ast.VarDecl::{
    name: "_",
    pattern: Some(typed_var_pattern("甲", "整数", meta)),
    type_expr: None,
    value: Some(expr_int(5, meta)),
    is_mut: false,
    visibility: @ast.Visibility::Private,
    meta: meta,
  }), meta)
  let good_fn = fn_top(
    "使用模式声明",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([good_decl, stmt_return(Some(expr_var("甲", meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_ok(module_with([good_fn]))
  let bad_decl = @ast.stmt(@ast.StmtKind::VarDecl(@ast.VarDecl::{
    name: "_",
    pattern: Some(typed_var_pattern("甲", "整数", meta)),
    type_expr: None,
    value: Some(expr_text("错", meta)),
    is_mut: false,
    visibility: @ast.Visibility::Private,
    meta: meta,
  }), meta)
  let bad_fn = fn_top(
    "坏模式声明",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([bad_decl, stmt_return(Some(expr_int(0, meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  expect_error(module_with([bad_fn]), SE_TYPE_MISMATCH)
}
