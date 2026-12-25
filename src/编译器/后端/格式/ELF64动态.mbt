/// ELF64 动态可执行文件写出器。
///
/// Linux 目标存在外部导入时生成真实动态映像：六个程序头（PT_PHDR、PT_INTERP、
/// 两个 PT_LOAD、PT_DYNAMIC、PT_GNU_STACK），可写数据段包含 GOT、动态字符串表、
/// 动态符号表、SysV 哈希表、GLOB_DAT 重定位表与 .dynamic；导入调用经 GOT 间接跳转。
/// 库名与符号名分别来自 `ImportSymbol`，空库名使用 `libc.so.6`。

const ELF_DYN_BASE : UInt64 = 0x400000UL
const ELF_DYN_PHCOUNT : Int = 6

fn elf_dyn_align_up(value : Int, align : Int) -> Int {
  let rem = value % align
  if rem == 0 {
    value
  } else {
    value + (align - rem)
  }
}

fn elf_dyn_default_library(library : String) -> String {
  if library.length() > 0 {
    library
  } else {
    "libc.so.6"
  }
}

fn elf_dyn_library_list(imports : Array[@backend.ImportSymbol]) -> Array[String] {
  let libraries : Array[String] = []
  for entry in imports {
    let name = elf_dyn_default_library(entry.library)
    let mut exists = false
    for item in libraries {
      if item == name {
        exists = true
      }
    }
    if !exists {
      libraries.push(name)
    }
  }
  libraries
}

fn elf_dyn_find_import(
  imports : Array[@backend.ImportSymbol],
  entry : @backend.ImportSymbol,
) -> Int {
  for i in 0..<imports.length() {
    if imports[i].library == entry.library && imports[i].symbol == entry.symbol {
      return i
    }
  }
  -1
}

fn elf_dyn_push_u8(out : Array[Byte], value : Int) -> Unit {
  out.push((value & 0xFF).to_byte())
}

fn elf_dyn_push_u16(out : Array[Byte], value : Int) -> Unit {
  out.push((value & 0xFF).to_byte())
  out.push(((value >> 8) & 0xFF).to_byte())
}

fn elf_dyn_push_u32(out : Array[Byte], value : Int) -> Unit {
  for i in 0..<4 {
    out.push(((value >> (8 * i)) & 0xFF).to_byte())
  }
}

fn elf_dyn_push_u64(out : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<8 {
    out.push(((value >> (8 * i)).to_int() & 0xFF).to_byte())
  }
}

fn elf_dyn_push_string(out : Array[Byte], text : String) -> Unit {
  for i in 0..<text.length() {
    out.push(text.at(i).to_int().to_byte())
  }
  out.push((0).to_byte())
}

fn elf_dyn_sysv_hash(name : String) -> Int {
  let mut hash = 0
  for i in 0..<name.length() {
    hash = ((hash << 4) + name.at(i).to_int()) & 0xFFFFFFFF
    let high = hash & 0xF0000000
    if high != 0 {
      hash = hash ^ (high >> 24)
    }
    hash = hash & high.lnot()
  }
  hash & 0xFFFFFFFF
}

/// 构造 SysV 哈希表：桶与链覆盖全部导入符号（符号 0 保留）。
fn elf_dyn_build_hash(
  imports : Array[@backend.ImportSymbol],
  bucket_count : Int,
  symbol_count : Int,
) -> Array[Byte] {
  let buckets : Array[Int] = Array::make(bucket_count, 0)
  let chains : Array[Int] = Array::make(symbol_count, 0)
  for i in 0..<imports.length() {
    let index = i + 1
    let bucket = elf_dyn_sysv_hash(imports[i].symbol) % bucket_count
    chains[index] = buckets[bucket]
    buckets[bucket] = index
  }
  let out : Array[Byte] = []
  elf_dyn_push_u32(out, bucket_count)
  elf_dyn_push_u32(out, symbol_count)
  for value in buckets {
    elf_dyn_push_u32(out, value)
  }
  for value in chains {
    elf_dyn_push_u32(out, value)
  }
  out
}

/// 构造 .dynsym：零号空符号，其后为未定义全局函数符号。
fn elf_dyn_build_symtab(symbol_name_offsets : Array[Int]) -> Array[Byte] {
  let out : Array[Byte] = []
  for _ in 0..<24 {
    out.push((0).to_byte())
  }
  for offset in symbol_name_offsets {
    elf_dyn_push_u32(out, offset)
    elf_dyn_push_u8(out, 0x12) // STB_GLOBAL | STT_FUNC
    elf_dyn_push_u8(out, 0)
    elf_dyn_push_u16(out, 0) // SHN_UNDEF
    elf_dyn_push_u64(out, 0UL)
    elf_dyn_push_u64(out, 0UL)
  }
  out
}

/// 构造 GLOB_DAT 重定位：每个导入对应一个 GOT 槽。
fn elf_dyn_build_rela(
  imports : Array[@backend.ImportSymbol],
  got_vaddr : UInt64,
  is_aarch64 : Bool,
) -> Array[Byte] {
  let reloc_type = if is_aarch64 { 1025 } else { 6 }
  let out : Array[Byte] = []
  for i in 0..<imports.length() {
    elf_dyn_push_u64(out, got_vaddr + (i * 8).to_int64().reinterpret_as_uint64())
    let info : UInt64 = ((i + 1).to_int64().reinterpret_as_uint64() << 32) |
      reloc_type.to_int64().reinterpret_as_uint64()
    elf_dyn_push_u64(out, info)
    elf_dyn_push_u64(out, 0UL)
  }
  out
}

fn elf_dyn_push_dyn(out : Array[Byte], tag : Int, value : UInt64) -> Unit {
  elf_dyn_push_u64(out, tag.to_int64().reinterpret_as_uint64())
  elf_dyn_push_u64(out, value)
}

/// 写出 Linux 动态 ELF64 可执行文件字节。
fn write_elf64_dynamic(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  machine : Int,
  stub_size : Int,
  is_aarch64 : Bool,
  build_stub : (UInt64, UInt64) -> Array[Byte],
) -> Array[Byte] {
  let imports = compiled.imports
  if imports.length() == 0 {
    abort("ELF64 动态写出器：导入表为空。")
  }
  for entry in imports {
    if entry.symbol.length() == 0 {
      abort("ELF64 动态写出器：导入符号名不能为空。")
    }
  }
  let libraries = elf_dyn_library_list(imports)
  let symbol_count = imports.length() + 1
  let bucket_count = symbol_count

  // 动态字符串表：首个字节为 NUL，其后为符号名与库名（按出现顺序去重）。
  let dynstr : Array[Byte] = []
  dynstr.push((0).to_byte())
  let symbol_offsets : Array[Int] = []
  for i in 0..<imports.length() {
    symbol_offsets.push(dynstr.length())
    elf_dyn_push_string(dynstr, imports[i].symbol)
  }
  let library_offsets : Array[Int] = []
  for name in libraries {
    library_offsets.push(dynstr.length())
    elf_dyn_push_string(dynstr, name)
  }
  let dynstr_size = dynstr.length()
  let dynsym = elf_dyn_build_symtab(symbol_offsets)
  let dynsym_size = dynsym.length()
  let hash = elf_dyn_build_hash(imports, bucket_count, symbol_count)
  let hash_size = hash.length()
  let rela_size = imports.length() * 24
  let dynamic_items = libraries.length() + 10
  let dynamic_size = dynamic_items * 16

  // 代码区布局：头部、解释器、入口代码、代码。
  let header_end = ELF_HEADER_SIZE + ELF_DYN_PHCOUNT * PROGRAM_HEADER_SIZE
  let interp_path = if is_aarch64 {
    "/lib/ld-linux-aarch64.so.1"
  } else {
    "/lib64/ld-linux-x86-64.so.2"
  }
  let interp_off = elf_dyn_align_up(header_end, 8)
  let interp_len = interp_path.length() + 1
  let stub_off = elf_dyn_align_up(interp_off + interp_len, 16)
  let code_off = elf_dyn_align_up(stub_off + stub_size, 16)
  let code_end = code_off + compiled.code.length()
  let exec_end = elf_dyn_align_up(code_end, 16)
  let data_off = elf_dyn_align_up(exec_end, ELF_PAGE_SIZE)

  // 数据区布局：用户数据、GOT、动态字符串表、动态符号表、哈希表、重定位表、动态表。
  let got_off = elf_dyn_align_up(data.data.length(), 8)
  let got_size = imports.length() * 8
  let dynstr_off = elf_dyn_align_up(got_off + got_size, 8)
  let dynsym_off = elf_dyn_align_up(dynstr_off + dynstr_size, 8)
  let hash_off = elf_dyn_align_up(dynsym_off + dynsym_size, 8)
  let rela_off = elf_dyn_align_up(hash_off + hash_size, 8)
  let dynamic_off = elf_dyn_align_up(rela_off + rela_size, 8)
  let data_size = dynamic_off + dynamic_size

  let code_vaddr = ELF_DYN_BASE + code_off.to_int64().reinterpret_as_uint64()
  let data_vaddr = ELF_DYN_BASE + data_off.to_int64().reinterpret_as_uint64()
  let stub_vaddr = ELF_DYN_BASE + stub_off.to_int64().reinterpret_as_uint64()
  let entry_vaddr = stub_vaddr
  let entry_func_vaddr = code_vaddr +
    entry_offset_for_compiled(compiled).to_int64().reinterpret_as_uint64()
  let got_vaddr = data_vaddr + got_off.to_int64().reinterpret_as_uint64()
  let dynstr_vaddr = data_vaddr + dynstr_off.to_int64().reinterpret_as_uint64()
  let dynsym_vaddr = data_vaddr + dynsym_off.to_int64().reinterpret_as_uint64()
  let hash_vaddr = data_vaddr + hash_off.to_int64().reinterpret_as_uint64()
  let rela_vaddr = data_vaddr + rela_off.to_int64().reinterpret_as_uint64()
  let dynamic_vaddr = data_vaddr + dynamic_off.to_int64().reinterpret_as_uint64()

  // 修正代码，外部导入目标为 GOT 槽虚拟地址（真实装载时由动态链接器填充）。
  let code : Array[Byte] = []
  for b in compiled.code {
    code.push(b)
  }
  for fixup in compiled.fixups {
    let target_base = match fixup.target {
      @backend.FConst(index) => {
        if index < 0 || index >= data.const_offsets.length() || data.const_offsets[index] < 0 {
          abort("ELF64 动态写出器：常量池修正目标越界。")
        }
        data_vaddr + data.const_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FGlobal(index) => {
        if index < 0 || index >= data.global_offsets.length() || data.global_offsets[index] < 0 {
          abort("ELF64 动态写出器：全局变量修正目标越界。")
        }
        data_vaddr + data.global_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FFunc(index) => {
        if index < 0 || index >= compiled.func_offsets.length() || compiled.func_offsets[index] < 0 {
          abort("ELF64 动态写出器：函数修正目标越界。")
        }
        code_vaddr + compiled.func_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FExternal(index) => {
        if index < 0 || index >= compiled.external_imports.length() {
          abort("ELF64 动态写出器：外部声明编号越界。")
        }
        let entry = compiled.external_imports[index]
        let slot = elf_dyn_find_import(imports, entry)
        if slot < 0 {
          abort("ELF64 动态写出器：外部符号“" + entry.symbol + "”未在导入表中。")
        }
        got_vaddr + (slot * 8).to_int64().reinterpret_as_uint64()
      }
    }
    apply_fixup_to_code(code, fixup, target_base, code_vaddr, is_aarch64, "ELF64 动态写出器")
  }

  // 数据段字节：用户数据 + 零初始化 GOT + 动态表。
  let section : Array[Byte] = []
  for b in data.data {
    section.push(b)
  }
  while section.length() < data_size {
    section.push((0).to_byte())
  }
  let got_section : Array[Byte] = Array::make(got_size, (0).to_byte())
  append_bytes_at(section, got_off, got_section)
  append_bytes_at(section, dynstr_off, dynstr)
  append_bytes_at(section, dynsym_off, dynsym)
  append_bytes_at(section, hash_off, hash)
  let rela = elf_dyn_build_rela(imports, got_vaddr, is_aarch64)
  append_bytes_at(section, rela_off, rela)
  let dynamic : Array[Byte] = []
  for i in 0..<libraries.length() {
    elf_dyn_push_dyn(dynamic, 1, library_offsets[i].to_int64().reinterpret_as_uint64())
  }
  elf_dyn_push_dyn(dynamic, 4, hash_vaddr) // DT_HASH
  elf_dyn_push_dyn(dynamic, 5, dynstr_vaddr) // DT_STRTAB
  elf_dyn_push_dyn(dynamic, 6, dynsym_vaddr) // DT_SYMTAB
  elf_dyn_push_dyn(dynamic, 10, dynstr_size.to_int64().reinterpret_as_uint64()) // DT_STRSZ
  elf_dyn_push_dyn(dynamic, 11, 24UL) // DT_SYMENT
  elf_dyn_push_dyn(dynamic, 7, rela_vaddr) // DT_RELA
  elf_dyn_push_dyn(dynamic, 8, rela_size.to_int64().reinterpret_as_uint64()) // DT_RELASZ
  elf_dyn_push_dyn(dynamic, 9, 24UL) // DT_RELAENT
  elf_dyn_push_dyn(dynamic, 21, 0UL) // DT_DEBUG
  elf_dyn_push_dyn(dynamic, 0, 0UL) // DT_NULL
  if dynamic.length() != dynamic_size {
    abort("ELF64 动态写出器：动态表大小不一致。")
  }
  append_bytes_at(section, dynamic_off, dynamic)

  let stub = build_stub(entry_vaddr, entry_func_vaddr)

  // 节名字符串表与节区头。
  let shstr : Array[Byte] = []
  shstr.push((0).to_byte())
  let name_interp = shstr.length()
  elf_dyn_push_string(shstr, ".interp")
  let name_text = shstr.length()
  elf_dyn_push_string(shstr, ".text")
  let name_data = shstr.length()
  elf_dyn_push_string(shstr, ".data")
  let name_got = shstr.length()
  elf_dyn_push_string(shstr, ".got")
  let name_dynstr = shstr.length()
  elf_dyn_push_string(shstr, ".dynstr")
  let name_dynsym = shstr.length()
  elf_dyn_push_string(shstr, ".dynsym")
  let name_hash = shstr.length()
  elf_dyn_push_string(shstr, ".hash")
  let name_rela = shstr.length()
  elf_dyn_push_string(shstr, ".rela.dyn")
  let name_dynamic = shstr.length()
  elf_dyn_push_string(shstr, ".dynamic")
  let name_shstr = shstr.length()
  elf_dyn_push_string(shstr, ".shstrtab")
  let shcount = 11

  // 组装文件：头、程序头、解释器、入口代码、代码、数据，最后节区头。
  let out : Array[Byte] = []
  append_zeros(out, ELF_HEADER_SIZE)
  append_zeros(out, ELF_DYN_PHCOUNT * PROGRAM_HEADER_SIZE)
  while out.length() < interp_off {
    out.push((0).to_byte())
  }
  elf_dyn_push_string(out, interp_path)
  while out.length() < stub_off {
    out.push((0).to_byte())
  }
  append_bytes(out, stub)
  while out.length() < code_off {
    out.push((0).to_byte())
  }
  append_bytes(out, code)
  while out.length() < data_off {
    out.push((0).to_byte())
  }
  append_bytes(out, section)
  let shstr_off = elf_dyn_align_up(out.length(), 8)
  while out.length() < shstr_off {
    out.push((0).to_byte())
  }
  append_bytes(out, shstr)
  let shoff = elf_dyn_align_up(out.length(), 8)
  while out.length() < shoff {
    out.push((0).to_byte())
  }
  append_zeros(out, shcount * ELF_SECTION_HEADER_SIZE)

  write_elf64_header(
    out,
    machine,
    entry_vaddr,
    ELF_HEADER_SIZE.to_int64().reinterpret_as_uint64(),
    shoff.to_int64().reinterpret_as_uint64(),
    ELF_DYN_PHCOUNT,
    shcount,
    10,
  )
  // 程序头。
  write_elf64_program_header(
    out, 0, 6, 4, ELF_HEADER_SIZE,
    ELF_DYN_BASE + 64UL, ELF_DYN_PHCOUNT * PROGRAM_HEADER_SIZE,
    ELF_DYN_PHCOUNT * PROGRAM_HEADER_SIZE, 8,
  )
  write_elf64_program_header(
    out, 1, 3, 4, interp_off, ELF_DYN_BASE + interp_off.to_int64().reinterpret_as_uint64(),
    interp_len, interp_len, 1,
  )
  write_elf64_program_header(
    out, 2, 1, 5, 0, ELF_DYN_BASE, exec_end, exec_end, ELF_PAGE_SIZE,
  )
  write_elf64_program_header(
    out, 3, 1, 6, data_off, data_vaddr, data_size, data_size, ELF_PAGE_SIZE,
  )
  write_elf64_program_header(
    out, 4, 2, 6, data_off + dynamic_off, dynamic_vaddr, dynamic_size, dynamic_size, 8,
  )
  write_elf64_program_header(out, 5, 0x6474E551, 6, 0, 0UL, 0, 0, 16)

  // 节区头：0 空、1 .interp、2 .text、3 .data、4 .got、5 .dynstr、
  // 6 .dynsym、7 .hash、8 .rela.dyn、9 .dynamic、10 .shstrtab。
  let sh = shoff
  write_elf64_section_header(out, sh + 1 * ELF_SECTION_HEADER_SIZE, name_interp, 1, 2UL,
    ELF_DYN_BASE + interp_off.to_int64().reinterpret_as_uint64(), interp_off, interp_len, 0, 0, 1, 0)
  write_elf64_section_header(out, sh + 2 * ELF_SECTION_HEADER_SIZE, name_text, 1, 6UL,
    ELF_DYN_BASE + stub_off.to_int64().reinterpret_as_uint64(), stub_off, exec_end - stub_off, 0, 0, 16, 0)
  write_elf64_section_header(out, sh + 3 * ELF_SECTION_HEADER_SIZE, name_data, 1, 3UL,
    data_vaddr, data_off, data.data.length(), 0, 0, 8, 0)
  write_elf64_section_header(out, sh + 4 * ELF_SECTION_HEADER_SIZE, name_got, 1, 3UL,
    got_vaddr, data_off + got_off, got_size, 0, 0, 8, 8)
  write_elf64_section_header(out, sh + 5 * ELF_SECTION_HEADER_SIZE, name_dynstr, 1, 2UL,
    dynstr_vaddr, data_off + dynstr_off, dynstr_size, 0, 0, 1, 0)
  write_elf64_section_header(out, sh + 6 * ELF_SECTION_HEADER_SIZE, name_dynsym, 11, 2UL,
    dynsym_vaddr, data_off + dynsym_off, dynsym_size, 5, 1, 8, 24)
  write_elf64_section_header(out, sh + 7 * ELF_SECTION_HEADER_SIZE, name_hash, 5, 2UL,
    hash_vaddr, data_off + hash_off, hash_size, 6, 0, 8, 4)
  write_elf64_section_header(out, sh + 8 * ELF_SECTION_HEADER_SIZE, name_rela, 4, 2UL,
    rela_vaddr, data_off + rela_off, rela_size, 6, 0, 8, 24)
  write_elf64_section_header(out, sh + 9 * ELF_SECTION_HEADER_SIZE, name_dynamic, 6, 3UL,
    dynamic_vaddr, data_off + dynamic_off, dynamic_size, 5, 0, 8, 16)
  write_elf64_section_header(out, sh + 10 * ELF_SECTION_HEADER_SIZE, name_shstr, 3, 0UL,
    0UL, shstr_off, shstr.length(), 0, 0, 1, 0)
  out
}
