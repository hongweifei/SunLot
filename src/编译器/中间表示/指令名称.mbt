pub fn is_terminator(op : Opcode) -> Bool {
  match op {
    Jump | CondJump | Switch | Return | Raise | ReturnError | Unreachable
    | BranchError => true
    _ => false
  }
}

/// 判断指令是否可能产生副作用或触发陷阱。
pub fn has_side_effect(op : Opcode) -> Bool {
  match op {
    ConstInt | ConstFloat | ConstBool | ConstChar | ConstText | ConstBytes
    | ConstTable | SlotRead | SlotAddr | FuncAddr | GlobalAddr | IntAdd | IntSub
    | IntMul | IntAnd | IntOr | IntXor | IntShl | IntShr | IntNeg | IntCmp
    | IntTrunc | IntExtend | IntZext | IntCast | BoolNot | BoolAnd | BoolOr
    | FloatAdd | FloatSub | FloatMul | FloatDiv | FloatNeg | FloatCmp
    | FloatToInt | IntToFloat | FloatCast | Bitcast | RefIsNull | RefNonNull | RefToPtr
    | PtrToRef | PtrOffset | PtrToInt | IntToPtr | StructGet | ArrayLen
    | FixedArrayLen | TextLen | TextCodeUnitAt | BytesLen | BytesByteAt
    | TupleLen | EnumTag | EnumPayload | ErrorTypeId | ErrorMessage
    | ErrorPayload | ClosureEntry | ClosureEnv | ObjectTypeId => false
    _ => true
  }
}

/// 判断指令是否为可安全删除的纯计算；除、余与可能触发陷阱的转换归入可观察运算。
pub fn is_pure_deletable(op : Opcode) -> Bool {
  match op {
    ConstInt | ConstFloat | ConstBool | ConstChar | ConstText | ConstBytes
    | ConstTable | SlotRead | SlotAddr | FuncAddr | GlobalAddr | IntAdd | IntSub
    | IntMul | IntAnd | IntOr | IntXor | IntShl | IntShr | IntNeg | IntCmp
    | IntTrunc | IntExtend | IntZext | IntCast | BoolNot | BoolAnd | BoolOr
    | FloatAdd | FloatSub | FloatMul | FloatDiv | FloatNeg | FloatCmp
    | FloatCast | Bitcast | RefIsNull | RefNonNull | RefToPtr | PtrToRef | PtrOffset
    | PtrToInt | IntToPtr | StructGet | ArrayLen | FixedArrayLen | TextLen
    | TextCodeUnitAt | BytesLen | BytesByteAt | TupleLen | EnumTag
    | EnumPayload | ErrorTypeId | ErrorMessage | ErrorPayload | ClosureEntry
    | ClosureEnv | ObjectTypeId => true
    _ => false
  }
}

/// 判断指令是否读取或写入内存。
pub fn touches_memory(op : Opcode) -> Bool {
  match op {
    MemLoad | MemStore | MemCopy | MemZero | Deref | AddrOf | SlotRead
    | SlotWrite | SlotAddr | GetGlobal | SetGlobal | GlobalAddr | RefReplace
    | RefInc | RefDec | RootPush | RootPop | MemBarrier => true
    _ => false
  }
}

/// 判断操作码是否属于比较类指令。
pub fn is_compare(op : Opcode) -> Bool {
  match op {
    IntCmp | FloatCmp => true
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

/// 返回操作码的中文名称。
pub fn opcode_name(op : Opcode) -> String {
  match op {
    ConstInt => "常数.整数"
    ConstFloat => "常数.浮点"
    ConstBool => "常数.布尔"
    ConstChar => "常数.字符"
    ConstText => "常数.文本"
    ConstBytes => "常数.字节串"
    ConstTable => "常数.表"
    GetGlobal => "取全局"
    SetGlobal => "置全局"
    GlobalAddr => "全局地址"
    SlotRead => "槽读取"
    SlotWrite => "槽写入"
    SlotAddr => "槽地址"
    FuncAddr => "函数地址"
    IntAdd => "整数加"
    IntSub => "整数减"
    IntMul => "整数乘"
    IntDiv => "整数除"
    IntRem => "整数余"
    IntNeg => "整数取负"
    IntAnd => "整数位与"
    IntOr => "整数位或"
    IntXor => "整数位异或"
    IntShl => "整数移位左"
    IntShr => "整数移位右"
    IntCmp => "整数比较"
    IntTrunc => "整数截断"
    IntExtend => "整数扩展"
    IntZext => "整数零扩展"
    IntCast => "整数位宽转换"
    BoolNot => "逻辑非"
    BoolAnd => "逻辑与"
    BoolOr => "逻辑或"
    FloatAdd => "浮点加"
    FloatSub => "浮点减"
    FloatMul => "浮点乘"
    FloatDiv => "浮点除"
    FloatNeg => "浮点取负"
    FloatCmp => "浮点比较"
    FloatToInt => "浮点到整数"
    IntToFloat => "整数到浮点"
    FloatCast => "浮点精度转换"
    Bitcast => "位重解释"
    RefIsNull => "引用为空"
    RefNonNull => "引用非空"
    RefToPtr => "引用转原始指针"
    PtrToRef => "原始指针转引用"
    PtrOffset => "原始指针偏移"
    PtrToInt => "原始指针转整数"
    IntToPtr => "整数转原始指针"
    MemLoad => "内存装载"
    MemStore => "内存存储"
    MemCopy => "内存复制"
    MemZero => "内存清零"
    AddrOf => "取地址"
    Deref => "解引用"
    Alloc => "分配"
    ObjectTypeId => "对象类型标识"
    StructNew => "新建结构"
    StructGet => "结构取字段"
    StructSet => "结构置字段"
    ArrayNew => "新建数组"
    ArrayGet => "数组取"
    ArraySet => "数组置"
    ArrayLen => "数组长度"
    ArrayGrow => "数组扩容"
    FixedArrayNew => "新建定长数组"
    FixedArrayGet => "定长数组取"
    FixedArraySet => "定长数组置"
    FixedArrayLen => "定长数组长度"
    StringNew => "新建字符串"
    TextLen => "文本长度"
    TextCodeUnitAt => "文本取码元"
    TextConcat => "文本连接"
    TextSlice => "文本切片"
    BytesNew => "新建字节串"
    BytesLen => "字节串长度"
    BytesByteAt => "字节串取字节"
    TableNew => "新建表"
    TableGet => "表取"
    TableContains => "表包含"
    MapNew => "新建映射"
    MapGet => "映射取"
    MapSet => "映射置"
    MapRemove => "映射删除"
    MapLen => "映射长度"
    MapIter => "映射迭代"
    TupleNew => "新建元组"
    TupleGet => "元组取"
    TupleLen => "元组长度"
    EnumNew => "新建枚举"
    EnumTag => "枚举判别子"
    EnumPayload => "枚举载荷"
    EnumPayloadSet => "枚举置载荷"
    ErrorNew => "新建错误"
    ErrorTypeId => "错误类型标识"
    ErrorMessage => "错误消息"
    ErrorPayload => "错误载荷"
    ClosureNew => "新建值函数"
    ClosureEntry => "值函数入口"
    ClosureEnv => "值函数环境"
    Call => "调用"
    CallIndirect => "调用值函数"
    TailCall => "尾调用"
    CallExternal => "调用外部"
    Syscall => "系统调用"
    PlatformPrim => "平台原语"
    Jump => "跳转"
    CondJump => "条件跳转"
    Switch => "多路跳转"
    Return => "返回"
    CallFallible => "调用可错"
    BranchError => "分支错误"
    NewErrorResult => "新建错误结果"
    UnwrapNormal => "拆正常结果"
    GetError => "取错误值"
    Raise => "抛出"
    ReturnError => "返回错误"
    Unreachable => "不可达"
    RefInc => "引用增加"
    RefDec => "引用减少"
    RefReplace => "引用替换"
    Safepoint => "安全点"
    RootPush => "根临时压入"
    RootPop => "根临时弹出"
    MemBarrier => "内存屏障"
    CleanupPush => "清理压入"
    CleanupPop => "清理弹出"
    CleanupExitTo => "清理退至"
  }
}

pub fn instr_addr_of(result : Int, slot : Int) -> Instr {
  { ..new_instr(AddrOf), result, slot }
}

pub fn instr_deref(result : Int, ptr : Int) -> Instr {
  { ..new_instr(Deref), result, operands: [ptr] }
}

pub fn instr_struct_new(result : Int, type_id : Int, fields : Array[Int]) -> Instr {
  { ..new_instr(StructNew), result, operands: fields, type_id }
}

pub fn instr_array_grow(arr : Int, capacity : Int) -> Instr {
  { ..new_instr(ArrayGrow), operands: [arr, capacity] }
}

pub fn instr_fixed_array_new(result : Int, len : Int) -> Instr {
  { ..new_instr(FixedArrayNew), result, operands: [len] }
}

pub fn instr_fixed_array_set(arr : Int, index : Int, value : Int) -> Instr {
  { ..new_instr(FixedArraySet), operands: [arr, index, value] }
}

pub fn instr_string_new(result : Int, len : Int) -> Instr {
  { ..new_instr(StringNew), result, operands: [len] }
}

pub fn instr_bytes_new(result : Int, len : Int) -> Instr {
  { ..new_instr(BytesNew), result, operands: [len] }
}

pub fn instr_bytes_byte_at(result : Int, bytes : Int, index : Int) -> Instr {
  { ..new_instr(BytesByteAt), result, operands: [bytes, index] }
}

pub fn instr_table_new(result : Int, len : Int) -> Instr {
  { ..new_instr(TableNew), result, operands: [len] }
}

pub fn instr_table_get(result : Int, table : Int, key : Int) -> Instr {
  { ..new_instr(TableGet), result, operands: [table, key] }
}

pub fn instr_table_contains(result : Int, table : Int, key : Int) -> Instr {
  { ..new_instr(TableContains), result, operands: [table, key] }
}

pub fn instr_map_new(result : Int, capacity : Int) -> Instr {
  { ..new_instr(MapNew), result, operands: [capacity] }
}

pub fn instr_map_get(result : Int, map : Int, key : Int) -> Instr {
  { ..new_instr(MapGet), result, operands: [map, key] }
}

pub fn instr_map_set(map : Int, key : Int, value : Int) -> Instr {
  { ..new_instr(MapSet), operands: [map, key, value] }
}

pub fn instr_map_remove(map : Int, key : Int) -> Instr {
  { ..new_instr(MapRemove), operands: [map, key] }
}

pub fn instr_map_len(result : Int, map : Int) -> Instr {
  { ..new_instr(MapLen), result, operands: [map] }
}

pub fn instr_map_iter(result : Int, map : Int) -> Instr {
  { ..new_instr(MapIter), result, operands: [map] }
}

pub fn instr_tuple_new(result : Int, elems : Array[Int]) -> Instr {
  { ..new_instr(TupleNew), result, operands: elems }
}

pub fn instr_tuple_get(result : Int, tuple : Int, index : Int) -> Instr {
  { ..new_instr(TupleGet), result, operands: [tuple], field_index: index }
}

pub fn instr_tuple_len(result : Int, tuple : Int) -> Instr {
  { ..new_instr(TupleLen), result, operands: [tuple] }
}

pub fn instr_error_type_id(result : Int, err : Int) -> Instr {
  { ..new_instr(ErrorTypeId), result, operands: [err] }
}

pub fn instr_error_message(result : Int, err : Int) -> Instr {
  { ..new_instr(ErrorMessage), result, operands: [err] }
}

pub fn instr_error_payload(result : Int, err : Int) -> Instr {
  { ..new_instr(ErrorPayload), result, operands: [err] }
}

pub fn instr_closure_new(result : Int, func : Int, env : Int) -> Instr {
  { ..new_instr(ClosureNew), result, operands: [env], func_index: func }
}

pub fn instr_closure_entry(result : Int, closure : Int) -> Instr {
  { ..new_instr(ClosureEntry), result, operands: [closure] }
}

pub fn instr_closure_env(result : Int, closure : Int) -> Instr {
  { ..new_instr(ClosureEnv), result, operands: [closure] }
}

pub fn instr_call_fallible(func : Int, args : Array[Int], result : Int) -> Instr {
  { ..new_instr(CallFallible), result, operands: args, func_index: func }
}

pub fn instr_new_error_result(result : Int, ok : Int, err : Int) -> Instr {
  { ..new_instr(NewErrorResult), result, operands: [ok, err] }
}

pub fn instr_unwrap_normal(result : Int, er : Int) -> Instr {
  { ..new_instr(UnwrapNormal), result, operands: [er] }
}

pub fn instr_get_error(result : Int, er : Int) -> Instr {
  { ..new_instr(GetError), result, operands: [er] }
}

pub fn instr_platform_prim(result : Int, name : String, args : Array[Int]) -> Instr {
  { ..new_instr(PlatformPrim), result, operands: args, name }
}
