/// AArch64 NEON 128 位向量机器码编码辅助。
///
/// 按指令编码字段集中封装向量装载/存储、三同寄存器运算、比较、立即移位、
/// 通道提取与规约指令，生成器只按运算符与形状分派。

/// 发出三条同类型寄存器的向量指令：base 已含除 rd/rn/rm 外的全部字段。
pub fn Assembler::vec3(self : Assembler, base : UInt, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(base | rd_field(rd) | rn_field(rn) | rm_field(rm))
}

/// 发出两条同类型寄存器的向量指令。
pub fn Assembler::vec2(self : Assembler, base : UInt, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(base | rd_field(rd) | rn_field(rn))
}

/// 按通道位宽返回 NEON 编码的 size 字段值。
pub fn neon_size_for_bits(bits : Int) -> UInt {
  match bits {
    8 => 0U
    16 => 1U
    32 => 2U
    64 => 3U
    _ => abort("AArch64 编码器：无效的通道位宽。")
  }
}

/// ldr qN, [x16]
pub fn Assembler::ldr_q(self : Assembler, v : Reg) -> Unit {
  self.emit_u32(0x3DC00200U | rd_field(v))
}

/// str qN, [x16]
pub fn Assembler::str_q(self : Assembler, v : Reg) -> Unit {
  self.emit_u32(0x3D800200U | rd_field(v))
}

/// ldr qN, [xn]
pub fn Assembler::ldr_q_reg(self : Assembler, v : Reg, rn : Reg) -> Unit {
  self.emit_u32(0x3DC00000U | rn_field(rn) | rd_field(v))
}

/// str qN, [xn]
pub fn Assembler::str_q_reg(self : Assembler, v : Reg, rn : Reg) -> Unit {
  self.emit_u32(0x3D800000U | rn_field(rn) | rd_field(v))
}

/// 发出向量二元运算：基址随通道位宽（size）左移填充。
pub fn Assembler::neon_bin(
  self : Assembler,
  base : UInt,
  size : UInt,
  rd : Reg,
  rn : Reg,
  rm : Reg,
) -> Unit {
  self.vec3(base | (size << 22), rd, rn, rm)
}

/// 发出向量一元运算：基址随通道位宽（size）左移填充。
pub fn Assembler::neon_un(
  self : Assembler,
  base : UInt,
  size : UInt,
  rd : Reg,
  rn : Reg,
) -> Unit {
  self.vec2(base | (size << 22), rd, rn)
}

/// 按形状返回通道位宽：传入实际 lane 位宽。
pub fn Assembler::vec_add_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E208400U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_sub_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E208400U, neon_size_for_bits(bits), rd, rn, rm)
}

/// 整数向量乘法：8/16/32 位通道有 NEON 指令，64 位整数在生成器标量展开。
pub fn Assembler::vec_mul_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  match bits {
    8 | 16 | 32 => self.neon_bin(0x4E209C00U, neon_size_for_bits(bits), rd, rn, rm)
    _ => abort("AArch64 编码器：向量乘法无该通道位宽的 NEON 指令。")
  }
}

/// 整数值/浮点值加法：浮点 NEON 的 fadd/fsub 使用 size 0（4s）或 1（2d）。
pub fn Assembler::vec_fadd(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E20D400U, if double { 1U } else { 0U }, rd, rn, rm)
}

pub fn Assembler::vec_fsub(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E20D400U, if double { 3U } else { 2U }, rd, rn, rm)
}

pub fn Assembler::vec_fmul(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E20DC00U, if double { 1U } else { 0U }, rd, rn, rm)
}

pub fn Assembler::vec_fdiv(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E20FC00U, if double { 1U } else { 0U }, rd, rn, rm)
}

pub fn Assembler::vec_neg_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg) -> Unit {
  self.neon_un(0x6E20B800U, neon_size_for_bits(bits), rd, rn)
}

pub fn Assembler::vec_abs_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg) -> Unit {
  self.neon_un(0x4E20B800U, neon_size_for_bits(bits), rd, rn)
}

pub fn Assembler::vec_fneg(self : Assembler, double : Bool, rd : Reg, rn : Reg) -> Unit {
  self.neon_un(0x6E20F800U, if double { 3U } else { 2U }, rd, rn)
}

pub fn Assembler::vec_fabs(self : Assembler, double : Bool, rd : Reg, rn : Reg) -> Unit {
  self.neon_un(0x4E20F800U, if double { 3U } else { 2U }, rd, rn)
}

/// 位运算：and/orr/eor 按 128 位位模式统一使用 16 字节编码（size=0）。
pub fn Assembler::vec_and(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.vec3(0x4E201C00U, rd, rn, rm)
}

pub fn Assembler::vec_orr(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.vec3(0x4EA01C00U, rd, rn, rm)
}

pub fn Assembler::vec_eor(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.vec3(0x6E201C00U, rd, rn, rm)
}

/// mvn vD.16b, vN.16b：按位取反。
pub fn Assembler::vec_mvn(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.vec2(0x6E205800U, rd, rn)
}

/// bic vD.16b, vN.16b, vM.16b：rd = rn 且非 rm。
pub fn Assembler::vec_bic(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.vec3(0x4E601C00U, rd, rn, rm)
}

/// bsl vD.16b, vN.16b, vM.16b：以 rd 原值为掩码，为一位选用 rn，为零选用 rm。
pub fn Assembler::vec_bsl(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.vec3(0x6E601C00U, rd, rn, rm)
}

/// 向量比较：cmeq/cmgt/cmhi/cmge/cmhs。
pub fn Assembler::vec_cmeq_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E208C00U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_cmgt_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E203400U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_cmhi_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E203400U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_cmge_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E203C00U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_cmhs_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E203C00U, neon_size_for_bits(bits), rd, rn, rm)
}

/// 浮点向量比较：fcmeq/fcmgt/fcmge。
pub fn Assembler::vec_fcmeq(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E20E400U, if double { 1U } else { 0U }, rd, rn, rm)
}

pub fn Assembler::vec_fcmgt(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E20E400U, if double { 3U } else { 2U }, rd, rn, rm)
}

pub fn Assembler::vec_fcmge(self : Assembler, double : Bool, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E20E400U, if double { 1U } else { 0U }, rd, rn, rm)
}

/// 整数极值：smin/smax/umin/umax。
pub fn Assembler::vec_smin_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E206C00U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_smax_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x4E206400U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_umin_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E206C00U, neon_size_for_bits(bits), rd, rn, rm)
}

pub fn Assembler::vec_umax_bits(self : Assembler, bits : Int, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.neon_bin(0x6E206400U, neon_size_for_bits(bits), rd, rn, rm)
}

/// 立即移位：op 0=shl、1=ushr、2=sshr；amount 必须在 0..lane_bits-1。
fn Assembler::neon_shift_imm(
  self : Assembler,
  op : Int,
  bits : Int,
  rd : Reg,
  rn : Reg,
  amount : Int,
) -> Unit {
  let size = neon_size_for_bits(bits)
  // 右移立即数按通道位宽求补数编码到 immh:immb。
  let encoded = match op {
    0 => amount
    1 | 2 => bits - amount
    _ => abort("AArch64 编码器：移位运算类别越界。")
  }
  let immh = (1 << size.to_int()) | (encoded >> 3)
  let immb = encoded & 7
  let field = ((immh << 3) | immb).to_uint() << 16
  let base = match op {
    0 => 0x4F005400U
    1 => 0x6F000400U
    2 => 0x4F000400U
    _ => abort("AArch64 编码器：移位运算类别越界。")
  }
  self.vec2(base | field, rd, rn)
}

pub fn Assembler::vec_shl_imm(
  self : Assembler,
  bits : Int,
  rd : Reg,
  rn : Reg,
  amount : Int,
) -> Unit {
  self.neon_shift_imm(0, bits, rd, rn, amount)
}

pub fn Assembler::vec_ushr_imm(
  self : Assembler,
  bits : Int,
  rd : Reg,
  rn : Reg,
  amount : Int,
) -> Unit {
  if amount <= 0 || amount >= bits {
    abort("AArch64 编码器：逻辑右移立即数必须位于 1 到通道位宽减一。")
  }
  self.neon_shift_imm(1, bits, rd, rn, amount)
}

pub fn Assembler::vec_sshr_imm(
  self : Assembler,
  bits : Int,
  rd : Reg,
  rn : Reg,
  amount : Int,
) -> Unit {
  if amount <= 0 || amount >= bits {
    abort("AArch64 编码器：算术右移立即数必须位于 1 到通道位宽减一。")
  }
  self.neon_shift_imm(2, bits, rd, rn, amount)
}

/// 通道提取：b/h/s 使用 umov 写 w 寄存器（高 32 位清零），d 使用 mov 写 x 寄存器。
pub fn Assembler::vec_umov(
  self : Assembler,
  bits : Int,
  lane : Int,
  rd : Reg,
  rn : Reg,
) -> Unit {
  let imm5 = match bits {
    8 => (lane << 1) | 1
    16 => (lane << 2) | 2
    32 => (lane << 3) | 4
    64 => (lane << 4) | 8
    _ => abort("AArch64 编码器：通道提取位宽无效。")
  }
  let base : UInt = if bits == 64 { 0x4E003C00U } else { 0x0E003C00U }
  self.emit_u32(
    base | ((imm5 & 0x1F).to_uint() << 16) | ((rn & 31).to_uint() << 5) | rd_field(rd),
  )
}

/// 逻辑右移 64 位寄存器立即数（1..63）。
pub fn Assembler::lsr_x_imm(self : Assembler, rd : Reg, rn : Reg, amount : Int) -> Unit {
  let immr = (amount & 63).to_uint() << 16
  self.emit_u32(0xD340FC00U | immr | rn_field(rn) | rd_field(rd))
}

/// 逻辑左移 64 位寄存器立即数（0..63）：UBFM 编码。
pub fn Assembler::lsl_x_imm(self : Assembler, rd : Reg, rn : Reg, amount : Int) -> Unit {
  let immr = (64 - amount) & 63
  let imms = (63 - amount) & 63
  self.emit_u32(
    0xD3400000U | (immr.to_uint() << 16) | (imms.to_uint() << 10) | rn_field(rn) |
    rd_field(rd),
  )
}
