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
  // 入口桩起始于偏移 240，读取 argc/argv 后代码起始于偏移 272。
  assert_true(elf[240].to_int() == 0x48)
  assert_true(elf[241].to_int() == 0x8B)
  assert_true(elf[242].to_int() == 0x3C)
  assert_true(elf[243].to_int() == 0x24)
  assert_true(elf[244].to_int() == 0x48)
  assert_true(elf[245].to_int() == 0x8D)
  assert_true(elf[272].to_int() == 0xC3)
  assert_true(elf[4096].to_int() == 1)
  assert_true(elf[4099].to_int() == 4)
}

test "ELF64：AArch64 头部、入口桩与绝对地址修正" {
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
  // 入口桩起始于偏移 240：ldr x0, [sp]。
  assert_true(elf[240].to_int() == 0xE0)
  assert_true(elf[241].to_int() == 0x03)
  assert_true(elf[242].to_int() == 0x40)
  assert_true(elf[243].to_int() == 0xF9)
  // 入口桩偏移 16 处的 bl 指向代码偏移 272（虚拟地址 0x400110）。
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
