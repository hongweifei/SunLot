fn Assembler::alu_reg_reg(
  self : Assembler,
  opcode : Int,
  dst : Reg,
  src : Reg,
) -> Unit {
  let d = reg_code(dst)
  let s = reg_code(src)
  self.emit_byte(rex(true, s >= 8, false, d >= 8))
  self.emit_byte(opcode)
  self.emit_byte(0xC0 | ((s & 7) << 3) | (d & 7))
}

pub fn Assembler::add_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x01, dst, src)
}

pub fn Assembler::sub_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x29, dst, src)
}

pub fn Assembler::and_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x21, dst, src)
}

pub fn Assembler::or_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x09, dst, src)
}

pub fn Assembler::xor_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x31, dst, src)
}

pub fn Assembler::cmp_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x39, dst, src)
}

pub fn Assembler::test_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  self.alu_reg_reg(0x85, dst, src)
}

pub fn Assembler::imul_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  let d = reg_code(dst)
  let s = reg_code(src)
  self.emit_byte(rex(true, d >= 8, false, s >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0xAF)
  self.emit_byte(0xC0 | ((d & 7) << 3) | (s & 7))
}

pub fn Assembler::cqo(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x99)
}

pub fn Assembler::idiv_reg(self : Assembler, src : Reg) -> Unit {
  let s = reg_code(src)
  self.emit_byte(rex(true, false, false, s >= 8))
  self.emit_byte(0xF7)
  self.emit_byte(0xF8 | (s & 7))
}

pub fn Assembler::div_reg(self : Assembler, src : Reg) -> Unit {
  let s = reg_code(src)
  self.emit_byte(rex(true, false, false, s >= 8))
  self.emit_byte(0xF7)
  self.emit_byte(0xF0 | (s & 7))
}

pub fn Assembler::neg_reg(self : Assembler, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(rex(true, false, false, r >= 8))
  self.emit_byte(0xF7)
  self.emit_byte(0xD8 | (r & 7))
}

pub fn Assembler::not_reg(self : Assembler, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(rex(true, false, false, r >= 8))
  self.emit_byte(0xF7)
  self.emit_byte(0xD0 | (r & 7))
}

/// 按 cl 移位：op_ext 为 4（左移）、5（逻辑右移）、7（算术右移）。
pub fn Assembler::shift_reg_cl(self : Assembler, op_ext : Int, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(rex(true, false, false, r >= 8))
  self.emit_byte(0xD3)
  self.emit_byte(0xC0 | ((op_ext & 7) << 3) | (r & 7))
}

pub fn Assembler::setcc_al(self : Assembler, cond : Cond) -> Unit {
  self.emit_byte(0x0F)
  self.emit_byte(0x90 + cond_code(cond))
  self.emit_byte(0xC0)
}

pub fn Assembler::movzx_rax_al(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x0F)
  self.emit_byte(0xB6)
  self.emit_byte(0xC0)
}

/// 发出 movzx rcx, al：ModRM 寄存器字段为 rcx、r/m 字段为 al。
pub fn Assembler::movzx_rcx_al(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x0F)
  self.emit_byte(0xB6)
  self.emit_byte(0xC8)
}

pub fn Assembler::movsxd_rax_eax(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x63)
  self.emit_byte(0xC0)
}

pub fn Assembler::movsx_rax_ax(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x0F)
  self.emit_byte(0xBF)
  self.emit_byte(0xC0)
}

pub fn Assembler::movzx_rax_ax(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x0F)
  self.emit_byte(0xB7)
  self.emit_byte(0xC0)
}

pub fn Assembler::movzx_rax_eax(self : Assembler) -> Unit {
  self.emit_byte(0x89)
  self.emit_byte(0xC0)
}

pub fn Assembler::movsx_rax_al(self : Assembler) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x0F)
  self.emit_byte(0xBE)
  self.emit_byte(0xC0)
}

pub fn Assembler::push_reg(self : Assembler, reg : Reg) -> Unit {
  let r = reg_code(reg)
  if r >= 8 {
    self.emit_byte(0x41)
  }
  self.emit_byte(0x50 + (r & 7))
}

pub fn Assembler::pop_reg(self : Assembler, reg : Reg) -> Unit {
  let r = reg_code(reg)
  if r >= 8 {
    self.emit_byte(0x41)
  }
  self.emit_byte(0x58 + (r & 7))
}

pub fn Assembler::ret(self : Assembler) -> Unit {
  self.emit_byte(0xC3)
}

pub fn Assembler::nop(self : Assembler) -> Unit {
  self.emit_byte(0x90)
}

pub fn Assembler::syscall(self : Assembler) -> Unit {
  self.emit_byte(0x0F)
  self.emit_byte(0x05)
}

pub fn Assembler::ud2(self : Assembler) -> Unit {
  self.emit_byte(0x0F)
  self.emit_byte(0x0B)
}

/// 发出 jmp rel32，返回位移字段偏移。
pub fn Assembler::jmp_rel32_placeholder(self : Assembler) -> Int {
  self.emit_byte(0xE9)
  let offset = self.code.length()
  self.emit_u32(0)
  offset
}

/// 发出 jcc rel32，返回位移字段偏移。
pub fn Assembler::jcc_rel32_placeholder(self : Assembler, cond : Cond) -> Int {
  self.emit_byte(0x0F)
  self.emit_byte(0x80 + cond_code(cond))
  let offset = self.code.length()
  self.emit_u32(0)
  offset
}

/// 发出 call rel32，返回位移字段偏移。
pub fn Assembler::call_rel32_placeholder(self : Assembler) -> Int {
  self.emit_byte(0xE8)
  let offset = self.code.length()
  self.emit_u32(0)
  offset
}

pub fn Assembler::call_reg(self : Assembler, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_rex_if_needed(false, false, false, r >= 8)
  self.emit_byte(0xFF)
  self.emit_byte(0xD0 | (r & 7))
}

pub fn Assembler::jmp_reg(self : Assembler, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_rex_if_needed(false, false, false, r >= 8)
  self.emit_byte(0xFF)
  self.emit_byte(0xE0 | (r & 7))
}

pub fn Assembler::sub_rsp_imm(self : Assembler, value : Int) -> Unit {
  if value == 0 {
    return
  }
  self.emit_byte(0x48)
  self.emit_byte(0x81)
  self.emit_byte(0xEC)
  self.emit_u32(value)
}

pub fn Assembler::add_rsp_imm(self : Assembler, value : Int) -> Unit {
  if value == 0 {
    return
  }
  self.emit_byte(0x48)
  self.emit_byte(0x81)
  self.emit_byte(0xC4)
  self.emit_u32(value)
}

pub fn Assembler::and_rsp_imm8(self : Assembler, value : Int) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x83)
  self.emit_byte(0xE4)
  self.emit_byte(value & 0xFF)
}

/// 发出 mov edi, eax
pub fn Assembler::mov_edi_eax(self : Assembler) -> Unit {
  self.emit_byte(0x89)
  self.emit_byte(0xC7)
}

/// 发出 mov eax, imm32
pub fn Assembler::mov_eax_imm32(self : Assembler, value : Int) -> Unit {
  self.emit_byte(0xB8)
  self.emit_u32(value)
}

/// 发出 cmp rax, imm32。
pub fn Assembler::cmp_rax_imm32(self : Assembler, value : Int) -> Unit {
  self.emit_byte(0x48)
  self.emit_byte(0x3D)
  self.emit_u32(value)
}

/// 按宽度与符号性从 [base + disp32] 装载到 dst。
