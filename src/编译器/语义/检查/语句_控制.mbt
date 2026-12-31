// SunLot 语义层 · 职责：条件、循环、返回、报错、清理语句与控制转移分析。

///|
/// 检查条件语句。
fn Checker::check_if_stmt(
  self : Checker,
  if_stmt : @ast.IfStmt,
) -> ExprInfo raise SemanticError {
  self.scopes.push()
  let cond_effects = self.check_condition(if_stmt.condition)
  let then_info = self.check_block(if_stmt.then_block, Some(Unit))
  self.scopes.pop()
  self.ensure_unit_result(then_info, if_stmt.then_block.meta, "条件语句的如果分支")
  let mut effects = merge_effects(cond_effects, then_info.effects)
  let then_bottom = match self.subst.apply(then_info.ty) {
    Bottom => true
    _ => false
  }
  match if_stmt.else_block {
    None => { ty: Unit, effects: effects }
    Some(else_block) => {
      let else_info = self.check_block(else_block, Some(Unit))
      self.ensure_unit_result(else_info, else_block.meta, "条件语句的否则分支")
      effects = merge_effects(effects, else_info.effects)
      let else_bottom = match self.subst.apply(else_info.ty) {
        Bottom => true
        _ => false
      }
      {
        ty: if then_bottom && else_bottom { Bottom } else { Unit },
        effects: effects,
      }
    }
  }
}

///|
/// 检查循环语句。
fn Checker::check_loop_stmt(
  self : Checker,
  loop_stmt : @ast.LoopStmt,
) -> ExprInfo raise SemanticError {
  self.active_loop_labels.push(loop_stmt.label)
  self.active_loop_result_indices.push(-1)
  self.active_loop_state_types.push([])
  let result = match loop_stmt.kind {
    @ast.LoopStmtKind::While(condition, body) => {
      let cond_effects = self.check_condition(condition)
      self.loop_depth = self.loop_depth + 1
      let body_info = self.check_block(body, Some(Unit))
      self.loop_depth = self.loop_depth - 1
      self.ensure_unit_result(body_info, body.meta, "循环体")
      { ty: Unit, effects: merge_effects(cond_effects, body_info.effects) }
    }
    @ast.LoopStmtKind::ForIn(pattern, iterable, body) => {
      let iter_info = self.check_expr(iterable, None)
      let iter_ty = self.subst.apply(iter_info.ty)
      // 遍历绑定类型统一交给 iterable_binding_types，兼顾内建容器与自定义
      // `iter`/`iter2` 遍历协议。
      let binding_types = self.iterable_binding_types(iter_ty, 1, iterable.meta)
      let elem_ty = if binding_types.length() > 0 {
        binding_types[0]
      } else {
        self.fresh_var()
      }
      self.loop_depth = self.loop_depth + 1
      self.scopes.push()
      let bindings = self.check_pattern(pattern, elem_ty)
      self.define_pattern_bindings(bindings)
      let body_info = self.check_block(body, Some(Unit))
      self.ensure_unit_result(body_info, body.meta, "遍历循环体")
      self.scopes.pop()
      self.loop_depth = self.loop_depth - 1
      {
        ty: Unit,
        effects: merge_effects(iter_info.effects, body_info.effects),
      }
    }
    @ast.LoopStmtKind::ForInPair(index_pattern, pattern, iterable, body) => {
      let iter_info = self.check_expr(iterable, None)
      let iter_ty = self.subst.apply(iter_info.ty)
      let binding_types = self.iterable_binding_types(iter_ty, 2, iterable.meta)
      let index_ty = if binding_types.length() > 0 {
        binding_types[0]
      } else {
        signed_int(Bits32)
      }
      let elem_ty = if binding_types.length() > 1 {
        binding_types[1]
      } else if binding_types.length() == 1 {
        binding_types[0]
      } else {
        self.fresh_var()
      }
      self.loop_depth = self.loop_depth + 1
      self.scopes.push()
      let index_bindings = self.check_pattern(index_pattern, index_ty)
      self.define_pattern_bindings(index_bindings)
      let bindings = self.check_pattern(pattern, elem_ty)
      self.define_pattern_bindings(bindings)
      let body_info = self.check_block(body, Some(Unit))
      self.ensure_unit_result(body_info, body.meta, "遍历循环体")
      self.scopes.pop()
      self.loop_depth = self.loop_depth - 1
      {
        ty: Unit,
        effects: merge_effects(iter_info.effects, body_info.effects),
      }
    }
    @ast.LoopStmtKind::ForRange(pattern, start, end, _, body) => {
      let start_info = self.check_expr(start, None)
      let start_ty = self.subst.apply(start_info.ty)
      match start_ty {
        Int(_) | Byte | Char => ()
        _ => raise SemanticError(
          meta_diagnostic(
            start.meta, SE_TYPE_MISMATCH,
            "范围循环的边界必须为整数或字符类型，实际为“" +
            type_text(start_ty) + "”",
          ),
        )
      }
      let end_info = self.check_expr(end, Some(start_ty))
      self.loop_depth = self.loop_depth + 1
      self.scopes.push()
      let bindings = self.check_pattern(pattern, start_ty)
      self.define_pattern_bindings(bindings)
      let body_info = self.check_block(body, Some(Unit))
      self.ensure_unit_result(body_info, body.meta, "范围循环体")
      self.scopes.pop()
      self.loop_depth = self.loop_depth - 1
      let effects = merge_effects(
        merge_effects(start_info.effects, end_info.effects), body_info.effects,
      )
      { ty: Unit, effects: effects }
    }
    @ast.LoopStmtKind::Forever(body) => {
      self.loop_depth = self.loop_depth + 1
      let body_info = self.check_block(body, Some(Unit))
      self.loop_depth = self.loop_depth - 1
      self.ensure_unit_result(body_info, body.meta, "无限循环体")
      let may_break = block_has_break(body)
      { ty: if may_break { Unit } else { Bottom }, effects: body_info.effects }
    }
  }
  ignore(self.active_loop_labels.pop())
  ignore(self.active_loop_result_indices.pop())
  ignore(self.active_loop_state_types.pop())
  result
}

///|
/// 检查返回语句。
fn Checker::check_return_stmt(
  self : Checker,
  expr : @ast.Expr?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if self.inferring_returns {
    match expr {
      None => {
        self.inferred_return_candidates.push((Unit, false))
        return { ty: Bottom, effects: [] }
      }
      Some(value) => {
        let unresolved = self.expr_references_unresolved(value)
        let info = self.check_expr(value, None)
        self.inferred_return_candidates.push((
          self.subst.apply(info.ty), unresolved,
        ))
        return { ty: Bottom, effects: info.effects }
      }
    }
  }
  if self.current_return_allowed.length() > 0 {
    match expr {
      None => {
        let mut allowed = false
        for candidate in self.current_return_allowed {
          if type_equal(self.subst.apply(candidate), Unit) {
            allowed = true
          }
        }
        if allowed {
          return { ty: Bottom, effects: [] }
        }
        raise SemanticError(
          meta_diagnostic(
            meta, SE_RETURN_TYPE,
            "当前测试语句组的返回类型不允许空值返回",
          ),
        )
      }
      Some(value) => {
        let info = self.check_expr(value, None)
        let actual = self.subst.apply(info.ty)
        let mut matched = match actual {
          Bottom => true
          _ => false
        }
        if !matched {
          for candidate in self.current_return_allowed {
            if !matched && self.subst.unify(actual, self.subst.apply(candidate)) {
              matched = true
            }
          }
        }
        if !matched {
          raise SemanticError(
            meta_diagnostic(
              value.meta, SE_TYPE_MISMATCH,
              "测试语句组返回类型不匹配：实际为“" + type_text(actual) + "”",
            ),
          )
        }
        return { ty: Bottom, effects: info.effects }
      }
    }
  }
  let ret_ty = self.subst.apply(self.current_return)
  match expr {
    None => match ret_ty {
      Unit => { ty: Bottom, effects: [] }
      TypeVar(_) => {
        let _ = self.subst.unify(ret_ty, Unit)
        { ty: Bottom, effects: [] }
      }
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_RETURN_TYPE,
          "函数“" + self.current_function_name + "”返回类型为“" +
          type_text(ret_ty) + "”，返回语句必须提供表达式",
        ),
      )
    }
    Some(value) => {
      let info = self.check_expr(value, Some(ret_ty))
      let actual = self.subst.apply(info.ty)
      if !type_equal(actual, Bottom) {
        let expected_ret = self.subst.apply(ret_ty)
        if !self.subst.unify(actual, expected_ret) {
          raise SemanticError(
            meta_diagnostic(
              value.meta, SE_TYPE_MISMATCH,
              "函数“" + self.current_function_name + "”的返回类型不匹配：声明为“" +
              type_text(expected_ret) + "”，实际为“" + type_text(actual) + "”",
            ),
          )
        }
      }
      { ty: Bottom, effects: info.effects }
    }
  }
}

///|
/// 检查报错语句。
fn Checker::check_raise_stmt(
  self : Checker,
  expr : @ast.Expr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let expr = self.raise_nullary_constructor_expr(expr)
  let expected = self.raise_constructor_expected_type(expr)
  let info = self.check_expr(expr, expected)
  let ty = self.subst.apply(info.ty)
  let error_ty = match ty {
    ErrorType | NamedError(_) | NamedErrorInst(_, _) => ty
    Text => ErrorType
    // 受 `Error` 约束的类型形参（`fn[T, Err : Error] … raise err`）按错误值处理。
    GenericParam(name) => if self.type_param_constrained_by_error(name) {
      // 报错效果按声明的类型形参记录，与函数签名的 `raise Err` 一致。
      ty
    } else {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_ERROR_EFFECT,
          "报错表达式的类型必须为错误值或说明文本，实际为“" + type_text(ty) + "”",
        ),
      )
    }
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_ERROR_EFFECT,
        "报错表达式的类型必须为错误值或说明文本，实际为“" + type_text(ty) + "”",
      ),
    )
  }
  let effects = with_error_effect(info.effects, error_ty, meta)
  self.record_error_flow_resolution(
    self.make_error_flow_resolution(effects, ErrorPropagateToCaller),
  )
  { ty: Bottom, effects: effects }
}

///|
/// 判断类型形参是否受 `Error` 约束（如 `fn[T, Err : Error]`）。
fn Checker::type_param_constrained_by_error(
  self : Checker,
  name : String,
) -> Bool {
  let mapped = map_type_param_name(name)
  if self.current_type_params.get(mapped) is None {
    return false
  }
  let constraints : Array[NamedTypeId] = match self.functions.get(
    self.current_function_symbol,
  ) {
    Some(info) => match info.type_param_constraints.get(mapped) {
      Some(items) => items
      None => []
    }
    None => []
  }
  for id in constraints {
    if id.name == "Error" || id.display_name == "Error" || id.name == "错误" {
      return true
    }
  }
  false
}

///|
/// 把 `raise Ctor`（无括号）视作 `raise Ctor()`：错误类型的空载荷构造子
/// 在报错位置常省略括号，且未限定的构造子名不会出现在值作用域中。
fn Checker::raise_nullary_constructor_expr(
  self : Checker,
  expr : @ast.Expr,
) -> @ast.Expr {
  match expr.kind {
    @ast.ExprKind::Var(name) =>
      if @sem.split_text(name, "::").length() == 1 && !self.name_is_value(name) {
        return {
          kind: @ast.ExprKind::Call({
            callee: expr,
            args: [],
            arg_labels: [],
            arg_optionals: [],
            style: @ast.CallStyle::Direct,
            type_args: [],
            meta: expr.meta,
          }),
          meta: expr.meta,
        }
      }
    _ => ()
  }
  expr
}

///|
/// 若报错表达式是未限定的构造子调用，尝试从当前函数声明的错误类型中选取匹配项。
fn Checker::raise_constructor_expected_type(
  self : Checker,
  expr : @ast.Expr,
) -> Type? {
  let callee_name = match expr.kind {
    @ast.ExprKind::Call(call) => match call.callee.kind {
      @ast.ExprKind::Var(name) => {
        if @sem.split_text(name, "::").length() > 1 {
          return None
        }
        name
      }
      _ => return None
    }
    _ => return None
  }
  let info = match self.functions.get(self.current_function_symbol) {
    Some(found) => found
    None => return None
  }
  let mapped = @sem.map_constructor_name(callee_name)
  for error_ty in info.func_type.errors {
    let resolved = self.subst.apply(error_ty)
    let id = match resolved {
      NamedError(found) | NamedErrorInst(found, _) => found
      _ => continue
    }
    let matches_type = id.display_name == callee_name ||
      @sem.map_type_name(callee_name) == id.name
    let mut matches_variant = false
    match self.enums.get(id.key()) {
      Some(enum_info) => for variant in enum_info.variants {
        if variant.name == mapped || variant.display_name == callee_name {
          matches_variant = true
        }
      }
      None => ()
    }
    if matches_type || matches_variant {
      return Some(resolved)
    }
  }
  None
}

///|
/// 检查清理语句：清理块内部要求无控制转移。
fn Checker::check_cleanup_stmt(
  self : Checker,
  cleanup : @ast.CleanupStmt,
) -> ExprInfo raise SemanticError {
  if block_has_control_transfer(cleanup.body) {
    raise SemanticError(
      meta_diagnostic(
        cleanup.meta, SE_LOOP_CONTROL,
        "清理语句内部不允许返回、跳出、继续或报错",
      ),
    )
  }
  let info = self.check_block(cleanup.body, Some(Unit))
  self.ensure_unit_result(info, cleanup.body.meta, "清理语句")
  { ty: Unit, effects: info.effects }
}

///|
/// 判断语句块是否包含直接跳出当前循环的语句，忽略嵌套循环内部的跳出。
fn block_has_break(block : @ast.Block) -> Bool {
  let mut found = false
  for stmt in block.stmts {
    if !found {
      found = stmt_has_break(stmt)
    }
  }
  match block.tail {
    Some(expr) => if !found {
      found = expr_has_break(expr)
    }
    None => ()
  }
  found
}

///|
/// 判断单条语句是否包含跳出当前循环的语句。
fn stmt_has_break(stmt : @ast.Stmt) -> Bool {
  match stmt.kind {
    @ast.StmtKind::Break | @ast.StmtKind::BreakValue(_) => true
    @ast.StmtKind::If(if_stmt) => {
      let then_break = block_has_break(if_stmt.then_block)
      match if_stmt.else_block {
        Some(else_block) => then_break || block_has_break(else_block)
        None => then_break
      }
    }
    @ast.StmtKind::Match(match_stmt) => {
      let mut found = false
      for arm in match_stmt.arms {
        if !found {
          found = block_has_break(arm.body)
        }
      }
      found
    }
    @ast.StmtKind::TryCatch(try_stmt) => {
      let mut found = expr_has_break(try_stmt.body)
      for arm in try_stmt.catches {
        if !found {
          found = block_has_break(arm.body)
        }
      }
      match try_stmt.no_error_block {
        Some(block) => if !found {
          found = block_has_break(block)
        }
        None => ()
      }
      found
    }
    @ast.StmtKind::Cleanup(cleanup) => block_has_break(cleanup.body)
    @ast.StmtKind::Block(block) => block_has_break(block)
    @ast.StmtKind::ExprStmt(expr) => expr_has_break(expr)
    @ast.StmtKind::ErrorPropagate(expr) => expr_has_break(expr)
    @ast.StmtKind::Display(exprs) => {
      let mut found = false
      for expr in exprs {
        if !found {
          found = expr_has_break(expr)
        }
      }
      found
    }
    @ast.StmtKind::Assert(expr) | @ast.StmtKind::Evaluate(expr) =>
      expr_has_break(expr)
    @ast.StmtKind::Sequence(stmts) => {
      let mut found = false
      for sub_stmt in stmts {
        if !found {
          found = stmt_has_break(sub_stmt)
        }
      }
      found
    }
    @ast.StmtKind::Loop(_) => false
    _ => false
  }
}

///|
/// 判断表达式内部块是否包含跳出当前循环的语句。
fn expr_has_break(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::BlockExpr(block) => block_has_break(block)
    @ast.ExprKind::MatchExpr(match_expr) => {
      let mut found = false
      for arm in match_expr.arms {
        if !found {
          found = expr_has_break(arm.body)
        }
      }
      found
    }
    @ast.ExprKind::TryExpr(try_expr) => {
      let mut found = expr_has_break(try_expr.body)
      for arm in try_expr.catches {
        if !found {
          found = expr_has_break(arm.body)
        }
      }
      match try_expr.no_error_expr {
        Some(inner) => if !found {
          found = expr_has_break(inner)
        }
        None => ()
      }
      found
    }
    @ast.ExprKind::Propagate(prop) => expr_has_break(prop.expr)
    @ast.ExprKind::Constraint(constraint) => expr_has_break(constraint.expr)
    @ast.ExprKind::IfExpr(if_expr) => {
      let then_has = block_has_break(if_expr.then_block)
      match if_expr.else_block {
        Some(else_block) => then_has || block_has_break(else_block)
        None => then_has
      }
    }
    @ast.ExprKind::StringInterp(interp) => {
      let mut found = false
      for part in interp.parts {
        match part {
          @ast.StringPart::Text(_) => ()
          @ast.StringPart::Expr(inner) | @ast.StringPart::Callback(inner) =>
            if !found {
              found = expr_has_break(inner)
            }
        }
      }
      found
    }
    _ => false
  }
}

///|
/// 判断语句块是否包含返回、跳出、继续或报错控制转移，并作为清理块约束检查的输入。
fn block_has_control_transfer(block : @ast.Block) -> Bool {
  let mut found = false
  for stmt in block.stmts {
    if !found {
      found = stmt_has_control_transfer(stmt)
    }
  }
  match block.tail {
    Some(expr) => if !found {
      found = expr_has_control_transfer(expr)
    }
    None => ()
  }
  found
}

///|
/// 判断单条语句是否包含控制转移。
fn stmt_has_control_transfer(stmt : @ast.Stmt) -> Bool {
  match stmt.kind {
    @ast.StmtKind::Return(_) | @ast.StmtKind::Break |
    @ast.StmtKind::BreakValue(_) | @ast.StmtKind::Continue |
    @ast.StmtKind::ContinueValue(_) | @ast.StmtKind::Raise(_) => true
    @ast.StmtKind::If(if_stmt) => {
      let then_has = block_has_control_transfer(if_stmt.then_block)
      match if_stmt.else_block {
        Some(else_block) => then_has || block_has_control_transfer(else_block)
        None => then_has
      }
    }
    @ast.StmtKind::Loop(loop_stmt) => match loop_stmt.kind {
      @ast.LoopStmtKind::While(_, body) | @ast.LoopStmtKind::Forever(body) =>
        block_has_control_transfer(body)
      @ast.LoopStmtKind::ForIn(_, _, body) |
      @ast.LoopStmtKind::ForInPair(_, _, _, body) |
      @ast.LoopStmtKind::ForRange(_, _, _, _, body) =>
        block_has_control_transfer(body)
    }
    @ast.StmtKind::Match(match_stmt) => {
      let mut has = false
      for arm in match_stmt.arms {
        if !has {
          has = block_has_control_transfer(arm.body)
        }
      }
      has
    }
    @ast.StmtKind::TryCatch(try_stmt) => {
      let mut has = expr_has_control_transfer(try_stmt.body)
      for arm in try_stmt.catches {
        if !has {
          has = block_has_control_transfer(arm.body)
        }
      }
      match try_stmt.no_error_block {
        Some(block) => if !has {
          has = block_has_control_transfer(block)
        }
        None => ()
      }
      has
    }
    @ast.StmtKind::Cleanup(cleanup) => block_has_control_transfer(cleanup.body)
    @ast.StmtKind::Block(block) => block_has_control_transfer(block)
    @ast.StmtKind::ExprStmt(expr) => expr_has_control_transfer(expr)
    @ast.StmtKind::ErrorPropagate(expr) => expr_has_control_transfer(expr)
    @ast.StmtKind::Display(exprs) => {
      let mut has = false
      for expr in exprs {
        if !has {
          has = expr_has_control_transfer(expr)
        }
      }
      has
    }
    @ast.StmtKind::Assert(expr) | @ast.StmtKind::Evaluate(expr) =>
      expr_has_control_transfer(expr)
    @ast.StmtKind::Sequence(stmts) => {
      let mut has = false
      for sub_stmt in stmts {
        if !has {
          has = stmt_has_control_transfer(sub_stmt)
        }
      }
      has
    }
    _ => false
  }
}

///|
/// 判断表达式内部块是否包含控制转移。
fn expr_has_control_transfer(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::BlockExpr(block) => block_has_control_transfer(block)
    @ast.ExprKind::MatchExpr(match_expr) => {
      let mut has = false
      for arm in match_expr.arms {
        if !has {
          has = expr_has_control_transfer(arm.body)
        }
      }
      has
    }
    @ast.ExprKind::TryExpr(try_expr) => {
      let mut has = expr_has_control_transfer(try_expr.body)
      for arm in try_expr.catches {
        if !has {
          has = expr_has_control_transfer(arm.body)
        }
      }
      match try_expr.no_error_expr {
        Some(inner) => if !has {
          has = expr_has_control_transfer(inner)
        }
        None => ()
      }
      has
    }
    @ast.ExprKind::Propagate(prop) => expr_has_control_transfer(prop.expr)
    @ast.ExprKind::Constraint(constraint) => expr_has_control_transfer(constraint.expr)
    @ast.ExprKind::IfExpr(if_expr) => {
      let then_has = block_has_control_transfer(if_expr.then_block)
      match if_expr.else_block {
        Some(else_block) => then_has || block_has_control_transfer(else_block)
        None => then_has
      }
    }
    @ast.ExprKind::StringInterp(interp) => {
      let mut has = false
      for part in interp.parts {
        match part {
          @ast.StringPart::Text(_) => ()
          @ast.StringPart::Expr(inner) | @ast.StringPart::Callback(inner) =>
            if !has {
              has = expr_has_control_transfer(inner)
            }
        }
      }
      has
    }
    _ => false
  }
}
