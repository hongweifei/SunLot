///|
/// Mach-O 64 可执行文件结构校验。

pub fn 校验MACHO64(
  bytes : Array[Byte],
  is_aarch64 : Bool,
  expected_imports : Array[String],
) -> Array[String] {
  let errors : Array[String] = []
  if bytes.length() < 32 {
    errors.push("Mach-O 头不足 32 字节")
    return errors
  }
  ck(errors, rd_u32_le(bytes, 0) == 0xFEEDFACF, "Mach-O 64 魔数错误")
  ck(errors, rd_u32_le(bytes, 4) == (if is_aarch64 { 0x0100000C } else { 0x01000007 }),
    "Mach-O CPU 类型错误")
  ck(errors, rd_u32_le(bytes, 12) == 2, "Mach-O 文件类型须为 MH_EXECUTE")
  ck(errors, rd_u32_le(bytes, 16) > 0, "Mach-O 缺少装载命令")
  ck(errors, (rd_u32_le(bytes, 24) & 0x85) == 0x85, "Mach-O 标志位缺少 NOUNDEFS/DYLDLINK/TWOLEVEL")
  let ncmds = rd_u32_le(bytes, 16)
  let sizeofcmds = rd_u32_le(bytes, 20)
  ck(errors, 32 + sizeofcmds <= bytes.length(), "Mach-O 装载命令区越界")
  let mut cmd = 32
  let mut segment_count = 0
  let mut section_count = 0
  let mut has_dyld_info = false
  let mut has_dylib = false
  let mut has_dylinker = false
  let mut has_main = false
  let mut has_build_version = false
  let mut has_code_signature = false
  let mut bind_off = 0
  let mut bind_size = 0
  let mut text_off = 0
  let mut text_file_size = 0
  let mut linkedit_off = 0
  let mut linkedit_size = 0
  let mut entryoff = -1
  let mut sig_off = 0
  let mut sig_size = 0
  let mut saw_text_section = false
  let mut saw_data_section = false
  let seg_names : Array[String] = []
  if ncmds > 64 {
    errors.push("Mach-O 装载命令数量异常")
    return errors
  }
  for _ in 0..<ncmds {
    if cmd + 8 > bytes.length() || cmd + 8 > 32 + sizeofcmds {
      errors.push("Mach-O 装载命令越界")
      break
    }
    let kind = rd_u32_le(bytes, cmd)
    let cmdsize = rd_u32_le(bytes, cmd + 4)
    if cmdsize < 8 || cmd + cmdsize > bytes.length() || cmd + cmdsize > 32 + sizeofcmds {
      errors.push("Mach-O 装载命令大小非法")
      break
    }
    if kind == 0x19 {
      if cmdsize < 72 {
        errors.push("Mach-O LC_SEGMENT_64 大小不足")
      } else {
        segment_count = segment_count + 1
        let segname = cstr_at(bytes, cmd + 8)
        seg_names.push(segname)
        let vmaddr = rd_u64_le(bytes, cmd + 24)
        let vmsize = rd_u64_le(bytes, cmd + 32)
        let fileoff = rd_u64_le(bytes, cmd + 40)
        let filesize = rd_u64_le(bytes, cmd + 48)
        let nsects = rd_u32_le(bytes, cmd + 64)
        ck(errors, vmsize >= filesize && vmsize % 0x1000UL == 0UL,
          "Mach-O 段 " + segname + " 虚拟大小未页对齐")
        if segname != "__PAGEZERO" {
          ck(errors, fileoff + filesize <= bytes.length().to_uint64().to_int64().reinterpret_as_uint64(),
            "Mach-O 段 " + segname + " 文件范围越界")
        } else {
          ck(errors, filesize == 0UL, "Mach-O __PAGEZERO 文件大小应为 0")
        }
        if segname == "__TEXT" {
          text_off = fileoff.to_int()
          text_file_size = filesize.to_int()
        }
        if segname == "__LINKEDIT" {
          linkedit_off = fileoff.to_int()
          linkedit_size = filesize.to_int()
        }
        if segname == "__DATA" {
          ck(errors, (rd_u32_le(bytes, cmd + 60) & 1) != 0, "Mach-O __DATA 段应可写")
        }
        if cmd + 72 + nsects * 80 > cmd + cmdsize {
          errors.push("Mach-O 节表超出段命令")
        } else {
          for s in 0..<nsects {
            section_count = section_count + 1
            let sec = cmd + 72 + s * 80
            let sectname = cstr_at(bytes, sec)
            let sec_segname = cstr_at(bytes, sec + 16)
            let sec_addr = rd_u64_le(bytes, sec + 32)
            let sec_size = rd_u64_le(bytes, sec + 40)
            let sec_offset = rd_u32_le(bytes, sec + 48)
            ck(errors, sec_segname == segname, "Mach-O 节所属段名不一致")
            ck(errors, sec_addr >= vmaddr && sec_addr + sec_size <= vmaddr + vmsize,
              "Mach-O 节地址超出段范围")
            ck(errors, sec_offset >= fileoff.to_int() &&
              sec_offset + sec_size.to_int() <= fileoff.to_int() + filesize.to_int(),
              "Mach-O 节文件范围超出段范围")
            ck(errors, sec_offset + sec_size.to_int() <= bytes.length(),
              "Mach-O 节超出文件长度")
            if sectname == "__text" && sec_segname == "__TEXT" {
              saw_text_section = true
            }
            if sectname == "__data" && sec_segname == "__DATA" {
              saw_data_section = true
            }
          }
        }
      }
    } else if kind == 0x80000022 {
      has_dyld_info = true
      ck(errors, cmdsize >= 48, "Mach-O LC_DYLD_INFO_ONLY 大小不足")
      if cmdsize >= 48 {
        bind_off = rd_u32_le(bytes, cmd + 16)
        bind_size = rd_u32_le(bytes, cmd + 20)
      }
    } else if kind == 0x0C {
      has_dylib = true
      if cmdsize >= 24 {
        let name_off = rd_u32_le(bytes, cmd + 8)
        ck(errors, name_off >= 24 && name_off < cmdsize, "Mach-O LC_LOAD_DYLIB 名称偏移非法")
        let name = cstr_at(bytes, cmd + name_off)
        ck(errors, name.length() > 0 && name.has_prefix("/"), "Mach-O LC_LOAD_DYLIB 名称非法")
      }
    } else if kind == 0x0E {
      has_dylinker = true
      if cmdsize >= 12 {
        let name_off = rd_u32_le(bytes, cmd + 8)
        ck(errors, name_off >= 12 && name_off < cmdsize, "Mach-O LC_LOAD_DYLINKER 名称偏移非法")
        let name = cstr_at(bytes, cmd + name_off)
        ck(errors, name.length() > 0 && name.has_prefix("/"), "Mach-O LC_LOAD_DYLINKER 名称非法")
      }
    } else if kind == 0x80000028 {
      has_main = true
      if cmdsize >= 24 {
        entryoff = rd_u32_le(bytes, cmd + 8)
      }
    } else if kind == 0x32 {
      has_build_version = true
      ck(errors, cmdsize >= 24, "Mach-O LC_BUILD_VERSION 大小不足")
    } else if kind == 0x1D {
      has_code_signature = true
      if cmdsize >= 16 {
        sig_off = rd_u32_le(bytes, cmd + 8)
        sig_size = rd_u32_le(bytes, cmd + 12)
      }
    }
    cmd = cmd + cmdsize
  }
  ck(errors, segment_count == 4, "Mach-O 段数量应为 4")
  ck(errors, seg_names.contains("__PAGEZERO") && seg_names.contains("__TEXT") &&
    seg_names.contains("__DATA") && seg_names.contains("__LINKEDIT"),
    "Mach-O 缺少标准四段")
  ck(errors, section_count == 2, "Mach-O 节数量应为 2")
  ck(errors, saw_text_section && saw_data_section, "Mach-O 缺少 __text 或 __data 节")
  ck(errors, has_dyld_info, "Mach-O 缺少 LC_DYLD_INFO_ONLY")
  ck(errors, has_dylib, "Mach-O 缺少 LC_LOAD_DYLIB")
  ck(errors, has_dylinker, "Mach-O 缺少 LC_LOAD_DYLINKER")
  ck(errors, has_main, "Mach-O 缺少 LC_MAIN")
  ck(errors, has_build_version, "Mach-O 缺少 LC_BUILD_VERSION")
  ck(errors, entryoff >= text_off && entryoff + 4 <= text_off + text_file_size,
    "Mach-O LC_MAIN 入口不在 __TEXT 文件范围内")
  if bind_size > 0 {
    ck(errors, bind_off >= linkedit_off && bind_off + bind_size <= linkedit_off + linkedit_size,
      "Mach-O 绑定流不在 __LINKEDIT 段内")
    ck(errors, bind_off + bind_size <= bytes.length(), "Mach-O 绑定流超出文件")
    ck(errors, bytes[bind_off + bind_size - 1].to_int() == 0, "Mach-O 绑定流缺少 DONE 操作码")
    let stream : Array[Byte] = bytes[bind_off:bind_off + bind_size].to_owned()
    for symbol in expected_imports {
      let needle : Array[Byte] = string_bytes(symbol)
      let with_nul : Array[Byte] = []
      for b in needle {
        with_nul.push(b)
      }
      with_nul.push((0).to_byte())
      ck(errors, find_bytes(stream, with_nul), "Mach-O 绑定流缺少符号 " + symbol)
    }
  } else {
    errors.push("Mach-O 绑定流为空")
  }
  if is_aarch64 {
    ck(errors, has_code_signature, "Mach-O AArch64 缺少 LC_CODE_SIGNATURE")
    ck(errors, sig_size > 0 && sig_off + sig_size <= bytes.length(), "Mach-O 代码签名范围越界")
    if sig_size >= 20 && sig_off + 20 <= bytes.length() {
      ck(errors, rd_u32_be(bytes, sig_off) == 0xFADE0CC0, "Mach-O 签名 SuperBlob 魔数错误")
      ck(errors, rd_u32_be(bytes, sig_off + 4) == sig_size, "Mach-O 签名 SuperBlob 长度不一致")
      ck(errors, rd_u32_be(bytes, sig_off + 8) >= 1, "Mach-O 签名索引为空")
      ck(errors, rd_u32_be(bytes, sig_off + 20) == 0xFADE0C02, "Mach-O CodeDirectory 魔数错误")
    }
  } else {
    ck(errors, !has_code_signature, "Mach-O x86_64 不应带 AArch64 代码签名")
  }
  errors
}

///|
/// 校验裸机参考平台 ELF64 映像：加载基址、入口、段权限、必需节与链接符号，
/// 无 PT_INTERP 与动态段；x86_64 还需包含 Xen PVH 启动 note。
