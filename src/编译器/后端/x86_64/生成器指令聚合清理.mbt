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
  let op = instr.op
  match op {
    @ir.StructGet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.STRUCT_DATA_OFFSET + instr.field_index * 8, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.StructSet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.store_mem(RDX, @ir.PAYLOAD_OFFSET + instr.field_index * 8, RAX, @ir.W64)
    }
    @ir.EnumPayloadSet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.store_mem(
        RDX,
        @ir.ENUM_PAYLOAD_OFFSET + instr.field_index * 8,
        RAX,
        @ir.W64,
      )
    }
    @ir.TupleGet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.TUPLE_DATA_OFFSET + instr.field_index * 8, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ArrayLen => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.ARRAY_LENGTH_OFFSET, @ir.W64, false)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ArrayGet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RDX, RAX, @ir.ARRAY_BUFFER_OFFSET, @ir.W64, true)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_reg(RCX, RAX)
      // 计算 buffer + 24 + index * 8。
      asm.mov_reg_reg(R11, RCX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(R11, RCX)
      asm.add_reg_reg(RDX, R11)
      asm.load_mem(RAX, RDX, 0, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ArraySet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RDX, RAX, @ir.ARRAY_BUFFER_OFFSET, @ir.W64, true)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_reg(R11, RAX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(R11, RCX)
      asm.add_reg_reg(RDX, R11)
      load_value(asm, value_offsets, instr.operands[2])
      asm.store_mem(RDX, 0, RAX, @ir.W64)
    }
    @ir.FixedArrayLen => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.SEQUENCE_LENGTH_OFFSET, @ir.W64, false)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FixedArrayGet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(RAX, RCX)
      asm.add_reg_reg(RDX, RAX)
      asm.load_mem(RAX, RDX, 0, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FixedArraySet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_imm64(RCX, 8UL)
      asm.imul_reg_reg(RAX, RCX)
      asm.mov_reg_imm64(RCX, 24UL)
      asm.add_reg_reg(RAX, RCX)
      asm.add_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[2])
      asm.store_mem(RDX, 0, RAX, @ir.W64)
    }
    @ir.Safepoint | @ir.RootPush | @ir.RootPop | @ir.MemBarrier => ()
    @ir.AddrOf => {
      asm.lea_reg_rbp(RAX, slot_offsets[instr.slot])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.Deref => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, 0, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.Alloc => {
      if instr.type_id < 0 || instr.type_id >= module.types.length() {
        abort("x86_64 后端：分配指令类型编号越界。")
      }
      let desc = module.types[instr.type_id]
      let payload = if desc.size > @ir.OBJECT_HEADER_SIZE {
        desc.size - @ir.OBJECT_HEADER_SIZE
      } else {
        8
      }
      emit_alloc_const(asm, module, @ir.object_kind_code(desc.kind), payload.to_int64().reinterpret_as_uint64())
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ObjectTypeId => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RCX, RAX, @ir.TYPE_DESC_PTR_OFFSET, @ir.W64, true)
      asm.test_reg_reg(RCX, RCX)
      let zero_label = block_label(func_index, 0) + "_类型空" + asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_类型完" + asm.pos().to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, zero_label)
      asm.load_mem(RAX, RCX, 0, @ir.W64, true)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, done_label)
      asm.define_label(zero_label)
      asm.xor_reg_reg(RAX, RAX)
      asm.define_label(done_label)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.StructNew => {
      let payload = if instr.operands.length() * 8 > 8 { instr.operands.length() * 8 } else { 8 }
      emit_alloc_const(asm, module, 1UL, payload.to_int64().reinterpret_as_uint64())
      asm.mov_reg_reg(RDX, RAX)
      for i in 0..<instr.operands.length() {
        load_value(asm, value_offsets, instr.operands[i])
        asm.store_mem(RDX, @ir.STRUCT_DATA_OFFSET + i * 8, RAX, @ir.W64)
      }
      store_value(asm, value_offsets, instr.result, RDX)
    }
    @ir.TupleNew => {
      let len = instr.operands.length()
      let payload = 8 + len * 8
      emit_alloc_const(asm, module, 2UL, payload.to_int64().reinterpret_as_uint64())
      asm.mov_reg_reg(RDX, RAX)
      asm.mov_reg_imm64(RAX, len.to_int64().reinterpret_as_uint64())
      asm.store_mem(RDX, @ir.TUPLE_LENGTH_OFFSET, RAX, @ir.W64)
      for i in 0..<len {
        load_value(asm, value_offsets, instr.operands[i])
        asm.store_mem(RDX, @ir.TUPLE_DATA_OFFSET + i * 8, RAX, @ir.W64)
      }
      store_value(asm, value_offsets, instr.result, RDX)
    }
    @ir.TupleLen => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.TUPLE_LENGTH_OFFSET, @ir.W64, false)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ArrayNew => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_数组新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ArrayGrow => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_数组扩容")
    }
    @ir.FixedArrayNew => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_定长数组新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.StringNew => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_文本新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.TextConcat => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_文本连接")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.TextSlice => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, instr.operands[2])
      asm.mov_reg_reg(RDX, RAX)
      emit_call_runtime(asm, module, "运行库_文本切片")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.BytesNew => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_字节串新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.BytesByteAt => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_imm64(RCX, @ir.SEQUENCE_DATA_OFFSET.to_int64().reinterpret_as_uint64())
      asm.add_reg_reg(RAX, RCX)
      asm.add_reg_reg(RSI, RAX)
      asm.load_mem(RAX, RSI, 0, @ir.W8, false)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.TableNew => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_表新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.TableGet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_表取")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.TableContains => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_表包含")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.MapNew => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_映射新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.MapGet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_映射取")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.MapSet => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, instr.operands[2])
      asm.mov_reg_reg(RDX, RAX)
      emit_call_runtime(asm, module, "运行库_映射置")
    }
    @ir.MapRemove => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      emit_call_runtime(asm, module, "运行库_映射删")
    }
    @ir.MapLen => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_映射长度")
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.MapIter => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      emit_call_runtime(asm, module, "运行库_映射迭代")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.EnumNew => {
      let len = instr.operands.length()
      let payload = 8 + len * 8
      emit_alloc_const(asm, module, 3UL, payload.to_int64().reinterpret_as_uint64())
      asm.mov_reg_reg(RDX, RAX)
      asm.mov_reg_imm64(RAX, instr.field_index.to_int64().reinterpret_as_uint64())
      asm.store_mem(RDX, @ir.ENUM_TAG_OFFSET, RAX, @ir.W64)
      for i in 0..<len {
        load_value(asm, value_offsets, instr.operands[i])
        asm.store_mem(RDX, @ir.ENUM_PAYLOAD_OFFSET + i * 8, RAX, @ir.W64)
      }
      store_value(asm, value_offsets, instr.result, RDX)
    }
    @ir.ErrorNew => {
      asm.mov_reg_imm64(RDI, instr.type_id.to_int64().reinterpret_as_uint64())
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RDX, RAX)
      emit_call_runtime(asm, module, "运行库_错误新建")
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ClosureNew => {
      emit_alloc_const(asm, module, 12UL, 16UL)
      asm.mov_reg_reg(RDX, RAX)
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FFunc(instr.func_index), 0)
      asm.store_mem(RDX, @ir.CLOSURE_ENTRY_OFFSET, RAX, @ir.W64)
      load_value(asm, value_offsets, instr.operands[0])
      asm.store_mem(RDX, @ir.CLOSURE_ENV_OFFSET, RAX, @ir.W64)
      store_value(asm, value_offsets, instr.result, RDX)
    }
    @ir.CallFallible => {
      let callee = module.functions[instr.func_index]
      let total = emit_call_args(asm, value_offsets, module, callee, instr.operands)
      let offset = asm.call_rel32_placeholder()
      asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(instr.func_index), 0)
      if total > 0 {
        asm.add_rsp_imm(total)
      }
      if instr.result >= 0 {
        if is_float_ty(callee.ret_ty) {
          asm.movq_reg_xmm(RAX, 0)
        }
        store_value(asm, value_offsets, instr.result, RAX)
      }
    }
    @ir.BranchError => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.PAYLOAD_OFFSET, @ir.W64, true)
      asm.test_reg_reg(RAX, RAX)
      let ok_label = block_label(func_index, instr.targets[0])
      let err_label = block_label(func_index, instr.targets[1])
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, ok_label)
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, err_label)
    }
    @ir.NewErrorResult => {
      emit_alloc_const(asm, module, 4UL, 16UL)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.test_reg_reg(RAX, RAX)
      let ok_label = block_label(func_index, 0) + "_结果正常" + asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_结果完" + asm.pos().to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, ok_label)
      asm.mov_reg_imm64(RCX, 1UL)
      asm.store_mem(RDX, @ir.PAYLOAD_OFFSET, RCX, @ir.W64)
      asm.store_mem(RDX, 24, RAX, @ir.W64)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, done_label)
      asm.define_label(ok_label)
      asm.xor_reg_reg(RCX, RCX)
      asm.store_mem(RDX, @ir.PAYLOAD_OFFSET, RCX, @ir.W64)
      load_value(asm, value_offsets, instr.operands[0])
      asm.store_mem(RDX, 24, RAX, @ir.W64)
      asm.define_label(done_label)
      store_value(asm, value_offsets, instr.result, RDX)
    }
    @ir.UnwrapNormal => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RCX, RAX, @ir.PAYLOAD_OFFSET, @ir.W64, true)
      asm.test_reg_reg(RCX, RCX)
      let err_label = block_label(func_index, 0) + "_正常错误" + asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_正常完" + asm.pos().to_string()
      let jnz = asm.jcc_rel32_placeholder(CNotEqual)
      asm.add_label_fixup(jnz, err_label)
      asm.load_mem(RAX, RAX, 24, @ir.W64, true)
      let jmp = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jmp, done_label)
      asm.define_label(err_label)
      asm.xor_reg_reg(RAX, RAX)
      asm.define_label(done_label)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.GetError => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, 24, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.Raise | @ir.ReturnError => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      load_value(asm, value_offsets, instr.operands[0])
      emit_epilogue(asm, epilogue_label)
    }
    @ir.CleanupPush => ()
    @ir.CleanupPop => {
      if cleanup_stack.length() == 0 {
        abort("x86_64 后端：清理弹出时清理栈为空。")
      }
      let top : Array[Int] = [cleanup_stack[cleanup_stack.length() - 1]]
      emit_cleanup_actions(asm, module, value_offsets, func, top)
    }
    @ir.CleanupExitTo => {
      let depth = instr.field_index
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
