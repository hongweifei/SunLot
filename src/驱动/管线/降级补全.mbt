///|
/// 降级前补全：把语义层已确定的函数签名回填到统一语法树声明，供中间表示降级读取返回类型与参数类型。

///|
fn synthetic_type_expr(
  kind : @ast.TypeKind,
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr {
  { kind, meta }
}

///|
/// 将语义类型转换为统一语法树类型表达式；超出语法树类型表达能力时返回 None。
fn semantic_type_to_ast(
  ty : @sem.Type,
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr? {
  match ty {
    @sem.Type::Unit => Some(synthetic_type_expr(@ast.TypeKind::Unit, meta))
    @sem.Type::Bool =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("布尔", None, []), meta))
    @sem.Type::Int(info) => {
      let name = match (info.width, info.signedness) {
        (@sem.IntWidth::Bits8, @sem.IntSignedness::Signed) => "整数8"
        (@sem.IntWidth::Bits8, @sem.IntSignedness::Unsigned) => "无符号整数8"
        (@sem.IntWidth::Bits16, @sem.IntSignedness::Signed) => "整数16"
        (@sem.IntWidth::Bits16, @sem.IntSignedness::Unsigned) => "无符号整数16"
        (@sem.IntWidth::Bits32, @sem.IntSignedness::Signed) => "整数"
        (@sem.IntWidth::Bits32, @sem.IntSignedness::Unsigned) => "无符号整数32"
        (@sem.IntWidth::Bits64, @sem.IntSignedness::Signed) => "长整数"
        (@sem.IntWidth::Bits64, @sem.IntSignedness::Unsigned) => "无符号整数64"
      }
      Some(synthetic_type_expr(@ast.TypeKind::Named(name, None, []), meta))
    }
    @sem.Type::Float(width) => {
      let name = match width {
        @sem.FloatWidth::Single => "Float"
        @sem.FloatWidth::Double => "数值"
      }
      Some(synthetic_type_expr(@ast.TypeKind::Named(name, None, []), meta))
    }
    @sem.Type::Char =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("字符", None, []), meta))
    @sem.Type::Text =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("文本", None, []), meta))
    @sem.Type::Byte =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("字节", None, []), meta))
    @sem.Type::Bytes =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("字节串", None, []), meta))
    @sem.Type::Address =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("地址", None, []), meta))
    @sem.Type::ErrorType | @sem.Type::NamedError(_) =>
      Some(synthetic_type_expr(@ast.TypeKind::Named("错误", None, []), meta))
    @sem.Type::Array(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(@ast.TypeKind::Array(inner), meta))
        None => None
      }
    @sem.Type::FixedArray(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(@ast.TypeKind::FixedArray(inner), meta))
        None => None
      }
    @sem.Type::Map(key, value) =>
      match (semantic_type_to_ast(key, meta), semantic_type_to_ast(value, meta)) {
        (Some(k), Some(v)) =>
          Some(synthetic_type_expr(@ast.TypeKind::Map(k, v), meta))
        _ => None
      }
    @sem.Type::Option(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(@ast.TypeKind::Option(inner), meta))
        None => None
      }
    @sem.Type::Result(ok, err) =>
      match (semantic_type_to_ast(ok, meta), semantic_type_to_ast(err, meta)) {
        (Some(o), Some(e)) =>
          Some(synthetic_type_expr(@ast.TypeKind::Result(o, e), meta))
        _ => None
      }
    @sem.Type::Tuple(items) => {
      let parsed : Array[@ast.TypeExpr] = []
      for item in items {
        match semantic_type_to_ast(item, meta) {
          Some(te) => parsed.push(te)
          None => return None
        }
      }
      Some(synthetic_type_expr(@ast.TypeKind::Tuple(parsed), meta))
    }
    @sem.Type::GenericParam(name) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(name, None, []), meta,
      ))
    @sem.Type::Struct(id) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, []), meta,
      ))
    @sem.Type::StructInst(id, args) => {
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
    @sem.Type::Enum(id) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, []), meta,
      ))
    @sem.Type::EnumInst(id, args) => {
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
    @sem.Type::TraitObject(id) =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named(id.display_name, None, []), meta,
      ))
    @sem.Type::TraitObjectInst(id, args) => {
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
    @sem.Type::ArrayView(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(
            @ast.TypeKind::Named("ArrayView", None, [inner]), meta,
          ))
        None => None
      }
    @sem.Type::ArrayViewMut(elem) =>
      match semantic_type_to_ast(elem, meta) {
        Some(inner) =>
          Some(synthetic_type_expr(
            @ast.TypeKind::Named("ArrayViewMut", None, [inner]), meta,
          ))
        None => None
      }
    @sem.Type::BytesView =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named("BytesView", None, []), meta,
      ))
    @sem.Type::StringView =>
      Some(synthetic_type_expr(
        @ast.TypeKind::Named("StringView", None, []), meta,
      ))
    @sem.Type::Ref(inner) =>
      match semantic_type_to_ast(inner, meta) {
        Some(found) => Some(synthetic_type_expr(
          @ast.TypeKind::Named("Ref", None, [found]), meta,
        ))
        None => None
      }
    @sem.Type::Refined(_, base) => semantic_type_to_ast(base, meta)
    @sem.Type::Func(func) => {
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
      Some(synthetic_type_expr(@ast.TypeKind::Function(params, ret), meta))
    }
    _ => None
  }
}

///|
/// 在语义输出中按函数名查找已检查函数签名。
fn checked_function_signature(
  semantic : @sem.SemanticOutput,
  name : String,
) -> @sem.FuncType? {
  for item in semantic.checked_declarations.functions {
    if item.name == name {
      return Some(item.signature)
    }
  }
  None
}

fn checked_impl_method_signature(
  semantic : @sem.SemanticOutput,
  type_name : String,
  method_name : String,
) -> @sem.FuncType? {
  let suffix = type_name + "::" + method_name
  for item in semantic.checked_declarations.functions {
    if item.name == method_name &&
      @pub.text_ends_with(item.symbol_name, suffix) {
      return Some(item.signature)
    }
  }
  None
}

///|
/// 根据表达式与参数类型推断基础返回类型，并对语义层的类型变量执行代入。
fn infer_expr_return_type(
  expr : @ast.Expr,
  param_types : Map[String, @sem.Type],
  semantic : @sem.SemanticOutput,
) -> @sem.Type? {
  match expr.kind {
    @ast.ExprKind::Var(name) => param_types.get(name)
    @ast.ExprKind::Literal(literal) => match literal {
      @ast.Literal::Int(_) => Some(@sem.Type::Int({ signedness: @sem.IntSignedness::Signed, width: @sem.IntWidth::Bits32 }))
      @ast.Literal::Int64(_) =>
        Some(@sem.Type::Int({ signedness: @sem.IntSignedness::Signed, width: @sem.IntWidth::Bits64 }))
      @ast.Literal::Float(_) => Some(@sem.Type::Float(@sem.FloatWidth::Double))
      @ast.Literal::Bool(_) => Some(@sem.Type::Bool)
      @ast.Literal::String(_) => Some(@sem.Type::Text)
      @ast.Literal::Char(_) => Some(@sem.Type::Char)
      @ast.Literal::Unit => Some(@sem.Type::Unit)
      _ => None
    }
    @ast.ExprKind::Binary(bin) => match bin.op {
      @ast.BinaryOp::Eq | @ast.BinaryOp::Ne | @ast.BinaryOp::Lt
      | @ast.BinaryOp::Le | @ast.BinaryOp::Gt | @ast.BinaryOp::Ge
      | @ast.BinaryOp::And | @ast.BinaryOp::Or => Some(@sem.Type::Bool)
      _ =>
        match infer_expr_return_type(bin.left, param_types, semantic) {
          Some(ty) => Some(ty)
          None => infer_expr_return_type(bin.right, param_types, semantic)
        }
    }
    @ast.ExprKind::Unary(un) => match un.op {
      @ast.UnaryOp::Not => Some(@sem.Type::Bool)
      _ => infer_expr_return_type(un.operand, param_types, semantic)
    }
    @ast.ExprKind::Call(call) => match call.callee.kind {
      @ast.ExprKind::Var(name) => {
        match checked_function_signature(semantic, name) {
          Some(sig) =>
            match semantic_type_to_ast(sig.ret, expr.meta) {
              Some(_) => Some(sig.ret)
              None => {
                for fn_summary in semantic.interface_summary.functions {
                  if fn_summary.name == name &&
                    semantic_type_to_ast(fn_summary.return_type, expr.meta) is Some(_) {
                    return Some(fn_summary.return_type)
                  }
                }
                None
              }
            }
          None => None
        }
      }
      _ => None
    }
    _ => None
  }
}

///|
/// 从函数体提取返回表达式。
fn function_return_expr(
  decl : @ast.FunctionDecl,
) -> @ast.Expr? {
  match decl.body {
    Some(block) => match block.tail {
      Some(expr) => Some(expr)
      None => {
        let mut result : @ast.Expr? = None
        for stmt in block.stmts {
          match stmt.kind {
            @ast.StmtKind::Return(Some(expr)) => result = Some(expr)
            _ => ()
          }
        }
        result
      }
    }
    None => None
  }
}

fn summary_impl_method_signature(
  semantic : @sem.SemanticOutput,
  type_name : String,
  method_name : String,
) -> @sem.FuncType? {
  for impl_summary in semantic.interface_summary.impls {
    let matches_base = match impl_summary.for_type {
      @sem.Type::Struct(id) | @sem.Type::StructInst(id, _) |
      @sem.Type::Enum(id) | @sem.Type::EnumInst(id, _) |
      @sem.Type::Refined(id, _) =>
        id.display_name == type_name || id.name == type_name
      @sem.Type::Float(@sem.FloatWidth::Single) =>
        type_name == "Float" || type_name == "单精度浮点数" ||
        type_name == "单精度数值"
      @sem.Type::Float(@sem.FloatWidth::Double) =>
        type_name == "Double" || type_name == "数值" ||
        type_name == "双精度浮点数"
      @sem.Type::Int(info) => match (info.width, info.signedness) {
        (@sem.IntWidth::Bits32, @sem.IntSignedness::Signed) =>
          type_name == "Int32" || type_name == "Int" || type_name == "整数"
        (@sem.IntWidth::Bits64, @sem.IntSignedness::Signed) =>
          type_name == "Int64" || type_name == "长整数"
        (@sem.IntWidth::Bits16, @sem.IntSignedness::Signed) =>
          type_name == "Int16" || type_name == "整数16"
        (@sem.IntWidth::Bits8, @sem.IntSignedness::Signed) =>
          type_name == "Int8" || type_name == "整数8"
        (@sem.IntWidth::Bits32, @sem.IntSignedness::Unsigned) =>
          type_name == "UInt32" || type_name == "UInt" || type_name == "无符号整数32"
        (@sem.IntWidth::Bits64, @sem.IntSignedness::Unsigned) =>
          type_name == "UInt64" || type_name == "无符号整数64"
        (@sem.IntWidth::Bits16, @sem.IntSignedness::Unsigned) =>
          type_name == "UInt16" || type_name == "无符号整数16"
        (@sem.IntWidth::Bits8, @sem.IntSignedness::Unsigned) =>
          type_name == "UInt8" || type_name == "无符号整数8"
      }
      @sem.Type::Bool => type_name == "Bool" || type_name == "布尔"
      @sem.Type::Char => type_name == "Char" || type_name == "字符"
      @sem.Type::Text => type_name == "String" || type_name == "文本"
      @sem.Type::Byte => type_name == "Byte" || type_name == "字节"
      @sem.Type::Bytes => type_name == "Bytes" || type_name == "字节串"
      _ => false
    }
    if matches_base {
      for method in impl_summary.methods {
        if method.name == method_name {
          return Some({
            params: method.param_types,
            ret: method.return_type,
            errors: method.error_effects,
          })
        }
      }
    }
  }
  None
}

///|
/// 按语义签名补全单个函数声明的返回类型与参数类型。
fn checked_signature_at_meta(
  semantic : @sem.SemanticOutput,
  decl : @ast.FunctionDecl,
) -> @sem.FuncType? {
  for item in semantic.checked_declarations.functions {
    if item.name == decl.name && item.meta.file == decl.meta.file &&
      item.meta.span.start.line == decl.meta.span.start.line &&
      item.meta.span.start.column == decl.meta.span.start.column &&
      item.meta.span.end.line == decl.meta.span.end.line &&
      item.meta.span.end.column == decl.meta.span.end.column {
      return Some(item.signature)
    }
  }
  None
}

fn patch_function_decl(
  semantic : @sem.SemanticOutput,
  decl : @ast.FunctionDecl,
  impl_type : String?,
) -> @ast.FunctionDecl {
  let signature = match checked_signature_at_meta(semantic, decl) {
    Some(value) => Some(value)
    None => match impl_type {
    Some(type_name) => match checked_impl_method_signature(
      semantic, type_name, decl.name,
    ) {
      Some(value) => Some(value)
      None => match summary_impl_method_signature(
        semantic, type_name, decl.name,
      ) {
        Some(value) => Some(value)
        None => checked_function_signature(semantic, decl.name)
      }
    }
    None => checked_function_signature(semantic, decl.name)
  }
  }
  let signature = match signature {
    Some(value) => value
    None => return decl
  }
  let params : Array[@ast.Param] = []
  let param_types : Map[String, @sem.Type] = Map([])
  for index, param in decl.params {
    let patched_type = if index < signature.params.length() {
      let ty = signature.params[index]
      param_types[param.name] = ty
      match semantic_type_to_ast(ty, param.meta) {
        Some(te) => Some(te)
        None => param.type_expr
      }
    } else {
      param.type_expr
    }
    params.push({ ..param, type_expr: patched_type })
  }
  let return_type = match semantic_type_to_ast(signature.ret, decl.meta) {
    Some(te) => Some(te)
    None =>
      match function_return_expr(decl) {
        Some(expr) =>
          match infer_expr_return_type(expr, param_types, semantic) {
            Some(ty) =>
              match semantic_type_to_ast(ty, decl.meta) {
                Some(te) => Some(te)
                None => decl.return_type
              }
            None => decl.return_type
          }
        None => decl.return_type
      }
  }
  { ..decl, params, return_type }
}

///|
/// 对语义输出中的全部函数与实现方法声明回填类型信息，返回新的语义输出。
pub fn patch_semantic_signatures(
  semantic : @sem.SemanticOutput,
) -> @sem.SemanticOutput {
  let package_node = semantic.typed_syntax_tree.package_node
  let items : Array[@ast.TopItem] = []
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => {
        let patched = patch_function_decl(semantic, decl, None)
        items.push({
          kind: @ast.TopItemKind::Function(patched),
          meta: item.meta,
        })
      }
      @ast.TopItemKind::Impl(impl_decl) => {
        let type_name = match impl_decl.for_type.kind {
          @ast.TypeKind::Named(name, _, _) => name
          _ => ""
        }
        let methods : Array[@ast.FunctionDecl] = []
        for method_decl in impl_decl.methods {
          methods.push(patch_function_decl(
            semantic,
            method_decl,
            if type_name.length() > 0 { Some(type_name) } else { None },
          ))
        }
        items.push({
          kind: @ast.TopItemKind::Impl({ ..impl_decl, methods }),
          meta: item.meta,
        })
      }
      _ => items.push(item)
    }
  }
  {
    ..semantic,
    typed_syntax_tree: {
      ..semantic.typed_syntax_tree,
      package_node: { ..package_node, items },
    },
  }
}
