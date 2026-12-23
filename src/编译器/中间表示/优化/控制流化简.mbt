/// 控制流化简：空块跳转穿透、块参数消除与规范化块顺序。
///
/// 所有变换保持支配关系、块实参对应关系、清理栈与源位置不变；
/// 不可达块在校理化后删除并同步安全点表。

fn jump_args_are_block_params(block : Block, args : Array[ValueId]) -> Bool {
  if args.length() != block.params.length() {
    return false
  }
  for i in 0..<args.length() {
    if args[i] != block.params[i] {
      return false
    }
  }
  true
}

fn resolve_forward_block(func : Function, start : Int) -> Int {
  let n = func.blocks.length()
  let mut current = start
  let mut steps = 0
  while steps <= n {
    steps = steps + 1
    if current < 0 || current >= n {
      return start
    }
    let block = func.blocks[current]
    if block.instrs.length() != 1 {
      return current
    }
    match block.instrs[0].kind {
      Jump(target~) => {
        let tb = target.block.to_int()
        if tb == current {
          return current
        }
        if !jump_args_are_block_params(block, target.args) {
          return current
        }
        if tb == 0 {
          return 0
        }
        current = tb
      }
      _ => return current
    }
  }
  start
}

fn thread_forwarding_blocks(func : Function) -> Bool {
  let n = func.blocks.length()
  let map : Array[Int] = Array::make(n, -1)
  let mut any = false
  for b in 1..<n {
    let final = resolve_forward_block(func, b)
    if final != b {
      map[b] = final
      any = true
    }
  }
  if !any {
    return false
  }
  remap_instruction_blocks(func, map)
  true
}

fn remove_target_arg(target : BranchTarget, target_block : Int, arg_index : Int) -> BranchTarget {
  if target.block.to_int() != target_block || arg_index < 0 ||
    arg_index >= target.args.length() {
    return target
  }
  let args : Array[ValueId] = []
  for i in 0..<target.args.length() {
    if i != arg_index {
      args.push(target.args[i])
    }
  }
  { block: target.block, args }
}

fn remove_target_arg_from_instr(
  instr : Instr,
  target_block : Int,
  arg_index : Int,
) -> Instr {
  let kind = match instr.kind {
    Jump(target~) =>
      InstrKind::Jump(
        target=remove_target_arg(target, target_block, arg_index),
      )
    CondJump(cond~, then_target~, else_target~) =>
      InstrKind::CondJump(
        cond~,
        then_target=remove_target_arg(then_target, target_block, arg_index),
        else_target=remove_target_arg(else_target, target_block, arg_index),
      )
    Switch(scrutinee~, cases~) => {
      let mapped : Array[SwitchCase] = []
      for item in cases {
        mapped.push({
          tag: item.tag,
          target: remove_target_arg(item.target, target_block, arg_index),
        })
      }
      InstrKind::Switch(scrutinee~, cases=mapped)
    }
    other => other
  }
  { kind, pos: { line: instr.pos.line, col: instr.pos.col } }
}

fn remove_target_arg_everywhere(
  func : Function,
  target_block : Int,
  arg_index : Int,
) -> Unit {
  for block in func.blocks {
    let instrs = block.instrs
    for i in 0..<instrs.length() {
      instrs[i] = remove_target_arg_from_instr(
        instrs[i], target_block, arg_index,
      )
    }
  }
}

fn remove_block_param(func : Function, block_index : Int, param_index : Int) -> Unit {
  remove_target_arg_everywhere(func, block_index, param_index)
  let block = func.blocks[block_index]
  let new_params : Array[ValueId] = []
  for i in 0..<block.params.length() {
    if i != param_index {
      new_params.push(block.params[i])
    }
  }
  block.params.clear()
  for param in new_params {
    block.params.push(param)
  }
}

fn remove_unused_block_params(func : Function) -> Bool {
  let mut changed = false
  let mut again = true
  while again {
    again = false
    let def_use = compute_def_use(func)
    for b in 1..<func.blocks.length() {
      let block = func.blocks[b]
      let mut index = 0
      while index < block.params.length() {
        let param = block.params[index]
        if param.is_valid() && param.to_int() < def_use.use_count.length() &&
          def_use.use_count[param.to_int()] == 0 {
          remove_block_param(func, b, index)
          again = true
          changed = true
        } else {
          index = index + 1
        }
      }
    }
  }
  changed
}

fn eliminate_alias_block_params(func : Function) -> Bool {
  let mut changed = false
  let mut again = true
  while again {
    again = false
    let cfg = compute_cfg(func)
    let dom = compute_dominators(func)
    let def_use = compute_def_use(func)
    let branches = collect_function_branches(func)
    for b in 1..<func.blocks.length() {
      if !cfg.reachable[b] {
        continue
      }
      let block = func.blocks[b]
      let mut index = 0
      while index < block.params.length() {
        let param = block.params[index]
        let mut seen = 0
        let mut candidate = ValueId::from_int(-1)
        let mut consistent = true
        for branch in branches {
          if branch.target == b {
            if index >= branch.args.length() {
              consistent = false
              break
            }
            let arg = branch.args[index]
            if seen == 0 {
              candidate = arg
            } else if candidate != arg {
              consistent = false
              break
            }
            seen = seen + 1
          }
        }
        let mut replaced = false
        if seen > 0 && consistent && candidate.is_valid() &&
          candidate != param && candidate.to_int() < func.values.length() &&
          def_use.def_block[candidate.to_int()] >= 0 &&
          def_use.def_block[candidate.to_int()] != b &&
          dom.dominates(def_use.def_block[candidate.to_int()], b) &&
          @ir.ty_equal(func.value_ty_at(candidate), func.value_ty_at(param)) {
          let map = identity_map(func.values.length())
          map[param.to_int()] = candidate.to_int()
          if has_use_change(func, map) {
            rewrite_value_uses(func, map)
            changed = true
          }
          remove_block_param(func, b, index)
          changed = true
          again = true
          replaced = true
        }
        if !replaced {
          index = index + 1
        }
      }
    }
  }
  changed
}

fn dfs_canonical(
  func : Function,
  cfg : CfgInfo,
  block : Int,
  visited : Array[Bool],
  post : Array[Int],
) -> Unit {
  if visited[block] {
    return
  }
  visited[block] = true
  for succ in cfg.successors[block] {
    if succ >= 0 && succ < func.blocks.length() && !visited[succ] {
      dfs_canonical(func, cfg, succ, visited, post)
    }
  }
  post.push(block)
}

fn canonicalize_block_order(func : Function) -> Bool {
  if func.blocks.length() <= 1 {
    return false
  }
  let cfg = compute_cfg(func)
  let visited : Array[Bool] = Array::make(func.blocks.length(), false)
  let post : Array[Int] = []
  dfs_canonical(func, cfg, 0, visited, post)
  let order : Array[Int] = []
  let mut i = post.length()
  while i > 0 {
    i = i - 1
    order.push(post[i])
  }
  if order.length() != func.blocks.length() {
    // 仍有不可达块；此处在规范顺序前保留它们，交给不可达块删除处理。
    for b in 0..<func.blocks.length() {
      if !visited[b] {
        order.push(b)
      }
    }
  }
  let mut identity = true
  for new_index in 0..<order.length() {
    if order[new_index] != new_index {
      identity = false
      break
    }
  }
  if identity {
    return false
  }
  let block_map : Array[Int] = Array::make(func.blocks.length(), -1)
  for new_index in 0..<order.length() {
    block_map[order[new_index]] = new_index
  }
  let new_blocks : Array[Block] = []
  for new_index in 0..<order.length() {
    let old_block = func.blocks[order[new_index]]
    let block = func.blocks[order[new_index]]
    let instrs = block.instrs
    let mapped : Array[Instr] = []
    let identity_values = identity_map(func.values.length())
    for instr in instrs {
      mapped.push(map_instr(
        instr, identity_values, identity_values, block_map,
        identity_values, identity_values,
      ))
    }
    new_blocks.push({ ..old_block, id: new_index, instrs: mapped })
  }
  replace_function_blocks(func, new_blocks)
  remap_safepoint_block_indices(func, block_map)
  true
}

/// 对单个函数执行控制流化简；返回是否发生变化。
pub fn simplify_cfg_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    let mut round_changed = false
    if thread_forwarding_blocks(func) {
      round_changed = true
    }
    if remove_unreachable_blocks(func) {
      round_changed = true
    }
    if remove_unused_block_params(func) {
      round_changed = true
    }
    if eliminate_alias_block_params(func) {
      round_changed = true
    }
    if canonicalize_block_order(func) {
      round_changed = true
    }
    if round_changed {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行控制流化简。
pub fn simplify_cfg_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && simplify_cfg_function(func) {
      changed = true
    }
  }
  changed
}
