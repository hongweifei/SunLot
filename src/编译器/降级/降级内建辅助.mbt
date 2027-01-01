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
      // 通用容器的字槽保存浮点 IEEE 位模式，与读回 ty_from_i64_bits 保持统一。
      match value_ty {
        @ir.TFloat(@ir.F32) => {
          let bits = b.new_value(ty_i32())
          b.emit(instr_convert(@ir.Bitcast, bits, value))
          let wide = b.new_value(ty_i64())
          b.emit(instr_convert(@ir.IntZext, wide, bits))
          wide
        }
        _ => {
          let bits = b.new_value(ty_i64())
          b.emit(instr_convert(@ir.Bitcast, bits, value))
          bits
        }
      }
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
      b.emit(instr_convert(@ir.Bitcast, out, word))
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
    @ir.TStruct(id) => match self.iter_struct_elems.get(id) {
      Some(elem) => {
        let closure_ty = @ir.TFunc([], @ir.TOption(elem), [])
        let closure = b.new_value(closure_ty)
        b.emit(instr_struct_get(closure, callee, 0))
        self.call_closure_value(b, closure, closure_ty, args, meta)
      }
      None => {
        self.report(meta, "调用目标不是函数值。")
        (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
      }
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
    None => if call.args.length() > 0 {
      match self.checked_type_of(call.args[0].meta) {
        Some(@ir.TFunc(_, ret, _)) if !ty_equal(ret, @ir.TRawPtr) => ret
        _ => @ir.TRawPtr
      }
    } else {
      @ir.TRawPtr
    }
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
/// 对序列逐元素调用回调并丢弃结果。
fn LowerCtx::lower_sequence_each(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  input_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let elem_ty = self.sequence_elem_type(input_ty)
  let closure_expected : Ty = @ir.TFunc([elem_ty], @ir.TUnit, [])
  let (closure_val, closure_ty) = if call.args.length() > 0 {
    self.lower_expr(b, env, call.args[0], Some(closure_expected))
  } else {
    self.report(meta, "遍历回调方法需要一个函数实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let len64 = self.collection_len_i64(b, receiver, input_ty, meta)
  let idx_slot = b.add_slot(self.fresh("遍历回调索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("遍历回调条件"))
  let body_block = b.add_block(b.fresh_label("遍历回调体"))
  let step_block = b.add_block(b.fresh_label("遍历回调步"))
  let exit_block = b.add_block(b.fresh_label("遍历回调出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let elem = self.collection_item_at(b, receiver, input_ty, idx, elem_ty, meta)
  let (_, _) = self.call_closure_value(
    b, closure_val, closure_ty, [elem], meta,
  )
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (-1, @ir.TUnit)
}

///|
/// 按元素折叠：累加初值与闭包由实参给出，逐元素调用闭包并把结果作为新的累加值。
fn LowerCtx::lower_sequence_fold(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  input_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let (acc_init, acc_init_ty) = if call.args.length() > 0 {
    self.lower_expr(b, env, call.args[0], expected)
  } else {
    self.report(meta, "折叠方法需要一个累加初值实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let result_ty = match expected {
    Some(t) => t
    None => acc_init_ty
  }
  let elem_ty = self.sequence_elem_type(input_ty)
  let closure_expected : Ty = @ir.TFunc([result_ty, elem_ty], result_ty, [])
  let (closure_val, closure_ty) = if call.args.length() > 1 {
    self.lower_expr(b, env, call.args[1], Some(closure_expected))
  } else {
    self.report(meta, "折叠方法需要一个函数实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let acc_slot = b.add_slot(self.fresh("折叠累加"), result_ty, true, false)
  b.emit(instr_slot_write(acc_slot, acc_init))
  let len64 = self.collection_len_i64(b, receiver, input_ty, meta)
  let idx_slot = b.add_slot(self.fresh("折叠索引"), ty_i64(), true, false)
  b.emit(instr_slot_write(idx_slot, self.int_const(b, ty_i64(), 0L)))
  let cond_block = b.add_block(b.fresh_label("折叠条件"))
  let body_block = b.add_block(b.fresh_label("折叠体"))
  let step_block = b.add_block(b.fresh_label("折叠步"))
  let exit_block = b.add_block(b.fresh_label("折叠出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let acc = b.new_value(result_ty)
  b.emit(instr_slot_read(acc, acc_slot))
  let elem = self.collection_item_at(b, receiver, input_ty, idx, elem_ty, meta)
  let (next_acc, next_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [acc, elem], meta,
  )
  let coerced = lower_coerce(self, b, next_acc, next_ty, result_ty, meta)
  b.emit(instr_slot_write(acc_slot, coerced))
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let next_idx = b.new_value(ty_i64())
  b.emit(instr_int_bin(
    @ir.IntAdd, next_idx, idx, self.int_const(b, ty_i64(), 1L),
  ))
  b.emit(instr_slot_write(idx_slot, next_idx))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let result = b.new_value(result_ty)
  b.emit(instr_slot_read(result, acc_slot))
  (result, result_ty)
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
/// 降低内建按索引生成数组调用：统一处理限定名与语义内建分派。
fn LowerCtx::lower_array_makei_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let call : @sem.CallExpr = {
    callee: @sem.Expr::{ kind: @sem.ExprKind::Var(""), meta },
    args,
    arg_labels: [],
    arg_optionals: [],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
  self.lower_array_makei_call(b, env, call, meta, expected)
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
    Some(@ir.TFixedArray(_, _) as t) => t
    _ => match self.checked_type_of(meta) {
      Some(@ir.TArray(_) as t) => t
      Some(@ir.TFixedArray(_, _) as t) => t
      _ => @ir.TArray(@ir.TRawPtr)
    }
  }
  let elem_ty = match result_ty {
    @ir.TArray(elem) => elem
    @ir.TFixedArray(elem, _) => elem
    _ => @ir.TRawPtr
  }
  let is_fixed = match result_ty {
    @ir.TFixedArray(_, _) => true
    _ => false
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
  if is_fixed {
    b.emit(instr_fixed_array_new(out, len64))
  } else {
    b.emit(instr_array_new(out, len64))
  }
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
  if is_fixed {
    b.emit(instr_fixed_array_set(out, idx, coerced))
  } else {
    b.emit(instr_array_set(out, idx, coerced))
  }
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
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, func_index, env_ptr))
  let iter_elem = match option_ty {
    @ir.TOption(e) => e
    _ => @ir.TRawPtr
  }
  self.wrap_iter_closure(b, closure_val, iter_elem, meta)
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
        @ir.TOption(inner) =>
          self.lower_option_value_equal(b, left, right, inner, meta)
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
/// 将字符序列按顺序拼接为文本。
fn LowerCtx::lower_char_sequence_to_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let len64 = self.collection_len_i64(b, value, value_ty, meta)
  let empty_idx = self.module.add_constant(@ir.CText(""))
  let empty = b.new_value(@ir.TText)
  b.emit(instr_const_text(empty, empty_idx))
  let acc_slot = b.add_slot(self.fresh("字符拼接"), @ir.TText, true, false)
  b.emit(instr_slot_write(acc_slot, empty))
  let idx_slot = b.add_slot(self.fresh("字符下标"), ty_i64(), true, false)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero64))
  let cond_block = b.add_block(b.fresh_label("字符条件"))
  let body_block = b.add_block(b.fresh_label("字符体"))
  let step_block = b.add_block(b.fresh_label("字符步"))
  let exit_block = b.add_block(b.fresh_label("字符出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let cur = b.new_value(ty_i64())
  b.emit(instr_slot_read(cur, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, cur, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let index = b.new_value(ty_i64())
  b.emit(instr_slot_read(index, idx_slot))
  let item = self.collection_item_at(
    b, value, value_ty, index, @ir.TChar, meta,
  )
  let piece = self.runtime_call(
    b, "运行库_字符转文本", [item], @ir.TText, meta,
  )
  let acc = b.new_value(@ir.TText)
  b.emit(instr_slot_read(acc, acc_slot))
  let next_text = self.runtime_call(
    b, "运行库_文本连接", [acc, piece], @ir.TText, meta,
  )
  b.emit(instr_slot_write(acc_slot, next_text))
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let cur_step = b.new_value(ty_i64())
  b.emit(instr_slot_read(cur_step, idx_slot))
  let one64 = self.int_const(b, ty_i64(), 1L)
  let next_idx = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_idx, cur_step, one64))
  b.emit(instr_slot_write(idx_slot, next_idx))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let out = b.new_value(@ir.TText)
  b.emit(instr_slot_read(out, acc_slot))
  (out, @ir.TText)
}

///|
/// 把文本视图按 Unicode 码点解码为字符数组。
fn LowerCtx::lower_string_view_to_char_array(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let len32 = self.runtime_call(
    b, "运行库_文本视图长度", [receiver], ty_i32(), meta,
  )
  let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
  let out_ty = @ir.TArray(@ir.TChar)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  let out = b.new_value(out_ty)
  b.emit(instr_array_new(out, zero64))
  let idx_slot = b.add_slot(self.fresh("字符下标"), ty_i64(), true, false)
  b.emit(instr_slot_write(idx_slot, zero64))
  let cond_block = b.add_block(b.fresh_label("解码条件"))
  let body_block = b.add_block(b.fresh_label("解码体"))
  let exit_block = b.add_block(b.fresh_label("解码出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let cur = b.new_value(ty_i64())
  b.emit(instr_slot_read(cur, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, cur, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let index = b.new_value(ty_i64())
  b.emit(instr_slot_read(index, idx_slot))
  let raw = self.runtime_call(
    b, "运行库_文本视图迭代字符", [receiver, index], ty_i64(), meta,
  )
  let code = lower_coerce(self, b, raw, ty_i64(), @ir.TChar, meta)
  let word = self.value_to_word(b, code, @ir.TChar, meta)
  let _ = self.runtime_call(
    b, "运行库_数组压入", [out, word], @ir.TRawPtr, meta,
  )
  let limit = self.int_const(b, ty_i64(), 65535L)
  let pair = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, pair, raw, limit))
  let one64 = self.int_const(b, ty_i64(), 1L)
  let two64 = self.int_const(b, ty_i64(), 2L)
  let step = self.lower_choose_value(
    b, pair, two64, one64, ty_i64(), meta,
  )
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, index, step))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (out, out_ty)
}

///|
/// 在序列中查找首个相等元素，返回其下标可选值。
fn LowerCtx::lower_sequence_search(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let elem_ty = self.iterator_elem_type(rv_ty)
  if call.args.length() < 1 {
    self.report(meta, "搜索方法需要一个目标实参。")
    return (lower_default_value(self, b, @ir.TOption(ty_i32()), meta), @ir.TOption(ty_i32()))
  }
  let (rhs, rhs_ty) = self.lower_expr(b, env, call.args[0], Some(elem_ty))
  let target = lower_coerce(self, b, rhs, rhs_ty, elem_ty, meta)
  let len64 = self.collection_len_i64(b, receiver, rv_ty, meta)
  let option_ty = @ir.TOption(ty_i32())
  let result_slot = b.add_slot(self.fresh("搜索下标"), option_ty, true, false)
  let idx_slot = b.add_slot(self.fresh("搜索索引"), ty_i64(), true, false)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero64))
  let cond_block = b.add_block(b.fresh_label("搜索条件"))
  let body_block = b.add_block(b.fresh_label("搜索体"))
  let hit_block = b.add_block(b.fresh_label("搜索命中"))
  let step_block = b.add_block(b.fresh_label("搜索步"))
  let miss_block = b.add_block(b.fresh_label("搜索未命中"))
  let exit_block = b.add_block(b.fresh_label("搜索出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], miss_block, []))
  b.set_block(body_block)
  let cur = b.new_value(ty_i64())
  b.emit(instr_slot_read(cur, idx_slot))
  let item = self.collection_item_at(
    b, receiver, rv_ty, cur, elem_ty, meta,
  )
  let eq = self.lower_scalar_equal(b, item, target, elem_ty, meta)
  b.emit(instr_cond_jump(eq, hit_block, [], step_block, []))
  b.set_block(hit_block)
  let cur_hit = b.new_value(ty_i64())
  b.emit(instr_slot_read(cur_hit, idx_slot))
  let idx32 = lower_coerce(self, b, cur_hit, ty_i64(), ty_i32(), meta)
  let found = self.lower_option_some(b, idx32, option_ty, meta)
  b.emit(instr_slot_write(result_slot, found))
  b.emit(instr_jump(exit_block, []))
  b.set_block(step_block)
  let cur_step = b.new_value(ty_i64())
  b.emit(instr_slot_read(cur_step, idx_slot))
  let one64 = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, cur_step, one64))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(miss_block)
  let none = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(result_slot, none))
  b.emit(instr_jump(exit_block, []))
  b.set_block(exit_block)
  let out = b.new_value(option_ty)
  b.emit(instr_slot_read(out, result_slot))
  (out, option_ty)
}

///|
/// 降低 `FixedArray::from_array(view)`：按视图长度分配定长表并逐项复制。
fn LowerCtx::lower_fixed_array_from_view(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let result_ty = match expected {
    Some(@ir.TFixedArray(_, _) as t) => t
    _ => match self.checked_type_of(meta) {
      Some(@ir.TFixedArray(_, _) as t) => t
      _ => @ir.TFixedArray(@ir.TRawPtr, 0)
    }
  }
  let elem_ty = match result_ty {
    @ir.TFixedArray(elem, _) => elem
    _ => @ir.TRawPtr
  }
  if call.args.length() != 1 {
    self.report(meta, "从视图构造定长表需要一个实参。")
    return (lower_default_value(self, b, result_ty, meta), result_ty)
  }
  let (view_raw, view_raw_ty) = self.lower_expr(b, env, call.args[0], None)
  let view_ty = @ir.TArrayView(elem_ty, @ir.ViewReadOnly)
  let view = lower_coerce(self, b, view_raw, view_raw_ty, view_ty, meta)
  let len = self.runtime_call(b, "运行库_数组视图长度", [view], ty_i32(), meta)
  let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
  // 运行库的定长表新建返回地址，先按原始指针取值再强制成目标定长表类型。
  let 新建 = self.runtime_call(
    b, "运行库_定长数组新建", [len64], @ir.TRawPtr, meta,
  )
  let out = lower_coerce(self, b, 新建, @ir.TRawPtr, result_ty, meta)
  let idx_slot = b.add_slot(self.fresh("复制索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("复制条件"))
  let body_block = b.add_block(b.fresh_label("复制体"))
  let step_block = b.add_block(b.fresh_label("复制步"))
  let exit_block = b.add_block(b.fresh_label("复制出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let raw = self.runtime_call(
    b, "运行库_数组视图取", [view, idx], ty_i64(), meta,
  )
  let item = self.ty_from_i64_bits(b, raw, elem_ty, meta)
  b.emit(instr_fixed_array_set(out, idx, item))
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
/// 降低 String::from_array 字符视图转文本。
fn LowerCtx::lower_static_string_from_array(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 1 {
    self.report(meta, "String::from_array 需要一个字符序列实参。")
    return (lower_default_value(self, b, @ir.TText, meta), @ir.TText)
  }
  let view_ty = @ir.TArrayView(@ir.TChar, @ir.ViewReadOnly)
  let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], Some(view_ty))
  let view = lower_coerce(self, b, arg, arg_ty, view_ty, meta)
  self.lower_char_sequence_to_text(b, view, view_ty, meta)
}

///|
/// 降低 String::from_iter 字符迭代器转文本。
fn LowerCtx::lower_static_string_from_iter(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 1 {
    self.report(meta, "String::from_iter 需要一个字符迭代器实参。")
    return (lower_default_value(self, b, @ir.TText, meta), @ir.TText)
  }
  // `Iter[Char]` 是结构体迭代器（`iter_value_ty`），不再是旧的闭包表示。
  let iter_ty = self.iter_value_ty(@ir.TChar)
  let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], Some(iter_ty))
  let iter_val = lower_coerce(self, b, arg, arg_ty, iter_ty, meta)
  match self.lower_iter_collect(b, iter_val, iter_ty, meta, Some(@ir.TArray(@ir.TChar))) {
    Some((array, array_ty)) =>
      self.lower_char_sequence_to_text(b, array, array_ty, meta)
    None => (lower_default_value(self, b, @ir.TText, meta), @ir.TText)
  }
}

///|
/// 降低 ReadOnlyArray/ArrayView 的 from_array 视图构造。
fn LowerCtx::lower_static_view_from_array(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 1 {
    self.report(meta, "ArrayView::from_array 需要一个数组实参。")
    return (lower_default_value(self, b, @ir.TArrayView(@ir.TRawPtr, @ir.ViewReadOnly), meta), @ir.TArrayView(@ir.TRawPtr, @ir.ViewReadOnly))
  }
  let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], None)
  let elem_ty = match arg_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) | @ir.TArrayView(elem, _) => elem
    _ => match expected {
      Some(@ir.TArrayView(elem, _)) => elem
      _ => @ir.TRawPtr
    }
  }
  let view_ty = @ir.TArrayView(elem_ty, @ir.ViewReadOnly)
  let view = lower_coerce(self, b, arg, arg_ty, view_ty, meta)
  (view, view_ty)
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
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, func_index, env_ptr))
  let iter_elem = match option_ty {
    @ir.TOption(e) => e
    _ => @ir.TRawPtr
  }
  self.wrap_iter_closure(b, closure_val, iter_elem, meta)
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
  let elem_ty = match self.iter_elem_of_ty(rv_ty) {
    Some(elem) => elem
    None => return None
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


///|
/// 文本或文本视图的源文本对象：视图直接读取源字段，不物化切片。
fn LowerCtx::lower_text_owner(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match value_ty {
    @ir.TText => value
    @ir.TStringView => {
      let view_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, view_ptr, value))
      let source_word = lower_view_word(
        self, b, view_ptr, self.module.layout.view_source_offset(), meta,
      )
      let source_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, source_ptr, source_word))
      let source_text = b.new_value(@ir.TText)
      b.emit(instr_convert(@ir.PtrToRef, source_text, source_ptr))
      source_text
    }
    _ => value
  }
}

///|
/// 读取文本视图起始偏移（长整数）。
fn LowerCtx::lower_text_view_base(
  self : LowerCtx,
  b : FuncBuilder,
  view : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let view_ptr = b.new_value(@ir.TRawPtr)
  b.emit(instr_convert(@ir.RefToPtr, view_ptr, view))
  lower_view_word(
    self, b, view_ptr, self.module.layout.view_start_offset(), meta,
  )
}

///|
/// 读取文本视图结束偏移（长整数）。
fn LowerCtx::lower_text_view_end_word(
  self : LowerCtx,
  b : FuncBuilder,
  view : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let view_ptr = b.new_value(@ir.TRawPtr)
  b.emit(instr_convert(@ir.RefToPtr, view_ptr, view))
  lower_view_word(
    self, b, view_ptr, self.module.layout.view_end_offset(), meta,
  )
}

///|
/// 键是否为按文本内容比较的类型。
fn lower_key_is_text_like(key_ty : Ty) -> Bool {
  match key_ty {
    @ir.TText | @ir.TStringView => true
    _ => false
  }
}

///|
/// 映射通用按键扫描：返回命中标记与条目下标。
fn LowerCtx::lower_map_find_entry(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  key_ty : Ty,
  key : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, @ir.ValueId) {
  let len32 = self.runtime_call(b, "运行库_映射长度", [map], ty_i32(), meta)
  let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
  let idx_slot = b.add_slot(self.fresh("映射键索引"), ty_i64(), true, false)
  let found_slot = b.add_slot(self.fresh("映射键命中"), @ir.TBool, true, false)
  let result_slot = b.add_slot(self.fresh("映射键下标"), ty_i64(), true, false)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero64))
  b.emit(instr_slot_write(found_slot, self.bool_const(b, false)))
  b.emit(instr_slot_write(result_slot, zero64))
  let cond_block = b.add_block(b.fresh_label("映射键条件"))
  let body_block = b.add_block(b.fresh_label("映射键体"))
  let step_block = b.add_block(b.fresh_label("映射键步"))
  let hit_block = b.add_block(b.fresh_label("映射键中"))
  let exit_block = b.add_block(b.fresh_label("映射键出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let key_bits = self.runtime_call(
    b, "运行库_映射据索引键", [map, idx], ty_i64(), meta,
  )
  if lower_key_is_text_like(key_ty) {
    let key_text = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
    let eq = self.lower_scalar_equal(b, key_text, key, key_ty, meta)
    b.emit(instr_cond_jump(eq, hit_block, [], step_block, []))
  } else {
    let key_word = self.value_to_word(b, key, key_ty, meta)
    let eq = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, eq, key_bits, key_word))
    b.emit(instr_cond_jump(eq, hit_block, [], step_block, []))
  }
  b.set_block(hit_block)
  b.emit(instr_slot_write(found_slot, self.bool_const(b, true)))
  b.emit(instr_slot_write(result_slot, idx))
  b.emit(instr_jump(exit_block, []))
  b.set_block(step_block)
  let idx2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx2, idx_slot))
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx2, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let found = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(found, found_slot))
  let entry = b.new_value(ty_i64())
  b.emit(instr_slot_read(entry, result_slot))
  (found, entry)
}

///|
/// 映射按内容键查找：返回键是否存在。
fn LowerCtx::lower_map_contains_key(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  key_ty : Ty,
  key : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let (found, _) = self.lower_map_find_entry(b, map, key_ty, key, meta)
  found
}

///|
/// 映射按键取值：缺键返回无值，不将默认零字当作有效值。
fn LowerCtx::lower_map_get_option(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  key_ty : Ty,
  value_ty : Ty,
  key : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let option_ty = @ir.TOption(value_ty)
  let slot = b.add_slot(self.fresh("映射取值"), option_ty, true, false)
  let none0 = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(slot, none0))
  let (found, entry) = self.lower_map_find_entry(b, map, key_ty, key, meta)
  let yes_block = b.add_block(b.fresh_label("映射取有"))
  let no_block = b.add_block(b.fresh_label("映射取无"))
  let merge = b.add_block(b.fresh_label("映射取合"))
  b.emit(instr_cond_jump(found, yes_block, [], no_block, []))
  b.set_block(no_block)
  b.emit(instr_jump(merge, []))
  b.set_block(yes_block)
  let value_bits = self.runtime_call(
    b, "运行库_映射据索引值", [map, entry], ty_i64(), meta,
  )
  let value = self.ty_from_i64_bits(b, value_bits, value_ty, meta)
  let some = self.lower_option_some(b, value, option_ty, meta)
  b.emit(instr_slot_write(slot, some))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(option_ty)
  b.emit(instr_slot_read(out, slot))
  (out, option_ty)
}

///|
/// 映射写入：文本键按内容更新既有条目，否则插入新条目。
fn LowerCtx::lower_map_set_value(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  key_ty : Ty,
  value_ty : Ty,
  key : @ir.ValueId,
  value : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> Unit {
  let (found, entry) = self.lower_map_find_entry(b, map, key_ty, key, meta)
  let yes_block = b.add_block(b.fresh_label("映射置旧"))
  let no_block = b.add_block(b.fresh_label("映射置新"))
  let merge = b.add_block(b.fresh_label("映射置合"))
  b.emit(instr_cond_jump(found, yes_block, [], no_block, []))
  b.set_block(yes_block)
  let old_val = self.value_to_word(b, value, value_ty, meta)
  let _ = self.runtime_call(
    b, "运行库_映射置索引值", [map, entry, old_val], @ir.TUnit, meta,
  )
  b.emit(instr_jump(merge, []))
  b.set_block(no_block)
  let key_word = self.value_to_word(b, key, key_ty, meta)
  let val_word = self.value_to_word(b, value, value_ty, meta)
  let _ = self.runtime_call(
    b, "运行库_映射置", [map, key_word, val_word], @ir.TUnit, meta,
  )
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
}

///|
/// 映射按下标位置取键。
fn LowerCtx::lower_map_key_at(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  index : @ir.ValueId,
  key_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let bits = self.runtime_call(
    b, "运行库_映射据索引键", [map, index], ty_i64(), meta,
  )
  self.ty_from_i64_bits(b, bits, key_ty, meta)
}

///|
/// 映射按下标位置取值。
fn LowerCtx::lower_map_value_at(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  index : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let bits = self.runtime_call(
    b, "运行库_映射据索引值", [map, index], ty_i64(), meta,
  )
  self.ty_from_i64_bits(b, bits, value_ty, meta)
}

///|
/// 文本/文本视图内容包含：按字符内容比较，兼容目标为文本或文本视图。
fn LowerCtx::lower_text_contains_arg(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() < 1 {
    self.report(meta, "文本包含需要一个目标实参。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let source = self.lower_text_owner(b, receiver, receiver_ty, meta)
  let (raw, raw_ty) = self.lower_expr(b, env, call.args[0], None)
  let needle = self.lower_text_owner(b, raw, raw_ty, meta)
  let zero = self.int_const(b, ty_i32(), 0L)
  let idx = self.runtime_call(
    b, "运行库_文本查找", [source, zero, needle], ty_i32(), meta,
  )
  let zero2 = self.int_const(b, ty_i32(), 0L)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, out, idx, zero2))
  (out, @ir.TBool)
}

///|
/// 文本/文本视图的码元可选读取：越界返回无值。
fn LowerCtx::lower_text_code_unit_option(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let elem_ty = @ir.TInt(@ir.I16, @ir.Unsigned)
  let option_ty = @ir.TOption(elem_ty)
  if call.args.length() < 1 {
    self.report(meta, "文本取码元需要一个序号实参。")
    return (lower_default_value(self, b, option_ty, meta), option_ty)
  }
  let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
  let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
  let len = if receiver_ty is @ir.TStringView {
    self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
  } else {
    let l = b.new_value(ty_i32())
    b.emit(instr_text_len(l, receiver))
    l
  }
  let zero = self.int_const(b, ty_i32(), 0L)
  let non_negative = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, non_negative, index32, zero))
  let below = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, below, index32, len))
  let in_bounds = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, in_bounds, non_negative, below))
  let slot = b.add_slot(self.fresh("文本码元"), option_ty, true, false)
  let yes_block = b.add_block(b.fresh_label("文本码元有"))
  let no_block = b.add_block(b.fresh_label("文本码元无"))
  let merge = b.add_block(b.fresh_label("文本码元合"))
  b.emit(instr_cond_jump(in_bounds, yes_block, [], no_block, []))
  b.set_block(yes_block)
  let runtime_name = if receiver_ty is @ir.TStringView {
    "运行库_文本视图取码元"
  } else {
    "运行库_文本取码元"
  }
  let raw = self.runtime_call(b, runtime_name, [receiver, index32], ty_i32(), meta)
  let unit = lower_coerce(self, b, raw, ty_i32(), elem_ty, meta)
  let some = self.lower_option_some(b, unit, option_ty, meta)
  b.emit(instr_slot_write(slot, some))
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
/// 文本/文本视图的字符可选读取：越界或拆分代理对返回无值。
fn LowerCtx::lower_text_char_option(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let option_ty = @ir.TOption(@ir.TChar)
  if call.args.length() < 1 {
    self.report(meta, "文本取字符需要一个序号实参。")
    return (lower_default_value(self, b, option_ty, meta), option_ty)
  }
  let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
  let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
  let index64 = lower_coerce(self, b, index32, ty_i32(), ty_i64(), meta)
  let len32 = if receiver_ty is @ir.TStringView {
    self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
  } else {
    let l = b.new_value(ty_i32())
    b.emit(instr_text_len(l, receiver))
    l
  }
  let zero = self.int_const(b, ty_i32(), 0L)
  let non_negative = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, non_negative, index32, zero))
  let below = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, below, index32, len32))
  let in_bounds = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, in_bounds, non_negative, below))
  let slot = b.add_slot(self.fresh("文本字符"), option_ty, true, false)
  let yes_block = b.add_block(b.fresh_label("文本字符有"))
  let no_block = b.add_block(b.fresh_label("文本字符无"))
  let merge = b.add_block(b.fresh_label("文本字符合"))
  b.emit(instr_cond_jump(in_bounds, yes_block, [], no_block, []))
  b.set_block(yes_block)
  let runtime_name = if receiver_ty is @ir.TStringView {
    "运行库_文本视图取字符"
  } else {
    "运行库_文本取字符"
  }
  let code_bits = self.runtime_call(b, runtime_name, [receiver, index64], ty_i64(), meta)
  let negative = b.new_value(@ir.TBool)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_int_cmp(@ir.PLess, negative, code_bits, zero64))
  let good_block = b.add_block(b.fresh_label("文本字符有效"))
  let bad_block = b.add_block(b.fresh_label("文本字符无效"))
  b.emit(instr_cond_jump(negative, bad_block, [], good_block, []))
  b.set_block(bad_block)
  let none = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(slot, none))
  b.emit(instr_jump(merge, []))
  b.set_block(good_block)
  let code = self.ty_from_i64_bits(b, code_bits, @ir.TChar, meta)
  let some = self.lower_option_some(b, code, option_ty, meta)
  b.emit(instr_slot_write(slot, some))
  b.emit(instr_jump(merge, []))
  b.set_block(no_block)
  let none2 = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(slot, none2))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(option_ty)
  b.emit(instr_slot_read(out, slot))
  (out, option_ty)
}

///|
/// 文本/文本视图字符迭代器：闭包返回 Char?，代理对一次推进两码元。
fn LowerCtx::lower_text_iter(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let option_ty = @ir.TOption(@ir.TChar)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let slot_ty = of_view_slot_ty(receiver_ty)
  let box_ty = @ir.TArray(ty_i64())
  let env_ty = @ir.TTuple([slot_ty, box_ty])
  let name = self.fresh("文本迭代")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_raw = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_raw, env_slot))
  let env_tuple = lower_coerce(self, cb, env_raw, @ir.TRawPtr, env_ty, meta)
  let src_env = cb.new_value(slot_ty)
  cb.emit(instr_tuple_get(src_env, env_tuple, 0))
  let box_env = cb.new_value(box_ty)
  cb.emit(instr_tuple_get(box_env, env_tuple, 1))
  let zero = self.int_const(cb, ty_i64(), 0L)
  let pos = cb.new_value(ty_i64())
  cb.emit(instr_array_get(pos, box_env, zero))
  let len32 = if receiver_ty is @ir.TStringView {
    self.runtime_call(cb, "运行库_文本视图长度", [src_env], ty_i32(), meta)
  } else {
    let l = cb.new_value(ty_i32())
    cb.emit(instr_text_len(l, src_env))
    l
  }
  let len64 = lower_coerce(self, cb, len32, ty_i32(), ty_i64(), meta)
  let cond = cb.new_value(@ir.TBool)
  cb.emit(instr_int_cmp(@ir.PLess, cond, pos, len64))
  let some_block = cb.add_block(cb.fresh_label("文本迭代有"))
  let none_block = cb.add_block(cb.fresh_label("文本迭代无"))
  let merge = cb.add_block(cb.fresh_label("文本迭代合"))
  let slot = cb.add_slot(self.fresh("文本字符"), option_ty, true, false)
  cb.emit(instr_cond_jump(cond, some_block, [], none_block, []))
  cb.set_block(some_block)
  let runtime_name = if receiver_ty is @ir.TStringView {
    "运行库_文本视图取字符"
  } else {
    "运行库_文本取字符"
  }
  let code_bits = self.runtime_call(cb, runtime_name, [src_env, pos], ty_i64(), meta)
  let negative = cb.new_value(@ir.TBool)
  cb.emit(instr_int_cmp(@ir.PLess, negative, code_bits, zero))
  let good_block = cb.add_block(cb.fresh_label("文本迭代有效"))
  let bad_block = cb.add_block(cb.fresh_label("文本迭代无效"))
  cb.emit(instr_cond_jump(negative, bad_block, [], good_block, []))
  cb.set_block(bad_block)
  let none2 = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_slot_write(slot, none2))
  cb.emit(instr_jump(merge, []))
  cb.set_block(good_block)
  let code = self.ty_from_i64_bits(cb, code_bits, @ir.TChar, meta)
  let some = self.lower_option_some(cb, code, option_ty, meta)
  cb.emit(instr_slot_write(slot, some))
  let wide = cb.new_value(@ir.TBool)
  let limit = self.int_const(cb, ty_i64(), 65535L)
  cb.emit(instr_int_cmp(@ir.PGreater, wide, code_bits, limit))
  let step2 = self.int_const(cb, ty_i64(), 2L)
  let step1 = self.int_const(cb, ty_i64(), 1L)
  let step = self.lower_choose_value(cb, wide, step2, step1, ty_i64(), meta)
  let next = cb.new_value(ty_i64())
  cb.emit(instr_int_bin(@ir.IntAdd, next, pos, step))
  cb.emit(instr_array_set(box_env, zero, next))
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
  let one64 = self.int_const(b, ty_i64(), 1L)
  let box = b.new_value(box_ty)
  b.emit(instr_array_new(box, one64))
  let zero_b = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_set(box, zero_b, zero_b))
  let env_tuple = b.new_value(env_ty)
  b.emit(instr_tuple_new(env_tuple, [receiver, box]))
  let env_ptr = lower_coerce(self, b, env_tuple, env_ty, @ir.TRawPtr, meta)
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, func_index, env_ptr))
  let iter_elem = match option_ty {
    @ir.TOption(e) => e
    _ => @ir.TRawPtr
  }
  self.wrap_iter_closure(b, closure_val, iter_elem, meta)
}

///|
/// 视图槽位类型：视图按值保存在闭包环境中。
fn of_view_slot_ty(ty : Ty) -> Ty {
  ty
}

///|
/// 文本/文本视图范围构造：返回视图，非法范围报运行错误。
fn LowerCtx::lower_text_view_range(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let source = self.lower_text_owner(b, receiver, receiver_ty, meta)
  let base = if receiver_ty is @ir.TStringView {
    self.lower_text_view_base(b, receiver, meta)
  } else {
    self.int_const(b, ty_i64(), 0L)
  }
  let end_default = if receiver_ty is @ir.TStringView {
    self.lower_text_view_end_word(b, receiver, meta)
  } else {
    let len32 = self.runtime_call(b, "运行库_文本长度", [source], ty_i32(), meta)
    lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
  }
  let start_expr = call_optional_arg(call, "start", 0)
  let end_expr = match call_optional_arg(call, "end", 1) {
    Some(found) => Some(found)
    None => call_optional_arg(call, "end_offset", 1)
  }
  let start32 = match start_expr {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => self.int_const(b, ty_i32(), 0L)
  }
  let end32 = match end_expr {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => {
      let diff = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntSub, diff, end_default, base))
      lower_coerce(self, b, diff, ty_i64(), ty_i32(), meta)
    }
  }
  let start64 = lower_coerce(self, b, start32, ty_i32(), ty_i64(), meta)
  let end64 = lower_coerce(self, b, end32, ty_i32(), ty_i64(), meta)
  let abs_start = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start64))
  let abs_end = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end64))
  let view = self.lower_text_view_slice(b, source, abs_start, abs_end, meta)
  (view, @ir.TStringView)
}

///|
/// 映射下标读取：存在时取条目值，缺键取默认值。
fn LowerCtx::lower_map_index_value(
  self : LowerCtx,
  b : FuncBuilder,
  map : @ir.ValueId,
  key_ty : Ty,
  value_ty : Ty,
  key : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let (found, entry) = self.lower_map_find_entry(b, map, key_ty, key, meta)
  let slot = b.add_slot(self.fresh("映射下标值"), value_ty, true, false)
  let init = lower_default_value(self, b, value_ty, meta)
  b.emit(instr_slot_write(slot, init))
  let yes_block = b.add_block(b.fresh_label("映射下标有"))
  let no_block = b.add_block(b.fresh_label("映射下标无"))
  let merge = b.add_block(b.fresh_label("映射下标合"))
  b.emit(instr_cond_jump(found, yes_block, [], no_block, []))
  b.set_block(no_block)
  b.emit(instr_jump(merge, []))
  b.set_block(yes_block)
  let value = self.lower_map_value_at(b, map, entry, value_ty, meta)
  b.emit(instr_slot_write(slot, value))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(value_ty)
  b.emit(instr_slot_read(out, slot))
  out
}

///|
/// 取迭代方法的元素类型：优先调用点期望与已检查类型。
fn LowerCtx::iter_option_elem_type(
  self : LowerCtx,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> Ty? {
  match expected {
    Some(ty) => match self.iter_elem_of_ty(ty) {
      Some(elem) => Some(elem)
      None => match self.checked_type_of(meta) {
        Some(checked) => self.iter_elem_of_ty(checked)
        None => None
      }
    }
    None => match self.checked_type_of(meta) {
      Some(checked) => self.iter_elem_of_ty(checked)
      None => None
    }
  }
}

///|
/// 迭代器 `next`：直接调用闭包并返回其可选结果。
fn LowerCtx::lower_iter_next(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  rv_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  self.call_closure_value(b, receiver, rv_ty, [], meta)
}

///|
/// 迭代器 `contains`：逐个取出元素并比较。
fn LowerCtx::lower_iter_contains(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let elem_ty = match self.iter_elem_of_ty(rv_ty) {
    Some(elem) => elem
    None => @ir.TRawPtr
  }
  if call.args.length() < 1 {
    self.report(meta, "迭代器包含需要一个目标实参。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let (rhs, rhs_ty) = self.lower_expr(b, env, call.args[0], Some(elem_ty))
  let target = lower_coerce(self, b, rhs, rhs_ty, elem_ty, meta)
  let result_slot = b.add_slot(self.fresh("迭代包含结果"), @ir.TBool, true, false)
  b.emit(instr_slot_write(result_slot, self.bool_const(b, false)))
  let cond_block = b.add_block(b.fresh_label("迭代包含条件"))
  let body_block = b.add_block(b.fresh_label("迭代包含体"))
  let hit_block = b.add_block(b.fresh_label("迭代包含中"))
  let exit_block = b.add_block(b.fresh_label("迭代包含出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let (opt_val, _) = self.call_closure_value(b, receiver, rv_ty, [], meta)
  b.emit(instr_branch_error(opt_val, body_block, exit_block))
  b.set_block(body_block)
  let item = b.new_value(elem_ty)
  b.emit(instr_unwrap_normal(item, opt_val))
  let eq = self.lower_scalar_equal(b, item, target, elem_ty, meta)
  b.emit(instr_cond_jump(eq, hit_block, [], cond_block, []))
  b.set_block(hit_block)
  b.emit(instr_slot_write(result_slot, self.bool_const(b, true)))
  b.emit(instr_jump(exit_block, []))
  b.set_block(exit_block)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out, result_slot))
  (out, @ir.TBool)
}

///|
/// 迭代器 `map`：构造新迭代器，逐项映射。
fn LowerCtx::lower_iter_map(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let elem_ty = match self.iter_elem_of_ty(rv_ty) {
    Some(elem) => elem
    None => @ir.TRawPtr
  }
  let mut result_elem = match self.iter_option_elem_type(meta, expected) {
    Some(found) => found
    None => @ir.TRawPtr
  }
  if ty_equal(result_elem, @ir.TRawPtr) && call.args.length() > 0 {
    match self.checked_type_of(call.args[0].meta) {
      Some(@ir.TFunc(_, ret, _)) => result_elem = ret
      _ => ()
    }
  }
  let closure_expected : Ty = @ir.TFunc([elem_ty], result_elem, [])
  let closure_expr = if call.args.length() > 0 {
    Some(call.args[0])
  } else {
    None
  }
  let (closure_val, closure_ty) = match closure_expr {
    Some(expr) => self.lower_expr(b, env, expr, Some(closure_expected))
    None => {
      self.report(meta, "迭代映射需要一个函数实参。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  let actual_elem = match closure_ty {
    @ir.TFunc(_, ret, _) => if ty_equal(result_elem, @ir.TRawPtr) {
      ret
    } else {
      result_elem
    }
    _ => result_elem
  }
  let option_ty = @ir.TOption(actual_elem)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let env_ty = @ir.TTuple([rv_ty, closure_ty])
  let name = self.fresh("迭代映射")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_raw = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_raw, env_slot))
  let env_tuple = lower_coerce(self, cb, env_raw, @ir.TRawPtr, env_ty, meta)
  let src_env = cb.new_value(rv_ty)
  cb.emit(instr_tuple_get(src_env, env_tuple, 0))
  let map_env = cb.new_value(closure_ty)
  cb.emit(instr_tuple_get(map_env, env_tuple, 1))
  let (opt_val, _) = self.call_closure_value(cb, src_env, rv_ty, [], meta)
  let some_block = cb.add_block(cb.fresh_label("迭代映射有"))
  let none_block = cb.add_block(cb.fresh_label("迭代映射无"))
  cb.emit(instr_branch_error(opt_val, some_block, none_block))
  cb.set_block(none_block)
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_return(none))
  cb.set_block(some_block)
  let item = cb.new_value(elem_ty)
  cb.emit(instr_unwrap_normal(item, opt_val))
  let (mapped, mapped_ty) = self.call_closure_value(
    cb, map_env, closure_ty, [item], meta,
  )
  let coerced = lower_coerce(self, cb, mapped, mapped_ty, actual_elem, meta)
  let some = self.lower_option_some(cb, coerced, option_ty, meta)
  cb.emit(instr_return(some))
  let func_index = self.module.add_function(cb.finish())
  let env_tuple_v = b.new_value(env_ty)
  b.emit(instr_tuple_new(env_tuple_v, [receiver, closure_val]))
  let env_ptr = lower_coerce(self, b, env_tuple_v, env_ty, @ir.TRawPtr, meta)
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, func_index, env_ptr))
  let iter_elem = match option_ty {
    @ir.TOption(e) => e
    _ => @ir.TRawPtr
  }
  self.wrap_iter_closure(b, closure_val, iter_elem, meta)
}

///|
/// 迭代器 `filter` / `filter_map`：筛选后构造新迭代器。
fn LowerCtx::lower_iter_filter(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
  filter_map : Bool,
) -> (@ir.ValueId, Ty) {
  let elem_ty = match self.iter_elem_of_ty(rv_ty) {
    Some(elem) => elem
    None => @ir.TRawPtr
  }
  let mut result_elem = match self.iter_option_elem_type(meta, expected) {
    Some(found) => found
    None => if filter_map { @ir.TRawPtr } else { elem_ty }
  }
  if filter_map && ty_equal(result_elem, @ir.TRawPtr) && call.args.length() > 0 {
    match self.checked_type_of(call.args[0].meta) {
      Some(@ir.TFunc(_, ret, _)) => match ret {
        @ir.TOption(inner) => result_elem = inner
        @ir.TErrorResult(inner, _) => result_elem = inner
        _ => ()
      }
      _ => ()
    }
  }
  let closure_expected : Ty = if filter_map {
    @ir.TFunc([elem_ty], @ir.TOption(result_elem), [])
  } else {
    @ir.TFunc([elem_ty], @ir.TBool, [])
  }
  let closure_expr = if call.args.length() > 0 {
    Some(call.args[0])
  } else {
    None
  }
  let (closure_val, closure_ty) = match closure_expr {
    Some(expr) => self.lower_expr(b, env, expr, Some(closure_expected))
    None => {
      self.report(meta, "迭代筛选需要一个函数实参。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  let mut out_elem = if filter_map { result_elem } else { elem_ty }
  if filter_map && ty_equal(out_elem, @ir.TRawPtr) {
    match closure_ty {
      @ir.TFunc(_, @ir.TOption(inner), _) => out_elem = inner
      @ir.TFunc(_, @ir.TErrorResult(inner, _), _) => out_elem = inner
      _ => ()
    }
  }
  let option_ty = @ir.TOption(out_elem)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let env_ty = @ir.TTuple([rv_ty, closure_ty])
  let name = self.fresh(if filter_map { "迭代筛选映射" } else { "迭代筛选" })
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_raw = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_raw, env_slot))
  let env_tuple = lower_coerce(self, cb, env_raw, @ir.TRawPtr, env_ty, meta)
  let src_env = cb.new_value(rv_ty)
  cb.emit(instr_tuple_get(src_env, env_tuple, 0))
  let pred_env = cb.new_value(closure_ty)
  cb.emit(instr_tuple_get(pred_env, env_tuple, 1))
  let loop_block = cb.add_block(cb.fresh_label("迭代筛选环"))
  let some_block = cb.add_block(cb.fresh_label("迭代筛选有"))
  let none_block = cb.add_block(cb.fresh_label("迭代筛选无"))
  let keep_block = cb.add_block(cb.fresh_label("迭代筛选留"))
  cb.emit(instr_jump(loop_block, []))
  cb.set_block(loop_block)
  let (opt_val, _) = self.call_closure_value(cb, src_env, rv_ty, [], meta)
  cb.emit(instr_branch_error(opt_val, some_block, none_block))
  cb.set_block(none_block)
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_return(none))
  cb.set_block(some_block)
  let item = cb.new_value(elem_ty)
  cb.emit(instr_unwrap_normal(item, opt_val))
  if filter_map {
    let (pred, _) = self.call_closure_value(
      cb, pred_env, closure_ty, [item], meta,
    )
    cb.emit(instr_branch_error(pred, keep_block, loop_block))
    cb.set_block(keep_block)
    let inner = cb.new_value(out_elem)
    cb.emit(instr_unwrap_normal(inner, pred))
    let some = self.lower_option_some(cb, inner, option_ty, meta)
    cb.emit(instr_return(some))
  } else {
    let (pred, _) = self.call_closure_value(
      cb, pred_env, closure_ty, [item], meta,
    )
    let cond = lower_coerce(self, cb, pred, @ir.TBool, @ir.TBool, meta)
    cb.emit(instr_cond_jump(cond, keep_block, [], loop_block, []))
    cb.set_block(keep_block)
    let some = self.lower_option_some(cb, item, option_ty, meta)
    cb.emit(instr_return(some))
  }
  let func_index = self.module.add_function(cb.finish())
  let env_tuple_v = b.new_value(env_ty)
  b.emit(instr_tuple_new(env_tuple_v, [receiver, closure_val]))
  let env_ptr = lower_coerce(self, b, env_tuple_v, env_ty, @ir.TRawPtr, meta)
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, func_index, env_ptr))
  let iter_elem = match option_ty {
    @ir.TOption(e) => e
    _ => @ir.TRawPtr
  }
  self.wrap_iter_closure(b, closure_val, iter_elem, meta)
}

///|
/// 把文本参数转为文本视图（文本字面量/变量构造视图）。
fn LowerCtx::lower_text_view_arg(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let (raw, raw_ty) = self.lower_expr(b, env, expr, Some(@ir.TStringView))
  lower_coerce(self, b, raw, raw_ty, @ir.TStringView, meta)
}

///|
/// 文本/文本视图 `contains_any`。
fn LowerCtx::lower_text_contains_any(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let arg = match call_optional_arg(call, "chars", 0) {
    Some(found) => Some(found)
    None => None
  }
  if arg is None {
    self.report(meta, "字符集包含方法需要一个字符集实参。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let charset = self.lower_text_view_arg(b, env, arg.unwrap(), meta)
  if receiver_ty is @ir.TStringView {
    let out = self.runtime_call(
      b, "运行库_文本视图含任一字符", [receiver, charset], @ir.TBool, meta,
    )
    return (out, @ir.TBool)
  }
  let source = self.lower_text_owner(b, receiver, receiver_ty, meta)
  let out = self.runtime_call(
    b, "运行库_文本含任一字符", [source, charset], @ir.TBool, meta,
  )
  (out, @ir.TBool)
}

///|
/// 文本/文本视图 `exact_view`：校验范围与代理对边界后构造视图。
fn LowerCtx::lower_text_exact_view(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  validate : Bool,
) -> (@ir.ValueId, Ty) {
  let source = self.lower_text_owner(b, receiver, receiver_ty, meta)
  let base = if receiver_ty is @ir.TStringView {
    self.lower_text_view_base(b, receiver, meta)
  } else {
    self.int_const(b, ty_i64(), 0L)
  }
  let len32 = if receiver_ty is @ir.TStringView {
    self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
  } else {
    let l = b.new_value(ty_i32())
    b.emit(instr_text_len(l, receiver))
    l
  }
  let start_expr = call_optional_arg(call, "start", 0)
  let end_expr = call_optional_arg(call, "end", 1)
  let zero32 = self.int_const(b, ty_i32(), 0L)
  let start32 = match start_expr {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => zero32
  }
  let end32 = match end_expr {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => len32
  }
  let start64 = lower_coerce(self, b, start32, ty_i32(), ty_i64(), meta)
  let end64 = lower_coerce(self, b, end32, ty_i32(), ty_i64(), meta)
  let abs_start = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start64))
  let abs_end = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end64))
  if validate {
    let neg_start = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PLess, neg_start, start32, zero32))
    let bad_order = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreater, bad_order, start32, end32))
    let over_end = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreater, over_end, end32, len32))
    let bad_range = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolOr, bad_range, neg_start, bad_order))
    let bad_range2 = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolOr, bad_range2, bad_range, over_end))
    let abs_start32 = lower_coerce(self, b, abs_start, ty_i64(), ty_i32(), meta)
    let abs_end32 = lower_coerce(self, b, abs_end, ty_i64(), ty_i32(), meta)
    let legal_start = self.runtime_call(
      b, "运行库_文本边界合法", [source, abs_start32], @ir.TBool, meta,
    )
    let legal_end = self.runtime_call(
      b, "运行库_文本边界合法", [source, abs_end32], @ir.TBool, meta,
    )
    let legal = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, legal, legal_start, legal_end))
    let good_range = b.new_value(@ir.TBool)
    b.emit(instr_bool_not(good_range, bad_range2))
    let good = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, good, good_range, legal))
    let invalid = b.new_value(@ir.TBool)
    b.emit(instr_bool_not(invalid, good))
    ignore(self.guard_runtime_error(
      b, meta, invalid, 2, "R3001", "文本视图范围无效或拆分代理对。",
    ))
  }
  let view = self.lower_text_view_slice(b, source, abs_start, abs_end, meta)
  (view, @ir.TStringView)
}

///|
/// 文本 `unsafe_substring`：直接按绝对范围复制片段。
fn LowerCtx::lower_text_unsafe_substring(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let source = self.lower_text_owner(b, receiver, receiver_ty, meta)
  let base = if receiver_ty is @ir.TStringView {
    self.lower_text_view_base(b, receiver, meta)
  } else {
    self.int_const(b, ty_i64(), 0L)
  }
  let start_expr = call_optional_arg(call, "start", 0)
  let end_expr = call_optional_arg(call, "end", 1)
  let len32 = if receiver_ty is @ir.TStringView {
    self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
  } else {
    let l = b.new_value(ty_i32())
    b.emit(instr_text_len(l, receiver))
    l
  }
  let start32 = match start_expr {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => self.int_const(b, ty_i32(), 0L)
  }
  let end32 = match end_expr {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => len32
  }
  let base32 = lower_coerce(self, b, base, ty_i64(), ty_i32(), meta)
  let abs_start = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, abs_start, base32, start32))
  let abs_end = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, abs_end, base32, end32))
  let slice_len = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntSub, slice_len, abs_end, abs_start))
  let out = self.runtime_call(
    b, "运行库_提取片段", [source, abs_start, slice_len], @ir.TText, meta,
  )
  (out, @ir.TText)
}

///|
/// 对序列执行 `filter_map`：保留返回有值的映射结果。
fn LowerCtx::lower_sequence_filter_map(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let elem_ty = self.sequence_elem_type(rv_ty)
  let mut result_elem = match self.method_result_elem_type(meta, expected) {
    Some(found) => found
    None => @ir.TRawPtr
  }
  if ty_equal(result_elem, @ir.TRawPtr) && call.args.length() > 0 {
    match self.checked_type_of(call.args[0].meta) {
      Some(@ir.TFunc(_, ret, _)) => match ret {
        @ir.TOption(inner) => result_elem = inner
        @ir.TErrorResult(inner, _) => result_elem = inner
        _ => ()
      }
      _ => ()
    }
  }
  let closure_expected : Ty = @ir.TFunc([elem_ty], @ir.TOption(result_elem), [])
  let (closure_val, closure_ty) = if call.args.length() > 0 {
    self.lower_expr(b, env, call.args[0], Some(closure_expected))
  } else {
    self.report(meta, "序列过滤映射需要一个函数实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let out_elem = match closure_ty {
    @ir.TFunc(_, ret, _) => match ret {
      @ir.TOption(inner) => inner
      @ir.TErrorResult(inner, _) => inner
      _ => result_elem
    }
    _ => result_elem
  }
  let out_ty = @ir.TArray(out_elem)
  let out = b.new_value(out_ty)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_new(out, zero64))
  let len64 = self.collection_len_i64(b, receiver, rv_ty, meta)
  let idx_slot = b.add_slot(self.fresh("过滤映射索引"), ty_i64(), true, false)
  b.emit(instr_slot_write(idx_slot, zero64))
  let cond_block = b.add_block(b.fresh_label("过滤映射条件"))
  let body_block = b.add_block(b.fresh_label("过滤映射体"))
  let keep_block = b.add_block(b.fresh_label("过滤映射留"))
  let step_block = b.add_block(b.fresh_label("过滤映射步"))
  let exit_block = b.add_block(b.fresh_label("过滤映射出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let item = self.collection_item_at(b, receiver, rv_ty, idx, elem_ty, meta)
  let (mapped, _) = self.call_closure_value(b, closure_val, closure_ty, [item], meta)
  b.emit(instr_branch_error(mapped, keep_block, step_block))
  b.set_block(keep_block)
  let inner = b.new_value(out_elem)
  b.emit(instr_unwrap_normal(inner, mapped))
  let word = self.value_to_word(b, inner, out_elem, meta)
  let _ = self.runtime_call(b, "运行库_数组压入", [out, word], @ir.TRawPtr, meta)
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let idx2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx2, idx_slot))
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx2, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (out, out_ty)
}

///|
/// 内建 `Map::from_iter`：把键值迭代器物化为映射。
fn LowerCtx::lower_map_from_iter_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  // 目标为源码 `Map` 结构体时先收集 `(K, V)`，再按 `Map::Map(视图)` 构造。
  let source_target = self.source_map_target_ty(meta, expected)
  let result_ty = match source_target {
    Some(found) => found
    None => match expected {
      Some(@ir.TMap(_, _) as found) => found
      _ => match self.checked_type_of(meta) {
        Some(@ir.TMap(_, _) as found) => found
        _ => @ir.TMap(@ir.TRawPtr, @ir.TRawPtr)
      }
    }
  }
  let (key_ty, value_ty) = match source_target {
    Some(found) => match self.source_map_struct_args(found) {
      Some(pair) => pair
      None => (@ir.TRawPtr, @ir.TRawPtr)
    }
    None => match result_ty {
      @ir.TMap(k, v) => (k, v)
      _ => (@ir.TRawPtr, @ir.TRawPtr)
    }
  }
  let pair_ty = @ir.TTuple([key_ty, value_ty])
  let elem_ty = @ir.TOption(pair_ty)
  let iter_ty = @ir.TFunc([], elem_ty, [])
  let (iter, iter_actual_ty) = if call.args.length() > 0 {
    self.lower_expr(b, env, call.args[0], Some(iter_ty))
  } else {
    self.report(meta, "映射自迭代构造需要一个迭代器物化实参。")
    (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  match source_target {
    Some(found) => match self.lower_iter_collect(
      b, iter, iter_actual_ty, meta, Some(@ir.TArray(pair_ty)),
    ) {
      Some((arr, arr_ty)) => {
        let view_ty = @ir.TArrayView(pair_ty, @ir.ViewReadOnly)
        let view = lower_coerce(self, b, arr, arr_ty, view_ty, meta)
        let result = self.lower_source_map_from_view(
          b, env, view, view_ty, found, meta,
        )
        return (result, found)
      }
      None => ()
    }
    None => ()
  }
  let pair_ty = match iter_actual_ty {
    @ir.TFunc([], @ir.TOption(@ir.TTuple(_) as found), _) => found
    _ => pair_ty
  }
  let out = b.new_value(result_ty)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_map_new(out, zero))
  let cond_block = b.add_block(b.fresh_label("映射构造条件"))
  let body_block = b.add_block(b.fresh_label("映射构造体"))
  let exit_block = b.add_block(b.fresh_label("映射构造出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let (opt_val, _) = self.call_closure_value(b, iter, iter_actual_ty, [], meta)
  b.emit(instr_branch_error(opt_val, body_block, exit_block))
  b.set_block(body_block)
  let pair = b.new_value(pair_ty)
  b.emit(instr_unwrap_normal(pair, opt_val))
  let (pair_key_ty, pair_value_ty) = match pair_ty {
    @ir.TTuple(items) if items.length() == 2 => (items[0], items[1])
    _ => (key_ty, value_ty)
  }
  let key_raw = b.new_value(pair_key_ty)
  b.emit(instr_tuple_get(key_raw, pair, 0))
  let value_raw = b.new_value(pair_value_ty)
  b.emit(instr_tuple_get(value_raw, pair, 1))
  let key = lower_coerce(self, b, key_raw, pair_key_ty, key_ty, meta)
  let value = lower_coerce(self, b, value_raw, pair_value_ty, value_ty, meta)
  self.lower_map_set_value(b, out, key_ty, value_ty, key, value, meta)
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  (out, result_ty)
}

///|
/// 按构造子名生成零载荷错误值：用于 `raise InvalidEof` 一类零载荷错误构造。
fn LowerCtx::lower_error_ctor_by_name(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let _ = args
  let (owner, tag) = match self.resolve_pattern_ctor(@ir.TError(None), name) {
    Some((owner, tag, _, _)) => (owner, tag)
    None => match self.resolve_pattern_ctor(@ir.TError(None), "@builtin." + name) {
      Some((owner, tag, _, _)) => (owner, tag)
      None => (@ir.TypeId::from_int(-1), 0)
    }
  }
  let code = if owner >= 0 {
    self.error_variant_code(owner, tag)
  } else {
    0
  }
  let type_id = @ir.TypeId::from_int(code)
  let code_index = self.module.add_constant(@ir.CText(name))
  let code_text = b.new_value(@ir.TText)
  b.emit(instr_const_text(code_text, code_index))
  let msg = b.new_value(@ir.TText)
  b.emit(instr_const_text(msg, code_index))
  let payload = self.int_const(b, ty_i64(), 0L)
  let rty = @ir.TError(if owner >= 0 { Some(owner) } else { None })
  let r = b.new_value(rty)
  b.emit(instr_error_new(r, type_id, code_text, msg, payload))
  r
}

///|
/// 从调用点已检查结果类型与实参类型推断泛型函数参数绑定。
fn LowerCtx::infer_generic_args_from_call(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> Array[Ty] {
  let names : Array[String] = []
  for param in decl.type_params {
    names.push(param.name)
  }
  self.infer_generic_args(
    names, decl.params, decl.return_type, call, [], meta,
  )
}

///|
/// 按函数声明与调用实参推断类型实参，使用给定环境下标。
fn LowerCtx::infer_generic_args_from_decl(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  call : @sem.CallExpr,
  env : Array[LowerVar],
  meta : @sem.NodeMeta,
) -> Array[Ty] {
  let names : Array[String] = []
  for param in decl.type_params {
    names.push(param.name)
  }
  self.infer_generic_args(
    names, decl.params, decl.return_type, call, env, meta,
  )
}

///|
/// 按声明类型参数与调用实参推断类型实参：先按返回类型绑定，再按各实参逐个绑定。
/// 优先取实参的已检查类型，缺失时按给定环境下标推断；未绑定的类型参数以
/// 原始指针占位，调用方据此报告诊断。
fn LowerCtx::infer_generic_args(
  self : LowerCtx,
  type_param_names : Array[String],
  decl_params : Array[@sem.Param],
  return_type : @sem.TypeExpr?,
  call : @sem.CallExpr,
  env : Array[LowerVar],
  meta : @sem.NodeMeta,
  impl_for~ : @sem.TypeExpr? = None,
) -> Array[Ty] {
  let generics : Map[String, Bool] = Map([])
  for name in type_param_names {
    generics[name] = true
  }
  let bindings : Map[String, Ty] = Map([])
  match (return_type, self.checked_type_of(meta)) {
    (Some(te), Some(ty)) =>
      ignore(self.bind_generic_type_expr(te, ty, generics, bindings))
    _ => ()
  }
  // 类型关联构造：实现目标类型（如 `X?`）与接收者/实参的已检查类型匹配绑定。
  // 合成调用的实参元数据可能仍指向外层表达式（已检查类型为 `单元`/`原始指针`），
  // 故先用环境推断实参类型，再退回已检查类型。
  match impl_for {
    Some(te) => for a in call.args {
      let from_env = match self.infer_expr_type(env, a) {
        Some(t) if !ty_equal(t, @ir.TUnit) && !ty_equal(t, @ir.TRawPtr) => Some(t)
        _ => None
      }
      let arg_ty = match from_env {
        Some(t) => Some(t)
        None => match self.checked_type_of(a.meta) {
          Some(t) if !ty_equal(t, @ir.TUnit) && !ty_equal(t, @ir.TRawPtr) => Some(t)
          _ => None
        }
      }
      match arg_ty {
        Some(ty) => ignore(self.bind_generic_type_expr(te, ty, generics, bindings))
        None => ()
      }
    }
    None => ()
  }
  for i in 0..<decl_params.length() {
    if i >= call.args.length() {
      continue
    }
    let arg_ty = match self.checked_type_of(call.args[i].meta) {
      Some(found) => found
      None => match self.infer_expr_type(env, call.args[i]) {
        Some(found) => found
        None => continue
      }
    }
    match decl_params[i].type_expr {
      Some(te) => ignore(self.bind_generic_type_expr(te, arg_ty, generics, bindings))
      None => ()
    }
  }
  let result : Array[Ty] = []
  for name in type_param_names {
    match bindings.get(name) {
      Some(found) => result.push(found)
      None => result.push(@ir.TRawPtr)
    }
  }
  result
}

///|
/// 结合当前环境实参类型与期望返回类型推断泛型函数的类型实参。
fn LowerCtx::infer_generic_args_from_call_with_env(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  call : @sem.CallExpr,
  env : Array[LowerVar],
  expected : Ty?,
  meta : @sem.NodeMeta,
) -> Array[Ty] {
  let _ = meta
  let generics : Map[String, Bool] = Map([])
  for param in decl.type_params {
    generics[param.name] = true
  }
  let bindings : Map[String, Ty] = Map([])
  match (decl.return_type, expected) {
    (Some(ret_te), Some(concrete)) => ignore(
      self.bind_generic_type_expr(ret_te, concrete, generics, bindings),
    )
    _ => ()
  }
  for i in 0..<decl.params.length() {
    if i >= call.args.length() {
      continue
    }
    let arg_ty = match self.checked_type_of(call.args[i].meta) {
      Some(found) => Some(found)
      None => self.infer_expr_type(env, call.args[i])
    }
    match (decl.params[i].type_expr, arg_ty) {
      (Some(te), Some(ty)) => ignore(
        self.bind_generic_type_expr(te, ty, generics, bindings),
      )
      _ => ()
    }
  }
  let result : Array[Ty] = []
  for param in decl.type_params {
    let bound = match bindings.get(param.name) {
      Some(found) if !ty_equal(found, @ir.TRawPtr) &&
        !ty_equal(found, @ir.TAny) => found
      _ => match self.specialization_types.get(param.name) {
        Some(found) => found
        None => @ir.TRawPtr
      }
    }
    result.push(bound)
  }
  result
}

///|
/// 降低 `UninitializedArray::make_and_blit`：按标签取参，分配目标缓冲区并复制源区段。
fn LowerCtx::lower_uninitialized_make_and_blit(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let mut src_expr : @sem.Expr? = None
  for i in 0..<call.args.length() {
    let label = if i < call.arg_labels.length() {
      call.arg_labels[i]
    } else {
      None
    }
    match label {
      None => if src_expr is None {
        src_expr = Some(call.args[i])
      }
      _ => ()
    }
  }
  let src = match src_expr {
    Some(expr) => self.lower_expr(b, env, expr, None)
    None => {
      self.report(meta, "未初始化定长表分配复制缺少源定长表实参。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  let (src_val, src_ty) = src
  let elem = match src_ty {
    @ir.TFixedArray(inner, _) => inner
    _ => match self.checked_type_of(meta) {
      Some(@ir.TFixedArray(inner, _)) => inner
      _ => match expected {
        Some(@ir.TFixedArray(inner, _)) => inner
        _ => @ir.TRawPtr
      }
    }
  }
  let allocate_len = match call_optional_arg_label(call, "allocate_len") {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i64(), meta)
    }
    None => {
      self.report(meta, "未初始化定长表分配复制缺少 allocate_len 实参。")
      self.int_const(b, ty_i64(), 0L)
    }
  }
  let copy_len = match call_optional_arg_label(call, "len") {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i64(), meta)
    }
    None => {
      self.report(meta, "未初始化定长表分配复制缺少 len 实参。")
      self.int_const(b, ty_i64(), 0L)
    }
  }
  let src_offset = match call_optional_arg_label(call, "src_offset") {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i64(), meta)
    }
    None => self.int_const(b, ty_i64(), 0L)
  }
  let dst_offset = match call_optional_arg_label(call, "dst_offset") {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i64(), meta)
    }
    None => self.int_const(b, ty_i64(), 0L)
  }
  let raw = self.runtime_call(
    b, "运行库_定长数组新建", [allocate_len], @ir.TRawPtr, meta,
  )
  let _ = self.runtime_call(
    b, "运行库_定长数组复制",
    [raw, dst_offset, src_val, src_offset, copy_len], @ir.TUnit, meta,
  )
  let result_ty = @ir.TFixedArray(elem, 0)
  let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
  (result, result_ty)
}

/// 迭代器值的类型：核心库源码里 `Iter[X]` 是结构体（`f : () -> X?` 闭包槽 +
/// `size_hint` 槽）；无真实声明时退回旧的闭包表示。
fn LowerCtx::iter_value_ty(self : LowerCtx, elem_ty : Ty) -> Ty {
  // 结构体登记键可能是短名或「包路径::Iter」，两者取其一避免同一特化占两个编号。
  let mut iter_base = ""
  if self.struct_ids.get("Iter") is Some(_) && self.struct_decls.get("Iter") is Some(_) {
    iter_base = "Iter"
  } else {
    for k in self.struct_ids.keys() {
      if iter_base.length() == 0 && @pub.text_ends_with(k, "::Iter") &&
        self.struct_decls.get(k) is Some(_) {
        iter_base = k
      }
    }
  }
  if iter_base.length() > 0 {
    let id = self.specialize_struct_type(iter_base, [elem_ty])
    self.iter_struct_elems[id] = elem_ty
    return @ir.TStruct(id)
  }
  match self.imported_type_candidate("Iter", None) {
    Some(key) => {
      let id = self.ensure_imported_layout(key, [elem_ty])
      self.iter_struct_elems[id] = elem_ty
      @ir.TStruct(id)
    }
    None => @ir.TFunc([], @ir.TOption(elem_ty), [])
  }
}

/// 从迭代器类型取元素类型（结构体与旧闭包两种形态都认）。
fn LowerCtx::iter_elem_of_ty(self : LowerCtx, ty : Ty) -> Ty? {
  match ty {
    @ir.TFunc([], @ir.TOption(elem), _) => Some(elem)
    @ir.TStruct(id) => self.iter_struct_elems.get(id)
    _ => None
  }
}

/// 把迭代闭包包成迭代器值：结构体形态下 `f` 槽放闭包、`size_hint` 槽放缺省值。
fn LowerCtx::wrap_iter_closure(
  self : LowerCtx,
  b : FuncBuilder,
  closure : @ir.ValueId,
  elem_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let iter_ty = self.iter_value_ty(elem_ty)
  match iter_ty {
    @ir.TStruct(id) => {
      let field_key = self.layout_type_name(id)
      let fields = match self.struct_fields.get(field_key) {
        Some(list) => list
        None => []
      }
      let field_types = match self.struct_field_types.get(field_key) {
        Some(list) => list
        None => []
      }
      let closure_ty = @ir.TFunc([], @ir.TOption(elem_ty), [])
      let vals : Array[@ir.ValueId] = []
      for i in 0..<fields.length() {
        let fty = if i < field_types.length() { field_types[i] } else { @ir.TRawPtr }
        if fields[i] == "f" {
          vals.push(lower_coerce(self, b, closure, closure_ty, fty, meta))
        } else {
          vals.push(lower_default_value(self, b, fty, meta))
        }
      }
      let result = b.new_value(iter_ty)
      b.emit(instr_struct_new(result, id, vals))
      (result, iter_ty)
    }
    _ => (closure, iter_ty)
  }
}
