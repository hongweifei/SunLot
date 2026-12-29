///|
/// 降级运算：常量构造、二元/一元运算与用户比较分派。

fn LowerCtx::bool_const(self : LowerCtx, b : FuncBuilder, value : Bool) -> @ir.ValueId {
  let r = b.new_value(@ir.TBool)
  b.emit(instr_const_bool(r, value))
  r
}

fn LowerCtx::int_const(self : LowerCtx, b : FuncBuilder, ty : Ty, value : Int64) -> @ir.ValueId {
  let r = b.new_value(ty)
  b.emit(instr_const_int(r, value))
  r
}


fn LowerCtx::lower_binary(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  bin : @sem.BinaryExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  if @sem.meta_is_sunlot(meta) &&
    (bin.op == @sem.BinaryOp::And || bin.op == @sem.BinaryOp::Or) {
    return self.lower_sun_logic(b, env, bin, meta, expected)
  }
  if @sem.meta_is_sunlot(meta) && bin.op == @sem.BinaryOp::Add {
    // 「加」的结果类型由语义检查确定：任一侧为文本时整体为文本拼接。
    match self.checked_type_of(meta) {
      Some(@ir.TText) => return self.lower_sun_text_concat(b, env, bin, meta)
      _ => ()
    }
  }
  let left_inferred = self.infer_expr_type(env, bin.left)
  let right_inferred = self.infer_expr_type(env, bin.right)
  let any_operand = match (left_inferred, right_inferred) {
    (Some(@ir.TAny), _) | (_, Some(@ir.TAny)) => true
    _ => false
  }
  if any_operand {
    return self.lower_any_binary(b, env, bin, expected, meta)
  }
  if bin.op == @sem.BinaryOp::And || bin.op == @sem.BinaryOp::Or {
    let (l, lt) = if bin.op == @sem.BinaryOp::Or {
      self.lower_expr(b, env.copy(), bin.left, Some(@ir.TBool))
    } else {
      self.lower_expr(b, env, bin.left, Some(@ir.TBool))
    }
    let (r, rt) = if bin.op == @sem.BinaryOp::Or {
      self.lower_expr(b, env.copy(), bin.right, Some(@ir.TBool))
    } else {
      self.lower_expr(b, env, bin.right, Some(@ir.TBool))
    }
    let lv = lower_coerce(self, b, l, lt, @ir.TBool, meta)
    let rv = lower_coerce(self, b, r, rt, @ir.TBool, meta)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(if bin.op == @sem.BinaryOp::And { @ir.BoolAnd } else { @ir.BoolOr }, out, lv, rv))
    return (out, @ir.TBool)
  }
  let is_compare = match bin.op {
    @sem.BinaryOp::Eq | @sem.BinaryOp::Ne | @sem.BinaryOp::Lt | @sem.BinaryOp::Le
    | @sem.BinaryOp::Gt | @sem.BinaryOp::Ge => true
    _ => false
  }
  let inferred_left = self.infer_expr_type(env, bin.left)
  let inferred_right = self.infer_expr_type(env, bin.right)
  let left_is_ptr = match inferred_left {
    Some(ty) => ty_equal(ty, @ir.TRawPtr)
    None => false
  }
  let right_is_ptr = match inferred_right {
    Some(ty) => ty_equal(ty, @ir.TRawPtr)
    None => false
  }
  if !is_compare && (left_is_ptr || right_is_ptr) {
    match bin.op {
      @sem.BinaryOp::Add => if left_is_ptr && !right_is_ptr {
        let (l, lt) = self.lower_expr(b, env, bin.left, Some(@ir.TRawPtr))
        let (r, rt) = self.lower_expr(b, env, bin.right, Some(ty_i64()))
        let lv = lower_coerce(self, b, l, lt, @ir.TRawPtr, meta)
        let rv = lower_coerce(self, b, r, rt, ty_i64(), meta)
        let li = lower_coerce(self, b, lv, @ir.TRawPtr, ty_i64(), meta)
        let sum = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAdd, sum, li, rv))
        let out = lower_coerce(self, b, sum, ty_i64(), @ir.TRawPtr, meta)
        return (out, @ir.TRawPtr)
      } else if right_is_ptr && !left_is_ptr {
        let (l, lt) = self.lower_expr(b, env, bin.left, Some(ty_i64()))
        let (r, rt) = self.lower_expr(b, env, bin.right, Some(@ir.TRawPtr))
        let lv = lower_coerce(self, b, l, lt, ty_i64(), meta)
        let rv = lower_coerce(self, b, r, rt, @ir.TRawPtr, meta)
        let ri = lower_coerce(self, b, rv, @ir.TRawPtr, ty_i64(), meta)
        let sum = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAdd, sum, lv, ri))
        let out = lower_coerce(self, b, sum, ty_i64(), @ir.TRawPtr, meta)
        return (out, @ir.TRawPtr)
      }
      @sem.BinaryOp::Sub => if left_is_ptr && right_is_ptr {
        let (l, lt) = self.lower_expr(b, env, bin.left, Some(@ir.TRawPtr))
        let (r, rt) = self.lower_expr(b, env, bin.right, Some(@ir.TRawPtr))
        let lv = lower_coerce(self, b, l, lt, @ir.TRawPtr, meta)
        let rv = lower_coerce(self, b, r, rt, @ir.TRawPtr, meta)
        let li = lower_coerce(self, b, lv, @ir.TRawPtr, ty_i64(), meta)
        let ri = lower_coerce(self, b, rv, @ir.TRawPtr, ty_i64(), meta)
        let out = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntSub, out, li, ri))
        return (out, ty_i64())
      } else if left_is_ptr && !right_is_ptr {
        let (l, lt) = self.lower_expr(b, env, bin.left, Some(@ir.TRawPtr))
        let (r, rt) = self.lower_expr(b, env, bin.right, Some(ty_i64()))
        let lv = lower_coerce(self, b, l, lt, @ir.TRawPtr, meta)
        let rv = lower_coerce(self, b, r, rt, ty_i64(), meta)
        let li = lower_coerce(self, b, lv, @ir.TRawPtr, ty_i64(), meta)
        let diff = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntSub, diff, li, rv))
        let out = lower_coerce(self, b, diff, ty_i64(), @ir.TRawPtr, meta)
        return (out, @ir.TRawPtr)
      }
      _ => ()
    }
  }
  let mut operand_ty = match inferred_left {
    Some(ty) => ty
    None => match inferred_right {
      Some(ty) => ty
      None => match expected {
        Some(@ir.TFloat(_) as ty) => ty
        Some(@ir.TInt(_, _) as ty) => ty
        _ => ty_i32()
      }
    }
  }
  let arithmetic_op = match bin.op {
    @sem.BinaryOp::Add | @sem.BinaryOp::Sub | @sem.BinaryOp::Mul |
    @sem.BinaryOp::Div | @sem.BinaryOp::Mod |
    @sem.BinaryOp::BitAnd | @sem.BinaryOp::BitOr |
    @sem.BinaryOp::BitXor | @sem.BinaryOp::Shl |
    @sem.BinaryOp::Shr => true
    _ => false
  }
  if arithmetic_op {
    let left_char = match inferred_left {
      Some(@ir.TChar) => true
      _ => false
    }
    let right_char = match inferred_right {
      Some(@ir.TChar) => true
      _ => false
    }
    if left_char || right_char {
      operand_ty = match (inferred_left, inferred_right) {
        (Some(@ir.TInt(_, _) as ty), _) => ty
        (_, Some(@ir.TInt(_, _) as ty)) => ty
        _ => ty_i32()
      }
    }
  }
  if bin.op == @sem.BinaryOp::Add {
    match (inferred_left, inferred_right) {
      (Some(@ir.TText), _) | (_, Some(@ir.TText)) => operand_ty = @ir.TText
      _ => ()
    }
  }
  let (l, lt) = self.lower_expr(b, env, bin.left, Some(operand_ty))
  let (r, rt) = self.lower_expr(b, env, bin.right, Some(operand_ty))
  if !ty_equal(lt, operand_ty) && ty_equal(lt, rt) {
    let coerced_ok = match (lt, operand_ty) {
      (@ir.TInt(_, _), @ir.TInt(_, _)) => true
      (@ir.TInt(_, _), @ir.TFloat(_)) => true
      (@ir.TFloat(_), @ir.TInt(_, _)) => true
      (@ir.TFloat(_), @ir.TFloat(_)) => true
      (@ir.TChar, @ir.TInt(_, _)) => true
      (@ir.TInt(_, _), @ir.TChar) => true
      (@ir.TBool, @ir.TInt(_, _)) => true
      _ => false
    }
    if !coerced_ok {
      operand_ty = lt
    }
  }
  let user_left_operand = lower_operator_type_is_user(operand_ty)
  let right_operand_ty = if user_left_operand &&
    (bin.op == @sem.BinaryOp::Shl || bin.op == @sem.BinaryOp::Shr) {
    ty_i32()
  } else {
    operand_ty
  }
  let lv = lower_coerce(self, b, l, lt, operand_ty, meta)
  let rv = lower_coerce(self, b, r, rt, right_operand_ty, meta)
  match self.lower_binary_user_compare(
    b, bin.op, lv, rv, operand_ty, meta,
  ) {
    Some(found) => return found
    None => ()
  }
  if user_left_operand {
    match lower_binary_operator_method_name(bin.op) {
      Some(method_name) => {
        let arg_tys : Array[Ty] = [operand_ty, right_operand_ty]
        match self.lower_user_operator_call(
          b, method_name, [lv, rv], arg_tys, operand_ty, operand_ty, meta,
        ) {
          Some(found) => return found
          None => ()
        }
      }
      None => ()
    }
  }
  if ty_equal(operand_ty, @ir.TText) {
    match bin.op {
      @sem.BinaryOp::Add => {
        let out = self.runtime_call(b, "运行库_文本连接", [lv, rv], @ir.TText, meta)
        return (out, @ir.TText)
      }
      @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
        let eq = self.runtime_call(b, "运行库_文本相等", [lv, rv], @ir.TBool, meta)
        if bin.op == @sem.BinaryOp::Ne {
          let out = b.new_value(@ir.TBool)
          b.emit(instr_bool_not(out, eq))
          return (out, @ir.TBool)
        }
        return (eq, @ir.TBool)
      }
      @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt | @sem.BinaryOp::Ge => {
        let cmp = self.runtime_call(b, "运行库_文本比较", [lv, rv], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(lower_pred_of(bin.op), out, cmp, zero))
        return (out, @ir.TBool)
      }
      _ => {
        self.report(meta, "文本不支持该二元运算。")
        return (self.bool_const(b, false), @ir.TBool)
      }
    }
  }
  if is_compare {
    let out = b.new_value(@ir.TBool)
    if ty_equal(operand_ty, @ir.TBool) {
      match bin.op {
        @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
          let both_true = b.new_value(@ir.TBool)
          b.emit(instr_bool_bin(@ir.BoolAnd, both_true, lv, rv))
          let nl = b.new_value(@ir.TBool)
          b.emit(instr_bool_not(nl, lv))
          let nr = b.new_value(@ir.TBool)
          b.emit(instr_bool_not(nr, rv))
          let both_false = b.new_value(@ir.TBool)
          b.emit(instr_bool_bin(@ir.BoolAnd, both_false, nl, nr))
          b.emit(instr_bool_bin(@ir.BoolOr, out, both_true, both_false))
          if bin.op == @sem.BinaryOp::Ne {
            let inv = b.new_value(@ir.TBool)
            b.emit(instr_bool_not(inv, out))
            return (inv, @ir.TBool)
          }
          return (out, @ir.TBool)
        }
        _ => {
          self.report(meta, "布尔值仅支持等于与不等于比较。")
          return (self.bool_const(b, false), @ir.TBool)
        }
      }
    }
    if ty_equal(operand_ty, @ir.TRawPtr) {
      let li = lower_coerce(self, b, lv, @ir.TRawPtr, ty_i64(), meta)
      let ri = lower_coerce(self, b, rv, @ir.TRawPtr, ty_i64(), meta)
      b.emit(instr_int_cmp(lower_pred_of(bin.op), out, li, ri))
      return (out, @ir.TBool)
    }
    match operand_ty {
      @ir.TFloat(@ir.F32) => {
        let lwide = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, lwide, lv))
        let rwide = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, rwide, rv))
        b.emit(instr_float_cmp(lower_pred_of(bin.op), out, lwide, rwide))
      }
      @ir.TFloat(_) => b.emit(instr_float_cmp(lower_pred_of(bin.op), out, lv, rv))
      @ir.TInt(_, _) => b.emit(instr_int_cmp(lower_pred_of(bin.op), out, lv, rv))
      @ir.TChar => b.emit(instr_int_cmp(lower_pred_of(bin.op), out, lv, rv))
      @ir.TOption(inner) => {
        match bin.op {
          @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
            let equal = self.lower_option_value_equal(b, lv, rv, inner, meta)
            if bin.op == @sem.BinaryOp::Ne {
              b.emit(instr_bool_not(out, equal))
              return (out, @ir.TBool)
            }
            return (equal, @ir.TBool)
          }
          _ => {
            self.report(meta, "可选值仅支持等于与不等于比较。")
            b.emit(instr_const_bool(out, false))
          }
        }
      }
      @ir.TStringView => {
        match bin.op {
          @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
            let eq = self.runtime_call(
              b, "运行库_文本视图相等", [lv, rv], @ir.TBool, meta,
            )
            if bin.op == @sem.BinaryOp::Ne {
              let inv = b.new_value(@ir.TBool)
              b.emit(instr_bool_not(inv, eq))
              return (inv, @ir.TBool)
            }
            return (eq, @ir.TBool)
          }
          @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt | @sem.BinaryOp::Ge => {
            let cmp = self.runtime_call(
              b, "运行库_文本视图比较", [lv, rv], ty_i32(), meta,
            )
            let zero = self.int_const(b, ty_i32(), 0L)
            b.emit(instr_int_cmp(lower_pred_of(bin.op), out, cmp, zero))
            return (out, @ir.TBool)
          }
          _ => {
            self.report(meta, "文本视图不支持该比较运算。")
            b.emit(instr_const_bool(out, false))
          }
        }
      }
      @ir.TBytesView => {
        match bin.op {
          @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
            let eq = self.runtime_call(
              b, "运行库_字节视图相等", [lv, rv], @ir.TBool, meta,
            )
            if bin.op == @sem.BinaryOp::Ne {
              let inv = b.new_value(@ir.TBool)
              b.emit(instr_bool_not(inv, eq))
              return (inv, @ir.TBool)
            }
            return (eq, @ir.TBool)
          }
          @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt | @sem.BinaryOp::Ge => {
            let cmp = self.runtime_call(
              b, "运行库_字节视图比较", [lv, rv], ty_i32(), meta,
            )
            let zero = self.int_const(b, ty_i32(), 0L)
            b.emit(instr_int_cmp(lower_pred_of(bin.op), out, cmp, zero))
            return (out, @ir.TBool)
          }
          _ => {
            self.report(meta, "字节视图不支持该比较运算。")
            b.emit(instr_const_bool(out, false))
          }
        }
      }
      @ir.TBytes => {
        match bin.op {
          @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
            let eq = self.runtime_call(b, "运行库_字节串相等", [lv, rv], @ir.TBool, meta)
            if bin.op == @sem.BinaryOp::Ne {
              let inv = b.new_value(@ir.TBool)
              b.emit(instr_bool_not(inv, eq))
              return (inv, @ir.TBool)
            }
            return (eq, @ir.TBool)
          }
          @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt | @sem.BinaryOp::Ge => {
            let cmp = self.runtime_call(b, "运行库_字节串比较", [lv, rv], ty_i32(), meta)
            let zero = self.int_const(b, ty_i32(), 0L)
            b.emit(instr_int_cmp(lower_pred_of(bin.op), out, cmp, zero))
            return (out, @ir.TBool)
          }
          _ => {
            self.report(meta, "字节串不支持该比较运算。")
            b.emit(instr_const_bool(out, false))
          }
        }
      }
      @ir.TError(_) | @ir.TStruct(_) | @ir.TEnum(_) | @ir.TArray(_) | @ir.TFixedArray(_, _) | @ir.TTable(_, _)
      | @ir.TMap(_, _) | @ir.TTuple(_) | @ir.TFunc(_, _, _) | @ir.TErrorResult(_, _) | @ir.TRefCell(_) => {
        match bin.op {
          @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
            let lp = lower_coerce(self, b, lv, operand_ty, @ir.TRawPtr, meta)
            let rp = lower_coerce(self, b, rv, operand_ty, @ir.TRawPtr, meta)
            let li = lower_coerce(self, b, lp, @ir.TRawPtr, ty_i64(), meta)
            let ri = lower_coerce(self, b, rp, @ir.TRawPtr, ty_i64(), meta)
            b.emit(instr_int_cmp(lower_pred_of(bin.op), out, li, ri))
          }
          _ => {
            self.report(meta, "引用类型仅支持等于与不等于比较。")
            b.emit(instr_const_bool(out, false))
          }
        }
      }
      _ => {
        self.report(meta, "不支持该类型比较。")
        b.emit(instr_const_bool(out, false))
      }
    }
    return (out, @ir.TBool)
  }
  if operand_ty is @ir.TArray(_) && bin.op == @sem.BinaryOp::Add {
    let raw = self.runtime_call(b, "运行库_数组汇合", [lv, rv], @ir.TRawPtr, meta)
    let out = lower_coerce(self, b, raw, @ir.TRawPtr, operand_ty, meta)
    return (out, operand_ty)
  }
  match operand_ty {
    @ir.TFloat(_) => {
      if bin.op == @sem.BinaryOp::Mod {
        let left = if operand_ty is @ir.TFloat(@ir.F32) {
          let wide = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, wide, lv))
          wide
        } else { lv }
        let right = if operand_ty is @ir.TFloat(@ir.F32) {
          let wide = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, wide, rv))
          wide
        } else { rv }
        let result = self.runtime_call(
          b, "运行库_数值取余", [left, right], ty_f64(), meta,
        )
        if operand_ty is @ir.TFloat(@ir.F32) {
          let narrow = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.FloatCast, narrow, result))
          return (narrow, operand_ty)
        }
        return (result, operand_ty)
      }
      let op = match bin.op {
        @sem.BinaryOp::Add => @ir.FloatAdd
        @sem.BinaryOp::Sub => @ir.FloatSub
        @sem.BinaryOp::Mul => @ir.FloatMul
        @sem.BinaryOp::Div => @ir.FloatDiv
        _ => {
          self.report(meta, "浮点不支持该运算。")
          @ir.FloatAdd
        }
      }
      if operand_ty is @ir.TFloat(@ir.F32) {
        let left = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, left, lv))
        let right = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, right, rv))
        let wide = b.new_value(ty_f64())
        b.emit(instr_float_bin(op, wide, left, right))
        let out = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.FloatCast, out, wide))
        return (out, operand_ty)
      }
      let out = b.new_value(operand_ty)
      b.emit(instr_float_bin(op, out, lv, rv))
      (out, operand_ty)
    }
    @ir.TInt(_, _) => {
      let op = match lower_binary_op_to_ir(bin.op) {
        Some(o) => o
        None => {
          self.report(meta, "不支持该整数运算。")
          @ir.IntAdd
        }
      }
      match op {
        @ir.IntDiv | @ir.IntRem =>
          self.guard_int_division(b, meta, lv, rv, operand_ty)
        @ir.IntShl | @ir.IntShr =>
          self.guard_shift_amount(b, meta, rv, operand_ty)
        _ => ()
      }
      let out = b.new_value(operand_ty)
      b.emit(instr_int_bin(op, out, lv, rv))
      (out, operand_ty)
    }
    _ => {
      self.report(meta, "二元运算需要整数、浮点或文本类型。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

///|
/// 取二元运算符对应的特质方法名。
fn lower_binary_operator_method_name(op : @sem.BinaryOp) -> String? {
  match op {
    @sem.BinaryOp::Add => Some("add")
    @sem.BinaryOp::Sub => Some("sub")
    @sem.BinaryOp::Mul => Some("mul")
    @sem.BinaryOp::Div => Some("div")
    @sem.BinaryOp::Mod => Some("mod")
    @sem.BinaryOp::BitAnd => Some("land")
    @sem.BinaryOp::BitOr => Some("lor")
    @sem.BinaryOp::BitXor => Some("lxor")
    @sem.BinaryOp::Shl => Some("shl")
    @sem.BinaryOp::Shr => Some("shr")
    _ => None
  }
}

///|
/// 判断中间表示类型是否可能携带用户定义的方法实现，避免抢占整数/浮点/文本等内建运算。
fn lower_operator_type_is_user(ty : Ty) -> Bool {
  match ty {
    @ir.TStruct(_) | @ir.TEnum(_) => true
    @ir.TError(Some(_)) => true
    @ir.TTuple(_) => true
    _ => false
  }
}

///|
/// 比较两个可选值是否相等：均无值为真，仅一侧有值为假，均有值时比较载荷。
fn LowerCtx::lower_option_value_equal(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
  inner : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let left_none = self.lower_error_flag(b, left, meta)
  let right_none = self.lower_error_flag(b, right, meta)
  let both_none = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, both_none, left_none, right_none))
  let left_present = b.new_value(@ir.TBool)
  b.emit(instr_bool_not(left_present, left_none))
  let right_present = b.new_value(@ir.TBool)
  b.emit(instr_bool_not(right_present, right_none))
  let both_present = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, both_present, left_present, right_present))
  let slot = b.add_slot(self.fresh("可选相等结果"), @ir.TBool, true, false)
  let false_value = self.bool_const(b, false)
  b.emit(instr_slot_write(slot, false_value))
  let some_block = b.add_block(b.fresh_label("可选均有"))
  let done_block = b.add_block(b.fresh_label("可选相等合"))
  b.emit(instr_cond_jump(both_present, some_block, [], done_block, []))
  b.set_block(some_block)
  let left_inner = b.new_value(inner)
  b.emit(instr_unwrap_normal(left_inner, left))
  let right_inner = b.new_value(inner)
  b.emit(instr_unwrap_normal(right_inner, right))
  let inner_equal = self.lower_scalar_equal(
    b, left_inner, right_inner, inner, meta,
  )
  b.emit(instr_slot_write(slot, inner_equal))
  b.emit(instr_jump(done_block, []))
  b.set_block(done_block)
  let some_equal = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(some_equal, slot))
  let result = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolOr, result, both_none, some_equal))
  result
}

///|
/// 构造类型对应实现方法键的候选名（短名、全名与原位类型键）。
fn LowerCtx::lower_operator_type_candidates(self : LowerCtx, ty : Ty) -> Array[String] {
  let candidates = lower_impl_key_candidates(ty)
  match ty {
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
    @ir.TTuple(items) => candidates.push("Tuple" + items.length().to_string())
    _ => ()
  }
  candidates
}

///|
/// 在具体类型实现或跨包链接签名中查找并调用运算符对应的特质方法。
fn LowerCtx::lower_user_operator_call(
  self : LowerCtx,
  b : FuncBuilder,
  method_name : String,
  args : Array[@ir.ValueId],
  arg_tys : Array[Ty],
  operand_ty : Ty,
  result_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  let candidates = self.lower_operator_type_candidates(operand_ty)
  for key in candidates {
    match self.impl_methods.get(key + "::" + method_name) {
      Some(symbol) => match self.find_sig(symbol) {
        Some(sig) =>
          return Some(
            self.call_named(b, sig.name, args, arg_tys, meta, Some(result_ty)),
          )
        None => ()
      }
      None => ()
    }
  }
  for key in candidates {
    let mut linked_key = ""
    if self.type_context_package.length() > 0 {
      let preferred = self.type_context_package + "::#impl:" + key + "::" +
        method_name
      if self.linked_signatures.get(preferred) is Some(_) {
        linked_key = preferred
      }
    }
    if linked_key.length() == 0 {
      let suffix = "::#impl:" + key + "::" + method_name
      for candidate in self.linked_signatures.keys() {
        if linked_key.length() == 0 && @pub.text_ends_with(candidate, suffix) {
          linked_key = candidate
        }
      }
    }
    if linked_key.length() > 0 {
      match self.linked_signatures.get(linked_key) {
        Some(decl) =>
          return Some(
            self.call_linked_values(
              b, linked_key, decl, args, arg_tys, result_ty, meta,
            ),
          )
        None => ()
      }
    }
  }
  None
}

fn LowerCtx::lower_binary_user_compare(
  self : LowerCtx,
  b : FuncBuilder,
  op : @sem.BinaryOp,
  left : @ir.ValueId,
  right : @ir.ValueId,
  operand_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  let method_name = match op {
    @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => "equal"
    @sem.BinaryOp::Lt | @sem.BinaryOp::Le | @sem.BinaryOp::Gt |
    @sem.BinaryOp::Ge => "compare"
    _ => return None
  }
  match operand_ty {
    @ir.TStruct(_) | @ir.TEnum(_) => ()
    _ => return None
  }
  let compare_result_ty : Ty = if method_name == "equal" { @ir.TBool } else { ty_i32() }
  let result = match self.lower_user_operator_call(
    b, method_name, [left, right], [operand_ty, operand_ty],
    operand_ty, compare_result_ty, meta,
  ) {
    Some(found) => found.0
    None => match self.generic_type_origin(operand_ty) {
      Some((base, type_args)) => {
        let key = base + "::" + method_name
        if self.generic_sources.get(key) is Some(_) {
          match self.specialize_generic_method(
            key, method_name, type_args, operand_ty, meta,
          ) {
            Some(sig) => self.call_named(
              b, sig.name, [left, right], [operand_ty, operand_ty], meta, None,
            ).0
            None => return None
          }
        } else {
          return None
        }
      }
      None => return None
    }
  }
  match method_name {
    "equal" => match op {
      @sem.BinaryOp::Ne => {
        let inv = b.new_value(@ir.TBool)
        b.emit(instr_bool_not(inv, result))
        Some((inv, @ir.TBool))
      }
      _ => Some((result, @ir.TBool))
    }
    _ => {
      let predicate = match op {
        @sem.BinaryOp::Lt => @ir.PLess
        @sem.BinaryOp::Le => @ir.PLessEqual
        @sem.BinaryOp::Gt => @ir.PGreater
        _ => @ir.PGreaterEqual
      }
      let zero = self.int_const(b, ty_i32(), 0L)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(predicate, out, result, zero))
      Some((out, @ir.TBool))
    }
  }
}

fn LowerCtx::lower_unary(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  un : @sem.UnaryExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let (v, ty) = self.lower_expr(b, env, un.operand, expected)
  if ty_equal(ty, @ir.TAny) {
    return self.lower_any_unary(b, env, un, expected, meta)
  }
  match un.op {
    @sem.UnaryOp::Pos => (v, ty)
    @sem.UnaryOp::Not => {
      let bv = lower_coerce(self, b, v, ty, @ir.TBool, meta)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(out, bv))
      (out, @ir.TBool)
    }
    @sem.UnaryOp::Neg => match ty {
      @ir.TInt(_, _) => {
        let out = b.new_value(ty)
        b.emit(instr_int_neg(out, v))
        (out, ty)
      }
      @ir.TFloat(_) => {
        let out = b.new_value(ty)
        b.emit(instr_float_neg(out, v))
        (out, ty)
      }
      _ => if lower_operator_type_is_user(ty) {
        match self.lower_user_operator_call(
          b, "neg", [v], [ty], ty, ty, meta,
        ) {
          Some(found) => found
          None => {
            self.report(meta, "取负需要整数或浮点类型。")
            (v, ty)
          }
        }
      } else {
        self.report(meta, "取负需要整数或浮点类型。")
        (v, ty)
      }
    }
    @sem.UnaryOp::BitNot => match ty {
      @ir.TInt(_, _) => {
        let minus_one = self.int_const(b, ty, -1L)
        let out = b.new_value(ty)
        b.emit(instr_int_bin(@ir.IntXor, out, v, minus_one))
        (out, ty)
      }
      _ => {
        self.report(meta, "按位取反需要整数类型。")
        (v, ty)
      }
    }
  }
}
