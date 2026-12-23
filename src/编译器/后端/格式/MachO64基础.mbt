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

fn mo_put_u32_be(out : Array[Byte], offset : Int, value : Int) -> Unit {
  out[offset] = ((value >> 24) & 0xFF).to_byte()
  out[offset + 1] = ((value >> 16) & 0xFF).to_byte()
  out[offset + 2] = ((value >> 8) & 0xFF).to_byte()
  out[offset + 3] = (value & 0xFF).to_byte()
}
