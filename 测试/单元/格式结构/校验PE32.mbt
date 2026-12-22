///|
/// PE32+ 可执行文件结构校验。

pub fn 校验PE32PLUS(
  bytes : Array[Byte],
  expected_machine : Int,
  expected_imports : Array[String],
) -> Array[String] {
  let errors : Array[String] = []
  if bytes.length() < 0x200 {
    errors.push("PE32+ 映像不足 512 字节")
    return errors
  }
  ck(errors, bytes[0].to_int() == 0x4D && bytes[1].to_int() == 0x5A, "PE DOS 魔数错误")
  let pe_off = rd_u32_le(bytes, 0x3C)
  ck(errors, pe_off == 0x40, "PE e_lfanew 应为 0x40")
  if pe_off + 24 > bytes.length() {
    errors.push("PE 头偏移越界")
    return errors
  }
  ck(errors, ascii_at(bytes, pe_off, "PE") && bytes[pe_off + 2].to_int() == 0 && bytes[pe_off + 3].to_int() == 0, "PE 签名错误")
  ck(errors, rd_u16_le(bytes, pe_off + 4) == expected_machine, "PE 机器类型错误")
  let section_count = rd_u16_le(bytes, pe_off + 6)
  ck(errors, section_count == 2, "PE 节数量应为 2")
  let opt_size = rd_u16_le(bytes, pe_off + 20)
  ck(errors, opt_size == 240, "PE 可选头大小应为 240")
  let opt = pe_off + 24
  if opt + opt_size > bytes.length() {
    errors.push("PE 可选头越界")
    return errors
  }
  ck(errors, rd_u16_le(bytes, opt) == 0x20B, "PE 可选头魔数须为 PE32+")
  let entry_rva = rd_u32_le(bytes, opt + 16)
  ck(errors, entry_rva == 0x1000, "PE 入口 RVA 应为 0x1000")
  ck(errors, rd_u64_le(bytes, opt + 24) == 0x140000000UL, "PE ImageBase 错误")
  ck(errors, rd_u32_le(bytes, opt + 32) == 0x1000, "PE 节对齐错误")
  ck(errors, rd_u32_le(bytes, opt + 36) == 0x200, "PE 文件对齐错误")
  let image_size = rd_u32_le(bytes, opt + 56)
  ck(errors, image_size > 0 && image_size % 0x1000 == 0, "PE SizeOfImage 未页对齐")
  ck(errors, rd_u32_le(bytes, opt + 60) == 0x200, "PE SizeOfHeaders 应为 0x200")
  ck(errors, rd_u32_le(bytes, opt + 108) == 16, "PE 数据目录数量应为 16")
  let dirs = opt + 112
  let sec_table = opt + opt_size
  if sec_table + section_count * 40 > bytes.length() {
    errors.push("PE 节表越界")
    return errors
  }
  // 解析两节。
  let text_sec = sec_table
  let data_sec = sec_table + 40
  ck(errors, ascii_at(bytes, text_sec, ".text"), "PE 第一节目名应为 .text")
  ck(errors, ascii_at(bytes, data_sec, ".data"), "PE 第二节目名应为 .data")
  let text_vsize = rd_u32_le(bytes, text_sec + 8)
  let text_rva = rd_u32_le(bytes, text_sec + 12)
  let text_raw_size = rd_u32_le(bytes, text_sec + 16)
  let text_raw_off = rd_u32_le(bytes, text_sec + 20)
  let text_chars = rd_u32_le(bytes, text_sec + 36)
  let data_vsize = rd_u32_le(bytes, data_sec + 8)
  let data_rva = rd_u32_le(bytes, data_sec + 12)
  let data_raw_size = rd_u32_le(bytes, data_sec + 16)
  let data_raw_off = rd_u32_le(bytes, data_sec + 20)
  let data_chars = rd_u32_le(bytes, data_sec + 36)
  ck(errors, text_rva == 0x1000 && text_raw_off == 0x200, ".text 节布局错误")
  ck(errors, text_vsize > 0 && text_raw_size >= text_vsize && text_raw_size % 0x200 == 0,
    ".text 节大小或对齐错误")
  ck(errors, (text_chars & 0x20000000) != 0 && (text_chars & 0x00000020) != 0,
    ".text 节缺少代码/可执行标志")
  ck(errors, data_rva == 0x1000 + ((text_vsize + 0xFFF) / 0x1000) * 0x1000,
    ".data 节 RVA 未页对齐")
  ck(errors, data_raw_off == text_raw_off + text_raw_size, ".data 节原始偏移错误")
  ck(errors, data_vsize > 0 && data_raw_size >= data_vsize && data_raw_size % 0x200 == 0,
    ".data 节大小或对齐错误")
  ck(errors, (data_chars & 0x40000000) != 0 && (data_chars & 0x80000000) != 0,
    ".data 节缺少可写/可读标志")
  ck(errors, data_raw_off + data_raw_size <= bytes.length(), ".data 节超出文件长度")
  ck(errors, text_raw_off + text_raw_size <= data_raw_off, ".text 节越界侵入 .data")
  ck(errors, entry_rva >= text_rva && entry_rva < text_rva + text_vsize,
    "PE 入口不在 .text 节内")
  ck(errors, data_rva + data_vsize <= image_size, ".data 节超出映像大小")

  let in_data = fn(rva : Int) -> Bool {
    rva >= data_rva && rva < data_rva + data_vsize &&
    data_raw_off + (rva - data_rva) < bytes.length()
  }
  let data_file_offset = fn(rva : Int) -> Int {
    data_raw_off + (rva - data_rva)
  }
  let import_rva = rd_u32_le(bytes, dirs + 1 * 8)
  let import_size = rd_u32_le(bytes, dirs + 1 * 8 + 4)
  let iat_rva = rd_u32_le(bytes, dirs + 12 * 8)
  let iat_size = rd_u32_le(bytes, dirs + 12 * 8 + 4)
  ck(errors, import_rva != 0 && import_size > 0, "PE 缺少导入目录")
  ck(errors, iat_rva != 0 && iat_size > 0, "PE 缺少 IAT 目录")
  ck(errors, in_data(import_rva), "PE 导入目录 RVA 不在 .data 节内")
  ck(errors, in_data(iat_rva), "PE IAT RVA 不在 .data 节内")
  let imported_names : Array[String] = []
  if in_data(import_rva) {
    let start = data_file_offset(import_rva)
    let mut index = 0
    let mut saw_terminator = false
    while index < 128 {
      let desc = start + index * 20
      if desc + 20 > bytes.length() {
        errors.push("PE 导入描述符越界")
        break
      }
      let orig_thunk = rd_u32_le(bytes, desc)
      let name_rva = rd_u32_le(bytes, desc + 12)
      let first_thunk = rd_u32_le(bytes, desc + 16)
      if orig_thunk == 0 && name_rva == 0 && first_thunk == 0 {
        saw_terminator = true
        break
      }
      ck(errors, in_data(name_rva), "PE 导入 DLL 名称 RVA 越界")
      let dll_name = if in_data(name_rva) { cstr_at(bytes, data_file_offset(name_rva)) } else { "" }
      ck(errors, dll_name.length() > 0 && dll_name.has_suffix(".dll"),
        "PE 导入 DLL 名称缺失或扩展名错误")
      ck(errors, in_data(orig_thunk) && in_data(first_thunk),
        "PE 导入 thunk 表 RVA 越界")
      if in_data(orig_thunk) {
        let ilt_off = data_file_offset(orig_thunk)
        let iat_off = data_file_offset(first_thunk)
        let mut t = 0
        let mut thunk_count = 0
        while t < 64 {
          if ilt_off + t * 8 + 8 > bytes.length() || iat_off + t * 8 + 8 > bytes.length() {
            errors.push("PE thunk 表越界")
            break
          }
          let entry = rd_u64_le(bytes, ilt_off + t * 8)
          let iat_entry = rd_u64_le(bytes, iat_off + t * 8)
          if entry == 0UL {
            ck(errors, iat_entry == 0UL, "PE IAT 终止项与 ILT 不一致")
            break
          }
          ck(errors, iat_entry == entry, "PE IAT 初始项与 ILT 项不一致")
          let rva = (entry & 0x7FFFFFFFUL).to_int()
          ck(errors, in_data(rva), "PE 导入名称 RVA 越界")
          if in_data(rva) {
            let name_off = data_file_offset(rva)
            // IMAGE_IMPORT_BY_NAME 以两字节提示/序号开头。
            let sym = cstr_at(bytes, name_off + 2)
            ck(errors, sym.length() > 0, "PE 导入符号名称为空")
            imported_names.push(sym)
          }
          thunk_count = thunk_count + 1
          t = t + 1
        }
        ck(errors, thunk_count > 0, "PE 导入表为空")
      }
      index = index + 1
    }
    ck(errors, saw_terminator, "PE 导入描述符缺少零终止项")
  }
  for expected in expected_imports {
    ck(errors, imported_names.contains(expected), "PE 缺少导入符号 " + expected)
  }
  errors
}

///|
/// 校验 Mach-O 64 可执行文件：头、四个段、节、装载命令、绑定流与签名。
