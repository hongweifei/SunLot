///|
/// 细化类型：常量谓词判定、细化声明登记与按需补全。

///|
/// 判断表达式是否为可常量求值的纯表达式。
fn expr_is_constant(expr : @ast.Expr, value_name : String) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(_) => true
    @ast.ExprKind::Var(name) => name == value_name
    @ast.ExprKind::Unary(unary) => expr_is_constant(unary.operand, value_name)
    @ast.ExprKind::Binary(binary) =>
      expr_is_constant(binary.left, value_name) &&
      expr_is_constant(binary.right, value_name)
    @ast.ExprKind::Tuple(items) => {
      let mut ok = true
      for item in items {
        if !expr_is_constant(item, value_name) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::Range(range) => {
      let ok_start = match range.start {
        Some(start) => expr_is_constant(start, value_name)
        None => true
      }
      let ok_end = match range.end {
        Some(end) => expr_is_constant(end, value_name)
        None => true
      }
      ok_start && ok_end
    }
    @ast.ExprKind::Conversion(conversion) =>
      expr_is_constant(conversion.expr, value_name)
    _ => false
  }
}

///|
/// 判断细化类型校验谓词是否满足编译期常量求值约束。
fn block_is_constant_predicate(block : @ast.Block, value_name : String) -> Bool {
  for stmt in block.stmts {
    match stmt.kind {
      @ast.StmtKind::Comment(_) => ()
      @ast.StmtKind::ExprStmt(expr) => if !expr_is_constant(expr, value_name) {
        return false
      }
      _ => return false
    }
  }
  match block.tail {
    Some(expr) => expr_is_constant(expr, value_name)
    None => false
  }
}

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
  let predicate_info = self.check_block(decl.body, Some(Bool))
  let predicate_ty = self.subst.apply(predicate_info.ty)
  if !type_equal(predicate_ty, Bool) {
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
  if decl.compile_time && !block_is_constant_predicate(decl.body, decl.value_name) {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_DECLARATION,
        "编译期细化类型“" + decl.name +
        "”的校验谓词必须为可常量求值的纯表达式",
      ),
    )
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
