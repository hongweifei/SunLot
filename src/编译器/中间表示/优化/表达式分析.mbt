/// 表达式规范化与值编号键分析。
///
/// 只为无副作用、无陷阱的纯表达式生成规范键；键包含结果类型与必要的
/// 操作数类型/形状信息。整数与布尔交换律运算排序操作数，整数比较通过
/// 交换操作数与反转谓词规范化；浮点运算保守保持操作数顺序，避免 NaN
/// 载荷与负零语义差异。未知或不安全指令返回空键。

fn resolve_canonical(canonical : Array[Int], value : Int) -> Int {
  let mut current = value
  let mut steps = 0
  while current >= 0 && current < canonical.length() &&
    canonical[current] >= 0 && canonical[current] != current && steps < canonical.length() {
    current = canonical[current]
    steps = steps + 1
  }
  current
}

/// 收集直接常量值的规范化令牌；非直接常量或非常量值返回空。
pub fn direct_constant_tokens(func : Function) -> Array[String?] {
  let tokens : Array[String?] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if !result.is_valid() || result.to_int() >= tokens.length() {
        continue
      }
      let raw = result.to_int()
      let ty = func.value_ty_at(result)
      let token = match instr.kind {
        ConstInt(value~, ..) =>
          Some("ci:" + @ir.ty_name(ty) + ":" + value.to_string())
        ConstBool(value~, ..) =>
          Some("cb:" + (if value { "1" } else { "0" }))
        ConstChar(value~, ..) => Some("cc:" + value.to_string())
        ConstFloat(value~, ..) =>
          Some(
            "cf:" + @ir.ty_name(ty) + ":" +
            value.reinterpret_as_uint64().to_string(),
          )
        ConstText(index~, ..) => Some("ct:" + index.to_int().to_string())
        ConstBytes(index~, ..) => Some("cby:" + index.to_int().to_string())
        ConstTable(index~, ..) => Some("ctab:" + index.to_int().to_string())
        _ => None
      }
      tokens[raw] = token
    }
  }
  tokens
}

fn operand_token(
  value : ValueId,
  func : Function,
  const_tokens : Array[String?],
  canonical : Array[Int],
) -> String {
  let resolved = resolve_canonical(canonical, value.to_int())
  if resolved >= 0 && resolved < const_tokens.length() {
    match const_tokens[resolved] {
      Some(token) => return token
      None => ()
    }
  }
  "v" + resolved.to_string()
}

fn sorted_pair(a : String, b : String) -> (String, String) {
  if a <= b { (a, b) } else { (b, a) }
}

fn invert_pred(pred : Pred) -> Pred {
  match pred {
    PEqual => PEqual
    PNotEqual => PNotEqual
    PLess => PGreater
    PLessEqual => PGreaterEqual
    PGreater => PLess
    PGreaterEqual => PLessEqual
  }
}

/// 为纯表达式生成全局值编号键；不满足纯计算条件时返回空。
pub fn expression_key(
  instr : Instr,
  func : Function,
  const_tokens : Array[String?],
  canonical : Array[Int],
) -> String? {
  if !is_dead_removable(instr) {
    return None
  }
  let result = instr.result_id()
  if !result.is_valid() || result.to_int() >= func.values.length() {
    return None
  }
  let raw_result = result.to_int()
  if raw_result < const_tokens.length() && const_tokens[raw_result] is Some(token) {
    return Some("const|" + token)
  }
  let rty = @ir.ty_name(func.value_ty_at(result))
  let suffix = "|" + rty
  match instr.kind {
    IntBin(op~, lhs~, rhs~, ..) => {
      let a = operand_token(lhs, func, const_tokens, canonical)
      let b = operand_token(rhs, func, const_tokens, canonical)
      let (x, y) = match op {
        IntAdd | IntMul | IntAnd | IntOr | IntXor => sorted_pair(a, b)
        _ => (a, b)
      }
      Some(
        "intbin|" + @ir.int_bin_name(op) + "|" + x + "|" + y + suffix,
      )
    }
    IntNeg(src~, ..) =>
      Some(
        "intneg|" + operand_token(src, func, const_tokens, canonical) + suffix,
      )
    IntCmp(pred~, lhs~, rhs~, ..) => {
      let lty = if lhs.is_valid() && lhs.to_int() < func.values.length() {
        @ir.ty_name(func.value_ty_at(lhs))
      } else {
        "?"
      }
      let a = operand_token(lhs, func, const_tokens, canonical)
      let b = operand_token(rhs, func, const_tokens, canonical)
      let (x, y, p) = match pred {
        PEqual | PNotEqual => {
          let (sx, sy) = sorted_pair(a, b)
          (sx, sy, pred)
        }
        _ =>
          if a <= b {
            (a, b, pred)
          } else {
            (b, a, invert_pred(pred))
          }
      }
      Some(
        "intcmp|" + @ir.pred_name(p) + "|" + x + "|" + y + "|" + lty + suffix,
      )
    }
    Convert(op~, src~, ..) => {
      if op is FloatToInt {
        return None
      }
      let sty = if src.is_valid() && src.to_int() < func.values.length() {
        @ir.ty_name(func.value_ty_at(src))
      } else {
        "?"
      }
      Some(
        "convert|" + @ir.convert_name(op) + "|" +
        operand_token(src, func, const_tokens, canonical) + "|" + sty + suffix,
      )
    }
    BoolNot(src~, ..) =>
      Some(
        "boolnot|" + operand_token(src, func, const_tokens, canonical) + suffix,
      )
    BoolBin(op~, lhs~, rhs~, ..) => {
      let a = operand_token(lhs, func, const_tokens, canonical)
      let b = operand_token(rhs, func, const_tokens, canonical)
      let (x, y) = sorted_pair(a, b)
      Some(
        "boolbin|" + @ir.bool_bin_name(op) + "|" + x + "|" + y + suffix,
      )
    }
    FloatBin(op~, lhs~, rhs~, ..) => {
      let a = operand_token(lhs, func, const_tokens, canonical)
      let b = operand_token(rhs, func, const_tokens, canonical)
      Some(
        "floatbin|" + @ir.float_bin_name(op) + "|" + a + "|" + b + suffix,
      )
    }
    FloatNeg(src~, ..) =>
      Some(
        "floatneg|" + operand_token(src, func, const_tokens, canonical) + suffix,
      )
    FloatCmp(pred~, lhs~, rhs~, ..) => {
      let lty = if lhs.is_valid() && lhs.to_int() < func.values.length() {
        @ir.ty_name(func.value_ty_at(lhs))
      } else {
        "?"
      }
      Some(
        "floatcmp|" + @ir.pred_name(pred) + "|" +
        operand_token(lhs, func, const_tokens, canonical) + "|" +
        operand_token(rhs, func, const_tokens, canonical) + "|" + lty + suffix,
      )
    }
    VectorMake(low~, high~, ..) =>
      Some(
        "vecmake|" + operand_token(low, func, const_tokens, canonical) + "|" +
        operand_token(high, func, const_tokens, canonical) + suffix,
      )
    VectorSplat(value~, shape~, ..) =>
      Some(
        "vecsplat|" + operand_token(value, func, const_tokens, canonical) + "|" +
        @ir.vec_shape_name(shape) + suffix,
      )
    VectorHalfExtract(vector~, half~, ..) =>
      Some(
        "vechalf|" + operand_token(vector, func, const_tokens, canonical) + "|" +
        (if half is @ir.LowHalf { "lo" } else { "hi" }) + suffix,
      )
    VectorBinary(op~, lhs~, rhs~, shape~, ..) => {
      let a = operand_token(lhs, func, const_tokens, canonical)
      let b = operand_token(rhs, func, const_tokens, canonical)
      let (x, y) = if @ir.vector_binary_is_int_commutative(op, shape) {
        sorted_pair(a, b)
      } else {
        (a, b)
      }
      Some(
        "vecbin|" + @ir.vector_binary_name(op) + "|" + @ir.vec_shape_name(shape) +
        "|" + x + "|" + y + suffix,
      )
    }
    VectorUnary(op~, src~, shape~, ..) =>
      Some(
        "vecun|" + @ir.vector_unary_name(op) + "|" +
        @ir.vec_shape_name(shape) + "|" +
        operand_token(src, func, const_tokens, canonical) + suffix,
      )
    VectorShift(op~, src~, amount~, shape~, ..) =>
      Some(
        "vecshift|" + @ir.vector_shift_name(op) + "|" +
        @ir.vec_shape_name(shape) + "|" + amount.to_string() + "|" +
        operand_token(src, func, const_tokens, canonical) + suffix,
      )
    VectorCompare(op~, lhs~, rhs~, shape~, ..) => {
      let a = operand_token(lhs, func, const_tokens, canonical)
      let b = operand_token(rhs, func, const_tokens, canonical)
      let (x, y) = match op {
        @ir.VecEq | @ir.VecNe => sorted_pair(a, b)
        _ => (a, b)
      }
      Some(
        "veccmp|" + @ir.vector_compare_name(op) + "|" +
        @ir.vec_shape_name(shape) + "|" + x + "|" + y + suffix,
      )
    }
    VectorReduce(op~, src~, shape~, ..) =>
      Some(
        "vecred|" + @ir.vector_reduce_name(op) + "|" +
        @ir.vec_shape_name(shape) + "|" +
        operand_token(src, func, const_tokens, canonical) + suffix,
      )
    VectorExtractLane(vector~, shape~, lane~, signed~, ..) =>
      Some(
        "veclaneext|" + @ir.vec_shape_name(shape) + "|" + lane.to_string() +
        "|" + (if signed { "s" } else { "u" }) + "|" +
        operand_token(vector, func, const_tokens, canonical) + suffix,
      )
    VectorReplaceLane(vector~, value~, shape~, lane~, ..) =>
      Some(
        "veclanerep|" + @ir.vec_shape_name(shape) + "|" + lane.to_string() +
        "|" + operand_token(vector, func, const_tokens, canonical) + "|" +
        operand_token(value, func, const_tokens, canonical) + suffix,
      )
    RefIsNull(value~, ..) =>
      Some(
        "refnull|" + operand_token(value, func, const_tokens, canonical) + suffix,
      )
    RefNonNull(value~, ..) =>
      Some(
        "refnonnull|" + operand_token(value, func, const_tokens, canonical) +
        suffix,
      )
    PtrOffset(ptr~, offset~, ..) =>
      Some(
        "ptroffset|" + operand_token(ptr, func, const_tokens, canonical) + "|" +
        operand_token(offset, func, const_tokens, canonical) + suffix,
      )
    TupleLen(tuple~, ..) =>
      Some(
        "tuplelen|" + operand_token(tuple, func, const_tokens, canonical) + suffix,
      )
    FuncAddr(func=target, ..) =>
      Some("funcaddr|" + target.to_int().to_string() + suffix)
    GlobalAddr(global~, ..) =>
      Some("globaladdr|" + global.to_int().to_string() + suffix)
    _ => None
  }
}
