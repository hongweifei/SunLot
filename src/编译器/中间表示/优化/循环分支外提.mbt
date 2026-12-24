/// 循环不变分支外提（循环头条件守卫外提）。
///
/// 针对循环头只含一条 `CondJump`、条件值定义在循环外且循环头无块参数的
/// 自然循环：把循环头条件判断移到唯一外部前驱与循环头之间的新守卫块，
/// 循环头改为无条件跳入循环体。由于条件在循环内不变，进入循环后无需
/// 重复判断；零次迭代路径直接由守卫跳往出口，保持原语义。
/// 不可约循环、多个外部前驱、带块参数/实参、循环头含其他指令或条件在循环内
/// 定义的形状均保守跳过。

fn unswitch_loop_set(func : Function, blocks : Array[Int]) -> Array[Bool] {
  let set = Array::make(func.blocks.length(), false)
  for b in blocks {
    if b >= 0 && b < set.length() {
      set[b] = true
    }
  }
  set
}

fn unswitch_count_targets(term : Instr, block : Int) -> Int {
  let mut count = 0
  match term.kind {
    Jump(target~) => if target.block.to_int() == block {
      count = 1
    }
    CondJump(then_target~, else_target~, ..) => {
      if then_target.block.to_int() == block {
        count = count + 1
      }
      if else_target.block.to_int() == block {
        count = count + 1
      }
    }
    Switch(cases~, ..) => for item in cases {
      if item.target.block.to_int() == block {
        count = count + 1
      }
    }
    BranchError(ok_block~, err_block~, ..) => {
      if ok_block.to_int() == block {
        count = count + 1
      }
      if err_block.to_int() == block {
        count = count + 1
      }
    }
    _ => ()
  }
  count
}

fn unswitch_edge_args_empty(term : Instr, block : Int) -> Bool {
  match term.kind {
    Jump(target~) =>
      target.block.to_int() != block || target.args.length() == 0
    CondJump(then_target~, else_target~, ..) =>
      (then_target.block.to_int() != block || then_target.args.length() == 0) &&
      (else_target.block.to_int() != block || else_target.args.length() == 0)
    Switch(cases~, ..) => {
      for item in cases {
        if item.target.block.to_int() == block && item.target.args.length() > 0 {
          return false
        }
      }
      true
    }
    BranchError(..) => true
    _ => true
  }
}

fn unswitch_redirect_pred(
  func : Function,
  pred : Int,
  from_block : Int,
  to_block : BlockId,
) -> Bool {
  let instrs = func.blocks[pred].instrs
  if instrs.length() == 0 {
    return false
  }
  let last = instrs.length() - 1
  let term = instrs[last]
  let replaced = match term.kind {
    Jump(target~) if target.block.to_int() == from_block =>
      Some({
        ..term,
        kind: InstrKind::Jump(target={ block: to_block, args: target.args }),
      })
    CondJump(cond~, then_target~, else_target~) => {
      let new_then : BranchTarget = if then_target.block.to_int() == from_block {
        { block: to_block, args: then_target.args }
      } else {
        then_target
      }
      let new_else : BranchTarget = if else_target.block.to_int() == from_block {
        { block: to_block, args: else_target.args }
      } else {
        else_target
      }
      Some({
        ..term,
        kind: InstrKind::CondJump(
          cond~, then_target=new_then, else_target=new_else,
        ),
      })
    }
    Switch(scrutinee~, cases~) => {
      let out : Array[SwitchCase] = []
      for item in cases {
        if item.target.block.to_int() == from_block {
          out.push({
            tag: item.tag,
            target: { block: to_block, args: item.target.args },
          })
        } else {
          out.push(item)
        }
      }
      Some({ ..term, kind: InstrKind::Switch(scrutinee~, cases=out) })
    }
    BranchError(error~, ok_block~, err_block~) => {
      let new_ok = if ok_block.to_int() == from_block { to_block } else { ok_block }
      let new_err = if err_block.to_int() == from_block { to_block } else { err_block }
      Some({
        ..term,
        kind: InstrKind::BranchError(error~, ok_block=new_ok, err_block=new_err),
      })
    }
    _ => None
  }
  match replaced {
    Some(updated) => {
      func.blocks[pred].instrs[last] = updated
      true
    }
    None => false
  }
}

fn try_unswitch_loop(
  func : Function,
  loop_info : NaturalLoop,
  cfg : CfgInfo,
  defs : DefUseInfo,
) -> Bool {
  if loop_info.irreducible || loop_info.header <= 0 ||
    loop_info.header >= func.blocks.length() {
    return false
  }
  let header = loop_info.header
  if header >= cfg.reachable.length() || !cfg.reachable[header] {
    return false
  }
  let header_block = func.blocks[header]
  if header_block.params.length() != 0 || header_block.instrs.length() != 1 {
    return false
  }
  let term = header_block.instrs[0]
  let (cond, then_target, else_target) = match term.kind {
    CondJump(cond~, then_target~, else_target~) => {
      (cond, then_target, else_target)
    }
    _ => return false
  }
  if then_target.args.length() != 0 || else_target.args.length() != 0 {
    return false
  }
  let loop_set = unswitch_loop_set(func, loop_info.blocks)
  let then_in = then_target.block.is_valid() &&
    then_target.block.to_int() < loop_set.length() &&
    loop_set[then_target.block.to_int()]
  let else_in = else_target.block.is_valid() &&
    else_target.block.to_int() < loop_set.length() &&
    loop_set[else_target.block.to_int()]
  if then_in == else_in {
    return false
  }
  let inside = if then_in { then_target } else { else_target }
  let outside = if then_in { else_target } else { then_target }
  if !inside.block.is_valid() || !outside.block.is_valid() ||
    inside.block.to_int() >= func.blocks.length() ||
    outside.block.to_int() >= func.blocks.length() {
    return false
  }
  let outside_preds : Array[Int] = []
  for pred in cfg.predecessors[header] {
    if pred >= 0 && pred < loop_set.length() && !loop_set[pred] {
      outside_preds.push(pred)
    }
  }
  if outside_preds.length() != 1 {
    return false
  }
  let pred = outside_preds[0]
  let pred_instrs = func.blocks[pred].instrs
  if pred_instrs.length() == 0 {
    return false
  }
  let pred_term = pred_instrs[pred_instrs.length() - 1]
  if unswitch_count_targets(pred_term, header) != 1 ||
    !unswitch_edge_args_empty(pred_term, header) {
    return false
  }
  if !cond.is_valid() || cond.to_int() >= defs.def_block.length() {
    return false
  }
  let cond_block = defs.def_block[cond.to_int()]
  if cond_block < 0 || cond_block >= loop_set.length() || loop_set[cond_block] {
    return false
  }
  let guard_raw = func.blocks.length()
  let guard_id = BlockId::from_int(guard_raw)
  let guard_label = unique_block_label(func, header_block.label + "_守卫")
  let guard_then = if then_in { BlockId::from_int(header) } else { outside.block }
  let guard_else = if then_in { outside.block } else { BlockId::from_int(header) }
  let guard_term = {
    ..@ir.instr_cond_jump(cond, guard_then, [], guard_else, []),
    pos: term.pos,
  }
  if !unswitch_redirect_pred(func, pred, header, guard_id) {
    return false
  }
  func.blocks[header].instrs[0] = {
    ..@ir.instr_jump(inside.block, inside.args),
    pos: term.pos,
  }
  func.blocks.push({
    id: guard_id,
    label: guard_label,
    params: [],
    instrs: [guard_term],
  })
  true
}

fn unswitch_loops_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    let info = compute_loop_info(func)
    if info.irreducible || info.loops.length() == 0 {
      break
    }
    let cfg = compute_cfg(func)
    let defs = compute_def_use(func)
    let mut changed_this_round = false
    for loop_info in info.loops {
      if try_unswitch_loop(func, loop_info, cfg, defs) {
        changed = true
        changed_this_round = true
        break
      }
    }
    if !changed_this_round {
      break
    }
  }
  changed
}

/// 对模块内函数执行循环头不变分支外提；返回是否发生变化。
pub fn unswitch_loops_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if func.is_runtime {
      continue
    }
    if unswitch_loops_function(func) {
      changed = true
    }
  }
  changed
}
