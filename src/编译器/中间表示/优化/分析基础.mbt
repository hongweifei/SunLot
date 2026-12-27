/// 优化分析基础：控制流图、支配关系、定义使用链、活跃性、
/// 槽位/根/清理事实与调用图。
///
/// 所有分析均为确定性的纯函数，输入函数或模块，输出不可变分析结果；
/// 缓存与失效由 `分析缓存.mbt` 中的 `AnalysisCache` 管理。

using @ir {
  type Function,
  type Instr,
  type InstrKind,
  type BranchTarget,
  type SwitchCase,
  type Module,
  type Block,
  type Safepoint,
  type SourcePos,
  type Ty,
  type ValueId,
  type SlotId,
  type BlockId,
  type FunctionId,
  type GlobalId,
  type ConstantId,
  type ExternalId,
  type IntWidth,
  type Signedness,
  type FloatWidth,
  type Pred,
  type IntBinOp,
  type BoolBinOp,
  type FloatBinOp,
  type ConvertOp,
}

fn value_ids_to_ints(ids : Array[ValueId]) -> Array[Int] {
  let out : Array[Int] = []
  for id in ids {
    out.push(id.to_int())
  }
  out
}

fn slot_ids_to_ints(ids : Array[SlotId]) -> Array[Int] {
  let out : Array[Int] = []
  for id in ids {
    out.push(id.to_int())
  }
  out
}

fn block_ids_to_ints(ids : Array[BlockId]) -> Array[Int] {
  let out : Array[Int] = []
  for id in ids {
    out.push(id.to_int())
  }
  out
}

/// 控制流分支边：源块、目标块与目标块实参。
pub(all) struct CfgBranch {
  from : Int
  target : Int
  args : Array[Int]
}

/// 返回终止指令携带的分支目标；非终止指令返回空数组。
pub fn terminator_edges(instr : Instr) -> Array[BranchTarget] {
  match instr.kind {
    Jump(target~) => [target]
    CondJump(then_target~, else_target~, ..) => [then_target, else_target]
    Switch(cases~, ..) => {
      let out : Array[BranchTarget] = []
      for item in cases {
        out.push(item.target)
      }
      out
    }
    BranchError(ok_block~, err_block~, ..) => [
      { block: ok_block, args: [] },
      { block: err_block, args: [] },
    ]
    _ => []
  }
}

/// 控制流图分析结果。
pub(all) struct CfgInfo {
  block_count : Int
  /// 每个块的后继块；保持首次出现顺序并去重。
  successors : Array[Array[Int]]
  /// 每个块的前驱块；按块编号升序去重。
  predecessors : Array[Array[Int]]
  reachable : Array[Bool]
  /// 从入口块做确定性广度优先遍历得到可达块顺序。
  reachable_blocks : Array[Int]
}

fn unique_successors(instrs : Array[Instr]) -> Array[Int] {
  let out : Array[Int] = []
  if instrs.length() == 0 {
    return out
  }
  let term = instrs[instrs.length() - 1]
  for target in terminator_edges(term) {
    let tb = target.block.to_int()
    let mut seen = false
    for existing in out {
      if existing == tb {
        seen = true
      }
    }
    if !seen && tb >= 0 {
      out.push(tb)
    }
  }
  out
}

/// 计算单个函数的控制流图。
pub fn compute_cfg(func : Function) -> CfgInfo {
  let n = func.blocks.length()
  let successors : Array[Array[Int]] = []
  for b in 0..<n {
    successors.push(unique_successors(func.blocks[b].instrs))
  }
  let predecessors : Array[Array[Int]] = []
  for _ in 0..<n {
    predecessors.push([])
  }
  for b in 0..<n {
    for target in successors[b] {
      if target >= 0 && target < n {
        let mut exists = false
        for p in predecessors[target] {
          if p == b {
            exists = true
          }
        }
        if !exists {
          predecessors[target].push(b)
        }
      }
    }
  }
  let reachable : Array[Bool] = Array::make(n, false)
  let order : Array[Int] = []
  if n > 0 {
    let queue : Array[Int] = [0]
    reachable[0] = true
    let mut head = 0
    while head < queue.length() {
      let b = queue[head]
      head = head + 1
      order.push(b)
      for target in successors[b] {
        if target >= 0 && target < n && !reachable[target] {
          reachable[target] = true
          queue.push(target)
        }
      }
    }
  }
  { block_count: n, successors, predecessors, reachable, reachable_blocks: order }
}

/// 收集函数所有分支边（含同一目标块的重复边与块实参，保持终止指令顺序）。
pub fn collect_function_branches(func : Function) -> Array[CfgBranch] {
  let out : Array[CfgBranch] = []
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    if instrs.length() == 0 {
      continue
    }
    let term = instrs[instrs.length() - 1]
    for target in terminator_edges(term) {
      out.push({
        from: b,
        target: target.block.to_int(),
        args: value_ids_to_ints(target.args),
      })
    }
  }
  out
}

/// 支配关系分析结果。
pub(all) struct DominatorInfo {
  reachable : Array[Bool]
  /// `dominators[use][def]` 表示 `def` 支配 `use`。
  dominators : Array[Array[Bool]]
  /// 直接支配块编号；入口块、不可达块为 -1。
  immediate_dominator : Array[Int]
  /// 支配树子块列表。
  children : Array[Array[Int]]
  /// 支配边界：`dominance_frontier[b]` 为块 b 的支配边界块，按块编号升序。
  dominance_frontier : Array[Array[Int]]
}

/// 计算单个函数的支配关系与支配树。
pub fn compute_dominators(func : Function) -> DominatorInfo {
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  let reachable = cfg.reachable.copy()
  let dom : Array[Array[Bool]] = []
  for _ in 0..<n {
    dom.push(Array::make(n, true))
  }
  if n > 0 {
    for c in 0..<n {
      dom[0][c] = c == 0
    }
  }
  let mut changed = true
  while changed {
    changed = false
    for b in 1..<n {
      let preds = cfg.predecessors[b]
      if preds.length() == 0 {
        continue
      }
      for c in 0..<n {
        let mut value = true
        for p in preds {
          if !dom[p][c] {
            value = false
          }
        }
        let new_value = if c == b { true } else { value }
        if dom[b][c] != new_value {
          dom[b][c] = new_value
          changed = true
        }
      }
    }
  }
  let idom : Array[Int] = Array::make(n, -1)
  for b in 1..<n {
    if !reachable[b] {
      continue
    }
    let mut best = -1
    for c in 0..<n {
      if c == b || !dom[b][c] || !reachable[c] {
        continue
      }
      let mut closest = true
      for other in 0..<n {
        if other == b || other == c || !dom[b][other] || !reachable[other] {
          continue
        }
        // c 必须是所有其他严格支配者所支配的块（离 b 最近的支配者）。
        if !dom[c][other] {
          closest = false
        }
      }
      if closest {
        best = c
      }
    }
    idom[b] = best
  }
  let children : Array[Array[Int]] = []
  for _ in 0..<n {
    children.push([])
  }
  for b in 0..<n {
    if idom[b] >= 0 {
      children[idom[b]].push(b)
    }
  }
  // 按经典迭代支配边界算法计算；不可达块不参与。
  let frontier : Array[Array[Int]] = []
  for _ in 0..<n {
    frontier.push([])
  }
  for b in 0..<n {
    if !reachable[b] || idom[b] < 0 {
      continue
    }
    let preds = cfg.predecessors[b]
    if preds.length() < 2 {
      continue
    }
    for p in preds {
      if !reachable[p] {
        continue
      }
      let mut runner = p
      while runner >= 0 && runner != idom[b] {
        add_unique_int(frontier[runner], b)
        let next = idom[runner]
        if next == runner {
          break
        }
        runner = next
      }
    }
  }
  {
    reachable,
    dominators: dom,
    immediate_dominator: idom,
    children,
    dominance_frontier: frontier,
  }
}

/// 判断 `dominator` 是否支配 `node`。
pub fn DominatorInfo::dominates(self : DominatorInfo, dominator : Int, node : Int) -> Bool {
  if dominator < 0 || node < 0 || dominator >= self.dominators.length() ||
    node >= self.dominators.length() {
    return false
  }
  self.dominators[node][dominator]
}

/// 值的使用位置；清理动作实参使用 `block = -1, index = -1` 并记录清理下标。
pub(all) struct UseSite {
  block : Int
  index : Int
  cleanup_index : Int
}

/// 定义使用链分析结果。
pub(all) struct DefUseInfo {
  def_block : Array[Int]
  def_index : Array[Int]
  uses : Array[Array[UseSite]]
  use_count : Array[Int]
}

/// 计算单个函数的定义使用链；包含清理动作对值的引用。
pub fn compute_def_use(func : Function) -> DefUseInfo {
  let count = func.values.length()
  let def_block : Array[Int] = Array::make(count, -1)
  let def_index : Array[Int] = Array::make(count, -1)
  let uses : Array[Array[UseSite]] = []
  let use_count : Array[Int] = Array::make(count, 0)
  for _ in 0..<count {
    uses.push([])
  }
  for b in 0..<func.blocks.length() {
    for param in func.blocks[b].params {
      let raw_param = param.to_int()
      if param.is_valid() && raw_param < count {
        def_block[raw_param] = b
        def_index[raw_param] = -1
      }
    }
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      let result = instrs[i].result_id()
      if result.is_valid() && result.to_int() < count {
        let raw_result = result.to_int()
        def_block[raw_result] = b
        def_index[raw_result] = i
      }
      for v in instrs[i].uses() {
        let raw_v = v.to_int()
        if v.is_valid() && raw_v < count {
          uses[raw_v].push({ block: b, index: i, cleanup_index: -1 })
          use_count[raw_v] = use_count[raw_v] + 1
        }
      }
    }
  }
  for ci in 0..<func.cleanups.length() {
    for v in func.cleanups[ci].args {
      let raw_v = v.to_int()
      if v.is_valid() && raw_v < count {
        uses[raw_v].push({ block: -1, index: -1, cleanup_index: ci })
        use_count[raw_v] = use_count[raw_v] + 1
      }
    }
  }
  { def_block, def_index, uses, use_count }
}

/// 活跃性分析结果。
///
/// `live_before/live_after` 记录每条指令前后活跃的值集合；
/// 块级槽位活跃集合记录根槽位与槽位读写在控制流上的活跃范围。
pub(all) struct LivenessInfo {
  value_live_in : Array[Array[Bool]]
  value_live_out : Array[Array[Bool]]
  live_before : Array[Array[Array[Bool]]]
  live_after : Array[Array[Array[Bool]]]
  slot_live_in : Array[Array[Bool]]
  slot_live_out : Array[Array[Bool]]
}

fn mark_bool(target : Array[Bool], value : Int) -> Unit {
  if value >= 0 && value < target.length() {
    target[value] = true
  }
}

fn instr_slot_uses_defs(
  instr : Instr,
  slot_count : Int,
  slot_uses : Array[Bool],
  slot_defs : Array[Bool],
) -> Unit {
  let _ = slot_count
  match instr.kind {
    SlotRead(slot~, ..) | SlotAddr(slot~, ..) | AddrOf(slot~, ..) =>
      mark_bool(slot_uses, slot.to_int())
    SlotWrite(slot~, ..) => mark_bool(slot_defs, slot.to_int())
    RefReplace(slot~, ..) => {
      mark_bool(slot_uses, slot.to_int())
      mark_bool(slot_defs, slot.to_int())
    }
    Safepoint(live_slots~, ..) => for slot in live_slots {
      mark_bool(slot_uses, slot.to_int())
    }
    _ => ()
  }
}

/// 计算单个函数的值与槽位活跃性。
pub fn compute_liveness(func : Function) -> LivenessInfo {
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  let vcount = func.values.length()
  let scount = func.slots.length()
  let v_live_in : Array[Array[Bool]] = []
  let v_live_out : Array[Array[Bool]] = []
  let s_live_in : Array[Array[Bool]] = []
  let s_live_out : Array[Array[Bool]] = []
  for _ in 0..<n {
    v_live_in.push(Array::make(vcount, false))
    v_live_out.push(Array::make(vcount, false))
    s_live_in.push(Array::make(scount, false))
    s_live_out.push(Array::make(scount, false))
  }
  // 预先计算每个块的 use/def 集合。
  let block_uses : Array[Array[Bool]] = []
  let block_defs : Array[Array[Bool]] = []
  let block_s_uses : Array[Array[Bool]] = []
  let block_s_defs : Array[Array[Bool]] = []
  for b in 0..<n {
    let b_use : Array[Bool] = Array::make(vcount, false)
    let b_def : Array[Bool] = Array::make(vcount, false)
    let s_use : Array[Bool] = Array::make(scount, false)
    let s_def : Array[Bool] = Array::make(scount, false)
    for param in func.blocks[b].params {
      mark_bool(b_def, param.to_int())
    }
    for instr in func.blocks[b].instrs {
      let result = instr.result_id()
      let raw_result = result.to_int()
      for v in instr.uses() {
        let raw_v = v.to_int()
        if v.is_valid() && raw_v < vcount && !b_def[raw_v] && !b_use[raw_v] &&
          raw_v != raw_result {
          b_use[raw_v] = true
        }
      }
      if result.is_valid() {
        mark_bool(b_def, raw_result)
      }
      let instr_s_use : Array[Bool] = Array::make(scount, false)
      let instr_s_def : Array[Bool] = Array::make(scount, false)
      instr_slot_uses_defs(instr, scount, instr_s_use, instr_s_def)
      for s in 0..<scount {
        if instr_s_use[s] && !s_def[s] && !s_use[s] {
          s_use[s] = true
        }
        if instr_s_def[s] {
          s_def[s] = true
        }
      }
    }
    block_uses.push(b_use)
    block_defs.push(b_def)
    block_s_uses.push(s_use)
    block_s_defs.push(s_def)
  }
  let mut changed = true
  while changed {
    changed = false
    // 值活跃性向后迭代。
    for bi in 0..<n {
      let b = n - 1 - bi
      let out_v = Array::make(vcount, false)
      for succ in cfg.successors[b] {
        if succ >= 0 && succ < n {
          for v in 0..<vcount {
            if v_live_in[succ][v] {
              out_v[v] = true
            }
          }
        }
      }
      let in_v = block_uses[b].copy()
      for v in 0..<vcount {
        if out_v[v] && !block_defs[b][v] {
          in_v[v] = true
        }
        if v_live_out[b][v] != out_v[v] {
          v_live_out[b][v] = out_v[v]
          changed = true
        }
        if v_live_in[b][v] != in_v[v] {
          v_live_in[b][v] = in_v[v]
          changed = true
        }
      }
      let out_s = Array::make(scount, false)
      for succ in cfg.successors[b] {
        if succ >= 0 && succ < n {
          for s in 0..<scount {
            if s_live_in[succ][s] {
              out_s[s] = true
            }
          }
        }
      }
      let in_s = block_s_uses[b].copy()
      for s in 0..<scount {
        if out_s[s] && !block_s_defs[b][s] {
          in_s[s] = true
        }
        if s_live_out[b][s] != out_s[s] {
          s_live_out[b][s] = out_s[s]
          changed = true
        }
        if s_live_in[b][s] != in_s[s] {
          s_live_in[b][s] = in_s[s]
          changed = true
        }
      }
    }
  }
  // 每条指令前后的值活跃集合。
  let live_before : Array[Array[Array[Bool]]] = []
  let live_after : Array[Array[Array[Bool]]] = []
  for b in 0..<n {
    let instrs = func.blocks[b].instrs
    let before_list : Array[Array[Bool]] = []
    let after_list : Array[Array[Bool]] = []
    for _ in 0..<instrs.length() {
      before_list.push(Array::make(vcount, false))
      after_list.push(Array::make(vcount, false))
    }
    let live = v_live_out[b].copy()
    let mut i = instrs.length()
    while i > 0 {
      i = i - 1
      after_list[i] = live.copy()
      let instr = instrs[i]
      let result = instr.result_id()
      if result.is_valid() && result.to_int() < vcount {
        live[result.to_int()] = false
      }
      for v in instr.uses() {
        if v.is_valid() && v.to_int() < vcount {
          live[v.to_int()] = true
        }
      }
      before_list[i] = live.copy()
    }
    live_before.push(before_list)
    live_after.push(after_list)
  }
  {
    value_live_in: v_live_in,
    value_live_out: v_live_out,
    live_before,
    live_after,
    slot_live_in: s_live_in,
    slot_live_out: s_live_out,
  }
}

/// 函数级槽位、根协议、清理与调用事实。
pub(all) struct FunctionFacts {
  slot_addressed : Array[Bool]
  slot_reads : Array[Int]
  slot_writes : Array[Int]
  slot_replaced : Array[Bool]
  slot_root : Array[Bool]
  /// 槽位全部写入均使用同一值编号时为该值，否则为 -1。
  slot_written_same : Array[Int]
  has_cleanups : Bool
  has_root_ops : Bool
  has_refcount_ops : Bool
  has_safepoint : Bool
  has_raise : Bool
  has_return_error : Bool
  has_tail_call : Bool
  has_addr_of_slot : Bool
  has_calls : Bool
  has_call_fallible : Bool
  has_branch_error : Bool
  has_indirect_call : Bool
}

/// 汇总函数内槽位、根、清理与调用相关事实。
pub fn compute_function_facts(func : Function) -> FunctionFacts {
  let scount = func.slots.length()
  let addressed : Array[Bool] = Array::make(scount, false)
  let reads : Array[Int] = Array::make(scount, 0)
  let writes : Array[Int] = Array::make(scount, 0)
  let replaced : Array[Bool] = Array::make(scount, false)
  let root : Array[Bool] = Array::make(scount, false)
  for s in 0..<scount {
    root[s] = func.slots[s].root
  }
  let first_value : Array[Int] = Array::make(scount, -2)
  let same_value : Array[Int] = Array::make(scount, -1)
  let mut has_cleanups = func.cleanups.length() > 0
  let mut has_root_ops = false
  let mut has_refcount_ops = false
  let mut has_safepoint = func.safepoints.length() > 0
  let mut has_raise = false
  let mut has_return_error = false
  let mut has_tail_call = false
  let mut has_addr_of_slot = false
  let mut has_calls = false
  let mut has_call_fallible = false
  let mut has_branch_error = false
  let mut has_indirect_call = false
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        SlotRead(slot~, ..) =>
          if slot.is_valid() && slot.to_int() < scount {
            let raw_slot = slot.to_int()
            reads[raw_slot] = reads[raw_slot] + 1
          }
        SlotAddr(slot~, ..) | AddrOf(slot~, ..) => {
          has_addr_of_slot = true
          if slot.is_valid() && slot.to_int() < scount {
            addressed[slot.to_int()] = true
          }
        }
        SlotWrite(slot~, value~, ..) =>
          if slot.is_valid() && slot.to_int() < scount {
            let raw_slot = slot.to_int()
            let raw_value = value.to_int()
            writes[raw_slot] = writes[raw_slot] + 1
            if first_value[raw_slot] == -2 {
              first_value[raw_slot] = raw_value
              same_value[raw_slot] = raw_value
            } else if same_value[raw_slot] != raw_value {
              same_value[raw_slot] = -1
            }
          }
        RefReplace(slot~, ..) =>
          if slot.is_valid() && slot.to_int() < scount {
            let raw_slot = slot.to_int()
            replaced[raw_slot] = true
            writes[raw_slot] = writes[raw_slot] + 1
            same_value[raw_slot] = -1
          }
        Safepoint(..) => has_safepoint = true
        RootPush(..) | RootPop(..) => has_root_ops = true
        RefInc(..) | RefDec(..) => has_refcount_ops = true
        CleanupPush(..) | CleanupPop | CleanupExitTo(..) => {
          has_cleanups = true
        }
        Raise(..) => has_raise = true
        ReturnError(..) => has_return_error = true
        TailCall(..) => {
          has_tail_call = true
          has_calls = true
        }
        Call(..) | CallExternal(..) | Syscall(..) | PlatformPrim(..) =>
          has_calls = true
        CallFallible(..) => {
          has_call_fallible = true
          has_calls = true
        }
        CallIndirect(..) => {
          has_indirect_call = true
          has_calls = true
        }
        BranchError(..) => has_branch_error = true
        _ => ()
      }
    }
  }
  for s in 0..<scount {
    if first_value[s] == -2 || addressed[s] || replaced[s] {
      same_value[s] = -1
    }
  }
  {
    slot_addressed: addressed,
    slot_reads: reads,
    slot_writes: writes,
    slot_replaced: replaced,
    slot_root: root,
    slot_written_same: same_value,
    has_cleanups,
    has_root_ops,
    has_refcount_ops,
    has_safepoint,
    has_raise,
    has_return_error,
    has_tail_call,
    has_addr_of_slot,
    has_calls,
    has_call_fallible,
    has_branch_error,
    has_indirect_call,
  }
}

/// 清理栈与临时根栈在每个块入口及每条指令前的深度信息。
pub(all) struct FlowDepthInfo {
  cleanup_before : Array[Array[Int]]
  root_before : Array[Array[Int]]
  valid : Bool
}

/// 按控制流传播清理栈与临时根栈深度。
///
/// 清理栈采用与校验器相同的合并一致性规则；临时根栈也要求合并点深度一致。
/// 不可达块不参与传播，其深度保持为零。
pub fn compute_flow_depths(func : Function) -> FlowDepthInfo {
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  let cleanup_before : Array[Array[Int]] = []
  let root_before : Array[Array[Int]] = []
  for b in 0..<n {
    let len = func.blocks[b].instrs.length()
    cleanup_before.push(Array::make(len, 0))
    root_before.push(Array::make(len, 0))
  }
  let stacks : Array[Array[Int]] = []
  for _ in 0..<n {
    stacks.push([])
  }
  let roots : Array[Int] = Array::make(n, 0)
  let ready : Array[Bool] = Array::make(n, false)
  if n > 0 {
    ready[0] = true
  }
  let mut valid = true
  let mut changed = true
  let mut rounds = 0
  let max_rounds = n * 4 + 8
  while changed && valid {
    changed = false
    rounds = rounds + 1
    if rounds > max_rounds {
      valid = false
      break
    }
    for b in 0..<n {
      if !ready[b] {
        continue
      }
      let stack = stacks[b].copy()
      let mut root_depth = roots[b]
      let instrs = func.blocks[b].instrs
      for instr in instrs {
        match instr.kind {
          CleanupPush(action~) => stack.push(action.to_int())
          CleanupPop => if stack.length() > 0 {
            ignore(stack.pop())
          } else {
            valid = false
          }
          CleanupExitTo(depth~) => if depth >= 0 && depth <= stack.length() {
            while stack.length() > depth {
              ignore(stack.pop())
            }
          } else {
            valid = false
          }
          RootPush(..) => root_depth = root_depth + 1
          RootPop(..) => if root_depth > 0 {
            root_depth = root_depth - 1
          } else {
            valid = false
          }
          _ => ()
        }
      }
      if !valid {
        break
      }
      if instrs.length() > 0 {
        for target in instrs[instrs.length() - 1].successors() {
          let tb = target.to_int()
          if tb >= 0 && tb < n {
            if !ready[tb] {
              ready[tb] = true
              stacks[tb] = stack.copy()
              roots[tb] = root_depth
              changed = true
            } else if stacks[tb] != stack || roots[tb] != root_depth {
              valid = false
              break
            }
          }
        }
      }
      if !valid {
        break
      }
    }
  }
  if valid {
    for b in 0..<n {
      if !ready[b] {
        continue
      }
      let stack = stacks[b].copy()
      let mut root_depth = roots[b]
      let instrs = func.blocks[b].instrs
      for i in 0..<instrs.length() {
        cleanup_before[b][i] = stack.length()
        root_before[b][i] = root_depth
        match instrs[i].kind {
          CleanupPush(action~) => stack.push(action.to_int())
          CleanupPop => if stack.length() > 0 {
            ignore(stack.pop())
          } else {
            valid = false
          }
          CleanupExitTo(depth~) => if depth >= 0 && depth <= stack.length() {
            while stack.length() > depth {
              ignore(stack.pop())
            }
          } else {
            valid = false
          }
          RootPush(..) => root_depth = root_depth + 1
          RootPop(..) => if root_depth > 0 {
            root_depth = root_depth - 1
          } else {
            valid = false
          }
          _ => ()
        }
      }
    }
  }
  { cleanup_before, root_before, valid }
}

/// 调用图分析结果。
pub(all) struct CallGraph {
  callees : Array[Array[Int]]
  callers : Array[Array[Int]]
  recursive : Array[Bool]
  may_call_indirect : Array[Bool]
}

fn add_unique_int(list : Array[Int], value : Int) -> Unit {
  for existing in list {
    if existing == value {
      return
    }
  }
  list.push(value)
}

/// 根据模块函数表构造直接调用图并标记递归函数。
pub fn compute_call_graph(module : Module) -> CallGraph {
  let n = module.functions.length()
  let callees : Array[Array[Int]] = []
  let callers : Array[Array[Int]] = []
  let may_call_indirect : Array[Bool] = Array::make(n, false)
  for _ in 0..<n {
    callees.push([])
    callers.push([])
  }
  for fi in 0..<n {
    for block in module.functions[fi].blocks {
      for instr in block.instrs {
        match instr.kind {
          Call(func~, ..) | TailCall(func~, ..) | CallFallible(func~, ..) =>
            if func.is_valid() && func.to_int() < n {
              add_unique_int(callees[fi], func.to_int())
            }
          PlatformPrim(target~, ..) =>
            if target.is_valid() && target.to_int() < n {
              add_unique_int(callees[fi], target.to_int())
            }
          CallIndirect(..) => may_call_indirect[fi] = true
          _ => ()
        }
      }
    }
  }
  for from in 0..<n {
    for target in callees[from] {
      add_unique_int(callers[target], from)
    }
  }
  let recursive : Array[Bool] = Array::make(n, false)
  for start in 0..<n {
    let visited : Array[Bool] = Array::make(n, false)
    let stack : Array[Int] = []
    for target in callees[start] {
      if !visited[target] {
        visited[target] = true
        stack.push(target)
      }
    }
    let mut found = false
    while stack.length() > 0 && !found {
      let current = match stack.pop() {
        Some(v) => v
        None => break
      }
      if current == start {
        found = true
        break
      }
      for next in callees[current] {
        if !visited[next] {
          visited[next] = true
          stack.push(next)
        }
      }
    }
    if found {
      recursive[start] = true
    }
  }
  { callees, callers, recursive, may_call_indirect }
}

/// 判断指令是否可以在结果未被使用时安全删除。
///
/// 只删除不访问内存、不分配、不调用、不触发陷阱、不影响引用计数与根协议的纯计算。
pub fn is_dead_removable(instr : Instr) -> Bool {
  match instr.kind {
    ConstInt(..) | ConstFloat(..) | ConstBool(..) | ConstChar(..)
    | ConstText(..) | ConstBytes(..) | ConstTable(..) | FuncAddr(..)
    | GlobalAddr(..) | IntNeg(..) | IntCmp(..) | BoolNot(..) | BoolBin(..)
    | FloatBin(..) | FloatNeg(..) | FloatCmp(..) | VectorMake(..)
    | VectorSplat(..) | VectorHalfExtract(..) | VectorBinary(..)
    | VectorUnary(..) | VectorShift(..) | VectorCompare(..)
    | VectorReduce(..) | VectorExtractLane(..) | VectorReplaceLane(..)
    | RefIsNull(..)
    | RefNonNull(..) | PtrOffset(..) | TupleLen(..) => true
    IntBin(op~, ..) => match op {
      IntDiv | IntRem => false
      _ => true
    }
    Convert(op~, ..) => match op {
      IntTrunc | IntExtend | IntZext | IntCast | PtrToInt | IntToPtr
      | RefToPtr | PtrToRef | IntToFloat | FloatCast | Bitcast => true
      FloatToInt => false
    }
    _ => false
  }
}
