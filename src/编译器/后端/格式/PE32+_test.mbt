/// PE32+ 结构测试。

test "PE32+：头部、两节、导入表与入口桩" {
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
  // 入口桩起始于 0x200，包含栈对齐与调用 ExitProcess 的间接调用。
  assert_true(pe[0x200].to_int() == 0x48)
  assert_true(pe[0x200 + 1].to_int() == 0x83)
  assert_true(pe[0x200 + 2].to_int() == 0xE4)
  assert_true(pe[0x200 + 3].to_int() == 0xF0)
}

test "PE32+：ARM64 机器类型、入口桩与导入表" {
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
  // 入口桩起始于 0x200，首条为 bl 指令，偏移 20 为 ldr x16,[x16]，24 为 blr x16。
  assert_true(pe[0x200].to_int() == 0x07)
  assert_true(pe[0x203].to_int() == 0x94)
  assert_true(pe[0x214].to_int() == 0x10)
  assert_true(pe[0x215].to_int() == 0x02)
  assert_true(pe[0x216].to_int() == 0x40)
  assert_true(pe[0x217].to_int() == 0xF9)
  assert_true(pe[0x218].to_int() == 0x00)
  assert_true(pe[0x219].to_int() == 0x02)
  assert_true(pe[0x21A].to_int() == 0x3F)
  assert_true(pe[0x21B].to_int() == 0xD6)
}
