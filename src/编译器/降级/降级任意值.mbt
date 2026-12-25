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
    @ir.TInt(width, signedness) =>
      match (signedness, width) {
        (@ir.Signed, @ir.I8) => 101L
        (@ir.Signed, @ir.I16) => 102L
        (@ir.Signed, @ir.I32) => 103L
        (@ir.Signed, @ir.I64) => 104L
        (@ir.Unsigned, @ir.I8) => 105L
        (@ir.Unsigned, @ir.I16) => 106L
        (@ir.Unsigned, @ir.I32) => 107L
        (@ir.Unsigned, @ir.I64) => 108L
      }
    @ir.TChar => 109L
    @ir.TFloat(@ir.F32) => 110L
    @ir.TFloat(@ir.F64) => 111L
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
  self.emit_position(b, meta)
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
  // 动态运算可能报告 R1001，先记录本次运算的源位置供诊断使用。
  self.emit_position(b, meta)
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
  self.emit_position(b, meta)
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
/// 任意值的成员访问：按运行时类型标识取得具名记录或枚举布局，再读取字段。
/// 记录字段按声明顺序布局，枚举字段按案例载荷下标读取。
fn LowerCtx::lower_any_member(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  name : String,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let raw = self.any_raw(b, value)
  self.emit_position(b, meta)
  let tag = self.runtime_call(b, "运行库_动态标签", [raw], ty_i32(), meta)
  let type_id = self.runtime_call(
    b, "运行库_动态类型标识", [raw], ty_i64(), meta,
  )
  let payload = self.runtime_call(b, "运行库_动态载荷", [raw], ty_i64(), meta)
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => @ir.TAny
  }
  let result_slot = b.add_slot(self.fresh("动态字段"), result_ty, true, false)
  let merge = b.add_block(b.fresh_label("动态字段合"))
  let fail_block = b.add_block(b.fresh_label("动态字段失败"))
  let struct_tag = self.int_const(b, ty_i32(), 9L)
  let enum_tag = self.int_const(b, ty_i32(), 10L)
  let enum_block = b.add_block(b.fresh_label("动态枚举字段"))
  let struct_ok = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, struct_ok, tag, struct_tag))
  let struct_block = b.add_block(b.fresh_label("动态记录字段"))
  b.emit(instr_cond_jump(struct_ok, struct_block, [], enum_block, []))
  b.set_block(struct_block)
  for struct_name in self.struct_ids.keys() {
    let id = match self.struct_ids.get(struct_name) {
      Some(found) => found
      None => continue
    }
    let expected = self.int_const(b, ty_i64(), id.to_int().to_int64())
    let hit = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, hit, type_id, expected))
    let arm = b.add_block(b.fresh_label("动态记录分支"))
    let next = b.add_block(b.fresh_label("动态记录下"))
    b.emit(instr_cond_jump(hit, arm, [], next, []))
    b.set_block(arm)
    let field_index = self.field_index(struct_name, name)
    if field_index >= 0 {
      let field_ty = match self.struct_field_types.get(struct_name) {
        Some(tys) =>
          if field_index < tys.length() {
            tys[field_index]
          } else {
            @ir.TRawPtr
          }
        None => @ir.TRawPtr
      }
      let obj = self.any_from_payload(b, payload, @ir.TStruct(id))
      let read = b.new_value(field_ty)
      b.emit(instr_struct_get(read, obj, field_index))
      let any_value = self.box_any(b, read, field_ty, meta)
      b.emit(instr_slot_write(result_slot, any_value))
      b.emit(instr_jump(merge, []))
    } else {
      self.report(meta, "任意值中的记录没有字段“" + name + "”。")
      b.emit(instr_jump(fail_block, []))
    }
    b.set_block(next)
  }
  b.emit(instr_jump(fail_block, []))
  b.set_block(enum_block)
  let enum_ok = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, enum_ok, tag, enum_tag))
  let enum_arm = b.add_block(b.fresh_label("动态枚举取值"))
  b.emit(instr_cond_jump(enum_ok, enum_arm, [], fail_block, []))
  b.set_block(enum_arm)
  for enum_name in self.enum_ids.keys() {
    let id = match self.enum_ids.get(enum_name) {
      Some(found) => found
      None => continue
    }
    let expected = self.int_const(b, ty_i64(), id.to_int().to_int64())
    let hit = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, hit, type_id, expected))
    let arm = b.add_block(b.fresh_label("动态枚举分支"))
    let next = b.add_block(b.fresh_label("动态枚举下"))
    b.emit(instr_cond_jump(hit, arm, [], next, []))
    b.set_block(arm)
    if name == "枚举名" {
      let (text, text_ty) = self.lower_enum_name(b, id, self.any_from_payload(
        b, payload, @ir.TEnum(id),
      ), meta)
      b.emit(instr_slot_write(result_slot, self.box_any(b, text, text_ty, meta)))
      b.emit(instr_jump(merge, []))
    } else if name == "枚举序" {
      let obj = self.any_from_payload(b, payload, @ir.TEnum(id))
      let order = b.new_value(ty_i32())
      b.emit(instr_enum_tag(order, obj))
      b.emit(instr_slot_write(
        result_slot, self.box_any(b, order, ty_i32(), meta),
      ))
      b.emit(instr_jump(merge, []))
    } else {
      let (field_index, field_ty) = self.enum_payload_field(id, name)
      if field_index >= 0 {
        let obj = self.any_from_payload(b, payload, @ir.TEnum(id))
        let read = b.new_value(field_ty)
        b.emit(instr_enum_payload(read, obj, field_index))
        let any_value = self.box_any(b, read, field_ty, meta)
        b.emit(instr_slot_write(result_slot, any_value))
        b.emit(instr_jump(merge, []))
      } else {
        self.report(meta, "任意值中的枚举没有字段“" + name + "”。")
        b.emit(instr_jump(fail_block, []))
      }
    }
    b.set_block(next)
  }
  b.emit(instr_jump(fail_block, []))
  b.set_block(fail_block)
  let action = self.module.add_constant(@ir.CText("成员访问“" + name + "”"))
  let action_text = b.new_value(@ir.TText)
  b.emit(instr_const_text(action_text, action))
  let _ = self.runtime_call(
    b, "运行库_动态失败", [action_text, tag], @ir.TUnit, meta,
  )
  b.emit(instr_unreachable())
  b.set_block(merge)
  let result = b.new_value(result_ty)
  b.emit(instr_slot_read(result, result_slot))
  (result, result_ty)
}

///|
/// 由任意值载荷取回具名记录或枚举对象引用。
fn LowerCtx::any_from_payload(
  self : LowerCtx,
  b : FuncBuilder,
  payload : @ir.ValueId,
  ty : Ty,
) -> @ir.ValueId {
  let raw = b.new_value(@ir.TRawPtr)
  b.emit(instr_convert(@ir.IntToPtr, raw, payload))
  let out = b.new_value(ty)
  b.emit(instr_convert(@ir.PtrToRef, out, raw))
  out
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

///|
/// 任意值字段写入：按运行时类型标识分派到具名记录字段；非记录或字段不存在
/// 时报告 R1001。值的求值只执行一次，分派分支内按字段类型拆箱写回。
fn LowerCtx::lower_any_member_store(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  assign : @sem.AssignStmt,
  binop : @sem.BinaryOp?,
  obj : @ir.ValueId,
  name : String,
  meta : @sem.NodeMeta,
) -> Unit {
  let raw = self.any_raw(b, obj)
  self.emit_position(b, meta)
  let tag = self.runtime_call(b, "运行库_动态标签", [raw], ty_i32(), meta)
  let type_id = self.runtime_call(b, "运行库_动态类型标识", [raw], ty_i64(), meta)
  let payload = self.runtime_call(b, "运行库_动态载荷", [raw], ty_i64(), meta)
  let merge = b.add_block(b.fresh_label("动态置字段合"))
  let fail_block = b.add_block(b.fresh_label("动态置字段失败"))
  let record_tag = self.int_const(b, ty_i32(), 9L)
  let is_record = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, is_record, tag, record_tag))
  let dispatch = b.add_block(b.fresh_label("动态置字段分派"))
  b.emit(instr_cond_jump(is_record, dispatch, [], fail_block, []))
  b.set_block(dispatch)
  // 待写入值统一装箱一次，分支内按字段类型拆箱。
  let stored = match binop {
    Some(op) => {
      let (current, current_ty) = self.lower_any_member(b, obj, name, meta)
      let temp_name = self.fresh("置字段旧值")
      let temp_slot = b.add_slot(temp_name, current_ty, true, false)
      b.emit(instr_slot_write(temp_slot, current))
      let temp_env = env.copy()
      temp_env.push({ name: temp_name, slot: temp_slot, ty: current_ty, mutable: true })
      let bin : @sem.BinaryExpr = {
        op,
        left: { kind: @sem.ExprKind::Var(temp_name), meta },
        right: assign.value,
        meta,
      }
      let (value, value_ty) = self.lower_binary(b, temp_env, bin, meta, Some(@ir.TAny))
      self.box_any(b, value, value_ty, meta)
    }
    None => {
      let (value, value_ty) = self.lower_expr(b, env, assign.value, None)
      self.box_any(b, value, value_ty, meta)
    }
  }
  for struct_name in self.struct_ids.keys() {
    let id = match self.struct_ids.get(struct_name) {
      Some(found) => found
      None => continue
    }
    let expected = self.int_const(b, ty_i64(), id.to_int().to_int64())
    let hit = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, hit, type_id, expected))
    let arm = b.add_block(b.fresh_label("动态置字段分支"))
    let next = b.add_block(b.fresh_label("动态置字段下"))
    b.emit(instr_cond_jump(hit, arm, [], next, []))
    b.set_block(arm)
    let field_index = self.field_index(struct_name, name)
    if field_index >= 0 {
      let field_ty = self.struct_field_ty(id, field_index)
      let target = self.any_from_payload(b, payload, @ir.TStruct(id))
      let value = match field_ty {
        @ir.TFloat(_) => {
          // 动态记录写入数值字段时接受整数载荷并按双精度转换。
          let raw = self.any_raw(b, stored)
          let word = self.runtime_call(
            b, "运行库_动态要求数值", [raw], ty_i64(), meta,
          )
          self.word_to_value(b, word, field_ty, meta)
        }
        _ => self.unbox_any(b, stored, field_ty, meta)
      }
      b.emit(instr_struct_set(target, field_index, value))
      b.emit(instr_jump(merge, []))
    } else {
      self.report(meta, "任意值中的记录“" + struct_name + "”没有字段“" + name + "”。")
      b.emit(instr_jump(fail_block, []))
    }
    b.set_block(next)
  }
  b.emit(instr_jump(fail_block, []))
  b.set_block(fail_block)
  self.emit_position(b, meta)
  let action = self.module.add_constant(@ir.CText("置字段“" + name + "”"))
  let action_text = b.new_value(@ir.TText)
  b.emit(instr_const_text(action_text, action))
  let _ = self.runtime_call(b, "运行库_动态失败", [action_text, tag], @ir.TUnit, meta)
  b.emit(instr_unreachable())
  b.set_block(merge)
}
