/// 别名、逃逸与函数效果分析。
///
/// 所有分析均为保守近似：无法证明不逃逸、不读写内存或纯计算时标记为可能发生。
/// 分配值仅在安全接收者位置使用时才判定为非逃逸；写入字段/容器、传入调用、
/// 返回、进入全局或根协议均视为逃逸。过程间效果通过调用图单调不动点传播，
/// 间接调用、外部调用、系统调用与未知目标一律合并为最保守效果。

/// 函数级别名与逃逸事实。
pub(all) struct AliasEscapeInfo {
  /// 槽位是否被取地址（SlotAddr/AddrOf）。
  slot_address_taken : Array[Bool]
  /// 槽位读取出的值是否可能逃逸当前局部使用范围。
  slot_value_escapes : Array[Bool]
  /// 值编号是否为分配结果；仅对分配结果有意义。
  allocation_value : Array[Bool]
  /// 分配结果是否可能逃逸。
  allocation_escapes : Array[Bool]
  /// 分配结果是否只通过精确字段操作使用（结构/元组/固定数组常量下标/
  /// 枚举载荷/引用单元）；存在未知接收者、身份/长度观察或动态下标时为假。
  allocation_field_exact : Array[Bool]
  /// 函数内是否存在未知来源的指针/内存访问，无法精确证明别名关系。
  has_unknown_memory_access : Bool
  /// 函数直接读写内存的事实。
  reads_memory : Bool
  writes_memory : Bool
}

/// 函数效果摘要；所有布尔位按单调并集传播。
pub(all) struct FunctionEffectSummary {
  reads_memory : Bool
  writes_memory : Bool
  allocates : Bool
  may_error : Bool
  root_ops : Bool
  cleanup_ops : Bool
  calls_indirect : Bool
  calls_external : Bool
  pure : Bool
}

/// 模块级过程间效果摘要。
pub(all) struct ModuleEffects {
  summaries : Array[FunctionEffectSummary]
  has_unknown_call_targets : Bool
}

fn bool_or(a : Bool, b : Bool) -> Bool {
  a || b
}

fn effect_summary_equal(a : FunctionEffectSummary, b : FunctionEffectSummary) -> Bool {
  a.reads_memory == b.reads_memory &&
  a.writes_memory == b.writes_memory &&
  a.allocates == b.allocates &&
  a.may_error == b.may_error &&
  a.root_ops == b.root_ops &&
  a.cleanup_ops == b.cleanup_ops &&
  a.calls_indirect == b.calls_indirect &&
  a.calls_external == b.calls_external &&
  a.pure == b.pure
}

fn merge_effect_summary(
  a : FunctionEffectSummary,
  b : FunctionEffectSummary,
) -> FunctionEffectSummary {
  {
    reads_memory: bool_or(a.reads_memory, b.reads_memory),
    writes_memory: bool_or(a.writes_memory, b.writes_memory),
    allocates: bool_or(a.allocates, b.allocates),
    may_error: bool_or(a.may_error, b.may_error),
    root_ops: bool_or(a.root_ops, b.root_ops),
    cleanup_ops: bool_or(a.cleanup_ops, b.cleanup_ops),
    calls_indirect: bool_or(a.calls_indirect, b.calls_indirect),
    calls_external: bool_or(a.calls_external, b.calls_external),
    pure: a.pure && b.pure,
  }
}

fn unknown_effect_summary() -> FunctionEffectSummary {
  {
    reads_memory: true,
    writes_memory: true,
    allocates: true,
    may_error: true,
    root_ops: true,
    cleanup_ops: true,
    calls_indirect: false,
    calls_external: false,
    pure: false,
  }
}

fn finalize_pure(summary : FunctionEffectSummary) -> FunctionEffectSummary {
  let pure = !summary.reads_memory && !summary.writes_memory &&
    !summary.allocates && !summary.may_error && !summary.root_ops &&
    !summary.cleanup_ops && !summary.calls_indirect && !summary.calls_external
  { ..summary, pure }
}

fn is_allocation_instruction(instr : Instr) -> Bool {
  match instr.kind {
    Alloc(..) | StructNew(..) | ArrayNew(..) | FixedArrayNew(..)
    | StringNew(..) | TextConcat(..) | TextSlice(..) | BytesNew(..)
    | TableNew(..) | MapNew(..) | TupleNew(..) | EnumNew(..) | ErrorNew(..)
    | ClosureNew(..) | RefCellNew(..) => true
    _ => false
  }
}

fn local_effect_summary(func : Function) -> FunctionEffectSummary {
  let mut reads_memory = false
  let mut writes_memory = false
  let mut allocates = false
  let mut may_error = false
  let mut root_ops = false
  let mut cleanup_ops = false
  let mut calls_indirect = false
  let mut calls_external = false
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        MemLoad(..) | Deref(..) | StructGet(..) | ArrayGet(..)
        | FixedArrayGet(..) | TupleGet(..) | EnumTag(..) | EnumPayload(..)
        | TextLen(..) | TextCodeUnitAt(..) | BytesLen(..) | BytesByteAt(..)
        | TableGet(..) | TableContains(..) | MapGet(..) | MapLen(..)
        | MapIter(..) | ObjectTypeId(..) | ErrorTypeId(..)
        | ErrorMessage(..) | ErrorPayload(..) | ClosureEntry(..)
        | ClosureEnv(..) | RefCellGet(..) | ArrayLen(..)
        | FixedArrayLen(..) | TupleLen(..) => reads_memory = true
        MemStore(..) | MemCopy(..) | MemZero(..) | SetGlobal(..)
        | StructSet(..) | ArraySet(..) | FixedArraySet(..)
        | EnumPayloadSet(..) | MapSet(..) | RefCellSet(..)
        | RefReplace(..) | RefInc(..) | RefDec(..) | MemBarrier => {
          reads_memory = true
          writes_memory = true
        }
        Alloc(..) | StructNew(..) | ArrayNew(..) | FixedArrayNew(..)
        | StringNew(..) | TextConcat(..) | TextSlice(..) | BytesNew(..)
        | TableNew(..) | MapNew(..) | TupleNew(..) | EnumNew(..)
        | ErrorNew(..) | ClosureNew(..) | RefCellNew(..) => {
          allocates = true
          // 分配会写入新对象并可能触发安全点，按可能写内存处理。
          writes_memory = true
        }
        Raise(..) | ReturnError(..) | Unreachable | CallFallible(..) =>
          may_error = true
        RootPush(..) | RootPop(..) | Safepoint(..) => root_ops = true
        CleanupPush(..) | CleanupPop | CleanupExitTo(..) => cleanup_ops = true
        CallIndirect(..) => calls_indirect = true
        CallExternal(..) | Syscall(..) => calls_external = true
        _ => ()
      }
    }
  }
  finalize_pure({
    reads_memory,
    writes_memory,
    allocates,
    may_error,
    root_ops,
    cleanup_ops,
    calls_indirect,
    calls_external,
    pure: false,
  })
}

/// 计算模块内所有函数的过程间效果摘要（单调不动点）。
pub fn compute_module_effects(module : Module) -> ModuleEffects {
  let n = module.functions.length()
  let summaries : Array[FunctionEffectSummary] = []
  for func in module.functions {
    summaries.push(local_effect_summary(func))
  }
  let mut has_unknown_call_targets = false
  let max_rounds = n * 16 + 16
  let mut round = 0
  let mut changed = true
  while changed && round < max_rounds {
    round = round + 1
    changed = false
    for fi in 0..<n {
      let mut summary = summaries[fi]
      for block in module.functions[fi].blocks {
        for instr in block.instrs {
          match instr.kind {
            Call(func=target, ..) | CallFallible(func=target, ..)
            | TailCall(func=target, ..) => {
              if target.is_valid() && target.to_int() < n {
                summary = merge_effect_summary(summary, summaries[target.to_int()])
              } else {
                summary = merge_effect_summary(summary, unknown_effect_summary())
                has_unknown_call_targets = true
              }
            }
            PlatformPrim(target~, ..) => {
              if target.is_valid() && target.to_int() < n {
                summary = merge_effect_summary(summary, summaries[target.to_int()])
              } else {
                summary = merge_effect_summary(summary, unknown_effect_summary())
                has_unknown_call_targets = true
              }
            }
            CallIndirect(..) => {
              summary = merge_effect_summary(summary, unknown_effect_summary())
              summary = { ..summary, calls_indirect: true }
              has_unknown_call_targets = true
            }
            CallExternal(..) | Syscall(..) => {
              summary = merge_effect_summary(summary, unknown_effect_summary())
              summary = { ..summary, calls_external: true }
              has_unknown_call_targets = true
            }
            _ => ()
          }
        }
      }
      summary = finalize_pure(summary)
      if !effect_summary_equal(summary, summaries[fi]) {
        summaries[fi] = summary
        changed = true
      }
    }
  }
  // 收敛失败时保守提升为未知效果。
  if changed {
    for i in 0..<n {
      summaries[i] = finalize_pure(merge_effect_summary(summaries[i], unknown_effect_summary()))
    }
    has_unknown_call_targets = true
  }
  { summaries, has_unknown_call_targets }
}

fn safe_receiver_use(instr : Instr, value : ValueId) -> Bool {
  match instr.kind {
    StructGet(object~, ..) | StructSet(object~, ..) => object == value
    ArrayGet(array~, ..) | ArraySet(array~, ..) | ArrayLen(array~, ..)
    | ArrayGrow(array~, ..) => array == value
    FixedArrayGet(array~, ..) | FixedArraySet(array~, ..)
    | FixedArrayLen(array~, ..) => array == value
    TupleGet(tuple~, ..) | TupleLen(tuple~, ..) => tuple == value
    EnumTag(value=object, ..) | EnumPayload(value=object, ..)
    | EnumPayloadSet(object~, ..) => object == value
    TextLen(text~, ..) | TextCodeUnitAt(text~, ..) | TextSlice(text~, ..) =>
      text == value
    BytesLen(bytes~, ..) | BytesByteAt(bytes~, ..) => bytes == value
    TableGet(table~, ..) | TableContains(table~, ..) => table == value
    MapGet(map~, ..) | MapLen(map~, ..) | MapIter(map~, ..) => map == value
    ObjectTypeId(object~, ..) => object == value
    ErrorTypeId(error~, ..) | ErrorMessage(error~, ..)
    | ErrorPayload(error~, ..) => error == value
    ClosureEntry(closure~, ..) | ClosureEnv(closure~, ..) => closure == value
    RefCellGet(cell~, ..) | RefCellSet(cell~, ..) => cell == value
    RefIsNull(value=target, ..) | RefNonNull(value=target, ..) => target == value
    _ => false
  }
}


fn value_used_as_self_field_operand(instr : Instr, value : ValueId) -> Bool {
  match instr.kind {
    StructSet(object~, value=stored, ..) =>
      object == value && stored == value
    EnumPayloadSet(object~, value=stored, ..) =>
      object == value && stored == value
    RefCellSet(cell~, value=stored) => cell == value && stored == value
    FixedArraySet(array~, index~, value=stored) =>
      array == value && (index == value || stored == value)
    ArraySet(array~, index~, value=stored) =>
      array == value && (index == value || stored == value)
    MapSet(map~, key~, value=stored) =>
      map == value && (key == value || stored == value)
    _ => false
  }
}

fn collect_const_ints(func : Function) -> Array[Option[Int]] {
  let out : Array[Option[Int]] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        ConstInt(result~, value~) =>
          if result.is_valid() && result.to_int() < out.length() {
            out[result.to_int()] = Some(value.to_int())
          }
        _ => ()
      }
    }
  }
  out
}

fn exact_field_receiver_use(
  instr : Instr,
  value : ValueId,
  const_ints : Array[Option[Int]],
  values : Array[Ty],
) -> Bool {
  match instr.kind {
    StructGet(object~, ..) | StructSet(object~, ..) => object == value
    TupleGet(tuple~, ..) => tuple == value
    EnumPayload(value=object, ..) | EnumPayloadSet(object~, ..) =>
      object == value
    RefCellGet(cell~, ..) | RefCellSet(cell~, ..) => cell == value
    FixedArrayGet(array~, index~, ..) | FixedArraySet(array~, index~, ..) => {
      if array != value || !index.is_valid() || index.to_int() >= const_ints.length() {
        return false
      }
      match (const_ints[index.to_int()], values[value.to_int()]) {
        (Some(idx), TFixedArray(_, len)) => idx >= 0 && idx < len
        _ => false
      }
    }
    _ => false
  }
}

/// 计算函数内槽位地址逃逸、值逃逸与分配逃逸事实。
pub fn compute_alias_escape(func : Function) -> AliasEscapeInfo {
  let facts = compute_function_facts(func)
  let vcount = func.values.length()
  let scount = func.slots.length()
  let allocation_value : Array[Bool] = Array::make(vcount, false)
  let allocation_escapes : Array[Bool] = Array::make(vcount, false)
  let allocation_field_exact : Array[Bool] = Array::make(vcount, false)
  let slot_value_escapes : Array[Bool] = Array::make(scount, false)
  let read_result_slot : Array[Int] = Array::make(vcount, -1)
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if result.is_valid() && result.to_int() < vcount {
        let raw = result.to_int()
        if is_allocation_instruction(instr) {
          allocation_value[raw] = true
          allocation_field_exact[raw] = true
        }
        match instr.kind {
          SlotRead(slot~, ..) =>
            if slot.is_valid() && slot.to_int() < scount {
              read_result_slot[raw] = slot.to_int()
            }
          _ => ()
        }
      }
    }
  }
  let const_ints = collect_const_ints(func)
  let mut has_unknown_memory_access = false
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        MemLoad(..) | MemStore(..) | MemCopy(..) | MemZero(..)
        | Deref(..) | PtrOffset(..) => {
          has_unknown_memory_access = true
        }
        _ => ()
      }
      for used in instr.uses() {
        let raw = used.to_int()
        if raw < 0 || raw >= vcount {
          continue
        }
        if !safe_receiver_use(instr, used) {
          if allocation_value[raw] {
            allocation_escapes[raw] = true
          }
          let slot = read_result_slot[raw]
          if slot >= 0 {
            slot_value_escapes[slot] = true
          }
        }
        if allocation_value[raw] &&
          !exact_field_receiver_use(instr, used, const_ints, func.values) {
          allocation_field_exact[raw] = false
        }
        if allocation_value[raw] &&
          value_used_as_self_field_operand(instr, used) {
          allocation_escapes[raw] = true
          allocation_field_exact[raw] = false
        }
      }
      // 返回/调用/全局写入等即使操作数分类遗漏也显式标记逃逸。
      match instr.kind {
        Return(value~, ..) => match value {
          Some(v) => if v.is_valid() && v.to_int() < vcount {
            if allocation_value[v.to_int()] {
              allocation_escapes[v.to_int()] = true
            }
          }
          None => ()
        }
        _ => ()
      }
    }
  }
  // 清理动作实参中的值视为逃逸。
  for action in func.cleanups {
    for value in action.args {
      let raw = value.to_int()
      if raw >= 0 && raw < vcount && allocation_value[raw] {
        allocation_escapes[raw] = true
      }
    }
  }
  // 被取地址槽位中的值也可能通过指针逃逸。
  let slot_address_taken = facts.slot_addressed.copy()
  for s in 0..<scount {
    if slot_address_taken[s] {
      slot_value_escapes[s] = true
    }
  }
  let local = local_effect_summary(func)
  {
    slot_address_taken,
    slot_value_escapes,
    allocation_value,
    allocation_escapes,
    allocation_field_exact,
    has_unknown_memory_access,
    reads_memory: local.reads_memory,
    writes_memory: local.writes_memory,
  }
}
