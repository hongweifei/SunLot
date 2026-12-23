/// 复制传播与值化简。
///
/// 传播槽位副本、块参数副本与代数恒等式，改写使用但不在此处删除指令；
/// 后续死代码删除会移除已无使用的纯计算。读写需满足支配、初始化与无取地址前提。

fn direct_const_map(func : Function) -> Array[ConstVal?] {
  let count = func.values.length()
  let out : Array[ConstVal?] = Array::make(count, None)
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if result < 0 || result >= count {
        continue
      }
      match instr.kind {
        ConstInt(value~, ..) =>
          match canonical_int_by_type(value, func.values[result]) {
            Some(canonical) => out[result] = Some(CIntVal(canonical))
            None => ()
          }
        ConstBool(value~, ..) => out[result] = Some(CBoolVal(value))
        ConstChar(value~, ..) => out[result] = Some(CCharVal(value))
        ConstFloat(value~, ..) =>
          match func.values[result] {
            TFloat(F64) => out[result] = Some(CFloatVal(value))
            _ => ()
          }
        _ => ()
      }
    }
  }
  out
}

fn const_int_value(value : ConstVal?) -> Int64? {
  match value {
    Some(CIntVal(found)) => Some(found)
    _ => None
  }
}

fn const_bool_value(value : ConstVal?) -> Bool? {
  match value {
    Some(CBoolVal(found)) => Some(found)
    _ => None
  }
}

fn int_zero_for(ty : Ty) -> Int64? {
  match ty {
    TInt(_, _) => Some(0L)
    _ => None
  }
}

fn int_all_ones_for(ty : Ty) -> Int64? {
  match ty {
    TInt(width, sign) =>
      Some(truncate_to_width(-1L, width, @ir.is_signed(sign)))
    _ => None
  }
}

fn value_dominates_site(
  def_use : DefUseInfo,
  dom : DominatorInfo,
  value : Int,
  use_block : Int,
  use_index : Int,
) -> Bool {
  if value < 0 || value >= def_use.def_block.length() {
    return false
  }
  let def_b = def_use.def_block[value]
  if def_b < 0 {
    return false
  }
  if def_b == use_block {
    def_use.def_index[value] < use_index
  } else {
    dom.dominates(def_b, use_block)
  }
}

fn has_use_change(func : Function, value_map : Array[Int]) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      for v in instr.uses() {
        if map_index(value_map, v) != v {
          return true
        }
      }
    }
  }
  for action in func.cleanups {
    for v in action.args {
      if map_index(value_map, v) != v {
        return true
      }
    }
  }
  false
}

fn const_replacement_for(
  instr : Instr,
  func : Function,
  direct : Array[ConstVal?],
) -> Instr? {
  let result = instr.result_id()
  if result < 0 || result >= func.values.length() {
    return None
  }
  let ty = func.values[result]
  match instr.kind {
    IntBin(op~, lhs~, rhs~, ..) => {
      let lc = const_int_value(direct[lhs])
      let rc = const_int_value(direct[rhs])
      let zero = match int_zero_for(ty) {
        Some(value) => value
        None => return None
      }
      let all_ones = match int_all_ones_for(ty) {
        Some(value) => value
        None => return None
      }
      match op {
        IntMul => if lc is Some(0L) || rc is Some(0L) {
          Some({ ..@ir.instr_const_int(result, zero), pos: instr.pos })
        } else {
          None
        }
        IntAnd => if lc is Some(0L) || rc is Some(0L) {
          Some({ ..@ir.instr_const_int(result, zero), pos: instr.pos })
        } else {
          None
        }
        IntOr => if lc is Some(found) && found == all_ones ||
          rc is Some(found) && found == all_ones {
          Some({ ..@ir.instr_const_int(result, all_ones), pos: instr.pos })
        } else {
          None
        }
        IntXor => if lhs == rhs {
          Some({ ..@ir.instr_const_int(result, zero), pos: instr.pos })
        } else {
          None
        }
        _ => None
      }
    }
    IntCmp(pred~, lhs~, rhs~, ..) => {
      if lhs == rhs {
        match func.values[lhs] {
          TInt(_, _) => {
            let value = match pred {
              PEqual | PLessEqual | PGreaterEqual => true
              _ => false
            }
            Some({ ..@ir.instr_const_bool(result, value), pos: instr.pos })
          }
          _ => None
        }
      } else {
        None
      }
    }
    BoolBin(op~, lhs~, rhs~, ..) => {
      let lb = const_bool_value(direct[lhs])
      let rb = const_bool_value(direct[rhs])
      if op is BoolAnd {
        if lb is Some(false) || rb is Some(false) {
          Some({ ..@ir.instr_const_bool(result, false), pos: instr.pos })
        } else {
          None
        }
      } else if lb is Some(true) || rb is Some(true) {
        Some({ ..@ir.instr_const_bool(result, true), pos: instr.pos })
      } else {
        None
      }
    }
    _ => None
  }
}

fn alias_for_instr(
  instr : Instr,
  func : Function,
  facts : FunctionFacts,
  direct : Array[ConstVal?],
  def_use : DefUseInfo,
  dom : DominatorInfo,
  not_source : Array[Int],
  neg_source : Array[Int],
  result_block : Int,
  result_index : Int,
) -> Int {
  let result = instr.result_id()
  if result < 0 {
    return -1
  }
  let ty = func.values[result]
  match instr.kind {
    IntBin(op~, lhs~, rhs~, ..) => {
      let lc = const_int_value(direct[lhs])
      let rc = const_int_value(direct[rhs])
      match op {
        IntAdd =>
          if rc is Some(0L) {
            lhs
          } else if lc is Some(0L) {
            rhs
          } else {
            -1
          }
        IntSub => if rc is Some(0L) {
          lhs
        } else {
          -1
        }
        IntMul =>
          if rc is Some(1L) {
            lhs
          } else if lc is Some(1L) {
            rhs
          } else {
            -1
          }
        IntDiv => if rc is Some(1L) && matches_int_type(ty) {
          lhs
        } else {
          -1
        }
        IntAnd =>
          match int_all_ones_for(ty) {
            Some(all_ones) =>
              if rc is Some(found) && found == all_ones {
                lhs
              } else if lc is Some(found) && found == all_ones {
                rhs
              } else {
                -1
              }
            None => -1
          }
        IntOr =>
          if rc is Some(0L) {
            lhs
          } else if lc is Some(0L) {
            rhs
          } else {
            -1
          }
        IntXor =>
          if rc is Some(0L) {
            lhs
          } else if lc is Some(0L) {
            rhs
          } else if lhs == rhs {
            // 零值由常量替换路径处理。
            -1
          } else {
            -1
          }
        IntShl | IntShr => if rc is Some(0L) {
          lhs
        } else {
          -1
        }
        IntRem => -1
      }
    }
    BoolBin(op~, lhs~, rhs~, ..) => {
      let lb = const_bool_value(direct[lhs])
      let rb = const_bool_value(direct[rhs])
      if op is BoolAnd {
        if lb is Some(true) {
          rhs
        } else if rb is Some(true) {
          lhs
        } else {
          -1
        }
      } else if lb is Some(false) {
        rhs
      } else if rb is Some(false) {
        lhs
      } else {
        -1
      }
    }
    BoolNot(src~, ..) => if src >= 0 && src < not_source.length() &&
      not_source[src] >= 0 {
      not_source[src]
    } else {
      -1
    }
    IntNeg(src~, ..) => if src >= 0 && src < neg_source.length() &&
      neg_source[src] >= 0 {
      neg_source[src]
    } else {
      -1
    }
    Convert(op~, src~, ..) =>
      if op is IntCast || op is IntTrunc || op is IntExtend || op is IntZext {
        if src >= 0 && src < func.values.length() &&
          @ir.ty_equal(func.values[src], ty) {
          src
        } else {
          -1
        }
      } else {
        -1
      }
    SlotRead(slot~, ..) =>
      if slot >= 0 && slot < func.slots.length() &&
        is_slot_const_candidate(func, facts, slot) &&
        !@ir.is_managed(func.slots[slot].ty) {
        let source = facts.slot_written_same[slot]
        if source >= 0 &&
          value_dominates_site(def_use, dom, source, result_block, result_index) {
          source
        } else {
          -1
        }
      } else {
        -1
      }
    _ => -1
  }
}

fn matches_int_type(ty : Ty) -> Bool {
  match ty {
    TInt(_, _) => true
    _ => false
  }
}

fn simplify_values_once(func : Function) -> Bool {
  let core_facts = compute_function_facts(func)
  let def_use = compute_def_use(func)
  let dom = compute_dominators(func)
  let direct = direct_const_map(func)
  let not_source : Array[Int] = Array::make(func.values.length(), -1)
  let neg_source : Array[Int] = Array::make(func.values.length(), -1)
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if result < 0 {
        continue
      }
      match instr.kind {
        BoolNot(src~, ..) =>
          if src >= 0 && src < not_source.length() {
            not_source[result] = src
          }
        IntNeg(src~, ..) =>
          if src >= 0 && src < neg_source.length() {
            neg_source[result] = src
          }
        _ => ()
      }
    }
  }
  let alias : Array[Int] = identity_map(func.values.length())
  let mut changed = false
  // 块参数副本：所有入边实参相同且该值支配目标块时传播。
  let branches = collect_function_branches(func)
  let cfg = compute_cfg(func)
  for b in 0..<func.blocks.length() {
    if !cfg.reachable[b] {
      continue
    }
    let params = func.blocks[b].params
    for pi in 0..<params.length() {
      let param = params[pi]
      if param < 0 || param >= func.values.length() {
        continue
      }
      let mut seen = 0
      let mut candidate = -1
      let mut consistent = true
      for branch in branches {
        if branch.target == b {
          if pi >= branch.args.length() {
            consistent = false
            break
          }
          let arg = branch.args[pi]
          if seen == 0 {
            candidate = arg
          } else if candidate != arg {
            consistent = false
            break
          }
          seen = seen + 1
        }
      }
      if seen == 0 || !consistent || candidate < 0 || candidate == param ||
        candidate >= func.values.length() {
        continue
      }
      if !@ir.ty_equal(func.values[candidate], func.values[param]) {
        continue
      }
      let def_block = def_use.def_block[candidate]
      if def_block < 0 || def_block == b || !dom.dominates(def_block, b) {
        continue
      }
      alias[param] = candidate
    }
  }
  // 指令级恒等式、槽位副本与常量替换。
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      let instr = instrs[i]
      match const_replacement_for(instr, func, direct) {
        Some(replacement) => {
          instrs[i] = replacement
          changed = true
          continue
        }
        None => ()
      }
      let source = alias_for_instr(
        instr, func, core_facts, direct, def_use, dom, not_source,
        neg_source, b, i,
      )
      if source >= 0 {
        let result = instr.result_id()
        if result >= 0 && result < alias.length() && source != result {
          alias[result] = source
        }
      }
    }
  }
  let resolved = resolve_value_map(alias)
  if has_use_change(func, resolved) {
    rewrite_value_uses(func, resolved)
    changed = true
  }
  changed
}

/// 对单个函数执行复制传播与值化简；返回是否发生变化。
pub fn simplify_values_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<8 {
    if simplify_values_once(func) {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行复制传播与值化简。
pub fn simplify_values_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && simplify_values_function(func) {
      changed = true
    }
  }
  changed
}
