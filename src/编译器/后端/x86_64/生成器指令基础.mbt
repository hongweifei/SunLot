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
      asm.mov_reg_imm64(RAX, instr.int_value.reinterpret_as_uint64())
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ConstFloat => {
      asm.mov_reg_imm64(RAX, instr.float_value.reinterpret_as_uint64())
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ConstBool => {
      asm.mov_reg_imm64(RAX, if instr.bool_value { 1UL } else { 0UL })
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ConstChar => {
      asm.mov_reg_imm64(RAX, instr.char_value.to_int64().reinterpret_as_uint64())
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.ConstText | @ir.ConstBytes | @ir.ConstTable => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FConst(instr.const_index), 0)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.GetGlobal => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FGlobal(instr.global), 0)
      asm.load_mem(RAX, RAX, 0, @ir.W64, true)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.SetGlobal => {
      let start = asm.pos()
      asm.mov_reg_imm64(RDX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FGlobal(instr.global), 0)
      load_value(asm, value_offsets, instr.operands[0])
      asm.store_mem(RDX, 0, RAX, @ir.W64)
    }
    @ir.GlobalAddr => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FGlobal(instr.global), 0)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.SlotRead => {
      asm.mov_reg_mem_rbp(RAX, slot_offsets[instr.slot])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.SlotWrite => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_mem_rbp_reg(slot_offsets[instr.slot], RAX)
    }
    @ir.SlotAddr => {
      asm.lea_reg_rbp(RAX, slot_offsets[instr.slot])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FuncAddr => {
      let start = asm.pos()
      asm.mov_reg_imm64(RAX, 0UL)
      asm.add_fixup(start + 2, @backend.FAbs64, @backend.FFunc(instr.func_index), 0)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.IntAdd | @ir.IntSub | @ir.IntMul | @ir.IntAnd | @ir.IntOr | @ir.IntXor
    | @ir.IntDiv | @ir.IntRem | @ir.IntShl | @ir.IntShr => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RDX, RAX)
      // rax = 左，rdx = 右；将左移回 rax。
      asm.mov_reg_reg(RAX, RCX)
      let signed = match func.values[instr.result] {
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
          if op == @ir.IntRem {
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
        _ => ()
      }
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.IntNeg => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.neg_reg(RAX)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.IntCmp => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      asm.mov_reg_reg(RDX, RAX)
      asm.cmp_reg_reg(RCX, RDX)
      let signed = match func.values[instr.operands[0]] {
        @ir.TInt(_, sign) => @ir.is_signed(sign)
        _ => true
      }
      asm.setcc_al(pred_cond(instr.pred, signed))
      asm.movzx_rax_al()
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.BoolNot => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_imm64(RCX, 1UL)
      asm.xor_reg_reg(RAX, RCX)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.BoolAnd | @ir.BoolOr => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_reg(RCX, RAX)
      load_value(asm, value_offsets, instr.operands[1])
      if op == @ir.BoolAnd {
        asm.and_reg_reg(RCX, RAX)
      } else {
        asm.or_reg_reg(RCX, RAX)
      }
      store_value(asm, value_offsets, instr.result, RCX)
    }
    @ir.IntTrunc | @ir.IntExtend | @ir.IntZext | @ir.IntCast => {
      load_value(asm, value_offsets, instr.operands[0])
      let src_ty = func.values[instr.operands[0]]
      let dst_ty = func.values[instr.result]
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
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.IntToFloat => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.cvtsi2sd(0, RAX)
      asm.movq_reg_xmm(RAX, 0)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FloatToInt => {
      load_float(asm, value_offsets, instr.operands[0], 0)
      asm.cvttsd2si(RAX, 0)
      canonicalize_ty(asm, func.values[instr.result])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FloatCast => {
      match (func.values[instr.operands[0]], func.values[instr.result]) {
        (@ir.TFloat(@ir.F32), @ir.TFloat(@ir.F64)) => {
          load_value(asm, value_offsets, instr.operands[0])
          asm.movq_xmm_reg(0, RAX)
          asm.cvtss2sd(0, 0)
          asm.movq_reg_xmm(RAX, 0)
          store_value(asm, value_offsets, instr.result, RAX)
        }
        (@ir.TFloat(@ir.F64), @ir.TFloat(@ir.F32)) => {
          load_value(asm, value_offsets, instr.operands[0])
          asm.movq_xmm_reg(0, RAX)
          asm.cvtsd2ss(0, 0)
          asm.movq_reg_xmm(RAX, 0)
          store_value(asm, value_offsets, instr.result, RAX)
        }
        _ => abort("x86_64 后端：浮点精度转换类型不匹配。")
      }
    }
    @ir.Bitcast => {
      load_value(asm, value_offsets, instr.operands[0])
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FloatAdd | @ir.FloatSub | @ir.FloatMul | @ir.FloatDiv => {
      match func.values[instr.operands[0]] {
        @ir.TFloat(@ir.F64) => ()
        _ => abort("x86_64 后端：双精度浮点运算需要双精度操作数。")
      }
      load_float(asm, value_offsets, instr.operands[0], 0)
      load_float(asm, value_offsets, instr.operands[1], 1)
      match op {
        @ir.FloatAdd => asm.addsd(0, 1)
        @ir.FloatSub => asm.subsd(0, 1)
        @ir.FloatMul => asm.mulsd(0, 1)
        @ir.FloatDiv => asm.divsd(0, 1)
        _ => ()
      }
      asm.movq_reg_xmm(RAX, 0)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FloatNeg => {
      load_value(asm, value_offsets, instr.operands[0])
      asm.mov_reg_imm64(RDX, 0x8000000000000000UL)
      asm.xor_reg_reg(RAX, RDX)
      store_value(asm, value_offsets, instr.result, RAX)
    }
    @ir.FloatCmp => {
      match func.values[instr.operands[0]] {
        @ir.TFloat(@ir.F64) => ()
        _ => abort("x86_64 后端：双精度浮点比较需要双精度操作数。")
      }
      load_float(asm, value_offsets, instr.operands[0], 0)
      load_float(asm, value_offsets, instr.operands[1], 1)
      asm.ucomisd(0, 1)
      match instr.pred {
        @ir.PEqual => {
          asm.setcc_al(CEqual)
          asm.movzx_rax_al()
          asm.mov_reg_reg(RDX, RAX)
          asm.setcc_al(CNoParity)
          asm.movzx_rcx_al()
          asm.and_reg_reg(RDX, RCX)
          asm.mov_reg_reg(RAX, RDX)
        }
        @ir.PNotEqual => {
          asm.setcc_al(CNotEqual)
          asm.movzx_rax_al()
          asm.mov_reg_reg(RDX, RAX)
          asm.setcc_al(CParity)
          asm.movzx_rcx_al()
          asm.or_reg_reg(RDX, RCX)
          asm.mov_reg_reg(RAX, RDX)
        }
        @ir.PLess => {
          asm.setcc_al(CLessUnsigned)
          asm.movzx_rax_al()
          asm.mov_reg_reg(RDX, RAX)
          asm.setcc_al(CNoParity)
          asm.movzx_rcx_al()
          asm.and_reg_reg(RDX, RCX)
          asm.mov_reg_reg(RAX, RDX)
        }
        @ir.PLessEqual => {
          asm.setcc_al(CLessEqualUnsigned)
          asm.movzx_rax_al()
          asm.mov_reg_reg(RDX, RAX)
          asm.setcc_al(CNoParity)
          asm.movzx_rcx_al()
          asm.and_reg_reg(RDX, RCX)
          asm.mov_reg_reg(RAX, RDX)
        }
        @ir.PGreater => {
          asm.setcc_al(CGreaterUnsigned)
          asm.movzx_rax_al()
        }
        @ir.PGreaterEqual => {
          asm.setcc_al(CGreaterEqualUnsigned)
          asm.movzx_rax_al()
        }
      }
      store_value(asm, value_offsets, instr.result, RAX)
    }
    _ => emit_instruction_calls(asm, module, func, func_index, value_offsets, slot_offsets, epilogue_label, instr, instr_index, target, cleanup_stack)
  }
}
