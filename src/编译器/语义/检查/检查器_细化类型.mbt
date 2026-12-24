///|
/// 细化类型：声明注册、编译期谓词求值与绑定处校验。

///|
/// 判断细化类型基础类型是否合法。
fn is_valid_refined_base(ty : Type) -> Bool {
  match ty {
    Unit | Bottom | ErrorType | NamedError(_) | NamedErrorInst(_, _) | Range(_) =>
      false
    _ => true
  }
}

///|
/// 登记并检查细化类型声明。
fn Checker::register_refined_decl(
  self : Checker,
  pkg : String,
  decl : @ast.RefinedTypeDecl,
) -> Unit raise SemanticError {
  let mapped = map_type_name(decl.name)
  let key = full_key(pkg, mapped)
  self.refined_asts[key] = decl
  match self.refined_types.get(key) {
    Some(_) => return
    None => ()
  }
  match self.refined_visiting.get(key) {
    Some(_) => raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DECLARATION,
        "细化类型“" + decl.name + "”存在循环细化定义",
      ),
    )
    None => ()
  }
  self.refined_visiting[key] = true
  let saved_tp = self.current_type_params
  let saved_self = self.current_self_type
  let saved_return = self.current_return
  let saved_allowed = self.current_return_allowed
  let saved_function = self.current_function_name
  let _ = self.enter_type_params(decl.type_params)
  self.current_self_type = None
  let base_ty = self.resolve_type_expr(decl.base_type, false)
  if !is_valid_refined_base(base_ty) {
    raise SemanticError(
      meta_diagnostic(
        decl.base_type.meta, SE_TYPE_MISMATCH,
        "细化类型“" + decl.name + "”的基础类型必须为值类型，实际为“" +
        type_text(base_ty) + "”",
      ),
    )
  }
  let id : NamedTypeId = {
    pkg: pkg,
    name: mapped,
    display_name: decl.name,
  }
  self.scopes.push()
  let symbol = make_symbol(
    pkg,
    decl.value_name,
    decl.value_name,
    LocalVariable(false),
    @ast.Visibility::Public,
    decl.meta,
    Some(self.subst.apply(base_ty)),
  )
  if !self.scopes.define(symbol) {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DUPLICATE_DEFINITION,
        "细化类型“" + decl.name + "”的校验值名称“" + decl.value_name +
        "”重复定义",
      ),
    )
  }
  self.current_return = Bool
  self.current_return_allowed = []
  self.current_function_name = decl.name
  let predicate_start = self.typed_nodes.length()
  let predicate_info = self.check_block(decl.body, Some(Bool))
  let predicate_end = self.typed_nodes.length()
  let predicate_ty = self.subst.apply(predicate_info.ty)
  if !type_equal(predicate_ty, Bool) && !type_equal(predicate_ty, Bottom) {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_RETURN_TYPE,
        "细化类型“" + decl.name + "”的校验谓词必须返回真伪，实际返回“" +
        type_text(predicate_ty) + "”",
      ),
    )
  }
  if predicate_info.effects.length() > 0 {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_ERROR_EFFECT,
        "细化类型“" + decl.name + "”的校验谓词不能产生错误效应",
      ),
    )
  }
  if decl.compile_time && !compile_predicate_is_pure(decl.body) {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_DECLARATION,
        "编译期细化类型“" + decl.name +
        "”的校验谓词不能调用函数或产生副作用",
      ),
    )
  }
  for node_index in predicate_start..<predicate_end {
    self.refined_node_ids.push(self.typed_nodes[node_index].node_id)
  }
  self.scopes.pop()
  self.current_return = saved_return
  self.current_return_allowed = saved_allowed
  self.current_function_name = saved_function
  self.current_self_type = saved_self
  self.restore_type_params(saved_tp)
  let refined_base = self.subst.apply(base_ty)
  self.refined_types[key] = Refined(id, refined_base)
  self.refinements[key] = {
    refined_type_id: id,
    base_type: refined_base,
    predicate_symbol_key: full_key(
      pkg, "#refine:" + mapped + "::" + decl.value_name,
    ),
    predicate_name: decl.value_name,
    parameter_types: [refined_base],
    mode: if decl.compile_time {
      RefinementCheckMode::CompileTime
    } else {
      RefinementCheckMode::Runtime
    },
  }
  self.refined_visiting[key] = false
}

///|
/// 收集细化类型链路中的全部类型键，由外到内。
fn refined_chain_keys(ty : Type) -> Array[String] {
  let keys : Array[String] = []
  let mut current = ty
  while true {
    match current {
      Refined(id, base) => {
        keys.push(id.key())
        current = base
      }
      _ => break
    }
  }
  keys
}

///|
/// 在绑定位置校验目标细化类型的每一层；编译时模式立即求值谓词。
fn Checker::validate_refinement_use(
  self : Checker,
  expr : @ast.Expr,
  actual_ty : Type,
  target_ty : Type,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  let resolved_target = self.subst.apply(target_ty)
  match resolved_target {
    Refined(id, base) => {
      self.validate_refinement_use(expr, actual_ty, base, meta)
      let actual_keys = refined_chain_keys(self.subst.apply(actual_ty))
      let mut already_checked = false
      for key in actual_keys {
        if key == id.key() {
          already_checked = true
        }
      }
      if already_checked {
        return
      }
      match self.refinements.get(id.key()) {
        Some(_) => ()
        None => return
      }
      let decl = match self.refined_asts.get(id.key()) {
        Some(found) => found
        None => return
      }
      if !decl.compile_time {
        return
      }
      let constant = match eval_constant_expression(expr, self.refined_const_decls) {
        Ok(value) => value
        Err(message) =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "编译时校验无法求值：“" + decl.name + "”的校验程序需要常量，" +
              message,
            ),
          )
      }
      match eval_refinement_predicate(
        decl.body, decl.value_name, constant, self.refined_const_decls,
      ) {
        Ok(valid) => if !valid {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "值不符合细化类型“" + decl.name + "”",
            ),
          )
        }
        Err(message) =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "编译时校验无法求值：“" + decl.name + "”的校验程序需要常量，" +
              message,
            ),
          )
      }
    }
    _ => ()
  }
}

///|
/// 确保细化类型已解析并返回对应类型；解析过程检测循环细化。
fn Checker::ensure_refined_type(
  self : Checker,
  pkg : String,
  mapped_name : String,
  display_name : String,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  let key = full_key(pkg, mapped_name)
  match self.refined_types.get(key) {
    Some(found) => found
    None => match self.refined_asts.get(key) {
      Some(decl) => {
        self.register_refined_decl(pkg, decl)
        match self.refined_types.get(key) {
          Some(found) => found
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNDEFINED_NAME,
              "细化类型“" + display_name + "”尚未完成解析",
            ),
          )
        }
      }
      None => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "细化类型“" + display_name + "”尚未完成注册",
        ),
      )
    }
  }
}
