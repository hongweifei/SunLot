///|
/// 派生默认值：Default 的结构体与字段默认表达式。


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
