///|
/// 降级原语函数体：将 extern 原语函数体映射为中间表示指令。

fn LowerCtx::try_lower_primitive_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  decl : @sem.FunctionDecl,
  sig : LowerSig,
) -> Bool {
  let symbol = match decl.extern_name {
    Some(found) => found.symbol
    None => return false
  }
  if decl.body is Some(_) {
    return false
  }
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
  if symbol == "%error.to_json" {
    let message = self.runtime_call(b, "运行库_错误转文本", [first], @ir.TText, meta)
    let idx = self.module.add_constant(@ir.CText("Failure"))
    let tag_text = b.new_value(@ir.TText)
    b.emit(instr_const_text(tag_text, idx))
    let msg_ty = match sig.ret {
      @ir.TEnum(id) => {
        let tag = match self.ctor_tag.get("String") {
          Some(found) => found
          None => 0
        }
        Some((id, tag))
      }
      _ => None
    }
    let outer_ty = match sig.ret {
      @ir.TEnum(id) => {
        let tag = match self.ctor_tag.get("Array") {
          Some(found) => found
          None => 0
        }
        Some((id, tag))
      }
      _ => None
    }
    match (msg_ty, outer_ty) {
      (Some((id, msg_tag)), Some((_, arr_tag))) => {
        let msg_json = b.new_value(@ir.TEnum(id))
        b.emit(instr_enum_new(msg_json, id, msg_tag, [message]))
        // 错误转 JSON 的载荷是「枚举的数组」，数组元素须与枚举同一布局类型。
        let array = b.new_value(@ir.TArray(@ir.TEnum(id)))
        let one = self.int_const(b, ty_i64(), 1L)
        b.emit(instr_array_new(array, one))
        let zero = self.int_const(b, ty_i64(), 0L)
        b.emit(instr_array_set(array, zero, msg_json))
        let outer = b.new_value(@ir.TEnum(id))
        b.emit(instr_enum_new(outer, id, arr_tag, [array]))
        b.emit(instr_return(outer))
        return true
      }
      _ => {
        b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
        return true
      }
    }
  }
  if env.length() == 2 {
    let second = match find_lower_var(env, decl.params[1].name) {
      Some((_, item)) => self.read_lower_var(b, item, meta).0
      None => -1
    }
    let second_ty = if sig.params.length() > 1 { sig.params[1] } else { @ir.TRawPtr }
    if symbol == "%v128.make" {
      let vector = b.new_value(@ir.TVector(@ir.V128Bits))
      b.emit(instr_vector_make(vector, first, second))
      b.emit(instr_return(vector))
      return true
    }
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
          b.emit(instr_convert(@ir.FloatCast, v, first))
          v
        } else { first }
        let right = if second_ty is @ir.TFloat(@ir.F32) {
          let v = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, v, second))
          v
        } else { second }
        let wide = b.new_value(ty_f64())
        b.emit(instr_float_bin(op, wide, left, right))
        let result = if sig.ret is @ir.TFloat(@ir.F32) {
          let v = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.FloatCast, v, wide))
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
          b.emit(instr_convert(@ir.FloatCast, v, first))
          v
        } else { first }
        let right = if second_ty is @ir.TFloat(@ir.F32) {
          let v = b.new_value(ty_f64())
          b.emit(instr_convert(@ir.FloatCast, v, second))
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
        b.emit(instr_convert(@ir.FloatCast, v, first))
        v
      } else { first }
      let right = if second_ty is @ir.TFloat(@ir.F32) {
        let v = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, v, second))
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
    if symbol == "%derive.debug" {
      let result = self.lower_derive_debug_body(b, first, first_ty, meta)
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%error.to_repr" {
      let (value, _) = self.lower_error_to_repr(b, first, meta)
      b.emit(instr_return(value))
      return true
    }
    if symbol == "%v128.lo" || symbol == "%v128.hi" {
      let half = if symbol == "%v128.lo" {
        @ir.LowHalf
      } else {
        @ir.HighHalf
      }
      let loaded = b.new_value(ty_i64())
      b.emit(instr_vector_half_extract(loaded, first, half))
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
        b.emit(instr_convert(@ir.FloatCast, v, first))
        v
      } else { first }
      let negated = b.new_value(ty_f64())
      b.emit(instr_float_neg(negated, wide))
      let result = if sig.ret is @ir.TFloat(@ir.F32) {
        let v = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.FloatCast, v, negated))
        v
      } else { negated }
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%f32.abs" || symbol == "%f64.abs" {
      if first_ty is @ir.TFloat(@ir.F32) && sig.ret is @ir.TFloat(@ir.F32) {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, first))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.Bitcast, result, masked))
        b.emit(instr_return(result))
        return true
      }
      if first_ty is @ir.TFloat(@ir.F64) && sig.ret is @ir.TFloat(@ir.F64) {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, first))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(@ir.TFloat(@ir.F64))
        b.emit(instr_convert(@ir.Bitcast, result, masked))
        b.emit(instr_return(result))
        return true
      }
    }
    if symbol == "%f32.sqrt" || symbol == "%f64.sqrt" {
      let wide = if first_ty is @ir.TFloat(@ir.F32) {
        let v = b.new_value(ty_f64())
        b.emit(instr_convert(@ir.FloatCast, v, first))
        v
      } else { first }
      let root = self.runtime_call(b, "运行库_数值平方根", [wide], ty_f64(), meta)
      let result = if sig.ret is @ir.TFloat(@ir.F32) {
        let v = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.FloatCast, v, root))
        v
      } else { root }
      b.emit(instr_return(result))
      return true
    }
    if symbol.contains("reinterpret") {
      let result = b.new_value(sig.ret)
        b.emit(instr_convert(@ir.Bitcast, result, first))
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
