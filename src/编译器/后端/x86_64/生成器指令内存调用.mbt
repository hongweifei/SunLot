fn emit_instruction_calls(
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
      load_value(asm, value_offsets, value)
      asm.test_reg_reg(RAX, RAX)
      match instr.kind {
        @ir.RefIsNull(..) => asm.setcc_al(CEqual)
        _ => asm.setcc_al(CNotEqual)
      }
      asm.movzx_rax_al()
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.PtrOffset(result~, ptr~, offset~) => {
      load_value(asm, value_offsets, ptr)
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, offset)
      asm.add_reg_reg(RCX, RAX)
      store_value(asm, value_offsets, result, RCX)
    }
    @ir.PortRead(result~, port~, width~) => {
      // 端口号置于 rdx：in al/eax, dx；读取后按结果类型规范化。
      load_value(asm, value_offsets, port)
      asm.mov_reg_reg(RDX, RAX)
      match width {
        @ir.W8 => asm.in_al_dx()
        _ => asm.in_eax_dx()
      }
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.PortWrite(port~, value~, width~) => {
      load_value(asm, value_offsets, port)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      match width {
        @ir.W8 => asm.out_dx_al()
        _ => asm.out_dx_eax()
      }
    }
    @ir.MemBarrier => {
      // mfence 提供完整内存序；不依赖锁指令的隐式语义。
      asm.mfence()
    }
    @ir.MemLoad(result~, addr~, width~, signed~) => {
      load_value(asm, value_offsets, addr)
      asm.load_mem(RAX, RAX, 0, width, signed)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.MemStore(addr~, value~, width~) => {
      load_value(asm, value_offsets, addr)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      asm.store_mem(RDX, 0, RAX, width)
    }
    @ir.MemCopy(dst~, src~, len~) => {
      load_value(asm, value_offsets, dst)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, src)
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RCX, RAX)
      asm.rep_movsb()
    }
    @ir.MemZero(dst~, len~) => {
      load_value(asm, value_offsets, dst)
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, len)
      asm.mov_reg_reg(RCX, RAX)
      asm.xor_reg_reg(RAX, RAX)
      asm.rep_stosb()
    }
    @ir.TextLen(result~, text~) => {
      load_value(asm, value_offsets, text)
      asm.load_mem(RAX, RAX, module.layout.sequence_length_offset(), @ir.W64, false)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.TextCodeUnitAt(result~, text~, index~) => {
      load_value(asm, value_offsets, text)
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, index)
      asm.mov_reg_reg(RDX, RAX)
      asm.mov_reg_reg(RAX, RCX)
      asm.load_text_code_unit()
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.BytesLen(result~, bytes~) => {
      load_value(asm, value_offsets, bytes)
      asm.load_mem(RAX, RAX, module.layout.sequence_length_offset(), @ir.W64, false)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.EnumTag(result~, value~) => {
      load_value(asm, value_offsets, value)
      asm.load_mem(RAX, RAX, module.layout.enum_tag_offset(), @ir.W64, true)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.EnumPayload(result~, value~, index~) => {
      load_value(asm, value_offsets, value)
      asm.load_mem(
        RAX,
        RAX,
        module.layout.enum_payload_offset() + index * module.layout.word_bytes(),
        @ir.W64,
        true,
      )
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ErrorTypeId(result~, error~) => {
      load_value(asm, value_offsets, error)
      asm.load_mem(RAX, RAX, module.layout.error_type_offset(), @ir.W64, true)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ErrorCode(result~, error~) => {
      load_value(asm, value_offsets, error)
      asm.load_mem(RAX, RAX, module.layout.error_code_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ErrorMessage(result~, error~) => {
      load_value(asm, value_offsets, error)
      asm.load_mem(RAX, RAX, module.layout.error_message_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ErrorPayload(result~, error~) => {
      load_value(asm, value_offsets, error)
      asm.load_mem(RAX, RAX, module.layout.error_payload_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.RefCellNew(result~, value~) => {
      emit_alloc_const(
        asm,
        module,
        @ir.object_kind_code(@ir.KRefCell),
        module.layout.word_bytes().to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      asm.store_mem(RDX, module.layout.payload_offset(), RAX, @ir.W64)
      store_value(asm, value_offsets, result, RDX)
    }
    @ir.RefCellGet(result~, cell~) => {
      load_value(asm, value_offsets, cell)
      asm.load_mem(RAX, RAX, module.layout.payload_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.RefCellSet(cell~, value~) => {
      load_value(asm, value_offsets, cell)
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, value)
      asm.store_mem(RDX, module.layout.payload_offset(), RAX, @ir.W64)
    }
    @ir.ClosureEntry(result~, closure~) => {
      load_value(asm, value_offsets, closure)
      asm.load_mem(RAX, RAX, module.layout.closure_entry_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ClosureEnv(result~, closure~) => {
      load_value(asm, value_offsets, closure)
      asm.load_mem(RAX, RAX, module.layout.closure_env_offset(), @ir.W64, true)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.Call(result~, func=callee_index, args~) => {
      let callee = module.functions[callee_index.to_int()]
      let total = emit_call_args(asm, value_offsets, module, callee, args)
      let offset = asm.call_rel32_placeholder()
      asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(callee_index.to_int()), 0)
      if total > 0 {
        asm.add_rsp_imm(total)
      }
      match result {
        Some(found) => store_call_result(
          asm, func, value_offsets, found, callee.ret_ty,
        )
        None => ()
      }
    }
    @ir.TailCall(func=callee_index, args~) => {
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
      emit_epilogue(asm, epilogue_label)
    }
    @ir.CallIndirect(result~, callee~, args~) => {
      // 闭包对象布局：偏移16为代码入口，偏移24为环境指针；环境作为首个隐式参数。
      // 显式实参按通用调用约定排布，环境指针占用首个整数参数寄存器。
      let types : Array[@ir.Ty] = []
      for value in args {
        types.push(func.value_ty_at(value))
      }
      let (placements, stack_bytes) = @gen.plan_arguments(types, 6, 8, 1, 0)
      let total = @ir.align_up(stack_bytes, 16)
      if total > 0 {
        asm.sub_rsp_imm(total)
        for i in 0..<args.length() {
          let placement = placements[i]
          if !placement.in_reg {
            if placement.is_vector {
              load_vector_half(asm, value_offsets, args[i], RAX, 0)
              asm.store_mem(RSP, placement.stack_offset, RAX, @ir.W64)
              load_vector_half(asm, value_offsets, args[i], RAX, 1)
              asm.store_mem(RSP, placement.stack_offset + 8, RAX, @ir.W64)
            } else {
              load_value(asm, value_offsets, args[i])
              asm.store_mem(RSP, placement.stack_offset, RAX, @ir.W64)
            }
          }
        }
      }
      for i in 0..<args.length() {
        let placement = placements[i]
        if placement.in_reg {
          if placement.is_vector {
            load_vector_half(asm, value_offsets, args[i], RAX, 0)
            asm.mov_reg_reg(int_arg_reg(placement.reg), RAX)
            load_vector_half(asm, value_offsets, args[i], RAX, 1)
            asm.mov_reg_reg(int_arg_reg(placement.reg + 1), RAX)
          } else if placement.is_float {
            load_float(asm, value_offsets, args[i], placement.reg)
          } else {
            load_value(asm, value_offsets, args[i])
            asm.mov_reg_reg(int_arg_reg(placement.reg), RAX)
          }
        }
      }
      load_value(asm, value_offsets, callee)
      asm.mov_reg_reg(R10, RAX)
      asm.load_mem(
        R11, RAX, module.layout.closure_entry_offset(), @ir.W64, true,
      )
      asm.load_mem(
        RDI, R10, module.layout.closure_env_offset(), @ir.W64, true,
      )
      asm.call_reg(R11)
      if total > 0 {
        asm.add_rsp_imm(total)
      }
      match result {
        Some(found) => store_call_result(
          asm, func, value_offsets, found, func.value_ty_at(found),
        )
        None => ()
      }
    }
    @ir.CallExternal(result~, external~, args~) => {
      let decl = module.externals[external.to_int()]
      if decl.is_syscall {
        if args.length() == 0 {
          abort("x86_64 后端：系统调用外部声明缺少调用编号。")
        }
        let rest : Array[@ir.ValueId] = []
        for i in 1..<args.length() {
          rest.push(args[i])
        }
        emit_syscall_sequence(asm, value_offsets, args[0], rest)
        match result {
          Some(found) => {
            canonicalize_ty(asm, func.value_ty_at(found))
            store_value(asm, value_offsets, found, RAX)
          }
          None => ()
        }
      } else {
        let mut target_func = module.find_function(decl.symbol)
        if target_func < 0 {
          target_func = module.find_function(decl.name)
        }
        if target_func >= 0 {
          let callee = module.functions[target_func.to_int()]
          let total = emit_call_args(asm, value_offsets, module, callee, args)
          let offset = asm.call_rel32_placeholder()
          asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(target_func.to_int()), 0)
          if total > 0 {
            asm.add_rsp_imm(total)
          }
          match result {
            Some(found) => store_call_result(
              asm, func, value_offsets, found, callee.ret_ty,
            )
            None => ()
          }
        } else if target == "macos" || target == "linux" {
          let total = emit_external_args(asm, value_offsets, decl.params, args)
          let start = asm.pos()
          asm.mov_reg_imm64(R11, 0UL)
          asm.add_fixup(start + 2, @backend.FAbs64, @backend.FExternal(external.to_int()), 0)
          asm.load_mem(R11, R11, 0, @ir.W64, true)
          asm.call_reg(R11)
          if total > 0 {
            asm.add_rsp_imm(total)
          }
          match result {
            Some(found) => store_call_result(
              asm, func, value_offsets, found, decl.ret_ty,
            )
            None => ()
          }
        } else if target == "windows" {
          // Windows x64 导入调用：前四个实参使用 rcx、rdx、r8、r9，保留 32 字节影子空间。
          let extra = if args.length() > 4 { args.length() - 4 } else { 0 }
          let total = @ir.align_up(32 + extra * 8, 16)
          asm.sub_rsp_imm(total)
          for i in 4..<args.length() {
            load_value(asm, value_offsets, args[i])
            asm.store_mem(RSP, 32 + (i - 4) * 8, RAX, @ir.W64)
          }
          let win_regs : Array[Reg] = [RCX, RDX, R8, R9]
          for i in 0..<args.length() {
            if i < 4 {
              load_value(asm, value_offsets, args[i])
              asm.mov_reg_reg(win_regs[i], RAX)
            }
          }
          let start = asm.pos()
          asm.mov_reg_imm64(R11, 0UL)
          asm.add_fixup(start + 2, @backend.FAbs64, @backend.FExternal(external.to_int()), 0)
          asm.load_mem(R11, R11, 0, @ir.W64, true)
          asm.call_reg(R11)
          asm.add_rsp_imm(total)
          match result {
            Some(found) => {
              if is_float_ty(func.value_ty_at(found)) {
                asm.movq_reg_xmm(RAX, 0)
              }
              canonicalize_ty(asm, func.value_ty_at(found))
              store_value(asm, value_offsets, found, RAX)
            }
            None => ()
          }
        } else {
          abort("x86_64 后端：外部符号“" + decl.symbol + "”未在静态链接中提供。")
        }
      }
    }
    _ => emit_instruction_control_a(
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
