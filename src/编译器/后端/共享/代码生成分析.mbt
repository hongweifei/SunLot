/// 架构后端共享的代码生成分析。
///
/// 集中定义与目标架构无关的安全点判定与活跃集合求解，
/// 供 x86_64 与 AArch64 生成器共用，避免镜像实现分叉。

/// 判断指令是否为安全点，用于记录栈映射。
pub fn is_safepoint(instr : @ir.Instr) -> Bool {
  instr.is_safepoint()
}

/// 内部调用约定中的实参传递位置。
///
/// 标量实参优先占用各自类别的寄存器，超出后按 8 字节栈单元传递；
/// 128 位向量占用连续两个整数寄存器，寄存器不足时低半与高半依次占用
/// 两个 8 字节栈单元。`stack_offset` 为相对首个栈实参的字节偏移。
pub(all) struct ArgumentPlacement {
  in_reg : Bool
  is_vector : Bool
  is_float : Bool
  reg : Int
  stack_offset : Int
}

/// 判断向量广播是否需要把通道位模式从低通道复制到 64 位全部通道。
pub fn splat_needs_pack(shape : @ir.VecShape) -> Bool {
  match shape {
    @ir.V128Bits | @ir.I64x2 | @ir.F64x2 => false
    @ir.I8x16 | @ir.I16x8 | @ir.I32x4 | @ir.F32x4 => true
  }
}

/// 返回向量广播时重复倍率，将单个通道位模式复制到 64 位全部通道。
pub fn splat_multiplier(shape : @ir.VecShape) -> UInt64 {
  match shape {
    @ir.V128Bits | @ir.I64x2 | @ir.F64x2 => 1UL
    @ir.I8x16 => 0x0101010101010101UL
    @ir.I16x8 => 0x0001000100010001UL
    @ir.I32x4 | @ir.F32x4 => 0x0000000100000001UL
  }
}

/// 返回函数声明的实参类型列表。
pub fn param_types(params : Array[@ir.Param]) -> Array[@ir.Ty] {
  let types : Array[@ir.Ty] = []
  for p in params {
    types.push(p.ty)
  }
  types
}

/// 按内部调用约定规划实参的寄存器或栈位置。
///
/// `int_reg_limit` 与 `float_reg_limit` 为本架构可用实参寄存器数量；
/// `initial_int`、`initial_float` 为已被隐式参数占用后的起始下标。
/// 返回实参位置列表与未对齐的栈字节数。
pub fn plan_arguments(
  params : Array[@ir.Ty],
  int_reg_limit : Int,
  float_reg_limit : Int,
  initial_int : Int,
  initial_float : Int,
) -> (Array[ArgumentPlacement], Int) {
  let placements : Array[ArgumentPlacement] = []
  let mut int_index = initial_int
  let mut float_index = initial_float
  let mut stack_offset = 0
  for ty in params {
    if @ir.is_vector(ty) {
      if int_index + 2 <= int_reg_limit {
        placements.push({
          in_reg: true,
          is_vector: true,
          is_float: false,
          reg: int_index,
          stack_offset: 0,
        })
        int_index = int_index + 2
      } else {
        placements.push({
          in_reg: false,
          is_vector: true,
          is_float: false,
          reg: 0,
          stack_offset,
        })
        stack_offset = stack_offset + 16
      }
    } else if @ir.is_float(ty) {
      if float_index < float_reg_limit {
        placements.push({
          in_reg: true,
          is_vector: false,
          is_float: true,
          reg: float_index,
          stack_offset: 0,
        })
        float_index = float_index + 1
      } else {
        placements.push({
          in_reg: false,
          is_vector: false,
          is_float: true,
          reg: 0,
          stack_offset,
        })
        stack_offset = stack_offset + 8
      }
    } else if int_index < int_reg_limit {
      placements.push({
        in_reg: true,
        is_vector: false,
        is_float: false,
        reg: int_index,
        stack_offset: 0,
      })
      int_index = int_index + 1
    } else {
      placements.push({
        in_reg: false,
        is_vector: false,
        is_float: false,
        reg: 0,
        stack_offset,
      })
      stack_offset = stack_offset + 8
    }
  }
  (placements, stack_offset)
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
