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
  match instr.kind {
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
      ignore(asm.b_placeholder(block_label_id(func_index, target_block)))
    }
    @ir.CondJump(cond~, then_target~, else_target~) => {
      load_value(asm, value_offsets, cond, 9)
      let else_stub = block_label_id(func_index, else_target.block) + "_分支" +
        asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, else_stub))
      if then_target.args.length() > 0 {
        copy_block_args(
          asm,
          func,
          value_offsets,
          then_target.args,
          func.blocks[then_target.block.to_int()].params,
        )
      }
      ignore(asm.b_placeholder(block_label_id(func_index, then_target.block)))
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
      ignore(asm.b_placeholder(block_label_id(func_index, else_target.block)))
    }
    @ir.Switch(scrutinee~, cases~) => {
      if cases.length() == 0 {
        abort("AArch64 后端：多路跳转缺少目标块。")
      }
      load_value(asm, value_offsets, scrutinee, 9)
      let count = cases.length()
      for i in 0..<(count - 1) {
        let case_item = cases[i]
        asm.mov_imm64(10, case_item.tag.to_int64().reinterpret_as_uint64())
        asm.cmp_reg(9, 10)
        let next_label = block_label_id(func_index, case_item.target.block) + "_多路下" +
          asm.pos().to_string()
        ignore(asm.bcond_placeholder(CNe, next_label))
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
        ignore(asm.b_placeholder(block_label_id(func_index, target.block)))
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
      ignore(asm.b_placeholder(block_label_id(func_index, last.block)))
    }
    @ir.Return(value~) => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      match func.ret_ty {
        @ir.TUnit => ()
        ty => match value {
          Some(found) => if @ir.is_vector(ty) {
            load_vector_half(asm, value_offsets, found, 0, 0)
            load_vector_half(asm, value_offsets, found, 1, 1)
          } else if is_float_ty(ty) {
            load_float(asm, value_offsets, found, 0)
          } else {
            load_value(asm, value_offsets, found, 0)
          }
          None => abort("AArch64 后端：有返回值函数缺少返回值。")
        }
      }
      emit_epilogue(asm, epilogue_label)
    }
    @ir.Unreachable => asm.brk()
    @ir.RefInc(value~) => {
      load_value(asm, value_offsets, value, 9)
      let skip = block_label(func_index, 0) + "_引用跳过" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      asm.add_reg(10, 10, 11)
      asm.str_u64(10, 9)
      asm.define_label(skip)
    }
    @ir.RefDec(value~) => {
      load_value(asm, value_offsets, value, 9)
      let skip = block_label(func_index, 0) + "_引用跳过" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      asm.sub_reg(10, 10, 11)
      asm.str_u64(10, 9)
      asm.define_label(skip)
    }
    @ir.RefReplace(slot~, value~) => {
      emit_addr_x29(asm, slot_offsets[slot.to_int()])
      asm.ldr_u64(9, 16)
      let skip_replaced = block_label(func_index, 0) + "_被替换值减引完成" +
        asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip_replaced))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      asm.sub_reg(10, 10, 11)
      asm.str_u64(10, 9)
      asm.define_label(skip_replaced)
      load_value(asm, value_offsets, value, 9)
      let skip_new = block_label(func_index, 0) + "_替换新" + asm.pos().to_string()
      ignore(asm.cbz_placeholder(9, skip_new))
      asm.ldr_u64(10, 9)
      asm.mov_imm64(11, 1UL)
      asm.add_reg(10, 10, 11)
      asm.str_u64(10, 9)
      asm.define_label(skip_new)
      emit_addr_x29(asm, slot_offsets[slot.to_int()])
      asm.str_u64(9, 16)
    }
    @ir.Safepoint(..) | @ir.RootPush(..) | @ir.RootPop(..)
    | @ir.CleanupPush(..) => ()
    @ir.CleanupPop => {
      if cleanup_stack.length() == 0 {
        abort("AArch64 后端：清理弹出时清理栈为空。")
      }
      let top : Array[Int] = [cleanup_stack[cleanup_stack.length() - 1]]
      emit_cleanup_actions(asm, module, value_offsets, func, top)
    }
    @ir.CleanupExitTo(depth~) => {
      if depth < 0 || depth > cleanup_stack.length() {
        abort("AArch64 后端：清理退出深度越界。")
      }
      let actions : Array[Int] = []
      for i in depth..<cleanup_stack.length() {
        actions.push(cleanup_stack[i])
      }
      emit_cleanup_actions(asm, module, value_offsets, func, actions)
    }
    @ir.BranchError(error~, ok_block~, err_block~) => {
      load_value(asm, value_offsets, error, 9)
      asm.add_imm(9, 9, module.layout.payload_offset())
      asm.ldr_u64(9, 9)
      let ok_label = block_label_id(func_index, ok_block)
      let err_label = block_label_id(func_index, err_block)
      let err_stub = block_label(func_index, 0) + "_错误边" +
        asm.pos().to_string()
      ignore(asm.cbnz_placeholder(9, err_stub))
      ignore(asm.b_placeholder(ok_label))
      asm.define_label(err_stub)
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      ignore(asm.b_placeholder(err_label))
    }
    @ir.NewErrorResult(result~, ok~, error~) => {
      emit_alloc_const(
        asm,
        module,
        4UL,
        (module.layout.word_bytes() * 2).to_int64().reinterpret_as_uint64(),
      )
      asm.mov_reg(9, 0)
      load_value(asm, value_offsets, error, 10)
      let ok_label = block_label(func_index, 0) + "_结果正常" +
        asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_结果完" +
        asm.pos().to_string()
      ignore(asm.cbz_placeholder(10, ok_label))
      asm.mov_imm64(11, 1UL)
      asm.add_imm(16, 9, module.layout.payload_offset())
      asm.str_u64(11, 16)
      asm.add_imm(16, 9, module.layout.result_value_offset())
      asm.str_u64(10, 16)
      ignore(asm.b_placeholder(done_label))
      asm.define_label(ok_label)
      asm.mov_imm64(11, 0UL)
      asm.add_imm(16, 9, module.layout.payload_offset())
      asm.str_u64(11, 16)
      load_value(asm, value_offsets, ok, 10)
      asm.add_imm(16, 9, module.layout.result_value_offset())
      asm.str_u64(10, 16)
      asm.define_label(done_label)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.UnwrapNormal(result~, error_result~) => {
      load_value(asm, value_offsets, error_result, 9)
      asm.add_imm(10, 9, module.layout.payload_offset())
      asm.ldr_u64(10, 10)
      let err_label = block_label(func_index, 0) + "_正常错误" +
        asm.pos().to_string()
      let done_label = block_label(func_index, 0) + "_正常完" +
        asm.pos().to_string()
      ignore(asm.cbnz_placeholder(10, err_label))
      asm.add_imm(9, 9, module.layout.result_value_offset())
      asm.ldr_u64(9, 9)
      ignore(asm.b_placeholder(done_label))
      asm.define_label(err_label)
      asm.mov_imm64(9, 0UL)
      asm.define_label(done_label)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.GetError(result~, error_result~) => {
      load_value(asm, value_offsets, error_result, 9)
      asm.add_imm(9, 9, module.layout.result_value_offset())
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.Raise(error~) => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      load_value(asm, value_offsets, error, 0)
      emit_epilogue(asm, epilogue_label)
    }
    @ir.ReturnError(value~) => {
      emit_cleanup_actions(asm, module, value_offsets, func, cleanup_stack)
      load_value(asm, value_offsets, value, 0)
      emit_epilogue(asm, epilogue_label)
    }
    _ => ()
  }
}
