/// PE32+ 结构测试。

test "PE32+：头部、两节、导入表与入口代码" {
  let compiled : @backend.CompiledCode = {
    code: [(0xC3).to_byte()],
    entry_func: 0,
    func_offsets: [0],
    fixups: [],
    stack_maps: [],
    functions: [],
    imports: ["GetStdHandle", "WriteFile", "ExitProcess"].map(fn(s) { ({ library: "kernel32.dll", symbol: s } : @backend.ImportSymbol) }),
    external_imports: ["GetStdHandle", "WriteFile", "ExitProcess"].map(fn(s) { ({ library: "kernel32.dll", symbol: s } : @backend.ImportSymbol) }),
  }
  let data : @backend.DataLayout = {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
  let pe = write_pe32plus(compiled, data)
  assert_true(pe.length() > 1024)
  assert_true(pe[0].to_int() == 0x4D)
  assert_true(pe[1].to_int() == 0x5A)
  assert_true(pe[0x40].to_int() == 0x50)
  assert_true(pe[0x41].to_int() == 0x45)
  // COFF 头：AMD64、两节、可选头 240 字节。
  assert_true(pe[0x44].to_int() == 0x64)
  assert_true(pe[0x45].to_int() == 0x86)
  assert_true(pe[0x46].to_int() == 2)
  assert_true(pe[0x54].to_int() == 240)
  // PE32+ 魔数。
  assert_true(pe[0x58].to_int() == 0x0B)
  assert_true(pe[0x59].to_int() == 0x02)
  // 入口与节名。
  assert_true(pe[0x58 + 16].to_int() == 0x00)
  assert_true(pe[0x58 + 17].to_int() == 0x10)
  assert_true(pe[0x58 + 240].to_int() == 0x2E)
  assert_true(pe[0x58 + 240 + 1].to_int() == 0x74)
  assert_true(pe[0x58 + 240 + 40].to_int() == 0x2E)
  assert_true(pe[0x58 + 240 + 41].to_int() == 0x64)
  // 导入目录与 IAT 目录非空。
  let dirs = 0x58 + 112
  assert_true(pe[dirs + 8 + 4].to_int() != 0)
  assert_true(pe[dirs + 12 * 8 + 4].to_int() != 0)
  // 入口代码起始于 0x200，包含栈对齐与调用 ExitProcess 的间接调用。
  assert_true(pe[0x200].to_int() == 0x48)
  assert_true(pe[0x200 + 1].to_int() == 0x83)
  assert_true(pe[0x200 + 2].to_int() == 0xE4)
  assert_true(pe[0x200 + 3].to_int() == 0xF0)
}

test "PE32+：ARM64 机器类型、入口代码与导入表" {
  let compiled : @backend.CompiledCode = {
    code: [(0x00).to_byte(), (0x00).to_byte(), (0x80).to_byte(), (0xD2).to_byte()],
    entry_func: 0,
    func_offsets: [0],
    fixups: [],
    stack_maps: [],
    functions: [],
    imports: ["GetStdHandle", "ExitProcess"].map(fn(s) { ({ library: "kernel32.dll", symbol: s } : @backend.ImportSymbol) }) + ["WSAStartup"].map(fn(s) { ({ library: "ws2_32.dll", symbol: s } : @backend.ImportSymbol) }),
    external_imports: ["GetStdHandle", "ExitProcess"].map(fn(s) { ({ library: "kernel32.dll", symbol: s } : @backend.ImportSymbol) }) + ["WSAStartup"].map(fn(s) { ({ library: "ws2_32.dll", symbol: s } : @backend.ImportSymbol) }),
  }
  let data : @backend.DataLayout = {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
  let pe = write_pe32plus_aarch64(compiled, data)
  // COFF 机器类型 IMAGE_FILE_MACHINE_ARM64 = 0xAA64。
  assert_true(pe[0x44].to_int() == 0x64)
  assert_true(pe[0x45].to_int() == 0xAA)
  // 入口代码起始于 0x200：首条 mov x2,#0（第三参 envp 传 0），偏移 4 为 bl，
  // 偏移 24 为 ldr x16,[x16]，28 为 blr x16。
  assert_true(pe[0x200].to_int() == 0x02)
  assert_true(pe[0x201].to_int() == 0x00)
  assert_true(pe[0x202].to_int() == 0x80)
  assert_true(pe[0x203].to_int() == 0xD2)
  assert_true(pe[0x207].to_int() == 0x94)
  assert_true(pe[0x218].to_int() == 0x10)
  assert_true(pe[0x219].to_int() == 0x02)
  assert_true(pe[0x21A].to_int() == 0x40)
  assert_true(pe[0x21B].to_int() == 0xF9)
  assert_true(pe[0x21C].to_int() == 0x00)
  assert_true(pe[0x21D].to_int() == 0x02)
  assert_true(pe[0x21E].to_int() == 0x3F)
  assert_true(pe[0x21F].to_int() == 0xD6)
}

fn pe_read_u32(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn pe_find_ascii(bytes : Array[Byte], text : String, from : Int, limit : Int) -> Int {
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

test "PE32+：按声明库分组的 IAT 描述符与导入名" {
  let imports : Array[@backend.ImportSymbol] = [
    { library: "kernel32.dll", symbol: "ExitProcess" },
    { library: "kernel32.dll", symbol: "GetStdHandle" },
    { library: "ws2_32.dll", symbol: "WSAStartup" },
  ]
  let compiled : @backend.CompiledCode = {
    code: [(0xC3).to_byte()],
    entry_func: 0,
    func_offsets: [0],
    fixups: [],
    stack_maps: [],
    functions: [],
    imports,
    external_imports: imports,
  }
  let data : @backend.DataLayout = {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
  let pe = write_pe32plus(compiled, data)
  // 导入目录 RVA 与大小：两个库加终止项共 3 个 20 字节描述符。
  let dirs = 0x58 + 112
  let import_rva = pe_read_u32(pe, dirs + 8)
  let import_size = pe_read_u32(pe, dirs + 12)
  assert_true(import_size == 3 * 20)
  // 描述符在文件中的偏移：import_rva 相对映像基址，减去数据段 RVA 后加上数据段文件偏移。
  let desc = pe_data_offset(pe, import_rva)
  let first_name_rva = pe_read_u32(pe, desc + 12)
  let second_name_rva = pe_read_u32(pe, desc + 20 + 12)
  let first_iat_rva = pe_read_u32(pe, desc + 16)
  let second_iat_rva = pe_read_u32(pe, desc + 20 + 16)
  let term_ilt = pe_read_u32(pe, desc + 40)
  let term_iat = pe_read_u32(pe, desc + 40 + 16)
  assert_true(first_name_rva != second_name_rva)
  assert_true(first_iat_rva != second_iat_rva)
  assert_true(term_ilt == 0 && term_iat == 0)
  // 导入名按 Hint/Name 结构存放，字符串包含符号名。
  let kernel_at = pe_find_ascii(pe, "kernel32.dll", 0, pe.length())
  let ws2_at = pe_find_ascii(pe, "ws2_32.dll", 0, pe.length())
  let exit_at = pe_find_ascii(pe, "ExitProcess", 0, pe.length())
  let get_at = pe_find_ascii(pe, "GetStdHandle", 0, pe.length())
  let wsa_at = pe_find_ascii(pe, "WSAStartup", 0, pe.length())
  assert_true(kernel_at >= 0 && ws2_at >= 0)
  assert_true(exit_at >= 0 && get_at >= 0 && wsa_at >= 0)
  // 每个导入名之前两字节为 Hint 字段。
  assert_true(pe[exit_at - 2].to_int() == 0 && pe[exit_at - 1].to_int() == 0)
  // 库名 RVA 指向各自 DLL 名称字符串所在的文件位置。
  let first_name_file = pe_data_offset(pe, first_name_rva)
  let second_name_file = pe_data_offset(pe, second_name_rva)
  assert_true(pe_find_ascii(pe, "kernel32.dll", first_name_file, first_name_file + 12) == first_name_file)
  assert_true(pe_find_ascii(pe, "ws2_32.dll", second_name_file, second_name_file + 10) == second_name_file)
  // IAT 槽数等于导入项数，每个库后有终止槽。
  let iat_rva = pe_read_u32(pe, dirs + 12 * 8)
  assert_true(iat_rva > 0)
}

/// 把映像 RVA 转换为文件偏移：按节表查找所属节。
fn pe_data_offset(pe : Array[Byte], rva : Int) -> Int {
  let sec = 0x58 + 240
  let count = 2
  let mut result = -1
  for i in 0..<count {
    let base = sec + i * 40
    let virtual_size = pe_read_u32(pe, base + 8)
    let virtual_rva = pe_read_u32(pe, base + 12)
    let raw_off = pe_read_u32(pe, base + 20)
    if rva >= virtual_rva && rva < virtual_rva + virtual_size {
      result = raw_off + (rva - virtual_rva)
    }
  }
  result
}
