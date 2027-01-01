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
      asm.mov_reg_imm64(RAX, value.reinterpret_as_uint64())
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ConstFloat(result~, value~) => {
      // 单精度常量按 32 位位模式存放，与双精度栈单元共用 8 字节槽。
      let bits = if func.value_ty_at(result) is @ir.TFloat(@ir.F32) {
        Float::from_double(value).reinterpret_as_uint().to_uint64()
      } else {
        value.reinterpret_as_uint64()
      }
      asm.mov_reg_imm64(RAX, bits)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ConstBool(result~, value~) => {
      asm.mov_reg_imm64(RAX, if value { 1UL } else { 0UL })
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ConstChar(result~, value~) => {
      asm.mov_reg_imm64(RAX, value.to_int64().reinterpret_as_uint64())
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.ConstText(result~, index~) | @ir.ConstBytes(result~, index~)
    | @ir.ConstTable(result~, index~) => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FConst(index.to_int()), 0)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.GetGlobal(result~, global~) => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FGlobal(global.to_int()), 0)
      if @ir.is_vector(func.value_ty_at(result)) {
        asm.load_mem(RDX, RAX, 0, @ir.W64, true)
        store_vector_half(asm, value_offsets, result, RDX, 0)
        asm.load_mem(RDX, RAX, 8, @ir.W64, true)
        store_vector_half(asm, value_offsets, result, RDX, 1)
      } else {
        asm.load_mem(RAX, RAX, 0, @ir.W64, true)
        store_value(asm, value_offsets, result, RAX)
      }
    }
    @ir.SetGlobal(global~, value~) => {
      let start = asm.pos()
      asm.mov_reg_imm64(RDX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FGlobal(global.to_int()), 0)
      if @ir.is_vector(func.value_ty_at(value)) {
        load_vector_half(asm, value_offsets, value, RAX, 0)
        asm.store_mem(RDX, 0, RAX, @ir.W64)
        load_vector_half(asm, value_offsets, value, RAX, 1)
        asm.store_mem(RDX, 8, RAX, @ir.W64)
      } else {
        load_value(asm, value_offsets, value)
        asm.store_mem(RDX, 0, RAX, @ir.W64)
      }
    }
    @ir.GlobalAddr(result~, global~) => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FGlobal(global.to_int()), 0)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.SlotRead(result~, slot~) => {
      if @ir.is_vector(func.value_ty_at(result)) {
        load_slot_half(asm, slot_offsets, slot, RAX, 0)
        store_vector_half(asm, value_offsets, result, RAX, 0)
        load_slot_half(asm, slot_offsets, slot, RAX, 1)
        store_vector_half(asm, value_offsets, result, RAX, 1)
      } else {
        asm.mov_reg_mem_rbp(RAX, slot_offsets[slot.to_int()])
        store_value(asm, value_offsets, result, RAX)
      }
    }
    @ir.SlotWrite(slot~, value~) => {
      if @ir.is_vector(func.value_ty_at(value)) {
        load_vector_half(asm, value_offsets, value, RAX, 0)
        store_slot_half(asm, slot_offsets, slot, RAX, 0)
        load_vector_half(asm, value_offsets, value, RAX, 1)
        store_slot_half(asm, slot_offsets, slot, RAX, 1)
      } else {
        load_value(asm, value_offsets, value)
        asm.mov_mem_rbp_reg(slot_offsets[slot.to_int()], RAX)
      }
    }
    @ir.SlotAddr(result~, slot~) => {
      asm.lea_reg_rbp(RAX, slot_offsets[slot.to_int()])
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.FuncAddr(result~, func=target_func) => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FFunc(target_func.to_int()), 0)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.IntBin(op~, result~, lhs~, rhs~) => {
      load_value(asm, value_offsets, lhs)
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, rhs)
      asm.mov_reg_reg(RDX, RAX)
      // rax = 左，rdx = 右；将左移回 rax。
      asm.mov_reg_reg(RAX, RCX)
      let signed = match func.value_ty_at(result) {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      match op {
        @ir.IntAdd => asm.add_reg_reg(RAX, RDX)
        @ir.IntSub => asm.sub_reg_reg(RAX, RDX)
        @ir.IntMul => asm.imul_reg_reg(RAX, RDX)
        @ir.IntAnd => asm.and_reg_reg(RAX, RDX)
        @ir.IntOr => asm.or_reg_reg(RAX, RDX)
        @ir.IntXor => asm.xor_reg_reg(RAX, RDX)
        @ir.IntDiv | @ir.IntRem => {
          // 除数移入 rcx，使 cqo 仅改写 rdx。
          asm.mov_reg_reg(RCX, RDX)
          if signed {
            asm.cqo()
            asm.idiv_reg(RCX)
          } else {
            asm.xor_reg_reg(RDX, RDX)
            asm.div_reg(RCX)
          }
          if op is @ir.IntRem {
            asm.mov_reg_reg(RAX, RDX)
          }
        }
        @ir.IntShl => {
          asm.mov_reg_reg(RCX, RDX)
          asm.shift_reg_cl(4, RAX)
        }
        @ir.IntShr => {
          asm.mov_reg_reg(RCX, RDX)
          if signed {
            asm.shift_reg_cl(7, RAX)
          } else {
            asm.shift_reg_cl(5, RAX)
          }
        }
      }
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.IntNeg(result~, src~) => {
      load_value(asm, value_offsets, src)
      asm.neg_reg(RAX)
      canonicalize_ty(asm, func.value_ty_at(result))
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.IntCmp(pred~, result~, lhs~, rhs~) => {
      load_value(asm, value_offsets, lhs)
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, rhs)
      asm.mov_reg_reg(RDX, RAX)
      asm.cmp_reg_reg(RCX, RDX)
      let signed = match func.value_ty_at(lhs) {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      asm.setcc_al(pred_cond(pred, signed))
      asm.movzx_rax_al()
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.BoolNot(result~, src~) => {
      load_value(asm, value_offsets, src)
      asm.mov_reg_imm64(RCX, 1UL)
      asm.xor_reg_reg(RAX, RCX)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.BoolBin(op~, result~, lhs~, rhs~) => {
      load_value(asm, value_offsets, lhs)
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, rhs)
      if op is @ir.BoolAnd {
        asm.and_reg_reg(RCX, RAX)
      } else {
        asm.or_reg_reg(RCX, RAX)
      }
      store_value(asm, value_offsets, result, RCX)
    }
    @ir.Convert(op~, result~, src~) => {
      match op {
        @ir.IntTrunc | @ir.IntExtend | @ir.IntZext | @ir.IntCast => {
          load_value(asm, value_offsets, src)
          let src_ty = func.value_ty_at(src)
          let dst_ty = func.value_ty_at(result)
          match op {
            @ir.IntExtend => match src_ty {
              @ir.TInt(@ir.I8, _) => asm.movsx_rax_al()
              @ir.TInt(@ir.I16, _) => asm.movsx_rax_ax()
              @ir.TInt(@ir.I32, _) => asm.movsxd_rax_eax()
              _ => ()
            }
            @ir.IntZext => match src_ty {
              @ir.TInt(@ir.I8, _) => asm.movzx_rax_al()
              @ir.TInt(@ir.I16, _) => asm.movzx_rax_ax()
              @ir.TInt(@ir.I32, _) => asm.movzx_rax_eax()
              _ => ()
            }
            _ => ()
          }
          canonicalize_ty(asm, dst_ty)
          store_value(asm, value_offsets, result, RAX)
        }
        @ir.IntToFloat => {
          load_value(asm, value_offsets, src)
          let src_ty = func.value_ty_at(src)
          let dst_ty = func.value_ty_at(result)
          let f32_dst = match dst_ty {
            @ir.TFloat(@ir.F32) => true
            _ => false
          }
          let src_signed = match src_ty {
            @ir.TInt(_, sign) => @ir.is_signed(sign)
            _ => true
          }
          let mut doubling = false
          // 无符号 64 位折半转换后，被折掉的最低位要等到加倍之后再补回：
          // 折半前补会变成「奇数 +1」（1 → 2、125 → 126）。
          let mut low_bit = false
          match src_ty {
            @ir.TInt(@ir.I32, _) =>
              // 无符号 32 位：零扩展到 64 位（< 2^32，在有符号 64 位正范围内）。
              if !src_signed {
                asm.movzx_rax_eax()
              }
            @ir.TInt(@ir.I64, _) =>
              if !src_signed {
                // 无符号 64 位：最高位为 1 时按有符号转换会得负值；
                // 恒用「折半 + 转换后加倍」保持正确（分支无关）。
                asm.mov_reg_reg(RDX, RAX)
                asm.mov_reg_imm32(RCX, 1)
                asm.shift_reg_cl(5, RDX)
                asm.mov_reg_imm64(RCX, 1UL)
                asm.and_reg_reg(RAX, RCX)
                asm.mov_reg_reg(RCX, RAX)
                asm.mov_reg_reg(RAX, RDX)
                doubling = true
                low_bit = true
              }
            _ => if !src_signed {
              asm.movzx_rax_eax()
            }
          }
          if f32_dst {
            asm.cvtsi2ss(0, RAX)
            if doubling {
              asm.addss(0, 0)
            }
            if low_bit {
              asm.cvtsi2ss(1, RCX)
              asm.addss(0, 1)
            }
            asm.movq_reg_xmm(RAX, 0)
            // cvtsi2ss 只写低 32 位；截断高半部使栈单元保存规范单精度位模式。
            asm.mov_reg_imm64(RDX, 0xFFFFFFFFUL)
            asm.and_reg_reg(RAX, RDX)
          } else {
            asm.cvtsi2sd(0, RAX)
            if doubling {
              asm.addsd(0, 0)
            }
            if low_bit {
              asm.cvtsi2sd(1, RCX)
              asm.addsd(0, 1)
            }
            asm.movq_reg_xmm(RAX, 0)
          }
          store_value(asm, value_offsets, result, RAX)
        }
        @ir.FloatToInt => {
          load_float(asm, value_offsets, src, 0)
          asm.cvttsd2si(RAX, 0)
          canonicalize_ty(asm, func.value_ty_at(result))
          store_value(asm, value_offsets, result, RAX)
        }
        @ir.FloatCast => {
          match (func.value_ty_at(src), func.value_ty_at(result)) {
            (@ir.TFloat(@ir.F32), @ir.TFloat(@ir.F64)) => {
              load_value(asm, value_offsets, src)
              asm.movq_xmm_reg(0, RAX)
              asm.cvtss2sd(0, 0)
              asm.movq_reg_xmm(RAX, 0)
              store_value(asm, value_offsets, result, RAX)
            }
            (@ir.TFloat(@ir.F64), @ir.TFloat(@ir.F32)) => {
              load_value(asm, value_offsets, src)
              asm.movq_xmm_reg(0, RAX)
              asm.cvtsd2ss(0, 0)
              asm.movq_reg_xmm(RAX, 0)
              // cvtsd2ss 只写入低 32 位，截断高半部使栈单元保存规范的单精度位模式。
              asm.mov_reg_imm64(RDX, 0xFFFFFFFFUL)
              asm.and_reg_reg(RAX, RDX)
              store_value(asm, value_offsets, result, RAX)
            }
            _ => abort("x86_64 后端：浮点精度转换类型不匹配。")
          }
        }
        @ir.Bitcast | @ir.RefToPtr | @ir.PtrToRef | @ir.PtrToInt
        | @ir.IntToPtr => {
          load_value(asm, value_offsets, src)
          store_value(asm, value_offsets, result, RAX)
        }
      }
    }
    @ir.FloatBin(op~, result~, lhs~, rhs~) => {
      // 单精度走 addss 一族，位模式按 32 位零扩展回栈单元；双精度走 addsd 一族。
      let single = match func.value_ty_at(lhs) {
        @ir.TFloat(@ir.F32) => true
        @ir.TFloat(@ir.F64) => false
        _ => abort("x86_64 后端：浮点运算需要浮点操作数。")
      }
      if single {
        load_float32(asm, value_offsets, lhs, 0)
        load_float32(asm, value_offsets, rhs, 1)
        match op {
          @ir.FloatAdd => asm.addss(0, 1)
          @ir.FloatSub => asm.subss(0, 1)
          @ir.FloatMul => asm.mulss(0, 1)
          @ir.FloatDiv => asm.divss(0, 1)
        }
        asm.movd_reg_xmm(RAX, 0)
      } else {
        load_float(asm, value_offsets, lhs, 0)
        load_float(asm, value_offsets, rhs, 1)
        match op {
          @ir.FloatAdd => asm.addsd(0, 1)
          @ir.FloatSub => asm.subsd(0, 1)
          @ir.FloatMul => asm.mulsd(0, 1)
          @ir.FloatDiv => asm.divsd(0, 1)
        }
        asm.movq_reg_xmm(RAX, 0)
      }
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.FloatNeg(result~, src~) => {
      load_value(asm, value_offsets, src)
      // 符号位随精度宽度不同：单精度取第 31 位，双精度取第 63 位。
      let mask = if func.value_ty_at(result) is @ir.TFloat(@ir.F32) {
        0x80000000UL
      } else {
        0x8000000000000000UL
      }
      asm.mov_reg_imm64(RDX, mask)
      asm.xor_reg_reg(RAX, RDX)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.FloatCmp(pred~, result~, lhs~, rhs~) => {
      let single = match func.value_ty_at(lhs) {
        @ir.TFloat(@ir.F32) => true
        @ir.TFloat(@ir.F64) => false
        _ => abort("x86_64 后端：浮点比较需要浮点操作数。")
      }
      if single {
        load_float32(asm, value_offsets, lhs, 0)
        load_float32(asm, value_offsets, rhs, 1)
        asm.ucomiss(0, 1)
      } else {
        load_float(asm, value_offsets, lhs, 0)
        load_float(asm, value_offsets, rhs, 1)
        asm.ucomisd(0, 1)
      }
      emit_float_cmp_result(asm, pred)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.VectorMake(result~, low~, high~) => {
      load_value(asm, value_offsets, low)
      store_vector_half(asm, value_offsets, result, RAX, 0)
      load_value(asm, value_offsets, high)
      store_vector_half(asm, value_offsets, result, RAX, 1)
    }
    @ir.VectorSplat(result~, value~, shape~) => {
      load_value(asm, value_offsets, value)
      splat_bits_x86_64(asm, shape)
      store_vector_half(asm, value_offsets, result, RAX, 0)
      store_vector_half(asm, value_offsets, result, RAX, 1)
    }
    @ir.VectorHalfExtract(result~, vector~, half~) => {
      let high = match half {
        @ir.LowHalf => 0
        @ir.HighHalf => 1
      }
      load_vector_half(asm, value_offsets, vector, RAX, high)
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.VectorBinary(op~, result~, lhs~, rhs~, shape~) =>
      emit_vector_binary_x86(asm, value_offsets, op, result, lhs, rhs, shape)
    @ir.VectorUnary(op~, result~, src~, shape~) =>
      emit_vector_unary_x86(asm, value_offsets, op, result, src, shape)
    @ir.VectorShift(op~, result~, src~, amount~, shape~) =>
      emit_vector_shift_x86(asm, value_offsets, op, result, src, amount, shape)
    @ir.VectorCompare(op~, result~, lhs~, rhs~, shape~) =>
      emit_vector_compare_x86(asm, value_offsets, op, result, lhs, rhs, shape)
    @ir.VectorReduce(op~, result~, src~, shape~) =>
      emit_vector_reduce_x86(asm, value_offsets, op, result, src, shape)
    @ir.VectorExtractLane(result~, vector~, shape~, lane~, signed~) =>
      emit_vector_extract_lane_x86(
        asm, value_offsets, result, func.value_ty_at(result), vector, shape,
        lane, signed,
      )
    @ir.VectorReplaceLane(result~, vector~, value~, shape~, lane~) =>
      emit_vector_replace_lane_x86(
        asm, value_offsets, result, vector, value, shape, lane,
      )
    @ir.VectorLoad(result~, addr~, shape~) => {
      let _ = shape
      emit_vector_load_x86(asm, value_offsets, result, addr)
    }
    @ir.VectorStore(addr~, vector~, shape~) => {
      let _ = shape
      emit_vector_store_x86(asm, value_offsets, addr, vector)
    }
    _ => emit_instruction_calls(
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
