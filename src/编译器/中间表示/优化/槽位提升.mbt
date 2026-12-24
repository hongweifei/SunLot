/// 槽位提升（mem2reg）与标量替换。
///
/// 仅提升非参数、非根、未取地址、未参与 RefReplace、未出现在任何安全点活跃
/// 槽位集合中的可变局部槽位。提升前验证槽位每次读取都有确定到达写入；在
/// 支配边界插入块参数并沿支配树重命名读写。任一前提不满足或提升后无法完成
/// 重命名时放弃该槽位，保持原指令不变。

fn slot_in_any_safepoint(func : Function, slot : SlotId) -> Bool {
  for sp in func.safepoints {
    for item in sp.live_slots {
      if item == slot {
        return true
      }
    }
  }
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        Safepoint(live_slots~, ..) => for item in live_slots {
          if item == slot {
            return true
          }
        }
        _ => ()
      }
    }
  }
  false
}

fn slot_reads_definitely_initialized(func : Function, slot_index : Int) -> Bool {
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  if n == 0 {
    return true
  }
  let initialized_in : Array[Bool] = Array::make(n, true)
  let initialized_out : Array[Bool] = Array::make(n, true)
  initialized_in[0] = false
  initialized_out[0] = false
  // 入口块应用写入。
  for instr in func.blocks[0].instrs {
    match instr.kind {
      SlotWrite(slot~, ..) if slot.to_int() == slot_index =>
        initialized_out[0] = true
      _ => ()
    }
  }
  let mut changed = true
  let mut rounds = 0
  let max_rounds = n * 4 + 8
  while changed && rounds < max_rounds {
    rounds = rounds + 1
    changed = false
    for b in 1..<n {
      let preds = cfg.predecessors[b]
      let mut value = true
      if preds.length() == 0 {
        value = false
      } else {
        for p in preds {
          if !initialized_out[p] {
            value = false
            break
          }
        }
      }
      if initialized_in[b] != value {
        initialized_in[b] = value
        changed = true
      }
      let mut state = value
      for instr in func.blocks[b].instrs {
        match instr.kind {
          SlotWrite(slot~, ..) if slot.to_int() == slot_index => state = true
          _ => ()
        }
      }
      if initialized_out[b] != state {
        initialized_out[b] = state
        changed = true
      }
    }
  }
  for b in 0..<n {
    let mut state = initialized_in[b]
    for instr in func.blocks[b].instrs {
      match instr.kind {
        SlotRead(slot~, ..) if slot.to_int() == slot_index =>
          if !state {
            return false
          }
        SlotWrite(slot~, ..) if slot.to_int() == slot_index => state = true
        _ => ()
      }
    }
  }
  true
}

fn clone_function_for_promotion(func : Function) -> Function {
  let blocks : Array[Block] = []
  for block in func.blocks {
    let instrs : Array[Instr] = []
    for instr in block.instrs {
      instrs.push(instr.deep_clone())
    }
    blocks.push({ ..block, params: block.params.copy(), instrs })
  }
  let safepoints : Array[Safepoint] = []
  for sp in func.safepoints {
    safepoints.push({ ..sp, live_slots: sp.live_slots.copy() })
  }
  let cleanups : Array[CleanupAction] = []
  for action in func.cleanups {
    cleanups.push({ ..action, args: action.args.copy() })
  }
  {
    ..func,
    blocks,
    values: func.values.copy(),
    safepoints,
    slots: func.slots.copy(),
    params: func.params.copy(),
    error_types: func.error_types.copy(),
    cleanups,
  }
}

fn copy_promoted_state(dst : Function, src : Function) -> Unit {
  dst.blocks.clear()
  for block in src.blocks {
    dst.blocks.push(block)
  }
  dst.values.clear()
  for ty in src.values {
    dst.values.push(ty)
  }
  dst.safepoints.clear()
  for sp in src.safepoints {
    dst.safepoints.push(sp)
  }
  dst.cleanups.clear()
  for action in src.cleanups {
    dst.cleanups.push({ ..action, args: action.args.copy() })
  }
}

fn branch_target_has_phi(
  target : BranchTarget,
  phi_value : Array[Int],
) -> Bool {
  let b = target.block.to_int()
  b >= 0 && b < phi_value.length() && phi_value[b] >= 0
}

fn append_phi_placeholders_to_term(
  instr : Instr,
  phi_value : Array[Int],
  placeholder : ValueId,
) -> (Instr, Bool) {
  match instr.kind {
    Jump(target~) => {
      if branch_target_has_phi(target, phi_value) {
        target.args.push(placeholder)
        ({ ..instr, kind: InstrKind::Jump(target~) }, true)
      } else {
        (instr, false)
      }
    }
    CondJump(cond~, then_target~, else_target~) => {
      let mut changed = false
      if branch_target_has_phi(then_target, phi_value) {
        then_target.args.push(placeholder)
        changed = true
      }
      if branch_target_has_phi(else_target, phi_value) {
        else_target.args.push(placeholder)
        changed = true
      }
      if changed {
        (
          {
            ..instr,
            kind: InstrKind::CondJump(
              cond~, then_target~, else_target~,
            ),
          },
          true,
        )
      } else {
        (instr, false)
      }
    }
    Switch(scrutinee~, cases~) => {
      let mut changed = false
      let out : Array[SwitchCase] = []
      for item in cases {
        if branch_target_has_phi(item.target, phi_value) {
          item.target.args.push(placeholder)
          changed = true
        }
        out.push(item)
      }
      if changed {
        ({ ..instr, kind: InstrKind::Switch(scrutinee~, cases=out) }, true)
      } else {
        (instr, false)
      }
    }
    BranchError(ok_block~, err_block~, ..) => {
      let ok_phi = ok_block.is_valid() && ok_block.to_int() < phi_value.length() &&
        phi_value[ok_block.to_int()] >= 0
      let err_phi = err_block.is_valid() && err_block.to_int() < phi_value.length() &&
        phi_value[err_block.to_int()] >= 0
      if ok_phi || err_phi {
        // BranchError 目标必须无块参数，出现 phi 时提升失败。
        (instr, false)
      } else {
        (instr, false)
      }
    }
    _ => (instr, false)
  }
}

fn set_phi_arg_for_target(
  target : BranchTarget,
  phi_value : Array[Int],
  value : ValueId,
) -> Bool {
  let b = target.block.to_int()
  if b >= 0 && b < phi_value.length() && phi_value[b] >= 0 {
    if target.args.length() == 0 {
      return false
    }
    target.args[target.args.length() - 1] = value
  }
  true
}

fn set_phi_args_in_term(
  instr : Instr,
  phi_value : Array[Int],
  current : ValueId?,
) -> (Instr, Bool) {
  match instr.kind {
    Jump(target~) => {
      if branch_target_has_phi(target, phi_value) {
        match current {
          Some(value) =>
            if set_phi_arg_for_target(target, phi_value, value) {
              ({ ..instr, kind: InstrKind::Jump(target~) }, true)
            } else {
              (instr, false)
            }
          None => (instr, false)
        }
      } else {
        (instr, true)
      }
    }
    CondJump(cond~, then_target~, else_target~) => {
      let needs = branch_target_has_phi(then_target, phi_value) ||
        branch_target_has_phi(else_target, phi_value)
      if !needs {
        return (instr, true)
      }
      match current {
        Some(value) =>
          if set_phi_arg_for_target(then_target, phi_value, value) &&
            set_phi_arg_for_target(else_target, phi_value, value) {
            (
              {
                ..instr,
                kind: InstrKind::CondJump(
                  cond~, then_target~, else_target~,
                ),
              },
              true,
            )
          } else {
            (instr, false)
          }
        None => (instr, false)
      }
    }
    Switch(scrutinee~, cases~) => {
      let mut needs = false
      for item in cases {
        if branch_target_has_phi(item.target, phi_value) {
          needs = true
          break
        }
      }
      if !needs {
        return (instr, true)
      }
      match current {
        Some(value) => {
          let out : Array[SwitchCase] = []
          for item in cases {
            if !set_phi_arg_for_target(item.target, phi_value, value) {
              return (instr, false)
            }
            out.push(item)
          }
          ({ ..instr, kind: InstrKind::Switch(scrutinee~, cases=out) }, true)
        }
        None => (instr, false)
      }
    }
    BranchError(..) => (instr, true)
    _ => (instr, true)
  }
}

fn resolve_alias_value(alias : Array[Int], value : ValueId) -> ValueId {
  let raw = value.to_int()
  if raw >= 0 && raw < alias.length() && alias[raw] >= 0 {
    ValueId::from_int(alias[raw])
  } else {
    value
  }
}

fn rename_slot_block(
  func : Function,
  block_index : Int,
  dom : DominatorInfo,
  slot_index : Int,
  phi_value : Array[Int],
  alias : Array[Int],
  remove_flags : Array[Array[Bool]],
  current : ValueId?,
) -> Bool {
  let mut state = current
  let block = func.blocks[block_index]
  let instrs = block.instrs
  if block_index < phi_value.length() && phi_value[block_index] >= 0 {
    state = Some(ValueId::from_int(phi_value[block_index]))
  }
  for i in 0..<instrs.length() {
    let instr = instrs[i]
    match instr.kind {
      SlotWrite(slot~, value~) if slot.to_int() == slot_index => {
        let resolved = resolve_alias_value(alias, value)
        state = Some(resolved)
        remove_flags[block_index][i] = true
      }
      SlotRead(result~, slot~) if slot.to_int() == slot_index => {
        match state {
          Some(value) => {
            let resolved = resolve_alias_value(alias, value)
            alias[result.to_int()] = resolved.to_int()
            remove_flags[block_index][i] = true
          }
          None => return false
        }
      }
      _ => ()
    }
  }
  // 更新终止指令中指向带 phi 块的分支实参。
  if instrs.length() > 0 {
    let last = instrs.length() - 1
    if remove_flags[block_index][last] {
      return false
    }
    let term = instrs[last]
    let (updated_term, ok) = set_phi_args_in_term(term, phi_value, state)
    if !ok {
      return false
    }
    instrs[last] = updated_term
  }
  for child in dom.children[block_index] {
    if !rename_slot_block(
      func, child, dom, slot_index, phi_value, alias, remove_flags, state,
    ) {
      return false
    }
  }
  true
}

fn promote_slot_in_place(func : Function, slot_index : Int) -> Bool {
  let slot = func.slots[slot_index]
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  if n == 0 {
    return false
  }
  // 保守要求所有块可达，避免不可达边缺少 phi 实参。
  for b in 0..<n {
    if !cfg.reachable[b] {
      return false
    }
  }
  let facts = compute_function_facts(func)
  if slot.is_param || slot.root || !slot.mutable || facts.slot_addressed[slot_index] ||
    facts.slot_replaced[slot_index] || facts.slot_reads[slot_index] == 0 ||
    facts.slot_writes[slot_index] == 0 {
    return false
  }
  let slot_id = SlotId::from_int(slot_index)
  if slot_in_any_safepoint(func, slot_id) {
    return false
  }
  if !slot_reads_definitely_initialized(func, slot_index) {
    return false
  }
  let dom = compute_dominators(func)
  let liveness = compute_liveness(func)
  let def_blocks : Array[Bool] = Array::make(n, false)
  let worklist : Array[Int] = []
  for b in 0..<n {
    for instr in func.blocks[b].instrs {
      match instr.kind {
        SlotWrite(slot~, ..) if slot.to_int() == slot_index =>
          if !def_blocks[b] {
            def_blocks[b] = true
            worklist.push(b)
          }
        _ => ()
      }
    }
  }
  let phi_blocks : Array[Bool] = Array::make(n, false)
  let mut head = 0
  while head < worklist.length() {
    let x = worklist[head]
    head = head + 1
    if x < 0 || x >= dom.dominance_frontier.length() {
      continue
    }
    for y in dom.dominance_frontier[x] {
      if y >= 0 && y < n && !phi_blocks[y] &&
        liveness.slot_live_in[y][slot_index] {
        phi_blocks[y] = true
        worklist.push(y)
      }
    }
  }
  if phi_blocks[0] {
    return false
  }
  let phi_value : Array[Int] = Array::make(n, -1)
  for b in 0..<n {
    if phi_blocks[b] {
      let value = ValueId::from_int(func.values.length())
      func.values.push(slot.ty)
      func.blocks[b].params.push(value)
      phi_value[b] = value.to_int()
    }
  }
  // 为所有带 phi 的目标块追加占位实参，稍后由重命名填充。
  let placeholder = ValueId::from_int(-1)
  for b in 0..<n {
    let instrs = func.blocks[b].instrs
    if instrs.length() == 0 {
      return false
    }
    let last = instrs.length() - 1
    let term = instrs[last]
    let (updated, ok) = append_phi_placeholders_to_term(term, phi_value, placeholder)
    if !ok {
      // 检查是否只是没有指向 phi 块；若 BranchError 指向 phi 块则失败。
      match term.kind {
        BranchError(ok_block~, err_block~, ..) => {
          let bad_ok = ok_block.is_valid() && ok_block.to_int() < phi_value.length() &&
            phi_value[ok_block.to_int()] >= 0
          let bad_err = err_block.is_valid() && err_block.to_int() < phi_value.length() &&
            phi_value[err_block.to_int()] >= 0
          if bad_ok || bad_err {
            return false
          }
        }
        _ => ()
      }
    }
    instrs[last] = updated
  }
  let alias : Array[Int] = Array::make(func.values.length(), -1)
  let remove_flags : Array[Array[Bool]] = []
  for block in func.blocks {
    remove_flags.push(Array::make(block.instrs.length(), false))
  }
  if !rename_slot_block(
    func, 0, dom, slot_index, phi_value, alias, remove_flags, None,
  ) {
    return false
  }
  let resolved = resolve_value_map(alias)
  remove_marked_instructions(func, remove_flags)
  if has_use_change(func, resolved) {
    rewrite_value_uses(func, resolved)
  }
  true
}

/// 对单个函数执行槽位提升；返回是否发生变化。
pub fn promote_slots_function(func : Function) -> Bool {
  let mut changed = false
  let slot_count = func.slots.length()
  for slot_index in 0..<slot_count {
    // 每个槽位在克隆上尝试提升，失败不污染原函数。
    let clone = clone_function_for_promotion(func)
    if promote_slot_in_place(clone, slot_index) {
      copy_promoted_state(func, clone)
      changed = true
    }
  }
  changed
}

/// 对整个模块执行槽位提升。
pub fn promote_slots_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && promote_slots_function(func) {
      changed = true
    }
  }
  changed
}
