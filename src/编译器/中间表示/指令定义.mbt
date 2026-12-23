/// SunLot 中间表示指令定义。
///
/// 指令操作码按指令族组织：常量与槽位、整数与布尔、浮点、指针与内存、
/// 聚合与文本、枚举与错误、调用、控制流、引用计数与根协议。
/// 指令引用函数内的值编号、槽位编号、基本块编号与模块表索引；物理寄存器由后端分配。

/// 比较谓词。
#derive(Eq)
pub(all) enum Pred {
  PEqual
  PNotEqual
  PLess
  PLessEqual
  PGreater
  PGreaterEqual
}

/// 调用约定。
#derive(Eq)
pub(all) enum CallConv {
  /// SunLot 内部调用约定。
  CInternal
  /// 目标平台外部调用约定。
  CExternal
  /// 平台系统调用入口。
  CSyscall
}

/// 内存访问宽度。
#derive(Eq)
pub(all) enum MemWidth {
  W8
  W16
  W32
  W64
}

/// 指令操作码。
#derive(Eq)
pub(all) enum Opcode {
  // 常量、全局与槽位
  ConstInt
  ConstFloat
  ConstBool
  ConstChar
  ConstText
  ConstBytes
  ConstTable
  GetGlobal
  SetGlobal
  GlobalAddr
  SlotRead
  SlotWrite
  SlotAddr
  FuncAddr
  // 整数与布尔
  IntAdd
  IntSub
  IntMul
  IntDiv
  IntRem
  IntNeg
  IntAnd
  IntOr
  IntXor
  IntShl
  IntShr
  IntCmp
  IntTrunc
  IntExtend
  IntZext
  IntCast
  BoolNot
  BoolAnd
  BoolOr
  // 浮点
  FloatAdd
  FloatSub
  FloatMul
  FloatDiv
  FloatNeg
  FloatCmp
  FloatToInt
  IntToFloat
  FloatCast
  Bitcast
  // 指针与引用
  RefIsNull
  RefNonNull
  RefToPtr
  PtrToRef
  PtrOffset
  PtrToInt
  IntToPtr
  // 内存
  MemLoad
  MemStore
  MemCopy
  MemZero
  AddrOf
  Deref
  // 聚合与文本
  Alloc
  ObjectTypeId
  StructNew
  StructGet
  StructSet
  ArrayNew
  ArrayGet
  ArraySet
  ArrayLen
  ArrayGrow
  FixedArrayNew
  FixedArrayGet
  FixedArraySet
  FixedArrayLen
  StringNew
  TextLen
  TextCodeUnitAt
  TextConcat
  TextSlice
  BytesNew
  BytesLen
  BytesByteAt
  TableNew
  TableGet
  TableContains
  MapNew
  MapGet
  MapSet
  MapRemove
  MapLen
  MapIter
  TupleNew
  TupleGet
  TupleLen
  // 枚举、错误与函数值
  EnumNew
  EnumTag
  EnumPayload
  EnumPayloadSet
  ErrorNew
  ErrorTypeId
  ErrorMessage
  ErrorPayload
  ClosureNew
  ClosureEntry
  ClosureEnv
  Call
  CallIndirect
  TailCall
  CallExternal
  Syscall
  PlatformPrim
  // 控制流
  Jump
  CondJump
  Switch
  Return
  CallFallible
  BranchError
  NewErrorResult
  UnwrapNormal
  GetError
  Raise
  ReturnError
  Unreachable
  // 引用计数与根协议
  RefInc
  RefDec
  RefReplace
  Safepoint
  RootPush
  RootPop
  MemBarrier
  CleanupPush
  CleanupPop
  CleanupExitTo
}

/// 一条中间表示指令。
/// 索引字段缺省为 -1，数值字段缺省为 0。
pub(all) struct Instr {
  op : Opcode
  /// 结果值编号；缺省为 -1。
  result : Int
  /// 值操作数编号列表。
  operands : Array[Int]
  /// 目标基本块编号列表。
  targets : Array[Int]
  /// 与目标基本块一一对应的块实参列表。
  target_args : Array[Array[Int]]
  /// 槽位编号；缺省为 -1。
  slot : Int
  /// 全局变量编号；缺省为 -1。
  global : Int
  /// 常量池编号；缺省为 -1。
  const_index : Int
  /// 函数编号；缺省为 -1。
  func_index : Int
  /// 外部函数声明编号；缺省为 -1。
  external_index : Int
  /// 字段、元素或载荷索引；缺省为 -1。
  field_index : Int
  /// 类型编号；缺省为 -1。
  type_id : Int
  /// 整数立即数。
  int_value : Int64
  /// 浮点立即数。
  float_value : Double
  /// 布尔立即数。
  bool_value : Bool
  /// 字符码点。
  char_value : Int
  /// 比较谓词。
  pred : Pred
  /// 内存访问宽度。
  width : MemWidth
  /// 整数运算、扩展或内存读取是否按有符号语义处理。
  signed : Bool
  /// 标签或平台原语名称。
  name : String
  /// 源位置行号。
  line : Int
  /// 源位置列号。
  col : Int
}

/// 构造一条使用默认字段的指令。
pub fn new_instr(op : Opcode) -> Instr {
  {
    op,
    result: -1,
    operands: [],
    targets: [],
    target_args: [],
    slot: -1,
    global: -1,
    const_index: -1,
    func_index: -1,
    external_index: -1,
    field_index: -1,
    type_id: -1,
    int_value: 0L,
    float_value: 0.0,
    bool_value: false,
    char_value: 0,
    pred: PEqual,
    width: W64,
    signed: true,
    name: "",
    line: 0,
    col: 0,
  }
}
