pub fn instr_const_int(result : Int, value : Int64) -> Instr {
  { ..new_instr(ConstInt), result, int_value: value }
}

pub fn instr_const_float(result : Int, value : Double) -> Instr {
  { ..new_instr(ConstFloat), result, float_value: value }
}

pub fn instr_const_bool(result : Int, value : Bool) -> Instr {
  { ..new_instr(ConstBool), result, bool_value: value }
}

pub fn instr_const_char(result : Int, value : Int) -> Instr {
  { ..new_instr(ConstChar), result, char_value: value }
}

pub fn instr_const_text(result : Int, index : Int) -> Instr {
  { ..new_instr(ConstText), result, const_index: index }
}

pub fn instr_const_bytes(result : Int, index : Int) -> Instr {
  { ..new_instr(ConstBytes), result, const_index: index }
}

pub fn instr_const_table(result : Int, index : Int) -> Instr {
  { ..new_instr(ConstTable), result, const_index: index }
}

pub fn instr_get_global(result : Int, global : Int) -> Instr {
  { ..new_instr(GetGlobal), result, global }
}

pub fn instr_set_global(global : Int, value : Int) -> Instr {
  { ..new_instr(SetGlobal), operands: [value], global }
}

pub fn instr_global_addr(result : Int, global : Int) -> Instr {
  { ..new_instr(GlobalAddr), result, global }
}

pub fn instr_slot_read(result : Int, slot : Int) -> Instr {
  { ..new_instr(SlotRead), result, slot }
}

pub fn instr_slot_write(slot : Int, value : Int) -> Instr {
  { ..new_instr(SlotWrite), operands: [value], slot }
}

pub fn instr_slot_addr(result : Int, slot : Int) -> Instr {
  { ..new_instr(SlotAddr), result, slot }
}

pub fn instr_func_addr(result : Int, func : Int) -> Instr {
  { ..new_instr(FuncAddr), result, func_index: func }
}

pub fn instr_bin(op : Opcode, result : Int, lhs : Int, rhs : Int) -> Instr {
  { ..new_instr(op), result, operands: [lhs, rhs] }
}

pub fn instr_unary(op : Opcode, result : Int, src : Int) -> Instr {
  { ..new_instr(op), result, operands: [src] }
}

pub fn instr_int_cmp(pred : Pred, result : Int, lhs : Int, rhs : Int) -> Instr {
  { ..new_instr(IntCmp), result, operands: [lhs, rhs], pred }
}

pub fn instr_float_cmp(pred : Pred, result : Int, lhs : Int, rhs : Int) -> Instr {
  { ..new_instr(FloatCmp), result, operands: [lhs, rhs], pred }
}

pub fn instr_convert(
  op : Opcode,
  result : Int,
  src : Int,
  signed : Bool,
) -> Instr {
  { ..new_instr(op), result, operands: [src], signed }
}

pub fn instr_mem_load(
  result : Int,
  addr : Int,
  width : MemWidth,
  signed : Bool,
) -> Instr {
  { ..new_instr(MemLoad), result, operands: [addr], width, signed }
}

pub fn instr_mem_store(addr : Int, value : Int, width : MemWidth) -> Instr {
  { ..new_instr(MemStore), operands: [addr, value], width }
}

pub fn instr_mem_copy(dst : Int, src : Int, len : Int) -> Instr {
  { ..new_instr(MemCopy), operands: [dst, src, len] }
}

pub fn instr_mem_zero(dst : Int, len : Int) -> Instr {
  { ..new_instr(MemZero), operands: [dst, len] }
}

pub fn instr_alloc(result : Int, type_id : Int) -> Instr {
  { ..new_instr(Alloc), result, type_id }
}

pub fn instr_object_type_id(result : Int, obj : Int) -> Instr {
  { ..new_instr(ObjectTypeId), result, operands: [obj] }
}

pub fn instr_struct_get(result : Int, obj : Int, field : Int) -> Instr {
  { ..new_instr(StructGet), result, operands: [obj], field_index: field }
}

pub fn instr_struct_set(obj : Int, field : Int, value : Int) -> Instr {
  { ..new_instr(StructSet), operands: [obj, value], field_index: field }
}

pub fn instr_array_new(result : Int, len : Int) -> Instr {
  { ..new_instr(ArrayNew), result, operands: [len] }
}

pub fn instr_array_get(result : Int, arr : Int, index : Int) -> Instr {
  { ..new_instr(ArrayGet), result, operands: [arr, index] }
}

pub fn instr_array_set(arr : Int, index : Int, value : Int) -> Instr {
  { ..new_instr(ArraySet), operands: [arr, index, value] }
}

pub fn instr_array_len(result : Int, arr : Int) -> Instr {
  { ..new_instr(ArrayLen), result, operands: [arr] }
}

pub fn instr_fixed_array_get(result : Int, arr : Int, index : Int) -> Instr {
  { ..new_instr(FixedArrayGet), result, operands: [arr, index] }
}

pub fn instr_fixed_array_len(result : Int, arr : Int) -> Instr {
  { ..new_instr(FixedArrayLen), result, operands: [arr] }
}

pub fn instr_text_len(result : Int, text : Int) -> Instr {
  { ..new_instr(TextLen), result, operands: [text] }
}

pub fn instr_text_code_unit_at(result : Int, text : Int, index : Int) -> Instr {
  { ..new_instr(TextCodeUnitAt), result, operands: [text, index] }
}

pub fn instr_text_concat(result : Int, left : Int, right : Int) -> Instr {
  { ..new_instr(TextConcat), result, operands: [left, right] }
}

pub fn instr_text_slice(result : Int, text : Int, start : Int, len : Int) -> Instr {
  { ..new_instr(TextSlice), result, operands: [text, start, len] }
}

pub fn instr_enum_new(result : Int, type_id : Int, tag : Int, payload : Array[Int]) -> Instr {
  { ..new_instr(EnumNew), result, operands: payload, type_id, field_index: tag }
}

pub fn instr_enum_tag(result : Int, value : Int) -> Instr {
  { ..new_instr(EnumTag), result, operands: [value] }
}

pub fn instr_enum_payload(result : Int, value : Int, index : Int) -> Instr {
  { ..new_instr(EnumPayload), result, operands: [value], field_index: index }
}

pub fn instr_enum_payload_set(obj : Int, index : Int, value : Int) -> Instr {
  { ..new_instr(EnumPayloadSet), operands: [obj, value], field_index: index }
}

pub fn instr_error_new(
  result : Int,
  type_id : Int,
  message : Int,
  payload : Int,
) -> Instr {
  { ..new_instr(ErrorNew), result, operands: [message, payload], type_id }
}

pub fn instr_call(func : Int, args : Array[Int], result : Int) -> Instr {
  { ..new_instr(Call), result, operands: args, func_index: func }
}

pub fn instr_call_indirect(callee : Int, args : Array[Int], result : Int) -> Instr {
  let ops : Array[Int] = [callee]
  for a in args {
    ops.push(a)
  }
  { ..new_instr(CallIndirect), result, operands: ops }
}

pub fn instr_call_external(external : Int, args : Array[Int], result : Int) -> Instr {
  { ..new_instr(CallExternal), result, operands: args, external_index: external }
}

pub fn instr_syscall(number : Int, args : Array[Int], result : Int) -> Instr {
  let ops : Array[Int] = [number]
  for a in args {
    ops.push(a)
  }
  { ..new_instr(Syscall), result, operands: ops }
}

pub fn instr_jump(target : Int, args : Array[Int]) -> Instr {
  { ..new_instr(Jump), targets: [target], target_args: [args] }
}

pub fn instr_cond_jump(
  cond : Int,
  then_block : Int,
  then_args : Array[Int],
  else_block : Int,
  else_args : Array[Int],
) -> Instr {
  {
    ..new_instr(CondJump),
    operands: [cond],
    targets: [then_block, else_block],
    target_args: [then_args, else_args],
  }
}

pub fn instr_switch(scrutinee : Int, targets : Array[Int], args : Array[Array[Int]]) -> Instr {
  { ..new_instr(Switch), operands: [scrutinee], targets, target_args: args }
}

pub fn instr_return(value : Int) -> Instr {
  { ..new_instr(Return), operands: [value] }
}

pub fn instr_return_unit() -> Instr {
  new_instr(Return)
}

pub fn instr_branch_error(error_value : Int, ok_block : Int, err_block : Int) -> Instr {
  {
    ..new_instr(BranchError),
    operands: [error_value],
    targets: [ok_block, err_block],
  }
}

pub fn instr_raise(error_value : Int) -> Instr {
  { ..new_instr(Raise), operands: [error_value] }
}

pub fn instr_return_error(error_value : Int) -> Instr {
  { ..new_instr(ReturnError), operands: [error_value] }
}

pub fn instr_unreachable() -> Instr {
  new_instr(Unreachable)
}

pub fn instr_ref_inc(value : Int) -> Instr {
  { ..new_instr(RefInc), operands: [value] }
}

pub fn instr_ref_dec(value : Int) -> Instr {
  { ..new_instr(RefDec), operands: [value] }
}

pub fn instr_ref_replace(slot : Int, value : Int) -> Instr {
  { ..new_instr(RefReplace), operands: [value], slot }
}

pub fn instr_safepoint(kind : String, live_slots : Array[Int]) -> Instr {
  { ..new_instr(Safepoint), operands: live_slots, name: kind }
}

pub fn instr_root_push(value : Int) -> Instr {
  { ..new_instr(RootPush), operands: [value] }
}

pub fn instr_root_pop(value : Int) -> Instr {
  { ..new_instr(RootPop), operands: [value] }
}

pub fn instr_mem_barrier() -> Instr {
  new_instr(MemBarrier)
}

pub fn instr_cleanup_push(action : Int) -> Instr {
  { ..new_instr(CleanupPush), field_index: action }
}

pub fn instr_cleanup_pop() -> Instr {
  new_instr(CleanupPop)
}

pub fn instr_cleanup_exit_to(depth : Int) -> Instr {
  { ..new_instr(CleanupExitTo), field_index: depth }
}

/// 判断指令是否为终止指令。
