///|
/// 派生实现基础：语法树表达式、类型与方法的构造辅助。

// SunLot MoonBit 前端 · 职责：由派生属性生成实现方法与实现声明。

///|
/// 派生节点位置计数器。派生代码没有自己的源码位置，只能沿用派生命中位置；
/// 语义检查按文件与起止位置登记表达式类型，位置相同会互相覆盖，导致推导出的
/// 字段类型串到其它派生方法上。这里为每个派生节点分配递增的列偏移，
/// 使登记与查询一一对应，诊断仍落在派生命中的位置附近。
struct DeriveMetaCounter {
  mut next : Int
}

let derive_meta_counter : DeriveMetaCounter = { next: 0 }

///|
/// 为派生节点分配唯一位置。
fn derive_meta(base : @ast.NodeMeta) -> @ast.NodeMeta {
  derive_meta_counter.next = derive_meta_counter.next + 1
  let offset = derive_meta_counter.next
  {
    ..base,
    span: {
      start: {
        line: base.span.start.line,
        column: base.span.start.column + offset,
      },
      end: { line: base.span.end.line, column: base.span.end.column + offset },
    },
  }
}

///|
/// 构造表达式节点。
fn derive_expr(kind : @ast.ExprKind, meta : @ast.NodeMeta) -> @ast.Expr {
  { kind, meta: derive_meta(meta) }
}

///|
/// 构造整数字面量。
fn derive_int(value : Int, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Literal(@ast.Literal::Int(value)), meta)
}

///|
/// 构造文本字面量。
fn derive_text(value : String, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Literal(@ast.Literal::String(value)), meta)
}

///|
/// 构造布尔字面量。
fn derive_bool(value : Bool, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Literal(@ast.Literal::Bool(value)), meta)
}

///|
/// 构造变量引用。
fn derive_var(name : String, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Var(name), meta)
}

///|
/// 构造字段访问。
fn derive_member(
  object : @ast.Expr,
  name : String,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let member_meta = derive_meta(meta)
  derive_expr(@ast.ExprKind::Member({
    object,
    member_name: name,
    meta: member_meta,
  }), meta)
}

///|
/// 构造实参标签列表。
fn derive_labels(args : Array[@ast.Expr]) -> Array[String?] {
  let labels : Array[String?] = []
  for _ in args {
    labels.push(None)
  }
  labels
}

///|
/// 构造方法调用。
fn derive_method_call(
  object : @ast.Expr,
  name : String,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Call({
    callee: derive_member(object, name, meta),
    args,
    arg_labels: derive_labels(args),
    arg_optionals: [],
    style: @ast.CallStyle::Method,
    type_args: [],
    meta,
  }), meta)
}

///|
/// 构造普通调用。
fn derive_call(
  callee : @ast.Expr,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Call({
    callee,
    args,
    arg_labels: derive_labels(args),
    arg_optionals: [],
    style: @ast.CallStyle::Direct,
    type_args: [],
    meta,
  }), meta)
}

///|
/// 构造二元表达式。
fn derive_binary(
  op : @ast.BinaryOp,
  left : @ast.Expr,
  right : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_expr(@ast.ExprKind::Binary({
    op,
    left,
    right,
    meta,
  }), meta)
}

///|
/// 构造单表达式语句块。
fn derive_block(expr : @ast.Expr, meta : @ast.NodeMeta) -> @ast.Block {
  { stmts: [], tail: Some(expr), meta: derive_meta(meta) }
}

///|
/// 构造条件表达式。
fn derive_if(
  condition : @ast.Expr,
  then_expr : @ast.Expr,
  else_expr : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_expr(@ast.ExprKind::IfExpr({
    condition,
    then_block: derive_block(then_expr, meta),
    else_block: Some(derive_block(else_expr, meta)),
    meta,
  }), meta)
}

///|
/// 构造文本插值表达式。
fn derive_interp(
  parts : Array[@ast.StringPart],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let interp_meta = derive_meta(meta)
  derive_expr(
    @ast.ExprKind::StringInterp({ parts, receiver: None, meta: interp_meta }),
    meta,
  )
}

///|
/// 构造模式节点。
fn derive_pattern(kind : @ast.PatternKind, meta : @ast.NodeMeta) -> @ast.Pattern {
  { kind, meta: derive_meta(meta) }
}

///|
/// 构造匹配表达式。
fn derive_match(
  scrutinee : @ast.Expr,
  arms : Array[@ast.MatchArm],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let match_meta = derive_meta(meta)
  derive_expr(@ast.ExprKind::MatchExpr({ scrutinee, arms, meta: match_meta }), meta)
}

///|
/// 构造匹配分支。
fn derive_arm(
  pattern : @ast.Pattern,
  body : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.MatchArm {
  { pattern, guard_expr: None, body, meta: derive_meta(meta) }
}

///|
/// 构造参数。
fn derive_param(
  name : String,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Param {
  {
    name,
    pattern: None,
    type_expr: Some(type_expr),
    is_mut: false,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta: derive_meta(meta),
  }
}

///|
/// 构造类型表达式。
fn derive_type(kind : @ast.TypeKind, meta : @ast.NodeMeta) -> @ast.TypeExpr {
  { kind, meta: derive_meta(meta) }
}

///|
/// 构造命名类型表达式。
fn derive_named_type(name : String, meta : @ast.NodeMeta) -> @ast.TypeExpr {
  derive_type(@ast.TypeKind::Named(name, None, []), meta)
}

///|
/// 构造实现方法声明。
fn derive_method(
  name : String,
  params : Array[@ast.Param],
  ret : @ast.TypeExpr,
  body : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.FunctionDecl {
  {
    name,
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params,
    return_type: Some(ret),
    body: Some(derive_block(body, meta)),
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    autofill_labels: [],
    extern_name: None,
    intrinsic: None,
    meta: derive_meta(meta),
  }
}

///|
/// 派生方法使用的接收者表达式。
fn derive_self(meta : @ast.NodeMeta) -> @ast.Expr {
  derive_var("自身", meta)
}

///|
/// 派生方法使用的对端表达式。
fn derive_other(meta : @ast.NodeMeta) -> @ast.Expr {
  derive_var("对端", meta)
}

///|
/// 构造接收者与对端参数。
fn derive_self_params(
  with_other : Bool,
  meta : @ast.NodeMeta,
) -> Array[@ast.Param] {
  let self_ty = derive_type(@ast.TypeKind::SelfType, meta)
  let params : Array[@ast.Param] = [derive_param("自身", self_ty, meta)]
  if with_other {
    params.push(derive_param("对端", self_ty, meta))
  }
  params
}

///|
/// 标量类型名集合。
fn derive_scalar_type(name : String) -> Bool {
  match name {
    "Bool" | "Byte" | "Char" | "Int" | "Int8" | "Int16" | "Int32" |
    "Int64" | "UInt" | "UInt16" | "UInt32" | "UInt64" | "Float" |
    "Double" | "String" | "StringView" | "Text" => true
    _ => false
  }
}

///|
/// 可直接用大小比较的标量类型集合。
/// `Bool` 没有大小关系（核心库只提供 `Compare::compare`），三路比较按方法调用生成。
fn derive_ordered_scalar(name : String) -> Bool {
  if name == "Bool" {
    return false
  }
  derive_scalar_type(name)
}

///|
/// 把布尔值映射为可比较的序号：假为 0，真为 1。
fn derive_bool_rank(expr : @ast.Expr, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_if(expr, derive_int(1, meta), derive_int(0, meta), meta)
}

///|
/// 取类型表达式的显示名称。
fn derive_type_name(type_expr : @ast.TypeExpr) -> String {
  match type_expr.kind {
    @ast.TypeKind::Named(name, _, _) => name
    _ => ""
  }
}

///|
/// 构造字段访问方法调用。
fn derive_field_method(
  field : String,
  method : String,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_method_call(derive_member(derive_self(meta), field, meta), method, [], meta)
}

///|
/// 构造对端字段访问方法调用。
fn derive_other_field_method(
  field : String,
  method : String,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_method_call(
    derive_member(derive_other(meta), field, meta), method, [], meta,
  )
}

///|
/// 构造元组下标访问表达式。
fn derive_tuple_item(
  tuple_expr : @ast.Expr,
  index : Int,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let index_meta = derive_meta(meta)
  derive_expr(@ast.ExprKind::Index({
    object: tuple_expr,
    index: derive_int(index, meta),
    meta: index_meta,
  }), meta)
}


///|
/// 判断类型表达式是否包含指定类型参数。
fn derive_type_uses_param(
  type_expr : @ast.TypeExpr,
  param : String,
) -> Bool {
  let any_in = fn(items : Array[@ast.TypeExpr]) -> Bool {
    let mut found = false
    for item in items {
      if derive_type_uses_param(item, param) {
        found = true
      }
    }
    found
  }
  match type_expr.kind {
    @ast.TypeKind::Named(name, _, args) =>
      name == param || any_in(args)
    @ast.TypeKind::Tuple(items) => any_in(items)
    @ast.TypeKind::Array(item) | @ast.TypeKind::FixedArray(item) |
    @ast.TypeKind::Option(item) | @ast.TypeKind::Ref(item) =>
      derive_type_uses_param(item, param)
    @ast.TypeKind::Map(key, value) =>
      derive_type_uses_param(key, param) ||
      derive_type_uses_param(value, param)
    @ast.TypeKind::Result(ok, err) =>
      derive_type_uses_param(ok, param) ||
      derive_type_uses_param(err, param)
    @ast.TypeKind::Function(params, ret, effect) => {
      let mut found = any_in(params)
      match ret {
        Some(found_ret) => if derive_type_uses_param(found_ret, param) {
          found = true
        }
        None => ()
      }
      match effect {
        Some(@ast.EffectSpec::RaiseTypes(types)) => if any_in(types) {
          found = true
        }
        _ => ()
      }
      found
    }
    _ => false
  }
}

///|
/// 判断派生目标是否把类型参数用于字段或载荷。
fn derive_generic_payload_used(
  type_params : Array[@ast.TypeParam],
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
) -> Bool {
  for param in type_params {
    for field in fields {
      if derive_type_uses_param(field.type_expr, param.name) {
        return true
      }
    }
    for variant in variants {
      match variant.payload {
        @ast.EnumPayload::Unit => ()
        @ast.EnumPayload::Tuple(types) => for item in types {
          if derive_type_uses_param(item, param.name) {
            return true
          }
        }
        @ast.EnumPayload::Record(record_fields) => for field in record_fields {
          if derive_type_uses_param(field.type_expr, param.name) {
            return true
          }
        }
      }
    }
  }
  false
}
