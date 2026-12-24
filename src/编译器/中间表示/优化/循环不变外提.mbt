/// 循环不变代码外提（LICM）。
///
/// 只外提无副作用、无陷阱的纯计算到循环前导块；常量池加载、算术、比较、
/// 布尔、向量与安全转换可外提。仅当循环体不存在任何内存写入、调用、分配、
/// 引用计数/根/清理操作且循环头无块参数时，才允许把循环头内的不变内存装载
/// 外提到前导块（前导块只在进入循环头时执行，保持陷阱与零次迭代语义）。
/// 不可约循环、含清理/根操作的循环、多外部前驱循环保守跳过。

fn licm_pure_hoistable(instr : Instr) -> Bool {
  let result = instr.result_id()
  if !result.is_valid() || @ir.is_terminator(instr) {
    return false
  }
  match instr.kind {
    MemLoad(..) | Safepoint(..) | RootPush(..) | RootPop(..)
    | CleanupPush(..) | CleanupPop | CleanupExitTo(..)
    | RefInc(..) | RefDec(..) | RefReplace(..)
    | FloatBin(..) | FloatNeg(..) | FloatCmp(..) => false
    Convert(op~, ..) => match op {
      FloatToInt | IntToFloat | FloatCast => false
      _ => is_dead_removable(instr)
    }
    _ => is_dead_removable(instr)
  }
}

fn loop_blocks_set(func : Function, blocks : Array[Int]) -> Array[Bool] {
  let set = Array::make(func.blocks.length(), false)
  for b in blocks {
    if b >= 0 && b < set.length() {
      set[b] = true
    }
  }
  set
}

fn loop_has_boundary_ops(func : Function, loop_set : Array[Bool]) -> Bool {
  for b in 0..<func.blocks.length() {
    if !loop_set[b] {
      continue
    }
    for instr in func.blocks[b].instrs {
      match instr.kind {
        CleanupPush(..) | CleanupPop | CleanupExitTo(..)
        | RootPush(..) | RootPop(..) | RefReplace(..) => return true
        _ => ()
      }
    }
  }
  false
}

fn loop_allows_load_hoist(func : Function, loop_set : Array[Bool]) -> Bool {
  for b in 0..<func.blocks.length() {
    if !loop_set[b] {
      continue
    }
    for instr in func.blocks[b].instrs {
      match instr.kind {
        MemLoad(..) => ()
        _ =>
          if @ir.is_terminator(instr) || is_dead_removable(instr) {
            ()
          } else {
            return false
          }
      }
    }
  }
  true
}

fn branch_targets_block(target : BranchTarget, block : Int) -> Bool {
  target.block.to_int() == block
}

fn redirect_terminator(
  instr : Instr,
  from : Int,
  to : BlockId,
) -> (Instr, Bool) {
  match instr.kind {
    Jump(target~) if target.block.to_int() == from =>
      ({ ..instr, kind: InstrKind::Jump(target={ block: to, args: target.args }) }, true)
    CondJump(cond~, then_target~, else_target~) => {
      let mut changed = false
      let mut new_then = then_target
      let mut new_else = else_target
      if then_target.block.to_int() == from {
        new_then = { block: to, args: then_target.args }
        changed = true
      }
      if else_target.block.to_int() == from {
        new_else = { block: to, args: else_target.args }
        changed = true
      }
      if changed {
        (
          {
            ..instr,
            kind: InstrKind::CondJump(cond~, then_target=new_then, else_target=new_else),
          },
          true,
        )
      } else {
        (instr, false)
      }
    }
    Switch(scrutinee~, cases~) => {
      let mut changed = false
      let new_cases : Array[SwitchCase] = []
      for item in cases {
        if item.target.block.to_int() == from {
          new_cases.push({
            tag: item.tag,
            target: { block: to, args: item.target.args },
          })
          changed = true
        } else {
          new_cases.push(item)
        }
      }
      if changed {
        ({ ..instr, kind: InstrKind::Switch(scrutinee~, cases=new_cases) }, true)
      } else {
        (instr, false)
      }
    }
    BranchError(error~, ok_block~, err_block~) => {
      let mut changed = false
      let mut new_ok = ok_block
      let mut new_err = err_block
      if ok_block.to_int() == from {
        new_ok = to
        changed = true
      }
      if err_block.to_int() == from {
        new_err = to
        changed = true
      }
      if changed {
        ({ ..instr, kind: InstrKind::BranchError(error~, ok_block=new_ok, err_block=new_err) }, true)
      } else {
        (instr, false)
      }
    }
    _ => (instr, false)
  }
}

fn terminator_targets_block(instr : Instr, block : Int) -> Bool {
  match instr.kind {
    Jump(target~) => target.block.to_int() == block
    CondJump(then_target~, else_target~, ..) =>
      then_target.block.to_int() == block || else_target.block.to_int() == block
    Switch(cases~, ..) => {
      for item in cases {
        if item.target.block.to_int() == block {
          return true
        }
      }
      false
    }
    BranchError(ok_block~, err_block~, ..) =>
      ok_block.to_int() == block || err_block.to_int() == block
    _ => false
  }
}

fn target_args_nonempty(instr : Instr, block : Int) -> Bool {
  match instr.kind {
    Jump(target~) =>
      target.block.to_int() == block && target.args.length() > 0
    CondJump(then_target~, else_target~, ..) =>
      (then_target.block.to_int() == block && then_target.args.length() > 0) ||
      (else_target.block.to_int() == block && else_target.args.length() > 0)
    Switch(cases~, ..) => {
      for item in cases {
        if item.target.block.to_int() == block && item.target.args.length() > 0 {
          return true
        }
      }
      false
    }
    _ => false
  }
}

fn outside_predecessor(
  func : Function,
  cfg : CfgInfo,
  loop_set : Array[Bool],
  header : Int,
) -> Int {
  let outside : Array[Int] = []
  for pred in cfg.predecessors[header] {
    if !loop_set[pred] {
      outside.push(pred)
    }
  }
  if outside.length() != 1 {
    return -1
  }
  outside[0]
}

fn existing_preheader(
  func : Function,
  cfg : CfgInfo,
  pred : Int,
  header : Int,
) -> Bool {
  if pred < 0 || cfg.successors[pred].length() != 1 ||
    cfg.successors[pred][0] != header {
    return false
  }
  let instrs = func.blocks[pred].instrs
  if instrs.length() == 0 {
    return false
  }
  match instrs[instrs.length() - 1].kind {
    Jump(target~) if target.block.to_int() == header && target.args.length() == 0 =>
      true
    _ => false
  }
}

fn unique_block_label(func : Function, base : String) -> String {
  let mut label = base
  let mut suffix = 0
  let mut duplicate = true
  while duplicate {
    duplicate = false
    for block in func.blocks {
      if block.label == label {
        duplicate = true
        break
      }
    }
    if duplicate {
      suffix = suffix + 1
      label = base + "_" + suffix.to_string()
    }
  }
  label
}

fn remove_marked_instructions(
  func : Function,
  remove_flags : Array[Array[Bool]],
) -> Unit {
  let maps : Array[Array[Int]] = []
  for b in 0..<func.blocks.length() {
    let block = func.blocks[b]
    let flags : Array[Bool] = if b < remove_flags.length() {
      remove_flags[b]
    } else {
      []
    }
    let map : Array[Int] = Array::make(block.instrs.length(), -1)
    let kept : Array[Instr] = []
    for i in 0..<block.instrs.length() {
      if i >= flags.length() || !flags[i] {
        map[i] = kept.length()
        kept.push(block.instrs[i])
      }
    }
    maps.push(map)
    block.instrs.clear()
    for instr in kept {
      block.instrs.push(instr)
    }
  }
  let old_safepoints = func.safepoints.copy()
  func.safepoints.clear()
  for sp in old_safepoints {
    let b = sp.block.to_int()
    if b >= 0 && b < maps.length() {
      let map = maps[b]
      if sp.instr_index >= 0 && sp.instr_index < map.length() &&
        map[sp.instr_index] >= 0 {
        func.safepoints.push({
          ..sp,
          instr_index: map[sp.instr_index],
        })
      }
    }
  }
}

fn loop_hoist_once(func : Function, info : LoopInfo, loop_index : Int) -> Bool {
  if info.irreducible {
    return false
  }
  let loop_info = info.loops[loop_index]
  if loop_info.irreducible || loop_info.blocks.length() == 0 {
    return false
  }
  let header = loop_info.header
  if header < 0 || header >= func.blocks.length() {
    return false
  }
  if func.blocks[header].params.length() > 0 {
    return false
  }
  let cfg = compute_cfg(func)
  let loop_set = loop_blocks_set(func, loop_info.blocks)
  if loop_has_boundary_ops(func, loop_set) {
    return false
  }
  let depths = compute_flow_depths(func)
  if !depths.valid {
    return false
  }
  let pred = outside_predecessor(func, cfg, loop_set, header)
  if pred < 0 {
    return false
  }
  let pred_instrs = func.blocks[pred].instrs
  if pred_instrs.length() == 0 {
    return false
  }
  let pred_term = pred_instrs[pred_instrs.length() - 1]
  if target_args_nonempty(pred_term, header) {
    return false
  }
  for b in loop_info.blocks {
    let instrs = func.blocks[b].instrs
    if instrs.length() == 0 {
      continue
    }
    if target_args_nonempty(instrs[instrs.length() - 1], header) {
      return false
    }
  }
  let load_allowed = loop_allows_load_hoist(func, loop_set)
  let dom = compute_dominators(func)
  let def_use = compute_def_use(func)
  let flags : Array[Array[Bool]] = []
  let hoisted : Array[Instr] = []
  let mut changed = false
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    let block_flags = Array::make(instrs.length(), false)
    if loop_set[b] {
      for i in 0..<instrs.length() {
        let instr = instrs[i]
        let result = instr.result_id()
        if !result.is_valid() || result.to_int() >= def_use.use_count.length() ||
          def_use.use_count[result.to_int()] == 0 {
          continue
        }
        let is_load = match instr.kind {
          MemLoad(..) => true
          _ => false
        }
        if is_load {
          if !load_allowed || b != header {
            continue
          }
        } else if !licm_pure_hoistable(instr) {
          continue
        }
        let mut invariant = true
        for used in instr.uses() {
          let raw = used.to_int()
          if raw < 0 || raw >= def_use.def_block.length() {
            invariant = false
            break
          }
          let def_b = def_use.def_block[raw]
          if def_b < 0 || def_b >= loop_set.length() || loop_set[def_b] ||
            !dom.dominates(def_b, header) {
            invariant = false
            break
          }
        }
        if invariant {
          // 外提结果必须仍被前导块支配：所有使用位于循环内，或位于循环头支配的块。
          let raw_result = result.to_int()
          for use_site in def_use.uses[raw_result] {
            if use_site.block < 0 || use_site.block >= loop_set.length() ||
              (!loop_set[use_site.block] && !dom.dominates(header, use_site.block)) {
              invariant = false
              break
            }
          }
        }
        if invariant {
          block_flags[i] = true
          hoisted.push(instr)
          changed = true
        }
      }
    }
    flags.push(block_flags)
  }
  if !changed {
    return false
  }
  // 外提前确定前导块：已有前导复用，否则在唯一外部前驱边插入新前导。
  let use_existing = existing_preheader(func, cfg, pred, header)
  let mut preheader_index = pred
  if !use_existing {
    let new_index = func.blocks.length()
    let new_id = BlockId::from_int(new_index)
    let label = unique_block_label(func, "循环前导_" + header.to_string())
    let pos = pred_term.pos
    let new_jump = { ..@ir.instr_jump(header, []), pos }
    let new_block : Block = {
      id: new_id,
      label,
      params: [],
      instrs: [new_jump],
    }
    func.blocks.push(new_block)
    let updated_term = match redirect_terminator(pred_term, header, new_id) {
      (instr, true) => instr
      (instr, false) => instr
    }
    func.blocks[pred].instrs[pred_instrs.length() - 1] = updated_term
    preheader_index = new_index
  }
  // 从循环块移除外提指令并重编号安全点。
  remove_marked_instructions(func, flags)
  // 将外提指令插在前导块终止指令之前，保留前导原有定义顺序。
  let pre_instrs = func.blocks[preheader_index].instrs
  let last = pre_instrs.length() - 1
  let term = pre_instrs[last]
  let prefix : Array[Instr] = []
  for i in 0..<last {
    prefix.push(pre_instrs[i])
  }
  pre_instrs.clear()
  for instr in prefix {
    pre_instrs.push(instr)
  }
  for instr in hoisted {
    pre_instrs.push(instr)
  }
  pre_instrs.push(term)
  true
}

fn licm_function_impl(func : Function, first_info : LoopInfo?) -> Bool {
  let mut changed = false
  for _ in 0..<32 {
    let info = match first_info {
      Some(value) =>
        if changed {
          compute_loop_info(func)
        } else {
          value
        }
      None => compute_loop_info(func)
    }
    if info.irreducible || info.loops.length() == 0 {
      break
    }
    // 优先处理更深的嵌套循环，深度相同按循环头编号升序。
    let order : Array[Int] = []
    for i in 0..<info.loops.length() {
      order.push(i)
    }
    order.mut_view().stable_sort_by(fn(a : Int, b : Int) -> Int {
      let da = info.loops[a].depth
      let db = info.loops[b].depth
      if da != db {
        return if da > db { -1 } else { 1 }
      }
      let ha = info.loops[a].header
      let hb = info.loops[b].header
      if ha < hb { -1 } else if ha > hb { 1 } else { 0 }
    })
    let mut hoisted_any = false
    for index in order {
      if loop_hoist_once(func, info, index) {
        hoisted_any = true
        changed = true
        break
      }
    }
    if !hoisted_any {
      break
    }
  }
  changed
}

/// 对单个函数执行循环不变外提；返回是否发生变化。
pub fn hoist_loop_invariants_function(func : Function) -> Bool {
  licm_function_impl(func, None)
}

/// 对整个模块执行循环不变外提，首次循环分析优先复用分析缓存。
pub fn hoist_loop_invariants_module(
  module : Module,
  cache : AnalysisCache,
) -> Bool {
  let mut changed = false
  for i in 0..<module.functions.length() {
    let func = module.functions[i]
    if func.is_runtime {
      continue
    }
    let first = cache.loops(module, i)
    if licm_function_impl(func, Some(first)) {
      changed = true
    }
  }
  changed
}
