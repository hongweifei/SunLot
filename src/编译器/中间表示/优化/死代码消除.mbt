/// 死代码删除与简单控制流清理。
///
/// 删除未使用的安全纯计算、不可达基本块、可判定的死分支/多路跳转与冗余跳转；
/// 保留所有可能触发陷阱、内存读写、调用、分配、错误处理、清理、根与引用计数指令。

fn constant_bool_values(func : Function) -> Array[Bool?] {
  let out : Array[Bool?] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if !result.is_valid() || result.to_int() >= out.length() {
        continue
      }
      match instr.kind {
        ConstBool(value~, ..) => out[result.to_int()] = Some(value)
        _ => ()
      }
    }
  }
  out
}

fn constant_int_values(func : Function) -> Array[Int64?] {
  let out : Array[Int64?] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if !result.is_valid() || result.to_int() >= out.length() {
        continue
      }
      match instr.kind {
        ConstInt(value~, ..) =>
          match canonical_int_by_type(value, func.value_ty_at(result)) {
            Some(canonical) => out[result.to_int()] = Some(canonical)
            None => ()
          }
        _ => ()
      }
    }
  }
  out
}

fn same_target(a : BranchTarget, b : BranchTarget) -> Bool {
  if a.block != b.block || a.args.length() != b.args.length() {
    return false
  }
  for i in 0..<a.args.length() {
    if a.args[i] != b.args[i] {
      return false
    }
  }
  true
}

fn jump_to_target(target : BranchTarget, pos : SourcePos) -> Instr {
  { ..@ir.instr_jump(target.block, target.args), pos }
}

fn simplify_dead_terminators(func : Function) -> Bool {
  let bools = constant_bool_values(func)
  let ints = constant_int_values(func)
  let mut changed = false
  for block in func.blocks {
    let instrs = block.instrs
    if instrs.length() == 0 {
      continue
    }
    let last = instrs.length() - 1
    let term = instrs[last]
    match term.kind {
      CondJump(cond~, then_target~, else_target~) => {
        if same_target(then_target, else_target) {
          instrs[last] = jump_to_target(then_target, term.pos)
          changed = true
        } else if cond.is_valid() && cond.to_int() < bools.length() {
          match bools[cond.to_int()] {
            Some(value) => {
              let target = if value { then_target } else { else_target }
              instrs[last] = jump_to_target(target, term.pos)
              changed = true
            }
            None => ()
          }
        }
      }
      Switch(scrutinee~, cases~) => {
        if cases.length() == 1 {
          instrs[last] = jump_to_target(cases[0].target, term.pos)
          changed = true
        } else if cases.length() > 1 {
          let mut all_same = true
          for i in 1..<cases.length() {
            if !same_target(cases[0].target, cases[i].target) {
              all_same = false
              break
            }
          }
          if all_same {
            instrs[last] = jump_to_target(cases[0].target, term.pos)
            changed = true
          } else if scrutinee.is_valid() && scrutinee.to_int() < ints.length() {
            match ints[scrutinee.to_int()] {
              Some(value) => {
                let last_index = cases.length() - 1
                let mut chosen = last_index
                for i in 0..<last_index {
                  if value == i.to_int64() {
                    chosen = i
                    break
                  }
                }
                instrs[last] = jump_to_target(cases[chosen].target, term.pos)
                changed = true
              }
              None => ()
            }
          }
        }
      }
      _ => ()
    }
  }
  changed
}

fn remove_unused_pure_instrs(func : Function) -> Bool {
  let mut any_changed = false
  let mut again = true
  while again {
    again = false
    let def_use = compute_def_use(func)
    let facts = compute_function_facts(func)
    let dead_slots : Array[Bool] = Array::make(func.slots.length(), false)
    for s in 0..<func.slots.length() {
      let slot = func.slots[s]
      if !slot.root && !slot.is_param && !facts.slot_addressed[s] &&
        !facts.slot_replaced[s] && facts.slot_writes[s] > 0 &&
        facts.slot_reads[s] == 0 {
        dead_slots[s] = true
      }
    }
    for sp in func.safepoints {
      for slot in sp.live_slots {
        if slot.is_valid() && slot.to_int() < dead_slots.length() {
          dead_slots[slot.to_int()] = false
        }
      }
    }
    let old_safepoints = func.safepoints.copy()
    let block_maps : Array[Array[Int]] = []
    for b in 0..<func.blocks.length() {
      let block = func.blocks[b]
      let instrs = block.instrs
      let map : Array[Int] = Array::make(instrs.length(), -1)
      let kept : Array[Instr] = []
      for i in 0..<instrs.length() {
        let instr = instrs[i]
        let result = instr.result_id()
        let dead_slot_write = match instr.kind {
          SlotWrite(slot~, ..) =>
            slot.is_valid() && slot.to_int() < dead_slots.length() &&
            dead_slots[slot.to_int()]
          _ => false
        }
        let removable = dead_slot_write ||
          (result.is_valid() && result.to_int() < def_use.use_count.length() &&
          def_use.use_count[result.to_int()] == 0 &&
          is_dead_removable(instr) && !@ir.is_terminator(instr))
        if removable {
          again = true
          any_changed = true
        } else {
          map[i] = kept.length()
          kept.push(instr)
        }
      }
      block_maps.push(map)
      block.instrs.clear()
      for instr in kept {
        block.instrs.push(instr)
      }
    }
    if again {
      let new_safepoints : Array[Safepoint] = []
      for sp in old_safepoints {
        if sp.block.is_valid() && sp.block.to_int() < block_maps.length() {
          let map = block_maps[sp.block.to_int()]
          if sp.instr_index >= 0 && sp.instr_index < map.length() &&
            map[sp.instr_index] >= 0 {
            new_safepoints.push({
              ..sp,
              instr_index: map[sp.instr_index],
            })
          }
        }
      }
      func.safepoints.clear()
      for sp in new_safepoints {
        func.safepoints.push(sp)
      }
    }
  }
  any_changed
}

/// 对单个函数执行死代码删除；返回是否发生变化。
pub fn eliminate_dead_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    let mut round_changed = false
    if simplify_dead_terminators(func) {
      round_changed = true
    }
    if remove_unreachable_blocks(func) {
      round_changed = true
    }
    if remove_unused_pure_instrs(func) {
      round_changed = true
    }
    if round_changed {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行死代码删除。
pub fn eliminate_dead_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && eliminate_dead_function(func) {
      changed = true
    }
  }
  changed
}
