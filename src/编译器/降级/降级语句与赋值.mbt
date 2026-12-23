fn LowerCtx::emit_error_escape(
  self : LowerCtx,
  b : FuncBuilder,
  err_val : Int,
  meta : @sem.NodeMeta,
) -> Unit {
  if self.current_fallible {
    let dummy = self.int_const(b, ty_i32(), 0L)
    let res_ty = @ir.TErrorResult(self.current_ret, self.current_errors)
    let res = b.new_value(res_ty)
    b.emit(instr_new_error_result(res, dummy, err_val))
    b.emit(instr_return_error(res))
  } else {
    let msg = self.runtime_call(b, "运行库_错误转文本", [err_val], @ir.TText, meta)
    let _ = self.runtime_call(b, "运行库_中止", [msg], @ir.TUnit, meta)
    b.emit(instr_unreachable())
  }
}

fn LowerCtx::implicit_unwrap_error(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  ok_ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  if self.error_captures.length() == 0 {
    self.report(meta, "可失败表达式不在尝试执行主体内，无法展开。")
    return lower_default_value(self, b, ok_ty, meta)
  }
  let capture = self.error_captures[self.error_captures.length() - 1]
  let ok_block = b.add_block(b.fresh_label("尝试取值"))
  let err_block = b.add_block(b.fresh_label("尝试转错"))
  b.emit(instr_branch_error(value, ok_block, err_block))
  b.set_block(err_block)
  let err_val = b.new_value(@ir.TError(None))
  b.emit(instr_get_error(err_val, value))
  b.emit(instr_slot_write(capture.error_slot, err_val))
  b.emit(instr_jump(capture.error_block, []))
  b.set_block(ok_block)
  let ok_val = b.new_value(ok_ty)
  b.emit(instr_unwrap_normal(ok_val, value))
  ok_val
}

fn LowerCtx::lower_try_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  meta : @sem.NodeMeta,
  loops : Array[LowerLoop],
  cleanup_depth : Int,
) -> (Int, Ty) {
  match expr.kind {
    @sem.ExprKind::BlockExpr(block) => {
      let ok_ty = match self.infer_expr_type(env, expr) {
        Some(ty) => ty
        None => @ir.TUnit
      }
      let error_slot = b.add_slot(self.fresh("尝试错误"), @ir.TError(None), true, false)
      let zero_error = lower_default_value(self, b, @ir.TError(None), meta)
      b.emit(instr_slot_write(error_slot, zero_error))
      let error_block = b.add_block(b.fresh_label("尝试错误"))
      let merge = b.add_block(b.fresh_label("尝试合"))
      self.error_captures.push({ error_slot, error_block })
      let (body_val, body_ty) = self.lower_block_value(b, env, block, Some(ok_ty), loops, cleanup_depth)
      ignore(self.error_captures.pop())
      let result_slot = b.add_slot(
        self.fresh("尝试结果"),
        @ir.TErrorResult(ok_ty, []),
        true,
        false,
      )
      if !b.current_terminated() {
        let err_val = b.new_value(@ir.TError(None))
        b.emit(instr_slot_read(err_val, error_slot))
        let ok_val = if body_val < 0 {
          let dummy = b.new_value(ty_i32())
          b.emit(instr_const_int(dummy, 0L))
          dummy
        } else {
          lower_coerce(self, b, body_val, body_ty, ok_ty, meta)
        }
        let res = b.new_value(@ir.TErrorResult(ok_ty, []))
        b.emit(instr_new_error_result(res, ok_val, err_val))
        b.emit(instr_slot_write(result_slot, res))
        b.emit(instr_jump(merge, []))
      }
      b.set_block(error_block)
      let err_val = b.new_value(@ir.TError(None))
      b.emit(instr_slot_read(err_val, error_slot))
      let def = lower_default_value(self, b, ok_ty, meta)
      let ok_val = if def < 0 {
        let dummy = b.new_value(ty_i32())
        b.emit(instr_const_int(dummy, 0L))
        dummy
      } else {
        def
      }
      let res = b.new_value(@ir.TErrorResult(ok_ty, []))
      b.emit(instr_new_error_result(res, ok_val, err_val))
      b.emit(instr_slot_write(result_slot, res))
      b.emit(instr_jump(merge, []))
      b.set_block(merge)
      let result = b.new_value(@ir.TErrorResult(ok_ty, []))
      b.emit(instr_slot_read(result, result_slot))
      (result, @ir.TErrorResult(ok_ty, []))
    }
    _ => self.lower_expr(b, env, expr, None)
  }
}

fn LowerCtx::find_lower_loop(
  self : LowerCtx,
  loops : Array[LowerLoop],
  label : String?,
) -> LowerLoop? {
  let _ = self
  let mut index = loops.length() - 1
  while index >= 0 {
    let matched = match label {
      Some(name) => match loops[index].label {
        Some(found) => found == name
        None => false
      }
      None => true
    }
    if matched {
      return Some(loops[index])
    }
    index = index - 1
  }
  None
}

fn LowerCtx::find_fold_context_for(
  self : LowerCtx,
  label : String?,
) -> FoldContext? {
  let mut index = self.fold_contexts.length() - 1
  while index >= 0 {
    let matched = match label {
      Some(name) => match self.fold_contexts[index].label {
        Some(found) => found == name
        None => false
      }
      None => true
    }
    if matched {
      return Some(self.fold_contexts[index])
    }
    index = index - 1
  }
  None
}

fn LowerCtx::lower_loop_break(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  loops : Array[LowerLoop],
  label : String?,
  value : @sem.Expr?,
  depth : Int,
  meta : @sem.NodeMeta,
) -> Unit {
  let loop_info = match self.find_lower_loop(loops, label) {
    Some(found) => found
    None => {
      self.report(meta, "跳出语句不在匹配的循环内。")
      b.emit(instr_unreachable())
      return
    }
  }
  match value {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(loop_info.result_ty))
      if loop_info.result_slot >= 0 {
        let coerced = lower_coerce(
          self, b, v, vt, loop_info.result_ty, meta,
        )
        b.emit(instr_slot_write(loop_info.result_slot, coerced))
      }
    }
    None => ()
  }
  if depth > loop_info.cleanup_depth {
    b.emit(instr_cleanup_exit_to(loop_info.cleanup_depth))
  }
  b.emit(instr_jump(loop_info.break_block, []))
}

fn LowerCtx::lower_loop_continue(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  loops : Array[LowerLoop],
  label : String?,
  values : Array[@sem.Expr],
  depth : Int,
  meta : @sem.NodeMeta,
) -> Unit {
  let loop_info = match self.find_lower_loop(loops, label) {
    Some(found) => found
    None => {
      self.report(meta, "继续语句不在匹配的循环内。")
      b.emit(instr_unreachable())
      return
    }
  }
  if values.length() > 0 {
    let fold_ctx = match self.find_fold_context_for(label) {
      Some(found) => found
      None => {
        self.report(meta, "带值继续语句不在匹配的折叠循环内。")
        b.emit(instr_unreachable())
        return
      }
    }
    if values.length() != fold_ctx.acc_slots.length() {
      self.report(
        meta,
        "折叠循环需要 " + fold_ctx.acc_slots.length().to_string() +
        " 个累加值，实际为 " + values.length().to_string() + " 个。",
      )
    }
    for i in 0..<values.length() {
      if i < fold_ctx.acc_slots.length() {
        let (v, vt) = self.lower_expr(
          b, env, values[i], Some(fold_ctx.acc_tys[i]),
        )
        let coerced = lower_coerce(
          self, b, v, vt, fold_ctx.acc_tys[i], meta,
        )
        b.emit(instr_slot_write(fold_ctx.acc_slots[i], coerced))
      }
    }
  }
  if depth > loop_info.cleanup_depth {
    b.emit(instr_cleanup_exit_to(loop_info.cleanup_depth))
  }
  let target = if values.length() > 0 {
    match self.find_fold_context_for(label) {
      Some(fold_ctx) => fold_ctx.continue_block
      None => loop_info.continue_block
    }
  } else {
    loop_info.continue_block
  }
  b.emit(instr_jump(target, []))
}

fn LowerCtx::lower_loop_tail(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  tail : @sem.Expr?,
  loops : Array[LowerLoop],
  depth : Int,
) -> Unit {
  let saved_loops = self.active_loops
  let saved_depth = self.active_cleanup_depth
  self.active_loops = loops
  self.active_cleanup_depth = depth
  match tail {
    Some(expr) => if !b.current_terminated() {
      let _ = self.lower_expr(b, env, expr, None)
    }
    None => ()
  }
  self.active_loops = saved_loops
  self.active_cleanup_depth = saved_depth
}

fn LowerCtx::lower_stmts_inner(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  stmts : Array[@sem.Stmt],
  loops : Array[LowerLoop],
  cleanup_depth : Int,
) -> Unit {
  let saved_active_loops = self.active_loops
  let saved_active_depth = self.active_cleanup_depth
  self.active_loops = loops
  self.active_cleanup_depth = cleanup_depth
  let deferred : Array[Int] = []
  let mut depth = cleanup_depth
  let mut stmt_index = 0
  while stmt_index < stmts.length() {
    if b.current_terminated() {
      break
    }
    let stmt = stmts[stmt_index]
    stmt_index = stmt_index + 1
    let meta = stmt.meta
    match stmt.kind {
      @sem.StmtKind::Comment(_) => ()
      @sem.StmtKind::VarDecl(decl) => {
        let name = match decl.pattern {
          Some(pat) => match pat.kind {
            @sem.PatternKind::Var(n) => n
            _ => decl.name
          }
          None => decl.name
        }
        let mut ty = match decl.type_expr {
          Some(te) => self.resolve_type(te)
          None => match decl.value {
            Some(e) => match self.infer_expr_type(env, e) {
              Some(t) => t
              None => ty_i32()
            }
            None => @ir.TRawPtr
          }
        }
        let (raw_value, raw_vty) = match decl.value {
          Some(e) => self.lower_expr(b, env, e, Some(ty))
          None => (lower_default_value(self, b, ty, meta), ty)
        }
        let mut value = raw_value
        let mut vty = raw_vty
        match vty {
          @ir.TErrorResult(ok_ty, _) =>
            if ty_equal(ty, ok_ty) && self.error_captures.length() > 0 {
              value = self.implicit_unwrap_error(b, value, ok_ty, meta)
              vty = ok_ty
            }
          _ => ()
        }
        if decl.type_expr is None {
          ty = vty
        } else {
          ty = refine_decl_type(ty, vty)
        }
        let coerced = lower_coerce(self, b, value, vty, ty, meta)
        let destructure = match decl.pattern {
          Some(pat) => match pat.kind {
            @sem.PatternKind::Var(_) => None
            _ => Some(pat)
          }
          None => None
        }
        match destructure {
          Some(pat) => {
            let (_, binds) = self.lower_pattern_test(b, coerced, ty, pat, meta)
            self.bind_pattern_values(b, env, binds)
          }
          None => {
            let slot = b.add_slot(name, ty, true, false)
            b.emit(instr_slot_write(slot, coerced))
            env.push({ name, slot, ty, mutable: decl.is_mut })
          }
        }
      }
      @sem.StmtKind::ConstDecl(decl) => {
        let mut ty = match decl.type_expr {
          Some(te) => self.resolve_type(te)
          None => match self.infer_expr_type(env, decl.value) {
            Some(t) => t
            None => ty_i32()
          }
        }
        let (raw_value, raw_vty) = self.lower_expr(b, env, decl.value, Some(ty))
        let mut value = raw_value
        let mut vty = raw_vty
        match vty {
          @ir.TErrorResult(ok_ty, _) =>
            if ty_equal(ty, ok_ty) && self.error_captures.length() > 0 {
              value = self.implicit_unwrap_error(b, value, ok_ty, meta)
              vty = ok_ty
            }
          _ => ()
        }
        if decl.type_expr is None {
          ty = vty
        } else {
          ty = refine_decl_type(ty, vty)
        }
        let coerced = lower_coerce(self, b, value, vty, ty, meta)
        let slot = b.add_slot(decl.name, ty, false, false)
        b.emit(instr_slot_write(slot, coerced))
        env.push({ name: decl.name, slot, ty, mutable: false })
      }
      @sem.StmtKind::Assign(assign) => self.lower_assign(b, env, assign, meta)
      @sem.StmtKind::Append(app) => {
        let (target, target_ty) = self.lower_expr(b, env, app.target, None)
        let (value, value_ty) = self.lower_expr(b, env, app.value, None)
        match target_ty {
          @ir.TArray(elem) => {
            let v = lower_coerce(self, b, value, value_ty, elem, meta)
            let word = self.value_to_word(b, v, elem, meta)
            let _ = self.runtime_call(b, "运行库_数组压入", [target, word], @ir.TRawPtr, meta)
          }
          _ => self.report(meta, "追加语句仅支持动态数组。")
        }
      }
      @sem.StmtKind::Display(args) => {
        for arg in args {
          let (v, vt) = self.lower_expr(b, env, arg, None)
          let text = self.to_text(b, v, vt, meta)
          let _ = self.runtime_call(b, "写出文本", [text], @ir.TUnit, meta)
        }
        let _ = self.runtime_call(b, "写出换行", [], @ir.TUnit, meta)
      }
      @sem.StmtKind::Evaluate(expr) | @sem.StmtKind::ExprStmt(expr) => {
        let _ = self.lower_expr(b, env, expr, None)
      }
      @sem.StmtKind::Assert(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
        let cond = lower_coerce(self, b, v, vt, @ir.TBool, meta)
        let ok = b.add_block(b.fresh_label("断言通过"))
        let fail = b.add_block(b.fresh_label("断言失败"))
        b.emit(instr_cond_jump(cond, ok, [], fail, []))
        b.set_block(fail)
        let idx = self.module.add_constant(@ir.CText("断言失败"))
        let text = b.new_value(@ir.TText)
        b.emit(instr_const_text(text, idx))
        let _ = self.runtime_call(b, "运行库_中止", [text], @ir.TUnit, meta)
        b.emit(instr_unreachable())
        b.set_block(ok)
      }
      @sem.StmtKind::Return(expr_opt) => {
        if self.current_fallible {
          let ok_val = match expr_opt {
            Some(expr) =>
              if ty_equal(self.current_ret, @ir.TUnit) {
                let _ = self.lower_expr(b, env, expr, None)
                let dummy = b.new_value(ty_i32())
                b.emit(instr_const_int(dummy, 0L))
                dummy
              } else {
                let (v, vt) = self.lower_expr(b, env, expr, Some(self.current_ret))
                lower_coerce(self, b, v, vt, self.current_ret, meta)
              }
            None =>
              if ty_equal(self.current_ret, @ir.TUnit) {
                let dummy = b.new_value(ty_i32())
                b.emit(instr_const_int(dummy, 0L))
                dummy
              } else {
                lower_default_value(self, b, self.current_ret, meta)
              }
          }
          let zero = lower_default_value(self, b, @ir.TError(None), meta)
          let res_ty = @ir.TErrorResult(self.current_ret, self.current_errors)
          let res = b.new_value(res_ty)
          b.emit(instr_new_error_result(res, ok_val, zero))
          b.emit(instr_return(res))
        } else {
          let ret_ty = b.func.ret_ty
          match expr_opt {
            Some(expr) => {
              if ty_equal(ret_ty, @ir.TUnit) {
                let _ = self.lower_expr(b, env, expr, None)
                b.emit(instr_return_unit())
              } else {
                let (v, vt) = self.lower_expr(b, env, expr, Some(ret_ty))
                let coerced = lower_coerce(self, b, v, vt, ret_ty, meta)
                b.emit(instr_return(coerced))
              }
            }
            None => {
              if ty_equal(ret_ty, @ir.TUnit) {
                b.emit(instr_return_unit())
              } else {
                let def = lower_default_value(self, b, ret_ty, meta)
                b.emit(instr_return(def))
              }
            }
          }
        }
      }
      @sem.StmtKind::Break => {
        self.lower_loop_break(b, env, loops, None, None, depth, meta)
      }
      @sem.StmtKind::BreakValue(value) => {
        self.lower_loop_break(b, env, loops, None, Some(value), depth, meta)
      }
      @sem.StmtKind::LabeledBreak(label, value) => {
        match value {
          Some(expr) => self.lower_loop_break(
            b, env, loops, Some(label), Some(expr), depth, meta,
          )
          None => self.lower_loop_break(
            b, env, loops, Some(label), None, depth, meta,
          )
        }
      }
      @sem.StmtKind::Continue => {
        self.lower_loop_continue(b, env, loops, None, [], depth, meta)
      }
      @sem.StmtKind::ContinueValue(values) => {
        self.lower_loop_continue(b, env, loops, None, values, depth, meta)
      }
      @sem.StmtKind::LabeledContinue(label, values) => {
        self.lower_loop_continue(
          b, env, loops, Some(label), values, depth, meta,
        )
      }
      @sem.StmtKind::Raise(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, None)
        if !is_managed(vt) {
          self.report(meta, "抛出表达式必须产生受管理引用。")
          b.emit(instr_unreachable())
        } else {
          self.emit_error_escape(b, v, meta)
        }
      }
      @sem.StmtKind::ErrorPropagate(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, None)
        match vt {
          @ir.TErrorResult(ok_ty, _) => {
            let ok = b.add_block(b.fresh_label("传播正常"))
            let err = b.add_block(b.fresh_label("传播错误"))
            b.emit(instr_branch_error(v, ok, err))
            b.set_block(err)
            let ev = b.new_value(@ir.TError(None))
            b.emit(instr_get_error(ev, v))
            self.emit_error_escape(b, ev, meta)
            b.set_block(ok)
            let ov = b.new_value(ok_ty)
            b.emit(instr_unwrap_normal(ov, v))
          }
          _ => self.report(meta, "错误传播语句需要错误结果表达式。")
        }
      }
      @sem.StmtKind::TryCatch(try_stmt) => {
        let (v, vt) = self.lower_try_body(b, env, try_stmt.body, meta, loops, depth)
        match vt {
          @ir.TErrorResult(ok_ty, _) => {
            let ok = b.add_block(b.fresh_label("尝试正常"))
            let err = b.add_block(b.fresh_label("尝试错误"))
            let merge = b.add_block(b.fresh_label("尝试合"))
            b.emit(instr_branch_error(v, ok, err))
            b.set_block(ok)
            let ov = b.new_value(ok_ty)
            b.emit(instr_unwrap_normal(ov, v))
            match try_stmt.no_error_name {
              Some(name) => {
                let slot = b.add_slot(name, ok_ty, true, false)
                b.emit(instr_slot_write(slot, ov))
                let oenv = env.copy()
                oenv.push({ name, slot, ty: ok_ty, mutable: true })
                match try_stmt.no_error_block {
                  Some(block) => {
                    let _ = self.lower_block_value(b, oenv, block, None, loops, depth)
                  }
                  None => ()
                }
              }
              None => match try_stmt.no_error_block {
                Some(block) => {
                  let _ = self.lower_block_value(b, env, block, None, loops, depth)
                }
                None => ()
              }
            }
            if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
            b.set_block(err)
            let ev = b.new_value(@ir.TError(None))
            b.emit(instr_get_error(ev, v))
            for arm in try_stmt.catches {
              let (cond, binds) = self.lower_pattern_test(b, ev, @ir.TError(None), arm.pattern, meta)
              let arm_block = b.add_block(b.fresh_label("捕获"))
              let next_block = b.add_block(b.fresh_label("捕获下"))
              b.emit(instr_cond_jump(cond, arm_block, [], next_block, []))
              b.set_block(arm_block)
              let aenv = env.copy()
              self.bind_pattern_values(b, aenv, binds)
              let _ = self.lower_block_value(b, aenv, arm.body, None, loops, depth)
              if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
              b.set_block(next_block)
            }
            self.emit_error_escape(b, ev, meta)
            b.set_block(merge)
          }
          _ => {
            match try_stmt.no_error_block {
              Some(block) => {
                let _ = self.lower_block_value(b, env, block, None, loops, depth)
              }
              None => ()
            }
          }
        }
      }
      @sem.StmtKind::If(if_stmt) => {
        let cond_env = env.copy()
        let (cond, ct) = self.lower_expr(
          b, cond_env, if_stmt.condition, Some(@ir.TBool),
        )
        let c = lower_coerce(self, b, cond, ct, @ir.TBool, meta)
        let then_block = b.add_block(b.fresh_label("如果真"))
        let else_block = b.add_block(b.fresh_label("如果假"))
        let merge = b.add_block(b.fresh_label("如果合"))
        b.emit(instr_cond_jump(c, then_block, [], else_block, []))
        b.set_block(then_block)
        self.lower_stmts_inner(b, cond_env, if_stmt.then_block.stmts, loops, depth)
        if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
        b.set_block(else_block)
        match if_stmt.else_block {
          Some(eb) => self.lower_stmts_inner(b, env.copy(), eb.stmts, loops, depth)
          None => ()
        }
        if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
        b.set_block(merge)
      }
      @sem.StmtKind::Loop(loop_stmt) => self.lower_loop(b, env, loop_stmt, meta, loops, depth)
      @sem.StmtKind::Match(match_stmt) => {
        let (scrut, scrut_ty) = self.lower_expr(b, env, match_stmt.scrutinee, None)
        let merge = b.add_block(b.fresh_label("匹配合"))
        for arm in match_stmt.arms {
          let (cond, binds) = self.lower_pattern_test(b, scrut, scrut_ty, arm.pattern, meta)
          let arm_block = b.add_block(b.fresh_label("匹配臂"))
          let next_block = b.add_block(b.fresh_label("匹配下"))
          b.emit(instr_cond_jump(cond, arm_block, [], next_block, []))
          b.set_block(arm_block)
          let aenv = env.copy()
          self.bind_pattern_values(b, aenv, binds)
          match arm.guard_expr {
            Some(predicate) => {
              let (gv, gt) = self.lower_expr(b, aenv, predicate, Some(@ir.TBool))
              let gc = lower_coerce(self, b, gv, gt, @ir.TBool, meta)
              let body_ok = b.add_block(b.fresh_label("守卫真"))
              b.emit(instr_cond_jump(gc, body_ok, [], next_block, []))
              b.set_block(body_ok)
            }
            None => ()
          }
          let _ = self.lower_block_value(b, aenv, arm.body, None, loops, depth)
          if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
          b.set_block(next_block)
        }
        if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
        b.set_block(merge)
      }
      @sem.StmtKind::Sequence(stmts2) => {
        self.lower_stmts_inner(b, env.copy(), stmts2, loops, depth)
      }
      @sem.StmtKind::Block(block) => {
        let _ = self.lower_block_value(b, env, block, None, loops, depth)
      }
      @sem.StmtKind::Cleanup(cleanup) => {
        let idx = self.lower_cleanup_function(cleanup.body, meta)
        let action_index = b.func.cleanups.length()
        b.func.cleanups.push({
          func_index: idx,
          args: [],
          line: meta.span.start.line,
          col: meta.span.start.column,
        })
        b.emit(instr_cleanup_push(action_index))
        deferred.push(action_index)
        depth = depth + 1
      }
      @sem.StmtKind::LocalFunction(decl) => {
        let group : Array[@sem.FunctionDecl] = [decl]
        while stmt_index < stmts.length() {
          match stmts[stmt_index].kind {
            @sem.StmtKind::LocalFunction(next) => {
              group.push(next)
              stmt_index = stmt_index + 1
            }
            _ => break
          }
        }
        self.lower_local_function_group(b, env, group, meta)
      }
    }
  }
  if !b.current_terminated() {
    for _ in deferred {
      b.emit(instr_cleanup_pop())
      depth = depth - 1
    }
  }
  self.active_loops = saved_active_loops
  self.active_cleanup_depth = saved_active_depth
}

fn LowerCtx::lower_assign_value(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  assign : @sem.AssignStmt,
  binop : @sem.BinaryOp?,
  target_ty : Ty,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  match binop {
    Some(op) => {
      let bin : @sem.BinaryExpr = {
        op,
        left: assign.target,
        right: assign.value,
        meta,
      }
      self.lower_binary(b, env, bin, meta, Some(target_ty))
    }
    None => self.lower_expr(b, env, assign.value, Some(target_ty))
  }
}

fn LowerCtx::lower_assign(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  assign : @sem.AssignStmt,
  meta : @sem.NodeMeta,
) -> Unit {
  let binop = lower_assign_op_to_bin(assign.op)
  match assign.target.kind {
    @sem.ExprKind::Var(name) => {
      match find_lower_var(env, name) {
        Some((_, info)) => {
          let (value, vty) = match binop {
            Some(op) => {
              let bin : @sem.BinaryExpr = { op, left: assign.target, right: assign.value, meta }
              self.lower_binary(b, env, bin, meta, Some(info.ty))
            }
            None => self.lower_expr(b, env, assign.value, Some(info.ty))
          }
          let coerced = lower_coerce(self, b, value, vty, info.ty, meta)
          self.write_lower_var(b, info, coerced, meta)
        }
        None => match self.globals.get(name) {
          Some(gty) => {
            let (value, vty) = match binop {
              Some(op) => {
                let bin : @sem.BinaryExpr = { op, left: assign.target, right: assign.value, meta }
                self.lower_binary(b, env, bin, meta, Some(gty))
              }
              None => self.lower_expr(b, env, assign.value, Some(gty))
            }
            let coerced = lower_coerce(self, b, value, vty, gty, meta)
            let gi = self.module.find_global(name)
            b.emit(instr_set_global(gi, coerced))
          }
          None => self.report(meta, "赋值目标“" + name + "”未定义。")
        }
      }
    }
    @sem.ExprKind::Index(index) => {
      let (obj, obj_ty) = self.lower_expr(b, env, index.object, None)
      let (idx, idx_ty) = self.lower_expr(b, env, index.index, None)
      match obj_ty {
        @ir.TArray(elem) => {
          let i = lower_coerce(self, b, idx, idx_ty, ty_i64(), meta)
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, elem, meta,
          )
          let val = lower_coerce(self, b, v, vt, elem, meta)
          b.emit(instr_array_set(obj, i, val))
        }
        @ir.TFixedArray(elem, _) => {
          let i = lower_coerce(self, b, idx, idx_ty, ty_i64(), meta)
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, elem, meta,
          )
          let val = lower_coerce(self, b, v, vt, elem, meta)
          b.emit(instr_fixed_array_set(obj, i, val))
        }
        @ir.TMap(key_ty, value_ty) => {
          let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
          let (v, vt) = self.lower_assign_value(
            b, env, assign, binop, value_ty, meta,
          )
          let val = lower_coerce(self, b, v, vt, value_ty, meta)
          b.emit(instr_map_set(obj, k, val))
        }
        _ => self.report(meta, "该下标赋值目标类型不受支持。")
      }
    }
    @sem.ExprKind::Member(member) => {
      let (obj, obj_ty) = self.lower_expr(b, env, member.object, None)
      match obj_ty {
        @ir.TStruct(id) => {
          let type_name = self.struct_name_of(id)
          let idx = self.field_index(type_name, member.member_name)
          if idx < 0 {
            self.report(meta, "结构体“" + type_name + "”没有字段“" + member.member_name + "”。")
          } else {
            let fty = self.struct_field_ty(id, idx)
            let (v, vt) = match binop {
              Some(op) => {
                let current = b.new_value(fty)
                b.emit(instr_struct_get(current, obj, idx))
                let temp_name = self.fresh("赋值旧值")
                let temp_slot = b.add_slot(temp_name, fty, true, false)
                b.emit(instr_slot_write(temp_slot, current))
                let temp_env = env.copy()
                temp_env.push({
                  name: temp_name,
                  slot: temp_slot,
                  ty: fty,
                  mutable: true,
                })
                let bin : @sem.BinaryExpr = {
                  op,
                  left: { kind: @sem.ExprKind::Var(temp_name), meta },
                  right: assign.value,
                  meta,
                }
                self.lower_binary(b, temp_env, bin, meta, Some(fty))
              }
              None => self.lower_expr(b, env, assign.value, Some(fty))
            }
            let val = lower_coerce(self, b, v, vt, fty, meta)
            b.emit(instr_struct_set(obj, idx, val))
          }
        }
        @ir.TEnum(id) => {
          let (idx, fty) = self.enum_payload_field(id, member.member_name)
          if idx < 0 {
            self.report(meta, "枚举没有字段“" + member.member_name + "”。")
          } else {
            let (v, vt) = match binop {
              Some(op) => {
                let current = b.new_value(fty)
                b.emit(instr_enum_payload(current, obj, idx))
                let temp_name = self.fresh("赋值旧值")
                let temp_slot = b.add_slot(temp_name, fty, true, false)
                b.emit(instr_slot_write(temp_slot, current))
                let temp_env = env.copy()
                temp_env.push({
                  name: temp_name,
                  slot: temp_slot,
                  ty: fty,
                  mutable: true,
                })
                let bin : @sem.BinaryExpr = {
                  op,
                  left: { kind: @sem.ExprKind::Var(temp_name), meta },
                  right: assign.value,
                  meta,
                }
                self.lower_binary(b, temp_env, bin, meta, Some(fty))
              }
              None => self.lower_expr(b, env, assign.value, Some(fty))
            }
            let val = lower_coerce(self, b, v, vt, fty, meta)
            b.emit(instr_enum_payload_set(obj, idx, val))
          }
        }
        _ => self.report(meta, "该成员赋值目标类型不受支持。")
      }
    }
    _ => self.report(meta, "不支持的赋值目标。")
  }
}
