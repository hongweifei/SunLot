/// 清理区模型与数据流分析。
///
/// 清理动作登记在函数级清理表中；CleanupPush 将动作压入当前清理栈，
/// CleanupPop 执行并弹出栈顶动作，CleanupExitTo 执行并弹出至指定深度。
/// 返回、报错、返回错误与分支错误错误边执行全部活跃清理动作；
/// 所有动作按后进先出顺序执行。

/// 计算每个基本块入口处的清理栈；若前驱清理栈不一致或栈下溢则终止。
pub fn cleanup_entry_stacks(func : Function) -> Array[Array[Int]] {
  let n = func.blocks.length()
  let stacks : Array[Array[Int]] = []
  let ready : Array[Bool] = Array::make(n, false)
  for _ in 0..<n {
    stacks.push([])
  }
  if n == 0 {
    return stacks
  }
  ready[0] = true
  stacks[0] = []
  let mut changed = true
  while changed {
    changed = false
    for b in 0..<n {
      if !ready[b] {
        continue
      }
      let stack = stacks[b].copy()
      let instrs = func.blocks[b].instrs
      for instr in instrs {
        match instr.op {
          CleanupPush => {
            if instr.field_index < 0 || instr.field_index >= func.cleanups.length() {
              abort("清理区分析：清理动作下标越界。")
            }
            stack.push(instr.field_index)
          }
          CleanupPop => {
            if stack.length() == 0 {
              abort("清理区分析：清理栈下溢。")
            }
            ignore(stack.pop())
          }
          CleanupExitTo => {
            if instr.field_index < 0 || instr.field_index > stack.length() {
              abort("清理区分析：清理退出深度越界。")
            }
            while stack.length() > instr.field_index {
              ignore(stack.pop())
            }
          }
          _ => ()
        }
      }
      let instrs2 = func.blocks[b].instrs
      if instrs2.length() > 0 {
        for target in instrs2[instrs2.length() - 1].targets {
          if target >= 0 && target < n {
            if !ready[target] {
              ready[target] = true
              stacks[target] = stack.copy()
              changed = true
            } else if stacks[target] != stack {
              abort("清理区分析：合并点清理栈不一致。")
            }
          }
        }
      }
    }
  }
  stacks
}

/// 计算每条指令执行前的清理栈。
pub fn cleanup_instr_stacks(func : Function) -> Array[Array[Array[Int]]] {
  let entry = cleanup_entry_stacks(func)
  let result : Array[Array[Array[Int]]] = []
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    let per : Array[Array[Int]] = []
    let stack = entry[b].copy()
    for instr in instrs {
      per.push(stack.copy())
      match instr.op {
        CleanupPush => stack.push(instr.field_index)
        CleanupPop => {
          if stack.length() > 0 {
            ignore(stack.pop())
          }
        }
        CleanupExitTo => {
          while stack.length() > instr.field_index {
            ignore(stack.pop())
          }
        }
        _ => ()
      }
    }
    result.push(per)
  }
  result
}
