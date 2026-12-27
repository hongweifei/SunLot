/// 指令分类与中文名称。

/// 判断指令是否为终止指令。
pub fn is_terminator(instr : Instr) -> Bool {
  match instr.kind {
    Jump(..) | CondJump(..) | Switch(..) | Return(..) | Raise(..)
    | ReturnError(..) | Unreachable | BranchError(..) => true
    _ => false
  }
}

/// 判断指令是否可能产生副作用或触发陷阱。
pub fn has_side_effect(instr : Instr) -> Bool {
  match instr.kind {
    ConstInt(..) | ConstFloat(..) | ConstBool(..) | ConstChar(..)
    | ConstText(..) | ConstBytes(..) | ConstTable(..) | SlotRead(..)
    | SlotAddr(..) | FuncAddr(..) | GlobalAddr(..) | IntNeg(..)
    | IntCmp(..) | BoolNot(..) | BoolBin(..) | FloatBin(..)
    | FloatNeg(..) | FloatCmp(..) | Convert(..) | VectorMake(..)
    | VectorSplat(..) | VectorHalfExtract(..) | VectorBinary(..)
    | VectorUnary(..) | VectorShift(..) | VectorCompare(..)
    | VectorReduce(..) | VectorExtractLane(..) | VectorReplaceLane(..)
    | RefCellGet(..)
    | RefIsNull(..) | RefNonNull(..) | PtrOffset(..) | StructGet(..)
    | ArrayLen(..) | FixedArrayLen(..) | TextLen(..)
    | TextCodeUnitAt(..) | BytesLen(..) | BytesByteAt(..)
    | TupleLen(..) | EnumTag(..) | EnumPayload(..) | ErrorTypeId(..)
    | ErrorCode(..) | ErrorMessage(..) | ErrorPayload(..) | ClosureEntry(..)
    | ClosureEnv(..) | ObjectTypeId(..) => false
    IntBin(op~, ..) => match op {
      IntDiv | IntRem => true
      _ => false
    }
    _ => true
  }
}

/// 判断指令是否为可安全删除的纯计算；除、余与可能触发陷阱的转换归入可观察运算。
pub fn is_pure_deletable(instr : Instr) -> Bool {
  match instr.kind {
    ConstInt(..) | ConstFloat(..) | ConstBool(..) | ConstChar(..)
    | ConstText(..) | ConstBytes(..) | ConstTable(..) | SlotRead(..)
    | SlotAddr(..) | FuncAddr(..) | GlobalAddr(..) | IntNeg(..)
    | IntCmp(..) | BoolNot(..) | BoolBin(..) | FloatBin(..)
    | FloatNeg(..) | FloatCmp(..) | VectorMake(..) | VectorSplat(..)
    | VectorHalfExtract(..) | VectorBinary(..) | VectorUnary(..)
    | VectorShift(..) | VectorCompare(..) | VectorReduce(..)
    | VectorExtractLane(..) | VectorReplaceLane(..)
    | RefCellGet(..) | RefIsNull(..)
    | RefNonNull(..) | PtrOffset(..) | StructGet(..) | ArrayLen(..)
    | FixedArrayLen(..) | TextLen(..) | TextCodeUnitAt(..)
    | BytesLen(..) | BytesByteAt(..) | TupleLen(..) | EnumTag(..)
    | EnumPayload(..) | ErrorTypeId(..) | ErrorCode(..)
    | ErrorMessage(..) | ErrorPayload(..) | ClosureEntry(..) | ClosureEnv(..)
    | ObjectTypeId(..) => true
    IntBin(op~, ..) => match op {
      IntDiv | IntRem => false
      _ => true
    }
    Convert(op~, ..) => match op {
      FloatToInt | IntToFloat => false
      _ => true
    }
    _ => false
  }
}

/// 判断指令是否读取或写入内存。
pub fn touches_memory(instr : Instr) -> Bool {
  match instr.kind {
    MemLoad(..) | MemStore(..) | MemCopy(..) | MemZero(..) | Deref(..)
    | AddrOf(..) | SlotRead(..) | SlotWrite(..) | SlotAddr(..)
    | GetGlobal(..) | SetGlobal(..) | GlobalAddr(..) | RefReplace(..)
    | RefCellGet(..) | RefCellSet(..)
    | RefInc(..) | RefDec(..) | RootPush(..) | RootPop(..)
    | VectorLoad(..) | VectorStore(..)
    | MemBarrier | PortRead(..) | PortWrite(..) => true
    _ => false
  }
}

/// 判断指令是否属于比较类指令。
pub fn is_compare(instr : Instr) -> Bool {
  match instr.kind {
    IntCmp(..) | FloatCmp(..) | VectorCompare(..) => true
    _ => false
  }
}

/// 返回比较谓词的中文名称。
pub fn pred_name(pred : Pred) -> String {
  match pred {
    PEqual => "等于"
    PNotEqual => "不等于"
    PLess => "小于"
    PLessEqual => "小于等于"
    PGreater => "大于"
    PGreaterEqual => "大于等于"
  }
}

/// 返回内存宽度的中文名称。
pub fn width_name(width : MemWidth) -> String {
  match width {
    W8 => "一字节"
    W16 => "二字节"
    W32 => "四字节"
    W64 => "八字节"
  }
}

/// 返回调用约定的中文名称。
pub fn conv_name(conv : CallConv) -> String {
  match conv {
    CInternal => "内部"
    CExternal => "外部"
    CSyscall => "系统调用"
  }
}

/// 返回整数二元运算符的中文名称。
pub fn int_bin_name(op : IntBinOp) -> String {
  match op {
    IntAdd => "整数加"
    IntSub => "整数减"
    IntMul => "整数乘"
    IntDiv => "整数除"
    IntRem => "整数余"
    IntAnd => "整数位与"
    IntOr => "整数位或"
    IntXor => "整数位异或"
    IntShl => "整数移位左"
    IntShr => "整数移位右"
  }
}

/// 返回布尔二元运算符的中文名称。
pub fn bool_bin_name(op : BoolBinOp) -> String {
  match op {
    BoolAnd => "逻辑与"
    BoolOr => "逻辑或"
  }
}

/// 返回浮点二元运算符的中文名称。
pub fn float_bin_name(op : FloatBinOp) -> String {
  match op {
    FloatAdd => "浮点加"
    FloatSub => "浮点减"
    FloatMul => "浮点乘"
    FloatDiv => "浮点除"
  }
}

/// 返回转换运算的中文名称。
pub fn convert_name(op : ConvertOp) -> String {
  match op {
    IntTrunc => "整数截断"
    IntExtend => "整数扩展"
    IntZext => "整数零扩展"
    IntCast => "整数位宽转换"
    FloatToInt => "浮点到整数"
    IntToFloat => "整数到浮点"
    FloatCast => "浮点精度转换"
    Bitcast => "位重解释"
    RefToPtr => "引用转原始指针"
    PtrToRef => "原始指针转引用"
    PtrToInt => "原始指针转整数"
    IntToPtr => "整数转原始指针"
  }
}

/// 返回指令种类的中文名称。
pub fn kind_name(kind : InstrKind) -> String {
  match kind {
    ConstInt(..) => "常数.整数"
    ConstFloat(..) => "常数.浮点"
    ConstBool(..) => "常数.布尔"
    ConstChar(..) => "常数.字符"
    ConstText(..) => "常数.文本"
    ConstBytes(..) => "常数.字节串"
    ConstTable(..) => "常数.表"
    GetGlobal(..) => "取全局"
    SetGlobal(..) => "置全局"
    GlobalAddr(..) => "全局地址"
    SlotRead(..) => "槽读取"
    SlotWrite(..) => "槽写入"
    SlotAddr(..) => "槽地址"
    FuncAddr(..) => "函数地址"
    IntBin(op~, ..) => int_bin_name(op)
    IntNeg(..) => "整数取负"
    IntCmp(..) => "整数比较"
    Convert(op~, ..) => convert_name(op)
    BoolNot(..) => "逻辑非"
    BoolBin(op~, ..) => bool_bin_name(op)
    FloatBin(op~, ..) => float_bin_name(op)
    FloatNeg(..) => "浮点取负"
    FloatCmp(..) => "浮点比较"
    VectorMake(..) => "向量构造"
    VectorSplat(..) => "向量广播"
    VectorHalfExtract(..) => "向量取半"
    VectorBinary(op~, ..) => vector_binary_name(op)
    VectorUnary(op~, ..) => vector_unary_name(op)
    VectorShift(op~, ..) => vector_shift_name(op)
    VectorCompare(op~, ..) => vector_compare_name(op)
    VectorReduce(op~, ..) => vector_reduce_name(op)
    VectorExtractLane(..) => "向量通道提取"
    VectorReplaceLane(..) => "向量通道替换"
    VectorLoad(..) => "向量装载"
    VectorStore(..) => "向量存储"
    RefIsNull(..) => "引用为空"
    RefNonNull(..) => "引用非空"
    PtrOffset(..) => "原始指针偏移"
    MemLoad(..) => "内存装载"
    MemStore(..) => "内存存储"
    MemCopy(..) => "内存复制"
    MemZero(..) => "内存清零"
    AddrOf(..) => "取地址"
    Deref(..) => "解引用"
    Alloc(..) => "分配"
    ObjectTypeId(..) => "对象类型标识"
    StructNew(..) => "新建结构"
    StructGet(..) => "结构取字段"
    StructSet(..) => "结构置字段"
    ArrayNew(..) => "新建数组"
    ArrayGet(..) => "数组取"
    ArraySet(..) => "数组置"
    ArrayLen(..) => "数组长度"
    ArrayGrow(..) => "数组扩容"
    FixedArrayNew(..) => "新建定长数组"
    FixedArrayGet(..) => "定长数组取"
    FixedArraySet(..) => "定长数组置"
    FixedArrayLen(..) => "定长数组长度"
    StringNew(..) => "新建字符串"
    TextLen(..) => "文本长度"
    TextCodeUnitAt(..) => "文本取码元"
    TextConcat(..) => "文本连接"
    TextSlice(..) => "文本切片"
    BytesNew(..) => "新建字节串"
    BytesLen(..) => "字节串长度"
    BytesByteAt(..) => "字节串取字节"
    TableNew(..) => "新建表"
    TableGet(..) => "表取"
    TableContains(..) => "表包含"
    MapNew(..) => "新建映射"
    MapGet(..) => "映射取"
    MapSet(..) => "映射置"
    MapRemove(..) => "映射删除"
    MapLen(..) => "映射长度"
    MapIter(..) => "映射迭代"
    TupleNew(..) => "新建元组"
    TupleGet(..) => "元组取"
    TupleLen(..) => "元组长度"
    EnumNew(..) => "新建枚举"
    EnumTag(..) => "枚举判别子"
    EnumPayload(..) => "枚举载荷"
    EnumPayloadSet(..) => "枚举置载荷"
    ErrorNew(..) => "新建错误"
    ErrorTypeId(..) => "错误类型标识"
    ErrorCode(..) => "错误代码"
    ErrorMessage(..) => "错误消息"
    ErrorPayload(..) => "错误载荷"
    RefCellNew(..) => "新建引用单元"
    RefCellGet(..) => "读取引用单元"
    RefCellSet(..) => "写入引用单元"
    ClosureNew(..) => "新建值函数"
    ClosureEntry(..) => "值函数入口"
    ClosureEnv(..) => "值函数环境"
    Call(..) => "调用"
    CallIndirect(..) => "调用值函数"
    TailCall(..) => "尾调用"
    CallExternal(..) => "调用外部"
    Syscall(..) => "系统调用"
    PlatformPrim(..) => "平台原语"
    Jump(..) => "跳转"
    CondJump(..) => "条件跳转"
    Switch(..) => "多路跳转"
    Return(..) => "返回"
    CallFallible(..) => "调用可错"
    BranchError(..) => "分支错误"
    NewErrorResult(..) => "新建错误结果"
    UnwrapNormal(..) => "拆正常结果"
    GetError(..) => "取错误值"
    Raise(..) => "抛出"
    ReturnError(..) => "返回错误"
    Unreachable => "不可达"
    RefInc(..) => "引用增加"
    RefDec(..) => "引用减少"
    RefReplace(..) => "引用替换"
    Safepoint(..) => "安全点"
    RootPush(..) => "根临时压入"
    RootPop(..) => "根临时弹出"
    MemBarrier => "内存屏障"
    PortRead(..) => "端口读"
    PortWrite(..) => "端口写"
    CleanupPush(..) => "清理压入"
    CleanupPop => "清理弹出"
    CleanupExitTo(..) => "清理退至"
  }
}
