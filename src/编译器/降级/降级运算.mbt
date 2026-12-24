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
  if bin.op == @sem.BinaryOp::And || bin.op == @sem.BinaryOp::Or {
    let (l, lt) = self.lower_expr(b, env, bin.left, Some(@ir.TBool))
    let (r, rt) = self.lower_expr(b, env, bin.right, Some(@ir.TBool))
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
  let lv = lower_coerce(self, b, l, lt, operand_ty, meta)
  let rv = lower_coerce(self, b, r, rt, operand_ty, meta)
  match self.lower_binary_user_compare(
    b, bin.op, lv, rv, operand_ty, meta,
  ) {
    Some(found) => return found
    None => ()
  }
  if bin.op == @sem.BinaryOp::Add {
    let type_key = match operand_ty {
      @ir.TStruct(id) => self.struct_name_of(id)
      @ir.TEnum(id) => self.enum_name_of(id)
      _ => ""
    }
    if type_key.length() > 0 {
      match self.impl_methods.get(type_key + "::add") {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let result = self.call_named(
              b, sig.name, [lv, rv], [operand_ty, operand_ty], meta, Some(operand_ty),
            )
            return result
          }
          None => ()
        }
        None => ()
      }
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
    if ty_equal(operand_ty, @ir.TRawView) {
      // 裸指针相等按描述符、偏移与长度比较，而不是视图对象地址。
      match bin.op {
        @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
          let eq = self.runtime_call(b, "运行库_指针相等", [lv, rv], @ir.TBool, meta)
          if bin.op == @sem.BinaryOp::Ne {
            let inv = b.new_value(@ir.TBool)
            b.emit(instr_bool_not(inv, eq))
            return (inv, @ir.TBool)
          }
          return (eq, @ir.TBool)
        }
        _ => {
          self.report(meta, "裸指针仅支持等于与不等于比较。")
          return (self.bool_const(b, false), @ir.TBool)
        }
      }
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
  let type_key = match operand_ty {
    @ir.TStruct(id) => self.struct_name_of(id)
    @ir.TEnum(id) => self.enum_name_of(id)
    _ => return None
  }
  let sig = match self.impl_methods.get(type_key + "::" + method_name) {
    Some(symbol) => match self.find_sig(symbol) {
      Some(found) => found
      None => return None
    }
    None => match self.generic_type_origin(operand_ty) {
      Some((base, type_args)) => {
        let key = base + "::" + method_name
        if self.generic_sources.get(key) is Some(_) {
          match self.specialize_generic_method(
            key, method_name, type_args, operand_ty, meta,
          ) {
            Some(found) => found
            None => return None
          }
        } else {
          return None
        }
      }
      None => return None
    }
  }
  let result = self.call_named(
    b, sig.name, [left, right], [operand_ty, operand_ty], meta, None,
  )
  match method_name {
    "equal" => match op {
      @sem.BinaryOp::Ne => {
        let inv = b.new_value(@ir.TBool)
        b.emit(instr_bool_not(inv, result.0))
        Some((inv, @ir.TBool))
      }
      _ => Some(result)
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
      b.emit(instr_int_cmp(predicate, out, result.0, zero))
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
      _ => {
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
