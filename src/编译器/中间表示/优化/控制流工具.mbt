/// 控制流变换工具：块目标重映射、不可达块删除与安全点表块重编号。

fn block_map_lookup(map : Array[Int], block : Int) -> Int {
  if block >= 0 && block < map.length() {
    map[block]
  } else {
    -1
  }
}

/// 按块映射改写函数内全部指令的块目标；映射项为 -1 时保持原值（仅用于保留块）。
fn remap_instruction_blocks(func : Function, block_map : Array[Int]) -> Unit {
  let identity = identity_map(func.values.length())
  for block in func.blocks {
    let instrs = block.instrs
    for i in 0..<instrs.length() {
      instrs[i] = map_instr(
        instrs[i], identity, identity, block_map, identity, identity,
      )
    }
  }
}

fn remap_safepoint_block_indices(func : Function, block_map : Array[Int]) -> Unit {
  let kept : Array[Safepoint] = []
  for sp in func.safepoints {
    let mapped = block_map_lookup(block_map, sp.block.to_int())
    if mapped >= 0 {
      kept.push({ ..sp, block: BlockId::from_int(mapped) })
    }
  }
  func.safepoints.clear()
  for sp in kept {
    func.safepoints.push(sp)
  }
}

/// 删除不可达基本块并重编号剩余块；返回是否发生变化。
pub fn remove_unreachable_blocks(func : Function) -> Bool {
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  let mut any_dropped = false
  for b in 0..<n {
    if !cfg.reachable[b] {
      any_dropped = true
    }
  }
  if !any_dropped {
    return false
  }
  let block_map : Array[Int] = Array::make(n, -1)
  let mut next = 0
  for b in 0..<n {
    if cfg.reachable[b] {
      block_map[b] = next
      next = next + 1
    }
  }
  // 先改写保留块内的目标块编号。
  let identity = identity_map(func.values.length())
  let kept_blocks : Array[Block] = []
  for b in 0..<n {
    if !cfg.reachable[b] {
      continue
    }
    let block = func.blocks[b]
    let instrs = block.instrs
    for i in 0..<instrs.length() {
      instrs[i] = map_instr(
        instrs[i], identity, identity, block_map, identity, identity,
      )
    }
    kept_blocks.push({ ..block, id: BlockId::from_int(block_map[b]), instrs })
  }
  func.blocks.clear()
  for block in kept_blocks {
    func.blocks.push(block)
  }
  remap_safepoint_block_indices(func, block_map)
  true
}

/// 以给定新块列表替换函数块表，并同步块编号。
fn replace_function_blocks(func : Function, blocks : Array[Block]) -> Unit {
  func.blocks.clear()
  for i in 0..<blocks.length() {
    let block = blocks[i]
    func.blocks.push({ ..block, id: i, instrs: block.instrs })
  }
}
