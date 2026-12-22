/// PE32+ 可执行文件写出器（Windows x86_64 与 ARM64）。
///
/// 生成两节静态映像：`.text` 为入口桩与代码，`.data` 为常量、全局、导入地址表、
/// 导入目录、导入名称与基址重定位表，仅导入 kernel32.dll 与
/// ws2_32.dll（端口原语）。

const PE_IMAGE_BASE : UInt64 = 0x140000000UL
const PE_FILE_ALIGN : Int = 0x200
const PE_SECTION_ALIGN : Int = 0x1000
const PE_HEADERS_SIZE : Int = 0x200
const PE_TEXT_RVA : Int = 0x1000
const PE_ENTRY_STUB_SIZE_X86_64 : Int = 33
const PE_ENTRY_STUB_SIZE_AARCH64 : Int = 28

fn pe_put_string(out : Array[Byte], offset : Int, text : String) -> Unit {
  for i in 0..<text.length() {
    out[offset + i] = text.at(i).to_int().to_byte()
  }
}

fn pe_write_import_name(out : Array[Byte], offset : Int, name : String) -> Unit {
  out[offset] = (0).to_byte()
  out[offset + 1] = (0).to_byte()
  for i in 0..<name.length() {
    out[offset + 2 + i] = name.at(i).to_int().to_byte()
  }
  out[offset + 2 + name.length()] = (0).to_byte()
}

fn pe_find_import(imports : Array[String], symbol : String) -> Int {
  for i in 0..<imports.length() {
    if imports[i] == symbol {
      return i
    }
  }
  -1
}

fn pe_align_up(value : Int, align : Int) -> Int {
  let rem = value % align
  if rem == 0 {
    value
  } else {
    value + (align - rem)
  }
}

fn pe_dll_for_symbol(symbol : String) -> String {
  match symbol {
    "WSAStartup" | "WSACleanup" | "socket" | "bind" | "connect" | "send" | "recv" | "sendto"
    | "recvfrom" | "closesocket" | "shutdown" | "setsockopt" | "getsockopt" => "ws2_32.dll"
    "CommandLineToArgvW" | "ShellExecuteW" => "shell32.dll"
    _ => "kernel32.dll"
  }
}

fn pe_get_u32(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn pe_patch_aarch64_abs64(code : Array[Byte], offset : Int, target : UInt64) -> Unit {
  if offset < 0 || offset + 16 > code.length() {
    abort("PE32+ 写出器：AArch64 绝对地址修正偏移越界。")
  }
  for i in 0..<4 {
    let pos = offset + i * 4
    let instr = pe_get_u32(code, pos)
    let chunk = ((target >> (16 * i)) & 0xFFFFUL).to_int()
    let patched = (instr & (0xFFFF << 5).lnot()) | (chunk << 5)
    put_u32(code, pos, patched)
  }
}

fn pe_write_aarch64_mov64(out : Array[Byte], offset : Int, value : UInt64) -> Unit {
  put_u32(out, offset, 0xD2800000 | ((value & 0xFFFFUL).to_int() << 5))
  put_u32(out, offset + 4, 0xF2A00000 | (((value >> 16) & 0xFFFFUL).to_int() << 5))
  put_u32(out, offset + 8, 0xF2C00000 | (((value >> 32) & 0xFFFFUL).to_int() << 5))
  put_u32(out, offset + 12, 0xF2E00000 | (((value >> 48) & 0xFFFFUL).to_int() << 5))
}

fn write_pe32plus_arch(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  is_aarch64 : Bool,
) -> Array[Byte] {
  if compiled.entry_func < 0 || compiled.entry_func >= compiled.func_offsets.length() {
    abort("PE32+ 写出器：入口函数编号越界。")
  }
  if compiled.func_offsets[compiled.entry_func] < 0 {
    abort("PE32+ 写出器：入口函数没有代码偏移。")
  }
  if compiled.imports.length() == 0 {
    abort("PE32+ 写出器：缺少导入表所需的外部符号。")
  }
  let exit_index = pe_find_import(compiled.imports, "ExitProcess")
  if exit_index < 0 {
    abort("PE32+ 写出器：导入表缺少 ExitProcess。")
  }
  let stub_size = if is_aarch64 {
    PE_ENTRY_STUB_SIZE_AARCH64
  } else {
    PE_ENTRY_STUB_SIZE_X86_64
  }
  let text_vsize = stub_size + compiled.code.length()
  let text_raw_size = pe_align_up(text_vsize, PE_FILE_ALIGN)
  let text_raw_off = PE_HEADERS_SIZE
  let data_rva = pe_align_up(PE_TEXT_RVA + text_vsize, PE_SECTION_ALIGN)
  let data_raw_off = text_raw_off + text_raw_size

  // 按 DLL 分组导入符号。
  let dll_names : Array[String] = []
  let dll_groups : Array[Array[Int]] = []
  for i in 0..<compiled.imports.length() {
    let dll = pe_dll_for_symbol(compiled.imports[i])
    let mut group = -1
    for g in 0..<dll_names.length() {
      if dll_names[g] == dll {
        group = g
      }
    }
    if group < 0 {
      dll_names.push(dll)
      dll_groups.push([])
      group = dll_names.length() - 1
    }
    dll_groups[group].push(i)
  }

  // 构造数据区：常量/全局、IAT、ILT、导入描述符、DLL 名、导入名与重定位表。
  let section : Array[Byte] = []
  append_bytes(section, data.data)
  let cursor = pe_align_up(section.length(), 8)
  append_zeros(section, cursor - section.length())
  let iat_offset = cursor
  let iat_slot_offsets : Array[Int] = Array::make(compiled.imports.length(), 0)
  let iat_group_offsets : Array[Int] = Array::make(dll_groups.length(), 0)
  for g in 0..<dll_groups.length() {
    iat_group_offsets[g] = section.length()
    for index in dll_groups[g] {
      iat_slot_offsets[index] = section.length()
      append_zeros(section, 8)
    }
    append_zeros(section, 8) // 每个 DLL 的 IAT 终止项
  }
  let iat_size = section.length() - iat_offset
  let ilt_offset = pe_align_up(section.length(), 8)
  append_zeros(section, ilt_offset - section.length())
  let ilt_entry_offsets : Array[Int] = Array::make(compiled.imports.length(), 0)
  let ilt_group_offsets : Array[Int] = Array::make(dll_groups.length(), 0)
  for g in 0..<dll_groups.length() {
    ilt_group_offsets[g] = section.length()
    for index in dll_groups[g] {
      ilt_entry_offsets[index] = section.length()
      append_zeros(section, 8)
    }
    append_zeros(section, 8)
  }
  let desc_offset = pe_align_up(section.length(), 8)
  append_zeros(section, desc_offset - section.length())
  for _ in 0..<(dll_groups.length() + 1) {
    append_zeros(section, 20)
  }
  let dll_name_offsets : Array[Int] = Array::make(dll_groups.length(), 0)
  for g in 0..<dll_names.length() {
    dll_name_offsets[g] = section.length()
    let name = dll_names[g]
    for i in 0..<name.length() {
      section.push(name.at(i).to_int().to_byte())
    }
    section.push((0).to_byte())
  }
  let name_offsets : Array[Int] = Array::make(compiled.imports.length(), 0)
  for index in 0..<compiled.imports.length() {
    if section.length() % 2 != 0 {
      section.push((0).to_byte())
    }
    let off = section.length()
    name_offsets[index] = off
    let symbol = compiled.imports[index]
    let aligned = pe_align_up(off + 2 + symbol.length() + 1, 2)
    append_zeros(section, aligned - off)
    pe_write_import_name(section, off, symbol)
  }
  let reloc_start = section.length()
  let mut reloc_rva = 0
  if !is_aarch64 {
    let reloc_offset = pe_align_up(section.length(), 4)
    append_zeros(section, reloc_offset - section.length())
    reloc_rva = data_rva + section.length()
    let reloc_entries : Array[Int] = []
    for fixup in compiled.fixups {
      match fixup.kind {
        @backend.FAbs64 => reloc_entries.push(PE_TEXT_RVA + stub_size + fixup.offset)
        @backend.FRel32 => ()
      }
    }
    if reloc_entries.length() > 0 {
      let mut idx = 0
      while idx < reloc_entries.length() {
        let page = reloc_entries[idx] / 4096 * 4096
        let entries : Array[Int] = []
        while idx < reloc_entries.length() && (reloc_entries[idx] / 4096 * 4096) == page {
          entries.push(reloc_entries[idx] & 0xFFF)
          idx = idx + 1
        }
        let block_size = pe_align_up(8 + entries.length() * 2, 4)
        let block_start = section.length()
        append_zeros(section, block_size)
        put_u32(section, block_start, page)
        put_u32(section, block_start + 4, block_size)
        for i in 0..<entries.length() {
          let word = (10 << 12) | entries[i]
          put_u16(section, block_start + 8 + i * 2, word)
        }
      }
      append_zeros(section, 8)
    }
  }
  let reloc_size = section.length() - reloc_start
  let data_vsize = section.length()
  let data_raw_size = pe_align_up(data_vsize, PE_FILE_ALIGN)

  // 回填导入描述符、ILT 与 IAT 初始内容。
  let import_size = 20 * (dll_groups.length() + 1)
  let iat_rva = data_rva + iat_offset
  for g in 0..<dll_groups.length() {
    let desc = desc_offset + g * 20
    put_u32(section, desc, data_rva + ilt_group_offsets[g])
    put_u32(section, desc + 8, 0)
    put_u32(section, desc + 12, data_rva + dll_name_offsets[g])
    put_u32(section, desc + 16, data_rva + iat_group_offsets[g])
    for index in dll_groups[g] {
      let name_rva = data_rva + name_offsets[index]
      put_u64(section, ilt_entry_offsets[index], name_rva.to_int64().reinterpret_as_uint64())
      put_u64(section, iat_slot_offsets[index], name_rva.to_int64().reinterpret_as_uint64())
    }
  }

  // 构造入口桩。
  let stub : Array[Byte] = Array::make(stub_size, (0).to_byte())
  let main_rva = PE_TEXT_RVA + stub_size + entry_offset_for_compiled(compiled)
  let exit_slot_va = PE_IMAGE_BASE + (data_rva + iat_slot_offsets[exit_index]).to_int64().reinterpret_as_uint64()
  if is_aarch64 {
    // bl 入口函数
    let bl_delta = stub_size + entry_offset_for_compiled(compiled)
    let bl_imm = (bl_delta >> 2) & 0x03FFFFFF
    put_u32(stub, 0, 0x94000000 | bl_imm)
    // movz/movk x16, ExitProcess IAT 槽地址；ldr x16,[x16]；blr x16
    pe_write_aarch64_mov64(stub, 4, exit_slot_va)
    put_u32(stub, 20, 0xF9400210) // ldr x16, [x16]
    put_u32(stub, 24, 0xD63F0200) // blr x16
  } else {
    append_bytes(stub, [])
    let x86_stub : Array[Byte] = []
    append_bytes(x86_stub, [(0x48).to_byte(), (0x83).to_byte(), (0xE4).to_byte(), (0xF0).to_byte()])
    let call_offset = x86_stub.length()
    x86_stub.push((0xE8).to_byte())
    for _ in 0..<4 {
      x86_stub.push((0).to_byte())
    }
    append_bytes(x86_stub, [(0x89).to_byte(), (0xC1).to_byte()])
    append_bytes(x86_stub, [(0x48).to_byte(), (0x83).to_byte(), (0xEC).to_byte(), (0x20).to_byte()])
    append_bytes(x86_stub, [(0x49).to_byte(), (0xBB).to_byte()])
    let iat_mov_offset = x86_stub.length()
    for _ in 0..<8 {
      x86_stub.push((0).to_byte())
    }
    append_bytes(x86_stub, [(0x4D).to_byte(), (0x8B).to_byte(), (0x1B).to_byte()])
    append_bytes(x86_stub, [(0x41).to_byte(), (0xFF).to_byte(), (0xD3).to_byte()])
    append_bytes(x86_stub, [(0x0F).to_byte(), (0x0B).to_byte()])
    if x86_stub.length() != stub_size {
      abort("PE32+ 写出器：x86_64 入口桩长度与预期不一致。")
    }
    let call_next_rva = PE_TEXT_RVA + call_offset + 5
    put_u32(x86_stub, call_offset + 1, main_rva - call_next_rva)
    put_u64(x86_stub, iat_mov_offset, exit_slot_va)
    for i in 0..<stub_size {
      stub[i] = x86_stub[i]
    }
  }

  // 复制代码并回填重定位。
  let code : Array[Byte] = []
  for b in compiled.code {
    code.push(b)
  }
  for fixup in compiled.fixups {
    let target_base = match fixup.target {
      @backend.FConst(index) => {
        if index < 0 || index >= data.const_offsets.length() || data.const_offsets[index] < 0 {
          abort("PE32+ 写出器：常量池修正目标越界。")
        }
        PE_IMAGE_BASE + (data_rva + data.const_offsets[index]).to_int64().reinterpret_as_uint64()
      }
      @backend.FGlobal(index) => {
        if index < 0 || index >= data.global_offsets.length() || data.global_offsets[index] < 0 {
          abort("PE32+ 写出器：全局变量修正目标越界。")
        }
        PE_IMAGE_BASE + (data_rva + data.global_offsets[index]).to_int64().reinterpret_as_uint64()
      }
      @backend.FFunc(index) => {
        if index < 0 || index >= compiled.func_offsets.length() || compiled.func_offsets[index] < 0 {
          abort("PE32+ 写出器：函数修正目标越界。")
        }
        PE_IMAGE_BASE + (PE_TEXT_RVA + stub_size + compiled.func_offsets[index]).to_int64().reinterpret_as_uint64()
      }
      @backend.FExternal(index) => {
        if index < 0 || index >= compiled.external_symbols.length() {
          abort("PE32+ 写出器：外部声明编号越界。")
        }
        let symbol = compiled.external_symbols[index]
        let slot = pe_find_import(compiled.imports, symbol)
        if slot < 0 {
          abort("PE32+ 写出器：外部符号“" + symbol + "”未在导入表中。")
        }
        PE_IMAGE_BASE + (data_rva + iat_slot_offsets[slot]).to_int64().reinterpret_as_uint64()
      }
    }
    let target = target_base + fixup.addend.to_int64().reinterpret_as_uint64()
    match fixup.kind {
      @backend.FAbs64 => {
        if is_aarch64 {
          pe_patch_aarch64_abs64(code, fixup.offset, target)
        } else {
          if fixup.offset < 0 || fixup.offset + 8 > code.length() {
            abort("PE32+ 写出器：八字节修正偏移越界。")
          }
          put_u64(code, fixup.offset, target)
        }
      }
      @backend.FRel32 => {
        if fixup.offset < 0 || fixup.offset + 4 > code.length() {
          abort("PE32+ 写出器：四字节修正偏移越界。")
        }
        let field_rva = PE_TEXT_RVA + stub_size + fixup.offset
        let field_va = PE_IMAGE_BASE + field_rva.to_int64().reinterpret_as_uint64()
        let rel = target.to_int64() - (field_va + 4UL).to_int64()
        put_u32(code, fixup.offset, rel.to_int())
      }
    }
  }

  // 组装输出。
  let size_of_image = pe_align_up(data_rva + data_vsize, PE_SECTION_ALIGN)
  let out : Array[Byte] = []
  append_zeros(out, PE_HEADERS_SIZE + text_raw_size + data_raw_size)
  out[0] = (0x4D).to_byte()
  out[1] = (0x5A).to_byte()
  put_u32(out, 0x3C, 0x40)
  out[0x40] = (0x50).to_byte()
  out[0x41] = (0x45).to_byte()
  put_u16(out, 0x44, if is_aarch64 { 0xAA64 } else { 0x8664 })
  put_u16(out, 0x46, 2)
  put_u32(out, 0x48, 0)
  put_u32(out, 0x4C, 0)
  put_u32(out, 0x50, 0)
  put_u16(out, 0x54, 240)
  put_u16(out, 0x56, 0x0022)
  let opt = 0x58
  put_u16(out, opt, 0x20B)
  out[opt + 2] = (1).to_byte()
  out[opt + 3] = (0).to_byte()
  put_u32(out, opt + 4, text_raw_size)
  put_u32(out, opt + 8, data_raw_size)
  put_u32(out, opt + 12, 0)
  put_u32(out, opt + 16, PE_TEXT_RVA)
  put_u32(out, opt + 20, PE_TEXT_RVA)
  put_u64(out, opt + 24, PE_IMAGE_BASE)
  put_u32(out, opt + 32, PE_SECTION_ALIGN)
  put_u32(out, opt + 36, PE_FILE_ALIGN)
  put_u16(out, opt + 40, 6)
  put_u16(out, opt + 42, 0)
  put_u16(out, opt + 44, 0)
  put_u16(out, opt + 46, 0)
  put_u16(out, opt + 48, 6)
  put_u16(out, opt + 50, 0)
  put_u32(out, opt + 52, 0)
  put_u32(out, opt + 56, size_of_image)
  put_u32(out, opt + 60, PE_HEADERS_SIZE)
  put_u32(out, opt + 64, 0)
  put_u16(out, opt + 68, 3)
  put_u16(out, opt + 70, 0)
  put_u64(out, opt + 72, 0x100000UL)
  put_u64(out, opt + 80, 0x1000UL)
  put_u64(out, opt + 88, 0x100000UL)
  put_u64(out, opt + 96, 0x1000UL)
  put_u32(out, opt + 104, 0)
  put_u32(out, opt + 108, 16)
  let dirs = opt + 112
  put_u32(out, dirs + 1 * 8, data_rva + desc_offset)
  put_u32(out, dirs + 1 * 8 + 4, import_size)
  if reloc_size > 0 {
    put_u32(out, dirs + 5 * 8, reloc_rva)
    put_u32(out, dirs + 5 * 8 + 4, reloc_size)
  }
  put_u32(out, dirs + 12 * 8, iat_rva)
  put_u32(out, dirs + 12 * 8 + 4, iat_size)
  let sec = opt + 240
  pe_put_string(out, sec, ".text")
  put_u32(out, sec + 8, text_vsize)
  put_u32(out, sec + 12, PE_TEXT_RVA)
  put_u32(out, sec + 16, text_raw_size)
  put_u32(out, sec + 20, text_raw_off)
  put_u32(out, sec + 36, 0x60000020)
  let sec2 = sec + 40
  pe_put_string(out, sec2, ".data")
  put_u32(out, sec2 + 8, data_vsize)
  put_u32(out, sec2 + 12, data_rva)
  put_u32(out, sec2 + 16, data_raw_size)
  put_u32(out, sec2 + 20, data_raw_off)
  put_u32(out, sec2 + 36, 0xC0000040)

  for i in 0..<stub.length() {
    out[text_raw_off + i] = stub[i]
  }
  for i in 0..<code.length() {
    out[text_raw_off + stub_size + i] = code[i]
  }
  for i in 0..<section.length() {
    out[data_raw_off + i] = section[i]
  }
  out
}

/// 写出 x86_64 PE32+ 可执行文件字节。
pub fn write_pe32plus(compiled : @backend.CompiledCode, data : @backend.DataLayout) -> Array[Byte] {
  write_pe32plus_arch(compiled, data, false)
}

/// 写出 ARM64 PE32+ 可执行文件字节。
pub fn write_pe32plus_aarch64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_pe32plus_arch(compiled, data, true)
}
