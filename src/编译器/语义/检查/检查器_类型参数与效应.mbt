///|
/// 类型参数与错误效应：效应声明解析、类型参数作用域进入与恢复。

///|
/// 解析函数错误效应声明。
fn Checker::resolve_effect_spec(
  self : Checker,
  effect : @ast.EffectSpec?,
  meta : @ast.NodeMeta,
) -> Array[Type] raise SemanticError {
  match effect {
    None => []
    Some(@ast.EffectSpec::NoRaise) => []
    Some(@ast.EffectSpec::RaiseAny) => [ErrorType]
    Some(@ast.EffectSpec::RaisePolymorphic) => []
    Some(@ast.EffectSpec::RaiseTypes(types)) => {
      if types.length() == 0 {
        raise SemanticError(
          meta_diagnostic(meta, SE_ERROR_EFFECT, "错误效应类型列表不能为空"),
        )
      }
      let errors : Array[Type] = []
      for type_expr in types {
        let ty = self.resolve_type_expr(type_expr, false)
        if !is_error_type(ty) {
          raise SemanticError(
            meta_diagnostic(
              type_expr.meta, SE_ERROR_EFFECT,
              "错误效应类型必须为错误类型，实际为“" + type_text(ty) + "”",
            ),
          )
        }
        let mut exists = false
        for existing in errors {
          if type_equal(existing, ty) {
            exists = true
          }
        }
        if !exists {
          errors.push(ty)
        }
      }
      errors
    }
  }
}


///|
/// 解析类型参数列表并建立当前泛型参数表。
fn Checker::enter_type_params(
  self : Checker,
  type_params : Array[@ast.TypeParam],
) -> Array[String] raise SemanticError {
  let names : Array[String] = []
  let saved = self.current_type_params
  let next : Map[String, Bool] = Map([])
  for type_param in type_params {
    let mapped = map_type_param_name(type_param.name)
    if next.get(mapped) is Some(_) {
      raise SemanticError(
        meta_diagnostic(
          type_param.meta, SE_DUPLICATE_DEFINITION,
          "类型参数“" + type_param.name + "”重复声明",
        ),
      )
    }
    next[mapped] = true
    names.push(mapped)
    for constraint in type_param.constraints {
      match constraint.kind {
        @ast.TypeKind::Named(trait_name, constraint_alias, []) => match self.table.resolve_type(
          self.current_pkg, trait_name, constraint_alias,
        ) {
          Found(symbol) => match symbol.kind {
            TraitType => ()
            // `E : Error` 这类约束约束的是内建错误类型而非特质，按已满足处理。
            ErrorType => ()
            _ => raise SemanticError(
              meta_diagnostic(
                constraint.meta, SE_TYPE_MISMATCH,
                "类型参数约束“" + trait_name + "”不属于特质类型",
              ),
            )
          }
          Invisible(symbol) => raise SemanticError(
            meta_diagnostic(
              constraint.meta, SE_MEMBER_ERROR,
              "特质“" + symbol.display_name + "”在当前包不可见",
            ),
          )
          _ => match resolve_builtin_scalar_type(trait_name) {
            // `E : Error` 这类约束约束内建错误类型，按已满足处理。
            Some(ErrorType) => ()
            _ => raise SemanticError(
              meta_diagnostic(
                constraint.meta, SE_UNDEFINED_NAME,
                "未定义的特质“" + trait_name + "”",
              ),
            )
          }
        }
        _ => raise SemanticError(
          meta_diagnostic(
            constraint.meta, SE_TYPE_MISMATCH,
            "类型参数约束必须为特质名称",
          ),
        )
      }
    }
  }
  self.current_type_params = next
  let _ = saved
  names
}

///|
/// 恢复类型参数表。
fn Checker::restore_type_params(self : Checker, saved : Map[String, Bool]) -> Unit {
  self.current_type_params = saved
}

///|
/// 以名称列表重建当前类型参数表。
fn Checker::type_params_with(
  self : Checker,
  names : Array[String],
) -> Map[String, Bool] {
  let result : Map[String, Bool] = Map([])
  for name in names {
    result[name] = true
  }
  result
}

///|
/// 在已有类型参数表上追加方法类型参数。
fn Checker::enter_extra_type_params(
  self : Checker,
  type_params : Array[@ast.TypeParam],
) -> Array[String] raise SemanticError {
  let saved = self.current_type_params
  let next : Map[String, Bool] = Map([])
  for name in saved.keys() {
    if saved.get(name) is Some(_) {
      next[name] = true
    }
  }
  self.current_type_params = next
  let names : Array[String] = []
  for type_param in type_params {
    let mapped = map_type_param_name(type_param.name)
    if next.get(mapped) is Some(_) {
      raise SemanticError(
        meta_diagnostic(
          type_param.meta, SE_DUPLICATE_DEFINITION,
          "类型参数“" + type_param.name + "”重复声明",
        ),
      )
    }
    next[mapped] = true
    names.push(mapped)
    for constraint in type_param.constraints {
      match constraint.kind {
        @ast.TypeKind::Named(trait_name, constraint_alias, []) => match self.table.resolve_type(
          self.current_pkg, trait_name, constraint_alias,
        ) {
          Found(symbol) => match symbol.kind {
            TraitType => ()
            // `E : Error` 这类约束约束的是内建错误类型而非特质，按已满足处理。
            ErrorType => ()
            _ => raise SemanticError(
              meta_diagnostic(
                constraint.meta, SE_TYPE_MISMATCH,
                "类型参数约束“" + trait_name + "”不属于特质类型",
              ),
            )
          }
          Invisible(symbol) => raise SemanticError(
            meta_diagnostic(
              constraint.meta, SE_MEMBER_ERROR,
              "特质“" + symbol.display_name + "”在当前包不可见",
            ),
          )
          _ => match resolve_builtin_scalar_type(trait_name) {
            // `E : Error` 这类约束约束内建错误类型，按已满足处理。
            Some(ErrorType) => ()
            _ => raise SemanticError(
              meta_diagnostic(
                constraint.meta, SE_UNDEFINED_NAME,
                "未定义的特质：“" + trait_name + "”",
              ),
            )
          }
        }
        _ => raise SemanticError(
          meta_diagnostic(
            constraint.meta, SE_TYPE_MISMATCH,
            "类型参数约束必须引用特质类型",
          ),
        )
      }
    }
  }
  self.current_type_params = next
  names
}
