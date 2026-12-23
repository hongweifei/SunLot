/// SunLot 中间表示指令构造器。

pub fn instr_const_int(result : Int, value : Int64) -> Instr {
  instr_of(InstrKind::ConstInt(result~, value~))
}

pub fn instr_const_float(result : Int, value : Double) -> Instr {
  instr_of(InstrKind::ConstFloat(result~, value~))
}

pub fn instr_const_bool(result : Int, value : Bool) -> Instr {
  instr_of(InstrKind::ConstBool(result~, value~))
}

pub fn instr_const_char(result : Int, value : Int) -> Instr {
  instr_of(InstrKind::ConstChar(result~, value~))
}

pub fn instr_const_text(result : Int, index : Int) -> Instr {
  instr_of(InstrKind::ConstText(result~, index~))
}

pub fn instr_const_bytes(result : Int, index : Int) -> Instr {
  instr_of(InstrKind::ConstBytes(result~, index~))
}

pub fn instr_const_table(result : Int, index : Int) -> Instr {
  instr_of(InstrKind::ConstTable(result~, index~))
}

pub fn instr_get_global(result : Int, global : Int) -> Instr {
  instr_of(InstrKind::GetGlobal(result~, global~))
}

pub fn instr_set_global(global : Int, value : Int) -> Instr {
  instr_of(InstrKind::SetGlobal(global~, value~))
}

pub fn instr_global_addr(result : Int, global : Int) -> Instr {
  instr_of(InstrKind::GlobalAddr(result~, global~))
}

pub fn instr_slot_read(result : Int, slot : Int) -> Instr {
  instr_of(InstrKind::SlotRead(result~, slot~))
}

pub fn instr_slot_write(slot : Int, value : Int) -> Instr {
  instr_of(InstrKind::SlotWrite(slot~, value~))
}

pub fn instr_slot_addr(result : Int, slot : Int) -> Instr {
  instr_of(InstrKind::SlotAddr(result~, slot~))
}

pub fn instr_func_addr(result : Int, func : Int) -> Instr {
  instr_of(InstrKind::FuncAddr(result~, func~))
}

pub fn instr_int_bin(
  op : IntBinOp,
  result : Int,
  lhs : Int,
  rhs : Int,
) -> Instr {
  instr_of(InstrKind::IntBin(op~, result~, lhs~, rhs~))
}

pub fn instr_int_neg(result : Int, src : Int) -> Instr {
  instr_of(InstrKind::IntNeg(result~, src~))
}

pub fn instr_int_cmp(pred : Pred, result : Int, lhs : Int, rhs : Int) -> Instr {
  instr_of(InstrKind::IntCmp(pred~, result~, lhs~, rhs~))
}

pub fn instr_bool_bin(
  op : BoolBinOp,
  result : Int,
  lhs : Int,
  rhs : Int,
) -> Instr {
  instr_of(InstrKind::BoolBin(op~, result~, lhs~, rhs~))
}

pub fn instr_bool_not(result : Int, src : Int) -> Instr {
  instr_of(InstrKind::BoolNot(result~, src~))
}

pub fn instr_float_bin(
  op : FloatBinOp,
  result : Int,
  lhs : Int,
  rhs : Int,
) -> Instr {
  instr_of(InstrKind::FloatBin(op~, result~, lhs~, rhs~))
}

pub fn instr_float_neg(result : Int, src : Int) -> Instr {
  instr_of(InstrKind::FloatNeg(result~, src~))
}

pub fn instr_float_cmp(pred : Pred, result : Int, lhs : Int, rhs : Int) -> Instr {
  instr_of(InstrKind::FloatCmp(pred~, result~, lhs~, rhs~))
}

pub fn instr_convert(op : ConvertOp, result : Int, src : Int) -> Instr {
  instr_of(InstrKind::Convert(op~, result~, src~))
}

pub fn instr_vector_make(result : Int, low : Int, high : Int) -> Instr {
  instr_of(InstrKind::VectorMake(result~, low~, high~))
}

pub fn instr_vector_splat(result : Int, value : Int, shape : VecShape) -> Instr {
  instr_of(InstrKind::VectorSplat(result~, value~, shape~))
}

pub fn instr_vector_half_extract(
  result : Int,
  vector : Int,
  half : VectorHalf,
) -> Instr {
  instr_of(InstrKind::VectorHalfExtract(result~, vector~, half~))
}

pub fn instr_ref_cell_new(result : Int, value : Int) -> Instr {
  instr_of(InstrKind::RefCellNew(result~, value~))
}

pub fn instr_ref_cell_get(result : Int, cell : Int) -> Instr {
  instr_of(InstrKind::RefCellGet(result~, cell~))
}

pub fn instr_ref_cell_set(cell : Int, value : Int) -> Instr {
  instr_of(InstrKind::RefCellSet(cell~, value~))
}

pub fn instr_ref_is_null(result : Int, value : Int) -> Instr {
  instr_of(InstrKind::RefIsNull(result~, value~))
}

pub fn instr_ref_non_null(result : Int, value : Int) -> Instr {
  instr_of(InstrKind::RefNonNull(result~, value~))
}

pub fn instr_ptr_offset(result : Int, ptr : Int, offset : Int) -> Instr {
  instr_of(InstrKind::PtrOffset(result~, ptr~, offset~))
}

pub fn instr_mem_load(
  result : Int,
  addr : Int,
  width : MemWidth,
  signed : Bool,
) -> Instr {
  instr_of(InstrKind::MemLoad(result~, addr~, width~, signed~))
}

pub fn instr_mem_store(addr : Int, value : Int, width : MemWidth) -> Instr {
  instr_of(InstrKind::MemStore(addr~, value~, width~))
}

pub fn instr_mem_copy(dst : Int, src : Int, len : Int) -> Instr {
  instr_of(InstrKind::MemCopy(dst~, src~, len~))
}

pub fn instr_mem_zero(dst : Int, len : Int) -> Instr {
  instr_of(InstrKind::MemZero(dst~, len~))
}

pub fn instr_addr_of(result : Int, slot : Int) -> Instr {
  instr_of(InstrKind::AddrOf(result~, slot~))
}

pub fn instr_deref(result : Int, ptr : Int) -> Instr {
  instr_of(InstrKind::Deref(result~, ptr~))
}

pub fn instr_alloc(result : Int, type_id : TypeId) -> Instr {
  instr_of(InstrKind::Alloc(result~, type_id~))
}

pub fn instr_object_type_id(result : Int, obj : Int) -> Instr {
  instr_of(InstrKind::ObjectTypeId(result~, object=obj))
}

pub fn instr_struct_new(result : Int, type_id : TypeId, fields : Array[Int]) -> Instr {
  instr_of(InstrKind::StructNew(result~, type_id~, fields~))
}

pub fn instr_struct_get(result : Int, obj : Int, field : Int) -> Instr {
  instr_of(InstrKind::StructGet(result~, object=obj, field~))
}

pub fn instr_struct_set(obj : Int, field : Int, value : Int) -> Instr {
  instr_of(InstrKind::StructSet(object=obj, field~, value~))
}

pub fn instr_array_new(result : Int, len : Int) -> Instr {
  instr_of(InstrKind::ArrayNew(result~, len~))
}

pub fn instr_array_get(result : Int, arr : Int, index : Int) -> Instr {
  instr_of(InstrKind::ArrayGet(result~, array=arr, index~))
}

pub fn instr_array_set(arr : Int, index : Int, value : Int) -> Instr {
  instr_of(InstrKind::ArraySet(array=arr, index~, value~))
}

pub fn instr_array_len(result : Int, arr : Int) -> Instr {
  instr_of(InstrKind::ArrayLen(result~, array=arr))
}

pub fn instr_array_grow(arr : Int, capacity : Int) -> Instr {
  instr_of(InstrKind::ArrayGrow(array=arr, capacity~))
}

pub fn instr_fixed_array_new(result : Int, len : Int) -> Instr {
  instr_of(InstrKind::FixedArrayNew(result~, len~))
}

pub fn instr_fixed_array_get(result : Int, arr : Int, index : Int) -> Instr {
  instr_of(InstrKind::FixedArrayGet(result~, array=arr, index~))
}

pub fn instr_fixed_array_set(arr : Int, index : Int, value : Int) -> Instr {
  instr_of(InstrKind::FixedArraySet(array=arr, index~, value~))
}

pub fn instr_fixed_array_len(result : Int, arr : Int) -> Instr {
  instr_of(InstrKind::FixedArrayLen(result~, array=arr))
}

pub fn instr_string_new(result : Int, len : Int) -> Instr {
  instr_of(InstrKind::StringNew(result~, len~))
}

pub fn instr_text_len(result : Int, text : Int) -> Instr {
  instr_of(InstrKind::TextLen(result~, text~))
}

pub fn instr_text_code_unit_at(result : Int, text : Int, index : Int) -> Instr {
  instr_of(InstrKind::TextCodeUnitAt(result~, text~, index~))
}

pub fn instr_text_concat(result : Int, left : Int, right : Int) -> Instr {
  instr_of(InstrKind::TextConcat(result~, left~, right~))
}

pub fn instr_text_slice(result : Int, text : Int, start : Int, len : Int) -> Instr {
  instr_of(InstrKind::TextSlice(result~, text~, start~, len~))
}

pub fn instr_bytes_new(result : Int, len : Int) -> Instr {
  instr_of(InstrKind::BytesNew(result~, len~))
}

pub fn instr_bytes_len(result : Int, bytes : Int) -> Instr {
  instr_of(InstrKind::BytesLen(result~, bytes~))
}

pub fn instr_bytes_byte_at(result : Int, bytes : Int, index : Int) -> Instr {
  instr_of(InstrKind::BytesByteAt(result~, bytes~, index~))
}

pub fn instr_table_new(result : Int, len : Int) -> Instr {
  instr_of(InstrKind::TableNew(result~, len~))
}

pub fn instr_table_get(result : Int, table : Int, key : Int) -> Instr {
  instr_of(InstrKind::TableGet(result~, table~, key~))
}

pub fn instr_table_contains(result : Int, table : Int, key : Int) -> Instr {
  instr_of(InstrKind::TableContains(result~, table~, key~))
}

pub fn instr_map_new(result : Int, capacity : Int) -> Instr {
  instr_of(InstrKind::MapNew(result~, capacity~))
}

pub fn instr_map_get(result : Int, map : Int, key : Int) -> Instr {
  instr_of(InstrKind::MapGet(result~, map~, key~))
}

pub fn instr_map_set(map : Int, key : Int, value : Int) -> Instr {
  instr_of(InstrKind::MapSet(map~, key~, value~))
}

pub fn instr_map_remove(map : Int, key : Int) -> Instr {
  instr_of(InstrKind::MapRemove(map~, key~))
}

pub fn instr_map_len(result : Int, map : Int) -> Instr {
  instr_of(InstrKind::MapLen(result~, map~))
}

pub fn instr_map_iter(result : Int, map : Int) -> Instr {
  instr_of(InstrKind::MapIter(result~, map~))
}

pub fn instr_tuple_new(result : Int, elems : Array[Int]) -> Instr {
  instr_of(InstrKind::TupleNew(result~, elems~))
}

pub fn instr_tuple_get(result : Int, tuple : Int, index : Int) -> Instr {
  instr_of(InstrKind::TupleGet(result~, tuple~, index~))
}

pub fn instr_tuple_len(result : Int, tuple : Int) -> Instr {
  instr_of(InstrKind::TupleLen(result~, tuple~))
}

pub fn instr_enum_new(
  result : Int,
  type_id : TypeId,
  tag : Int,
  payload : Array[Int],
) -> Instr {
  instr_of(InstrKind::EnumNew(result~, type_id~, tag~, payload~))
}

pub fn instr_enum_tag(result : Int, value : Int) -> Instr {
  instr_of(InstrKind::EnumTag(result~, value~))
}

pub fn instr_enum_payload(result : Int, value : Int, index : Int) -> Instr {
  instr_of(InstrKind::EnumPayload(result~, value~, index~))
}

pub fn instr_enum_payload_set(obj : Int, index : Int, value : Int) -> Instr {
  instr_of(InstrKind::EnumPayloadSet(object=obj, index~, value~))
}

pub fn instr_error_new(
  result : Int,
  code : Int,
  message : Int,
  payload : Int,
) -> Instr {
  instr_of(InstrKind::ErrorNew(result~, code~, message~, payload~))
}

pub fn instr_error_type_id(result : Int, err : Int) -> Instr {
  instr_of(InstrKind::ErrorTypeId(result~, error=err))
}

pub fn instr_error_message(result : Int, err : Int) -> Instr {
  instr_of(InstrKind::ErrorMessage(result~, error=err))
}

pub fn instr_error_payload(result : Int, err : Int) -> Instr {
  instr_of(InstrKind::ErrorPayload(result~, error=err))
}

pub fn instr_closure_new(result : Int, func : Int, env : Int) -> Instr {
  instr_of(InstrKind::ClosureNew(result~, func~, env~))
}

pub fn instr_closure_entry(result : Int, closure : Int) -> Instr {
  instr_of(InstrKind::ClosureEntry(result~, closure~))
}

pub fn instr_closure_env(result : Int, closure : Int) -> Instr {
  instr_of(InstrKind::ClosureEnv(result~, closure~))
}

pub fn instr_call(func : Int, args : Array[Int], result : Int) -> Instr {
  instr_of(InstrKind::Call(result=optional_result_id(result), func~, args~))
}

pub fn instr_call_indirect(callee : Int, args : Array[Int], result : Int) -> Instr {
  instr_of(
    InstrKind::CallIndirect(result=optional_result_id(result), callee~, args~),
  )
}

pub fn instr_tail_call(func : Int, args : Array[Int]) -> Instr {
  instr_of(InstrKind::TailCall(func~, args~))
}

pub fn instr_call_external(
  external : Int,
  args : Array[Int],
  result : Int,
) -> Instr {
  instr_of(
    InstrKind::CallExternal(
      result=optional_result_id(result),
      external~,
      args~,
    ),
  )
}

pub fn instr_syscall(number : Int, args : Array[Int], result : Int) -> Instr {
  instr_of(
    InstrKind::Syscall(result=optional_result_id(result), number~, args~),
  )
}

pub fn instr_platform_prim(
  result : Int,
  name : String,
  args : Array[Int],
) -> Instr {
  instr_of(
    InstrKind::PlatformPrim(
      result=optional_result_id(result),
      name~,
      args~,
    ),
  )
}

pub fn instr_jump(target : Int, args : Array[Int]) -> Instr {
  instr_of(InstrKind::Jump(target=branch_target(target, args)))
}

pub fn instr_cond_jump(
  cond : Int,
  then_block : Int,
  then_args : Array[Int],
  else_block : Int,
  else_args : Array[Int],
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
  scrutinee : Int,
  cases : Array[SwitchCase],
) -> Instr {
  instr_of(InstrKind::Switch(scrutinee~, cases~))
}

pub fn instr_return(value : Int) -> Instr {
  instr_of(InstrKind::Return(value=Some(value)))
}

pub fn instr_return_unit() -> Instr {
  instr_of(InstrKind::Return(value=None))
}

pub fn instr_call_fallible(func : Int, args : Array[Int], result : Int) -> Instr {
  instr_of(InstrKind::CallFallible(result~, func~, args~))
}

pub fn instr_branch_error(
  error_value : Int,
  ok_block : Int,
  err_block : Int,
) -> Instr {
  instr_of(InstrKind::BranchError(error=error_value, ok_block~, err_block~))
}

pub fn instr_new_error_result(result : Int, ok : Int, err : Int) -> Instr {
  instr_of(InstrKind::NewErrorResult(result~, ok~, error=err))
}

pub fn instr_unwrap_normal(result : Int, er : Int) -> Instr {
  instr_of(InstrKind::UnwrapNormal(result~, error_result=er))
}

pub fn instr_get_error(result : Int, er : Int) -> Instr {
  instr_of(InstrKind::GetError(result~, error_result=er))
}

pub fn instr_raise(error_value : Int) -> Instr {
  instr_of(InstrKind::Raise(error=error_value))
}

pub fn instr_return_error(error_value : Int) -> Instr {
  instr_of(InstrKind::ReturnError(value=error_value))
}

pub fn instr_unreachable() -> Instr {
  instr_of(InstrKind::Unreachable)
}

pub fn instr_ref_inc(value : Int) -> Instr {
  instr_of(InstrKind::RefInc(value~))
}

pub fn instr_ref_dec(value : Int) -> Instr {
  instr_of(InstrKind::RefDec(value~))
}

pub fn instr_ref_replace(slot : Int, value : Int) -> Instr {
  instr_of(InstrKind::RefReplace(slot~, value~))
}

pub fn instr_safepoint(kind : String, live_slots : Array[Int]) -> Instr {
  instr_of(InstrKind::Safepoint(kind~, live_slots~))
}

pub fn instr_root_push(value : Int) -> Instr {
  instr_of(InstrKind::RootPush(value~))
}

pub fn instr_root_pop(value : Int) -> Instr {
  instr_of(InstrKind::RootPop(value~))
}

pub fn instr_mem_barrier() -> Instr {
  instr_of(InstrKind::MemBarrier)
}

pub fn instr_cleanup_push(action : Int) -> Instr {
  instr_of(InstrKind::CleanupPush(action~))
}

pub fn instr_cleanup_pop() -> Instr {
  instr_of(InstrKind::CleanupPop)
}

pub fn instr_cleanup_exit_to(depth : Int) -> Instr {
  instr_of(InstrKind::CleanupExitTo(depth~))
}
