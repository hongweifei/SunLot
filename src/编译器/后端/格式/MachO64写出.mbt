fn mo_write_segment(
  out : Array[Byte],
  offset : Int,
  name : String,
  vmaddr : UInt64,
  vmsize : UInt64,
  fileoff : UInt64,
  filesize : UInt64,
  maxprot : Int,
  initprot : Int,
  nsects : Int,
) -> Unit {
  mo_put_u32_le(out, offset, 0x19) // LC_SEGMENT_64
  mo_put_u32_le(out, offset + 4, MO_SEGMENT_CMD_SIZE + nsects * MO_SECTION_SIZE)
  mo_put_string(out, offset + 8, name)
  mo_put_u64_le(out, offset + 24, vmaddr)
  mo_put_u64_le(out, offset + 32, vmsize)
  mo_put_u64_le(out, offset + 40, fileoff)
  mo_put_u64_le(out, offset + 48, filesize)
  mo_put_u32_le(out, offset + 56, maxprot)
  mo_put_u32_le(out, offset + 60, initprot)
  mo_put_u32_le(out, offset + 64, nsects)
  mo_put_u32_le(out, offset + 68, 0)
}

fn mo_write_section(
  out : Array[Byte],
  offset : Int,
  sectname : String,
  segname : String,
  addr : UInt64,
  size : UInt64,
  fileoff : Int,
  align : Int,
  flags : Int,
) -> Unit {
  mo_put_string(out, offset, sectname)
  mo_put_string(out, offset + 16, segname)
  mo_put_u64_le(out, offset + 32, addr)
  mo_put_u64_le(out, offset + 40, size)
  mo_put_u32_le(out, offset + 48, fileoff)
  mo_put_u32_le(out, offset + 52, align)
  mo_put_u32_le(out, offset + 56, 0)
  mo_put_u32_le(out, offset + 60, 0)
  mo_put_u32_le(out, offset + 64, flags)
  mo_put_u32_le(out, offset + 68, 0)
  mo_put_u32_le(out, offset + 72, 0)
  mo_put_u32_le(out, offset + 76, 0)
}

fn write_macho64_arch(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  arch : String,
) -> Array[Byte] {
  if arch != "x86_64" && arch != "aarch64" {
    abort("Mach-O 写出器：不支持的架构“" + arch + "”。")
  }
  if compiled.entry_func < 0 || compiled.entry_func >= compiled.func_offsets.length() {
    abort("Mach-O 写出器：入口函数编号越界。")
  }
  if compiled.func_offsets[compiled.entry_func] < 0 {
    abort("Mach-O 写出器：入口函数没有代码偏移。")
  }
  let is_aarch64 = arch == "aarch64"
  let dylib_path = "/usr/lib/libSystem.B.dylib"
  let dylinker_path = "/usr/lib/dyld"
  let dylib_cmd_size = mo_align_up(24 + dylib_path.length() + 1, 8)
  let dylinker_cmd_size = mo_align_up(12 + dylinker_path.length() + 1, 8)
  // 计算装载命令总大小。
  let text_cmd_size = MO_SEGMENT_CMD_SIZE + MO_SECTION_SIZE
  let data_cmd_size = MO_SEGMENT_CMD_SIZE + MO_SECTION_SIZE
  let linkedit_cmd_size = MO_SEGMENT_CMD_SIZE
  let mut sizeofcmds = MO_SEGMENT_CMD_SIZE + text_cmd_size + data_cmd_size + linkedit_cmd_size +
    48 + dylib_cmd_size + dylinker_cmd_size + 24 + 24
  if is_aarch64 {
    sizeofcmds = sizeofcmds + 16
  }
  let text_offset = mo_align_up(MO_HEADER_SIZE + sizeofcmds, 16)
  let stub_size = if is_aarch64 { MO_STUB_SIZE_AARCH64 } else { MO_STUB_SIZE_X86_64 }
  let text_file_size = text_offset + stub_size + compiled.code.length()
  let data_off = mo_align_up(text_file_size, MO_PAGE_SIZE)
  let iat_offset = mo_align_up(data.data.length(), 8)
  let data_content_size = iat_offset + compiled.imports.length() * 8
  let data_vmsize = mo_align_up(data_content_size, MO_PAGE_SIZE)
  let linkedit_off = data_off + data_vmsize
  let bind_stream = mo_build_bind_stream(compiled.imports, iat_offset)
  let sig_offset = mo_align_up(linkedit_off + bind_stream.length(), 16)
  let mut sig_size = 0
  if is_aarch64 {
    // CodeDirectory 大小取决于 codeLimit（签名数据偏移）；先计算大小。
    let ident_len = "sunlot".length() + 1
    let hash_offset = mo_align_up(48 + ident_len, 4)
    let code_slots = (sig_offset + 4095) / 4096
    sig_size = 20 + hash_offset + code_slots * 32
  }
  let linkedit_filesize = (sig_offset - linkedit_off) + sig_size
  let linkedit_vmsize = mo_align_up(linkedit_filesize, MO_PAGE_SIZE)
  let text_vmsize = mo_align_up(text_file_size, MO_PAGE_SIZE)
  let total_size = linkedit_off + linkedit_filesize
  let text_vaddr = MO_BASE_ADDR
  let data_vaddr = MO_BASE_ADDR + text_vmsize.to_int64().reinterpret_as_uint64()
  let linkedit_vaddr = MO_BASE_ADDR + linkedit_off.to_int64().reinterpret_as_uint64()
  let stub_vaddr = text_vaddr + text_offset.to_int64().reinterpret_as_uint64()
  let code_vaddr = stub_vaddr + stub_size.to_int64().reinterpret_as_uint64()
  let out : Array[Byte] = Array::make(total_size, (0).to_byte())
  // Mach-O 头。
  mo_put_u32_le(out, 0, 0xFEEDFACF) // MH_MAGIC_64
  mo_put_u32_le(out, 4, if is_aarch64 { 0x0100000C } else { 0x01000007 })
  mo_put_u32_le(out, 8, if is_aarch64 { 0 } else { 3 })
  mo_put_u32_le(out, 12, 2) // MH_EXECUTE
  mo_put_u32_le(out, 16, if is_aarch64 { 10 } else { 9 })
  mo_put_u32_le(out, 20, sizeofcmds)
  mo_put_u32_le(out, 24, 0x85) // MH_NOUNDEFS | MH_DYLDLINK | MH_TWOLEVEL
  mo_put_u32_le(out, 28, 0)
  // 装载命令。
  let mut cmd = MO_HEADER_SIZE
  // __PAGEZERO
  mo_write_segment(out, cmd, "__PAGEZERO", 0UL, MO_BASE_ADDR, 0UL, 0UL, 0, 0, 0)
  cmd = cmd + MO_SEGMENT_CMD_SIZE
  // __TEXT + __text
  mo_write_segment(
    out,
    cmd,
    "__TEXT",
    text_vaddr,
    text_vmsize.to_int64().reinterpret_as_uint64(),
    0UL,
    text_file_size.to_int64().reinterpret_as_uint64(),
    5,
    5,
    1,
  )
  mo_write_section(
    out,
    cmd + MO_SEGMENT_CMD_SIZE,
    "__text",
    "__TEXT",
    stub_vaddr,
    (stub_size + compiled.code.length()).to_int64().reinterpret_as_uint64(),
    text_offset,
    2,
    0x80000400,
  )
  cmd = cmd + text_cmd_size
  // __DATA + __data
  mo_write_segment(
    out,
    cmd,
    "__DATA",
    data_vaddr,
    data_vmsize.to_int64().reinterpret_as_uint64(),
    data_off.to_int64().reinterpret_as_uint64(),
    data_content_size.to_int64().reinterpret_as_uint64(),
    3,
    3,
    1,
  )
  mo_write_section(
    out,
    cmd + MO_SEGMENT_CMD_SIZE,
    "__data",
    "__DATA",
    data_vaddr,
    data_content_size.to_int64().reinterpret_as_uint64(),
    data_off,
    3,
    0,
  )
  cmd = cmd + data_cmd_size
  // __LINKEDIT
  mo_write_segment(
    out,
    cmd,
    "__LINKEDIT",
    linkedit_vaddr,
    linkedit_vmsize.to_int64().reinterpret_as_uint64(),
    linkedit_off.to_int64().reinterpret_as_uint64(),
    linkedit_filesize.to_int64().reinterpret_as_uint64(),
    1,
    1,
    0,
  )
  cmd = cmd + linkedit_cmd_size
  // LC_DYLD_INFO_ONLY
  mo_put_u32_le(out, cmd, MO_LC_DYLD_INFO_ONLY)
  mo_put_u32_le(out, cmd + 4, 48)
  mo_put_u32_le(out, cmd + 8, 0) // rebase_off
  mo_put_u32_le(out, cmd + 12, 0) // rebase_size
  mo_put_u32_le(out, cmd + 16, linkedit_off) // bind_off
  mo_put_u32_le(out, cmd + 20, bind_stream.length()) // bind_size
  mo_put_u32_le(out, cmd + 24, 0) // weak_bind_off
  mo_put_u32_le(out, cmd + 28, 0) // weak_bind_size
  mo_put_u32_le(out, cmd + 32, 0) // lazy_bind_off
  mo_put_u32_le(out, cmd + 36, 0) // lazy_bind_size
  mo_put_u32_le(out, cmd + 40, 0) // export_off
  mo_put_u32_le(out, cmd + 44, 0) // export_size
  cmd = cmd + 48
  // LC_LOAD_DYLIB
  mo_put_u32_le(out, cmd, MO_LC_LOAD_DYLIB)
  mo_put_u32_le(out, cmd + 4, dylib_cmd_size)
  mo_put_u32_le(out, cmd + 8, 24) // name offset
  mo_put_u32_le(out, cmd + 12, 2) // timestamp
  mo_put_u32_le(out, cmd + 16, 0x10000) // current_version
  mo_put_u32_le(out, cmd + 20, 0x10000) // compatibility_version
  mo_put_string(out, cmd + 24, dylib_path)
  cmd = cmd + dylib_cmd_size
  // LC_LOAD_DYLINKER
  mo_put_u32_le(out, cmd, MO_LC_LOAD_DYLINKER)
  mo_put_u32_le(out, cmd + 4, dylinker_cmd_size)
  mo_put_u32_le(out, cmd + 8, 12)
  mo_put_string(out, cmd + 12, dylinker_path)
  cmd = cmd + dylinker_cmd_size
  // LC_MAIN
  mo_put_u32_le(out, cmd, MO_LC_MAIN)
  mo_put_u32_le(out, cmd + 4, 24)
  mo_put_u32_le(out, cmd + 8, text_offset)
  mo_put_u32_le(out, cmd + 12, 0)
  cmd = cmd + 24
  // LC_BUILD_VERSION
  mo_put_u32_le(out, cmd, MO_LC_BUILD_VERSION)
  mo_put_u32_le(out, cmd + 4, 24)
  mo_put_u32_le(out, cmd + 8, 1) // macOS
  mo_put_u32_le(out, cmd + 12, 0x000B0000) // minos 11.0
  mo_put_u32_le(out, cmd + 16, 0x000B0000) // sdk 11.0
  mo_put_u32_le(out, cmd + 20, 0)
  cmd = cmd + 24
  if is_aarch64 {
    mo_put_u32_le(out, cmd, MO_LC_CODE_SIGNATURE)
    mo_put_u32_le(out, cmd + 4, 16)
    mo_put_u32_le(out, cmd + 8, sig_offset)
    mo_put_u32_le(out, cmd + 12, sig_size)
    cmd = cmd + 16
  }
  // 复制数据区并写入 IAT 槽（零初始化，由 dyld 绑定流填充）。
  for i in 0..<data.data.length() {
    out[data_off + i] = data.data[i]
  }
  // 复制代码并回填重定位。
  let code = Array::make(compiled.code.length(), (0).to_byte())
  for i in 0..<compiled.code.length() {
    code[i] = compiled.code[i]
  }
  for fixup in compiled.fixups {
    let target_base = match fixup.target {
      @backend.FConst(index) => {
        if index < 0 || index >= data.const_offsets.length() || data.const_offsets[index] < 0 {
          abort("Mach-O 写出器：常量池修正目标越界。")
        }
        data_vaddr + data.const_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FGlobal(index) => {
        if index < 0 || index >= data.global_offsets.length() || data.global_offsets[index] < 0 {
          abort("Mach-O 写出器：全局变量修正目标越界。")
        }
        data_vaddr + data.global_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FFunc(index) => {
        if index < 0 || index >= compiled.func_offsets.length() || compiled.func_offsets[index] < 0 {
          abort("Mach-O 写出器：函数修正目标越界。")
        }
        code_vaddr + compiled.func_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FExternal(index) => {
        if index < 0 || index >= compiled.external_symbols.length() {
          abort("Mach-O 写出器：外部声明编号越界。")
        }
        let symbol = compiled.external_symbols[index]
        let mut slot = -1
        for i in 0..<compiled.imports.length() {
          if compiled.imports[i] == symbol {
            slot = i
          }
        }
        if slot < 0 {
          abort("Mach-O 写出器：外部符号“" + symbol + "”未在导入表中。")
        }
        data_vaddr + (iat_offset + slot * 8).to_int64().reinterpret_as_uint64()
      }
    }
    let target = target_base + fixup.addend.to_int64().reinterpret_as_uint64()
    match fixup.kind {
      @backend.FAbs64 => {
        if is_aarch64 {
          mo_patch_aarch64_abs64(code, fixup.offset, target)
        } else {
          if fixup.offset < 0 || fixup.offset + 8 > code.length() {
            abort("Mach-O 写出器：八字节修正偏移越界。")
          }
          mo_put_u64_le(code, fixup.offset, target)
        }
      }
      @backend.FRel32 => {
        if fixup.offset < 0 || fixup.offset + 4 > code.length() {
          abort("Mach-O 写出器：四字节修正偏移越界。")
        }
        let field_vaddr = code_vaddr + fixup.offset.to_int64().reinterpret_as_uint64()
        let rel = target.to_int64() - (field_vaddr + 4UL).to_int64()
        mo_put_u32_le(code, fixup.offset, rel.to_int())
      }
    }
  }
  // 入口桩：读取初始栈 argc/argv 并调用运行库入口。
  let entry_addr = code_vaddr +
    entry_offset_for_compiled(compiled).to_int64().reinterpret_as_uint64()
  let stub : Array[Byte] = Array::make(stub_size, (0).to_byte())
  if is_aarch64 {
    mo_put_u32_le(stub, 0, 0xF94003E0) // ldr x0, [sp]
    mo_put_u32_le(stub, 4, 0x910023E1) // add x1, sp, #8
    let delta = entry_addr.to_int64() - (stub_vaddr + 8UL).to_int64()
    let imm26 = (delta >> 2).to_int() & 0x03FFFFFF
    mo_put_u32_le(stub, 8, 0x94000000 | imm26)
    let syscall_num = 0x02000001UL
    mo_put_u32_le(stub, 12, 0xD2800000 | ((syscall_num & 0xFFFFUL).to_int() << 5) | 16)
    mo_put_u32_le(stub, 16, 0xF2A00000 | (((syscall_num >> 16) & 0xFFFFUL).to_int() << 5) | 16)
    mo_put_u32_le(stub, 20, 0xF2C00000 | (((syscall_num >> 32) & 0xFFFFUL).to_int() << 5) | 16)
    mo_put_u32_le(stub, 24, 0xF2E00000 | (((syscall_num >> 48) & 0xFFFFUL).to_int() << 5) | 16)
    mo_put_u32_le(stub, 28, 0xD4000001) // svc #0x80
    mo_put_u32_le(stub, 32, 0x14000000) // b .
  } else {
    append_bytes(stub, [])
    let bytes : Array[Byte] = [
      (0x48).to_byte(), (0x8B).to_byte(), (0x3C).to_byte(), (0x24).to_byte(),
      (0x48).to_byte(), (0x8D).to_byte(), (0x74).to_byte(), (0x24).to_byte(), (0x08).to_byte(),
      (0x48).to_byte(), (0x83).to_byte(), (0xE4).to_byte(), (0xF0).to_byte(),
      (0xE8).to_byte(), (0).to_byte(), (0).to_byte(), (0).to_byte(), (0).to_byte(),
      (0x89).to_byte(), (0xC7).to_byte(),
      (0xB8).to_byte(), (0x01).to_byte(), (0x00).to_byte(), (0x00).to_byte(), (0x02).to_byte(),
      (0x0F).to_byte(), (0x05).to_byte(), (0x0F).to_byte(), (0x0B).to_byte(),
    ]
    for i in 0..<stub_size {
      stub[i] = bytes[i]
    }
    let rel = entry_addr.to_int64() - (stub_vaddr + 18UL).to_int64()
    mo_put_u32_le(stub, 14, rel.to_int())
  }
  for i in 0..<stub_size {
    out[text_offset + i] = stub[i]
  }
  for i in 0..<code.length() {
    out[text_offset + stub_size + i] = code[i]
  }
  // 写入绑定流。
  for i in 0..<bind_stream.length() {
    out[linkedit_off + i] = bind_stream[i]
  }
  // 写入 AArch64 ad-hoc 代码签名。
  if is_aarch64 {
    let prefix = Array::make(sig_offset, (0).to_byte())
    for i in 0..<sig_offset {
      prefix[i] = out[i]
    }
    let signature = mo_build_code_signature(prefix, sig_offset)
    if signature.length() != sig_size {
      abort("Mach-O 写出器：代码签名长度与装载命令不一致。")
    }
    for i in 0..<signature.length() {
      out[sig_offset + i] = signature[i]
    }
  }
  out
}

/// 写出 x86_64 Mach-O 64 可执行文件。
pub fn write_macho64_x86_64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_macho64_arch(compiled, data, "x86_64")
}

/// 写出 AArch64 Mach-O 64 可执行文件（含 ad-hoc 代码签名）。
pub fn write_macho64_aarch64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_macho64_arch(compiled, data, "aarch64")
}
