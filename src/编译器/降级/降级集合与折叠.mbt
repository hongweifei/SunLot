///|
/// 降级集合与折叠：数组展开、列表推导、集合长度/取项、折叠循环与迭代字面量。

fn LowerCtx::lower_array_spread_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lit : @sem.ArraySpreadLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  if lit.is_fixed {
    self.report(meta, "定长数组暂不支持展开字面量。")
  }
  // 目标类型为文本（或文本视图）时，`[..a, ..b]` 是文本拼接而不是建表。
  if expected is Some(@ir.TText) || expected is Some(@ir.TStringView) {
    let mut acc = self.text_constant(b, "")
    for element in lit.elements {
      let expr = match element {
        @sem.ArraySpreadElem::Item(found) => found
        @sem.ArraySpreadElem::Spread(found) => found
      }
      let (value, value_ty) = self.lower_expr(b, env, expr, Some(@ir.TText))
      let text = lower_coerce(self, b, value, value_ty, @ir.TText, meta)
      acc = self.runtime_call(b, "运行库_文本连接", [acc, text], @ir.TText, meta)
    }
    if expected is Some(@ir.TStringView) {
      let view = lower_coerce(self, b, acc, @ir.TText, @ir.TStringView, meta)
      return (view, @ir.TStringView)
    }
    return (acc, @ir.TText)
  }
  let mut elem_ty = match expected {
    Some(@ir.TArray(elem)) | Some(@ir.TFixedArray(elem, _)) => elem
    _ => @ir.TRawPtr
  }
  let slots : Array[@ir.SlotId] = []
  let slot_tys : Array[Ty] = []
  let is_spread : Array[Bool] = []
  let mut total_len = self.int_const(b, ty_i64(), 0L)
  for element in lit.elements {
    match element {
      @sem.ArraySpreadElem::Item(expr) => {
        let (value, value_ty) = self.lower_expr(b, env, expr, Some(elem_ty))
        if ty_equal(elem_ty, @ir.TRawPtr) {
          elem_ty = value_ty
        }
        let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
        let slot = b.add_slot(self.fresh("展开项"), elem_ty, true, false)
        b.emit(instr_slot_write(slot, coerced))
        slots.push(slot)
        slot_tys.push(elem_ty)
        is_spread.push(false)
        let one = self.int_const(b, ty_i64(), 1L)
        let next = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAdd, next, total_len, one))
        total_len = next
      }
      @sem.ArraySpreadElem::Spread(expr) => {
        let (raw_array, raw_ty) = self.lower_expr(b, env, expr, None)
        // 切片（数组视图）展开项先物化成数组再展开。
        let (array, array_ty) = match raw_ty {
          @ir.TArrayView(elem, _) => {
            let converted = self.runtime_call(
              b, "运行库_数组视图转数组", [raw_array], @ir.TRawPtr, meta,
            )
            let arr = lower_coerce(
              self, b, converted, @ir.TRawPtr, @ir.TArray(elem), meta,
            )
            (arr, @ir.TArray(elem))
          }
          _ => (raw_array, raw_ty)
        }
        let spread_elem = match array_ty {
          @ir.TArray(t) | @ir.TFixedArray(t, _) => t
          _ => {
            self.report(expr.meta, "数组展开项必须为数组类型。")
            @ir.TRawPtr
          }
        }
        if ty_equal(elem_ty, @ir.TRawPtr) {
          elem_ty = spread_elem
        }
        let slot = b.add_slot(self.fresh("展开数组"), array_ty, true, false)
        b.emit(instr_slot_write(slot, array))
        slots.push(slot)
        slot_tys.push(array_ty)
        is_spread.push(true)
        let len_val = b.new_value(ty_i32())
        match array_ty {
          @ir.TArray(_) => b.emit(instr_array_len(len_val, array))
          @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_len(len_val, array))
          _ => b.emit(instr_const_int(len_val, 0L))
        }
        let len64 = lower_coerce(self, b, len_val, ty_i32(), ty_i64(), meta)
        let next = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAdd, next, total_len, len64))
        total_len = next
      }
    }
  }
  let rty = @ir.TArray(elem_ty)
  let out = b.new_value(rty)
  b.emit(instr_array_new(out, total_len))
  let offset_slot = b.add_slot(self.fresh("展开偏移"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(offset_slot, zero))
  for i in 0..<slots.length() {
    let slot_ty = slot_tys[i]
    let value = b.new_value(slot_ty)
    b.emit(instr_slot_read(value, slots[i]))
    if is_spread[i] {
      let len_val = b.new_value(ty_i32())
      match slot_ty {
        @ir.TArray(_) => b.emit(instr_array_len(len_val, value))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_len(len_val, value))
        _ => b.emit(instr_const_int(len_val, 0L))
      }
      let len64 = lower_coerce(self, b, len_val, ty_i32(), ty_i64(), meta)
      let j_slot = b.add_slot(self.fresh("展开子索引"), ty_i64(), true, false)
      b.emit(instr_slot_write(j_slot, zero))
      let cond = b.add_block(b.fresh_label("展开子条件"))
      let body = b.add_block(b.fresh_label("展开子体"))
      let step = b.add_block(b.fresh_label("展开子步"))
      let exit = b.add_block(b.fresh_label("展开子出"))
      b.emit(instr_jump(cond, []))
      b.set_block(cond)
      let jv = b.new_value(ty_i64())
      b.emit(instr_slot_read(jv, j_slot))
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cmp, jv, len64))
      b.emit(instr_cond_jump(cmp, body, [], exit, []))
      b.set_block(body)
      let spread_elem = match slot_ty {
        @ir.TArray(t) | @ir.TFixedArray(t, _) => t
        _ => elem_ty
      }
      let raw_item = b.new_value(spread_elem)
      match slot_ty {
        @ir.TArray(_) => b.emit(instr_array_get(raw_item, value, jv))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_get(raw_item, value, jv))
        _ => ()
      }
      let item = lower_coerce(self, b, raw_item, spread_elem, elem_ty, meta)
      let off = b.new_value(ty_i64())
      b.emit(instr_slot_read(off, offset_slot))
      b.emit(instr_array_set(out, off, item))
      let one = self.int_const(b, ty_i64(), 1L)
      let next_off = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next_off, off, one))
      b.emit(instr_slot_write(offset_slot, next_off))
      b.emit(instr_jump(step, []))
      b.set_block(step)
      let jv2 = b.new_value(ty_i64())
      b.emit(instr_slot_read(jv2, j_slot))
      let next_j = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next_j, jv2, one))
      b.emit(instr_slot_write(j_slot, next_j))
      b.emit(instr_jump(cond, []))
      b.set_block(exit)
    } else {
      let off = b.new_value(ty_i64())
      b.emit(instr_slot_read(off, offset_slot))
      b.emit(instr_array_set(out, off, value))
      let one = self.int_const(b, ty_i64(), 1L)
      let next_off = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next_off, off, one))
      b.emit(instr_slot_write(offset_slot, next_off))
    }
  }
  (out, rty)
}

///|
/// 折叠循环以范围表达式为数据源：按边界生成计数循环。
///|
/// 折叠步进：按步进列表的顺序把各步进表达式的结果写回同名累加器。
/// 步进块位于循环体正常结束之后、索引推进之前，带值 `continue` 直接跳索引推进，
/// 因此只走一次步进；未列出的累加器保持原值。
fn LowerCtx::lower_fold_step_values(
  self : LowerCtx,
  b : FuncBuilder,
  fold : @sem.FoldLoopExpr,
  body_env : Array[LowerVar],
  acc_slots : Array[@ir.SlotId],
  acc_tys : Array[Ty],
  meta : @sem.NodeMeta,
) -> Unit {
  for step in fold.steps {
    let mut found = -1
    for k in 0..<fold.accumulators.length() {
      if found < 0 && fold.accumulators[k].name == step.name {
        found = k
      }
    }
    if found >= 0 && found < acc_slots.length() && found < acc_tys.length() {
      let (value, _) = self.lower_expr(b, body_env, step.value, None)
      let value2 = lower_coerce(self, b, value, b.value_ty(value), acc_tys[found], meta)
      b.emit(instr_slot_write(acc_slots[found], value2))
    }
  }
}

fn LowerCtx::lower_fold_range_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  fold : @sem.FoldLoopExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let range = match fold.source.kind {
    @sem.ExprKind::Range(r) => r
    _ => {
      self.report(meta, "范围折叠缺少范围表达式。")
      return (lower_default_value(self, b, @ir.TUnit, meta), @ir.TUnit)
    }
  }
  let start_expr = match range.start {
    Some(found) => found
    None => {
      self.report(meta, "范围折叠需要起始边界。")
      return (lower_default_value(self, b, @ir.TUnit, meta), @ir.TUnit)
    }
  }
  let end_expr = match range.end {
    Some(found) => found
    None => {
      self.report(meta, "范围折叠需要结束边界。")
      return (lower_default_value(self, b, @ir.TUnit, meta), @ir.TUnit)
    }
  }
  let start_ty = match self.infer_expr_type(env, start_expr) {
    Some(@ir.TInt(_, _) as t) => t
    _ => ty_i32()
  }
  let (sv, st) = self.lower_expr(b, env, start_expr, Some(start_ty))
  let start_val = lower_coerce(self, b, sv, st, start_ty, meta)
  let (ev, et) = self.lower_expr(b, env, end_expr, Some(start_ty))
  let end_val = lower_coerce(self, b, ev, et, start_ty, meta)
  let reverse = range.kind == @sem.RangeKind::ReverseExclusive ||
    range.kind == @sem.RangeKind::ReverseInclusive
  let initial = if range.kind == @sem.RangeKind::ReverseExclusive {
    let one = self.int_const(b, start_ty, 1L)
    let shifted = b.new_value(start_ty)
    b.emit(instr_int_bin(@ir.IntSub, shifted, start_val, one))
    shifted
  } else {
    start_val
  }
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => match expected {
      Some(found) => found
      None => @ir.TUnit
    }
  }
  let unit_result = ty_equal(result_ty, @ir.TUnit)
  let result_slot = if unit_result {
    @ir.SlotId::from_int(-1)
  } else {
    let slot = b.add_slot(self.fresh("折叠值"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  let break_block = b.add_block(b.fresh_label("折叠断"))
  let idx_slot = b.add_slot(self.fresh("折叠索引"), start_ty, true, false)
  b.emit(instr_slot_write(idx_slot, initial))
  let acc_slots : Array[@ir.SlotId] = []
  let acc_tys : Array[Ty] = []
  let loop_env = env.copy()
  for acc in fold.accumulators {
    let (init_val, init_ty) = self.lower_expr(b, loop_env, acc.init, None)
    let slot = b.add_slot(self.fresh(acc.name), init_ty, true, false)
    b.emit(instr_slot_write(slot, init_val))
    acc_slots.push(slot)
    acc_tys.push(init_ty)
    loop_env.push({ name: acc.name, slot, ty: init_ty, mutable: true })
  }
  let cond_block = b.add_block(b.fresh_label("折叠条件"))
  let body_block = b.add_block(b.fresh_label("折叠体"))
  let step_block = b.add_block(b.fresh_label("折叠步"))
  let exit_block = b.add_block(b.fresh_label("折叠出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let cur = b.new_value(start_ty)
  b.emit(instr_slot_read(cur, idx_slot))
  let pred = if reverse {
    @ir.PGreaterEqual
  } else if range.kind == @sem.RangeKind::Inclusive {
    @ir.PLessEqual
  } else {
    @ir.PLess
  }
  let cmp = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(pred, cmp, cur, end_val))
  b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
  b.set_block(body_block)
  let body_env = loop_env.copy()
  let item = b.new_value(start_ty)
  b.emit(instr_slot_read(item, idx_slot))
  let pat_value = if fold.indexed {
    let idx32 = lower_coerce(self, b, item, start_ty, ty_i32(), meta)
    let tuple_ty = @ir.TTuple([ty_i32(), start_ty])
    let tuple_val = b.new_value(tuple_ty)
    b.emit(instr_tuple_new(tuple_val, [idx32, item]))
    tuple_val
  } else {
    item
  }
  let pat_ty = if fold.indexed {
    @ir.TTuple([ty_i32(), start_ty])
  } else {
    start_ty
  }
  let pat_test = self.lower_pattern_test(b, pat_value, pat_ty, fold.pattern, meta)
  for bind in pat_test.1 {
    body_env.push({
      name: bind.name,
      slot: self.bind_pattern_slot(b, bind),
      ty: bind.ty,
      mutable: false,
    })
  }
  let body_ok = b.add_block(b.fresh_label("折叠匹配"))
  b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
  b.set_block(body_ok)
  self.fold_contexts.push({
    acc_slots,
    acc_tys,
    continue_block: step_block,
    cleanup_depth: 0,
    label: None,
  })
  let inner_loops = self.active_loops.copy()
  inner_loops.push({
    break_block,
    continue_block: step_block,
    cleanup_depth: self.active_cleanup_depth,
    result_slot,
    result_ty,
    label: None,
  })
  let loop_depth = self.active_cleanup_depth
  let _ = self.lower_block_value(
    b, body_env, fold.body, None, inner_loops, loop_depth,
  )
  ignore(self.fold_contexts.pop())
  let advance_block = b.add_block(b.fresh_label("折叠步进"))
  if !b.current_terminated() { b.emit(instr_jump(advance_block, [])) }
  b.set_block(advance_block)
  self.lower_fold_step_values(b, fold, body_env, acc_slots, acc_tys, meta)
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let cur2 = b.new_value(start_ty)
  b.emit(instr_slot_read(cur2, idx_slot))
  let one = self.int_const(b, start_ty, 1L)
  let next = b.new_value(start_ty)
  if reverse {
    b.emit(instr_int_bin(@ir.IntSub, next, cur2, one))
  } else {
    b.emit(instr_int_bin(@ir.IntAdd, next, cur2, one))
  }
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  match fold.else_block {
    Some(block) => {
      let (value, value_ty) = self.lower_block_value(
        b, loop_env, block, Some(result_ty), [], 0,
      )
      if !b.current_terminated() {
        if unit_result {
          b.emit(instr_jump(break_block, []))
        } else {
          let coerced = lower_coerce(self, b, value, value_ty, result_ty, meta)
          b.emit(instr_slot_write(result_slot, coerced))
          b.emit(instr_jump(break_block, []))
        }
      }
    }
    None => if !b.current_terminated() {
      b.emit(instr_jump(break_block, []))
    }
  }
  b.set_block(break_block)
  if unit_result {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}

fn LowerCtx::collection_len_i64(
  self : LowerCtx,
  b : FuncBuilder,
  coll : @ir.ValueId,
  coll_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match coll_ty {
    @ir.TMap(_, _) => {
      let len_i32 = self.runtime_call(b, "运行库_映射长度", [coll], ty_i32(), meta)
      lower_coerce(self, b, len_i32, ty_i32(), ty_i64(), meta)
    }
    _ => {
      let len = b.new_value(ty_i32())
      match coll_ty {
        @ir.TArray(_) => b.emit(instr_array_len(len, coll))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_len(len, coll))
        @ir.TText => b.emit(instr_text_len(len, coll))
        @ir.TBytes => b.emit(instr_bytes_len(len, coll))
        @ir.TStringView => {
          let l = self.runtime_call(b, "运行库_文本视图长度", [coll], ty_i32(), meta)
          b.emit(instr_convert(@ir.IntCast, len, l))
        }
        @ir.TBytesView => {
          let l = self.runtime_call(b, "运行库_字节视图长度", [coll], ty_i32(), meta)
          b.emit(instr_convert(@ir.IntCast, len, l))
        }
        @ir.TArrayView(_, _) => {
          let l = self.runtime_call(b, "运行库_数组视图长度", [coll], ty_i32(), meta)
          b.emit(instr_convert(@ir.IntCast, len, l))
        }
        _ => b.emit(instr_const_int(len, 0L))
      }
      lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
    }
  }
}

fn LowerCtx::collection_item_at(
  self : LowerCtx,
  b : FuncBuilder,
  coll : @ir.ValueId,
  coll_ty : Ty,
  index_i64 : @ir.ValueId,
  elem_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match coll_ty {
    @ir.TArray(_) => {
      let item = b.new_value(elem_ty)
      b.emit(instr_array_get(item, coll, index_i64))
      item
    }
    @ir.TFixedArray(_, _) => {
      let item = b.new_value(elem_ty)
      b.emit(instr_fixed_array_get(item, coll, index_i64))
      item
    }
    @ir.TText => {
      let idx32 = lower_coerce(self, b, index_i64, ty_i64(), ty_i32(), meta)
      let code = b.new_value(ty_i32())
      b.emit(instr_text_code_unit_at(code, coll, idx32))
      lower_coerce(self, b, code, ty_i32(), elem_ty, meta)
    }
    @ir.TBytes => {
      let idx32 = lower_coerce(self, b, index_i64, ty_i64(), ty_i32(), meta)
      let code = b.new_value(ty_i32())
      b.emit(instr_bytes_byte_at(code, coll, idx32))
      lower_coerce(self, b, code, ty_i32(), elem_ty, meta)
    }
    @ir.TStringView => {
      let idx32 = lower_coerce(self, b, index_i64, ty_i64(), ty_i32(), meta)
      let raw = self.runtime_call(
        b, "运行库_文本视图取码元", [coll, idx32], ty_i32(), meta,
      )
      lower_coerce(self, b, raw, ty_i32(), elem_ty, meta)
    }
    @ir.TBytesView => {
      let idx32 = lower_coerce(self, b, index_i64, ty_i64(), ty_i32(), meta)
      let raw = self.runtime_call(
        b, "运行库_字节视图取字节", [coll, idx32], ty_i32(), meta,
      )
      lower_coerce(self, b, raw, ty_i32(), elem_ty, meta)
    }
    @ir.TArrayView(_, _) => {
      let raw = self.runtime_call(
        b, "运行库_数组视图取", [coll, index_i64], ty_i64(), meta,
      )
      self.ty_from_i64_bits(b, raw, elem_ty, meta)
    }
    _ => lower_default_value(self, b, elem_ty, meta)
  }
}

///|
/// 把范围表达式按正反向与开闭区间边界展开为运行时数组，供列表推导复用统一遍历路径。
fn LowerCtx::lower_range_to_array(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  range : @sem.RangeExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let start_expr = match range.start {
    Some(found) => found
    None => {
      self.report(meta, "范围推导需要起始边界。")
      return (lower_default_value(self, b, @ir.TArray(@ir.TRawPtr), meta), @ir.TArray(@ir.TRawPtr))
    }
  }
  let end_expr = match range.end {
    Some(found) => found
    None => {
      self.report(meta, "范围推导需要结束边界。")
      return (lower_default_value(self, b, @ir.TArray(@ir.TRawPtr), meta), @ir.TArray(@ir.TRawPtr))
    }
  }
  let elem_ty = match self.infer_expr_type(env, start_expr) {
    Some(@ir.TInt(_, _) as t) => t
    _ => ty_i32()
  }
  let (sv, st) = self.lower_expr(b, env, start_expr, Some(elem_ty))
  let start_val = lower_coerce(self, b, sv, st, elem_ty, meta)
  let (ev, et) = self.lower_expr(b, env, end_expr, Some(elem_ty))
  let end_val = lower_coerce(self, b, ev, et, elem_ty, meta)
  let reverse = range.kind == @sem.RangeKind::ReverseExclusive ||
    range.kind == @sem.RangeKind::ReverseInclusive
  let initial = if range.kind == @sem.RangeKind::ReverseExclusive {
    let one = self.int_const(b, elem_ty, 1L)
    let shifted = b.new_value(elem_ty)
    b.emit(instr_int_bin(@ir.IntSub, shifted, start_val, one))
    shifted
  } else {
    start_val
  }
  let out_ty = @ir.TArray(elem_ty)
  let zero_len = self.int_const(b, ty_i64(), 0L)
  let out = b.new_value(out_ty)
  b.emit(instr_array_new(out, zero_len))
  let idx_slot = b.add_slot(self.fresh("范围索引"), elem_ty, true, false)
  b.emit(instr_slot_write(idx_slot, initial))
  let cond_block = b.add_block(b.fresh_label("范围条件"))
  let body_block = b.add_block(b.fresh_label("范围体"))
  let step_block = b.add_block(b.fresh_label("范围步"))
  let exit_block = b.add_block(b.fresh_label("范围出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let cur = b.new_value(elem_ty)
  b.emit(instr_slot_read(cur, idx_slot))
  let pred = if reverse {
    @ir.PGreaterEqual
  } else if range.kind == @sem.RangeKind::Inclusive {
    @ir.PLessEqual
  } else {
    @ir.PLess
  }
  let cmp = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(pred, cmp, cur, end_val))
  b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
  b.set_block(body_block)
  let item = b.new_value(elem_ty)
  b.emit(instr_slot_read(item, idx_slot))
  let word = self.value_to_word(b, item, elem_ty, meta)
  let _ = self.runtime_call(b, "运行库_数组压入", [out, word], @ir.TRawPtr, meta)
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let cur_step = b.new_value(elem_ty)
  b.emit(instr_slot_read(cur_step, idx_slot))
  let one = self.int_const(b, elem_ty, 1L)
  let next = b.new_value(elem_ty)
  if reverse {
    b.emit(instr_int_bin(@ir.IntSub, next, cur_step, one))
  } else {
    b.emit(instr_int_bin(@ir.IntAdd, next, cur_step, one))
  }
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (out, out_ty)
}

fn LowerCtx::lower_list_comprehension(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  comp : @sem.ListComprehensionExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let (src, src_ty) = match comp.source.kind {
    @sem.ExprKind::Range(range) =>
      self.lower_range_to_array(b, env, range, meta)
    _ => self.lower_expr(b, env, comp.source, None)
  }
  // 源码 `Map` 结构体没有按键值下标访问：先按 `iter` 适配并收集成 `(K, V)` 数组，
  // 再走数组的推导路径（与内建 `TMap` 分支同语义）。
  let mut source_was_map = false
  let (src, src_ty) = match self.source_map_struct_args(src_ty) {
    Some((map_key, map_value)) => {
      let pair_ty = @ir.TTuple([map_key, map_value])
      match self.lower_iter_adapter(b, env, src, src_ty, meta) {
        Some((iter_val, iter_ty)) =>
          match self.lower_iter_collect(
            b, iter_val, iter_ty, meta, Some(@ir.TArray(pair_ty)),
          ) {
            Some((arr, arr_ty)) => {
              source_was_map = true
              (arr, arr_ty)
            }
            None => (src, src_ty)
          }
        None => (src, src_ty)
      }
    }
    None => (src, src_ty)
  }
  let (elem_ty, bind_key_value) = if source_was_map {
    match src_ty {
      @ir.TArray(@ir.TTuple([key_ty, value_ty])) =>
        if comp.patterns.length() == 2 {
          (key_ty, true)
        } else {
          (@ir.TTuple([key_ty, value_ty]), false)
        }
      _ => (@ir.TRawPtr, false)
    }
  } else {
    match src_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) |
    @ir.TArrayView(elem, _) => (elem, false)
    @ir.TText => (@ir.TChar, false)
    @ir.TBytes => (@ir.TInt(@ir.I8, @ir.Unsigned), false)
    @ir.TStringView => (@ir.TChar, false)
    @ir.TBytesView => (@ir.TInt(@ir.I8, @ir.Unsigned), false)
    @ir.TMap(key, value) => {
      if comp.patterns.length() == 2 {
        (key, true)
      } else {
        (@ir.TTuple([key, value]), false)
      }
    }
      _ => {
      self.report(meta, "列表推导数据源必须为数组、定长数组、映射或文本。")
      (@ir.TRawPtr, false)
    }
    }
  }
  let body_ty = match expected {
    Some(@ir.TArray(elem)) => elem
    _ => match self.checked_type_of(meta) {
      Some(@ir.TArray(elem)) => elem
      _ => match self.checked_type_of(comp.body.meta) {
        Some(found) => found
        None => @ir.TRawPtr
      }
    }
  }
  let len64 = self.collection_len_i64(b, src, src_ty, meta)
  let out = b.new_value(@ir.TArray(body_ty))
  b.emit(instr_array_new(out, len64))
  let idx_slot = b.add_slot(self.fresh("推导索引"), ty_i64(), true, false)
  let count_slot = b.add_slot(self.fresh("推导计数"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_slot_write(idx_slot, zero))
  b.emit(instr_slot_write(count_slot, zero))
  let cond_block = b.add_block(b.fresh_label("推导条件"))
  let body_block = b.add_block(b.fresh_label("推导体"))
  let step_block = b.add_block(b.fresh_label("推导步"))
  let exit_block = b.add_block(b.fresh_label("推导出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let iv = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv, idx_slot))
  let cmp = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cmp, iv, len64))
  b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
  b.set_block(body_block)
  let body_env = env.copy()
  if bind_key_value {
    match src_ty {
      @ir.TMap(key_ty, value_ty) => {
        let key_bits = self.runtime_call(b, "运行库_映射据索引键", [src, iv], ty_i64(), meta)
        let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
        let val_bits = self.runtime_call(b, "运行库_映射据索引值", [src, iv], ty_i64(), meta)
        let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
        let first = self.lower_pattern_test(b, key_val, key_ty, comp.patterns[0], meta)
        let second = self.lower_pattern_test(b, val_val, value_ty, comp.patterns[1], meta)
        for bind in first.1 {
          body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
        }
        for bind in second.1 {
          body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
        }
        let _ = first.0
        let _ = second.0
      }
      @ir.TArray(@ir.TTuple([key_ty, value_ty])) => {
        let item = self.collection_item_at(
          b, src, src_ty, iv, @ir.TTuple([key_ty, value_ty]), meta,
        )
        let key_val = b.new_value(key_ty)
        b.emit(instr_tuple_get(key_val, item, 0))
        let val_val = b.new_value(value_ty)
        b.emit(instr_tuple_get(val_val, item, 1))
        let first = self.lower_pattern_test(b, key_val, key_ty, comp.patterns[0], meta)
        let second = self.lower_pattern_test(b, val_val, value_ty, comp.patterns[1], meta)
        for bind in first.1 {
          body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
        }
        for bind in second.1 {
          body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
        }
        let _ = first.0
        let _ = second.0
      }
      _ => ()
    }
  } else {
    let item = if src_ty is @ir.TMap(key_ty, value_ty) {
      let key_bits = self.runtime_call(b, "运行库_映射据索引键", [src, iv], ty_i64(), meta)
      let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
      let val_bits = self.runtime_call(b, "运行库_映射据索引值", [src, iv], ty_i64(), meta)
      let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
      let tuple_val = b.new_value(elem_ty)
      b.emit(instr_tuple_new(tuple_val, [key_val, val_val]))
      tuple_val
    } else {
      self.collection_item_at(b, src, src_ty, iv, elem_ty, meta)
    }
    let pat_test = self.lower_pattern_test(b, item, elem_ty, comp.patterns[0], meta)
    for bind in pat_test.1 {
      body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
    }
    let _ = pat_test.0
  }
  match comp.filter {
    Some(filter_expr) => {
      let (fv, ft) = self.lower_expr(b, body_env, filter_expr, Some(@ir.TBool))
      let fbool = lower_coerce(self, b, fv, ft, @ir.TBool, meta)
      let guard_ok = b.add_block(b.fresh_label("推导保留"))
      b.emit(instr_cond_jump(fbool, guard_ok, [], step_block, []))
      b.set_block(guard_ok)
    }
    None => ()
  }
  let (bv, bt) = self.lower_expr(b, body_env, comp.body, Some(body_ty))
  let bval = lower_coerce(self, b, bv, bt, body_ty, meta)
  let count = b.new_value(ty_i64())
  b.emit(instr_slot_read(count, count_slot))
  b.emit(instr_array_set(out, count, bval))
  let next_count = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_count, count, one))
  b.emit(instr_slot_write(count_slot, next_count))
  if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
  b.set_block(step_block)
  let iv2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv2, idx_slot))
  let next_i = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_i, iv2, one))
  b.emit(instr_slot_write(idx_slot, next_i))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let count_final = b.new_value(ty_i64())
  b.emit(instr_slot_read(count_final, count_slot))
  let zero2 = self.int_const(b, ty_i64(), 0L)
  let raw = self.runtime_call(
    b, "运行库_数组切片", [out, zero2, count_final], @ir.TRawPtr, meta,
  )
  let result = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TArray(body_ty), meta)
  match expected {
    Some(@ir.TEnum(id)) if lower_type_is_package_enum(self.enum_name_of(id), "moonbitlang/core/json", "Json") => {
      let json_ty = @ir.TEnum(id)
      let array = lower_coerce(
        self, b, result, @ir.TArray(body_ty), @ir.TArray(json_ty), meta,
      )
      let tag = match self.ctor_tag.get("Array") {
        Some(found) => found
        None => 0
      }
      let wrapped = b.new_value(json_ty)
      b.emit(instr_enum_new(wrapped, id, tag, [array]))
      (wrapped, json_ty)
    }
    _ => (result, @ir.TArray(body_ty))
  }
}

fn LowerCtx::bind_pattern_slot_read(
  self : LowerCtx,
  b : FuncBuilder,
  item : PatternBind,
) -> PatternSlotBind {
  let slot = b.add_slot(self.fresh(item.name), item.ty, true, false)
  b.emit(instr_slot_write(slot, item.value))
  { name: item.name, slot, ty: item.ty }
}

fn LowerCtx::bind_pattern_slot(
  self : LowerCtx,
  b : FuncBuilder,
  bind : PatternBind,
) -> @ir.SlotId {
  let _ = self
  let slot = b.add_slot(b.fresh_label("绑定"), bind.ty, true, false)
  b.emit(instr_slot_write(slot, bind.value))
  slot
}

fn LowerCtx::lower_fold_loop_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  fold : @sem.FoldLoopExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  if fold.source.kind is @sem.ExprKind::Range(_) {
    return self.lower_fold_range_expr(b, env, fold, meta, expected)
  }
  let (src, src_ty) = self.lower_expr(b, env, fold.source, None)
  // 源码集合结构体（如 `Map`、`SortedSet`）没有直接展开路径：按 `iter` 适配成
  // `Iter[...]`，再由下方闭包路径统一展开（与 `for-in`、列表推导一致）。
  let directly_supported = match src_ty {
    @ir.TArray(_) | @ir.TFixedArray(_, _) | @ir.TArrayView(_, _) |
    @ir.TText | @ir.TStringView | @ir.TBytes | @ir.TBytesView |
    @ir.TMap(_, _) | @ir.TInt(_, _) | @ir.TFunc(_, _, _) => true
    @ir.TStruct(id) => self.iter_struct_elems.get(id) is Some(_)
    _ => false
  }
  let (src, src_ty) = if directly_supported {
    (src, src_ty)
  } else {
    match self.lower_iter_adapter(b, env, src, src_ty, meta) {
      Some((iter_val, iter_ty)) => (iter_val, iter_ty)
      None => (src, src_ty)
    }
  }
  // 结构体迭代器（`Iter[T]`）取出 `f` 槽闭包后走同一条迭代折叠路径。
  let (src, src_ty) = match src_ty {
    @ir.TStruct(id) => match self.iter_struct_elems.get(id) {
      Some(elem) => {
        let closure_ty = @ir.TFunc([], @ir.TOption(elem), [])
        let closure = b.new_value(closure_ty)
        b.emit(instr_struct_get(closure, src, 0))
        (closure, closure_ty)
      }
      None => (src, src_ty)
    }
    _ => (src, src_ty)
  }
  match src_ty {
    @ir.TFunc([], @ir.TOption(elem_ty), _) => {
      let acc_slots : Array[@ir.SlotId] = []
      let acc_tys : Array[Ty] = []
      let loop_env = env.copy()
      for acc in fold.accumulators {
        let (init_val, init_ty) = self.lower_expr(b, loop_env, acc.init, None)
        let slot = b.add_slot(self.fresh(acc.name), init_ty, true, false)
        b.emit(instr_slot_write(slot, init_val))
        acc_slots.push(slot)
        acc_tys.push(init_ty)
        loop_env.push({ name: acc.name, slot, ty: init_ty, mutable: true })
      }
      let cond_block = b.add_block(b.fresh_label("迭代条件"))
      let step_block = b.add_block(b.fresh_label("迭代步"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let option_ty = @ir.TOption(elem_ty)
      let option_val = b.new_value(option_ty)
      b.emit(instr_call_indirect(src, [], option_val))
      let some_block = b.add_block(b.fresh_label("迭代有值"))
      let none_block = b.add_block(b.fresh_label("迭代无值"))
      b.emit(instr_branch_error(option_val, some_block, none_block))
      b.set_block(some_block)
      let item = b.new_value(elem_ty)
      b.emit(instr_unwrap_normal(item, option_val))
      let body_env = loop_env.copy()
      let pat_test = self.lower_pattern_test(b, item, elem_ty, fold.pattern, meta)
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
      self.fold_contexts.push({
        acc_slots,
        acc_tys,
        continue_block: step_block,
        cleanup_depth: 0,
        label: None,
      })
      let result_ty = match self.checked_type_of(meta) {
        Some(found) => found
        None => match expected {
          Some(found) => found
          None => @ir.TUnit
        }
      }
      let unit_result = ty_equal(result_ty, @ir.TUnit)
      let result_slot = if unit_result {
        @ir.SlotId::from_int(-1)
      } else {
        let slot = b.add_slot(self.fresh("折叠值"), result_ty, true, false)
        let init = lower_default_value(self, b, result_ty, meta)
        b.emit(instr_slot_write(slot, init))
        slot
      }
      let break_block = b.add_block(b.fresh_label("迭代断"))
      let inner_loops = self.active_loops.copy()
      inner_loops.push({
        break_block: break_block,
        continue_block: step_block,
        cleanup_depth: self.active_cleanup_depth,
        result_slot,
        result_ty,
        label: None,
      })
      let loop_depth = self.active_cleanup_depth
      self.lower_stmts_inner(b, body_env, fold.body.stmts, inner_loops, loop_depth)
      self.lower_loop_tail(b, body_env, fold.body.tail, inner_loops, loop_depth)
      ignore(self.fold_contexts.pop())
      let advance_block = b.add_block(b.fresh_label("迭代步进"))
      if !b.current_terminated() { b.emit(instr_jump(advance_block, [])) }
      b.set_block(advance_block)
      self.lower_fold_step_values(b, fold, body_env, acc_slots, acc_tys, meta)
      b.emit(instr_jump(step_block, []))
      b.set_block(step_block)
      b.emit(instr_jump(cond_block, []))
      // 自然结束（迭代器耗尽）走 `nobreak` 块；`break 值` 已写入结果槽并跳到断点块。
      b.set_block(none_block)
      match fold.else_block {
        Some(block) => {
          let (value, value_ty) = self.lower_block_value(
            b, loop_env, block, Some(result_ty), [], 0,
          )
          if !b.current_terminated() {
            if unit_result {
              b.emit(instr_jump(break_block, []))
            } else {
              let coerced = lower_coerce(self, b, value, value_ty, result_ty, meta)
              b.emit(instr_slot_write(result_slot, coerced))
              b.emit(instr_jump(break_block, []))
            }
          }
        }
        None => if !b.current_terminated() {
          b.emit(instr_jump(break_block, []))
        }
      }
      b.set_block(break_block)
      if unit_result {
        return (-1, @ir.TUnit)
      }
      let out = b.new_value(result_ty)
      b.emit(instr_slot_read(out, result_slot))
      return (out, result_ty)
    }
    _ => ()
  }
  let elem_ty = match src_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) => elem
    @ir.TArrayView(elem, _) => elem
    @ir.TInt(_, _) => @ir.TInt(@ir.I32, @ir.Signed)
    @ir.TText => @ir.TChar
    @ir.TStringView => @ir.TChar
    @ir.TBytes => @ir.TInt(@ir.I8, @ir.Unsigned)
    @ir.TBytesView => @ir.TInt(@ir.I8, @ir.Unsigned)
    @ir.TMap(key, value) => @ir.TTuple([key, value])
    _ => {
      self.report(meta, "折叠循环数据源必须为数组、定长数组、数组视图、映射或文本。")
      @ir.TRawPtr
    }
  }
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => match expected {
      Some(found) => found
      None => @ir.TUnit
    }
  }
  let unit_result = ty_equal(result_ty, @ir.TUnit)
  let result_slot = if unit_result {
    @ir.SlotId::from_int(-1)
  } else {
    let slot = b.add_slot(self.fresh("折叠值"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  let break_block = b.add_block(b.fresh_label("折叠断"))
  let len64 = self.collection_len_i64(b, src, src_ty, meta)
  let acc_slots : Array[@ir.SlotId] = []
  let acc_tys : Array[Ty] = []
  let loop_env = env.copy()
  for acc in fold.accumulators {
    let (init_val, init_ty) = self.lower_expr(b, loop_env, acc.init, None)
    let slot = b.add_slot(self.fresh(acc.name), init_ty, true, false)
    b.emit(instr_slot_write(slot, init_val))
    acc_slots.push(slot)
    acc_tys.push(init_ty)
    loop_env.push({ name: acc.name, slot, ty: init_ty, mutable: true })
  }
  let idx_slot = b.add_slot(self.fresh("折叠索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("折叠条件"))
  let body_block = b.add_block(b.fresh_label("折叠体"))
  let step_block = b.add_block(b.fresh_label("折叠步"))
  let exit_block = b.add_block(b.fresh_label("折叠出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let iv = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv, idx_slot))
  let cmp = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cmp, iv, len64))
  b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
  b.set_block(body_block)
  let body_env = loop_env.copy()
  let item = if src_ty is @ir.TMap(key_ty, value_ty) {
    let key_bits = self.runtime_call(b, "运行库_映射据索引键", [src, iv], ty_i64(), meta)
    let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
    let val_bits = self.runtime_call(b, "运行库_映射据索引值", [src, iv], ty_i64(), meta)
    let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
    let tuple_val = b.new_value(elem_ty)
    b.emit(instr_tuple_new(tuple_val, [key_val, val_val]))
    tuple_val
  } else {
    self.collection_item_at(b, src, src_ty, iv, elem_ty, meta)
  }
  let (pat_value, pat_ty) = match src_ty {
    @ir.TMap(_, _) => (item, elem_ty)
    _ => if fold.indexed {
      let idx_i32 = lower_coerce(self, b, iv, ty_i64(), ty_i32(), meta)
      let tuple_ty = @ir.TTuple([ty_i32(), elem_ty])
      let tuple_val = b.new_value(tuple_ty)
      b.emit(instr_tuple_new(tuple_val, [idx_i32, item]))
      (tuple_val, tuple_ty)
    } else {
      (item, elem_ty)
    }
  }
  let pat_test = self.lower_pattern_test(b, pat_value, pat_ty, fold.pattern, meta)
  for bind in pat_test.1 {
    body_env.push({
      name: bind.name,
      slot: self.bind_pattern_slot(b, bind),
      ty: bind.ty,
      mutable: false,
    })
  }
  let body_ok = b.add_block(b.fresh_label("折叠匹配"))
  b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
  b.set_block(body_ok)
  self.fold_contexts.push({
    acc_slots,
    acc_tys,
    continue_block: step_block,
    cleanup_depth: 0,
    label: None,
  })
  let inner_loops = self.active_loops.copy()
  inner_loops.push({
    break_block: break_block,
    continue_block: step_block,
    cleanup_depth: self.active_cleanup_depth,
    result_slot: result_slot,
    result_ty: result_ty,
    label: None,
  })
  let loop_depth = self.active_cleanup_depth
  let _ = self.lower_block_value(
    b, body_env, fold.body, None, inner_loops, loop_depth,
  )
  ignore(self.fold_contexts.pop())
  let advance_block = b.add_block(b.fresh_label("折叠步进"))
  if !b.current_terminated() { b.emit(instr_jump(advance_block, [])) }
  b.set_block(advance_block)
  self.lower_fold_step_values(b, fold, body_env, acc_slots, acc_tys, meta)
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let iv2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv2, idx_slot))
  let one = self.int_const(b, ty_i64(), 1L)
  let next_i = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_i, iv2, one))
  b.emit(instr_slot_write(idx_slot, next_i))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  match fold.else_block {
    Some(block) => {
      let (value, value_ty) = self.lower_block_value(
        b, loop_env, block, Some(result_ty), [], 0,
      )
      if !b.current_terminated() {
        if unit_result {
          b.emit(instr_jump(break_block, []))
        } else {
          let coerced = lower_coerce(self, b, value, value_ty, result_ty, meta)
          b.emit(instr_slot_write(result_slot, coerced))
          b.emit(instr_jump(break_block, []))
        }
      }
    }
    None => if !b.current_terminated() {
      b.emit(instr_jump(break_block, []))
    }
  }
  b.set_block(break_block)
  if unit_result {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}

fn LowerCtx::lower_iter_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  elements : Array[@sem.Expr],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let from_checked = match self.checked_type_of(meta) {
    Some(ty) => self.iter_elem_of_ty(ty)
    None => None
  }
  let elem_ty = match from_checked {
    Some(e) => e
    None => match expected {
      Some(ty) => match self.iter_elem_of_ty(ty) {
        Some(e) => e
        None => @ir.TRawPtr
      }
      None => @ir.TRawPtr
    }
  }
  if elements.length() > 0 {
    self.report(meta, "非空迭代字面量的降级尚未实现。")
  }
  let option_ty = @ir.TOption(elem_ty)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let name = self.fresh("迭代字面量")
  let stub = {
    ..new_function(name, "sunlot_" + name, @ir.CInternal),
    ret_ty: option_ty,
  }
  stub.params.push({ name: "环境", slot: 0, ty: @ir.TRawPtr })
  let index = self.module.add_function(stub)
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  ignore(cb.add_param("环境", @ir.TRawPtr))
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_return(none))
  self.module.replace_function(index, cb.finish())
  let env_ptr = lower_default_value(self, b, @ir.TRawPtr, meta)
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, index, env_ptr))
  self.wrap_iter_closure(b, closure_val, elem_ty, meta)
}
