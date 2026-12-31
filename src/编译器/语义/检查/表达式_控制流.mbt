// SunLot 语义层 · 职责：条件表达式、闭包、错误传播、尝试执行捕获与模式匹配控制。

///|
/// 检查匿名函数表达式：支持参数类型推断、显式返回类型与捕获外层名称。
fn Checker::check_closure(
  self : Checker,
  closure : @ast.ClosureExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if closure.is_async {
    raise SemanticError(
      meta_diagnostic(meta, SE_UNSUPPORTED, "当前版本尚未支持异步闭包"),
    )
  }
  let expected_ft : FuncType? = match expected {
    Some(exp) => match self.subst.apply(exp) {
      Func(ft) => Some(ft)
      _ => None
    }
    None => None
  }
  let capture_base_depth = self.scopes.depth()
  self.scopes.push()
  self.capture_frames.push({
    base_scope_depth: capture_base_depth,
    captures: [],
  })
  let param_types : Array[Type] = []
  for i in 0..<closure.params.length() {
    let p = closure.params[i]
    let pty = match p.type_expr {
      Some(type_expr) => self.resolve_type_expr(type_expr, true)
      None => match expected_ft {
        Some(ft) => if i < ft.params.length() {
          self.subst.apply(ft.params[i])
        } else {
          self.fresh_var()
        }
        None => self.fresh_var()
      }
    }
    param_types.push(pty)
    let symbol = make_symbol(
      self.current_pkg,
      p.name,
      p.name,
      LocalVariable(p.is_mut),
      @ast.Visibility::Public,
      p.meta,
      Some(pty),
    )
    if !self.scopes.define(symbol) {
      raise SemanticError(
        meta_diagnostic(
          p.meta, SE_DUPLICATE_DEFINITION,
          "匿名函数参数“" + p.name + "”重复定义",
        ),
      )
    }
  }
  let declared_ret : Type? = match closure.return_type {
    Some(type_expr) => Some(self.resolve_type_expr(type_expr, false))
    None => match expected_ft {
      Some(ft) => Some(self.subst.apply(ft.ret))
      None => None
    }
  }
  let ret_ty = match declared_ret {
    Some(ty) => ty
    None => self.fresh_var()
  }
  let saved_ret = self.current_return
  let saved_allowed = self.current_return_allowed
  let saved_name = self.current_function_name
  let saved_function_symbol = self.current_function_symbol
  let saved_loop = self.loop_depth
  self.current_return = ret_ty
  self.current_return_allowed = []
  self.current_function_name = "匿名函数"
  // 匿名函数沿用外层函数的符号键，泛型参数约束仍按外层函数登记查询。
  self.loop_depth = 0
  let body_expected : Type? = match declared_ret {
    Some(_) => Some(ret_ty)
    None => None
  }
  let body_info = self.check_block(closure.body, body_expected)
  let frame = match self.capture_frames.pop() {
    Some(found) => found
    None => abort("内部错误：闭包捕获栈帧缺失")
  }
  let resolved_captures : Array[ClosureCapture] = []
  for capture in frame.captures {
    resolved_captures.push({
      source_symbol_key: capture.source_symbol_key,
      name: capture.name,
      display_name: capture.display_name,
      ty: self.subst.apply(capture.ty),
      mode: capture.mode,
      source: capture.source,
    })
  }
  self.record_closure_metadata({ captures: resolved_captures })
  self.current_return = saved_ret
  self.current_return_allowed = saved_allowed
  self.current_function_name = saved_name
  self.current_function_symbol = saved_function_symbol
  self.loop_depth = saved_loop
  self.scopes.pop()
  let body_ty = self.subst.apply(body_info.ty)
  match body_ty {
    Bottom => ()
    _ => if !self.subst.unify(body_ty, self.subst.apply(ret_ty)) {
      raise SemanticError(
        type_mismatch_diag(
          closure.body.meta, self.subst.apply(ret_ty), body_ty, "匿名函数返回值",
        ),
      )
    }
  }
  let declared_errors = self.resolve_effect_spec(closure.effect, closure.meta)
  let raise_polymorphic = match closure.effect {
    Some(@ast.EffectSpec::RaisePolymorphic) => true
    _ => false
  }
  let has_effect = match closure.effect {
    Some(_) => true
    None => false
  }
  let inferred_errors : Array[Type] = []
  for effect in body_info.effects {
    let actual = self.subst.apply(effect.ty)
    if raise_polymorphic {
      let mut exists = false
      for existing in inferred_errors {
        if type_equal(existing, actual) {
          exists = true
        }
      }
      if !exists {
        inferred_errors.push(actual)
      }
    } else if has_effect {
      let mut accepted = false
      for declared in declared_errors {
        if error_accepts(self.subst.apply(declared), actual) {
          accepted = true
        }
      }
      if !accepted {
        raise SemanticError(
          meta_diagnostic(
            effect.pos, SE_ERROR_EFFECT,
            "匿名函数未声明错误类型“" + type_text(actual) + "”",
          ),
        )
      }
    } else {
      let mut exists = false
      for existing in inferred_errors {
        if type_equal(existing, actual) {
          exists = true
        }
      }
      if !exists {
        inferred_errors.push(actual)
      }
    }
  }
  let errors = if has_effect { declared_errors } else { inferred_errors }
  let func_type = FuncType::{
    params: param_types,
    ret: self.subst.apply(ret_ty),
    errors: errors,
  }
  { ty: Func(func_type), effects: [] }
}

///|
/// 检查错误传播表达式：传播错误效应，出错时终止当前路径。
fn Checker::check_propagate(
  self : Checker,
  propagate : @ast.PropagateExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let inner = self.check_expr(propagate.expr, None)
  match propagate.mode {
    @ast.PropagateMode::Propagate => {
      self.record_error_flow_resolution(
        self.make_error_flow_resolution(
          inner.effects, ErrorPropagateToCaller,
        ),
      )
      inner
    }
    @ast.PropagateMode::Panic => {
      self.record_error_flow_resolution(
        self.make_error_flow_resolution(
          inner.effects, ErrorConvertToPanic,
        ),
      )
      { ty: inner.ty, effects: [] }
    }
  }
}

///|
/// 检查类型约束表达式。
fn Checker::check_constraint(
  self : Checker,
  constraint : @ast.ConstraintExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  // 表达式级类型约束允许推断占位（`([] : FixedArray[_])`）。
  let ann_ty = self.resolve_type_expr(constraint.type_expr, true)
  let info = self.check_expr(constraint.expr, Some(ann_ty))
  { ty: self.subst.apply(ann_ty), effects: info.effects }
}

///|
/// 检查条件表达式（表达式位置的如果分支）。
fn Checker::check_if_expr(
  self : Checker,
  if_expr : @ast.IfExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  self.scopes.push()
  let cond_effects = self.check_condition(if_expr.condition)
  match if_expr.else_block {
    None => {
      let then_info = self.check_block(if_expr.then_block, Some(Unit))
      self.scopes.pop()
      self.ensure_unit_result(
        then_info, if_expr.then_block.meta, "条件表达式的如果分支",
      )
      match expected {
        Some(exp) => {
          let target = self.subst.apply(exp)
          if !type_equal(target, Unit) {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_TYPE_MISMATCH,
                "缺少否则分支的条件表达式必须产生空类型，实际期望类型为“" +
                type_text(target) + "”",
              ),
            )
          }
        }
        None => ()
      }
      {
        ty: Unit,
        effects: merge_effects(cond_effects, then_info.effects),
      }
    }
    Some(else_block) => match expected {
      Some(exp) => {
        let then_info = self.check_block(if_expr.then_block, Some(exp))
        self.scopes.pop()
        let else_info = self.check_block(else_block, Some(exp))
        let then_ty = self.subst.apply(then_info.ty)
        let else_ty = self.subst.apply(else_info.ty)
        let expected_ty = self.subst.apply(exp)
        self.enforce_branch_result(then_info, expected_ty, if_expr.then_block.meta)
        self.enforce_branch_result(else_info, expected_ty, else_block.meta)
        let result_ty = if type_equal(then_ty, Bottom) &&
          type_equal(else_ty, Bottom) {
          Type::Bottom
        } else {
          expected_ty
        }
        {
          ty: result_ty,
          effects: merge_effects(
            cond_effects, merge_effects(then_info.effects, else_info.effects),
          ),
        }
      }
      None => {
        let then_info = self.check_block(if_expr.then_block, None)
        self.scopes.pop()
        let then_ty = self.subst.apply(then_info.ty)
        let else_expected : Type? = if type_equal(then_ty, Bottom) {
          None
        } else {
          Some(then_ty)
        }
        let else_info = self.check_block(else_block, else_expected)
        let else_ty = self.subst.apply(else_info.ty)
        let result_ty = match (then_ty, else_ty) {
          (Bottom, Bottom) => Type::Bottom
          (Bottom, other) => other
          (other, Bottom) => other
          (left, right) => if self.subst.unify(left, right) {
            self.subst.apply(left)
          } else {
            raise SemanticError(
              type_mismatch_diag(else_block.meta, left, right, "条件表达式分支"),
            )
          }
        }
        {
          ty: result_ty,
          effects: merge_effects(
            cond_effects, merge_effects(then_info.effects, else_info.effects),
          ),
        }
      }
    }
  }
}

///|
/// 校验条件表达式分支结果与期望类型一致。
fn Checker::enforce_branch_result(
  self : Checker,
  info : ExprInfo,
  expected : Type,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  let actual = self.subst.apply(info.ty)
  let target = self.subst.apply(expected)
  match actual {
    Bottom => ()
    _ => if !self.subst.unify(actual, target) {
      raise SemanticError(type_mismatch_diag(meta, target, actual, ""))
    }
  }
}

///|
/// 检查错误捕获表达式。
fn Checker::check_try_expr(
  self : Checker,
  try_expr : @ast.TryExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  // 带无错误分支时，try 主体给出交给该分支的成功值，独立于整体返回类型；
  // 无无错误分支时，主体结果即整体结果，沿用外层期望以支持匿名记录等上下文推断。
  let body_expected : Type? = match try_expr.no_error_expr {
    Some(_) => None
    None => expected
  }
  let body_info = self.check_expr(try_expr.body, body_expected)
  let body_errors = body_info.effects
  if body_errors.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        try_expr.body.meta, SE_ERROR_EFFECT,
        "尝试执行的主体没有可捕获的错误",
      ),
    )
  }
  if body_errors.length() > 1 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_UNSUPPORTED,
        "当前版本尚未支持捕获多种错误类型",
      ),
    )
  }
  if try_expr.catches.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ERROR_EFFECT,
        "尝试执行必须至少包含一个错误捕获分支",
      ),
    )
  }
  let error_ty = self.subst.apply(body_errors[0].ty)
  let no_error_info : ExprInfo? = match try_expr.no_error_expr {
    Some(expr) => {
      self.scopes.push()
      match try_expr.no_error_name {
        Some(name) => {
          let symbol = self.make_pattern_symbol(
            name, self.subst.apply(body_info.ty), expr.meta,
          )
          if !self.scopes.define(symbol) {
            raise SemanticError(
              meta_diagnostic(
                expr.meta, SE_DUPLICATE_DEFINITION,
                "无错误绑定名称“" + name + "”重复定义",
              ),
            )
          }
        }
        None => ()
      }
      let info = self.check_expr(expr, expected)
      self.scopes.pop()
      Some(info)
    }
    None => None
  }
  let base_ty : Type = match expected {
    Some(exp) => self.subst.apply(exp)
    None => match no_error_info {
      Some(info) => self.subst.apply(info.ty)
      None => self.subst.apply(body_info.ty)
    }
  }
  let mut effects : Array[ErrorEffect] = []
  match no_error_info {
    Some(info) => effects = merge_effects(effects, info.effects)
    None => ()
  }
  let patterns : Array[@ast.Pattern] = []
  let arm_resolutions : Array[MatchArmResolution] = []
  for arm in try_expr.catches {
    let saved_collector = self.pattern_case_collector
    self.pattern_case_collector = Some([])
    let bindings = self.check_pattern(arm.pattern, error_ty)
    let arm_cases = match self.pattern_case_collector {
      Some(cases) => cases
      None => []
    }
    self.pattern_case_collector = saved_collector
    arm_resolutions.push({
      arm_index: arm_resolutions.length(),
      cases: arm_cases,
    })
    self.scopes.push()
    self.define_pattern_bindings(bindings)
    let arm_expected : Type? = if type_equal(base_ty, Bottom) {
      None
    } else {
      Some(base_ty)
    }
    let arm_info = self.check_expr(arm.body, arm_expected)
    self.scopes.pop()
    effects = merge_effects(effects, arm_info.effects)
    patterns.push(arm.pattern)
  }
  let exhaustive = match self.missing_coverage(error_ty, patterns) {
    None => true
    Some(_) => false
  }
  if !exhaustive {
    effects = merge_effects(effects, body_info.effects)
  }
  let uncaught = if exhaustive {
    []
  } else {
    effect_types(self, body_info.effects)
  }
  self.record_try_catch_resolution({
    captured_error_type: self.subst.apply(error_ty),
    uncaught_error_types: uncaught,
    exhaustive: exhaustive,
    arms: arm_resolutions,
  })
  { ty: base_ty, effects: effects }
}

///|
/// 检查尝试执行语句：捕获分支、无错误分支与未捕获错误传播。
fn Checker::check_try_catch_stmt(
  self : Checker,
  try_stmt : @ast.TryCatchStmt,
) -> ExprInfo raise SemanticError {
  let body_info = self.check_expr(try_stmt.body, None)
  let body_ty = self.subst.apply(body_info.ty)
  let body_errors = body_info.effects
  if body_errors.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        try_stmt.body.meta, SE_ERROR_EFFECT,
        "尝试执行的主体没有可捕获的错误",
      ),
    )
  }
  if body_errors.length() > 1 {
    raise SemanticError(
      meta_diagnostic(
        try_stmt.meta, SE_UNSUPPORTED,
        "当前版本尚未支持捕获多种错误类型",
      ),
    )
  }
  if try_stmt.catches.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        try_stmt.meta, SE_ERROR_EFFECT,
        "尝试执行必须至少包含一个错误捕获分支",
      ),
    )
  }
  let error_ty = self.subst.apply(body_errors[0].ty)
  let mut effects : Array[ErrorEffect] = []
  let patterns : Array[@ast.Pattern] = []
  let arm_resolutions : Array[MatchArmResolution] = []
  let mut all_bottom = match body_ty {
    Bottom => true
    _ => false
  }
  for arm in try_stmt.catches {
    let saved_collector = self.pattern_case_collector
    self.pattern_case_collector = Some([])
    let bindings = self.check_pattern(arm.pattern, error_ty)
    let arm_cases = match self.pattern_case_collector {
      Some(cases) => cases
      None => []
    }
    self.pattern_case_collector = saved_collector
    arm_resolutions.push({
      arm_index: arm_resolutions.length(),
      cases: arm_cases,
    })
    self.scopes.push()
    self.define_pattern_bindings(bindings)
    let arm_info = self.check_block(arm.body, Some(Unit))
    self.ensure_unit_result(arm_info, arm.body.meta, "错误捕获分支")
    self.scopes.pop()
    effects = merge_effects(effects, arm_info.effects)
    match self.subst.apply(arm_info.ty) {
      Bottom => ()
      _ => all_bottom = false
    }
    patterns.push(arm.pattern)
  }
  let exhaustive = if try_stmt.catches.length() == 0 {
    false
  } else {
    match self.missing_coverage(error_ty, patterns) {
      None => true
      Some(_) => false
    }
  }
  if !exhaustive {
    effects = merge_effects(effects, body_info.effects)
  }
  match try_stmt.no_error_block {
    Some(block) => {
      self.scopes.push()
      match try_stmt.no_error_name {
        Some(name) => if name.length() > 0 {
          let symbol = make_symbol(
            self.current_pkg,
            name,
            name,
            LocalVariable(false),
            @ast.Visibility::Public,
            try_stmt.meta,
            Some(body_ty),
          )
          if !self.scopes.define(symbol) {
            raise SemanticError(
              meta_diagnostic(
                try_stmt.meta, SE_PATTERN_BINDING,
                "无错误分支的绑定名“" + name + "”重复",
              ),
            )
          }
        }
        None => ()
      }
      let no_error_info = self.check_block(block, Some(Unit))
      self.ensure_unit_result(no_error_info, block.meta, "无错误分支")
      self.scopes.pop()
      effects = merge_effects(effects, no_error_info.effects)
      match self.subst.apply(no_error_info.ty) {
        Bottom => ()
        _ => all_bottom = false
      }
    }
    None => all_bottom = false
  }
  let uncaught = if exhaustive {
    []
  } else {
    effect_types(self, body_info.effects)
  }
  self.record_try_catch_resolution({
    captured_error_type: self.subst.apply(error_ty),
    uncaught_error_types: uncaught,
    exhaustive: exhaustive,
    arms: arm_resolutions,
  })
  {
    ty: if all_bottom && exhaustive { Bottom } else { Unit },
    effects: effects,
  }
}
