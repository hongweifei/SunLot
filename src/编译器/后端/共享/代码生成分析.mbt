/// 架构后端共享的代码生成分析。
///
/// 集中定义与目标架构无关的安全点判定与活跃集合求解，
/// 供 x86_64 与 AArch64 生成器共用，避免镜像实现分叉。

/// 判断指令是否为安全点，用于记录栈映射。
pub fn is_safepoint(instr : @ir.Instr) -> Bool {
  match instr.kind {
    @ir.Call(..) | @ir.CallIndirect(..) | @ir.CallFallible(..)
    | @ir.CallExternal(..) | @ir.Syscall(..) | @ir.PlatformPrim(..)
    | @ir.Safepoint(..) | @ir.Alloc(..) | @ir.StructNew(..)
    | @ir.TupleNew(..) | @ir.ArrayNew(..) | @ir.FixedArrayNew(..)
    | @ir.StringNew(..) | @ir.TextConcat(..) | @ir.TextSlice(..)
    | @ir.BytesNew(..) | @ir.MapNew(..) | @ir.MapIter(..)
    | @ir.TableNew(..) | @ir.EnumNew(..) | @ir.ErrorNew(..)
    | @ir.ClosureNew(..) | @ir.RefReplace(..) | @ir.RefCellNew(..) => true
    _ => false
  }
}

fn instruction_use_def(
  instr : @ir.Instr,
  value_count : Int,
  slot_count : Int,
) -> (Array[Int], Array[Int]) {
  let uses : Array[Int] = []
  let defs : Array[Int] = []
  match instr.kind {
    @ir.Safepoint(live_slots~, ..) => {
      for slot in live_slots {
        if slot.is_valid() && slot.to_int() < slot_count {
          uses.push(value_count + slot.to_int())
        }
      }
    }
    _ => {
      for value in instr.uses() {
        if value.is_valid() && value.to_int() < value_count {
          uses.push(value.to_int())
        }
      }
    }
  }
  match instr.kind {
    @ir.SlotRead(slot~, ..) | @ir.SlotAddr(slot~, ..) | @ir.AddrOf(slot~, ..) => {
      if slot.is_valid() && slot.to_int() < slot_count {
        uses.push(value_count + slot.to_int())
      }
    }
    @ir.SlotWrite(slot~, ..) => {
      if slot.is_valid() && slot.to_int() < slot_count {
        defs.push(value_count + slot.to_int())
      }
    }
    @ir.RefReplace(slot~, ..) => {
      if slot.is_valid() && slot.to_int() < slot_count {
        uses.push(value_count + slot.to_int())
        defs.push(value_count + slot.to_int())
      }
    }
    _ => ()
  }
  let result = instr.result_id()
  if result.is_valid() && result.to_int() < value_count {
    defs.push(result.to_int())
  }
  (uses, defs)
}

fn cell_is_managed(func : @ir.Function, value_count : Int, cell : Int) -> Bool {
  if cell < value_count {
    @ir.is_managed(func.values[cell])
  } else {
    let slot = cell - value_count
    slot >= 0 && slot < func.slots.length() && @ir.is_managed(func.slots[slot].ty)
  }
}

/// 求解每个基本块每条指令处的活跃受管理值/槽位栈偏移。
pub fn compute_live_sets(
  func : @ir.Function,
  value_offsets : Array[Int],
  slot_offsets : Array[Int],
) -> Array[Array[Array[Int]]] {
  let blocks = func.blocks.length()
  let value_count = func.values.length()
  let slot_count = func.slots.length()
  let cells = value_count + slot_count
  let live_in : Array[Array[Bool]] = []
  let live_out : Array[Array[Bool]] = []
  for _ in 0..<blocks {
    live_in.push(Array::make(cells, false))
    live_out.push(Array::make(cells, false))
  }
  let succs : Array[Array[Int]] = []
  for b in 0..<blocks {
    let list : Array[Int] = []
    let instrs = func.blocks[b].instrs
    if instrs.length() > 0 {
      for target in instrs[instrs.length() - 1].successors() {
        if target.is_valid() && target.to_int() < blocks {
          list.push(target.to_int())
        }
      }
    }
    succs.push(list)
  }
  let mut changed = true
  while changed {
    changed = false
    for b in 0..<blocks {
      let out = Array::make(cells, false)
      for succ in succs[b] {
        for c in 0..<cells {
          if live_in[succ][c] {
            out[c] = true
          }
        }
      }
      for c in 0..<cells {
        if live_out[b][c] != out[c] {
          live_out[b][c] = out[c]
          changed = true
        }
      }
      let live = out.copy()
      let instrs = func.blocks[b].instrs
      for i in 0..<instrs.length() {
        let idx = instrs.length() - 1 - i
        let (uses, defs) = instruction_use_def(instrs[idx], value_count, slot_count)
        for d in defs {
          live[d] = false
        }
        for u in uses {
          live[u] = true
        }
      }
      for c in 0..<cells {
        if live_in[b][c] != live[c] {
          live_in[b][c] = live[c]
          changed = true
        }
      }
    }
  }
  // 计算每条指令处的活跃受管理单元栈偏移。
  let result : Array[Array[Array[Int]]] = []
  for b in 0..<blocks {
    let instrs = func.blocks[b].instrs
    let per_instr : Array[Array[Int]] = []
    for _ in 0..<instrs.length() {
      per_instr.push([])
    }
    let live = live_out[b].copy()
    for i in 0..<instrs.length() {
      let idx = instrs.length() - 1 - i
      let instr = instrs[idx]
      let (uses, defs) = instruction_use_def(instr, value_count, slot_count)
      let at = live.copy()
      for u in uses {
        at[u] = true
      }
      let offsets : Array[Int] = []
      for c in 0..<cells {
        if at[c] && cell_is_managed(func, value_count, c) {
          if c < value_count {
            offsets.push(value_offsets[c])
          } else {
            offsets.push(slot_offsets[c - value_count])
          }
        }
      }
      per_instr[idx] = offsets
      for d in defs {
        live[d] = false
      }
      for u in uses {
        live[u] = true
      }
    }
    result.push(per_instr)
  }
  result
}
