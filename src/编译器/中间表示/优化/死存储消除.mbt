/// 控制流感知的死槽位写入消除。
///
/// 对非根、未取地址、未参与引用替换且未被安全点追踪的槽位，利用块级槽位
/// 活跃性逆向扫描每条写入；写入后槽位不再活跃且不跨调用/安全点可见时删除。
/// 非取地址槽位不可能被间接访问，因此其他指令不会使该槽位变活。

fn dead_store_eligible_slots(func : Function, facts : FunctionFacts) -> Array[Bool] {
  let count = func.slots.length()
  let eligible = Array::make(count, false)
  for s in 0..<count {
    let slot = func.slots[s]
    if slot.root || facts.slot_addressed[s] || facts.slot_replaced[s] {
      continue
    }
    if slot_in_any_safepoint(func, SlotId::from_int(s)) {
      continue
    }
    eligible[s] = true
  }
  eligible
}

fn eliminate_dead_stores_once(func : Function) -> Bool {
  let facts = compute_function_facts(func)
  let eligible = dead_store_eligible_slots(func, facts)
  let liveness = compute_liveness(func)
  let flags : Array[Array[Bool]] = []
  let mut changed = false
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    let block_flags = Array::make(instrs.length(), false)
    let live = liveness.slot_live_out[b].copy()
    let mut i = instrs.length()
    while i > 0 {
      i = i - 1
      let instr = instrs[i]
      match instr.kind {
        SlotRead(slot~, ..) | SlotAddr(slot~, ..) | AddrOf(slot~, ..)
        | RefReplace(slot~, ..) => {
          let raw = slot.to_int()
          if raw >= 0 && raw < live.length() {
            live[raw] = true
          }
        }
        Safepoint(live_slots~, ..) => for slot in live_slots {
          let raw = slot.to_int()
          if raw >= 0 && raw < live.length() {
            live[raw] = true
          }
        }
        SlotWrite(slot~, ..) => {
          let raw = slot.to_int()
          if raw >= 0 && raw < live.length() {
            if eligible[raw] && !live[raw] {
              block_flags[i] = true
              changed = true
            }
            // 写入覆盖旧值，写前旧值不再活跃。
            live[raw] = false
          }
        }
        _ => ()
      }
    }
    flags.push(block_flags)
  }
  if changed {
    remove_marked_instructions(func, flags)
  }
  changed
}

/// 对单个函数执行控制流感知的死存储消除；返回是否发生变化。
pub fn eliminate_dead_stores_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    if eliminate_dead_stores_once(func) {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行控制流感知的死存储消除。
pub fn eliminate_dead_stores_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && eliminate_dead_stores_function(func) {
      changed = true
    }
  }
  changed
}
