fn emit_instruction(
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
    @ir.ConstInt => {
      asm.mov_imm64(9, instr.int_value.reinterpret_as_uint64())
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ConstFloat => {
      let bits = if is_f32_ty(func.values[instr.result]) {
        Float::from_double(instr.float_value).reinterpret_as_uint().to_uint64()
      } else {
        instr.float_value.reinterpret_as_uint64()
      }
      asm.mov_imm64(9, bits)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ConstBool => {
      asm.mov_imm64(9, if instr.bool_value { 1UL } else { 0UL })
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ConstChar => {
      asm.mov_imm64(9, instr.char_value.to_int64().reinterpret_as_uint64())
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.ConstText | @ir.ConstBytes | @ir.ConstTable => {
      ignore(asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FConst(instr.const_index), 0))
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.GetGlobal => {
      ignore(asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FGlobal(instr.global), 0))
      asm.ldr_u64(9, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.SetGlobal => {
      ignore(asm.mov_abs_placeholder(10, @backend.FAbs64, @backend.FGlobal(instr.global), 0))
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.str_u64(9, 10)
    }
    @ir.GlobalAddr => {
      ignore(asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FGlobal(instr.global), 0))
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.SlotRead => {
      emit_addr_x29(asm, slot_offsets[instr.slot])
      asm.ldr_u64(9, 16)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.SlotWrite => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      emit_addr_x29(asm, slot_offsets[instr.slot])
      asm.str_u64(9, 16)
    }
    @ir.SlotAddr => {
      emit_addr_x29(asm, slot_offsets[instr.slot])
      store_value(asm, value_offsets, instr.result, 16)
    }
    @ir.FuncAddr => {
      ignore(asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FFunc(instr.func_index), 0))
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.IntAdd | @ir.IntSub | @ir.IntMul | @ir.IntAnd | @ir.IntOr | @ir.IntXor
    | @ir.IntDiv | @ir.IntRem | @ir.IntShl | @ir.IntShr => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      let signed = match func.values[instr.result] {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      if op == @ir.IntDiv || op == @ir.IntRem {
        let nonzero = block_label(func_index, 0) + "_除数非零" + asm.pos().to_string()
        ignore(asm.cbnz_placeholder(10, nonzero))
        asm.brk()
        asm.define_label(nonzero)
      }
      match op {
        @ir.IntAdd => asm.add_reg(9, 9, 10)
        @ir.IntSub => asm.sub_reg(9, 9, 10)
        @ir.IntMul => asm.mul_reg(9, 9, 10)
        @ir.IntAnd => asm.and_reg(9, 9, 10)
        @ir.IntOr => asm.orr_reg(9, 9, 10)
        @ir.IntXor => asm.eor_reg(9, 9, 10)
        @ir.IntDiv => if signed {
          asm.sdiv_reg(9, 9, 10)
        } else {
          asm.udiv_reg(9, 9, 10)
        }
        @ir.IntRem => {
          if signed {
            asm.sdiv_reg(11, 9, 10)
          } else {
            asm.udiv_reg(11, 9, 10)
          }
          asm.msub_reg(9, 9, 10, 11)
        }
        @ir.IntShl => asm.lsl_reg(9, 9, 10)
        @ir.IntShr => if signed {
          asm.asr_reg(9, 9, 10)
        } else {
          asm.lsr_reg(9, 9, 10)
        }
        _ => ()
      }
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.IntNeg => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.neg_reg(9, 9)
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.IntCmp => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      asm.cmp_reg(9, 10)
      let signed = match func.values[instr.operands[0]] {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      asm.cset_reg(9, pred_cond(instr.pred, signed))
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.BoolNot => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      asm.mov_imm64(10, 1UL)
      asm.eor_reg(9, 9, 10)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.BoolAnd | @ir.BoolOr => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      load_value(asm, value_offsets, instr.operands[1], 10)
      if op == @ir.BoolAnd {
        asm.and_reg(9, 9, 10)
      } else {
        asm.orr_reg(9, 9, 10)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.IntTrunc | @ir.IntExtend | @ir.IntZext | @ir.IntCast => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      let src_ty = func.values[instr.operands[0]]
      let dst_ty = func.values[instr.result]
      match op {
        @ir.IntExtend => match int_width(src_ty) {
          @ir.I8 => asm.sxtb(9, 9)
          @ir.I16 => asm.sxth(9, 9)
          @ir.I32 => asm.sxtw(9, 9)
          @ir.I64 => ()
        }
        @ir.IntZext => match int_width(src_ty) {
          @ir.I8 => asm.uxtb(9, 9)
          @ir.I16 => asm.uxth(9, 9)
          @ir.I32 => asm.mov_reg32(9, 9)
          @ir.I64 => ()
        }
        _ => ()
      }
      canonicalize(asm, dst_ty, 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.IntToFloat => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      let src_signed = int_is_signed(func.values[instr.operands[0]])
      let dst_ty = func.values[instr.result]
      if is_f32_ty(dst_ty) {
        if src_signed {
          asm.scvtf_s(0, 9)
        } else {
          asm.ucvtf_s(0, 9)
        }
        asm.fmov_w_s(9, 0)
      } else {
        if src_signed {
          asm.scvtf(0, 9)
        } else {
          asm.ucvtf(0, 9)
        }
        asm.fmov_x_d(9, 0)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.FloatToInt => {
      load_float(asm, value_offsets, instr.operands[0], 0)
      let src_f32 = is_f32_ty(func.values[instr.operands[0]])
      let dst_signed = int_is_signed(func.values[instr.result])
      if src_f32 {
        if dst_signed {
          asm.fcvtzs_s(9, 0)
        } else {
          asm.fcvtzu_s(9, 0)
        }
      } else {
        if dst_signed {
          asm.fcvtzs(9, 0)
        } else {
          asm.fcvtzu(9, 0)
        }
      }
      canonicalize(asm, func.values[instr.result], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.FloatCast => {
      match (func.values[instr.operands[0]], func.values[instr.result]) {
        (@ir.TFloat(@ir.F32), @ir.TFloat(@ir.F64)) => {
          load_float(asm, value_offsets, instr.operands[0], 0)
          asm.fcvt_d_s(0, 0)
          asm.fmov_x_d(9, 0)
          store_value(asm, value_offsets, instr.result, 9)
        }
        (@ir.TFloat(@ir.F64), @ir.TFloat(@ir.F32)) => {
          load_float(asm, value_offsets, instr.operands[0], 0)
          asm.fcvt_s_d(0, 0)
          asm.fmov_w_s(9, 0)
          store_value(asm, value_offsets, instr.result, 9)
        }
        _ => abort("AArch64 后端：浮点精度转换类型不匹配。")
      }
    }
    @ir.Bitcast => {
      load_value(asm, value_offsets, instr.operands[0], 9)
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.FloatAdd | @ir.FloatSub | @ir.FloatMul | @ir.FloatDiv => {
      load_float(asm, value_offsets, instr.operands[0], 0)
      load_float(asm, value_offsets, instr.operands[1], 1)
      let single = is_f32_ty(func.values[instr.result])
      match op {
        @ir.FloatAdd => if single {
          asm.fadd_s(0, 0, 1)
        } else {
          asm.fadd(0, 0, 1)
        }
        @ir.FloatSub => if single {
          asm.fsub_s(0, 0, 1)
        } else {
          asm.fsub(0, 0, 1)
        }
        @ir.FloatMul => if single {
          asm.fmul_s(0, 0, 1)
        } else {
          asm.fmul(0, 0, 1)
        }
        @ir.FloatDiv => if single {
          asm.fdiv_s(0, 0, 1)
        } else {
          asm.fdiv(0, 0, 1)
        }
        _ => ()
      }
      if single {
        asm.fmov_w_s(9, 0)
      } else {
        asm.fmov_x_d(9, 0)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.FloatNeg => {
      load_float(asm, value_offsets, instr.operands[0], 0)
      let single = is_f32_ty(func.values[instr.result])
      if single {
        asm.fneg_s(0, 0)
        asm.fmov_w_s(9, 0)
      } else {
        asm.fneg(0, 0)
        asm.fmov_x_d(9, 0)
      }
      store_value(asm, value_offsets, instr.result, 9)
    }
    @ir.FloatCmp => {
      load_float(asm, value_offsets, instr.operands[0], 0)
      load_float(asm, value_offsets, instr.operands[1], 1)
      if is_f32_ty(func.values[instr.operands[0]]) {
        asm.fcmp_s(0, 1)
      } else {
        asm.fcmp(0, 1)
      }
      let cond = match instr.pred {
        @ir.PEqual => CEq
        @ir.PNotEqual => CNe
        @ir.PLess => CMi
        @ir.PLessEqual => CLs
        @ir.PGreater => CGt
        @ir.PGreaterEqual => CGe
      }
      asm.cset_reg(9, cond)
      store_value(asm, value_offsets, instr.result, 9)
    }
    _ => emit_instruction_memory( asm, module, func, func_index, value_offsets, slot_offsets, epilogue_label, instr, instr_index, target, cleanup_stack)
  }
}
