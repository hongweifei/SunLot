/// x86_64 128 位向量机器码编码辅助。
///
/// 集中封装 SSE2/SSSE3/SSE4.1 向量指令的字节编码与 REX/前缀处理，
/// 生成器只按运算符与形状分派，不直接散落原始字节。
/// 整数极值、64 位相等/大于比较、32 位乘法与部分字节算术需要 SSE4.1/SSSE3 基线。

/// 发出带可选 REX 的 0F 族向量二元指令：reg 字段为 dst，rm 字段为 src。
fn Assembler::sse_vec_bin(
  self : Assembler,
  prefix : Int,
  opcode : Int,
  dst : Int,
  src : Int,
) -> Unit {
  if prefix != 0 {
    self.emit_byte(prefix)
  }
  if dst >= 8 || src >= 8 {
    self.emit_byte(
      0x40 | (if dst >= 8 { 4 } else { 0 }) | (if src >= 8 { 1 } else { 0 }),
    )
  }
  self.emit_byte(0x0F)
  self.emit_byte(opcode)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
}

/// 发出 66 0F 38 族指令（SSSE3/SSE4.1），reg 字段为 dst，rm 字段为 src。
fn Assembler::sse_vec_bin_0f38(
  self : Assembler,
  opcode : Int,
  dst : Int,
  src : Int,
) -> Unit {
  self.emit_byte(0x66)
  if dst >= 8 || src >= 8 {
    self.emit_byte(
      0x40 | (if dst >= 8 { 4 } else { 0 }) | (if src >= 8 { 1 } else { 0 }),
    )
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x38)
  self.emit_byte(opcode)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
}

/// movdqu xmm, [rbp + disp32]
pub fn Assembler::movdqu_xmm_mem_rbp(self : Assembler, xmm : Int, disp : Int) -> Unit {
  self.emit_byte(0xF3)
  if xmm >= 8 {
    self.emit_byte(0x44)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x6F)
  self.emit_byte(0x85 | ((xmm & 7) << 3))
  self.emit_u32(disp)
}

/// movdqu [rbp + disp32], xmm
pub fn Assembler::movdqu_mem_rbp_xmm(self : Assembler, disp : Int, xmm : Int) -> Unit {
  self.emit_byte(0xF3)
  if xmm >= 8 {
    self.emit_byte(0x44)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x7F)
  self.emit_byte(0x85 | ((xmm & 7) << 3))
  self.emit_u32(disp)
}

/// movdqu xmm, [base + disp32]
pub fn Assembler::movdqu_xmm_mem_reg(
  self : Assembler,
  xmm : Int,
  base : Reg,
  disp : Int,
) -> Unit {
  let b = reg_code(base)
  let need_sib = (b & 7) == 4
  self.emit_byte(0xF3)
  if xmm >= 8 || b >= 8 {
    self.emit_byte(0x40 | (if xmm >= 8 { 4 } else { 0 }) | (if b >= 8 { 1 } else { 0 }))
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x6F)
  self.emit_byte(0x80 | ((xmm & 7) << 3) | (b & 7))
  if need_sib {
    self.emit_byte(0x24)
  }
  self.emit_u32(disp)
}

/// movdqu [base + disp32], xmm
pub fn Assembler::movdqu_mem_reg_xmm(
  self : Assembler,
  base : Reg,
  disp : Int,
  xmm : Int,
) -> Unit {
  let b = reg_code(base)
  let need_sib = (b & 7) == 4
  self.emit_byte(0xF3)
  if xmm >= 8 || b >= 8 {
    self.emit_byte(0x40 | (if xmm >= 8 { 4 } else { 0 }) | (if b >= 8 { 1 } else { 0 }))
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x7F)
  self.emit_byte(0x80 | ((xmm & 7) << 3) | (b & 7))
  if need_sib {
    self.emit_byte(0x24)
  }
  self.emit_u32(disp)
}

/// movdqa xmm, xmm
pub fn Assembler::movdqa_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x6F, dst, src)
}

/// pshufd xmm, xmm, imm8
pub fn Assembler::pshufd_reg_imm(
  self : Assembler,
  dst : Int,
  src : Int,
  imm : Int,
) -> Unit {
  self.emit_byte(0x66)
  if dst >= 8 || src >= 8 {
    self.emit_byte(
      0x40 | (if dst >= 8 { 4 } else { 0 }) | (if src >= 8 { 1 } else { 0 }),
    )
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x70)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
  self.emit_byte(imm)
}

/// SSE2 立即数移位：66 0F opcode ModRM(ext, xmm) imm8。
fn Assembler::psse_shift_imm(
  self : Assembler,
  opcode : Int,
  ext : Int,
  xmm : Int,
  amount : Int,
) -> Unit {
  self.emit_byte(0x66)
  if xmm >= 8 {
    self.emit_byte(0x41)
  }
  self.emit_byte(0x0F)
  self.emit_byte(opcode)
  self.emit_byte(0xC0 | ((ext & 7) << 3) | (xmm & 7))
  self.emit_byte(amount & 0xFF)
}

/// psllw xmm, imm8（opcode 71 扩展 6）。
pub fn Assembler::psllw_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x71, 6, xmm, amount)
}

/// pslld xmm, imm8（opcode 72 扩展 6）。
pub fn Assembler::pslld_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x72, 6, xmm, amount)
}

/// psllq xmm, imm8（opcode 73 扩展 6）。
pub fn Assembler::psllq_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x73, 6, xmm, amount)
}

/// psrlw xmm, imm8（opcode 71 扩展 2）。
pub fn Assembler::psrlw_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x71, 2, xmm, amount)
}

/// psrld xmm, imm8（opcode 72 扩展 2）。
pub fn Assembler::psrld_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x72, 2, xmm, amount)
}

/// psrlq xmm, imm8（opcode 73 扩展 2）。
pub fn Assembler::psrlq_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x73, 2, xmm, amount)
}

/// psraw xmm, imm8（opcode 71 扩展 4）。
pub fn Assembler::psraw_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x71, 4, xmm, amount)
}

/// psrad xmm, imm8（opcode 72 扩展 4）。
pub fn Assembler::psrad_imm(self : Assembler, xmm : Int, amount : Int) -> Unit {
  self.psse_shift_imm(0x72, 4, xmm, amount)
}

/// pabsb xmm, xmm（SSSE3）。
pub fn Assembler::pabsb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x1C, dst, src)
}

/// pabsw xmm, xmm（SSSE3）。
pub fn Assembler::pabsw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x1D, dst, src)
}

/// pabsd xmm, xmm（SSSE3）。
pub fn Assembler::pabsd_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x1E, dst, src)
}

/// pmovmskb eax, xmm。
pub fn Assembler::pmovmskb_eax_xmm(self : Assembler, xmm : Int) -> Unit {
  self.emit_byte(0x66)
  if xmm >= 8 {
    self.emit_byte(0x41)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0xD7)
  self.emit_byte(0xC0 | (xmm & 7))
}

/// movmskps eax, xmm（提取四个 32 位通道最高位）。
pub fn Assembler::movmskps_eax_xmm(self : Assembler, xmm : Int) -> Unit {
  if xmm >= 8 {
    self.emit_byte(0x41)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x50)
  self.emit_byte(0xC0 | (xmm & 7))
}

/// movmskpd eax, xmm（提取两个 64 位通道最高位）。
pub fn Assembler::movmskpd_eax_xmm(self : Assembler, xmm : Int) -> Unit {
  self.emit_byte(0x66)
  if xmm >= 8 {
    self.emit_byte(0x41)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x50)
  self.emit_byte(0xC0 | (xmm & 7))
}

/// packsswb xmm, xmm。
pub fn Assembler::packsswb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x63, dst, src)
}

/// packuswb xmm, xmm。
pub fn Assembler::packuswb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x67, dst, src)
}

/// punpcklbw xmm, xmm / punpckhbw xmm, xmm。
pub fn Assembler::punpcklbw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x60, dst, src)
}

pub fn Assembler::punpckhbw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x68, dst, src)
}

/// paddb/paddw/paddd/paddq。
pub fn Assembler::padd_b(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xFC, dst, src)
}

pub fn Assembler::padd_w(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xFD, dst, src)
}

pub fn Assembler::padd_d(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xFE, dst, src)
}

pub fn Assembler::padd_q(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xD4, dst, src)
}

/// psubb/psubw/psubd/psubq。
pub fn Assembler::psub_b(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xF8, dst, src)
}

pub fn Assembler::psub_w(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xF9, dst, src)
}

pub fn Assembler::psub_d(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xFA, dst, src)
}

pub fn Assembler::psub_q(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xFB, dst, src)
}

/// pmullw。
pub fn Assembler::pmullw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xD5, dst, src)
}

/// pmulld（SSE4.1）。
pub fn Assembler::pmulld_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x40, dst, src)
}

/// pand/por/pxor/pandn。
pub fn Assembler::pand_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xDB, dst, src)
}

pub fn Assembler::por_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xEB, dst, src)
}

pub fn Assembler::pxor_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xEF, dst, src)
}

pub fn Assembler::pandn_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xDF, dst, src)
}

/// pcmpeqb/pcmpeqw/pcmpeqd/pcmpeqq。
pub fn Assembler::pcmpeqb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x74, dst, src)
}

pub fn Assembler::pcmpeqw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x75, dst, src)
}

pub fn Assembler::pcmpeqd_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x76, dst, src)
}

pub fn Assembler::pcmpeqq_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x29, dst, src)
}

/// pcmpgtb/pcmpgtw/pcmpgtd/pcmpgtq（有符号大于）。
pub fn Assembler::pcmpgtb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x64, dst, src)
}

pub fn Assembler::pcmpgtw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x65, dst, src)
}

pub fn Assembler::pcmpgtd_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x66, dst, src)
}

pub fn Assembler::pcmpgtq_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x37, dst, src)
}

/// pmin/pmax 系列。
pub fn Assembler::pminsb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x38, dst, src)
}

pub fn Assembler::pmaxsb_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x3C, dst, src)
}

pub fn Assembler::pminsw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xEA, dst, src)
}

pub fn Assembler::pmaxsw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xEE, dst, src)
}

pub fn Assembler::pminsd_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x39, dst, src)
}

pub fn Assembler::pmaxsd_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x3D, dst, src)
}

pub fn Assembler::pminub_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xDA, dst, src)
}

pub fn Assembler::pmaxub_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0xDE, dst, src)
}

pub fn Assembler::pminuw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x3A, dst, src)
}

pub fn Assembler::pmaxuw_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x3E, dst, src)
}

pub fn Assembler::pminud_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x3B, dst, src)
}

pub fn Assembler::pmaxud_reg_reg(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin_0f38(0x3F, dst, src)
}

/// 浮点向量算术：ps=无前缀，pd=66 前缀。
pub fn Assembler::vec_add_ps(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0, 0x58, dst, src)
}

pub fn Assembler::vec_add_pd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x58, dst, src)
}

pub fn Assembler::vec_sub_ps(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0, 0x5C, dst, src)
}

pub fn Assembler::vec_sub_pd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x5C, dst, src)
}

pub fn Assembler::vec_mul_ps(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0, 0x59, dst, src)
}

pub fn Assembler::vec_mul_pd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x59, dst, src)
}

pub fn Assembler::vec_div_ps(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0, 0x5E, dst, src)
}

pub fn Assembler::vec_div_pd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x5E, dst, src)
}

/// cmpps/cmppd，imm8 为比较谓词。
pub fn Assembler::vec_cmp_ps(
  self : Assembler,
  dst : Int,
  src : Int,
  imm : Int,
) -> Unit {
  self.emit_byte(0x0F)
  self.emit_byte(0xC2)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
  self.emit_byte(imm)
}

pub fn Assembler::vec_cmp_pd(
  self : Assembler,
  dst : Int,
  src : Int,
  imm : Int,
) -> Unit {
  self.emit_byte(0x66)
  self.emit_byte(0x0F)
  self.emit_byte(0xC2)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
  self.emit_byte(imm)
}

/// andps/andpd/xorps/xorpd。
pub fn Assembler::vec_and_ps(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0, 0x54, dst, src)
}

pub fn Assembler::vec_and_pd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x54, dst, src)
}

pub fn Assembler::vec_xor_ps(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0, 0x57, dst, src)
}

pub fn Assembler::vec_xor_pd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_vec_bin(0x66, 0x57, dst, src)
}

/// sar r64, imm8（算术右移，量 0..63）。
pub fn Assembler::sar_reg_imm64(self : Assembler, reg : Reg, amount : Int) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(rex(true, false, false, r >= 8))
  self.emit_byte(0xC1)
  self.emit_byte(0xF8 | (r & 7))
  self.emit_byte(amount & 0x3F)
}

/// and eax, imm32。
pub fn Assembler::and_eax_imm32(self : Assembler, value : Int) -> Unit {
  self.emit_byte(0x25)
  self.emit_u32(value)
}
