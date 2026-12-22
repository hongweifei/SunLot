/// 死代码删除。
///
/// 删除结果未被使用且无副作用的纯指令。可能触发陷阱的除法、余数、
/// 内存访问、调用、分配与引用计数操作一律保留。

/// 统计函数内每个值的使用次数。
fn count_uses(func : @ir.Function) -> Array[Int] {
  let counts : Array[Int] = Array::make(func.values.length(), 0)
  for action in func.cleanups {
    for v in action.args {
      if v >= 0 && v < counts.length() {
        counts[v] = counts[v] + 1
      }
    }
  }
  for block in func.blocks {
    for instr in block.instrs {
      for v in instr.operands {
        if v >= 0 && v < counts.length() {
          counts[v] = counts[v] + 1
        }
      }
      for args in instr.target_args {
        for v in args {
          if v >= 0 && v < counts.length() {
            counts[v] = counts[v] + 1
          }
        }
      }
    }
  }
  counts
}

/// 对单个函数执行死代码删除；返回是否有指令被删除。
pub fn eliminate_dead_function(func : @ir.Function) -> Bool {
  let mut changed = false
  let counts = count_uses(func)
  let mut again = true
  while again {
    again = false
    for b in 0..<func.blocks.length() {
      let instrs = func.blocks[b].instrs
      let kept : Array[@ir.Instr] = []
      for instr in instrs {
        let removable = instr.result >= 0 && counts[instr.result] == 0 &&
          @ir.is_pure_deletable(instr.op) && !@ir.is_terminator(instr.op)
        if removable {
          for v in instr.operands {
            if v >= 0 && v < counts.length() {
              counts[v] = counts[v] - 1
            }
          }
          changed = true
          again = true
        } else {
          kept.push(instr)
        }
      }
      func.blocks[b].instrs.clear()
      for instr in kept {
        func.blocks[b].instrs.push(instr)
      }
    }
  }
  changed
}

/// 对整个模块执行死代码删除。
pub fn eliminate_dead_module(module : @ir.Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if eliminate_dead_function(func) {
      changed = true
    }
  }
  changed
}
