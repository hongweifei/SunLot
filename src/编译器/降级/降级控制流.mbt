///|
/// 降级控制流：条件、匹配、闭包表达式、错误标志与块/语句执行。

fn LowerCtx::lower_if_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  ifexpr : @sem.IfExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let cond_env = env.copy()
  let (cond, cond_ty) = self.lower_expr(
    b, cond_env, ifexpr.condition, Some(@ir.TBool),
  )
  let cond_val = lower_coerce(self, b, cond, cond_ty, @ir.TBool, meta)
  let mut result_ty = match expected {
    Some(t) => t
    None => match ifexpr.then_block.tail {
      Some(e) => match self.infer_expr_type(env, e) {
        Some(t) => t
        None => @ir.TUnit
      }
      None => @ir.TUnit
    }
  }
  if ty_equal(result_ty, @ir.TUnit) && ifexpr.else_block is Some(eb) {
    if eb.tail is Some(e) {
      match self.infer_expr_type(env, e) {
        Some(t) => if !ty_equal(t, @ir.TUnit) { result_ty = t }
        None => ()
      }
    }
  }
  let then_block = b.add_block(b.fresh_label("如果真"))
  let else_block = b.add_block(b.fresh_label("如果假"))
  let merge_block = b.add_block(b.fresh_label("如果合"))
  if ty_equal(result_ty, @ir.TUnit) {
    b.emit(instr_cond_jump(cond_val, then_block, [], else_block, []))
    b.set_block(then_block)
    let _ = self.lower_block_value(
      b, cond_env, ifexpr.then_block, None,
      self.active_loops, self.active_cleanup_depth,
    )
    if !b.current_terminated() { b.emit(instr_jump(merge_block, [])) }
    b.set_block(else_block)
    match ifexpr.else_block {
      Some(eb) => {
        let _ = self.lower_block_value(
          b, env, eb, None, self.active_loops, self.active_cleanup_depth,
        )
      }
      None => ()
    }
    if !b.current_terminated() { b.emit(instr_jump(merge_block, [])) }
    b.set_block(merge_block)
    return (-1, @ir.TUnit)
  }
  let slot = b.add_slot(self.fresh("条件值"), result_ty, true, false)
  let init = lower_default_value(self, b, result_ty, meta)
  b.emit(instr_slot_write(slot, init))
  b.emit(instr_cond_jump(cond_val, then_block, [], else_block, []))
  b.set_block(then_block)
  let (tv, tt) = self.lower_block_value(
    b, cond_env, ifexpr.then_block, Some(result_ty),
    self.active_loops, self.active_cleanup_depth,
  )
  if !b.current_terminated() {
    let coerced = lower_coerce(self, b, tv, tt, result_ty, meta)
    b.emit(instr_slot_write(slot, coerced))
    b.emit(instr_jump(merge_block, []))
  }
  b.set_block(else_block)
  match ifexpr.else_block {
    Some(eb) => {
      let (ev, et) = self.lower_block_value(
        b, env, eb, Some(result_ty),
        self.active_loops, self.active_cleanup_depth,
      )
      if !b.current_terminated() {
        let coerced = lower_coerce(self, b, ev, et, result_ty, meta)
        b.emit(instr_slot_write(slot, coerced))
      }
    }
    None => {
      let def = lower_default_value(self, b, result_ty, meta)
      b.emit(instr_slot_write(slot, def))
    }
  }
  if !b.current_terminated() { b.emit(instr_jump(merge_block, [])) }
  b.set_block(merge_block)
  let out = b.new_value(result_ty)
  b.emit(instr_slot_read(out, slot))
  (out, result_ty)
}

fn LowerCtx::lower_match_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  match_expr : @sem.MatchExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let (scrut, scrut_ty) = self.lower_expr(b, env, match_expr.scrutinee, None)
  let result_ty = match expected {
    Some(t) => t
    None => if match_expr.arms.length() > 0 {
      match self.infer_expr_type(env, match_expr.arms[0].body) {
        Some(t) => t
        None => @ir.TUnit
      }
    } else {
      @ir.TUnit
    }
  }
  if ty_equal(result_ty, @ir.TUnit) {
    let merge = b.add_block(b.fresh_label("匹配合"))
    for arm in match_expr.arms {
      let (cond, binds) = self.lower_pattern_test(b, scrut, scrut_ty, arm.pattern, meta)
      let arm_block = b.add_block(b.fresh_label("匹配臂"))
      let next_block = b.add_block(b.fresh_label("匹配下"))
      b.emit(instr_cond_jump(cond, arm_block, [], next_block, []))
      b.set_block(arm_block)
      let arm_env = env.copy()
      self.bind_pattern_values(b, arm_env, binds)
      match arm.guard_expr {
        Some(predicate) => {
          let (gv, gt) = self.lower_expr(b, arm_env, predicate, Some(@ir.TBool))
          let gc = lower_coerce(self, b, gv, gt, @ir.TBool, meta)
          let body_ok = b.add_block(b.fresh_label("守卫真"))
          b.emit(instr_cond_jump(gc, body_ok, [], next_block, []))
          b.set_block(body_ok)
        }
        None => ()
      }
      let _ = self.lower_expr(b, arm_env, arm.body, Some(@ir.TUnit))
      if !b.current_terminated() {
        b.emit(instr_jump(merge, []))
      }
      b.set_block(next_block)
    }
    if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
    b.set_block(merge)
    return (-1, @ir.TUnit)
  }
  let slot = b.add_slot(self.fresh("匹配值"), result_ty, true, false)
  let init = lower_default_value(self, b, result_ty, meta)
  b.emit(instr_slot_write(slot, init))
  let merge = b.add_block(b.fresh_label("匹配合"))
  for arm in match_expr.arms {
    let (cond, binds) = self.lower_pattern_test(b, scrut, scrut_ty, arm.pattern, meta)
    let arm_block = b.add_block(b.fresh_label("匹配臂"))
    let next_block = b.add_block(b.fresh_label("匹配下"))
    b.emit(instr_cond_jump(cond, arm_block, [], next_block, []))
    b.set_block(arm_block)
    let arm_env = env.copy()
    self.bind_pattern_values(b, arm_env, binds)
    match arm.guard_expr {
      Some(predicate) => {
        let (gv, gt) = self.lower_expr(b, arm_env, predicate, Some(@ir.TBool))
        let gc = lower_coerce(self, b, gv, gt, @ir.TBool, meta)
        let body_ok = b.add_block(b.fresh_label("守卫真"))
        b.emit(instr_cond_jump(gc, body_ok, [], next_block, []))
        b.set_block(body_ok)
      }
      None => ()
    }
    let (v, vt) = self.lower_expr(b, arm_env, arm.body, Some(result_ty))
    if !b.current_terminated() {
      let coerced = lower_coerce(self, b, v, vt, result_ty, meta)
      b.emit(instr_slot_write(slot, coerced))
      b.emit(instr_jump(merge, []))
    }
    b.set_block(next_block)
  }
  if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
  b.set_block(merge)
  let out = b.new_value(result_ty)
  b.emit(instr_slot_read(out, slot))
  (out, result_ty)
}

fn LowerCtx::lower_closure_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  cl : @sem.ClosureExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let name = self.fresh("闭包")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  let ps : Array[Ty] = []
  let _env_slot = cb.add_param("环境", @ir.TRawPtr)
  let cenv : Array[LowerVar] = []
  for p in cl.params {
    let ty = match p.type_expr {
      Some(te) => self.resolve_type(te)
      None => @ir.TRawPtr
    }
    ps.push(ty)
    let slot = cb.add_param(p.name, ty)
    cenv.push({ name: p.name, slot, ty, mutable: p.is_mut })
  }
  let ret = match cl.return_type {
    Some(te) => self.resolve_type(te)
    None => @ir.TUnit
  }
  cb.set_return_type(ret)
  let _ = self.lower_block_value(cb, cenv, cl.body, Some(ret), [], 0)
  if !cb.current_terminated() {
    if ty_equal(ret, @ir.TUnit) {
      cb.emit(instr_return_unit())
    } else {
      let def = lower_default_value(self, cb, ret, meta)
      cb.emit(instr_return(def))
    }
  }
  let idx = self.module.add_function(cb.finish())
  let all_params : Array[Ty] = [@ir.TRawPtr]
  for param_ty in ps {
    all_params.push(param_ty)
  }
  self.funcs[name] = {
    name,
    index: idx,
    params: all_params,
    ret,
    fallible: false,
    errors: [],
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: [],
  }
  let zero = lower_default_value(self, b, @ir.TRawPtr, meta)
  let fty = @ir.TFunc(ps, ret, [])
  let result = b.new_value(fty)
  b.emit(instr_closure_new(result, idx, zero))
  (result, fty)
}

///|
/// 读取错误结果是否处于错误状态；结果以布尔值给出，供模式条件使用。
fn LowerCtx::lower_error_flag(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let _ = meta
  let slot = b.add_slot(self.fresh("错误标志"), @ir.TBool, true, false)
  let ok_block = b.add_block(b.fresh_label("结果正常"))
  let err_block = b.add_block(b.fresh_label("结果错误"))
  let merge = b.add_block(b.fresh_label("标志合"))
  b.emit(instr_branch_error(value, ok_block, err_block))
  b.set_block(err_block)
  let yes = self.bool_const(b, true)
  b.emit(instr_slot_write(slot, yes))
  b.emit(instr_jump(merge, []))
  b.set_block(ok_block)
  let no = self.bool_const(b, false)
  b.emit(instr_slot_write(slot, no))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out, slot))
  out
}

fn LowerCtx::lower_block_value(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  block : @sem.Block,
  expected : Ty?,
  loops : Array[LowerLoop],
  cleanup_depth : Int,
) -> (@ir.ValueId, Ty) {
  let saved_active_loops = self.active_loops
  let saved_active_depth = self.active_cleanup_depth
  self.active_loops = loops
  self.active_cleanup_depth = cleanup_depth
  let block_env = env.copy()
  self.lower_stmts_inner(b, block_env, block.stmts, loops, cleanup_depth)
  if b.current_terminated() {
    let ty = match expected {
      Some(t) => t
      None => @ir.TUnit
    }
    self.active_loops = saved_active_loops
    self.active_cleanup_depth = saved_active_depth
    return (-1, ty)
  }
  let outcome = match block.tail {
    Some(tail) => self.lower_expr(b, block_env, tail, expected)
    None => match expected {
      Some(@ir.TUnit) | None => (-1, @ir.TUnit)
      Some(ty) => (lower_default_value(self, b, ty, block.meta), ty)
    }
  }
  self.active_loops = saved_active_loops
  self.active_cleanup_depth = saved_active_depth
  outcome
}

fn LowerCtx::lower_stmts(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  stmts : Array[@sem.Stmt],
) -> Unit {
  self.lower_stmts_inner(b, env.copy(), stmts, [], 0)
}

fn LowerCtx::lower_cleanup_function(
  self : LowerCtx,
  block : @sem.Block,
  meta : @sem.NodeMeta,
) -> @ir.FunctionId {
  let name = self.fresh("清理动作")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(@ir.TUnit)
  let cenv : Array[LowerVar] = []
  self.lower_stmts_inner(cb, cenv, block.stmts, [], 0)
  if !cb.current_terminated() {
    cb.emit(instr_return_unit())
  }
  self.module.add_function(cb.finish())
}
