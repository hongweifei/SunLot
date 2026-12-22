pub fn Assembler::ldr_fp(self : Assembler, dt : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xFC400000U | rn_field(rn) | rd_field(dt))
}

pub fn Assembler::str_fp(self : Assembler, dt : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xFC000000U | rn_field(rn) | rd_field(dt))
}

pub fn Assembler::fmov_x_d(self : Assembler, xd : Reg, dn : Reg) -> Unit {
  self.emit_u32(0x9E660000U | rn_field(dn) | rd_field(xd))
}

pub fn Assembler::fmov_d_x(self : Assembler, dd : Reg, xn : Reg) -> Unit {
  self.emit_u32(0x9E670000U | rn_field(xn) | rd_field(dd))
}

/// fmov wd, sn（单精度位模式移入通用寄存器低 32 位，高位清零）
pub fn Assembler::fmov_w_s(self : Assembler, wd : Reg, sn : Reg) -> Unit {
  self.emit_u32(0x1E260000U | rn_field(sn) | rd_field(wd))
}

/// fmov sd, wn（通用寄存器低 32 位位模式移入单精度寄存器）
pub fn Assembler::fmov_s_w(self : Assembler, sd : Reg, wn : Reg) -> Unit {
  self.emit_u32(0x1E270000U | rn_field(wn) | rd_field(sd))
}

pub fn Assembler::fadd(self : Assembler, dd : Reg, dn : Reg, dm : Reg) -> Unit {
  self.emit_u32(0x1E602800U | rm_field(dm) | rn_field(dn) | rd_field(dd))
}

pub fn Assembler::fsub(self : Assembler, dd : Reg, dn : Reg, dm : Reg) -> Unit {
  self.emit_u32(0x1E603800U | rm_field(dm) | rn_field(dn) | rd_field(dd))
}

pub fn Assembler::fmul(self : Assembler, dd : Reg, dn : Reg, dm : Reg) -> Unit {
  self.emit_u32(0x1E600800U | rm_field(dm) | rn_field(dn) | rd_field(dd))
}

pub fn Assembler::fdiv(self : Assembler, dd : Reg, dn : Reg, dm : Reg) -> Unit {
  self.emit_u32(0x1E601800U | rm_field(dm) | rn_field(dn) | rd_field(dd))
}

pub fn Assembler::fneg(self : Assembler, dd : Reg, dn : Reg) -> Unit {
  self.emit_u32(0x1E614000U | rn_field(dn) | rd_field(dd))
}

/// 单精度浮点运算。
pub fn Assembler::fadd_s(self : Assembler, sd : Reg, sn : Reg, sm : Reg) -> Unit {
  self.emit_u32(0x1E202800U | rm_field(sm) | rn_field(sn) | rd_field(sd))
}

pub fn Assembler::fsub_s(self : Assembler, sd : Reg, sn : Reg, sm : Reg) -> Unit {
  self.emit_u32(0x1E203800U | rm_field(sm) | rn_field(sn) | rd_field(sd))
}

pub fn Assembler::fmul_s(self : Assembler, sd : Reg, sn : Reg, sm : Reg) -> Unit {
  self.emit_u32(0x1E200800U | rm_field(sm) | rn_field(sn) | rd_field(sd))
}

pub fn Assembler::fdiv_s(self : Assembler, sd : Reg, sn : Reg, sm : Reg) -> Unit {
  self.emit_u32(0x1E201800U | rm_field(sm) | rn_field(sn) | rd_field(sd))
}

pub fn Assembler::fneg_s(self : Assembler, sd : Reg, sn : Reg) -> Unit {
  self.emit_u32(0x1E214000U | rn_field(sn) | rd_field(sd))
}

pub fn Assembler::fcmp_s(self : Assembler, sn : Reg, sm : Reg) -> Unit {
  self.emit_u32(0x1E202000U | rm_field(sm) | rn_field(sn))
}

/// 整数与浮点转换（64 位整数源/目标）。
pub fn Assembler::scvtf_s(self : Assembler, sd : Reg, xn : Reg) -> Unit {
  self.emit_u32(0x9E220000U | rn_field(xn) | rd_field(sd))
}

pub fn Assembler::ucvtf(self : Assembler, dd : Reg, xn : Reg) -> Unit {
  self.emit_u32(0x9E630000U | rn_field(xn) | rd_field(dd))
}

pub fn Assembler::ucvtf_s(self : Assembler, sd : Reg, xn : Reg) -> Unit {
  self.emit_u32(0x9E230000U | rn_field(xn) | rd_field(sd))
}

pub fn Assembler::fcvtzs_s(self : Assembler, xd : Reg, sn : Reg) -> Unit {
  self.emit_u32(0x9E380000U | rn_field(sn) | rd_field(xd))
}

pub fn Assembler::fcvtzu(self : Assembler, xd : Reg, dn : Reg) -> Unit {
  self.emit_u32(0x9E790000U | rn_field(dn) | rd_field(xd))
}

pub fn Assembler::fcvtzu_s(self : Assembler, xd : Reg, sn : Reg) -> Unit {
  self.emit_u32(0x9E390000U | rn_field(sn) | rd_field(xd))
}

pub fn Assembler::fcmp(self : Assembler, dn : Reg, dm : Reg) -> Unit {
  self.emit_u32(0x1E602000U | rm_field(dm) | rn_field(dn))
}

pub fn Assembler::scvtf(self : Assembler, dd : Reg, xn : Reg) -> Unit {
  self.emit_u32(0x9E220000U | rn_field(xn) | rd_field(dd))
}

pub fn Assembler::fcvtzs(self : Assembler, xd : Reg, dn : Reg) -> Unit {
  self.emit_u32(0x9E780000U | rn_field(dn) | rd_field(xd))
}

pub fn Assembler::fcvt_d_s(self : Assembler, dd : Reg, sn : Reg) -> Unit {
  self.emit_u32(0x1E22C000U | rn_field(sn) | rd_field(dd))
}

pub fn Assembler::fcvt_s_d(self : Assembler, sd : Reg, dn : Reg) -> Unit {
  self.emit_u32(0x1E624000U | rn_field(dn) | rd_field(sd))
}
