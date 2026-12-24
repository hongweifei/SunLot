fn emit_instruction_control_b(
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
    @ir.StructGet(result~, object~, field~) => {
      load_value(asm, value_offsets, object)
      asm.load_mem(
        RAX, RAX,
        module.layout.struct_data_offset() + field * module.layout.word_bytes(),
        @ir.W64,
        true,
      )
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.StructSet(object~, field~, value~) => {
      load_value(asm, value_offsets, object)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      asm.store_mem(
        RDX,
        module.layout.struct_data_offset() + field * module.layout.word_bytes(),
        RAX,
        @ir.W64,
      )
    }
    @ir.EnumPayloadSet(object~, index~, value~) => {
      load_value(asm, value_offsets, object)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      asm.store_mem(
        RDX,
        module.layout.enum_payload_offset() + index * module.layout.word_bytes(),
        RAX,
        @ir.W64,
      )
    }
    @ir.TupleGet(result~, tuple~, index~) => {
      load_value(asm, value_offsets, tuple)
      asm.load_mem(
        RAX, RAX,
        module.layout.tuple_data_offset() + index * module.layout.word_bytes(),
        @ir.W64,
        true,
      )
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ArrayLen(result~, array~) => {
      load_value(asm, value_offsets, array)
      asm.load_mem(RAX, RAX, module.layout.array_length_offset(), @ir.W64, false)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ArrayGet(result~, array~, index~) => {
      load_value(asm, value_offsets, array)
      asm.load_mem(RDX, RAX, module.layout.array_buffer_offset(), @ir.W64, true)
      load_value(asm, value_offsets, index)
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_reg(RCX, RAX)
      // 计算 buffer + 24 + index * 8。
      asm.mov_reg_reg(R11, RCX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(R11, RCX)
      asm.add_reg_reg(RDX, R11)
      asm.load_mem(RAX, RDX, 0, @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ArraySet(array~, index~, value~) => {
      load_value(asm, value_offsets, array)
      asm.load_mem(RDX, RAX, module.layout.array_buffer_offset(), @ir.W64, true)
      load_value(asm, value_offsets, index)
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_reg(R11, RAX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(R11, RCX)
      asm.add_reg_reg(RDX, R11)
      load_value(asm, value_offsets, value)
      asm.store_mem(RDX, 0, RAX, @ir.W64)
    }
    @ir.FixedArrayLen(result~, array~) => {
      load_value(asm, value_offsets, array)
      asm.load_mem(RAX, RAX, module.layout.sequence_length_offset(), @ir.W64, false)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.FixedArrayGet(result~, array~, index~) => {
      load_value(asm, value_offsets, array)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, index)
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(RAX, RCX)
      asm.add_reg_reg(RDX, RAX)
      asm.load_mem(RAX, RDX, 0, @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.FixedArraySet(array~, index~, value~) => {
      load_value(asm, value_offsets, array)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, index)
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(RAX, RCX)
      asm.add_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      asm.store_mem(RDX, 0, RAX, @ir.W64)
    }
    @ir.Safepoint(..) | @ir.RootPush(..) | @ir.RootPop(..)
    | @ir.MemBarrier => ()
    @ir.AddrOf(result~, slot~) => {
      asm.lea_reg_rbp(RAX, slot_offsets[slot.to_int()])
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.Deref(result~, ptr~) => {
      load_value(asm, value_offsets, ptr)
      asm.load_mem(RAX, RAX, 0, @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.Alloc(result~, type_id~) => {
      if type_id < 0 || type_id >= module.types.length() {
        abort("x86_64 后端：分配指令类型编号越界。")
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
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ObjectTypeId(result~, object~) => {
      load_value(asm, value_offsets, object)
      asm.load_mem(RCX, RAX, module.layout.type_desc_offset(), @ir.W64, true)
      asm.test_reg_reg(RCX, RCX)
      let zero_label = block_label(func_index, 0) + "_类型空" +
        asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_类型完" +
        asm.pos().to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, zero_label)
      asm.load_mem(RAX, RCX, 0, @ir.W64, true)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, done_label)
      asm.define_label(zero_label)
      asm.xor_reg_reg(RAX, RAX)
      asm.define_label(done_label)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.StructNew(result~, type_id~, fields~) => {
      let word = module.layout.word_bytes()
      let payload = if fields.length() * word > word {
        fields.length() * word
      } else {
        word
      }
      emit_alloc_const(
        asm,
        module,
        1UL,
        payload.to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg_reg(RDX, RAX)
      for i in 0..<fields.length() {
        load_value(asm, value_offsets, fields[i])
        asm.store_mem(
          RDX,
          module.layout.struct_data_offset() + i * module.layout.word_bytes(),
          RAX,
          @ir.W64,
        )
      }
      store_value(asm, value_offsets, result, RDX)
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
      asm.mov_reg_reg(RDX, RAX)
      asm.mov_reg_imm64(RAX, len.to_int64().reinterpret_as_uint64())
      asm.store_mem(RDX, module.layout.tuple_length_offset(), RAX, @ir.W64)
      for i in 0..<len {
        load_value(asm, value_offsets, elems[i])
        asm.store_mem(
          RDX,
          module.layout.tuple_data_offset() + i * module.layout.word_bytes(),
          RAX,
          @ir.W64,
        )
      }
      store_value(asm, value_offsets, result, RDX)
    }
    @ir.TupleLen(result~, tuple~) => {
      load_value(asm, value_offsets, tuple)
      asm.load_mem(RAX, RAX, module.layout.tuple_length_offset(), @ir.W64, false)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ArrayNew(result~, len~) => {
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_数组新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ArrayGrow(array~, capacity~) => {
      load_value(asm, value_offsets, array)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, capacity)
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_数组扩容")
    }
    @ir.FixedArrayNew(result~, len~) => {
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_定长数组新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.StringNew(result~, len~) => {
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_文本新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.TextConcat(result~, left~, right~) => {
      // 内联文本拼接：计算总长并分配文本对象，使用 rep movsb 批量复制两段码元。
      let len_offset = module.layout.sequence_length_offset()
      let data_offset = module.layout.sequence_data_offset()
      load_value(asm, value_offsets, left)
      asm.load_mem(RCX, RAX, len_offset, @ir.W64, false)
      load_value(asm, value_offsets, right)
      asm.load_mem(RDX, RAX, len_offset, @ir.W64, false)
      asm.add_reg_reg(RCX, RDX)
      store_value(asm, value_offsets, result, RCX)
      asm.mov_reg_reg(RDX, RCX)
      asm.mov_reg_imm64(RCX, 2UL)
      asm.imul_reg_reg(RDX, RCX)
      asm.mov_reg_imm64(RCX, 8UL)
      asm.add_reg_reg(RDX, RCX)
      asm.mov_reg_imm64(RDI, 0UL)
      asm.mov_reg_imm64(RSI, 8UL)
      emit_call_runtime(asm, module, "运行库_分配对象")
      store_value(asm, value_offsets, result, RAX)
      asm.mov_reg_reg(RDI, RAX)
      asm.mov_reg_imm64(RCX, data_offset.to_int64().reinterpret_as_uint64())
      asm.add_reg_reg(RDI, RCX)
      load_value(asm, value_offsets, left)
      asm.mov_reg_reg(RSI, RAX)
      asm.add_reg_reg(RSI, RCX)
      asm.load_mem(RCX, RAX, len_offset, @ir.W64, false)
      asm.mov_reg_imm64(RDX, 2UL)
      asm.imul_reg_reg(RCX, RDX)
      asm.rep_movsb()
      load_value(asm, value_offsets, right)
      asm.mov_reg_reg(RSI, RAX)
      asm.mov_reg_imm64(RDX, data_offset.to_int64().reinterpret_as_uint64())
      asm.add_reg_reg(RSI, RDX)
      asm.load_mem(RCX, RAX, len_offset, @ir.W64, false)
      asm.mov_reg_imm64(RDX, 2UL)
      asm.imul_reg_reg(RCX, RDX)
      asm.rep_movsb()
      load_value(asm, value_offsets, left)
      asm.load_mem(RCX, RAX, len_offset, @ir.W64, false)
      load_value(asm, value_offsets, right)
      asm.load_mem(RDX, RAX, len_offset, @ir.W64, false)
      asm.add_reg_reg(RCX, RDX)
      load_value(asm, value_offsets, result)
      asm.store_mem(RAX, len_offset, RCX, @ir.W64)
    }
    @ir.TextSlice(result~, text~, start~, len~) => {
      load_value(asm, value_offsets, text)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, start)
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RDX, RAX)
      emit_call_runtime(asm, module, "运行库_文本切片")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.BytesNew(result~, len~) => {
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_字节串新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.BytesByteAt(result~, bytes~, index~) => {
      load_value(asm, value_offsets, bytes)
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, index)
      asm.mov_reg_imm64(
        RCX,
        module.layout.sequence_data_offset().to_int64().reinterpret_as_uint64(),
      )
      asm.add_reg_reg(RAX, RCX)
      asm.add_reg_reg(RSI, RAX)
      asm.load_mem(RAX, RSI, 0, @ir.W8, false)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.TableNew(result~, len~) => {
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_表新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.TableGet(result~, table~, key~) => {
      load_value(asm, value_offsets, table)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, key)
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_表取")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.TableContains(result~, table~, key~) => {
      load_value(asm, value_offsets, table)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, key)
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_表包含")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.MapNew(result~, capacity~) => {
      load_value(asm, value_offsets, capacity)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_映射新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.MapGet(result~, map~, key~) => {
      load_value(asm, value_offsets, map)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, key)
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_映射取")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.MapSet(map~, key~, value~) => {
      load_value(asm, value_offsets, map)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, key)
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, value)
      asm.mov_reg_reg(RDX, RAX)
      emit_call_runtime(asm, module, "运行库_映射置")
    }
    @ir.MapRemove(map~, key~) => {
      load_value(asm, value_offsets, map)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, key)
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_映射删")
    }
    @ir.MapLen(result~, map~) => {
      load_value(asm, value_offsets, map)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_映射长度")
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.MapIter(result~, map~) => {
      load_value(asm, value_offsets, map)
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_映射迭代")
      store_value(asm, value_offsets, result, RAX)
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
      asm.mov_reg_reg(RDX, RAX)
      asm.mov_reg_imm64(RAX, tag.to_int64().reinterpret_as_uint64())
      asm.store_mem(RDX, module.layout.enum_tag_offset(), RAX, @ir.W64)
      for i in 0..<len {
        load_value(asm, value_offsets, payload[i])
        asm.store_mem(
          RDX,
          module.layout.enum_payload_offset() + i * module.layout.word_bytes(),
          RAX,
          @ir.W64,
        )
      }
      store_value(asm, value_offsets, result, RDX)
    }
    @ir.ErrorNew(result~, type_id~, code~, message~, payload~) => {
      asm.mov_reg_imm64(RDI, type_id.to_int().to_int64().reinterpret_as_uint64())
      load_value(asm, value_offsets, code)
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, message)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, payload)
      asm.mov_reg_reg(RCX, RAX)
      emit_call_runtime(asm, module, "运行库_错误新建")
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ClosureNew(result~, func=target_func, env~) => {
      emit_alloc_const(
        asm,
        module,
        12UL,
        (module.layout.word_bytes() * 2).to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg_reg(RDX, RAX)
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FFunc(target_func.to_int()), 0)
      asm.store_mem(RDX, module.layout.closure_entry_offset(), RAX, @ir.W64)
      load_value(asm, value_offsets, env)
      asm.store_mem(RDX, module.layout.closure_env_offset(), RAX, @ir.W64)
      store_value(asm, value_offsets, result, RDX)
    }
    @ir.CallFallible(result~, func=callee_index, args~) => {
      let callee = module.functions[callee_index.to_int()]
      let total = emit_call_args(asm, value_offsets, module, callee, args)
      let offset = asm.call_rel32_placeholder()
      asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(callee_index.to_int()), 0)
      if total > 0 {
        asm.add_rsp_imm(total)
      }
      if is_float_ty(callee.ret_ty) {
        asm.movq_reg_xmm(RAX, 0)
      }
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.BranchError(error~, ok_block~, err_block~) => {
      load_value(asm, value_offsets, error)
      asm.load_mem(RAX, RAX, module.layout.payload_offset(), @ir.W64, true)
      asm.test_reg_reg(RAX, RAX)
      let ok_label = block_label_id(func_index, ok_block)
      let err_label = block_label_id(func_index, err_block)
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, ok_label)
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, err_label)
    }
    @ir.NewErrorResult(result~, ok~, error~) => {
      emit_alloc_const(
        asm,
        module,
        4UL,
        (module.layout.word_bytes() * 2).to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, error)
      asm.test_reg_reg(RAX, RAX)
      let ok_label = block_label(func_index, 0) + "_结果正常" +
        asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_结果完" +
        asm.pos().to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, ok_label)
      asm.mov_reg_imm64(RCX, 1UL)
      asm.store_mem(RDX, module.layout.payload_offset(), RCX, @ir.W64)
      asm.store_mem(RDX, module.layout.result_value_offset(), RAX, @ir.W64)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, done_label)
      asm.define_label(ok_label)
      asm.xor_reg_reg(RCX, RCX)
      asm.store_mem(RDX, module.layout.payload_offset(), RCX, @ir.W64)
      load_value(asm, value_offsets, ok)
      asm.store_mem(RDX, module.layout.result_value_offset(), RAX, @ir.W64)
      asm.define_label(done_label)
      store_value(asm, value_offsets, result, RDX)
    }
    @ir.UnwrapNormal(result~, error_result~) => {
      load_value(asm, value_offsets, error_result)
      asm.load_mem(RCX, RAX, module.layout.payload_offset(), @ir.W64, true)
      asm.test_reg_reg(RCX, RCX)
      let err_label = block_label(func_index, 0) + "_正常错误" +
        asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_正常完" +
        asm.pos().to_string()
      let jnz = asm.jcc_rel32_placeholder(CNotEqual)
      asm.add_label_fixup(jnz, err_label)
      asm.load_mem(RAX, RAX, module.layout.result_value_offset(), @ir.W64, true)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, done_label)
      asm.define_label(err_label)
      asm.xor_reg_reg(RAX, RAX)
      asm.define_label(done_label)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.GetError(result~, error_result~) => {
      load_value(asm, value_offsets, error_result)
      asm.load_mem(RAX, RAX, module.layout.result_value_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.Raise(error~) => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      load_value(asm, value_offsets, error)
      emit_epilogue(asm, epilogue_label)
    }
    @ir.ReturnError(value~) => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      load_value(asm, value_offsets, value)
      emit_epilogue(asm, epilogue_label)
    }
    @ir.CleanupPush(..) => ()
    @ir.CleanupPop => {
      if cleanup_stack.length() == 0 {
        abort("x86_64 后端：清理弹出时清理栈为空。")
      }
      let top : Array[Int] = [cleanup_stack[cleanup_stack.length() - 1]]
      emit_cleanup_actions(asm, module, value_offsets, func, top)
    }
    @ir.CleanupExitTo(depth~) => {
      if depth < 0 || depth > cleanup_stack.length() {
        abort("x86_64 后端：清理退出深度越界。")
      }
      let actions : Array[Int] = []
      for i in depth..<cleanup_stack.length() {
        actions.push(cleanup_stack[i])
      }
      emit_cleanup_actions(asm, module, value_offsets, func, actions)
    }
    _ => ()
  }
}
