/// ELF64 动态导入结构测试：程序头、动态表、动态符号表与 GLOB_DAT 重定位。

fn elf_dyn_read_u16(bytes : Array[Byte], offset : Int) -> Int {
  bytes[offset].to_int() | (bytes[offset + 1].to_int() << 8)
}

fn elf_dyn_read_u32(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn elf_dyn_read_u64(bytes : Array[Byte], offset : Int) -> UInt64 {
  let mut value = 0UL
  for i in 0..<8 {
    value = value | (bytes[offset + i].to_int().to_uint64() << (8 * i))
  }
  value
}

fn elf_dyn_compiled(is_aarch64 : Bool) -> @backend.CompiledCode {
  // 十六字节修正字段：x86_64 使用 FAbs64，AArch64 使用 movz/movk 序列。
  let code : Array[Byte] = Array::make(16, (0).to_byte())
  let imports : Array[@backend.ImportSymbol] = [
    { library: "libc.so.6", symbol: "puts" },
    { library: "", symbol: "exit" },
  ]
  {
    code,
    entry_func: 0,
    func_offsets: [0],
    fixups: [{ offset: 0, kind: @backend.FAbs64, target: @backend.FExternal(0), addend: 0 }],
    stack_maps: [],
    functions: [],
    imports,
    external_imports: imports,
  }
}

fn elf_dyn_data() -> @backend.DataLayout {
  {
    data: [(1).to_byte(), (2).to_byte(), (3).to_byte(), (4).to_byte()],
    const_offsets: [],
    global_offsets: [],
    readonly_end: 4,
  }
}

test "ELF64 动态：六个程序头与动态段虚拟地址" {
  let elf = write_elf64(elf_dyn_compiled(false), elf_dyn_data())
  assert_true(elf_dyn_read_u16(elf, 16) == 2)
  assert_true(elf_dyn_read_u16(elf, 18) == 62)
  assert_true(elf_dyn_read_u16(elf, 56) == 6)
  let shoff = elf_dyn_read_u64(elf, 40).to_int()
  assert_true(shoff > 0)
  let mut ph = 64
  let mut phdr = false
  let mut interp = -1
  let mut dynamic = -1
  let mut dynamic_size = 0
  let mut data_off = -1
  for _ in 0..<6 {
    let p_type = elf_dyn_read_u32(elf, ph)
    let p_offset = elf_dyn_read_u64(elf, ph + 8).to_int()
    let p_filesz = elf_dyn_read_u64(elf, ph + 32).to_int()
    if p_type == 6 {
      phdr = p_offset == 64 && p_filesz == 6 * 56
    } else if p_type == 3 {
      interp = p_offset
    } else if p_type == 2 {
      dynamic = p_offset
      dynamic_size = p_filesz
    } else if p_type == 1 && elf_dyn_read_u32(elf, ph + 4) == 6 {
      data_off = p_offset
    }
    ph = ph + 56
  }
  assert_true(phdr)
  assert_true(interp >= 0)
  assert_true(dynamic >= data_off)
  assert_true(dynamic_size > 0)
  assert_true(data_off % 4096 == 0)
}

test "ELF64 动态：DT_NEEDED、DT_HASH/STRTAB/SYMTAB/RELA 与 DT_NULL" {
  let elf = write_elf64(elf_dyn_compiled(false), elf_dyn_data())
  let mut ph = 64
  let mut dynamic = -1
  let mut dynamic_size = 0
  for _ in 0..<6 {
    if elf_dyn_read_u32(elf, ph) == 2 {
      dynamic = elf_dyn_read_u64(elf, ph + 8).to_int()
      dynamic_size = elf_dyn_read_u64(elf, ph + 32).to_int()
    }
    ph = ph + 56
  }
  let mut needed = 0
  let mut has_hash = false
  let mut has_strtab = false
  let mut has_symtab = false
  let mut has_rela = false
  let mut rela_size = 0
  let mut i = 0
  let mut terminated = false
  while i < dynamic_size {
    let tag = elf_dyn_read_u64(elf, dynamic + i).to_int()
    let value = elf_dyn_read_u64(elf, dynamic + i + 8)
    if tag == 1 {
      needed = needed + 1
    } else if tag == 4 {
      has_hash = true
    } else if tag == 5 {
      has_strtab = true
    } else if tag == 6 {
      has_symtab = true
    } else if tag == 7 {
      has_rela = true
    } else if tag == 8 {
      rela_size = value.to_int()
    } else if tag == 0 {
      terminated = true
      break
    }
    i = i + 16
  }
  // 两个导入同属默认库 libc.so.6，DT_NEEDED 去重为一条。
  assert_true(needed == 1)
  assert_true(has_hash && has_strtab && has_symtab && has_rela && terminated)
  assert_true(rela_size == 2 * 24)
}

test "ELF64 动态：AArch64 GLOB_DAT 重定位类型" {
  let elf = write_elf64_aarch64(elf_dyn_compiled(true), elf_dyn_data())
  assert_true(elf_dyn_read_u16(elf, 18) == 183)
  assert_true(elf_dyn_read_u16(elf, 56) == 6)
  let shoff = elf_dyn_read_u64(elf, 40).to_int()
  assert_true(shoff > 0)
  assert_true(elf_dyn_read_u16(elf, 60) == 11)
}
