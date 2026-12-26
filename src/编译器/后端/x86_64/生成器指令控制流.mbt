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
  match instr.kind {
    @ir.Syscall(result~, number~, args~) => {
      emit_syscall_sequence(asm, value_offsets, number, args)
      match result {
        Some(found) => {
          canonicalize_ty(asm, func.value_ty_at(found))
          store_value(asm, value_offsets, found, RAX)
        }
        None => ()
      }
    }
    @ir.PlatformPrim(result~, intrinsic~, target~, args~) => {
      if !target.is_valid() || target.to_int() >= module.functions.length() {
        abort(
          "x86_64 后端：平台原语“" + @ir.platform_primitive_name(intrinsic) +
          "”目标函数编号越界。",
        )
      }
      let callee = module.function_at(target)
      let total = emit_call_args(asm, value_offsets, module, callee, args)
      let offset = asm.call_rel32_placeholder()
      asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(target.to_int()), 0)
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
    @ir.Jump(target~) => {
      let target_block = target.block
      if target.args.length() > 0 {
        copy_block_args(
          asm,
          func,
          value_offsets,
          target.args,
          func.blocks[target_block.to_int()].params,
        )
      }
      let offset = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(offset, block_label_id(func_index, target_block))
    }
    @ir.CondJump(cond~, then_target~, else_target~) => {
      load_value(asm, value_offsets, cond)
      asm.test_reg_reg(RAX, RAX)
      let else_stub = block_label_id(func_index, else_target.block) + "_分支" +
        instr_index.to_string()
      let jz_offset = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz_offset, else_stub)
      if then_target.args.length() > 0 {
        copy_block_args(
          asm,
          func,
          value_offsets,
          then_target.args,
          func.blocks[then_target.block.to_int()].params,
        )
      }
      let then_jump = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(then_jump, block_label_id(func_index, then_target.block))
      asm.define_label(else_stub)
      if else_target.args.length() > 0 {
        copy_block_args(
          asm,
          func,
          value_offsets,
          else_target.args,
          func.blocks[else_target.block.to_int()].params,
        )
      }
      let else_jump = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(else_jump, block_label_id(func_index, else_target.block))
    }
    @ir.Switch(scrutinee~, cases~) => {
      if cases.length() == 0 {
        abort("x86_64 后端：多路跳转缺少目标块。")
      }
      load_value(asm, value_offsets, scrutinee)
      let count = cases.length()
      for i in 0..<(count - 1) {
        let case_item = cases[i]
        asm.cmp_rax_imm32(case_item.tag)
        let next_label = block_label_id(func_index, case_item.target.block) + "_多路下" +
          instr_index.to_string()
        let jne = asm.jcc_rel32_placeholder(CNotEqual)
        asm.add_label_fixup(jne, next_label)
        let target = case_item.target
        if target.args.length() > 0 {
          copy_block_args(
            asm,
            func,
            value_offsets,
            target.args,
            func.blocks[target.block.to_int()].params,
          )
        }
        let jump = asm.jmp_rel32_placeholder()
        asm.add_label_fixup(jump, block_label_id(func_index, target.block))
        asm.define_label(next_label)
      }
      let last = cases[count - 1].target
      if last.args.length() > 0 {
        copy_block_args(
          asm,
          func,
          value_offsets,
          last.args,
          func.blocks[last.block.to_int()].params,
        )
      }
      let jump = asm.jmp_rel32_placeholder()
      asm.add_label_fixup(jump, block_label_id(func_index, last.block))
    }
    @ir.Return(value~) => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      match func.ret_ty {
        @ir.TUnit => ()
        ty => match value {
          Some(found) => if @ir.is_vector(ty) {
            load_vector_half(asm, value_offsets, found, RAX, 0)
            load_vector_half(asm, value_offsets, found, RDX, 1)
          } else if is_float_ty(ty) {
            load_float(asm, value_offsets, found, 0)
          } else {
            load_value(asm, value_offsets, found)
          }
          None => abort("x86_64 后端：有返回值函数缺少返回值。")
        }
      }
      emit_epilogue(asm, epilogue_label)
    }
    @ir.Unreachable => asm.ud2()
    @ir.RefInc(value~) => {
      load_value(asm, value_offsets, value)
      asm.test_reg_reg(RAX, RAX)
      let skip = block_label(func_index, 0) + "_增引跳过" + asm.pos().to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, skip)
      asm.load_mem(RCX, RAX, 0, @ir.W64, false)
      asm.mov_reg_imm64(RDX, 1UL)
      asm.add_reg_reg(RCX, RDX)
      asm.store_mem(RAX, 0, RCX, @ir.W64)
      asm.define_label(skip)
    }
    @ir.RefDec(value~) => {
      load_value(asm, value_offsets, value)
      asm.test_reg_reg(RAX, RAX)
      let skip = block_label(func_index, 0) + "_减引跳过" + asm.pos().to_string()
      let jz = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz, skip)
      asm.load_mem(RCX, RAX, 0, @ir.W64, false)
      asm.mov_reg_imm64(RDX, 1UL)
      asm.sub_reg_reg(RCX, RDX)
      asm.store_mem(RAX, 0, RCX, @ir.W64)
      asm.define_label(skip)
    }
    @ir.RefReplace(slot~, value~) => {
      // 减少被替换值的引用计数，增加新值的引用计数，最后写入槽位。
      asm.mov_reg_mem_rbp(RDX, slot_offsets[slot.to_int()])
      asm.test_reg_reg(RDX, RDX)
      let skip_replaced = block_label(func_index, 0) + "_被替换值减引完成" +
        asm.pos().to_string()
      let jz_replaced = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz_replaced, skip_replaced)
      asm.load_mem(RCX, RDX, 0, @ir.W64, false)
      asm.mov_reg_imm64(R11, 1UL)
      asm.sub_reg_reg(RCX, R11)
      asm.store_mem(RDX, 0, RCX, @ir.W64)
      asm.define_label(skip_replaced)
      load_value(asm, value_offsets, value)
      asm.test_reg_reg(RAX, RAX)
      let skip_new = block_label(func_index, 0) + "_替换新" + asm.pos().to_string()
      let jz_new = asm.jcc_rel32_placeholder(CEqual)
      asm.add_label_fixup(jz_new, skip_new)
      asm.load_mem(RCX, RAX, 0, @ir.W64, false)
      asm.mov_reg_imm64(R11, 1UL)
      asm.add_reg_reg(RCX, R11)
      asm.store_mem(RAX, 0, RCX, @ir.W64)
      asm.define_label(skip_new)
      asm.mov_mem_rbp_reg(slot_offsets[slot.to_int()], RAX)
    }
    _ => emit_instruction_control_b(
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
