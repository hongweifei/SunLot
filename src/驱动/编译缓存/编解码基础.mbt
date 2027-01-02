// 编译缓存 · 职责：缓存条目的字节写入与读取原语。

///|
/// 缓存条目版本标记：格式变化时递增，使旧缓存自然失效。
pub const CACHE_FORMAT_VERSION : String = "sunlot-cache/3"

///|
/// 字节写入器：整数按小端定长写出，计数与文本长度按变长整数写出。
pub struct Encoder {
  bytes : Array[Byte]
}

///|
/// 构造空写入器。
pub fn Encoder::new() -> Encoder {
  { bytes: [] }
}

///|
/// 取出写入结果。
pub fn Encoder::finish(self : Encoder) -> Bytes {
  Bytes::from_array(self.bytes)
}

///|
/// 写入一个字节。
pub fn Encoder::byte(self : Encoder, value : Int) -> Unit {
  self.bytes.push((value & 0xFF).to_byte())
}

///|
/// 写入无符号变长整数。
pub fn Encoder::varint(self : Encoder, value : UInt64) -> Unit {
  let mut rest = value
  while rest >= 0x80UL {
    self.byte((rest & 0x7FUL).to_int() | 0x80)
    rest = rest >> 7
  }
  self.byte(rest.to_int())
}

///|
/// 写入有符号整数：先做之字形映射，再写变长整数。
pub fn Encoder::int(self : Encoder, value : Int) -> Unit {
  if value >= 0 {
    self.varint(value.to_int64().reinterpret_as_uint64() * 2UL)
  } else {
    self.varint(((0 - value).to_int64().reinterpret_as_uint64()) * 2UL - 1UL)
  }
}

///|
/// 写入 64 位有符号整数，按小端定长。
pub fn Encoder::int64(self : Encoder, value : Int64) -> Unit {
  let bits = value.reinterpret_as_uint64()
  let mut index = 0
  while index < 8 {
    self.byte(((bits >> (8 * index)) & 0xFFUL).to_int())
    index = index + 1
  }
}

///|
/// 写入 64 位无符号整数，按小端定长。
pub fn Encoder::uint64(self : Encoder, value : UInt64) -> Unit {
  let mut index = 0
  while index < 8 {
    self.byte(((value >> (8 * index)) & 0xFFUL).to_int())
    index = index + 1
  }
}

///|
/// 写入双精度浮点数：按位模式写出，保证逐位还原。
pub fn Encoder::double(self : Encoder, value : Double) -> Unit {
  self.uint64(value.reinterpret_as_uint64())
}

///|
/// 写入布尔值。
pub fn Encoder::boolean(self : Encoder, value : Bool) -> Unit {
  self.byte(if value { 1 } else { 0 })
}

///|
/// 写入字符：按 Unicode 标量写出变长整数。
pub fn Encoder::char(self : Encoder, value : Char) -> Unit {
  self.varint(value.to_int().to_int64().reinterpret_as_uint64())
}

///|
/// 写入文本：先写字符数，再逐字符写出。
pub fn Encoder::string(self : Encoder, value : String) -> Unit {
  let chars = value.to_array()
  self.varint(chars.length().to_int64().reinterpret_as_uint64())
  for ch in chars {
    self.char(ch)
  }
}

///|
/// 写入字节串：先写长度，再逐字节写出。
pub fn Encoder::bytes(self : Encoder, value : Array[Byte]) -> Unit {
  self.varint(value.length().to_int64().reinterpret_as_uint64())
  for item in value {
    self.byte(item.to_uint().to_int())
  }
}

///|
/// 字节读取器：按写入器的逆过程读取。
pub struct Decoder {
  bytes : Array[Byte]
  mut index : Int
  /// 读取越界标记：条目被截断时置真，由各读取器的上层按未命中处理。
  mut corrupt : Bool
}

///|
/// 由字节数组构造读取器。
pub fn Decoder::new(bytes : Array[Byte]) -> Decoder {
  { bytes, index: 0, corrupt: false }
}

///|
/// 是否已读完。
pub fn Decoder::at_end(self : Decoder) -> Bool {
  self.index >= self.bytes.length()
}

///|
/// 剩余可读字节数。
pub fn Decoder::remaining(self : Decoder) -> Int {
  self.bytes.length() - self.index
}

///|
/// 读取一个字节；越界时置损坏标记并返回零，由上层按未命中处理。
pub fn Decoder::byte(self : Decoder) -> Int {
  if self.index >= self.bytes.length() {
    self.corrupt = true
    return 0
  }
  let value = self.bytes[self.index].to_uint().to_int()
  self.index = self.index + 1
  value
}

///|
/// 校验长度前缀：计数为负或超过剩余字节数即视为损坏。
pub fn Decoder::check_count(self : Decoder, count : Int) -> Bool {
  if count < 0 || count > self.remaining() {
    self.corrupt = true
    return false
  }
  true
}

///|
/// 读取无符号变长整数。
pub fn Decoder::varint(self : Decoder) -> UInt64 {
  let mut result : UInt64 = 0UL
  let mut shift = 0
  let mut running = true
  while running {
    let value = self.byte()
    result = result | ((value.to_int64().reinterpret_as_uint64() & 0x7FUL) << shift)
    if (value & 0x80) == 0 {
      running = false
    } else {
      shift = shift + 7
    }
  }
  result
}

///|
/// 读取有符号整数。
pub fn Decoder::int(self : Decoder) -> Int {
  let value = self.varint()
  let half = value >> 1
  if (value & 1UL) == 1UL {
    (0UL - half - 1UL).reinterpret_as_int64().to_int()
  } else {
    half.reinterpret_as_int64().to_int()
  }
}

///|
/// 读取 64 位有符号整数。
pub fn Decoder::int64(self : Decoder) -> Int64 {
  let mut bits : UInt64 = 0UL
  let mut index = 0
  while index < 8 {
    bits = bits | ((self.byte().to_int64().reinterpret_as_uint64()) << (8 * index))
    index = index + 1
  }
  bits.to_int64()
}

///|
/// 读取 64 位无符号整数。
pub fn Decoder::uint64(self : Decoder) -> UInt64 {
  let mut bits : UInt64 = 0UL
  let mut index = 0
  while index < 8 {
    bits = bits | ((self.byte().to_int64().reinterpret_as_uint64()) << (8 * index))
    index = index + 1
  }
  bits
}

///|
/// 读取双精度浮点数。
pub fn Decoder::double(self : Decoder) -> Double {
  self.uint64().reinterpret_as_double()
}

///|
/// 读取布尔值。
pub fn Decoder::boolean(self : Decoder) -> Bool {
  self.byte() != 0
}

///|
/// 读取字符。
pub fn Decoder::char(self : Decoder) -> Char {
  self.varint().reinterpret_as_int64().to_int().unsafe_to_char()
}

///|
/// 读取文本。
pub fn Decoder::string(self : Decoder) -> String {
  let count = self.varint().reinterpret_as_int64().to_int()
  if !self.check_count(count) {
    return ""
  }
  let chars : Array[Char] = []
  let mut index = 0
  while index < count {
    chars.push(self.char())
    index = index + 1
  }
  String::from_array(chars)
}

///|
/// 读取字节串。
pub fn Decoder::bytes(self : Decoder) -> Array[Byte] {
  let count = self.varint().reinterpret_as_int64().to_int()
  if !self.check_count(count) {
    return []
  }
  let result : Array[Byte] = []
  let mut index = 0
  while index < count {
    result.push((self.byte() & 0xFF).to_byte())
    index = index + 1
  }
  result
}

///|
/// 写入长度前缀的数组。
pub fn[T] Encoder::array(self : Encoder, values : Array[T], write_item : (Encoder, T) -> Unit) -> Unit {
  self.varint(values.length().to_int64().reinterpret_as_uint64())
  for item in values {
    write_item(self, item)
  }
}

///|
/// 读取长度前缀的数组。
pub fn[T] Decoder::array(self : Decoder, read_item : (Decoder) -> T) -> Array[T] {
  let count = self.varint().reinterpret_as_int64().to_int()
  if !self.check_count(count) {
    return []
  }
  let result : Array[T] = []
  let mut index = 0
  while index < count {
    result.push(read_item(self))
    index = index + 1
  }
  result
}

///|
/// 写入可选值。
pub fn[T] Encoder::optional(self : Encoder, value : T?, write_item : (Encoder, T) -> Unit) -> Unit {
  match value {
    Some(item) => {
      self.byte(1)
      write_item(self, item)
    }
    None => self.byte(0)
  }
}

///|
/// 读取可选值。
pub fn[T] Decoder::optional(self : Decoder, read_item : (Decoder) -> T) -> T? {
  if self.byte() == 0 {
    None
  } else {
    Some(read_item(self))
  }
}

///|
/// 按字典序原地排序字符串数组。
fn sort_strings(values : Array[String]) -> Unit {
  for i in 1..<values.length() {
    let current = values[i]
    let mut j = i
    while j > 0 && values[j - 1] > current {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
  }
}

///|
/// 写入字符串到字符串的映射，按键字典序写出以保证结果确定。
pub fn Encoder::string_map(self : Encoder, values : Map[String, String]) -> Unit {
  let keys : Array[String] = []
  for key in values.keys() {
    keys.push(key)
  }
  sort_strings(keys)
  self.varint(keys.length().to_int64().reinterpret_as_uint64())
  for key in keys {
    self.string(key)
    match values.get(key) {
      Some(value) => self.string(value)
      None => self.string("")
    }
  }
}

///|
/// 读取字符串到字符串的映射。
pub fn Decoder::string_map(self : Decoder) -> Map[String, String] {
  let count = self.varint().reinterpret_as_int64().to_int()
  let result : Map[String, String] = Map([])
  let mut index = 0
  while index < count {
    let key = self.string()
    let value = self.string()
    result[key] = value
    index = index + 1
  }
  result
}

///|
/// 写入字符串到字符串数组的映射，按键字典序写出。
pub fn Encoder::string_array_map(self : Encoder, values : Map[String, Array[String]]) -> Unit {
  let keys : Array[String] = []
  for key in values.keys() {
    keys.push(key)
  }
  sort_strings(keys)
  self.varint(keys.length().to_int64().reinterpret_as_uint64())
  for key in keys {
    self.string(key)
    match values.get(key) {
      Some(items) => self.array(items, (encoder, item) => encoder.string(item))
      None => self.varint(0UL)
    }
  }
}

///|
/// 读取字符串到字符串数组的映射。
pub fn Decoder::string_array_map(self : Decoder) -> Map[String, Array[String]] {
  let count = self.varint().reinterpret_as_int64().to_int()
  let result : Map[String, Array[String]] = Map([])
  let mut index = 0
  while index < count {
    let key = self.string()
    let items = self.array((decoder) => decoder.string())
    result[key] = items
    index = index + 1
  }
  result
}
