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
    @ir.Call | @ir.CallFallible | @ir.TailCall => {
      let callee = module.functions[instr.func_index]
      let total = emit_call_args(asm, value_offsets, callee, instr.operands)
      ignore(asm.mov_abs_placeholder(16, @backend.FAbs64, @backend.FFunc(instr.func_index), 0))
      asm.blr_reg(16)
      if total > 0 {
        asm.add_sp(total)
      }
      if op == @ir.TailCall {
        if is_float_ty(callee.ret_ty) {
          asm.fmov_x_d(0, 0)
        }
        emit_epilogue(asm, epilogue_label)
      } else if instr.result >= 0 {
        if is_float_ty(callee.ret_ty) {
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, instr.result, 9)
        } else {
          canonicalize(asm, func.values[instr.result], 0)
          store_value(asm, value_offsets, instr.result, 0)
        }
      }
    }
    @ir.CallIndirect => {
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
          if int_used < 8 {
            int_used = int_used + 1
          } else {
            stack_args.push(value)
          }
        }
      }
      let stack_bytes = stack_args.length() * 8
      let total = @ir.align_up(stack_bytes, 16)
      if total > 0 {
        asm.sub_sp(total)
        for i in 0..<stack_args.length() {
          load_value(asm, value_offsets, stack_args[i], 9)
          asm.add_imm(16, 31, i * 8)
          asm.str_u64(9, 16)
        }
      }
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.add_imm(15, 9, @ir.CLOSURE_ENTRY_OFFSET)
      asm.ldr_u64(15, 15)
      asm.add_imm(9, 9, @ir.CLOSURE_ENV_OFFSET)
      asm.ldr_u64(0, 9)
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
          if int_index < 7 {
            load_value(asm, value_offsets, value, int_index + 1)
            int_index = int_index + 1
          }
        }
      }
      asm.blr_reg(15)
      if total > 0 {
        asm.add_sp(total)
      }
      if instr.result >= 0 {
        if is_float_ty(func.values[instr.result]) {
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, instr.result, 9)
        } else {
          canonicalize(asm, func.values[instr.result], 0)
          store_value(asm, value_offsets, instr.result, 0)
        }
      }
    }
    @ir.CallExternal => {
      let decl = module.externals[instr.external_index]
      if decl.is_syscall {
        emit_syscall_sequence(asm, value_offsets, instr.operands, target)
        if instr.result >= 0 {
          canonicalize(asm, func.values[instr.result], 0)
          store_value(asm, value_offsets, instr.result, 0)
        }
      } else {
        let mut target_func = module.find_function(decl.symbol)
        if target_func < 0 {
          target_func = module.find_function(decl.name)
        }
        if target_func >= 0 {
          let callee = module.functions[target_func]
          let total = emit_call_args(asm, value_offsets, callee, instr.operands)
          ignore(asm.mov_abs_placeholder(16, @backend.FAbs64, @backend.FFunc(target_func), 0))
          asm.blr_reg(16)
          if total > 0 {
            asm.add_sp(total)
          }
          if instr.result >= 0 {
            if is_float_ty(callee.ret_ty) {
              asm.fmov_x_d(9, 0)
              store_value(asm, value_offsets, instr.result, 9)
            } else {
              canonicalize(asm, func.values[instr.result], 0)
              store_value(asm, value_offsets, instr.result, 0)
            }
          }
        } else if target == "windows" || target == "macos" {
          let total = emit_external_args(asm, value_offsets, decl.params, instr.operands)
          ignore(
            asm.mov_abs_placeholder(
              16,
              @backend.FAbs64,
              @backend.FExternal(instr.external_index),
              0,
            ),
          )
          asm.ldr_u64(16, 16)
          asm.blr_reg(16)
          if total > 0 {
            asm.add_sp(total)
          }
          if instr.result >= 0 {
            if is_float_ty(decl.ret_ty) {
              if is_f32_ty(decl.ret_ty) {
                asm.fmov_w_s(9, 0)
              } else {
                asm.fmov_x_d(9, 0)
              }
              store_value(asm, value_offsets, instr.result, 9)
            } else {
              canonicalize(asm, func.values[instr.result], 0)
              store_value(asm, value_offsets, instr.result, 0)
            }
          }
        } else {
          abort("AArch64 后端：外部符号“" + decl.symbol + "”未在静态链接中提供。")
        }
      }
    }
    @ir.PlatformPrim => {
      let target_func = module.find_function(instr.name)
      if target_func < 0 {
        abort("AArch64 后端：平台原语“" + instr.name + "”未在静态链接中提供。")
      }
      let callee = module.functions[target_func]
      let total = emit_call_args(asm, value_offsets, callee, instr.operands)
      ignore(asm.mov_abs_placeholder(16, @backend.FAbs64, @backend.FFunc(target_func), 0))
      asm.blr_reg(16)
      if total > 0 {
        asm.add_sp(total)
      }
      if instr.result >= 0 {
        if is_float_ty(callee.ret_ty) {
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, instr.result, 9)
        } else {
          canonicalize(asm, func.values[instr.result], 0)
          store_value(asm, value_offsets, instr.result, 0)
        }
      }
    }
    @ir.Syscall => {
      emit_syscall_sequence(asm, value_offsets, instr.operands, target)
      if instr.result >= 0 {
        canonicalize(asm, func.values[instr.result], 0)
        store_value(asm, value_offsets, instr.result, 0)
      }
    }
    _ => emit_instruction_control( asm, module, func, func_index, value_offsets, slot_offsets, epilogue_label, instr, instr_index, target, cleanup_stack)
  }
}
