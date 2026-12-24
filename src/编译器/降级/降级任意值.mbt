///|
/// 降级任意值：装箱、拆箱与动态运算分派。

/// 任意值的运行时种类标签。
fn any_tag_of_ty(ty : Ty) -> Int {
  match ty {
    @ir.TUnit => 0
    @ir.TBool => 1
    @ir.TInt(@ir.I32, _) => 2
    @ir.TChar => 2
    @ir.TInt(@ir.I64, _) => 3
    @ir.TInt(_, _) => 2
    @ir.TFloat(_) => 4
    @ir.TText => 5
    @ir.TStringView => 5
    @ir.TBytes => 6
    @ir.TBytesView => 6
    @ir.TArray(_) | @ir.TFixedArray(_, _) | @ir.TArrayView(_, _) => 7
    @ir.TMap(_, _) => 8
    @ir.TStruct(_) => 9
    @ir.TEnum(_) => 10
    @ir.TRawPtr => 11
    _ => 0
  }
}

/// 判断类型在任意值载荷中是否以命名类型标识存放。
fn any_uses_type_id(ty : Ty) -> Bool {
  match ty {
    @ir.TStruct(_) | @ir.TEnum(_) => true
    _ => false
  }
}

fn any_type_id_word(ty : Ty) -> Int64 {
  match ty {
    @ir.TStruct(id) => id.to_int().to_int64()
    @ir.TEnum(id) => id.to_int().to_int64()
    _ => 0L
  }
}

/// 把具体类型的值装箱为任意值。
fn LowerCtx::box_any(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  if ty_equal(value_ty, @ir.TAny) {
    return value
  }
  let tag = self.int_const(b, ty_i32(), any_tag_of_ty(value_ty).to_int64())
  let type_id = self.int_const(b, ty_i64(), any_type_id_word(value_ty))
  let payload = self.value_to_word(b, value, value_ty, meta)
  let boxed = self.runtime_call(
    b, "运行库_动态装箱", [tag, type_id, payload], @ir.TRawPtr, meta,
  )
  let any_value = b.new_value(@ir.TAny)
  b.emit(instr_convert(@ir.PtrToRef, any_value, boxed))
  any_value
}

/// 把任意值拆箱为目标类型的值，类型不符时报告运行时错误。
fn LowerCtx::unbox_any(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  target_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  if ty_equal(target_ty, @ir.TAny) {
    return value
  }
  let raw = b.new_value(@ir.TRawPtr)
  b.emit(instr_convert(@ir.RefToPtr, raw, value))
  let word = if any_uses_type_id(target_ty) {
    let expected = self.int_const(b, ty_i64(), any_type_id_word(target_ty))
    self.runtime_call(
      b, "运行库_动态要求类型", [raw, expected], ty_i64(), meta,
    )
  } else {
    let expected = self.int_const(b, ty_i32(), any_tag_of_ty(target_ty).to_int64())
    self.runtime_call(
      b, "运行库_动态要求标签", [raw, expected], ty_i64(), meta,
    )
  }
  self.word_to_value(b, word, target_ty, meta)
}

/// 把任意值引用转换为运行时使用的原始指针。
fn LowerCtx::any_raw(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
) -> @ir.ValueId {
  let _ = self
  let raw = b.new_value(@ir.TRawPtr)
  b.emit(instr_convert(@ir.RefToPtr, raw, value))
  raw
}

/// 以装箱后的任意值调用动态运算，再把结果拆箱为期望类型。
fn LowerCtx::lower_any_binary(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  bin : @sem.BinaryExpr,
  expected : Ty?,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (left, left_ty) = self.lower_expr(b, env, bin.left, None)
  let (right, right_ty) = self.lower_expr(b, env, bin.right, None)
  let left_any = self.any_raw(b, self.box_any(b, left, left_ty, meta))
  let right_any = self.any_raw(b, self.box_any(b, right, right_ty, meta))
  let runtime_name = match bin.op {
    @sem.BinaryOp::Add => "运行库_动态加法"
    @sem.BinaryOp::Sub => "运行库_动态减法"
    @sem.BinaryOp::Mul => "运行库_动态乘法"
    @sem.BinaryOp::Div => "运行库_动态除法"
    @sem.BinaryOp::Mod => "运行库_动态取余"
    @sem.BinaryOp::BitAnd => "运行库_动态按位与"
    @sem.BinaryOp::BitOr => "运行库_动态按位或"
    @sem.BinaryOp::BitXor => "运行库_动态按位异或"
    @sem.BinaryOp::Shl => "运行库_动态左移"
    @sem.BinaryOp::Shr => "运行库_动态右移"
    @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => "运行库_动态相等"
    @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt |
    @sem.BinaryOp::Ge => "运行库_动态比较"
    @sem.BinaryOp::And | @sem.BinaryOp::Or => "运行库_动态相等"
  }
  match bin.op {
    @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
      let flag = self.runtime_call(
        b, runtime_name, [left_any, right_any], @ir.TBool, meta,
      )
      let result = if bin.op == @sem.BinaryOp::Ne {
        let inverted = b.new_value(@ir.TBool)
        b.emit(instr_bool_not(inverted, flag))
        inverted
      } else {
        flag
      }
      (result, @ir.TBool)
    }
    @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt |
    @sem.BinaryOp::Ge => {
      let predicate = match bin.op {
        @sem.BinaryOp::Lt => 0
        @sem.BinaryOp::Le => 1
        @sem.BinaryOp::Gt => 2
        _ => 3
      }
      let predicate_value = self.int_const(b, ty_i32(), predicate.to_int64())
      let flag = self.runtime_call(
        b, runtime_name, [left_any, right_any, predicate_value], @ir.TBool, meta,
      )
      (flag, @ir.TBool)
    }
    @sem.BinaryOp::And | @sem.BinaryOp::Or => {
      let left_flag = self.runtime_call(
        b, "运行库_动态真伪", [left_any], @ir.TBool, meta,
      )
      let right_flag = self.runtime_call(
        b, "运行库_动态真伪", [right_any], @ir.TBool, meta,
      )
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(
        if bin.op == @sem.BinaryOp::And { @ir.BoolAnd } else { @ir.BoolOr },
        out, left_flag, right_flag,
      ))
      (out, @ir.TBool)
    }
    _ => {
      let boxed = self.runtime_call(
        b, runtime_name, [left_any, right_any], @ir.TRawPtr, meta,
      )
      let any_result = b.new_value(@ir.TAny)
      b.emit(instr_convert(@ir.PtrToRef, any_result, boxed))
      let target = match expected {
        Some(ty) => ty
        None => @ir.TAny
      }
      let typed = self.unbox_any(b, any_result, target, meta)
      (typed, target)
    }
  }
}

/// 以装箱后的任意值执行动态一元运算。
fn LowerCtx::lower_any_unary(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  unary : @sem.UnaryExpr,
  expected : Ty?,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (operand, operand_ty) = self.lower_expr(b, env, unary.operand, None)
  let boxed = self.any_raw(b, self.box_any(b, operand, operand_ty, meta))
  let target = match expected {
    Some(ty) => ty
    None => @ir.TAny
  }
  match unary.op {
    @sem.UnaryOp::Not => {
      let flag = self.runtime_call(
        b, "运行库_动态真伪", [boxed], @ir.TBool, meta,
      )
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(out, flag))
      (out, @ir.TBool)
    }
    @sem.UnaryOp::Neg => {
      let negated = self.runtime_call(
        b, "运行库_动态取负", [boxed], @ir.TRawPtr, meta,
      )
      let any_value = b.new_value(@ir.TAny)
      b.emit(instr_convert(@ir.PtrToRef, any_value, negated))
      (self.unbox_any(b, any_value, target, meta), target)
    }
    @sem.UnaryOp::Pos => (self.unbox_any(b, boxed, target, meta), target)
    @sem.UnaryOp::BitNot => (self.unbox_any(b, boxed, target, meta), target)
  }
}

/// 把任意值转为文本。
fn LowerCtx::any_to_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let raw = b.new_value(@ir.TRawPtr)
  b.emit(instr_convert(@ir.RefToPtr, raw, value))
  self.runtime_call(b, "运行库_动态转文本", [raw], @ir.TText, meta)
}

///|
/// 生成表的文本形式：以「表：」开头，元素之间以顿号分隔。
fn LowerCtx::sequence_to_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  elem_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let prefix_index = self.module.add_constant(@ir.CText("表："))
  let prefix = b.new_value(@ir.TText)
  b.emit(instr_const_text(prefix, prefix_index))
  let separator_index = self.module.add_constant(@ir.CText("、"))
  let separator = b.new_value(@ir.TText)
  b.emit(instr_const_text(separator, separator_index))
  let accumulator = b.add_slot(self.fresh("表文本"), @ir.TText, true, false)
  b.emit(instr_slot_write(accumulator, prefix))
  let length_ty = match value_ty {
    @ir.TFixedArray(_, _) => {
      let len = b.new_value(ty_i32())
      b.emit(instr_fixed_array_len(len, value))
      len
    }
    _ => {
      let len = b.new_value(ty_i32())
      b.emit(instr_array_len(len, value))
      len
    }
  }
  let index_slot = b.add_slot(self.fresh("表序号"), ty_i32(), true, false)
  let zero = self.int_const(b, ty_i32(), 0L)
  b.emit(instr_slot_write(index_slot, zero))
  let loop_block = b.add_block(b.fresh_label("表文本循环"))
  let body_block = b.add_block(b.fresh_label("表文本元素"))
  let exit_block = b.add_block(b.fresh_label("表文本结束"))
  b.emit(instr_jump(loop_block, []))
  b.set_block(loop_block)
  let index = b.new_value(ty_i32())
  b.emit(instr_slot_read(index, index_slot))
  let still = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, still, index, length_ty))
  b.emit(instr_cond_jump(still, body_block, [], exit_block, []))
  b.set_block(body_block)
  if !ty_equal(elem_ty, @ir.TUnit) {
    let element = b.new_value(elem_ty)
    match value_ty {
      @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_get(element, value, index))
      _ => b.emit(instr_array_get(element, value, index))
    }
    let current = b.new_value(@ir.TText)
    b.emit(instr_slot_read(current, accumulator))
    let is_first = b.new_value(@ir.TBool)
    let zero_value = self.int_const(b, ty_i32(), 0L)
    b.emit(instr_int_cmp(@ir.PEqual, is_first, index, zero_value))
    let joined = self.runtime_call(
      b, "运行库_文本连接", [current, separator], @ir.TText, meta,
    )
    let chosen_slot = b.add_slot(self.fresh("表文本前缀"), @ir.TText, true, false)
    chosen_block_slot_write(self, b, chosen_slot, is_first, current, joined)
    let chosen = b.new_value(@ir.TText)
    b.emit(instr_slot_read(chosen, chosen_slot))
    let element_text = self.to_text(b, element, elem_ty, meta)
    let combined = self.runtime_call(
      b, "运行库_文本连接", [chosen, element_text], @ir.TText, meta,
    )
    b.emit(instr_slot_write(accumulator, combined))
  }
  let next_index = b.new_value(ty_i32())
  let one = self.int_const(b, ty_i32(), 1L)
  b.emit(instr_int_bin(@ir.IntAdd, next_index, index, one))
  b.emit(instr_slot_write(index_slot, next_index))
  b.emit(instr_jump(loop_block, []))
  b.set_block(exit_block)
  let result = b.new_value(@ir.TText)
  b.emit(instr_slot_read(result, accumulator))
  result
}

///|
/// 以条件变量把槽位写入两个候选之一。
fn chosen_block_slot_write(
  ctx : LowerCtx,
  b : FuncBuilder,
  slot : @ir.SlotId,
  condition : @ir.ValueId,
  left : @ir.ValueId,
  right : @ir.ValueId,
) -> Unit {
  let _ = ctx
  let left_block = b.add_block(b.fresh_label("表文本首项"))
  let right_block = b.add_block(b.fresh_label("表文本续项"))
  let merge_block = b.add_block(b.fresh_label("表文本选择"))
  b.emit(instr_cond_jump(condition, left_block, [], right_block, []))
  b.set_block(left_block)
  b.emit(instr_slot_write(slot, left))
  b.emit(instr_jump(merge_block, []))
  b.set_block(right_block)
  b.emit(instr_slot_write(slot, right))
  b.emit(instr_jump(merge_block, []))
  b.set_block(merge_block)
}
