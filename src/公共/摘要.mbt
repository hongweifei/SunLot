///|
/// 稳定 FNV-1a 64 位摘要原值，作为接口摘要与增量缓存键。
pub fn stable_hash64(text : String) -> UInt64 {
  let mut hash = 0xcbf29ce484222325UL
  for ch in text.to_array() {
    let code = ch.to_int()
    hash = hash ^ (code.to_uint64() & 0xFFUL)
    hash = hash * 0x100000001b3UL
    // 对 ASCII 范围外的标量按 UTF-8 三字节继续混入，使同一码点的结果确定。
    if code > 0x7F {
      hash = hash ^ ((code >> 8).to_uint64() & 0xFFUL)
      hash = hash * 0x100000001b3UL
      hash = hash ^ ((code >> 16).to_uint64() & 0xFFUL)
      hash = hash * 0x100000001b3UL
    }
  }
  hash
}

///|
/// 稳定 FNV-1a 64 位摘要，作为接口摘要与增量缓存键。
pub fn stable_digest_hex(text : String) -> String {
  digest_to_hex(stable_hash64(text))
}

///|
/// 与语义层一致的接口摘要哈希文本：`fnv1a64-<十进制值>`。
pub fn stable_digest_text(text : String) -> String {
  "fnv1a64-" + stable_hash64(text).to_string()
}

///|
/// 将 64 位摘要格式化为十六进制文本。
pub fn digest_to_hex(value : UInt64) -> String {
  let digits = "0123456789abcdef"
  let builder = StringBuilder()
  let mut shift = 60
  while shift >= 0 {
    let nibble = ((value >> shift) & 0xFUL).to_int()
    let digit = match digits.at(nibble).to_char() {
      Some(ch) => ch
      None => '0'
    }
    builder.write_char(digit)
    shift = shift - 4
  }
  builder.to_string()
}
