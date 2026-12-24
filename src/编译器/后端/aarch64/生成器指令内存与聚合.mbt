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
  match instr.kind {
    @ir.RefIsNull(result~, value~) | @ir.RefNonNull(result~, value~) => {
      load_value(asm, value_offsets, value, 9)
      asm.cmp_reg(9, 31)
      match instr.kind {
        @ir.RefIsNull(..) => asm.cset_reg(9, CEq)
        _ => asm.cset_reg(9, CNe)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.PtrOffset(result~, ptr~, offset~) => {
      load_value(asm, value_offsets, ptr, 9)
      load_value(asm, value_offsets, offset, 10)
      asm.add_reg(9, 9, 10)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.PortRead(..) | @ir.PortWrite(..) =>
      // AArch64 没有端口 I/O 指令；降级阶段已按目标架构拒绝端口内建调用，
      // 此处中止代表内部契约被绕过。
      abort("AArch64 后端：目标架构没有端口 I/O 指令。")
    @ir.MemBarrier => {
      // dmb ish：共享域内完整读写屏障（0xD5033BBF）。
      asm.emit_u32(0xD5033BBFU)
    }
    @ir.MemLoad(result~, addr~, width~, signed~) => {
      load_value(asm, value_offsets, addr, 9)
      asm.load_mem(9, 9, width, signed)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.MemStore(addr~, value~, width~) => {
      load_value(asm, value_offsets, addr, 9)
      load_value(asm, value_offsets, value, 10)
      asm.store_mem(10, 9, width)
    }
    @ir.MemCopy(dst~, src~, len~) => {
      load_value(asm, value_offsets, dst, 9)
      load_value(asm, value_offsets, src, 10)
      load_value(asm, value_offsets, len, 11)
      let loop_label = block_label(func_index, 0) + "_复制环" +
        asm.pos().to_string()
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
    @ir.MemZero(dst~, len~) => {
      load_value(asm, value_offsets, dst, 9)
      load_value(asm, value_offsets, len, 11)
      asm.mov_imm64(12, 0UL)
      let loop_label = block_label(func_index, 0) + "_清零环" +
        asm.pos().to_string()
      let done = block_label(func_index, 0) + "_清零完" + asm.pos().to_string()
      asm.define_label(loop_label)
      ignore(asm.cbz_placeholder(11, done))
      asm.store_mem(12, 9, @ir.W8)
      asm.add_imm(9, 9, 1)
      asm.sub_imm(11, 11, 1)
      ignore(asm.b_placeholder(loop_label))
      asm.define_label(done)
    }
    @ir.TextLen(result~, text~) | @ir.BytesLen(result~, bytes=text)
    | @ir.ArrayLen(result~, array=text)
    | @ir.FixedArrayLen(result~, array=text) => {
      load_value(asm, value_offsets, text, 9)
      asm.add_imm(9, 9, module.layout.sequence_length_offset())
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.TextCodeUnitAt(result~, text~, index~) => {
      load_value(asm, value_offsets, text, 9)
      load_value(asm, value_offsets, index, 10)
      asm.add_imm(9, 9, module.layout.sequence_data_offset())
      asm.add_reg_lsl(9, 9, 10, 1)
      asm.load_mem(9, 9, @ir.W16, false)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.BytesByteAt(result~, bytes~, index~) => {
      load_value(asm, value_offsets, bytes, 9)
      load_value(asm, value_offsets, index, 10)
      asm.add_imm(9, 9, module.layout.sequence_data_offset())
      asm.add_reg(9, 9, 10)
      asm.load_mem(9, 9, @ir.W8, false)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.StructGet(result~, object~, field~) => {
      load_value(asm, value_offsets, object, 9)
      asm.add_imm(
        9, 9,
        module.layout.struct_data_offset() + field * module.layout.word_bytes(),
      )
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.StructSet(object~, field~, value~) => {
      load_value(asm, value_offsets, object, 9)
      asm.add_imm(
        9, 9,
        module.layout.struct_data_offset() + field * module.layout.word_bytes(),
      )
      load_value(asm, value_offsets, value, 10)
      asm.str_u64(10, 9)
    }
    @ir.EnumPayloadSet(object~, index~, value~) => {
      load_value(asm, value_offsets, object, 9)
      asm.add_imm(
        9, 9,
        module.layout.enum_payload_offset() + index * module.layout.word_bytes(),
      )
      load_value(asm, value_offsets, value, 10)
      asm.str_u64(10, 9)
    }
    @ir.TupleGet(result~, tuple~, index~) => {
      load_value(asm, value_offsets, tuple, 9)
      asm.add_imm(
        9, 9,
        module.layout.tuple_data_offset() + index * module.layout.word_bytes(),
      )
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.TupleLen(result~, tuple~) => {
      load_value(asm, value_offsets, tuple, 9)
      asm.add_imm(9, 9, module.layout.tuple_length_offset())
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ArrayGet(result~, array~, index~) => {
      load_value(asm, value_offsets, array, 9)
      asm.add_imm(9, 9, module.layout.array_buffer_offset())
      asm.ldr_u64(9, 9)
      load_value(asm, value_offsets, index, 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, module.layout.buffer_data_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ArraySet(array~, index~, value~) => {
      load_value(asm, value_offsets, array, 9)
      asm.add_imm(9, 9, module.layout.array_buffer_offset())
      asm.ldr_u64(9, 9)
      load_value(asm, value_offsets, index, 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, module.layout.buffer_data_offset())
      load_value(asm, value_offsets, value, 12)
      asm.str_u64(12, 9)
    }
    @ir.FixedArrayGet(result~, array~, index~) => {
      load_value(asm, value_offsets, array, 9)
      load_value(asm, value_offsets, index, 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, module.layout.sequence_data_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.FixedArraySet(array~, index~, value~) => {
      load_value(asm, value_offsets, array, 9)
      load_value(asm, value_offsets, index, 10)
      asm.mov_imm64(11, 8UL)
      asm.mul_reg(10, 10, 11)
      asm.add_reg(9, 9, 10)
      asm.add_imm(9, 9, module.layout.sequence_data_offset())
      load_value(asm, value_offsets, value, 12)
      asm.str_u64(12, 9)
    }
    @ir.EnumTag(result~, value~) => {
      load_value(asm, value_offsets, value, 9)
      asm.add_imm(9, 9, module.layout.enum_tag_offset())
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.EnumPayload(result~, value~, index~) => {
      load_value(asm, value_offsets, value, 9)
      asm.add_imm(
        9, 9,
        module.layout.enum_payload_offset() + index * module.layout.word_bytes(),
      )
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ErrorTypeId(result~, error~) => {
      load_value(asm, value_offsets, error, 9)
      asm.add_imm(9, 9, module.layout.error_type_offset())
      asm.ldr_u64(9, 9)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ErrorCode(result~, error~) => {
      load_value(asm, value_offsets, error, 9)
      asm.add_imm(9, 9, module.layout.error_code_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ErrorMessage(result~, error~) => {
      load_value(asm, value_offsets, error, 9)
      asm.add_imm(9, 9, module.layout.error_message_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ErrorPayload(result~, error~) => {
      load_value(asm, value_offsets, error, 9)
      asm.add_imm(9, 9, module.layout.error_payload_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.RefCellNew(result~, value~) => {
      emit_alloc_const(
        asm,
        module,
        @ir.object_kind_code(@ir.KRefCell),
        module.layout.word_bytes().to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg(9, 0)
      load_value(asm, value_offsets, value, 10)
      asm.add_imm(16, 9, module.layout.payload_offset())
      asm.str_u64(10, 16)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.RefCellGet(result~, cell~) => {
      load_value(asm, value_offsets, cell, 9)
      asm.add_imm(9, 9, module.layout.payload_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.RefCellSet(cell~, value~) => {
      load_value(asm, value_offsets, cell, 9)
      asm.add_imm(9, 9, module.layout.payload_offset())
      load_value(asm, value_offsets, value, 10)
      asm.str_u64(10, 9)
    }
    @ir.ClosureEntry(result~, closure~) => {
      load_value(asm, value_offsets, closure, 9)
      asm.add_imm(9, 9, module.layout.closure_entry_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ClosureEnv(result~, closure~) => {
      load_value(asm, value_offsets, closure, 9)
      asm.add_imm(9, 9, module.layout.closure_env_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.AddrOf(result~, slot~) => {
      emit_addr_x29(asm, slot_offsets[slot.to_int()])
      store_value(asm, value_offsets, result, 16)
    }
    @ir.Deref(result~, ptr~) => {
      load_value(asm, value_offsets, ptr, 9)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ObjectTypeId(result~, object~) => {
      load_value(asm, value_offsets, object, 9)
      asm.add_imm(9, 9, module.layout.type_desc_offset())
      asm.ldr_u64(9, 9)
      let zero = block_label(func_index, 0) + "_类型空" + asm.pos().to_string()
      let done = block_label(func_index, 0) + "_类型完" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, zero))
      asm.ldr_u64(9, 9)
      ignore(asm.b_placeholder(done))
      asm.define_label(zero)
      asm.mov_imm64(9, 0UL)
      asm.define_label(done)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.Alloc(result~, type_id~) => {
      if type_id < 0 || type_id >= module.types.length() {
        abort("AArch64 后端：分配指令类型编号越界。")
      }
      let desc = module.types[type_id.to_int()]
      let payload = if desc.size > module.layout.object_header_size() {
        desc.size - module.layout.object_header_size()
      } else {
        module.layout.word_bytes()
      }
      emit_alloc_const(
        asm,
        module,
        @ir.object_kind_code(desc.kind),
        payload.to_int64().reinterpret_as_uint64(),
      )
      store_value(asm, value_offsets, result, 0)
    }
    @ir.StructNew(result~, type_id~, fields~) => {
      let len = fields.length()
      let word = module.layout.word_bytes()
      let payload = if len * word > word { len * word } else { word }
      emit_alloc_const(
        asm,
        module,
        1UL,
        payload.to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg(9, 0)
      for i in 0..<len {
        load_value(asm, value_offsets, fields[i], 10)
        asm.add_imm(
          16, 9,
          module.layout.struct_data_offset() + i * module.layout.word_bytes(),
        )
        asm.str_u64(10, 16)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.TupleNew(result~, elems~) => {
      let len = elems.length()
      let payload = module.layout.word_bytes() + len * module.layout.word_bytes()
      emit_alloc_const(
        asm,
        module,
        2UL,
        payload.to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg(9, 0)
      asm.mov_imm64(10, len.to_int64().reinterpret_as_uint64())
      asm.add_imm(16, 9, module.layout.tuple_length_offset())
      asm.str_u64(10, 16)
      for i in 0..<len {
        load_value(asm, value_offsets, elems[i], 10)
        asm.add_imm(
          16, 9,
          module.layout.tuple_data_offset() + i * module.layout.word_bytes(),
        )
        asm.str_u64(10, 16)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.EnumNew(result~, tag~, payload~, ..) => {
      let len = payload.length()
      let payload_size =
        module.layout.word_bytes() + len * module.layout.word_bytes()
      emit_alloc_const(
        asm,
        module,
        3UL,
        payload_size.to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg(9, 0)
      asm.mov_imm64(10, tag.to_int64().reinterpret_as_uint64())
      asm.add_imm(16, 9, module.layout.enum_tag_offset())
      asm.str_u64(10, 16)
      for i in 0..<len {
        load_value(asm, value_offsets, payload[i], 10)
        asm.add_imm(
          16, 9,
          module.layout.enum_payload_offset() + i * module.layout.word_bytes(),
        )
        asm.str_u64(10, 16)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ClosureNew(result~, func=target_func, env~) => {
      emit_alloc_const(
        asm,
        module,
        12UL,
        (module.layout.word_bytes() * 2).to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg(9, 0)
      ignore(
        asm.mov_abs_placeholder(10, @backend.FAbs64, @backend.FFunc(target_func.to_int()), 0),
      )
      asm.add_imm(16, 9, module.layout.closure_entry_offset())
      asm.str_u64(10, 16)
      load_value(asm, value_offsets, env, 10)
      asm.add_imm(16, 9, module.layout.closure_env_offset())
      asm.str_u64(10, 16)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ArrayNew(result~, len~) => {
      load_value(asm, value_offsets, len, 0)
      emit_call_runtime(asm, module, "运行库_数组新建")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.FixedArrayNew(result~, len~) => {
      load_value(asm, value_offsets, len, 0)
      emit_call_runtime(asm, module, "运行库_定长数组新建")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.StringNew(result~, len~) => {
      load_value(asm, value_offsets, len, 0)
      emit_call_runtime(asm, module, "运行库_文本新建")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.BytesNew(result~, len~) => {
      load_value(asm, value_offsets, len, 0)
      emit_call_runtime(asm, module, "运行库_字节串新建")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.TableNew(result~, len~) => {
      load_value(asm, value_offsets, len, 0)
      emit_call_runtime(asm, module, "运行库_表新建")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.MapNew(result~, capacity~) => {
      load_value(asm, value_offsets, capacity, 0)
      emit_call_runtime(asm, module, "运行库_映射新建")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.ArrayGrow(array~, capacity~) => {
      load_value(asm, value_offsets, array, 0)
      load_value(asm, value_offsets, capacity, 1)
      emit_call_runtime(asm, module, "运行库_数组扩容")
    }
    @ir.TextConcat(result~, left~, right~) => {
      load_value(asm, value_offsets, left, 0)
      load_value(asm, value_offsets, right, 1)
      emit_call_runtime(asm, module, "运行库_文本连接")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.TextSlice(result~, text~, start~, len~) => {
      load_value(asm, value_offsets, text, 0)
      load_value(asm, value_offsets, start, 1)
      load_value(asm, value_offsets, len, 2)
      emit_call_runtime(asm, module, "运行库_文本切片")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.TableGet(result~, table~, key~) => {
      load_value(asm, value_offsets, table, 0)
      load_value(asm, value_offsets, key, 1)
      emit_call_runtime(asm, module, "运行库_表取")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.TableContains(result~, table~, key~) => {
      load_value(asm, value_offsets, table, 0)
      load_value(asm, value_offsets, key, 1)
      emit_call_runtime(asm, module, "运行库_表包含")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.MapGet(result~, map~, key~) => {
      load_value(asm, value_offsets, map, 0)
      load_value(asm, value_offsets, key, 1)
      emit_call_runtime(asm, module, "运行库_映射取")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.MapRemove(map~, key~) => {
      load_value(asm, value_offsets, map, 0)
      load_value(asm, value_offsets, key, 1)
      emit_call_runtime(asm, module, "运行库_映射删")
    }
    @ir.MapLen(result~, map~) => {
      load_value(asm, value_offsets, map, 0)
      emit_call_runtime(asm, module, "运行库_映射长度")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.MapIter(result~, map~) => {
      load_value(asm, value_offsets, map, 0)
      emit_call_runtime(asm, module, "运行库_映射迭代")
      store_value(asm, value_offsets, result, 0)
    }
    @ir.MapSet(map~, key~, value~) => {
      load_value(asm, value_offsets, map, 0)
      load_value(asm, value_offsets, key, 1)
      load_value(asm, value_offsets, value, 2)
      emit_call_runtime(asm, module, "运行库_映射置")
    }
    @ir.ErrorNew(result~, type_id~, code~, message~, payload~) => {
      asm.mov_imm64(0, type_id.to_int().to_int64().reinterpret_as_uint64())
      load_value(asm, value_offsets, code, 1)
      load_value(asm, value_offsets, message, 2)
      load_value(asm, value_offsets, payload, 3)
      emit_call_runtime(asm, module, "运行库_错误新建")
      store_value(asm, value_offsets, result, 0)
    }
    _ => emit_instruction_calls(
      asm,
      module,
      func,
      func_index,
      value_offsets,
      slot_offsets,
      epilogue_label,
      instr,
      instr_index,
      target,
      cleanup_stack,
    )
  }
}
