/// 引用计数、临时根与死槽位写入优化。
///
/// 只在同基本块内、且两端的中间指令均为纯计算（不会触发分配、垃圾回收、
/// 调用、陷阱或根协议操作）时，消去成对的 `RefInc`/`RefDec` 与
/// `RootPush`/`RootPop`。死槽位写入只处理无地址逃逸、非根、非参数、
/// 未参与引用替换且不处于安全点活跃集合的槽位，并清理被后续覆盖的写入。
/// 若无法证明安全则保留原指令。

fn reference_neutral_instruction(instr : Instr) -> Bool {
  @ir.is_pure_deletable(instr) && !@ir.is_terminator(instr)
}

fn mark_reference_pairs(
  block : Block,
  flags : Array[Bool],
) -> Bool {
  let instrs = block.instrs
  let mut changed = false
  let mut i = 0
  while i + 1 < instrs.length() {
    let first = instrs[i]
    match first.kind {
      RefInc(value~) => {
        let mut j = i + 1
        while j < instrs.length() && reference_neutral_instruction(instrs[j]) {
          j = j + 1
        }
        if j < instrs.length() {
          match instrs[j].kind {
            RefDec(value=dec_value) if dec_value == value => {
              flags[i] = true
              flags[j] = true
              changed = true
              i = j + 1
              continue
            }
            _ => ()
          }
        }
      }
      RootPush(value~) => {
        let mut j = i + 1
        while j < instrs.length() && reference_neutral_instruction(instrs[j]) {
          j = j + 1
        }
        if j < instrs.length() {
          match instrs[j].kind {
            RootPop(value=pop_value) if pop_value == value => {
              flags[i] = true
              flags[j] = true
              changed = true
              i = j + 1
              continue
            }
            _ => ()
          }
        }
      }
      _ => ()
    }
    i = i + 1
  }
  changed
}

fn mark_dead_slot_overwrites(
  func : Function,
  block : Block,
  facts : FunctionFacts,
  flags : Array[Bool],
) -> Bool {
  let instrs = block.instrs
  let slot_count = func.slots.length()
  let eligible : Array[Bool] = Array::make(slot_count, false)
  for s in 0..<slot_count {
    let slot = func.slots[s]
    eligible[s] = !slot.root && !slot.is_param && !facts.slot_addressed[s] &&
      !facts.slot_replaced[s]
  }
  let last_write : Array[Int] = Array::make(slot_count, -1)
  let mut changed = false
  for i in 0..<instrs.length() {
    let instr = instrs[i]
    match instr.kind {
      SlotWrite(slot~, ..) => {
        let raw_slot = slot.to_int()
        if raw_slot >= 0 && raw_slot < slot_count && eligible[raw_slot] {
          if last_write[raw_slot] >= 0 {
            flags[last_write[raw_slot]] = true
            changed = true
          }
          last_write[raw_slot] = i
        }
        continue
      }
      SlotRead(slot~, ..) | SlotAddr(slot~, ..) | AddrOf(slot~, ..)
      | RefReplace(slot~, ..) => {
        let raw_slot = slot.to_int()
        if raw_slot >= 0 && raw_slot < slot_count {
          last_write[raw_slot] = -1
        }
        continue
      }
      Safepoint(live_slots~, ..) => {
        for slot in live_slots {
          let raw_slot = slot.to_int()
          if raw_slot >= 0 && raw_slot < slot_count {
            last_write[raw_slot] = -1
          }
        }
        continue
      }
      _ => ()
    }
    if @ir.is_terminator(instr) || @ir.has_side_effect(instr) {
      for s in 0..<slot_count {
        last_write[s] = -1
      }
    }
  }
  changed
}

fn compact_block_instrs(
  func : Function,
  remove_flags : Array[Array[Bool]],
  old_safepoints : Array[Safepoint],
) -> Unit {
  let maps : Array[Array[Int]] = []
  for b in 0..<func.blocks.length() {
    let block = func.blocks[b]
    let flags = remove_flags[b]
    let map : Array[Int] = Array::make(block.instrs.length(), -1)
    let kept : Array[Instr] = []
    for i in 0..<block.instrs.length() {
      if !flags[i] {
        map[i] = kept.length()
        kept.push(block.instrs[i])
      }
    }
    maps.push(map)
    block.instrs.clear()
    for instr in kept {
      block.instrs.push(instr)
    }
  }
  let new_safepoints : Array[Safepoint] = []
  for sp in old_safepoints {
    if sp.block >= 0 && sp.block < maps.length() {
      let map = maps[sp.block.to_int()]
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

fn optimize_references_once(func : Function) -> Bool {
  let facts = compute_function_facts(func)
  let remove_flags : Array[Array[Bool]] = []
  let mut any = false
  for block in func.blocks {
    let flags = Array::make(block.instrs.length(), false)
    if mark_reference_pairs(block, flags) {
      any = true
    }
    if mark_dead_slot_overwrites(func, block, facts, flags) {
      any = true
    }
    remove_flags.push(flags)
  }
  if any {
    let old_safepoints = func.safepoints.copy()
    compact_block_instrs(func, remove_flags, old_safepoints)
  }
  any
}

/// 对单个函数执行引用计数、根协议与死槽位覆盖优化；返回是否发生变化。
pub fn optimize_references_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    if optimize_references_once(func) {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行引用计数、根协议与死槽位覆盖优化。
pub fn eliminate_references_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && optimize_references_function(func) {
      changed = true
    }
  }
  changed
}
