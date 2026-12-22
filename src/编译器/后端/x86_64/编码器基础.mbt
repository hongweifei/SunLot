/// x86_64 机器码编码器。
///
/// 负责字节序列、指令编码、函数内局部标号回填与模块级重定位记录，
/// 直接生成机器码，保持构建链自包含。

/// 通用寄存器。
pub(all) enum Reg {
  RAX
  RCX
  RDX
  RBX
  RSP
  RBP
  RSI
  RDI
  R8
  R9
  R10
  R11
  R12
  R13
  R14
  R15
}

/// 条件码（Jcc 与 SETcc 的低四位）。
pub(all) enum Cond {
  COverflow
  CNoOverflow
  CLessUnsigned
  CGreaterEqualUnsigned
  CEqual
  CNotEqual
  CLessEqualUnsigned
  CGreaterUnsigned
  CNegative
  CNonNegative
  CParity
  CNoParity
  CLessSigned
  CGreaterEqualSigned
  CLessEqualSigned
  CGreaterSigned
}

pub fn reg_code(reg : Reg) -> Int {
  match reg {
    RAX => 0
    RCX => 1
    RDX => 2
    RBX => 3
    RSP => 4
    RBP => 5
    RSI => 6
    RDI => 7
    R8 => 8
    R9 => 9
    R10 => 10
    R11 => 11
    R12 => 12
    R13 => 13
    R14 => 14
    R15 => 15
  }
}

pub fn cond_code(cond : Cond) -> Int {
  match cond {
    COverflow => 0
    CNoOverflow => 1
    CLessUnsigned => 2
    CGreaterEqualUnsigned => 3
    CEqual => 4
    CNotEqual => 5
    CLessEqualUnsigned => 6
    CGreaterUnsigned => 7
    CNegative => 8
    CNonNegative => 9
    CParity => 10
    CNoParity => 11
    CLessSigned => 12
    CGreaterEqualSigned => 13
    CLessEqualSigned => 14
    CGreaterSigned => 15
  }
}

/// 函数内标号回填记录。
struct LabelFixup {
  offset : Int
  label : String
}

/// 汇编器：维护代码字节、局部标号与模块级重定位记录。
pub(all) struct Assembler {
  code : Array[Byte]
  labels : Array[(String, Int)]
  label_fixups : Array[LabelFixup]
  fixups : Array[@backend.Fixup]
}

pub fn new_assembler() -> Assembler {
  { code: [], labels: [], label_fixups: [], fixups: [] }
}

pub fn Assembler::pos(self : Assembler) -> Int {
  self.code.length()
}

pub fn Assembler::emit_byte(self : Assembler, value : Int) -> Unit {
  self.code.push((value & 0xFF).to_byte())
}

pub fn Assembler::emit_bytes(self : Assembler, values : Array[Int]) -> Unit {
  for v in values {
    self.emit_byte(v)
  }
}

pub fn Assembler::emit_u32(self : Assembler, value : Int) -> Unit {
  for i in 0..<4 {
    self.code.push(((value >> (8 * i)) & 0xFF).to_byte())
  }
}

pub fn Assembler::emit_u64(self : Assembler, value : UInt64) -> Unit {
  for i in 0..<8 {
    self.code.push(((value >> (8 * i)) & 0xFFUL).to_int().to_byte())
  }
}

pub fn Assembler::define_label(self : Assembler, label : String) -> Unit {
  self.labels.push((label, self.code.length()))
}

pub fn Assembler::add_label_fixup(self : Assembler, offset : Int, label : String) -> Unit {
  self.label_fixups.push({ offset, label })
}

pub fn Assembler::add_fixup(
  self : Assembler,
  offset : Int,
  kind : @backend.FixupKind,
  target : @backend.FixupTarget,
  addend : Int,
) -> Unit {
  self.fixups.push({ offset, kind, target, addend })
}

/// 回填所有函数内局部标号。
pub fn Assembler::resolve_labels(self : Assembler) -> Unit {
  for fixup in self.label_fixups {
    let mut found = -1
    for item in self.labels {
      if item.0 == fixup.label {
        found = item.1
      }
    }
    if found < 0 {
      abort("x86_64 编码器：找不到局部标号“" + fixup.label + "”。")
    }
    let relative = found - (fixup.offset + 4)
    self.patch_u32(fixup.offset, relative)
  }
  self.label_fixups.clear()
}

fn Assembler::patch_u32(self : Assembler, offset : Int, value : Int) -> Unit {
  for i in 0..<4 {
    self.code[offset + i] = ((value >> (8 * i)) & 0xFF).to_byte()
  }
}

/// 计算 REX 前缀。
fn rex(w : Bool, r : Bool, x : Bool, b : Bool) -> Int {
  0x40 | (if w { 8 } else { 0 }) | (if r { 4 } else { 0 }) |
  (if x { 2 } else { 0 }) | (if b { 1 } else { 0 })
}

fn Assembler::emit_rex_if_needed(
  self : Assembler,
  w : Bool,
  r : Bool,
  x : Bool,
  b : Bool,
) -> Unit {
  if w || r || x || b {
    self.emit_byte(rex(w, r, x, b))
  }
}

/// mov r64, r64
pub fn Assembler::mov_reg_reg(self : Assembler, dst : Reg, src : Reg) -> Unit {
  let d = reg_code(dst)
  let s = reg_code(src)
  self.emit_byte(rex(true, s >= 8, false, d >= 8))
  self.emit_byte(0x89)
  self.emit_byte(0xC0 | ((s & 7) << 3) | (d & 7))
}

/// mov r64, imm64
pub fn Assembler::mov_reg_imm64(self : Assembler, dst : Reg, value : UInt64) -> Unit {
  let d = reg_code(dst)
  self.emit_byte(rex(true, false, false, d >= 8))
  self.emit_byte(0xB8 + (d & 7))
  self.emit_u64(value)
}

/// mov r64, imm32（符号扩展）
pub fn Assembler::mov_reg_imm32(self : Assembler, dst : Reg, value : Int) -> Unit {
  let d = reg_code(dst)
  self.emit_byte(rex(true, false, false, d >= 8))
  self.emit_byte(0xC7)
  self.emit_byte(0xC0 | (d & 7))
  self.emit_u32(value)
}

/// mov r64, [rbp + disp32]
pub fn Assembler::mov_reg_mem_rbp(self : Assembler, dst : Reg, disp : Int) -> Unit {
  let d = reg_code(dst)
  self.emit_byte(rex(true, d >= 8, false, false))
  self.emit_byte(0x8B)
  self.emit_byte(0x85 | ((d & 7) << 3))
  self.emit_u32(disp)
}

/// mov [rbp + disp32], r64
pub fn Assembler::mov_mem_rbp_reg(self : Assembler, disp : Int, src : Reg) -> Unit {
  let s = reg_code(src)
  self.emit_byte(rex(true, s >= 8, false, false))
  self.emit_byte(0x89)
  self.emit_byte(0x85 | ((s & 7) << 3))
  self.emit_u32(disp)
}

/// lea r64, [rbp + disp32]
pub fn Assembler::lea_reg_rbp(self : Assembler, dst : Reg, disp : Int) -> Unit {
  let d = reg_code(dst)
  self.emit_byte(rex(true, d >= 8, false, false))
  self.emit_byte(0x8D)
  self.emit_byte(0x85 | ((d & 7) << 3))
  self.emit_u32(disp)
}
