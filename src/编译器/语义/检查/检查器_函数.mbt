///|
/// 函数体检查：节点记录、函数体语义检查与错误效应覆盖校验。

///|
/// 分配新的类型化节点标识。
fn Checker::alloc_node_id(self : Checker) -> Int {
  let id = self.next_node_id
  self.next_node_id = id + 1
  id
}

///|
/// 记录一个类型化节点。
fn Checker::record_typed_node(
  self : Checker,
  node_id : Int,
  parent_id : Int?,
  kind : String,
  ty : Type,
  effects : Array[ErrorEffect],
  symbol : SymbolReference?,
  expression : @ast.Expr?,
  statement : @ast.Stmt?,
  block : @ast.Block?,
  semantic : NodeSemanticMetadata?,
  meta : @ast.NodeMeta,
) -> Unit {
  let resolved_ty = self.subst.apply(ty)
  let mut final_semantic = semantic
  match resolved_ty {
    Refined(id, _) => match self.refinements.get(id.key()) {
      Some(refinement) => {
        let extra = {
          ..empty_node_semantic_metadata(),
          refinement: Some(refinement),
        }
        final_semantic = Some(merge_node_semantic_metadata(final_semantic, extra))
      }
      None => ()
    }
    _ => ()
  }
  let stored_semantic = match final_semantic {
    Some(metadata) => if node_semantic_metadata_is_empty(metadata) {
      None
    } else {
      Some(metadata)
    }
    None => None
  }
  self.typed_nodes.push({
    node_id: node_id,
    parent_id: parent_id,
    kind: kind,
    ty: resolved_ty,
    effects: effect_types(self, effects),
    symbol: symbol,
    expression: expression,
    statement: statement,
    block: block,
    semantic: stored_semantic,
    meta: meta,
  })
}

///|
/// 收集指定下标区间内的节点标识并找出根节点。
fn Checker::finish_root_result(
  self : Checker,
  pkg : String,
  kind : String,
  name : String,
  start : Int,
  meta : @ast.NodeMeta,
) -> Unit {
  let node_ids : Array[Int] = []
  let mut root_id : Int? = None
  let mut ty : Type? = None
  let mut effects : Array[Type] = []
  for i in start..<self.typed_nodes.length() {
    let node = self.typed_nodes[i]
    node_ids.push(node.node_id)
    if root_id is None && node.parent_id is None {
      root_id = Some(node.node_id)
      ty = Some(node.ty)
      effects = node.effects
    }
  }
  self.checked_top_levels.push({
    pkg: pkg,
    kind: kind,
    name: name,
    root_node_id: root_id,
    node_ids: node_ids,
    ty: ty,
    effects: effects,
    meta: meta,
  })
}

///|
/// 第二遍：检查所有非外部函数的函数体。
///|
/// 按已登记签名检查单个函数或实现方法的函数体。
fn Checker::check_function_body_decl(
  self : Checker,
  pkg : String,
  decl : @ast.FunctionDecl,
  info : FunctionInfo,
) -> Unit raise SemanticError {
  let body = match decl.body {
    Some(block) => block
    None => abort("内部错误：非外部函数缺少函数体")
  }
  let saved_parent = self.current_parent
  let saved_function_symbol = self.current_function_symbol
  self.current_parent = None
  let root_node_id = self.alloc_node_id()
  let start_nodes = self.typed_nodes.length()
  self.current_parent = Some(root_node_id)
  self.current_return = info.func_type.ret
  self.current_return_allowed = []
  self.current_function_name = decl.name
  self.current_function_symbol = full_key(pkg, info.name)
  self.current_type_params = Map([])
  for type_param_name in info.type_param_names {
    self.current_type_params[type_param_name] = true
  }
  self.current_self_type = None
  self.loop_depth = 0
  self.scopes = ScopeStack::new()
  for i in 0..<decl.params.length() {
    let param = decl.params[i]
    let param_type = if i < info.param_types.length() {
      Some(info.param_types[i])
    } else {
      match param.type_expr {
        Some(type_expr) => Some(self.resolve_type_expr(type_expr, false))
        None => None
      }
    }
    let symbol = make_symbol(
      pkg,
      param.name,
      param.name,
      LocalVariable(param.is_mut),
      @ast.Visibility::Public,
      param.meta,
      param_type,
    )
    let defined = self.scopes.define(symbol)
    if !defined && param.name != "_" {
      raise SemanticError(
        meta_diagnostic(
          param.meta, SE_DUPLICATE_DEFINITION,
          "函数参数“" + param.name + "”重复定义",
        ),
      )
    }
  }
  // 参数默认表达式在声明包按函数类型环境检查，调用点省略实参时按该记录解析。
  for i in 0..<decl.params.length() {
    match decl.params[i].default_value {
      Some(default_expr) =>
        if i < info.param_types.length() {
          ignore(self.check_expr(default_expr, Some(info.param_types[i])))
        } else {
          ignore(self.check_expr(default_expr, None))
        }
      None => ()
    }
  }
  // `#intrinsic` 标注的函数体由内建原语替换，函数体只作占位，
  // 按声明返回类型约束会产生无意义的类型错误，这里不施加期望类型。
  let body_expected = if decl.intrinsic is Some(_) {
    None
  } else {
    Some(info.func_type.ret)
  }
  let block_info = self.check_block(body, body_expected)
  let inferred_errors = self.check_function_effects(
    decl.name, info, block_info.effects,
  )
  if info.raise_polymorphic {
    info.inferred_errors = inferred_errors
    self.functions[full_key(info.pkg, info.name)] = info
  }
  let declared_ret = self.subst.apply(info.func_type.ret)
  let actual_ret = self.subst.apply(block_info.ty)
  match actual_ret {
    _ if decl.intrinsic is Some(_) => ()
    Bottom => ()
    _ => if !self.subst.unify(actual_ret, declared_ret) {
      if type_equal(actual_ret, Unit) && !type_equal(declared_ret, Unit) {
        raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_MISSING_RETURN,
            "函数“" + decl.name + "”缺少返回值：声明返回类型为“" +
            type_text(declared_ret) + "”",
          ),
        )
      } else {
        raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_RETURN_TYPE,
            "函数“" + decl.name + "”的返回类型不匹配：声明为“" +
            type_text(declared_ret) + "”，实际为“" +
            type_text(actual_ret) + "”",
          ),
        )
      }
    }
  }
  self.record_typed_node(
    root_node_id,
    None,
    "函数体",
    self.subst.apply(block_info.ty),
    block_info.effects,
    None,
    None,
    None,
    None,
    None,
    decl.meta,
  )
  self.current_parent = saved_parent
  self.current_function_symbol = saved_function_symbol
  let node_ids : Array[Int] = []
  for i in start_nodes..<self.typed_nodes.length() {
    node_ids.push(self.typed_nodes[i].node_id)
  }
  self.checked_functions.push({
    pkg: pkg,
    name: decl.name,
    symbol_name: info.name,
    signature: info.func_type,
    root_node_id: root_node_id,
    node_ids: node_ids,
    meta: decl.meta,
  })
}

///|
/// 检查包内所有函数、实现方法与模块初始化之外的函数体。
fn Checker::check_function_bodies(
  self : Checker,
  pkg : String,
  package_node : @ast.PackageNode,
) -> Unit raise SemanticError {
  self.current_pkg = pkg
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => match decl.kind {
        @ast.FunctionKind::Extern => ()
        _ => {
          let info = match self.functions.get(full_key(pkg, decl.name)) {
            Some(found) => found
            None => abort("内部错误：函数签名缺失")
          }
          if info.raise_polymorphic {
            self.check_function_body_decl(pkg, decl, info)
          }
        }
      }
      _ => ()
    }
  }
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => match decl.kind {
        @ast.FunctionKind::Extern => ()
        _ => {
          let info = match self.functions.get(full_key(pkg, decl.name)) {
            Some(found) => found
            None => abort("内部错误：函数签名缺失")
          }
          if !info.raise_polymorphic {
            self.check_function_body_decl(pkg, decl, info)
          }
        }
      }
      @ast.TopItemKind::Impl(decl) => {
        let saved_tp = self.current_type_params
        let saved_self = self.current_self_type
        let impl_type_param_names = self.enter_type_params(decl.type_params)
        let (self_type, _) = self.resolve_impl_self_type(
          pkg, decl, impl_type_param_names,
        )
        let impl_symbol_base = impl_receiver_base(self_type)
        for method in decl.methods {
          if method.kind == @ast.FunctionKind::Extern || method.body is None {
            continue
          }
          let synthetic_name = "#impl:" + impl_symbol_base + "::" + method.name
          let info = match self.functions.get(full_key(pkg, synthetic_name)) {
            Some(found) => found
            None => abort("内部错误：实现方法签名缺失")
          }
          self.check_function_body_decl(pkg, method, info)
        }
        self.current_self_type = saved_self
        self.restore_type_params(saved_tp)
      }
      _ => ()
    }
  }
}

///|
/// 校验函数体内收集的错误效应是否被声明覆盖。
fn Checker::check_function_effects(
  self : Checker,
  function_name : String,
  info : FunctionInfo,
  effects : Array[ErrorEffect],
) -> Array[Type] raise SemanticError {
  let inferred : Array[Type] = []
  if info.raise_polymorphic {
    for effect in effects {
      let actual = self.subst.apply(effect.ty)
      let mut exists = false
      for existing in inferred {
        if type_equal(existing, actual) {
          exists = true
        }
      }
      if !exists {
        inferred.push(actual)
      }
    }
    return inferred
  }
  for effect in effects {
    let actual = self.subst.apply(effect.ty)
    if info.func_type.errors.length() == 0 {
      // 入口 `main` 的错误交给运行时：与 `moonc` 一致，入口函数可不声明错误类型，
      // 其余函数仍需声明或捕获（`moonc` 对后者报
      // 「Function with error can only be used inside …」）。
      if function_name == "main" {
        continue
      }
      raise SemanticError(
        meta_diagnostic(
          effect.pos, SE_ERROR_EFFECT,
          "未处理的错误类型“" + type_text(actual) + "”：函数“" +
          function_name + "”未声明可能失败",
        ),
      )
    }
    let mut accepted = false
    for declared in info.func_type.errors {
      if error_accepts(self.subst.apply(declared), actual) {
        accepted = true
      }
    }
    if !accepted {
      raise SemanticError(
        meta_diagnostic(
          effect.pos, SE_ERROR_EFFECT,
          "错误类型“" + type_text(actual) + "”不在函数“" + function_name +
          "”声明的错误效应中",
        ),
      )
    }
  }
  []
}
