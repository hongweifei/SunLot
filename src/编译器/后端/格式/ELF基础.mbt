/// ELF64 公共结构与头部写出辅助。
///
/// 供系统 ELF64 可执行文件写出器与裸机 ELF64 映像写出器共用，
/// 保证标识、头字段、程序头与节头按统一布局编码。

const ELF_HEADER_SIZE : Int = 64
const PROGRAM_HEADER_SIZE : Int = 56
const ELF_SECTION_HEADER_SIZE : Int = 64
const ELF_PAGE_SIZE : Int = 0x1000

/// 写出 ELF64 文件头；调用方预先分配至少 64 字节。
fn write_elf64_header(
  out : Array[Byte],
  machine : Int,
  entry : UInt64,
  phoff : UInt64,
  shoff : UInt64,
  phnum : Int,
  shnum : Int,
  shstrndx : Int,
) -> Unit {
  out[0] = (0x7F).to_byte()
  out[1] = (0x45).to_byte() // E
  out[2] = (0x4C).to_byte() // L
  out[3] = (0x46).to_byte() // F
  out[4] = (2).to_byte() // ELFCLASS64
  out[5] = (1).to_byte() // ELFDATA2LSB
  out[6] = (1).to_byte() // EV_CURRENT
  out[7] = (0).to_byte() // ELFOSABI_NONE
  put_u16(out, 16, 2) // ET_EXEC
  put_u16(out, 18, machine)
  put_u32(out, 20, 1)
  put_u64(out, 24, entry)
  put_u64(out, 32, phoff)
  put_u64(out, 40, shoff)
  put_u32(out, 48, 0)
  put_u16(out, 52, ELF_HEADER_SIZE)
  put_u16(out, 54, PROGRAM_HEADER_SIZE)
  put_u16(out, 56, phnum)
  put_u16(out, 58, ELF_SECTION_HEADER_SIZE)
  put_u16(out, 60, shnum)
  put_u16(out, 62, shstrndx)
}

/// 写出一个 ELF64 程序头。
fn write_elf64_program_header(
  out : Array[Byte],
  index : Int,
  p_type : Int,
  p_flags : Int,
  p_offset : Int,
  p_vaddr : UInt64,
  p_filesz : Int,
  p_memsz : Int,
  p_align : Int,
) -> Unit {
  let base = ELF_HEADER_SIZE + index * PROGRAM_HEADER_SIZE
  put_u32(out, base, p_type)
  put_u32(out, base + 4, p_flags)
  put_u64(out, base + 8, p_offset.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 16, p_vaddr)
  put_u64(out, base + 24, p_vaddr)
  put_u64(out, base + 32, p_filesz.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 40, p_memsz.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 48, p_align.to_int64().reinterpret_as_uint64())
}

/// 写出一个 ELF64 节头。
fn write_elf64_section_header(
  out : Array[Byte],
  base : Int,
  name_off : Int,
  sh_type : Int,
  flags : UInt64,
  addr : UInt64,
  offset : Int,
  size : Int,
  link : Int,
  info : Int,
  align : Int,
  entsize : Int,
) -> Unit {
  put_u32(out, base, name_off)
  put_u32(out, base + 4, sh_type)
  put_u64(out, base + 8, flags)
  put_u64(out, base + 16, addr)
  put_u64(out, base + 24, offset.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 32, size.to_int64().reinterpret_as_uint64())
  put_u32(out, base + 40, link)
  put_u32(out, base + 44, info)
  put_u64(out, base + 48, align.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 56, entsize.to_int64().reinterpret_as_uint64())
}
