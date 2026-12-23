///|
/// 模式匹配与穷尽入口：穷尽性校验、match 表达式与语句检查。

///|
/// 校验模式匹配穷尽性。
fn Checker::ensure_exhaustive(
  self : Checker,
  ty : Type,
  patterns : Array[@ast.Pattern],
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  match self.missing_coverage(ty, patterns) {
    None => ()
    Some(missing) => {
      let mut detail = ""
      let mut first = true
      for item in missing {
        if !first {
          detail = detail + "；"
        }
        detail = detail + item
        first = false
      }
      raise SemanticError(
        meta_diagnostic(
          meta, SE_NON_EXHAUSTIVE,
          "模式匹配不穷尽：" + detail,
        ),
      )
    }
  }
}


///|
/// 检查模式匹配表达式。
fn Checker::check_match_expr(
  self : Checker,
  match_expr : @ast.MatchExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let scrutinee_info = self.check_expr(match_expr.scrutinee, None)
  let scrutinee_ty = self.subst.apply(scrutinee_info.ty)
  if match_expr.arms.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_NON_EXHAUSTIVE,
        "模式匹配至少需要一个分支",
      ),
    )
  }
  let mut effects = scrutinee_info.effects
  let patterns : Array[@ast.Pattern] = []
  let arm_resolutions : Array[MatchArmResolution] = []
  let mut arm_index = 0
  let mut unified_ty : Type? = None
  let mut all_bottom = true
  for arm in match_expr.arms {
    let saved_collector = self.pattern_case_collector
    self.pattern_case_collector = Some([])
    let bindings = self.check_pattern(arm.pattern, scrutinee_ty)
    let arm_cases = match self.pattern_case_collector {
      Some(collector) => collector
      None => []
    }
    self.pattern_case_collector = saved_collector
    arm_resolutions.push({ arm_index: arm_index, cases: arm_cases })
    arm_index = arm_index + 1
    self.scopes.push()
    self.define_pattern_bindings(bindings)
    let mut guard_effects : Array[ErrorEffect] = []
    match arm.guard_expr {
      Some(predicate) => {
        let guard_info = self.check_expr(predicate, Some(Bool))
        guard_effects = guard_info.effects
      }
      None => ()
    }
    let body_expected : Type? = match expected {
      Some(exp) => Some(exp)
      None => unified_ty
    }
    let body_info = self.check_expr(arm.body, body_expected)
    self.scopes.pop()
    effects = merge_effects(
      effects, merge_effects(guard_effects, body_info.effects),
    )
    let body_ty = self.subst.apply(body_info.ty)
    match body_ty {
      Bottom => ()
      _ => {
        all_bottom = false
        match unified_ty {
          None => unified_ty = Some(body_ty)
          Some(previous) => {
            let previous_ty = self.subst.apply(previous)
            if !self.subst.unify(previous_ty, body_ty) {
              raise SemanticError(
                type_mismatch_diag(
                  arm.body.meta, previous_ty, body_ty, "模式分支结果",
                ),
              )
            }
            unified_ty = Some(self.subst.apply(previous_ty))
          }
        }
      }
    }
    if arm.guard_expr is None {
      patterns.push(arm.pattern)
    }
  }
  self.ensure_exhaustive(scrutinee_ty, patterns, meta)
  self.record_pattern_match_resolution({
    scrutinee_type: self.subst.apply(scrutinee_ty),
    arms: arm_resolutions,
  })
  let result_ty = match expected {
    Some(exp) => if all_bottom {
      Type::Bottom
    } else {
      self.subst.apply(exp)
    }
    None => if all_bottom {
      Bottom
    } else {
      match unified_ty {
        Some(ty) => self.subst.apply(ty)
        None => Type::Bottom
      }
    }
  }
  { ty: result_ty, effects: effects }
}

///|
/// 检查模式匹配语句。
fn Checker::check_match_stmt(
  self : Checker,
  match_stmt : @ast.MatchStmt,
) -> ExprInfo raise SemanticError {
  let scrutinee_info = self.check_expr(match_stmt.scrutinee, None)
  let scrutinee_ty = self.subst.apply(scrutinee_info.ty)
  if match_stmt.arms.length() == 0 {
    raise SemanticError(
      meta_diagnostic(
        match_stmt.meta, SE_NON_EXHAUSTIVE,
        "模式匹配至少需要一个分支",
      ),
    )
  }
  let mut effects = scrutinee_info.effects
  let patterns : Array[@ast.Pattern] = []
  let arm_resolutions : Array[MatchArmResolution] = []
  let mut arm_index = 0
  let mut all_bottom = true
  for arm in match_stmt.arms {
    let saved_collector = self.pattern_case_collector
    self.pattern_case_collector = Some([])
    let bindings = self.check_pattern(arm.pattern, scrutinee_ty)
    let arm_cases = match self.pattern_case_collector {
      Some(collector) => collector
      None => []
    }
    self.pattern_case_collector = saved_collector
    arm_resolutions.push({ arm_index: arm_index, cases: arm_cases })
    arm_index = arm_index + 1
    self.scopes.push()
    self.define_pattern_bindings(bindings)
    let mut guard_effects : Array[ErrorEffect] = []
    match arm.guard_expr {
      Some(predicate) => {
        let guard_info = self.check_expr(predicate, Some(Bool))
        guard_effects = guard_info.effects
      }
      None => ()
    }
    let body_info = self.check_block(arm.body, Some(Unit))
    self.ensure_unit_result(body_info, arm.body.meta, "模式分支")
    self.scopes.pop()
    effects = merge_effects(
      effects, merge_effects(guard_effects, body_info.effects),
    )
    match self.subst.apply(body_info.ty) {
      Bottom => ()
      _ => all_bottom = false
    }
    if arm.guard_expr is None {
      patterns.push(arm.pattern)
    }
  }
  self.ensure_exhaustive(scrutinee_ty, patterns, match_stmt.meta)
  self.record_pattern_match_resolution({
    scrutinee_type: self.subst.apply(scrutinee_ty),
    arms: arm_resolutions,
  })
  {
    ty: if all_bottom { Bottom } else { Unit },
    effects: effects,
  }
}
