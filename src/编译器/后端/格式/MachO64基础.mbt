/// Mach-O 64 可执行文件写出器。
///
/// 生成四段结构：__PAGEZERO、__TEXT（含 __text 节）、__DATA（含 __data 节）、
/// __LINKEDIT。装载命令包含 LC_SEGMENT_64、LC_DYLD_INFO_ONLY、LC_LOAD_DYLIB、
/// LC_LOAD_DYLINKER、LC_MAIN、LC_BUILD_VERSION；AArch64 目标额外生成
/// LC_CODE_SIGNATURE 与 ad-hoc 代码签名。

const MO_PAGE_SIZE : Int = 0x1000
const MO_BASE_ADDR : UInt64 = 0x100000000UL
const MO_HEADER_SIZE : Int = 32
const MO_SEGMENT_CMD_SIZE : Int = 72
const MO_SECTION_SIZE : Int = 80
const MO_LC_DYLD_INFO_ONLY : Int = 0x80000022
const MO_LC_LOAD_DYLIB : Int = 0x0C
const MO_LC_LOAD_DYLINKER : Int = 0x0E
const MO_LC_MAIN : Int = 0x80000028
const MO_LC_BUILD_VERSION : Int = 0x32
const MO_LC_CODE_SIGNATURE : Int = 0x1D
const MO_STUB_SIZE_X86_64 : Int = 29
const MO_STUB_SIZE_AARCH64 : Int = 36

fn mo_align_up(value : Int, align : Int) -> Int {
  let rem = value % align
  if rem == 0 {
    value
  } else {
    value + (align - rem)
  }
}

fn mo_put_u32_le(out : Array[Byte], offset : Int, value : Int) -> Unit {
  for i in 0..<4 {
    out[offset + i] = ((value >> (8 * i)) & 0xFF).to_byte()
  }
}

fn mo_put_u64_le(out : Array[Byte], offset : Int, value : UInt64) -> Unit {
  for i in 0..<8 {
    out[offset + i] = ((value >> (8 * i)) & 0xFFUL).to_int().to_byte()
  }
}

fn mo_put_u32_be(out : Array[Byte], offset : Int, value : Int) -> Unit {
  out[offset] = ((value >> 24) & 0xFF).to_byte()
  out[offset + 1] = ((value >> 16) & 0xFF).to_byte()
  out[offset + 2] = ((value >> 8) & 0xFF).to_byte()
  out[offset + 3] = (value & 0xFF).to_byte()
}

fn mo_put_u64_be(out : Array[Byte], offset : Int, value : Int) -> Unit {
  for i in 0..<8 {
    out[offset + i] = ((value >> (56 - 8 * i)) & 0xFF).to_byte()
  }
}

fn mo_put_string(out : Array[Byte], offset : Int, text : String) -> Unit {
  for i in 0..<text.length() {
    out[offset + i] = text.at(i).to_int().to_byte()
  }
}

fn mo_append_string(out : Array[Byte], text : String) -> Unit {
  for i in 0..<text.length() {
    out.push(text.at(i).to_int().to_byte())
  }
}

fn mo_append_u32_le(out : Array[Byte], value : Int) -> Unit {
  for i in 0..<4 {
    out.push(((value >> (8 * i)) & 0xFF).to_byte())
  }
}

fn mo_append_u64_le(out : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<8 {
    out.push(((value >> (8 * i)) & 0xFFUL).to_int().to_byte())
  }
}

fn mo_get_u32_le(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn mo_patch_aarch64_abs64(code : Array[Byte], offset : Int, target : UInt64) -> Unit {
  if offset < 0 || offset + 16 > code.length() {
    abort("Mach-O 写出器：AArch64 绝对地址修正偏移越界。")
  }
  for i in 0..<4 {
    let pos = offset + i * 4
    let instr = mo_get_u32_le(code, pos)
    let chunk = ((target >> (16 * i)) & 0xFFFFUL).to_int()
    let patched = (instr & (0xFFFF << 5).lnot()) | (chunk << 5)
    mo_put_u32_le(code, pos, patched)
  }
}

// ---- SHA-256（用于 AArch64 ad-hoc 代码签名） ----
