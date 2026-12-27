/// 优化变换工具：统一的值、块、槽位、清理下标重映射与使用改写。
///
/// 映射数组以 -1 表示恒等映射；非负项表示新下标。所有重写保留源位置，
/// 并同时更新块实参、清理动作实参与安全点活跃槽位。

fn map_index(map : Array[Int], value : Int) -> Int {
  if value >= 0 && value < map.length() && map[value] >= 0 {
    map[value]
  } else {
    value
  }
}

fn map_value(map : Array[Int], value : ValueId) -> ValueId {
  ValueId::from_int(map_index(map, value.to_int()))
}

fn map_slot(map : Array[Int], value : SlotId) -> SlotId {
  SlotId::from_int(map_index(map, value.to_int()))
}

fn map_block(map : Array[Int], value : BlockId) -> BlockId {
  BlockId::from_int(map_index(map, value.to_int()))
}

fn map_optional_value(map : Array[Int], value : ValueId?) -> ValueId? {
  match value {
    Some(found) => Some(map_value(map, found))
    None => None
  }
}

fn map_value_array(map : Array[Int], values : Array[ValueId]) -> Array[ValueId] {
  let out : Array[ValueId] = []
  for value in values {
    out.push(map_value(map, value))
  }
  out
}

fn map_slot_array(map : Array[Int], values : Array[SlotId]) -> Array[SlotId] {
  let out : Array[SlotId] = []
  for value in values {
    out.push(map_slot(map, value))
  }
  out
}

fn map_branch_target(
  target : BranchTarget,
  value_map : Array[Int],
  block_map : Array[Int],
) -> BranchTarget {
  {
    block: map_block(block_map, target.block),
    args: map_value_array(value_map, target.args),
  }
}

fn map_switch_case(
  item : SwitchCase,
  value_map : Array[Int],
  block_map : Array[Int],
) -> SwitchCase {
  {
    tag: item.tag,
    target: map_branch_target(item.target, value_map, block_map),
  }
}

/// 重映射指令的结果、操作数、块目标、槽位与清理动作下标。
///
/// 参数中的映射数组均可为恒等数组（全部为 -1）。
pub fn map_instr(
  instr : Instr,
  value_map : Array[Int],
  result_map : Array[Int],
  block_map : Array[Int],
  slot_map : Array[Int],
  cleanup_map : Array[Int],
) -> Instr {
  let vm = fn(v : ValueId) -> ValueId { map_value(value_map, v) }
  let rm = fn(v : ValueId) -> ValueId { map_value(result_map, v) }
  let bm = fn(v : BlockId) -> BlockId { map_block(block_map, v) }
  let sm = fn(v : SlotId) -> SlotId { map_slot(slot_map, v) }
  let cm = fn(v : @ir.CleanupId) -> @ir.CleanupId {
    @ir.CleanupId::from_int(map_index(cleanup_map, v.to_int()))
  }
  let kind = match instr.kind {
    ConstInt(result~, value~) => InstrKind::ConstInt(result=rm(result), value~)
    ConstFloat(result~, value~) =>
      InstrKind::ConstFloat(result=rm(result), value~)
    ConstBool(result~, value~) => InstrKind::ConstBool(result=rm(result), value~)
    ConstChar(result~, value~) => InstrKind::ConstChar(result=rm(result), value~)
    ConstText(result~, index~) =>
      InstrKind::ConstText(result=rm(result), index~)
    ConstBytes(result~, index~) =>
      InstrKind::ConstBytes(result=rm(result), index~)
    ConstTable(result~, index~) =>
      InstrKind::ConstTable(result=rm(result), index~)
    GetGlobal(result~, global~) =>
      InstrKind::GetGlobal(result=rm(result), global~)
    SetGlobal(global~, value~) =>
      InstrKind::SetGlobal(global~, value=vm(value))
    GlobalAddr(result~, global~) =>
      InstrKind::GlobalAddr(result=rm(result), global~)
    SlotRead(result~, slot~) =>
      InstrKind::SlotRead(result=rm(result), slot=sm(slot))
    SlotWrite(slot~, value~) =>
      InstrKind::SlotWrite(slot=sm(slot), value=vm(value))
    SlotAddr(result~, slot~) =>
      InstrKind::SlotAddr(result=rm(result), slot=sm(slot))
    FuncAddr(result~, func~) => InstrKind::FuncAddr(result=rm(result), func~)
    IntBin(op~, result~, lhs~, rhs~) =>
      InstrKind::IntBin(
        op~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs),
      )
    IntNeg(result~, src~) =>
      InstrKind::IntNeg(result=rm(result), src=vm(src))
    IntCmp(pred~, result~, lhs~, rhs~) =>
      InstrKind::IntCmp(
        pred~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs),
      )
    Convert(op~, result~, src~) =>
      InstrKind::Convert(op~, result=rm(result), src=vm(src))
    BoolNot(result~, src~) =>
      InstrKind::BoolNot(result=rm(result), src=vm(src))
    BoolBin(op~, result~, lhs~, rhs~) =>
      InstrKind::BoolBin(
        op~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs),
      )
    FloatBin(op~, result~, lhs~, rhs~) =>
      InstrKind::FloatBin(
        op~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs),
      )
    FloatNeg(result~, src~) =>
      InstrKind::FloatNeg(result=rm(result), src=vm(src))
    FloatCmp(pred~, result~, lhs~, rhs~) =>
      InstrKind::FloatCmp(
        pred~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs),
      )
    VectorMake(result~, low~, high~) =>
      InstrKind::VectorMake(result=rm(result), low=vm(low), high=vm(high))
    VectorSplat(result~, value~, shape~) =>
      InstrKind::VectorSplat(result=rm(result), value=vm(value), shape~)
    VectorHalfExtract(result~, vector~, half~) =>
      InstrKind::VectorHalfExtract(
        result=rm(result), vector=vm(vector), half~,
      )
    VectorBinary(op~, result~, lhs~, rhs~, shape~) =>
      InstrKind::VectorBinary(
        op~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs), shape~,
      )
    VectorUnary(op~, result~, src~, shape~) =>
      InstrKind::VectorUnary(
        op~, result=rm(result), src=vm(src), shape~,
      )
    VectorShift(op~, result~, src~, amount~, shape~) =>
      InstrKind::VectorShift(
        op~, result=rm(result), src=vm(src), amount~, shape~,
      )
    VectorCompare(op~, result~, lhs~, rhs~, shape~) =>
      InstrKind::VectorCompare(
        op~, result=rm(result), lhs=vm(lhs), rhs=vm(rhs), shape~,
      )
    VectorReduce(op~, result~, src~, shape~) =>
      InstrKind::VectorReduce(
        op~, result=rm(result), src=vm(src), shape~,
      )
    VectorExtractLane(result~, vector~, shape~, lane~, signed~) =>
      InstrKind::VectorExtractLane(
        result=rm(result), vector=vm(vector), shape~, lane~, signed~,
      )
    VectorReplaceLane(result~, vector~, value~, shape~, lane~) =>
      InstrKind::VectorReplaceLane(
        result=rm(result), vector=vm(vector), value=vm(value), shape~, lane~,
      )
    VectorLoad(result~, addr~, shape~) =>
      InstrKind::VectorLoad(result=rm(result), addr=vm(addr), shape~)
    VectorStore(addr~, vector~, shape~) =>
      InstrKind::VectorStore(addr=vm(addr), vector=vm(vector), shape~)
    RefCellNew(result~, value~) =>
      InstrKind::RefCellNew(result=rm(result), value=vm(value))
    RefCellGet(result~, cell~) =>
      InstrKind::RefCellGet(result=rm(result), cell=vm(cell))
    RefCellSet(cell~, value~) =>
      InstrKind::RefCellSet(cell=vm(cell), value=vm(value))
    RefIsNull(result~, value~) =>
      InstrKind::RefIsNull(result=rm(result), value=vm(value))
    RefNonNull(result~, value~) =>
      InstrKind::RefNonNull(result=rm(result), value=vm(value))
    PtrOffset(result~, ptr~, offset~) =>
      InstrKind::PtrOffset(result=rm(result), ptr=vm(ptr), offset=vm(offset))
    MemLoad(result~, addr~, width~, signed~) =>
      InstrKind::MemLoad(
        result=rm(result), addr=vm(addr), width~, signed~,
      )
    MemStore(addr~, value~, width~) =>
      InstrKind::MemStore(addr=vm(addr), value=vm(value), width~)
    MemCopy(dst~, src~, len~) =>
      InstrKind::MemCopy(dst=vm(dst), src=vm(src), len=vm(len))
    MemZero(dst~, len~) =>
      InstrKind::MemZero(dst=vm(dst), len=vm(len))
    AddrOf(result~, slot~) =>
      InstrKind::AddrOf(result=rm(result), slot=sm(slot))
    Deref(result~, ptr~) => InstrKind::Deref(result=rm(result), ptr=vm(ptr))
    Alloc(result~, type_id~) =>
      InstrKind::Alloc(result=rm(result), type_id~)
    ObjectTypeId(result~, object~) =>
      InstrKind::ObjectTypeId(result=rm(result), object=vm(object))
    StructNew(result~, type_id~, fields~) =>
      InstrKind::StructNew(
        result=rm(result), type_id~, fields=map_value_array(value_map, fields),
      )
    StructGet(result~, object~, field~) =>
      InstrKind::StructGet(result=rm(result), object=vm(object), field~)
    StructSet(object~, field~, value~) =>
      InstrKind::StructSet(object=vm(object), field~, value=vm(value))
    ArrayNew(result~, len~) =>
      InstrKind::ArrayNew(result=rm(result), len=vm(len))
    ArrayGet(result~, array~, index~) =>
      InstrKind::ArrayGet(result=rm(result), array=vm(array), index=vm(index))
    ArraySet(array~, index~, value~) =>
      InstrKind::ArraySet(
        array=vm(array), index=vm(index), value=vm(value),
      )
    ArrayLen(result~, array~) =>
      InstrKind::ArrayLen(result=rm(result), array=vm(array))
    ArrayGrow(array~, capacity~) =>
      InstrKind::ArrayGrow(array=vm(array), capacity=vm(capacity))
    FixedArrayNew(result~, len~) =>
      InstrKind::FixedArrayNew(result=rm(result), len=vm(len))
    FixedArrayGet(result~, array~, index~) =>
      InstrKind::FixedArrayGet(
        result=rm(result), array=vm(array), index=vm(index),
      )
    FixedArraySet(array~, index~, value~) =>
      InstrKind::FixedArraySet(
        array=vm(array), index=vm(index), value=vm(value),
      )
    FixedArrayLen(result~, array~) =>
      InstrKind::FixedArrayLen(result=rm(result), array=vm(array))
    StringNew(result~, len~) =>
      InstrKind::StringNew(result=rm(result), len=vm(len))
    TextLen(result~, text~) =>
      InstrKind::TextLen(result=rm(result), text=vm(text))
    TextCodeUnitAt(result~, text~, index~) =>
      InstrKind::TextCodeUnitAt(
        result=rm(result), text=vm(text), index=vm(index),
      )
    TextConcat(result~, left~, right~) =>
      InstrKind::TextConcat(
        result=rm(result), left=vm(left), right=vm(right),
      )
    TextSlice(result~, text~, start~, len~) =>
      InstrKind::TextSlice(
        result=rm(result), text=vm(text), start=vm(start), len=vm(len),
      )
    BytesNew(result~, len~) =>
      InstrKind::BytesNew(result=rm(result), len=vm(len))
    BytesLen(result~, bytes~) =>
      InstrKind::BytesLen(result=rm(result), bytes=vm(bytes))
    BytesByteAt(result~, bytes~, index~) =>
      InstrKind::BytesByteAt(
        result=rm(result), bytes=vm(bytes), index=vm(index),
      )
    TableNew(result~, len~) =>
      InstrKind::TableNew(result=rm(result), len=vm(len))
    TableGet(result~, table~, key~) =>
      InstrKind::TableGet(result=rm(result), table=vm(table), key=vm(key))
    TableContains(result~, table~, key~) =>
      InstrKind::TableContains(
        result=rm(result), table=vm(table), key=vm(key),
      )
    MapNew(result~, capacity~) =>
      InstrKind::MapNew(result=rm(result), capacity=vm(capacity))
    MapGet(result~, map~, key~) =>
      InstrKind::MapGet(result=rm(result), map=vm(map), key=vm(key))
    MapSet(map~, key~, value~) =>
      InstrKind::MapSet(map=vm(map), key=vm(key), value=vm(value))
    MapRemove(map~, key~) =>
      InstrKind::MapRemove(map=vm(map), key=vm(key))
    MapLen(result~, map~) =>
      InstrKind::MapLen(result=rm(result), map=vm(map))
    MapIter(result~, map~) =>
      InstrKind::MapIter(result=rm(result), map=vm(map))
    TupleNew(result~, elems~) =>
      InstrKind::TupleNew(
        result=rm(result), elems=map_value_array(value_map, elems),
      )
    TupleGet(result~, tuple~, index~) =>
      InstrKind::TupleGet(result=rm(result), tuple=vm(tuple), index~)
    TupleLen(result~, tuple~) =>
      InstrKind::TupleLen(result=rm(result), tuple=vm(tuple))
    EnumNew(result~, type_id~, tag~, payload~) =>
      InstrKind::EnumNew(
        result=rm(result), type_id~, tag~,
        payload=map_value_array(value_map, payload),
      )
    EnumTag(result~, value~) =>
      InstrKind::EnumTag(result=rm(result), value=vm(value))
    EnumPayload(result~, value~, index~) =>
      InstrKind::EnumPayload(result=rm(result), value=vm(value), index~)
    EnumPayloadSet(object~, index~, value~) =>
      InstrKind::EnumPayloadSet(
        object=vm(object), index~, value=vm(value),
      )
    ErrorNew(result~, type_id~, code~, message~, payload~) =>
      InstrKind::ErrorNew(
        result=rm(result), type_id~, code=vm(code), message=vm(message),
        payload=vm(payload),
      )
    ErrorTypeId(result~, error~) =>
      InstrKind::ErrorTypeId(result=rm(result), error=vm(error))
    ErrorCode(result~, error~) =>
      InstrKind::ErrorCode(result=rm(result), error=vm(error))
    ErrorMessage(result~, error~) =>
      InstrKind::ErrorMessage(result=rm(result), error=vm(error))
    ErrorPayload(result~, error~) =>
      InstrKind::ErrorPayload(result=rm(result), error=vm(error))
    ClosureNew(result~, func~, env~) =>
      InstrKind::ClosureNew(result=rm(result), func~, env=vm(env))
    ClosureEntry(result~, closure~) =>
      InstrKind::ClosureEntry(result=rm(result), closure=vm(closure))
    ClosureEnv(result~, closure~) =>
      InstrKind::ClosureEnv(result=rm(result), closure=vm(closure))
    Call(result~, func~, args~) =>
      InstrKind::Call(
        result=map_optional_value(result_map, result), func~,
        args=map_value_array(value_map, args),
      )
    CallIndirect(result~, callee~, args~) =>
      InstrKind::CallIndirect(
        result=map_optional_value(result_map, result), callee=vm(callee),
        args=map_value_array(value_map, args),
      )
    TailCall(func~, args~) =>
      InstrKind::TailCall(func~, args=map_value_array(value_map, args))
    CallExternal(result~, external~, args~) =>
      InstrKind::CallExternal(
        result=map_optional_value(result_map, result), external~,
        args=map_value_array(value_map, args),
      )
    Syscall(result~, number~, args~) =>
      InstrKind::Syscall(
        result=map_optional_value(result_map, result), number=vm(number),
        args=map_value_array(value_map, args),
      )
    PlatformPrim(result~, intrinsic~, target~, args~) =>
      InstrKind::PlatformPrim(
        result=map_optional_value(result_map, result), intrinsic~, target~,
        args=map_value_array(value_map, args),
      )
    Jump(target~) =>
      InstrKind::Jump(target=map_branch_target(target, value_map, block_map))
    CondJump(cond~, then_target~, else_target~) =>
      InstrKind::CondJump(
        cond=vm(cond),
        then_target=map_branch_target(then_target, value_map, block_map),
        else_target=map_branch_target(else_target, value_map, block_map),
      )
    Switch(scrutinee~, cases~) => {
      let mapped : Array[SwitchCase] = []
      for item in cases {
        mapped.push(map_switch_case(item, value_map, block_map))
      }
      InstrKind::Switch(scrutinee=vm(scrutinee), cases=mapped)
    }
    Return(value~) =>
      InstrKind::Return(value=map_optional_value(value_map, value))
    CallFallible(result~, func~, args~) =>
      InstrKind::CallFallible(
        result=rm(result), func~, args=map_value_array(value_map, args),
      )
    BranchError(error~, ok_block~, err_block~) =>
      InstrKind::BranchError(
        error=vm(error), ok_block=bm(ok_block), err_block=bm(err_block),
      )
    NewErrorResult(result~, ok~, error~) =>
      InstrKind::NewErrorResult(
        result=rm(result), ok=vm(ok), error=vm(error),
      )
    UnwrapNormal(result~, error_result~) =>
      InstrKind::UnwrapNormal(
        result=rm(result), error_result=vm(error_result),
      )
    GetError(result~, error_result~) =>
      InstrKind::GetError(result=rm(result), error_result=vm(error_result))
    Raise(error~) => InstrKind::Raise(error=vm(error))
    ReturnError(value~) => InstrKind::ReturnError(value=vm(value))
    Unreachable => InstrKind::Unreachable
    RefInc(value~) => InstrKind::RefInc(value=vm(value))
    RefDec(value~) => InstrKind::RefDec(value=vm(value))
    RefReplace(slot~, value~) =>
      InstrKind::RefReplace(slot=sm(slot), value=vm(value))
    Safepoint(kind~, live_slots~) =>
      InstrKind::Safepoint(
        kind~, live_slots=map_slot_array(slot_map, live_slots),
      )
    RootPush(value~) => InstrKind::RootPush(value=vm(value))
    RootPop(value~) => InstrKind::RootPop(value=vm(value))
    MemBarrier => InstrKind::MemBarrier
    PortRead(result~, port~, width~) =>
      InstrKind::PortRead(result=rm(result), port=vm(port), width~)
    PortWrite(port~, value~, width~) =>
      InstrKind::PortWrite(port=vm(port), value=vm(value), width~)
    CleanupPush(action~) =>
      InstrKind::CleanupPush(action=cm(action))
    CleanupPop => InstrKind::CleanupPop
    CleanupExitTo(depth~) => InstrKind::CleanupExitTo(depth~)
  }
  { kind, pos: { line: instr.pos.line, col: instr.pos.col } }
}

/// 按值映射改写函数内所有指令操作数、块实参与清理动作实参。
pub fn rewrite_value_uses(func : Function, value_map : Array[Int]) -> Unit {
  let identity : Array[Int] = []
  for block in func.blocks {
    let instrs = block.instrs
    for i in 0..<instrs.length() {
      instrs[i] = map_instr(
        instrs[i], value_map, identity, identity, identity, identity,
      )
    }
  }
  for i in 0..<func.cleanups.length() {
    let action = func.cleanups[i]
    func.cleanups[i] = {
      ..action,
      args: map_value_array(value_map, action.args),
    }
  }
}

/// 将值映射解析为最终代表值，处理链式别名与自环。
pub fn resolve_value_map(map : Array[Int]) -> Array[Int] {
  let out : Array[Int] = Array::make(map.length(), -1)
  for i in 0..<map.length() {
    if map[i] < 0 {
      continue
    }
    let mut current = map[i]
    let mut steps = 0
    while current >= 0 && current < map.length() && map[current] >= 0 &&
      steps <= map.length() {
      current = map[current]
      steps = steps + 1
    }
    if current >= 0 && current != i {
      out[i] = current
    }
  }
  out
}

/// 构造全部为 -1 的恒等映射数组。
pub fn identity_map(length : Int) -> Array[Int] {
  Array::make(length, -1)
}

fn clone_function_for_transform(func : Function) -> Function {
  let blocks : Array[Block] = []
  for block in func.blocks {
    let instrs : Array[Instr] = []
    for instr in block.instrs {
      instrs.push(instr.deep_clone())
    }
    blocks.push({ ..block, params: block.params.copy(), instrs })
  }
  let safepoints : Array[Safepoint] = []
  for sp in func.safepoints {
    safepoints.push({ ..sp, live_slots: sp.live_slots.copy() })
  }
  let cleanups : Array[CleanupAction] = []
  for action in func.cleanups {
    cleanups.push({ ..action, args: action.args.copy() })
  }
  {
    ..func,
    blocks,
    values: func.values.copy(),
    safepoints,
    slots: func.slots.copy(),
    params: func.params.copy(),
    error_types: func.error_types.copy(),
    cleanups,
  }
}

fn copy_transformed_state(dst : Function, src : Function) -> Unit {
  dst.blocks.clear()
  for block in src.blocks {
    dst.blocks.push(block)
  }
  dst.values.clear()
  for ty in src.values {
    dst.values.push(ty)
  }
  dst.safepoints.clear()
  for sp in src.safepoints {
    dst.safepoints.push(sp)
  }
  dst.cleanups.clear()
  for action in src.cleanups {
    dst.cleanups.push({ ..action, args: action.args.copy() })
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
