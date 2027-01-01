pub fn Assembler::load_mem(
  self : Assembler,
  dst : Reg,
  base : Reg,
  disp : Int,
  width : @ir.MemWidth,
  signed : Bool,
) -> Unit {
  let d = reg_code(dst)
  let b = reg_code(base)
  // base 为 rsp/r12 时需要 SIB 字节。
  let need_sib = (b & 7) == 4
  match width {
    @ir.W8 => {
      self.emit_byte(rex(signed, d >= 8, false, b >= 8))
      self.emit_byte(0x0F)
      self.emit_byte(if signed { 0xBE } else { 0xB6 })
      self.emit_byte(0x80 | ((d & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
    @ir.W16 => {
      self.emit_byte(rex(signed, d >= 8, false, b >= 8))
      self.emit_byte(0x0F)
      self.emit_byte(if signed { 0xBF } else { 0xB7 })
      self.emit_byte(0x80 | ((d & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
    @ir.W32 => {
      if signed {
        self.emit_byte(rex(true, d >= 8, false, b >= 8))
        self.emit_byte(0x63)
      } else {
        self.emit_byte(rex(false, d >= 8, false, b >= 8))
        self.emit_byte(0x8B)
      }
      self.emit_byte(0x80 | ((d & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
    @ir.W64 => {
      self.emit_byte(rex(true, d >= 8, false, b >= 8))
      self.emit_byte(0x8B)
      self.emit_byte(0x80 | ((d & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
  }
}

/// 按宽度从 [base + disp32] 存储 src。
pub fn Assembler::store_mem(
  self : Assembler,
  base : Reg,
  disp : Int,
  src : Reg,
  width : @ir.MemWidth,
) -> Unit {
  let s = reg_code(src)
  let b = reg_code(base)
  let need_sib = (b & 7) == 4
  match width {
    @ir.W8 => {
      self.emit_byte(rex(false, s >= 8, false, b >= 8))
      self.emit_byte(0x88)
      self.emit_byte(0x80 | ((s & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
    @ir.W16 => {
      self.emit_byte(0x66)
      self.emit_byte(rex(false, s >= 8, false, b >= 8))
      self.emit_byte(0x89)
      self.emit_byte(0x80 | ((s & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
    @ir.W32 => {
      self.emit_byte(rex(false, s >= 8, false, b >= 8))
      self.emit_byte(0x89)
      self.emit_byte(0x80 | ((s & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
    @ir.W64 => {
      self.emit_byte(rex(true, s >= 8, false, b >= 8))
      self.emit_byte(0x89)
      self.emit_byte(0x80 | ((s & 7) << 3) | (b & 7))
      if need_sib {
        self.emit_byte(0x24)
      }
      self.emit_u32(disp)
    }
  }
}

/// movzx eax, word ptr [rax + rdx * 2 + 24]
pub fn Assembler::load_text_code_unit(self : Assembler) -> Unit {
  self.emit_byte(0x0F)
  self.emit_byte(0xB7)
  self.emit_byte(0x44)
  self.emit_byte(0x50)
  self.emit_byte(0x18)
}

/// 装载十六字节值或拷贝字节：rep movsb（rdi=目，rsi=源，rcx=长）。
pub fn Assembler::rep_movsb(self : Assembler) -> Unit {
  self.emit_byte(0xF3)
  self.emit_byte(0xA4)
}

/// 清零字节：rep stosb（rdi=目，al=0，rcx=长）。
pub fn Assembler::rep_stosb(self : Assembler) -> Unit {
  self.emit_byte(0xF3)
  self.emit_byte(0xAA)
}

/// 发出 movq xmm, r64。
/// 发出 movd reg, xmm：取单精度位模式并按 32 位零扩展写入通用寄存器。
pub fn Assembler::movd_reg_xmm(self : Assembler, reg : Reg, xmm : Int) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(0x66)
  self.emit_byte(rex(false, xmm >= 8, false, r >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0x7E)
  self.emit_byte(0xC0 | ((xmm & 7) << 3) | (r & 7))
}

pub fn Assembler::movq_xmm_reg(self : Assembler, xmm : Int, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(0x66)
  self.emit_byte(rex(true, xmm >= 8, false, r >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0x6E)
  self.emit_byte(0xC0 | ((xmm & 7) << 3) | (r & 7))
}

/// 发出 movq r64, xmm。
pub fn Assembler::movq_reg_xmm(self : Assembler, reg : Reg, xmm : Int) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(0x66)
  self.emit_byte(rex(true, xmm >= 8, false, r >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0x7E)
  self.emit_byte(0xC0 | ((xmm & 7) << 3) | (r & 7))
}

/// 发出 movsd xmm, [rbp + disp32]。
pub fn Assembler::movsd_xmm_mem_rbp(self : Assembler, xmm : Int, disp : Int) -> Unit {
  self.emit_byte(0xF2)
  if xmm >= 8 {
    self.emit_byte(0x44)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x10)
  self.emit_byte(0x85 | ((xmm & 7) << 3))
  self.emit_u32(disp)
}

/// 发出 movsd [rbp + disp32], xmm。
pub fn Assembler::movsd_mem_rbp_xmm(self : Assembler, disp : Int, xmm : Int) -> Unit {
  self.emit_byte(0xF2)
  if xmm >= 8 {
    self.emit_byte(0x44)
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x11)
  self.emit_byte(0x85 | ((xmm & 7) << 3))
  self.emit_u32(disp)
}

fn Assembler::sse_bin(
  self : Assembler,
  prefix : Int,
  opcode : Int,
  dst : Int,
  src : Int,
) -> Unit {
  self.emit_byte(prefix)
  if dst >= 8 || src >= 8 {
    self.emit_byte(0x44 | (if dst >= 8 { 4 } else { 0 }) | (if src >= 8 { 1 } else { 0 }))
  }
  self.emit_byte(0x0F)
  self.emit_byte(opcode)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
}

pub fn Assembler::addsd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF2, 0x58, dst, src)
}

pub fn Assembler::subsd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF2, 0x5C, dst, src)
}

pub fn Assembler::mulsd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF2, 0x59, dst, src)
}

pub fn Assembler::divsd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF2, 0x5E, dst, src)
}

pub fn Assembler::addss(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF3, 0x58, dst, src)
}

pub fn Assembler::subss(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF3, 0x5C, dst, src)
}

pub fn Assembler::mulss(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF3, 0x59, dst, src)
}

pub fn Assembler::divss(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF3, 0x5E, dst, src)
}

pub fn Assembler::ucomisd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0x66, 0x2E, dst, src)
}

/// 发出 ucomiss xmm, xmm：单精度无序比较，与 ucomisd 共享 ZF、PF、CF 语义。
pub fn Assembler::ucomiss(self : Assembler, dst : Int, src : Int) -> Unit {
  if dst >= 8 || src >= 8 {
    self.emit_byte(0x44 | (if dst >= 8 { 4 } else { 0 }) | (if src >= 8 { 1 } else { 0 }))
  }
  self.emit_byte(0x0F)
  self.emit_byte(0x2E)
  self.emit_byte(0xC0 | ((dst & 7) << 3) | (src & 7))
}

/// 发出 cvtsi2ss xmm, reg（F3 0F 2A /r，64 位源）。
pub fn Assembler::cvtsi2ss(self : Assembler, xmm : Int, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(0xF3)
  self.emit_byte(rex(true, xmm >= 8, false, r >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0x2A)
  self.emit_byte(0xC0 | ((xmm & 7) << 3) | (r & 7))
}

pub fn Assembler::cvtsi2sd(self : Assembler, xmm : Int, reg : Reg) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(0xF2)
  self.emit_byte(rex(true, xmm >= 8, false, r >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0x2A)
  self.emit_byte(0xC0 | ((xmm & 7) << 3) | (r & 7))
}

pub fn Assembler::cvttsd2si(self : Assembler, reg : Reg, xmm : Int) -> Unit {
  let r = reg_code(reg)
  self.emit_byte(0xF2)
  self.emit_byte(rex(true, xmm >= 8, false, r >= 8))
  self.emit_byte(0x0F)
  self.emit_byte(0x2C)
  self.emit_byte(0xC0 | ((xmm & 7) << 3) | (r & 7))
}

/// 发出 cvtsd2ss xmm, xmm。
pub fn Assembler::cvtsd2ss(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF2, 0x5A, dst, src)
}

/// 发出 cvtss2sd xmm, xmm。
pub fn Assembler::cvtss2sd(self : Assembler, dst : Int, src : Int) -> Unit {
  self.sse_bin(0xF3, 0x5A, dst, src)
}

/// 端口读：in al, dx（8 位）；in eax, dx（32 位）。
pub fn Assembler::in_al_dx(self : Assembler) -> Unit {
  self.emit_bytes([0xEC])
}

pub fn Assembler::in_eax_dx(self : Assembler) -> Unit {
  self.emit_bytes([0xED])
}

/// 端口写：out dx, al（8 位）；out dx, eax（32 位）。
pub fn Assembler::out_dx_al(self : Assembler) -> Unit {
  self.emit_bytes([0xEE])
}

pub fn Assembler::out_dx_eax(self : Assembler) -> Unit {
  self.emit_bytes([0xEF])
}

/// 完整内存屏障：mfence（0F AE F0）。
pub fn Assembler::mfence(self : Assembler) -> Unit {
  self.emit_bytes([0x0F, 0xAE, 0xF0])
}
