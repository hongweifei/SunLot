/// 裸机参考平台 ELF64 静态映像写出器。
///
/// 按目标与格式规范生成 ET_EXEC 映像：`.text.boot` 入口桩、`.text`、`.rodata`、
/// `.data`、`.bss`、符号表与字符串表；采用固定段、入口桩与静态裸机布局。
/// x86_64 同时写出 Xen PVH 启动 note，并将入口地址与栈/堆/映像边界符号写入符号表。

const BM_BOOT_OFFSET : Int = 0x1000
const BM_NOTE_OFFSET : Int = 0x200
const BM_BSS_SIZE : Int = 0x4000
const BM_SECTION_COUNT_X64 : Int = 10
const BM_SECTION_COUNT_A64 : Int = 9
const BM_BOOT_SIZE_X64 : Int = 50
const BM_BOOT_SIZE_A64 : Int = 100

fn bm_vaddr(base : UInt64, boot_off : Int, offset : Int) -> UInt64 {
  base + (offset - boot_off).to_int64().reinterpret_as_uint64()
}

fn bm_append_u64(out : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<8 {
    out.push(((value >> (8 * i)) & 0xFFUL).to_int().to_byte())
  }
}

fn bm_append_u32(out : Array[Byte], value : Int) -> Unit {
  for i in 0..<4 {
    out.push(((value >> (8 * i)) & 0xFF).to_byte())
  }
}

fn bm_build_stub_x86_64(
  stack_top : UInt64,
  bss_start : UInt64,
  bss_size : Int,
  entry_addr : UInt64,
) -> Array[Byte] {
  let stub : Array[Byte] = []
  stub.push((0xFA).to_byte()) // cli
  stub.push((0x48).to_byte())
  stub.push((0xBC).to_byte())
  bm_append_u64(stub, stack_top) // mov rsp, imm64
  stub.push((0x48).to_byte())
  stub.push((0xBF).to_byte())
  bm_append_u64(stub, bss_start) // mov rdi, imm64
  stub.push((0x48).to_byte())
  stub.push((0xB9).to_byte())
  bm_append_u64(stub, bss_size.to_int64().reinterpret_as_uint64()) // mov rcx, imm64
  stub.push((0x31).to_byte())
  stub.push((0xC0).to_byte()) // xor eax, eax
  stub.push((0xF3).to_byte())
  stub.push((0xAA).to_byte()) // rep stosb
  stub.push((0x48).to_byte())
  stub.push((0xB8).to_byte())
  bm_append_u64(stub, entry_addr) // mov rax, imm64
  stub.push((0xFF).to_byte())
  stub.push((0xD0).to_byte()) // call rax
  stub.push((0xF4).to_byte()) // hlt
  stub.push((0xEB).to_byte())
  stub.push((0xFD).to_byte()) // jmp back to hlt
  stub
}

fn bm_emit_mov_imm64(stub : Array[Byte], reg : Int, value : UInt64) -> Unit {
  for i in 0..<4 {
    let chunk = ((value >> (16 * i)) & 0xFFFFUL).to_int()
    let base = if i == 0 { 0xD2800000 } else { 0xF2800000 }
    let instr = base | ((i & 3) << 21) | (chunk << 5) | reg
    push_u32(stub, instr)
  }
}

fn bm_build_stub_aarch64(
  boot_addr : UInt64,
  stack_top : UInt64,
  bss_start : UInt64,
  bss_end : UInt64,
  entry_addr : UInt64,
) -> Array[Byte] {
  let stub : Array[Byte] = []
  push_u32(stub, 0xD5034FDF) // msr daifset, #0xf
  bm_emit_mov_imm64(stub, 0, stack_top)
  push_u32(stub, 0x9100001F) // mov sp, x0
  bm_emit_mov_imm64(stub, 1, bss_start)
  bm_emit_mov_imm64(stub, 2, bss_end)
  push_u32(stub, 0xEB02003F) // cmp x1, x2
  push_u32(stub, 0x54000062) // b.hs done（跳过 strb/add/b 三条）
  push_u32(stub, 0x3900003F) // strb wzr, [x1]
  push_u32(stub, 0x91000421) // add x1, x1, #1
  push_u32(stub, 0x17FFFFFC) // b loop
  bm_emit_mov_imm64(stub, 3, entry_addr)
  push_u32(stub, 0xD63F0060) // blr x3
  push_u32(stub, 0x14000000) // b .
  let _ = boot_addr
  stub
}

fn bm_add_string(table : Array[Byte], text : String) -> Int {
  let offset = table.length()
  for ch in text.to_array() {
    table.push((ch.to_int() & 0xFF).to_byte())
  }
  table.push((0).to_byte())
  offset
}

fn bm_write_section_header(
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

fn bm_append_symbol(
  symtab : Array[Byte],
  name_off : Int,
  value : UInt64,
) -> Unit {
  let offset = symtab.length()
  bm_append_u32(symtab, name_off)
  symtab.push((0x10).to_byte())
  symtab.push((0).to_byte())
  symtab.push((0).to_byte())
  symtab.push((0).to_byte())
  bm_append_u64(symtab, value)
  bm_append_u64(symtab, 0UL)
  let _ = offset
}

fn bm_patch_code(
  code : Array[Byte],
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  text_addr : UInt64,
  ro_addr : UInt64,
  data_addr : UInt64,
  is_aarch64 : Bool,
) -> Unit {
  for fixup in compiled.fixups {
    let target_base = match fixup.target {
      @backend.FConst(index) => {
        if index < 0 || index >= data.const_offsets.length() || data.const_offsets[index] < 0 {
          abort("裸机 ELF64 写出器：常量池修正目标越界。")
        }
        ro_addr + data.const_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FGlobal(index) => {
        if index < 0 || index >= data.global_offsets.length() || data.global_offsets[index] < 0 {
          abort("裸机 ELF64 写出器：全局变量修正目标越界。")
        }
        let rel = data.global_offsets[index] - data.readonly_end
        data_addr + rel.to_int64().reinterpret_as_uint64()
      }
      @backend.FFunc(index) => {
        if index < 0 || index >= compiled.func_offsets.length() || compiled.func_offsets[index] < 0 {
          abort("裸机 ELF64 写出器：函数修正目标越界。")
        }
        text_addr + compiled.func_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FExternal(_) => abort("裸机 ELF64 写出器：不支持外部导入重定位。")
    }
    let target = target_base + fixup.addend.to_int64().reinterpret_as_uint64()
    match fixup.kind {
      @backend.FAbs64 => if is_aarch64 {
        patch_aarch64_abs64(code, fixup.offset, target)
      } else {
        if fixup.offset < 0 || fixup.offset + 8 > code.length() {
          abort("裸机 ELF64 写出器：八字节修正偏移越界。")
        }
        put_u64(code, fixup.offset, target)
      }
      @backend.FRel32 => {
        if fixup.offset < 0 || fixup.offset + 4 > code.length() {
          abort("裸机 ELF64 写出器：四字节修正偏移越界。")
        }
        let field_addr = text_addr + fixup.offset.to_int64().reinterpret_as_uint64()
        let rel = target.to_int64() - (field_addr + 4UL).to_int64()
        put_u32(code, fixup.offset, rel.to_int())
      }
    }
  }
}

fn bm_write_note(out : Array[Byte], offset : Int, base : UInt64) -> Unit {
  put_u32(out, offset, 4) // namesz
  put_u32(out, offset + 4, 4) // descsz
  put_u32(out, offset + 8, 18) // XEN_ELFNOTE_PHYS32_ENTRY
  out[offset + 12] = (0x58).to_byte() // X
  out[offset + 13] = (0x65).to_byte() // e
  out[offset + 14] = (0x6E).to_byte() // n
  out[offset + 15] = (0).to_byte()
  put_u32(out, offset + 16, base.to_int())
}

fn write_baremetal_elf64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  is_aarch64 : Bool,
) -> Array[Byte] {
  if compiled.entry_func < 0 || compiled.entry_func >= compiled.func_offsets.length() {
    abort("裸机 ELF64 写出器：入口函数编号越界。")
  }
  if compiled.func_offsets[compiled.entry_func] < 0 {
    abort("裸机 ELF64 写出器：入口函数没有代码偏移。")
  }
  if data.readonly_end < 0 || data.readonly_end > data.data.length() {
    abort("裸机 ELF64 写出器：只读数据边界越界。")
  }
  let base : UInt64 = if is_aarch64 { 0x40100000UL } else { 0x100000UL }
  let heap_start : UInt64 = if is_aarch64 { 0x42000000UL } else { 0x2000000UL }
  let heap_end : UInt64 = if is_aarch64 { 0x46000000UL } else { 0x6000000UL }
  let stack_bottom : UInt64 = if is_aarch64 { 0x47F00000UL } else { 0x7F00000UL }
  let stack_top : UInt64 = if is_aarch64 { 0x48000000UL } else { 0x8000000UL }
  let machine = if is_aarch64 { 183 } else { 62 }
  let has_note = !is_aarch64
  let phnum = if has_note { 4 } else { 3 }
  let shnum = if has_note { BM_SECTION_COUNT_X64 } else { BM_SECTION_COUNT_A64 }
  let boot_size = if is_aarch64 { BM_BOOT_SIZE_A64 } else { BM_BOOT_SIZE_X64 }
  let boot_off = BM_BOOT_OFFSET
  let text_off = align_up_int(boot_off + boot_size, 16)
  let code_len = compiled.code.length()
  let ro_off = align_up_int(text_off + code_len, 16)
  let ro_len = data.readonly_end
  let data_off = align_up_int(ro_off + ro_len, 16)
  let data_len = data.data.length() - data.readonly_end
  let bss_off = align_up_int(data_off + data_len, 16)
  let bss_size = BM_BSS_SIZE
  let boot_addr = base
  let text_addr = bm_vaddr(base, boot_off, text_off)
  let ro_addr = bm_vaddr(base, boot_off, ro_off)
  let data_addr = bm_vaddr(base, boot_off, data_off)
  let bss_addr = bm_vaddr(base, boot_off, bss_off)
  let entry_func_addr = text_addr +
    entry_offset_for_compiled(compiled).to_int64().reinterpret_as_uint64()
  let stub = if is_aarch64 {
    bm_build_stub_aarch64(
      boot_addr,
      stack_top,
      bss_addr,
      bss_addr + bss_size.to_int64().reinterpret_as_uint64(),
      entry_func_addr,
    )
  } else {
    bm_build_stub_x86_64(stack_top, bss_addr, bss_size, entry_func_addr)
  }
  if stub.length() != boot_size {
    abort("裸机 ELF64 写出器：入口桩长度与布局不一致。")
  }
  let code : Array[Byte] = []
  for b in compiled.code {
    code.push(b)
  }
  bm_patch_code(code, compiled, data, text_addr, ro_addr, data_addr, is_aarch64)

  // 构造节名字符串表。
  let shstrtab : Array[Byte] = []
  shstrtab.push((0).to_byte())
  let name_boot = bm_add_string(shstrtab, ".text.boot")
  let name_text = bm_add_string(shstrtab, ".text")
  let name_rodata = bm_add_string(shstrtab, ".rodata")
  let name_data = bm_add_string(shstrtab, ".data")
  let name_bss = bm_add_string(shstrtab, ".bss")
  let name_note = if has_note { bm_add_string(shstrtab, ".note.xen") } else { 0 }
  let name_symtab = bm_add_string(shstrtab, ".symtab")
  let name_strtab = bm_add_string(shstrtab, ".strtab")
  let name_shstrtab = bm_add_string(shstrtab, ".shstrtab")

  // 构造符号字符串表与符号表。
  let strtab : Array[Byte] = []
  strtab.push((0).to_byte())
  let symtab : Array[Byte] = []
  for _ in 0..<24 {
    symtab.push((0).to_byte())
  }
  let sym_names : Array[String] = [
    "__image_start", "__text_start", "__text_end", "__rodata_start",
    "__rodata_end", "__data_start", "__data_end", "__bss_start",
    "__bss_end", "__stack_bottom", "__stack_top", "__heap_start",
    "__heap_end",
  ]
  let sym_values : Array[UInt64] = [
    base, text_addr, text_addr + code_len.to_int64().reinterpret_as_uint64(),
    ro_addr, ro_addr + ro_len.to_int64().reinterpret_as_uint64(),
    data_addr, data_addr + data_len.to_int64().reinterpret_as_uint64(),
    bss_addr, bss_addr + bss_size.to_int64().reinterpret_as_uint64(),
    stack_bottom, stack_top, heap_start, heap_end,
  ]
  for i in 0..<sym_names.length() {
    let name_off = bm_add_string(strtab, sym_names[i])
    bm_append_symbol(symtab, name_off, sym_values[i])
  }

  let sym_off = align_up_int(bss_off, 8)
  let str_off = sym_off + symtab.length()
  let shstr_off = str_off + strtab.length()
  let shoff = align_up_int(shstr_off + shstrtab.length(), 8)
  let file_size = shoff + shnum * 64
  let out : Array[Byte] = []
  append_zeros(out, file_size)

  // ELF 头。
  out[0] = (0x7F).to_byte()
  out[1] = (0x45).to_byte()
  out[2] = (0x4C).to_byte()
  out[3] = (0x46).to_byte()
  out[4] = (2).to_byte()
  out[5] = (1).to_byte()
  out[6] = (1).to_byte()
  put_u16(out, 16, 2)
  put_u16(out, 18, machine)
  put_u32(out, 20, 1)
  put_u64(out, 24, base)
  put_u64(out, 32, ELF_HEADER_SIZE.to_int64().reinterpret_as_uint64())
  put_u64(out, 40, shoff.to_int64().reinterpret_as_uint64())
  put_u32(out, 48, 0)
  put_u16(out, 52, ELF_HEADER_SIZE)
  put_u16(out, 54, PROGRAM_HEADER_SIZE)
  put_u16(out, 56, phnum)
  put_u16(out, 58, 64)
  put_u16(out, 60, shnum)
  put_u16(out, 62, shnum - 1)

  // 程序头：RX 段（入口桩与代码）、R 段（只读数据）、RW 段（数据与 BSS），x86_64 附加 PT_NOTE。
  let rx_size = (text_off - boot_off) + code_len
  write_program_header(out, 0, 1, 5, boot_off, base, rx_size, rx_size, PAGE_SIZE)
  write_program_header(out, 1, 1, 4, ro_off, ro_addr, ro_len, ro_len, PAGE_SIZE)
  write_program_header(
    out,
    2,
    1,
    6,
    data_off,
    data_addr,
    data_len,
    data_len + bss_size,
    PAGE_SIZE,
  )
  if has_note {
    write_program_header(
      out,
      3,
      4,
      4,
      BM_NOTE_OFFSET,
      bm_vaddr(base, boot_off, BM_NOTE_OFFSET),
      20,
      20,
      4,
    )
  }

  // 文件内容：note、入口桩、代码、只读数据、可写数据、符号表与字符串表。
  if has_note {
    bm_write_note(out, BM_NOTE_OFFSET, base)
  }
  append_bytes_at(out, boot_off, stub)
  append_bytes_at(out, text_off, code)
  append_bytes_at(out, ro_off, data.data[0:ro_len].to_owned())
  append_bytes_at(out, data_off, data.data[ro_len:data.data.length()].to_owned())
  append_bytes_at(out, sym_off, symtab)
  append_bytes_at(out, str_off, strtab)
  append_bytes_at(out, shstr_off, shstrtab)

  // 节头表。
  let sh_base = shoff
  let mut section = 1
  let note_index = if has_note { 6 } else { -1 }
  let sym_index = if has_note { 7 } else { 6 }
  let str_index = if has_note { 8 } else { 7 }
  let shstr_index = if has_note { 9 } else { 8 }
  bm_write_section_header(
    out, sh_base + section * 64, name_boot, 1, 6UL, boot_addr, boot_off, boot_size,
    0, 0, 16, 0,
  )
  section = section + 1
  bm_write_section_header(
    out, sh_base + section * 64, name_text, 1, 6UL, text_addr, text_off, code_len,
    0, 0, 16, 0,
  )
  section = section + 1
  bm_write_section_header(
    out, sh_base + section * 64, name_rodata, 1, 2UL, ro_addr, ro_off, ro_len,
    0, 0, 16, 0,
  )
  section = section + 1
  bm_write_section_header(
    out, sh_base + section * 64, name_data, 1, 3UL, data_addr, data_off, data_len,
    0, 0, 16, 0,
  )
  section = section + 1
  bm_write_section_header(
    out, sh_base + section * 64, name_bss, 8, 3UL, bss_addr, bss_off, bss_size,
    0, 0, 16, 0,
  )
  section = section + 1
  if has_note {
    bm_write_section_header(
      out, sh_base + section * 64, name_note, 7, 2UL,
      bm_vaddr(base, boot_off, BM_NOTE_OFFSET), BM_NOTE_OFFSET, 20,
      0, 0, 4, 0,
    )
    section = section + 1
  }
  let _ = note_index
  bm_write_section_header(
    out, sh_base + section * 64, name_symtab, 2, 0UL, 0UL, sym_off, symtab.length(),
    str_index, 1, 8, 24,
  )
  section = section + 1
  bm_write_section_header(
    out, sh_base + section * 64, name_strtab, 3, 0UL, 0UL, str_off, strtab.length(),
    0, 0, 1, 0,
  )
  section = section + 1
  bm_write_section_header(
    out, sh_base + section * 64, name_shstrtab, 3, 0UL, 0UL, shstr_off,
    shstrtab.length(), 0, 0, 1, 0,
  )
  let _ = sym_index
  let _ = shstr_index
  let _ = sym_values
  out
}

fn append_bytes_at(out : Array[Byte], offset : Int, bytes : Array[Byte]) -> Unit {
  if offset < 0 || offset + bytes.length() > out.length() {
    abort("裸机 ELF64 写出器：写入区间越界。")
  }
  for i in 0..<bytes.length() {
    out[offset + i] = bytes[i]
  }
}

/// 写出 x86_64 裸机参考平台 ELF64 静态映像。
pub fn write_baremetal_elf64_x86_64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_baremetal_elf64(compiled, data, false)
}

/// 写出 AArch64 裸机参考平台 ELF64 静态映像。
pub fn write_baremetal_elf64_aarch64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_baremetal_elf64(compiled, data, true)
}
