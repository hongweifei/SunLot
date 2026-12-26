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
        Some(found) => store_call_result(
          asm, func, value_offsets, found, callee.ret_ty,
        )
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
      store_call_result(asm, func, value_offsets, result, callee.ret_ty)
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
      let types : Array[@ir.Ty] = []
      for value in args {
        types.push(func.value_ty_at(value))
      }
      let (placements, stack_bytes) = @gen.plan_arguments(types, 8, 8, 1, 0)
      let total = @ir.align_up(stack_bytes, 16)
      if total > 0 {
        asm.sub_sp(total)
        for i in 0..<args.length() {
          let placement = placements[i]
          if !placement.in_reg {
            if placement.is_vector {
              load_vector_half(asm, value_offsets, args[i], 9, 0)
              add_sp_offset(asm, placement.stack_offset)
              asm.str_u64(9, 16)
              load_vector_half(asm, value_offsets, args[i], 9, 1)
              add_sp_offset(asm, placement.stack_offset + 8)
              asm.str_u64(9, 16)
            } else {
              load_value(asm, value_offsets, args[i], 9)
              add_sp_offset(asm, placement.stack_offset)
              asm.str_u64(9, 16)
            }
          }
        }
      }
      // 先装载闭包入口与环境，再装入实参寄存器，避免环境覆盖实参。
      load_value(asm, value_offsets, callee, 15)
      asm.add_imm(9, 15, module.layout.closure_env_offset())
      asm.ldr_u64(10, 9)
      asm.add_imm(15, 15, module.layout.closure_entry_offset())
      asm.ldr_u64(15, 15)
      for i in 0..<args.length() {
        let placement = placements[i]
        if placement.in_reg {
          if placement.is_vector {
            load_vector_half(asm, value_offsets, args[i], placement.reg, 0)
            load_vector_half(asm, value_offsets, args[i], placement.reg + 1, 1)
          } else if placement.is_float {
            load_float(asm, value_offsets, args[i], placement.reg)
          } else {
            load_value(asm, value_offsets, args[i], placement.reg)
          }
        }
      }
      asm.mov_reg(0, 10)
      asm.blr_reg(15)
      if total > 0 {
        asm.add_sp(total)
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
            Some(found) => store_call_result(
              asm, func, value_offsets, found, decl.ret_ty,
            )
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
        Some(found) => store_call_result(
          asm, func, value_offsets, found, callee.ret_ty,
        )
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
