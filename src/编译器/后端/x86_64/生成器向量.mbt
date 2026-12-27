/// x86_64 128 位向量运算代码生成。
///
/// 按共享合法表分派运算符与形状，载入向量栈槽到 xmm 寄存器并把结果写回。
/// 需要多指令展开的运算（64 位整数乘除、字节逐通道移位、64 位整数绝对值、
/// 规约）在此集中实现，生成器分派处只传递操作数与形状。

fn vec_lane_mem_width_x86(bits : Int) -> @ir.MemWidth {
  match bits {
    8 => @ir.W8
    16 => @ir.W16
    32 => @ir.W32
    64 => @ir.W64
    _ => abort("x86_64 后端：向量通道位宽无效。")
  }
}

fn emit_vector_extract_lane_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  result : @ir.ValueId,
  result_ty : @ir.Ty,
  vector : @ir.ValueId,
  shape : @ir.VecShape,
  lane : Int,
  signed : Bool,
) -> Unit {
  if !@ir.vector_lane_extract_supported(shape, signed) {
    abort("x86_64 后端：向量通道提取与形状/符号组合不在共享合法表中。")
  }
  let bits = @ir.vector_lane_bits(shape)
  let lane_count = @ir.vec_shape_lanes(shape)
  if lane < 0 || lane >= lane_count {
    abort("x86_64 后端：向量通道下标越界。")
  }
  // 向量值按 16 字节连续槽存放；通道提取即按通道宽度读取对应小端位置。
  asm.load_mem(
    RAX, RBP, value_offsets[vector.to_int()] + lane * (bits / 8),
    vec_lane_mem_width_x86(bits), signed,
  )
  canonicalize_ty(asm, result_ty)
  store_value(asm, value_offsets, result, RAX)
}

fn emit_vector_load_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  result : @ir.ValueId,
  addr : @ir.ValueId,
) -> Unit {
  load_value(asm, value_offsets, addr)
  asm.movdqu_xmm_mem_reg(0, RAX, 0)
  vec_store_x86(asm, value_offsets, result, 0)
}

fn emit_vector_store_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  addr : @ir.ValueId,
  vector : @ir.ValueId,
) -> Unit {
  load_value(asm, value_offsets, addr)
  asm.mov_reg_reg(RDX, RAX)
  vec_load_x86(asm, value_offsets, vector, 0)
  asm.movdqu_mem_reg_xmm(RDX, 0, 0)
}

fn emit_vector_replace_lane_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  result : @ir.ValueId,
  vector : @ir.ValueId,
  value : @ir.ValueId,
  shape : @ir.VecShape,
  lane : Int,
) -> Unit {
  if !@ir.vector_lane_replace_supported(shape) {
    abort("x86_64 后端：向量通道替换不支持该形状。")
  }
  let bits = @ir.vector_lane_bits(shape)
  let lane_count = @ir.vec_shape_lanes(shape)
  if lane < 0 || lane >= lane_count {
    abort("x86_64 后端：向量通道下标越界。")
  }
  vec_load_x86(asm, value_offsets, vector, 0)
  vec_store_x86(asm, value_offsets, result, 0)
  load_value(asm, value_offsets, value)
  asm.store_mem(
    RBP, value_offsets[result.to_int()] + lane * (bits / 8), RAX,
    vec_lane_mem_width_x86(bits),
  )
}

fn vec_load_x86(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, xmm : Int) -> Unit {
  asm.movdqu_xmm_mem_rbp(xmm, offsets[value.to_int()])
}

fn vec_store_x86(
  asm : Assembler,
  offsets : Array[Int],
  value : @ir.ValueId,
  xmm : Int,
) -> Unit {
  asm.movdqu_mem_rbp_xmm(offsets[value.to_int()], xmm)
}

/// 把 xmm 寄存器按位取反：与全一掩码异或。
fn vec_invert_x86(asm : Assembler, xmm : Int) -> Unit {
  asm.pcmpeqd_reg_reg(2, 2)
  asm.pxor_reg_reg(xmm, 2)
}

/// 在 xmm2 中构造浮点符号位掩码。
fn vec_float_sign_mask_x86(asm : Assembler, shape : @ir.VecShape) -> Unit {
  match shape {
    @ir.F32x4 => {
      asm.mov_reg_imm64(RAX, 0x80000000UL)
      asm.movq_xmm_reg(2, RAX)
      asm.pshufd_reg_imm(2, 2, 0x00)
    }
    @ir.F64x2 => {
      asm.mov_reg_imm64(RAX, 0x8000000000000000UL)
      asm.movq_xmm_reg(2, RAX)
      asm.pshufd_reg_imm(2, 2, 0x44)
    }
    _ => abort("x86_64 后端：浮点符号掩码仅支持浮点向量形状。")
  }
}

/// 在 xmm2 中构造浮点绝对值掩码：清除符号位、保留其余位。
fn vec_float_abs_mask_x86(asm : Assembler, shape : @ir.VecShape) -> Unit {
  match shape {
    @ir.F32x4 => {
      asm.mov_reg_imm64(RAX, 0x7FFFFFFFUL)
      asm.movq_xmm_reg(2, RAX)
      asm.pshufd_reg_imm(2, 2, 0x00)
    }
    @ir.F64x2 => {
      asm.mov_reg_imm64(RAX, 0x7FFFFFFFFFFFFFFFUL)
      asm.movq_xmm_reg(2, RAX)
      asm.pshufd_reg_imm(2, 2, 0x44)
    }
    _ => abort("x86_64 后端：浮点绝对值掩码仅支持浮点向量形状。")
  }
}

/// 在 xmm2 中构造整数无符号比较前的符号位翻转掩码。
fn vec_int_sign_mask_x86(asm : Assembler, shape : @ir.VecShape) -> Unit {
  match shape {
    @ir.I64x2 => {
      asm.mov_reg_imm64(RAX, 0x8000000000000000UL)
      asm.movq_xmm_reg(2, RAX)
      asm.pshufd_reg_imm(2, 2, 0x44)
    }
    _ => {
      let bits = match shape {
        @ir.I8x16 => 0x8080808080808080UL
        @ir.I16x8 => 0x8000800080008000UL
        @ir.I32x4 => 0x8000000080000000UL
        _ => abort("x86_64 后端：无符号向量比较不支持该整数形状。")
      }
      asm.mov_reg_imm64(RAX, bits)
      asm.movq_xmm_reg(2, RAX)
      asm.pshufd_reg_imm(2, 2, 0x44)
    }
  }
}

/// 按形状发出整数相等比较，结果写入 xmm0。
fn vec_pcmpeq_x86(asm : Assembler, shape : @ir.VecShape) -> Unit {
  match shape {
    @ir.I8x16 => asm.pcmpeqb_reg_reg(0, 1)
    @ir.I16x8 => asm.pcmpeqw_reg_reg(0, 1)
    @ir.I32x4 => asm.pcmpeqd_reg_reg(0, 1)
    @ir.I64x2 => asm.pcmpeqq_reg_reg(0, 1)
    _ => abort("x86_64 后端：整数相等比较不支持该向量形状。")
  }
}

/// 按掩码在 when_true 与 when_false 之间按位选择，结果写入 dst。
///
/// dst 中每个二进制位为全一时取 when_true 对应位，否则取 when_false 对应位。
/// 要求 dst 与 when_true、mask、tmp 互不相同；when_false 可在写出前被读取。
fn vec_select_x86(
  asm : Assembler,
  mask : Int,
  when_true : Int,
  when_false : Int,
  dst : Int,
  tmp : Int,
) -> Unit {
  // tmp = 非掩码且 when_false；dst = 掩码且 when_true；结果取或。
  asm.movdqa_reg_reg(tmp, mask)
  asm.pandn_reg_reg(tmp, when_false)
  asm.movdqa_reg_reg(dst, mask)
  asm.pand_reg_reg(dst, when_true)
  asm.por_reg_reg(dst, tmp)
}

/// 按浮点形状发出单精度或双精度比较指令。
fn vec_cmp_float_x86(
  asm : Assembler,
  single : Bool,
  dst : Int,
  src : Int,
  imm : Int,
) -> Unit {
  if single {
    asm.vec_cmp_ps(dst, src, imm)
  } else {
    asm.vec_cmp_pd(dst, src, imm)
  }
}

/// 浮点向量极值与伪极值：显式比较掩码实现 NaN 传播与负零规则。
///
/// 最小/最大在相等通道按位取并/取交（使 -0 与 +0 得正确符号位），
/// NaN 传播第一操作数优先于第二操作数；伪极值在相等或含 NaN 时返回第一操作数。
fn vec_float_extreme_x86(
  asm : Assembler,
  single : Bool,
  op : @ir.VectorBinaryOp,
  value_offsets : Array[Int],
  result : @ir.ValueId,
) -> Unit {
  // xmm0=甲、xmm1=乙；xmm2/xmm3 掩码；xmm4 结果；xmm5 相等值；xmm15 临时。
  match op {
    @ir.VecPMinF => {
      // 伪最小：乙 < 甲时取乙，否则取甲。
      asm.movdqa_reg_reg(2, 1)
      vec_cmp_float_x86(asm, single, 2, 0, 1)
      vec_select_x86(asm, 2, 1, 0, 3, 15)
      vec_store_x86(asm, value_offsets, result, 3)
    }
    @ir.VecPMaxF => {
      // 伪最大：甲 < 乙时取乙，否则取甲。
      asm.movdqa_reg_reg(2, 0)
      vec_cmp_float_x86(asm, single, 2, 1, 1)
      vec_select_x86(asm, 2, 1, 0, 3, 15)
      vec_store_x86(asm, value_offsets, result, 3)
    }
    @ir.VecMinF | @ir.VecMaxF => {
      let is_min = op is @ir.VecMinF
      // xmm2=相等掩码；xmm3=普通比较掩码（最小取甲<乙，最大取甲>乙）。
      asm.movdqa_reg_reg(2, 0)
      vec_cmp_float_x86(asm, single, 2, 1, 0)
      if is_min {
        asm.movdqa_reg_reg(3, 0)
        vec_cmp_float_x86(asm, single, 3, 1, 1)
      } else {
        asm.movdqa_reg_reg(3, 1)
        vec_cmp_float_x86(asm, single, 3, 0, 1)
      }
      vec_select_x86(asm, 3, 0, 1, 4, 15)
      // 相等通道按位取并（最小）或取交（最大）。
      asm.movdqa_reg_reg(5, 0)
      if is_min {
        asm.por_reg_reg(5, 1)
      } else {
        asm.pand_reg_reg(5, 1)
      }
      vec_select_x86(asm, 2, 5, 4, 4, 15)
      // NaN 传播：乙为 NaN 取乙，甲为 NaN 优先取甲。
      asm.movdqa_reg_reg(2, 0)
      vec_cmp_float_x86(asm, single, 2, 2, 4)
      asm.movdqa_reg_reg(3, 1)
      vec_cmp_float_x86(asm, single, 3, 3, 4)
      vec_select_x86(asm, 3, 1, 4, 4, 15)
      vec_select_x86(asm, 2, 0, 4, 4, 15)
      vec_store_x86(asm, value_offsets, result, 4)
    }
    _ => abort("x86_64 后端：浮点向量极值分派异常。")
  }
}

/// 按形状发出有符号大于比较（dst > src）。
fn vec_pcmpgt_x86(
  asm : Assembler,
  shape : @ir.VecShape,
  dst : Int,
  src : Int,
) -> Unit {
  match shape {
    @ir.I8x16 => asm.pcmpgtb_reg_reg(dst, src)
    @ir.I16x8 => asm.pcmpgtw_reg_reg(dst, src)
    @ir.I32x4 => asm.pcmpgtd_reg_reg(dst, src)
    @ir.I64x2 => asm.pcmpgtq_reg_reg(dst, src)
    _ => abort("x86_64 后端：有符号整数比较不支持该向量形状。")
  }
}

fn emit_vector_binary_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorBinaryOp,
  result : @ir.ValueId,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_binary_supported(op, shape) {
    abort("x86_64 后端：向量二元运算与形状组合不在共享合法表中。")
  }
  vec_load_x86(asm, value_offsets, lhs, 0)
  vec_load_x86(asm, value_offsets, rhs, 1)
  match op {
    @ir.VecAnd => {
      asm.pand_reg_reg(0, 1)
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecOr => {
      asm.por_reg_reg(0, 1)
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecXor => {
      asm.pxor_reg_reg(0, 1)
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecAndNot => {
      // pandn xmm1, xmm0：xmm1 = 非 xmm1 且 xmm0 = lhs 且非 rhs。
      asm.pandn_reg_reg(1, 0)
      vec_store_x86(asm, value_offsets, result, 1)
    }
    @ir.VecAdd =>
      match shape {
        @ir.I8x16 => {
          asm.padd_b(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I16x8 => {
          asm.padd_w(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I32x4 => {
          asm.padd_d(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I64x2 => {
          asm.padd_q(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.F32x4 => {
          asm.vec_add_ps(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.F64x2 => {
          asm.vec_add_pd(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：向量加不支持该形状。")
      }
    @ir.VecSub =>
      match shape {
        @ir.I8x16 => {
          asm.psub_b(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I16x8 => {
          asm.psub_w(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I32x4 => {
          asm.psub_d(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I64x2 => {
          asm.psub_q(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.F32x4 => {
          asm.vec_sub_ps(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.F64x2 => {
          asm.vec_sub_pd(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：向量减不支持该形状。")
      }
    @ir.VecMul =>
      match shape {
        @ir.I8x16 => {
          // 8 位通道乘法：偶/奇字节分别作为无符号 16 位通道相乘，再合并低字节。
          asm.mov_reg_imm64(RAX, 0x00FF00FF00FF00FFUL)
          asm.movq_xmm_reg(6, RAX)
          asm.pshufd_reg_imm(6, 6, 0x44)
          asm.movdqa_reg_reg(2, 0)
          asm.pand_reg_reg(2, 6)
          asm.movdqa_reg_reg(3, 1)
          asm.pand_reg_reg(3, 6)
          asm.pmullw_reg_reg(2, 3)
          asm.movdqa_reg_reg(4, 0)
          asm.psrlw_imm(4, 8)
          asm.movdqa_reg_reg(5, 1)
          asm.psrlw_imm(5, 8)
          asm.pmullw_reg_reg(4, 5)
          asm.pand_reg_reg(2, 6)
          asm.pand_reg_reg(4, 6)
          asm.psllw_imm(4, 8)
          asm.por_reg_reg(2, 4)
          vec_store_x86(asm, value_offsets, result, 2)
        }
        @ir.I16x8 => {
          asm.pmullw_reg_reg(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I32x4 => {
          asm.pmulld_reg_reg(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I64x2 => {
          // 64 位通道无向量乘法指令：分别提取两个 64 位通道做标量乘法。
          asm.movq_reg_xmm(RAX, 0)
          asm.movq_reg_xmm(RCX, 1)
          asm.imul_reg_reg(RAX, RCX)
          store_vector_half(asm, value_offsets, result, RAX, 0)
          asm.pshufd_reg_imm(0, 0, 0x4E)
          asm.pshufd_reg_imm(1, 1, 0x4E)
          asm.movq_reg_xmm(RAX, 0)
          asm.movq_reg_xmm(RCX, 1)
          asm.imul_reg_reg(RAX, RCX)
          store_vector_half(asm, value_offsets, result, RAX, 1)
        }
        @ir.F32x4 => {
          asm.vec_mul_ps(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.F64x2 => {
          asm.vec_mul_pd(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：向量乘不支持该形状。")
      }
    @ir.VecDiv =>
      match shape {
        @ir.F32x4 => {
          asm.vec_div_ps(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.F64x2 => {
          asm.vec_div_pd(0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：向量除仅支持浮点形状。")
      }
    @ir.VecMinS | @ir.VecMinU | @ir.VecMaxS | @ir.VecMaxU => {
      match (op, shape) {
        (@ir.VecMinS, @ir.I8x16) => asm.pminsb_reg_reg(0, 1)
        (@ir.VecMaxS, @ir.I8x16) => asm.pmaxsb_reg_reg(0, 1)
        (@ir.VecMinU, @ir.I8x16) => asm.pminub_reg_reg(0, 1)
        (@ir.VecMaxU, @ir.I8x16) => asm.pmaxub_reg_reg(0, 1)
        (@ir.VecMinS, @ir.I16x8) => asm.pminsw_reg_reg(0, 1)
        (@ir.VecMaxS, @ir.I16x8) => asm.pmaxsw_reg_reg(0, 1)
        (@ir.VecMinU, @ir.I16x8) => asm.pminuw_reg_reg(0, 1)
        (@ir.VecMaxU, @ir.I16x8) => asm.pmaxuw_reg_reg(0, 1)
        (@ir.VecMinS, @ir.I32x4) => asm.pminsd_reg_reg(0, 1)
        (@ir.VecMaxS, @ir.I32x4) => asm.pmaxsd_reg_reg(0, 1)
        (@ir.VecMinU, @ir.I32x4) => asm.pminud_reg_reg(0, 1)
        (@ir.VecMaxU, @ir.I32x4) => asm.pmaxud_reg_reg(0, 1)
        (@ir.VecMinS, @ir.I64x2) | (@ir.VecMaxS, @ir.I64x2) => {
          asm.movdqa_reg_reg(2, 0)
          asm.pcmpgtq_reg_reg(2, 1)
          if op is @ir.VecMinS {
            vec_select_x86(asm, 2, 1, 0, 3, 15)
          } else {
            vec_select_x86(asm, 2, 0, 1, 3, 15)
          }
          asm.movdqa_reg_reg(0, 3)
        }
        (@ir.VecMinU, @ir.I64x2) | (@ir.VecMaxU, @ir.I64x2) => {
          vec_int_sign_mask_x86(asm, shape)
          asm.movdqa_reg_reg(3, 0)
          asm.pxor_reg_reg(3, 2)
          asm.movdqa_reg_reg(4, 1)
          asm.pxor_reg_reg(4, 2)
          asm.movdqa_reg_reg(5, 3)
          asm.pcmpgtq_reg_reg(5, 4)
          if op is @ir.VecMinU {
            vec_select_x86(asm, 5, 1, 0, 6, 15)
          } else {
            vec_select_x86(asm, 5, 0, 1, 6, 15)
          }
          asm.movdqa_reg_reg(0, 6)
        }
        _ => abort("x86_64 后端：向量极值不支持该运算与形状组合。")
      }
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecMinF | @ir.VecMaxF | @ir.VecPMinF | @ir.VecPMaxF => {
      let single = match shape {
        @ir.F32x4 => true
        @ir.F64x2 => false
        _ => abort("x86_64 后端：浮点向量极值仅支持浮点形状。")
      }
      vec_float_extreme_x86(asm, single, op, value_offsets, result)
    }
  }
}

fn emit_vector_unary_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorUnaryOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_unary_supported(op, shape) {
    abort("x86_64 后端：向量一元运算与形状组合不在共享合法表中。")
  }
  match op {
    @ir.VecNot => {
      vec_load_x86(asm, value_offsets, src, 0)
      vec_invert_x86(asm, 0)
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecNeg =>
      match shape {
        @ir.I8x16 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pxor_reg_reg(1, 1)
          asm.psub_b(1, 0)
          vec_store_x86(asm, value_offsets, result, 1)
        }
        @ir.I16x8 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pxor_reg_reg(1, 1)
          asm.psub_w(1, 0)
          vec_store_x86(asm, value_offsets, result, 1)
        }
        @ir.I32x4 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pxor_reg_reg(1, 1)
          asm.psub_d(1, 0)
          vec_store_x86(asm, value_offsets, result, 1)
        }
        @ir.I64x2 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pxor_reg_reg(1, 1)
          asm.psub_q(1, 0)
          vec_store_x86(asm, value_offsets, result, 1)
        }
        @ir.F32x4 | @ir.F64x2 => {
          vec_load_x86(asm, value_offsets, src, 0)
          vec_float_sign_mask_x86(asm, shape)
          if shape is @ir.F32x4 {
            asm.vec_xor_ps(0, 2)
          } else {
            asm.vec_xor_pd(0, 2)
          }
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：向量取负不支持该形状。")
      }
    @ir.VecAbs =>
      match shape {
        @ir.I8x16 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pabsb_reg_reg(0, 0)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I16x8 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pabsw_reg_reg(0, 0)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I32x4 => {
          vec_load_x86(asm, value_offsets, src, 0)
          asm.pabsd_reg_reg(0, 0)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.I64x2 => {
          // 64 位通道绝对值逐半展开：负数按位取反再加一。
          for half in 0..<2 {
            load_vector_half(asm, value_offsets, src, RAX, half)
            asm.mov_reg_reg(RCX, RAX)
            asm.sar_reg_imm64(RCX, 63)
            asm.xor_reg_reg(RAX, RCX)
            asm.sub_reg_reg(RAX, RCX)
            store_vector_half(asm, value_offsets, result, RAX, half)
          }
        }
        @ir.F32x4 | @ir.F64x2 => {
          vec_load_x86(asm, value_offsets, src, 0)
          vec_float_abs_mask_x86(asm, shape)
          if shape is @ir.F32x4 {
            asm.vec_and_ps(0, 2)
          } else {
            asm.vec_and_pd(0, 2)
          }
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：向量绝对值不支持该形状。")
      }
  }
}

/// 逐字节标量展开字节通道移位：从源槽逐字节装载，移位后写回结果槽。
fn emit_byte_shift_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorShiftOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  amount : Int,
) -> Unit {
  asm.mov_reg_imm64(RCX, amount.to_int64().reinterpret_as_uint64())
  let src_off = value_offsets[src.to_int()]
  let dst_off = value_offsets[result.to_int()]
  let signed_load = op is @ir.VecShrS
  let op_ext = match op {
    @ir.VecShl => 4
    @ir.VecShrU => 5
    @ir.VecShrS => 7
  }
  for i in 0..<16 {
    asm.load_mem(RAX, RBP, src_off + i, @ir.W8, signed_load)
    asm.shift_reg_cl(op_ext, RAX)
    asm.store_mem(RBP, dst_off + i, RAX, @ir.W8)
  }
}

fn emit_vector_shift_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorShiftOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  amount : Int,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_shift_supported(op, shape) {
    abort("x86_64 后端：向量移位运算与形状组合不在共享合法表中。")
  }
  if amount < 0 || amount > @ir.vector_shift_limit(shape) {
    abort("x86_64 后端：向量移位立即数越出通道位宽范围。")
  }
  if amount == 0 {
    // 移位零为恒等：直接复制 16 字节。
    for half in 0..<2 {
      load_vector_half(asm, value_offsets, src, RAX, half)
      store_vector_half(asm, value_offsets, result, RAX, half)
    }
    return
  }
  match shape {
    @ir.I8x16 => emit_byte_shift_x86(asm, value_offsets, op, result, src, amount)
    @ir.I64x2 =>
      if op is @ir.VecShrS {
        // SSE2 无 64 位算术右移：逐半使用标量算术右移。
        for half in 0..<2 {
          load_vector_half(asm, value_offsets, src, RAX, half)
          asm.sar_reg_imm64(RAX, amount)
          store_vector_half(asm, value_offsets, result, RAX, half)
        }
      } else {
        vec_load_x86(asm, value_offsets, src, 0)
        if op is @ir.VecShl {
          asm.psllq_imm(0, amount)
        } else {
          asm.psrlq_imm(0, amount)
        }
        vec_store_x86(asm, value_offsets, result, 0)
      }
    @ir.I16x8 => {
      vec_load_x86(asm, value_offsets, src, 0)
      match op {
        @ir.VecShl => asm.psllw_imm(0, amount)
        @ir.VecShrU => asm.psrlw_imm(0, amount)
        @ir.VecShrS => asm.psraw_imm(0, amount)
      }
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.I32x4 => {
      vec_load_x86(asm, value_offsets, src, 0)
      match op {
        @ir.VecShl => asm.pslld_imm(0, amount)
        @ir.VecShrU => asm.psrld_imm(0, amount)
        @ir.VecShrS => asm.psrad_imm(0, amount)
      }
      vec_store_x86(asm, value_offsets, result, 0)
    }
    _ => abort("x86_64 后端：向量移位不支持该形状。")
  }
}

fn emit_vector_compare_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorCompareOp,
  result : @ir.ValueId,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_compare_supported(op, shape) {
    abort("x86_64 后端：向量比较运算与形状组合不在共享合法表中。")
  }
  vec_load_x86(asm, value_offsets, lhs, 0)
  vec_load_x86(asm, value_offsets, rhs, 1)
  match op {
    @ir.VecEq | @ir.VecNe => {
      if @ir.is_vector_float_shape(shape) {
        // 浮点相等/不等：cmpps/pd 谓词 0 为有序相等，4 为无序不等（NaN 为真）。
        let imm = if op is @ir.VecEq { 0 } else { 4 }
        if shape is @ir.F32x4 {
          asm.vec_cmp_ps(0, 1, imm)
        } else {
          asm.vec_cmp_pd(0, 1, imm)
        }
        vec_store_x86(asm, value_offsets, result, 0)
      } else {
        vec_pcmpeq_x86(asm, shape)
        if op is @ir.VecNe {
          vec_invert_x86(asm, 0)
        }
        vec_store_x86(asm, value_offsets, result, 0)
      }
    }
    @ir.VecGtS => {
      vec_pcmpgt_x86(asm, shape, 0, 1)
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecLtS => {
      vec_pcmpgt_x86(asm, shape, 1, 0)
      vec_store_x86(asm, value_offsets, result, 1)
    }
    @ir.VecGeS => {
      // 大于等于：反向大于比较后取反。
      vec_pcmpgt_x86(asm, shape, 1, 0)
      vec_invert_x86(asm, 1)
      vec_store_x86(asm, value_offsets, result, 1)
    }
    @ir.VecLeS => {
      vec_pcmpgt_x86(asm, shape, 0, 1)
      vec_invert_x86(asm, 0)
      vec_store_x86(asm, value_offsets, result, 0)
    }
    @ir.VecGtU | @ir.VecGeU | @ir.VecLtU | @ir.VecLeU => {
      // 无符号比较：两操作数各翻转符号位后按有符号大于比较。
      vec_int_sign_mask_x86(asm, shape)
      asm.pxor_reg_reg(0, 2)
      asm.pxor_reg_reg(1, 2)
      match op {
        @ir.VecGtU => {
          vec_pcmpgt_x86(asm, shape, 0, 1)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        @ir.VecGeU => {
          vec_pcmpgt_x86(asm, shape, 1, 0)
          vec_invert_x86(asm, 1)
          vec_store_x86(asm, value_offsets, result, 1)
        }
        @ir.VecLtU => {
          vec_pcmpgt_x86(asm, shape, 1, 0)
          vec_store_x86(asm, value_offsets, result, 1)
        }
        @ir.VecLeU => {
          vec_pcmpgt_x86(asm, shape, 0, 1)
          vec_invert_x86(asm, 0)
          vec_store_x86(asm, value_offsets, result, 0)
        }
        _ => abort("x86_64 后端：无符号向量比较分派异常。")
      }
    }
    @ir.VecLt | @ir.VecLe | @ir.VecGt | @ir.VecGe => {
      let single = match shape {
        @ir.F32x4 => true
        @ir.F64x2 => false
        _ => abort("x86_64 后端：浮点向量比较仅支持浮点形状。")
      }
      // 谓词编码：等于 0、小于 1、小于等于 2、不等于 4（无序不等）。
      // 大于、大于等于交换操作数后复用小于、小于等于谓词。
      let (dst, src, imm) = match op {
        @ir.VecEq => (0, 1, 0)
        @ir.VecNe => (0, 1, 4)
        @ir.VecLt => (0, 1, 1)
        @ir.VecLe => (0, 1, 2)
        @ir.VecGt => (1, 0, 1)
        @ir.VecGe => (1, 0, 2)
        _ => abort("x86_64 后端：浮点向量比较谓词异常。")
      }
      if single {
        asm.vec_cmp_ps(dst, src, imm)
      } else {
        asm.vec_cmp_pd(dst, src, imm)
      }
      vec_store_x86(asm, value_offsets, result, dst)
    }
  }
}

/// 规约结果转为布尔并写回结果槽。
fn store_bool_from_zero_flag_x86(asm : Assembler, offsets : Array[Int], result : @ir.ValueId) -> Unit {
  asm.setcc_al(CEqual)
  asm.movzx_rax_al()
  store_value(asm, offsets, result, RAX)
}

fn emit_vector_reduce_x86(
  asm : Assembler,
  value_offsets : Array[Int],
  op : @ir.VectorReduceOp,
  result : @ir.ValueId,
  src : @ir.ValueId,
  shape : @ir.VecShape,
) -> Unit {
  if !@ir.vector_reduce_supported(op, shape) {
    abort("x86_64 后端：向量规约运算与形状组合不在共享合法表中。")
  }
  match op {
    @ir.VecAnyTrue => {
      // 任意位非零：两半按位或后判断是否为零。
      load_vector_half(asm, value_offsets, src, RAX, 0)
      load_vector_half(asm, value_offsets, src, RCX, 1)
      asm.or_reg_reg(RAX, RCX)
      asm.test_reg_reg(RAX, RAX)
      asm.setcc_al(CNotEqual)
      asm.movzx_rax_al()
      store_value(asm, value_offsets, result, RAX)
    }
    @ir.VecAllTrue => {
      // 每个通道非零：与全零比较产生零通道全一掩码，提取各字节符号位判断有无零通道。
      vec_load_x86(asm, value_offsets, src, 0)
      asm.pxor_reg_reg(1, 1)
      match shape {
        @ir.I8x16 | @ir.V128Bits => asm.pcmpeqb_reg_reg(0, 1)
        @ir.I16x8 => asm.pcmpeqw_reg_reg(0, 1)
        @ir.I32x4 => asm.pcmpeqd_reg_reg(0, 1)
        @ir.I64x2 => asm.pcmpeqq_reg_reg(0, 1)
        _ => abort("x86_64 后端：向量全真不支持该形状。")
      }
      asm.pmovmskb_eax_xmm(0)
      asm.test_reg_reg(RAX, RAX)
      store_bool_from_zero_flag_x86(asm, value_offsets, result)
    }
    @ir.VecBitmask => {
      vec_load_x86(asm, value_offsets, src, 0)
      match shape {
        @ir.I8x16 | @ir.V128Bits => asm.pmovmskb_eax_xmm(0)
        @ir.I16x8 => {
          // 有符号字压缩到字节保留符号位，再取 8 个字节的符号掩码。
          asm.packsswb_reg_reg(0, 0)
          asm.pmovmskb_eax_xmm(0)
          asm.and_eax_imm32(0xFF)
        }
        @ir.I32x4 => asm.movmskps_eax_xmm(0)
        @ir.I64x2 => asm.movmskpd_eax_xmm(0)
        _ => abort("x86_64 后端：向量位掩码不支持该形状。")
      }
      asm.movsxd_rax_eax()
      store_value(asm, value_offsets, result, RAX)
    }
  }
}
