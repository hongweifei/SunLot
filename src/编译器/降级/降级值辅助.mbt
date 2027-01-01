///|
/// 降级值辅助：三路比较、布尔整数转换、条件择值与标量类型名。

///|
/// 由小于与大于谓词构造三路比较结果。
fn LowerCtx::lower_three_way(
  self : LowerCtx,
  b : FuncBuilder,
  less : @ir.ValueId,
  greater : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let _ = self
  let _ = meta
  let slot = b.add_slot("三路比较", ty_i32(), true, false)
  let less_block = b.add_block(b.fresh_label("比较小"))
  let greater_block = b.add_block(b.fresh_label("比较大"))
  let equal_block = b.add_block(b.fresh_label("比较等"))
  let merge = b.add_block(b.fresh_label("比较合"))
  b.emit(instr_cond_jump(less, less_block, [], greater_block, []))
  b.set_block(less_block)
  let minus = self.int_const(b, ty_i32(), -1L)
  b.emit(instr_slot_write(slot, minus))
  b.emit(instr_jump(merge, []))
  b.set_block(greater_block)
  let gt_slot = b.add_block(b.fresh_label("比较更大"))
  b.emit(instr_cond_jump(greater, gt_slot, [], equal_block, []))
  b.set_block(gt_slot)
  let one = self.int_const(b, ty_i32(), 1L)
  b.emit(instr_slot_write(slot, one))
  b.emit(instr_jump(merge, []))
  b.set_block(equal_block)
  let zero = self.int_const(b, ty_i32(), 0L)
  b.emit(instr_slot_write(slot, zero))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(ty_i32())
  b.emit(instr_slot_read(out, slot))
  out
}

///|
/// 分配长度 `len64` 的字节串并把每个字节填成 `fill`（整数32）。
fn LowerCtx::lower_bytes_make_filled(
  self : LowerCtx,
  b : FuncBuilder,
  len64 : @ir.ValueId,
  fill : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let raw = self.runtime_call(b, "运行库_字节串新建", [len64], @ir.TRawPtr, meta)
  let bytes = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one = self.int_const(b, ty_i64(), 1L)
  let header = b.add_block(b.fresh_label("字节串填充头"))
  let body = b.add_block(b.fresh_label("字节串填充体"))
  let done = b.add_block(b.fresh_label("字节串填充尾"))
  let idx_slot = b.add_slot(self.fresh("字节串填充"), ty_i64(), true, false)
  b.emit(instr_slot_write(idx_slot, zero))
  b.emit(instr_jump(header, []))
  b.set_block(header)
  let current = b.new_value(ty_i64())
  b.emit(instr_slot_read(current, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, current, len64))
  b.emit(instr_cond_jump(cond, body, [], done, []))
  b.set_block(body)
  let index = b.new_value(ty_i64())
  b.emit(instr_slot_read(index, idx_slot))
  let _ = self.runtime_call(
    b, "运行库_字节串设置字节", [bytes, index, fill], @ir.TUnit, meta,
  )
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, index, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(header, []))
  b.set_block(done)
  bytes
}

///|
/// 把布尔值转换为 0 或 1 的长整数字，用于任意值载荷与原始字。
fn LowerCtx::lower_bool_int64(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
) -> @ir.ValueId {
  let small = self.lower_bool_int(b, value)
  let wide = b.new_value(ty_i64())
  b.emit(instr_convert(@ir.IntZext, wide, small))
  wide
}

///|
/// 把布尔值转换为 0 或 1。
fn LowerCtx::lower_bool_int(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
) -> @ir.ValueId {
  let slot = b.add_slot("布尔整数", ty_i32(), true, false)
  let true_block = b.add_block(b.fresh_label("布尔真"))
  let false_block = b.add_block(b.fresh_label("布尔假"))
  let merge = b.add_block(b.fresh_label("布尔合"))
  b.emit(instr_cond_jump(value, true_block, [], false_block, []))
  b.set_block(true_block)
  let one = self.int_const(b, ty_i32(), 1L)
  b.emit(instr_slot_write(slot, one))
  b.emit(instr_jump(merge, []))
  b.set_block(false_block)
  let zero = self.int_const(b, ty_i32(), 0L)
  b.emit(instr_slot_write(slot, zero))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(ty_i32())
  b.emit(instr_slot_read(out, slot))
  out
}

fn LowerCtx::lower_choose_value(
  self : LowerCtx,
  b : FuncBuilder,
  condition : @ir.ValueId,
  left : @ir.ValueId,
  right : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let left_block = b.add_block(b.fresh_label("选择左"))
  let right_block = b.add_block(b.fresh_label("选择右"))
  let merge_block = b.add_block(b.fresh_label("选择合"))
  let slot = b.add_slot(self.fresh("选择值"), ty, true, false)
  b.emit(instr_cond_jump(condition, left_block, [], right_block, []))
  b.set_block(left_block)
  b.emit(instr_slot_write(slot, left))
  b.emit(instr_jump(merge_block, []))
  b.set_block(right_block)
  b.emit(instr_slot_write(slot, right))
  b.emit(instr_jump(merge_block, []))
  b.set_block(merge_block)
  let result = b.new_value(ty)
  b.emit(instr_slot_read(result, slot))
  let _ = meta
  result
}

fn scalar_conversion_target(name : String) -> Ty? {
  match name {
    "Int8" => Some(@ir.TInt(@ir.I8, @ir.Signed))
    "UInt8" | "Byte" => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
    "Int16" => Some(@ir.TInt(@ir.I16, @ir.Signed))
    "UInt16" => Some(@ir.TInt(@ir.I16, @ir.Unsigned))
    "Int32" | "Int" => Some(@ir.TInt(@ir.I32, @ir.Signed))
    "UInt32" | "UInt" => Some(@ir.TInt(@ir.I32, @ir.Unsigned))
    "Int64" => Some(@ir.TInt(@ir.I64, @ir.Signed))
    "UInt64" => Some(@ir.TInt(@ir.I64, @ir.Unsigned))
    "Float" => Some(@ir.TFloat(@ir.F32))
    "Double" => Some(@ir.TFloat(@ir.F64))
    "Char" => Some(@ir.TChar)
    "Bool" => Some(@ir.TBool)
    _ => None
  }
}
