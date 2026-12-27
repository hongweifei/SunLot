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
  match instr.kind {
    @ir.ConstInt(result~, value~) => {
      asm.mov_imm64(9, value.reinterpret_as_uint64())
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ConstFloat(result~, value~) => {
      let bits = if is_f32_ty(func.value_ty_at(result)) {
        Float::from_double(value).reinterpret_as_uint().to_uint64()
      } else {
        value.reinterpret_as_uint64()
      }
      asm.mov_imm64(9, bits)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ConstBool(result~, value~) => {
      asm.mov_imm64(9, if value { 1UL } else { 0UL })
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ConstChar(result~, value~) => {
      asm.mov_imm64(9, value.to_int64().reinterpret_as_uint64())
      store_value(asm, value_offsets, result, 9)
    }
    @ir.ConstText(result~, index~) | @ir.ConstBytes(result~, index~)
    | @ir.ConstTable(result~, index~) => {
      ignore(
        asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FConst(index.to_int()), 0),
      )
      store_value(asm, value_offsets, result, 9)
    }
    @ir.GetGlobal(result~, global~) => {
      ignore(
        asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FGlobal(global.to_int()), 0),
      )
      if @ir.is_vector(func.value_ty_at(result)) {
        asm.ldr_u64(10, 9)
        store_vector_half(asm, value_offsets, result, 10, 0)
        asm.add_imm(9, 9, 8)
        asm.ldr_u64(10, 9)
        store_vector_half(asm, value_offsets, result, 10, 1)
      } else {
        asm.ldr_u64(9, 9)
        store_value(asm, value_offsets, result, 9)
      }
    }
    @ir.SetGlobal(global~, value~) => {
      ignore(
        asm.mov_abs_placeholder(10, @backend.FAbs64, @backend.FGlobal(global.to_int()), 0),
      )
      if @ir.is_vector(func.value_ty_at(value)) {
        load_vector_half(asm, value_offsets, value, 9, 0)
        asm.str_u64(9, 10)
        load_vector_half(asm, value_offsets, value, 9, 1)
        asm.add_imm(10, 10, 8)
        asm.str_u64(9, 10)
      } else {
        load_value(asm, value_offsets, value, 9)
        asm.str_u64(9, 10)
      }
    }
    @ir.GlobalAddr(result~, global~) => {
      ignore(
        asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FGlobal(global.to_int()), 0),
      )
      store_value(asm, value_offsets, result, 9)
    }
    @ir.SlotRead(result~, slot~) => {
      if @ir.is_vector(func.value_ty_at(result)) {
        load_slot_half(asm, slot_offsets, slot, 9, 0)
        store_vector_half(asm, value_offsets, result, 9, 0)
        load_slot_half(asm, slot_offsets, slot, 9, 1)
        store_vector_half(asm, value_offsets, result, 9, 1)
      } else {
        emit_addr_x29(asm, slot_offsets[slot.to_int()])
        asm.ldr_u64(9, 16)
        store_value(asm, value_offsets, result, 9)
      }
    }
    @ir.SlotWrite(slot~, value~) => {
      if @ir.is_vector(func.value_ty_at(value)) {
        load_vector_half(asm, value_offsets, value, 9, 0)
        store_slot_half(asm, slot_offsets, slot, 9, 0)
        load_vector_half(asm, value_offsets, value, 9, 1)
        store_slot_half(asm, slot_offsets, slot, 9, 1)
      } else {
        load_value(asm, value_offsets, value, 9)
        emit_addr_x29(asm, slot_offsets[slot.to_int()])
        asm.str_u64(9, 16)
      }
    }
    @ir.SlotAddr(result~, slot~) => {
      emit_addr_x29(asm, slot_offsets[slot.to_int()])
      store_value(asm, value_offsets, result, 16)
    }
    @ir.FuncAddr(result~, func=target_func) => {
      ignore(
        asm.mov_abs_placeholder(9, @backend.FAbs64, @backend.FFunc(target_func.to_int()), 0),
      )
      store_value(asm, value_offsets, result, 9)
    }
    @ir.IntBin(op~, result~, lhs~, rhs~) => {
      load_value(asm, value_offsets, lhs, 9)
      load_value(asm, value_offsets, rhs, 10)
      let signed = match func.value_ty_at(result) {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      if op is @ir.IntDiv || op is @ir.IntRem {
        let nonzero = block_label(func_index, 0) + "_除数非零" +
          asm.pos().to_string()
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
      }
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.IntNeg(result~, src~) => {
      load_value(asm, value_offsets, src, 9)
      asm.neg_reg(9, 9)
      canonicalize(asm, func.value_ty_at(result), 9)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.IntCmp(pred~, result~, lhs~, rhs~) => {
      load_value(asm, value_offsets, lhs, 9)
      load_value(asm, value_offsets, rhs, 10)
      asm.cmp_reg(9, 10)
      let signed = match func.value_ty_at(lhs) {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      asm.cset_reg(9, pred_cond(pred, signed))
      store_value(asm, value_offsets, result, 9)
    }
    @ir.BoolNot(result~, src~) => {
      load_value(asm, value_offsets, src, 9)
      asm.mov_imm64(10, 1UL)
      asm.eor_reg(9, 9, 10)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.BoolBin(op~, result~, lhs~, rhs~) => {
      load_value(asm, value_offsets, lhs, 9)
      load_value(asm, value_offsets, rhs, 10)
      if op is @ir.BoolAnd {
        asm.and_reg(9, 9, 10)
      } else {
        asm.orr_reg(9, 9, 10)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.Convert(op~, result~, src~) => {
      match op {
        @ir.IntTrunc | @ir.IntExtend | @ir.IntZext | @ir.IntCast => {
          load_value(asm, value_offsets, src, 9)
          let src_ty = func.value_ty_at(src)
          let dst_ty = func.value_ty_at(result)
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
          store_value(asm, value_offsets, result, 9)
        }
        @ir.IntToFloat => {
          load_value(asm, value_offsets, src, 9)
          let src_signed = int_is_signed(func.value_ty_at(src))
          let dst_ty = func.value_ty_at(result)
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
          store_value(asm, value_offsets, result, 9)
        }
        @ir.FloatToInt => {
          load_float(asm, value_offsets, src, 0)
          let src_f32 = is_f32_ty(func.value_ty_at(src))
          let dst_signed = int_is_signed(func.value_ty_at(result))
          if src_f32 {
            if dst_signed {
              asm.fcvtzs_s(9, 0)
            } else {
              asm.fcvtzu_s(9, 0)
            }
          } else if dst_signed {
            asm.fcvtzs(9, 0)
          } else {
            asm.fcvtzu(9, 0)
          }
          canonicalize(asm, func.value_ty_at(result), 9)
          store_value(asm, value_offsets, result, 9)
        }
        @ir.FloatCast => {
          match (func.value_ty_at(src), func.value_ty_at(result)) {
            (@ir.TFloat(@ir.F32), @ir.TFloat(@ir.F64)) => {
              load_float(asm, value_offsets, src, 0)
              asm.fcvt_d_s(0, 0)
              asm.fmov_x_d(9, 0)
              store_value(asm, value_offsets, result, 9)
            }
            (@ir.TFloat(@ir.F64), @ir.TFloat(@ir.F32)) => {
              load_float(asm, value_offsets, src, 0)
              asm.fcvt_s_d(0, 0)
              asm.fmov_w_s(9, 0)
              store_value(asm, value_offsets, result, 9)
            }
            _ => abort("AArch64 后端：浮点精度转换类型不匹配。")
          }
        }
        @ir.Bitcast | @ir.RefToPtr | @ir.PtrToRef | @ir.PtrToInt
        | @ir.IntToPtr => {
          load_value(asm, value_offsets, src, 9)
          store_value(asm, value_offsets, result, 9)
        }
      }
    }
    @ir.FloatBin(op~, result~, lhs~, rhs~) => {
      load_float(asm, value_offsets, lhs, 0)
      load_float(asm, value_offsets, rhs, 1)
      let single = is_f32_ty(func.value_ty_at(result))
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
      }
      if single {
        asm.fmov_w_s(9, 0)
      } else {
        asm.fmov_x_d(9, 0)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.FloatNeg(result~, src~) => {
      load_float(asm, value_offsets, src, 0)
      let single = is_f32_ty(func.value_ty_at(result))
      if single {
        asm.fneg_s(0, 0)
        asm.fmov_w_s(9, 0)
      } else {
        asm.fneg(0, 0)
        asm.fmov_x_d(9, 0)
      }
      store_value(asm, value_offsets, result, 9)
    }
    @ir.FloatCmp(pred~, result~, lhs~, rhs~) => {
      load_float(asm, value_offsets, lhs, 0)
      load_float(asm, value_offsets, rhs, 1)
      if is_f32_ty(func.value_ty_at(lhs)) {
        asm.fcmp_s(0, 1)
      } else {
        asm.fcmp(0, 1)
      }
      asm.cset_reg(9, float_pred_cond(pred))
      store_value(asm, value_offsets, result, 9)
    }
    @ir.VectorMake(result~, low~, high~) => {
      load_value(asm, value_offsets, low, 9)
      store_vector_half(asm, value_offsets, result, 9, 0)
      load_value(asm, value_offsets, high, 9)
      store_vector_half(asm, value_offsets, result, 9, 1)
    }
    @ir.VectorSplat(result~, value~, shape~) => {
      load_value(asm, value_offsets, value, 9)
      splat_bits_aarch64(asm, shape)
      store_vector_half(asm, value_offsets, result, 9, 0)
      store_vector_half(asm, value_offsets, result, 9, 1)
    }
    @ir.VectorHalfExtract(result~, vector~, half~) => {
      let high = match half {
        @ir.LowHalf => 0
        @ir.HighHalf => 1
      }
      load_vector_half(asm, value_offsets, vector, 9, high)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.VectorBinary(op~, result~, lhs~, rhs~, shape~) =>
      emit_vector_binary_a64(asm, value_offsets, op, result, lhs, rhs, shape)
    @ir.VectorUnary(op~, result~, src~, shape~) =>
      emit_vector_unary_a64(asm, value_offsets, op, result, src, shape)
    @ir.VectorShift(op~, result~, src~, amount~, shape~) =>
      emit_vector_shift_a64(asm, value_offsets, op, result, src, amount, shape)
    @ir.VectorCompare(op~, result~, lhs~, rhs~, shape~) =>
      emit_vector_compare_a64(asm, value_offsets, op, result, lhs, rhs, shape)
    @ir.VectorReduce(op~, result~, src~, shape~) =>
      emit_vector_reduce_a64(asm, value_offsets, op, result, src, shape)
    @ir.VectorExtractLane(result~, vector~, shape~, lane~, signed~) =>
      emit_vector_extract_lane_a64(
        asm, value_offsets, result, vector, shape, lane, signed,
      )
    @ir.VectorReplaceLane(result~, vector~, value~, shape~, lane~) =>
      emit_vector_replace_lane_a64(
        asm, value_offsets, result, vector, value, shape, lane,
      )
    @ir.VectorLoad(result~, addr~, shape~) => {
      let _ = shape
      emit_vector_load_a64(asm, value_offsets, result, addr)
    }
    @ir.VectorStore(addr~, vector~, shape~) => {
      let _ = shape
      emit_vector_store_a64(asm, value_offsets, addr, vector)
    }
    _ => emit_instruction_memory(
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
