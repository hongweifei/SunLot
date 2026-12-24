/// 有界循环完全展开。
///
/// 仅处理规范计数循环：循环头只含整数比较与条件跳转，循环头带块参数，
/// 唯一外部前驱通过带实参跳转进入循环头，唯一回边在锁存块更新归纳变量，
/// 归纳变量为有符号整数且初值、界与步长为常量，循环体内无清理动作边界。
/// 通过无符号差值精确计算并验证不溢出的迭代次数；零次迭代直接跳到出口，
/// 非零迭代按预算克隆循环体并串联，保留块参数、源位置、安全点与根/引用操作。
/// 不可约循环、多回边/多出口、动态界、步长或宽度溢出不确定、循环外使用循环值、
/// 含清理边界或超出预算的形状均保守跳过。

const UNROLL_MAX_TRIP : Int = 8
const UNROLL_CODE_BUDGET : Int = 96
const UNROLL_MAX_TRANSFORMS : Int = 8
const UNROLL_FUNCTION_BUDGET : Int = 1024
const UNROLL_I64_MAX : Int64 = 0x7FFFFFFFFFFFFFFFL
const UNROLL_I64_MIN : Int64 = -0x7FFFFFFFFFFFFFFFL - 1L

fn unroll_width_limits(width : @ir.IntWidth) -> (Int64, Int64) {
  match width {
    @ir.I8 => (-128L, 127L)
    @ir.I16 => (-32768L, 32767L)
    @ir.I32 => (-2147483648L, 2147483647L)
    @ir.I64 => (UNROLL_I64_MIN, UNROLL_I64_MAX)
  }
}

fn unroll_width_ok(value : Int64, width : @ir.IntWidth) -> Bool {
  let (low, high) = unroll_width_limits(width)
  value >= low && value <= high
}

fn unroll_invert_pred(pred : @ir.Pred) -> @ir.Pred? {
  match pred {
    @ir.PLess => Some(@ir.PGreater)
    @ir.PLessEqual => Some(@ir.PGreaterEqual)
    @ir.PGreater => Some(@ir.PLess)
    @ir.PGreaterEqual => Some(@ir.PLessEqual)
    _ => None
  }
}

fn unroll_collect_const_i64(func : Function) -> Array[Option[Int64]] {
  let out : Array[Option[Int64]] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        ConstInt(result~, value~) =>
          if result.is_valid() && result.to_int() < out.length() {
            out[result.to_int()] = Some(value)
          }
        _ => ()
      }
    }
  }
  out
}

fn unroll_const_value(
  consts : Array[Option[Int64]],
  value : ValueId,
) -> Int64? {
  if !value.is_valid() || value.to_int() >= consts.length() {
    return None
  }
  consts[value.to_int()]
}

fn unroll_trip_count(
  width : @ir.IntWidth,
  initial : Int64,
  bound : Int64,
  step : Int64,
  pred : @ir.Pred,
) -> Int? {
  if step == 0L || !unroll_width_ok(initial, width) ||
    !unroll_width_ok(bound, width) || !unroll_width_ok(step, width) {
    return None
  }
  let max_u = 0xFFFFFFFFFFFFFFFFUL
  if step > 0L {
    match pred {
      @ir.PLess | @ir.PLessEqual => ()
      _ => return None
    }
    let zero_iterations = if pred == @ir.PLess {
      initial >= bound
    } else {
      initial > bound
    }
    if zero_iterations {
      return Some(0)
    }
    let diff_u = bound.reinterpret_as_uint64() -
      initial.reinterpret_as_uint64()
    let step_u = step.reinterpret_as_uint64()
    let q = diff_u / step_u
    let rem = diff_u % step_u
    let n_u = if pred == @ir.PLess {
      q + (if rem != 0UL { 1UL } else { 0UL })
    } else {
      q + 1UL
    }
    if n_u > 8UL {
      return None
    }
    if n_u != 0UL && step_u > max_u / n_u {
      return None
    }
    let delta_u = step_u * n_u
    if delta_u > UNROLL_I64_MAX.reinterpret_as_uint64() {
      return None
    }
    let delta = delta_u.reinterpret_as_int64()
    if initial > UNROLL_I64_MAX - delta {
      return None
    }
    let next = initial + delta
    if !unroll_width_ok(next, width) {
      return None
    }
    Some(n_u.to_int())
  } else {
    match pred {
      @ir.PGreater | @ir.PGreaterEqual => ()
      _ => return None
    }
    if step == UNROLL_I64_MIN {
      return None
    }
    let magnitude = -step
    let zero_iterations = if pred == @ir.PGreater {
      initial <= bound
    } else {
      initial < bound
    }
    if zero_iterations {
      return Some(0)
    }
    let diff_u = initial.reinterpret_as_uint64() -
      bound.reinterpret_as_uint64()
    let mag_u = magnitude.reinterpret_as_uint64()
    let q = diff_u / mag_u
    let rem = diff_u % mag_u
    let n_u = if pred == @ir.PGreater {
      q + (if rem != 0UL { 1UL } else { 0UL })
    } else {
      q + 1UL
    }
    if n_u > 8UL {
      return None
    }
    if n_u != 0UL && mag_u > max_u / n_u {
      return None
    }
    let delta_u = mag_u * n_u
    if delta_u > UNROLL_I64_MAX.reinterpret_as_uint64() {
      return None
    }
    let delta = delta_u.reinterpret_as_int64()
    if initial < UNROLL_I64_MIN + delta {
      return None
    }
    let next = initial - delta
    if !unroll_width_ok(next, width) {
      return None
    }
    Some(n_u.to_int())
  }
}

fn unroll_outside_pred(
  func : Function,
  cfg : CfgInfo,
  loop_set : Array[Bool],
  header : Int,
) -> Int {
  let outside : Array[Int] = []
  for pred in cfg.predecessors[header] {
    if pred >= 0 && pred < loop_set.length() && !loop_set[pred] {
      outside.push(pred)
    }
  }
  if outside.length() != 1 {
    return -1
  }
  let pred = outside[0]
  if pred < 0 || pred >= func.blocks.length() ||
    !cfg.reachable[pred] {
    return -1
  }
  let instrs = func.blocks[pred].instrs
  if instrs.length() == 0 {
    return -1
  }
  match instrs[instrs.length() - 1].kind {
    Jump(target~) if target.block.to_int() == header => pred
    _ => -1
  }
}

fn unroll_preheader_args(func : Function, pred : Int) -> Array[ValueId] {
  let instrs = func.blocks[pred].instrs
  let term = instrs[instrs.length() - 1]
  match term.kind {
    Jump(target~) => target.args
    _ => []
  }
}

fn unroll_count_function_instrs(func : Function) -> Int {
  let mut count = 0
  for block in func.blocks {
    count = count + block.instrs.length()
  }
  count
}

fn unroll_loop_values_unused_outside(
  func : Function,
  defs : DefUseInfo,
  loop_set : Array[Bool],
) -> Bool {
  let defined : Array[Int] = []
  for b in 0..<func.blocks.length() {
    if !loop_set[b] {
      continue
    }
    for param in func.blocks[b].params {
      defined.push(param.to_int())
    }
    for instr in func.blocks[b].instrs {
      let result = instr.result_id()
      if result.is_valid() {
        defined.push(result.to_int())
      }
    }
  }
  for raw in defined {
    if raw < 0 || raw >= defs.uses.length() {
      continue
    }
    for site in defs.uses[raw] {
      if site.block < 0 || site.block >= loop_set.length() ||
        !loop_set[site.block] {
        return false
      }
    }
  }
  true
}

fn unroll_loop_has_cleanup(
  func : Function,
  loop_set : Array[Bool],
) -> Bool {
  for b in 0..<func.blocks.length() {
    if !loop_set[b] {
      continue
    }
    for instr in func.blocks[b].instrs {
      match instr.kind {
        CleanupPush(..) | CleanupPop | CleanupExitTo(..) => return true
        _ => ()
      }
    }
  }
  false
}

fn try_unroll_loop(
  func : Function,
  loop_info : NaturalLoop,
  cfg : CfgInfo,
  defs : DefUseInfo,
  consts : Array[Option[Int64]],
) -> Bool {
  if loop_info.irreducible || loop_info.back_edges.length() != 1 ||
    loop_info.exits.length() != 1 {
    return false
  }
  let header = loop_info.header
  if header <= 0 || header >= func.blocks.length() ||
    !cfg.reachable[header] {
    return false
  }
  let loop_set : Array[Bool] = Array::make(func.blocks.length(), false)
  for b in loop_info.blocks {
    if b >= 0 && b < loop_set.length() {
      if !cfg.reachable[b] {
        return false
      }
      loop_set[b] = true
    }
  }
  let latch = loop_info.back_edges[0].from
  if latch <= 0 || latch >= func.blocks.length() || !loop_set[latch] ||
    latch == header {
    return false
  }
  let exit = loop_info.exits[0]
  if exit < 0 || exit >= func.blocks.length() || loop_set[exit] {
    return false
  }
  let preheader = unroll_outside_pred(func, cfg, loop_set, header)
  if preheader < 0 {
    return false
  }
  let header_block = func.blocks[header]
  if header_block.params.length() == 0 || header_block.instrs.length() != 2 {
    return false
  }
  let (pred_raw, cond_result, lhs, rhs) = match header_block.instrs[0].kind {
    IntCmp(pred~, result~, lhs~, rhs~) => (pred, result, lhs, rhs)
    _ => return false
  }
  let (cond_value, then_target, else_target) = match header_block.instrs[1].kind {
    CondJump(cond~, then_target~, else_target~) =>
      (cond, then_target, else_target)
    _ => return false
  }
  if cond_value != cond_result || !cond_result.is_valid() ||
    cond_result.to_int() >= defs.use_count.length() ||
    defs.use_count[cond_result.to_int()] != 1 {
    return false
  }
  if then_target.args.length() != 0 || else_target.args.length() != 0 {
    return false
  }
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
    outside.block.to_int() != exit {
    return false
  }
  let body_entry = inside.block.to_int()
  if body_entry == header || !loop_set[body_entry] ||
    func.blocks[body_entry].params.length() != 0 ||
    func.blocks[exit].params.length() != 0 {
    return false
  }
  if unroll_loop_has_cleanup(func, loop_set) ||
    !unroll_loop_values_unused_outside(func, defs, loop_set) {
    return false
  }
  // 除循环头外，所有循环块的终止边必须留在循环内；回边只能来自唯一锁存块。
  for b in 0..<func.blocks.length() {
    if !loop_set[b] || b == header {
      continue
    }
    let instrs = func.blocks[b].instrs
    if instrs.length() == 0 {
      return false
    }
    let term = instrs[instrs.length() - 1]
    for target in term.successors() {
      let raw = target.to_int()
      if raw < 0 || raw >= loop_set.length() || !loop_set[raw] {
        return false
      }
      if raw == header && b != latch {
        return false
      }
    }
  }
  let latch_instrs = func.blocks[latch].instrs
  if latch_instrs.length() == 0 {
    return false
  }
  let back_args = match latch_instrs[latch_instrs.length() - 1].kind {
    Jump(target~) if target.block.to_int() == header => target.args
    _ => return false
  }
  if back_args.length() != header_block.params.length() {
    return false
  }
  let pre_args = unroll_preheader_args(func, preheader)
  if pre_args.length() != header_block.params.length() {
    return false
  }
  // 归纳变量：条件一侧为循环头参数，另一侧为常量界。
  let mut iv_index = -1
  let mut bound_value = 0L
  let mut normalized_pred = pred_raw
  let mut lhs_is_iv = false
  for p in 0..<header_block.params.length() {
    let param = header_block.params[p]
    if lhs == param {
      match unroll_const_value(consts, rhs) {
        Some(value) => {
          iv_index = p
          bound_value = value
          normalized_pred = pred_raw
          lhs_is_iv = true
        }
        None => ()
      }
    } else if rhs == param && iv_index < 0 {
      match unroll_const_value(consts, lhs) {
        Some(value) => match unroll_invert_pred(pred_raw) {
          Some(inv) => {
            iv_index = p
            bound_value = value
            normalized_pred = inv
            lhs_is_iv = false
          }
          None => ()
        }
        None => ()
      }
    }
  }
  if iv_index < 0 {
    return false
  }
  let iv_param = header_block.params[iv_index]
  let width = match func.value_ty_at(iv_param) {
    @ir.TInt(w, @ir.Signed) => w
    _ => return false
  }
  let initial_value = match unroll_const_value(consts, pre_args[iv_index]) {
    Some(value) => value
    None => return false
  }
  // 锁存块归纳更新必须是 iv ± 常量。
  let step_arg = back_args[iv_index]
  if !step_arg.is_valid() || step_arg.to_int() >= defs.def_block.length() {
    return false
  }
  let step_raw = step_arg.to_int()
  let step_block = defs.def_block[step_raw]
  let step_index = defs.def_index[step_raw]
  if step_block < 0 || step_block >= loop_set.length() || !loop_set[step_block] ||
    step_index < 0 ||
    step_index >= func.blocks[step_block].instrs.length() {
    return false
  }
  let step_instr = func.blocks[step_block].instrs[step_index]
  let step_const : Int64? = match step_instr.kind {
    IntBin(op~, result~, lhs=step_lhs, rhs=step_rhs) => {
      if result != step_arg {
        None
      } else if op == @ir.IntAdd {
        if step_lhs == iv_param {
          unroll_const_value(consts, step_rhs)
        } else if step_rhs == iv_param {
          unroll_const_value(consts, step_lhs)
        } else {
          None
        }
      } else if op == @ir.IntSub && step_lhs == iv_param {
        match unroll_const_value(consts, step_rhs) {
          Some(value) => if value == UNROLL_I64_MIN {
            None
          } else {
            Some(-value)
          }
          None => None
        }
      } else {
        None
      }
    }
    _ => None
  }
  let step_value = match step_const {
    Some(value) => value
    None => return false
  }
  if step_value == 0L || !unroll_width_ok(step_value, width) {
    return false
  }
  let _ = lhs_is_iv
  let trip = match unroll_trip_count(
    width, initial_value, bound_value, step_value, normalized_pred,
  ) {
    Some(value) => value
    None => return false
  }
  if trip > UNROLL_MAX_TRIP {
    return false
  }
  let clone_blocks : Array[Int] = []
  let mut clone_instr_count = 0
  for b in loop_info.blocks {
    if b != header {
      clone_blocks.push(b)
      clone_instr_count = clone_instr_count + func.blocks[b].instrs.length()
    }
  }
  if clone_blocks.length() == 0 {
    return false
  }
  if trip > 0 {
    if trip * clone_instr_count > UNROLL_CODE_BUDGET ||
      unroll_count_function_instrs(func) + trip * clone_instr_count >
        UNROLL_FUNCTION_BUDGET {
      return false
    }
  }
  let clone = clone_function_for_promotion(func)
  let pre_instrs = clone.blocks[preheader].instrs
  let pre_term_index = pre_instrs.length() - 1
  let pre_term = pre_instrs[pre_term_index]
  if trip == 0 {
    clone.blocks[preheader].instrs[pre_term_index] = {
      ..pre_term,
      kind: InstrKind::Jump(target={ block: BlockId::from_int(exit), args: [] }),
    }
    ignore(remove_unreachable_blocks(clone))
    copy_promoted_state(func, clone)
    return true
  }
  let original_block_count = func.blocks.length()
  let original_value_count = func.values.length()
  let new_ids : Array[Array[Int]] = []
  let mut next_block = original_block_count
  for _ in 0..<trip {
    let row : Array[Int] = Array::make(original_block_count, -1)
    for b in clone_blocks {
      row[b] = next_block
      next_block = next_block + 1
    }
    new_ids.push(row)
  }
  let new_blocks : Array[Block] = []
  let mut inputs = pre_args.copy()
  let slot_identity : Array[Int] = identity_map(clone.slots.length())
  let cleanup_identity : Array[Int] = identity_map(clone.cleanups.length())
  let mut valid = true
  for iter in 0..<trip {
    let next_target = if iter + 1 < trip {
      new_ids[iter + 1][body_entry]
    } else {
      exit
    }
    let value_map : Array[Int] = Array::make(original_value_count, -1)
    for p in 0..<header_block.params.length() {
      value_map[header_block.params[p].to_int()] = inputs[p].to_int()
    }
    // 先为克隆块参数与结果分配新值编号，再改写指令。
    for b in clone_blocks {
      for param in func.blocks[b].params {
        let fresh = ValueId::from_int(clone.values.length())
        clone.values.push(func.value_ty_at(param))
        value_map[param.to_int()] = fresh.to_int()
      }
    }
    for b in clone_blocks {
      for instr in func.blocks[b].instrs {
        let result = instr.result_id()
        if result.is_valid() {
          let fresh = ValueId::from_int(clone.values.length())
          clone.values.push(func.value_ty_at(result))
          value_map[result.to_int()] = fresh.to_int()
        }
      }
    }
    let block_map : Array[Int] = Array::make(original_block_count, -1)
    for b in clone_blocks {
      block_map[b] = new_ids[iter][b]
    }
    block_map[header] = next_target
    let mut next_inputs : Array[ValueId] = []
    for b in clone_blocks {
      let orig_block = func.blocks[b]
      let mapped_params : Array[ValueId] = []
      for param in orig_block.params {
        mapped_params.push(map_value(value_map, param))
      }
      let mapped_instrs : Array[Instr] = []
      let orig_instrs = orig_block.instrs
      for i in 0..<orig_instrs.length() {
        let instr = orig_instrs[i]
        let mapped = map_instr(
          instr, value_map, value_map, block_map, slot_identity,
          cleanup_identity,
        )
        if b == latch && i == orig_instrs.length() - 1 {
          match instr.kind {
            Jump(target~) if target.block.to_int() == header => {
              next_inputs = map_value_array(value_map, target.args)
              mapped_instrs.push({
                ..mapped,
                kind: InstrKind::Jump(target={
                  block: BlockId::from_int(next_target),
                  args: [],
                }),
              })
            }
            _ => mapped_instrs.push(mapped)
          }
        } else {
          mapped_instrs.push(mapped)
        }
      }
      let new_id = new_ids[iter][b]
      new_blocks.push({
        id: BlockId::from_int(new_id),
        label: orig_block.label + "_展开" + (iter + 1).to_string() + "_" +
          new_id.to_string(),
        params: mapped_params,
        instrs: mapped_instrs,
      })
    }
    if iter + 1 < trip {
      if next_inputs.length() != header_block.params.length() {
        valid = false
        break
      }
      inputs = next_inputs
    }
  }
  if !valid {
    return false
  }
  // 克隆安全点条目。
  let added_safepoints : Array[Safepoint] = []
  for sp in func.safepoints {
    let b = sp.block.to_int()
    if b < 0 || b >= loop_set.length() || !loop_set[b] || b == header {
      continue
    }
    for iter in 0..<trip {
      let new_b = new_ids[iter][b]
      if new_b >= 0 {
        added_safepoints.push({
          block: BlockId::from_int(new_b),
          instr_index: sp.instr_index,
          kind: sp.kind,
          live_slots: sp.live_slots.copy(),
        })
      }
    }
  }
  for block in new_blocks {
    clone.blocks.push(block)
  }
  for sp in added_safepoints {
    clone.safepoints.push(sp)
  }
  clone.blocks[preheader].instrs[pre_term_index] = {
    ..pre_term,
    kind: InstrKind::Jump(target={
      block: BlockId::from_int(new_ids[0][body_entry]),
      args: [],
    }),
  }
  ignore(remove_unreachable_blocks(clone))
  copy_promoted_state(func, clone)
  true
}

fn unroll_loops_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<UNROLL_MAX_TRANSFORMS {
    let info = compute_loop_info(func)
    if info.irreducible || info.loops.length() == 0 {
      break
    }
    let cfg = compute_cfg(func)
    let defs = compute_def_use(func)
    let consts = unroll_collect_const_i64(func)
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
    let mut round_changed = false
    for idx in order {
      if try_unroll_loop(func, info.loops[idx], cfg, defs, consts) {
        changed = true
        round_changed = true
        break
      }
    }
    if !round_changed {
      break
    }
  }
  changed
}

/// 对模块内函数执行有界循环完全展开；返回是否发生变化。
pub fn unroll_loops_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if func.is_runtime {
      continue
    }
    if unroll_loops_function(func) {
      changed = true
    }
  }
  changed
}
