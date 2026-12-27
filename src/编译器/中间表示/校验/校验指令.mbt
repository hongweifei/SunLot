/// 单条指令校验分派：对每种指令种类进行穷尽校验。
/// 强类型指令载荷在进入内部按下标运行的校验辅助前显式转换为经过校验的整数。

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

fn value_id_opt_to_int(value : ValueId?) -> Int? {
  match value {
    Some(found) => Some(found.to_int())
    None => None
  }
}

fn check_instr(
  module : Module,
  func : Function,
  instr : Instr,
  msg : String,
) -> Unit raise ValidationError {
  match instr.kind {
    ConstInt(result~, ..) => check_const_int(func, result.to_int(), msg)
    ConstFloat(result~, ..) => check_const_float(func, result.to_int(), msg)
    ConstBool(result~, ..) => require_result(func, result.to_int(), TBool, msg)
    ConstChar(result~, value~) => check_const_char(func, result.to_int(), value, msg)
    ConstText(result~, index~) =>
      check_const_pool_entry(module, func, result.to_int(), index.to_int(), TText, "文本", msg)
    ConstBytes(result~, index~) =>
      check_const_pool_entry(module, func, result.to_int(), index.to_int(), TBytes, "字节串", msg)
    ConstTable(result~, index~) =>
      check_const_table(module, func, result.to_int(), index.to_int(), msg)
    GetGlobal(result~, global~) =>
      check_get_global(module, func, result.to_int(), global.to_int(), msg)
    SetGlobal(global~, value~) =>
      check_set_global(module, func, global.to_int(), value.to_int(), msg)
    GlobalAddr(result~, global~) =>
      check_global_addr(module, func, result.to_int(), global.to_int(), msg)
    SlotRead(result~, slot~) =>
      check_slot_read(func, result.to_int(), slot.to_int(), msg)
    SlotWrite(slot~, value~) =>
      check_slot_write(func, slot.to_int(), value.to_int(), msg)
    SlotAddr(result~, slot~) =>
      check_slot_addr(func, result.to_int(), slot.to_int(), msg)
    FuncAddr(result~, func=target) =>
      check_func_addr(module, func, result.to_int(), target.to_int(), msg)
    IntBin(result~, lhs~, rhs~, ..) =>
      check_int_binary(func, result.to_int(), lhs.to_int(), rhs.to_int(), msg)
    IntNeg(result~, src~) =>
      check_int_neg(func, result.to_int(), src.to_int(), msg)
    IntCmp(result~, lhs~, rhs~, ..) =>
      check_int_compare(func, result.to_int(), lhs.to_int(), rhs.to_int(), msg)
    Convert(op~, result~, src~) =>
      check_conversion(func, op, result.to_int(), src.to_int(), msg)
    BoolNot(result~, src~) =>
      check_bool_not(func, result.to_int(), src.to_int(), msg)
    BoolBin(result~, lhs~, rhs~, ..) =>
      check_bool_binary(func, result.to_int(), lhs.to_int(), rhs.to_int(), msg)
    FloatBin(result~, lhs~, rhs~, ..) =>
      check_float_binary(func, result.to_int(), lhs.to_int(), rhs.to_int(), msg)
    FloatNeg(result~, src~) =>
      check_float_neg(func, result.to_int(), src.to_int(), msg)
    FloatCmp(result~, lhs~, rhs~, ..) =>
      check_float_compare(func, result.to_int(), lhs.to_int(), rhs.to_int(), msg)
    VectorMake(result~, low~, high~) =>
      check_vector_make(func, result.to_int(), low.to_int(), high.to_int(), msg)
    VectorSplat(result~, value~, shape~) =>
      check_vector_splat(func, result.to_int(), value.to_int(), shape, msg)
    VectorHalfExtract(result~, vector~, half~) =>
      check_vector_half_extract(func, result.to_int(), vector.to_int(), half, msg)
    VectorBinary(op~, result~, lhs~, rhs~, shape~) =>
      check_vector_binary(
        func, op, result.to_int(), lhs.to_int(), rhs.to_int(), shape, msg,
      )
    VectorUnary(op~, result~, src~, shape~) =>
      check_vector_unary(func, op, result.to_int(), src.to_int(), shape, msg)
    VectorShift(op~, result~, src~, amount~, shape~) =>
      check_vector_shift(
        func, op, result.to_int(), src.to_int(), amount, shape, msg,
      )
    VectorCompare(op~, result~, lhs~, rhs~, shape~) =>
      check_vector_compare(
        func, op, result.to_int(), lhs.to_int(), rhs.to_int(), shape, msg,
      )
    VectorReduce(op~, result~, src~, shape~) =>
      check_vector_reduce(func, op, result.to_int(), src.to_int(), shape, msg)
    VectorExtractLane(result~, vector~, shape~, lane~, signed~) =>
      check_vector_extract_lane(
        func, result.to_int(), vector.to_int(), shape, lane, signed, msg,
      )
    VectorReplaceLane(result~, vector~, value~, shape~, lane~) =>
      check_vector_replace_lane(
        func, result.to_int(), vector.to_int(), value.to_int(), shape, lane, msg,
      )
    VectorLoad(result~, addr~, shape~) =>
      check_vector_load(func, result.to_int(), addr.to_int(), shape, msg)
    VectorStore(addr~, vector~, shape~) =>
      check_vector_store(func, addr.to_int(), vector.to_int(), shape, msg)
    RefCellNew(result~, value~) =>
      check_ref_cell_new(func, result.to_int(), value.to_int(), msg)
    RefCellGet(result~, cell~) =>
      check_ref_cell_get(func, result.to_int(), cell.to_int(), msg)
    RefCellSet(cell~, value~) =>
      check_ref_cell_set(func, cell.to_int(), value.to_int(), msg)
    RefIsNull(result~, value~) | RefNonNull(result~, value~) =>
      check_ref_null(func, result.to_int(), value.to_int(), msg)
    PtrOffset(result~, ptr~, offset~) =>
      check_ptr_offset(func, result.to_int(), ptr.to_int(), offset.to_int(), msg)
    MemLoad(result~, addr~, width~, ..) =>
      check_mem_load(module.layout, func, result.to_int(), addr.to_int(), width, msg)
    MemStore(addr~, value~, width~) =>
      check_mem_store(module.layout, func, addr.to_int(), value.to_int(), width, msg)
    MemCopy(dst~, src~, len~) =>
      check_mem_copy(func, dst.to_int(), src.to_int(), len.to_int(), msg)
    MemZero(dst~, len~) =>
      check_mem_zero(func, dst.to_int(), len.to_int(), msg)
    AddrOf(result~, slot~) =>
      check_addr_of(func, result.to_int(), slot.to_int(), msg)
    Deref(result~, ptr~) =>
      check_deref(func, result.to_int(), ptr.to_int(), msg)
    Alloc(result~, type_id~) =>
      check_alloc(module, func, result.to_int(), type_id, msg)
    ObjectTypeId(result~, object~) =>
      check_object_type_id(func, result.to_int(), object.to_int(), msg)
    StructNew(result~, type_id~, fields~) =>
      check_struct_new(module, func, result.to_int(), type_id, value_ids_to_ints(fields), msg)
    StructGet(result~, object~, field~) =>
      check_struct_get(module, func, result.to_int(), object.to_int(), field, msg)
    StructSet(object~, field~, value~) =>
      check_struct_set(module, func, object.to_int(), field, value.to_int(), msg)
    ArrayNew(result~, len~) =>
      check_array_new(func, result.to_int(), len.to_int(), msg)
    ArrayGet(result~, array~, index~) =>
      check_array_get(func, result.to_int(), array.to_int(), index.to_int(), msg)
    ArraySet(array~, index~, value~) =>
      check_array_set(func, array.to_int(), index.to_int(), value.to_int(), msg)
    ArrayLen(result~, array~) =>
      check_array_len(func, result.to_int(), array.to_int(), msg)
    ArrayGrow(array~, capacity~) =>
      check_array_grow(func, array.to_int(), capacity.to_int(), msg)
    FixedArrayNew(result~, len~) =>
      check_fixed_array_new(func, result.to_int(), len.to_int(), msg)
    FixedArrayGet(result~, array~, index~) =>
      check_fixed_array_get(func, result.to_int(), array.to_int(), index.to_int(), msg)
    FixedArraySet(array~, index~, value~) =>
      check_fixed_array_set(func, array.to_int(), index.to_int(), value.to_int(), msg)
    FixedArrayLen(result~, array~) =>
      check_fixed_array_len(func, result.to_int(), array.to_int(), msg)
    StringNew(result~, len~) =>
      check_string_new(func, result.to_int(), len.to_int(), msg)
    TextLen(result~, text~) =>
      check_text_len(func, result.to_int(), text.to_int(), msg)
    TextCodeUnitAt(result~, text~, index~) =>
      check_text_code_unit_at(func, result.to_int(), text.to_int(), index.to_int(), msg)
    TextConcat(result~, left~, right~) =>
      check_text_concat(func, result.to_int(), left.to_int(), right.to_int(), msg)
    TextSlice(result~, text~, start~, len~) =>
      check_text_slice(func, result.to_int(), text.to_int(), start.to_int(), len.to_int(), msg)
    BytesNew(result~, len~) =>
      check_bytes_new(func, result.to_int(), len.to_int(), msg)
    BytesLen(result~, bytes~) =>
      check_bytes_len(func, result.to_int(), bytes.to_int(), msg)
    BytesByteAt(result~, bytes~, index~) =>
      check_bytes_byte_at(func, result.to_int(), bytes.to_int(), index.to_int(), msg)
    TableNew(result~, len~) =>
      check_table_new(func, result.to_int(), len.to_int(), msg)
    TableGet(result~, table~, key~) =>
      check_table_get(func, result.to_int(), table.to_int(), key.to_int(), msg)
    TableContains(result~, table~, key~) =>
      check_table_contains(func, result.to_int(), table.to_int(), key.to_int(), msg)
    MapNew(result~, capacity~) =>
      check_map_new(func, result.to_int(), capacity.to_int(), msg)
    MapGet(result~, map~, key~) =>
      check_map_get(func, result.to_int(), map.to_int(), key.to_int(), msg)
    MapSet(map~, key~, value~) =>
      check_map_set(func, map.to_int(), key.to_int(), value.to_int(), msg)
    MapRemove(map~, key~) =>
      check_map_remove(func, map.to_int(), key.to_int(), msg)
    MapLen(result~, map~) =>
      check_map_len(func, result.to_int(), map.to_int(), msg)
    MapIter(result~, map~) =>
      check_map_iter(func, result.to_int(), map.to_int(), msg)
    TupleNew(result~, elems~) =>
      check_tuple_new(func, result.to_int(), value_ids_to_ints(elems), msg)
    TupleGet(result~, tuple~, index~) =>
      check_tuple_get(func, result.to_int(), tuple.to_int(), index, msg)
    TupleLen(result~, tuple~) =>
      check_tuple_len(func, result.to_int(), tuple.to_int(), msg)
    EnumNew(result~, type_id~, tag~, payload~) =>
      check_enum_new(
        module, func, result.to_int(), type_id, tag,
        value_ids_to_ints(payload), msg,
      )
    EnumTag(result~, value~) =>
      check_enum_tag(module, func, result.to_int(), value.to_int(), msg)
    EnumPayload(result~, value~, index~) =>
      check_enum_payload(module, func, result.to_int(), value.to_int(), index, msg)
    EnumPayloadSet(object~, index~, value~) =>
      check_enum_payload_set(module, func, object.to_int(), index, value.to_int(), msg)
    ErrorNew(result~, type_id~, code~, message~, payload~) =>
      check_error_new(
        module, func, result.to_int(), type_id.to_int(), code.to_int(),
        message.to_int(), payload.to_int(), msg,
      )
    ErrorTypeId(result~, error~) =>
      check_error_type_id(func, result.to_int(), error.to_int(), msg)
    ErrorCode(result~, error~) =>
      check_error_code(func, result.to_int(), error.to_int(), msg)
    ErrorMessage(result~, error~) =>
      check_error_message(func, result.to_int(), error.to_int(), msg)
    ErrorPayload(result~, error~) =>
      check_error_payload(module, func, result.to_int(), error.to_int(), msg)
    ClosureNew(result~, func=target, env~) =>
      check_closure_new(module, func, result.to_int(), target.to_int(), env.to_int(), msg)
    ClosureEntry(result~, closure~) | ClosureEnv(result~, closure~) =>
      check_closure_field(func, result.to_int(), closure.to_int(), msg)
    Call(result~, func=target, args~) =>
      check_call(
        module, func, value_id_opt_to_int(result), target.to_int(),
        value_ids_to_ints(args), msg,
      )
    CallIndirect(result~, callee~, args~) =>
      check_call_indirect(
        func, value_id_opt_to_int(result), callee.to_int(),
        value_ids_to_ints(args), msg,
      )
    TailCall(func=target, args~) =>
      check_tail_call(
        module, func, target.to_int(), value_ids_to_ints(args), msg,
      )
    CallExternal(result~, external~, args~) =>
      check_call_external(
        module, func, value_id_opt_to_int(result), external.to_int(),
        value_ids_to_ints(args), msg,
      )
    Syscall(result~, number~, args~) =>
      check_syscall(
        func, value_id_opt_to_int(result), number.to_int(),
        value_ids_to_ints(args), msg,
      )
    PlatformPrim(result~, intrinsic~, target~, args~) =>
      check_platform_prim(
        module, func, value_id_opt_to_int(result), intrinsic, target,
        value_ids_to_ints(args), msg,
      )
    Jump(target~) => check_jump(func, target, msg)
    CondJump(cond~, then_target~, else_target~) =>
      check_cond_jump(func, cond.to_int(), then_target, else_target, msg)
    Switch(scrutinee~, cases~) =>
      check_switch(func, scrutinee.to_int(), cases, msg)
    Return(value~) => check_return(func, value_id_opt_to_int(value), msg)
    CallFallible(result~, func=target, args~) =>
      check_call_fallible(
        module, func, result.to_int(), target.to_int(),
        value_ids_to_ints(args), msg,
      )
    BranchError(error~, ok_block~, err_block~) =>
      check_branch_error(func, error.to_int(), ok_block, err_block, msg)
    NewErrorResult(result~, ok~, error~) =>
      check_new_error_result(func, result.to_int(), ok.to_int(), error.to_int(), msg)
    UnwrapNormal(result~, error_result~) =>
      check_unwrap_normal(func, result.to_int(), error_result.to_int(), msg)
    GetError(result~, error_result~) =>
      check_get_error(func, result.to_int(), error_result.to_int(), msg)
    Raise(error~) => check_raise(func, error.to_int(), msg)
    ReturnError(value~) => check_return_error(func, value.to_int(), msg)
    Unreachable => ()
    RefInc(value~) | RefDec(value~) =>
      check_ref_count_op(func, value.to_int(), msg)
    RefReplace(slot~, value~) =>
      check_ref_replace(func, slot.to_int(), value.to_int(), msg)
    Safepoint(kind~, live_slots~) =>
      check_safepoint(func, kind, slot_ids_to_ints(live_slots), msg)
    RootPush(value~) | RootPop(value~) =>
      check_ref_count_op(func, value.to_int(), msg)
    MemBarrier => ()
    PortRead(result~, port~, width~) =>
      check_port_read(module.layout, func, result.to_int(), port.to_int(), width, msg)
    PortWrite(port~, value~, width~) =>
      check_port_write(module.layout, func, port.to_int(), value.to_int(), width, msg)
    CleanupPush(action~) => check_cleanup_push(func, action.to_int(), msg)
    CleanupPop => ()
    CleanupExitTo(depth~) => check_cleanup_exit_to(depth, msg)
  }
}
