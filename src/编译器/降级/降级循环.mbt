///|
/// 按自定义 `next` 协议展开遍历循环：反复调用接收者的 `next` 方法并匹配 `Some` 值。
///|
/// 按 `next` 协议取元素类型：要求 `next` 存在于具体实现表、签名可查、返回可选。
/// 判定与 `lower_next_protocol_loop` 完全一致，供 `for-in` 的数据源判定复用。
fn LowerCtx::next_protocol_elem_type(self : LowerCtx, coll_ty : Ty) -> Ty? {
  let symbol = match self.lower_find_impl_method(coll_ty, "next") {
    Some(found) => found
    None => return None
  }
  let sig = match self.find_sig(symbol) {
    Some(found) => found
    None => return None
  }
  match sig.ret {
    @ir.TOption(inner) => Some(inner)
    _ => None
  }
}

///|
/// 遍历数据源是否已有直接展开路径：已知集合、`Iter` 闭包，或带可用 `next` 的类型。
/// 判定与下游一致，避免「判定支持但展开不了」落空到报错。
fn LowerCtx::for_in_source_supported(self : LowerCtx, ty : Ty) -> Bool {
  match ty {
    @ir.TArray(_) | @ir.TFixedArray(_, _) | @ir.TArrayView(_, _) |
    @ir.TText | @ir.TBytes | @ir.TStringView | @ir.TBytesView |
    @ir.TMap(_, _) => true
    @ir.TFunc([], @ir.TOption(_), _) => true
    @ir.TStruct(id) => self.iter_struct_elems.get(id) is Some(_)
    _ => match self.next_protocol_elem_type(ty) {
      Some(_) => true
      None => false
    }
  }
}

///|
/// 按 `iter` 方法把集合展开为 `Iter` 闭包：`for x in E` 与列表推导共用。
/// 语义侧已保证 `E` 上有返回 `Iter`/`Iter2` 的 `iter`，此处按名字解析；
/// 泛型方法（`List::iter` 一类）不在 `impl_methods`，走泛型来源。
fn LowerCtx::lower_iter_adapter(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  coll : @ir.ValueId,
  coll_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  match self.resolve_member_sig(coll_ty, "iter", meta) {
    Some(签名) => {
      let (vals, tys) = self.lower_call_sig_arguments(
        b, env, 签名, [], [], [], Some(coll), meta,
      )
      let (结果, 结果类型) = self.call_named(b, 签名.name, vals, tys, meta, None)
      Some((结果, 结果类型))
    }
    None => None
  }
}

fn LowerCtx::lower_next_protocol_loop(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  coll : @ir.ValueId,
  coll_ty : Ty,
  pattern : @sem.Pattern,
  body : @sem.Block,
  loop_stmt : @sem.LoopStmt,
  meta : @sem.NodeMeta,
  depth : Int,
  loops : Array[LowerLoop],
) -> Bool {
  let elem_ty = match self.next_protocol_elem_type(coll_ty) {
    Some(found) => found
    None => return false
  }
  let symbol = match self.lower_find_impl_method(coll_ty, "next") {
    Some(found) => found
    None => return false
  }
  let sig = match self.find_sig(symbol) {
    Some(found) => found
    None => return false
  }
  let option_ty = @ir.TOption(elem_ty)
  let cond_block = b.add_block(b.fresh_label("迭代条件"))
  let step_block = b.add_block(b.fresh_label("迭代步"))
  let exit_block = b.add_block(b.fresh_label("迭代出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let option_val = self.call_named(
    b, sig.name, [coll], [coll_ty], meta, Some(option_ty),
  ).0
  let some_block = b.add_block(b.fresh_label("迭代有值"))
  let none_block = b.add_block(b.fresh_label("迭代无值"))
  b.emit(instr_branch_error(option_val, some_block, none_block))
  b.set_block(some_block)
  let item = b.new_value(elem_ty)
  b.emit(instr_unwrap_normal(item, option_val))
  let body_env = env.copy()
  let pat_test = self.lower_pattern_test(b, item, elem_ty, pattern, meta)
  for bind in pat_test.1 {
    body_env.push({
      name: bind.name,
      slot: self.bind_pattern_slot(b, bind),
      ty: bind.ty,
      mutable: false,
    })
  }
  let body_ok = b.add_block(b.fresh_label("迭代匹配"))
  b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
  b.set_block(body_ok)
  let inner_loops = loops.copy()
  inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
  self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
  self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
  if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
  b.set_block(step_block)
  b.emit(instr_jump(cond_block, []))
  b.set_block(none_block)
  b.emit(instr_jump(exit_block, []))
  b.set_block(exit_block)
  true
}

///|
/// 降级循环：循环语句、循环控制流与状态 for 循环表达式。

fn LowerCtx::lower_loop(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  loop_stmt : @sem.LoopStmt,
  meta : @sem.NodeMeta,
  loops : Array[LowerLoop],
  depth : Int,
) -> Unit {
  match loop_stmt.kind {
    @sem.LoopStmtKind::While(cond_expr, body) => {
      let cond_block = b.add_block(b.fresh_label("当条件"))
      let body_block = b.add_block(b.fresh_label("当体"))
      let exit_block = b.add_block(b.fresh_label("当出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      // 条件里 `is` 模式绑定的变量要在循环体里可见：条件与循环体同处一个函数，
      // 槽位在条件块里初始化后经条件跳转带进循环体，与 `if` 的做法一致。
      let cond_env = env.copy()
      let (cv, ct) = self.lower_expr(b, cond_env, cond_expr, Some(@ir.TBool))
      let cond = lower_coerce(self, b, cv, ct, @ir.TBool, meta)
      b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
      b.set_block(body_block)
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: cond_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      let body_env = cond_env.copy()
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(cond_block, [])) }
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::Forever(body) => {
      let body_block = b.add_block(b.fresh_label("永远体"))
      let exit_block = b.add_block(b.fresh_label("永远出"))
      b.emit(instr_jump(body_block, []))
      b.set_block(body_block)
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: body_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      let body_env = env.copy()
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(body_block, [])) }
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::ForRange(pattern, start_expr, end_expr, kind, body) => {
      let var_name = match pattern.kind {
        @sem.PatternKind::Var(n) => n
        _ => "循环变量"
      }
      let start_ty = match self.infer_expr_type(env, start_expr) {
        Some(t) => t
        None => ty_i32()
      }
      let loop_ty = match start_ty {
        @ir.TInt(_, _) as t => t
        _ => ty_i64()
      }
      let (sv, st) = self.lower_expr(b, env, start_expr, Some(loop_ty))
      let start_val = lower_coerce(self, b, sv, st, loop_ty, meta)
      let (ev, et) = self.lower_expr(b, env, end_expr, Some(loop_ty))
      let end_val = lower_coerce(self, b, ev, et, loop_ty, meta)
      let reverse = kind == @sem.RangeKind::ReverseExclusive ||
        kind == @sem.RangeKind::ReverseInclusive
      let initial = if kind == @sem.RangeKind::ReverseExclusive {
        let one = self.int_const(b, loop_ty, 1L)
        let shifted = b.new_value(loop_ty)
        b.emit(instr_int_bin(@ir.IntSub, shifted, start_val, one))
        shifted
      } else {
        start_val
      }
      let var_slot = b.add_slot(var_name, loop_ty, true, false)
      b.emit(instr_slot_write(var_slot, initial))
      let cond_block = b.add_block(b.fresh_label("范围条件"))
      let body_block = b.add_block(b.fresh_label("范围体"))
      let step_block = b.add_block(b.fresh_label("范围步"))
      let exit_block = b.add_block(b.fresh_label("范围出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let cur = b.new_value(loop_ty)
      b.emit(instr_slot_read(cur, var_slot))
      let pred = if reverse {
        @ir.PGreaterEqual
      } else if kind == @sem.RangeKind::Inclusive {
        @ir.PLessEqual
      } else {
        @ir.PLess
      }
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(pred, cmp, cur, end_val))
      b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
      b.set_block(body_block)
      let body_env = env.copy()
      body_env.push({ name: var_name, slot: var_slot, ty: loop_ty, mutable: true })
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      let cur2 = b.new_value(loop_ty)
      b.emit(instr_slot_read(cur2, var_slot))
      let one = self.int_const(b, loop_ty, 1L)
      let next = b.new_value(loop_ty)
      if reverse {
        b.emit(instr_int_bin(@ir.IntSub, next, cur2, one))
      } else {
        b.emit(instr_int_bin(@ir.IntAdd, next, cur2, one))
      }
      b.emit(instr_slot_write(var_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::ForIn(pattern, coll_expr, body) => {
      let var_name = match pattern.kind {
        @sem.PatternKind::Var(n) => n
        _ => "元素"
      }
      let (coll, coll_ty) = self.lower_expr(b, env, coll_expr, None)
      // `for x in E` 等价于 `for x in E.iter()`：集合与迭代器以外的类型按 `iter` 展开。
      let (coll, coll_ty) = if self.for_in_source_supported(coll_ty) {
        (coll, coll_ty)
      } else {
        match self.lower_iter_adapter(b, env, coll, coll_ty, meta) {
          Some(found) => found
          None => (coll, coll_ty)
        }
      }
      let (coll, coll_ty) = match coll_ty {
        @ir.TStruct(id) => match self.iter_struct_elems.get(id) {
          Some(elem) => {
            let closure_ty = @ir.TFunc([], @ir.TOption(elem), [])
            let closure = b.new_value(closure_ty)
            b.emit(instr_struct_get(closure, coll, 0))
            (closure, closure_ty)
          }
          None => (coll, coll_ty)
        }
        _ => (coll, coll_ty)
      }
      match coll_ty {
        @ir.TFunc([], @ir.TOption(elem_ty), _) => {
          let cond_block = b.add_block(b.fresh_label("迭代条件"))
          let step_block = b.add_block(b.fresh_label("迭代步"))
          let exit_block = b.add_block(b.fresh_label("迭代出"))
          b.emit(instr_jump(cond_block, []))
          b.set_block(cond_block)
          let option_ty = @ir.TOption(elem_ty)
          let option_val = b.new_value(option_ty)
          b.emit(instr_call_indirect(coll, [], option_val))
          let some_block = b.add_block(b.fresh_label("迭代有值"))
          let none_block = b.add_block(b.fresh_label("迭代无值"))
          b.emit(instr_branch_error(option_val, some_block, none_block))
          b.set_block(some_block)
          let item = b.new_value(elem_ty)
          b.emit(instr_unwrap_normal(item, option_val))
          let body_env = env.copy()
          let pat_test = self.lower_pattern_test(b, item, elem_ty, pattern, meta)
          for bind in pat_test.1 {
            body_env.push({
              name: bind.name,
              slot: self.bind_pattern_slot(b, bind),
              ty: bind.ty,
              mutable: false,
            })
          }
          let body_ok = b.add_block(b.fresh_label("迭代匹配"))
          b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
          b.set_block(body_ok)
          let inner_loops = loops.copy()
          inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
          self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
          self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
          if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
          b.set_block(step_block)
          b.emit(instr_jump(cond_block, []))
          b.set_block(none_block)
          b.emit(instr_jump(exit_block, []))
          b.set_block(exit_block)
          return
        }
        _ => ()
      }
      // 自定义 `next` 协议：反复调用 `next` 并匹配 `Some` 值。
      if self.lower_next_protocol_loop(
        b, env, coll, coll_ty, pattern, body, loop_stmt, meta, depth, loops,
      ) {
        return
      }
      let (elem_ty, len_val) = match coll_ty {
        @ir.TArray(elem) => {
          let l = b.new_value(ty_i32())
          b.emit(instr_array_len(l, coll))
          (elem, l)
        }
        @ir.TFixedArray(elem, _) => {
          let l = b.new_value(ty_i32())
          b.emit(instr_fixed_array_len(l, coll))
          (elem, l)
        }
        @ir.TText => {
          let l = b.new_value(ty_i32())
          b.emit(instr_text_len(l, coll))
          (ty_i32(), l)
        }
        @ir.TBytes => {
          let l = b.new_value(ty_i32())
          b.emit(instr_bytes_len(l, coll))
          (ty_i32(), l)
        }
        @ir.TStringView => {
          let l = self.runtime_call(b, "运行库_文本视图长度", [coll], ty_i32(), meta)
          (@ir.TInt(@ir.I16, @ir.Unsigned), l)
        }
        @ir.TBytesView => {
          let l = self.runtime_call(b, "运行库_字节视图长度", [coll], ty_i32(), meta)
          (@ir.TInt(@ir.I8, @ir.Unsigned), l)
        }
        @ir.TArrayView(elem, _) => {
          let l = self.runtime_call(b, "运行库_数组视图长度", [coll], ty_i32(), meta)
          (elem, l)
        }
        @ir.TMap(key_ty, value_ty) => {
          let l = self.runtime_call(b, "运行库_映射长度", [coll], ty_i32(), meta)
          (@ir.TTuple([key_ty, value_ty]), l)
        }
        _ => {
          self.report(meta, "遍历循环暂不支持该集合类型。")
          (@ir.TRawPtr, self.int_const(b, ty_i32(), 0L))
        }
      }
      let idx_slot = b.add_slot(self.fresh("索引"), ty_i64(), true, false)
      let zero = self.int_const(b, ty_i64(), 0L)
      b.emit(instr_slot_write(idx_slot, zero))
      let cond_block = b.add_block(b.fresh_label("遍历条件"))
      let body_block = b.add_block(b.fresh_label("遍历体"))
      let step_block = b.add_block(b.fresh_label("遍历步"))
      let exit_block = b.add_block(b.fresh_label("遍历出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let idx_v = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx_v, idx_slot))
      let len64 = lower_coerce(self, b, len_val, b.value_ty(len_val), ty_i64(), meta)
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cmp, idx_v, len64))
      b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
      b.set_block(body_block)
      let elem_val = b.new_value(elem_ty)
      match coll_ty {
        @ir.TArray(_) => b.emit(instr_array_get(elem_val, coll, idx_v))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_get(elem_val, coll, idx_v))
        @ir.TText => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_text_code_unit_at(elem_val, coll, i32v))
        }
        @ir.TBytes => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_bytes_byte_at(elem_val, coll, i32v))
        }
        @ir.TStringView => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          let raw = self.runtime_call(
            b, "运行库_文本视图取码元", [coll, i32v], ty_i32(), meta,
          )
          let item = lower_coerce(
            self, b, raw, ty_i32(), elem_ty, meta,
          )
          let slot = b.add_slot(self.fresh("视图码元值"), elem_ty, true, false)
          b.emit(instr_slot_write(slot, item))
          b.emit(instr_slot_read(elem_val, slot))
        }
        @ir.TBytesView => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          let raw = self.runtime_call(
            b, "运行库_字节视图取字节", [coll, i32v], ty_i32(), meta,
          )
          let item = lower_coerce(self, b, raw, ty_i32(), elem_ty, meta)
          let slot = b.add_slot(self.fresh("视图字节值"), elem_ty, true, false)
          b.emit(instr_slot_write(slot, item))
          b.emit(instr_slot_read(elem_val, slot))
        }
        @ir.TArrayView(_, _) => {
          let raw = self.runtime_call(
            b, "运行库_数组视图取", [coll, idx_v], ty_i64(), meta,
          )
          let item = self.ty_from_i64_bits(b, raw, elem_ty, meta)
          let slot = b.add_slot(self.fresh("视图元素值"), elem_ty, true, false)
          b.emit(instr_slot_write(slot, item))
          b.emit(instr_slot_read(elem_val, slot))
        }
        @ir.TMap(key_ty, value_ty) => {
          let key_bits = self.runtime_call(
            b, "运行库_映射据索引键", [coll, idx_v], ty_i64(), meta,
          )
          let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
          let val_bits = self.runtime_call(
            b, "运行库_映射据索引值", [coll, idx_v], ty_i64(), meta,
          )
          let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
          b.emit(instr_tuple_new(elem_val, [key_val, val_val]))
        }
        _ => ()
      }
      let body_env = env.copy()
      let pat_test = self.lower_pattern_test(b, elem_val, elem_ty, pattern, meta)
      for bind in pat_test.1 {
        body_env.push({
          name: bind.name,
          slot: self.bind_pattern_slot(b, bind),
          ty: bind.ty,
          mutable: false,
        })
      }
      let body_ok = b.add_block(b.fresh_label("遍历匹配"))
      b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
      b.set_block(body_ok)
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      let idx2 = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx2, idx_slot))
      let one = self.int_const(b, ty_i64(), 1L)
      let next = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next, idx2, one))
      b.emit(instr_slot_write(idx_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::ForInPair(index_pattern, value_pattern, coll_expr, body) => {
      let (coll, coll_ty) = self.lower_expr(b, env, coll_expr, None)
      let (elem_ty, len_val) = match coll_ty {
        @ir.TArray(elem) => {
          let l = b.new_value(ty_i32())
          b.emit(instr_array_len(l, coll))
          (elem, l)
        }
        @ir.TFixedArray(elem, _) => {
          let l = b.new_value(ty_i32())
          b.emit(instr_fixed_array_len(l, coll))
          (elem, l)
        }
        @ir.TText => {
          let l = b.new_value(ty_i32())
          b.emit(instr_text_len(l, coll))
          (ty_i32(), l)
        }
        @ir.TBytes => {
          let l = b.new_value(ty_i32())
          b.emit(instr_bytes_len(l, coll))
          (ty_i32(), l)
        }
        @ir.TBytesView => {
          let l = self.runtime_call(b, "运行库_字节视图长度", [coll], ty_i32(), meta)
          (@ir.TInt(@ir.I8, @ir.Unsigned), l)
        }
        @ir.TArrayView(elem, _) => {
          let l = self.runtime_call(b, "运行库_数组视图长度", [coll], ty_i32(), meta)
          (elem, l)
        }
        @ir.TMap(_, value_ty) => {
          let l = self.runtime_call(b, "运行库_映射长度", [coll], ty_i32(), meta)
          (value_ty, l)
        }
        _ => {
          self.report(meta, "带索引遍历循环暂不支持该集合类型。")
          (@ir.TRawPtr, self.int_const(b, ty_i32(), 0L))
        }
      }
      let idx_slot = b.add_slot(self.fresh("索引"), ty_i64(), true, false)
      let zero = self.int_const(b, ty_i64(), 0L)
      b.emit(instr_slot_write(idx_slot, zero))
      let cond_block = b.add_block(b.fresh_label("遍历条件"))
      let body_block = b.add_block(b.fresh_label("遍历体"))
      let step_block = b.add_block(b.fresh_label("遍历步"))
      let exit_block = b.add_block(b.fresh_label("遍历出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let idx_v = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx_v, idx_slot))
      let len64 = lower_coerce(self, b, len_val, b.value_ty(len_val), ty_i64(), meta)
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cmp, idx_v, len64))
      b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
      b.set_block(body_block)
      let (elem_val, index_match_val, index_match_ty) = match coll_ty {
        @ir.TArray(_) => {
          let elem = b.new_value(elem_ty)
          b.emit(instr_array_get(elem, coll, idx_v))
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
        @ir.TFixedArray(_, _) => {
          let elem = b.new_value(elem_ty)
          b.emit(instr_fixed_array_get(elem, coll, idx_v))
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
        @ir.TText => {
          let elem = b.new_value(elem_ty)
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_text_code_unit_at(elem, coll, i32v))
          (elem, i32v, ty_i32())
        }
        @ir.TBytes => {
          let elem = b.new_value(elem_ty)
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_bytes_byte_at(elem, coll, i32v))
          (elem, i32v, ty_i32())
        }
        @ir.TBytesView => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          let raw = self.runtime_call(
            b, "运行库_字节视图取字节", [coll, i32v], ty_i32(), meta,
          )
          let elem = lower_coerce(self, b, raw, ty_i32(), elem_ty, meta)
          (elem, i32v, ty_i32())
        }
        @ir.TArrayView(_, _) => {
          let raw = self.runtime_call(
            b, "运行库_数组视图取", [coll, idx_v], ty_i64(), meta,
          )
          let elem = self.ty_from_i64_bits(b, raw, elem_ty, meta)
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
        @ir.TMap(key_ty, value_ty) => {
          let key_bits = self.runtime_call(
            b, "运行库_映射据索引键", [coll, idx_v], ty_i64(), meta,
          )
          let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
          let val_bits = self.runtime_call(
            b, "运行库_映射据索引值", [coll, idx_v], ty_i64(), meta,
          )
          let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
          (val_val, key_val, key_ty)
        }
        _ => {
          let elem = b.new_value(elem_ty)
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
      }
      let idx_test = self.lower_pattern_test(
        b, index_match_val, index_match_ty, index_pattern, meta,
      )
      let value_test_block = b.add_block(b.fresh_label("遍历匹配"))
      b.emit(instr_cond_jump(idx_test.0, value_test_block, [], step_block, []))
      b.set_block(value_test_block)
      let value_test = self.lower_pattern_test(
        b, elem_val, elem_ty, value_pattern, meta,
      )
      let body_ok = b.add_block(b.fresh_label("遍历体就绪"))
      b.emit(instr_cond_jump(value_test.0, body_ok, [], step_block, []))
      b.set_block(body_ok)
      let body_env = env.copy()
      for bind in idx_test.1 {
        body_env.push({
          name: bind.name,
          slot: self.bind_pattern_slot(b, bind),
          ty: bind.ty,
          mutable: false,
        })
      }
      for bind in value_test.1 {
        body_env.push({
          name: bind.name,
          slot: self.bind_pattern_slot(b, bind),
          ty: bind.ty,
          mutable: false,
        })
      }
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      let idx2 = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx2, idx_slot))
      let one = self.int_const(b, ty_i64(), 1L)
      let next = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next, idx2, one))
      b.emit(instr_slot_write(idx_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
    }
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

fn LowerCtx::lower_for_loop_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  state_loop : @sem.ForLoopExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => match expected {
      Some(found) => found
      None => @ir.TUnit
    }
  }
  let loop_env = env.copy()
  let binding_slots : Array[@ir.SlotId] = []
  let binding_tys : Array[Ty] = []
  for binding in state_loop.bindings {
    let (init_val, init_ty) = self.lower_expr(b, loop_env, binding.init, None)
    let slot = b.add_slot(self.fresh(binding.name), init_ty, true, false)
    b.emit(instr_slot_write(slot, init_val))
    binding_slots.push(slot)
    binding_tys.push(init_ty)
    loop_env.push({
      name: binding.name,
      slot,
      ty: init_ty,
      mutable: true,
    })
  }
  let cond_block = b.add_block(b.fresh_label("状态条件"))
  let body_block = b.add_block(b.fresh_label("状态体"))
  let step_block = b.add_block(b.fresh_label("状态步"))
  let normal_block = b.add_block(b.fresh_label("状态常出"))
  let exit_block = b.add_block(b.fresh_label("状态出"))
  let result_slot = if ty_equal(result_ty, @ir.TUnit) {
    @ir.SlotId::from_int(-1)
  } else {
    let slot = b.add_slot(self.fresh("状态结果"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  match state_loop.condition {
    Some(condition) => {
      let (cv, ct) = self.lower_expr(b, loop_env, condition, Some(@ir.TBool))
      let cond = lower_coerce(self, b, cv, ct, @ir.TBool, meta)
      b.emit(instr_cond_jump(cond, body_block, [], normal_block, []))
    }
    None => b.emit(instr_jump(body_block, []))
  }
  b.set_block(body_block)
  self.fold_contexts.push({
    acc_slots: binding_slots,
    acc_tys: binding_tys,
    continue_block: step_block,
    cleanup_depth: 0,
    label: state_loop.label,
  })
  let inner_loops = self.active_loops.copy()
  inner_loops.push({
    break_block: exit_block,
    continue_block: step_block,
    cleanup_depth: self.active_cleanup_depth,
    result_slot,
    result_ty,
    label: state_loop.label,
  })
  let loop_depth = self.active_cleanup_depth
  let body_env = loop_env.copy()
  self.lower_stmts_inner(b, body_env, state_loop.body.stmts, inner_loops, loop_depth)
  self.lower_loop_tail(b, body_env, state_loop.body.tail, inner_loops, loop_depth)
  if !b.current_terminated() {
    b.emit(instr_jump(step_block, []))
  }
  ignore(self.fold_contexts.pop())
  b.set_block(step_block)
  for step in state_loop.steps {
    let mut target_slot = @ir.SlotId::from_int(-1)
    let mut target_ty = @ir.TUnit
    for binding in state_loop.bindings {
      if binding.name == step.name {
        for i in 0..<binding_slots.length() {
          if state_loop.bindings[i].name == step.name {
            target_slot = binding_slots[i]
            target_ty = binding_tys[i]
          }
        }
      }
    }
    if !target_slot.is_valid() {
      self.report(step.meta, "循环步进目标“" + step.name + "”未定义。")
    } else {
      let (sv, st) = self.lower_expr(b, loop_env, step.value, Some(target_ty))
      let coerced = lower_coerce(self, b, sv, st, target_ty, step.meta)
      b.emit(instr_slot_write(target_slot, coerced))
    }
  }
  b.emit(instr_jump(cond_block, []))
  b.set_block(normal_block)
  match state_loop.else_block {
    Some(block) => {
      let (ev, et) = self.lower_block_value(
        b, loop_env.copy(), block, Some(result_ty), [], 0,
      )
      if result_slot >= 0 && !b.current_terminated() {
        let coerced = lower_coerce(self, b, ev, et, result_ty, meta)
        b.emit(instr_slot_write(result_slot, coerced))
      }
    }
    None => if result_slot >= 0 {
      let def = lower_default_value(self, b, result_ty, meta)
      b.emit(instr_slot_write(result_slot, def))
    }
  }
  if !b.current_terminated() {
    b.emit(instr_jump(exit_block, []))
  }
  b.set_block(exit_block)
  if result_slot < 0 {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}
