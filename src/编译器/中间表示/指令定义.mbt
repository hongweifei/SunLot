/// SunLot 中间表示指令模型。
///
/// 指令由种类与源位置组成；每种指令只在种类载荷中携带该语义所需的
/// 结果值、操作数、立即数、类型或模块表索引、目标块及其块实参。
/// 重复的运算模式使用小型算子枚举分组，使非法字段组合无法表示。
/// 指令引用函数内的值编号、槽位编号、基本块编号与模块表索引；物理寄存器由后端分配。
/// 值、槽位、块、清理动作与模块实体编号使用强类型标识。
/// 立即数约定：结构字段下标、元组字段下标、枚举载荷下标、枚举判别子、switch 标签、
/// 错误码、字符码点与清理退出深度为非负整数立即数，不属于值/槽位/块编号空间。

/// 比较谓词。
///
/// 整数比较按有符号/无符号整数值判定；浮点比较遵循 IEEE-754：
/// 等于、小于、小于等于、大于、大于等于为有序比较，任一操作数为 NaN 时结果为假；
/// 不等于为无序比较，NaN 与任何值（含自身）比较为真；-0.0 与 0.0 相等且互不小于。
/// 浮点谓词的判定规则集中在 `float_pred_holds`，
/// x86_64 与 AArch64 后端按同一规则选择条件码。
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

/// 整数二元运算符。
#derive(Eq)
pub(all) enum IntBinOp {
  IntAdd
  IntSub
  IntMul
  IntDiv
  IntRem
  IntAnd
  IntOr
  IntXor
  IntShl
  IntShr
}

/// 布尔二元运算符。
#derive(Eq)
pub(all) enum BoolBinOp {
  BoolAnd
  BoolOr
}

/// 浮点二元运算符。
#derive(Eq)
pub(all) enum FloatBinOp {
  FloatAdd
  FloatSub
  FloatMul
  FloatDiv
}

/// 一元类型转换与位重解释运算。
#derive(Eq)
pub(all) enum ConvertOp {
  IntTrunc
  IntExtend
  IntZext
  IntCast
  FloatToInt
  IntToFloat
  FloatCast
  Bitcast
  RefToPtr
  PtrToRef
  PtrToInt
  IntToPtr
}

/// 控制流目标：目标基本块编号与对应块实参值列表。
pub(all) struct BranchTarget {
  block : BlockId
  args : Array[ValueId]
}

/// 多路跳转分支：判别标签与目标块、块实参。
pub(all) struct SwitchCase {
  tag : Int
  target : BranchTarget
}

/// 128 位向量的高低半选择。
#derive(Eq)
pub(all) enum VectorHalf {
  LowHalf
  HighHalf
}

/// 128 位向量二元运算族。
///
/// 掩码与位运算对任意向量形状按 128 位位模式执行；
/// 整数算术与极值仅在对应整数形状上合法；
/// 浮点算术与极值仅在对应浮点形状上合法；浮点极值遵循 NaN 传播与负零取并/取交规则，
/// 伪极值在相等或含 NaN 时返回第一操作数。
#derive(Eq)
pub(all) enum VectorBinaryOp {
  VecAdd
  VecSub
  VecMul
  VecDiv
  VecAnd
  VecOr
  VecXor
  VecAndNot
  VecMinS
  VecMinU
  VecMaxS
  VecMaxU
  VecMinF
  VecMaxF
  VecPMinF
  VecPMaxF
}

/// 128 位向量一元运算族。
/// `VecNeg`/`VecAbs` 在整数形状为按通道位宽取负/绝对值，在浮点形状为清除符号位/翻转符号位。
#derive(Eq)
pub(all) enum VectorUnaryOp {
  VecNeg
  VecAbs
  VecNot
}

/// 128 位向量按通道立即数移位运算族。
#derive(Eq)
pub(all) enum VectorShiftOp {
  VecShl
  VecShrS
  VecShrU
}

/// 128 位向量比较运算族，整数形状区分有符号/无符号，浮点形状按 IEEE-754 谓词语义返回通道全一/全零掩码。
#derive(Eq)
pub(all) enum VectorCompareOp {
  VecEq
  VecNe
  VecLtS
  VecLeS
  VecGtS
  VecGeS
  VecLtU
  VecLeU
  VecGtU
  VecGeU
  VecLt
  VecLe
  VecGt
  VecGe
}

/// 128 位向量规约运算族。
/// `VecAnyTrue`/`VecAllTrue` 结果为布尔；`VecBitmask` 结果为有符号整数32。
/// `V128Bits` 的 `VecAllTrue`/`VecBitmask` 按 16 个 8 位字节通道解释。
#derive(Eq)
pub(all) enum VectorReduceOp {
  VecAnyTrue
  VecAllTrue
  VecBitmask
}

/// 构造控制流目标。
pub fn branch_target(block : BlockId, args : Array[ValueId]) -> BranchTarget {
  { block, args }
}

/// 构造多路跳转分支。
pub fn switch_case(tag : Int, block : BlockId, args : Array[ValueId]) -> SwitchCase {
  { tag, target: { block, args } }
}

/// 源位置。
pub(all) struct SourcePos {
  line : Int
  col : Int
}

/// 指令种类。
pub(all) enum InstrKind {
  // 常量、全局与槽位
  ConstInt(result~ : ValueId, value~ : Int64)
  ConstFloat(result~ : ValueId, value~ : Double)
  ConstBool(result~ : ValueId, value~ : Bool)
  ConstChar(result~ : ValueId, value~ : Int)
  ConstText(result~ : ValueId, index~ : ConstantId)
  ConstBytes(result~ : ValueId, index~ : ConstantId)
  ConstTable(result~ : ValueId, index~ : ConstantId)
  GetGlobal(result~ : ValueId, global~ : GlobalId)
  SetGlobal(global~ : GlobalId, value~ : ValueId)
  GlobalAddr(result~ : ValueId, global~ : GlobalId)
  SlotRead(result~ : ValueId, slot~ : SlotId)
  SlotWrite(slot~ : SlotId, value~ : ValueId)
  SlotAddr(result~ : ValueId, slot~ : SlotId)
  FuncAddr(result~ : ValueId, func~ : FunctionId)
  // 整数、布尔与浮点
  IntBin(op~ : IntBinOp, result~ : ValueId, lhs~ : ValueId, rhs~ : ValueId)
  IntNeg(result~ : ValueId, src~ : ValueId)
  IntCmp(pred~ : Pred, result~ : ValueId, lhs~ : ValueId, rhs~ : ValueId)
  Convert(op~ : ConvertOp, result~ : ValueId, src~ : ValueId)
  BoolNot(result~ : ValueId, src~ : ValueId)
  BoolBin(op~ : BoolBinOp, result~ : ValueId, lhs~ : ValueId, rhs~ : ValueId)
  FloatBin(op~ : FloatBinOp, result~ : ValueId, lhs~ : ValueId, rhs~ : ValueId)
  FloatNeg(result~ : ValueId, src~ : ValueId)
  FloatCmp(pred~ : Pred, result~ : ValueId, lhs~ : ValueId, rhs~ : ValueId)
  VectorMake(result~ : ValueId, low~ : ValueId, high~ : ValueId)
  VectorSplat(result~ : ValueId, value~ : ValueId, shape~ : VecShape)
  VectorHalfExtract(result~ : ValueId, vector~ : ValueId, half~ : VectorHalf)
  VectorBinary(
    op~ : VectorBinaryOp,
    result~ : ValueId,
    lhs~ : ValueId,
    rhs~ : ValueId,
    shape~ : VecShape,
  )
  VectorUnary(
    op~ : VectorUnaryOp,
    result~ : ValueId,
    src~ : ValueId,
    shape~ : VecShape,
  )
  VectorShift(
    op~ : VectorShiftOp,
    result~ : ValueId,
    src~ : ValueId,
    amount~ : Int,
    shape~ : VecShape,
  )
  VectorCompare(
    op~ : VectorCompareOp,
    result~ : ValueId,
    lhs~ : ValueId,
    rhs~ : ValueId,
    shape~ : VecShape,
  )
  VectorReduce(
    op~ : VectorReduceOp,
    result~ : ValueId,
    src~ : ValueId,
    shape~ : VecShape,
  )
  VectorExtractLane(
    result~ : ValueId,
    vector~ : ValueId,
    shape~ : VecShape,
    lane~ : Int,
    signed~ : Bool,
  )
  VectorReplaceLane(
    result~ : ValueId,
    vector~ : ValueId,
    value~ : ValueId,
    shape~ : VecShape,
    lane~ : Int,
  )
  VectorLoad(result~ : ValueId, addr~ : ValueId, shape~ : VecShape)
  VectorStore(addr~ : ValueId, vector~ : ValueId, shape~ : VecShape)
  RefIsNull(result~ : ValueId, value~ : ValueId)
  RefNonNull(result~ : ValueId, value~ : ValueId)
  PtrOffset(result~ : ValueId, ptr~ : ValueId, offset~ : ValueId)
  // 内存
  MemLoad(result~ : ValueId, addr~ : ValueId, width~ : MemWidth, signed~ : Bool)
  MemStore(addr~ : ValueId, value~ : ValueId, width~ : MemWidth)
  MemCopy(dst~ : ValueId, src~ : ValueId, len~ : ValueId)
  MemZero(dst~ : ValueId, len~ : ValueId)
  AddrOf(result~ : ValueId, slot~ : SlotId)
  Deref(result~ : ValueId, ptr~ : ValueId)
  // 聚合与文本
  Alloc(result~ : ValueId, type_id~ : TypeId)
  ObjectTypeId(result~ : ValueId, object~ : ValueId)
  StructNew(result~ : ValueId, type_id~ : TypeId, fields~ : Array[ValueId])
  StructGet(result~ : ValueId, object~ : ValueId, field~ : Int)
  StructSet(object~ : ValueId, field~ : Int, value~ : ValueId)
  ArrayNew(result~ : ValueId, len~ : ValueId)
  ArrayGet(result~ : ValueId, array~ : ValueId, index~ : ValueId)
  ArraySet(array~ : ValueId, index~ : ValueId, value~ : ValueId)
  ArrayLen(result~ : ValueId, array~ : ValueId)
  ArrayGrow(array~ : ValueId, capacity~ : ValueId)
  FixedArrayNew(result~ : ValueId, len~ : ValueId)
  FixedArrayGet(result~ : ValueId, array~ : ValueId, index~ : ValueId)
  FixedArraySet(array~ : ValueId, index~ : ValueId, value~ : ValueId)
  FixedArrayLen(result~ : ValueId, array~ : ValueId)
  StringNew(result~ : ValueId, len~ : ValueId)
  TextLen(result~ : ValueId, text~ : ValueId)
  TextCodeUnitAt(result~ : ValueId, text~ : ValueId, index~ : ValueId)
  TextConcat(result~ : ValueId, left~ : ValueId, right~ : ValueId)
  TextSlice(result~ : ValueId, text~ : ValueId, start~ : ValueId, len~ : ValueId)
  BytesNew(result~ : ValueId, len~ : ValueId)
  BytesLen(result~ : ValueId, bytes~ : ValueId)
  BytesByteAt(result~ : ValueId, bytes~ : ValueId, index~ : ValueId)
  TableNew(result~ : ValueId, len~ : ValueId)
  TableGet(result~ : ValueId, table~ : ValueId, key~ : ValueId)
  TableContains(result~ : ValueId, table~ : ValueId, key~ : ValueId)
  MapNew(result~ : ValueId, capacity~ : ValueId)
  MapGet(result~ : ValueId, map~ : ValueId, key~ : ValueId)
  MapSet(map~ : ValueId, key~ : ValueId, value~ : ValueId)
  MapRemove(map~ : ValueId, key~ : ValueId)
  MapLen(result~ : ValueId, map~ : ValueId)
  MapIter(result~ : ValueId, map~ : ValueId)
  TupleNew(result~ : ValueId, elems~ : Array[ValueId])
  TupleGet(result~ : ValueId, tuple~ : ValueId, index~ : Int)
  TupleLen(result~ : ValueId, tuple~ : ValueId)
  // 枚举、错误与函数值
  EnumNew(result~ : ValueId, type_id~ : TypeId, tag~ : Int, payload~ : Array[ValueId])
  EnumTag(result~ : ValueId, value~ : ValueId)
  EnumPayload(result~ : ValueId, value~ : ValueId, index~ : Int)
  EnumPayloadSet(object~ : ValueId, index~ : Int, value~ : ValueId)
  ErrorNew(
    result~ : ValueId,
    type_id~ : TypeId,
    code~ : ValueId,
    message~ : ValueId,
    payload~ : ValueId,
  )
  ErrorTypeId(result~ : ValueId, error~ : ValueId)
  ErrorCode(result~ : ValueId, error~ : ValueId)
  ErrorMessage(result~ : ValueId, error~ : ValueId)
  ErrorPayload(result~ : ValueId, error~ : ValueId)
  RefCellNew(result~ : ValueId, value~ : ValueId)
  RefCellGet(result~ : ValueId, cell~ : ValueId)
  RefCellSet(cell~ : ValueId, value~ : ValueId)
  ClosureNew(result~ : ValueId, func~ : FunctionId, env~ : ValueId)
  ClosureEntry(result~ : ValueId, closure~ : ValueId)
  ClosureEnv(result~ : ValueId, closure~ : ValueId)
  Call(result~ : ValueId?, func~ : FunctionId, args~ : Array[ValueId])
  CallIndirect(result~ : ValueId?, callee~ : ValueId, args~ : Array[ValueId])
  TailCall(func~ : FunctionId, args~ : Array[ValueId])
  CallExternal(result~ : ValueId?, external~ : ExternalId, args~ : Array[ValueId])
  Syscall(result~ : ValueId?, number~ : ValueId, args~ : Array[ValueId])
  PlatformPrim(
    result~ : ValueId?,
    intrinsic~ : PlatformPrimitive,
    target~ : FunctionId,
    args~ : Array[ValueId],
  )
  // 控制流
  Jump(target~ : BranchTarget)
  CondJump(cond~ : ValueId, then_target~ : BranchTarget, else_target~ : BranchTarget)
  Switch(scrutinee~ : ValueId, cases~ : Array[SwitchCase])
  Return(value~ : ValueId?)
  CallFallible(result~ : ValueId, func~ : FunctionId, args~ : Array[ValueId])
  BranchError(error~ : ValueId, ok_block~ : BlockId, err_block~ : BlockId)
  NewErrorResult(result~ : ValueId, ok~ : ValueId, error~ : ValueId)
  UnwrapNormal(result~ : ValueId, error_result~ : ValueId)
  GetError(result~ : ValueId, error_result~ : ValueId)
  Raise(error~ : ValueId)
  ReturnError(value~ : ValueId)
  Unreachable
  // 引用计数与根协议
  RefInc(value~ : ValueId)
  RefDec(value~ : ValueId)
  RefReplace(slot~ : SlotId, value~ : ValueId)
  Safepoint(kind~ : SafepointKind, live_slots~ : Array[SlotId])
  RootPush(value~ : ValueId)
  RootPop(value~ : ValueId)
  MemBarrier
  /// 端口读：从 I/O 端口读取指定宽度值到结果槽；仅 x86 目标可发射真实指令。
  PortRead(result~ : ValueId, port~ : ValueId, width~ : MemWidth)
  /// 端口写：把指定宽度值写入 I/O 端口；仅 x86 目标可发射真实指令。
  PortWrite(port~ : ValueId, value~ : ValueId, width~ : MemWidth)
  CleanupPush(action~ : CleanupId)
  CleanupPop
  CleanupExitTo(depth~ : Int)
}

/// 一条中间表示指令。
pub(all) struct Instr {
  kind : InstrKind
  pos : SourcePos
}
