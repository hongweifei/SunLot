///|
/// 降级内建辅助：值与字转换、闭包调用、序列高阶操作与可选分支构造。

///|
/// 将中间表示值转换为 64 位原始字，用于运行库数组等接口。
fn LowerCtx::value_to_word(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match value_ty {
    @ir.TInt(@ir.I64, _) => value
    @ir.TInt(_, signedness) => {
      let wide = b.new_value(ty_i64())
      b.emit(instr_convert(
        if signedness is @ir.Signed { @ir.IntExtend } else { @ir.IntZext },
        wide, value,
      ))
      wide
    }
    @ir.TChar => {
      let wide = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.IntZext, wide, value))
      wide
    }
    @ir.TBool => self.lower_bool_int64(b, value)
    @ir.TFloat(_) => {
      // 任意值载荷按运行库约定保存数值的整数形态：装箱时转换为长整数，
      // 拆箱时再转换回双精度，与动态运算的数值分派保持一致。
      let bits = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.FloatToInt, bits, value))
      bits
    }
    @ir.TUnit => self.int_const(b, ty_i64(), 0L)
    _ => {
      if is_managed(value_ty) {
        let raw = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, raw, value))
        let word = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.PtrToInt, word, raw))
        word
      } else {
        lower_coerce(self, b, value, value_ty, ty_i64(), meta)
      }
    }
  }
}

///|
/// 将 64 位原始字恢复为目标中间表示类型。
fn LowerCtx::word_to_value(
  self : LowerCtx,
  b : FuncBuilder,
  word : @ir.ValueId,
  target_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match target_ty {
    @ir.TInt(@ir.I64, _) => word
    @ir.TInt(width, _) => {
      let narrow = b.new_value(@ir.TInt(width, @ir.Signed))
      b.emit(instr_convert(@ir.IntTrunc, narrow, word))
      lower_coerce(self, b, narrow, @ir.TInt(width, @ir.Signed), target_ty, meta)
    }
    @ir.TChar => {
      let small = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.IntTrunc, small, word))
      lower_coerce(self, b, small, ty_i32(), @ir.TChar, meta)
    }
    @ir.TBool => {
      let zero = self.int_const(b, ty_i64(), 0L)
      let flag = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PNotEqual, flag, word, zero))
      flag
    }
    @ir.TFloat(@ir.F64) => {
      let out = b.new_value(@ir.TFloat(@ir.F64))
      b.emit(instr_convert(@ir.IntToFloat, out, word))
      out
    }
    @ir.TFloat(@ir.F32) => {
      let narrow = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.IntTrunc, narrow, word))
      let out = b.new_value(@ir.TFloat(@ir.F32))
      b.emit(instr_convert(@ir.Bitcast, out, narrow))
      out
    }
    _ => {
      if is_managed(target_ty) {
        let raw = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.IntToPtr, raw, word))
        let out = b.new_value(target_ty)
        b.emit(instr_convert(@ir.PtrToRef, out, raw))
        out
      } else {
        lower_coerce(self, b, word, ty_i64(), target_ty, meta)
      }
    }
  }
}

///|
/// 对按下标读取的容器统一生成“越界为无值”的可选结果。
fn LowerCtx::lower_get_option(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  runtime_name : String,
  index : @ir.ValueId,
  index_ty : Ty,
  len32 : @ir.ValueId,
  elem_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let idx32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
  let zero = self.int_const(b, ty_i32(), 0L)
  let non_negative = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, non_negative, idx32, zero))
  let below_len = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, below_len, idx32, len32))
  let in_bounds = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, in_bounds, non_negative, below_len))
  let option_ty = @ir.TOption(elem_ty)
  let slot = b.add_slot(self.fresh("取元素结果"), option_ty, true, false)
  let some_block = b.add_block(b.fresh_label("取元素有"))
  let none_block = b.add_block(b.fresh_label("取元素无"))
  let merge = b.add_block(b.fresh_label("取元素合"))
  b.emit(instr_cond_jump(in_bounds, some_block, [], none_block, []))
  b.set_block(some_block)
  let idx64 = lower_coerce(self, b, idx32, ty_i32(), ty_i64(), meta)
  let raw = self.runtime_call(b, runtime_name, [receiver, idx64], ty_i64(), meta)
  let value = self.ty_from_i64_bits(b, raw, elem_ty, meta)
  let some = self.lower_option_some(b, value, option_ty, meta)
  b.emit(instr_slot_write(slot, some))
  b.emit(instr_jump(merge, []))
  b.set_block(none_block)
  let none = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(slot, none))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(option_ty)
  b.emit(instr_slot_read(out, slot))
  (out, option_ty)
}

///|
/// 取数组类方法的返回元素类型。
fn LowerCtx::method_result_elem_type(
  self : LowerCtx,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> Ty? {
  match expected {
    Some(@ir.TArray(elem)) => Some(elem)
    _ => match self.checked_type_of(meta) {
      Some(@ir.TArray(elem)) => Some(elem)
      _ => None
    }
  }
}

///|
/// 取可选参数实参；支持标签与位置写法。
fn call_optional_arg(
  call : @sem.CallExpr,
  label_name : String,
  positional_index : Int,
) -> @sem.Expr? {
  for i in 0..<call.args.length() {
    if i < call.arg_labels.length() {
      match call.arg_labels[i] {
        Some(label) => if label == label_name {
          return Some(call.args[i])
        }
        None => ()
      }
    }
  }
  if positional_index < call.args.length() {
    Some(call.args[positional_index])
  } else {
    None
  }
}

///|
/// 调用闭包值并返回结果。
fn LowerCtx::call_closure_value(
  self : LowerCtx,
  b : FuncBuilder,
  callee : @ir.ValueId,
  callee_ty : Ty,
  args : Array[@ir.ValueId],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match callee_ty {
    @ir.TFunc(_, ret_ty, errors) => {
      if errors.length() > 0 {
        let result_ty = @ir.TErrorResult(ret_ty, errors)
        let result = b.new_value(result_ty)
        b.emit(instr_call_indirect(callee, args, result))
        return (result, result_ty)
      }
      if ty_equal(ret_ty, @ir.TUnit) {
        b.emit(instr_call_indirect(callee, args, @ir.ValueId::from_int(-1)))
        return (@ir.ValueId::from_int(-1), @ir.TUnit)
      }
      let result = b.new_value(ret_ty)
      b.emit(instr_call_indirect(callee, args, result))
      (result, ret_ty)
    }
    _ => {
      self.report(meta, "调用目标不是函数值。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

///|
/// 对数组或字节序列执行 map。
fn LowerCtx::sequence_elem_type(
  self : LowerCtx,
  input_ty : Ty,
) -> Ty {
  let _ = self
  match input_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) | @ir.TArrayView(elem, _) => elem
    @ir.TStringView => @ir.TInt(@ir.I16, @ir.Unsigned)
    @ir.TBytes | @ir.TBytesView => @ir.TInt(@ir.I8, @ir.Unsigned)
    @ir.TText => @ir.TChar
    _ => @ir.TRawPtr
  }
}

fn LowerCtx::lower_sequence_map(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  input_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let elem_ty = self.sequence_elem_type(input_ty)
  let result_elem = match self.method_result_elem_type(meta, expected) {
    Some(found) => found
    None => @ir.TRawPtr
  }
  let closure_arg = if call.args.length() > 0 { Some(call.args[0]) } else { None }
  let closure_expected : Ty = @ir.TFunc([elem_ty], result_elem, [])
  let (closure_val, closure_ty) = match closure_arg {
    Some(expr) => self.lower_expr(b, env, expr, Some(closure_expected))
    None => {
      self.report(meta, "映射方法需要一个函数实参。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  let actual_elem = match closure_ty {
    @ir.TFunc(_, ret, _) => if ty_equal(result_elem, @ir.TRawPtr) { ret } else { result_elem }
    _ => result_elem
  }
  let len64 = self.collection_len_i64(b, receiver, input_ty, meta)
  let out_ty = @ir.TArray(actual_elem)
  let out = b.new_value(out_ty)
  b.emit(instr_array_new(out, len64))
  let idx_slot = b.add_slot(self.fresh("映射索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("映射条件"))
  let body_block = b.add_block(b.fresh_label("映射体"))
  let step_block = b.add_block(b.fresh_label("映射步"))
  let exit_block = b.add_block(b.fresh_label("映射出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let elem = self.collection_item_at(b, receiver, input_ty, idx, elem_ty, meta)
  let (mapped, mapped_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [elem], meta,
  )
  let coerced = lower_coerce(self, b, mapped, mapped_ty, actual_elem, meta)
  b.emit(instr_array_set(out, idx, coerced))
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (out, out_ty)
}

///|
/// 对数组执行 filter。
fn LowerCtx::lower_array_filter(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  elem_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let input_ty = b.value_ty(receiver)
  let _ = expected
  let closure_expected : Ty = @ir.TFunc([elem_ty], @ir.TBool, [])
  let (closure_val, closure_ty) = if call.args.length() > 0 {
    self.lower_expr(b, env, call.args[0], Some(closure_expected))
  } else {
    self.report(meta, "过滤方法需要一个函数实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let out_ty = @ir.TArray(elem_ty)
  let out = b.new_value(out_ty)
  let zero_len = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_new(out, zero_len))
  let len64 = self.collection_len_i64(b, receiver, input_ty, meta)
  let idx_slot = b.add_slot(self.fresh("过滤索引"), ty_i64(), true, false)
  b.emit(instr_slot_write(idx_slot, zero_len))
  let cond_block = b.add_block(b.fresh_label("过滤条件"))
  let body_block = b.add_block(b.fresh_label("过滤体"))
  let append_block = b.add_block(b.fresh_label("过滤留"))
  let next_block = b.add_block(b.fresh_label("过滤下"))
  let step_block = b.add_block(b.fresh_label("过滤步"))
  let exit_block = b.add_block(b.fresh_label("过滤出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let elem = self.collection_item_at(b, receiver, input_ty, idx, elem_ty, meta)
  let (pred, pred_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [elem], meta,
  )
  let pred_bool = lower_coerce(self, b, pred, pred_ty, @ir.TBool, meta)
  b.emit(instr_cond_jump(pred_bool, append_block, [], next_block, []))
  b.set_block(append_block)
  let word = self.value_to_word(b, elem, elem_ty, meta)
  let _ = self.runtime_call(
    b, "运行库_数组压入", [out, word], @ir.TRawPtr, meta,
  )
  b.emit(instr_jump(next_block, []))
  b.set_block(next_block)
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let _ = expected
  (out, out_ty)
}

///|
/// 对数组执行 all。
fn LowerCtx::lower_array_all(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  elem_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let input_ty = b.value_ty(receiver)
  let closure_expected : Ty = @ir.TFunc([elem_ty], @ir.TBool, [])
  let (closure_val, closure_ty) = if call.args.length() > 0 {
    self.lower_expr(b, env, call.args[0], Some(closure_expected))
  } else {
    self.report(meta, "全称方法需要一个函数实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let result_slot = b.add_slot(self.fresh("全称结果"), @ir.TBool, true, false)
  let yes = self.bool_const(b, true)
  b.emit(instr_slot_write(result_slot, yes))
  let len64 = self.collection_len_i64(b, receiver, input_ty, meta)
  let idx_slot = b.add_slot(self.fresh("全称索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("全称条件"))
  let body_block = b.add_block(b.fresh_label("全称体"))
  let step_block = b.add_block(b.fresh_label("全称步"))
  let false_block = b.add_block(b.fresh_label("全称假"))
  let exit_block = b.add_block(b.fresh_label("全称出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let elem = self.collection_item_at(b, receiver, input_ty, idx, elem_ty, meta)
  let (pred, pred_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [elem], meta,
  )
  let pred_bool = lower_coerce(self, b, pred, pred_ty, @ir.TBool, meta)
  b.emit(instr_cond_jump(pred_bool, step_block, [], false_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(false_block)
  let no = self.bool_const(b, false)
  b.emit(instr_slot_write(result_slot, no))
  b.emit(instr_jump(exit_block, []))
  b.set_block(exit_block)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out, result_slot))
  (out, @ir.TBool)
}

///|
/// 构造可选值分支结果。
fn LowerCtx::lower_option_branch(
  self : LowerCtx,
  b : FuncBuilder,
  cond : Int,
  some_value : Int,
  some_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let option_ty = @ir.TOption(some_ty)
  let slot = b.add_slot(self.fresh("可选结果"), option_ty, true, false)
  let yes_block = b.add_block(b.fresh_label("可选有"))
  let no_block = b.add_block(b.fresh_label("可选无"))
  let merge = b.add_block(b.fresh_label("可选合"))
  b.emit(instr_cond_jump(cond, yes_block, [], no_block, []))
  b.set_block(yes_block)
  let wrapped = self.lower_option_some(b, some_value, option_ty, meta)
  b.emit(instr_slot_write(slot, wrapped))
  b.emit(instr_jump(merge, []))
  b.set_block(no_block)
  let none = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(slot, none))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(option_ty)
  b.emit(instr_slot_read(out, slot))
  (out, option_ty)
}

///|
/// 降低 `Array::makei(length, f)`：按长度分配数组并逐下标调用生成函数。
fn LowerCtx::lower_array_makei_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let result_ty = match expected {
    Some(@ir.TArray(_) as t) => t
    _ => match self.checked_type_of(meta) {
      Some(@ir.TArray(_) as t) => t
      _ => @ir.TArray(@ir.TRawPtr)
    }
  }
  let elem_ty = match result_ty {
    @ir.TArray(elem) => elem
    _ => @ir.TRawPtr
  }
  if call.args.length() != 2 {
    self.report(meta, "按索引生成数组需要长度与函数两个实参。")
    return (lower_default_value(self, b, result_ty, meta), result_ty)
  }
  let (len_raw, len_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
  let len32 = lower_coerce(self, b, len_raw, len_ty, ty_i32(), meta)
  let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
  let closure_expected : Ty = @ir.TFunc([ty_i32()], elem_ty, [])
  let (closure_val, closure_ty) = self.lower_expr(
    b, env, call.args[1], Some(closure_expected),
  )
  let out = b.new_value(result_ty)
  b.emit(instr_array_new(out, len64))
  let idx_slot = b.add_slot(self.fresh("生成索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("生成条件"))
  let body_block = b.add_block(b.fresh_label("生成体"))
  let step_block = b.add_block(b.fresh_label("生成步"))
  let exit_block = b.add_block(b.fresh_label("生成出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let idx32 = lower_coerce(self, b, idx, ty_i64(), ty_i32(), meta)
  let (item, item_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [idx32], meta,
  )
  let coerced = lower_coerce(self, b, item, item_ty, elem_ty, meta)
  b.emit(instr_array_set(out, idx, coerced))
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (out, result_ty)
}

///|
/// 构造以零为初始索引的序列迭代闭包：按需取下一项并推进索引。
fn LowerCtx::make_indexed_iterator_closure(
  self : LowerCtx,
  b : FuncBuilder,
  coll : @ir.ValueId,
  coll_ty : Ty,
  elem_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let option_ty = @ir.TOption(elem_ty)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let box_ty = @ir.TArray(ty_i64())
  let env_ty = @ir.TTuple([coll_ty, box_ty])
  let name = self.fresh("序列迭代")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_raw = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_raw, env_slot))
  let env_tuple = lower_coerce(self, cb, env_raw, @ir.TRawPtr, env_ty, meta)
  let coll_env = cb.new_value(coll_ty)
  cb.emit(instr_tuple_get(coll_env, env_tuple, 0))
  let box_env = cb.new_value(box_ty)
  cb.emit(instr_tuple_get(box_env, env_tuple, 1))
  let zero64 = self.int_const(cb, ty_i64(), 0L)
  let idx = cb.new_value(ty_i64())
  cb.emit(instr_array_get(idx, box_env, zero64))
  let len64 = self.collection_len_i64(cb, coll_env, coll_ty, meta)
  let cond = cb.new_value(@ir.TBool)
  cb.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  let some_block = cb.add_block(cb.fresh_label("序列有"))
  let none_block = cb.add_block(cb.fresh_label("序列无"))
  let merge = cb.add_block(cb.fresh_label("序列合"))
  let slot = cb.add_slot(self.fresh("序列项"), option_ty, true, false)
  cb.emit(instr_cond_jump(cond, some_block, [], none_block, []))
  cb.set_block(some_block)
  let item = self.collection_item_at(cb, coll_env, coll_ty, idx, elem_ty, meta)
  let some = self.lower_option_some(cb, item, option_ty, meta)
  cb.emit(instr_slot_write(slot, some))
  let one64 = self.int_const(cb, ty_i64(), 1L)
  let next = cb.new_value(ty_i64())
  cb.emit(instr_int_bin(@ir.IntAdd, next, idx, one64))
  cb.emit(instr_array_set(box_env, zero64, next))
  cb.emit(instr_jump(merge, []))
  cb.set_block(none_block)
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_slot_write(slot, none))
  cb.emit(instr_jump(merge, []))
  cb.set_block(merge)
  let out = cb.new_value(option_ty)
  cb.emit(instr_slot_read(out, slot))
  cb.emit(instr_return(out))
  let func_index = self.module.add_function(cb.finish())
  let box = b.new_value(box_ty)
  let one64 = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_array_new(box, one64))
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_set(box, zero64, zero64))
  let env_tuple = b.new_value(env_ty)
  b.emit(instr_tuple_new(env_tuple, [coll, box]))
  let env_ptr = lower_coerce(self, b, env_tuple, env_ty, @ir.TRawPtr, meta)
  let result = b.new_value(iter_ty)
  b.emit(instr_closure_new(result, func_index, env_ptr))
  (result, iter_ty)
}

///|
/// 取序列元素类型（与集合遍历/模式保持一致）。
fn LowerCtx::iterator_elem_type(self : LowerCtx, ty : Ty) -> Ty {
  let _ = self
  match ty {
    @ir.TArray(e) | @ir.TFixedArray(e, _) | @ir.TArrayView(e, _) => e
    @ir.TText => @ir.TChar
    @ir.TBytes => @ir.TInt(@ir.I8, @ir.Unsigned)
    @ir.TStringView => @ir.TInt(@ir.I16, @ir.Unsigned)
    @ir.TBytesView => @ir.TInt(@ir.I8, @ir.Unsigned)
    _ => @ir.TRawPtr
  }
}

///|
/// 顺序比较两值是否相等（数字按数值，文本按内容，其余按引用字比较）。
fn LowerCtx::lower_scalar_equal(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match ty {
    @ir.TText => self.runtime_call(b, "运行库_文本相等", [left, right], @ir.TBool, meta)
    @ir.TStringView => self.runtime_call(b, "运行库_文本视图相等", [left, right], @ir.TBool, meta)
    @ir.TBytes => self.runtime_call(b, "运行库_字节串相等", [left, right], @ir.TBool, meta)
    @ir.TBytesView => self.runtime_call(b, "运行库_字节视图相等", [left, right], @ir.TBool, meta)
    @ir.TFloat(_) => {
      let out = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PEqual, out, left, right))
      out
    }
    @ir.TBool => {
      let both_true = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, both_true, left, right))
      let nl = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(nl, left))
      let nr = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(nr, right))
      let both_false = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, both_false, nl, nr))
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, out, both_true, both_false))
      out
    }
    _ => {
      match ty {
        @ir.TInt(_, _) | @ir.TChar => {
          let out = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PEqual, out, left, right))
          out
        }
        _ => {
          let lp = lower_coerce(self, b, left, ty, @ir.TRawPtr, meta)
          let rp = lower_coerce(self, b, right, ty, @ir.TRawPtr, meta)
          let li = lower_coerce(self, b, lp, @ir.TRawPtr, ty_i64(), meta)
          let ri = lower_coerce(self, b, rp, @ir.TRawPtr, ty_i64(), meta)
          let out = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PEqual, out, li, ri))
          out
        }
      }
    }
  }
}

///|
/// 降低序列包含判定：逐个比较元素，命中即真。
fn LowerCtx::lower_sequence_contains(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let elem_ty = self.iterator_elem_type(rv_ty)
  if call.args.length() < 1 {
    self.report(meta, "包含方法需要一个目标实参。")
    return Some((self.bool_const(b, false), @ir.TBool))
  }
  let (rhs, rhs_ty) = self.lower_expr(b, env, call.args[0], Some(elem_ty))
  let target = lower_coerce(self, b, rhs, rhs_ty, elem_ty, meta)
  let len64 = self.collection_len_i64(b, receiver, rv_ty, meta)
  let idx_slot = b.add_slot(self.fresh("包含索引"), ty_i64(), true, false)
  let result_slot = b.add_slot(self.fresh("包含结果"), @ir.TBool, true, false)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero64))
  b.emit(instr_slot_write(result_slot, self.bool_const(b, false)))
  let cond_block = b.add_block(b.fresh_label("包含条件"))
  let body_block = b.add_block(b.fresh_label("包含体"))
  let hit_block = b.add_block(b.fresh_label("包含命中"))
  let step_block = b.add_block(b.fresh_label("包含步"))
  let exit_block = b.add_block(b.fresh_label("包含出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let item = self.collection_item_at(b, receiver, rv_ty, idx, elem_ty, meta)
  let eq = self.lower_scalar_equal(b, item, target, elem_ty, meta)
  b.emit(instr_cond_jump(eq, hit_block, [], step_block, []))
  b.set_block(hit_block)
  b.emit(instr_slot_write(result_slot, self.bool_const(b, true)))
  b.emit(instr_jump(exit_block, []))
  b.set_block(step_block)
  let one64 = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one64))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out, result_slot))
  let _ = expected
  Some((out, @ir.TBool))
}

///|
/// 构造映射按插入顺序迭代的闭包（键值元组）。
fn LowerCtx::lower_map_iter(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  key_ty : Ty,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let pair_ty = @ir.TTuple([key_ty, value_ty])
  let option_ty = @ir.TOption(pair_ty)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let box_ty = @ir.TArray(ty_i64())
  let env_ty = @ir.TTuple([@ir.TMap(key_ty, value_ty), box_ty])
  let name = self.fresh("映射迭代")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_raw = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_raw, env_slot))
  let env_tuple = lower_coerce(self, cb, env_raw, @ir.TRawPtr, env_ty, meta)
  let map_env = cb.new_value(@ir.TMap(key_ty, value_ty))
  cb.emit(instr_tuple_get(map_env, env_tuple, 0))
  let box_env = cb.new_value(box_ty)
  cb.emit(instr_tuple_get(box_env, env_tuple, 1))
  let zero64 = self.int_const(cb, ty_i64(), 0L)
  let idx = cb.new_value(ty_i64())
  cb.emit(instr_array_get(idx, box_env, zero64))
  let len32 = self.runtime_call(cb, "运行库_映射长度", [map_env], ty_i32(), meta)
  let len64 = lower_coerce(self, cb, len32, ty_i32(), ty_i64(), meta)
  let cond = cb.new_value(@ir.TBool)
  cb.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  let some_block = cb.add_block(cb.fresh_label("映射有"))
  let none_block = cb.add_block(cb.fresh_label("映射无"))
  let merge = cb.add_block(cb.fresh_label("映射合"))
  let slot = cb.add_slot(self.fresh("映射项"), option_ty, true, false)
  cb.emit(instr_cond_jump(cond, some_block, [], none_block, []))
  cb.set_block(some_block)
  let key_bits = self.runtime_call(cb, "运行库_映射据索引键", [map_env, idx], ty_i64(), meta)
  let val_bits = self.runtime_call(cb, "运行库_映射据索引值", [map_env, idx], ty_i64(), meta)
  let key_val = self.ty_from_i64_bits(cb, key_bits, key_ty, meta)
  let val_val = self.ty_from_i64_bits(cb, val_bits, value_ty, meta)
  let pair = cb.new_value(pair_ty)
  cb.emit(instr_tuple_new(pair, [key_val, val_val]))
  let some = self.lower_option_some(cb, pair, option_ty, meta)
  cb.emit(instr_slot_write(slot, some))
  let one64 = self.int_const(cb, ty_i64(), 1L)
  let next = cb.new_value(ty_i64())
  cb.emit(instr_int_bin(@ir.IntAdd, next, idx, one64))
  cb.emit(instr_array_set(box_env, zero64, next))
  cb.emit(instr_jump(merge, []))
  cb.set_block(none_block)
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_slot_write(slot, none))
  cb.emit(instr_jump(merge, []))
  cb.set_block(merge)
  let out = cb.new_value(option_ty)
  cb.emit(instr_slot_read(out, slot))
  cb.emit(instr_return(out))
  let func_index = self.module.add_function(cb.finish())
  let box = b.new_value(box_ty)
  let one64 = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_array_new(box, one64))
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_set(box, zero64, zero64))
  let env_tuple = b.new_value(env_ty)
  b.emit(instr_tuple_new(env_tuple, [receiver, box]))
  let env_ptr = lower_coerce(self, b, env_tuple, env_ty, @ir.TRawPtr, meta)
  let result = b.new_value(iter_ty)
  b.emit(instr_closure_new(result, func_index, env_ptr))
  (result, iter_ty)
}

///|
/// 降低迭代器物化：`Iter::to_array` / `collect`。
fn LowerCtx::lower_iter_collect(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  rv_ty : Ty,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let elem_ty = match rv_ty {
    @ir.TFunc([], @ir.TOption(elem), _) => elem
    _ => return None
  }
  let result_elem = match self.method_result_elem_type(meta, expected) {
    Some(found) => found
    None => elem_ty
  }
  let out_ty = @ir.TArray(result_elem)
  let out = b.new_value(out_ty)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_new(out, zero64))
  let cond_block = b.add_block(b.fresh_label("迭代条件"))
  let body_block = b.add_block(b.fresh_label("迭代体"))
  let exit_block = b.add_block(b.fresh_label("迭代出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let (opt_val, _) = self.call_closure_value(b, receiver, rv_ty, [], meta)
  let option_ty = @ir.TOption(elem_ty)
  b.emit(instr_branch_error(opt_val, body_block, exit_block))
  b.set_block(body_block)
  let item = b.new_value(elem_ty)
  b.emit(instr_unwrap_normal(item, opt_val))
  let coerced = lower_coerce(self, b, item, elem_ty, result_elem, meta)
  let word = self.value_to_word(b, coerced, result_elem, meta)
  let _ = self.runtime_call(
    b, "运行库_数组压入", [out, word], @ir.TRawPtr, meta,
  )
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let _ = option_ty
  Some((out, out_ty))
}
