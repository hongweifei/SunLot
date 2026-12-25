///|
/// 独立格式结构校验测试：使用公开格式写出器生成 ELF64、PE32+ 与 Mach-O 64
/// 样例，再由本目录独立校验器检查头部、段/节、入口、导入导出与签名关系；
/// 畸形映像必须被拒绝。

fn fs_test_compiled(is_aarch64 : Bool, imports : Array[String]) -> @backend.CompiledCode {
  let import_entries : Array[@backend.ImportSymbol] = []
  for symbol in imports {
    import_entries.push({ library: "", symbol })
  }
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
    imports: import_entries,
    external_imports: import_entries,
  }
}

fn fs_test_data() -> @backend.DataLayout {
  {
    data: [
      (0x11).to_byte(), (0x22).to_byte(), (0x33).to_byte(), (0x44).to_byte(),
      (0x55).to_byte(), (0x66).to_byte(), (0x77).to_byte(), (0x88).to_byte(),
    ],
    const_offsets: [0],
    global_offsets: [4],
    readonly_end: 8,
  }
}

fn fs_set_u32_le(bytes : Array[Byte], offset : Int, value : Int) -> Unit {
  for i in 0..<4 {
    bytes[offset + i] = ((value >> (8 * i)) & 0xFF).to_byte()
  }
}

fn fs_set_u64_le(bytes : Array[Byte], offset : Int, value : UInt64) -> Unit {
  for i in 0..<8 {
    bytes[offset + i] = ((value >> (8 * i)) & 0xFFUL).to_int().to_byte()
  }
}

fn fs_set_zero(bytes : Array[Byte], offset : Int, length : Int) -> Unit {
  for i in 0..<length {
    bytes[offset + i] = (0).to_byte()
  }
}

fn fs_assert_valid(errors : Array[String], label : String) -> Unit raise {
  if errors.length() > 0 {
    fail(label + " 应通过结构校验，实际错误：" + errors.join("；"))
  }
}

fn fs_assert_rejected(errors : Array[String], fragment : String, label : String) -> Unit raise {
  if errors.length() == 0 {
    fail(label + " 应被拒绝，实际校验通过")
  }
  let mut matched = false
  for item in errors {
    if item.contains(fragment) {
      matched = true
    }
  }
  if !matched {
    fail(label + " 未报告预期错误片段「" + fragment + "」；实际：" + errors.join("；"))
  }
}

test "ELF64 x86_64 与 AArch64 头部、段、入口与无动态依赖" {
  let data = fs_test_data()
  let elf_x64 = @fmt.write_elf64(fs_test_compiled(false, []), data)
  let errors_x64 = 校验ELF64(elf_x64, 62)
  fs_assert_valid(errors_x64, "ELF64 x86_64")
  assert_true(elf_x64.length() > 4096)
  let elf_a64 = @fmt.write_elf64_aarch64(fs_test_compiled(true, []), data)
  let errors_a64 = 校验ELF64(elf_a64, 183)
  fs_assert_valid(errors_a64, "ELF64 AArch64")
  assert_true(elf_a64.length() > 4096)
  // 负向：魔数、机器类型、截断、入口与程序头偏移。
  let bad_magic = elf_x64.copy()
  bad_magic[0] = (0).to_byte()
  fs_assert_rejected(校验ELF64(bad_magic, 62), "魔数", "ELF 畸形魔数")
  let bad_machine = elf_a64.copy()
  bad_machine[18] = (0).to_byte()
  bad_machine[19] = (0).to_byte()
  fs_assert_rejected(校验ELF64(bad_machine, 183), "机器类型", "ELF 错误机器类型")
  let truncated = elf_x64[0:100].to_owned()
  fs_assert_rejected(校验ELF64(truncated, 62), "程序头", "ELF 截断映像")
  let bad_entry = elf_x64.copy()
  fs_set_u64_le(bad_entry, 24, 0UL)
  fs_assert_rejected(校验ELF64(bad_entry, 62), "入口", "ELF 入口越界")
  let bad_ph = elf_x64.copy()
  // 将首个程序头的 p_offset 设为超出文件长度。
  fs_set_u64_le(bad_ph, 64 + 8, 0xFFFFFUL)
  fs_assert_rejected(校验ELF64(bad_ph, 62), "文件范围越界", "ELF 程序头越界")
  let dyn = elf_x64.copy()
  fs_set_u32_le(dyn, 64, 3) // 伪造成 PT_INTERP
  fs_assert_rejected(校验ELF64(dyn, 62), "PT_DYNAMIC", "ELF 带解释器/动态段被拒绝")
}

test "PE32+ x86_64 与 ARM64 头、节、入口、导入表与 IAT" {
  let data = fs_test_data()
  let imports = ["GetStdHandle", "WriteFile", "ExitProcess"]
  let pe_x64 = @fmt.write_pe32plus(fs_test_compiled(false, imports), data)
  let errors_x64 = 校验PE32PLUS(pe_x64, 0x8664, imports)
  fs_assert_valid(errors_x64, "PE32+ x86_64")
  let pe_a64 = @fmt.write_pe32plus_aarch64(fs_test_compiled(true, imports), data)
  let errors_a64 = 校验PE32PLUS(pe_a64, 0xAA64, imports)
  fs_assert_valid(errors_a64, "PE32+ ARM64")
  let bad_mz = pe_x64.copy()
  bad_mz[0] = (0).to_byte()
  fs_assert_rejected(校验PE32PLUS(bad_mz, 0x8664, imports), "DOS 魔数", "PE 畸形 MZ")
  let bad_machine = pe_x64.copy()
  bad_machine[0x44] = (0).to_byte()
  bad_machine[0x45] = (0).to_byte()
  fs_assert_rejected(校验PE32PLUS(bad_machine, 0x8664, imports), "机器类型", "PE 错误机器类型")
  let truncated = pe_x64[0:0x180].to_owned()
  fs_assert_rejected(校验PE32PLUS(truncated, 0x8664, imports), "512", "PE 截断映像")
  // 可选头起点 0x58，节表起点 0x58+240=0x148；.data 节原始偏移字段在节表+40+20。
  let bad_sec = pe_x64.copy()
  fs_set_u32_le(bad_sec, 0x148 + 40 + 20, 0x100000)
  fs_assert_rejected(校验PE32PLUS(bad_sec, 0x8664, imports), ".data", "PE 节偏移越界")
  // 导入目录 RVA 超出 .data 节。
  let bad_import = pe_x64.copy()
  fs_set_u32_le(bad_import, 0x58 + 112 + 8, 0x7FFF0000)
  fs_assert_rejected(校验PE32PLUS(bad_import, 0x8664, imports), "导入目录", "PE 导入目录越界")
  // 缺少必需导入符号。
  fs_assert_rejected(
    校验PE32PLUS(pe_a64, 0xAA64, ["ExitProcess", "MissingSymbol"]),
    "MissingSymbol",
    "PE 缺少导入符号",
  )
  // 入口 RVA 位于 .data 段且落在 .text 范围之外。
  let bad_entry = pe_x64.copy()
  fs_set_u32_le(bad_entry, 0x58 + 16, 0x9000)
  fs_assert_rejected(校验PE32PLUS(bad_entry, 0x8664, imports), "入口", "PE 入口越界")
}

test "Mach-O 64 x86_64 与 AArch64 段、装载命令、绑定流与签名" {
  let data = fs_test_data()
  let imports = ["_puts"]
  let mo_x64 = @fmt.write_macho64_x86_64(fs_test_compiled(false, imports), data)
  fs_assert_valid(校验MACHO64(mo_x64, false, imports), "Mach-O x86_64")
  let mo_a64 = @fmt.write_macho64_aarch64(fs_test_compiled(true, imports), data)
  fs_assert_valid(校验MACHO64(mo_a64, true, imports), "Mach-O AArch64")
  let bad_magic = mo_x64.copy()
  bad_magic[0] = (0).to_byte()
  fs_assert_rejected(校验MACHO64(bad_magic, false, imports), "魔数", "Mach-O 畸形魔数")
  let bad_cpu = mo_x64.copy()
  fs_set_u32_le(bad_cpu, 4, 0x0100000C)
  fs_assert_rejected(校验MACHO64(bad_cpu, false, imports), "CPU 类型", "Mach-O 错误 CPU")
  let truncated = mo_x64[0:64].to_owned()
  fs_assert_rejected(校验MACHO64(truncated, false, imports), "装载命令", "Mach-O 截断映像")
  // 将最后一个字节（绑定流 DONE 操作码）设为非零。
  let bad_bind = mo_x64.copy()
  // 破坏 __TEXT 段的 fileoff，触发绑定流边界检查。
  fs_set_u64_le(bad_bind, 32 + 72 + 40, 0xFFFFFUL)
  fs_assert_rejected(校验MACHO64(bad_bind, false, imports), "文件范围越界", "Mach-O 段越界")
  // AArch64 截断末尾代码签名。
  let bad_sig = mo_a64[0:mo_a64.length() - 4].to_owned()
  fs_assert_rejected(校验MACHO64(bad_sig, true, imports), "签名", "Mach-O 代码签名越界")
  // 缺少绑定符号。
  fs_assert_rejected(
    校验MACHO64(mo_x64, false, ["_missing_symbol"]),
    "_missing_symbol",
    "Mach-O 缺少绑定符号",
  )
}

fn fs_read_u16(bytes : Array[Byte], offset : Int) -> Int {
  bytes[offset].to_int() | (bytes[offset + 1].to_int() << 8)
}

fn fs_read_u32(bytes : Array[Byte], offset : Int) -> Int {
  bytes[offset].to_int() | (bytes[offset + 1].to_int() << 8) |
  (bytes[offset + 2].to_int() << 16) | (bytes[offset + 3].to_int() << 24)
}

fn fs_read_u64(bytes : Array[Byte], offset : Int) -> UInt64 {
  let mut value = 0UL
  for i in 0..<8 {
    value = value | (bytes[offset + i].to_int().to_uint64() << (8 * i))
  }
  value
}

fn fs_find_byte_sequence(bytes : Array[Byte], text : String) -> Int {
  let needle = string_bytes_for_test(text)
  if needle.length() == 0 || needle.length() > bytes.length() {
    return -1
  }
  for start in 0..=(bytes.length() - needle.length()) {
    let mut matched = true
    for i in 0..<needle.length() {
      if bytes[start + i] != needle[i] {
        matched = false
        break
      }
    }
    if matched {
      return start
    }
  }
  -1
}

fn string_bytes_for_test(text : String) -> Array[Byte] {
  let out : Array[Byte] = []
  for ch in text.to_array() {
    out.push(ch.to_int().to_byte())
  }
  out
}

fn fs_elf_section_header(bytes : Array[Byte], name : String) -> Int {
  let shoff = fs_read_u64(bytes, 40).to_int()
  let shentsize = fs_read_u16(bytes, 58)
  let shnum = fs_read_u16(bytes, 60)
  let shstrndx = fs_read_u16(bytes, 62)
  let shstr = shoff + shstrndx * shentsize
  let str_off = fs_read_u64(bytes, shstr + 24).to_int()
  for i in 0..<shnum {
    let sh = shoff + i * shentsize
    let name_off = str_off + fs_read_u32(bytes, sh)
    let mut actual = ""
    let chars : Array[Char] = []
    let mut cursor = name_off
    while cursor < bytes.length() && bytes[cursor].to_int() != 0 {
      chars.push(Char::from_int(bytes[cursor].to_int()))
      cursor = cursor + 1
    }
    actual = String::from_array(chars)
    if actual == name {
      return sh
    }
  }
  -1
}

test "裸机 ELF64 x86_64 与 AArch64 结构、符号与负向畸形拒绝" {
  let data = fs_test_data()
  let bm_x64 = @fmt.write_baremetal_elf64_x86_64(fs_test_compiled(false, []), data)
  let errors_x64 = 校验BARE_METAL_ELF64(bm_x64, false)
  fs_assert_valid(errors_x64, "裸机 x86_64")
  let bm_a64 = @fmt.write_baremetal_elf64_aarch64(fs_test_compiled(true, []), data)
  let errors_a64 = 校验BARE_METAL_ELF64(bm_a64, true)
  fs_assert_valid(errors_a64, "裸机 AArch64")
  // 负向：魔数、机器类型、入口/加载地址、缺少 .text.boot、错误段权限、缺少 BSS 符号。
  let bad_magic = bm_x64.copy()
  bad_magic[0] = (0).to_byte()
  fs_assert_rejected(校验BARE_METAL_ELF64(bad_magic, false), "魔数", "裸机畸形魔数")
  let bad_machine = bm_x64.copy()
  bad_machine[18] = (0).to_byte()
  bad_machine[19] = (0).to_byte()
  fs_assert_rejected(校验BARE_METAL_ELF64(bad_machine, false), "机器类型", "裸机错误机器类型")
  let bad_entry = bm_x64.copy()
  fs_set_u64_le(bad_entry, 24, 0x100100UL)
  fs_assert_rejected(校验BARE_METAL_ELF64(bad_entry, false), "入口", "裸机错误入口地址")
  let missing_boot = bm_x64.copy()
  let boot_name_off = fs_find_byte_sequence(missing_boot, ".text.boot")
  if boot_name_off >= 0 {
    missing_boot[boot_name_off] = ('X').to_int().to_byte()
  }
  fs_assert_rejected(校验BARE_METAL_ELF64(missing_boot, false), ".text.boot", "裸机缺少入口代码节")
  let bad_perm = bm_x64.copy()
  let boot_sh = fs_elf_section_header(bad_perm, ".text.boot")
  if boot_sh >= 0 {
    fs_set_u64_le(bad_perm, boot_sh + 8, 2UL) // 去掉可执行权限
  }
  fs_assert_rejected(校验BARE_METAL_ELF64(bad_perm, false), "权限", "裸机入口代码权限错误")
  let missing_bss = bm_a64.copy()
  let bss_sym = fs_find_byte_sequence(missing_bss, "__bss_start")
  if bss_sym >= 0 {
    missing_bss[bss_sym] = ('X').to_int().to_byte()
  }
  fs_assert_rejected(校验BARE_METAL_ELF64(missing_bss, true), "__bss_start", "裸机缺少 BSS 清零符号")
  let bad_pvh = bm_x64.copy()
  let xen_off = fs_find_byte_sequence(bad_pvh, "Xen")
  if xen_off >= 0 {
    bad_pvh[xen_off] = ('Y').to_int().to_byte()
  }
  fs_assert_rejected(校验BARE_METAL_ELF64(bad_pvh, false), "PVH", "裸机缺少 Xen PVH note")
}
