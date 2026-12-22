pub fn Assembler::movz(self : Assembler, rd : Reg, imm16 : Int, shift : Int) -> Unit {
  let hw = (shift / 16).to_uint() << 21
  self.emit_u32(0xD2800000U | hw | ((imm16 & 0xFFFF).to_uint() << 5) | rd_field(rd))
}

/// movk xd, imm16, lsl shift
pub fn Assembler::movk(self : Assembler, rd : Reg, imm16 : Int, shift : Int) -> Unit {
  let hw = (shift / 16).to_uint() << 21
  self.emit_u32(0xF2800000U | hw | ((imm16 & 0xFFFF).to_uint() << 5) | rd_field(rd))
}

/// 装载 64 位立即数：四条 movz/movk 指令。
pub fn Assembler::mov_imm64(self : Assembler, rd : Reg, value : UInt64) -> Unit {
  self.movz(rd, (value & 0xFFFFUL).to_int(), 0)
  self.movk(rd, ((value >> 16) & 0xFFFFUL).to_int(), 16)
  self.movk(rd, ((value >> 32) & 0xFFFFUL).to_int(), 32)
  self.movk(rd, ((value >> 48) & 0xFFFFUL).to_int(), 48)
}

/// 装载 64 位地址并记录绝对地址重定位，返回首条指令偏移。
pub fn Assembler::mov_abs_placeholder(
  self : Assembler,
  rd : Reg,
  kind : @backend.FixupKind,
  target : @backend.FixupTarget,
  addend : Int,
) -> Int {
  let start = self.code.length()
  self.mov_imm64(rd, 0UL)
  self.add_fixup(start, kind, target, addend)
  start
}

pub fn Assembler::mov_reg(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xAA0003E0U | rn_field(rn) | rd_field(rd))
}

/// mov wd, wn（零扩展至 64 位）。
pub fn Assembler::mov_reg32(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0x2A0003E0U | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::add_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x8B000000U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

/// add xd, xn, xm, lsl #shift
pub fn Assembler::add_reg_lsl(self : Assembler, rd : Reg, rn : Reg, rm : Reg, shift : Int) -> Unit {
  self.emit_u32(0x8B000000U | rm_field(rm) | ((shift & 63).to_uint() << 10) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::sub_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0xCB000000U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::mul_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x9B007C00U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::sdiv_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x9AC00C00U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::udiv_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x9AC00800U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

/// msub xd, xq, xm, xn（取余：xd = xn - xq * xm）。
pub fn Assembler::msub_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg, ra : Reg) -> Unit {
  self.emit_u32(0x9B008000U | rm_field(rm) | ((ra & 31).to_uint() << 10) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::and_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x8A000000U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::orr_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0xAA000000U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::eor_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0xCA000000U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

/// not xd, xn = orn xd, xzr, xn
pub fn Assembler::not_reg(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xAA200000U | rm_field(rn) | rn_field(31) | rd_field(rd))
}

pub fn Assembler::neg_reg(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xCB0003E0U | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::lsl_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x9AC02000U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::lsr_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x9AC02400U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::asr_reg(self : Assembler, rd : Reg, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0x9AC02800U | rm_field(rm) | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::cmp_reg(self : Assembler, rn : Reg, rm : Reg) -> Unit {
  self.emit_u32(0xEB00001FU | rm_field(rm) | rn_field(rn))
}

pub fn Assembler::cset_reg(self : Assembler, rd : Reg, cond : Cond) -> Unit {
  let inv = cond_code(cond) ^ 1
  self.emit_u32(0x9A9F07E0U | (inv.to_uint() << 12) | rd_field(rd))
}

pub fn Assembler::sxtb(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0x93401C00U | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::uxtb(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xD3401C00U | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::sxth(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0x93403C00U | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::uxth(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xD3403C00U | rn_field(rn) | rd_field(rd))
}

pub fn Assembler::sxtw(self : Assembler, rd : Reg, rn : Reg) -> Unit {
  self.emit_u32(0x93407C00U | rn_field(rn) | rd_field(rd))
}

/// sub xd, xn, #imm12
pub fn Assembler::sub_imm(self : Assembler, rd : Reg, rn : Reg, imm : Int) -> Unit {
  self.emit_u32(0xD1000000U | ((imm & 0xFFF).to_uint() << 10) | rn_field(rn) | rd_field(rd))
}

/// add xd, xn, #imm12
pub fn Assembler::add_imm(self : Assembler, rd : Reg, rn : Reg, imm : Int) -> Unit {
  self.emit_u32(0x91000000U | ((imm & 0xFFF).to_uint() << 10) | rn_field(rn) | rd_field(rd))
}

/// sub sp, sp, #imm（超过 12 位立即数时分多次完成，保持 16 字节对齐）
pub fn Assembler::sub_sp(self : Assembler, imm : Int) -> Unit {
  let mut remaining = imm
  while remaining > 0 {
    let chunk = if remaining > 4080 { 4080 } else { remaining }
    self.emit_u32(0xD1000000U | ((chunk & 0xFFF).to_uint() << 10) | rn_field(31) | rd_field(31))
    remaining = remaining - chunk
  }
}

/// add sp, sp, #imm（超过 12 位立即数时分多次完成，保持 16 字节对齐）
pub fn Assembler::add_sp(self : Assembler, imm : Int) -> Unit {
  let mut remaining = imm
  while remaining > 0 {
    let chunk = if remaining > 4080 { 4080 } else { remaining }
    self.emit_u32(0x91000000U | ((chunk & 0xFFF).to_uint() << 10) | rn_field(31) | rd_field(31))
    remaining = remaining - chunk
  }
}

/// stp x29, x30, [sp, #-16]!
pub fn Assembler::stp_pre_sp(self : Assembler, rt : Reg, rt2 : Reg, offset : Int) -> Unit {
  let imm7 = (offset / 8) & 0x7F
  self.emit_u32(0xA9800000U | (imm7.to_uint() << 15) | ((rt2 & 31).to_uint() << 10) | rn_field(31) | rd_field(rt))
}

/// ldp x29, x30, [sp], #16
pub fn Assembler::ldp_post_sp(self : Assembler, rt : Reg, rt2 : Reg, offset : Int) -> Unit {
  let imm7 = (offset / 8) & 0x7F
  self.emit_u32(0xA8C00000U | (imm7.to_uint() << 15) | ((rt2 & 31).to_uint() << 10) | rn_field(31) | rd_field(rt))
}

pub fn Assembler::ret(self : Assembler) -> Unit {
  self.emit_u32(0xD65F03C0U)
}

pub fn Assembler::brk(self : Assembler) -> Unit {
  self.emit_u32(0xD4200000U)
}

pub fn Assembler::svc(self : Assembler) -> Unit {
  self.emit_u32(0xD4000001U)
}

/// svc #imm16（macOS AArch64 使用 svc #0x80）。
pub fn Assembler::svc_imm(self : Assembler, imm : Int) -> Unit {
  self.emit_u32(0xD4000001U | ((imm & 0xFFFF).to_uint() << 5))
}

pub fn Assembler::br_reg(self : Assembler, rn : Reg) -> Unit {
  self.emit_u32(0xD61F0000U | rn_field(rn))
}

pub fn Assembler::blr_reg(self : Assembler, rn : Reg) -> Unit {
  self.emit_u32(0xD63F0000U | rn_field(rn))
}

/// 无条件分支回填，返回指令偏移。
pub fn Assembler::b_placeholder(self : Assembler, label : String) -> Int {
  let offset = self.code.length()
  self.emit_u32(0x14000000U)
  self.add_label_fixup(offset, label, 0)
  offset
}

/// bl 回填，返回指令偏移。
pub fn Assembler::bl_placeholder(self : Assembler, label : String) -> Int {
  let offset = self.code.length()
  self.emit_u32(0x94000000U)
  self.add_label_fixup(offset, label, 0)
  offset
}

/// 条件分支回填，返回指令偏移。
pub fn Assembler::bcond_placeholder(self : Assembler, cond : Cond, label : String) -> Int {
  let offset = self.code.length()
  self.emit_u32(0x54000000U | cond_code(cond).to_uint())
  self.add_label_fixup(offset, label, 1)
  offset
}

/// cbz xn, label
pub fn Assembler::cbz_placeholder(self : Assembler, rn : Reg, label : String) -> Int {
  let offset = self.code.length()
  self.emit_u32(0xB4000000U | rn_field(rn))
  self.add_label_fixup(offset, label, 1)
  offset
}

/// cbnz xn, label
pub fn Assembler::cbnz_placeholder(self : Assembler, rn : Reg, label : String) -> Int {
  let offset = self.code.length()
  self.emit_u32(0xB5000000U | rn_field(rn))
  self.add_label_fixup(offset, label, 1)
  offset
}

/// 从 [xn + 0] 装载 64 位。
pub fn Assembler::ldr_u64(self : Assembler, rt : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xF8400000U | rn_field(rn) | rd_field(rt))
}

/// 向 [xn + 0] 存储 64 位。
pub fn Assembler::str_u64(self : Assembler, rt : Reg, rn : Reg) -> Unit {
  self.emit_u32(0xF8000000U | rn_field(rn) | rd_field(rt))
}

/// 按宽度从 [xn] 装载，符号/零扩展至 64 位。
pub fn Assembler::load_mem(self : Assembler, rt : Reg, rn : Reg, width : @ir.MemWidth, signed : Bool) -> Unit {
  match width {
    @ir.W8 => self.emit_u32((if signed { 0x38800000U } else { 0x38400000U }) | rn_field(rn) | rd_field(rt))
    @ir.W16 => self.emit_u32((if signed { 0x78800000U } else { 0x78400000U }) | rn_field(rn) | rd_field(rt))
    @ir.W32 => self.emit_u32((if signed { 0xB8800000U } else { 0xB8400000U }) | rn_field(rn) | rd_field(rt))
    @ir.W64 => self.emit_u32(0xF8400000U | rn_field(rn) | rd_field(rt))
  }
}

/// 按宽度向 [xn] 存储。
pub fn Assembler::store_mem(self : Assembler, rt : Reg, rn : Reg, width : @ir.MemWidth) -> Unit {
  match width {
    @ir.W8 => self.emit_u32(0x38000000U | rn_field(rn) | rd_field(rt))
    @ir.W16 => self.emit_u32(0x78000000U | rn_field(rn) | rd_field(rt))
    @ir.W32 => self.emit_u32(0xB8000000U | rn_field(rn) | rd_field(rt))
    @ir.W64 => self.emit_u32(0xF8000000U | rn_field(rn) | rd_field(rt))
  }
}
