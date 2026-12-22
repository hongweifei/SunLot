fn emit_instruction_control_a(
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
    @ir.Syscall => {
      emit_syscall_sequence(asm, value_offsets, instr.operands)
      if instr.result >= 0 {
        canonicalize_ty(asm, func.values[instr.result])
        store_value(asm, value_offsets, instr.result, RAX)
      }
    }
    @ir.PlatformPrim => {
      let target = module.find_function(instr.name)
      if target < 0 {
        abort("x86_64 后端：平台原语“" + instr.name + "”未在静态链接中提供。")
      }
      let callee = module.functions[target]
      let total = emit_call_args(asm, value_offsets, module, callee, instr.operands)
      let offset = asm.call_rel32_placeholder()
      asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(target), 0)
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
    @ir.Jump => {
      let target = instr.targets[0]
      if instr.target_args.length() > 0 {
        copy_block_args(
          asm,
          value_offsets,
          instr.target_args[0],
          func.blocks[target].params,
        )
      }
      let offset = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(offset, block_label(func_index, target))
    }
    @ir.CondJump => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.test_reg_reg(RAX, RAX)
      let else_stub = block_label(func_index, instr.targets[1]) + "_分支" +
        instr_index.to_string()
      let jz_offset = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz_offset, else_stub)
      let then_target = instr.targets[0]
      if instr.target_args.length() > 0 {
        copy_block_args(
          asm,
          value_offsets,
          instr.target_args[0],
          func.blocks[then_target].params,
        )
      }
      let then_jump = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(then_jump, block_label(func_index, then_target))
      asm.define_label(else_stub)
      let else_target = instr.targets[1]
      if instr.target_args.length() > 1 {
        copy_block_args(
          asm,
          value_offsets,
          instr.target_args[1],
          func.blocks[else_target].params,
        )
      }
      let else_jump = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(else_jump, block_label(func_index, else_target))
    }
    @ir.Switch => {
      if instr.targets.length() == 0 {
        abort("x86_64 后端：多路跳转缺少目标块。")
      }
      load_value(asm, value_offsets, instr.operands[0])
      let count = instr.targets.length()
      for i in 0..<(count - 1) {
        asm.cmp_rax_imm32(i)
        let next_label = block_label(func_index, instr.targets[i]) + "_多路下" +
          instr_index.to_string()
        let jne = asm.jcc_rel32_placeholder(CNotEqual)
        asm.add_label_fixup(jne, next_label)
        let target = instr.targets[i]
        if i < instr.target_args.length() && instr.target_args[i].length() > 0 {
          copy_block_args(asm, value_offsets, instr.target_args[i], func.blocks[target].params)
        }
        let jump = asm.jmp_rel32_placeholder()
        asm.add_label_fixup(jump, block_label(func_index, target))
        asm.define_label(next_label)
      }
      let last = count - 1
      let target = instr.targets[last]
      if last < instr.target_args.length() && instr.target_args[last].length() > 0 {
        copy_block_args(asm, value_offsets, instr.target_args[last], func.blocks[target].params)
      }
      let jump = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jump, block_label(func_index, target))
    }
    @ir.Return => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      match func.ret_ty {
        @ir.TUnit => ()
        ty => {
          if is_float_ty(ty) {
            load_float(asm, value_offsets, instr.operands[0], 0)
          } else {
            load_value(asm, value_offsets, instr.operands[0])
          }
        }
      }
      emit_epilogue(asm, epilogue_label)
    }
    @ir.Unreachable => asm.ud2()
    @ir.RefInc => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.test_reg_reg(RAX, RAX)
      let skip = block_label(func_index, 0) + "_增引跳过" + instr_index.to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, skip)
      asm.load_mem(RCX, RAX, 0, @ir.W64, false)
      asm.mov_reg_imm64(RDX, 1UL)
      asm.add_reg_reg(RCX, RDX)
      asm.store_mem(RAX, 0, RCX, @ir.W64)
      asm.define_label(skip)
    }
    @ir.RefDec => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.test_reg_reg(RAX, RAX)
      let skip = block_label(func_index, 0) + "_减引跳过" + instr_index.to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, skip)
      asm.load_mem(RCX, RAX, 0, @ir.W64, false)
      asm.mov_reg_imm64(RDX, 1UL)
      asm.sub_reg_reg(RCX, RDX)
      asm.store_mem(RAX, 0, RCX, @ir.W64)
      asm.define_label(skip)
    }
    @ir.RefReplace => {
      // 减少被替换值的引用计数，增加新值的引用计数，最后写入槽位。
      asm.mov_reg_mem_rbp(RDX, slot_offsets[instr.slot])
      asm.test_reg_reg(RDX, RDX)
      let skip_replaced = block_label(func_index, 0) + "_被替换值减引完成" + instr_index.to_string()
      let jz_replaced = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz_replaced, skip_replaced)
      asm.load_mem(RCX, RDX, 0, @ir.W64, false)
      asm.mov_reg_imm64(R11, 1UL)
      asm.sub_reg_reg(RCX, R11)
      asm.store_mem(RDX, 0, RCX, @ir.W64)
      asm.define_label(skip_replaced)
      load_value(asm, value_offsets, instr.operands[0])
      asm.test_reg_reg(RAX, RAX)
      let skip_new = block_label(func_index, 0) + "_替换新" + instr_index.to_string()
      let jz_new = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz_new, skip_new)
      asm.load_mem(RCX, RAX, 0, @ir.W64, false)
      asm.mov_reg_imm64(R11, 1UL)
      asm.add_reg_reg(RCX, R11)
      asm.store_mem(RAX, 0, RCX, @ir.W64)
      asm.define_label(skip_new)
      asm.mov_mem_rbp_reg(slot_offsets[instr.slot], RAX)
    }
    _ => emit_instruction_control_b(asm, module, func, func_index, value_offsets, slot_offsets, epilogue_label, instr, instr_index, target, cleanup_stack)
  }
}
