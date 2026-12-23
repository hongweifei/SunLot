///|
/// SunLot 中文词法扫描器（雅言体系）。
/// 全角标点、行内连写规则、名称最长已登记优先、中文数字与字符串由本扫描器与语法层共同解析。

///|
/// 词法层数字字面量采用独立表示，与统一语法树节点解耦。
#derive(Debug, Eq)
pub(all) enum NumberLiteral {
  Int(Int32)
  Int64(Int64)
  UInt64(UInt64)
  Float(Double)
}

///|
/// 扫描器可恢复状态。
#derive(Debug, Eq)
pub struct ScannerState {
  index : Int
  line : Int
  column : Int
}

///|
/// 中文扫描器。
pub struct Scanner {
  file : String
  source : String
  chars : Array[Char]
  mut index : Int
  mut line : Int
  mut column : Int
  registered : Array[String]
  function_names : Array[String]
  mut stop_direction : Bool
  mut stop_at_function_name : Bool
}

///|
pub fn Scanner::new(file : String, source : String) -> Scanner {
  let registered = collect_registered_function_names(source)
  let function_names = registered.copy()
  {
    file: file,
    source: source,
    chars: source.to_array(),
    index: 0,
    line: 1,
    column: 1,
    registered: registered,
    function_names: function_names,
    stop_direction: false,
    stop_at_function_name: false,
  }
}
