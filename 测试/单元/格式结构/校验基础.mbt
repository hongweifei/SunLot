///|
/// 独立映像结构校验器公共字节读取与通用检查辅助。

///|
/// 独立映像结构校验器：只依据目标格式规范检查字节流结构，
/// 仅依赖目标格式规范与本目录校验辅助，供 `测试/单元/格式结构/` 使用。

fn rd_u16_le(bytes : Array[Byte], offset : Int) -> Int {
  bytes[offset].to_int() | (bytes[offset + 1].to_int() << 8)
}

fn rd_u32_le(bytes : Array[Byte], offset : Int) -> Int {
  bytes[offset].to_int() | (bytes[offset + 1].to_int() << 8) |
  (bytes[offset + 2].to_int() << 16) | (bytes[offset + 3].to_int() << 24)
}

fn rd_u64_le(bytes : Array[Byte], offset : Int) -> UInt64 {
  let mut value = 0UL
  for i in 0..<8 {
    value = value |
      (bytes[offset + i].to_int().to_uint64() << (8 * i))
  }
  value
}

fn rd_u32_be(bytes : Array[Byte], offset : Int) -> Int {
  (bytes[offset].to_int() << 24) | (bytes[offset + 1].to_int() << 16) |
  (bytes[offset + 2].to_int() << 8) | bytes[offset + 3].to_int()
}

fn ck(errors : Array[String], condition : Bool, message : String) -> Unit {
  if !condition {
    errors.push(message)
  }
}

fn ascii_at(bytes : Array[Byte], offset : Int, text : String) -> Bool {
  if offset < 0 || offset + text.length() > bytes.length() {
    return false
  }
  for i in 0..<text.length() {
    if bytes[offset + i].to_int() != text.at(i).to_int() {
      return false
    }
  }
  true
}

fn cstr_at(bytes : Array[Byte], offset : Int) -> String {
  if offset < 0 || offset >= bytes.length() {
    return ""
  }
  let builder = StringBuilder()
  let mut index = offset
  while index < bytes.length() && bytes[index].to_int() != 0 && index - offset < 256 {
    builder.write_char(Char::from_int(bytes[index].to_int()))
    index = index + 1
  }
  builder.to_string()
}

fn find_bytes(haystack : Array[Byte], needle : Array[Byte]) -> Bool {
  if needle.length() == 0 {
    return true
  }
  if needle.length() > haystack.length() {
    return false
  }
  let limit = haystack.length() - needle.length()
  for start in 0..=limit {
    let mut matched = true
    for i in 0..<needle.length() {
      if haystack[start + i] != needle[i] {
        matched = false
        break
      }
    }
    if matched {
      return true
    }
  }
  false
}

fn string_bytes(text : String) -> Array[Byte] {
  let out : Array[Byte] = []
  for ch in text.to_array() {
    out.push(ch.to_int().to_byte())
  }
  out
}

///|
/// 校验 ELF64 可执行文件：头、三个程序头、入口与段范围、无动态段与解释器。


///|
/// 校验裸机入口地址是否等于加载基址。
fn var_entry_check(errors : Array[String], entry : UInt64, base : UInt64) -> Unit {
  if entry != base {
    errors.push("裸机 ELF 入口地址不等于加载基址")
  }
}
