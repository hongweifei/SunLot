/// SunLot 中间表示指令分析辅助：结果值、值使用、后继块与深拷贝。

/// 返回指令定义的结果值编号；无结果返回无效标识。
pub fn Instr::result_id(self : Instr) -> ValueId {
  match self.kind {
    ConstInt(result~, ..) | ConstFloat(result~, ..) | ConstBool(result~, ..)
    | ConstChar(result~, ..) | ConstText(result~, ..) | ConstBytes(result~, ..)
    | ConstTable(result~, ..) | GetGlobal(result~, ..) | GlobalAddr(result~, ..)
    | SlotRead(result~, ..) | SlotAddr(result~, ..) | FuncAddr(result~, ..)
    | IntBin(result~, ..) | IntNeg(result~, ..) | IntCmp(result~, ..)
    | Convert(result~, ..) | BoolNot(result~, ..) | BoolBin(result~, ..)
    | FloatBin(result~, ..) | FloatNeg(result~, ..) | FloatCmp(result~, ..)
    | VectorMake(result~, ..) | VectorSplat(result~, ..)
    | VectorHalfExtract(result~, ..) | VectorBinary(result~, ..)
    | VectorUnary(result~, ..) | VectorShift(result~, ..)
    | VectorCompare(result~, ..) | VectorReduce(result~, ..)
    | VectorExtractLane(result~, ..) | VectorReplaceLane(result~, ..)
    | VectorLoad(result~, ..)
    | RefCellNew(result~, ..) | RefCellGet(result~, ..)
    | RefIsNull(result~, ..) | RefNonNull(result~, ..) | PtrOffset(result~, ..)
    | MemLoad(result~, ..) | AddrOf(result~, ..) | Deref(result~, ..)
    | Alloc(result~, ..) | ObjectTypeId(result~, ..) | StructNew(result~, ..)
    | StructGet(result~, ..) | ArrayNew(result~, ..) | ArrayGet(result~, ..)
    | ArrayLen(result~, ..) | FixedArrayNew(result~, ..)
    | FixedArrayGet(result~, ..) | FixedArrayLen(result~, ..)
    | StringNew(result~, ..) | TextLen(result~, ..)
    | TextCodeUnitAt(result~, ..) | TextConcat(result~, ..)
    | TextSlice(result~, ..) | BytesNew(result~, ..) | BytesLen(result~, ..)
    | BytesByteAt(result~, ..) | TableNew(result~, ..) | TableGet(result~, ..)
    | TableContains(result~, ..) | MapNew(result~, ..) | MapGet(result~, ..)
    | MapLen(result~, ..) | MapIter(result~, ..) | TupleNew(result~, ..)
    | TupleGet(result~, ..) | TupleLen(result~, ..) | EnumNew(result~, ..)
    | EnumTag(result~, ..) | EnumPayload(result~, ..) | ErrorNew(result~, ..)
    | ErrorTypeId(result~, ..) | ErrorCode(result~, ..)
    | ErrorMessage(result~, ..) | ErrorPayload(result~, ..)
    | ClosureNew(result~, ..)
    | ClosureEntry(result~, ..) | ClosureEnv(result~, ..)
    | CallFallible(result~, ..) | NewErrorResult(result~, ..)
    | UnwrapNormal(result~, ..) | GetError(result~, ..)
    | PortRead(result~, ..) => result
    Call(result~, ..) | CallIndirect(result~, ..) | CallExternal(result~, ..)
    | Syscall(result~, ..) | PlatformPrim(result~, ..) =>
      match result {
        Some(value) => value
        None => ValueId::from_int(-1)
      }
    _ => ValueId::from_int(-1)
  }
}

/// 收集指令读取的全部静态单赋值值：普通操作数、块实参与返回/错误操作数。
/// 安全点的活跃槽位不是值使用，不包含在此列表中。
pub fn Instr::uses(self : Instr) -> Array[ValueId] {
  let out : Array[ValueId] = []
  let push = fn(value : ValueId) { out.push(value) }
  match self.kind {
    SetGlobal(value~, ..) | SlotWrite(value~, ..) | RefInc(value~, ..)
    | RefDec(value~, ..) | RootPush(value~, ..) | RootPop(value~, ..)
    | Raise(error=value) | ReturnError(value~, ..) | RefReplace(value~, ..) => {
      push(value)
    }
    IntBin(lhs~, rhs~, ..) | IntCmp(lhs~, rhs~, ..)
    | BoolBin(lhs~, rhs~, ..) | FloatBin(lhs~, rhs~, ..)
    | FloatCmp(lhs~, rhs~, ..) => {
      push(lhs)
      push(rhs)
    }
    IntNeg(src~, ..) | Convert(src~, ..) | BoolNot(src~, ..)
    | FloatNeg(src~, ..) => push(src)
    VectorSplat(value~, ..) | RefCellNew(value~, ..) => push(value)
    RefCellSet(cell~, value~) => {
      push(cell)
      push(value)
    }
    VectorMake(low~, high~, ..) => {
      push(low)
      push(high)
    }
    VectorHalfExtract(vector~, ..) => push(vector)
    VectorBinary(lhs~, rhs~, ..) | VectorCompare(lhs~, rhs~, ..) => {
      push(lhs)
      push(rhs)
    }
    VectorUnary(src~, ..) | VectorShift(src~, ..) | VectorReduce(src~, ..) =>
      push(src)
    VectorExtractLane(vector~, ..) => push(vector)
    VectorReplaceLane(vector~, value~, ..) => {
      push(vector)
      push(value)
    }
    VectorLoad(addr~, ..) => push(addr)
    VectorStore(addr~, vector~) => {
      push(addr)
      push(vector)
    }
    RefCellGet(cell~, ..) => push(cell)
    PortRead(port~, ..) => push(port)
    PortWrite(port~, value~, ..) => {
      push(port)
      push(value)
    }
    RefIsNull(value~, ..) | RefNonNull(value~, ..) | EnumTag(value~, ..)
    | EnumPayload(value~, ..) => push(value)
    PtrOffset(ptr~, offset~, ..) => {
      push(ptr)
      push(offset)
    }
    MemLoad(addr~, ..) | Deref(ptr=addr) => push(addr)
    MemStore(addr~, value~, ..) => {
      push(addr)
      push(value)
    }
    MemCopy(dst~, src~, len~, ..) => {
      push(dst)
      push(src)
      push(len)
    }
    MemZero(dst~, len~, ..) => {
      push(dst)
      push(len)
    }
    ObjectTypeId(object~, ..) | StructGet(object~, ..) => push(object)
    StructSet(object~, value~, ..) | EnumPayloadSet(object~, value~, ..) => {
      push(object)
      push(value)
    }
    StructNew(fields~, ..) => for value in fields {
      push(value)
    }
    ArrayGet(array~, index~, ..) | FixedArrayGet(array~, index~, ..) => {
      push(array)
      push(index)
    }
    ArraySet(array~, index~, value~, ..)
    | FixedArraySet(array~, index~, value~, ..) => {
      push(array)
      push(index)
      push(value)
    }
    ArrayLen(array~, ..) | FixedArrayLen(array~, ..) => push(array)
    ArrayGrow(array~, capacity~, ..) => {
      push(array)
      push(capacity)
    }
    StringNew(len~, ..) | ArrayNew(len~, ..) | FixedArrayNew(len~, ..)
    | BytesNew(len~, ..) | TableNew(len~, ..) => push(len)
    MapNew(capacity~, ..) => push(capacity)
    TextLen(text~, ..) => push(text)
    TextCodeUnitAt(text~, index~, ..) => {
      push(text)
      push(index)
    }
    TextConcat(left~, right~, ..) => {
      push(left)
      push(right)
    }
    TextSlice(text~, start~, len~, ..) => {
      push(text)
      push(start)
      push(len)
    }
    BytesLen(bytes~, ..) => push(bytes)
    BytesByteAt(bytes~, index~, ..) => {
      push(bytes)
      push(index)
    }
    TableGet(table~, key~, ..) | TableContains(table~, key~, ..) => {
      push(table)
      push(key)
    }
    MapGet(map~, key~, ..) | MapRemove(map~, key~, ..) => {
      push(map)
      push(key)
    }
    MapSet(map~, key~, value~, ..) => {
      push(map)
      push(key)
      push(value)
    }
    MapLen(map~, ..) | MapIter(map~, ..) => push(map)
    TupleNew(elems~, ..) => for value in elems {
      push(value)
    }
    TupleGet(tuple~, ..) => push(tuple)
    TupleLen(tuple~, ..) => push(tuple)
    EnumNew(payload~, ..) => for value in payload {
      push(value)
    }
    ErrorNew(code~, message~, payload~, ..) => {
      push(code)
      push(message)
      push(payload)
    }
    ErrorTypeId(error~, ..) | ErrorCode(error~, ..)
    | ErrorMessage(error~, ..) | ErrorPayload(error~, ..) => push(error)
    ClosureNew(env~, ..) => push(env)
    ClosureEntry(closure~, ..) | ClosureEnv(closure~, ..) => push(closure)
    Call(args~, ..) | TailCall(args~, ..) | CallExternal(args~, ..)
    | PlatformPrim(args~, ..) | CallFallible(args~, ..) => for value in args {
      push(value)
    }
    CallIndirect(callee~, args~, ..) => {
      push(callee)
      for value in args {
        push(value)
      }
    }
    Syscall(number~, args~, ..) => {
      push(number)
      for value in args {
        push(value)
      }
    }
    Jump(target~) => for value in target.args {
      push(value)
    }
    CondJump(cond~, then_target~, else_target~) => {
      push(cond)
      for value in then_target.args {
        push(value)
      }
      for value in else_target.args {
        push(value)
      }
    }
    Switch(scrutinee~, cases~) => {
      push(scrutinee)
      for case_item in cases {
        for value in case_item.target.args {
          push(value)
        }
      }
    }
    Return(value~) => match value {
      Some(found) => push(found)
      None => ()
    }
    BranchError(error~, ..) => push(error)
    NewErrorResult(ok~, error~, ..) => {
      push(ok)
      push(error)
    }
    UnwrapNormal(error_result~, ..) | GetError(error_result~, ..) => {
      push(error_result)
    }
    _ => ()
  }
  out
}

/// 返回指令后继基本块列表；非终止或跳转指令返回空列表。
pub fn Instr::successors(self : Instr) -> Array[BlockId] {
  match self.kind {
    Jump(target~) => [target.block]
    CondJump(then_target~, else_target~, ..) => {
      [then_target.block, else_target.block]
    }
    Switch(cases~, ..) => {
      let out : Array[BlockId] = []
      for case_item in cases {
        out.push(case_item.target.block)
      }
      out
    }
    BranchError(ok_block~, err_block~, ..) => [ok_block, err_block]
    _ => []
  }
}

fn clone_branch_target(target : BranchTarget) -> BranchTarget {
  { block: target.block, args: target.args.copy() }
}

/// 深拷贝指令，使载荷中的数组与目标块实参独立于原指令。
pub fn Instr::deep_clone(self : Instr) -> Instr {
  let kind = match self.kind {
    StructNew(result~, type_id~, fields~) =>
      InstrKind::StructNew(result~, type_id~, fields=fields.copy())
    TupleNew(result~, elems~) =>
      InstrKind::TupleNew(result~, elems=elems.copy())
    EnumNew(result~, type_id~, tag~, payload~) =>
      InstrKind::EnumNew(result~, type_id~, tag~, payload=payload.copy())
    Call(result~, func~, args~) =>
      InstrKind::Call(result~, func~, args=args.copy())
    CallIndirect(result~, callee~, args~) =>
      InstrKind::CallIndirect(result~, callee~, args=args.copy())
    TailCall(func~, args~) => InstrKind::TailCall(func~, args=args.copy())
    CallExternal(result~, external~, args~) =>
      InstrKind::CallExternal(result~, external~, args=args.copy())
    Syscall(result~, number~, args~) =>
      InstrKind::Syscall(result~, number~, args=args.copy())
    PlatformPrim(result~, intrinsic~, target~, args~) =>
      InstrKind::PlatformPrim(
        result~,
        intrinsic~,
        target~,
        args=args.copy(),
      )
    CallFallible(result~, func~, args~) =>
      InstrKind::CallFallible(result~, func~, args=args.copy())
    Jump(target~) => InstrKind::Jump(target=clone_branch_target(target))
    CondJump(cond~, then_target~, else_target~) =>
      InstrKind::CondJump(
        cond~,
        then_target=clone_branch_target(then_target),
        else_target=clone_branch_target(else_target),
      )
    Switch(scrutinee~, cases~) => {
      let copied : Array[SwitchCase] = []
      for case_item in cases {
        copied.push({
          tag: case_item.tag,
          target: clone_branch_target(case_item.target),
        })
      }
      InstrKind::Switch(scrutinee~, cases=copied)
    }
    Safepoint(kind~, live_slots~) =>
      InstrKind::Safepoint(kind~, live_slots=live_slots.copy())
    other => other
  }
  { kind, pos: { line: self.pos.line, col: self.pos.col } }
}
