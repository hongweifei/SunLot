///|
/// 派生显示实现：Show/Debug 的字段与枚举渲染表达式。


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
