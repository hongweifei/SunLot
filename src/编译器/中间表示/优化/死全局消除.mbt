using @ir {
  type Global,
}

/// 模块级死全局变量消除。
///
/// 后端数据区只为内部指令 `GetGlobal`/`SetGlobal`/`GlobalAddr` 使用全局偏移，
/// PE32+/ELF64/Mach-O64 写出器不把模块全局变量登记为外部可见符号；因此没有任何
/// 指令引用的模块全局变量可以安全删除。删除后按原顺序重编号全局表，并同步重映射
/// 全部函数中的全局编号引用与模块符号索引。

fn collect_used_globals(
  func : Function,
  used : Array[Bool],
) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let target = match instr.kind {
        GetGlobal(global~, ..) | SetGlobal(global~, ..)
        | GlobalAddr(global~, ..) => Some(global)
        _ => None
      }
      match target {
        Some(id) => {
          let raw = id.to_int()
          if raw < 0 || raw >= used.length() {
            return false
          }
          used[raw] = true
        }
        None => ()
      }
    }
  }
  true
}

fn remap_global_id(map : Array[Int], id : GlobalId) -> GlobalId {
  let raw = id.to_int()
  if raw < 0 || raw >= map.length() || map[raw] < 0 {
    abort("死全局消除：存在未重映射的全局变量编号引用。")
  }
  GlobalId::from_int(map[raw])
}

fn remap_instr_global_ids(instr : Instr, map : Array[Int]) -> Instr {
  match instr.kind {
    GetGlobal(result~, global~) =>
      {
        ..instr,
        kind: InstrKind::GetGlobal(
          result~, global=remap_global_id(map, global),
        ),
      }
    SetGlobal(global~, value~) =>
      {
        ..instr,
        kind: InstrKind::SetGlobal(
          global=remap_global_id(map, global), value~,
        ),
      }
    GlobalAddr(result~, global~) =>
      {
        ..instr,
        kind: InstrKind::GlobalAddr(
          result~, global=remap_global_id(map, global),
        ),
      }
    _ => instr
  }
}

fn remap_function_global_ids(func : Function, map : Array[Int]) -> Function {
  let blocks : Array[Block] = []
  for block in func.blocks {
    let instrs : Array[Instr] = []
    for instr in block.instrs {
      instrs.push(remap_instr_global_ids(instr, map))
    }
    blocks.push({ ..block, instrs })
  }
  { ..func, blocks }
}

/// 删除无引用的模块全局变量并重映射全部全局编号引用；返回是否发生变化。
pub fn eliminate_dead_globals_module(module : Module) -> Bool {
  let n = module.globals.length()
  if n == 0 {
    return false
  }
  let used : Array[Bool] = Array::make(n, false)
  for func in module.functions {
    if !collect_used_globals(func, used) {
      return false
    }
  }
  let mut any_dropped = false
  for i in 0..<n {
    if !used[i] {
      any_dropped = true
    }
  }
  if !any_dropped {
    return false
  }
  let map : Array[Int] = Array::make(n, -1)
  let kept_globals : Array[Global] = []
  for i in 0..<n {
    if used[i] {
      map[i] = kept_globals.length()
      kept_globals.push(module.globals[i])
    }
  }
  let kept_functions : Array[Function] = []
  for func in module.functions {
    kept_functions.push(remap_function_global_ids(func, map))
  }
  let updated = module
    .with_globals(kept_globals)
    .with_functions(kept_functions)
  module.globals.clear()
  for global in updated.globals {
    module.globals.push(global)
  }
  module.functions.clear()
  for func in updated.functions {
    module.functions.push(func)
  }
  module.rebuild_symbols()
  true
}
