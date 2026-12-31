// SunLot 语义层 · 职责：降级对接元数据测试：泛型、记录、枚举、特质、闭包、细化与错误传播。

///|
/// 构造分析测试用包并返回完整语义输出；分析失败直接中止测试。
fn dc_analyze(items : Array[@ast.TopItem]) -> SemanticOutput {
  let meta = sun_meta(1)
  let package_node = @ast.PackageNode::{
    name: Some("主包"),
    items: items,
    meta: meta,
  }
  match analyze_package_parts(
    package_node, "示例", "主包", [], builtin_type_rules(),
  ) {
    Ok(output) => output
    Err(diagnostics) => abort(
      "预期语义分析通过，实际错误：" + diagnostics[0].code + " " +
      diagnostics[0].message,
    )
  }
}

///|
/// 在完整已检查声明中按节点种类查找首个节点。
fn dc_find_node_by_kind(
  declarations : CheckedDeclarations,
  kind : String,
) -> CheckedTypedNode? {
  let mut found : CheckedTypedNode? = None
  for node in declarations.nodes {
    if found is None && node.kind == kind {
      found = Some(node)
    }
  }
  found
}

///|
/// 在指定函数体中按节点种类查找首个节点。
fn dc_find_function_node_by_kind(
  output : SemanticOutput,
  function_name : String,
  kind : String,
) -> CheckedTypedNode? {
  let declarations = output.checked_declarations
  let body = match declarations.function_body(function_name) {
    Some(found) => found
    None => abort("缺少函数体：" + function_name)
  }
  let mut found : CheckedTypedNode? = None
  for node_id in body.node_ids {
    match declarations.find_node(node_id) {
      Some(node) => if found is None && node.kind == kind {
        found = Some(node)
      }
      None => abort("函数体节点索引缺失")
    }
  }
  found
}

///|
/// 构造带方法调用的调用表达式。
fn dc_method_call(
  receiver : @ast.Expr,
  method_name : String,
  args : Array[@ast.Expr],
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
  @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: callee,
      args: args,
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Method,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
}

test "降级对接：泛型函数调用与记录构造解析" {
  let meta = sun_meta(1)
  let generic_fn = fn_decl_node(
    "恒等",
    [type_param("元素", meta)],
    [param("值", "元素", meta)],
    Some(type_named("元素", meta)),
    Some(block([stmt_return(Some(expr_var("值", meta)), meta)], meta)),
    None,
    meta,
  )
  let use_fn = fn_decl_node(
    "使用恒等",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(
      block(
        [stmt_return(Some(expr_call("恒等", [expr_int(5, meta)], meta)), meta)],
        meta,
      ),
    ),
    None,
    meta,
  )
  let builtin_fn = fn_decl_node(
    "内建检查",
    [],
    [],
    Some(type_unit(meta)),
    Some(block_tail(
      expr_call("assert_true", [expr_bool(true, meta)], meta), meta,
    )),
    None,
    meta,
  )
  let box = struct_generic_top(
    "盒子",
    [type_param("T", meta)],
    [field_decl("内容", "T", false, meta)],
    meta,
  )
  let box_value = top_stmt(
    stmt_var(
      "整数盒",
      false,
      Some(type_named_args("盒子", [type_named("整数", meta)], meta)),
      struct_lit_expr(
        Some("盒子"),
        [field_init("内容", expr_int(7, meta), meta)],
        meta,
      ),
      meta,
    ),
    meta,
  )
  let output = dc_analyze([generic_fn, use_fn, builtin_fn, box, box_value])
  let call_node = match dc_find_function_node_by_kind(output, "使用恒等", "调用") {
    Some(node) => node
    None => abort("缺少函数调用节点")
  }
  match call_node.call_resolution() {
    Some(resolution) => {
      assert_eq(resolution.callee_symbol_key, "示例/主包::恒等")
      assert_eq(resolution.callee_display_name, "恒等")
      assert_eq(resolution.is_builtin, false)
      assert_eq(resolution.trait_dispatch, false)
      assert_eq(resolution.impl_target, None)
      assert_eq(resolution.type_arguments.length(), 1)
      assert_eq(type_text(resolution.type_arguments[0]), "整数")
    }
    None => abort("泛型调用缺少调用解析元数据")
  }
  let builtin_node = match dc_find_function_node_by_kind(output, "内建检查", "调用") {
    Some(node) => node
    None => abort("缺少内建调用节点")
  }
  match builtin_node.call_resolution() {
    Some(resolution) => {
      assert_eq(resolution.callee_symbol_key, "assert_true")
      assert_eq(resolution.callee_display_name, "assert_true")
      assert_eq(resolution.is_builtin, true)
      assert_eq(resolution.trait_dispatch, false)
      assert_eq(resolution.type_arguments.length(), 0)
    }
    None => abort("内建调用缺少调用解析元数据")
  }
  let literal_node = match dc_find_node_by_kind(output.checked_declarations, "记录字面量") {
    Some(node) => node
    None => abort("缺少记录字面量节点")
  }
  match literal_node.struct_construct_resolution() {
    Some(resolution) => {
      assert_eq(resolution.struct_type_id.display_name, "盒子")
      assert_eq(resolution.type_arguments.length(), 1)
      assert_eq(type_text(resolution.type_arguments[0]), "整数")
      assert_eq(resolution.fields.length(), 1)
      assert_eq(resolution.fields[0].field_name, "内容")
      assert_eq(resolution.fields[0].payload_index, 0)
      assert_eq(type_text(resolution.fields[0].ty), "整数")
    }
    None => abort("记录构造缺少构造解析元数据")
  }
}

test "降级对接：枚举构造、模式匹配与字段访问解析" {
  let meta = sun_meta(1)
  let shape_enum = enum_top(
    "形状",
    [
      variant_tuple("圆形", [type_named("整数", meta)], meta),
      variant_field(
        "矩形",
        [
          field_decl("宽", "整数", false, meta),
          field_decl("高", "整数", false, meta),
        ],
        meta,
      ),
    ],
    @ast.Visibility::PublicAll,
    meta,
  )
  let circle_value = top_stmt(
    stmt_var(
      "圆值",
      false,
      Some(type_named("形状", meta)),
      expr_call("圆形", [expr_int(5, meta)], meta),
      meta,
    ),
    meta,
  )
  let match_expr = @ast.expr(
    @ast.ExprKind::MatchExpr(@ast.MatchExpr::{
      scrutinee: expr_var("形", meta),
      arms: [
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Constructor(
              "圆形",
              None,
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
          body: expr_var("半径", meta),
          meta: meta,
        },
        @ast.MatchArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::ConstructorFields(
              "矩形",
              None,
              [
                @ast.FieldPattern::{
                  name: "宽",
                  pattern: None,
                  is_pun: true,
                  meta: meta,
                },
                @ast.FieldPattern::{
                  name: "高",
                  pattern: None,
                  is_pun: true,
                  meta: meta,
                },
              ],
            ),
            meta: meta,
          },
          guard_expr: None,
          body: expr_binary(
            @ast.BinaryOp::Add,
            expr_var("宽", meta),
            expr_var("高", meta),
            meta,
          ),
          meta: meta,
        },
      ],
      meta: meta,
    }),
    meta,
  )
  let area_fn = fn_decl_node(
    "面积",
    [],
    [param("形", "形状", meta)],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(match_expr), meta)], meta)),
    None,
    meta,
  )
  let output = dc_analyze([shape_enum, circle_value, area_fn])
  let ctor_node = match dc_find_node_by_kind(output.checked_declarations, "调用") {
    Some(node) => node
    None => abort("缺少枚举构造调用节点")
  }
  match ctor_node.call_resolution() {
    Some(resolution) => {
      assert_eq(resolution.callee_display_name, "圆形")
      assert_eq(resolution.is_builtin, false)
      assert_eq(resolution.callee_symbol_key, "示例/主包::V圆形")
    }
    None => abort("枚举构造调用缺少调用解析元数据")
  }
  match ctor_node.enum_construct_resolution() {
    Some(resolution) => {
      assert_eq(resolution.enum_type_id.display_name, "形状")
      assert_eq(resolution.variant_display_name, "圆形")
      assert_eq(resolution.variant_symbol_key, "示例/主包::V圆形")
      assert_eq(resolution.discriminant, 0)
      assert_eq(resolution.payload_fields.length(), 1)
      assert_eq(resolution.payload_fields[0].field_name, "0")
      assert_eq(resolution.payload_fields[0].payload_index, 0)
      assert_eq(type_text(resolution.payload_fields[0].ty), "整数")
    }
    None => abort("枚举构造调用缺少枚举构造解析元数据")
  }
  let match_node = match dc_find_function_node_by_kind(output, "面积", "模式匹配表达式") {
    Some(node) => node
    None => abort("缺少模式匹配表达式节点")
  }
  match match_node.pattern_match_resolution() {
    Some(resolution) => {
      assert_eq(type_text(resolution.scrutinee_type), "形状")
      assert_eq(resolution.arms.length(), 2)
      assert_eq(resolution.arms[0].arm_index, 0)
      assert_eq(resolution.arms[0].cases.length(), 1)
      let circle_case = resolution.arms[0].cases[0]
      assert_eq(circle_case.variant_display_name, Some("圆形"))
      assert_eq(circle_case.discriminant, Some(0))
      assert_eq(circle_case.payload_fields[0].field_name, "0")
      assert_eq(circle_case.payload_fields[0].binding_name, Some("半径"))
      assert_eq(resolution.arms[1].arm_index, 1)
      let rect_case = resolution.arms[1].cases[0]
      assert_eq(rect_case.variant_display_name, Some("矩形"))
      assert_eq(rect_case.discriminant, Some(1))
      assert_eq(rect_case.payload_fields[0].field_name, "宽")
      assert_eq(rect_case.payload_fields[0].binding_name, Some("宽"))
      assert_eq(rect_case.payload_fields[1].field_name, "高")
      assert_eq(rect_case.payload_fields[1].payload_index, 1)
      assert_eq(rect_case.payload_fields[1].binding_name, Some("高"))
    }
    None => abort("模式匹配缺少匹配解析元数据")
  }
  let field_fn = fn_decl_node(
    "取宽",
    [],
    [param("形", "形状", meta)],
    Some(type_named("整数", meta)),
    Some(block([
      stmt_return(Some(expr_member(
        expr_call("矩形", [expr_int(1, meta), expr_int(2, meta)], meta),
        "宽",
        meta,
      )), meta),
    ], meta)),
    None,
    meta,
  )
  let field_output = dc_analyze([shape_enum, field_fn])
  let member_node = match dc_find_function_node_by_kind(field_output, "取宽", "成员访问") {
    Some(node) => node
    None => abort("缺少字段访问节点")
  }
  match member_node.field_resolution() {
    Some(resolution) => {
      assert_eq(resolution.owner_kind, FieldOwnerEnum)
      assert_eq(resolution.field_name, "宽")
      assert_eq(type_text(resolution.field_type.unwrap()), "整数")
      assert_eq(resolution.method_target, None)
      match resolution.owner_type_id {
        Some(id) => assert_eq(id.display_name, "形状")
        None => abort("枚举字段访问缺少类型标识")
      }
    }
    None => abort("字段访问缺少字段解析元数据")
  }
}

test "降级对接：特质方法分派与具体实现目标" {
  let meta = sun_meta(1)
  let trait_decl = @ast.TraitDecl::{
    name: "可读",
    type_params: [],
    super_traits: [],
    methods: [
      @ast.MethodSig::{
        name: "读取",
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
        effect: None,
        meta: meta,
      },
    ],
    visibility: @ast.Visibility::Public,
    meta: meta,
  }
  let box_struct = struct_top(
    "盒",
    [field_decl("值", "整数", false, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  let impl_decl = @ast.ImplDecl::{
    type_params: [],
    trait_type: Some(type_named("可读", meta)),
    for_type: type_named("盒", meta),
    methods: [
      @ast.FunctionDecl::{
        autofill_labels: [],
        name: "读取",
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
        body: Some(block(
          [stmt_return(Some(expr_member(expr_var("自身", meta), "值", meta)), meta)],
          meta,
        )),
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
  let read_fn = fn_decl_node(
    "取盒值",
    [],
    [param("盒", "盒", meta)],
    Some(type_named("整数", meta)),
    Some(block(
      [
        stmt_return(
          Some(dc_method_call(expr_var("盒", meta), "读取", [], meta)),
          meta,
        ),
      ],
      meta,
    )),
    None,
    meta,
  )
  let output = dc_analyze([
    @ast.TopItem::{ kind: @ast.TopItemKind::Trait(trait_decl), meta: meta },
    box_struct,
    @ast.TopItem::{ kind: @ast.TopItemKind::Impl(impl_decl), meta: meta },
    read_fn,
  ])
  let call_node = match dc_find_function_node_by_kind(output, "取盒值", "调用") {
    Some(node) => node
    None => abort("缺少方法调用节点")
  }
  match call_node.call_resolution() {
    Some(resolution) => {
      assert_eq(resolution.is_builtin, false)
      assert_eq(resolution.trait_dispatch, true)
      assert_eq(resolution.trait_method_name, Some("读取"))
      match resolution.trait_id {
        Some(id) => assert_eq(id.display_name, "可读")
        None => abort("trait 分派缺少特质标识")
      }
      match resolution.impl_target {
        Some(target) => {
          assert_eq(target, resolution.callee_symbol_key)
          assert_eq(target, "示例/主包::#impl:盒::读取")
        }
        None => abort("trait 分派缺少具体实现方法目标")
      }
    }
    None => abort("方法调用缺少调用解析元数据")
  }
  match call_node.field_resolution() {
    Some(resolution) => {
      assert_eq(resolution.owner_kind, FieldOwnerMethod)
      assert_eq(resolution.field_name, "读取")
      match resolution.owner_type_id {
        Some(id) => assert_eq(id.display_name, "盒")
        None => abort("方法调用缺少接收者类型标识")
      }
      match resolution.method_target {
        Some(target) => assert_eq(
          target, "示例/主包::#impl:盒::读取",
        )
        None => abort("方法调用缺少方法目标")
      }
    }
    None => abort("方法调用缺少字段访问解析元数据")
  }
}

test "降级对接：闭包捕获列表" {
  let meta = sun_meta(1)
  let closure_expr = @ast.expr(
    @ast.ExprKind::Closure(@ast.ClosureExpr::{
      params: [],
      return_type: Some(type_named("整数", meta)),
      body: block_tail(
        @ast.expr(
          @ast.ExprKind::IfExpr(@ast.IfExpr::{
            condition: expr_var("乙", meta),
            then_block: block_tail(expr_var("甲", meta), meta),
            else_block: Some(block_tail(expr_int(0, meta), meta)),
            meta: meta,
          }),
          meta,
        ),
        meta,
      ),
      is_async: false,
      effect: None,
      meta: meta,
    }),
    meta,
  )
  let outer_fn = fn_decl_node(
    "外层",
    [],
    [
      @ast.Param::{
        name: "甲",
        pattern: None,
        type_expr: Some(type_named("整数", meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
      @ast.Param::{
        name: "乙",
        pattern: None,
        type_expr: Some(type_named("真伪", meta)),
        is_mut: true,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block(
      [
        stmt_var("闭", false, None, closure_expr, meta),
        stmt_return(Some(expr_call("闭", [], meta)), meta),
      ],
      meta,
    )),
    None,
    meta,
  )
  let output = dc_analyze([outer_fn])
  let closure_node = match dc_find_function_node_by_kind(output, "外层", "匿名函数") {
    Some(node) => node
    None => abort("缺少匿名函数节点")
  }
  match closure_node.closure_metadata() {
    Some(metadata) => {
      assert_eq(metadata.captures.length(), 2)
      let mut found_alpha = false
      let mut found_beta = false
      for capture in metadata.captures {
        if capture.name == "甲" {
          found_alpha = true
          assert_eq(capture.display_name, "甲")
          assert_eq(type_text(capture.ty), "整数")
          assert_eq(capture.mode, ClosureCaptureMode::ByValue)
          assert_eq(capture.source.local, true)
          assert_eq(capture.source.symbol_name, "甲")
          assert_eq(capture.source_symbol_key, "示例/主包::甲")
        }
        if capture.name == "乙" {
          found_beta = true
          assert_eq(capture.display_name, "乙")
          assert_eq(type_text(capture.ty), "真伪")
          assert_eq(capture.mode, ClosureCaptureMode::Shared)
          assert_eq(capture.source.local, true)
          assert_eq(capture.source.symbol_name, "乙")
          assert_eq(capture.source_symbol_key, "示例/主包::乙")
        }
      }
      assert_eq(found_alpha, true)
      assert_eq(found_beta, true)
    }
    None => abort("匿名函数缺少闭包捕获元数据")
  }
}

test "降级对接：细化类型校验元数据" {
  let meta = sun_meta(1)
  let predicate_body = block_tail(
    expr_binary(
      @ast.BinaryOp::Gt,
      expr_var("值", meta),
      expr_int(0, meta),
      meta,
    ),
    meta,
  )
  let compile_time_refined = refined_top(
    "正数",
    type_named("整数", meta),
    "值",
    true,
    predicate_body,
    meta,
  )
  let runtime_refined = refined_top(
    "非负数",
    type_named("整数", meta),
    "值",
    false,
    predicate_body,
    meta,
  )
  let positive_var = top_stmt(
    stmt_var(
      "甲",
      false,
      Some(type_named("正数", meta)),
      expr_int(5, meta),
      meta,
    ),
    meta,
  )
  let non_negative_var = top_stmt(
    stmt_var(
      "乙",
      false,
      Some(type_named("非负数", meta)),
      expr_int(3, meta),
      meta,
    ),
    meta,
  )
  let output = dc_analyze([
    compile_time_refined,
    runtime_refined,
    positive_var,
    non_negative_var,
  ])
  let declarations = output.checked_declarations
  let compile_meta = match declarations.refinement("示例/主包::T正数") {
    Some(found) => found
    None => abort("缺少编译期细化类型元数据")
  }
  assert_eq(compile_meta.refined_type_id.display_name, "正数")
  assert_eq(type_text(compile_meta.base_type), "整数")
  assert_eq(compile_meta.predicate_name, "值")
  assert_eq(
    compile_meta.predicate_symbol_key.contains("#refine:T正数::值"),
    true,
  )
  assert_eq(compile_meta.parameter_types.length(), 1)
  assert_eq(type_text(compile_meta.parameter_types[0]), "整数")
  assert_eq(compile_meta.mode, RefinementCheckMode::CompileTime)
  let runtime_meta = match declarations.refinement("示例/主包::T非负数") {
    Some(found) => found
    None => abort("缺少运行期细化类型元数据")
  }
  assert_eq(runtime_meta.mode, RefinementCheckMode::Runtime)
  let mut attached = false
  for node in declarations.nodes {
    match node.refinement_metadata() {
      Some(refinement) => if refinement.refined_type_id.display_name == "正数" {
        attached = true
        assert_eq(refinement.mode, RefinementCheckMode::CompileTime)
        assert_eq(type_text(refinement.base_type), "整数")
      }
      None => ()
    }
  }
  assert_eq(attached, true)
}

test "降级对接：错误传播目标与尝试执行捕获类型" {
  let meta = sun_meta(1)
  let read_error = fn_decl_node(
    "读错",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block(
      [
        @ast.stmt(
          @ast.StmtKind::Raise(expr_text("失败", meta)),
          meta,
        ),
      ],
      meta,
    )),
    Some(@ast.EffectSpec::RaiseTypes([type_named("错误", meta)])),
    meta,
  )
  let propagate_expr = @ast.expr(
    @ast.ExprKind::Propagate(@ast.PropagateExpr::{
      expr: expr_call("读错", [], meta),
      mode: @ast.PropagateMode::Propagate,
      meta: meta,
    }),
    meta,
  )
  let forward = fn_decl_node(
    "传递错误",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block_tail(propagate_expr, meta)),
    Some(@ast.EffectSpec::RaisePolymorphic),
    meta,
  )
  let try_expr = @ast.expr(
    @ast.ExprKind::TryExpr(@ast.TryExpr::{
      body: expr_call("读错", [], meta),
      catches: [
        @ast.CatchExprArm::{
          pattern: @ast.Pattern::{
            kind: @ast.PatternKind::Constructor(
              "报错",
              None,
              [
                @ast.Pattern::{
                  kind: @ast.PatternKind::Var("说明"),
                  meta: meta,
                },
              ],
            ),
            meta: meta,
          },
          body: expr_int(0, meta),
          meta: meta,
        },
      ],
      no_error_name: None,
      no_error_expr: Some(expr_int(1, meta)),
      meta: meta,
    }),
    meta,
  )
  let catch_fn = fn_decl_node(
    "捕获错误",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block_tail(try_expr, meta)),
    None,
    meta,
  )
  let output = dc_analyze([read_error, forward, catch_fn])
  let raise_node = match dc_find_function_node_by_kind(output, "读错", "报错语句") {
    Some(node) => node
    None => abort("缺少报错语句节点")
  }
  match raise_node.error_flow_resolution() {
    Some(flow) => {
      assert_eq(flow.target, ErrorPropagateToCaller)
      assert_eq(flow.effect_types.length(), 1)
      assert_eq(type_text(flow.effect_types[0]), "错误")
      match flow.target_function_symbol {
        Some(key) => assert_eq(key, "示例/主包::读错")
        None => abort("报错语句缺少目标函数符号")
      }
    }
    None => abort("报错语句缺少错误传播元数据")
  }
  let propagate_node = match dc_find_function_node_by_kind(
    output, "传递错误", "错误传播",
  ) {
    Some(node) => node
    None => abort("缺少错误传播节点")
  }
  match propagate_node.error_flow_resolution() {
    Some(flow) => {
      assert_eq(flow.target, ErrorPropagateToCaller)
      assert_eq(flow.effect_types.length(), 1)
      assert_eq(type_text(flow.effect_types[0]), "错误")
      match flow.target_function_symbol {
        Some(key) => assert_eq(key, "示例/主包::传递错误")
        None => abort("错误传播缺少目标函数符号")
      }
      assert_eq(propagate_node.effects.length(), 1)
      assert_eq(type_text(propagate_node.effects[0]), "错误")
    }
    None => abort("错误传播缺少错误传播元数据")
  }
  let try_node = match dc_find_function_node_by_kind(
    output, "捕获错误", "错误捕获",
  ) {
    Some(node) => node
    None => abort("缺少错误捕获节点")
  }
  match try_node.try_catch_resolution() {
    Some(resolution) => {
      assert_eq(type_text(resolution.captured_error_type), "错误")
      assert_eq(resolution.exhaustive, true)
      assert_eq(resolution.uncaught_error_types.length(), 0)
      assert_eq(resolution.arms.length(), 1)
      assert_eq(resolution.arms[0].cases.length(), 1)
      assert_eq(resolution.arms[0].cases[0].variant_name, Some("Failure"))
      assert_eq(resolution.arms[0].cases[0].payload_fields.length(), 1)
      assert_eq(
        resolution.arms[0].cases[0].payload_fields[0].binding_name,
        Some("说明"),
      )
      assert_eq(
        type_equal(
          resolution.arms[0].cases[0].payload_fields[0].ty,
          Type::Text,
        ),
        true,
      )
    }
    None => abort("错误捕获缺少尝试执行解析元数据")
  }
}
