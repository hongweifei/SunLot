///|
/// 裸机参考平台 ELF64 结构校验。

pub fn 校验BARE_METAL_ELF64(
  bytes : Array[Byte],
  is_aarch64 : Bool,
) -> Array[String] {
  let errors : Array[String] = []
  if bytes.length() < 64 {
    errors.push("裸机 ELF 头不足 64 字节")
    return errors
  }
  if bytes.length() > 31 * 1024 * 1024 {
    errors.push("裸机映像文件超过 31 MiB")
  }
  let expected_machine = if is_aarch64 { 183 } else { 62 }
  let base : UInt64 = if is_aarch64 { 0x40100000UL } else { 0x100000UL }
  let heap_start : UInt64 = if is_aarch64 { 0x42000000UL } else { 0x2000000UL }
  let heap_end : UInt64 = if is_aarch64 { 0x46000000UL } else { 0x6000000UL }
  let stack_bottom : UInt64 = if is_aarch64 { 0x47F00000UL } else { 0x7F00000UL }
  let stack_top : UInt64 = if is_aarch64 { 0x48000000UL } else { 0x8000000UL }
  let image_end : UInt64 = heap_start
  ck(errors, bytes[0].to_int() == 0x7F && ascii_at(bytes, 1, "ELF"), "裸机 ELF 魔数错误")
  ck(errors, bytes[4].to_int() == 2, "裸机 ELF 须为 ELF64")
  ck(errors, bytes[5].to_int() == 1, "裸机 ELF 数据编码须为小端")
  ck(errors, rd_u16_le(bytes, 16) == 2, "裸机 ELF 类型须为 ET_EXEC")
  ck(errors, rd_u16_le(bytes, 18) == expected_machine, "裸机 ELF 机器类型错误")
  let entry = rd_u64_le(bytes, 24)
  var_entry_check(errors, entry, base)
  let phoff = rd_u64_le(bytes, 32)
  let shoff = rd_u64_le(bytes, 40)
  let phentsize = rd_u16_le(bytes, 54)
  let phnum = rd_u16_le(bytes, 56)
  let shentsize = rd_u16_le(bytes, 58)
  let shnum = rd_u16_le(bytes, 60)
  let shstrndx = rd_u16_le(bytes, 62)
  ck(errors, phoff == 64UL && phentsize == 56, "裸机 ELF 程序头表位置或项大小错误")
  ck(errors, shoff != 0UL && shentsize == 64, "裸机 ELF 节头表位置或项大小错误")
  ck(errors, phnum > 0 && shnum > 0, "裸机 ELF 缺少程序头或节头")
  let file_len = bytes.length().to_uint64()
  // 程序头：禁止 PT_INTERP/PT_DYNAMIC，入口必须位于可执行 PT_LOAD 且从加载基址开始。
  let mut saw_exec_at_base = false
  let mut pvh_note_ok = false
  let note_ranges : Array[(Int, Int)] = []
  let mut ph_ok = true
  if phnum > 64 || phoff.to_int() + phnum * 56 > bytes.length() {
    errors.push("裸机 ELF 程序头表越界")
    ph_ok = false
  }
  if ph_ok {
    for index in 0..<phnum {
      let ph = 64 + index * 56
      let p_type = rd_u32_le(bytes, ph)
      let p_flags = rd_u32_le(bytes, ph + 4)
      let p_offset = rd_u64_le(bytes, ph + 8)
      let p_vaddr = rd_u64_le(bytes, ph + 16)
      let p_filesz = rd_u64_le(bytes, ph + 32)
      let p_memsz = rd_u64_le(bytes, ph + 40)
      let p_align = rd_u64_le(bytes, ph + 48)
      if p_type == 3 {
        errors.push("裸机映像不应包含 PT_INTERP")
      }
      if p_type == 2 {
        errors.push("裸机映像不应包含 PT_DYNAMIC")
      }
      if p_type == 1 {
        ck(errors, p_filesz <= p_memsz, "裸机 PT_LOAD filesz 大于 memsz")
        ck(errors, p_offset + p_filesz <= file_len, "裸机 PT_LOAD 文件范围越界")
        ck(errors, p_align == 0UL || (p_vaddr % p_align) == (p_offset % p_align),
          "裸机 PT_LOAD 对齐不一致")
        if (p_flags & 1) != 0 && p_vaddr <= entry && entry < p_vaddr + p_memsz {
          if p_vaddr == base {
            saw_exec_at_base = true
          }
        }
        if (p_flags & 3) == 3 { // 可写且可执行：代码段不允许可写
          errors.push("裸机 PT_LOAD 同时可写与可执行")
        }
      }
      if p_type == 4 { // PT_NOTE
        if p_offset + p_filesz <= file_len {
          note_ranges.push((p_offset.to_int(), p_filesz.to_int()))
        }
      }
    }
  }
  ck(errors, saw_exec_at_base, "裸机可执行加载段未从加载基址开始或入口不在其中")
  // 节头与节名。
  let section_names : Map[String, Bool] = Map([])
  let section_types : Map[String, Int] = Map([])
  let section_flags : Map[String, Int] = Map([])
  let section_addrs : Map[String, UInt64] = Map([])
  let section_sizes : Map[String, UInt64] = Map([])
  let mut shstr_off = -1
  let mut shstr_size = 0
  if shoff.to_int() + shnum * 64 > bytes.length() || shnum > 1024 {
    errors.push("裸机 ELF 节头表越界")
  } else if shstrndx >= shnum {
    errors.push("裸机 ELF 节名表索引越界")
  } else {
    let shstr = shoff.to_int() + shstrndx * 64
    shstr_off = rd_u64_le(bytes, shstr + 24).to_int()
    shstr_size = rd_u64_le(bytes, shstr + 32).to_int()
    ck(errors, shstr_off >= 0 && shstr_off + shstr_size <= bytes.length(),
      "裸机 ELF 节名表越界")
    if shstr_off >= 0 && shstr_off + shstr_size <= bytes.length() {
      for index in 0..<shnum {
        let sh = shoff.to_int() + index * 64
        let name_off = shstr_off + rd_u32_le(bytes, sh)
        let name = cstr_at(bytes, name_off)
        let sh_type = rd_u32_le(bytes, sh + 4)
        let sh_flags = rd_u64_le(bytes, sh + 8).to_int()
        let sh_addr = rd_u64_le(bytes, sh + 16)
        let sh_offset = rd_u64_le(bytes, sh + 24)
        let sh_size = rd_u64_le(bytes, sh + 32)
        if name.length() > 0 {
          section_names[name] = true
          section_types[name] = sh_type
          section_flags[name] = sh_flags
          section_addrs[name] = sh_addr
          section_sizes[name] = sh_size
        }
        if name == ".dynamic" || name == ".dynsym" || name == ".dynstr" || name == ".interp" {
          errors.push("裸机映像不应包含动态相关节 " + name)
        }
        if sh_type == 6 || sh_type == 11 {
          errors.push("裸机映像不应包含动态段/动态符号节类型")
        }
        if sh_type != 8 && sh_offset + sh_size <= file_len && name != ".bss" {
          // 文件范围合法；NOBITS 不占文件。
        } else if sh_type != 8 {
          errors.push("裸机节 " + name + " 文件范围越界")
        }
        if (sh_flags & 4) != 0 && (sh_flags & 1) != 0 {
          errors.push("裸机节 " + name + " 同时可写与可执行")
        }
        if name == ".note" || name == ".note.xen" {
          if sh_type != 8 && sh_offset + sh_size <= file_len {
            note_ranges.push((sh_offset.to_int(), sh_size.to_int()))
          }
        }
      }
    }
  }
  for required in [".text.boot", ".text", ".rodata", ".data", ".bss"] {
    ck(errors, section_names.get(required) is Some(_),
      "裸机缺失必需节 " + required)
  }
  if section_names.get(".text.boot") is Some(_) {
    let addr = section_addrs[".text.boot"]
    let flags = section_flags[".text.boot"]
    ck(errors, addr == base, "裸机 .text.boot 地址不等于加载基址")
    ck(errors, (flags & 6) == 6 && (flags & 1) == 0,
      "裸机 .text.boot 权限应为可读可执行且不可写")
    ck(errors, entry >= addr && entry < addr + section_sizes[".text.boot"],
      "裸机入口不在 .text.boot 内")
  }
  if section_names.get(".text") is Some(_) {
    let flags = section_flags[".text"]
    let addr = section_addrs[".text"]
    ck(errors, (flags & 6) == 6 && (flags & 1) == 0,
      "裸机 .text 权限应为可读可执行且不可写")
    ck(errors, addr >= base && addr + section_sizes[".text"] <= image_end,
      "裸机 .text 超出映像区")
  }
  if section_names.get(".rodata") is Some(_) {
    let flags = section_flags[".rodata"]
    let addr = section_addrs[".rodata"]
    ck(errors, (flags & 2) != 0 && (flags & 4) == 0 && (flags & 1) == 0,
      "裸机 .rodata 权限应为只读不可执行")
    ck(errors, addr >= base && addr + section_sizes[".rodata"] <= image_end,
      "裸机 .rodata 超出映像区")
  }
  if section_names.get(".data") is Some(_) {
    let flags = section_flags[".data"]
    let addr = section_addrs[".data"]
    ck(errors, (flags & 2) != 0 && (flags & 1) != 0 && (flags & 4) == 0,
      "裸机 .data 权限应为可读写不可执行")
    ck(errors, addr >= base && addr + section_sizes[".data"] <= image_end,
      "裸机 .data 超出映像区")
  }
  if section_names.get(".bss") is Some(_) {
    let flags = section_flags[".bss"]
    let addr = section_addrs[".bss"]
    let sh_type = section_types[".bss"]
    ck(errors, sh_type == 8, "裸机 .bss 应为 SHT_NOBITS")
    ck(errors, (flags & 2) != 0 && (flags & 1) != 0 && (flags & 4) == 0,
      "裸机 .bss 权限应为可读写不可执行")
    ck(errors, section_sizes[".bss"] > 0UL, "裸机 .bss 大小应为正")
    ck(errors, addr >= base && addr + section_sizes[".bss"] <= image_end,
      "裸机 .bss 超出映像区")
  }
  // 符号表与链接符号。
  let symbols : Map[String, UInt64] = Map([])
  let mut found_symtab = false
  if shoff != 0UL && shoff.to_int() + shnum * 64 <= bytes.length() && shnum <= 1024 {
    for index in 0..<shnum {
      let sh = shoff.to_int() + index * 64
      let sh_type = rd_u32_le(bytes, sh + 4)
      if sh_type == 2 {
        found_symtab = true
        let sym_off = rd_u64_le(bytes, sh + 24).to_int()
        let sym_size = rd_u64_le(bytes, sh + 32).to_int()
        let link = rd_u32_le(bytes, sh + 40)
        let entsize = rd_u64_le(bytes, sh + 56).to_int()
        if link >= shnum || entsize != 24 || sym_off < 0 || sym_size < 0 ||
          sym_off + sym_size > bytes.length() {
          errors.push("裸机符号表结构非法")
        } else {
          let str_sh = shoff.to_int() + link * 64
          let str_off = rd_u64_le(bytes, str_sh + 24).to_int()
          let str_size = rd_u64_le(bytes, str_sh + 32).to_int()
          if str_off < 0 || str_size < 0 || str_off + str_size > bytes.length() {
            errors.push("裸机字符串表结构非法")
          } else {
            let count = sym_size / 24
            for s in 0..<count {
              let entry = sym_off + s * 24
              let name_idx = rd_u32_le(bytes, entry)
              let value = rd_u64_le(bytes, entry + 8)
              if name_idx > 0 && str_off + name_idx < bytes.length() {
                let name = cstr_at(bytes, str_off + name_idx)
                if name.length() > 0 && name.length() < 256 {
                  symbols[name] = value
                }
              }
            }
          }
        }
      }
    }
  }
  ck(errors, found_symtab, "裸机缺少 .symtab 符号表")
  let required_symbols = [
    "__image_start", "__text_start", "__text_end", "__rodata_start",
    "__rodata_end", "__data_start", "__data_end", "__bss_start", "__bss_end",
    "__stack_bottom", "__stack_top", "__heap_start", "__heap_end",
  ]
  for name in required_symbols {
    ck(errors, symbols.get(name) is Some(_), "裸机缺少链接符号 " + name)
  }
  match symbols.get("__image_start") {
    Some(value) => ck(errors, value == base, "裸机 __image_start 地址错误")
    None => ()
  }
  match symbols.get("__stack_top") {
    Some(value) => ck(errors, value == stack_top, "裸机 __stack_top 地址错误")
    None => ()
  }
  match symbols.get("__stack_bottom") {
    Some(value) => ck(errors, value == stack_bottom, "裸机 __stack_bottom 地址错误")
    None => ()
  }
  match symbols.get("__heap_start") {
    Some(value) => ck(errors, value == heap_start, "裸机 __heap_start 地址错误")
    None => ()
  }
  match symbols.get("__heap_end") {
    Some(value) => ck(errors, value == heap_end, "裸机 __heap_end 地址错误")
    None => ()
  }
  match symbols.get("__bss_start") {
    Some(start) =>
      match symbols.get("__bss_end") {
        Some(end) => ck(errors, start < end, "裸机 __bss_start 应小于 __bss_end")
        None => ()
      }
    None => ()
  }
  ck(errors, stack_top % 16UL == 0UL, "裸机 __stack_top 未 16 字节对齐")
  // x86_64 读取 Xen PVH note：name "Xen\\0"、type 18、desc 为 32 位入口地址。
  if !is_aarch64 {
    for range in note_ranges {
      let start = range.0
      let size = range.1
      let mut pos = 0
      while pos + 12 <= size {
        let namesz = rd_u32_le(bytes, start + pos)
        let descsz = rd_u32_le(bytes, start + pos + 4)
        let kind = rd_u32_le(bytes, start + pos + 8)
        let name_at = start + pos + 12
        let name_end = name_at + ((namesz + 3) / 4) * 4
        let desc_at = name_end
        let desc_end = desc_at + ((descsz + 3) / 4) * 4
        if namesz > 64 || descsz > 1024 || pos + 12 + ((namesz + 3) / 4) * 4 +
          ((descsz + 3) / 4) * 4 > size {
          break
        }
        let mut is_xen = false
        if namesz >= 4 && name_at + 4 <= bytes.length() {
          is_xen = ascii_at(bytes, name_at, "Xen") && bytes[name_at + 3].to_int() == 0
        }
        if is_xen && kind == 18 && descsz == 4 && desc_at + 4 <= bytes.length() {
          let desc = rd_u32_le(bytes, desc_at).to_uint64()
          if desc == base {
            pvh_note_ok = true
          }
        }
        pos = desc_end
      }
    }
    ck(errors, pvh_note_ok, "裸机 x86_64 缺少 Xen PVH 启动 note（入口地址 0x00100000）")
  }
  errors
}
