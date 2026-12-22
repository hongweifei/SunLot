fn emit_instruction_control(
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
    @ir.Jump => {
      let target_block = instr.targets[0]
      if instr.target_args.length() > 0 {
        copy_block_args(asm, value_offsets, instr.target_args[0], func.blocks[target_block].params)
      }
      ignore(asm.b_placeholder(block_label(func_index, target_block)))
    }
    @ir.CondJump => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      let else_stub = block_label(func_index, instr.targets[1]) + "_分支" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, else_stub))
      let then_target = instr.targets[0]
      if instr.target_args.length() > 0 {
        copy_block_args(asm, value_offsets, instr.target_args[0], func.blocks[then_target].params)
      }
      ignore(asm.b_placeholder(block_label(func_index, then_target)))
      asm.define_label(else_stub)
      let else_target = instr.targets[1]
      if instr.target_args.length() > 1 {
        copy_block_args(asm, value_offsets, instr.target_args[1], func.blocks[else_target].params)
      }
      ignore(asm.b_placeholder(block_label(func_index, else_target)))
    }
    @ir.Switch => {
      if instr.targets.length() == 0 {
        abort("AArch64 后端：多路跳转缺少目标块。")
      }
      load_value(asm, value_offsets, instr.operands[0], 9)
      let count = instr.targets.length()
      for i in 0..<(count - 1) {
        asm.mov_imm64(10, i.to_int64().reinterpret_as_uint64())
        asm.cmp_reg(9, 10)
        let next_label = block_label(func_index, instr.targets[i]) + "_多路下" + asm.pos().to_string()
        ignore(asm.bcond_placeholder(CNe, next_label))
        let target_block = instr.targets[i]
        if i < instr.target_args.length() && instr.target_args[i].length() > 0 {
          copy_block_args(asm, value_offsets, instr.target_args[i], func.blocks[target_block].params)
        }
        ignore(asm.b_placeholder(block_label(func_index, target_block)))
        asm.define_label(next_label)
      }
      let last = count - 1
      let target_block = instr.targets[last]
      if last < instr.target_args.length() && instr.target_args[last].length() > 0 {
        copy_block_args(asm, value_offsets, instr.target_args[last], func.blocks[target_block].params)
      }
      ignore(asm.b_placeholder(block_label(func_index, target_block)))
    }
    @ir.Return => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      match func.ret_ty {
        @ir.TUnit => ()
        ty => if is_float_ty(ty) {
          load_float(asm, value_offsets, instr.operands[0], 0)
        } else {
          load_value(asm, value_offsets, instr.operands[0], 0)
        }
      }
      emit_epilogue(asm, epilogue_label)
    }
    @ir.Unreachable => asm.brk()
    @ir.RefInc | @ir.RefDec => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      let skip = block_label(func_index, 0) + "_引用跳过" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      if op == @ir.RefInc {
        asm.add_reg(10, 10, 11)
      } else {
        asm.sub_reg(10, 10, 11)
      }
      asm.str_u64(10, 9)
      asm.define_label(skip)
    }
    @ir.RefReplace => {
      emit_addr_x29(asm, slot_offsets[instr.slot])
      asm.ldr_u64(9, 16)
      let skip_replaced = block_label(func_index, 0) + "_被替换值减引完成" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip_replaced))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      asm.sub_reg(10, 10, 11)
      asm.str_u64(10, 9)
      asm.define_label(skip_replaced)
      load_value(asm, value_offsets, instr.operands[0], 9)
      let skip_new = block_label(func_index, 0) + "_替换新" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip_new))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      asm.add_reg(10, 10, 11)
      asm.str_u64(10, 9)
      asm.define_label(skip_new)
      emit_addr_x29(asm, slot_offsets[instr.slot])
      asm.str_u64(9, 16)
    }
    @ir.Safepoint | @ir.RootPush | @ir.RootPop | @ir.MemBarrier | @ir.CleanupPush => ()
    @ir.CleanupPop => {
      if cleanup_stack.length() == 0 {
        abort("AArch64 后端：清理弹出时清理栈为空。")
      }
      let top : Array[Int] = [cleanup_stack[cleanup_stack.length() - 1]]
      emit_cleanup_actions(asm, module, value_offsets, func, top)
    }
    @ir.CleanupExitTo => {
      let depth = instr.field_index
      if depth < 0 || depth > cleanup_stack.length() {
        abort("AArch64 后端：清理退出深度越界。")
      }
      let actions : Array[Int] = []
      for i in depth..<cleanup_stack.length() {
        actions.push(cleanup_stack[i])
      }
      emit_cleanup_actions(asm, module, value_offsets, func, actions)
    }
    @ir.BranchError => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, @ir.PAYLOAD_OFFSET)
      asm.ldr_u64(9, 9)
      let ok_label = block_label(func_index, instr.targets[0])
      let err_label = block_label(func_index, instr.targets[1])
      let err_stub = block_label(func_index, 0) + "_错误边" + asm.pos().to_string()
      ignore(asm.cbnz_placeholder(9, err_stub))
      ignore(asm.b_placeholder(ok_label))
      asm.define_label(err_stub)
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      ignore(asm.b_placeholder(err_label))
    }
    @ir.NewErrorResult => {
      emit_alloc_const(asm, module, 4UL, 16UL)
      asm.mov_reg(9, 0)
      load_value(asm, value_offsets, instr.operands[1], 10)
      let ok_label = block_label(func_index, 0) + "_结果正常" + asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_结果完" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(10, ok_label))
      asm.mov_imm64(11, 1UL)
      asm.add_imm(16, 9, @ir.PAYLOAD_OFFSET)
      asm.str_u64(11, 16)
      asm.add_imm(16, 9, 24)
      asm.str_u64(10, 16)
      ignore(asm.b_placeholder(done_label))
      asm.define_label(ok_label)
      asm.mov_imm64(11, 0UL)
      asm.add_imm(16, 9, @ir.PAYLOAD_OFFSET)
      asm.str_u64(11, 16)
      load_value(asm, value_offsets, instr.operands[0], 10)
      asm.add_imm(16, 9, 24)
      asm.str_u64(10, 16)
      asm.define_label(done_label)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.UnwrapNormal => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(10, 9, @ir.PAYLOAD_OFFSET)
      asm.ldr_u64(10, 10)
      let err_label = block_label(func_index, 0) + "_正常错误" + asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_正常完" + asm.pos().to_string()
      ignore(asm.cbnz_placeholder(10, err_label))
      asm.add_imm(9, 9, 24)
      asm.ldr_u64(9, 9)
      ignore(asm.b_placeholder(done_label))
      asm.define_label(err_label)
      asm.mov_imm64(9, 0UL)
      asm.define_label(done_label)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.GetError => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(9, 9, 24)
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.Raise | @ir.ReturnError => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      load_value(asm, value_offsets, instr.operands[0], 0)
      emit_epilogue(asm, epilogue_label)
    }
    _ => ()
  }
}
