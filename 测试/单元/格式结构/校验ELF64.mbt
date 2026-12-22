///|
/// ELF64 可执行文件结构校验。

pub fn 校验ELF64(bytes : Array[Byte], expected_machine : Int) -> Array[String] {
  let errors : Array[String] = []
  if bytes.length() < 64 {
    errors.push("ELF64 头不足 64 字节")
    return errors
  }
  ck(errors, bytes[0].to_int() == 0x7F && ascii_at(bytes, 1, "ELF"), "ELF 魔数错误")
  ck(errors, bytes[4].to_int() == 2, "ELFCLASS 须为 64 位")
  ck(errors, bytes[5].to_int() == 1, "ELF 数据编码须为小端")
  ck(errors, bytes[6].to_int() == 1, "ELF 标识版本错误")
  ck(errors, rd_u16_le(bytes, 16) == 2, "ELF 类型须为 ET_EXEC")
  ck(errors, rd_u16_le(bytes, 18) == expected_machine, "ELF 机器类型错误")
  ck(errors, rd_u32_le(bytes, 20) == 1, "ELF 版本错误")
  let entry = rd_u64_le(bytes, 24)
  let phoff = rd_u64_le(bytes, 32)
  let shoff = rd_u64_le(bytes, 40)
  ck(errors, phoff == 64UL, "ELF e_phoff 应为 64")
  ck(errors, shoff == 0UL, "ELF 静态产物不应带节头表")
  ck(errors, rd_u16_le(bytes, 52) == 64, "ELF 头大小错误")
  ck(errors, rd_u16_le(bytes, 54) == 56, "ELF 程序头项大小错误")
  let phnum = rd_u16_le(bytes, 56)
  ck(errors, phnum == 3, "ELF 程序头数量应为 3")
  if phnum * 56 + 64 > bytes.length() {
    errors.push("ELF 程序头表越界")
    return errors
  }
  let mut load_exec_vaddr = 0UL
  let mut load_exec_filesz = 0UL
  let mut load_exec_vaddr_set = false
  let mut load_data_offset = 0UL
  let mut load_data_filesz = 0UL
  let mut load_data_vaddr = 0UL
  let mut load_data_vaddr_set = false
  let mut synthetic_ok = false
  for index in 0..<phnum {
    let base = 64 + index * 56
    let p_type = rd_u32_le(bytes, base)
    let p_flags = rd_u32_le(bytes, base + 4)
    let p_offset = rd_u64_le(bytes, base + 8)
    let p_vaddr = rd_u64_le(bytes, base + 16)
    let p_filesz = rd_u64_le(bytes, base + 32)
    let p_memsz = rd_u64_le(bytes, base + 40)
    let p_align = rd_u64_le(bytes, base + 48)
    ck(errors, p_filesz <= p_memsz, "ELF 程序头 filesz 大于 memsz")
    ck(errors, p_offset + p_filesz <= bytes.length().to_uint64().to_int64().reinterpret_as_uint64(), "ELF 程序头文件范围越界")
    ck(errors, p_align == 0UL || (p_vaddr % p_align) == (p_offset % p_align),
      "ELF 程序头地址与偏移未按对齐模一致")
    if p_type == 2 || p_type == 3 {
      errors.push("ELF 静态产物不应包含 PT_DYNAMIC 或 PT_INTERP")
    }
    if p_type == 1 && (p_flags & 1) != 0 {
      if !load_exec_vaddr_set {
        load_exec_vaddr = p_vaddr
        load_exec_filesz = p_filesz
        load_exec_vaddr_set = true
      }
    }
    if p_type == 1 && p_offset != 0UL {
      load_data_offset = p_offset
      load_data_filesz = p_filesz
      load_data_vaddr = p_vaddr
      load_data_vaddr_set = true
    }
    if p_type == 0x6474E551 {
      ck(errors, p_flags == 6, "GNU_STACK 段应为不可执行栈标记")
      synthetic_ok = true
    }
  }
  ck(errors, synthetic_ok, "缺少 PT_GNU_STACK")
  ck(errors, load_exec_vaddr_set && load_data_vaddr_set, "缺少代码或数据 PT_LOAD")
  if load_exec_vaddr_set {
    ck(errors, entry >= load_exec_vaddr && entry < load_exec_vaddr + load_exec_filesz,
      "ELF 入口不在可执行段内")
  }
  if load_data_vaddr_set {
    ck(errors, load_data_offset + load_data_filesz <= bytes.length().to_uint64().to_int64().reinterpret_as_uint64(),
      "ELF 数据段范围越界")
    ck(errors, bytes.length() >= 64, "ELF 长度错误")
  }
  // 程序头按 vaddr 单调递增。
  if phnum >= 2 {
    let v0 = rd_u64_le(bytes, 64 + 16)
    let v1 = rd_u64_le(bytes, 64 + 56 + 16)
    ck(errors, v0 <= v1, "ELF 程序头虚拟地址未按顺序排列")
  }
  errors
}

///|
/// 校验 PE32+ 可执行文件：DOS/PE 头、COFF、可选头、两节、导入表与 IAT。
