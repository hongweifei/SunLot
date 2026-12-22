fn validate_function(module : Module, func : Function) -> Unit raise ValidationError {
  let fname = "函数“" + func.name + "”"
  check(func.name.length() > 0, "函数名称不得为空。")
  check(func.symbol.length() > 0, fname + "的符号名不得为空。")
  check(func.blocks.length() > 0, fname + "至少需要一个基本块。")
  // 槽位根标志一致性。
  for slot in func.slots {
    check(
      slot.root == is_managed(slot.ty),
      fname + "：槽位“" + slot.name + "”的根标志与类型不一致。",
    )
  }
  for p in func.params {
    check_slot_index(func, p.slot, fname + "参数")
    check(func.slots[p.slot].is_param, fname + "：参数“" + p.name + "”未对应参数槽位。")
  }
  // 基本块终止与指令类型。
  for b in 0..<func.blocks.length() {
    let block = func.blocks[b]
    check(block.instrs.length() > 0, fname + "：基本块“" + block.label + "”为空。")
    let last = block.instrs[block.instrs.length() - 1]
    check(
      is_terminator(last.op),
      fname + "：基本块“" + block.label + "”缺少终止指令。",
    )
    for i in 0..<(block.instrs.length() - 1) {
      check(
        !is_terminator(block.instrs[i].op),
        fname + "：基本块“" + block.label + "”的终止指令不在块尾。",
      )
    }
    for i in 0..<block.instrs.length() {
      let instr = block.instrs[i]
      let msg = fname + "基本块“" + block.label + "”第 " + (i + 1).to_string() + " 条指令（" +
        opcode_name(instr.op) + "）"
      check_instr(module, func, instr, msg)
    }
  }
  // 清理动作表与清理区完整性。
  for action in func.cleanups {
    check(
      action.func_index >= 0 && action.func_index < module.functions.length(),
      fname + "：清理动作函数下标越界。",
    )
    let target_func = module.functions[action.func_index]
    check(
      action.args.length() == target_func.params.length(),
      fname + "：清理动作实参数量与目标函数不匹配。",
    )
    for i in 0..<action.args.length() {
      let arg_ty = value_type(func, action.args[i], fname + "清理动作")
      check(
        ty_equal(arg_ty, target_func.params[i].ty),
        fname + "：清理动作第 " + (i + 1).to_string() + " 个实参类型不匹配。",
      )
    }
    for block in target_func.blocks {
      for instr in block.instrs {
        match instr.op {
          Raise | ReturnError | Unreachable =>
            raise ValidationError(fname + "：清理动作目标函数包含控制转移指令。")
          _ => ()
        }
      }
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
          match instr.op {
            CleanupPush => {
              check(
                instr.field_index >= 0 && instr.field_index < func.cleanups.length(),
                fname + "：清理压入的动作下标越界。",
              )
              stack.push(instr.field_index)
            }
            CleanupPop => {
              check(stack.length() > 0, fname + "：清理弹出时清理栈下溢。")
              ignore(stack.pop())
            }
            CleanupExitTo => {
              check(
                instr.field_index >= 0 && instr.field_index <= stack.length(),
                fname + "：清理退出深度越界。",
              )
              while stack.length() > instr.field_index {
                ignore(stack.pop())
              }
            }
            _ => ()
          }
        }
        if instrs.length() > 0 {
          for target in instrs[instrs.length() - 1].targets {
            if target >= 0 && target < block_count {
              if !ready[target] {
                ready[target] = true
                stacks[target] = stack.copy()
                changed = true
              } else if stacks[target] != stack {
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
      let msg = fname + "基本块“" + func.blocks[b].label + "”第 " + (i + 1).to_string() + " 条指令"
      for v in instr.operands {
        check_dominance(func, dom, def_block, def_index, v, b, i, msg)
      }
      for args in instr.target_args {
        for v in args {
          check_dominance(func, dom, def_block, def_index, v, b, i, msg)
        }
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
    if instr.op == SlotWrite && instr.slot >= 0 && instr.slot < num_slots {
      init_out[0][instr.slot] = true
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
    for target in term.targets {
      if target >= 0 && target < n {
        preds[target].push(b)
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
        if instr.op == SlotWrite && instr.slot >= 0 && instr.slot < num_slots {
          state[instr.slot] = true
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
      let msg = fname + "基本块“" + func.blocks[b].label + "”第 " + (i + 1).to_string() + " 条指令"
      if instr.op == SlotRead {
        check_slot_index(func, instr.slot, msg)
        check(
          state[instr.slot],
          msg + "：槽位“" + func.slots[instr.slot].name + "”在初始化前被读取。",
        )
      } else if instr.op == SlotAddr {
        check_slot_index(func, instr.slot, msg)
        check(
          state[instr.slot],
          msg + "：槽位“" + func.slots[instr.slot].name + "”在初始化前被取地址。",
        )
      } else if instr.op == SlotWrite {
        check_slot_index(func, instr.slot, msg)
        state[instr.slot] = true
      } else if instr.op == RefReplace {
        check_slot_index(func, instr.slot, msg)
        state[instr.slot] = true
      }
    }
  }
  // 栈上根压入与弹出保持平衡。
  let mut root_depth = 0
  for block in func.blocks {
    for instr in block.instrs {
      if instr.op == RootPush {
        root_depth = root_depth + 1
      } else if instr.op == RootPop {
        root_depth = root_depth - 1
        check(root_depth >= 0, fname + "：临时根弹出次数多于压入次数。")
      }
    }
  }
  check(root_depth == 0, fname + "：临时根压入与弹出未成对。")
}
