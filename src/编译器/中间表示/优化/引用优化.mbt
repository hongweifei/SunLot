/// 引用计数、临时根与死槽位写入优化。
///
/// 同基本块内当两端之间均为纯计算时消去成对的 `RefInc`/`RefDec` 与
/// `RootPush`/`RootPop`；跨块时要求 `RootPop`/`RefDec` 所在块后支配
/// `RootPush`/`RefInc` 所在块，且所有从起点到终点不经过终点的路径上都没有
/// 安全点、调用、分配、根/引用/清理操作、错误退出等可观察屏障；引用计数对
/// 还要求区间内没有使用被保护值。死槽位写入只处理无地址逃逸、非根、非参数、
/// 未参与引用替换且不处于安全点活跃集合的槽位，并清理被后续覆盖的写入。
/// 若无法证明安全则保留原指令。


fn reference_cross_barrier(instr : Instr) -> Bool {
  match instr.kind {
    Safepoint(..) | RootPush(..) | RootPop(..) | RefInc(..) | RefDec(..)
    | RefReplace(..) | CleanupPush(..) | CleanupPop | CleanupExitTo(..)
    | Raise(..) | ReturnError(..) | Call(..) | CallFallible(..)
    | CallIndirect(..) | TailCall(..) | CallExternal(..) | Syscall(..)
    | PlatformPrim(..) => true
    _ => is_allocation_instruction(instr)
  }
}

fn compute_reference_postdominators(func : Function) -> Array[Array[Bool]] {
  let n = func.blocks.length()
  if n == 0 {
    return []
  }
  let cfg = compute_cfg(func)
  let total = n + 1
  // 后支配采用最大不动点：普通块初始假设被所有块后支配，虚拟出口只后支配自身，
  // 迭代下降；这样含回边的循环头/体仍保留通向出口的后支配关系。
  let post : Array[Array[Bool]] = []
  for b in 0..<total {
    let row = Array::make(total, b < n)
    if b < n {
      row[b] = true
    } else {
      row[n] = true
    }
    post.push(row)
  }
  let succs : Array[Array[Int]] = []
  for b in 0..<n {
    let out : Array[Int] = []
    let raw_succs = if b < cfg.successors.length() {
      cfg.successors[b]
    } else {
      []
    }
    if raw_succs.length() == 0 {
      out.push(n)
    } else {
      for s in raw_succs {
        if s >= 0 && s < n {
          out.push(s)
        } else {
          out.push(n)
        }
      }
    }
    succs.push(out)
  }
  let mut changed = true
  let mut rounds = 0
  while changed && rounds < n * 8 + 16 {
    rounds = rounds + 1
    changed = false
    for b in 0..<n {
      for c in 0..<total {
        let mut value = c == b
        if !value {
          value = true
          for s in succs[b] {
            if !post[s][c] {
              value = false
              break
            }
          }
        }
        if post[b][c] != value {
          post[b][c] = value
          changed = true
        }
      }
    }
  }
  post
}

fn reference_region_blocks(
  func : Function,
  start : Int,
  stop : Int,
) -> Array[Int] {
  let n = func.blocks.length()
  let cfg = compute_cfg(func)
  let seen : Array[Bool] = Array::make(n, false)
  let order : Array[Int] = []
  let queue : Array[Int] = []
  if start >= 0 && start < n {
    seen[start] = true
    queue.push(start)
  }
  let mut head = 0
  while head < queue.length() {
    let current = queue[head]
    head = head + 1
    order.push(current)
    if current == stop {
      continue
    }
    let succs = if current < cfg.successors.length() {
      cfg.successors[current]
    } else {
      []
    }
    for s in succs {
      if s >= 0 && s < n && !seen[s] {
        seen[s] = true
        queue.push(s)
      }
    }
  }
  order
}

fn reference_region_clear(
  func : Function,
  start_block : Int,
  start_index : Int,
  stop_block : Int,
  stop_index : Int,
  is_ref : Bool,
  value : ValueId,
) -> Bool {
  let blocks = reference_region_blocks(func, start_block, stop_block)
  let mut saw_stop = false
  for b in blocks {
    if b == stop_block {
      saw_stop = true
    }
    let instrs = func.blocks[b].instrs
    let lo = if b == start_block { start_index + 1 } else { 0 }
    let hi = if b == stop_block { stop_index } else { instrs.length() }
    if lo > hi || lo < 0 || hi > instrs.length() {
      return false
    }
    for i in lo..<hi {
      let instr = instrs[i]
      if reference_cross_barrier(instr) {
        return false
      }
      if is_ref {
        for used in instr.uses() {
          if used == value {
            return false
          }
        }
      }
    }
  }
  saw_stop
}

fn mark_cross_block_reference_pair(
  func : Function,
  flags : Array[Array[Bool]],
  post : Array[Array[Bool]],
) -> Bool {
  let n = func.blocks.length()
  for a in 0..<n {
    let a_instrs = func.blocks[a].instrs
    for ia in 0..<a_instrs.length() {
      let first = a_instrs[ia]
      let (is_ref, value, want_pop) = match first.kind {
        RefInc(value~) => (true, value, false)
        RootPush(value~) => (false, value, true)
        _ => continue
      }
      for b in 0..<n {
        if b == a {
          continue
        }
        if a >= post.length() || b >= post[a].length() || !post[a][b] {
          continue
        }
        let b_instrs = func.blocks[b].instrs
        for ib in 0..<b_instrs.length() {
          let second = b_instrs[ib]
          let matched = match (is_ref, want_pop, second.kind) {
            (true, _, RefDec(value=other)) => other == value
            (false, _, RootPop(value=other)) => other == value
            _ => false
          }
          if !matched {
            continue
          }
          if reference_region_clear(
            func, a, ia, b, ib, is_ref, value,
          ) {
            flags[a][ia] = true
            flags[b][ib] = true
            return true
          }
        }
      }
    }
  }
  false
}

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
  let remove_flags : Array[Array[Bool]] = []
  let mut any = false
  for block in func.blocks {
    let flags = Array::make(block.instrs.length(), false)
    if mark_reference_pairs(block, flags) {
      any = true
    }
    remove_flags.push(flags)
  }
  if any {
    let old_safepoints = func.safepoints.copy()
    compact_block_instrs(func, remove_flags, old_safepoints)
    return true
  }
  let post = compute_reference_postdominators(func)
  let cross_flags : Array[Array[Bool]] = []
  for block in func.blocks {
    cross_flags.push(Array::make(block.instrs.length(), false))
  }
  if mark_cross_block_reference_pair(func, cross_flags, post) {
    let old_safepoints = func.safepoints.copy()
    compact_block_instrs(func, cross_flags, old_safepoints)
    return true
  }
  false
}

/// 对单个函数执行引用计数、根协议与死槽位覆盖优化；返回是否发生变化。
pub fn optimize_references_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<64 {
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
