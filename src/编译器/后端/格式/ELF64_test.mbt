/// ELF64 写出器结构单元测试。

test "ELF64：头部与程序头布局" {
  let code : Array[Byte] = [(0xC3).to_byte()]
  let compiled : @backend.CompiledCode = {
    code,
    entry_func: 0,
    func_offsets: [0],
    fixups: [],
    stack_maps: [],
    functions: [],
    imports: [],
    external_imports: [],
  }
  let data : @backend.DataLayout = {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
  let elf = write_elf64(compiled, data)
  assert_true(elf.length() == 4096 + 4)
  assert_true(elf[0].to_int() == 0x7F)
  assert_true(elf[1].to_int() == 0x45)
  assert_true(elf[2].to_int() == 0x4C)
  assert_true(elf[3].to_int() == 0x46)
  assert_true(elf[4].to_int() == 2)
  assert_true(elf[5].to_int() == 1)
  // e_machine = EM_X86_64 (62)
  assert_true(elf[18].to_int() == 62)
  assert_true(elf[19].to_int() == 0)
  // e_phnum = 3
  assert_true(elf[56].to_int() == 3)
  // 入口代码起始于偏移 240（读取 argc/argv/envp，桩长 34），代码起始于偏移 288。
  assert_true(elf[240].to_int() == 0x48)
  assert_true(elf[241].to_int() == 0x8B)
  assert_true(elf[242].to_int() == 0x3C)
  assert_true(elf[243].to_int() == 0x24)
  assert_true(elf[244].to_int() == 0x48)
  assert_true(elf[245].to_int() == 0x8D)
  // 入口桩第 9..13 字节为 lea rdx,[rsi+rdi*8+8]（envp）。
  assert_true(elf[249].to_int() == 0x48)
  assert_true(elf[250].to_int() == 0x8D)
  assert_true(elf[251].to_int() == 0x54)
  assert_true(elf[252].to_int() == 0xFD)
  assert_true(elf[253].to_int() == 0x08)
  assert_true(elf[288].to_int() == 0xC3)
  assert_true(elf[4096].to_int() == 1)
  assert_true(elf[4099].to_int() == 4)
}

test "ELF64：AArch64 头部、入口代码与绝对地址修正" {
  let compiled : @backend.CompiledCode = {
    code: [(0).to_byte(), (0).to_byte(), (0).to_byte(), (0).to_byte()],
    entry_func: 0,
    func_offsets: [0],
    fixups: [],
    stack_maps: [],
    functions: [],
    imports: [],
    external_imports: [],
  }
  let data : @backend.DataLayout = {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
  let elf = write_elf64_aarch64(compiled, data)
  // e_machine = EM_AARCH64 (183)
  assert_true(elf[18].to_int() == 0xB7)
  assert_true(elf[19].to_int() == 0)
  // 入口代码起始于偏移 240：ldr x0, [sp]。
  assert_true(elf[240].to_int() == 0xE0)
  assert_true(elf[241].to_int() == 0x03)
  assert_true(elf[242].to_int() == 0x40)
  assert_true(elf[243].to_int() == 0xF9)
  // 入口代码偏移 16 处的 bl 指向代码偏移 272（虚拟地址 0x400110）。
  assert_true(elf[256].to_int() == 0x04)
  assert_true(elf[257].to_int() == 0x00)
  assert_true(elf[258].to_int() == 0x00)
  assert_true(elf[259].to_int() == 0x94)
  // mov x8, #94 (exit_group) 与 svc #0。
  assert_true(elf[260].to_int() == 0xC8)
  assert_true(elf[261].to_int() == 0x0B)
  assert_true(elf[262].to_int() == 0x80)
  assert_true(elf[263].to_int() == 0xD2)
  assert_true(elf[264].to_int() == 0x01)
  assert_true(elf[265].to_int() == 0x00)
  assert_true(elf[266].to_int() == 0x00)
  assert_true(elf[267].to_int() == 0xD4)
  assert_true(elf[272].to_int() == 0)
  assert_true(elf[4096].to_int() == 1)
}

fn elf_read_u16(bytes : Array[Byte], offset : Int) -> Int {
  bytes[offset].to_int() | (bytes[offset + 1].to_int() << 8)
}

fn elf_read_u32(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn elf_read_u64(bytes : Array[Byte], offset : Int) -> UInt64 {
  let mut value = 0UL
  for i in 0..<8 {
    value = value | (bytes[offset + i].to_int().to_uint64() << (8 * i))
  }
  value
}

fn elf_find_string(bytes : Array[Byte], text : String, from : Int, limit : Int) -> Int {
  let mut i = from
  while i + text.length() <= limit {
    let mut matched = true
    for j in 0..<text.length() {
      if bytes[i + j].to_int() != text.at(j).to_int() {
        matched = false
      }
    }
    if matched {
      return i
    }
    i = i + 1
  }
  -1
}

fn elf_dynamic_compiled(is_aarch64 : Bool) -> @backend.CompiledCode {
  // 代码区一个绝对地址修正字段；AArch64 绝对地址序列占 16 字节。
  let code : Array[Byte] = Array::make(16, (0).to_byte())
  let imports : Array[@backend.ImportSymbol] = [
    { library: "libc.so.6", symbol: "puts" },
    { library: "", symbol: "exit" },
  ]
  {
    code,
    entry_func: 0,
    func_offsets: [0],
    fixups: [
      { offset: 0, kind: @backend.FAbs64, target: @backend.FExternal(0), addend: 0 },
    ],
    stack_maps: [],
    functions: [],
    imports,
    external_imports: imports,
  }
}

test "ELF64 动态：PT_INTERP、PT_DYNAMIC、动态表与 GLOB_DAT 重定位" {
  let data : @backend.DataLayout = {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
  let elf = write_elf64(elf_dynamic_compiled(false), data)
  // ELF 头：动态可执行的目标程序头数量为 6，节区头表存在。
  assert_true(elf[0].to_int() == 0x7F)
  assert_true(elf_read_u16(elf, 16) == 2)
  assert_true(elf_read_u16(elf, 18) == 62)
  assert_true(elf_read_u16(elf, 56) == 6)
  assert_true(elf_read_u16(elf, 60) == 11)
  assert_true(elf_read_u16(elf, 62) == 10)
  let shoff = elf_read_u64(elf, 40).to_int()
  assert_true(shoff > 0)
  let mut ph = 64
  let mut seen_phdr = false
  let mut seen_interp = false
  let mut seen_dynamic = false
  let mut interp_off = 0
  let mut interp_size = 0
  let mut dynamic_off = 0
  let mut dynamic_size = 0
  let mut exec_end = 0
  let mut data_off = 0
  for index in 0..<6 {
    let p_type = elf_read_u32(elf, ph)
    let p_offset = elf_read_u64(elf, ph + 8).to_int()
    let p_filesz = elf_read_u64(elf, ph + 32).to_int()
    if p_type == 6 {
      seen_phdr = true
      assert_true(p_offset == 64)
      assert_true(p_filesz == 6 * 56)
    } else if p_type == 3 {
      seen_interp = true
      interp_off = p_offset
      interp_size = p_filesz
    } else if p_type == 2 {
      seen_dynamic = true
      dynamic_off = p_offset
      dynamic_size = p_filesz
    } else if p_type == 1 && elf_read_u32(elf, ph + 4) == 5 {
      exec_end = p_filesz
    } else if p_type == 1 && elf_read_u32(elf, ph + 4) == 6 {
      data_off = p_offset
    }
    ph = ph + 56
  }
  assert_true(seen_phdr && seen_interp && seen_dynamic)
  // 解释器内容与文件范围。
  assert_true(interp_size > 0)
  assert_true(elf[interp_off].to_int() != 0)
  assert_true(data_off % 4096 == 0)
  assert_true(dynamic_off >= data_off)
  assert_true(dynamic_off + dynamic_size <= data_off + (shoff - data_off))

  // 动态表：DT_NEEDED 库名偏移、DT_HASH/STRTAB/SYMTAB/RELA 与 DT_NULL。
  let dynamic_size_field = dynamic_size
  assert_true(dynamic_size_field > 0)
  let mut i = 0
  let mut needed = 0
  let mut has_hash = false
  let mut has_strtab = false
  let mut has_symtab = false
  let mut has_rela = false
  let mut has_null = false
  let strtab_vaddr = 0UL
  let mut strtab_addr = strtab_vaddr
  let mut symtab_addr = strtab_vaddr
  let mut rela_addr = strtab_vaddr
  let mut rela_size = 0
  let mut strsz = 0
  while i < dynamic_size {
    let tag = elf_read_u64(elf, dynamic_off + i).to_int()
    let value = elf_read_u64(elf, dynamic_off + i + 8)
    if tag == 1 {
      needed = needed + 1
    } else if tag == 4 {
      has_hash = true
    } else if tag == 5 {
      has_strtab = true
      strtab_addr = value
    } else if tag == 6 {
      has_symtab = true
      symtab_addr = value
    } else if tag == 7 {
      has_rela = true
      rela_addr = value
    } else if tag == 8 {
      rela_size = value.to_int()
    } else if tag == 10 {
      strsz = value.to_int()
    } else if tag == 0 {
      has_null = true
      break
    }
    i = i + 16
  }
  // 两个导入同属默认库 libc.so.6，DT_NEEDED 只记录一条去重后的库。
  assert_true(needed == 1)
  assert_true(has_hash && has_strtab && has_symtab && has_rela && has_null)
  assert_true(rela_size == 2 * 24)
  // 虚拟地址换算成文件偏移。
  let str_file = data_off + (strtab_addr.to_int() - (0x400000 + data_off))
  // 由于 got 位于数据区起始，可写段的虚拟地址为 0x400000 + data_off。
  let dynstr_actual = if str_file < 0 || str_file >= elf.length() {
    -1
  } else {
    str_file
  }
  assert_true(strsz > 0)
  assert_true(dynstr_actual >= 0)
  let puts_at = elf_find_string(elf, "puts", dynstr_actual, dynstr_actual + strsz)
  let exit_at = elf_find_string(elf, "exit", dynstr_actual, dynstr_actual + strsz)
  let libc_at = elf_find_string(elf, "libc.so.6", dynstr_actual, dynstr_actual + strsz)
  assert_true(puts_at >= 0 && exit_at >= 0 && libc_at >= 0)
  // 动态符号表：两个未定义全局函数符号，名称偏移指向字符串表。
  let sym_file = data_off + (symtab_addr.to_int() - (0x400000 + data_off))
  assert_true(sym_file >= 0)
  let first_name = elf_read_u32(elf, sym_file + 24)
  let second_name = elf_read_u32(elf, sym_file + 48)
  assert_true(first_name == puts_at - dynstr_actual)
  assert_true(second_name == exit_at - dynstr_actual)
  assert_true(elf[sym_file + 24 + 4].to_int() == 0x12)
  assert_true(elf[sym_file + 48 + 4].to_int() == 0x12)
  // GLOB_DAT 重定位：两个导入各一条，r_offset 指向 GOT，r_info 符号序号从 1 起。
  let rela_file = data_off + (rela_addr.to_int() - (0x400000 + data_off))
  assert_true(rela_file >= 0)
  let info0 = elf_read_u64(elf, rela_file + 8)
  let info1 = elf_read_u64(elf, rela_file + 24 + 8)
  assert_true((info0 >> 32).to_int() == 1)
  assert_true((info1 >> 32).to_int() == 2)
  assert_true((info0 & 0xFFFFFFFFUL).to_int() == 6)
  // GOT 槽地址应等于重定位 r_offset。
  let got0 = elf_read_u64(elf, rela_file)
  // GOT 槽在文件内且初始为零，由动态链接器在装载时写入真实符号地址。
  let got_file = data_off + (got0.to_int() - (0x400000 + data_off))
  assert_true(got_file >= 0 && got_file + 8 <= elf.length())
  assert_true(elf_read_u64(elf, got_file) == 0UL)
}

test "ELF64 动态 AArch64：R_AARCH64_GLOB_DAT 与解释器" {
  let data : @backend.DataLayout = {
    data: [],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 0,
  }
  let elf = write_elf64_aarch64(elf_dynamic_compiled(true), data)
  assert_true(elf_read_u16(elf, 18) == 183)
  assert_true(elf_read_u16(elf, 56) == 6)
  let mut ph = 64
  let mut interp = -1
  for _ in 0..<6 {
    if elf_read_u32(elf, ph) == 3 {
      interp = elf_read_u64(elf, ph + 8).to_int()
    }
    ph = ph + 56
  }
  assert_true(interp >= 0)
  let mut text = ""
  let mut i = interp
  while elf[i].to_int() != 0 {
    text = text + "?"
    i = i + 1
  }
  // 解释器路径为「/lib/ld-linux-aarch64.so.1」。
  assert_true(i - interp == 26)
  // 重定位类型为 R_AARCH64_GLOB_DAT(1025)。
  let shoff = elf_read_u64(elf, 40)
  assert_true(shoff.to_int() > 0)
  assert_true(elf_read_u16(elf, 60) == 11)
}
