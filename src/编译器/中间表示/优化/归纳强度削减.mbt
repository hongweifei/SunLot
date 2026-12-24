/// 归纳变量强度削减。
///
/// 对规范自然循环中由循环头块参数作为归纳变量、锁存块以 `iv ± 不变量`
/// 更新、循环体内以 `iv * 不变量` 进行纯整数乘法的模式，引入派生归纳变量
/// `iv * factor`：前导块计算初值与每轮增量，锁存块以同样的加减运算更新派生变量，
/// 循环内乘法替换为派生块参数。整数运算按固定位宽模运算语义进行，派生初值与
/// 增量使用相同宽度与符号性的中间表示运算，因此与原始每轮乘法逐位一致。
/// 非整数类型、因子/步长非循环不变、锁存更新非直接形式、多回边或不可约循环
/// 均保守跳过。

priv struct SrPlan {
  iv_index : Int
  iv_param : ValueId
  factor_value : ValueId
  factor_const : Int64?
  step_value : ValueId
  step_const : Int64?
  step_is_sub : Bool
  step_instr : Instr
  first_mul_instr : Instr
}

fn sr_param_index(block : Block, value : ValueId) -> Int {
  for i, param in block.params {
    if param == value {
      return i
    }
  }
  -1
}

fn sr_operand_invariant(
  func : Function,
  value : ValueId,
  loop_set : Array[Bool],
  defs : DefUseInfo,
  consts : Array[Option[Int64]],
  dom : DominatorInfo,
  preheader : Int,
) -> Bool {
  if !value.is_valid() {
    return false
  }
  let raw = value.to_int()
  if raw < consts.length() && consts[raw] is Some(_) {
    return true
  }
  if raw >= defs.def_block.length() {
    return false
  }
  let def_block = defs.def_block[raw]
  if def_block < 0 || def_block >= loop_set.length() || loop_set[def_block] {
    return false
  }
  def_block == preheader || dom.dominates(def_block, preheader)
}

fn sr_step_operand(
  func : Function,
  loop_set : Array[Bool],
  defs : DefUseInfo,
  iv_param : ValueId,
  step_arg : ValueId,
) -> (Bool, ValueId, Bool, Instr) {
  if !step_arg.is_valid() || step_arg.to_int() >= defs.def_block.length() {
    return (false, ValueId::from_int(-1), false, @ir.instr_unreachable())
  }
  let raw = step_arg.to_int()
  let block = defs.def_block[raw]
  let index = defs.def_index[raw]
  if block < 0 || block >= loop_set.length() || !loop_set[block] ||
    index < 0 || index >= func.blocks[block].instrs.length() {
    return (false, ValueId::from_int(-1), false, @ir.instr_unreachable())
  }
  let instr = func.blocks[block].instrs[index]
  match instr.kind {
    IntBin(op~, result~, lhs~, rhs~) => if result == step_arg {
      if op == @ir.IntAdd {
        if lhs == iv_param {
          (true, rhs, false, instr)
        } else if rhs == iv_param {
          (true, lhs, false, instr)
        } else {
          (false, ValueId::from_int(-1), false, instr)
        }
      } else if op == @ir.IntSub && lhs == iv_param {
        (true, rhs, true, instr)
      } else {
        (false, ValueId::from_int(-1), false, instr)
      }
    } else {
      (false, ValueId::from_int(-1), false, instr)
    }
    _ => (false, ValueId::from_int(-1), false, instr)
  }
}

fn sr_find_plan(
  func : Function,
  loop_info : NaturalLoop,
  cfg : CfgInfo,
  defs : DefUseInfo,
  consts : Array[Option[Int64]],
  dom : DominatorInfo,
) -> SrPlan? {
  if loop_info.irreducible || loop_info.back_edges.length() != 1 ||
    loop_info.header <= 0 || loop_info.header >= func.blocks.length() ||
    !cfg.reachable[loop_info.header] {
    return None
  }
  let header = loop_info.header
  let header_block = func.blocks[header]
  if header_block.params.length() == 0 {
    return None
  }
  let loop_set : Array[Bool] = Array::make(func.blocks.length(), false)
  for b in loop_info.blocks {
    if b >= 0 && b < loop_set.length() {
      if !cfg.reachable[b] {
        return None
      }
      loop_set[b] = true
    }
  }
  let latch = loop_info.back_edges[0].from
  if latch <= 0 || latch >= func.blocks.length() || !loop_set[latch] ||
    latch == header {
    return None
  }
  let preheader = loop_outside_preheader(func, cfg, loop_set, header)
  if preheader < 0 {
    return None
  }
  let pre_args = loop_preheader_args(func, preheader)
  if pre_args.length() != header_block.params.length() {
    return None
  }
  let latch_instrs = func.blocks[latch].instrs
  if latch_instrs.length() == 0 {
    return None
  }
  let back_args = match latch_instrs[latch_instrs.length() - 1].kind {
    Jump(target~) if target.block.to_int() == header => target.args
    _ => return None
  }
  if back_args.length() != header_block.params.length() {
    return None
  }
  for b in 0..<func.blocks.length() {
    if !loop_set[b] {
      continue
    }
    for instr in func.blocks[b].instrs {
      match instr.kind {
        IntBin(op~, result~, lhs~, rhs~) if op == @ir.IntMul => {
          let iv_value = if sr_param_index(header_block, lhs) >= 0 {
            lhs
          } else if sr_param_index(header_block, rhs) >= 0 {
            rhs
          } else {
            continue
          }
          let iv_index = sr_param_index(header_block, iv_value)
          let factor = if lhs == iv_value { rhs } else { lhs }
          if factor == iv_value || !factor.is_valid() {
            continue
          }
          let iv_ty = func.value_ty_at(iv_value)
          let factor_ty = func.value_ty_at(factor)
          let result_ty = func.value_ty_at(result)
          let integer_ty = match iv_ty {
            @ir.TInt(_, _) => true
            _ => false
          }
          if !integer_ty || !@ir.ty_equal(iv_ty, factor_ty) ||
            !@ir.ty_equal(iv_ty, result_ty) {
            continue
          }
          if !sr_operand_invariant(
            func, factor, loop_set, defs, consts, dom, preheader,
          ) {
            continue
          }
          let step_arg = back_args[iv_index]
          let (step_ok, step_value, step_is_sub, step_instr) = sr_step_operand(
            func, loop_set, defs, iv_value, step_arg,
          )
          if !step_ok || !step_value.is_valid() ||
            !@ir.ty_equal(iv_ty, func.value_ty_at(step_value)) ||
            !sr_operand_invariant(
              func, step_value, loop_set, defs, consts, dom, preheader,
            ) {
            continue
          }
          let factor_const = if factor.to_int() < consts.length() {
            consts[factor.to_int()]
          } else {
            None
          }
          let step_const = if step_value.to_int() < consts.length() {
            consts[step_value.to_int()]
          } else {
            None
          }
          return Some({
            iv_index,
            iv_param: iv_value,
            factor_value: factor,
            factor_const,
            step_value,
            step_const,
            step_is_sub,
            step_instr,
            first_mul_instr: instr,
          })
        }
        _ => ()
      }
    }
  }
  None
}

fn sr_transform(
  func : Function,
  loop_info : NaturalLoop,
  cfg : CfgInfo,
  plan : SrPlan,
) -> Bool {
  let header = loop_info.header
  let header_block = func.blocks[header]
  let loop_set : Array[Bool] = Array::make(func.blocks.length(), false)
  for b in loop_info.blocks {
    if b >= 0 && b < loop_set.length() {
      loop_set[b] = true
    }
  }
  let latch = loop_info.back_edges[0].from
  let preheader = loop_outside_preheader(func, cfg, loop_set, header)
  if preheader < 0 || latch < 0 {
    return false
  }
  let pre_args = loop_preheader_args(func, preheader)
  let iv_ty = func.value_ty_at(plan.iv_param)
  let pos = plan.first_mul_instr.pos
  let clone = clone_function_for_transform(func)
  let make_value = fn(ty : Ty) -> ValueId {
    let id = ValueId::from_int(clone.values.length())
    clone.values.push(ty)
    id
  }
  let derived_param = make_value(iv_ty)
  let pre_inserted : Array[Instr] = []
  let factor_value = match plan.factor_const {
    Some(value) => {
      let id = make_value(iv_ty)
      pre_inserted.push({
        ..@ir.instr_const_int(id, value),
        pos,
      })
      id
    }
    None => plan.factor_value
  }
  let step_value = match plan.step_const {
    Some(value) => {
      let id = make_value(iv_ty)
      pre_inserted.push({
        ..@ir.instr_const_int(id, value),
        pos,
      })
      id
    }
    None => plan.step_value
  }
  let init_iv = pre_args[plan.iv_index]
  let init_derived = make_value(iv_ty)
  pre_inserted.push({
    ..@ir.instr_int_bin(@ir.IntMul, init_derived, init_iv, factor_value),
    pos,
  })
  let step_product = make_value(iv_ty)
  pre_inserted.push({
    ..@ir.instr_int_bin(@ir.IntMul, step_product, step_value, factor_value),
    pos,
  })
  let derived_next = make_value(iv_ty)
  let update_op = if plan.step_is_sub { @ir.IntSub } else { @ir.IntAdd }
  let update_instr = {
    ..@ir.instr_int_bin(update_op, derived_next, derived_param, step_product),
    pos: plan.step_instr.pos,
  }
  // 删除循环内乘法并改写其使用为派生归纳变量。
  let flags : Array[Array[Bool]] = []
  let alias_map : Array[Int] = Array::make(clone.values.length(), -1)
  let mut any_mul = false
  for b in 0..<clone.blocks.length() {
    let instrs = clone.blocks[b].instrs
    let row = Array::make(instrs.length(), false)
    if loop_set[b] {
      for i in 0..<instrs.length() {
        match instrs[i].kind {
          IntBin(op~, result~, lhs~, rhs~) if op == @ir.IntMul => {
            let matches = (lhs == plan.iv_param &&
              rhs == plan.factor_value) ||
              (rhs == plan.iv_param && lhs == plan.factor_value)
            if matches {
              row[i] = true
              alias_map[result.to_int()] = derived_param.to_int()
              any_mul = true
            }
          }
          _ => ()
        }
      }
    }
    flags.push(row)
  }
  if !any_mul {
    return false
  }
  remove_marked_instructions(clone, flags)
  rewrite_value_uses(clone, alias_map)
  // 增加派生块参数并同步前导与锁存实参。
  clone.blocks[header].params.push(derived_param)
  let pre_instrs = clone.blocks[preheader].instrs
  if pre_instrs.length() == 0 {
    return false
  }
  let pre_last = pre_instrs.length() - 1
  let pre_term = pre_instrs[pre_last]
  let pre_args_new : Array[ValueId] = []
  match pre_term.kind {
    Jump(target~) if target.block.to_int() == header => {
      for arg in target.args {
        pre_args_new.push(arg)
      }
      pre_args_new.push(init_derived)
      let updated_term = {
        ..pre_term,
        kind: InstrKind::Jump(target={
          block: target.block,
          args: pre_args_new,
        }),
      }
      let prefix : Array[Instr] = []
      for i in 0..<pre_last {
        prefix.push(pre_instrs[i])
      }
      pre_instrs.clear()
      for instr in prefix {
        pre_instrs.push(instr)
      }
      for instr in pre_inserted {
        pre_instrs.push(instr)
      }
      pre_instrs.push(updated_term)
    }
    _ => return false
  }
  let latch_instrs = clone.blocks[latch].instrs
  if latch_instrs.length() == 0 {
    return false
  }
  let latch_last = latch_instrs.length() - 1
  let latch_term = latch_instrs[latch_last]
  match latch_term.kind {
    Jump(target~) if target.block.to_int() == header => {
      let latch_args : Array[ValueId] = []
      for arg in target.args {
        latch_args.push(arg)
      }
      latch_args.push(derived_next)
      let updated_term = {
        ..latch_term,
        kind: InstrKind::Jump(target={
          block: target.block,
          args: latch_args,
        }),
      }
      let prefix : Array[Instr] = []
      for i in 0..<latch_last {
        prefix.push(latch_instrs[i])
      }
      latch_instrs.clear()
      for instr in prefix {
        latch_instrs.push(instr)
      }
      latch_instrs.push(update_instr)
      latch_instrs.push(updated_term)
    }
    _ => return false
  }
  copy_transformed_state(func, clone)
  true
}

fn strength_reduce_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<8 {
    let info = compute_loop_info(func)
    if info.irreducible || info.loops.length() == 0 {
      break
    }
    let cfg = compute_cfg(func)
    let defs = compute_def_use(func)
    let consts = collect_const_int64_values(func)
    let dom = compute_dominators(func)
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
      match sr_find_plan(func, info.loops[idx], cfg, defs, consts, dom) {
        Some(plan) => {
          if sr_transform(func, info.loops[idx], cfg, plan) {
            changed = true
            round_changed = true
            break
          }
        }
        None => ()
      }
    }
    if !round_changed {
      break
    }
  }
  changed
}

/// 对模块内函数执行归纳变量强度削减；返回是否发生变化。
pub fn strength_reduce_loops_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if func.is_runtime {
      continue
    }
    if strength_reduce_function(func) {
      changed = true
    }
  }
  changed
}
