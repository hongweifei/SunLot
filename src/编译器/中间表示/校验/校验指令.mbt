/// 单条指令校验分派：对每种指令种类进行穷尽校验。

fn check_instr(
  module : Module,
  func : Function,
  instr : Instr,
  msg : String,
) -> Unit raise ValidationError {
  match instr.kind {
    ConstInt(result~, ..) => check_const_int(func, result, msg)
    ConstFloat(result~, ..) => check_const_float(func, result, msg)
    ConstBool(result~, ..) => require_result(func, result, TBool, msg)
    ConstChar(result~, value~) => check_const_char(func, result, value, msg)
    ConstText(result~, index~) =>
      check_const_pool_entry(module, func, result, index, TText, "文本", msg)
    ConstBytes(result~, index~) =>
      check_const_pool_entry(module, func, result, index, TBytes, "字节串", msg)
    ConstTable(result~, index~) =>
      check_const_table(module, func, result, index, msg)
    GetGlobal(result~, global~) =>
      check_get_global(module, func, result, global, msg)
    SetGlobal(global~, value~) =>
      check_set_global(module, func, global, value, msg)
    GlobalAddr(result~, global~) =>
      check_global_addr(module, func, result, global, msg)
    SlotRead(result~, slot~) => check_slot_read(func, result, slot, msg)
    SlotWrite(slot~, value~) => check_slot_write(func, slot, value, msg)
    SlotAddr(result~, slot~) => check_slot_addr(func, result, slot, msg)
    FuncAddr(result~, func=target) =>
      check_func_addr(module, func, result, target, msg)
    IntBin(result~, lhs~, rhs~, ..) =>
      check_int_binary(func, result, lhs, rhs, msg)
    IntNeg(result~, src~) => check_int_neg(func, result, src, msg)
    IntCmp(result~, lhs~, rhs~, ..) =>
      check_int_compare(func, result, lhs, rhs, msg)
    Convert(op~, result~, src~) =>
      check_conversion(func, op, result, src, msg)
    BoolNot(result~, src~) => check_bool_not(func, result, src, msg)
    BoolBin(result~, lhs~, rhs~, ..) =>
      check_bool_binary(func, result, lhs, rhs, msg)
    FloatBin(result~, lhs~, rhs~, ..) =>
      check_float_binary(func, result, lhs, rhs, msg)
    FloatNeg(result~, src~) => check_float_neg(func, result, src, msg)
    FloatCmp(result~, lhs~, rhs~, ..) =>
      check_float_compare(func, result, lhs, rhs, msg)
    VectorMake(result~, low~, high~) =>
      check_vector_make(func, result, low, high, msg)
    VectorSplat(result~, value~, shape~) =>
      check_vector_splat(func, result, value, shape, msg)
    VectorHalfExtract(result~, vector~, half~) =>
      check_vector_half_extract(func, result, vector, half, msg)
    RefCellNew(result~, value~) =>
      check_ref_cell_new(func, result, value, msg)
    RefCellGet(result~, cell~) => check_ref_cell_get(func, result, cell, msg)
    RefCellSet(cell~, value~) => check_ref_cell_set(func, cell, value, msg)
    RefIsNull(result~, value~) | RefNonNull(result~, value~) =>
      check_ref_null(func, result, value, msg)
    PtrOffset(result~, ptr~, offset~) =>
      check_ptr_offset(func, result, ptr, offset, msg)
    MemLoad(result~, addr~, width~, ..) =>
      check_mem_load(module.layout, func, result, addr, width, msg)
    MemStore(addr~, value~, width~) =>
      check_mem_store(module.layout, func, addr, value, width, msg)
    MemCopy(dst~, src~, len~) => check_mem_copy(func, dst, src, len, msg)
    MemZero(dst~, len~) => check_mem_zero(func, dst, len, msg)
    AddrOf(result~, slot~) => check_addr_of(func, result, slot, msg)
    Deref(result~, ptr~) => check_deref(func, result, ptr, msg)
    Alloc(result~, type_id~) => check_alloc(module, func, result, type_id, msg)
    ObjectTypeId(result~, object~) =>
      check_object_type_id(func, result, object, msg)
    StructNew(result~, type_id~, fields~) =>
      check_struct_new(module, func, result, type_id, fields, msg)
    StructGet(result~, object~, field~) =>
      check_struct_get(module, func, result, object, field, msg)
    StructSet(object~, field~, value~) =>
      check_struct_set(module, func, object, field, value, msg)
    ArrayNew(result~, len~) => check_array_new(func, result, len, msg)
    ArrayGet(result~, array~, index~) =>
      check_array_get(func, result, array, index, msg)
    ArraySet(array~, index~, value~) =>
      check_array_set(func, array, index, value, msg)
    ArrayLen(result~, array~) => check_array_len(func, result, array, msg)
    ArrayGrow(array~, capacity~) =>
      check_array_grow(func, array, capacity, msg)
    FixedArrayNew(result~, len~) =>
      check_fixed_array_new(func, result, len, msg)
    FixedArrayGet(result~, array~, index~) =>
      check_fixed_array_get(func, result, array, index, msg)
    FixedArraySet(array~, index~, value~) =>
      check_fixed_array_set(func, array, index, value, msg)
    FixedArrayLen(result~, array~) =>
      check_fixed_array_len(func, result, array, msg)
    StringNew(result~, len~) => check_string_new(func, result, len, msg)
    TextLen(result~, text~) => check_text_len(func, result, text, msg)
    TextCodeUnitAt(result~, text~, index~) =>
      check_text_code_unit_at(func, result, text, index, msg)
    TextConcat(result~, left~, right~) =>
      check_text_concat(func, result, left, right, msg)
    TextSlice(result~, text~, start~, len~) =>
      check_text_slice(func, result, text, start, len, msg)
    BytesNew(result~, len~) => check_bytes_new(func, result, len, msg)
    BytesLen(result~, bytes~) => check_bytes_len(func, result, bytes, msg)
    BytesByteAt(result~, bytes~, index~) =>
      check_bytes_byte_at(func, result, bytes, index, msg)
    TableNew(result~, len~) => check_table_new(func, result, len, msg)
    TableGet(result~, table~, key~) =>
      check_table_get(func, result, table, key, msg)
    TableContains(result~, table~, key~) =>
      check_table_contains(func, result, table, key, msg)
    MapNew(result~, capacity~) => check_map_new(func, result, capacity, msg)
    MapGet(result~, map~, key~) => check_map_get(func, result, map, key, msg)
    MapSet(map~, key~, value~) => check_map_set(func, map, key, value, msg)
    MapRemove(map~, key~) => check_map_remove(func, map, key, msg)
    MapLen(result~, map~) => check_map_len(func, result, map, msg)
    MapIter(result~, map~) => check_map_iter(func, result, map, msg)
    TupleNew(result~, elems~) => check_tuple_new(func, result, elems, msg)
    TupleGet(result~, tuple~, index~) =>
      check_tuple_get(func, result, tuple, index, msg)
    TupleLen(result~, tuple~) => check_tuple_len(func, result, tuple, msg)
    EnumNew(result~, type_id~, tag~, payload~) =>
      check_enum_new(module, func, result, type_id, tag, payload, msg)
    EnumTag(result~, value~) => check_enum_tag(module, func, result, value, msg)
    EnumPayload(result~, value~, index~) =>
      check_enum_payload(module, func, result, value, index, msg)
    EnumPayloadSet(object~, index~, value~) =>
      check_enum_payload_set(module, func, object, index, value, msg)
    ErrorNew(result~, code~, message~, payload~) =>
      check_error_new(module, func, result, code, message, payload, msg)
    ErrorTypeId(result~, error~) =>
      check_error_type_id(func, result, error, msg)
    ErrorMessage(result~, error~) =>
      check_error_message(func, result, error, msg)
    ErrorPayload(result~, error~) =>
      check_error_payload(module, func, result, error, msg)
    ClosureNew(result~, func=target, env~) =>
      check_closure_new(module, func, result, target, env, msg)
    ClosureEntry(result~, closure~) | ClosureEnv(result~, closure~) =>
      check_closure_field(func, result, closure, msg)
    Call(result~, func=target, args~) =>
      check_call(module, func, result, target, args, msg)
    CallIndirect(result~, callee~, args~) =>
      check_call_indirect(func, result, callee, args, msg)
    TailCall(func=target, args~) =>
      check_tail_call(module, func, target, args, msg)
    CallExternal(result~, external~, args~) =>
      check_call_external(module, func, result, external, args, msg)
    Syscall(result~, number~, args~) =>
      check_syscall(func, result, number, args, msg)
    PlatformPrim(result~, name~, args~) =>
      check_platform_prim(module, func, result, name, args, msg)
    Jump(target~) => check_jump(func, target, msg)
    CondJump(cond~, then_target~, else_target~) =>
      check_cond_jump(func, cond, then_target, else_target, msg)
    Switch(scrutinee~, cases~) => check_switch(func, scrutinee, cases, msg)
    Return(value~) => check_return(func, value, msg)
    CallFallible(result~, func=target, args~) =>
      check_call_fallible(module, func, result, target, args, msg)
    BranchError(error~, ok_block~, err_block~) =>
      check_branch_error(func, error, ok_block, err_block, msg)
    NewErrorResult(result~, ok~, error~) =>
      check_new_error_result(func, result, ok, error, msg)
    UnwrapNormal(result~, error_result~) =>
      check_unwrap_normal(func, result, error_result, msg)
    GetError(result~, error_result~) =>
      check_get_error(func, result, error_result, msg)
    Raise(error~) => check_raise(func, error, msg)
    ReturnError(value~) => check_return_error(func, value, msg)
    Unreachable => ()
    RefInc(value~) | RefDec(value~) => check_ref_count_op(func, value, msg)
    RefReplace(slot~, value~) => check_ref_replace(func, slot, value, msg)
    Safepoint(kind~, live_slots~) =>
      check_safepoint(func, kind, live_slots, msg)
    RootPush(value~) | RootPop(value~) => check_ref_count_op(func, value, msg)
    MemBarrier => ()
    CleanupPush(action~) => check_cleanup_push(func, action, msg)
    CleanupPop => ()
    CleanupExitTo(depth~) => check_cleanup_exit_to(depth, msg)
  }
}
