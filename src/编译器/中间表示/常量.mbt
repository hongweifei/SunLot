/// SunLot 中间表示的常量池。
///
/// 标量常量直接编码在指令中；文本、字节串与只读表常量登记在模块常量池，
/// 由映像材料在只读数据区建立永久根对象。

/// 常量池条目。
#derive(Eq)
pub(all) enum ConstPoolEntry {
  /// 文本常量，内容为 UTF-16 码元序列。
  CText(String)
  /// 字节串常量。
  CBytes(Bytes)
  /// 只读表常量，键与值为规范化文本表示。
  CTable(Array[(String, String)])
}

/// 返回常量池条目的种类名称。
pub fn const_pool_kind_name(entry : ConstPoolEntry) -> String {
  match entry {
    CText(_) => "文本"
    CBytes(_) => "字节串"
    CTable(_) => "表"
  }
}

/// 返回文本常量的 UTF-16 码元数量。
pub fn text_code_unit_count(text : String) -> Int {
  text.length()
}

/// 返回文本常量的 UTF-16 码元数组。
pub fn text_code_units(text : String) -> Array[Int] {
  let units : Array[Int] = []
  for i in 0..<text.length() {
    units.push(text.at(i).to_int())
  }
  units
}

/// 返回字节串常量的字节数组。
pub fn bytes_values(data : Bytes) -> Array[Int] {
  let out : Array[Int] = []
  for i in 0..<data.length() {
    match data.get(i) {
      Some(b) => out.push(b.to_int())
      None => abort("字节串常量读取越界")
    }
  }
  out
}
