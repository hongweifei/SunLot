/// 常量折叠与常量传播。
///
/// 在基本块内传播标量常量并折叠可精确计算的整数与布尔指令。
/// 不折叠可能触发陷阱的除零、余零与有符号溢出除法，不折叠浮点运算。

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

/// 尝试折叠一条指令；成功时返回替换后的常量指令。
fn try_fold(
  func : @ir.Function,
  instr : @ir.Instr,
  known : Array[ConstVal?],
) -> @ir.Instr? {
  let op = instr.op
  match op {
    @ir.ConstInt => {
      known[instr.result] = Some(CIntVal(instr.int_value))
      return None
    }
    @ir.ConstBool => {
      known[instr.result] = Some(CBoolVal(instr.bool_value))
      return None
    }
    @ir.ConstChar => {
      known[instr.result] = Some(CCharVal(instr.char_value))
      return None
    }
    _ => ()
  }
  let result_ty : @ir.Ty = if instr.result >= 0 { func.values[instr.result] } else { @ir.TUnit }
  match op {
    @ir.IntAdd | @ir.IntSub | @ir.IntMul | @ir.IntAnd | @ir.IntOr | @ir.IntXor => {
      match result_ty {
        @ir.TInt(width, sign) => {
          match (known[instr.operands[0]], known[instr.operands[1]]) {
            (Some(CIntVal(a)), Some(CIntVal(b))) => {
              let raw = match op {
                @ir.IntAdd => a + b
                @ir.IntSub => a - b
                @ir.IntMul => a * b
                @ir.IntAnd => a & b
                @ir.IntOr => a | b
                @ir.IntXor => a ^ b
                _ => a
              }
              let value = truncate_to_width(raw, width, @ir.is_signed(sign))
              let new_instr = @ir.instr_const_int(instr.result, value)
              known[instr.result] = Some(CIntVal(value))
              return Some(new_instr)
            }
            _ => ()
          }
        }
        _ => ()
      }
    }
    @ir.IntDiv | @ir.IntRem => {
      match result_ty {
        @ir.TInt(width, sign) => {
          match (known[instr.operands[0]], known[instr.operands[1]]) {
            (Some(CIntVal(a)), Some(CIntVal(b))) => {
              if b != 0L && !(@ir.is_signed(sign) && b == -1L) {
                let raw = if op == @ir.IntDiv { a / b } else { a % b }
                let value = truncate_to_width(raw, width, @ir.is_signed(sign))
                let new_instr = @ir.instr_const_int(instr.result, value)
                known[instr.result] = Some(CIntVal(value))
                return Some(new_instr)
              }
            }
            _ => ()
          }
        }
        _ => ()
      }
    }
    @ir.IntNeg => {
      match result_ty {
        @ir.TInt(width, sign) => {
          match known[instr.operands[0]] {
            Some(CIntVal(a)) => {
              let value = truncate_to_width(-a, width, @ir.is_signed(sign))
              let new_instr = @ir.instr_const_int(instr.result, value)
              known[instr.result] = Some(CIntVal(value))
              return Some(new_instr)
            }
            _ => ()
          }
        }
        _ => ()
      }
    }
    @ir.IntShl | @ir.IntShr => {
      match result_ty {
        @ir.TInt(width, sign) => {
          match (known[instr.operands[0]], known[instr.operands[1]]) {
            (Some(CIntVal(a)), Some(CIntVal(b))) => {
              let bits = int_width_bits(width)
              let count = (b % bits.to_int64()).to_int()
              let raw = if op == @ir.IntShl {
                a.lsl(count)
              } else if @ir.is_signed(sign) {
                a.asr(count)
              } else {
                a.lsr(count)
              }
              let value = truncate_to_width(raw, width, @ir.is_signed(sign))
              let new_instr = @ir.instr_const_int(instr.result, value)
              known[instr.result] = Some(CIntVal(value))
              return Some(new_instr)
            }
            _ => ()
          }
        }
        _ => ()
      }
    }
    @ir.IntCmp => {
      match (known[instr.operands[0]], known[instr.operands[1]]) {
        (Some(CIntVal(a)), Some(CIntVal(b))) => {
          let signed = match func.values[instr.operands[0]] {
            @ir.TInt(_, sign) => @ir.is_signed(sign)
            _ => true
          }
          let value = compare_ints(a, b, instr.pred, signed)
          let new_instr = @ir.instr_const_bool(instr.result, value)
          known[instr.result] = Some(CBoolVal(value))
          return Some(new_instr)
        }
        _ => ()
      }
    }
    @ir.BoolNot => {
      match known[instr.operands[0]] {
        Some(CBoolVal(v)) => {
          let value = !v
          let new_instr = @ir.instr_const_bool(instr.result, value)
          known[instr.result] = Some(CBoolVal(value))
          return Some(new_instr)
        }
        _ => ()
      }
    }
    @ir.BoolAnd | @ir.BoolOr => {
      match (known[instr.operands[0]], known[instr.operands[1]]) {
        (Some(CBoolVal(a)), Some(CBoolVal(b))) => {
          let value = if op == @ir.BoolAnd { a && b } else { a || b }
          let new_instr = @ir.instr_const_bool(instr.result, value)
          known[instr.result] = Some(CBoolVal(value))
          return Some(new_instr)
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
      let instr = instrs[i]
      // 标量常量登记。
      match instr.op {
        @ir.ConstInt =>
          if instr.result >= 0 {
            known[instr.result] = Some(CIntVal(instr.int_value))
          }
        @ir.ConstBool =>
          if instr.result >= 0 {
            known[instr.result] = Some(CBoolVal(instr.bool_value))
          }
        @ir.ConstChar =>
          if instr.result >= 0 {
            known[instr.result] = Some(CCharVal(instr.char_value))
          }
        _ => {
          match try_fold(func, instr, known) {
            Some(new_instr) => {
              instrs[i] = new_instr
              changed = true
            }
            None => ()
          }
        }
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
