/// 内建目录模型：内建功能族、语义分派种类、降级归属与统一条目。
///
/// 本包为叶子包，不依赖编译器语义、检查器、降级器或后端；
/// 其他包只读取本包的静态目录数据。

///|
/// 内建功能族。
#derive(Eq, @debug.Debug)
pub(all) enum BuiltinFamily {
  FGlobal
  FBoolCharNarrow
  FSignedInt
  FUnsignedInt
  FFloat64
  FString
  FBytes
  FArrayFixed
  FArrayView
  FVector128
}

///|
/// 返回功能族的规范名称。
pub fn builtin_family_name(family : BuiltinFamily) -> String {
  match family {
    FGlobal => "全局与运行"
    FBoolCharNarrow => "布尔、字符与8/16位转换"
    FSignedInt => "有符号32/64位整数"
    FUnsignedInt => "无符号32/64位整数"
    FFloat64 => "双精度浮点"
    FString => "字符串与字符串视图"
    FBytes => "字节串与字节视图"
    FArrayFixed => "数组与定长数组"
    FArrayView => "数组视图"
    FVector128 => "128位向量"
  }
}

///|
/// 内建降级与运行库归属。
#derive(Eq, @debug.Debug)
pub(all) enum BuiltinRuntimeKind {
  /// 编译器直接降级、消除或生成既有指令，不调用运行库符号。
  Compiler
  /// 需要运行库/内建中的声明。
  Builtin
  /// 需要运行库/内建之外的既有声明（核心运行库或平台层）。
  External
}

///|
/// 内建运算种类：语义检查与降级分派共享的类型安全标识。
#derive(Eq, @debug.Debug)
pub(all) enum BuiltinFunction {
  ArrayLength
  ArrayPush
  ArrayPop
  ArrayMake
  ArrayGet
  ArraySet
  FixedArrayLength
  FixedArrayMake
  FixedArrayMakeAndBlit
  FixedArrayGet
  FixedArraySet
  ArrayViewLength
  ArrayViewGet
  MutArrayViewSet
  BytesViewLength
  StringViewLength
  V128Make
  V128Splat
  TextLength
  TextConcat
  TextSubstring
  TextCharAt
  TextCompare
  BytesLength
  BytesGet
  BytesFromArray
  RefNew
  RefGet
  ToInt16
  ToInt32
  ToInt64
  FloatToInt32
  FloatToInt64
  ToUInt8
  ToUInt16
  ToUInt32
  ToUInt64
  ToFloat
  ToDouble
  Panic
  Assert
  AssertEq
  Println
  Eprintln
  WriteError
  Ignore
  Exit
  MemRead64
  MemWrite64
  MemRead16
  MemWrite16
  MemRead8
  MemWrite8
  /// 语言层原始内存读写：显式宽度与符号性，地址为裸地址。
  MemReadByte
  MemWriteByte
  MemReadHalf
  MemWriteHalf
  MemReadWord
  MemWriteWord
  MemReadLong
  MemWriteLong
  MemReadNumber
  MemWriteNumber
  /// 端口 I/O：仅 x86_64 目标具备硬件能力。
  PortReadByte
  PortWriteByte
  PortReadWord
  PortWriteWord
  /// 编译器内存屏障。
  MemBarrier
  /// 文本数据起始地址。
  TextAddress
  /// 原始内存分配与裸指针视图。
  RawAllocate
  RawResize
  RawFree
  RawOffset
  RawLength
  RawAddress
  RawReadByte
  RawWriteByte
  RawCopy
  RawFill
  RawExternal
  AddressToInt64
  Int64ToAddress
  TextToInt64
  Int64ToText
  TextCodeUnit
  StringParseInt
  StringParseInt64
  StringParseUint
  StringParseUint64
  StringParseBool
  StringParseDouble
  Int64ToDouble
  IntAbs32
}

///|
/// 单条内建目录：集中记录名称、功能族、语义规则、降级说明与运行库符号。
#derive(Eq, @debug.Debug)
pub(all) struct BuiltinSpec {
  /// 规范名称（core 内建名或 core 导入名称）。
  name : String
  /// 所属功能族；core 导入名称可缺省。
  family : BuiltinFamily?
  /// 是否属于完整的 297 项 core 内建名清单。
  listed : Bool
  /// 对应的语义与降级运算种类（若有）。
  function_kind : BuiltinFunction?
  /// 编译器降级方式或运行库入口说明。
  lowering : String
  /// 运行库符号；无运行库调用时为空。
  runtime_symbol : String
  /// 运行库符号归属。
  runtime_kind : BuiltinRuntimeKind
  /// 规则来源（编译器内建原语或 moonbitlang/core 导入）。
  source : String
  /// 参数类型说明。
  params : String
  /// 返回类型说明。
  result : String
  /// 用途说明。
  purpose : String
  /// 是否可能触发运行期错误或程序中止。
  error_effect : Bool
  /// 参数为编译期常量时是否可常量折叠。
  constant : Bool
}

///|
/// 内建类型、函数、原语与构造子的登记条目。
#derive(Eq, @debug.Debug)
pub(all) struct BuiltinEntry {
  name : String
  moonbit_name : String
  source : String
  purpose : String
  primitive : String
}
