using @ir {
  type CleanupAction,

}

/// 模块级死内部函数消除。
///
/// 根集合包含：入口、初始化表、导出表、带主函数/初始化/外部/平台/系统调用桥/
/// 运行库标记的函数，以及所有被 `FuncAddr` 或 `ClosureNew` 取地址的函数。
/// 从根出发沿直接调用、平台原语目标与清理动作目标传播可达集合；不可达且无
/// 外部可见标记的内部函数被删除。所有函数编号引用、入口/初始化/导出同步重映射
/// 并通过 Module 强类型接口重建符号索引。模块全局变量不在此遍删除。

fn function_id_is_root_flag(func : Function) -> Bool {
  func.is_main || func.is_init || func.is_external || func.is_platform ||
  func.is_syscall_bridge || func.is_runtime
}

fn mark_root_functions(module : Module, roots : Array[Bool]) -> Unit {
  let n = module.functions.length()
  if module.entry_func.is_valid() && module.entry_func.to_int() < n {
    roots[module.entry_func.to_int()] = true
  }
  for init in module.initializers {
    if init.is_valid() && init.to_int() < n {
      roots[init.to_int()] = true
    }
  }
  for item in module.exports {
    if item.func.is_valid() && item.func.to_int() < n {
      roots[item.func.to_int()] = true
    }
  }
  for i in 0..<n {
    if function_id_is_root_flag(module.functions[i]) {
      roots[i] = true
    }
  }
  // 任何被取地址或作为闭包入口的函数均为潜在间接调用目标，必须保留。
  for func in module.functions {
    for block in func.blocks {
      for instr in block.instrs {
        match instr.kind {
          FuncAddr(func=target, ..) | ClosureNew(func=target, ..) =>
            if target.is_valid() && target.to_int() < n {
              roots[target.to_int()] = true
            }
          _ => ()
        }
      }
    }
  }
}

fn collect_function_edges(func : Function, n : Int, out : Array[Int]) -> Unit {
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        Call(func=target, ..) | CallFallible(func=target, ..)
        | TailCall(func=target, ..) => {
          if target.is_valid() && target.to_int() < n {
            add_unique_int(out, target.to_int())
          }
        }
        PlatformPrim(target~, ..) =>
          if target.is_valid() && target.to_int() < n {
            add_unique_int(out, target.to_int())
          }
        _ => ()
      }
    }
  }
  for action in func.cleanups {
    if action.func_index.is_valid() && action.func_index.to_int() < n {
      add_unique_int(out, action.func_index.to_int())
    }
  }
}

fn map_function_id(map : Array[Int], id : FunctionId) -> FunctionId {
  let raw = id.to_int()
  if raw < 0 || raw >= map.length() || map[raw] < 0 {
    abort("死函数消除：存在未重映射的函数编号引用。")
  }
  FunctionId::from_int(map[raw])
}

fn remap_instr_function_ids(instr : Instr, map : Array[Int]) -> Instr {
  match instr.kind {
    Call(result~, func~, args~) =>
      { ..instr, kind: InstrKind::Call(result~, func=map_function_id(map, func), args~) }
    CallFallible(result~, func~, args~) =>
      {
        ..instr,
        kind: InstrKind::CallFallible(
          result~, func=map_function_id(map, func), args~,
        ),
      }
    TailCall(func~, args~) =>
      {
        ..instr,
        kind: InstrKind::TailCall(func=map_function_id(map, func), args~),
      }
    FuncAddr(result~, func~) =>
      {
        ..instr,
        kind: InstrKind::FuncAddr(result~, func=map_function_id(map, func)),
      }
    ClosureNew(result~, func~, env~) =>
      {
        ..instr,
        kind: InstrKind::ClosureNew(
          result~, func=map_function_id(map, func), env~,
        ),
      }
    PlatformPrim(result~, intrinsic~, target~, args~) =>
      {
        ..instr,
        kind: InstrKind::PlatformPrim(
          result~, intrinsic~, target=map_function_id(map, target), args~,
        ),
      }
    _ => instr
  }
}

fn remap_function_ids(func : Function, map : Array[Int]) -> Function {
  let blocks : Array[Block] = []
  for block in func.blocks {
    let instrs : Array[Instr] = []
    for instr in block.instrs {
      instrs.push(remap_instr_function_ids(instr, map))
    }
    blocks.push({ ..block, instrs })
  }
  let cleanups : Array[CleanupAction] = []
  for action in func.cleanups {
    cleanups.push({
      ..action,
      func_index: map_function_id(map, action.func_index),
    })
  }
  { ..func, blocks, cleanups }
}

fn validate_remap_references(module : Module, kept : Array[Bool]) -> Bool {
  let n = module.functions.length()
  for i in 0..<n {
    if !kept[i] {
      continue
    }
    let func = module.functions[i]
    let mut valid = true
    for block in func.blocks {
      for instr in block.instrs {
        match instr.kind {
          Call(func=target, ..) | CallFallible(func=target, ..)
          | TailCall(func=target, ..) | FuncAddr(func=target, ..)
          | ClosureNew(func=target, ..) => {
            if !target.is_valid() || target.to_int() >= n ||
              !kept[target.to_int()] {
              valid = false
            }
          }
          PlatformPrim(target~, ..) =>
            if !target.is_valid() || target.to_int() >= n ||
              !kept[target.to_int()] {
              valid = false
            }
          _ => ()
        }
      }
    }
    for action in func.cleanups {
      if !action.func_index.is_valid() || action.func_index.to_int() >= n ||
        !kept[action.func_index.to_int()] {
        valid = false
      }
    }
    if !valid {
      return false
    }
  }
  true
}

/// 删除不可达内部函数并重映射全部函数编号引用；返回是否发生变化。
pub fn eliminate_dead_functions_module(module : Module) -> Bool {
  let n = module.functions.length()
  if n == 0 {
    return false
  }
  let roots : Array[Bool] = Array::make(n, false)
  mark_root_functions(module, roots)
  let mut root_count = 0
  for item in roots {
    if item {
      root_count = root_count + 1
    }
  }
  // 没有任何显式根（入口、初始化、导出、外部可见标记或取地址）的片段
  // 保守跳过，避免把未声明根的无入口模块清空。
  if root_count == 0 {
    return false
  }
  let kept : Array[Bool] = Array::make(n, false)
  let queue : Array[Int] = []
  for i in 0..<n {
    if roots[i] {
      kept[i] = true
      queue.push(i)
    }
  }
  let mut head = 0
  while head < queue.length() {
    let current = queue[head]
    head = head + 1
    let targets : Array[Int] = []
    collect_function_edges(module.functions[current], n, targets)
    for target in targets {
      if !kept[target] {
        kept[target] = true
        queue.push(target)
      }
    }
  }
  let mut removed = false
  for i in 0..<n {
    if !kept[i] {
      removed = true
      break
    }
  }
  if !removed {
    return false
  }
  if !validate_remap_references(module, kept) {
    return false
  }
  // 入口、初始化表与导出表中的非负越界或指向已删除函数的引用不得静默丢弃。
  if module.entry_func.is_valid() {
    let raw = module.entry_func.to_int()
    if raw >= n || raw < 0 || kept[raw] == false {
      return false
    }
  }
  for init in module.initializers {
    if init.is_valid() {
      let raw = init.to_int()
      if raw < 0 || raw >= n || kept[raw] == false {
        return false
      }
    } else {
      return false
    }
  }
  for item in module.exports {
    if item.func.is_valid() {
      let raw = item.func.to_int()
      if raw < 0 || raw >= n || kept[raw] == false {
        return false
      }
    } else {
      return false
    }
  }
  let complete_map : Array[Int] = Array::make(n, -1)
  let mut next_id = 0
  for i in 0..<n {
    if kept[i] {
      complete_map[i] = next_id
      next_id = next_id + 1
    }
  }
  let rebuilt_functions : Array[Function] = []
  for i in 0..<n {
    if kept[i] {
      rebuilt_functions.push(remap_function_ids(module.functions[i], complete_map))
    }
  }
  let initializers : Array[FunctionId] = []
  for init in module.initializers {
    if init.is_valid() && init.to_int() < n && complete_map[init.to_int()] >= 0 {
      initializers.push(FunctionId::from_int(complete_map[init.to_int()]))
    }
  }
  let export_items : Array[@ir.Export] = []
  for item in module.exports {
    if item.func.is_valid() && item.func.to_int() < n &&
      complete_map[item.func.to_int()] >= 0 {
      export_items.push({
        ..item,
        func: FunctionId::from_int(complete_map[item.func.to_int()]),
      })
    }
  }
  let entry = if module.entry_func.is_valid() && module.entry_func.to_int() < n &&
    complete_map[module.entry_func.to_int()] >= 0 {
    FunctionId::from_int(complete_map[module.entry_func.to_int()])
  } else {
    FunctionId::from_int(-1)
  }
  let updated = module
    .with_functions(rebuilt_functions)
    .with_initializers(initializers)
    .with_exports(export_items)
    .with_entry(entry)
  // 通过重建后的模块内容回写原模块数组，保持调用方持有同一模块引用。
  module.functions.clear()
  for func in updated.functions {
    module.functions.push(func)
  }
  module.initializers.clear()
  for init in updated.initializers {
    module.initializers.push(init)
  }
  module.exports.clear()
  for item in updated.exports {
    module.exports.push(item)
  }
  module.set_entry_function(updated.entry_func)
  module.rebuild_symbols()
  true
}
