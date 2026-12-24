/// Mach-O 64 写出器结构单元测试。

fn mo_read_u32_le(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn mo_read_u64_le(bytes : Array[Byte], offset : Int) -> UInt64 {
  let mut value = 0UL
  for i in 0..<8 {
    value = value | (bytes[offset + i].to_int().to_uint64() << (8 * i))
  }
  value
}

fn mo_read_u32_be(bytes : Array[Byte], offset : Int) -> Int {
  (bytes[offset].to_int() << 24) | (bytes[offset + 1].to_int() << 16) |
  (bytes[offset + 2].to_int() << 8) | bytes[offset + 3].to_int()
}

fn mo_find_bytes(haystack : Array[Byte], needle : Array[Byte]) -> Int {
  if needle.length() == 0 {
    return 0
  }
  if needle.length() > haystack.length() {
    return -1
  }
  for i in 0..<(haystack.length() - needle.length() + 1) {
    let mut matched = true
    for j in 0..<needle.length() {
      if haystack[i + j] != needle[j] {
        matched = false
      }
    }
    if matched {
      return i
    }
  }
  -1
}

fn mo_test_compiled(is_aarch64 : Bool) -> @backend.CompiledCode {
  let code : Array[Byte] = if is_aarch64 {
    [(0xC0).to_byte(), (0x03).to_byte(), (0x5F).to_byte(), (0xD6).to_byte()]
  } else {
    [(0xC3).to_byte()]
  }
  {
    code,
    entry_func: 0,
    func_offsets: [0],
    fixups: [],
    stack_maps: [],
    functions: [],
    imports: [{ library: "", symbol: "_puts" }],
    external_imports: [{ library: "", symbol: "_puts" }],
  }
}

fn mo_test_data() -> @backend.DataLayout {
  {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
}

test "MachO64：四段、装载命令与绑定流" {
  let elf = write_macho64_x86_64(mo_test_compiled(false), mo_test_data())
  // MH_MAGIC_64、CPU_TYPE_X86_64、MH_EXECUTE。
  assert_true(mo_read_u32_le(elf, 0) == 0xFEEDFACF)
  assert_true(mo_read_u32_le(elf, 4) == 0x01000007)
  assert_true(mo_read_u32_le(elf, 12) == 2)
  // 装载命令遍历。
  let ncmds = mo_read_u32_le(elf, 16)
  assert_true(ncmds >= 8)
  let mut cmd_off = 32
  let mut segments = 0
  let mut has_dyld_info = false
  let mut has_dylib = false
  let mut has_main = false
  let mut has_build = false
  let mut bind_off = 0
  let mut bind_size = 0
  let mut sections = 0
  for _ in 0..<ncmds {
    let cmd = mo_read_u32_le(elf, cmd_off)
    let cmdsize = mo_read_u32_le(elf, cmd_off + 4)
    assert_true(cmdsize > 0)
    if cmd == 0x19 {
      segments = segments + 1
      let nsects = mo_read_u32_le(elf, cmd_off + 64)
      sections = sections + nsects
    } else if cmd == 0x80000022 {
      has_dyld_info = true
      bind_off = mo_read_u32_le(elf, cmd_off + 16)
      bind_size = mo_read_u32_le(elf, cmd_off + 20)
    } else if cmd == 0x0C {
      has_dylib = true
    } else if cmd == 0x80000028 {
      has_main = true
    } else if cmd == 0x32 {
      has_build = true
    }
    cmd_off = cmd_off + cmdsize
  }
  assert_true(segments == 4)
  assert_true(sections == 2)
  assert_true(has_dyld_info)
  assert_true(has_dylib)
  assert_true(has_main)
  assert_true(has_build)
  // 绑定流应包含导入符号与 DONE 操作码。
  assert_true(bind_size > 0)
  let symbol : Array[Byte] = [
    (0x5F).to_byte(), (0x70).to_byte(), (0x75).to_byte(), (0x74).to_byte(), (0x73).to_byte(),
    (0).to_byte(),
  ]
  let stream = Array::make(bind_size, (0).to_byte())
  for i in 0..<bind_size {
    stream[i] = elf[bind_off + i]
  }
  assert_true(mo_find_bytes(stream, symbol) >= 0)
  assert_true(stream[bind_size - 1].to_int() == 0)
}

test "MachO64：AArch64 头、ad-hoc 代码签名与 SHA-256" {
  let elf = write_macho64_aarch64(mo_test_compiled(true), mo_test_data())
  assert_true(mo_read_u32_le(elf, 0) == 0xFEEDFACF)
  assert_true(mo_read_u32_le(elf, 4) == 0x0100000C)
  let ncmds = mo_read_u32_le(elf, 16)
  let mut cmd_off = 32
  let mut sig_off = 0
  let mut sig_size = 0
  for _ in 0..<ncmds {
    let cmd = mo_read_u32_le(elf, cmd_off)
    let cmdsize = mo_read_u32_le(elf, cmd_off + 4)
    if cmd == 0x1D {
      sig_off = mo_read_u32_le(elf, cmd_off + 8)
      sig_size = mo_read_u32_le(elf, cmd_off + 12)
    }
    cmd_off = cmd_off + cmdsize
  }
  assert_true(sig_size > 0)
  assert_true(sig_off + sig_size == elf.length())
  // SuperBlob 魔数与 CodeDirectory 魔数。
  assert_true(mo_read_u32_be(elf, sig_off) == 0xFADE0CC0)
  assert_true(mo_read_u32_be(elf, sig_off + 20) == 0xFADE0C02)
  // SHA-256 已知向量 "abc"。
  let abc : Array[Byte] = [(0x61).to_byte(), (0x62).to_byte(), (0x63).to_byte()]
  let digest = mo_sha256(abc, 3)
  assert_true(digest.length() == 32)
  assert_true(digest[0].to_int() == 0xBA)
  assert_true(digest[1].to_int() == 0x78)
  assert_true(digest[31].to_int() == 0xAD)
}

test "MachO64：多动态库序号、下划线前缀与绑定流" {
  let imports : Array[@backend.ImportSymbol] = [
    { library: "/usr/lib/libSystem.B.dylib", symbol: "puts" },
    { library: "/usr/lib/libc++.1.dylib", symbol: "strlen" },
    { library: "/usr/lib/libSystem.B.dylib", symbol: "exit" },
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
  let mo = write_macho64_x86_64(compiled, data)
  let ncmds = mo_read_u32_le(mo, 16)
  let mut cmd_off = 32
  let mut dylib_count = 0
  let mut bind_off = 0
  let mut bind_size = 0
  for _ in 0..<ncmds {
    let cmd = mo_read_u32_le(mo, cmd_off)
    let cmdsize = mo_read_u32_le(mo, cmd_off + 4)
    if cmd == 0x0C {
      dylib_count = dylib_count + 1
    } else if cmd == 0x80000022 {
      bind_off = mo_read_u32_le(mo, cmd_off + 16)
      bind_size = mo_read_u32_le(mo, cmd_off + 20)
    }
    cmd_off = cmd_off + cmdsize
  }
  // 两个唯一库各一条 LC_LOAD_DYLIB。
  assert_true(dylib_count == 2)
  // 绑定流中三条导入各带库序号：1、2、1，符号名带前导下划线。
  let stream = Array::make(bind_size, (0).to_byte())
  for i in 0..<bind_size {
    stream[i] = mo[bind_off + i]
  }
  let puts_sym : Array[Byte] = [
    (0x5F).to_byte(), (0x70).to_byte(), (0x75).to_byte(), (0x74).to_byte(), (0x73).to_byte(),
    (0).to_byte(),
  ]
  let strlen_sym : Array[Byte] = [
    (0x5F).to_byte(), (0x73).to_byte(), (0x74).to_byte(), (0x72).to_byte(),
    (0x6C).to_byte(), (0x65).to_byte(), (0x6E).to_byte(), (0).to_byte(),
  ]
  let exit_sym : Array[Byte] = [
    (0x5F).to_byte(), (0x65).to_byte(), (0x78).to_byte(), (0x69).to_byte(), (0x74).to_byte(),
    (0).to_byte(),
  ]
  assert_true(mo_find_bytes(stream, puts_sym) >= 0)
  assert_true(mo_find_bytes(stream, strlen_sym) >= 0)
  assert_true(mo_find_bytes(stream, exit_sym) >= 0)
  // 序号 1 与 2 各出现，且最后为 DONE(0)。
  let mut ordinal1 = false
  let mut ordinal2 = false
  for i in 0..<bind_size {
    let v = stream[i].to_int()
    if v == 0x11 {
      ordinal1 = true
    } else if v == 0x12 {
      ordinal2 = true
    }
  }
  assert_true(ordinal1 && ordinal2)
  assert_true(stream[bind_size - 1].to_int() == 0)
}
