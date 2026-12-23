// SunLot MoonBit 前端 · 职责：由派生属性生成实现方法与实现声明。

///|
/// 构造表达式节点。
fn derive_expr(kind : @ast.ExprKind, meta : @ast.NodeMeta) -> @ast.Expr {
  { kind, meta }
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
  derive_expr(@ast.ExprKind::Member({
    object,
    member_name: name,
    meta,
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
  { stmts: [], tail: Some(expr), meta }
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
  derive_expr(@ast.ExprKind::StringInterp({ parts, meta }), meta)
}

///|
/// 构造模式节点。
fn derive_pattern(kind : @ast.PatternKind, meta : @ast.NodeMeta) -> @ast.Pattern {
  { kind, meta }
}

///|
/// 构造匹配表达式。
fn derive_match(
  scrutinee : @ast.Expr,
  arms : Array[@ast.MatchArm],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_expr(@ast.ExprKind::MatchExpr({ scrutinee, arms, meta }), meta)
}

///|
/// 构造匹配分支。
fn derive_arm(
  pattern : @ast.Pattern,
  body : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.MatchArm {
  { pattern, guard_expr: None, body, meta }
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
    meta,
  }
}

///|
/// 构造类型表达式。
fn derive_type(kind : @ast.TypeKind, meta : @ast.NodeMeta) -> @ast.TypeExpr {
  { kind, meta }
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
    extern_symbols: [],
    meta,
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
  derive_expr(@ast.ExprKind::Index({
    object: tuple_expr,
    index: derive_int(index, meta),
    meta,
  }), meta)
}

///|
/// 构造值的 Show 字符串表达式。
fn derive_show_value(
  value : @ast.Expr,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match type_expr.kind {
    @ast.TypeKind::Tuple(items) => {
      let mut result = derive_text("(", meta)
      for i in 0..<items.length() {
        if i > 0 {
          result = derive_binary(
            @ast.BinaryOp::Add, result, derive_text(", ", meta), meta,
          )
        }
        result = derive_binary(
          @ast.BinaryOp::Add,
          result,
          derive_show_value(
            derive_tuple_item(value, i, meta), items[i], meta,
          ),
          meta,
        )
      }
      derive_binary(@ast.BinaryOp::Add, result, derive_text(")", meta), meta)
    }
    _ => derive_method_call(value, "to_string", [], meta)
  }
}

///|
/// 构造字段相等表达式。
fn derive_field_equal(
  field : String,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let self_value = derive_member(derive_self(meta), field, meta)
  let other_value = derive_member(derive_other(meta), field, meta)
  derive_payload_equal(self_value, other_value, type_expr, meta)
}

///|
/// 构造字段比较表达式，按升序返回 -1、0 或 1。
fn derive_field_compare(
  field : String,
  type_expr : @ast.TypeExpr,
  rest : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let self_value = derive_member(derive_self(meta), field, meta)
  let other_value = derive_member(derive_other(meta), field, meta)
  derive_payload_compare(self_value, other_value, type_expr, rest, meta)
}

///|
/// 构造字段哈希表达式。
fn derive_field_hash(
  field : String,
  acc : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let hashed = derive_field_method(field, "hash", meta)
  let combined = derive_binary(
    @ast.BinaryOp::Add,
    derive_binary(@ast.BinaryOp::Mul, acc, derive_int(31, meta), meta),
    hashed,
    meta,
  )
  combined
}

///|
/// 构造结构体显示的插值片段。
fn derive_struct_show_parts(
  type_name : String,
  fields : Array[@ast.FieldDecl],
  meta : @ast.NodeMeta,
) -> Array[@ast.StringPart] {
  let parts : Array[@ast.StringPart] = [
    @ast.StringPart::Text("{ "),
  ]
  for i in 0..<fields.length() {
    if i > 0 {
      parts.push(@ast.StringPart::Text(", "))
    }
    parts.push(@ast.StringPart::Text(fields[i].name + ": "))
    parts.push(@ast.StringPart::Expr(
      derive_show_value(
        derive_member(derive_self(meta), fields[i].name, meta),
        fields[i].type_expr, meta,
      ),
    ))
  }
  parts.push(@ast.StringPart::Text(" }"))
  let _ = type_name
  parts
}

///|
/// 构造枚举构造子模式与绑定表达式。
fn derive_variant_pattern(
  variant : @ast.EnumVariantDecl,
  prefix : String,
  meta : @ast.NodeMeta,
) -> (@ast.Pattern, Array[(@ast.Expr, String)]) {
  match variant.payload {
    @ast.EnumPayload::Unit => (
      derive_pattern(@ast.PatternKind::Constructor(variant.name, None, []), meta),
      [],
    )
    @ast.EnumPayload::Tuple(types) => {
      let patterns : Array[@ast.Pattern] = []
      let bindings : Array[(@ast.Expr, String)] = []
      for i in 0..<types.length() {
        let name = prefix + "字段" + i.to_string()
        patterns.push(derive_pattern(@ast.PatternKind::Var(name), meta))
        bindings.push((derive_var(name, meta), name))
      }
      (
        derive_pattern(
          @ast.PatternKind::Constructor(variant.name, None, patterns), meta,
        ),
        bindings,
      )
    }
    @ast.EnumPayload::Record(fields) => {
      let field_patterns : Array[@ast.FieldPattern] = []
      let bindings : Array[(@ast.Expr, String)] = []
      for field in fields {
        let bound_name = prefix + field.name
        field_patterns.push({
          name: field.name,
          pattern: Some(derive_pattern(
            @ast.PatternKind::Var(bound_name), meta,
          )),
          is_pun: false,
          meta,
        })
        bindings.push((derive_var(bound_name, meta), bound_name))
      }
      (
        derive_pattern(
          @ast.PatternKind::ConstructorFields(
            variant.name, None, field_patterns,
          ),
          meta,
        ),
        bindings,
      )
    }
  }
}

///|
/// 构造枚举显示的插值表达式。
fn derive_variant_show(
  variant : @ast.EnumVariantDecl,
  bindings : Array[(@ast.Expr, String)],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match variant.payload {
    @ast.EnumPayload::Unit => derive_text(variant.name, meta)
    @ast.EnumPayload::Tuple(types) => {
      let parts : Array[@ast.StringPart] = [
        @ast.StringPart::Text(variant.name + "("),
      ]
      for i in 0..<bindings.length() {
        if i > 0 {
          parts.push(@ast.StringPart::Text(", "))
        }
        parts.push(@ast.StringPart::Expr(
          derive_show_value(bindings[i].0, types[i], meta),
        ))
      }
      parts.push(@ast.StringPart::Text(")"))
      derive_interp(parts, meta)
    }
    @ast.EnumPayload::Record(fields) => {
      let parts : Array[@ast.StringPart] = [
        @ast.StringPart::Text(variant.name + " { "),
      ]
      for i in 0..<fields.length() {
        if i > 0 {
          parts.push(@ast.StringPart::Text(", "))
        }
        parts.push(@ast.StringPart::Text(fields[i].name + ": "))
        parts.push(@ast.StringPart::Expr(
          derive_show_value(
            derive_var(fields[i].name, meta), fields[i].type_expr, meta,
          ),
        ))
      }
      parts.push(@ast.StringPart::Text(" }"))
      derive_interp(parts, meta)
    }
  }
}

///|
/// 构造结构体默认值字面量。
fn derive_struct_default(
  name : String,
  fields : Array[@ast.FieldDecl],
  meta : @ast.NodeMeta,
) -> @ast.Expr raise @pub.CompileError {
  let inits : Array[@ast.FieldInit] = []
  for field in fields {
    inits.push({
      name: field.name,
      value: derive_default_value(field.type_expr, meta),
      meta,
    })
  }
  derive_expr(@ast.ExprKind::StructLiteral({
    type_name: Some(name),
    package_alias: None,
    fields: inits,
    spread: None,
    meta,
  }), meta)
}

///|
/// 构造字段默认值。
fn derive_default_value(
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Expr raise @pub.CompileError {
  match type_expr.kind {
    @ast.TypeKind::Unit => derive_expr(@ast.ExprKind::Literal(@ast.Literal::Unit), meta)
    @ast.TypeKind::Named(name, _, args) => match name {
      "Bool" => derive_bool(false, meta)
      "Char" => derive_expr(@ast.ExprKind::Literal(@ast.Literal::Char('\u{0}')), meta)
      "Float" | "Double" => derive_expr(
        @ast.ExprKind::Literal(@ast.Literal::Float(0.0)), meta,
      )
      "String" | "Text" => derive_text("", meta)
      "Bytes" => derive_expr(
        @ast.ExprKind::Literal(@ast.Literal::Bytes("")), meta,
      )
      "Byte" | "Int" | "Int8" | "Int16" | "Int32" | "Int64" |
      "UInt" | "UInt16" | "UInt32" | "UInt64" => derive_int(0, meta)
      "Option" => {
        let callee = derive_var("None", meta)
        derive_call(callee, [], meta)
      }
      "Array" | "FixedArray" => derive_expr(
        @ast.ExprKind::ArrayLiteral({
          elements: [],
          is_fixed: name == "FixedArray",
          meta,
        }),
        meta,
      )
      "Map" => derive_expr(
        @ast.ExprKind::MapLiteral({ entries: [], meta }), meta,
      )
      _ => {
        let _ = args
        let callee = derive_member(derive_var(name, meta), "default", meta)
        derive_call(callee, [], meta)
      }
    }
    @ast.TypeKind::Array(_) | @ast.TypeKind::FixedArray(_) => derive_expr(
      @ast.ExprKind::ArrayLiteral({
        elements: [],
        is_fixed: match type_expr.kind {
          @ast.TypeKind::FixedArray(_) => true
          _ => false
        },
        meta,
      }),
      meta,
    )
    @ast.TypeKind::Map(_, _) => derive_expr(
      @ast.ExprKind::MapLiteral({ entries: [], meta }), meta,
    )
    _ => @pub.raise_error_in_source(
      meta.file, "", meta.span.start, "SE2017",
      "派生 Default 暂不支持该字段类型。",
    )
  }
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
    @ast.TypeKind::Function(params, ret) => {
      let mut found = any_in(params)
      match ret {
        Some(found_ret) => if derive_type_uses_param(found_ret, param) {
          found = true
        }
        None => ()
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

///|
/// 生成单个派生属性的实现声明。
fn derive_one(
  type_name : String,
  type_params : Array[@ast.TypeParam],
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
  derive_name : String,
  meta : @ast.NodeMeta,
) -> @ast.TopItem raise @pub.CompileError {
  let raw_derive_name = derive_name
  let mut derive_package : String? = None
  let mut derive_name = raw_derive_name
  let raw_chars = raw_derive_name.to_array()
  let mut cut = -1
  let mut i = 0
  while i + 1 < raw_chars.length() {
    if raw_chars[i] == ':' && raw_chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut >= 0 {
    derive_package = Some(String::from_array(raw_chars[0:cut]))
    derive_name = String::from_array(raw_chars[(cut + 2):raw_chars.length()])
  }
  let methods : Array[@ast.FunctionDecl] = []
  let string_ty = derive_named_type("String", meta)
  let bool_ty = derive_named_type("Bool", meta)
  let int_ty = derive_named_type("Int32", meta)
  match derive_name {
    "Show" | "Debug" => {
      let method_name = if derive_name == "Show" { "to_string" } else { "to_repr" }
      let body = if variants.length() > 0 {
        let arms : Array[@ast.MatchArm] = []
        for variant in variants {
          let (pattern, bindings) = derive_variant_pattern(variant, "", meta)
          arms.push(derive_arm(
            pattern, derive_variant_show(variant, bindings, meta), meta,
          ))
        }
        derive_match(derive_self(meta), arms, meta)
      } else {
        derive_interp(
          derive_struct_show_parts(type_name, fields, meta), meta,
        )
      }
      methods.push(derive_method(
        method_name, derive_self_params(false, meta), string_ty, body, meta,
      ))
    }
    "Eq" => {
      let body = if variants.length() > 0 {
        derive_enum_equal(variants, meta)
      } else {
        let mut condition = derive_bool(true, meta)
        for field in fields {
          condition = derive_binary(
            @ast.BinaryOp::And,
            condition,
            derive_field_equal(field.name, field.type_expr, meta),
            meta,
          )
        }
        condition
      }
      methods.push(derive_method(
        "equal", derive_self_params(true, meta), bool_ty, body, meta,
      ))
    }
    "Compare" => {
      let body = if variants.length() > 0 {
        derive_enum_compare(variants, meta)
      } else {
        let mut rest = derive_int(0, meta)
        for k in 0..<fields.length() {
          let i = fields.length() - 1 - k
          rest = derive_field_compare(
            fields[i].name, fields[i].type_expr, rest, meta,
          )
        }
        rest
      }
      methods.push(derive_method(
        "compare", derive_self_params(true, meta), int_ty, body, meta,
      ))
    }
    "Hash" => {
      let body = if variants.length() > 0 {
        let arms : Array[@ast.MatchArm] = []
        for index in 0..<variants.length() {
          let variant = variants[index]
          let (pattern, bindings) = derive_variant_pattern(variant, "", meta)
          let mut hashed = derive_int(index, meta)
          for binding in bindings {
            hashed = derive_binary(
              @ast.BinaryOp::Add,
              derive_binary(
                @ast.BinaryOp::Mul, hashed, derive_int(31, meta), meta,
              ),
              derive_method_call(binding.0, "hash", [], meta),
              meta,
            )
          }
          arms.push(derive_arm(pattern, hashed, meta))
        }
        derive_match(derive_self(meta), arms, meta)
      } else {
        let mut hashed = derive_int(0, meta)
        for field in fields {
          hashed = derive_field_hash(field.name, hashed, meta)
        }
        hashed
      }
      methods.push(derive_method(
        "hash", derive_self_params(false, meta), int_ty, body, meta,
      ))
    }
    "ToJson" => {
      let json_ty = derive_type(
        @ast.TypeKind::Named("Json", derive_package, []), meta,
      )
      let body = derive_to_json_body(
        type_name, fields, variants, derive_package, meta,
      )
      methods.push(derive_method(
        "to_json", derive_self_params(false, meta), json_ty, body, meta,
      ))
    }
    "Default" => {
      if variants.length() > 0 {
        let mut chosen : @ast.EnumVariantDecl? = None
        for variant in variants {
          match variant.payload {
            @ast.EnumPayload::Unit => if chosen is None {
              chosen = Some(variant)
            }
            _ => ()
          }
        }
        match chosen {
          Some(variant) => {
            let callee = derive_var(variant.name, meta)
            let body = derive_call(callee, [], meta)
            methods.push(derive_method(
              "default", [], derive_type(@ast.TypeKind::SelfType, meta), body, meta,
            ))
          }
          None => @pub.raise_error_in_source(
            meta.file, "", meta.span.start, "SE2017",
            "派生 Default 要求枚举存在无载荷构造子。",
          )
        }
      } else {
        let body = derive_struct_default(type_name, fields, meta)
        methods.push(derive_method(
          "default", [], derive_type(@ast.TypeKind::SelfType, meta), body, meta,
        ))
      }
    }
    other => @pub.raise_error_in_source(
      meta.file, "", meta.span.start, "SE2017",
      "不支持的派生属性“" + other + "”。",
    )
  }
  let constraint_name = match derive_name {
    "Show" => Some("Show")
    "Debug" => Some("Show")
    "Eq" => Some("Eq")
    "Compare" => Some("Compare")
    "Hash" => Some("Hash")
    "Default" => Some("Default")
    "ToJson" => Some("ToJson")
    _ => None
  }
  let constrained_params : Array[@ast.TypeParam] = []
  for param in type_params {
    let constraints : Array[@ast.TypeExpr] = []
    for existing in param.constraints {
      constraints.push(existing)
    }
    let mut used = false
    for field in fields {
      if derive_type_uses_param(field.type_expr, param.name) {
        used = true
      }
    }
    for variant in variants {
      match variant.payload {
        @ast.EnumPayload::Unit => ()
        @ast.EnumPayload::Tuple(types) => for item in types {
          if derive_type_uses_param(item, param.name) {
            used = true
          }
        }
        @ast.EnumPayload::Record(record_fields) => for field in record_fields {
          if derive_type_uses_param(field.type_expr, param.name) {
            used = true
          }
        }
      }
    }
    match constraint_name {
      Some(trait_name) => if used {
        let constraint_alias : String? = if derive_name == "ToJson" {
          derive_package
        } else {
          None
        }
        constraints.push(derive_type(
          @ast.TypeKind::Named(trait_name, constraint_alias, []), meta,
        ))
      }
      None => ()
    }
    constrained_params.push({
      name: param.name,
      constraints: constraints,
      meta: param.meta,
    })
  }
  let self_args : Array[@ast.TypeExpr] = []
  for param in type_params {
    self_args.push(derive_type(
      @ast.TypeKind::Named(param.name, None, []), meta,
    ))
  }
  let for_type = derive_type(
    @ast.TypeKind::Named(type_name, None, self_args), meta,
  )
  let trait_type : @ast.TypeExpr? = match derive_name {
    "ToJson" => Some(derive_type(
      @ast.TypeKind::Named("ToJson", derive_package, []), meta,
    ))
    _ => None
  }
  let impl_decl : @ast.ImplDecl = {
    type_params: constrained_params,
    trait_type,
    for_type,
    methods,
    meta,
  }
  @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(impl_decl),
    meta,
  }
}

///|
/// 取枚举构造子的载荷类型列表。
fn derive_variant_payload_types(
  variant : @ast.EnumVariantDecl,
) -> Array[@ast.TypeExpr] {
  match variant.payload {
    @ast.EnumPayload::Unit => []
    @ast.EnumPayload::Tuple(types) => types
    @ast.EnumPayload::Record(fields) => {
      let result : Array[@ast.TypeExpr] = []
      for field in fields {
        result.push(field.type_expr)
      }
      result
    }
  }
}

///|
/// 构造两个载荷值的相等表达式。
fn derive_payload_equal(
  left : @ast.Expr,
  right : @ast.Expr,
  type_expr : @ast.TypeExpr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match type_expr.kind {
    @ast.TypeKind::Tuple(items) => {
      let mut condition = derive_bool(true, meta)
      for i in 0..<items.length() {
        condition = derive_binary(
          @ast.BinaryOp::And,
          condition,
          derive_payload_equal(
            derive_tuple_item(left, i, meta),
            derive_tuple_item(right, i, meta),
            items[i], meta,
          ),
          meta,
        )
      }
      condition
    }
    _ => if derive_scalar_type(derive_type_name(type_expr)) {
      derive_binary(@ast.BinaryOp::Eq, left, right, meta)
    } else {
      derive_method_call(left, "equal", [right], meta)
    }
  }
}

///|
/// 构造两个载荷值的三路比较表达式，并在相等时继续比较后续字段。
fn derive_payload_compare(
  left : @ast.Expr,
  right : @ast.Expr,
  type_expr : @ast.TypeExpr,
  rest : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match type_expr.kind {
    @ast.TypeKind::Tuple(items) => {
      let mut result = rest
      for k in 0..<items.length() {
        let i = items.length() - 1 - k
        result = derive_payload_compare(
          derive_tuple_item(left, i, meta),
          derive_tuple_item(right, i, meta),
          items[i], result, meta,
        )
      }
      result
    }
    _ => if derive_scalar_type(derive_type_name(type_expr)) {
      let less = derive_binary(@ast.BinaryOp::Lt, left, right, meta)
      let greater = derive_binary(@ast.BinaryOp::Gt, left, right, meta)
      derive_if(
        less, derive_int(-1, meta),
        derive_if(greater, derive_int(1, meta), rest, meta),
        meta,
      )
    } else {
      let compared = derive_method_call(left, "compare", [right], meta)
      derive_if(
        derive_binary(@ast.BinaryOp::Ne, compared, derive_int(0, meta), meta),
        compared,
        rest,
        meta,
      )
    }
  }
}

///|
/// 构造枚举相等表达式：同一构造子逐载荷比较，不同构造子返回假。
fn derive_enum_equal(
  variants : Array[@ast.EnumVariantDecl],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let outer_arms : Array[@ast.MatchArm] = []
  for left_index in 0..<variants.length() {
    let left_variant = variants[left_index]
    let (left_pattern, left_bindings) = derive_variant_pattern(
      left_variant, "左", meta,
    )
    let payload_types = derive_variant_payload_types(left_variant)
    let inner_arms : Array[@ast.MatchArm] = []
    for right_index in 0..<variants.length() {
      let right_variant = variants[right_index]
      let (right_pattern, right_bindings) = derive_variant_pattern(
        right_variant, "右", meta,
      )
      let body = if left_index == right_index {
        let mut condition = derive_bool(true, meta)
        for index in 0..<left_bindings.length() {
          condition = derive_binary(
            @ast.BinaryOp::And,
            condition,
            derive_payload_equal(
              left_bindings[index].0,
              right_bindings[index].0,
              payload_types[index],
              meta,
            ),
            meta,
          )
        }
        condition
      } else {
        derive_bool(false, meta)
      }
      inner_arms.push(derive_arm(right_pattern, body, meta))
    }
    outer_arms.push(derive_arm(
      left_pattern,
      derive_match(derive_other(meta), inner_arms, meta),
      meta,
    ))
  }
  derive_match(derive_self(meta), outer_arms, meta)
}

///|
/// 构造枚举比较表达式：先按构造子顺序，再逐载荷比较。
fn derive_enum_compare(
  variants : Array[@ast.EnumVariantDecl],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let outer_arms : Array[@ast.MatchArm] = []
  for left_index in 0..<variants.length() {
    let left_variant = variants[left_index]
    let (left_pattern, left_bindings) = derive_variant_pattern(
      left_variant, "左", meta,
    )
    let payload_types = derive_variant_payload_types(left_variant)
    let inner_arms : Array[@ast.MatchArm] = []
    for right_index in 0..<variants.length() {
      let right_variant = variants[right_index]
      let (right_pattern, right_bindings) = derive_variant_pattern(
        right_variant, "右", meta,
      )
      let body = if left_index == right_index {
        let mut rest = derive_int(0, meta)
        for k in 0..<left_bindings.length() {
          let i = left_bindings.length() - 1 - k
          rest = derive_payload_compare(
            left_bindings[i].0,
            right_bindings[i].0,
            payload_types[i],
            rest,
            meta,
          )
        }
        rest
      } else if left_index < right_index {
        derive_int(-1, meta)
      } else {
        derive_int(1, meta)
      }
      inner_arms.push(derive_arm(right_pattern, body, meta))
    }
    outer_arms.push(derive_arm(
      left_pattern,
      derive_match(derive_other(meta), inner_arms, meta),
      meta,
    ))
  }
  derive_match(derive_self(meta), outer_arms, meta)
}

///|
/// 构造枚举载荷字段比较表达式。
fn derive_variant_field_compare(
  left : @ast.Expr,
  right : @ast.Expr,
  type_expr : @ast.TypeExpr,
  rest : @ast.Expr,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  if derive_scalar_type(derive_type_name(type_expr)) {
    let less = derive_binary(@ast.BinaryOp::Lt, left, right, meta)
    let greater = derive_binary(@ast.BinaryOp::Gt, left, right, meta)
    derive_if(
      less, derive_int(-1, meta),
      derive_if(greater, derive_int(1, meta), rest, meta),
      meta,
    )
  } else {
    let compared = derive_method_call(left, "compare", [right], meta)
    derive_if(
      derive_binary(@ast.BinaryOp::Ne, compared, derive_int(0, meta), meta),
      compared,
      rest,
      meta,
    )
  }
}

///|
/// 为声明生成全部派生实现。
pub fn derive_items_for_decl(
  type_name : String,
  type_params : Array[@ast.TypeParam],
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
  derives : Array[String],
  meta : @ast.NodeMeta,
) -> Array[@ast.TopItem] raise @pub.CompileError {
  let result : Array[@ast.TopItem] = []
  for derive_name in derives {
    result.push(derive_one(
      type_name, type_params, fields, variants, derive_name, meta,
    ))
  }
  result
}

///|
/// 判断字段名是否为位置载荷的合成编号。
fn derive_is_index_field_name(name : String) -> Bool {
  let chars = name.to_array()
  if chars.length() == 0 {
    return false
  }
  for ch in chars {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
/// 构造即零表达式。
fn derive_package_ref(package_alias : String, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_expr(@ast.ExprKind::PackageRef(package_alias), meta)
}

///|
/// 构造 Json 类型名表达式。
fn derive_json_type_expr(
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match package_alias {
    Some(alias) => derive_member(
      derive_package_ref(alias, meta), "Json", meta,
    )
    None => derive_var("Json", meta)
  }
}

///|
/// 构造 Json 命名空间调用。
fn derive_json_call(
  method : String,
  args : Array[@ast.Expr],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_method_call(derive_json_type_expr(package_alias, meta), method, args, meta)
}

///|
/// 构造 Json 文本节点。
fn derive_json_string(
  text : String,
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_json_call("string", [derive_text(text, meta)], package_alias, meta)
}

///|
/// 构造 Json 数组节点。
fn derive_json_array(
  elements : Array[@ast.Expr],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let array_expr : @ast.Expr = {
    kind: @ast.ExprKind::ArrayLiteral({
      elements,
      is_fixed: false,
      meta,
    }),
    meta,
  }
  derive_json_call("array", [array_expr], package_alias, meta)
}

///|
/// 构造 Json 对象节点。
fn derive_json_object(
  entries : Array[(String, @ast.Expr)],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let map_entries : Array[@ast.MapEntry] = []
  for entry in entries {
    map_entries.push({
      key: derive_text(entry.0, meta),
      value: entry.1,
      meta,
    })
  }
  let map_expr : @ast.Expr = {
    kind: @ast.ExprKind::MapLiteral({
      entries: map_entries,
      meta,
    }),
    meta,
  }
  derive_json_call("object", [map_expr], package_alias, meta)
}

///|
/// 构造 ToJson::to_json 调用。
fn derive_to_json_call(
  value : @ast.Expr,
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let callee : @ast.Expr = match package_alias {
    Some(alias) => {
      let trait_ref = derive_member(
        derive_package_ref(alias, meta), "ToJson", meta,
      )
      derive_member(trait_ref, "to_json", meta)
    }
    None => derive_member(derive_var("ToJson", meta), "to_json", meta)
  }
  derive_call(callee, [value], meta)
}

///|
/// 生成 ToJson 实现方法体。
fn derive_to_json_body(
  type_name : String,
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let _ = type_name
  if variants.length() == 0 {
    let entries : Array[(String, @ast.Expr)] = []
    for field in fields {
      let value = derive_member(derive_self(meta), field.name, meta)
      entries.push((field.name, derive_to_json_call(value, package_alias, meta)))
    }
    return derive_json_object(entries, package_alias, meta)
  }
  let arms : Array[@ast.MatchArm] = []
  for variant in variants {
    match variant.payload {
      @ast.EnumPayload::Unit => {
        arms.push(derive_arm(
          derive_pattern(
            @ast.PatternKind::Constructor(variant.name, None, []), meta,
          ),
          derive_json_string(variant.name, package_alias, meta),
          meta,
        ))
      }
      @ast.EnumPayload::Tuple(types) => {
        let patterns : Array[@ast.Pattern] = []
        let elements : Array[@ast.Expr] = [
          derive_json_string(variant.name, package_alias, meta),
        ]
        for i in 0..<types.length() {
          let bound = "字段" + i.to_string()
          patterns.push(derive_pattern(
            @ast.PatternKind::Var(bound), meta,
          ))
          elements.push(derive_to_json_call(
            derive_var(bound, meta), package_alias, meta,
          ))
        }
        arms.push(derive_arm(
          derive_pattern(
            @ast.PatternKind::Constructor(variant.name, None, patterns), meta,
          ),
          derive_json_array(elements, package_alias, meta),
          meta,
        ))
      }
      @ast.EnumPayload::Record(record_fields) => {
        let field_patterns : Array[@ast.FieldPattern] = []
        let elements : Array[@ast.Expr] = [
          derive_json_string(variant.name, package_alias, meta),
        ]
        let labeled_entries : Array[(String, @ast.Expr)] = []
        for field in record_fields {
          let bound = "字段" + field.name
          field_patterns.push({
            name: field.name,
            pattern: Some(derive_pattern(
              @ast.PatternKind::Var(bound), meta,
            )),
            is_pun: false,
            meta,
          })
          let value = derive_to_json_call(
            derive_var(bound, meta), package_alias, meta,
          )
          if derive_is_index_field_name(field.name) {
            elements.push(value)
          } else {
            labeled_entries.push((field.name, value))
          }
        }
        if labeled_entries.length() > 0 {
          elements.push(derive_json_object(
            labeled_entries, package_alias, meta,
          ))
        }
        arms.push(derive_arm(
          derive_pattern(
            @ast.PatternKind::ConstructorFields(
              variant.name, None, field_patterns,
            ),
            meta,
          ),
          derive_json_array(elements, package_alias, meta),
          meta,
        ))
      }
    }
  }
  derive_match(derive_self(meta), arms, meta)
}
