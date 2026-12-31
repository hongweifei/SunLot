///|
/// 降级内建方法：内建容器/文本接收者方法与限定标量静态方法调用。

///|
/// 取文本或文本视图的底层文本（视图物化为文本）。
fn LowerCtx::lower_text_source(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match value_ty {
    @ir.TStringView =>
      lower_coerce(self, b, value, @ir.TStringView, @ir.TText, meta)
    _ => value
  }
}

///|
/// 构造文本视图的切片结果。
fn LowerCtx::lower_text_view_slice(
  self : LowerCtx,
  b : FuncBuilder,
  source : @ir.ValueId,
  start : @ir.ValueId,
  end : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let raw = self.runtime_call(
    b, "运行库_文本视图构造", [source, start, end], @ir.TRawPtr, meta,
  )
  lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TStringView, meta)
}

///|
/// 实现文本/文本视图的前后缀剥离，返回 StringView?。
fn LowerCtx::lower_text_strip(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  is_prefix : Bool,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let source = self.lower_text_source(b, receiver, receiver_ty, meta)
  let option_ty = @ir.TOption(@ir.TStringView)
  if call.args.length() < 1 {
    self.report(meta, "剥离前后缀需要一个实参。")
    return (lower_default_value(self, b, option_ty, meta), option_ty)
  }
  let (arg_raw, arg_ty) = self.lower_expr(b, env, call.args[0], None)
  let arg_text = self.lower_text_source(b, arg_raw, arg_ty, meta)
  let src_len = self.runtime_call(b, "运行库_文本长度", [source], ty_i32(), meta)
  let matched : @ir.ValueId = if is_prefix {
    let plen = self.runtime_call(
      b, "运行库_文本前缀长度", [source, arg_text], ty_i32(), meta,
    )
    let zero = self.int_const(b, ty_i32(), 0L)
    let cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, cond, plen, zero))
    cond
  } else {
    self.runtime_call(b, "运行库_尾段匹配", [source, arg_text], @ir.TBool, meta)
  }
  let slot = b.add_slot(self.fresh("剥离结果"), option_ty, true, false)
  let yes_block = b.add_block(b.fresh_label("剥离有"))
  let no_block = b.add_block(b.fresh_label("剥离无"))
  let merge = b.add_block(b.fresh_label("剥离合"))
  b.emit(instr_cond_jump(matched, yes_block, [], no_block, []))
  b.set_block(yes_block)
  let (start32, end32) = if is_prefix {
    let plen = self.runtime_call(b, "运行库_文本前缀长度", [source, arg_text], ty_i32(), meta)
    (plen, src_len)
  } else {
    let arg_len = self.runtime_call(b, "运行库_文本长度", [arg_text], ty_i32(), meta)
    let diff = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntSub, diff, src_len, arg_len))
    let zero = self.int_const(b, ty_i32(), 0L)
    (zero, diff)
  }
  let start = lower_coerce(self, b, start32, ty_i32(), ty_i64(), meta)
  let end = lower_coerce(self, b, end32, ty_i32(), ty_i64(), meta)
  let view = self.lower_text_view_slice(b, source, start, end, meta)
  let some = self.lower_option_some(b, view, option_ty, meta)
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
/// 把文本方法的旧版兼容名归一为规范名。
fn normalize_text_method_name(name : String) -> String {
  match name {
    "starts_with" => "has_prefix"
    "ends_with" => "has_suffix"
    _ => name
  }
}

///|
/// 计算六十四位无符号整数乘积的高低六十四位，返回（低位, 高位）。
/// 采用 32 位半字拆分，避免依赖宿主 128 位整数；所有中间值均在 UInt64 内回绕语义下成立。
fn LowerCtx::lower_uint64_mul_wide_parts(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
) -> (@ir.ValueId, @ir.ValueId) {
  let ty = ty_u64()
  let mask = self.int_const(b, ty, 4294967295L)
  let shift32 = self.int_const(b, ty, 32L)
  let a_lo = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAnd, a_lo, left, mask))
  let a_hi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntShr, a_hi, left, shift32))
  let b_lo = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAnd, b_lo, right, mask))
  let b_hi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntShr, b_hi, right, shift32))
  let x = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntMul, x, a_lo, b_lo))
  let x_hi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntShr, x_hi, x, shift32))
  let ahi_blo = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntMul, ahi_blo, a_hi, b_lo))
  let y = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAdd, y, ahi_blo, x_hi))
  let y_lo = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAnd, y_lo, y, mask))
  let alo_bhi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntMul, alo_bhi, a_lo, b_hi))
  let z = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAdd, z, alo_bhi, y_lo))
  let y_hi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntShr, y_hi, y, shift32))
  let z_hi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntShr, z_hi, z, shift32))
  let ahi_bhi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntMul, ahi_bhi, a_hi, b_hi))
  let hi_part = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAdd, hi_part, ahi_bhi, y_hi))
  let hi = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntAdd, hi, hi_part, z_hi))
  let lo = b.new_value(ty)
  b.emit(instr_int_bin(@ir.IntMul, lo, left, right))
  (lo, hi)
}

///|
/// 读取位置实参（不存在时回退到最后一个实参，便于安全报错）。
fn LowerCtx::find_labeled_arg(
  self : LowerCtx,
  call : @sem.CallExpr,
  index : Int,
) -> @sem.Expr {
  let _ = self
  if index >= 0 && index < call.args.length() {
    call.args[index]
  } else if call.args.length() > 0 {
    call.args[call.args.length() - 1]
  } else {
    { kind: @sem.ExprKind::Literal(@sem.Literal::Unit), meta: call.meta }
  }
}

///|
/// 读取标签实参，缺失时返回空。
fn LowerCtx::find_named_arg(
  self : LowerCtx,
  call : @sem.CallExpr,
  label_name : String,
) -> @sem.Expr? {
  let _ = self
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
  None
}

///|
/// 浮点取负保持宽度。
fn LowerCtx::lower_float_neg_float(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : Ty,
) -> @ir.ValueId {
  let _ = self
  let out = b.new_value(ty)
  b.emit(instr_float_neg(out, value))
  out
}

///|
/// 按浮点宽度统一处理浮点接收者方法：绝对值、取负、取整与数值判定。
fn LowerCtx::lower_float_receiver_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  let is_f32 = rv_ty is @ir.TFloat(@ir.F32)
  let wide = if is_f32 {
    let v = b.new_value(ty_f64())
    b.emit(instr_convert(@ir.FloatCast, v, receiver))
    v
  } else {
    receiver
  }
  match name {
    "abs" => {
      if is_f32 {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, receiver))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let out = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.Bitcast, out, masked))
        return Some((out, @ir.TFloat(@ir.F32)))
      } else {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, receiver))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let out = b.new_value(@ir.TFloat(@ir.F64))
        b.emit(instr_convert(@ir.Bitcast, out, masked))
        return Some((out, @ir.TFloat(@ir.F64)))
      }
    }
    "neg" => {
      let out = b.new_value(rv_ty)
      b.emit(instr_float_neg(out, receiver))
      return Some((out, rv_ty))
    }
    "signum" => {
      // 符号函数：正数 1、负数 -1，其余保持原值（含 ±0 与 NaN）。
      let zero = self.float_const(b, rv_ty, 0.0, meta)
      let less = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, less, receiver, zero))
      let greater = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreater, greater, receiver, zero))
      let neg_one = self.float_const(b, rv_ty, -1.0, meta)
      let pos_one = self.float_const(b, rv_ty, 1.0, meta)
      let after_pos = self.lower_choose_value(b, greater, pos_one, receiver, rv_ty, meta)
      let out = self.lower_choose_value(b, less, neg_one, after_pos, rv_ty, meta)
      return Some((out, rv_ty))
    }
    "is_pos_inf" => {
      let out = self.lower_float_is_sign_inf(b, receiver, is_f32, false)
      return Some((out, @ir.TBool))
    }
    "is_neg_inf" => {
      let out = self.lower_float_is_sign_inf(b, receiver, is_f32, true)
      return Some((out, @ir.TBool))
    }
    "add" | "sub" | "mul" | "div" | "mod" => {
      // 运算方法统一在双精度上执行并按接收者宽度转换，保证 F32 语义。
      let rhs_expr = self.find_labeled_arg(call, 0)
      let rhs_raw_ty = self.lower_expr(b, env, rhs_expr, Some(rv_ty))
      let rhs = lower_coerce(self, b, rhs_raw_ty.0, rhs_raw_ty.1, rv_ty, meta)
      let wide_l = self.widen_float_value(b, receiver, rv_ty)
      let wide_r = self.widen_float_value(b, rhs, rv_ty)
      if name == "mod" {
        let out = self.runtime_call(b, "运行库_数值取余", [wide_l, wide_r], ty_f64(), meta)
        return Some((self.lower_float_narrow(b, out, rv_ty), rv_ty))
      }
      let op = match name {
        "add" => @ir.FloatAdd
        "sub" => @ir.FloatSub
        "mul" => @ir.FloatMul
        _ => @ir.FloatDiv
      }
      let wide_out = b.new_value(ty_f64())
      b.emit(instr_float_bin(op, wide_out, wide_l, wide_r))
      return Some((self.lower_float_narrow(b, wide_out, rv_ty), rv_ty))
    }
    "clamp" => {
      let min_arg = match self.find_named_arg(call, "min") {
        Some(found) => found
        None => self.find_labeled_arg(call, 0)
      }
      let max_arg = match self.find_named_arg(call, "max") {
        Some(found) => found
        None => self.find_labeled_arg(call, 1)
      }
      let (low_raw, low_ty) = self.lower_expr(b, env, min_arg, Some(rv_ty))
      let (high_raw, high_ty) = self.lower_expr(b, env, max_arg, Some(rv_ty))
      let low = lower_coerce(self, b, low_raw, low_ty, rv_ty, meta)
      let high = lower_coerce(self, b, high_raw, high_ty, rv_ty, meta)
      let bad_order = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(
        @ir.PGreater, bad_order, self.widen_float_value(b, low, rv_ty),
        self.widen_float_value(b, high, rv_ty),
      ))
      ignore(self.guard_runtime_error(
        b, meta, bad_order, 2, "R3001", "clamp 要求 min <= max",
      ))
      let above_low = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, above_low, wide, self.widen_float_value(b, low, rv_ty)))
      let after_low = self.lower_choose_value(b, above_low, low, receiver, rv_ty, meta)
      let above_high = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreater, above_high, wide, self.widen_float_value(b, high, rv_ty)))
      let out = self.lower_choose_value(b, above_high, high, after_low, rv_ty, meta)
      return Some((out, rv_ty))
    }
    "lerp" => {
      let target_arg = match self.find_named_arg(call, "target") {
        Some(found) => found
        None => self.find_labeled_arg(call, 0)
      }
      let t_arg = match self.find_named_arg(call, "t") {
        Some(found) => found
        None => self.find_labeled_arg(call, 1)
      }
      let (target_raw, target_ty) = self.lower_expr(b, env, target_arg, Some(rv_ty))
      let (t_raw, t_ty) = self.lower_expr(b, env, t_arg, Some(rv_ty))
      let target = lower_coerce(self, b, target_raw, target_ty, rv_ty, meta)
      let t = lower_coerce(self, b, t_raw, t_ty, rv_ty, meta)
      let delta = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatSub, delta, self.widen_float_value(b, target, rv_ty), wide))
      let scaled = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatMul, scaled, delta, self.widen_float_value(b, t, rv_ty)))
      let out = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatAdd, out, wide, scaled))
      return Some((self.lower_float_narrow(b, out, rv_ty), rv_ty))
    }
    "is_close" => {
      let other_arg = match self.find_named_arg(call, "other") {
        Some(found) => found
        None => self.find_labeled_arg(call, 0)
      }
      let (other_raw, other_ty) = self.lower_expr(b, env, other_arg, Some(rv_ty))
      let other = lower_coerce(self, b, other_raw, other_ty, rv_ty, meta)
      let rel_default = self.float_const(b, rv_ty, 1.0e-9, meta)
      let abs_default = self.float_const(b, rv_ty, 0.0, meta)
      let rel = match self.find_named_arg(call, "relative_tolerance") {
        Some(arg) => {
          let (raw, raw_ty) = self.lower_expr(b, env, arg, Some(rv_ty))
          lower_coerce(self, b, raw, raw_ty, rv_ty, meta)
        }
        None => rel_default
      }
      let abs_tol = match self.find_named_arg(call, "absolute_tolerance") {
        Some(arg) => {
          let (raw, raw_ty) = self.lower_expr(b, env, arg, Some(rv_ty))
          lower_coerce(self, b, raw, raw_ty, rv_ty, meta)
        }
        None => abs_default
      }
      let zero = self.float_const(b, ty_f64(), 0.0, meta)
      let wide_rel = self.widen_float_value(b, rel, rv_ty)
      let wide_abs = self.widen_float_value(b, abs_tol, rv_ty)
      let neg_rel = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, neg_rel, wide_rel, zero))
      let neg_abs = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, neg_abs, wide_abs, zero))
      let bad_tol = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, bad_tol, neg_rel, neg_abs))
      ignore(self.guard_runtime_error(
        b, meta, bad_tol, 2, "R3001", "Tolerances must be non-negative",
      ))
      let equal = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PEqual, equal, receiver, other))
      let wide_other = self.widen_float_value(b, other, rv_ty)
      let diff = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatSub, diff, wide_other, wide))
      let abs_diff = self.lower_float_abs(b, diff, ty_f64())
      let scaled_other = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatMul, scaled_other, wide_rel, wide_other))
      let bound_other = self.lower_float_abs(b, scaled_other, ty_f64())
      let scaled_self = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatMul, scaled_self, wide_rel, wide))
      let bound_self = self.lower_float_abs(b, scaled_self, ty_f64())
      let tol_other = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLessEqual, tol_other, abs_diff, bound_other))
      let tol_self = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLessEqual, tol_self, abs_diff, bound_self))
      let tol_abs = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLessEqual, tol_abs, abs_diff, wide_abs))
      let rel_hit = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, rel_hit, tol_other, tol_self))
      let any_hit = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, any_hit, rel_hit, tol_abs))
      // 非相等时任一操作数为无穷立即判不接近。
      let self_inf = self.lower_float_is_inf_any(b, receiver, is_f32)
      let other_inf = self.lower_float_is_inf_any(b, other, is_f32)
      let any_inf = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, any_inf, self_inf, other_inf))
      let finite = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(finite, any_inf))
      let finite_hit = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, finite_hit, any_hit, finite))
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, out, equal, finite_hit))
      return Some((out, @ir.TBool))
    }
    "total_compare" => {
      let other_arg = match self.find_named_arg(call, "other") {
        Some(found) => found
        None => self.find_labeled_arg(call, 0)
      }
      let (other_raw, other_ty) = self.lower_expr(b, env, other_arg, Some(rv_ty))
      let other = lower_coerce(self, b, other_raw, other_ty, rv_ty, meta)
      let gt = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreater, gt, receiver, other))
      let lt = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, lt, receiver, other))
      let other_nan = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PNotEqual, other_nan, other, other))
      let self_nan = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PNotEqual, self_nan, receiver, receiver))
      let gt_i = self.lower_bool_int(b, gt)
      let lt_i = self.lower_bool_int(b, lt)
      let diff_i = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntSub, diff_i, gt_i, lt_i))
      let on_i = self.lower_bool_int(b, other_nan)
      let sn_i = self.lower_bool_int(b, self_nan)
      let nan_diff = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntSub, nan_diff, on_i, sn_i))
      let out = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntAdd, out, diff_i, nan_diff))
      return Some((out, ty_i32()))
    }
    "round" => {
      // 兼容 core 语义：|x| 足够大、零与 NaN 直接返回；
      // 正半轴 <0.5 得 0，负半轴 >=-0.5 得 -0；其余 floor(x + 0.5)。
      let zero = self.float_const(b, rv_ty, 0.0, meta)
      let half = self.float_const(b, rv_ty, 0.5, meta)
      let neg_half = self.float_const(b, rv_ty, -0.5, meta)
      let is_zero = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PEqual, is_zero, receiver, zero))
      let is_nan = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PNotEqual, is_nan, receiver, receiver))
      let abs_val = self.lower_float_abs(b, receiver, rv_ty)
      let limit_val = if is_f32 { 8388608.0 } else { 4503599627370496.0 }
      let limit = self.float_const(b, rv_ty, limit_val, meta)
      let large = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreaterEqual, large, abs_val, limit))
      let keep_hit = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, keep_hit, is_zero, is_nan))
      let keep = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, keep, keep_hit, large))
      let is_pos = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreater, is_pos, receiver, zero))
      let lt_half = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, lt_half, receiver, half))
      let ge_neg_half = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreaterEqual, ge_neg_half, receiver, neg_half))
      let shifted_wide = self.widen_float_value(b, receiver, rv_ty)
      let half_wide = self.float_const(b, ty_f64(), 0.5, meta)
      let shifted = b.new_value(ty_f64())
      b.emit(instr_float_bin(@ir.FloatAdd, shifted, shifted_wide, half_wide))
      let floored = self.runtime_call(b, "运行库_数值向下取整", [shifted], ty_f64(), meta)
      let rounded = self.lower_float_narrow(b, floored, rv_ty)
      let neg_zero = self.lower_float_neg_float(b, zero, rv_ty)
      // 负数在 [-0.5, 0) 返回 -0，正数在 (0, 0.5) 返回 0。
      let small_pos = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, small_pos, is_pos, lt_half))
      let small_neg = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreaterEqual, small_neg, receiver, neg_half))
      let neg_not_pos = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(neg_not_pos, is_pos))
      let small_neg_hit = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, small_neg_hit, small_neg, neg_not_pos))
      let small_value = self.lower_choose_value(b, neg_not_pos, zero, neg_zero, rv_ty, meta)
      let small_hit = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, small_hit, small_pos, small_neg_hit))
      let rounded_or_small = self.lower_choose_value(b, small_hit, small_value, rounded, rv_ty, meta)
      let out = self.lower_choose_value(b, keep, receiver, rounded_or_small, rv_ty, meta)
      return Some((out, rv_ty))
    }
    "sqrt" => {
      let root = self.runtime_call(b, "运行库_数值平方根", [wide], ty_f64(), meta)
      return Some((self.lower_float_narrow(b, root, rv_ty), rv_ty))
    }
    "floor" => {
      let rounded = self.runtime_call(b, "运行库_数值向下取整", [wide], ty_f64(), meta)
      return Some((self.lower_float_narrow(b, rounded, rv_ty), rv_ty))
    }
    "ceil" => {
      let rounded = self.runtime_call(b, "运行库_数值向上取整", [wide], ty_f64(), meta)
      return Some((self.lower_float_narrow(b, rounded, rv_ty), rv_ty))
    }
    "trunc" => {
      let rounded = self.runtime_call(b, "运行库_数值截断", [wide], ty_f64(), meta)
      return Some((self.lower_float_narrow(b, rounded, rv_ty), rv_ty))
    }
    "is_nan" => {
      let out = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PNotEqual, out, receiver, receiver))
      return Some((out, @ir.TBool))
    }
    "is_inf" | "is_infinite" => {
      let out = self.lower_float_is_inf_any(b, receiver, is_f32)
      return Some((out, @ir.TBool))
    }
    "is_finite" => {
      let bits = if is_f32 {
        let raw = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, raw, receiver))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntAnd, masked, raw, mask))
        masked
      } else {
        let raw = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, raw, receiver))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAnd, masked, raw, mask))
        masked
      }
      let inf = if is_f32 {
        self.int_const(b, ty_i32(), 2139095040L)
      } else {
        self.int_const(b, ty_i64(), 9218868437227405312L)
      }
      let out = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, out, bits, inf))
      return Some((out, @ir.TBool))
    }
    _ => {
      let _ = (env, call)
      ()
    }
  }
  None
}

///|
/// 构造浮点常量并转换到指定浮点宽度。
fn LowerCtx::float_const(
  self : LowerCtx,
  b : FuncBuilder,
  ty : Ty,
  value : Double,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let _ = meta
  match ty {
    @ir.TFloat(@ir.F32) => {
      let wide = b.new_value(ty_f64())
      b.emit(instr_const_float(wide, value))
      let narrow = b.new_value(@ir.TFloat(@ir.F32))
      b.emit(instr_convert(@ir.FloatCast, narrow, wide))
      narrow
    }
    _ => {
      let out = b.new_value(ty)
      b.emit(instr_const_float(out, value))
      out
    }
  }
}

///|
/// 将目标浮点值拓宽为双精度。
fn LowerCtx::widen_float_value(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : Ty,
) -> @ir.ValueId {
  match ty {
    @ir.TFloat(@ir.F32) => {
      let wide = b.new_value(ty_f64())
      b.emit(instr_convert(@ir.FloatCast, wide, value))
      wide
    }
    _ => value
  }
}

///|
/// 浮点绝对值保持原宽度。
fn LowerCtx::lower_float_abs(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : Ty,
) -> @ir.ValueId {
  match ty {
    @ir.TFloat(@ir.F32) => {
      let bits = b.new_value(ty_i32())
      b.emit(instr_convert(@ir.Bitcast, bits, value))
      let mask = self.int_const(b, ty_i32(), 2147483647L)
      let masked = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
      let out = b.new_value(ty)
      b.emit(instr_convert(@ir.Bitcast, out, masked))
      out
    }
    _ => {
      let bits = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.Bitcast, bits, value))
      let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
      let masked = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
      let out = b.new_value(ty)
      b.emit(instr_convert(@ir.Bitcast, out, masked))
      out
    }
  }
}

///|
/// 判断正/负无穷。
fn LowerCtx::lower_float_is_sign_inf(
  self : LowerCtx,
  b : FuncBuilder,
  receiver : @ir.ValueId,
  is_f32 : Bool,
  negative : Bool,
) -> @ir.ValueId {
  if is_f32 {
    let raw = b.new_value(ty_i32())
    b.emit(instr_convert(@ir.Bitcast, raw, receiver))
    let mask = self.int_const(b, ty_i32(), 2147483647L)
    let magnitude = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntAnd, magnitude, raw, mask))
    let inf = self.int_const(b, ty_i32(), 2139095040L)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, out, magnitude, inf))
    let sign = self.int_const(b, ty_i32(), if negative { -2147483648L } else { 0L })
    let signed = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntAnd, signed, raw, sign))
    let expected = self.int_const(b, ty_i32(), if negative { -2147483648L } else { 0L })
    let sign_ok = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, sign_ok, signed, expected))
    let result = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, result, out, sign_ok))
    result
  } else {
    let raw = b.new_value(ty_i64())
    b.emit(instr_convert(@ir.Bitcast, raw, receiver))
    let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
    let magnitude = b.new_value(ty_i64())
    b.emit(instr_int_bin(@ir.IntAnd, magnitude, raw, mask))
    let inf = self.int_const(b, ty_i64(), 9218868437227405312L)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, out, magnitude, inf))
    let sign = self.int_const(b, ty_i64(), -9223372036854775808L)
    let signed = b.new_value(ty_i64())
    b.emit(instr_int_bin(@ir.IntAnd, signed, raw, sign))
    let expected = self.int_const(b, ty_i64(), if negative { -9223372036854775808L } else { 0L })
    let sign_ok = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, sign_ok, signed, expected))
    let result = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, result, out, sign_ok))
    result
  }
}

///|
/// 判断浮点值是否为任意符号的无穷。
fn LowerCtx::lower_float_is_inf_any(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  is_f32 : Bool,
) -> @ir.ValueId {
  if is_f32 {
    let raw = b.new_value(ty_i32())
    b.emit(instr_convert(@ir.Bitcast, raw, value))
    let mask = self.int_const(b, ty_i32(), 2147483647L)
    let magnitude = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntAnd, magnitude, raw, mask))
    let inf = self.int_const(b, ty_i32(), 2139095040L)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, out, magnitude, inf))
    out
  } else {
    let raw = b.new_value(ty_i64())
    b.emit(instr_convert(@ir.Bitcast, raw, value))
    let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
    let magnitude = b.new_value(ty_i64())
    b.emit(instr_int_bin(@ir.IntAnd, magnitude, raw, mask))
    let inf = self.int_const(b, ty_i64(), 9218868437227405312L)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, out, magnitude, inf))
    out
  }
}

///|
/// 将双精度结果转换回原浮点宽度。
fn LowerCtx::lower_float_narrow(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  target_ty : Ty,
) -> @ir.ValueId {
  match target_ty {
    @ir.TFloat(@ir.F32) => {
      let out = b.new_value(@ir.TFloat(@ir.F32))
      b.emit(instr_convert(@ir.FloatCast, out, value))
      out
    }
    _ => value
  }
}

///|
/// 生成布尔值的标准文本：MoonBit Show/Debug 使用 true/false 字面量。
fn LowerCtx::lower_bool_show_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let yes_idx = self.module.add_constant(@ir.CText("true"))
  let no_idx = self.module.add_constant(@ir.CText("false"))
  let yes = b.new_value(@ir.TText)
  let no = b.new_value(@ir.TText)
  b.emit(instr_const_text(yes, yes_idx))
  b.emit(instr_const_text(no, no_idx))
  self.lower_choose_value(b, value, yes, no, @ir.TText, meta)
}

///|
/// 处理内建容器、文本与标量接收者方法。
///|
/// 读取可选的整数标签实参；缺省时返回给定默认值。
fn LowerCtx::lower_optional_bound(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  label : String,
  fallback : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  // 标签参数不做位置回退：位置 0 往往是集合本身，误当偏移会被强转成整数。
  match call_optional_arg(call, label, call.args.length()) {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i32(), meta)
    }
    None => self.int_const(b, ty_i32(), fallback.to_int64())
  }
}

fn LowerCtx::lower_builtin_receiver_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let rv_ty = b.value_ty(receiver)
  if rv_ty is @ir.TBool && name == "to_string" && call.args.length() == 0 {
    return Some((self.lower_bool_show_text(b, receiver, meta), @ir.TText))
  }
  // 文本旧版兼容名归一：`#alias` 声明在接口摘要中保留原名，
  // 降级统一按规范方法处理，避免出现第二套实现。
  let name = normalize_text_method_name(name)
  match rv_ty {
    @ir.TText | @ir.TStringView => match self.lower_text_extension_method(
      b, env, receiver, rv_ty, name, call, meta, expected,
    ) {
      Some(found) => return Some(found)
      None => ()
    }
    _ => ()
  }
  // 结构体迭代器（`Iter[T]`）取出 `f` 槽闭包，按闭包形态走后面的迭代器方法分派。
  let (receiver, rv_ty) = match rv_ty {
    @ir.TStruct(id) => match self.iter_struct_elems.get(id) {
      Some(elem) => {
        let closure_ty = @ir.TFunc([], @ir.TOption(elem), [])
        let closure = b.new_value(closure_ty)
        b.emit(instr_struct_get(closure, receiver, 0))
        (closure, closure_ty)
      }
      None => (receiver, rv_ty)
    }
    _ => (receiver, rv_ty)
  }
  match rv_ty {
    @ir.TFunc([], @ir.TOption(_), _) => {
      if name == "next" {
        return Some(self.lower_iter_next(b, receiver, rv_ty, meta))
      }
      if name == "contains" {
        return Some(self.lower_iter_contains(b, env, receiver, rv_ty, call, meta))
      }
      if name == "map" {
        return Some(self.lower_iter_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "filter" {
        return Some(self.lower_iter_filter(
          b, env, receiver, rv_ty, call, meta, expected, false,
        ))
      }
      if name == "filter_map" {
        return Some(self.lower_iter_filter(
          b, env, receiver, rv_ty, call, meta, expected, true,
        ))
      }
      if name == "to_array" || name == "collect" {
        match self.lower_iter_collect(b, receiver, rv_ty, meta, expected) {
          Some(found) => return Some(found)
          None => ()
        }
      }
    }
    @ir.TText | @ir.TStringView => {
      if (name == "get" || name == "get_char" || name == "at") &&
        call.args.length() >= 1 {
        if name == "get_char" {
          return Some(self.lower_text_char_option(
            b, env, receiver, rv_ty, call, meta,
          ))
        }
        return Some(self.lower_text_code_unit_option(
          b, env, receiver, rv_ty, call, meta,
        ))
      }
      if name == "code_unit_at" && call.args.length() >= 1 {
        // 取码元返回裸值（越界仍由运行库按未定义行为读取），语义类型为十六位无符号整数。
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let runtime_name = if rv_ty is @ir.TStringView {
          "运行库_文本视图取码元"
        } else {
          "运行库_文本取码元"
        }
        let raw = self.runtime_call(b, runtime_name, [receiver, index32], ty_i32(), meta)
        let unit_ty = @ir.TInt(@ir.I16, @ir.Unsigned)
        let unit = lower_coerce(self, b, raw, ty_i32(), unit_ty, meta)
        return Some((unit, unit_ty))
      }
      if name == "is_empty" {
        let len = if rv_ty is @ir.TStringView {
          self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
        } else {
          self.runtime_call(b, "运行库_文本长度", [receiver], ty_i32(), meta)
        }
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if name == "length" || name == "长度" {
        let len = if rv_ty is @ir.TStringView {
          self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
        } else {
          let l = b.new_value(ty_i32())
          b.emit(instr_text_len(l, receiver))
          l
        }
        return Some((len, ty_i32()))
      }
      if name == "iter" || name == "chars" {
        return Some(self.lower_text_iter(b, receiver, rv_ty, meta))
      }
      if name == "contains_any" {
        return Some(self.lower_text_contains_any(
          b, env, receiver, rv_ty, call, meta,
        ))
      }
      if name == "contains" {
        return Some(self.lower_text_contains_arg(
          b, env, receiver, rv_ty, call, meta,
        ))
      }
      if name == "exact_view" {
        return Some(self.lower_text_exact_view(
          b, env, receiver, rv_ty, call, meta, true,
        ))
      }
      if name == "unsafe_view" {
        return Some(self.lower_text_exact_view(
          b, env, receiver, rv_ty, call, meta, false,
        ))
      }
      if name == "unsafe_substring" {
        return Some(self.lower_text_unsafe_substring(
          b, env, receiver, rv_ty, call, meta,
        ))
      }
      if rv_ty is @ir.TStringView {
        if name == "data" || name == "str" {
          let out = self.lower_text_owner(b, receiver, rv_ty, meta)
          return Some((out, @ir.TText))
        }
        if name == "start_offset" {
          let word = self.lower_text_view_base(b, receiver, meta)
          let out = lower_coerce(self, b, word, ty_i64(), ty_i32(), meta)
          return Some((out, ty_i32()))
        }
      }
    }
    @ir.TArray(elem_ty) => {
      if name == "contains" {
        return Some(self.lower_sequence_contains(b, env, receiver, rv_ty, call, meta, expected).unwrap())
      }
      if name == "iter" {
        return Some(self.make_indexed_iterator_closure(b, receiver, rv_ty, elem_ty, meta))
      }
      if name == "pop" && call.args.length() == 0 {
        // `Array::pop` 的结果是可选：空表为无值，非空表取末尾元素。
        // 运行库在空表上直接返回零，因此先按长度判定再取值。
        let option_ty = @ir.TOption(elem_ty)
        let len32 = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let non_empty = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, non_empty, len32, zero))
        let slot = b.add_slot(self.fresh("弹出结果"), option_ty, true, false)
        let some_block = b.add_block(b.fresh_label("弹出有"))
        let none_block = b.add_block(b.fresh_label("弹出无"))
        let merge = b.add_block(b.fresh_label("弹出合"))
        b.emit(instr_cond_jump(non_empty, some_block, [], none_block, []))
        b.set_block(some_block)
        let raw = self.runtime_call(b, "运行库_数组弹出", [receiver], ty_i64(), meta)
        let value = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        let some = self.lower_option_some(b, value, option_ty, meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(none_block)
        let none = self.lower_option_none(b, option_ty, meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let result = b.new_value(option_ty)
        b.emit(instr_slot_read(result, slot))
        return Some((result, option_ty))
      }
      if name == "clamped_view" {
        // 整表视图；`start~`/`end~` 给定时按区间取，越界由运行库钳制。
        let len = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let start32 = match call_optional_arg(call, "start", 0) {
          Some(expr) => {
            let (v, t) = self.lower_expr(b, env, expr, Some(ty_i32()))
            lower_coerce(self, b, v, t, ty_i32(), meta)
          }
          None => self.int_const(b, ty_i32(), 0L)
        }
        let end32 = match call_optional_arg(call, "end", 0) {
          Some(expr) => {
            let (v, t) = self.lower_expr(b, env, expr, Some(ty_i32()))
            lower_coerce(self, b, v, t, ty_i32(), meta)
          }
          None => len
        }
        let start64 = lower_coerce(self, b, start32, ty_i32(), ty_i64(), meta)
        let end64 = lower_coerce(self, b, end32, ty_i32(), ty_i64(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组视图构造", [receiver, start64, end64], @ir.TRawPtr, meta,
        )
        let view_ty = @ir.TArrayView(elem_ty, @ir.ViewMutable)
        let view = lower_coerce(self, b, raw, @ir.TRawPtr, view_ty, meta)
        let _ = len
        return Some((view, view_ty))
      }
      if name == "rev" && call.args.length() == 0 {
        // 反转表：先按原长度新建一张表，再按下标倒序逐个复制元素。
        let len32 = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
        let created = self.runtime_call(b, "运行库_数组新建", [len64], @ir.TRawPtr, meta)
        let out = lower_coerce(self, b, created, @ir.TRawPtr, rv_ty, meta)
        let i_slot = b.add_slot(self.fresh("反转索引"), ty_i64(), true, false)
        let zero = self.int_const(b, ty_i64(), 0L)
        b.emit(instr_slot_write(i_slot, zero))
        let cond_block = b.add_block(b.fresh_label("反转条件"))
        let body_block = b.add_block(b.fresh_label("反转体"))
        let exit_block = b.add_block(b.fresh_label("反转出"))
        b.emit(instr_jump(cond_block, []))
        b.set_block(cond_block)
        let idx = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx, i_slot))
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
        b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
        b.set_block(body_block)
        let one = self.int_const(b, ty_i64(), 1L)
        let last_idx = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntSub, last_idx, len64, one))
        let src_idx = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntSub, src_idx, last_idx, idx))
        let element = b.new_value(elem_ty)
        b.emit(instr_array_get(element, receiver, src_idx))
        b.emit(instr_array_set(out, idx, element))
        let next = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
        b.emit(instr_slot_write(i_slot, next))
        b.emit(instr_jump(cond_block, []))
        b.set_block(exit_block)
        return Some((out, rv_ty))
      }
      if name == "last" && call.args.length() == 0 {
        // 取末元素：空表为无值，非空表取最后一个元素。
        let option_ty = @ir.TOption(elem_ty)
        let len32 = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let zero32 = self.int_const(b, ty_i32(), 0L)
        let non_empty = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, non_empty, len32, zero32))
        let slot = b.add_slot(self.fresh("末元素结果"), option_ty, true, false)
        let some_block = b.add_block(b.fresh_label("末元素有"))
        let none_block = b.add_block(b.fresh_label("末元素无"))
        let merge = b.add_block(b.fresh_label("末元素合"))
        b.emit(instr_cond_jump(non_empty, some_block, [], none_block, []))
        b.set_block(some_block)
        let one32 = self.int_const(b, ty_i32(), 1L)
        let last32 = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntSub, last32, len32, one32))
        let idx64 = lower_coerce(self, b, last32, ty_i32(), ty_i64(), meta)
        let raw = b.new_value(elem_ty)
        b.emit(instr_array_get(raw, receiver, idx64))
        let some = self.lower_option_some(b, raw, option_ty, meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(none_block)
        let none = self.lower_option_none(b, option_ty, meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let result = b.new_value(option_ty)
        b.emit(instr_slot_read(result, slot))
        return Some((result, option_ty))
      }
      // `Array::clear` 等价于把长度置零，元素槽留在缓冲区里由后续写入覆盖。
      if name == "fold" && call.args.length() >= 2 {
        return Some(self.lower_sequence_fold(
          b, env, receiver, rv_ty, call, meta, expected,
        ))
      }
      if name == "clear" && call.args.length() == 0 {
        ignore(self.runtime_call(b, "运行库_数组清空", [receiver], @ir.TUnit, meta))
        return Some((@ir.ValueId::from_int(-1), @ir.TUnit))
      }
      if name == "filter_map" {
        return Some(self.lower_sequence_filter_map(
          b, env, receiver, rv_ty, call, meta, expected,
        ))
      }
    }
    @ir.TMap(key_ty, value_ty) => {
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_映射长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if name == "iter" {
        return Some(self.lower_map_iter(b, receiver, key_ty, value_ty, meta))
      }
      if call.args.length() >= 1 && (name == "get" || name == "contains" || name == "set") {
        let (key_raw, key_raw_ty) = self.lower_expr(b, env, call.args[0], Some(key_ty))
        let key = lower_coerce(self, b, key_raw, key_raw_ty, key_ty, meta)
        if name == "get" {
          return Some(self.lower_map_get_option(b, receiver, key_ty, value_ty, key, meta))
        }
        if name == "contains" {
          let found = self.lower_map_contains_key(b, receiver, key_ty, key, meta)
          return Some((found, @ir.TBool))
        }
        if call.args.length() >= 2 {
          let (value_raw, value_raw_ty) = self.lower_expr(b, env, call.args[1], Some(value_ty))
          let value = lower_coerce(self, b, value_raw, value_raw_ty, value_ty, meta)
          self.lower_map_set_value(b, receiver, key_ty, value_ty, key, value, meta)
          return Some((-1, @ir.TUnit))
        }
      }
    }
    _ => ()
  }
  match rv_ty {
    @ir.TArray(elem_ty) => {
      if name == "each" {
        return Some(self.lower_sequence_each(b, env, receiver, rv_ty, call, meta))
      }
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
      if name == "get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let len = b.new_value(ty_i32())
        b.emit(instr_array_len(len, receiver))
        return Some(self.lower_get_option(
          b, receiver, "运行库_数组取", index, index_ty, len, elem_ty, meta,
        ))
      }
      if name == "unsafe_get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let len = b.new_value(ty_i32())
        b.emit(instr_array_len(len, receiver))
        let index64 = self.checked_index(
          b, meta, index, index_ty, len, ty_i32(), "表序号超出范围。",
        )
        let raw = self.runtime_call(
          b, "运行库_数组取", [receiver, index64], ty_i64(), meta,
        )
        let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        return Some((result, elem_ty))
      }
      if name == "copy" && call.args.length() == 0 {
        let len = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let start = self.int_const(b, ty_i32(), 0L)
        let out = self.runtime_call(
          b, "运行库_数组切片", [receiver, start, len], @ir.TArray(elem_ty), meta,
        )
        return Some((out, @ir.TArray(elem_ty)))
      }
      if name == "search" && call.args.length() >= 1 {
        let len = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let view = self.runtime_call(
          b, "运行库_数组视图构造", [receiver, zero, len], @ir.TRawPtr, meta,
        )
        let view_ty = @ir.TArrayView(elem_ty, @ir.ViewReadOnly)
        let view = lower_coerce(self, b, view, @ir.TRawPtr, view_ty, meta)
        return Some(self.lower_sequence_search(b, env, view, view_ty, call, meta))
      }
      if (name == "unsafe_set" || name == "set") && call.args.length() >= 2 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let len = b.new_value(ty_i32())
        b.emit(instr_array_len(len, receiver))
        let index64 = self.checked_index(
          b, meta, index, index_ty, len, ty_i32(), "表序号超出范围。",
        )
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
        let (sep, sep_ty) = self.lower_expr(b, env, call.args[0], None)
        let sep_text = self.lower_text_source(b, sep, sep_ty, meta)
        if elem_ty is @ir.TText || elem_ty is @ir.TStringView {
          let len64 = self.collection_len_i64(b, receiver, rv_ty, meta)
          let result_slot = b.add_slot(self.fresh("连接结果"), @ir.TText, true, false)
          let empty_idx = self.module.add_constant(@ir.CText(""))
          let empty = b.new_value(@ir.TText)
          b.emit(instr_const_text(empty, empty_idx))
          b.emit(instr_slot_write(result_slot, empty))
          let idx_slot = b.add_slot(self.fresh("连接索引"), ty_i64(), true, false)
          let zero = self.int_const(b, ty_i64(), 0L)
          let one = self.int_const(b, ty_i64(), 1L)
          b.emit(instr_slot_write(idx_slot, zero))
          let cond_block = b.add_block(b.fresh_label("连接条件"))
          let body_block = b.add_block(b.fresh_label("连接体"))
          let step_block = b.add_block(b.fresh_label("连接步"))
          let exit_block = b.add_block(b.fresh_label("连接出"))
          b.emit(instr_jump(cond_block, []))
          b.set_block(cond_block)
          let idx = b.new_value(ty_i64())
          b.emit(instr_slot_read(idx, idx_slot))
          let cond = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
          b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
          b.set_block(body_block)
          let current = b.new_value(@ir.TText)
          b.emit(instr_slot_read(current, result_slot))
          let first_part = b.new_value(@ir.TText)
          let is_first = b.new_value(@ir.TBool)
          let zero2 = self.int_const(b, ty_i64(), 0L)
          b.emit(instr_int_cmp(@ir.PEqual, is_first, idx, zero2))
          let with_sep_block = b.add_block(b.fresh_label("连接分隔"))
          let join_block = b.add_block(b.fresh_label("连接拼接"))
          let after_sep_slot = b.add_slot(self.fresh("连接前缀"), @ir.TText, true, false)
          b.emit(instr_slot_write(after_sep_slot, current))
          let skip_sep_block = b.add_block(b.fresh_label("连接无隔"))
          b.emit(instr_cond_jump(is_first, skip_sep_block, [], with_sep_block, []))
          b.set_block(with_sep_block)
          let with_sep = b.new_value(@ir.TText)
          b.emit(instr_text_concat(with_sep, current, sep_text))
          b.emit(instr_slot_write(after_sep_slot, with_sep))
          b.emit(instr_jump(skip_sep_block, []))
          b.set_block(skip_sep_block)
          b.emit(instr_jump(join_block, []))
          b.set_block(join_block)
          let prefix_text = b.new_value(@ir.TText)
          b.emit(instr_slot_read(prefix_text, after_sep_slot))
          let elem = self.collection_item_at(b, receiver, rv_ty, idx, elem_ty, meta)
          let elem_text = self.lower_text_source(b, elem, elem_ty, meta)
          let joined = b.new_value(@ir.TText)
          b.emit(instr_text_concat(joined, prefix_text, elem_text))
          b.emit(instr_slot_write(result_slot, joined))
          b.emit(instr_jump(step_block, []))
          b.set_block(step_block)
          let idx2 = b.new_value(ty_i64())
          b.emit(instr_slot_read(idx2, idx_slot))
          let next = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, next, idx2, one))
          b.emit(instr_slot_write(idx_slot, next))
          b.emit(instr_jump(cond_block, []))
          b.set_block(exit_block)
          let out = b.new_value(@ir.TText)
          b.emit(instr_slot_read(out, result_slot))
          return Some((out, @ir.TText))
        }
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
            let (v, vt) = self.lower_expr(b, env, expr, None)
            self.lower_text_source(b, v, vt, meta)
          }
          None => {
            let idx = self.module.add_constant(@ir.CText("\t\n\r "))
            let v = b.new_value(@ir.TText)
            b.emit(instr_const_text(v, idx))
            v
          }
        }
        let trimmed = self.runtime_call(b, "运行库_文本修剪", [receiver, chars], @ir.TText, meta)
        let out = lower_coerce(self, b, trimmed, @ir.TText, @ir.TStringView, meta)
        return Some((out, @ir.TStringView))
      }
      if name == "has_prefix" && call.args.length() >= 1 {
        let (arg_raw, arg_ty) = self.lower_expr(b, env, call.args[0], None)
        let arg = self.lower_text_source(b, arg_raw, arg_ty, meta)
        let plen = self.runtime_call(b, "运行库_文本前缀长度", [receiver, arg], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreaterEqual, out, plen, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "strip_prefix" || name == "strip_suffix") && call.args.length() >= 1 {
        return Some(self.lower_text_strip(
          b, env, receiver, rv_ty, name == "strip_prefix", call, meta,
        ))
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
        let (suf, suf_ty) = self.lower_expr(b, env, call.args[0], None)
        let suffix = self.lower_text_source(b, suf, suf_ty, meta)
        let out = self.runtime_call(b, "运行库_尾段匹配", [receiver, suffix], @ir.TBool, meta)
        return Some((out, @ir.TBool))
      }
    }
    @ir.TBytes => {
      if name == "iter" {
        return Some(self.make_indexed_iterator_closure(
          b, receiver, rv_ty, @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        ))
      }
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
    @ir.TFixedArray(elem_ty, _) => {
      if name == "fold" && call.args.length() >= 2 {
        return Some(self.lower_sequence_fold(
          b, env, receiver, rv_ty, call, meta, expected,
        ))
      }
      if name == "unsafe_reinterpret_as_bytes" && call.args.length() == 0 {
        if ty_equal(elem_ty, @ir.TInt(@ir.I8, @ir.Unsigned)) {
          let out = lower_coerce(self, b, receiver, rv_ty, @ir.TBytes, meta)
          return Some((out, @ir.TBytes))
        }
        self.report(meta, "不安全重解释为字节串仅支持定长字节表。")
        return Some((lower_default_value(self, b, @ir.TBytes, meta), @ir.TBytes))
      }
      if name == "each" {
        return Some(self.lower_sequence_each(b, env, receiver, rv_ty, call, meta))
      }
      if name == "contains" {
        return Some(self.lower_sequence_contains(b, env, receiver, rv_ty, call, meta, expected).unwrap())
      }
      if name == "iter" {
        return Some(self.make_indexed_iterator_closure(b, receiver, rv_ty, elem_ty, meta))
      }
      if name == "is_empty" {
        let len = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(len, receiver))
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if name == "length" && call.args.length() == 0 {
        let len = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(len, receiver))
        return Some((len, ty_i32()))
      }
      if name == "copy" && call.args.length() == 0 {
        let len = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(len, receiver))
        let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
        let out = self.runtime_call(
          b, "运行库_定长数组新建", [len64], @ir.TFixedArray(elem_ty, 0), meta,
        )
        let zero = self.int_const(b, ty_i64(), 0L)
        let _ = self.runtime_call(
          b, "运行库_定长数组复制",
          [out, zero, receiver, zero, len64], @ir.TUnit, meta,
        )
        return Some((out, @ir.TFixedArray(elem_ty, 0)))
      }
      if name == "search" && call.args.length() >= 1 {
        let len = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(len, receiver))
        let zero = self.int_const(b, ty_i32(), 0L)
        let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
        let view = self.runtime_call(
          b, "运行库_数组视图构造", [receiver, zero, len64], @ir.TRawPtr, meta,
        )
        let view_ty = @ir.TArrayView(elem_ty, @ir.ViewReadOnly)
        let view = lower_coerce(self, b, view, @ir.TRawPtr, view_ty, meta)
        return Some(self.lower_sequence_search(b, env, view, view_ty, call, meta))
      }
      if name == "fill" && call.args.length() >= 1 {
        let (value_raw, value_ty) = self.lower_expr(b, env, call.args[0], Some(elem_ty))
        let value = lower_coerce(self, b, value_raw, value_ty, elem_ty, meta)
        let len = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(len, receiver))
        let start = self.lower_optional_bound(b, env, call, "start", 0, meta)
        let end = self.lower_optional_bound(b, env, call, "end", -1, meta)
        let end = if end.to_int() < 0 {
          len
        } else {
          end
        }
        let start64 = lower_coerce(self, b, start, ty_i32(), ty_i64(), meta)
        let end64 = lower_coerce(self, b, end, ty_i32(), ty_i64(), meta)
        let count = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntSub, count, end64, start64))
        let value64 = self.value_to_word(b, value, elem_ty, meta)
        let _ = self.runtime_call(
          b, "运行库_定长数组填充",
          [receiver, start64, count, value64], @ir.TUnit, meta,
        )
        return Some((-1, @ir.TUnit))
      }
      if name == "blit_from_string" && call.args.length() >= 4 {
        // 把文本的码元按小端写入定长表；成员调用的实参不含接收者，故为四个。
        let (dst_off, dst_off_ty) = self.lower_expr(
          b, env, call.args[0], Some(ty_i32()),
        )
        let dst_off32 = lower_coerce(self, b, dst_off, dst_off_ty, ty_i32(), meta)
        let (src, src_ty) = self.lower_expr(b, env, call.args[1], Some(@ir.TText))
        let src_text = lower_coerce(self, b, src, src_ty, @ir.TText, meta)
        let (src_off, src_off_ty) = self.lower_expr(
          b, env, call.args[2], Some(ty_i32()),
        )
        let src_off32 = lower_coerce(self, b, src_off, src_off_ty, ty_i32(), meta)
        let (len, len_ty) = self.lower_expr(b, env, call.args[3], Some(ty_i32()))
        let len32 = lower_coerce(self, b, len, len_ty, ty_i32(), meta)
        ignore(self.runtime_call(
          b,
          "运行库_定长数组写入文本",
          [receiver, dst_off32, src_text, src_off32, len32],
          @ir.TUnit,
          meta,
        ))
        return Some((@ir.ValueId::from_int(-1), @ir.TUnit))
      }
      if name == "blit_to" && call.args.length() >= 1 {
        let (dst_raw, _) = self.lower_expr(b, env, call.args[0], Some(rv_ty))
        let len = self.lower_optional_bound(b, env, call, "len", 0, meta)
        let src_offset = self.lower_optional_bound(b, env, call, "src_offset", 0, meta)
        let dst_offset = self.lower_optional_bound(b, env, call, "dst_offset", 0, meta)
        let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
        let src64 = lower_coerce(self, b, src_offset, ty_i32(), ty_i64(), meta)
        let dst64 = lower_coerce(self, b, dst_offset, ty_i32(), ty_i64(), meta)
        let _ = self.runtime_call(
          b, "运行库_定长数组复制",
          [dst_raw, dst64, receiver, src64, len64], @ir.TUnit, meta,
        )
        return Some((-1, @ir.TUnit))
      }
      if name == "get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let len = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(len, receiver))
        return Some(self.lower_get_option(
          b, receiver, "运行库_定长数组取", index, index_ty, len, elem_ty, meta,
        ))
      }
      if (name == "unsafe_get" || name == "at") && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let raw = self.runtime_call(
          b, "运行库_定长数组取", [receiver, index64], ty_i64(), meta,
        )
        let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        return Some((result, elem_ty))
      }
      if name == "unsafe_blit" && call.args.length() >= 4 {
        let (dst_offset, dst_offset_ty) = self.lower_expr(
          b, env, call.args[0], Some(ty_i32()),
        )
        let dst_offset64 = lower_coerce(
          self, b, dst_offset, dst_offset_ty, ty_i64(), meta,
        )
        let (src, _) = self.lower_expr(b, env, call.args[1], None)
        let (src_offset, src_offset_ty) = self.lower_expr(
          b, env, call.args[2], Some(ty_i32()),
        )
        let src_offset64 = lower_coerce(
          self, b, src_offset, src_offset_ty, ty_i64(), meta,
        )
        let (count, count_ty) = self.lower_expr(
          b, env, call.args[3], Some(ty_i32()),
        )
        let count64 = lower_coerce(self, b, count, count_ty, ty_i64(), meta)
        let _ = self.runtime_call(
          b, "运行库_定长数组复制",
          [receiver, dst_offset64, src, src_offset64, count64], @ir.TUnit, meta,
        )
        return Some((-1, @ir.TUnit))
      }
    }
    @ir.TArrayView(elem_ty, mutability) => {
      if name == "each" {
        return Some(self.lower_sequence_each(b, env, receiver, rv_ty, call, meta))
      }
      if name == "fold" && call.args.length() >= 2 {
        return Some(self.lower_sequence_fold(
          b, env, receiver, rv_ty, call, meta, expected,
        ))
      }
      if name == "contains" {
        return Some(self.lower_sequence_contains(b, env, receiver, rv_ty, call, meta, expected).unwrap())
      }
      if name == "iter" {
        return Some(self.make_indexed_iterator_closure(b, receiver, rv_ty, elem_ty, meta))
      }
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "search" {
        return Some(self.lower_sequence_search(b, env, receiver, rv_ty, call, meta))
      }
      if name == "filter" {
        return Some(self.lower_array_filter(b, env, receiver, elem_ty, call, meta, expected))
      }
      if name == "all" {
        return Some(self.lower_array_all(b, env, receiver, elem_ty, call, meta))
      }
      if name == "length" || name == "长度" {
        let len = self.runtime_call(b, "运行库_数组视图长度", [receiver], ty_i32(), meta)
        return Some((len, ty_i32()))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_数组视图长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if name == "get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let len = self.runtime_call(b, "运行库_数组视图长度", [receiver], ty_i32(), meta)
        return Some(self.lower_get_option(
          b, receiver, "运行库_数组视图取", index, index_ty, len, elem_ty, meta,
        ))
      }
      if name == "unsafe_get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组视图取", [receiver, index64], ty_i64(), meta,
        )
        let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        return Some((result, elem_ty))
      }
      if (name == "set" || name == "unsafe_set") && call.args.length() >= 2 {
        if mutability is @ir.ViewMutable {
          let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
          let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
          let (value, value_ty) = self.lower_expr(b, env, call.args[1], Some(elem_ty))
          let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
          let word = self.value_to_word(b, coerced, elem_ty, meta)
          let _ = self.runtime_call(
            b, "运行库_数组视图置", [receiver, index64, word], @ir.TUnit, meta,
          )
          return Some((-1, @ir.TUnit))
        }
        self.report(meta, "只读表视图不支持写入。")
        return Some((-1, @ir.TUnit))
      }
      if name == "start_offset" {
        let view_ptr = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, view_ptr, receiver))
        let word = lower_view_word(
          self, b, view_ptr, self.module.layout.view_start_offset(), meta,
        )
        let out = lower_coerce(self, b, word, ty_i64(), ty_i32(), meta)
        return Some((out, ty_i32()))
      }
    }
    @ir.TStringView => {
      if name == "unsafe_get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_文本视图取码元", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I16, @ir.Unsigned)))
      }
      if name == "to_owned" {
        let out = self.runtime_call(
          b, "运行库_文本视图转文本", [receiver], @ir.TText, meta,
        )
        return Some((out, @ir.TText))
      }
      if name == "trim" {
        let source = lower_coerce(self, b, receiver, @ir.TStringView, @ir.TText, meta)
        let chars = match call_optional_arg(call, "chars", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, None)
            self.lower_text_source(b, v, vt, meta)
          }
          None => {
            let idx = self.module.add_constant(@ir.CText("\t\n\r "))
            let v = b.new_value(@ir.TText)
            b.emit(instr_const_text(v, idx))
            v
          }
        }
        let trimmed = self.runtime_call(b, "运行库_文本修剪", [source, chars], @ir.TText, meta)
        let out = lower_coerce(self, b, trimmed, @ir.TText, @ir.TStringView, meta)
        return Some((out, @ir.TStringView))
      }
      if (name == "strip_prefix" || name == "strip_suffix") && call.args.length() >= 1 {
        return Some(self.lower_text_strip(
          b, env, receiver, rv_ty, name == "strip_prefix", call, meta,
        ))
      }
      if name == "has_prefix" || name == "has_suffix" {
        let source = lower_coerce(self, b, receiver, @ir.TStringView, @ir.TText, meta)
        if call.args.length() < 1 {
          self.report(meta, "前后缀匹配需要一个实参。")
          return Some((self.bool_const(b, false), @ir.TBool))
        }
        let (arg_raw, arg_ty) = self.lower_expr(b, env, call.args[0], None)
        let arg = self.lower_text_source(b, arg_raw, arg_ty, meta)
        if name == "has_prefix" {
          let plen = self.runtime_call(b, "运行库_文本前缀长度", [source, arg], ty_i32(), meta)
          let zero = self.int_const(b, ty_i32(), 0L)
          let out = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PGreaterEqual, out, plen, zero))
          return Some((out, @ir.TBool))
        }
        let out = self.runtime_call(b, "运行库_尾段匹配", [source, arg], @ir.TBool, meta)
        return Some((out, @ir.TBool))
      }
      if name == "code_units" {
        let elem_ty = @ir.TInt(@ir.I16, @ir.Unsigned)
        let raw = self.runtime_call(
          b, "运行库_文本视图转码元数组", [receiver], @ir.TRawPtr, meta,
        )
        let array_ty = @ir.TArray(elem_ty)
        let array = lower_coerce(self, b, raw, @ir.TRawPtr, array_ty, meta)
        let len = self.runtime_call(b, "运行库_数组长度", [array], ty_i32(), meta)
        let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
        let zero = self.int_const(b, ty_i64(), 0L)
        let view_raw = self.runtime_call(
          b, "运行库_数组视图构造", [array, zero, len64], @ir.TRawPtr, meta,
        )
        let view_ty = @ir.TArrayView(elem_ty, @ir.ViewReadOnly)
        let view = lower_coerce(self, b, view_raw, @ir.TRawPtr, view_ty, meta)
        return Some((view, view_ty))
      }
      if name == "to_array" {
        return Some(self.lower_string_view_to_char_array(b, receiver, meta))
      }
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "all" {
        return Some(self.lower_array_all(b, env, receiver, @ir.TInt(@ir.I16, @ir.Unsigned), call, meta))
      }
      if name == "escape" {
        let source = lower_coerce(self, b, receiver, @ir.TStringView, @ir.TText, meta)
        let quote = match call_optional_arg(call, "quote", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
            lower_coerce(self, b, v, vt, @ir.TBool, meta)
          }
          None => self.bool_const(b, true)
        }
        let out = self.runtime_call(b, "运行库_文本转义", [source, quote], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
    }
    @ir.TBytesView => {
      if name == "iter" {
        return Some(self.make_indexed_iterator_closure(
          b, receiver, rv_ty, @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        ))
      }
      if name == "unsafe_get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_字节视图取字节", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I8, @ir.Unsigned)))
      }
      if name == "length" || name == "长度" {
        let len = self.runtime_call(b, "运行库_字节视图长度", [receiver], ty_i32(), meta)
        return Some((len, ty_i32()))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_字节视图长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "get" || name == "at" || name == "unsafe_get") &&
        call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_字节视图取字节", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I8, @ir.Unsigned)))
      }
      if name == "to_array" {
        let raw = self.runtime_call(
          b, "运行库_字节视图转数组", [receiver], @ir.TRawPtr, meta,
        )
        let elem_ty = @ir.TInt(@ir.I8, @ir.Unsigned)
        let result_ty = @ir.TArray(elem_ty)
        let out = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
        return Some((out, result_ty))
      }
      if name == "to_owned" {
        let raw = self.runtime_call(
          b, "运行库_字节视图转字节", [receiver], @ir.TRawPtr, meta,
        )
        let out = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
        return Some((out, @ir.TBytes))
      }
      if name == "data" || name == "bytes" {
        let out = lower_coerce(self, b, receiver, @ir.TBytesView, @ir.TBytes, meta)
        return Some((out, @ir.TBytes))
      }
      if name == "start_offset" {
        let view_ptr = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, view_ptr, receiver))
        let word = lower_view_word(
          self, b, view_ptr, self.module.layout.view_start_offset(), meta,
        )
        let out = lower_coerce(self, b, word, ty_i64(), ty_i32(), meta)
        return Some((out, ty_i32()))
      }
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "all" {
        return Some(self.lower_array_all(b, env, receiver, @ir.TInt(@ir.I8, @ir.Unsigned), call, meta))
      }
    }
    @ir.TOption(ok_ty) => {
      if name == "is_empty" && call.args.length() == 0 {
        let cond = self.lower_error_flag(b, receiver, meta)
        return Some((cond, @ir.TBool))
      }
      if name == "is_none" && call.args.length() == 0 {
        let cond = self.lower_error_flag(b, receiver, meta)
        return Some((cond, @ir.TBool))
      }
      if name == "unwrap" && call.args.length() == 0 {
        let missing = self.lower_error_flag(b, receiver, meta)
        ignore(self.guard_runtime_error(
          b, meta, missing, 2, "R2001", "Option::unwrap 遇到无值。",
        ))
        let inner = b.new_value(ok_ty)
        b.emit(instr_unwrap_normal(inner, receiver))
        return Some((inner, ok_ty))
      }
      if name == "map" && call.args.length() >= 1 {
        let mut result_elem = match expected {
          Some(@ir.TOption(inner)) => inner
          _ => match self.checked_type_of(meta) {
            Some(@ir.TOption(inner)) => inner
            _ => @ir.TRawPtr
          }
        }
        if ty_equal(result_elem, @ir.TRawPtr) && call.args.length() > 0 {
          match self.checked_type_of(call.args[0].meta) {
            Some(@ir.TFunc(_, ret, _)) => result_elem = ret
            _ => ()
          }
        }
        let closure_expected : Ty = @ir.TFunc([ok_ty], result_elem, [])
        let (closure_val, closure_ty) = self.lower_expr(
          b, env, call.args[0], Some(closure_expected),
        )
        let actual_elem = match closure_ty {
          @ir.TFunc(_, ret, _) =>
            if ty_equal(result_elem, @ir.TRawPtr) { ret } else { result_elem }
          _ => result_elem
        }
        let result_opt_ty = @ir.TOption(actual_elem)
        let slot = b.add_slot(self.fresh("可选映射结果"), result_opt_ty, true, false)
        let some_block = b.add_block(b.fresh_label("可选映射有"))
        let none_block = b.add_block(b.fresh_label("可选映射无"))
        let merge = b.add_block(b.fresh_label("可选映射合"))
        b.emit(instr_branch_error(receiver, some_block, none_block))
        b.set_block(none_block)
        let none = self.lower_option_none(b, result_opt_ty, meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(some_block)
        let inner = b.new_value(ok_ty)
        b.emit(instr_unwrap_normal(inner, receiver))
        let (mapped, mapped_ty) = self.call_closure_value(
          b, closure_val, closure_ty, [inner], meta,
        )
        let coerced = lower_coerce(self, b, mapped, mapped_ty, actual_elem, meta)
        let some = self.lower_option_some(b, coerced, result_opt_ty, meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(result_opt_ty)
        b.emit(instr_slot_read(out, slot))
        return Some((out, result_opt_ty))
      }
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
      if name == "utf16_len" || name == "code_unit_len" {
        let code = lower_coerce(self, b, receiver, @ir.TChar, ty_i32(), meta)
        let limit = self.int_const(b, ty_i32(), 65535L)
        let above = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, above, code, limit))
        let one = self.int_const(b, ty_i32(), 1L)
        let two = self.int_const(b, ty_i32(), 2L)
        let out = self.lower_choose_value(
          b, above, two, one, ty_i32(), meta,
        )
        return Some((out, ty_i32()))
      }
    }
    @ir.TInt(width, signedness) => {
      if name == "to_hex" {
        let code = lower_coerce(self, b, receiver, rv_ty, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_字节转十六进制", [code], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "is_leading_surrogate" || name == "is_trailing_surrogate" ||
        name == "is_surrogate" {
        let code = lower_coerce(self, b, receiver, rv_ty, ty_i32(), meta)
        let lo_value = if name == "is_trailing_surrogate" { 0xDC00L } else { 0xD800L }
        let hi_value = if name == "is_leading_surrogate" { 0xDBFFL } else { 0xDFFFL }
        let lo = self.int_const(b, ty_i32(), lo_value)
        let hi = self.int_const(b, ty_i32(), hi_value)
        let ge = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreaterEqual, ge, code, lo))
        let le = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLessEqual, le, code, hi))
        let out = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, out, ge, le))
        return Some((out, @ir.TBool))
      }
      if name == "abs" {
        if signedness is @ir.Signed && width != @ir.I8 {
          let zero = self.int_const(b, rv_ty, 0L)
          let less = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PLess, less, receiver, zero))
          let neg = b.new_value(rv_ty)
          b.emit(instr_int_neg(neg, receiver))
          let chosen = self.lower_choose_value(b, less, neg, receiver, rv_ty, meta)
          return Some((chosen, rv_ty))
        }
        return Some((receiver, rv_ty))
      }
      if name == "next_power_of_two" && signedness is @ir.Signed {
        let zero = self.int_const(b, rv_ty, 0L)
        let one = self.int_const(b, rv_ty, 1L)
        let max_power = self.int_const(b, rv_ty, 1073741824L)
        let negative = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, negative, receiver, zero))
        ignore(self.guard_runtime_error(
          b, meta, negative, 2, "R2001", "next_power_of_two 参数不能为负数",
        ))
        let le_one = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLessEqual, le_one, receiver, one))
        let gt_max = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, gt_max, receiver, max_power))
        let result_slot = b.add_slot(self.fresh("次幂结果"), rv_ty, true, false)
        b.emit(instr_slot_write(result_slot, one))
        let loop_block = b.add_block(b.fresh_label("次幂循环"))
        let body_block = b.add_block(b.fresh_label("次幂体"))
        let exit_block = b.add_block(b.fresh_label("次幂出"))
        b.emit(instr_jump(loop_block, []))
        b.set_block(loop_block)
        let current = b.new_value(rv_ty)
        b.emit(instr_slot_read(current, result_slot))
        let below_input = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, below_input, current, receiver))
        let below_max = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, below_max, current, max_power))
        let keep_going = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, keep_going, below_input, below_max))
        b.emit(instr_cond_jump(keep_going, body_block, [], exit_block, []))
        b.set_block(body_block)
        let doubled = b.new_value(rv_ty)
        b.emit(instr_int_bin(@ir.IntAdd, doubled, current, current))
        b.emit(instr_slot_write(result_slot, doubled))
        b.emit(instr_jump(loop_block, []))
        b.set_block(exit_block)
        let final = b.new_value(rv_ty)
        b.emit(instr_slot_read(final, result_slot))
        let normalized = self.lower_choose_value(
          b, le_one, one, final, rv_ty, meta,
        )
        let clamped = self.lower_choose_value(
          b, gt_max, max_power, normalized, rv_ty, meta,
        )
        return Some((clamped, rv_ty))
      }
      if name == "mul_hi" {
        if width == @ir.I64 && signedness is @ir.Unsigned &&
          call.args.length() == 1 {
          let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], Some(rv_ty))
          let right = lower_coerce(self, b, arg, arg_ty, rv_ty, meta)
          let (_, hi) = self.lower_uint64_mul_wide_parts(b, receiver, right)
          return Some((hi, rv_ty))
        }
        self.report(meta, "mul_hi 仅适用于六十四位无符号整数。")
        return Some((lower_default_value(self, b, rv_ty, meta), rv_ty))
      }
      if name == "clz" || name == "ctz" || name == "popcnt" {
        // 按接收者实际位宽计算前导零、尾随零和置位数（0 分别返回位宽、位宽、0）。
        let bit_width = match width {
          @ir.I8 => 8
          @ir.I16 => 16
          @ir.I32 => 32
          _ => 64
        }
        let zero32 = self.int_const(b, ty_i32(), 0L)
        let one32 = self.int_const(b, ty_i32(), 1L)
        let one_v = self.int_const(b, rv_ty, 1L)
        let limit = self.int_const(b, ty_i32(), bit_width.to_int64())
        let last_bit = self.int_const(b, ty_i32(), (bit_width - 1).to_int64())
        let count = b.add_slot(self.fresh("位计数"), ty_i32(), true, false)
        b.emit(instr_slot_write(count, zero32))
        let i_slot = b.add_slot(self.fresh("位下标"), ty_i32(), true, false)
        if name == "popcnt" {
          b.emit(instr_slot_write(i_slot, zero32))
          let loop_block = b.add_block(b.fresh_label("置位循环"))
          let body_block = b.add_block(b.fresh_label("置位体"))
          let done_block = b.add_block(b.fresh_label("置位结束"))
          let merge_block = b.add_block(b.fresh_label("置位合"))
          b.emit(instr_jump(loop_block, []))
          b.set_block(loop_block)
          let cur_i = b.new_value(ty_i32())
          b.emit(instr_slot_read(cur_i, i_slot))
          let done_cmp = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PGreaterEqual, done_cmp, cur_i, limit))
          b.emit(instr_cond_jump(done_cmp, done_block, [], body_block, []))
          b.set_block(body_block)
          let shift_amt = lower_coerce(self, b, cur_i, ty_i32(), rv_ty, meta)
          let shifted = b.new_value(rv_ty)
          b.emit(instr_int_bin(@ir.IntShr, shifted, receiver, shift_amt))
          let bit = b.new_value(rv_ty)
          b.emit(instr_int_bin(@ir.IntAnd, bit, shifted, one_v))
          let bit_i32 = lower_coerce(self, b, bit, rv_ty, ty_i32(), meta)
          let count_now = b.new_value(ty_i32())
          b.emit(instr_slot_read(count_now, count))
          let count_next = b.new_value(ty_i32())
          b.emit(instr_int_bin(@ir.IntAdd, count_next, count_now, bit_i32))
          b.emit(instr_slot_write(count, count_next))
          let cur_i_next = b.new_value(ty_i32())
          b.emit(instr_slot_read(cur_i_next, i_slot))
          let next_i = b.new_value(ty_i32())
          b.emit(instr_int_bin(@ir.IntAdd, next_i, cur_i_next, one32))
          b.emit(instr_slot_write(i_slot, next_i))
          b.emit(instr_jump(loop_block, []))
          b.set_block(done_block)
          b.emit(instr_jump(merge_block, []))
          b.set_block(merge_block)
          let out = b.new_value(ty_i32())
          b.emit(instr_slot_read(out, count))
          return Some((out, ty_i32()))
        }
        // ctz 从低位向上，clz 从高位向下，首个 1 位的位置即结果。
        if name == "ctz" {
          b.emit(instr_slot_write(i_slot, zero32))
        } else {
          b.emit(instr_slot_write(i_slot, last_bit))
        }
        let loop_block = b.add_block(b.fresh_label("首一位循环"))
        let body_block = b.add_block(b.fresh_label("首一位体"))
        let found_block = b.add_block(b.fresh_label("首一位命中"))
        let next_block = b.add_block(b.fresh_label("首一位继续"))
        let done_block = b.add_block(b.fresh_label("首一位结束"))
        let merge_block = b.add_block(b.fresh_label("首一位合"))
        b.emit(instr_jump(loop_block, []))
        b.set_block(loop_block)
        let cur_i = b.new_value(ty_i32())
        b.emit(instr_slot_read(cur_i, i_slot))
        let out_of_range = b.new_value(@ir.TBool)
        if name == "ctz" {
          b.emit(instr_int_cmp(@ir.PGreaterEqual, out_of_range, cur_i, limit))
        } else {
          b.emit(instr_int_cmp(@ir.PLess, out_of_range, cur_i, zero32))
        }
        b.emit(instr_cond_jump(out_of_range, done_block, [], body_block, []))
        b.set_block(body_block)
        let shift_amt = lower_coerce(self, b, cur_i, ty_i32(), rv_ty, meta)
        let shifted = b.new_value(rv_ty)
        b.emit(instr_int_bin(@ir.IntShr, shifted, receiver, shift_amt))
        let bit = b.new_value(rv_ty)
        b.emit(instr_int_bin(@ir.IntAnd, bit, shifted, one_v))
        let bit_i32 = lower_coerce(self, b, bit, rv_ty, ty_i32(), meta)
        let bit_set = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PNotEqual, bit_set, bit_i32, zero32))
        b.emit(instr_cond_jump(bit_set, found_block, [], next_block, []))
        b.set_block(found_block)
        if name == "ctz" {
          b.emit(instr_slot_write(count, cur_i))
        } else {
          let top_minus_i = b.new_value(ty_i32())
          b.emit(instr_int_bin(@ir.IntSub, top_minus_i, last_bit, cur_i))
          b.emit(instr_slot_write(count, top_minus_i))
        }
        b.emit(instr_jump(merge_block, []))
        b.set_block(next_block)
        let cur_i_next = b.new_value(ty_i32())
        b.emit(instr_slot_read(cur_i_next, i_slot))
        let next_i = b.new_value(ty_i32())
        if name == "ctz" {
          b.emit(instr_int_bin(@ir.IntAdd, next_i, cur_i_next, one32))
        } else {
          b.emit(instr_int_bin(@ir.IntSub, next_i, cur_i_next, one32))
        }
        b.emit(instr_slot_write(i_slot, next_i))
        b.emit(instr_jump(loop_block, []))
        b.set_block(done_block)
        b.emit(instr_slot_write(count, limit))
        b.emit(instr_jump(merge_block, []))
        b.set_block(merge_block)
        let out = b.new_value(ty_i32())
        b.emit(instr_slot_read(out, count))
        return Some((out, ty_i32()))
      }
    }
    @ir.TFloat(@ir.F32) | @ir.TFloat(@ir.F64) => {
      match self.lower_float_receiver_method(
        b, env, receiver, rv_ty, name, call, meta,
      ) {
        Some(found) => return Some(found)
        None => ()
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
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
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
  if qualifier == "Bool" || qualifier == "布尔" || qualifier == "真伪" {
    if method_name == "to_string" && call.args.length() == 1 {
      let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TBool))
      let coerced = lower_coerce(self, b, value, value_ty, @ir.TBool, meta)
      return Some((self.lower_bool_show_text(b, coerced, meta), @ir.TText))
    }
    return None
  }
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
  if method_name == "mul_hi" {
    if call.args.length() != 2 || !ty_equal(ty, ty_u64()) {
      self.report(meta, "UInt64::mul_hi 需要两个六十四位无符号整数实参。")
      return Some((self.int_const(b, ty_u64(), 0L), ty_u64()))
    }
    let (left, left_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let (right, right_ty) = self.lower_expr(b, env, call.args[1], Some(ty))
    let lv = lower_coerce(self, b, left, left_ty, ty, meta)
    let rv = lower_coerce(self, b, right, right_ty, ty, meta)
    let (_, hi) = self.lower_uint64_mul_wide_parts(b, lv, rv)
    return Some((hi, ty))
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
        b.emit(instr_int_neg(neg, coerced))
        let chosen = self.lower_choose_value(b, less, neg, coerced, ty, meta)
        return Some((chosen, ty))
      } else {
        return Some((coerced, ty))
      }
      @ir.TFloat(@ir.F64) => {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, coerced))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(ty)
        b.emit(instr_convert(@ir.Bitcast, result, masked))
        return Some((result, ty))
      }
      @ir.TFloat(@ir.F32) => {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, coerced))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(ty)
        b.emit(instr_convert(@ir.Bitcast, result, masked))
        return Some((result, ty))
      }
      _ => return Some((coerced, ty))
    }
  }
  if method_name == "compare" && call.args.length() == 2 {
    let (left, left_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let (right, right_ty) = self.lower_expr(b, env, call.args[1], Some(ty))
    let lv = lower_coerce(self, b, left, left_ty, ty, meta)
    let rv = lower_coerce(self, b, right, right_ty, ty, meta)
    let less = b.new_value(@ir.TBool)
    let greater = b.new_value(@ir.TBool)
    match ty {
      @ir.TFloat(_) => {
        b.emit(instr_float_cmp(@ir.PLess, less, lv, rv))
        b.emit(instr_float_cmp(@ir.PGreater, greater, lv, rv))
      }
      _ => {
        b.emit(instr_int_cmp(@ir.PLess, less, lv, rv))
        b.emit(instr_int_cmp(@ir.PGreater, greater, lv, rv))
      }
    }
    let one = self.int_const(b, ty_i32(), 1L)
    let zero = self.int_const(b, ty_i32(), 0L)
    let negative = self.int_const(b, ty_i32(), -1L)
    let positive = self.lower_choose_value(b, greater, one, zero, ty_i32(), meta)
    let result = self.lower_choose_value(
      b, less, negative, positive, ty_i32(), meta,
    )
    return Some((result, ty_i32()))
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
/// 取单个值的哈希值：标量与文本直接取哈希，其余类型报缺少哈希成员。
fn LowerCtx::lower_value_hash(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : @ir.Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match ty {
    @ir.TInt(_, _) => lower_coerce(self, b, value, ty, ty_i32(), meta)
    @ir.TChar => lower_coerce(self, b, value, ty, ty_i32(), meta)
    @ir.TBool => self.lower_bool_int(b, value)
    @ir.TText => self.runtime_call(b, "运行库_文本哈希", [value], ty_i32(), meta)
    _ => {
      self.report(meta, "类型“" + ty_name(ty) + "”没有哈希成员。")
      self.int_const(b, ty_i32(), 0L)
    }
  }
}

///|
/// 按元素折叠求容器哈希：`acc = acc * 31 + 元素哈希`，与核心库
/// `Hash for Array` 的 `hash_combine` 语义一致。
/// 种类取值：0 表、1 定长表、2 表视图、3 可变表视图。
fn LowerCtx::lower_container_hash(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  elem_ty : @ir.Ty,
  kind : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let len = match kind {
    0 => {
      let out = b.new_value(ty_i32())
      b.emit(instr_array_len(out, value))
      out
    }
    1 => {
      let out = b.new_value(ty_i32())
      b.emit(instr_fixed_array_len(out, value))
      out
    }
    _ => self.runtime_call(b, "运行库_数组视图长度", [value], ty_i32(), meta)
  }
  let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one64 = self.int_const(b, ty_i64(), 1L)
  let c31 = self.int_const(b, ty_i32(), 31L)
  let zero32 = self.int_const(b, ty_i32(), 0L)
  let acc_slot = b.add_slot(self.fresh("容器哈希"), ty_i32(), true, false)
  let index_slot = b.add_slot(self.fresh("容器哈希序号"), ty_i64(), true, false)
  b.emit(instr_slot_write(acc_slot, zero32))
  b.emit(instr_slot_write(index_slot, zero))
  let header = b.add_block(b.fresh_label("容器哈希头"))
  let body = b.add_block(b.fresh_label("容器哈希体"))
  let done = b.add_block(b.fresh_label("容器哈希尾"))
  b.emit(instr_jump(header, []))
  b.set_block(header)
  let current = b.new_value(ty_i64())
  b.emit(instr_slot_read(current, index_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, current, len64))
  b.emit(instr_cond_jump(cond, body, [], done, []))
  b.set_block(body)
  let index = b.new_value(ty_i64())
  b.emit(instr_slot_read(index, index_slot))
  let raw = match kind {
    0 => self.runtime_call(b, "运行库_数组取", [value, index], ty_i64(), meta)
    1 => self.runtime_call(b, "运行库_定长数组取", [value, index], ty_i64(), meta)
    _ => self.runtime_call(b, "运行库_数组视图取", [value, index], ty_i64(), meta)
  }
  let elem = self.ty_from_i64_bits(b, raw, elem_ty, meta)
  let elem_hash = self.lower_value_hash(b, elem, elem_ty, meta)
  let acc = b.new_value(ty_i32())
  b.emit(instr_slot_read(acc, acc_slot))
  let mixed = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntMul, mixed, acc, c31))
  let next = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, next, mixed, elem_hash))
  b.emit(instr_slot_write(acc_slot, next))
  let next_index = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_index, index, one64))
  b.emit(instr_slot_write(index_slot, next_index))
  b.emit(instr_jump(header, []))
  b.set_block(done)
  let result = b.new_value(ty_i32())
  b.emit(instr_slot_read(result, acc_slot))
  result
}

///|
/// 取容器长度（种类取值同 `lower_container_hash`）。
fn LowerCtx::lower_container_len(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  kind : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match kind {
    0 => {
      let out = b.new_value(ty_i32())
      b.emit(instr_array_len(out, value))
      out
    }
    1 => {
      let out = b.new_value(ty_i32())
      b.emit(instr_fixed_array_len(out, value))
      out
    }
    _ => self.runtime_call(b, "运行库_数组视图长度", [value], ty_i32(), meta)
  }
}

///|
/// 取容器第 `index` 个元素（`index` 为长整数）。
fn LowerCtx::lower_container_item(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  index : @ir.ValueId,
  elem_ty : @ir.Ty,
  kind : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let raw = match kind {
    0 => self.runtime_call(b, "运行库_数组取", [value, index], ty_i64(), meta)
    1 => self.runtime_call(b, "运行库_定长数组取", [value, index], ty_i64(), meta)
    _ => self.runtime_call(b, "运行库_数组视图取", [value, index], ty_i64(), meta)
  }
  self.ty_from_i64_bits(b, raw, elem_ty, meta)
}

///|
/// 逐个比较两个元素的相等性。
fn LowerCtx::lower_elem_equal(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
  elem_ty : @ir.Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match elem_ty {
    @ir.TText => self.runtime_call(
      b, "运行库_文本相等", [left, right], @ir.TBool, meta,
    )
    @ir.TFloat(_) => {
      let out = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PEqual, out, left, right))
      out
    }
    _ => {
      let out = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, out, left, right))
      out
    }
  }
}

///|
/// 逐元素比较两个容器是否相等：长度不等直接为假，否则逐项比较。
fn LowerCtx::lower_container_equal(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
  elem_ty : @ir.Ty,
  kind : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let left_len = self.lower_container_len(b, left, kind, meta)
  let right_len = self.lower_container_len(b, right, kind, meta)
  let same_len = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, same_len, left_len, right_len))
  let result_slot = b.add_slot(self.fresh("容器相等"), @ir.TBool, true, false)
  // 初始化为长度相等，随后在循环中按元素收缩。
  b.emit(instr_slot_write(result_slot, same_len))
  let index_slot = b.add_slot(self.fresh("容器相等序号"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one64 = self.int_const(b, ty_i64(), 1L)
  let len64 = lower_coerce(self, b, left_len, ty_i32(), ty_i64(), meta)
  b.emit(instr_slot_write(index_slot, zero))
  let header = b.add_block(b.fresh_label("容器相等头"))
  let body = b.add_block(b.fresh_label("容器相等体"))
  let done = b.add_block(b.fresh_label("容器相等尾"))
  b.emit(instr_jump(header, []))
  b.set_block(header)
  let current = b.new_value(ty_i64())
  b.emit(instr_slot_read(current, index_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, current, len64))
  let keep = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(keep, result_slot))
  let go = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, go, cond, keep))
  b.emit(instr_cond_jump(go, body, [], done, []))
  b.set_block(body)
  let index = b.new_value(ty_i64())
  b.emit(instr_slot_read(index, index_slot))
  let left_item = self.lower_container_item(
    b, left, index, elem_ty, kind, meta,
  )
  let right_item = self.lower_container_item(
    b, right, index, elem_ty, kind, meta,
  )
  let item_equal = self.lower_elem_equal(
    b, left_item, right_item, elem_ty, meta,
  )
  let next_keep = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, next_keep, keep, item_equal))
  b.emit(instr_slot_write(result_slot, next_keep))
  let next_index = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_index, index, one64))
  b.emit(instr_slot_write(index_slot, next_index))
  b.emit(instr_jump(header, []))
  b.set_block(done)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out, result_slot))
  out
}

///|
/// 逐元素三路比较两个容器：先比长度，长度相同再逐项比较。
fn LowerCtx::lower_container_compare(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
  elem_ty : @ir.Ty,
  kind : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let left_len = self.lower_container_len(b, left, kind, meta)
  let right_len = self.lower_container_len(b, right, kind, meta)
  let zero32 = self.int_const(b, ty_i32(), 0L)
  let less_len = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, less_len, left_len, right_len))
  let greater_len = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, greater_len, left_len, right_len))
  let len_result = self.lower_three_way(b, less_len, greater_len, meta)
  let result_slot = b.add_slot(self.fresh("容器比较"), ty_i32(), true, false)
  b.emit(instr_slot_write(result_slot, len_result))
  let index_slot = b.add_slot(self.fresh("容器比较序号"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one64 = self.int_const(b, ty_i64(), 1L)
  let len64 = lower_coerce(self, b, left_len, ty_i32(), ty_i64(), meta)
  b.emit(instr_slot_write(index_slot, zero))
  let header = b.add_block(b.fresh_label("容器比较头"))
  let body = b.add_block(b.fresh_label("容器比较体"))
  let done = b.add_block(b.fresh_label("容器比较尾"))
  b.emit(instr_jump(header, []))
  b.set_block(header)
  let current = b.new_value(ty_i64())
  b.emit(instr_slot_read(current, index_slot))
  let in_range = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, in_range, current, len64))
  let acc = b.new_value(ty_i32())
  b.emit(instr_slot_read(acc, result_slot))
  let acc_zero = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, acc_zero, acc, zero32))
  let go = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, go, in_range, acc_zero))
  b.emit(instr_cond_jump(go, body, [], done, []))
  b.set_block(body)
  let index = b.new_value(ty_i64())
  b.emit(instr_slot_read(index, index_slot))
  let left_item = self.lower_container_item(b, left, index, elem_ty, kind, meta)
  let right_item = self.lower_container_item(b, right, index, elem_ty, kind, meta)
  let less = b.new_value(@ir.TBool)
  let greater = b.new_value(@ir.TBool)
  match elem_ty {
    @ir.TText => {
      let cmp = self.runtime_call(
        b, "运行库_文本比较", [left_item, right_item], ty_i32(), meta,
      )
      b.emit(instr_int_cmp(@ir.PLess, less, cmp, zero32))
      b.emit(instr_int_cmp(@ir.PGreater, greater, cmp, zero32))
    }
    @ir.TFloat(_) => {
      b.emit(instr_float_cmp(@ir.PLess, less, left_item, right_item))
      b.emit(instr_float_cmp(@ir.PGreater, greater, left_item, right_item))
    }
    _ => {
      b.emit(instr_int_cmp(@ir.PLess, less, left_item, right_item))
      b.emit(instr_int_cmp(@ir.PGreater, greater, left_item, right_item))
    }
  }
  let compared = self.lower_three_way(b, less, greater, meta)
  b.emit(instr_slot_write(result_slot, compared))
  let next_index = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next_index, index, one64))
  b.emit(instr_slot_write(index_slot, next_index))
  b.emit(instr_jump(header, []))
  b.set_block(done)
  let out = b.new_value(ty_i32())
  b.emit(instr_slot_read(out, result_slot))
  out
}
