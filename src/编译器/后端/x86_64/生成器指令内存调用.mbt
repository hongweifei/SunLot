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
  let op = instr.op
  match op {
    @ir.RefIsNull | @ir.RefNonNull => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.test_reg_reg(RAX, RAX)
      if op == @ir.RefIsNull {
        asm.setcc_al(CEqual)
      } else {
        asm.setcc_al(CNotEqual)
      }
      asm.movzx_rax_al()
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.RefToPtr | @ir.PtrToRef | @ir.PtrToInt | @ir.IntToPtr => {
      load_value(asm, value_offsets, instr.operands[0])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.PtrOffset => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.add_reg_reg(RCX, RAX)
      store_value(asm, value_offsets, instr.result, RCX)
    }
    @ir.MemLoad => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, 0, instr.width, instr.signed)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.MemStore => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.store_mem(RDX, 0, RAX, instr.width)
    }
    @ir.MemCopy => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RSI, RAX)
      load_value(asm, value_offsets, instr.operands[2])
      asm.mov_reg_reg(RCX, RAX)
      asm.rep_movsb()
    }
    @ir.MemZero => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RDI, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RCX, RAX)
      asm.xor_reg_reg(RAX, RAX)
      asm.rep_stosb()
    }
    @ir.TextLen => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.SEQUENCE_LENGTH_OFFSET, @ir.W64, false)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.TextCodeUnitAt => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RDX, RAX)
      asm.mov_reg_reg(RAX, RCX)
      asm.load_text_code_unit()
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.BytesLen => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.SEQUENCE_LENGTH_OFFSET, @ir.W64, false)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.EnumTag => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.ENUM_TAG_OFFSET, @ir.W64, true)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.EnumPayload => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(
        RAX,
        RAX,
        @ir.ENUM_PAYLOAD_OFFSET + instr.field_index * 8,
        @ir.W64,
        true,
      )
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ErrorTypeId => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.ERROR_TYPE_OFFSET, @ir.W64, true)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ErrorMessage => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.ERROR_MESSAGE_OFFSET, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ErrorPayload => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.ERROR_PAYLOAD_OFFSET, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ClosureEntry => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.CLOSURE_ENTRY_OFFSET, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ClosureEnv => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.load_mem(RAX, RAX, @ir.CLOSURE_ENV_OFFSET, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.Call => {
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
        canonicalize_ty(asm, func.values[instr.result])
        store_value(asm, value_offsets, instr.result, RAX)
      }
    }
    @ir.TailCall => {
      let callee = module.functions[instr.func_index]
      let total = emit_call_args(asm, value_offsets, module, callee, instr.operands)
      let offset = asm.call_rel32_placeholder()
      asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(instr.func_index), 0)
      if total > 0 {
        asm.add_rsp_imm(total)
      }
      if is_float_ty(callee.ret_ty) {
        asm.movq_reg_xmm(RAX, 0)
      }
      emit_epilogue(asm, epilogue_label)
    }
    @ir.CallIndirect => {
      // 闭包对象布局：偏移16为代码入口，偏移24为环境指针；环境作为首个隐式参数。
      // 显式实参：整数与指针依次使用 rsi、rdx、rcx、r8、r9，浮点使用 xmm0 至 xmm7，超出部分通过栈传递。
      let explicit : Array[Int] = []
      for i in 1..<instr.operands.length() {
        explicit.push(instr.operands[i])
      }
      let mut int_used = 1
      let mut float_used = 0
      let stack_args : Array[Int] = []
      for value in explicit {
        let ty = func.values[value]
        if is_float_ty(ty) {
          if float_used < 8 {
            float_used = float_used + 1
          } else {
            stack_args.push(value)
          }
        } else {
          if int_used < 6 {
            int_used = int_used + 1
          } else {
            stack_args.push(value)
          }
        }
      }
      let stack_bytes = stack_args.length() * 8
      let pad = if stack_bytes % 16 != 0 { 8 } else { 0 }
      let total = stack_bytes + pad
      if total > 0 {
        asm.sub_rsp_imm(total)
        for i in 0..<stack_args.length() {
          load_value(asm, value_offsets, stack_args[i])
          asm.store_mem(RSP, i * 8, RAX, @ir.W64)
        }
      }
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(R10, RAX)
      asm.load_mem(R11, RAX, @ir.CLOSURE_ENTRY_OFFSET, @ir.W64, true)
      asm.load_mem(RDI, R10, @ir.CLOSURE_ENV_OFFSET, @ir.W64, true)
      let regs : Array[Reg] = [RSI, RDX, RCX, R8, R9]
      let mut int_index = 0
      let mut float_index = 0
      for value in explicit {
        let ty = func.values[value]
        if is_float_ty(ty) {
          if float_index < 8 {
            load_float(asm, value_offsets, value, float_index)
            float_index = float_index + 1
          }
        } else {
          if int_index < 5 {
            load_value(asm, value_offsets, value)
            asm.mov_reg_reg(regs[int_index], RAX)
            int_index = int_index + 1
          }
        }
      }
      asm.call_reg(R11)
      if total > 0 {
        asm.add_rsp_imm(total)
      }
      if instr.result >= 0 {
        if is_float_ty(func.values[instr.result]) {
          asm.movq_reg_xmm(RAX, 0)
        }
        canonicalize_ty(asm, func.values[instr.result])
        store_value(asm, value_offsets, instr.result, RAX)
      }
    }
    @ir.CallExternal => {
      let decl = module.externals[instr.external_index]
      if decl.is_syscall {
        emit_syscall_sequence(asm, value_offsets, instr.operands)
        if instr.result >= 0 {
          canonicalize_ty(asm, func.values[instr.result])
          store_value(asm, value_offsets, instr.result, RAX)
        }
      } else {
        let mut target_func = module.find_function(decl.symbol)
        if target_func < 0 {
          target_func = module.find_function(decl.name)
        }
        if target_func >= 0 {
          let callee = module.functions[target_func]
          let total = emit_call_args(asm, value_offsets, module, callee, instr.operands)
          let offset = asm.call_rel32_placeholder()
          asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(target_func), 0)
          if total > 0 {
            asm.add_rsp_imm(total)
          }
          if instr.result >= 0 {
            if is_float_ty(callee.ret_ty) {
              asm.movq_reg_xmm(RAX, 0)
            }
            canonicalize_ty(asm, func.values[instr.result])
            store_value(asm, value_offsets, instr.result, RAX)
          }
        } else if target == "macos" {
          let total = emit_external_args(asm, value_offsets, decl.params, instr.operands)
          let start = asm.pos()
          asm.mov_reg_imm64(R11, 0UL)
          asm.add_fixup(start + 2, @backend.FAbs64, @backend.FExternal(instr.external_index), 0)
          asm.load_mem(R11, R11, 0, @ir.W64, true)
          asm.call_reg(R11)
          if total > 0 {
            asm.add_rsp_imm(total)
          }
          if instr.result >= 0 {
            if is_float_ty(decl.ret_ty) {
              asm.movq_reg_xmm(RAX, 0)
            }
            canonicalize_ty(asm, func.values[instr.result])
            store_value(asm, value_offsets, instr.result, RAX)
          }
        } else if target == "windows" {
          // Windows x64 导入调用：前四个实参使用 rcx、rdx、r8、r9，保留 32 字节影子空间。
          let args = instr.operands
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
          asm.add_fixup(start + 2, @backend.FAbs64, @backend.FExternal(instr.external_index), 0)
          asm.load_mem(R11, R11, 0, @ir.W64, true)
          asm.call_reg(R11)
          asm.add_rsp_imm(total)
          if instr.result >= 0 {
            if is_float_ty(func.values[instr.result]) {
              asm.movq_reg_xmm(RAX, 0)
            }
            canonicalize_ty(asm, func.values[instr.result])
            store_value(asm, value_offsets, instr.result, RAX)
          }
        } else {
          abort("x86_64 后端：外部符号“" + decl.symbol + "”未在静态链接中提供。")
        }
      }
    }
    _ => emit_instruction_control_a(asm, module, func, func_index, value_offsets, slot_offsets, epilogue_label, instr, instr_index, target, cleanup_stack)
  }
}
