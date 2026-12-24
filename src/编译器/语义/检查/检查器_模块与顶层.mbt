// SunLot 语义层 · 职责：顶层名称、模块初始化、最终函数签名与模块检查调度。

///|
/// 第一遍登记带类型标注的顶层名称。
fn Checker::register_global_annotated(
  self : Checker,
  pkg : String,
  decl : @ast.VarDecl,
) -> Unit raise SemanticError {
  let mapped = if decl.is_mut {
    decl.name
  } else {
    map_constant_name(decl.name)
  }
  match decl.type_expr {
    Some(type_expr) => {
      let ty = self.resolve_type_expr(type_expr, false)
      let info : GlobalInfo = {
        ty: ty,
        mutable: decl.is_mut,
        inferred_table: false,
      }
      self.globals[full_key(pkg, mapped)] = info
      self.table.set_symbol_type(pkg, mapped, ty)
    }
    None => ()
  }
}

///|
/// 由字面量初值推断固定名称类型。
fn infer_const_literal_type(decl : @ast.ConstDecl) -> Type? {
  match decl.value.kind {
    @ast.ExprKind::Literal(@ast.Literal::Unit) => Some(Unit)
    @ast.ExprKind::Literal(@ast.Literal::Bool(_)) => Some(Bool)
    @ast.ExprKind::Literal(@ast.Literal::Int(_)) => Some(signed_int(Bits32))
    @ast.ExprKind::Literal(@ast.Literal::UInt(_)) => Some(unsigned_int(Bits32))
    @ast.ExprKind::Literal(@ast.Literal::Int64(_)) => Some(signed_int(Bits64))
    @ast.ExprKind::Literal(@ast.Literal::UInt64(_)) => Some(unsigned_int(Bits64))
    @ast.ExprKind::Literal(@ast.Literal::Float(_)) => Some(Float(Double))
    @ast.ExprKind::Literal(@ast.Literal::Char(_)) => Some(Char)
    @ast.ExprKind::Literal(@ast.Literal::String(_)) => Some(Text)
    @ast.ExprKind::Literal(@ast.Literal::Bytes(_)) => Some(Bytes)
    _ => None
  }
}

///|
/// 第一遍登记顶层固定名称。
fn Checker::register_const_annotated(
  self : Checker,
  pkg : String,
  decl : @ast.ConstDecl,
) -> Unit raise SemanticError {
  let ty = match decl.type_expr {
    Some(type_expr) => self.resolve_type_expr(type_expr, false)
    None => match infer_const_literal_type(decl) {
      Some(inferred) => inferred
      None => self.fresh_var()
    }
  }
  let mapped = map_constant_name(decl.name)
  let info : GlobalInfo = {
    ty: ty,
    mutable: false,
    inferred_table: false,
  }
  self.globals[full_key(pkg, mapped)] = info
  self.table.set_symbol_type(pkg, mapped, ty)
}

///|
/// 检查并推断顶层名称声明的初值表达式。
fn Checker::check_global_var_decl(
  self : Checker,
  pkg : String,
  decl : @ast.VarDecl,
) -> Unit raise SemanticError {
  let mapped = if decl.is_mut {
    decl.name
  } else {
    map_constant_name(decl.name)
  }
  match decl.type_expr {
    Some(_) => {
      let info = match self.globals.get(full_key(pkg, mapped)) {
        Some(found) => found
        None => abort("内部错误：顶层名称信息缺失")
      }
      match decl.value {
        None => raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_DECLARATION,
            "名称“" + decl.name + "”的声明必须提供初值",
          ),
        )
        Some(value) => {
          let _ = self.check_expr(value, Some(info.ty))
        }
      }
    }
    None => match decl.value {
      None => raise SemanticError(
        meta_diagnostic(
          decl.meta, SE_DECLARATION,
          "名称“" + decl.name + "”的声明必须提供初值",
        ),
      )
      Some(value) => {
        let value_info = self.check_expr(value, None)
        let inferred = self.subst.apply(value_info.ty)
        match inferred {
          Bottom => raise SemanticError(
            meta_diagnostic(
              decl.meta, SE_DECLARATION,
              "无法推断名称“" + decl.name + "”的类型：初值表达式不产生正常值",
            ),
          )
          _ => {
            let info : GlobalInfo = {
              ty: inferred,
              mutable: decl.is_mut,
              inferred_table: inferred is Array(_),
            }
            self.globals[full_key(pkg, mapped)] = info
            self.table.set_symbol_type(pkg, mapped, inferred)
          }
        }
      }
    }
  }
}

///|
/// 检查顶层固定名称声明的初值表达式。
fn Checker::check_global_const_decl(
  self : Checker,
  pkg : String,
  decl : @ast.ConstDecl,
) -> Unit raise SemanticError {
  let mapped = map_constant_name(decl.name)
  let info = match self.globals.get(full_key(pkg, mapped)) {
    Some(found) => found
    None => abort("内部错误：固定名称信息缺失")
  }
  let value_info = self.check_expr(decl.value, Some(info.ty))
  let resolved = self.subst.apply(info.ty)
  let final_ty = match resolved {
    TypeVar(_) => self.subst.apply(value_info.ty)
    GenericParam(_) => self.subst.apply(value_info.ty)
    _ => resolved
  }
  let updated : GlobalInfo = { ty: final_ty, mutable: false }
  self.globals[full_key(pkg, mapped)] = updated
  self.table.set_symbol_type(pkg, mapped, final_ty)
}

///|
/// 第一遍半：检查并推断顶层名称与固定名称的初值表达式。
fn Checker::check_globals(
  self : Checker,
  pkg : String,
  package_node : @ast.PackageNode,
) -> Unit raise SemanticError {
  self.current_pkg = pkg
  self.scopes = ScopeStack::new()
  self.loop_depth = 0
  self.current_return_allowed = []
  self.current_function_name = ""
  let declarations : Map[String, @ast.ConstDecl] = Map([])
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::ConstDecl(decl) => declarations[decl.name] = decl
      @ast.TopItemKind::Statement(stmt) =>
        match stmt.kind {
          @ast.StmtKind::ConstDecl(decl) => declarations[decl.name] = decl
          _ => ()
        }
      _ => ()
    }
  }
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::VarDecl(decl) => {
        self.current_parent = None
        let start = self.typed_nodes.length()
        self.check_global_var_decl(pkg, decl)
        self.finish_root_result(pkg, "顶层名称", decl.name, start, decl.meta)
      }
      @ast.TopItemKind::ConstDecl(decl) => {
        self.current_parent = None
        self.validate_global_const(decl, declarations)
        let start = self.typed_nodes.length()
        self.check_global_const_decl(pkg, decl)
        self.finish_root_result(pkg, "固定名称", decl.name, start, decl.meta)
      }
      @ast.TopItemKind::Statement(stmt) => match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => {
          self.current_parent = None
          let start = self.typed_nodes.length()
          self.check_global_var_decl(pkg, decl)
          self.finish_root_result(pkg, "顶层名称", decl.name, start, decl.meta)
        }
        @ast.StmtKind::ConstDecl(decl) => {
          self.current_parent = None
          self.validate_global_const(decl, declarations)
          let start = self.typed_nodes.length()
          self.check_global_const_decl(pkg, decl)
          self.finish_root_result(pkg, "固定名称", decl.name, start, decl.meta)
        }
        _ => ()
      }
      _ => ()
    }
  }
}

///|
/// 检查模块初始化语句组，顶层初始化要求错误集合为空。
fn Checker::check_module_inits(
  self : Checker,
  pkg : String,
  package_node : @ast.PackageNode,
) -> Unit raise SemanticError {
  self.current_pkg = pkg
  self.scopes = ScopeStack::new()
  self.loop_depth = 0
  self.current_return = Unit
  self.current_return_allowed = []
  self.current_function_name = "模块初始化"
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::ModuleInit(block) => {
        self.current_parent = None
        match module_init_block_forbidden(block) {
          Some((message, meta)) =>
            raise SemanticError(meta_diagnostic(meta, SE_MODULE_ERROR, message))
          None => ()
        }
        let start = self.typed_nodes.length()
        let info = self.check_block(block, Some(Unit))
        if info.effects.length() > 0 {
          raise SemanticError(
            meta_diagnostic(
              block.meta, SE_MODULE_ERROR,
              "模块初始化不得传播未处理的错误，必须使用「尝试执行」处理。",
            ),
          )
        }
        self.ensure_unit_result(info, block.meta, "模块初始化")
        let node_ids : Array[Int] = []
        let mut root_id : Int? = None
        for i in start..<self.typed_nodes.length() {
          let node = self.typed_nodes[i]
          node_ids.push(node.node_id)
          if root_id is None && node.parent_id is None {
            root_id = Some(node.node_id)
          }
        }
        match root_id {
          Some(found) => self.checked_module_inits.push({
            pkg: pkg,
            root_node_id: found,
            node_ids: node_ids,
            ty: self.subst.apply(info.ty),
            effects: effect_types(self, info.effects),
            meta: block.meta,
          })
          None => abort("内部错误：模块初始化缺少根节点")
        }
      }
      @ast.TopItemKind::Statement(stmt) => match stmt.kind {
        @ast.StmtKind::VarDecl(_) | @ast.StmtKind::ConstDecl(_) => ()
        _ => {
          self.current_parent = None
          let start = self.typed_nodes.length()
          let info = self.check_stmt(stmt)
          let ty = self.subst.apply(info.ty)
          match ty {
            Unit | Bottom => ()
            _ => raise SemanticError(
              meta_diagnostic(
                stmt.meta, SE_TYPE_MISMATCH,
                "顶层语句的结果类型必须为空，实际为“" + type_text(ty) + "”",
              ),
            )
          }
          self.finish_root_result(
            pkg, "顶层语句", stmt_kind_name(stmt), start, stmt.meta,
          )
        }
      }
      _ => ()
    }
  }
}

///|
/// 执行全部检查流程：第一遍登记声明与签名，第二遍检查顶层初始化，第三遍检查模块初始化与函数体。
///|
/// 检查结束后把推断类型替换结果写入对外函数表。
fn Checker::finalized_functions(self : Checker) -> Map[String, FuncType] {
  let finalized : Map[String, FuncType] = Map([])
  for key, func_type in self.result_functions {
    let params : Array[Type] = []
    for param in func_type.params {
      params.push(self.subst.apply(param))
    }
    let resolved_ret = self.subst.apply(func_type.ret)
    let ret = match resolved_ret {
      TypeVar(_) => Type::Unit
      other => other
    }
    finalized[key] = { params: params, ret: ret, errors: func_type.errors }
  }
  finalized
}

///|
fn Checker::check_all(self : Checker) -> Unit raise SemanticError {
  let order = self.table.topological_order()
  for pkg in order {
    let node = match self.package_nodes.get(pkg) {
      Some(found) => found
      None => abort("内部错误：包节点缺失")
    }
    for item in node.items {
      match item.kind {
        @ast.TopItemKind::RefinedType(decl) => {
          let key = full_key(pkg, map_type_name(decl.name))
          self.refined_asts[key] = decl
        }
        @ast.TopItemKind::ConstDecl(decl) => {
          self.refined_const_decls[decl.name] = decl.value
          self.refined_const_decls[map_constant_name(decl.name)] = decl.value
        }
        @ast.TopItemKind::VarDecl(decl) => if !decl.is_mut {
          match decl.value {
            Some(value) => self.refined_const_decls[decl.name] = value
            None => ()
          }
        }
        @ast.TopItemKind::Statement(stmt) => match stmt.kind {
          @ast.StmtKind::ConstDecl(decl) => {
            self.refined_const_decls[decl.name] = decl.value
            self.refined_const_decls[map_constant_name(decl.name)] = decl.value
          }
          _ => ()
        }
        _ => ()
      }
    }
  }
  for pkg in order {
    let node = match self.package_nodes.get(pkg) {
      Some(found) => found
      None => abort("内部错误：包节点缺失")
    }
    self.pass1_package(pkg, node)
  }
  self.infer_return_types()
  for pkg in order {
    let node = match self.package_nodes.get(pkg) {
      Some(found) => found
      None => abort("内部错误：包节点缺失")
    }
    if !package_is_interface_summary(node) {
      self.check_globals(pkg, node)
    }
  }
  for pkg in order {
    let node = match self.package_nodes.get(pkg) {
      Some(found) => found
      None => abort("内部错误：包节点缺失")
    }
    if !package_is_interface_summary(node) {
      self.check_function_bodies(pkg, node)
    }
  }
  for pkg in order {
    let node = match self.package_nodes.get(pkg) {
      Some(found) => found
      None => abort("内部错误：包节点缺失")
    }
    if !package_is_interface_summary(node) {
      self.check_module_inits(pkg, node)
    }
  }
}
