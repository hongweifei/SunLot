/// AArch64 机器码编码器。
///
/// 负责指令编码、函数内标号回填与模块级重定位记录，直接生成机器码。

/// 通用寄存器编号 0 至 30；31 作为零寄存器或栈指针按指令语义解释。
pub type Reg = Int

pub const XZR : Reg = 31
pub const SP : Reg = 31

/// 条件码。
pub(all) enum Cond {
  CEq
  CNe
  CCs
  CCc
  CMi
  CPl
  CVs
  CVc
  CHi
  CLs
  CGe
  CLt
  CGt
  CLe
}

pub fn cond_code(c : Cond) -> Int {
  match c {
    CEq => 0
    CNe => 1
    CCs => 2
    CCc => 3
    CMi => 4
    CPl => 5
    CVs => 6
    CVc => 7
    CHi => 8
    CLs => 9
    CGe => 10
    CLt => 11
    CGt => 12
    CLe => 13
  }
}

struct LabelFixup {
  offset : Int
  label : String
  kind : Int // 0 = 分支26位，1 = 条件分支19位
}

/// AArch64 汇编器。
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

pub fn Assembler::emit_u32(self : Assembler, value : UInt) -> Unit {
  for i in 0..<4 {
    self.code.push(((value >> (8 * i)) & 0xFFU).to_int().to_byte())
  }
}

pub fn Assembler::define_label(self : Assembler, label : String) -> Unit {
  self.labels.push((label, self.code.length()))
}

pub fn Assembler::add_label_fixup(self : Assembler, offset : Int, label : String, kind : Int) -> Unit {
  self.label_fixups.push({ offset, label, kind })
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

pub fn Assembler::resolve_labels(self : Assembler) -> Unit {
  for fixup in self.label_fixups {
    let mut found = -1
    for item in self.labels {
      if item.0 == fixup.label {
        found = item.1
      }
    }
    if found < 0 {
      abort("AArch64 编码器：找不到局部标号“" + fixup.label + "”。")
    }
    let delta = found - fixup.offset
    if fixup.kind == 0 {
      let imm = (delta >> 2) & 0x03FFFFFF
      let instr_bits = self.read_u32(fixup.offset)
      let new_instr = (instr_bits & 0xFC000000U) | imm.to_uint()
      self.patch_u32(fixup.offset, new_instr)
    } else {
      let imm = (delta >> 2) & 0x7FFFF
      let instr_bits = self.read_u32(fixup.offset)
      let new_instr = (instr_bits & 0xFF00001FU) | (imm.to_uint() << 5)
      self.patch_u32(fixup.offset, new_instr)
    }
  }
  self.label_fixups.clear()
}

fn Assembler::read_u32(self : Assembler, offset : Int) -> UInt {
  let mut value : UInt = 0U
  for i in 0..<4 {
    value = value | (self.code[offset + i].to_int().to_uint() << (8 * i))
  }
  value
}

fn Assembler::patch_u32(self : Assembler, offset : Int, value : UInt) -> Unit {
  for i in 0..<4 {
    self.code[offset + i] = ((value >> (8 * i)) & 0xFFU).to_int().to_byte()
  }
}

fn rd_field(rd : Reg) -> UInt {
  (rd & 31).to_uint() << 0
}

fn rn_field(rn : Reg) -> UInt {
  (rn & 31).to_uint() << 5
}

fn rm_field(rm : Reg) -> UInt {
  (rm & 31).to_uint() << 16
}

/// movz xd, imm16
