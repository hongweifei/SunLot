/// SunLot 中间表示指令模型。
///
/// 指令由种类与源位置组成；每种指令只在种类载荷中携带该语义所需的
/// 结果值、操作数、立即数、类型或模块表索引、目标块及其块实参。
/// 重复的运算模式使用小型算子枚举分组，使非法字段组合无法表示。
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
  block : Int
  args : Array[Int]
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

/// 构造控制流目标。
pub fn branch_target(block : Int, args : Array[Int]) -> BranchTarget {
  { block, args }
}

/// 构造多路跳转分支。
pub fn switch_case(tag : Int, block : Int, args : Array[Int]) -> SwitchCase {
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
  ConstInt(result~ : Int, value~ : Int64)
  ConstFloat(result~ : Int, value~ : Double)
  ConstBool(result~ : Int, value~ : Bool)
  ConstChar(result~ : Int, value~ : Int)
  ConstText(result~ : Int, index~ : Int)
  ConstBytes(result~ : Int, index~ : Int)
  ConstTable(result~ : Int, index~ : Int)
  GetGlobal(result~ : Int, global~ : Int)
  SetGlobal(global~ : Int, value~ : Int)
  GlobalAddr(result~ : Int, global~ : Int)
  SlotRead(result~ : Int, slot~ : Int)
  SlotWrite(slot~ : Int, value~ : Int)
  SlotAddr(result~ : Int, slot~ : Int)
  FuncAddr(result~ : Int, func~ : Int)
  // 整数、布尔与浮点
  IntBin(op~ : IntBinOp, result~ : Int, lhs~ : Int, rhs~ : Int)
  IntNeg(result~ : Int, src~ : Int)
  IntCmp(pred~ : Pred, result~ : Int, lhs~ : Int, rhs~ : Int)
  Convert(op~ : ConvertOp, result~ : Int, src~ : Int)
  BoolNot(result~ : Int, src~ : Int)
  BoolBin(op~ : BoolBinOp, result~ : Int, lhs~ : Int, rhs~ : Int)
  FloatBin(op~ : FloatBinOp, result~ : Int, lhs~ : Int, rhs~ : Int)
  FloatNeg(result~ : Int, src~ : Int)
  FloatCmp(pred~ : Pred, result~ : Int, lhs~ : Int, rhs~ : Int)
  VectorMake(result~ : Int, low~ : Int, high~ : Int)
  VectorSplat(result~ : Int, value~ : Int, shape~ : VecShape)
  VectorHalfExtract(result~ : Int, vector~ : Int, half~ : VectorHalf)
  RefIsNull(result~ : Int, value~ : Int)
  RefNonNull(result~ : Int, value~ : Int)
  PtrOffset(result~ : Int, ptr~ : Int, offset~ : Int)
  // 内存
  MemLoad(result~ : Int, addr~ : Int, width~ : MemWidth, signed~ : Bool)
  MemStore(addr~ : Int, value~ : Int, width~ : MemWidth)
  MemCopy(dst~ : Int, src~ : Int, len~ : Int)
  MemZero(dst~ : Int, len~ : Int)
  AddrOf(result~ : Int, slot~ : Int)
  Deref(result~ : Int, ptr~ : Int)
  // 聚合与文本
  Alloc(result~ : Int, type_id~ : TypeId)
  ObjectTypeId(result~ : Int, object~ : Int)
  StructNew(result~ : Int, type_id~ : TypeId, fields~ : Array[Int])
  StructGet(result~ : Int, object~ : Int, field~ : Int)
  StructSet(object~ : Int, field~ : Int, value~ : Int)
  ArrayNew(result~ : Int, len~ : Int)
  ArrayGet(result~ : Int, array~ : Int, index~ : Int)
  ArraySet(array~ : Int, index~ : Int, value~ : Int)
  ArrayLen(result~ : Int, array~ : Int)
  ArrayGrow(array~ : Int, capacity~ : Int)
  FixedArrayNew(result~ : Int, len~ : Int)
  FixedArrayGet(result~ : Int, array~ : Int, index~ : Int)
  FixedArraySet(array~ : Int, index~ : Int, value~ : Int)
  FixedArrayLen(result~ : Int, array~ : Int)
  StringNew(result~ : Int, len~ : Int)
  TextLen(result~ : Int, text~ : Int)
  TextCodeUnitAt(result~ : Int, text~ : Int, index~ : Int)
  TextConcat(result~ : Int, left~ : Int, right~ : Int)
  TextSlice(result~ : Int, text~ : Int, start~ : Int, len~ : Int)
  BytesNew(result~ : Int, len~ : Int)
  BytesLen(result~ : Int, bytes~ : Int)
  BytesByteAt(result~ : Int, bytes~ : Int, index~ : Int)
  TableNew(result~ : Int, len~ : Int)
  TableGet(result~ : Int, table~ : Int, key~ : Int)
  TableContains(result~ : Int, table~ : Int, key~ : Int)
  MapNew(result~ : Int, capacity~ : Int)
  MapGet(result~ : Int, map~ : Int, key~ : Int)
  MapSet(map~ : Int, key~ : Int, value~ : Int)
  MapRemove(map~ : Int, key~ : Int)
  MapLen(result~ : Int, map~ : Int)
  MapIter(result~ : Int, map~ : Int)
  TupleNew(result~ : Int, elems~ : Array[Int])
  TupleGet(result~ : Int, tuple~ : Int, index~ : Int)
  TupleLen(result~ : Int, tuple~ : Int)
  // 枚举、错误与函数值
  EnumNew(result~ : Int, type_id~ : TypeId, tag~ : Int, payload~ : Array[Int])
  EnumTag(result~ : Int, value~ : Int)
  EnumPayload(result~ : Int, value~ : Int, index~ : Int)
  EnumPayloadSet(object~ : Int, index~ : Int, value~ : Int)
  ErrorNew(result~ : Int, code~ : Int, message~ : Int, payload~ : Int)
  ErrorTypeId(result~ : Int, error~ : Int)
  ErrorMessage(result~ : Int, error~ : Int)
  ErrorPayload(result~ : Int, error~ : Int)
  RefCellNew(result~ : Int, value~ : Int)
  RefCellGet(result~ : Int, cell~ : Int)
  RefCellSet(cell~ : Int, value~ : Int)
  ClosureNew(result~ : Int, func~ : Int, env~ : Int)
  ClosureEntry(result~ : Int, closure~ : Int)
  ClosureEnv(result~ : Int, closure~ : Int)
  Call(result~ : Int?, func~ : Int, args~ : Array[Int])
  CallIndirect(result~ : Int?, callee~ : Int, args~ : Array[Int])
  TailCall(func~ : Int, args~ : Array[Int])
  CallExternal(result~ : Int?, external~ : Int, args~ : Array[Int])
  Syscall(result~ : Int?, number~ : Int, args~ : Array[Int])
  PlatformPrim(result~ : Int?, name~ : String, args~ : Array[Int])
  // 控制流
  Jump(target~ : BranchTarget)
  CondJump(cond~ : Int, then_target~ : BranchTarget, else_target~ : BranchTarget)
  Switch(scrutinee~ : Int, cases~ : Array[SwitchCase])
  Return(value~ : Int?)
  CallFallible(result~ : Int, func~ : Int, args~ : Array[Int])
  BranchError(error~ : Int, ok_block~ : Int, err_block~ : Int)
  NewErrorResult(result~ : Int, ok~ : Int, error~ : Int)
  UnwrapNormal(result~ : Int, error_result~ : Int)
  GetError(result~ : Int, error_result~ : Int)
  Raise(error~ : Int)
  ReturnError(value~ : Int)
  Unreachable
  // 引用计数与根协议
  RefInc(value~ : Int)
  RefDec(value~ : Int)
  RefReplace(slot~ : Int, value~ : Int)
  Safepoint(kind~ : String, live_slots~ : Array[Int])
  RootPush(value~ : Int)
  RootPop(value~ : Int)
  MemBarrier
  CleanupPush(action~ : Int)
  CleanupPop
  CleanupExitTo(depth~ : Int)
}

/// 一条中间表示指令。
pub(all) struct Instr {
  kind : InstrKind
  pos : SourcePos
}

/// 构造带默认源位置的指令。
fn instr_of(kind : InstrKind) -> Instr {
  { kind, pos: { line: 0, col: 0 } }
}

/// 将结果编号转换为可选结果；负编号表示无结果。
fn optional_result_id(result : Int) -> Int? {
  if result < 0 {
    None
  } else {
    Some(result)
  }
}
