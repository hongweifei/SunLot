/// 常量折叠与常量传播。
///
/// 在基本块内传播标量常量并折叠可精确计算的整数与布尔指令。
/// 除零、余零、有符号溢出除法与浮点运算保留原指令。

enum ConstVal {
  CIntVal(Int64)
  CBoolVal(Bool)
  CCharVal(Int)
}

fn ConstVal::to_int(self : ConstVal) -> Int64? {
  match self {
    CIntVal(v) => Some(v)
    _ => None
  }
}

fn ConstVal::to_bool(self : ConstVal) -> Bool? {
  match self {
    CBoolVal(v) => Some(v)
    _ => None
  }
}

fn int_width_mask(w : @ir.IntWidth) -> Int64 {
  match w {
    @ir.I8 => 0xFFL
    @ir.I16 => 0xFFFFL
    @ir.I32 => 0xFFFFFFFFL
    @ir.I64 => -1L
  }
}

fn int_width_bits(w : @ir.IntWidth) -> Int {
  @ir.int_width_bits(w)
}

fn truncate_to_width(value : Int64, width : @ir.IntWidth, signed : Bool) -> Int64 {
  let bits = int_width_bits(width)
  if bits == 64 {
    return value
  }
  let mask = int_width_mask(width)
  let low = value & mask
  if signed {
    let sign_bit = 1L << (bits - 1)
    if (low & sign_bit) != 0L {
      low - (1L.lsl(bits))
    } else {
      low
    }
  } else {
    low
  }
}

fn compare_ints(left : Int64, right : Int64, pred : @ir.Pred, signed : Bool) -> Bool {
  if signed {
    match pred {
      @ir.PEqual => left == right
      @ir.PNotEqual => left != right
      @ir.PLess => left < right
      @ir.PLessEqual => left <= right
      @ir.PGreater => left > right
      @ir.PGreaterEqual => left >= right
    }
  } else {
    let l = left.reinterpret_as_uint64()
    let r = right.reinterpret_as_uint64()
    match pred {
      @ir.PEqual => l == r
      @ir.PNotEqual => l != r
      @ir.PLess => l < r
      @ir.PLessEqual => l <= r
      @ir.PGreater => l > r
      @ir.PGreaterEqual => l >= r
    }
  }
}

fn replace_const_int(instr : @ir.Instr, result : Int, value : Int64) -> @ir.Instr {
  { ..@ir.instr_const_int(result, value), pos: instr.pos }
}

fn replace_const_bool(instr : @ir.Instr, result : Int, value : Bool) -> @ir.Instr {
  { ..@ir.instr_const_bool(result, value), pos: instr.pos }
}

/// 尝试折叠一条指令；成功时返回替换后的常量指令。
fn try_fold(
  func : @ir.Function,
  instr : @ir.Instr,
  known : Array[ConstVal?],
) -> @ir.Instr? {
  match instr.kind {
    @ir.ConstInt(result~, value~) => {
      if result >= 0 {
        known[result] = Some(CIntVal(value))
      }
      return None
    }
    @ir.ConstBool(result~, value~) => {
      if result >= 0 {
        known[result] = Some(CBoolVal(value))
      }
      return None
    }
    @ir.ConstChar(result~, value~) => {
      if result >= 0 {
        known[result] = Some(CCharVal(value))
      }
      return None
    }
    _ => ()
  }
  let result = instr.result_id()
  if result < 0 {
    return None
  }
  let result_ty : @ir.Ty = func.values[result]
  match instr.kind {
    @ir.IntBin(op~, lhs~, rhs~, ..) => {
      match result_ty {
        @ir.TInt(width, sign) => {
          match (known[lhs], known[rhs]) {
            (Some(CIntVal(a)), Some(CIntVal(b))) => {
              let mut value : Int64? = None
              match op {
                @ir.IntAdd => value = Some(truncate_to_width(a + b, width, @ir.is_signed(sign)))
                @ir.IntSub => value = Some(truncate_to_width(a - b, width, @ir.is_signed(sign)))
                @ir.IntMul => value = Some(truncate_to_width(a * b, width, @ir.is_signed(sign)))
                @ir.IntAnd => value = Some(truncate_to_width(a & b, width, @ir.is_signed(sign)))
                @ir.IntOr => value = Some(truncate_to_width(a | b, width, @ir.is_signed(sign)))
                @ir.IntXor => value = Some(truncate_to_width(a ^ b, width, @ir.is_signed(sign)))
                @ir.IntDiv | @ir.IntRem => {
                  if b != 0L && !(@ir.is_signed(sign) && b == -1L) {
                    let raw = if op is @ir.IntDiv { a / b } else { a % b }
                    value = Some(truncate_to_width(raw, width, @ir.is_signed(sign)))
                  }
                }
                @ir.IntShl | @ir.IntShr => {
                  let bits = int_width_bits(width)
                  let count = (b % bits.to_int64()).to_int()
                  let raw = if op is @ir.IntShl {
                    a.lsl(count)
                  } else if @ir.is_signed(sign) {
                    a.asr(count)
                  } else {
                    a.lsr(count)
                  }
                  value = Some(truncate_to_width(raw, width, @ir.is_signed(sign)))
                }
              }
              match value {
                Some(folded) => {
                  known[result] = Some(CIntVal(folded))
                  return Some(replace_const_int(instr, result, folded))
                }
                None => ()
              }
            }
            _ => ()
          }
        }
        _ => ()
      }
    }
    @ir.IntNeg(src~, ..) => {
      match result_ty {
        @ir.TInt(width, sign) => {
          match known[src] {
            Some(CIntVal(a)) => {
              let value = truncate_to_width(-a, width, @ir.is_signed(sign))
              known[result] = Some(CIntVal(value))
              return Some(replace_const_int(instr, result, value))
            }
            _ => ()
          }
        }
        _ => ()
      }
    }
    @ir.IntCmp(pred~, lhs~, rhs~, ..) => {
      match (known[lhs], known[rhs]) {
        (Some(CIntVal(a)), Some(CIntVal(b))) => {
          let signed = match func.values[lhs] {
            @ir.TInt(_, sign) => @ir.is_signed(sign)
            _ => true
          }
          let value = compare_ints(a, b, pred, signed)
          known[result] = Some(CBoolVal(value))
          return Some(replace_const_bool(instr, result, value))
        }
        _ => ()
      }
    }
    @ir.BoolNot(src~, ..) => {
      match known[src] {
        Some(CBoolVal(v)) => {
          let value = !v
          known[result] = Some(CBoolVal(value))
          return Some(replace_const_bool(instr, result, value))
        }
        _ => ()
      }
    }
    @ir.BoolBin(op~, lhs~, rhs~, ..) => {
      match (known[lhs], known[rhs]) {
        (Some(CBoolVal(a)), Some(CBoolVal(b))) => {
          let value = if op is @ir.BoolAnd { a && b } else { a || b }
          known[result] = Some(CBoolVal(value))
          return Some(replace_const_bool(instr, result, value))
        }
        _ => ()
      }
    }
    _ => ()
  }
  None
}

/// 对单个函数执行常量折叠；返回是否有指令被替换。
pub fn fold_function(func : @ir.Function) -> Bool {
  let mut changed = false
  for b in 0..<func.blocks.length() {
    let known : Array[ConstVal?] = Array::make(func.values.length(), None)
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      match try_fold(func, instrs[i], known) {
        Some(new_instr) => {
          instrs[i] = new_instr
          changed = true
        }
        None => ()
      }
    }
  }
  changed
}

/// 对整个模块执行常量折叠。
pub fn fold_module(module : @ir.Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if fold_function(func) {
      changed = true
    }
  }
  changed
}
