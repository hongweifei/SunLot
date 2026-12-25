/// 降级运行时检查：显式边界判断、整数算术陷阱、退出码校验与运行错误诊断。
///
/// 运行错误属于程序缺陷，不进入可恢复错误通道：降级在检查失败路径上
/// 直接调用运行库诊断入口并停止当前路径；诊断携带源位置与调用栈。

///|
/// 诊断文件名取源文件基本名，避免构建目录路径进入产物导致不可重复构建。
fn diagnostic_file_name(path : String) -> String {
  let chars = path.to_array()
  let mut index = chars.length()
  let mut start = 0
  while index > 0 {
    index = index - 1
    let ch = chars[index]
    if ch == '/' || ch == '\\' {
      start = index + 1
      break
    }
  }
  if start >= chars.length() {
    return path
  }
  String::from_array(chars[start:].to_owned())
}

fn LowerCtx::emit_position(self : LowerCtx, b : FuncBuilder, meta : @sem.NodeMeta) -> Unit {
  let file = self.text_constant(b, diagnostic_file_name(meta.file))
  let line = self.int_const(b, ty_i32(), meta.span.start.line.to_int64())
  let col = self.int_const(b, ty_i32(), meta.span.start.column.to_int64())
  let _ = self.runtime_call(
    b, "运行库_设置位置", [file, line, col], @ir.TUnit, meta,
  )
}

fn LowerCtx::emit_runtime_error(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  exit_code : Int,
  code : String,
  message : String,
) -> Unit {
  self.emit_position(b, meta)
  let code_text = self.text_constant(b, code)
  let message_text = self.text_constant(b, message)
  let exit_value = self.int_const(b, ty_i32(), exit_code.to_int64())
  let _ = self.runtime_call(
    b, "运行库_运行错误于", [exit_value, code_text, message_text], @ir.TUnit, meta,
  )
  b.emit(instr_unreachable())
}

/// 以已求值的文本作为说明报告运行错误，并记录源位置。
fn LowerCtx::emit_runtime_error_text(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  exit_code : Int,
  code : String,
  message_text : @ir.ValueId,
) -> Unit {
  self.emit_position(b, meta)
  let code_text = self.text_constant(b, code)
  let exit_value = self.int_const(b, ty_i32(), exit_code.to_int64())
  let _ = self.runtime_call(
    b, "运行库_运行错误于",
    [exit_value, code_text, message_text],
    @ir.TUnit, meta,
  )
  b.emit(instr_unreachable())
}

/// 生成一次“条件成立即运行错误”的判断，返回条件不成立时的继续块。
fn LowerCtx::guard_runtime_error(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  condition : @ir.ValueId,
  exit_code : Int,
  code : String,
  message : String,
) -> @ir.BlockId {
  let ok = b.add_block(b.fresh_label("检查通过"))
  let fail = b.add_block(b.fresh_label("检查失败"))
  b.emit(instr_cond_jump(condition, fail, [], ok, []))
  b.set_block(fail)
  self.emit_runtime_error(b, meta, exit_code, code, message)
  b.set_block(ok)
  ok
}

/// 检查序号落在零到长度（不含）之间；越界时报告索引错误。
fn LowerCtx::checked_index(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  index : @ir.ValueId,
  index_ty : Ty,
  len : @ir.ValueId,
  len_ty : Ty,
  message : String,
) -> @ir.ValueId {
  let i = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
  let l = lower_coerce(self, b, len, len_ty, ty_i64(), meta)
  let zero = self.int_const(b, ty_i64(), 0L)
  let negative = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, negative, i, zero))
  ignore(self.guard_runtime_error(
    b, meta, negative, 2, "R3001", message,
  ))
  let too_large = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, too_large, i, l))
  ignore(self.guard_runtime_error(
    b, meta, too_large, 2, "R3001", message,
  ))
  i
}

/// 检查整数除法的除数与有符号最小值情形。
fn LowerCtx::guard_int_division(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  ty : Ty,
) -> Unit {
  let (width, signed) = match ty {
    @ir.TInt(width, sign) => (width, @ir.is_signed(sign))
    _ => (@ir.I32, true)
  }
  let zero = self.int_const(b, ty, 0L)
  let divide_by_zero = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, divide_by_zero, rhs, zero))
  ignore(self.guard_runtime_error(
    b, meta, divide_by_zero, 2, "R2001", "整数除数为零。",
  ))
  if signed {
    let minus_one = self.int_const(b, ty, -1L)
    let negative_one = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, negative_one, rhs, minus_one))
    let min_value : Int64 = match width {
      @ir.I8 => -128L
      @ir.I16 => -32768L
      @ir.I32 => -2147483648L
      @ir.I64 => 0x8000000000000000UL.reinterpret_as_int64()
    }
    let min_const = self.int_const(b, ty, min_value)
    let is_min = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, is_min, lhs, min_const))
    let both = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, both, negative_one, is_min))
    ignore(self.guard_runtime_error(
      b, meta, both, 2, "R2001", "有符号最小数除以负一。",
    ))
  }
}

/// 检查移位位数小于被移值位宽；无符号比较同时拒绝负数位数。
fn LowerCtx::guard_shift_amount(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  amount : @ir.ValueId,
  ty : Ty,
) -> Unit {
  let (width, bits) = match ty {
    @ir.TInt(width, _) => (width, @ir.int_width_bits(width))
    _ => (@ir.I32, 32)
  }
  let unsigned_ty = @ir.TInt(width, @ir.Unsigned)
  let normalized = lower_coerce(self, b, amount, ty, unsigned_ty, meta)
  let limit = self.int_const(
    b, unsigned_ty, bits.to_int64(),
  )
  let out_of_range = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, out_of_range, normalized, limit))
  ignore(self.guard_runtime_error(
    b, meta, out_of_range, 2, "R2001", "移位位数超出被移值位宽。",
  ))
}

/// 生成退出码校验：范围或平台可表达范围失败时报告 R2001 并以退出码 2 结束。
fn LowerCtx::guard_exit_code(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
  value : @ir.ValueId,
  value_ty : Ty,
) -> @ir.ValueId {
  let code = lower_coerce(self, b, value, value_ty, ty_i32(), meta)
  let zero = self.int_const(b, ty_i32(), 0L)
  let negative = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, negative, code, zero))
  ignore(self.guard_runtime_error(
    b, meta, negative, 2, "R2001", "退出码必须在零到255之间。",
  ))
  let upper = self.int_const(b, ty_i32(), 255L)
  let too_large = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, too_large, code, upper))
  ignore(self.guard_runtime_error(
    b, meta, too_large, 2, "R2001", "退出码必须在零到255之间。",
  ))
  let limit = self.int_const(b, ty_i32(), self.exit_code_limit.to_int64())
  let over_platform = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, over_platform, code, limit))
  ignore(self.guard_runtime_error(
    b, meta, over_platform, 2, "R2001", "退出码超出当前平台可表达范围。",
  ))
  code
}

/// 生成调用栈进入与离开，用于运行错误诊断中的函数上下文。
fn LowerCtx::should_instrument_frame(self : LowerCtx) -> Bool {
  self.instrument_frames && self.current_function_name != "程序入口" &&
  self.runtime_names.get("运行库_调用栈进入") is Some(_)
}

fn LowerCtx::emit_frame_enter(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
) -> Unit {
  if !self.should_instrument_frame() {
    return
  }
  self.emit_position(b, meta)
  let name = self.text_constant(b, self.current_function_name)
  let _ = self.runtime_call(b, "运行库_调用栈进入", [name], @ir.TUnit, meta)
}

fn LowerCtx::emit_frame_leave(self : LowerCtx, b : FuncBuilder, meta : @sem.NodeMeta) -> Unit {
  if !self.should_instrument_frame() {
    return
  }
  let _ = self.runtime_call(b, "运行库_调用栈离开", [], @ir.TUnit, meta)
}
