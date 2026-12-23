fn LowerCtx::bool_const(self : LowerCtx, b : FuncBuilder, value : Bool) -> Int {
  let r = b.new_value(@ir.TBool)
  b.emit(instr_const_bool(r, value))
  r
}

fn LowerCtx::int_const(self : LowerCtx, b : FuncBuilder, ty : Ty, value : Int64) -> Int {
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
) -> (Int, Ty) {
  if bin.op == @sem.BinaryOp::And || bin.op == @sem.BinaryOp::Or {
    let (l, lt) = self.lower_expr(b, env, bin.left, Some(@ir.TBool))
    let (r, rt) = self.lower_expr(b, env, bin.right, Some(@ir.TBool))
    let lv = lower_coerce(self, b, l, lt, @ir.TBool, meta)
    let rv = lower_coerce(self, b, r, rt, @ir.TBool, meta)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_bin(if bin.op == @sem.BinaryOp::And { @ir.BoolAnd } else { @ir.BoolOr }, out, lv, rv))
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
        b.emit(instr_bin(@ir.IntAdd, sum, li, rv))
        let out = lower_coerce(self, b, sum, ty_i64(), @ir.TRawPtr, meta)
        return (out, @ir.TRawPtr)
      } else if right_is_ptr && !left_is_ptr {
        let (l, lt) = self.lower_expr(b, env, bin.left, Some(ty_i64()))
        let (r, rt) = self.lower_expr(b, env, bin.right, Some(@ir.TRawPtr))
        let lv = lower_coerce(self, b, l, lt, ty_i64(), meta)
        let rv = lower_coerce(self, b, r, rt, @ir.TRawPtr, meta)
        let ri = lower_coerce(self, b, rv, @ir.TRawPtr, ty_i64(), meta)
        let sum = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntAdd, sum, lv, ri))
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
        b.emit(instr_bin(@ir.IntSub, out, li, ri))
        return (out, ty_i64())
      } else if left_is_ptr && !right_is_ptr {
        let (l, lt) = self.lower_expr(b, env, bin.left, Some(@ir.TRawPtr))
        let (r, rt) = self.lower_expr(b, env, bin.right, Some(ty_i64()))
        let lv = lower_coerce(self, b, l, lt, @ir.TRawPtr, meta)
        let rv = lower_coerce(self, b, r, rt, ty_i64(), meta)
        let li = lower_coerce(self, b, lv, @ir.TRawPtr, ty_i64(), meta)
        let diff = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntSub, diff, li, rv))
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
          b.emit(instr_unary(@ir.BoolNot, out, eq))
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
          b.emit(instr_bin(@ir.BoolAnd, both_true, lv, rv))
          let nl = b.new_value(@ir.TBool)
          b.emit(instr_unary(@ir.BoolNot, nl, lv))
          let nr = b.new_value(@ir.TBool)
          b.emit(instr_unary(@ir.BoolNot, nr, rv))
          let both_false = b.new_value(@ir.TBool)
          b.emit(instr_bin(@ir.BoolAnd, both_false, nl, nr))
          b.emit(instr_bin(@ir.BoolOr, out, both_true, both_false))
          if bin.op == @sem.BinaryOp::Ne {
            let inv = b.new_value(@ir.TBool)
            b.emit(instr_unary(@ir.BoolNot, inv, out))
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
        b.emit(instr_convert(@ir.FloatCast, lwide, lv, true))
        let rwide = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, rwide, rv, true))
        b.emit(instr_float_cmp(lower_pred_of(bin.op), out, lwide, rwide))
      }
      @ir.TFloat(_) => b.emit(instr_float_cmp(lower_pred_of(bin.op), out, lv, rv))
      @ir.TInt(_, _) => b.emit(instr_int_cmp(lower_pred_of(bin.op), out, lv, rv))
      @ir.TChar => b.emit(instr_int_cmp(lower_pred_of(bin.op), out, lv, rv))
      @ir.TBytes => {
        match bin.op {
          @sem.BinaryOp::Eq | @sem.BinaryOp::Ne => {
            let eq = self.runtime_call(b, "运行库_字节串相等", [lv, rv], @ir.TBool, meta)
            if bin.op == @sem.BinaryOp::Ne {
              let inv = b.new_value(@ir.TBool)
              b.emit(instr_unary(@ir.BoolNot, inv, eq))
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
      | @ir.TMap(_, _) | @ir.TTuple(_) | @ir.TFunc(_, _, _) | @ir.TErrorResult(_, _) | @ir.TRef(_) => {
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
          b.emit(instr_convert(@ir.FloatCast, wide, lv, true))
          wide
        } else { lv }
        let right = if operand_ty is @ir.TFloat(@ir.F32) {
          let wide = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, wide, rv, true))
          wide
        } else { rv }
        let result = self.runtime_call(
          b, "运行库_数值取余", [left, right], ty_f64(), meta,
        )
        if operand_ty is @ir.TFloat(@ir.F32) {
          let narrow = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.FloatCast, narrow, result, true))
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
        b.emit(instr_convert(@ir.FloatCast, left, lv, true))
        let right = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, right, rv, true))
        let wide = b.new_value(ty_f64())
        b.emit(instr_bin(op, wide, left, right))
        let out = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.FloatCast, out, wide, true))
        return (out, operand_ty)
      }
      let out = b.new_value(operand_ty)
      b.emit(instr_bin(op, out, lv, rv))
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
      let out = b.new_value(operand_ty)
      b.emit(instr_bin(op, out, lv, rv))
      (out, operand_ty)
    }
    _ => {
      self.report(meta, "二元运算需要整数、浮点或文本类型。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

fn function_ref_name(inner : @sem.Expr) -> String {
  match inner.kind {
    @sem.ExprKind::Var(name) => name
    @sem.ExprKind::Member(member) => {
      let head = function_ref_name(member.object)
      if head.length() > 0 {
        head + "::" + member.member_name
      } else {
        member.member_name
      }
    }
    _ => ""
  }
}

///|
/// 将函数名转换为值函数对象，供函数类型参数传递与间接调用。
fn LowerCtx::lower_function_value(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  let (ps, ret, errors) = match func_ty {
    @ir.TFunc(params, ret_ty, errs) => (params, ret_ty, errs)
    _ => {
      self.report(meta, "函数值需要函数类型。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  if errors.length() > 0 {
    self.report(meta, "带错误效应的函数值暂不支持间接调用。")
    return (lower_default_value(self, b, func_ty, meta), func_ty)
  }
  let wrapper_name = self.fresh("函数值包装:")
  let wb = new_func_builder(wrapper_name, "sunlot_" + wrapper_name, @ir.CInternal)
  wb.set_return_type(ret)
  ignore(wb.add_param("环境", @ir.TRawPtr))
  let wrapper_env : Array[LowerVar] = []
  let wrapper_param_vals : Array[Int] = []
  let wrapper_param_tys : Array[Ty] = []
  for i in 0..<ps.length() {
    let pname = "参数" + i.to_string()
    let slot = wb.add_param(pname, ps[i])
    wrapper_env.push({ name: pname, slot, ty: ps[i], mutable: false })
    let v = wb.new_value(ps[i])
    wb.emit(instr_slot_read(v, slot))
    wrapper_param_vals.push(v)
    wrapper_param_tys.push(ps[i])
  }
  let mut produced = false
  match @builtin.resolve_builtin_function(name) {
    Some(func) => {
      let args : Array[@sem.Expr] = []
      for i in 0..<ps.length() {
        args.push({ kind: @sem.ExprKind::Var("参数" + i.to_string()), meta })
      }
      let (value, value_ty) = self.lower_semantic_builtin(
        wb, wrapper_env, func, args, meta, Some(ret),
      )
      if !wb.current_terminated() {
        if ty_equal(ret, @ir.TUnit) {
          wb.emit(instr_return_unit())
        } else {
          let coerced = lower_coerce(self, wb, value, value_ty, ret, meta)
          wb.emit(instr_return(coerced))
        }
      }
      produced = true
    }
    None => ()
  }
  if !produced {
    match self.find_sig(name) {
      Some(target) => {
        let result = self.call_named(
          wb, target.name, wrapper_param_vals, wrapper_param_tys, meta, Some(ret),
        )
        if !wb.current_terminated() {
          if ty_equal(ret, @ir.TUnit) {
            wb.emit(instr_return_unit())
          } else {
            wb.emit(instr_return(result.0))
          }
        }
        produced = true
      }
      None => ()
    }
  }
  if !produced {
    self.report(meta, "找不到函数值目标“" + name + "”。")
    return (lower_default_value(self, b, func_ty, meta), func_ty)
  }
  let wrapper_idx = self.module.add_function(wb.finish())
  let all_params : Array[Ty] = [@ir.TRawPtr]
  for pty in ps {
    all_params.push(pty)
  }
  self.funcs[wrapper_name] = {
    name: wrapper_name,
    index: wrapper_idx,
    params: all_params,
    ret,
    fallible: false,
    errors: [],
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: [],
  }
  let env_zero = lower_default_value(self, b, @ir.TRawPtr, meta)
  let result = b.new_value(func_ty)
  b.emit(instr_closure_new(result, wrapper_idx, env_zero))
  (result, func_ty)
}

fn LowerCtx::lower_indirect_value_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  callee_val : Int,
  callee_ty : Ty,
) -> (Int, Ty) {
  let (ps, ret, errors) = match callee_ty {
    @ir.TFunc(params, ret_ty, errs) => (params, ret_ty, errs)
    _ => return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  if errors.length() > 0 {
    self.report(meta, "带错误效应的函数值暂不支持间接调用。")
    return (lower_default_value(self, b, ret, meta), ret)
  }
  let values : Array[Int] = []
  for i in 0..<call.args.length() {
    let expected_ty = if i < ps.length() { Some(ps[i]) } else { None }
    let (v, vt) = self.lower_expr(b, env, call.args[i], expected_ty)
    let coerced = if i < ps.length() {
      lower_coerce(self, b, v, vt, ps[i], meta)
    } else {
      v
    }
    values.push(coerced)
  }
  let result = if ty_equal(ret, @ir.TUnit) {
    -1
  } else {
    b.new_value(ret)
  }
  b.emit(instr_call_indirect(callee_val, values, result))
  if ty_equal(ret, @ir.TUnit) {
    (-1, @ir.TUnit)
  } else {
    (result, ret)
  }
}

fn LowerCtx::lower_function_value_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  callee_ty : Ty,
) -> (Int, Ty) {
  let callee_name = match call.callee.kind {
    @sem.ExprKind::Var(name) => name
    _ => ""
  }
  let callee_item = match find_lower_var(env, callee_name) {
    Some((_, item)) => Some(item)
    None => None
  }
  let item = match callee_item {
    Some(found) => found
    None => {
      let ret = match callee_ty {
        @ir.TFunc(_, ret_ty, _) => ret_ty
        _ => @ir.TRawPtr
      }
      self.report(meta, "函数值“" + callee_name + "”不在当前作用域。")
      return (lower_default_value(self, b, ret, meta), ret)
    }
  }
  let (callee_val, _) = self.read_lower_var(b, item, meta)
  self.lower_indirect_value_call(b, env, call, meta, callee_val, callee_ty)
}

fn LowerCtx::lower_binary_user_compare(
  self : LowerCtx,
  b : FuncBuilder,
  op : @sem.BinaryOp,
  left : Int,
  right : Int,
  operand_ty : Ty,
  meta : @sem.NodeMeta,
) -> (Int, Ty)? {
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
        b.emit(instr_unary(@ir.BoolNot, inv, result.0))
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
) -> (Int, Ty) {
  let (v, ty) = self.lower_expr(b, env, un.operand, expected)
  match un.op {
    @sem.UnaryOp::Pos => (v, ty)
    @sem.UnaryOp::Not => {
      let bv = lower_coerce(self, b, v, ty, @ir.TBool, meta)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_unary(@ir.BoolNot, out, bv))
      (out, @ir.TBool)
    }
    @sem.UnaryOp::Neg => match ty {
      @ir.TInt(_, _) => {
        let out = b.new_value(ty)
        b.emit(instr_unary(@ir.IntNeg, out, v))
        (out, ty)
      }
      @ir.TFloat(_) => {
        let out = b.new_value(ty)
        b.emit(instr_unary(@ir.FloatNeg, out, v))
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
        b.emit(instr_bin(@ir.IntXor, out, v, minus_one))
        (out, ty)
      }
      _ => {
        self.report(meta, "按位取反需要整数类型。")
        (v, ty)
      }
    }
  }
}

fn LowerCtx::resolve_package_target(self : LowerCtx, alias : String) -> String? {
  match self.package_aliases.get(alias) {
    Some(target) => Some(target)
    None => if alias == "env" { Some("moonbitlang/core/env") } else { None }
  }
}

fn LowerCtx::resolve_package_member(
  self : LowerCtx,
  alias : String,
  member : String,
) -> String {
  match self.package_member_aliases.get(alias + "::" + member) {
    Some(actual) => actual
    None => member
  }
}

/// 把 moonbitlang/core 包限定成员映射到内建原语对应的运行库函数。
fn core_package_runtime_function(pkg_path : String, member : String) -> String? {
  match pkg_path {
    "moonbitlang/core/env" =>
      if member == "exit" || member == "退出" {
        Some("退出")
      } else {
        None
      }
    "moonbitlang/core/string" => match member {
      "length" => Some("运行库_文本长度")
      "get" | "at" | "unsafe_get" => Some("运行库_文本取码元")
      "add" | "concat" => Some("运行库_文本连接")
      "equal" | "eq" => Some("运行库_文本相等")
      "compare" => Some("运行库_文本比较")
      "substring" => Some("运行库_文本切片")
      "view" | "clamped_view" => Some("运行库_文本视图构造")
      _ => None
    }
    "moonbitlang/core/bytes" => match member {
      "length" => Some("运行库_字节串长度")
      "get" | "at" | "unsafe_get" => Some("运行库_字节串取字节")
      "make" | "new" => Some("运行库_字节串新建")
      "equal" | "eq" => Some("运行库_字节串相等")
      "compare" => Some("运行库_字节串比较")
      "view" | "clamped_view" => Some("运行库_字节视图构造")
      _ => None
    }
    "moonbitlang/core/array" => match member {
      "length" => Some("运行库_数组长度")
      "get" | "unsafe_get" => Some("运行库_数组取")
      "set" | "unsafe_set" => Some("运行库_数组置")
      "make" | "new" => Some("运行库_数组分配")
      "view" | "clamped_view" => Some("运行库_数组视图构造")
      "rev_iter" => Some("运行库_创建数组迭代器")
      _ => None
    }
    "moonbitlang/core/fixedarray" => match member {
      "length" => Some("运行库_定长数组长度")
      "get" | "unsafe_get" => Some("运行库_定长数组取")
      "set" | "unsafe_set" => Some("运行库_定长数组置")
      "make" | "make_uninit" => Some("运行库_定长数组新建")
      "copy" => Some("运行库_定长数组复制")
      "fill" => Some("运行库_定长数组填充")
      _ => None
    }
    "moonbitlang/core/arrayview" | "moonbitlang/core/mutarrayview"
    | "moonbitlang/core/readonlyarray" => match member {
      "length" => Some("运行库_数组视图长度")
      "get" | "unsafe_get" => Some("运行库_数组视图取")
      "set" | "unsafe_set" => Some("运行库_数组视图置")
      "view" | "clamped_view" => Some("运行库_数组视图构造")
      "buf" => Some("运行库_视图持有缓冲")
      _ => None
    }
    "moonbitlang/core/builtin" => match member {
      "abort" => Some("运行库_中止")
      "panic" => Some("运行库_恐慌")
      "eprintln" => Some("写出错误文本")
      _ => None
    }
    _ => None
  }
}

fn LowerCtx::lower_runtime_call_checked(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  runtime_name : String,
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  let sig = match self.find_sig(runtime_name) {
    Some(s) => s
    None => {
      self.report(meta, "包限定调用映射到运行库函数“" + runtime_name + "”，但当前模块缺少该运行库函数。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  if args.length() != sig.params.length() {
    self.report(
      meta,
      "包限定调用映射到运行库函数“" + runtime_name + "”需要 " +
      sig.params.length().to_string() + " 个实参，实际为 " + args.length().to_string() + "。",
    )
    return (lower_default_value(self, b, sig.ret, meta), sig.ret)
  }
  let values : Array[Int] = []
  for i in 0..<args.length() {
    let (v, vt) = self.lower_expr(b, env, args[i], Some(sig.params[i]))
    values.push(lower_coerce(self, b, v, vt, sig.params[i], meta))
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) { -1 } else { b.new_value(sig.ret) }
  b.emit(instr_call(sig.index, values, result))
  (result, sig.ret)
}

///|
/// 为已编译源码包的函数创建链接桩并返回调用结果。
///|
/// 按标签查找链接函数参数下标。
fn linked_param_index_by_label(
  labels : Array[String?],
  name : String,
) -> Int {
  for index, label in labels {
    match label {
      Some(found) => if found == name {
        return index
      }
      None => ()
    }
  }
  -1
}

///|
/// 为省略的默认参数生成字面量值。
fn LowerCtx::lower_linked_default(
  self : LowerCtx,
  b : FuncBuilder,
  value : @sem.LinkedDefaultValue,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  match value {
    @sem.LinkedDefaultValue::Unit => -1
    @sem.LinkedDefaultValue::Bool(flag) => {
      let result = b.new_value(@ir.TBool)
      b.emit(instr_const_bool(result, flag))
      result
    }
    @sem.LinkedDefaultValue::Int(number) => {
      let result = b.new_value(ty)
      b.emit(instr_const_int(result, number))
      result
    }
    @sem.LinkedDefaultValue::Float(number) => {
      let result = b.new_value(ty)
      b.emit(instr_const_float(result, number))
      result
    }
    @sem.LinkedDefaultValue::Text(text) => {
      let index = self.module.add_constant(@ir.CText(text))
      let result = b.new_value(@ir.TText)
      b.emit(instr_const_text(result, index))
      result
    }
  }
}

///|
/// 为泛型源码函数按具体类型实参生成单态函数。
fn LowerCtx::specialize_generic_function(
  self : LowerCtx,
  key : String,
  type_args : Array[Ty],
  meta : @sem.NodeMeta,
) -> LowerSig? {
  let item = match self.generic_sources.get(key) {
    Some(found) => found
    None => return None
  }
  let decl = match item.kind {
    @sem.TopItemKind::Function(found) => found
    _ => return None
  }
  if decl.type_params.length() == 0 {
    return None
  }
  if decl.type_params.length() != type_args.length() {
    self.report(
      meta,
      "泛型函数“" + key + "”需要 " + decl.type_params.length().to_string() +
      " 个类型实参，实际为 " + type_args.length().to_string() + " 个。",
    )
    return None
  }
  let mut suffix = key
  for ty in type_args {
    suffix = suffix + "|" + ty_name(ty)
  }
  match self.specialized_functions.get(suffix) {
    Some(existing) => return self.find_sig(existing)
    None => ()
  }
  let spec_name = self.fresh("__单态:")
  let saved_spec = self.specialization_types
  let saved_generic = self.generic_params
  let saved_current = self.current_function_name
  let next_spec : Map[String, Ty] = Map([])
  for i in 0..<decl.type_params.length() {
    next_spec[decl.type_params[i].name] = type_args[i]
  }
  self.specialization_types = next_spec
  self.generic_params = Map([])
  let (ret, params) = self.resolve_decl_type(decl)
  let (fallible, errors) = self.decl_effect_info(decl)
  let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
  let stub = { ..new_function(spec_name, "sunlot_" + spec_name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
  for i in 0..<params.length() {
    let pname = if i < decl.params.length() { decl.params[i].name } else { "参数" + i.to_string() }
    stub.params.push({ name: pname, slot: i, ty: params[i] })
  }
  let index = self.module.add_function(stub)
  let sig : LowerSig = {
    name: spec_name,
    index,
    params,
    ret,
    fallible,
    errors,
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: lower_param_specs(decl.params),
  }
  self.funcs[spec_name] = sig
  self.specialized_functions[suffix] = spec_name
  let specialized_decl = { ..decl, name: spec_name }
  let saved_ignore = self.ignore_checked_metadata
  self.ignore_checked_metadata = true
  self.lower_function_impl(specialized_decl, sig)
  self.ignore_checked_metadata = saved_ignore
  self.specialization_types = saved_spec
  self.generic_params = saved_generic
  self.current_function_name = saved_current
  Some(sig)
}

fn base_of_method_key(key : String) -> String {
  let chars = key.to_array()
  let mut cut = chars.length()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  String::from_array(chars[0:cut])
}

///|
/// 为泛型实现方法按具体类型实参生成单态函数。
fn LowerCtx::specialize_generic_method(
  self : LowerCtx,
  key : String,
  method_name : String,
  type_args : Array[Ty],
  receiver_ty : Ty,
  meta : @sem.NodeMeta,
) -> LowerSig? {
  let item = match self.generic_sources.get(key) {
    Some(found) => found
    None => return None
  }
  let impl_decl = match item.kind {
    @sem.TopItemKind::Impl(found) => found
    _ => return None
  }
  let mut found_method : @sem.FunctionDecl? = None
  for method in impl_decl.methods {
    if method.name == method_name {
      found_method = Some(method)
    }
  }
  let method = match found_method {
    Some(found) => found
    None => return None
  }
  let impl_type_params = if impl_decl.type_params.length() > 0 {
    impl_decl.type_params
  } else {
    method.type_params
  }
  if impl_type_params.length() != type_args.length() {
    self.report(
      meta,
      "泛型实现方法“" + method_name + "”需要 " +
      impl_type_params.length().to_string() + " 个类型实参，实际为 " +
      type_args.length().to_string() + " 个。",
    )
    return None
  }
  let mut suffix = key
  for ty in type_args {
    suffix = suffix + "|" + ty_name(ty)
  }
  match self.specialized_functions.get(suffix) {
    Some(existing) => return self.find_sig(existing)
    None => ()
  }
  let spec_name = self.fresh("__单态方法:")
  let saved_spec = self.specialization_types
  let saved_generic = self.generic_params
  let saved_current = self.current_function_name
  let next_spec : Map[String, Ty] = Map([])
  for i in 0..<impl_type_params.length() {
    next_spec[impl_type_params[i].name] = type_args[i]
  }
  self.specialization_types = next_spec
  self.generic_params = Map([])
  self.type_context_package = canonical_package_of(base_of_method_key(key))
  let bound = lower_bind_impl_self(method, impl_decl.for_type)
  let trait_method : @sem.MethodSig? = match impl_decl.trait_type {
    Some(trait_te) => match trait_te.kind {
      @sem.TypeKind::Named(trait_name, _, _) =>
        self.trait_methods.get(trait_name + "::" + method_name)
      _ => None
    }
    None => None
  }
  let mut bound = bound
  match trait_method {
    Some(tm) => if bound.effect is None && tm.effect is Some(_) {
      bound = { ..bound, effect: tm.effect }
    }
    None => ()
  }
  let params : Array[Ty] = []
  for index in 0..<bound.params.length() {
    let param = bound.params[index]
    let ty = match param.type_expr {
      Some(te) => self.resolve_type(te)
      None => match trait_method {
        Some(tm) if index < tm.params.length() => match tm.params[index].type_expr {
          Some(te) => self.resolve_type(lower_subst_self_type(te, impl_decl.for_type))
          None => if index == 0 { receiver_ty } else { @ir.TRawPtr }
        }
        _ => if index == 0 { receiver_ty } else { @ir.TRawPtr }
      }
    }
    params.push(ty)
  }
  let ret = match bound.return_type {
    Some(te) => self.resolve_type(te)
    None => match trait_method {
      Some(tm) => match tm.return_type {
        Some(te) => self.resolve_type(lower_subst_self_type(te, impl_decl.for_type))
        None => {
          self.report(
            meta,
            "泛型实现方法“" + method_name + "”缺少显式返回类型，无法完成单态化。",
          )
          self.specialization_types = saved_spec
          self.generic_params = saved_generic
          self.current_function_name = saved_current
          return None
        }
      }
      None => {
        self.report(
          meta,
          "泛型实现方法“" + method_name + "”缺少显式返回类型，无法完成单态化。",
        )
        self.specialization_types = saved_spec
        self.generic_params = saved_generic
        self.current_function_name = saved_current
        return None
      }
    }
  }
  let (fallible, errors) = self.decl_effect_info(bound)
  let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
  let stub = { ..new_function(spec_name, "sunlot_" + spec_name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
  for i in 0..<params.length() {
    let pname = if i < bound.params.length() { bound.params[i].name } else { "参数" + i.to_string() }
    stub.params.push({ name: pname, slot: i, ty: params[i] })
  }
  let index = self.module.add_function(stub)
  let sig : LowerSig = {
    name: spec_name,
    index,
    params,
    ret,
    fallible,
    errors,
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: lower_param_specs(bound.params),
  }
  self.funcs[spec_name] = sig
  self.specialized_functions[suffix] = spec_name
  let specialized_decl = { ..bound, name: spec_name }
  let saved_ignore = self.ignore_checked_metadata
  self.ignore_checked_metadata = true
  self.lower_function_impl(specialized_decl, sig)
  self.ignore_checked_metadata = saved_ignore
  self.specialization_types = saved_spec
  self.generic_params = saved_generic
  self.current_function_name = saved_current
  Some(sig)
}

///|
/// 取可选参数的内部类型。
fn linked_optional_inner(ty : Ty) -> Ty {
  match ty {
    @ir.TErrorResult(inner, _) => inner
    _ => ty
  }
}

fn LowerCtx::lower_linked_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  key : String,
  decl : @sem.LinkedFunctionSignature,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  let ret_ir = self.semantic_ty_to_ir(decl.ret)
  let base_ret = match self.checked_type_of(meta) {
    Some(found) => found
    None => ret_ir
  }
  let error_ids : Array[Int] = []
  for error_ty in decl.errors {
    match self.semantic_ty_to_ir(error_ty) {
      @ir.TError(Some(id)) => error_ids.push(id)
      _ => ()
    }
  }
  let stub_ret = if decl.fallible {
    @ir.TErrorResult(base_ret, error_ids)
  } else {
    base_ret
  }
  let params : Array[Ty] = []
  for param_ty in decl.params {
    params.push(self.semantic_ty_to_ir(param_ty))
  }
  let fallback_ty = stub_ret
  let values_by_param : Array[Int] = []
  let tys_by_param : Array[Ty] = []
  let provided : Array[Bool] = []
  for _ in params {
    values_by_param.push(-1)
    tys_by_param.push(@ir.TRawPtr)
    provided.push(false)
  }
  let mut positional = 0
  for arg_index, arg in call.args {
    let label = if arg_index < call.arg_labels.length() {
      call.arg_labels[arg_index]
    } else {
      None
    }
    let param_index = match label {
      Some(name) => linked_param_index_by_label(decl.param_labels, name)
      None => {
        let mut found = -1
        let mut index = positional
        while index < params.length() {
          if !provided[index] {
            found = index
            positional = index + 1
            break
          }
          index = index + 1
        }
        found
      }
    }
    if param_index < 0 {
      let label_text : String = match label {
        Some(name) => name
        None => "位置"
      }
      self.report(
        meta,
        "源码链接调用“" + key + "”没有与标签“" + label_text + "”匹配的参数。",
      )
      return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
    let kind = if param_index < decl.param_kinds.length() {
      decl.param_kinds[param_index]
    } else {
      "positional"
    }
    let param_ty = params[param_index]
    let expected_ty = if kind == "optional" {
      linked_optional_inner(param_ty)
    } else {
      param_ty
    }
    let (value, value_ty) = self.lower_expr(b, env, arg, Some(expected_ty))
    let coerced = lower_coerce(self, b, value, value_ty, expected_ty, meta)
    if kind == "optional" {
      let wrapped = self.lower_option_some(b, coerced, param_ty, meta)
      values_by_param[param_index] = wrapped
      tys_by_param[param_index] = param_ty
    } else {
      values_by_param[param_index] = coerced
      tys_by_param[param_index] = param_ty
    }
    provided[param_index] = true
  }
  for index in 0..<params.length() {
    if provided[index] {
      continue
    }
    let kind = if index < decl.param_kinds.length() {
      decl.param_kinds[index]
    } else {
      "positional"
    }
    let param_ty = params[index]
    if kind == "optional" {
      let none = self.lower_option_none(b, param_ty, meta)
      values_by_param[index] = none
      tys_by_param[index] = param_ty
    } else if kind == "default" {
      let default_value = if index < decl.param_defaults.length() {
        decl.param_defaults[index]
      } else {
        None
      }
      match default_value {
        Some(value) => {
          let lowered = self.lower_linked_default(b, value, param_ty, meta)
          values_by_param[index] = lowered
          tys_by_param[index] = param_ty
        }
        None => {
          self.report(
            meta,
            "源码链接调用“" + key + "”省略的默认参数不是字面量，当前只支持字面量默认值。",
          )
          return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
        }
      }
    } else {
      self.report(
        meta,
        "源码链接调用“" + key + "”缺少第 " + (index + 1).to_string() + " 个实参。",
      )
      return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
  }
  let sig = match self.linked_stubs.get(key) {
    Some(found) => {
      if !ty_equal(found.ret, stub_ret) {
        self.report(
          meta,
          "链接函数“" + key + "”在不同调用点的返回类型不一致，需要单态化。",
        )
      }
      found
    }
    None => {
      let name = 链接桩名称(key)
      let stub_builder = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
      stub_builder.set_return_type(stub_ret)
      for index, ty in params {
        ignore(stub_builder.add_param("参数" + index.to_string(), ty))
      }
      let default_value = lower_default_value(self, stub_builder, stub_ret, meta)
      if ty_equal(stub_ret, @ir.TUnit) {
        stub_builder.emit(instr_return_unit())
      } else {
        stub_builder.emit(instr_return(default_value))
      }
      let index = self.module.add_function(stub_builder.finish())
      let found : LowerSig = {
        name,
        index,
        params: params,
        ret: stub_ret,
        fallible: decl.fallible,
        errors: [],
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: [],
      }
      self.linked_stubs[key] = found
      found
    }
  }
  let values : Array[Int] = []
  for index in 0..<params.length() {
    values.push(
      lower_coerce(
        self, b, values_by_param[index], tys_by_param[index],
        sig.params[index], meta,
      ),
    )
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) {
    -1
  } else {
    b.new_value(sig.ret)
  }
  if decl.fallible {
    b.emit(instr_call_fallible(sig.index, values, result))
  } else {
    b.emit(instr_call(sig.index, values, result))
  }
  (result, sig.ret)
}

fn LowerCtx::scalar_constructor_type(
  self : LowerCtx,
  target : String,
  member : String,
) -> Ty? {
  let matches = match target {
    "moonbitlang/core/builtin" => true
    "moonbitlang/core/float" => member == "Float"
    "moonbitlang/core/double" => member == "Double"
    "moonbitlang/core/int16" => member == "Int16" || member == "UInt16"
    "moonbitlang/core/int64" => member == "Int64" || member == "UInt64"
    "moonbitlang/core/uint16" => member == "UInt16"
    "moonbitlang/core/uint64" => member == "UInt64"
    _ => false
  }
  if !matches {
    return None
  }
  match @sem.resolve_builtin_scalar_type(member) {
    Some(semantic_ty) => Some(self.semantic_ty_to_ir(semantic_ty))
    None => None
  }
}

fn LowerCtx::lower_package_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  alias : String,
  member : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let fallback_ty = match expected {
    Some(t) => t
    None => @ir.TRawPtr
  }
  let target = match self.resolve_package_target(alias) {
    Some(pkg) => pkg
    None => {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：未解析包别名“" + alias + "”。")
      return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
  }
  let actual_member = self.resolve_package_member(alias, member)
  match self.scalar_constructor_type(target, actual_member) {
    Some(scalar_ty) => {
      if call.args.length() != 1 {
        self.report(meta, "标量构造调用需要且仅需要一个实参。")
        return (lower_default_value(self, b, scalar_ty, meta), scalar_ty)
      }
      let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(scalar_ty))
      let coerced = lower_coerce(self, b, value, value_ty, scalar_ty, meta)
      return (coerced, scalar_ty)
    }
    None => ()
  }
  if target == "moonbitlang/core/env" &&
    (actual_member == "exit" || actual_member == "退出" || member == "退出") {
    if call.args.length() != 1 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：退出需要且仅需要一个整数实参。")
      return (-1, @ir.TUnit)
    }
    let (value, vt) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
    let coerced = lower_coerce(self, b, value, vt, ty_i32(), meta)
    let _ = self.runtime_call(b, "退出", [coerced], @ir.TUnit, meta)
    return (-1, @ir.TUnit)
  }
  if target == "moonbitlang/core/builtin" && actual_member == "not" {
    if call.args.length() != 1 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：not 需要且仅需要一个实参。")
      return (lower_default_value(self, b, @ir.TBool, meta), @ir.TBool)
    }
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TBool))
    let cond = lower_coerce(self, b, value, value_ty, @ir.TBool, meta)
    let result = b.new_value(@ir.TBool)
    b.emit(instr_unary(@ir.BoolNot, result, cond))
    return (result, @ir.TBool)
  }
  if target == "moonbitlang/core/builtin" && actual_member == "compare" {
    if call.args.length() != 2 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：compare 需要两个实参。")
      return (lower_default_value(self, b, ty_i32(), meta), ty_i32())
    }
    let left_ty = match self.infer_expr_type(env, call.args[0]) {
      Some(found) => found
      None => @ir.TRawPtr
    }
    let (left, left_actual) = self.lower_expr(b, env, call.args[0], Some(left_ty))
    let (right, right_actual) = self.lower_expr(b, env, call.args[1], Some(left_ty))
    let lhs = lower_coerce(self, b, left, left_actual, left_ty, meta)
    let rhs = lower_coerce(self, b, right, right_actual, left_ty, meta)
    let result = match left_ty {
      @ir.TText => self.runtime_call(b, "运行库_文本比较", [lhs, rhs], ty_i32(), meta)
      @ir.TFloat(_) => {
        let less = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(@ir.PLess, less, lhs, rhs))
        let greater = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(@ir.PGreater, greater, lhs, rhs))
        self.lower_three_way(b, less, greater, meta)
      }
      _ => {
        let less = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, less, lhs, rhs))
        let greater = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, greater, lhs, rhs))
        self.lower_three_way(b, less, greater, meta)
      }
    }
    return (result, ty_i32())
  }
  if target == "moonbitlang/core/builtin" && actual_member == "println" {
    if call.args.length() != 1 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：println 需要且仅需要一个实参。")
      return (-1, @ir.TUnit)
    }
    let (value, vt) = self.lower_expr(b, env, call.args[0], None)
    let text = self.to_text(b, value, vt, meta)
    let _ = self.runtime_call(b, "写出文本", [text], @ir.TUnit, meta)
    let _ = self.runtime_call(b, "写出换行", [], @ir.TUnit, meta)
    return (-1, @ir.TUnit)
  }
  let constructor_key = target + "::#impl:" + actual_member + "::" +
    actual_member
  match self.linked_signatures.get(constructor_key) {
    Some(decl) =>
      return self.lower_linked_call(
        b, env, constructor_key, decl, call, meta,
      )
    None => ()
  }
  let key = target + "::" + actual_member
  match self.imported_types.get(key) {
    Some(item) => match item.kind {
      @sem.TopItemKind::Struct(decl) => {
        let (v, ty) = self.lower_imported_struct_call(
          b, env, key, decl, call, meta, expected,
        )
        return (v, ty)
      }
      @sem.TopItemKind::Enum(decl) => {
        let mut variant_index = -1
        for i in 0..<decl.variants.length() {
          if decl.variants[i].name == actual_member {
            variant_index = i
          }
        }
        if variant_index >= 0 {
          let (v, ty) = self.lower_imported_enum_ctor_call(
            b, env, key, decl, variant_index, call, meta, expected,
          )
          return (v, ty)
        }
      }
      _ => ()
    }
    None => ()
  }
  match self.find_imported_enum_variant(target, actual_member) {
    Some((base, decl, variant_index)) => {
      let (v, ty) = self.lower_imported_enum_ctor_call(
        b, env, base, decl, variant_index, call, meta, expected,
      )
      return (v, ty)
    }
    None => ()
  }
  if self.generic_sources.get(key) is Some(_) {
    let type_args : Array[Ty] = match self.checked_calls.get(checked_meta_key(meta)) {
      Some(resolution) => {
        let converted : Array[Ty] = []
        for ty in resolution.type_arguments {
          converted.push(self.semantic_ty_to_ir(ty))
        }
        converted
      }
      None => []
    }
    match self.specialize_generic_function(key, type_args, meta) {
      Some(sig) => {
        let (vals, tys) = self.lower_call_sig_arguments(
          b, env, sig, call.args, call.arg_labels, None, meta,
        )
        return self.call_named(b, sig.name, vals, tys, meta, expected)
      }
      None => ()
    }
  }
  match self.linked_signatures.get(key) {
    Some(decl) => return self.lower_linked_call(b, env, key, decl, call, meta)
    None => ()
  }
  match core_package_runtime_function(target, actual_member) {
    Some(runtime_name) => self.lower_runtime_call_checked(b, env, runtime_name, call.args, meta)
    None => {
      self.report(
        meta,
        "包限定调用“@" + alias + "." + member + "”（包“" + target +
        "”）没有可用的内建原语或运行库映射。",
      )
      (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
  }
}


///|
/// 判断包是否由内建原语或运行库函数提供，避免源码编译与运行库映射重复。
pub fn 生态包使用运行库映射(pkg_path : String) -> Bool {
  match pkg_path {
    "moonbitlang/core/builtin" | "moonbitlang/core/env" |
    "moonbitlang/core/string" | "moonbitlang/core/bytes" |
    "moonbitlang/core/array" | "moonbitlang/core/fixedarray" |
    "moonbitlang/core/arrayview" | "moonbitlang/core/mutarrayview" |
    "moonbitlang/core/readonlyarray" => true
    _ => false
  }
}
fn LowerCtx::try_lower_primitive_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  decl : @sem.FunctionDecl,
  sig : LowerSig,
) -> Bool {
  if decl.body is Some(_) || decl.extern_symbols.length() == 0 {
    return false
  }
  let symbol = decl.extern_symbols[0]
  if !symbol.starts_with("%") {
    return false
  }
  let meta = decl.meta
  if env.length() == 0 {
    if ty_equal(sig.ret, @ir.TUnit) {
      b.emit(instr_return_unit())
    } else {
      b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
    }
    return true
  }
  let first = match find_lower_var(env, decl.params[0].name) {
    Some((_, item)) => self.read_lower_var(b, item, meta).0
    None => -1
  }
  let first_ty = sig.params[0]
  if env.length() == 2 {
    let second = match find_lower_var(env, decl.params[1].name) {
      Some((_, item)) => self.read_lower_var(b, item, meta).0
      None => -1
    }
    let second_ty = if sig.params.length() > 1 { sig.params[1] } else { @ir.TRawPtr }
    let suffix = lower_primitive_member(symbol)
    let op_name = match suffix {
      "add" => Some(@ir.FloatAdd)
      "sub" => Some(@ir.FloatSub)
      "mul" => Some(@ir.FloatMul)
      "div" => Some(@ir.FloatDiv)
      _ => None
    }
    match op_name {
      Some(op) => {
        let left = if first_ty is @ir.TFloat(@ir.F32) {
          let v = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, v, first, true))
          v
        } else { first }
        let right = if second_ty is @ir.TFloat(@ir.F32) {
          let v = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, v, second, true))
          v
        } else { second }
        let wide = b.new_value(ty_f64())
        b.emit(instr_bin(op, wide, left, right))
        let result = if sig.ret is @ir.TFloat(@ir.F32) {
          let v = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.FloatCast, v, wide, true))
          v
        } else { wide }
        b.emit(instr_return(result))
        return true
      }
      None => ()
    }
    let pred = match suffix {
      "eq" => Some(@ir.PEqual)
      "ne" => Some(@ir.PNotEqual)
      "lt" => Some(@ir.PLess)
      "le" => Some(@ir.PLessEqual)
      "gt" => Some(@ir.PGreater)
      "ge" => Some(@ir.PGreaterEqual)
      _ => None
    }
    match pred {
      Some(found) => {
        let left = if first_ty is @ir.TFloat(@ir.F32) {
          let v = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, v, first, true))
          v
        } else { first }
        let right = if second_ty is @ir.TFloat(@ir.F32) {
          let v = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, v, second, true))
          v
        } else { second }
        let cmp = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(found, cmp, left, right))
        b.emit(instr_return(cmp))
        return true
      }
      None => ()
    }
    if suffix == "compare" {
      let left = if first_ty is @ir.TFloat(@ir.F32) {
        let v = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, v, first, true))
        v
      } else { first }
      let right = if second_ty is @ir.TFloat(@ir.F32) {
        let v = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, v, second, true))
        v
      } else { second }
      let less = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PLess, less, left, right))
      let greater = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PGreater, greater, left, right))
      let result = self.lower_three_way(b, less, greater, meta)
      b.emit(instr_return(result))
      return true
    }
  }
  if env.length() == 1 {
    if symbol == "%error.to_repr" {
      let (value, _) = self.lower_error_to_repr(b, first, meta)
      b.emit(instr_return(value))
      return true
    }
    if symbol == "%v128.lo" || symbol == "%v128.hi" {
      let ptr = lower_coerce(self, b, first, first_ty, @ir.TRawPtr, meta)
      let offset = self.int_const(b, ty_i64(), if symbol == "%v128.lo" { 0L } else { 8L })
      let addr = b.new_value(@ir.TRawPtr)
      b.emit(instr_bin(@ir.PtrOffset, addr, ptr, offset))
      let loaded = b.new_value(ty_i64())
      b.emit(instr_mem_load(loaded, addr, @ir.W64, true))
      let result = lower_coerce(self, b, loaded, ty_i64(), sig.ret, meta)
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%identity" {
      let result = lower_coerce(self, b, first, first_ty, sig.ret, meta)
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%f32.neg" || symbol == "%f64.neg" {
      let wide = if first_ty is @ir.TFloat(@ir.F32) {
        let v = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, v, first, true))
        v
      } else { first }
      let negated = b.new_value(ty_f64())
      b.emit(instr_unary(@ir.FloatNeg, negated, wide))
      let result = if sig.ret is @ir.TFloat(@ir.F32) {
        let v = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.FloatCast, v, negated, true))
        v
      } else { negated }
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%f32.abs" || symbol == "%f64.abs" {
      if first_ty is @ir.TFloat(@ir.F32) && sig.ret is @ir.TFloat(@ir.F32) {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, first, false))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.Bitcast, result, masked, false))
        b.emit(instr_return(result))
        return true
      }
      if first_ty is @ir.TFloat(@ir.F64) && sig.ret is @ir.TFloat(@ir.F64) {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, first, false))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(@ir.TFloat(@ir.F64))
        b.emit(instr_convert(@ir.Bitcast, result, masked, false))
        b.emit(instr_return(result))
        return true
      }
    }
    if symbol == "%f32.sqrt" || symbol == "%f64.sqrt" {
      let wide = if first_ty is @ir.TFloat(@ir.F32) {
        let v = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, v, first, true))
        v
      } else { first }
      let root = self.runtime_call(b, "运行库_数值平方根", [wide], ty_f64(), meta)
      let result = if sig.ret is @ir.TFloat(@ir.F32) {
        let v = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.FloatCast, v, root, true))
        v
      } else { root }
      b.emit(instr_return(result))
      return true
    }
    if symbol.contains("reinterpret") {
      let result = b.new_value(sig.ret)
      b.emit(instr_convert(@ir.Bitcast, result, first, false))
      b.emit(instr_return(result))
      return true
    }
    match (first_ty, sig.ret) {
      (@ir.TInt(_, _), @ir.TInt(_, _)) |
      (@ir.TChar, @ir.TInt(_, _)) |
      (@ir.TInt(_, _), @ir.TChar) |
      (@ir.TInt(_, _), @ir.TFloat(_)) |
      (@ir.TFloat(_), @ir.TInt(_, _)) |
      (@ir.TFloat(_), @ir.TFloat(_)) => {
        let result = lower_coerce(self, b, first, first_ty, sig.ret, meta)
        b.emit(instr_return(result))
        return true
      }
      _ => ()
    }
  }
  self.report(
    meta,
    "原语函数“" + decl.name + "”的函数体“" + symbol + "”尚未实现对应降级。",
  )
  if ty_equal(sig.ret, @ir.TUnit) {
    b.emit(instr_return_unit())
  } else {
    b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
  }
  true
}
