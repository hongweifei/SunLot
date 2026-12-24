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
    @ir.Call(result~, func=callee_index, args~) => {
      let callee = module.functions[callee_index.to_int()]
      let total = emit_call_args(asm, value_offsets, callee, args)
      ignore(
        asm.mov_abs_placeholder(
          16,
          @backend.FAbs64,
          @backend.FFunc(callee_index.to_int()),
          0,
        ),
      )
      asm.blr_reg(16)
      if total > 0 {
        asm.add_sp(total)
      }
      match result {
        Some(found) => if is_float_ty(callee.ret_ty) {
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, found, 9)
        } else {
          canonicalize(asm, func.value_ty_at(found), 0)
          store_value(asm, value_offsets, found, 0)
        }
        None => ()
      }
    }
    @ir.CallFallible(result~, func=callee_index, args~) => {
      let callee = module.functions[callee_index.to_int()]
      let total = emit_call_args(asm, value_offsets, callee, args)
      ignore(
        asm.mov_abs_placeholder(
          16,
          @backend.FAbs64,
          @backend.FFunc(callee_index.to_int()),
          0,
        ),
      )
      asm.blr_reg(16)
      if total > 0 {
        asm.add_sp(total)
      }
      if is_float_ty(callee.ret_ty) {
        asm.fmov_x_d(9, 0)
        store_value(asm, value_offsets, result, 9)
      } else {
        canonicalize(asm, func.value_ty_at(result), 0)
        store_value(asm, value_offsets, result, 0)
      }
    }
    @ir.TailCall(func=callee_index, args~) => {
      let callee = module.functions[callee_index.to_int()]
      let total = emit_call_args(asm, value_offsets, callee, args)
      ignore(
        asm.mov_abs_placeholder(
          16,
          @backend.FAbs64,
          @backend.FFunc(callee_index.to_int()),
          0,
        ),
      )
      asm.blr_reg(16)
      if total > 0 {
        asm.add_sp(total)
      }
      if is_float_ty(callee.ret_ty) {
        asm.fmov_x_d(0, 0)
      }
      emit_epilogue(asm, epilogue_label)
    }
    @ir.CallIndirect(result~, callee~, args~) => {
      let mut int_used = 1
      let mut float_used = 0
      let stack_args : Array[@ir.ValueId] = []
      for value in args {
        let ty = func.value_ty_at(value)
        if is_float_ty(ty) {
          if float_used < 8 {
            float_used = float_used + 1
          } else {
            stack_args.push(value)
          }
        } else if int_used < 8 {
          int_used = int_used + 1
        } else {
          stack_args.push(value)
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
      load_value(asm, value_offsets, callee, 9)
      asm.add_imm(15, 9, module.layout.closure_entry_offset())
      asm.ldr_u64(15, 15)
      asm.add_imm(9, 9, module.layout.closure_env_offset())
      asm.ldr_u64(0, 9)
      let mut int_index = 0
      let mut float_index = 0
      for value in args {
        let ty = func.value_ty_at(value)
        if is_float_ty(ty) {
          if float_index < 8 {
            load_float(asm, value_offsets, value, float_index)
            float_index = float_index + 1
          }
        } else if int_index < 7 {
          load_value(asm, value_offsets, value, int_index + 1)
          int_index = int_index + 1
        }
      }
      asm.blr_reg(15)
      if total > 0 {
        asm.add_sp(total)
      }
      match result {
        Some(found) => if is_float_ty(func.value_ty_at(found)) {
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, found, 9)
        } else {
          canonicalize(asm, func.value_ty_at(found), 0)
          store_value(asm, value_offsets, found, 0)
        }
        None => ()
      }
    }
    @ir.CallExternal(result~, external~, args~) => {
      let decl = module.externals[external.to_int()]
      if decl.is_syscall {
        if args.length() == 0 {
          abort("AArch64 后端：系统调用外部声明缺少调用编号。")
        }
        let rest : Array[@ir.ValueId] = []
        for i in 1..<args.length() {
          rest.push(args[i])
        }
        emit_syscall_sequence(asm, value_offsets, args[0], rest, target)
        match result {
          Some(found) => {
            canonicalize(asm, func.value_ty_at(found), 0)
            store_value(asm, value_offsets, found, 0)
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
          let total = emit_call_args(asm, value_offsets, callee, args)
          ignore(
            asm.mov_abs_placeholder(
              16,
              @backend.FAbs64,
              @backend.FFunc(target_func.to_int()),
              0,
            ),
          )
          asm.blr_reg(16)
          if total > 0 {
            asm.add_sp(total)
          }
          match result {
            Some(found) => if is_float_ty(callee.ret_ty) {
              asm.fmov_x_d(9, 0)
              store_value(asm, value_offsets, found, 9)
            } else {
              canonicalize(asm, func.value_ty_at(found), 0)
              store_value(asm, value_offsets, found, 0)
            }
            None => ()
          }
        } else if target == "windows" || target == "macos" || target == "linux" {
          let total = emit_external_args(asm, value_offsets, decl.params, args)
          ignore(
            asm.mov_abs_placeholder(
              16,
              @backend.FAbs64,
              @backend.FExternal(external.to_int()),
              0,
            ),
          )
          asm.ldr_u64(16, 16)
          asm.blr_reg(16)
          if total > 0 {
            asm.add_sp(total)
          }
          match result {
            Some(found) => {
              if is_float_ty(decl.ret_ty) {
                if is_f32_ty(decl.ret_ty) {
                  asm.fmov_w_s(9, 0)
                } else {
                  asm.fmov_x_d(9, 0)
                }
                store_value(asm, value_offsets, found, 9)
              } else {
                canonicalize(asm, func.value_ty_at(found), 0)
                store_value(asm, value_offsets, found, 0)
              }
            }
            None => ()
          }
        } else {
          abort("AArch64 后端：外部符号“" + decl.symbol + "”未在静态链接中提供。")
        }
      }
    }
    @ir.PlatformPrim(result~, intrinsic~, target~, args~) => {
      if !target.is_valid() || target.to_int() >= module.functions.length() {
        abort(
          "AArch64 后端：平台原语“" + @ir.platform_primitive_name(intrinsic) +
          "”目标函数编号越界。",
        )
      }
      let callee = module.function_at(target)
      let total = emit_call_args(asm, value_offsets, callee, args)
      ignore(
        asm.mov_abs_placeholder(
          16,
          @backend.FAbs64,
          @backend.FFunc(target.to_int()),
          0,
        ),
      )
      asm.blr_reg(16)
      if total > 0 {
        asm.add_sp(total)
      }
      match result {
        Some(found) => if is_float_ty(callee.ret_ty) {
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, found, 9)
        } else {
          canonicalize(asm, func.value_ty_at(found), 0)
          store_value(asm, value_offsets, found, 0)
        }
        None => ()
      }
    }
    @ir.Syscall(result~, number~, args~) => {
      emit_syscall_sequence(asm, value_offsets, number, args, target)
      match result {
        Some(found) => {
          canonicalize(asm, func.value_ty_at(found), 0)
          store_value(asm, value_offsets, found, 0)
        }
        None => ()
      }
    }
    _ => emit_instruction_control(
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
