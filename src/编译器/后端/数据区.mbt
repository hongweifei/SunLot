/// 只读数据区布局。
///
/// 常量文本、字节串按对象布局写入只读数据区，全局变量按机器字写入可写数据区。
/// 数据区在映像中与代码区分离，由 ELF 写出器放入可读写段。

/// 数据区布局结果。
pub(all) struct DataLayout {
  /// 数据区字节内容。
  data : Array[Byte]
  /// 模块常量池各条目在数据区中的偏移；条目偏移缺省为 -1。
  const_offsets : Array[Int]
  /// 全局变量在数据区中的偏移。
  global_offsets : Array[Int]
  /// 常量文本与字节串对象的数据区范围（用于只读段标记）。
  readonly_end : Int
}

fn push_u16_le(data : Array[Byte], value : Int) -> Unit {
  data.push((value & 0xFF).to_byte())
  data.push(((value >> 8) & 0xFF).to_byte())
}

fn push_u32_le(data : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<4 {
    data.push(((value >> (8 * i)) & 0xFFUL).to_int().to_byte())
  }
}

fn push_u64_le(data : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<8 {
    data.push(((value >> (8 * i)) & 0xFFUL).to_int().to_byte())
  }
}

fn hash_text_u64(text : String) -> UInt64 {
  let mut hash : UInt64 = 1469598103934665603UL
  for i in 0..<text.length() {
    let unit = text.at(i).to_int()
    hash = (hash ^ unit.to_int64().reinterpret_as_uint64()) * 1099511628211UL
  }
  hash
}

fn pad_to(data : Array[Byte], align : Int) -> Unit {
  while data.length() % align != 0 {
    data.push((0).to_byte())
  }
}

/// 按模块常量池与全局表构造数据区。
pub fn build_data(module : @ir.Module) -> DataLayout {
  let data : Array[Byte] = []
  let const_offsets : Array[Int] = Array::make(module.constants.length(), -1)
  let global_offsets : Array[Int] = Array::make(module.globals.length(), -1)
  for i in 0..<module.constants.length() {
    let entry = module.constants[i]
    pad_to(data, 8)
    const_offsets[i] = data.length()
    match entry {
      @ir.CText(text) => {
        push_u64_le(data, @ir.constant_text_meta())
        push_u64_le(data, 0UL)
        push_u64_le(data, text.length().to_int64().reinterpret_as_uint64())
        for j in 0..<text.length() {
          push_u16_le(data, text.at(j).to_int())
        }
        pad_to(data, 8)
      }
      @ir.CBytes(bytes) => {
        push_u64_le(data, @ir.constant_bytes_meta())
        push_u64_le(data, 0UL)
        push_u64_le(data, bytes.length().to_int64().reinterpret_as_uint64())
        for j in 0..<bytes.length() {
          match bytes.get(j) {
            Some(b) => data.push(b)
            None => abort("数据区布局：字节串常量读取越界。")
          }
        }
        pad_to(data, 8)
      }
      @ir.CTable(rows) => {
        push_u64_le(data, @ir.pack_meta(@ir.REFCOUNT_PERMANENT, @ir.KTable, @ir.FLAG_READONLY, 0UL))
        push_u64_le(data, 0UL)
        push_u64_le(data, rows.length().to_int64().reinterpret_as_uint64())
        for row in rows {
          push_u64_le(data, hash_text_u64(row.0))
          push_u64_le(data, hash_text_u64(row.1))
        }
        pad_to(data, 8)
      }
    }
  }
  let readonly_end = data.length()
  pad_to(data, 8)
  for i in 0..<module.globals.length() {
    let global = module.globals[i]
    pad_to(data, 8)
    global_offsets[i] = data.length()
    push_u64_le(data, global.init_int.reinterpret_as_uint64())
    pad_to(data, 8)
  }
  { data, const_offsets, global_offsets, readonly_end }
}
