/// 常量折叠与常量传播。
///
/// 在函数内以格值传播整数、布尔、字符与有限浮点常量；
/// 跟踪块参数与未取地址槽位的常量事实，并折叠可精确计算的指令。
/// 除零、余零、有符号除负一、越界移位与非有限浮点等边界情形保持原指令。

priv enum ConstVal {
  CIntVal(Int64)
  CBoolVal(Bool)
  CCharVal(Int)
  CFloatVal(Double)
}

priv enum ConstFact {
  CUnknown
  CKnown(ConstVal)
  COverdefined
}

fn const_val_equal(a : ConstVal, b : ConstVal) -> Bool {
  match (a, b) {
    (CIntVal(x), CIntVal(y)) => x == y
    (CBoolVal(x), CBoolVal(y)) => x == y
    (CCharVal(x), CCharVal(y)) => x == y
    (CFloatVal(x), CFloatVal(y)) =>
      if x.is_nan() && y.is_nan() {
        true
      } else {
        x == y && x.reinterpret_as_uint64() == y.reinterpret_as_uint64()
      }
    _ => false
  }
}

fn const_fact_equal(a : ConstFact, b : ConstFact) -> Bool {
  match (a, b) {
    (CUnknown, CUnknown) | (COverdefined, COverdefined) => true
    (CKnown(x), CKnown(y)) => const_val_equal(x, y)
    _ => false
  }
}

fn merge_const_fact(a : ConstFact, b : ConstFact) -> ConstFact {
  match (a, b) {
    (CUnknown, x) | (x, CUnknown) => x
    (CKnown(x), CKnown(y)) =>
      if const_val_equal(x, y) {
        CKnown(x)
      } else {
        COverdefined
      }
    (COverdefined, _) | (_, COverdefined) => COverdefined
  }
}

fn int_width_mask(w : IntWidth) -> Int64 {
  match w {
    I8 => 0xFFL
    I16 => 0xFFFFL
    I32 => 0xFFFFFFFFL
    I64 => -1L
  }
}

fn int_width_bits_local(w : IntWidth) -> Int {
  @ir.int_width_bits(w)
}

fn truncate_to_width(value : Int64, width : IntWidth, signed : Bool) -> Int64 {
  let bits = int_width_bits_local(width)
  if bits == 64 {
    return value
  }
  let mask = int_width_mask(width)
  let low = value & mask
  if signed {
    let sign_bit = 1L.lsl(bits - 1)
    if (low & sign_bit) != 0L {
      low - 1L.lsl(bits)
    } else {
      low
    }
  } else {
    low
  }
}

fn canonical_int_by_type(value : Int64, ty : Ty) -> Int64? {
  match ty {
    TInt(width, sign) =>
      Some(truncate_to_width(value, width, @ir.is_signed(sign)))
    _ => None
  }
}

fn compare_ints(left : Int64, right : Int64, pred : Pred, signed : Bool) -> Bool {
  if signed {
    match pred {
      PEqual => left == right
      PNotEqual => left != right
      PLess => left < right
      PLessEqual => left <= right
      PGreater => left > right
      PGreaterEqual => left >= right
    }
  } else {
    let l = left.reinterpret_as_uint64()
    let r = right.reinterpret_as_uint64()
    match pred {
      PEqual => l == r
      PNotEqual => l != r
      PLess => l < r
      PLessEqual => l <= r
      PGreater => l > r
      PGreaterEqual => l >= r
    }
  }
}

fn eval_int_binary(
  op : IntBinOp,
  left : Int64,
  right : Int64,
  width : IntWidth,
  signed : Bool,
) -> ConstVal? {
  let mask = int_width_mask(width)
  let ua = left.reinterpret_as_uint64()
  let ub = right.reinterpret_as_uint64()
  let raw : Int64? = match op {
    IntAdd => Some((ua + ub).reinterpret_as_int64())
    IntSub => Some((ua - ub).reinterpret_as_int64())
    IntMul => Some((ua * ub).reinterpret_as_int64())
    IntAnd => Some((ua & ub).reinterpret_as_int64())
    IntOr => Some((ua | ub).reinterpret_as_int64())
    IntXor => Some((ua ^ ub).reinterpret_as_int64())
    IntDiv | IntRem => {
      if signed {
        if right == 0L || right == -1L {
          None
        } else {
          let raw_value = if op is IntDiv { left / right } else { left % right }
          Some(raw_value)
        }
      } else {
        let ul = ua & mask.reinterpret_as_uint64()
        let ur = ub & mask.reinterpret_as_uint64()
        if ur == 0UL {
          None
        } else {
          Some((if op is IntDiv { ul / ur } else { ul % ur }).reinterpret_as_int64())
        }
      }
    }
    IntShl | IntShr => {
      let bits = int_width_bits_local(width)
      if right < 0L || right >= bits.to_int64() {
        None
      } else {
        let count = right.to_int()
        if op is IntShl {
          Some((ua.lsl(count)).reinterpret_as_int64())
        } else if signed {
          Some(left.asr(count))
        } else {
          Some((ua.lsr(count)).reinterpret_as_int64())
        }
      }
    }
  }
  match raw {
    Some(value) => Some(CIntVal(truncate_to_width(value, width, signed)))
    None => None
  }
}

fn eval_float_binary(
  op : FloatBinOp,
  left : Double,
  right : Double,
) -> ConstVal? {
  if left.is_nan() || right.is_nan() {
    return None
  }
  if op is FloatDiv && right == 0.0 {
    return None
  }
  let value = match op {
    FloatAdd => left + right
    FloatSub => left - right
    FloatMul => left * right
    FloatDiv => left / right
  }
  if value.is_nan() || !value.is_finite() {
    None
  } else {
    Some(CFloatVal(value))
  }
}

fn eval_float_compare(
  pred : Pred,
  left : Double,
  right : Double,
) -> Bool? {
  if left.is_nan() || right.is_nan() {
    return None
  }
  Some(match pred {
    PEqual => left == right
    PNotEqual => left != right
    PLess => left < right
    PLessEqual => left <= right
    PGreater => left > right
    PGreaterEqual => left >= right
  })
}

fn get_fact(facts : Array[ConstFact], value : Int) -> ConstFact {
  if value >= 0 && value < facts.length() {
    facts[value]
  } else {
    COverdefined
  }
}

fn eval_instruction_fact(
  func : Function,
  instr : Instr,
  facts : Array[ConstFact],
  slot_const : Array[ConstFact],
) -> ConstFact {
  let result = instr.result_id()
  if !result.is_valid() || result.to_int() >= func.values.length() {
    return COverdefined
  }
  let result_ty = func.value_ty_at(result)
  match instr.kind {
    ConstInt(value~, ..) =>
      match canonical_int_by_type(value, result_ty) {
        Some(canonical) => CKnown(CIntVal(canonical))
        None => COverdefined
      }
    ConstBool(value~, ..) => CKnown(CBoolVal(value))
    ConstChar(value~, ..) => CKnown(CCharVal(value))
    ConstFloat(value~, ..) =>
      match result_ty {
        TFloat(F64) => CKnown(CFloatVal(value))
        _ => COverdefined
      }
    SlotRead(slot~, ..) =>
      if slot.is_valid() && slot.to_int() < slot_const.length() {
        slot_const[slot.to_int()]
      } else {
        COverdefined
      }
    IntBin(op~, lhs~, rhs~, ..) =>
      match result_ty {
        TInt(width, sign) => {
          let lf = get_fact(facts, lhs.to_int())
          let rf = get_fact(facts, rhs.to_int())
          match (lf, rf) {
            (CUnknown, _) | (_, CUnknown) => CUnknown
            (CKnown(CIntVal(a)), CKnown(CIntVal(b))) =>
              match eval_int_binary(op, a, b, width, @ir.is_signed(sign)) {
                Some(value) => CKnown(value)
                None => COverdefined
              }
            _ => COverdefined
          }
        }
        _ => COverdefined
      }
    IntNeg(src~, ..) =>
      match result_ty {
        TInt(width, sign) =>
          match get_fact(facts, src.to_int()) {
            CUnknown => CUnknown
            CKnown(CIntVal(a)) => {
              let neg = (0UL - a.reinterpret_as_uint64()).reinterpret_as_int64()
              CKnown(CIntVal(truncate_to_width(
                neg, width, @ir.is_signed(sign),
              )))
            }
            _ => COverdefined
          }
        _ => COverdefined
      }
    IntCmp(pred~, lhs~, rhs~, ..) => {
      let signed = match func.value_ty_at(lhs) {
        TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      match (get_fact(facts, lhs.to_int()), get_fact(facts, rhs.to_int())) {
        (CUnknown, _) | (_, CUnknown) => CUnknown
        (CKnown(CIntVal(a)), CKnown(CIntVal(b))) =>
          CKnown(CBoolVal(compare_ints(a, b, pred, signed)))
        _ => COverdefined
      }
    }
    Convert(op~, src~, ..) =>
      match result_ty {
        TInt(width, sign) => {
          let src_ty = if src.is_valid() && src.to_int() < func.values.length() {
            func.value_ty_at(src)
          } else {
            TUnit
          }
          let convertible = match (op, src_ty) {
            (IntTrunc, TInt(_, _)) | (IntExtend, TInt(_, _))
            | (IntZext, TInt(_, _)) | (IntCast, TInt(_, _)) => true
            (IntCast, TChar) => true
            _ => false
          }
          if !convertible {
            COverdefined
          } else {
            match get_fact(facts, src.to_int()) {
              CUnknown => CUnknown
              CKnown(CIntVal(value)) => CKnown(CIntVal(
                truncate_to_width(value, width, @ir.is_signed(sign)),
              ))
              CKnown(CCharVal(value)) => CKnown(CIntVal(
                truncate_to_width(value.to_int64(), width, @ir.is_signed(sign)),
              ))
              _ => COverdefined
            }
          }
        }
        _ => COverdefined
      }
    BoolNot(src~, ..) =>
      match get_fact(facts, src.to_int()) {
        CUnknown => CUnknown
        CKnown(CBoolVal(value)) => CKnown(CBoolVal(!value))
        _ => COverdefined
      }
    BoolBin(op~, lhs~, rhs~, ..) =>
      match (get_fact(facts, lhs.to_int()), get_fact(facts, rhs.to_int())) {
        (CUnknown, _) | (_, CUnknown) => CUnknown
        (CKnown(CBoolVal(a)), CKnown(CBoolVal(b))) =>
          CKnown(CBoolVal(
            if op is BoolAnd { a && b } else { a || b },
          ))
        _ => COverdefined
      }
    FloatBin(op~, lhs~, rhs~, ..) =>
      match result_ty {
        TFloat(F64) =>
          match (get_fact(facts, lhs.to_int()), get_fact(facts, rhs.to_int())) {
            (CUnknown, _) | (_, CUnknown) => CUnknown
            (CKnown(CFloatVal(a)), CKnown(CFloatVal(b))) =>
              match eval_float_binary(op, a, b) {
                Some(value) => CKnown(value)
                None => COverdefined
              }
            _ => COverdefined
          }
        _ => COverdefined
      }
    FloatNeg(src~, ..) =>
      match result_ty {
        TFloat(F64) =>
          match get_fact(facts, src.to_int()) {
            CUnknown => CUnknown
            CKnown(CFloatVal(value)) =>
              if value.is_nan() || value == 0.0 {
                COverdefined
              } else {
                CKnown(CFloatVal(-value))
              }
            _ => COverdefined
          }
        _ => COverdefined
      }
    FloatCmp(pred~, lhs~, rhs~, ..) =>
      match (get_fact(facts, lhs.to_int()), get_fact(facts, rhs.to_int())) {
        (CUnknown, _) | (_, CUnknown) => CUnknown
        (CKnown(CFloatVal(a)), CKnown(CFloatVal(b))) =>
          match eval_float_compare(pred, a, b) {
            Some(value) => CKnown(CBoolVal(value))
            None => COverdefined
          }
        _ => COverdefined
      }
    _ => COverdefined
  }
}

fn is_slot_const_candidate(func : Function, facts : FunctionFacts, slot : Int) -> Bool {
  slot >= 0 && slot < func.slots.length() &&
  !func.slots[slot].is_param && !func.slots[slot].root &&
  !facts.slot_addressed[slot] && !facts.slot_replaced[slot] &&
  facts.slot_written_same[slot] >= 0
}

fn solve_constant_facts(
  func : Function,
  facts : FunctionFacts,
  slot_const : Array[ConstFact],
) -> Array[ConstFact] {
  let count = func.values.length()
  let facts_arr : Array[ConstFact] = Array::make(count, CUnknown)
  let branches = collect_function_branches(func)
  let max_rounds = count * 4 + 32
  let mut round = 0
  let mut changed = true
  while changed && round < max_rounds {
    round = round + 1
    changed = false
    for b in 0..<func.blocks.length() {
      let params = func.blocks[b].params
      for pi in 0..<params.length() {
        let param = params[pi].to_int()
        let mut incoming = CUnknown
        let mut edge_count = 0
        for branch in branches {
          if branch.target == b {
            edge_count = edge_count + 1
            if pi < branch.args.length() {
              incoming = merge_const_fact(
                incoming, get_fact(facts_arr, branch.args[pi].to_int()),
              )
            }
          }
        }
        let new_fact = if edge_count == 0 {
          COverdefined
        } else {
          incoming
        }
        let merged = merge_const_fact(facts_arr[param], new_fact)
        if !const_fact_equal(merged, facts_arr[param]) {
          facts_arr[param] = merged
          changed = true
        }
      }
    }
    for b in 0..<func.blocks.length() {
      let instrs = func.blocks[b].instrs
      for i in 0..<instrs.length() {
        let instr = instrs[i]
        let result = instr.result_id()
        if result.is_valid() && result.to_int() < count {
          let raw_result = result.to_int()
          let new_fact = eval_instruction_fact(func, instr, facts_arr, slot_const)
          let merged = merge_const_fact(facts_arr[raw_result], new_fact)
          if !const_fact_equal(merged, facts_arr[raw_result]) {
            facts_arr[raw_result] = merged
            changed = true
          }
        }
      }
    }
  }
  let _ = facts
  facts_arr
}

fn solve_slot_constants_and_values(
  func : Function,
  facts : FunctionFacts,
) -> (Array[ConstFact], Array[ConstFact]) {
  let slot_const : Array[ConstFact] = Array::make(func.slots.length(), COverdefined)
  let mut value_facts = solve_constant_facts(func, facts, slot_const)
  let mut changed = true
  let mut rounds = 0
  while changed && rounds < 8 {
    rounds = rounds + 1
    changed = false
    for slot in 0..<func.slots.length() {
      if !is_slot_const_candidate(func, facts, slot) {
        if !const_fact_equal(slot_const[slot], COverdefined) {
          slot_const[slot] = COverdefined
          changed = true
        }
        continue
      }
      let write_value = facts.slot_written_same[slot]
      let fact = get_fact(value_facts, write_value)
      if !const_fact_equal(fact, slot_const[slot]) {
        slot_const[slot] = fact
        changed = true
      }
    }
    if changed {
      value_facts = solve_constant_facts(func, facts, slot_const)
    }
  }
  (slot_const, value_facts)
}

fn const_instr_for(
  result : ValueId,
  result_ty : Ty,
  value : ConstVal,
  pos : SourcePos?,
) -> Instr? {
  let base : Instr? = match (result_ty, value) {
    (TInt(width, sign), CIntVal(raw)) => {
      let canonical = truncate_to_width(raw, width, @ir.is_signed(sign))
      Some(@ir.instr_const_int(result, canonical))
    }
    (TBool, CBoolVal(v)) => Some(@ir.instr_const_bool(result, v))
    (TChar, CCharVal(v)) => Some(@ir.instr_const_char(result, v))
    (TFloat(F64), CFloatVal(v)) => Some(@ir.instr_const_float(result, v))
    _ => None
  }
  match base {
    Some(instr) => match pos {
      Some(found) => Some({ ..instr, pos: found })
      None => Some(instr)
    }
    None => None
  }
}

fn instruction_can_be_replaced(instr : Instr) -> Bool {
  match instr.kind {
    ConstInt(..) | ConstBool(..) | ConstChar(..) | ConstFloat(..) => false
    SlotRead(..) | IntBin(..) | IntNeg(..) | IntCmp(..) | Convert(..)
    | BoolNot(..) | BoolBin(..) | FloatBin(..) | FloatNeg(..)
    | FloatCmp(..) => true
    _ => false
  }
}

fn fold_function_once(func : Function) -> Bool {
  let facts = compute_function_facts(func)
  let (slot_const, value_facts) = solve_slot_constants_and_values(func, facts)
  let def_use = compute_def_use(func)
  let mut changed = false
  // 先把常量结果的纯计算替换为常量指令，保留原结果编号与位置。
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      let instr = instrs[i]
      if !instruction_can_be_replaced(instr) {
        continue
      }
      let result = instr.result_id()
      if !result.is_valid() || result.to_int() >= func.values.length() {
        continue
      }
      match value_facts[result.to_int()] {
        CKnown(value) =>
          match const_instr_for(result, func.value_ty_at(result), value, Some(instr.pos)) {
            Some(replacement) => {
              instrs[i] = replacement
              changed = true
            }
            None => ()
          }
        _ => ()
      }
    }
  }
  // 块参数若全局为常量，则物化为入口常量并改写其全部使用。
  let pending_consts : Array[Instr] = []
  let value_map : Array[Int] = identity_map(func.values.length())
  for b in 0..<func.blocks.length() {
    for param in func.blocks[b].params {
      if !param.is_valid() || param.to_int() >= value_facts.length() {
        continue
      }
      let raw_param = param.to_int()
      if def_use.use_count[raw_param] == 0 {
        continue
      }
      match value_facts[raw_param] {
        CKnown(value) => {
          let new_value = ValueId::from_int(func.values.length())
          let ty = func.value_ty_at(param)
          match const_instr_for(new_value, ty, value, None) {
            Some(instr) => {
              func.values.push(ty)
              pending_consts.push(instr)
              value_map[raw_param] = new_value.to_int()
              changed = true
            }
            None => ()
          }
        }
        _ => ()
      }
    }
  }
  if pending_consts.length() > 0 {
    let entry = func.blocks[0]
    let existing = entry.instrs
    let merged : Array[Instr] = []
    for instr in pending_consts {
      merged.push(instr)
    }
    for instr in existing {
      merged.push(instr)
    }
    entry.instrs.clear()
    for instr in merged {
      entry.instrs.push(instr)
    }
    let shift = pending_consts.length()
    for i in 0..<func.safepoints.length() {
      let sp = func.safepoints[i]
      if sp.block.to_int() == 0 {
        func.safepoints[i] = {
          ..sp,
          instr_index: sp.instr_index + shift,
        }
      }
    }
  }
  if !has_identity_value_map(value_map) {
    rewrite_value_uses(func, value_map)
    changed = true
  }
  changed
}

fn has_identity_value_map(map : Array[Int]) -> Bool {
  for v in map {
    if v >= 0 {
      return false
    }
  }
  true
}

/// 对单个函数执行常量折叠与传播；返回是否发生变化。
pub fn fold_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    if fold_function_once(func) {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行常量折叠与传播。
pub fn fold_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && fold_function(func) {
      changed = true
    }
  }
  changed
}
