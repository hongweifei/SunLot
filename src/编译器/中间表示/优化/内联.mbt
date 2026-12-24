/// 小函数内联。
///
/// 仅内联内部约定、非递归、非外部/平台/系统调用入口且指令数受限的函数。
/// 内联时重映射值、槽位、块、清理动作、安全点表与分支目标，保留原始源位置；
/// 允许被调用者含不可达块或槽位取地址，含 Raise/ReturnError/TailCall 或返回路径
/// 存在未平衡清理/根深度的函数保守跳过。内联受展开次数、总指令预算与调用点
/// 收益启发式控制。

const INLINE_LIMIT_NORMAL : Int = 24
const INLINE_LIMIT_HINT : Int = 128
const DEFAULT_INLINE_MAX : Int = 128
const INLINE_BUDGET_INSTRUCTIONS : Int = 4096
const INLINE_COLD_CALLER_LIMIT : Int = 256

fn count_function_instrs(func : Function) -> Int {
  let mut count = 0
  for block in func.blocks {
    count = count + block.instrs.length()
  }
  count
}

fn callee_depths_safe(callee : Function) -> Bool {
  let depths = compute_flow_depths(callee)
  if !depths.valid {
    return false
  }
  let mut return_count = 0
  for b in 0..<callee.blocks.length() {
    let instrs = callee.blocks[b].instrs
    for i in 0..<instrs.length() {
      match instrs[i].kind {
        Return(..) => {
          return_count = return_count + 1
          if depths.cleanup_before[b][i] != 0 ||
            depths.root_before[b][i] != 0 {
            return false
          }
        }
        _ => ()
      }
    }
  }
  return_count > 0
}

fn can_inline_callee(
  callee : Function,
  callee_index : Int,
  caller_index : Int,
  graph : CallGraph,
) -> Bool {
  if callee_index == caller_index {
    return false
  }
  if callee_index < 0 || callee_index >= graph.recursive.length() ||
    graph.recursive[callee_index] {
    return false
  }
  if callee.is_external || callee.is_platform || callee.is_syscall_bridge ||
    callee.is_value || callee.is_main || callee.is_runtime ||
    callee.conv != CInternal {
    return false
  }
  if callee.blocks.length() == 0 || callee.blocks[0].params.length() != 0 {
    return false
  }
  let limit = if callee.inline_hint {
    INLINE_LIMIT_HINT
  } else {
    INLINE_LIMIT_NORMAL
  }
  if count_function_instrs(callee) > limit {
    return false
  }
  let facts = compute_function_facts(callee)
  if facts.has_raise || facts.has_return_error || facts.has_tail_call {
    return false
  }
  if !callee_depths_safe(callee) {
    return false
  }
  true
}

fn inline_call_profitable(
  caller : Function,
  callee : Function,
  block_index : Int,
) -> Bool {
  if callee.inline_hint {
    return true
  }
  let callee_cost = count_function_instrs(callee)
  if callee_cost <= 8 {
    return true
  }
  let caller_cost = count_function_instrs(caller)
  let loops = compute_loop_info(caller)
  if block_index >= 0 && block_index < loops.loop_depth.length() &&
    loops.loop_depth[block_index] > 0 {
    return true
  }
  // 大型冷函数避免被中等大小被调用者继续膨胀。
  if caller_cost > INLINE_COLD_CALLER_LIMIT && callee_cost > 16 {
    return false
  }
  true
}

fn inline_site(
  caller : Function,
  caller_index : Int,
  block_index : Int,
  instr_index : Int,
  call_instr : Instr,
  callee : Function,
  callee_index : Int,
) -> Bool {
  let call_kind = call_instr.kind
  let (call_result, call_args) = match call_kind {
    Call(result~, func~, args~) => {
      if func != FunctionId::from_int(callee_index) {
        return false
      }
      (result, args)
    }
    _ => return false
  }
  let caller_depths = compute_flow_depths(caller)
  if !caller_depths.valid {
    return false
  }
  if block_index < 0 || block_index >= caller_depths.cleanup_before.length() ||
    instr_index < 0 ||
    instr_index >= caller_depths.cleanup_before[block_index].length() {
    return false
  }
  let caller_cleanup_depth =
    caller_depths.cleanup_before[block_index][instr_index]
  let callee_depths = compute_flow_depths(callee)
  // 重新校验返回路径，防止调用间发生状态变化（本遍顺序执行，仍保持防御）。
  for b in 0..<callee.blocks.length() {
    let instrs = callee.blocks[b].instrs
    for i in 0..<instrs.length() {
      match instrs[i].kind {
        Return(..) =>
          if callee_depths.cleanup_before[b][i] != 0 ||
            callee_depths.root_before[b][i] != 0 {
            return false
          }
        _ => ()
      }
    }
  }
  let has_result = match call_result {
    Some(_) => true
    None => false
  }
  let return_arg_count = if has_result { 1 } else { 0 }
  // 在修改调用者前检查参数数量与所有返回路径的值数量一致。
  if call_args.length() != callee.params.length() {
    return false
  }
  for block in callee.blocks {
    for instr in block.instrs {
      match instr.kind {
        Return(value~) => {
          let actual = match value {
            Some(_) => 1
            None => 0
          }
          if actual != return_arg_count {
            return false
          }
        }
        _ => ()
      }
    }
  }
  let callee_block_count = callee.blocks.length()
  let base_block = caller.blocks.length()
  let continuation_block = base_block + callee_block_count
  let block_map : Array[Int] = Array::make(callee_block_count, -1)
  for i in 0..<callee_block_count {
    block_map[i] = base_block + i
  }
  // 值映射：把被调用者值编号追加到调用者值表中。
  let value_offset = caller.values.length()
  for ty in callee.values {
    caller.values.push(ty)
  }
  let value_map : Array[Int] = Array::make(callee.values.length(), -1)
  for i in 0..<callee.values.length() {
    value_map[i] = value_offset + i
  }
  // 槽位映射：参数槽位改为可写局部槽位，由入口槽写入完成绑定。
  let slot_offset = caller.slots.length()
  let slot_map : Array[Int] = Array::make(callee.slots.length(), -1)
  for i in 0..<callee.slots.length() {
    let slot = callee.slots[i]
    slot_map[i] = slot_offset + i
    caller.slots.push({
      ..slot,
      id: SlotId::from_int(slot_offset + i),
      mutable: if slot.is_param { true } else { slot.mutable },
      is_param: false,
    })
  }
  // 清理动作映射。
  let cleanup_offset = caller.cleanups.length()
  let cleanup_map : Array[Int] = Array::make(callee.cleanups.length(), -1)
  for i in 0..<callee.cleanups.length() {
    let action = callee.cleanups[i]
    cleanup_map[i] = cleanup_offset + i
    caller.cleanups.push({
      ..action,
      args: map_value_array(value_map, action.args),
    })
  }
  let call_pos = call_instr.pos
  let original_block = caller.blocks[block_index]
  let original_instrs = original_block.instrs
  let suffix : Array[Instr] = []
  for i in (instr_index + 1)..<original_instrs.length() {
    suffix.push(original_instrs[i])
  }
  // 参数写入指令。
  let param_writes : Array[Instr] = []
  for i in 0..<callee.params.length() {
    let param = callee.params[i]
    let new_slot = map_slot(slot_map, param.slot)
    param_writes.push({
      ..@ir.instr_slot_write(new_slot, call_args[i]),
      pos: call_pos,
    })
  }
  // 复制并改写被调用者基本块。
  let inlined_blocks : Array[Block] = []
  for bi in 0..<callee_block_count {
    let block = callee.blocks[bi]
    let mapped_params : Array[ValueId] = []
    for param in block.params {
      mapped_params.push(map_value(value_map, param))
    }
    let mapped_instrs : Array[Instr] = []
    if bi == 0 {
      for write in param_writes {
        mapped_instrs.push(write)
      }
    }
    for instr in block.instrs {
      let mapped = map_instr(
        instr, value_map, value_map, block_map, slot_map, cleanup_map,
      )
      match mapped.kind {
        CleanupExitTo(depth~) =>
          mapped_instrs.push({
            ..mapped,
            kind: InstrKind::CleanupExitTo(
              depth=depth + caller_cleanup_depth,
            ),
          })
        Return(value~) => {
          let args : Array[ValueId] = []
          match value {
            Some(found) => args.push(found)
            None => ()
          }
          mapped_instrs.push({
            ..@ir.instr_jump(continuation_block, args),
            pos: mapped.pos,
          })
        }
        _ => mapped_instrs.push(mapped)
      }
    }
    inlined_blocks.push({
      id: BlockId::from_int(base_block + bi),
      label: block.label,
      params: mapped_params,
      instrs: mapped_instrs,
    })
  }
  // 构造前缀块与继续块。
  let prefix_instrs : Array[Instr] = []
  for i in 0..<instr_index {
    prefix_instrs.push(original_instrs[i])
  }
  prefix_instrs.push({
    ..@ir.instr_jump(base_block, []),
    pos: call_pos,
  })
  original_block.instrs.clear()
  for instr in prefix_instrs {
    original_block.instrs.push(instr)
  }
  let continuation_params : Array[ValueId] = []
  match call_result {
    Some(value) => continuation_params.push(value)
    None => ()
  }
  let continuation : Block = {
    id: BlockId::from_int(continuation_block),
    label: original_block.label + "_内联续",
    params: continuation_params,
    instrs: suffix,
  }
  for block in inlined_blocks {
    caller.blocks.push(block)
  }
  caller.blocks.push(continuation)
  // 重映射安全点表：调用块中调用之后的条目移动到继续块，被调用者条目同步。
  let old_safepoints = caller.safepoints.copy()
  let new_safepoints : Array[Safepoint] = []
  for sp in old_safepoints {
    if sp.block.to_int() == block_index {
      if sp.instr_index < instr_index {
        new_safepoints.push(sp)
      } else if sp.instr_index == instr_index {
        // 被内联调用本身不再存在。
      } else {
        new_safepoints.push({
          ..sp,
          block: BlockId::from_int(continuation_block),
          instr_index: sp.instr_index - (instr_index + 1),
        })
      }
    } else {
      new_safepoints.push(sp)
    }
  }
  let entry_shift = callee.params.length()
  for sp in callee.safepoints {
    if sp.block.is_valid() && sp.block.to_int() < block_map.length() {
      let new_block = BlockId::from_int(block_map[sp.block.to_int()])
      let shift = if sp.block.to_int() == 0 { entry_shift } else { 0 }
      new_safepoints.push({
        block: new_block,
        instr_index: sp.instr_index + shift,
        kind: sp.kind,
        live_slots: map_slot_array(slot_map, sp.live_slots),
      })
    }
  }
  caller.safepoints.clear()
  for sp in new_safepoints {
    caller.safepoints.push(sp)
  }
  true
}

/// 使用已计算的调用图执行小函数内联。
fn inline_module_with_graph(module : Module, graph : CallGraph) -> Bool {
  let mut changed = false
  let mut expansions = 0
  let mut inlined_instrs = 0
  let mut again = true
  while again && expansions < DEFAULT_INLINE_MAX {
    again = false
    let function_count = module.functions.length()
    let mut caller_index = 0
    while caller_index < function_count && !again {
      let callee_count = module.functions.length()
      let caller = module.functions[caller_index]
      let block_count = if caller.is_runtime { 0 } else { caller.blocks.length() }
      let mut block_index = 0
      while block_index < block_count && !again {
        let block = module.functions[caller_index].blocks[block_index]
        let instrs = block.instrs
        let mut instr_index = 0
        while instr_index < instrs.length() && !again {
          let instr = module.functions[caller_index].blocks[block_index].instrs[instr_index]
          match instr.kind {
            Call(func~, ..) =>
              if func.is_valid() && func.to_int() < callee_count &&
                can_inline_callee(
                  module.functions[func.to_int()], func.to_int(), caller_index, graph,
                ) {
                let callee = module.functions[func.to_int()]
                let caller_cfg = compute_cfg(module.functions[caller_index])
                let call_cost = count_function_instrs(callee) +
                  callee.params.length()
                if block_index >= 0 && block_index < caller_cfg.block_count &&
                  caller_cfg.reachable[block_index] &&
                  inline_call_profitable(
                    module.functions[caller_index], callee, block_index,
                  ) && inlined_instrs + call_cost <= INLINE_BUDGET_INSTRUCTIONS &&
                  inline_site(
                    module.functions[caller_index],
                    caller_index,
                    block_index,
                    instr_index,
                    instr,
                    callee,
                    func.to_int(),
                  ) {
                  changed = true
                  again = true
                  expansions = expansions + 1
                  inlined_instrs = inlined_instrs + call_cost
                }
              }
            _ => ()
          }
          instr_index = instr_index + 1
        }
        block_index = block_index + 1
      }
      caller_index = caller_index + 1
    }
  }
  changed
}

/// 对整个模块执行小函数内联；返回是否发生变化。
pub fn inline_module(module : Module) -> Bool {
  let graph = compute_call_graph(module)
  inline_module_with_graph(module, graph)
}
