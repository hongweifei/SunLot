/// 中间表示指令工厂：以强类型值、槽位、块与模块实体标识构造指令。
/// 普通字段下标、枚举标签与错误码等立即数保持 Int；无结果调用使用无效 ValueId。

pub fn instr_of(kind : InstrKind) -> Instr {
  { kind, pos: { line: 0, col: 0 } }
}

fn optional_result_id(result : ValueId) -> ValueId? {
  if !result.is_valid() {
    None
  } else {
    Some(result)
  }
}

pub fn instr_const_int(result : ValueId, value : Int64) -> Instr {
  instr_of(InstrKind::ConstInt(result~, value~))
}
pub fn instr_const_float(result : ValueId, value : Double) -> Instr {
  instr_of(InstrKind::ConstFloat(result~, value~))
}
pub fn instr_const_bool(result : ValueId, value : Bool) -> Instr {
  instr_of(InstrKind::ConstBool(result~, value~))
}
pub fn instr_const_char(result : ValueId, value : Int) -> Instr {
  instr_of(InstrKind::ConstChar(result~, value~))
}
pub fn instr_const_text(result : ValueId, index : ConstantId) -> Instr {
  instr_of(InstrKind::ConstText(result~, index~))
}
pub fn instr_const_bytes(result : ValueId, index : ConstantId) -> Instr {
  instr_of(InstrKind::ConstBytes(result~, index~))
}
pub fn instr_const_table(result : ValueId, index : ConstantId) -> Instr {
  instr_of(InstrKind::ConstTable(result~, index~))
}
pub fn instr_get_global(result : ValueId, global : GlobalId) -> Instr {
  instr_of(InstrKind::GetGlobal(result~, global~))
}
pub fn instr_set_global(global : GlobalId, value : ValueId) -> Instr {
  instr_of(InstrKind::SetGlobal(global~, value~))
}
pub fn instr_global_addr(result : ValueId, global : GlobalId) -> Instr {
  instr_of(InstrKind::GlobalAddr(result~, global~))
}
pub fn instr_slot_read(result : ValueId, slot : SlotId) -> Instr {
  instr_of(InstrKind::SlotRead(result~, slot~))
}
pub fn instr_slot_write(slot : SlotId, value : ValueId) -> Instr {
  instr_of(InstrKind::SlotWrite(slot~, value~))
}
pub fn instr_slot_addr(result : ValueId, slot : SlotId) -> Instr {
  instr_of(InstrKind::SlotAddr(result~, slot~))
}
pub fn instr_func_addr(result : ValueId, func : FunctionId) -> Instr {
  instr_of(InstrKind::FuncAddr(result~, func~))
}
pub fn instr_int_bin(
  op : IntBinOp,
  result : ValueId,
  lhs : ValueId,
  rhs : ValueId,
) -> Instr {
  instr_of(InstrKind::IntBin(op~, result~, lhs~, rhs~))
}
pub fn instr_int_neg(result : ValueId, src : ValueId) -> Instr {
  instr_of(InstrKind::IntNeg(result~, src~))
}
pub fn instr_int_cmp(pred : Pred, result : ValueId, lhs : ValueId, rhs : ValueId) -> Instr {
  instr_of(InstrKind::IntCmp(pred~, result~, lhs~, rhs~))
}
pub fn instr_bool_bin(
  op : BoolBinOp,
  result : ValueId,
  lhs : ValueId,
  rhs : ValueId,
) -> Instr {
  instr_of(InstrKind::BoolBin(op~, result~, lhs~, rhs~))
}
pub fn instr_bool_not(result : ValueId, src : ValueId) -> Instr {
  instr_of(InstrKind::BoolNot(result~, src~))
}
pub fn instr_float_bin(
  op : FloatBinOp,
  result : ValueId,
  lhs : ValueId,
  rhs : ValueId,
) -> Instr {
  instr_of(InstrKind::FloatBin(op~, result~, lhs~, rhs~))
}
pub fn instr_float_neg(result : ValueId, src : ValueId) -> Instr {
  instr_of(InstrKind::FloatNeg(result~, src~))
}
pub fn instr_float_cmp(pred : Pred, result : ValueId, lhs : ValueId, rhs : ValueId) -> Instr {
  instr_of(InstrKind::FloatCmp(pred~, result~, lhs~, rhs~))
}
pub fn instr_convert(op : ConvertOp, result : ValueId, src : ValueId) -> Instr {
  instr_of(InstrKind::Convert(op~, result~, src~))
}
pub fn instr_vector_make(result : ValueId, low : ValueId, high : ValueId) -> Instr {
  instr_of(InstrKind::VectorMake(result~, low~, high~))
}
pub fn instr_vector_splat(result : ValueId, value : ValueId, shape : VecShape) -> Instr {
  instr_of(InstrKind::VectorSplat(result~, value~, shape~))
}
pub fn instr_vector_half_extract(result : ValueId, vector : ValueId, half : VectorHalf) -> Instr {
  instr_of(InstrKind::VectorHalfExtract(result~, vector~, half~))
}
pub fn instr_vector_binary(
  op : VectorBinaryOp,
  result : ValueId,
  lhs : ValueId,
  rhs : ValueId,
  shape : VecShape,
) -> Instr {
  instr_of(InstrKind::VectorBinary(op~, result~, lhs~, rhs~, shape~))
}
pub fn instr_vector_unary(
  op : VectorUnaryOp,
  result : ValueId,
  src : ValueId,
  shape : VecShape,
) -> Instr {
  instr_of(InstrKind::VectorUnary(op~, result~, src~, shape~))
}
pub fn instr_vector_shift(
  op : VectorShiftOp,
  result : ValueId,
  src : ValueId,
  amount : Int,
  shape : VecShape,
) -> Instr {
  instr_of(InstrKind::VectorShift(op~, result~, src~, amount~, shape~))
}
pub fn instr_vector_compare(
  op : VectorCompareOp,
  result : ValueId,
  lhs : ValueId,
  rhs : ValueId,
  shape : VecShape,
) -> Instr {
  instr_of(InstrKind::VectorCompare(op~, result~, lhs~, rhs~, shape~))
}
pub fn instr_vector_reduce(
  op : VectorReduceOp,
  result : ValueId,
  src : ValueId,
  shape : VecShape,
) -> Instr {
  instr_of(InstrKind::VectorReduce(op~, result~, src~, shape~))
}
pub fn instr_vector_extract_lane(
  result : ValueId,
  vector : ValueId,
  shape : VecShape,
  lane : Int,
  signed : Bool,
) -> Instr {
  instr_of(
    InstrKind::VectorExtractLane(result~, vector~, shape~, lane~, signed~),
  )
}
pub fn instr_vector_replace_lane(
  result : ValueId,
  vector : ValueId,
  value : ValueId,
  shape : VecShape,
  lane : Int,
) -> Instr {
  instr_of(
    InstrKind::VectorReplaceLane(result~, vector~, value~, shape~, lane~),
  )
}
pub fn instr_vector_load(result : ValueId, addr : ValueId, shape : VecShape) -> Instr {
  instr_of(InstrKind::VectorLoad(result~, addr~, shape~))
}
pub fn instr_vector_store(addr : ValueId, vector : ValueId, shape : VecShape) -> Instr {
  instr_of(InstrKind::VectorStore(addr~, vector~, shape~))
}
pub fn instr_ref_cell_new(result : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::RefCellNew(result~, value~))
}
pub fn instr_ref_cell_get(result : ValueId, cell : ValueId) -> Instr {
  instr_of(InstrKind::RefCellGet(result~, cell~))
}
pub fn instr_ref_cell_set(cell : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::RefCellSet(cell~, value~))
}
pub fn instr_ref_is_null(result : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::RefIsNull(result~, value~))
}
pub fn instr_ref_non_null(result : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::RefNonNull(result~, value~))
}
pub fn instr_ptr_offset(result : ValueId, ptr : ValueId, offset : ValueId) -> Instr {
  instr_of(InstrKind::PtrOffset(result~, ptr~, offset~))
}
pub fn instr_mem_load(result : ValueId, addr : ValueId, width : MemWidth, signed : Bool) -> Instr {
  instr_of(InstrKind::MemLoad(result~, addr~, width~, signed~))
}
pub fn instr_mem_store(addr : ValueId, value : ValueId, width : MemWidth) -> Instr {
  instr_of(InstrKind::MemStore(addr~, value~, width~))
}
pub fn instr_mem_copy(dst : ValueId, src : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::MemCopy(dst~, src~, len~))
}
pub fn instr_mem_zero(dst : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::MemZero(dst~, len~))
}
pub fn instr_addr_of(result : ValueId, slot : SlotId) -> Instr {
  instr_of(InstrKind::AddrOf(result~, slot~))
}
pub fn instr_deref(result : ValueId, ptr : ValueId) -> Instr {
  instr_of(InstrKind::Deref(result~, ptr~))
}
pub fn instr_alloc(result : ValueId, type_id : TypeId) -> Instr {
  instr_of(InstrKind::Alloc(result~, type_id~))
}
pub fn instr_object_type_id(result : ValueId, obj : ValueId) -> Instr {
  instr_of(InstrKind::ObjectTypeId(result~, object=obj))
}
pub fn instr_struct_new(result : ValueId, type_id : TypeId, fields : Array[ValueId]) -> Instr {
  instr_of(InstrKind::StructNew(result~, type_id~, fields~))
}
pub fn instr_struct_get(result : ValueId, obj : ValueId, field : Int) -> Instr {
  instr_of(InstrKind::StructGet(result~, object=obj, field~))
}
pub fn instr_struct_set(obj : ValueId, field : Int, value : ValueId) -> Instr {
  instr_of(InstrKind::StructSet(object=obj, field~, value~))
}
pub fn instr_array_new(result : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::ArrayNew(result~, len~))
}
pub fn instr_array_get(result : ValueId, arr : ValueId, index : ValueId) -> Instr {
  instr_of(InstrKind::ArrayGet(result~, array=arr, index~))
}
pub fn instr_array_set(arr : ValueId, index : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::ArraySet(array=arr, index~, value~))
}
pub fn instr_array_len(result : ValueId, arr : ValueId) -> Instr {
  instr_of(InstrKind::ArrayLen(result~, array=arr))
}
pub fn instr_array_grow(arr : ValueId, capacity : ValueId) -> Instr {
  instr_of(InstrKind::ArrayGrow(array=arr, capacity~))
}
pub fn instr_fixed_array_new(result : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::FixedArrayNew(result~, len~))
}
pub fn instr_fixed_array_get(result : ValueId, arr : ValueId, index : ValueId) -> Instr {
  instr_of(InstrKind::FixedArrayGet(result~, array=arr, index~))
}
pub fn instr_fixed_array_set(arr : ValueId, index : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::FixedArraySet(array=arr, index~, value~))
}
pub fn instr_fixed_array_len(result : ValueId, arr : ValueId) -> Instr {
  instr_of(InstrKind::FixedArrayLen(result~, array=arr))
}
pub fn instr_string_new(result : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::StringNew(result~, len~))
}
pub fn instr_text_len(result : ValueId, text : ValueId) -> Instr {
  instr_of(InstrKind::TextLen(result~, text~))
}
pub fn instr_text_code_unit_at(result : ValueId, text : ValueId, index : ValueId) -> Instr {
  instr_of(InstrKind::TextCodeUnitAt(result~, text~, index~))
}
pub fn instr_text_concat(result : ValueId, left : ValueId, right : ValueId) -> Instr {
  instr_of(InstrKind::TextConcat(result~, left~, right~))
}
pub fn instr_text_slice(result : ValueId, text : ValueId, start : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::TextSlice(result~, text~, start~, len~))
}
pub fn instr_bytes_new(result : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::BytesNew(result~, len~))
}
pub fn instr_bytes_len(result : ValueId, bytes : ValueId) -> Instr {
  instr_of(InstrKind::BytesLen(result~, bytes~))
}
pub fn instr_bytes_byte_at(result : ValueId, bytes : ValueId, index : ValueId) -> Instr {
  instr_of(InstrKind::BytesByteAt(result~, bytes~, index~))
}
pub fn instr_table_new(result : ValueId, len : ValueId) -> Instr {
  instr_of(InstrKind::TableNew(result~, len~))
}
pub fn instr_table_get(result : ValueId, table : ValueId, key : ValueId) -> Instr {
  instr_of(InstrKind::TableGet(result~, table~, key~))
}
pub fn instr_table_contains(result : ValueId, table : ValueId, key : ValueId) -> Instr {
  instr_of(InstrKind::TableContains(result~, table~, key~))
}
pub fn instr_map_new(result : ValueId, capacity : ValueId) -> Instr {
  instr_of(InstrKind::MapNew(result~, capacity~))
}
pub fn instr_map_get(result : ValueId, map : ValueId, key : ValueId) -> Instr {
  instr_of(InstrKind::MapGet(result~, map~, key~))
}
pub fn instr_map_set(map : ValueId, key : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::MapSet(map~, key~, value~))
}
pub fn instr_map_remove(map : ValueId, key : ValueId) -> Instr {
  instr_of(InstrKind::MapRemove(map~, key~))
}
pub fn instr_map_len(result : ValueId, map : ValueId) -> Instr {
  instr_of(InstrKind::MapLen(result~, map~))
}
pub fn instr_map_iter(result : ValueId, map : ValueId) -> Instr {
  instr_of(InstrKind::MapIter(result~, map~))
}
pub fn instr_tuple_new(result : ValueId, elems : Array[ValueId]) -> Instr {
  instr_of(InstrKind::TupleNew(result~, elems~))
}
pub fn instr_tuple_get(result : ValueId, tuple : ValueId, index : Int) -> Instr {
  instr_of(InstrKind::TupleGet(result~, tuple~, index~))
}
pub fn instr_tuple_len(result : ValueId, tuple : ValueId) -> Instr {
  instr_of(InstrKind::TupleLen(result~, tuple~))
}
pub fn instr_enum_new(
  result : ValueId,
  type_id : TypeId,
  tag : Int,
  payload : Array[ValueId],
) -> Instr {
  instr_of(InstrKind::EnumNew(result~, type_id~, tag~, payload~))
}
pub fn instr_enum_tag(result : ValueId, value : ValueId) -> Instr {
  instr_of(InstrKind::EnumTag(result~, value~))
}
pub fn instr_enum_payload(result : ValueId, value : ValueId, index : Int) -> Instr {
  instr_of(InstrKind::EnumPayload(result~, value~, index~))
}
pub fn instr_enum_payload_set(obj : ValueId, index : Int, value : ValueId) -> Instr {
  instr_of(InstrKind::EnumPayloadSet(object=obj, index~, value~))
}
pub fn instr_error_new(
  result : ValueId,
  type_id : TypeId,
  code : ValueId,
  message : ValueId,
  payload : ValueId,
) -> Instr {
  instr_of(InstrKind::ErrorNew(result~, type_id~, code~, message~, payload~))
}
pub fn instr_error_type_id(result : ValueId, err : ValueId) -> Instr {
  instr_of(InstrKind::ErrorTypeId(result~, error=err))
}
pub fn instr_error_code(result : ValueId, err : ValueId) -> Instr {
  instr_of(InstrKind::ErrorCode(result~, error=err))
}
pub fn instr_error_message(result : ValueId, err : ValueId) -> Instr {
  instr_of(InstrKind::ErrorMessage(result~, error=err))
}
pub fn instr_error_payload(result : ValueId, err : ValueId) -> Instr {
  instr_of(InstrKind::ErrorPayload(result~, error=err))
}
pub fn instr_closure_new(result : ValueId, func : FunctionId, env : ValueId) -> Instr {
  instr_of(InstrKind::ClosureNew(result~, func~, env~))
}
pub fn instr_closure_entry(result : ValueId, closure : ValueId) -> Instr {
  instr_of(InstrKind::ClosureEntry(result~, closure~))
}
pub fn instr_closure_env(result : ValueId, closure : ValueId) -> Instr {
  instr_of(InstrKind::ClosureEnv(result~, closure~))
}
pub fn instr_call(func : FunctionId, args : Array[ValueId], result : ValueId) -> Instr {
  instr_of(InstrKind::Call(result=optional_result_id(result), func~, args~))
}
pub fn instr_call_indirect(callee : ValueId, args : Array[ValueId], result : ValueId) -> Instr {
  instr_of(
    InstrKind::CallIndirect(result=optional_result_id(result), callee~, args~),
  )
}
pub fn instr_tail_call(func : FunctionId, args : Array[ValueId]) -> Instr {
  instr_of(InstrKind::TailCall(func~, args~))
}
pub fn instr_call_external(
  external : ExternalId,
  args : Array[ValueId],
  result : ValueId,
) -> Instr {
  instr_of(
    InstrKind::CallExternal(
      result=optional_result_id(result),
      external~,
      args~,
    ),
  )
}
pub fn instr_syscall(number : ValueId, args : Array[ValueId], result : ValueId) -> Instr {
  instr_of(
    InstrKind::Syscall(result=optional_result_id(result), number~, args~),
  )
}
pub fn instr_platform_prim(
  result : ValueId,
  intrinsic : PlatformPrimitive,
  target : FunctionId,
  args : Array[ValueId],
) -> Instr {
  instr_of(
    InstrKind::PlatformPrim(
      result=optional_result_id(result),
      intrinsic~,
      target~,
      args~,
    ),
  )
}
pub fn instr_jump(target : BlockId, args : Array[ValueId]) -> Instr {
  instr_of(InstrKind::Jump(target=branch_target(target, args)))
}
pub fn instr_cond_jump(
  cond : ValueId,
  then_block : BlockId,
  then_args : Array[ValueId],
  else_block : BlockId,
  else_args : Array[ValueId],
) -> Instr {
  instr_of(
    InstrKind::CondJump(
      cond~,
      then_target=branch_target(then_block, then_args),
      else_target=branch_target(else_block, else_args),
    ),
  )
}
pub fn instr_switch(
  scrutinee : ValueId,
  cases : Array[SwitchCase],
) -> Instr {
  instr_of(InstrKind::Switch(scrutinee~, cases~))
}
pub fn instr_return(value : ValueId) -> Instr {
  instr_of(InstrKind::Return(value=Some(value)))
}
pub fn instr_return_unit() -> Instr {
  instr_of(InstrKind::Return(value=None))
}
pub fn instr_call_fallible(func : FunctionId, args : Array[ValueId], result : ValueId) -> Instr {
  instr_of(InstrKind::CallFallible(result~, func~, args~))
}
pub fn instr_branch_error(
  error_value : ValueId,
  ok_block : BlockId,
  err_block : BlockId,
) -> Instr {
  instr_of(InstrKind::BranchError(error=error_value, ok_block~, err_block~))
}
pub fn instr_new_error_result(result : ValueId, ok : ValueId, err : ValueId) -> Instr {
  instr_of(InstrKind::NewErrorResult(result~, ok~, error=err))
}
pub fn instr_unwrap_normal(result : ValueId, er : ValueId) -> Instr {
  instr_of(InstrKind::UnwrapNormal(result~, error_result=er))
}
pub fn instr_get_error(result : ValueId, er : ValueId) -> Instr {
  instr_of(InstrKind::GetError(result~, error_result=er))
}
pub fn instr_raise(error_value : ValueId) -> Instr {
  instr_of(InstrKind::Raise(error=error_value))
}
pub fn instr_return_error(error_value : ValueId) -> Instr {
  instr_of(InstrKind::ReturnError(value=error_value))
}
pub fn instr_unreachable() -> Instr {
  instr_of(InstrKind::Unreachable)
}
pub fn instr_ref_inc(value : ValueId) -> Instr {
  instr_of(InstrKind::RefInc(value~))
}
pub fn instr_ref_dec(value : ValueId) -> Instr {
  instr_of(InstrKind::RefDec(value~))
}
pub fn instr_ref_replace(slot : SlotId, value : ValueId) -> Instr {
  instr_of(InstrKind::RefReplace(slot~, value~))
}
pub fn instr_safepoint(kind : SafepointKind, live_slots : Array[SlotId]) -> Instr {
  instr_of(InstrKind::Safepoint(kind~, live_slots~))
}
pub fn instr_root_push(value : ValueId) -> Instr {
  instr_of(InstrKind::RootPush(value~))
}
pub fn instr_root_pop(value : ValueId) -> Instr {
  instr_of(InstrKind::RootPop(value~))
}
pub fn instr_mem_barrier() -> Instr {
  instr_of(InstrKind::MemBarrier)
}
pub fn instr_port_read(result : ValueId, port : ValueId, width : MemWidth) -> Instr {
  instr_of(InstrKind::PortRead(result~, port~, width~))
}
pub fn instr_port_write(port : ValueId, value : ValueId, width : MemWidth) -> Instr {
  instr_of(InstrKind::PortWrite(port~, value~, width~))
}
pub fn instr_cleanup_push(action : CleanupId) -> Instr {
  instr_of(InstrKind::CleanupPush(action~))
}
pub fn instr_cleanup_pop() -> Instr {
  instr_of(InstrKind::CleanupPop)
}
pub fn instr_cleanup_exit_to(depth : Int) -> Instr {
  instr_of(InstrKind::CleanupExitTo(depth~))
}
