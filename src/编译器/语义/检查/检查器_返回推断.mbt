///|
/// 未标注返回类型的前向签名固定点推断。

struct PendingReturn {
  pkg : String
  key : String
  decl : @ast.FunctionDecl
}

///|
/// 判断函数键是否仍处于未完成推断状态：状态表保留已稳定条目，值才表示状态。
fn Checker::function_is_unresolved(self : Checker, key : String) -> Bool {
  match self.inference_unresolved.get(key) {
    Some(flag) => flag
    None => false
  }
}

/// 判断表达式是否引用了尚未完成返回类型推断的函数。
fn Checker::expr_references_unresolved(
  self : Checker,
  expr : @ast.Expr,
) -> Bool {
  match expr.kind {
    @ast.ExprKind::Call(call) => {
      let mut found = false
      match call.callee.kind {
        @ast.ExprKind::Var(name) => {
          let segments = split_text(name, "::")
          let raw = segments[segments.length() - 1]
          if self.function_is_unresolved(full_key(self.current_pkg, raw)) ||
            self.function_is_unresolved(full_key(self.current_pkg, name)) ||
            self.function_is_unresolved(name) {
            found = true
          }
        }
        @ast.ExprKind::Member(member) => {
          if self.function_is_unresolved(member.member_name) {
            found = true
          }
        }
        _ => ()
      }
      if !found && self.expr_references_unresolved(call.callee) {
        found = true
      }
      for arg in call.args {
        if !found && self.expr_references_unresolved(arg) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::Literal(_) | @ast.ExprKind::Var(_) |
    @ast.ExprKind::PackageRef(_) => false
    @ast.ExprKind::StringInterp(interp) => {
      let mut found = false
      for part in interp.parts {
        match part {
          @ast.StringPart::Expr(inner) | @ast.StringPart::Callback(inner) =>
            if !found && self.expr_references_unresolved(inner) {
              found = true
            }
          @ast.StringPart::Text(_) => ()
        }
      }
      found
    }
    @ast.ExprKind::Unary(unary) =>
      self.expr_references_unresolved(unary.operand)
    @ast.ExprKind::Binary(binary) =>
      self.expr_references_unresolved(binary.left) ||
      self.expr_references_unresolved(binary.right)
    @ast.ExprKind::Member(member) =>
      self.expr_references_unresolved(member.object)
    @ast.ExprKind::Index(index) =>
      self.expr_references_unresolved(index.object) ||
      self.expr_references_unresolved(index.index)
    @ast.ExprKind::Slice(slice) => {
      let mut found = self.expr_references_unresolved(slice.object)
      match slice.start_index {
        Some(start) => if !found && self.expr_references_unresolved(start) {
          found = true
        }
        None => ()
      }
      match slice.end_index {
        Some(end) => if !found && self.expr_references_unresolved(end) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::ArrayLiteral(array) => {
      let mut found = false
      for item in array.elements {
        if !found && self.expr_references_unresolved(item) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::MapLiteral(map) => {
      let mut found = false
      for entry in map.entries {
        if !found && (self.expr_references_unresolved(entry.key) ||
          self.expr_references_unresolved(entry.value)) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::StructLiteral(lit) => {
      let mut found = match lit.spread {
        Some(spread) => self.expr_references_unresolved(spread)
        None => false
      }
      for field in lit.fields {
        if !found && self.expr_references_unresolved(field.value) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::EnumLiteral(lit) => {
      let mut found = false
      for field in lit.fields {
        if !found && self.expr_references_unresolved(field.value) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::Tuple(items) | @ast.ExprKind::IterLiteral(items) => {
      let mut found = false
      for item in items {
        if !found && self.expr_references_unresolved(item) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::Conversion(conversion) =>
      self.expr_references_unresolved(conversion.expr)
    @ast.ExprKind::Constraint(constraint) =>
      self.expr_references_unresolved(constraint.expr)
    @ast.ExprKind::IsExpr(is_expr) =>
      self.expr_references_unresolved(is_expr.expr)
    @ast.ExprKind::Propagate(propagate) =>
      self.expr_references_unresolved(propagate.expr)
    @ast.ExprKind::TryExpr(try_expr) => {
      let mut found = self.expr_references_unresolved(try_expr.body)
      for arm in try_expr.catches {
        if !found && self.expr_references_unresolved(arm.body) {
          found = true
        }
      }
      match try_expr.no_error_expr {
        Some(expr) => if !found && self.expr_references_unresolved(expr) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::IfExpr(if_expr) => {
      let mut found = self.expr_references_unresolved(if_expr.condition) ||
        self.block_references_unresolved(if_expr.then_block)
      match if_expr.else_block {
        Some(block) => if !found && self.block_references_unresolved(block) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::BlockExpr(block) => self.block_references_unresolved(block)
    @ast.ExprKind::Closure(closure) => self.block_references_unresolved(closure.body)
    @ast.ExprKind::MatchExpr(match_expr) => {
      let mut found = self.expr_references_unresolved(match_expr.scrutinee)
      for arm in match_expr.arms {
        if !found && self.expr_references_unresolved(arm.body) {
          found = true
        }
        match arm.guard_expr {
          Some(guard_value) => if !found && self.expr_references_unresolved(guard_value) {
            found = true
          }
          None => ()
        }
      }
      found
    }
    @ast.ExprKind::Range(range) => {
      let mut found = false
      match range.start {
        Some(start) => if self.expr_references_unresolved(start) {
          found = true
        }
        None => ()
      }
      match range.end {
        Some(end) => if !found && self.expr_references_unresolved(end) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::FunctionRef(inner) =>
      self.expr_references_unresolved(inner)
    @ast.ExprKind::ArraySpreadLiteral(lit) => {
      let mut found = false
      for item in lit.elements {
        match item {
          @ast.ArraySpreadElem::Item(expr) | @ast.ArraySpreadElem::Spread(expr) =>
            if !found && self.expr_references_unresolved(expr) {
              found = true
            }
        }
      }
      found
    }
    @ast.ExprKind::ListComprehension(comp) => {
      let mut found = self.expr_references_unresolved(comp.source) ||
        self.expr_references_unresolved(comp.body)
      match comp.filter {
        Some(filter) => if !found && self.expr_references_unresolved(filter) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::RegexLiteral(_) => false
    @ast.ExprKind::RegexMatch(rm) => self.expr_references_unresolved(rm.expr)
    @ast.ExprKind::LexMatch(lm) => {
      let mut found = self.expr_references_unresolved(lm.subject)
      for arm in lm.cases {
        if !found && self.expr_references_unresolved(arm.body) {
          found = true
        }
      }
      found
    }
    @ast.ExprKind::FoldLoop(fold) => {
      let mut found = self.expr_references_unresolved(fold.source) ||
        self.block_references_unresolved(fold.body)
      for acc in fold.accumulators {
        if !found && self.expr_references_unresolved(acc.init) {
          found = true
        }
      }
      for step in fold.steps {
        if !found && self.expr_references_unresolved(step.value) {
          found = true
        }
      }
      match fold.else_block {
        Some(block) => if !found && self.block_references_unresolved(block) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::ForLoop(loop_expr) => {
      let mut found = self.block_references_unresolved(loop_expr.body)
      for binding in loop_expr.bindings {
        if !found && self.expr_references_unresolved(binding.init) {
          found = true
        }
      }
      match loop_expr.condition {
        Some(cond) => if !found && self.expr_references_unresolved(cond) {
          found = true
        }
        None => ()
      }
      for step in loop_expr.steps {
        if !found && self.expr_references_unresolved(step.value) {
          found = true
        }
      }
      match loop_expr.else_block {
        Some(block) => if !found && self.block_references_unresolved(block) {
          found = true
        }
        None => ()
      }
      found
    }
  }
}

fn Checker::block_references_unresolved(
  self : Checker,
  block : @ast.Block,
) -> Bool {
  for stmt in block.stmts {
    if self.stmt_references_unresolved(stmt) {
      return true
    }
  }
  match block.tail {
    Some(tail) => self.expr_references_unresolved(tail)
    None => false
  }
}

fn Checker::stmt_references_unresolved(
  self : Checker,
  stmt : @ast.Stmt,
) -> Bool {
  match stmt.kind {
    @ast.StmtKind::Comment(_) | @ast.StmtKind::Break |
    @ast.StmtKind::Continue => false
    @ast.StmtKind::VarDecl(decl) => match decl.value {
      Some(value) => self.expr_references_unresolved(value)
      None => false
    }
    @ast.StmtKind::ConstDecl(decl) =>
      self.expr_references_unresolved(decl.value)
    @ast.StmtKind::Assign(assign) =>
      self.expr_references_unresolved(assign.target) ||
      self.expr_references_unresolved(assign.value)
    @ast.StmtKind::Append(append) =>
      self.expr_references_unresolved(append.target) ||
      self.expr_references_unresolved(append.value)
    @ast.StmtKind::ExprStmt(expr) | @ast.StmtKind::Evaluate(expr) |
    @ast.StmtKind::Assert(expr) => self.expr_references_unresolved(expr)
    @ast.StmtKind::Return(value) => match value {
      Some(expr) => self.expr_references_unresolved(expr)
      None => false
    }
    @ast.StmtKind::If(if_stmt) => {
      let mut found = self.expr_references_unresolved(if_stmt.condition) ||
        self.block_references_unresolved(if_stmt.then_block)
      match if_stmt.else_block {
        Some(block) => if !found && self.block_references_unresolved(block) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.StmtKind::Loop(loop_stmt) => match loop_stmt.kind {
      @ast.LoopStmtKind::While(cond, body) =>
        self.expr_references_unresolved(cond) ||
        self.block_references_unresolved(body)
      @ast.LoopStmtKind::ForIn(_, source, body) =>
        self.expr_references_unresolved(source) ||
        self.block_references_unresolved(body)
      @ast.LoopStmtKind::ForInPair(_, _, source, body) =>
        self.expr_references_unresolved(source) ||
        self.block_references_unresolved(body)
      @ast.LoopStmtKind::ForRange(_, start, end, _, body) =>
        self.expr_references_unresolved(start) ||
        self.expr_references_unresolved(end) ||
        self.block_references_unresolved(body)
      @ast.LoopStmtKind::Forever(body) =>
        self.block_references_unresolved(body)
    }
    @ast.StmtKind::Sequence(stmts) => {
      for item in stmts {
        if self.stmt_references_unresolved(item) {
          return true
        }
      }
      false
    }
    @ast.StmtKind::Block(block) => self.block_references_unresolved(block)
    @ast.StmtKind::BreakValue(value) =>
      self.expr_references_unresolved(value)
    @ast.StmtKind::LabeledBreak(_, value) => match value {
      Some(expr) => self.expr_references_unresolved(expr)
      None => false
    }
    @ast.StmtKind::Raise(expr) | @ast.StmtKind::ErrorPropagate(expr) =>
      self.expr_references_unresolved(expr)
    @ast.StmtKind::ContinueValue(values) |
    @ast.StmtKind::LabeledContinue(_, values) => {
      let mut found = false
      for value in values {
        if !found && self.expr_references_unresolved(value) {
          found = true
        }
      }
      found
    }
    @ast.StmtKind::Display(exprs) => {
      let mut found = false
      for expr in exprs {
        if !found && self.expr_references_unresolved(expr) {
          found = true
        }
      }
      found
    }
    @ast.StmtKind::Match(match_stmt) => {
      let mut found = self.expr_references_unresolved(match_stmt.scrutinee)
      for arm in match_stmt.arms {
        if !found && self.block_references_unresolved(arm.body) {
          found = true
        }
        match arm.guard_expr {
          Some(guard_value) => if !found && self.expr_references_unresolved(guard_value) {
            found = true
          }
          None => ()
        }
      }
      found
    }
    @ast.StmtKind::TryCatch(try_stmt) => {
      let mut found = self.expr_references_unresolved(try_stmt.body)
      for arm in try_stmt.catches {
        if !found && self.block_references_unresolved(arm.body) {
          found = true
        }
      }
      match try_stmt.no_error_block {
        Some(block) => if !found && self.block_references_unresolved(block) {
          found = true
        }
        None => ()
      }
      found
    }
    @ast.StmtKind::Cleanup(cleanup) =>
      self.block_references_unresolved(cleanup.body)
    @ast.StmtKind::LocalFunction(_) => false
  }
}

///|
/// 构造用于返回类型检查的检查器副本。
fn Checker::make_probe_checker(self : Checker) -> Checker {
  let functions : Map[String, FunctionInfo] = Map([])
  for key, info in self.functions {
    let unresolved = self.function_is_unresolved(key)
    let params : Array[Type] = []
    for param in info.func_type.params {
      params.push(self.subst.apply(param))
    }
    let ret = if unresolved {
      Type::Any
    } else {
      self.subst.apply(info.func_type.ret)
    }
    let errors : Array[Type] = []
    for error_ty in info.func_type.errors {
      errors.push(self.subst.apply(error_ty))
    }
    functions[key] = {
      ..info,
      func_type: { params, ret, errors },
      param_types: params,
    }
  }
  let globals : Map[String, GlobalInfo] = Map([])
  for key, info in self.globals {
    globals[key] = {
      ..info,
      ty: self.subst.apply(info.ty),
    }
  }
  let result_functions : Map[String, FuncType] = Map([])
  for key, func_type in self.result_functions {
    let params : Array[Type] = []
    for param in func_type.params {
      params.push(self.subst.apply(param))
    }
    let ret = if self.function_is_unresolved(key) {
      Type::Any
    } else {
      self.subst.apply(func_type.ret)
    }
    result_functions[key] = { ..func_type, params, ret }
  }
  {
    table: self.table,
    package_nodes: self.package_nodes,
    structs: self.structs,
    source_struct_layouts: self.source_struct_layouts,
    source_package_nodes: self.source_package_nodes,
    module_name: self.module_name,
    file_prefix: self.file_prefix,
    enums: self.enums,
    aliases: self.aliases,
    alias_params: self.alias_params,
    traits: self.traits,
    impl_methods: self.impl_methods,
    checked_impls: self.checked_impls,
    trait_impls: self.trait_impls,
    functions,
    globals,
    refined_types: self.refined_types,
    refinements: self.refinements,
    refined_asts: self.refined_asts,
    refined_visiting: self.refined_visiting,
    refined_node_ids: [],
    refined_const_decls: self.refined_const_decls,
    inferring_returns: true,
    inferred_return_candidates: [],
    inference_unresolved: self.inference_unresolved,
    result_functions,
    result_types: self.result_types,
    current_pkg: "",
    current_return: Type::Any,
    current_return_allowed: [],
    current_function_name: "",
    current_function_symbol: "",
    current_type_params: Map([]),
    current_self_type: None,
    pending_type_args: None,
    pending_arg_optionals: None,
    loop_depth: 0,
    loop_result_types: [],
    break_value_flags: [],
    active_loop_labels: [],
    active_loop_result_indices: [],
    active_loop_state_types: [],
    scopes: ScopeStack::new(),
    typed_nodes: [],
    current_parent: None,
    next_node_id: 0,
    pending_metadata: None,
    pattern_case_collector: None,
    capture_frames: [],
    checked_functions: [],
    checked_top_levels: [],
    checked_module_inits: [],
    subst: Subst::new(),
    next_var: self.next_var + 1000000,
  }
}

///|
/// 检查副本执行单个未标注函数的成功返回表达式类型收集。
fn Checker::probe_return_candidates(
  self : Checker,
  pending : PendingReturn,
) -> Array[(Type, Bool)] raise SemanticError {
  let info = match self.functions.get(pending.key) {
    Some(found) => found
    None => abort("内部错误：返回推断函数签名缺失")
  }
  let body = match pending.decl.body {
    Some(block) => block
    None => return []
  }
  let probe = self.make_probe_checker()
  probe.current_pkg = pending.pkg
  probe.current_function_name = pending.decl.name
  probe.current_function_symbol = pending.key
  probe.current_return = Type::Any
  probe.current_return_allowed = []
  probe.current_type_params = Map([])
  for type_param_name in info.type_param_names {
    probe.current_type_params[type_param_name] = true
  }
  probe.current_self_type = None
  probe.loop_depth = 0
  probe.scopes = ScopeStack::new()
  for i in 0..<pending.decl.params.length() {
    let param = pending.decl.params[i]
    let param_ty = if i < info.param_types.length() {
      self.subst.apply(info.param_types[i])
    } else {
      Type::Any
    }
    let symbol = make_symbol(
      pending.pkg,
      param.name,
      param.name,
      LocalVariable(param.is_mut),
      @ast.Visibility::Public,
      param.meta,
      Some(param_ty),
    )
    let _ = probe.scopes.define(symbol)
  }
  let block_info = probe.check_block(body, None)
  let candidates : Array[(Type, Bool)] = []
  for (candidate_ty, unresolved) in probe.inferred_return_candidates {
    candidates.push((
      probe.subst.apply(candidate_ty),
      unresolved || type_has_var(probe.subst.apply(candidate_ty)),
    ))
  }
  if candidates.length() == 0 {
    match body.tail {
      Some(tail) => candidates.push((
        probe.subst.apply(block_info.ty),
        probe.expr_references_unresolved(tail) ||
        type_has_var(probe.subst.apply(block_info.ty)),
      ))
      None => candidates.push((Type::Unit, false))
    }
  }
  candidates
}

///|
/// 推断全部未标注函数的返回类型。
fn Checker::infer_return_types(self : Checker) -> Unit raise SemanticError {
  let pending_list : Array[PendingReturn] = []
  let unresolved : Map[String, Bool] = Map([])
  for pkg in self.package_nodes.keys() {
    let node = match self.package_nodes.get(pkg) {
      Some(found) => found
      None => continue
    }
    if package_is_interface_summary(node) {
      continue
    }
    for item in node.items {
      match item.kind {
        @ast.TopItemKind::Function(decl) => match decl.kind {
          @ast.FunctionKind::Normal => if decl.return_type is None &&
            decl.body is Some(_) {
            let key = full_key(pkg, decl.name)
            let entry : PendingReturn = { pkg, key, decl }
            pending_list.push(entry)
            unresolved[key] = true
          }
          _ => ()
        }
        _ => ()
      }
    }
  }
  if pending_list.length() == 0 {
    return
  }
  let resolved : Map[String, Bool] = Map([])
  let max_rounds = pending_list.length() + 2
  let mut round = 0
  while round < max_rounds {
    round = round + 1
    let mut progress = false
    for pending in pending_list {
      if resolved.get(pending.key) is Some(_) {
        continue
      }
      self.inference_unresolved = unresolved
      let candidates = self.probe_return_candidates(pending)
      let concrete : Array[Type] = []
      for (candidate_ty, unresolved_dep) in candidates {
        if !unresolved_dep {
          concrete.push(candidate_ty)
        }
      }
      if concrete.length() == 0 {
        continue
      }
      let mut merged = concrete[0]
      for i in 1..<concrete.length() {
        match merge_inferred_return_types(merged, concrete[i]) {
          Some(next) => merged = next
          None =>
            raise SemanticError(
              meta_diagnostic(
                pending.decl.meta, SE_TYPE_MISMATCH,
                "无法推断函数“" + pending.decl.name + "”的返回类型：多个返回表达式类型冲突（" +
                type_text(merged) + " 与 " + type_text(concrete[i]) + "）",
              ),
            )
        }
      }
      let info = match self.functions.get(pending.key) {
        Some(found) => found
        None => abort("内部错误：返回推断函数签名缺失")
      }
      let new_type : FuncType = { ..info.func_type, ret: merged }
      self.functions[pending.key] = { ..info, func_type: new_type }
      match self.result_functions.get(pending.key) {
        Some(existing) => {
          self.result_functions[pending.key] = { ..existing, ret: merged }
        }
        None => ()
      }
      self.table.set_symbol_type(pending.pkg, pending.decl.name, Func(new_type))
      resolved[pending.key] = true
      unresolved[pending.key] = false
      progress = true
    }
    if !progress {
      break
    }
  }
  for pending in pending_list {
    if resolved.get(pending.key) is None {
      raise SemanticError(
        meta_diagnostic(
          pending.decl.meta, SE_RETURN_TYPE,
          "无法推断函数“" + pending.decl.name +
          "”的返回类型：返回表达式依赖尚未确定或递归循环的函数签名",
        ),
      )
    }
  }
}
