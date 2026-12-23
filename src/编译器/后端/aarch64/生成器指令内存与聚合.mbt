fn emit_instruction_memory(
  asm : Assembler,
  module : @ir.Module,
  func : @ir.Function,
  func_index : Int,
  value_offsets : Array[Int],
  slot_offsets : Array[Int],
  epilogue_label : String,
  instr : @ir.Instr,
  instr_index : Int,
  target : String,
  cleanup_stack : Array[Int],
) -> Unit {
  let op = instr.op
  match op {
    @ir.RefIsNull | @ir.RefNonNull => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.cmp_reg(9, 31)
      if op == @ir.RefIsNull {
        asm.cset_reg(9, CEq)
      } else {
        asm.cset_reg(9, CNe)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.RefToPtr | @ir.PtrToRef | @ir.PtrToInt | @ir.IntToPtr => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.PtrOffset => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.add_reg(9, 9, 10)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.MemLoad => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.load_mem(9, 9, instr.width, instr.signed)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.MemStore => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.store_mem(10, 9, instr.width)
    }
    @ir.MemCopy => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      load_value(asm, value_offsets, instr.operands[2], 11)
      let loop_label = block_label(func_index, 0) + "_复制环" + asm.pos().to_string()
      let done = block_label(func_index, 0) + "_复制完" + asm.pos().to_string()
      asm.define_label(loop_label)
      ignore(asm.cbz_placeholder(11, done))
      asm.load_mem(12, 10, @ir.W8, false)
      asm.store_mem(12, 9, @ir.W8)
      asm.add_imm(9, 9, 1)
      asm.add_imm(10, 10, 1)
      asm.sub_imm(11, 11, 1)
      ignore(asm.b_placeholder(loop_label))
      asm.define_label(done)
    }
    @ir.MemZero => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 11)
      asm.mov_imm64(12, 0UL)
      let loop_label = block_label(func_index, 0) + "_清零环" + asm.pos().to_string()
      let done = block_label(func_index, 0) + "_清零完" + asm.pos().to_string()
      asm.define_label(loop_label)
      ignore(asm.cbz_placeholder(11, done))
      asm.store_mem(12, 9, @ir.W8)
      asm.add_imm(9, 9, 1)
      asm.sub_imm(11, 11, 1)
      ignore(asm.b_placeholder(loop_label))
      asm.define_label(done)
    }
    @ir.TextLen | @ir.BytesLen | @ir.ArrayLen | @ir.FixedArrayLen => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.SEQUENCE_LENGTH_OFFSET)
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.TextCodeUnitAt => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.add_imm(9, 9, @ir.SEQUENCE_DATA_OFFSET)
      asm.add_reg_lsl(9, 9, 10, 1)
      asm.load_mem(9, 9, @ir.W16, false)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.BytesByteAt => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.add_imm(9, 9, @ir.SEQUENCE_DATA_OFFSET)
      asm.add_reg(9, 9, 10)
      asm.load_mem(9, 9, @ir.W8, false)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.StructGet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.STRUCT_DATA_OFFSET + instr.field_index * 8)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.StructSet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.STRUCT_DATA_OFFSET + instr.field_index * 8)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.str_u64(10, 9)
    }
    @ir.EnumPayloadSet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ENUM_PAYLOAD_OFFSET + instr.field_index * 8)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.str_u64(10, 9)
    }
    @ir.TupleGet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.TUPLE_DATA_OFFSET + instr.field_index * 8)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.TupleLen => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.TUPLE_LENGTH_OFFSET)
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ArrayGet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ARRAY_BUFFER_OFFSET)
      asm.ldr_u64(9, 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, @ir.BUFFER_DATA_OFFSET)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ArraySet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ARRAY_BUFFER_OFFSET)
      asm.ldr_u64(9, 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, @ir.BUFFER_DATA_OFFSET)
      load_value(asm, value_offsets, instr.operands[2], 12)
      asm.str_u64(12, 9)
    }
    @ir.FixedArrayGet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, @ir.SEQUENCE_DATA_OFFSET)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.FixedArraySet => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, @ir.SEQUENCE_DATA_OFFSET)
      load_value(asm, value_offsets, instr.operands[2], 12)
      asm.str_u64(12, 9)
    }
    @ir.EnumTag => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ENUM_TAG_OFFSET)
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.EnumPayload => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ENUM_PAYLOAD_OFFSET + instr.field_index * 8)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ErrorTypeId => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ERROR_TYPE_OFFSET)
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ErrorMessage => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ERROR_MESSAGE_OFFSET)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ErrorPayload => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.ERROR_PAYLOAD_OFFSET)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ClosureEntry => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.CLOSURE_ENTRY_OFFSET)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ClosureEnv => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.CLOSURE_ENV_OFFSET)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.AddrOf => {
      emit_addr_x29(asm, slot_offsets[instr.slot])
      store_value(asm, value_offsets, instr.result, 16)
    }
    @ir.Deref => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ObjectTypeId => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.TYPE_DESC_PTR_OFFSET)
      asm.ldr_u64(9, 9)
      let zero = block_label(func_index, 0) + "_类型空" + asm.pos().to_string()
      let done = block_label(func_index, 0) + "_类型完" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, zero))
      asm.ldr_u64(9, 9)
      ignore(asm.b_placeholder(done))
      asm.define_label(zero)
      asm.mov_imm64(9, 0UL)
      asm.define_label(done)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.Alloc => {
      if instr.type_id < 0 || instr.type_id >= module.types.length() {
        abort("AArch64 后端：分配指令类型编号越界。")
      }
      let desc = module.types[instr.type_id]
      let payload = if desc.size > @ir.OBJECT_HEADER_SIZE {
        desc.size - @ir.OBJECT_HEADER_SIZE
      } else {
        8
      }
      emit_alloc_const(asm, module, @ir.object_kind_code(desc.kind), payload.to_int64().reinterpret_as_uint64())
      store_value(asm, value_offsets, instr.result, 0)
    }
    @ir.StructNew => {
      let len = instr.operands.length()
      let payload = if len * 8 > 8 { len * 8 } else { 8 }
      emit_alloc_const(asm, module, 1UL, payload.to_int64().reinterpret_as_uint64())
      asm.mov_reg(9, 0)
      for i in 0..<len {
        load_value(asm, value_offsets, instr.operands[i], 10)
        asm.add_imm(16, 9, @ir.STRUCT_DATA_OFFSET + i * 8)
        asm.str_u64(10, 16)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.TupleNew => {
      let len = instr.operands.length()
      let payload = 8 + len * 8
      emit_alloc_const(asm, module, 2UL, payload.to_int64().reinterpret_as_uint64())
      asm.mov_reg(9, 0)
      asm.mov_imm64(10, len.to_int64().reinterpret_as_uint64())
      asm.add_imm(16, 9, @ir.TUPLE_LENGTH_OFFSET)
      asm.str_u64(10, 16)
      for i in 0..<len {
        load_value(asm, value_offsets, instr.operands[i], 10)
        asm.add_imm(16, 9, @ir.TUPLE_DATA_OFFSET + i * 8)
        asm.str_u64(10, 16)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.EnumNew => {
      let len = instr.operands.length()
      let payload = 8 + len * 8
      emit_alloc_const(asm, module, 3UL, payload.to_int64().reinterpret_as_uint64())
      asm.mov_reg(9, 0)
      asm.mov_imm64(10, instr.field_index.to_int64().reinterpret_as_uint64())
      asm.add_imm(16, 9, @ir.ENUM_TAG_OFFSET)
      asm.str_u64(10, 16)
      for i in 0..<len {
        load_value(asm, value_offsets, instr.operands[i], 10)
        asm.add_imm(16, 9, @ir.ENUM_PAYLOAD_OFFSET + i * 8)
        asm.str_u64(10, 16)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ClosureNew => {
      emit_alloc_const(asm, module, 12UL, 16UL)
      asm.mov_reg(9, 0)
      ignore(asm.mov_abs_placeholder(10, @backend.FAbs64, @backend.FFunc(instr.func_index), 0))
      asm.add_imm(16, 9, @ir.CLOSURE_ENTRY_OFFSET)
      asm.str_u64(10, 16)
      load_value(asm, value_offsets, instr.operands[0], 10)
      asm.add_imm(16, 9, @ir.CLOSURE_ENV_OFFSET)
      asm.str_u64(10, 16)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ArrayNew | @ir.FixedArrayNew | @ir.StringNew | @ir.BytesNew | @ir.TableNew | @ir.MapNew => {
      load_value(asm, value_offsets, instr.operands[0], 0)
      let name = match op {
        @ir.ArrayNew => "运行库_数组新建"
        @ir.FixedArrayNew => "运行库_定长数组新建"
        @ir.StringNew => "运行库_文本新建"
        @ir.BytesNew => "运行库_字节串新建"
        @ir.TableNew => "运行库_表新建"
        _ => "运行库_映射新建"
      }
      emit_call_runtime(asm, module, name)
      store_value(asm, value_offsets, instr.result, 0)
    }
    @ir.ArrayGrow => {
      load_value(asm, value_offsets, instr.operands[0], 0)
      load_value(asm, value_offsets, instr.operands[1], 1)
      emit_call_runtime(asm, module, "运行库_数组扩容")
    }
    @ir.TextConcat => {
      load_value(asm, value_offsets, instr.operands[0], 0)
      load_value(asm, value_offsets, instr.operands[1], 1)
      emit_call_runtime(asm, module, "运行库_文本连接")
      store_value(asm, value_offsets, instr.result, 0)
    }
    @ir.TextSlice => {
      load_value(asm, value_offsets, instr.operands[0], 0)
      load_value(asm, value_offsets, instr.operands[1], 1)
      load_value(asm, value_offsets, instr.operands[2], 2)
      emit_call_runtime(asm, module, "运行库_文本切片")
      store_value(asm, value_offsets, instr.result, 0)
    }
    @ir.TableGet | @ir.TableContains | @ir.MapGet | @ir.MapRemove | @ir.MapLen | @ir.MapIter => {
      load_value(asm, value_offsets, instr.operands[0], 0)
      if instr.operands.length() > 1 {
        load_value(asm, value_offsets, instr.operands[1], 1)
      }
      let name = match op {
        @ir.TableGet => "运行库_表取"
        @ir.TableContains => "运行库_表包含"
        @ir.MapGet => "运行库_映射取"
        @ir.MapRemove => "运行库_映射删"
        @ir.MapLen => "运行库_映射长度"
        _ => "运行库_映射迭代"
      }
      emit_call_runtime(asm, module, name)
      if instr.result >= 0 {
        store_value(asm, value_offsets, instr.result, 0)
      }
    }
    @ir.MapSet => {
      load_value(asm, value_offsets, instr.operands[0], 0)
      load_value(asm, value_offsets, instr.operands[1], 1)
      load_value(asm, value_offsets, instr.operands[2], 2)
      emit_call_runtime(asm, module, "运行库_映射置")
    }
    @ir.ErrorNew => {
      asm.mov_imm64(0, instr.type_id.to_int64().reinterpret_as_uint64())
      load_value(asm, value_offsets, instr.operands[0], 1)
      load_value(asm, value_offsets, instr.operands[1], 2)
      emit_call_runtime(asm, module, "运行库_错误新建")
      store_value(asm, value_offsets, instr.result, 0)
    }
    _ => emit_instruction_calls( asm, module, func, func_index, value_offsets, slot_offsets, epilogue_label, instr, instr_index, target, cleanup_stack)
  }
}
