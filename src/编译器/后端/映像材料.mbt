/// 映像材料：代码、入口与重定位记录。
///
/// 架构后端产出编译后的机器码与重定位记录，格式写出器完成地址分配与回填。

/// 重定位目标。
pub(all) enum FixupTarget {
  /// 模块常量池条目。
  FConst(Int)
  /// 模块全局变量。
  FGlobal(Int)
  /// 模块函数入口。
  FFunc(Int)
  /// 外部导入表项（Windows PE 导入地址表槽位）。
  FExternal(Int)
}

/// 重定位种类。
pub(all) enum FixupKind {
  /// 八字节绝对地址。
  FAbs64
  /// 四字节相对位移，基准为字段末尾。
  FRel32
}

/// 一条重定位记录。
pub(all) struct Fixup {
  /// 重定位字段在代码区中的偏移。
  offset : Int
  kind : FixupKind
  target : FixupTarget
  /// 附加偏移。
  addend : Int
}

/// 安全点栈映射条目。
pub(all) struct StackMapEntry {
  /// 所属函数编号。
  function_index : Int
  /// 基本块编号。
  block : Int
  /// 块内指令下标。
  instr_index : Int
  /// 安全点对应代码偏移。
  code_offset : Int
  /// 安全点种类。
  kind : @ir.SafepointKind
  /// 活跃受管理值或槽位的栈偏移（相对 rbp）。
  live_managed : Array[Int]
}

/// 函数元数据。
pub(all) struct FunctionMeta {
  name : String
  symbol : String
  code_offset : Int
  frame_size : Int
  root_frame_offset : Int
  source_file : String
  source_line : Int
}

/// 编译后的机器码与重定位记录。
pub(all) struct CompiledCode {
  code : Array[Byte]
  /// 入口函数编号。
  entry_func : Int
  /// 每个函数入口在代码区中的偏移。
  func_offsets : Array[Int]
  fixups : Array[Fixup]
  /// 安全点精确栈映射。
  stack_maps : Array[StackMapEntry]
  /// 函数元数据与源位置。
  functions : Array[FunctionMeta]
  /// 需要导入的外部符号名（去重，按出现顺序）。
  imports : Array[String]
  /// 外部声明编号到符号名的映射。
  external_symbols : Array[String]
}
