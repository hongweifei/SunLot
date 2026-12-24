fn validate_function(module : Module, func : Function) -> Unit raise ValidationError {
  let fname = "函数“" + func.name + "”"
  check(func.name.length() > 0, "函数名称不得为空。")
  check(func.symbol.length() > 0, fname + "的符号名不得为空。")
  check(func.blocks.length() > 0, fname + "至少需要一个基本块。")
  // 槽位根标志与类型引用一致性。
  for slot in func.slots {
    validate_ty_references(module, slot.ty, fname + "槽位“" + slot.name + "”")
    check(
      slot.root == is_managed(slot.ty),
      fname + "：槽位“" + slot.name + "”的根标志与类型不一致。",
    )
  }
  for p in func.params {
    validate_ty_references(module, p.ty, fname + "参数“" + p.name + "”")
  }
  validate_ty_references(module, func.ret_ty, fname + "返回类型")
  for value_ty in func.values {
    validate_ty_references(module, value_ty, fname + "值类型")
  }
  for error_id in func.error_types {
    check_error_type_ref(module, error_id, fname + "错误集合")
  }
  for p in func.params {
    check_slot_index(func, p.slot.to_int(), fname + "参数")
    check(func.slot_at(p.slot).is_param, fname + "：参数“" + p.name + "”未对应参数槽位。")
  }
  // 基本块终止与指令校验。
  for b in 0..<func.blocks.length() {
    let block = func.blocks[b]
    check(block.instrs.length() > 0, fname + "：基本块“" + block.label + "”为空。")
    let last = block.instrs[block.instrs.length() - 1]
    check(
      is_terminator(last),
      fname + "：基本块“" + block.label + "”缺少终止指令。",
    )
    for i in 0..<(block.instrs.length() - 1) {
      check(
        !is_terminator(block.instrs[i]),
        fname + "：基本块“" + block.label + "”的终止指令不在块尾。",
      )
    }
    for i in 0..<block.instrs.length() {
      let instr = block.instrs[i]
      let msg = fname + "基本块“" + block.label + "”第 " +
        (i + 1).to_string() + " 条指令（" + kind_name(instr.kind) + "）"
      check_instr(module, func, instr, msg)
    }
  }
  // 清理动作表与清理区完整性。
  for action in func.cleanups {
    check(
      action.func_index.is_valid() &&
      action.func_index.to_int() < module.functions.length(),
      fname + "：清理动作函数下标越界。",
    )
    let target_func = module.function_at(action.func_index)
    check(
      action.args.length() == target_func.params.length(),
      fname + "：清理动作实参数量与目标函数不匹配。",
    )
    for i in 0..<action.args.length() {
      let arg_ty = value_type(func, action.args[i].to_int(), fname + "清理动作")
      check(
        ty_equal(arg_ty, target_func.params[i].ty),
        fname + "：清理动作第 " + (i + 1).to_string() + " 个实参类型不匹配。",
      )
    }
    for block in target_func.blocks {
      for instr in block.instrs {
        match instr.kind {
          Raise(..) | ReturnError(..) | Unreachable =>
            raise ValidationError(fname + "：清理动作目标函数包含控制转移指令。")
          _ => ()
        }
      }
    }
  }
  // 安全点表校验。
  for sp in func.safepoints {
    check(
      sp.block.is_valid() && sp.block.to_int() < func.blocks.length(),
      fname + "：安全点表块编号 " + sp.block.to_int().to_string() + " 越界。",
    )
    check(
      sp.instr_index >= 0 && sp.instr_index < func.block_at(sp.block).instrs.length(),
      fname + "：安全点表指令下标越界。",
    )
    let sp_instr = func.block_at(sp.block).instrs[sp.instr_index]
    check(sp_instr.is_safepoint(), fname + "：安全点表条目未指向安全点指令。")
    check(
      sp.kind == sp_instr.safepoint_kind(),
      fname + "：安全点表种类与目标指令的安全点种类不一致。",
    )
    for slot in sp.live_slots {
      check_slot_index(func, slot.to_int(), fname + "安全点表")
      check(func.slot_at(slot).root, fname + "：安全点表活跃槽位必须为根槽位。")
    }
  }
  // 清理区检查：按控制流传播清理栈，保证合并点一致并检测栈下溢。
  let block_count = func.blocks.length()
  if block_count > 0 {
    let stacks : Array[Array[Int]] = []
    for _ in 0..<block_count {
      stacks.push([])
    }
    let ready : Array[Bool] = Array::make(block_count, false)
    ready[0] = true
    let mut changed = true
    while changed {
      changed = false
      for b in 0..<block_count {
        if !ready[b] {
          continue
        }
        let stack = stacks[b].copy()
        let instrs = func.blocks[b].instrs
        for instr in instrs {
          match instr.kind {
            CleanupPush(action~) => {
              check(
                action >= 0 && action < func.cleanups.length(),
                fname + "：清理压入的动作下标越界。",
              )
              stack.push(action.to_int())
            }
            CleanupPop => {
              check(stack.length() > 0, fname + "：清理弹出时清理栈下溢。")
              ignore(stack.pop())
            }
            CleanupExitTo(depth~) => {
              check(
                depth >= 0 && depth <= stack.length(),
                fname + "：清理退出深度越界。",
              )
              while stack.length() > depth {
                ignore(stack.pop())
              }
            }
            _ => ()
          }
        }
        if instrs.length() > 0 {
          for target in instrs[instrs.length() - 1].successors() {
            let tb = target.to_int()
            if tb >= 0 && tb < block_count {
              if !ready[tb] {
                ready[tb] = true
                stacks[tb] = stack.copy()
                changed = true
              } else if stacks[tb] != stack {
                raise ValidationError(fname + "：合并点清理栈不一致。")
              }
            }
          }
        }
      }
    }
  }
  // 定义与支配。
  let (def_block, def_index) = compute_defs(func)
  let dom = compute_dominators(func)
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      let instr = instrs[i]
      let msg = fname + "基本块“" + func.blocks[b].label + "”第 " +
        (i + 1).to_string() + " 条指令"
      for v in instr.uses() {
        check_dominance(func, dom, def_block, def_index, v.to_int(), b, i, msg)
      }
    }
  }
  // 槽位初始化与类型检查（前向数据流）。
  let n = func.blocks.length()
  let init_in : Array[Array[Bool]] = []
  let init_out : Array[Array[Bool]] = []
  let num_slots = func.slots.length()
  for b in 0..<n {
    init_in.push(Array::make(num_slots, true))
    init_out.push(Array::make(num_slots, true))
  }
  // 入口块初始化为参数槽位并应用入口块写入；其余块从顶开始单调下降。
  for s in 0..<num_slots {
    init_in[0][s] = func.slots[s].is_param
    init_out[0][s] = func.slots[s].is_param
  }
  for instr in func.blocks[0].instrs {
    match instr.kind {
      SlotWrite(slot~, ..) =>
        if slot.is_valid() && slot.to_int() < num_slots {
          init_out[0][slot.to_int()] = true
        }
      _ => ()
    }
  }
  // 收集前驱。
  let preds : Array[Array[Int]] = []
  for b in 0..<n {
    preds.push([])
  }
  for b in 0..<n {
    let instrs = func.blocks[b].instrs
    let term = instrs[instrs.length() - 1]
    for target in term.successors() {
      let tb = target.to_int()
      if tb >= 0 && tb < n {
        preds[tb].push(b)
      }
    }
  }
  // 迭代到不动点：入口由参数初始化，其余块取前驱交集。
  let mut changed = true
  while changed {
    changed = false
    for b in 1..<n {
      if preds[b].length() == 0 {
        continue
      }
      for s in 0..<num_slots {
        let mut value = true
        for p in preds[b] {
          if !init_out[p][s] {
            value = false
          }
        }
        if init_in[b][s] != value {
          init_in[b][s] = value
          changed = true
        }
      }
    }
    for b in 0..<n {
      let state = init_in[b].copy()
      let instrs = func.blocks[b].instrs
      for instr in instrs {
        match instr.kind {
          SlotWrite(slot~, ..) =>
            if slot.is_valid() && slot.to_int() < num_slots {
              state[slot.to_int()] = true
            }
          _ => ()
        }
      }
      for s in 0..<num_slots {
        if init_out[b][s] != state[s] {
          init_out[b][s] = state[s]
          changed = true
        }
      }
    }
  }
  for b in 0..<n {
    let instrs = func.blocks[b].instrs
    let state = init_in[b].copy()
    for i in 0..<instrs.length() {
      let instr = instrs[i]
      let msg = fname + "基本块“" + func.blocks[b].label + "”第 " +
        (i + 1).to_string() + " 条指令"
      match instr.kind {
        SlotRead(slot~, ..) => {
          check_slot_index(func, slot.to_int(), msg)
          check(
            state[slot.to_int()],
            msg + "：槽位“" + func.slot_at(slot).name + "”在初始化前被读取。",
          )
        }
        SlotAddr(slot~, ..) | AddrOf(slot~, ..) => {
          check_slot_index(func, slot.to_int(), msg)
          check(
            state[slot.to_int()],
            msg + "：槽位“" + func.slot_at(slot).name + "”在初始化前被取地址。",
          )
        }
        SlotWrite(slot~, ..) => {
          check_slot_index(func, slot.to_int(), msg)
          state[slot.to_int()] = true
        }
        RefReplace(slot~, ..) => {
          check_slot_index(func, slot.to_int(), msg)
          state[slot.to_int()] = true
        }
        _ => ()
      }
    }
  }
  // 栈上根压入与弹出沿控制流保持平衡。
  validate_root_balance(func, fname)
}

/// 沿控制流传播临时根栈深度，要求各路径不欠压、合并点一致并在退出口归零。
fn validate_root_balance(func : Function, fname : String) -> Unit raise ValidationError {
  let n = func.blocks.length()
  if n == 0 {
    return
  }
  let depths : Array[Int] = Array::make(n, -1)
  depths[0] = 0
  let mut changed = true
  while changed {
    changed = false
    for b in 0..<n {
      if depths[b] < 0 {
        continue
      }
      let mut depth = depths[b]
      let instrs = func.blocks[b].instrs
      for instr in instrs {
        match instr.kind {
          RootPush(..) => depth = depth + 1
          RootPop(..) => {
            depth = depth - 1
            check(depth >= 0, fname + "：临时根弹出次数多于压入次数。")
          }
          _ => ()
        }
      }
      let term = instrs[instrs.length() - 1]
      match term.kind {
        Return(..) | ReturnError(..) | Raise(..) | Unreachable =>
          check(depth == 0, fname + "：临时根在函数退出路径未全部弹出。")
        _ => ()
      }
      for target in term.successors() {
        let tb = target.to_int()
        if tb >= 0 && tb < n {
          if depths[tb] < 0 {
            depths[tb] = depth
            changed = true
          } else if depths[tb] != depth {
            raise ValidationError(fname + "：合并点临时根栈深度不一致。")
          }
        }
      }
    }
  }
  for b in 0..<n {
    if depths[b] >= 0 {
      continue
    }
    let mut depth = 0
    for instr in func.blocks[b].instrs {
      match instr.kind {
        RootPush(..) => depth = depth + 1
        RootPop(..) => {
          depth = depth - 1
          check(depth >= 0, fname + "：临时根弹出次数多于压入次数。")
        }
        _ => ()
      }
    }
    let term = func.blocks[b].instrs[func.blocks[b].instrs.length() - 1]
    match term.kind {
      Return(..) | ReturnError(..) | Raise(..) | Unreachable =>
        check(depth == 0, fname + "：临时根在函数退出路径未全部弹出。")
      _ => ()
    }
  }
}
