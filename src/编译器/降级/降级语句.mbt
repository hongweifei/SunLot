///|
/// 降级语句：错误逃逸、异常捕获体与顶层语句序列降级。

fn LowerCtx::emit_error_escape(
  self : LowerCtx,
  b : FuncBuilder,
  err_val : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> Unit {
  if self.error_captures.length() > 0 {
    let capture = self.error_captures[self.error_captures.length() - 1]
    b.emit(instr_slot_write(capture.error_slot, err_val))
    b.emit(instr_jump(capture.error_block, []))
    return
  }
  if self.current_fallible {
    let dummy = if ty_equal(self.current_ret, @ir.TUnit) {
      self.int_const(b, ty_i32(), 0L)
    } else {
      lower_default_value(self, b, self.current_ret, meta)
    }
    let res_ty = @ir.TErrorResult(self.current_ret, self.current_errors)
    let res = b.new_value(res_ty)
    b.emit(instr_new_error_result(res, dummy, err_val))
    b.emit(instr_return_error(res))
  } else {
    let msg = self.runtime_call(b, "运行库_错误转文本", [err_val], @ir.TText, meta)
    self.emit_runtime_error_text(b, meta, 2, "R2001", msg)
  }
}

fn LowerCtx::implicit_unwrap_error(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ok_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  if self.error_captures.length() > 0 {
    let capture = self.error_captures[self.error_captures.length() - 1]
    let err_ty = b.func.slots[capture.error_slot.to_int()].ty
    let ok_block = b.add_block(b.fresh_label("尝试取值"))
    let err_block = b.add_block(b.fresh_label("尝试转错"))
    b.emit(instr_branch_error(value, ok_block, err_block))
    b.set_block(err_block)
    let err_val = b.new_value(err_ty)
    b.emit(instr_get_error(err_val, value))
    b.emit(instr_slot_write(capture.error_slot, err_val))
    b.emit(instr_jump(capture.error_block, []))
    b.set_block(ok_block)
    let ok_val = b.new_value(ok_ty)
    b.emit(instr_unwrap_normal(ok_val, value))
    return ok_val
  }
  if self.current_fallible {
    let ok_block = b.add_block(b.fresh_label("传播取值"))
    let err_block = b.add_block(b.fresh_label("传播转错"))
    b.emit(instr_branch_error(value, ok_block, err_block))
    b.set_block(err_block)
    let err_val = b.new_value(@ir.TError(None))
    b.emit(instr_get_error(err_val, value))
    self.emit_error_escape(b, err_val, meta)
    b.set_block(ok_block)
    let ok_val = b.new_value(ok_ty)
    b.emit(instr_unwrap_normal(ok_val, value))
    return ok_val
  }
  self.report(meta, "可失败表达式需要错误效应声明或尝试执行主体。")
  lower_default_value(self, b, ok_ty, meta)
}

fn LowerCtx::lower_try_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  meta : @sem.NodeMeta,
  loops : Array[LowerLoop],
  cleanup_depth : Int,
) -> (@ir.ValueId, Ty) {
  match expr.kind {
    @sem.ExprKind::BlockExpr(block) => {
      let ok_ty = match self.infer_expr_type(env, expr) {
        Some(ty) => ty
        None => @ir.TUnit
      }
      let error_key = checked_meta_key(expr.meta)
      let error_ids = match self.checked_errors.get(error_key) {
        Some(found) => found
        None => match self.checked_semantic_errors.get(error_key) {
          Some(effects) => {
            let converted = self.semantic_error_type_ids(effects)
            self.checked_errors[error_key] = converted
            converted
          }
          None => []
        }
      }
      let err_ty = if error_ids.length() == 1 {
        self.error_value_ty_for_id(error_ids[0])
      } else {
        @ir.TError(None)
      }
      let error_slot = b.add_slot(self.fresh("尝试错误"), err_ty, true, false)
      let zero_error = lower_default_value(self, b, err_ty, meta)
      b.emit(instr_slot_write(error_slot, zero_error))
      let error_block = b.add_block(b.fresh_label("尝试错误"))
      let merge = b.add_block(b.fresh_label("尝试合"))
      self.error_captures.push({ error_slot, error_block })
      let (raw_body_val, raw_body_ty) =
        self.lower_block_value(b, env, block, Some(ok_ty), loops, cleanup_depth)
      // 语句位置的失败调用在此展开为正常值，错误进入本捕获槽。
      let (body_val, body_ty) = match raw_body_ty {
        @ir.TErrorResult(inner_ok, _) =>
          if !b.current_terminated() {
            (self.implicit_unwrap_error(b, raw_body_val, inner_ok, meta), inner_ok)
          } else {
            (raw_body_val, raw_body_ty)
          }
        _ => (raw_body_val, raw_body_ty)
      }
      ignore(self.error_captures.pop())
      let result_slot = b.add_slot(
        self.fresh("尝试结果"),
        @ir.TErrorResult(ok_ty, error_ids),
        true,
        false,
      )
      let mut ok_val_opt : @ir.ValueId? = None
      if b.current_terminated() {
        // 报错路径已跳到捕获块；补一个可合并的终止块，避免后续指令落入终止块。
        let dead = b.add_block(b.fresh_label("尝试截断"))
        b.set_block(dead)
        b.emit(instr_jump(error_block, []))
        b.set_block(merge)
      } else {
        let ok_val = if body_val < 0 {
          let dummy = b.new_value(ty_i32())
          b.emit(instr_const_int(dummy, 0L))
          dummy
        } else {
          lower_coerce(self, b, body_val, body_ty, ok_ty, meta)
        }
        ok_val_opt = Some(ok_val)
      }
      match ok_val_opt {
        Some(ok_val) => {
          let err_val = b.new_value(err_ty)
          b.emit(instr_slot_read(err_val, error_slot))
          let res = b.new_value(@ir.TErrorResult(ok_ty, error_ids))
          b.emit(instr_new_error_result(res, ok_val, err_val))
          b.emit(instr_slot_write(result_slot, res))
          b.emit(instr_jump(merge, []))
        }
        None => ()
      }
      b.set_block(error_block)
      let err_val = b.new_value(err_ty)
      b.emit(instr_slot_read(err_val, error_slot))
      let def = lower_default_value(self, b, ok_ty, meta)
      let ok_val = if def < 0 {
        let dummy = b.new_value(ty_i32())
        b.emit(instr_const_int(dummy, 0L))
        dummy
      } else {
        def
      }
      let res = b.new_value(@ir.TErrorResult(ok_ty, error_ids))
      b.emit(instr_new_error_result(res, ok_val, err_val))
      b.emit(instr_slot_write(result_slot, res))
      b.emit(instr_jump(merge, []))
      b.set_block(merge)
      let result = b.new_value(@ir.TErrorResult(ok_ty, error_ids))
      b.emit(instr_slot_read(result, result_slot))
      (result, @ir.TErrorResult(ok_ty, error_ids))
    }
    _ => self.lower_expr(b, env, expr, None)
  }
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
            None => @ir.TAny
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
        match decl.value {
          Some(value_expr) => match self.checked_semantic_types.get(
            checked_meta_key(value_expr.meta),
          ) {
            Some(sem_ty) => self.validate_refined_value(b, coerced, ty, sem_ty, meta)
            None => ()
          }
          None => ()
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
        match target_ty {
          @ir.TArray(elem) => {
            let (value, value_ty) = self.lower_expr(b, env, app.value, Some(elem))
            let v = lower_coerce(self, b, value, value_ty, elem, meta)
            let word = if ty_equal(elem, @ir.TAny) {
              let raw = self.any_raw(b, v)
              let as_int = b.new_value(ty_i64())
              b.emit(instr_convert(@ir.PtrToInt, as_int, raw))
              as_int
            } else {
              self.value_to_word(b, v, elem, meta)
            }
            let _ = self.runtime_call(b, "运行库_数组压入", [target, word], @ir.TRawPtr, meta)
          }
          @ir.TAny => {
            // 任意值追加：运行时按种类分派到动态表，非表或非任意元素时报 R1001。
            self.emit_position(b, meta)
            let (value, value_ty) = self.lower_expr(b, env, app.value, None)
            let element = self.box_any(b, value, value_ty, meta)
            let element_ptr = self.any_raw(b, element)
            let _ = self.runtime_call(b, "运行库_动态元素添加", [
              self.any_raw(b, target), element_ptr,
            ], @ir.TUnit, meta)
          }
          @ir.TText => {
            // 追加到文本名称：目标就地求值一次，值转为文本后用连接结果写回。
            match app.target.kind {
              @sem.ExprKind::Var(name) => match find_lower_var(env, name) {
                Some((_, info)) => {
                  let (value, value_ty) = self.lower_expr(b, env, app.value, None)
                  let text = self.to_text(b, value, value_ty, meta)
                  let joined = self.runtime_call(
                    b, "运行库_文本连接", [target, text], @ir.TText, meta,
                  )
                  self.write_lower_var(b, info, joined, meta)
                }
                None => match self.globals.get(name) {
                  Some(gty) => {
                    let (value, value_ty) = self.lower_expr(b, env, app.value, None)
                    let text = self.to_text(b, value, value_ty, meta)
                    let joined = self.runtime_call(
                      b, "运行库_文本连接", [target, text], @ir.TText, meta,
                    )
                    let coerced = lower_coerce(self, b, joined, @ir.TText, gty, meta)
                    let gi = self.module.find_global(self.global_symbol_name(name))
                    b.emit(instr_set_global(gi, coerced))
                  }
                  None => self.report(meta, "追加目标文本名称“" + name + "”未定义。")
                }
              }
              _ => self.report(meta, "文本追加语句的目标必须是文本名称。")
            }
          }
          _ => self.report(meta, "追加语句仅支持动态数组或文本名称。")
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
        let (value, value_ty) = self.lower_expr(b, env, expr, None)
        match value_ty {
          @ir.TErrorResult(ok_ty, _) =>
            if self.error_captures.length() > 0 {
              // 语句位置的失败调用同样进入最近的尝试执行捕获，不能静默丢弃错误。
              let _ = self.implicit_unwrap_error(b, value, ok_ty, expr.meta)
            }
          _ => ()
        }
      }
      @sem.StmtKind::Assert(expr) => {
        if self.assertions_enabled {
          let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
          let cond = lower_coerce(self, b, v, vt, @ir.TBool, meta)
          let negated = b.new_value(@ir.TBool)
          b.emit(instr_bool_not(negated, cond))
          ignore(self.guard_runtime_error(
            b, meta, negated, 2, "R4001", "断言失败。",
          ))
        }
      }
      @sem.StmtKind::Return(expr_opt) => {
        self.emit_frame_leave(b, meta)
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
                let coerced = lower_coerce(self, b, v, vt, self.current_ret, meta)
                self.validate_refined_return(b, coerced, self.current_ret, expr, meta)
                coerced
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
                self.validate_refined_return(b, coerced, ret_ty, expr, meta)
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
        let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TError(None)))
        let err = match vt {
          @ir.TError(_) => v
          @ir.TErrorResult(ok_ty, _) => self.implicit_unwrap_error(b, v, ok_ty, meta)
          _ => {
            if expr.kind is @sem.ExprKind::Var(ctor_name) {
              self.lower_error_ctor_by_name(b, ctor_name, [], meta)
            } else {
              self.report(meta, "抛出表达式必须产生错误类型。")
              b.emit(instr_unreachable())
              -1
            }
          }
        }
        if err >= 0 {
          self.emit_error_escape(b, err, meta)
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
          @ir.TErrorResult(ok_ty, error_ids) => {
            let err_ty = if error_ids.length() == 1 {
              self.error_value_ty_for_id(error_ids[0])
            } else {
              @ir.TError(None)
            }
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
            let ev = b.new_value(err_ty)
            b.emit(instr_get_error(ev, v))
            for arm in try_stmt.catches {
              let (cond, binds) = self.lower_pattern_test(b, ev, err_ty, arm.pattern, meta)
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
        let _ = self.lower_block_value(
          b, cond_env, if_stmt.then_block, None, loops, depth,
        )
        if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
        b.set_block(else_block)
        match if_stmt.else_block {
          Some(eb) => {
            let _ = self.lower_block_value(
              b, env.copy(), eb, None, loops, depth,
            )
          }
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
        b.emit(instr_cleanup_push(@ir.CleanupId::from_int(action_index)))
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
