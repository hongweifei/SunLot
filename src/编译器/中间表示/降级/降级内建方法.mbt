///|
/// 将中间表示值转换为 64 位原始字，用于运行库数组等接口。
fn LowerCtx::value_to_word(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  value_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  match value_ty {
    @ir.TInt(@ir.I64, _) => value
    @ir.TInt(_, signedness) => {
      let wide = b.new_value(ty_i64())
      b.emit(instr_convert(
        if signedness is @ir.Signed { @ir.IntExtend } else { @ir.IntZext },
        wide, value, signedness is @ir.Signed,
      ))
      wide
    }
    @ir.TChar | @ir.TBool => {
      let small = if value_ty is @ir.TChar {
        value
      } else {
        let out = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.IntCast, out, value, false))
        out
      }
      let wide = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.IntExtend, wide, small, false))
      wide
    }
    @ir.TFloat(@ir.F64) => {
      let bits = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.Bitcast, bits, value, false))
      bits
    }
    @ir.TFloat(@ir.F32) => {
      let bits32 = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.Bitcast, bits32, value, false))
      let bits = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.IntZext, bits, bits32, false))
      bits
    }
    @ir.TUnit => self.int_const(b, ty_i64(), 0L)
    _ => {
      if is_managed(value_ty) {
        let raw = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, raw, value, true))
        let word = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.PtrToInt, word, raw, true))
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
  word : Int,
  target_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  match target_ty {
    @ir.TInt(@ir.I64, _) => word
    @ir.TInt(width, _) => {
      let narrow = b.new_value(@ir.TInt(width, @ir.Signed))
      b.emit(instr_convert(@ir.IntTrunc, narrow, word, true))
      lower_coerce(self, b, narrow, @ir.TInt(width, @ir.Signed), target_ty, meta)
    }
    @ir.TChar => {
      let small = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.IntTrunc, small, word, true))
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
      b.emit(instr_convert(@ir.Bitcast, out, word, false))
      out
    }
    @ir.TFloat(@ir.F32) => {
      let narrow = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.IntTrunc, narrow, word, false))
      let out = b.new_value(@ir.TFloat(@ir.F32))
      b.emit(instr_convert(@ir.Bitcast, out, narrow, false))
      out
    }
    _ => {
      if is_managed(target_ty) {
        let raw = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.IntToPtr, raw, word, true))
        let out = b.new_value(target_ty)
        b.emit(instr_convert(@ir.PtrToRef, out, raw, true))
        out
      } else {
        lower_coerce(self, b, word, ty_i64(), target_ty, meta)
      }
    }
  }
}

///|
/// 取数组类方法的返回元素类型。
fn LowerCtx::method_result_elem_type(
  self : LowerCtx,
  meta : @ast.NodeMeta,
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
  call : @ast.CallExpr,
  label_name : String,
  positional_index : Int,
) -> @ast.Expr? {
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
  callee : Int,
  callee_ty : Ty,
  args : Array[Int],
  meta : @ast.NodeMeta,
) -> (Int, Ty) {
  match callee_ty {
    @ir.TFunc(_, ret_ty, errors) => {
      if errors.length() > 0 {
        let result_ty = @ir.TErrorResult(ret_ty, errors)
        let result = b.new_value(result_ty)
        b.emit(instr_call_indirect(callee, args, result))
        return (result, result_ty)
      }
      if ty_equal(ret_ty, @ir.TUnit) {
        b.emit(instr_call_indirect(callee, args, -1))
        return (-1, @ir.TUnit)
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
fn LowerCtx::lower_sequence_map(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : Int,
  input_ty : Ty,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let elem_ty = match input_ty {
    @ir.TArray(elem) => elem
    @ir.TBytes => @ir.TInt(@ir.I8, @ir.Unsigned)
    _ => @ir.TRawPtr
  }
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
  let len_i32 = match input_ty {
    @ir.TBytes => self.runtime_call(b, "运行库_字节串长度", [receiver], ty_i32(), meta)
    _ => self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
  }
  let len64 = lower_coerce(self, b, len_i32, ty_i32(), ty_i64(), meta)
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
  let elem = match input_ty {
    @ir.TBytes => {
      let idx32 = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.IntTrunc, idx32, idx, true))
      let byte_i32 = self.runtime_call(b, "运行库_字节串取字节", [receiver, idx32], ty_i32(), meta)
      let byte = b.new_value(elem_ty)
      b.emit(instr_convert(@ir.IntTrunc, byte, byte_i32, false))
      byte
    }
    _ => {
      let value = b.new_value(elem_ty)
      b.emit(instr_array_get(value, receiver, idx))
      value
    }
  }
  let (mapped, mapped_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [elem], meta,
  )
  let coerced = lower_coerce(self, b, mapped, mapped_ty, actual_elem, meta)
  b.emit(instr_array_set(out, idx, coerced))
  b.emit(instr_jump(step_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_bin(@ir.IntAdd, next, idx, one))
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
  receiver : Int,
  elem_ty : Ty,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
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
  let len_i32 = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
  let len64 = lower_coerce(self, b, len_i32, ty_i32(), ty_i64(), meta)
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
  let elem = b.new_value(elem_ty)
  b.emit(instr_array_get(elem, receiver, idx))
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
  b.emit(instr_bin(@ir.IntAdd, next, idx, one))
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
  receiver : Int,
  elem_ty : Ty,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
) -> (Int, Ty) {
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
  let len_i32 = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
  let len64 = lower_coerce(self, b, len_i32, ty_i32(), ty_i64(), meta)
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
  let elem = b.new_value(elem_ty)
  b.emit(instr_array_get(elem, receiver, idx))
  let (pred, pred_ty) = self.call_closure_value(
    b, closure_val, closure_ty, [elem], meta,
  )
  let pred_bool = lower_coerce(self, b, pred, pred_ty, @ir.TBool, meta)
  b.emit(instr_cond_jump(pred_bool, step_block, [], false_block, []))
  b.set_block(step_block)
  let one = self.int_const(b, ty_i64(), 1L)
  let next = b.new_value(ty_i64())
  b.emit(instr_bin(@ir.IntAdd, next, idx, one))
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
  meta : @ast.NodeMeta,
) -> (Int, Ty) {
  let option_ty = @ir.TErrorResult(some_ty, [])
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
/// 处理内建容器、文本与标量接收者方法。
fn LowerCtx::lower_builtin_receiver_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : Int,
  name : String,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty)? {
  let rv_ty = b.value_ty(receiver)
  match rv_ty {
    @ir.TArray(elem_ty) => {
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "filter" {
        return Some(self.lower_array_filter(b, env, receiver, elem_ty, call, meta, expected))
      }
      if name == "all" {
        return Some(self.lower_array_all(b, env, receiver, elem_ty, call, meta))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "unsafe_get" || name == "get") && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组取", [receiver, index64], ty_i64(), meta,
        )
        let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        return Some((result, elem_ty))
      }
      if (name == "unsafe_set" || name == "set") && call.args.length() >= 2 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let (value, value_ty) = self.lower_expr(b, env, call.args[1], Some(elem_ty))
        let word = self.value_to_word(b, value, value_ty, meta)
        let _ = self.runtime_call(
          b, "运行库_数组置", [receiver, index64, word], @ir.TUnit, meta,
        )
        return Some((-1, @ir.TUnit))
      }
      if name == "push" && call.args.length() >= 1 {
        let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(elem_ty))
        let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
        let word = self.value_to_word(b, coerced, elem_ty, meta)
        let _ = self.runtime_call(
          b, "运行库_数组压入", [receiver, word], @ir.TRawPtr, meta,
        )
        return Some((-1, @ir.TUnit))
      }
      if name == "append" && call.args.length() >= 1 {
        let (other, other_ty) = self.lower_expr(b, env, call.args[0], None)
        match other_ty {
          @ir.TArray(_) | @ir.TFixedArray(_, _) => {
            let _ = self.runtime_call(
              b, "运行库_数组汇入", [receiver, other], @ir.TRawPtr, meta,
            )
            return Some((-1, @ir.TUnit))
          }
          _ => {
            self.report(meta, "追加方法需要数组实参。")
            return Some((-1, @ir.TUnit))
          }
        }
      }
      if name == "repeat" && call.args.length() >= 1 {
        let (count, count_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let count32 = lower_coerce(self, b, count, count_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组倍构", [receiver, count32], @ir.TRawPtr, meta,
        )
        let out_ty = @ir.TArray(elem_ty)
        let out = lower_coerce(self, b, raw, @ir.TRawPtr, out_ty, meta)
        return Some((out, out_ty))
      }
      if name == "join" && call.args.length() >= 1 {
        let (sep, sep_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let sep_text = lower_coerce(self, b, sep, sep_ty, @ir.TText, meta)
        let out = self.runtime_call(
          b, "运行库_表连接文本", [receiver, sep_text], @ir.TText, meta,
        )
        return Some((out, @ir.TText))
      }
    }
    @ir.TText => {
      if (name == "unsafe_get" || name == "at") && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_文本取码元", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I16, @ir.Unsigned)))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_文本长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if name == "trim" {
        let chars = match call_optional_arg(call, "chars", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TText))
            lower_coerce(self, b, v, vt, @ir.TText, meta)
          }
          None => {
            let idx = self.module.add_constant(@ir.CText("\t\n\r "))
            let v = b.new_value(@ir.TText)
            b.emit(instr_const_text(v, idx))
            v
          }
        }
        let out = self.runtime_call(b, "运行库_文本修剪", [receiver, chars], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "escape" {
        let quote = match call_optional_arg(call, "quote", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
            lower_coerce(self, b, v, vt, @ir.TBool, meta)
          }
          None => self.bool_const(b, true)
        }
        let out = self.runtime_call(b, "运行库_文本转义", [receiver, quote], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "repeat" && call.args.length() >= 1 {
        let (count, count_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let count32 = lower_coerce(self, b, count, count_ty, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_文本倍构", [receiver, count32], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "has_suffix" && call.args.length() >= 1 {
        let (suf, suf_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let suffix = lower_coerce(self, b, suf, suf_ty, @ir.TText, meta)
        let out = self.runtime_call(b, "运行库_尾段匹配", [receiver, suffix], @ir.TBool, meta)
        return Some((out, @ir.TBool))
      }
      if name == "strip_prefix" && call.args.length() >= 1 {
        let (pre, pre_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let prefix = lower_coerce(self, b, pre, pre_ty, @ir.TText, meta)
        let plen = self.runtime_call(b, "运行库_文本前缀长度", [receiver, prefix], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreaterEqual, cond, plen, zero))
        let slot = b.add_slot(self.fresh("去前缀结果"), @ir.TErrorResult(@ir.TText, []), true, false)
        let yes_block = b.add_block(b.fresh_label("去前缀有"))
        let no_block = b.add_block(b.fresh_label("去前缀无"))
        let merge = b.add_block(b.fresh_label("去前缀合"))
        b.emit(instr_cond_jump(cond, yes_block, [], no_block, []))
        b.set_block(yes_block)
        let rest = self.runtime_call(b, "运行库_文本后缀", [receiver, plen], @ir.TText, meta)
        let some = self.lower_option_some(b, rest, @ir.TErrorResult(@ir.TText, []), meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(no_block)
        let none = self.lower_option_none(b, @ir.TErrorResult(@ir.TText, []), meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(@ir.TErrorResult(@ir.TText, []))
        b.emit(instr_slot_read(out, slot))
        return Some((out, @ir.TErrorResult(@ir.TText, [])))
      }
      if name == "strip_suffix" && call.args.length() >= 1 {
        let (suf, suf_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let suffix = lower_coerce(self, b, suf, suf_ty, @ir.TText, meta)
        let matched = self.runtime_call(b, "运行库_尾段匹配", [receiver, suffix], @ir.TBool, meta)
        let slot = b.add_slot(self.fresh("去后缀结果"), @ir.TErrorResult(@ir.TText, []), true, false)
        let yes_block = b.add_block(b.fresh_label("去后缀有"))
        let no_block = b.add_block(b.fresh_label("去后缀无"))
        let merge = b.add_block(b.fresh_label("去后缀合"))
        b.emit(instr_cond_jump(matched, yes_block, [], no_block, []))
        b.set_block(yes_block)
        let src_len = self.runtime_call(b, "运行库_文本长度", [receiver], ty_i32(), meta)
        let suf_len = self.runtime_call(b, "运行库_文本长度", [suffix], ty_i32(), meta)
        let diff = b.new_value(ty_i32())
        b.emit(instr_bin(@ir.IntSub, diff, src_len, suf_len))
        let diff64 = lower_coerce(self, b, diff, ty_i32(), ty_i64(), meta)
        let zero64 = self.int_const(b, ty_i64(), 0L)
        let raw = self.runtime_call(
          b, "运行库_文本切片", [receiver, zero64, diff64], @ir.TRawPtr, meta,
        )
        let text = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TText, meta)
        let some = self.lower_option_some(b, text, @ir.TErrorResult(@ir.TText, []), meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(no_block)
        let none = self.lower_option_none(b, @ir.TErrorResult(@ir.TText, []), meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(@ir.TErrorResult(@ir.TText, []))
        b.emit(instr_slot_read(out, slot))
        return Some((out, @ir.TErrorResult(@ir.TText, [])))
      }
    }
    @ir.TBytes => {
      if name == "unsafe_get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_字节串取字节", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I8, @ir.Unsigned)))
      }
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_字节串长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
    }
    @ir.TErrorResult(ok_ty, _) => {
      if name == "unwrap_or" && call.args.length() >= 1 {
        let (fallback, fallback_ty) = self.lower_expr(b, env, call.args[0], Some(ok_ty))
        let default_val = lower_coerce(self, b, fallback, fallback_ty, ok_ty, meta)
        let slot = b.add_slot(self.fresh("取值结果"), ok_ty, true, false)
        let ok_block = b.add_block(b.fresh_label("取值有"))
        let err_block = b.add_block(b.fresh_label("取值无"))
        let merge = b.add_block(b.fresh_label("取值合"))
        b.emit(instr_branch_error(receiver, ok_block, err_block))
        b.set_block(ok_block)
        let ok_val = b.new_value(ok_ty)
        b.emit(instr_unwrap_normal(ok_val, receiver))
        b.emit(instr_slot_write(slot, ok_val))
        b.emit(instr_jump(merge, []))
        b.set_block(err_block)
        b.emit(instr_slot_write(slot, default_val))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(ok_ty)
        b.emit(instr_slot_read(out, slot))
        return Some((out, ok_ty))
      }
    }
    @ir.TChar => {
      if name == "escape" {
        let quote = match call_optional_arg(call, "quote", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
            lower_coerce(self, b, v, vt, @ir.TBool, meta)
          }
          None => self.bool_const(b, true)
        }
        let code = lower_coerce(self, b, receiver, @ir.TChar, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_字符转义", [code, quote], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
    }
    @ir.TInt(width, signedness) => {
      if name == "to_hex" {
        let code = lower_coerce(self, b, receiver, rv_ty, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_字节转十六进制", [code], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "abs" {
        if signedness is @ir.Signed && width != @ir.I8 {
          let zero = self.int_const(b, ty_i32(), 0L)
          let wide = lower_coerce(self, b, receiver, rv_ty, ty_i32(), meta)
          let neg = b.new_value(ty_i32())
          b.emit(instr_unary(@ir.IntNeg, neg, wide))
          let less = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PLess, less, wide, zero))
          let chosen = self.lower_choose_value(b, less, neg, wide, ty_i32(), meta)
          let out = lower_coerce(self, b, chosen, ty_i32(), rv_ty, meta)
          return Some((out, rv_ty))
        }
        return Some((receiver, rv_ty))
      }
    }
    @ir.TFloat(@ir.F64) => {
      if name == "abs" {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, receiver, false))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntAnd, masked, bits, mask))
        let out = b.new_value(@ir.TFloat(@ir.F64))
        b.emit(instr_convert(@ir.Bitcast, out, masked, false))
        return Some((out, @ir.TFloat(@ir.F64)))
      }
    }
    @ir.TFloat(@ir.F32) => {
      if name == "abs" {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, receiver, false))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_bin(@ir.IntAnd, masked, bits, mask))
        let out = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.Bitcast, out, masked, false))
        return Some((out, @ir.TFloat(@ir.F32)))
      }
    }
    _ => ()
  }
  None
}

///|
/// 处理限定标量静态方法调用，例如 Double::max、Int32::min。
fn LowerCtx::lower_qualified_scalar_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  name : String,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
) -> (Int, Ty)? {
  let sep = associated_last_segment(name)
  if sep == name {
    return None
  }
  let mut cut = -1
  let chars = name.to_array()
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut < 0 {
    return None
  }
  let qualifier = String::from_array(chars[0:cut])
  let method_name = String::from_array(chars[(cut + 2):chars.length()])
  let target_ty : Ty? = match qualifier {
    "Int32" | "Int" | "整数" => Some(ty_i32())
    "Int64" | "长整数" => Some(ty_i64())
    "Int16" | "整数16" => Some(@ir.TInt(@ir.I16, @ir.Signed))
    "UInt16" | "无符号整数16" => Some(@ir.TInt(@ir.I16, @ir.Unsigned))
    "UInt32" | "UInt" | "无符号整数32" => Some(ty_u32())
    "UInt64" | "无符号整数64" => Some(ty_u64())
    "Byte" | "字节" => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
    "Double" | "数值" | "浮点数" => Some(@ir.TFloat(@ir.F64))
    "Float" => Some(@ir.TFloat(@ir.F32))
    _ => None
  }
  let ty = match target_ty {
    Some(found) => found
    None => return None
  }
  if method_name == "to_hex" && call.args.length() == 1 {
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let coerced = lower_coerce(self, b, value, value_ty, ty, meta)
    let code = lower_coerce(self, b, coerced, ty, ty_i32(), meta)
    let out = self.runtime_call(b, "运行库_字节转十六进制", [code], @ir.TText, meta)
    return Some((out, @ir.TText))
  }
  if method_name == "abs" && call.args.length() == 1 {
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let coerced = lower_coerce(self, b, value, value_ty, ty, meta)
    match ty {
      @ir.TInt(_, signedness) => if signedness is @ir.Signed {
        let zero = self.int_const(b, ty, 0L)
        let less = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, less, coerced, zero))
        let neg = b.new_value(ty)
        b.emit(instr_unary(@ir.IntNeg, neg, coerced))
        let chosen = self.lower_choose_value(b, less, neg, coerced, ty, meta)
        return Some((chosen, ty))
      } else {
        return Some((coerced, ty))
      }
      @ir.TFloat(@ir.F64) => {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, coerced, false))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(ty)
        b.emit(instr_convert(@ir.Bitcast, result, masked, false))
        return Some((result, ty))
      }
      @ir.TFloat(@ir.F32) => {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, coerced, false))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(ty)
        b.emit(instr_convert(@ir.Bitcast, result, masked, false))
        return Some((result, ty))
      }
      _ => return Some((coerced, ty))
    }
  }
  if (method_name == "max" || method_name == "min") && call.args.length() == 2 {
    let (left, left_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let (right, right_ty) = self.lower_expr(b, env, call.args[1], Some(ty))
    let lv = lower_coerce(self, b, left, left_ty, ty, meta)
    let rv = lower_coerce(self, b, right, right_ty, ty, meta)
    let cond = b.new_value(@ir.TBool)
    let pred = if method_name == "max" { @ir.PGreaterEqual } else { @ir.PLessEqual }
    match ty {
      @ir.TFloat(_) => b.emit(instr_float_cmp(pred, cond, lv, rv))
      _ => b.emit(instr_int_cmp(pred, cond, lv, rv))
    }
    let chosen = self.lower_choose_value(b, cond, lv, rv, ty, meta)
    return Some((chosen, ty))
  }
  None
}

///|
/// 为具体类型生成实现方法查找候选键。
fn lower_impl_key_candidates(ty : Ty) -> Array[String] {
  let keys : Array[String] = []
  match ty {
    @ir.TInt(@ir.I32, @ir.Signed) => {
      keys.push("Int32")
      keys.push("Int")
      keys.push("整数")
    }
    @ir.TInt(@ir.I64, @ir.Signed) => {
      keys.push("Int64")
      keys.push("长整数")
    }
    @ir.TInt(@ir.I16, @ir.Signed) => {
      keys.push("Int16")
      keys.push("整数16")
    }
    @ir.TInt(@ir.I16, @ir.Unsigned) => {
      keys.push("UInt16")
      keys.push("无符号整数16")
    }
    @ir.TInt(@ir.I32, @ir.Unsigned) => {
      keys.push("UInt")
      keys.push("UInt32")
      keys.push("无符号整数32")
    }
    @ir.TInt(@ir.I64, @ir.Unsigned) => {
      keys.push("UInt64")
      keys.push("无符号整数64")
    }
    @ir.TInt(@ir.I8, @ir.Unsigned) => {
      keys.push("Byte")
      keys.push("字节")
      keys.push("UInt8")
    }
    @ir.TInt(@ir.I8, @ir.Signed) => {
      keys.push("Int8")
      keys.push("整数8")
    }
    @ir.TFloat(@ir.F64) => {
      keys.push("Double")
      keys.push("数值")
    }
    @ir.TFloat(@ir.F32) => {
      keys.push("Float")
      keys.push("单精度浮点数")
    }
    @ir.TText => {
      keys.push("String")
      keys.push("文本")
      keys.push("StringView")
      keys.push("文本视图")
    }
    @ir.TBytes => {
      keys.push("Bytes")
      keys.push("字节串")
      keys.push("BytesView")
      keys.push("字节视图")
    }
    @ir.TBool => {
      keys.push("Bool")
      keys.push("布尔")
    }
    @ir.TChar => {
      keys.push("Char")
      keys.push("字符")
    }
    @ir.TUnit => {
      keys.push("Unit")
      keys.push("空")
    }
    _ => ()
  }
  keys
}

fn last_type_name_segment(name : String) -> String {
  let chars = name.to_array()
  let mut cut = -1
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut >= 0 {
    String::from_array(chars[(cut + 2):chars.length()])
  } else {
    name
  }
}

fn LowerCtx::find_generic_method_key(
  self : LowerCtx,
  base : String,
  method_name : String,
) -> String? {
  let exact = self.current_package_path + "::" + base + "::" + method_name
  if self.generic_sources.get(exact) is Some(_) {
    return Some(exact)
  }
  let suffix = "::" + base + "::" + method_name
  for candidate in self.generic_sources.keys() {
    if @pub.text_ends_with(candidate, suffix) {
      return Some(candidate)
    }
  }
  None
}

///|
/// 在已求值的接收者上派发特质方法。
fn LowerCtx::lower_trait_dispatch_core(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : Int,
  receiver_ty : Ty,
  method_name : String,
  rest_args : Array[@ast.Expr],
  rest_labels : Array[String?],
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty)? {
  let candidates = lower_impl_key_candidates(receiver_ty)
  match receiver_ty {
    @ir.TStruct(id) => {
      let full = self.struct_name_of(id)
      if full.length() > 0 {
        candidates.push(full)
        candidates.push(last_type_name_segment(full))
      }
    }
    @ir.TEnum(id) => {
      let full = self.enum_name_of(id)
      if full.length() > 0 {
        candidates.push(full)
        candidates.push(last_type_name_segment(full))
      }
    }
    @ir.TError(Some(id)) => {
      let full = self.error_owner_name(id)
      if full.length() > 0 {
        candidates.push(full)
        candidates.push(last_type_name_segment(full))
      }
    }
    @ir.TError(None) => {
      candidates.push("Error")
      candidates.push("错误")
    }
    _ => ()
  }
  for key in candidates {
    match self.impl_methods.get(key + "::" + method_name) {
      Some(symbol) => match self.find_sig(symbol) {
        Some(sig) => {
          let (vals, tys) = self.lower_call_sig_arguments(
            b, env, sig, rest_args, rest_labels, Some(receiver), meta,
          )
          return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
        }
        None => ()
      }
      None => ()
    }
  }
  let generic_attempts : Array[(String, Array[Ty])] = []
  match receiver_ty {
    @ir.TArray(elem) => generic_attempts.push(("Array", [elem]))
    @ir.TFixedArray(elem, _) => generic_attempts.push(("FixedArray", [elem]))
    @ir.TMap(key, value) => generic_attempts.push(("Map", [key, value]))
    @ir.TErrorResult(ok, _) => {
      generic_attempts.push(("Option", [ok]))
      generic_attempts.push(("Result", [ok, @ir.TRawPtr]))
    }
    @ir.TTuple(items) => {
      generic_attempts.push(("Tuple" + items.length().to_string(), items))
    }
    @ir.TStruct(id) | @ir.TEnum(id) => {
      match self.specialized_type_base.get(id) {
        Some(base) => match self.specialized_type_args.get(id) {
          Some(args) => generic_attempts.push((last_type_name_segment(base), args))
          None => ()
        }
        None => ()
      }
    }
    _ => ()
  }
  for attempt in generic_attempts {
    let base = attempt.0
    let type_args = attempt.1
    match self.find_generic_method_key(base, method_name) {
      Some(generic_key) => {
        match self.specialize_generic_method(
          generic_key, method_name, type_args, receiver_ty, meta,
        ) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, rest_args, rest_labels, Some(receiver), meta,
            )
            return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
          }
          None => ()
        }
      }
      None => ()
    }
  }
  None
}

///|
/// 按特质静态写法派发到具体类型实现，例如 Debug::to_repr(value)。
fn LowerCtx::lower_trait_method_dispatch(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : Int,
  receiver_ty : Ty,
  method_name : String,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty)? {
  let rest_args : Array[@ast.Expr] = []
  for i in 1..<call.args.length() {
    rest_args.push(call.args[i])
  }
  let rest_labels : Array[String?] = []
  for i in 1..<call.arg_labels.length() {
    rest_labels.push(call.arg_labels[i])
  }
  self.lower_trait_dispatch_core(
    b, env, receiver, receiver_ty, method_name, rest_args, rest_labels, meta,
    expected,
  )
}

///|
/// 构造文本常量值。
fn LowerCtx::repr_text_constant(
  self : LowerCtx,
  b : FuncBuilder,
  text : String,
) -> Int {
  let index = self.module.add_constant(@ir.CText(text))
  let value = b.new_value(@ir.TText)
  b.emit(instr_const_text(value, index))
  value
}

///|
/// 构造 Repr 的 Literal 节点。
fn LowerCtx::make_repr_literal(self : LowerCtx, b : FuncBuilder, text : Int, repr_ty : Ty, repr_id : Int) -> Int {
  let tag = match self.ctor_tag.get("Literal") {
    Some(found) => found
    None => 0
  }
  let result = b.new_value(repr_ty)
  b.emit(instr_enum_new(result, repr_id, tag, [text]))
  result
}

///|
/// 构造带标签参数数组，用于 Repr::Enum。
fn LowerCtx::make_repr_labeled_args(
  self : LowerCtx,
  b : FuncBuilder,
  items : Array[(String?, Int)],
  repr_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  let option_ty = @ir.TErrorResult(@ir.TText, [])
  let pair_ty = @ir.TTuple([option_ty, repr_ty])
  let array_ty = @ir.TArray(pair_ty)
  let len = self.int_const(b, ty_i64(), items.length().to_int64())
  let array = b.new_value(array_ty)
  b.emit(instr_array_new(array, len))
  for i in 0..<items.length() {
    let (label, repr_val) = items[i]
    let label_val = match label {
      Some(name) => {
        let text = self.repr_text_constant(b, name)
        self.lower_option_some(b, text, option_ty, meta)
      }
      None => self.lower_option_none(b, option_ty, meta)
    }
    let pair = b.new_value(pair_ty)
    b.emit(instr_tuple_new(pair, [label_val, repr_val]))
    let index = self.int_const(b, ty_i64(), i.to_int64())
    b.emit(instr_array_set(array, index, pair))
  }
  array
}

///|
/// 构造 Repr 的 Enum 节点。
fn LowerCtx::make_repr_enum_node(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  items : Array[(String?, Int)],
  repr_ty : Ty,
  repr_id : Int,
  meta : @ast.NodeMeta,
) -> Int {
  let tag = match self.ctor_tag.get("Enum") {
    Some(found) => found
    None => 0
  }
  let name_val = self.repr_text_constant(b, name)
  let args = self.make_repr_labeled_args(b, items, repr_ty, meta)
  let result = b.new_value(repr_ty)
  b.emit(instr_enum_new(result, repr_id, tag, [name_val, args]))
  result
}

///|
/// 对错误载荷值调用 Debug 特质生成 Repr，缺少实现时返回文本字面量。
fn LowerCtx::debug_repr_of_payload(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  value_ty : Ty,
  repr_ty : Ty,
  repr_id : Int,
  meta : @ast.NodeMeta,
) -> Int {
  let result : (Int, Ty)? = self.lower_trait_dispatch_core(
    b, [], value, value_ty, "to_repr", [], [], meta, None,
  )
  match result {
    Some((repr_val, _)) => repr_val
    None => {
      let text = self.repr_text_constant(b, "<错误载荷>")
      self.make_repr_literal(b, text, repr_ty, repr_id)
    }
  }
}

///|
/// 把错误值转换为 Repr，供 %error.to_repr 原语使用。
fn LowerCtx::lower_error_to_repr(
  self : LowerCtx,
  b : FuncBuilder,
  error_value : Int,
  meta : @ast.NodeMeta,
) -> (Int, Ty) {
  let repr_id = match self.enum_ids.get("Repr") {
    Some(found) => found
    None => {
      self.report(meta, "错误分解需要 Repr 类型。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  let repr_ty = @ir.TEnum(repr_id)
  let slot = b.add_slot(self.fresh("错误表示"), repr_ty, true, false)
  let message = b.new_value(@ir.TText)
  b.emit(instr_error_message(message, error_value))
  let default_repr = self.make_repr_literal(b, message, repr_ty, repr_id)
  b.emit(instr_slot_write(slot, default_repr))
  let merge = b.add_block(b.fresh_label("错误表示合"))
  let seen_owners : Map[String, Bool] = Map([])
  let error_owner_keys : Array[String] = []
  for key in self.error_ids.keys() {
    error_owner_keys.push(key)
  }
  for key in error_owner_keys {
    let owner = match self.error_ids.get(key) {
      Some(found) => found
      None => continue
    }
    let owner_name = self.error_owner_name(owner)
    if seen_owners.get(owner_name) is Some(_) {
      continue
    }
    seen_owners[owner_name] = true
    let variants = match self.enum_variants.get(owner_name) {
      Some(list) => list
      None => match self.enum_variants.get(last_type_name_segment(owner_name)) {
        Some(list) => list
        None => []
      }
    }
    if variants.length() == 0 {
      continue
    }
    let id_val = b.new_value(ty_i64())
    b.emit(instr_error_type_id(id_val, error_value))
    for tag in 0..<variants.length() {
      let variant_name = variants[tag]
      let code = self.error_variant_code(owner, tag)
      let expected_id = self.int_const(b, ty_i64(), code.to_int64())
      let cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, cond, id_val, expected_id))
      let match_block = b.add_block(b.fresh_label("错误分支"))
      let next_block = b.add_block(b.fresh_label("错误下支"))
      b.emit(instr_cond_jump(cond, match_block, [], next_block, []))
      b.set_block(match_block)
      let payload_types = self.enum_payload_types_for(owner, variant_name)
      let field_names = match self.ctor_fields.get(variant_name) {
        Some(found) => found
        None => []
      }
      let literal_items : Array[(String?, Int)] = []
      if payload_types.length() == 1 {
        let payload_ty = payload_types[0]
        let payload = b.new_value(payload_ty)
        b.emit(instr_error_payload(payload, error_value))
        let repr_val = self.debug_repr_of_payload(
          b, payload, payload_ty, repr_ty, repr_id, meta,
        )
        let label : String? = if field_names.length() > 0 {
          Some(field_names[0])
        } else {
          None
        }
        literal_items.push((label, repr_val))
      } else if payload_types.length() > 1 {
        let tuple_ty = @ir.TTuple(payload_types)
        let payload = b.new_value(tuple_ty)
        b.emit(instr_error_payload(payload, error_value))
        for i in 0..<payload_types.length() {
          let field_ty = payload_types[i]
          let field = b.new_value(field_ty)
          b.emit(instr_tuple_get(field, payload, i))
          let repr_val = self.debug_repr_of_payload(
            b, field, field_ty, repr_ty, repr_id, meta,
          )
          let label : String? = if i < field_names.length() {
            Some(field_names[i])
          } else {
            None
          }
          literal_items.push((label, repr_val))
        }
      }
      let built = self.make_repr_enum_node(
        b, variant_name, literal_items, repr_ty, repr_id, meta,
      )
      b.emit(instr_slot_write(slot, built))
      b.emit(instr_jump(merge, []))
      b.set_block(next_block)
    }
  }
  if !b.current_terminated() {
    b.emit(instr_jump(merge, []))
  }
  b.set_block(merge)
  let out = b.new_value(repr_ty)
  b.emit(instr_slot_read(out, slot))
  (out, repr_ty)
}
