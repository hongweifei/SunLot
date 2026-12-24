// SunLot 语义模型 · 职责：把语义类型投影为统一语法树类型表达式。

///|
fn synthetic_type_expr(
  kind : @ast.TypeKind,
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr {
  { kind, meta }
}

///|
/// 将语义类型转换为统一语法树类型表达式；超出语法树类型表达能力时返回 None。
pub fn semantic_type_to_ast(
  ty : Type,
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr? {
  match ty {
    Type::Unit => Some(synthetic_type_expr(@ast.TypeKind::Unit, meta))
    Type::Bool =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("布尔", None, []), meta))
    Type::Int(info) => {
      let name = match (info.width, info.signedness) {
        (IntWidth::Bits8, IntSignedness::Signed) => "整数8"
        (IntWidth::Bits8, IntSignedness::Unsigned) => "无符号整数8"
        (IntWidth::Bits16, IntSignedness::Signed) => "整数16"
        (IntWidth::Bits16, IntSignedness::Unsigned) => "无符号整数16"
        (IntWidth::Bits32, IntSignedness::Signed) => "整数"
        (IntWidth::Bits32, IntSignedness::Unsigned) => "无符号整数32"
        (IntWidth::Bits64, IntSignedness::Signed) => "长整数"
        (IntWidth::Bits64, IntSignedness::Unsigned) => "无符号整数64"
      }
      Some(synthetic_type_expr(@ast.TypeKind::Named(name, None, []), meta))
    }
    Type::Float(width) => {
      let name = match width {
        FloatWidth::Single => "Float"
        FloatWidth::Double => "数值"
      }
      Some(synthetic_type_expr(@ast.TypeKind::Named(name, None, []), meta))
    }
    Type::Char =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("字符", None, []), meta))
    Type::Text =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("文本", None, []), meta))
    Type::Byte =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("字节", None, []), meta))
    Type::Bytes =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("字节串", None, []), meta))
    Type::Address =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("地址", None, []), meta))
    Type::ErrorType | Type::NamedError(_) =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("错误", None, []), meta))
    Type::Array(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(@ast.TypeKind::Array(inner), meta))
        None => None
      }
    Type::FixedArray(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(@ast.TypeKind::FixedArray(inner), meta))
        None => None
      }
    Type::Map(key, value) =>
      match (semantic_type_to_ast(key, meta), semantic_type_to_ast(value, meta)) {
        (Some(k), Some(v)) =>
          Some(synthetic_type_expr(@ast.TypeKind::Map(k, v), meta))
        _ => None
      }
    Type::Option(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(@ast.TypeKind::Option(inner), meta))
        None => None
      }
    Type::Result(ok, err) =>
      match (semantic_type_to_ast(ok, meta), semantic_type_to_ast(err, meta)) {
        (Some(o), Some(e)) =>
          Some(synthetic_type_expr(@ast.TypeKind::Result(o, e), meta))
        _ => None
      }
    Type::Tuple(items) => {
      let parsed : Array[@ast.TypeExpr] = []
      for item in items {
        match semantic_type_to_ast(item, meta) {
          Some(te) => parsed.push(te)
          None => return None
        }
      }
      Some(synthetic_type_expr(@ast.TypeKind::Tuple(parsed), meta))
    }
    Type::GenericParam(name) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(name, None, []), meta,
      ))
    Type::Struct(id) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, []), meta,
      ))
    Type::StructInst(id, args) => {
      let parsed : Array[@ast.TypeExpr] = []
      for arg in args {
        match semantic_type_to_ast(arg, meta) {
          Some(te) => parsed.push(te)
          None => return None
        }
      }
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, parsed), meta,
      ))
    }
    Type::Enum(id) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, []), meta,
      ))
    Type::EnumInst(id, args) => {
      let parsed : Array[@ast.TypeExpr] = []
      for arg in args {
        match semantic_type_to_ast(arg, meta) {
          Some(te) => parsed.push(te)
          None => return None
        }
      }
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, parsed), meta,
      ))
    }
    Type::TraitObject(id) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, []), meta,
      ))
    Type::TraitObjectInst(id, args) => {
      let parsed : Array[@ast.TypeExpr] = []
      for arg in args {
        match semantic_type_to_ast(arg, meta) {
          Some(te) => parsed.push(te)
          None => return None
        }
      }
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, parsed), meta,
      ))
    }
    Type::ArrayView(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(
            @ast.TypeKind::Named("ArrayView", None, [inner]), meta,
          ))
        None => None
      }
    Type::ArrayViewMut(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(
            @ast.TypeKind::Named("ArrayViewMut", None, [inner]), meta,
          ))
        None => None
      }
    Type::BytesView =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named("BytesView", None, []), meta,
      ))
    Type::StringView =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named("StringView", None, []), meta,
      ))
    Type::Ref(inner) =>
      match semantic_type_to_ast(inner, meta) {
        Some(found) => Some(synthetic_type_expr(
          @ast.TypeKind::Named("Ref", None, [found]), meta,
        ))
        None => None
      }
    Type::Refined(_, base) => semantic_type_to_ast(base, meta)
    Type::Func(func) => {
      let params : Array[@ast.TypeExpr] = []
      for param in func.params {
        match semantic_type_to_ast(param, meta) {
          Some(te) => params.push(te)
          None => return None
        }
      }
      let ret = match semantic_type_to_ast(func.ret, meta) {
        Some(te) => Some(te)
        None => return None
      }
      let effect : @ast.EffectSpec? = if func.errors.length() == 0 {
        None
      } else {
        let mut polymorphic = false
        let mut any_error = false
        let converted : Array[@ast.TypeExpr] = []
        for error_ty in func.errors {
          match error_ty {
            GenericParam(name) if name == "__raise_polymorphic__" =>
              polymorphic = true
            ErrorType => any_error = true
            _ => match semantic_type_to_ast(error_ty, meta) {
              Some(te) => converted.push(te)
              None => ()
            }
          }
        }
        if polymorphic {
          Some(@ast.EffectSpec::RaisePolymorphic)
        } else if any_error {
          Some(@ast.EffectSpec::RaiseAny)
        } else {
          Some(@ast.EffectSpec::RaiseTypes(converted))
        }
      }
      Some(synthetic_type_expr(
        @ast.TypeKind::Function(params, ret, effect), meta,
      ))
    }
    _ => None
  }
}
