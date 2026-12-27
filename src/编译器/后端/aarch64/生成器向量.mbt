/// AArch64 128 位向量运算代码生成。
///
/// 按共享合法表分派运算符与形状，使用 NEON 指令完成装载/存储、二元/一元、
/// 比较、立即移位与规约，需多指令展开的 64 位整数乘/极值、浮点极值、
/// 字节与 64 位通道移位、规约逐通道提取在此集中实现。

fn a64_lane_mem_width(bits : Int) -> @ir.MemWidth {
  match bits {
    8 => @ir.W8
    16 => @ir.W16
    32 => @ir.W32
    64 => @ir.W64
    _ => abort("AArch64 后端：向量通道位宽无效。")
  }
}

fn emit_vector_extract_lane_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  result : @ir.ValueId,
  vector : @ir.ValueId,
  shape : @ir.VecShape,
  lane : Int,
  signed : Bool,
) -> Unit {
  if !@ir.vector_lane_extract_supported(shape, signed) {
    abort("AArch64 后端：向量通道提取与形状/符号组合不在共享合法表中。")
  }
  let lane_count = @ir.vec_shape_lanes(shape)
  if lane < 0 || lane >= lane_count {
    abort("AArch64 后端：向量通道下标越界。")
  }
  let expected = match @ir.vector_lane_result_ty(shape, signed) {
    Some(ty) => ty
    None => abort("AArch64 后端：向量通道提取结果类型无效。")
  }
  a64_vec_load(asm, value_offsets, vector, 0)
  asm.vec_umov(@ir.vector_lane_bits(shape), lane, 9, 0)
  canonicalize(asm, expected, 9)
  store_value(asm, value_offsets, result, 9)
}

fn emit_vector_load_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  result : @ir.ValueId,
  addr : @ir.ValueId,
) -> Unit {
  load_value(asm, value_offsets, addr, 9)
  asm.ldr_q_reg(0, 9)
  a64_vec_store(asm, value_offsets, result, 0)
}

fn emit_vector_store_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  addr : @ir.ValueId,
  vector : @ir.ValueId,
) -> Unit {
  load_value(asm, value_offsets, addr, 9)
  a64_vec_load(asm, value_offsets, vector, 0)
  asm.str_q_reg(0, 9)
}

fn emit_vector_replace_lane_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  result : @ir.ValueId,
  vector : @ir.ValueId,
  value : @ir.ValueId,
  shape : @ir.VecShape,
  lane : Int,
) -> Unit {
  if !@ir.vector_lane_replace_supported(shape) {
    abort("AArch64 后端：向量通道替换不支持该形状。")
  }
  let bits = @ir.vector_lane_bits(shape)
  let lane_count = @ir.vec_shape_lanes(shape)
  if lane < 0 || lane >= lane_count {
    abort("AArch64 后端：向量通道下标越界。")
  }
  a64_vec_load(asm, value_offsets, vector, 0)
  a64_vec_store(asm, value_offsets, result, 0)
  load_value(asm, value_offsets, value, 9)
  emit_addr_x29(asm, value_offsets[result.to_int()] + lane * (bits / 8))
  asm.store_mem(9, 16, a64_lane_mem_width(bits))
}

fn a64_vec_load(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, v : Reg) -> Unit {
  emit_addr_x29(asm, offsets[value.to_int()])
  asm.ldr_q(v)
}

fn a64_vec_store(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, v : Reg) -> Unit {
  emit_addr_x29(asm, offsets[value.to_int()])
  asm.str_q(v)
}

/// 在向量栈槽内逐通道复制：处理移位量为零的恒等与 64 位通道标量展开的收尾。
fn a64_vec_copy(asm : Assembler, offsets : Array[Int], result : @ir.ValueId, src : @ir.ValueId) -> Unit {
  a64_vec_load(asm, offsets, src, 0)
  a64_vec_store(asm, offsets, result, 0)
}

/// 取向量形状的通道位宽；非整数/浮点通道形状返回 0。
fn a64_lane_bits(shape : @ir.VecShape) -> Int {
  match shape {
    @ir.I8x16 => 8
    @ir.I16x8 => 16
    @ir.I32x4 | @ir.F32x4 => 32
    @ir.I64x2 | @ir.F64x2 => 64
    @ir.V128Bits => 8
  }
}

fn a64_is_fp_shape(shape : @ir.VecShape) -> Bool {
  shape is @ir.F32x4 || shape is @ir.F64x2
}

/// 64 位整数通道乘法：NEON 无 2D 乘法，逐半取 64 位标量相乘写回。
fn a64_mul_i64_lanes(
  asm : Assembler,
  offsets : Array[Int],
  result : @ir.ValueId,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> Unit {
  for half in 0..<2 {
    load_vector_half(asm, offsets, lhs, 9, half)
    load_vector_half(asm, offsets, rhs, 10, half)
    asm.mul_reg(9, 9, 10)
    store_vector_half(asm, offsets, result, 9, half)
  }
}

/// 浮点向量极值：显式比较掩码与 bsl 选通实现 NaN 传播与负零规则。
///
/// 最小/最大在相等通道按位取并/取交（使 -0 与 +0 得正确符号位），
/// NaN 传播第一操作数优先于第二操作数；伪极值在相等或含 NaN 时返回第一操作数。
fn a64_float_extreme(
  asm : Assembler,
  offsets : Array[Int],
  op : @ir.VectorBinaryOp,
  result : @ir.ValueId,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  double : Bool,
) -> Unit {
  a64_vec_load(asm, offsets, lhs, 0)
  a64_vec_load(asm, offsets, rhs, 1)
  match op {
    @ir.VecPMinF => {
      // 伪最小：乙 < 甲时取乙，否则取甲；fcmgt 为有序比较，NaN 时为假而取甲。
      asm.vec_fcmgt(double, 2, 0, 1)
      asm.vec_bsl(2, 1, 0)
      a64_vec_store(asm, offsets, result, 2)
    }
    @ir.VecPMaxF => {
      // 伪最大：甲 < 乙时取乙，否则取甲。
      asm.vec_fcmgt(double, 2, 1, 0)
      asm.vec_bsl(2, 1, 0)
      a64_vec_store(asm, offsets, result, 2)
    }
    @ir.VecMinF | @ir.VecMaxF => {
      let is_min = op is @ir.VecMinF
      // v2=相等掩码；v3=普通大小比较掩码（最小取甲<乙，最大取甲>乙）。
      asm.vec_fcmeq(double, 2, 0, 1)
      if is_min {
        asm.vec_fcmgt(double, 3, 1, 0)
      } else {
        asm.vec_fcmgt(double, 3, 0, 1)
      }
      asm.vec_bsl(3, 0, 1)
      // 相等通道按位取并（最小）或取交（最大）。
      if is_min {
        asm.vec_orr(4, 0, 1)
      } else {
        asm.vec_and(4, 0, 1)
      }
      asm.vec_bsl(2, 4, 3)
      // NaN 传播：乙为 NaN 取乙，甲为 NaN 优先取甲（fcmeq 自比较后取反得 NaN 掩码）。
      asm.vec_fcmeq(double, 5, 1, 1)
      asm.vec_mvn(5, 5)
      asm.vec_bsl(5, 1, 2)
      asm.vec_fcmeq(double, 6, 0, 0)
      asm.vec_mvn(6, 6)
      asm.vec_bsl(6, 0, 5)
      a64_vec_store(asm, offsets, result, 6)
    }
    _ => abort("AArch64 后端：浮点向量极值分派异常。")
  }
}

fn emit_vector_binary_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorBinaryOp,
  result : @ir.ValueId,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_binary_supported(op, shape) {
    abort("AArch64 后端：向量二元运算与形状组合不在共享合法表中。")
  }
  match op {
    @ir.VecAnd => {
      a64_vec_load(asm, value_offsets, lhs, 0)
      a64_vec_load(asm, value_offsets, rhs, 1)
      asm.vec_and(2, 0, 1)
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecOr => {
      a64_vec_load(asm, value_offsets, lhs, 0)
      a64_vec_load(asm, value_offsets, rhs, 1)
      asm.vec_orr(2, 0, 1)
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecXor => {
      a64_vec_load(asm, value_offsets, lhs, 0)
      a64_vec_load(asm, value_offsets, rhs, 1)
      asm.vec_eor(2, 0, 1)
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecAndNot => {
      a64_vec_load(asm, value_offsets, lhs, 0)
      a64_vec_load(asm, value_offsets, rhs, 1)
      asm.vec_bic(2, 0, 1)
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecAdd =>
      if a64_is_fp_shape(shape) {
        a64_vec_load(asm, value_offsets, lhs, 0)
        a64_vec_load(asm, value_offsets, rhs, 1)
        asm.vec_fadd(shape is @ir.F64x2, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      } else {
        a64_vec_load(asm, value_offsets, lhs, 0)
        a64_vec_load(asm, value_offsets, rhs, 1)
        asm.vec_add_bits(a64_lane_bits(shape), 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
    @ir.VecSub =>
      if a64_is_fp_shape(shape) {
        a64_vec_load(asm, value_offsets, lhs, 0)
        a64_vec_load(asm, value_offsets, rhs, 1)
        asm.vec_fsub(shape is @ir.F64x2, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      } else {
        a64_vec_load(asm, value_offsets, lhs, 0)
        a64_vec_load(asm, value_offsets, rhs, 1)
        asm.vec_sub_bits(a64_lane_bits(shape), 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
    @ir.VecMul =>
      if shape is @ir.I64x2 {
        a64_mul_i64_lanes(asm, value_offsets, result, lhs, rhs)
      } else if a64_is_fp_shape(shape) {
        a64_vec_load(asm, value_offsets, lhs, 0)
        a64_vec_load(asm, value_offsets, rhs, 1)
        asm.vec_fmul(shape is @ir.F64x2, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      } else {
        a64_vec_load(asm, value_offsets, lhs, 0)
        a64_vec_load(asm, value_offsets, rhs, 1)
        asm.vec_mul_bits(a64_lane_bits(shape), 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
    @ir.VecDiv => {
      a64_vec_load(asm, value_offsets, lhs, 0)
      a64_vec_load(asm, value_offsets, rhs, 1)
      asm.vec_fdiv(shape is @ir.F64x2, 2, 0, 1)
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecMinS | @ir.VecMinU | @ir.VecMaxS | @ir.VecMaxU => {
      a64_vec_load(asm, value_offsets, lhs, 0)
      a64_vec_load(asm, value_offsets, rhs, 1)
      let bits = a64_lane_bits(shape)
      if bits == 64 {
        // NEON 无 2d 极值指令：用 cmgt/cmhi 产生掩码后 bsl 选通。
        match op {
          @ir.VecMinS => {
            asm.vec_cmgt_bits(64, 2, 0, 1)
            asm.vec_bsl(2, 1, 0)
          }
          @ir.VecMaxS => {
            asm.vec_cmgt_bits(64, 2, 0, 1)
            asm.vec_bsl(2, 0, 1)
          }
          @ir.VecMinU => {
            asm.vec_cmhi_bits(64, 2, 0, 1)
            asm.vec_bsl(2, 1, 0)
          }
          @ir.VecMaxU => {
            asm.vec_cmhi_bits(64, 2, 0, 1)
            asm.vec_bsl(2, 0, 1)
          }
          _ => abort("AArch64 后端：向量极值运算分派异常。")
        }
      } else {
        match op {
          @ir.VecMinS => asm.vec_smin_bits(bits, 2, 0, 1)
          @ir.VecMaxS => asm.vec_smax_bits(bits, 2, 0, 1)
          @ir.VecMinU => asm.vec_umin_bits(bits, 2, 0, 1)
          @ir.VecMaxU => asm.vec_umax_bits(bits, 2, 0, 1)
          _ => abort("AArch64 后端：向量极值运算分派异常。")
        }
      }
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecMinF | @ir.VecMaxF | @ir.VecPMinF | @ir.VecPMaxF => {
      match shape {
        @ir.F32x4 | @ir.F64x2 =>
          a64_float_extreme(
            asm,
            value_offsets,
            op,
            result,
            lhs,
            rhs,
            shape is @ir.F64x2,
          )
        _ => abort("AArch64 后端：浮点向量极值仅支持浮点形状。")
      }
    }
  }
}

fn emit_vector_unary_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorUnaryOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_unary_supported(op, shape) {
    abort("AArch64 后端：向量一元运算与形状组合不在共享合法表中。")
  }
  match op {
    @ir.VecNot => {
      a64_vec_load(asm, value_offsets, src, 0)
      asm.vec_mvn(2, 0)
      a64_vec_store(asm, value_offsets, result, 2)
    }
    @ir.VecNeg =>
      if a64_is_fp_shape(shape) {
        a64_vec_load(asm, value_offsets, src, 0)
        asm.vec_fneg(shape is @ir.F64x2, 2, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      } else if shape is @ir.I8x16 || shape is @ir.I16x8 || shape is @ir.I32x4 || shape is @ir.I64x2 {
        a64_vec_load(asm, value_offsets, src, 0)
        asm.vec_neg_bits(a64_lane_bits(shape), 2, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      } else {
        abort("AArch64 后端：向量取负不支持该形状。")
      }
    @ir.VecAbs =>
      if a64_is_fp_shape(shape) {
        a64_vec_load(asm, value_offsets, src, 0)
        asm.vec_fabs(shape is @ir.F64x2, 2, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      } else if shape is @ir.I8x16 || shape is @ir.I16x8 || shape is @ir.I32x4 || shape is @ir.I64x2 {
        a64_vec_load(asm, value_offsets, src, 0)
        asm.vec_abs_bits(a64_lane_bits(shape), 2, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      } else {
        abort("AArch64 后端：向量绝对值不支持该形状。")
      }
  }
}

fn emit_vector_shift_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorShiftOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  amount : Int,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_shift_supported(op, shape) {
    abort("AArch64 后端：向量移位运算与形状组合不在共享合法表中。")
  }
  if amount < 0 || amount > @ir.vector_shift_limit(shape) {
    abort("AArch64 后端：向量移位立即数越出通道位宽范围。")
  }
  if a64_is_fp_shape(shape) || shape is @ir.V128Bits {
    abort("AArch64 后端：向量移位仅支持整数通道形状。")
  }
  if amount == 0 {
    a64_vec_copy(asm, value_offsets, result, src)
    return
  }
  let bits = a64_lane_bits(shape)
  a64_vec_load(asm, value_offsets, src, 0)
  match op {
    @ir.VecShl => asm.vec_shl_imm(bits, 2, 0, amount)
    @ir.VecShrU => asm.vec_ushr_imm(bits, 2, 0, amount)
    @ir.VecShrS => asm.vec_sshr_imm(bits, 2, 0, amount)
  }
  a64_vec_store(asm, value_offsets, result, 2)
}

fn emit_vector_compare_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorCompareOp,
  result : @ir.ValueId,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_compare_supported(op, shape) {
    abort("AArch64 后端：向量比较运算与形状组合不在共享合法表中。")
  }
  a64_vec_load(asm, value_offsets, lhs, 0)
  a64_vec_load(asm, value_offsets, rhs, 1)
  let bits = a64_lane_bits(shape)
  if a64_is_fp_shape(shape) {
    let double = shape is @ir.F64x2
    match op {
      @ir.VecEq => {
        asm.vec_fcmeq(double, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecNe => {
        // 有序不等：fcmeq 取反；NaN 时 fcmeq 为假，取反为真，符合不等于语义。
        asm.vec_fcmeq(double, 2, 0, 1)
        asm.vec_mvn(2, 2)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecGt => {
        asm.vec_fcmgt(double, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecGe => {
        asm.vec_fcmge(double, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecLt => {
        // 小于：交换操作数后用 fcmgt；有序比较，NaN 为假。
        asm.vec_fcmgt(double, 2, 1, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecLe => {
        asm.vec_fcmge(double, 2, 1, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      _ => abort("AArch64 后端：浮点向量比较谓词仅支持相等、不等与大小比较。")
    }
  } else {
    match op {
      @ir.VecEq => {
        asm.vec_cmeq_bits(bits, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecNe => {
        asm.vec_cmeq_bits(bits, 2, 0, 1)
        asm.vec_mvn(2, 2)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecGtS => {
        asm.vec_cmgt_bits(bits, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecLtS => {
        asm.vec_cmgt_bits(bits, 2, 1, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecGeS => {
        asm.vec_cmge_bits(bits, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecLeS => {
        asm.vec_cmge_bits(bits, 2, 1, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecGtU => {
        asm.vec_cmhi_bits(bits, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecLtU => {
        asm.vec_cmhi_bits(bits, 2, 1, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecGeU => {
        asm.vec_cmhs_bits(bits, 2, 0, 1)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      @ir.VecLeU => {
        asm.vec_cmhs_bits(bits, 2, 1, 0)
        a64_vec_store(asm, value_offsets, result, 2)
      }
      _ => abort("AArch64 后端：整数向量比较谓词仅支持相等、不等与有/无符号大小比较。")
    }
  }
}

fn emit_vector_reduce_a64(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorReduceOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_reduce_supported(op, shape) {
    abort("AArch64 后端：向量规约运算与形状组合不在共享合法表中。")
  }
  // 规约前把源向量整体装入 q0；通道提取直接读 q0，避免每通道重复装载。
  a64_vec_load(asm, value_offsets, src, 0)
  match op {
    @ir.VecAnyTrue => {
      load_vector_half(asm, value_offsets, src, 9, 0)
      load_vector_half(asm, value_offsets, src, 10, 1)
      asm.orr_reg(9, 9, 10)
      asm.cmp_reg(9, 31)
      asm.cset_reg(9, CNe)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.VecAllTrue => {
      let bits = a64_lane_bits(shape)
      let lanes = 128 / bits
      asm.mov_reg(9, 31)
      for lane in 0..<lanes {
        asm.vec_umov(bits, lane, 10, 0)
        asm.cmp_reg(10, 31)
        asm.cset_reg(11, CEq)
        asm.orr_reg(9, 9, 11)
      }
      asm.cmp_reg(9, 31)
      asm.cset_reg(9, CEq)
      store_value(asm, value_offsets, result, 9)
    }
    @ir.VecBitmask => {
      let bits = a64_lane_bits(shape)
      let lanes = 128 / bits
      let sign_bit = bits - 1
      asm.mov_reg(9, 31)
      for lane in 0..<lanes {
        asm.vec_umov(bits, lane, 10, 0)
        asm.lsr_x_imm(10, 10, sign_bit)
        if lane > 0 {
          asm.lsl_x_imm(10, 10, lane)
        }
        asm.orr_reg(9, 9, 10)
      }
      store_value(asm, value_offsets, result, 9)
    }
  }
}
