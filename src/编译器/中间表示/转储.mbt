/// SunLot 中间表示文本转储。
///
/// 转储用于调试、测试与实现规范，格式采用中文名称与显式编号。
/// 输出仅依赖模块数据与数组顺序，不依赖散列表遍历，因而确定且可重复。

fn escape_text(text : String) -> String {
  let mut out = "\""
  for i in 0..<text.length() {
    let unit = text.at(i).to_int()
    if unit == 34 {
      out = out + "\\\""
    } else if unit == 92 {
      out = out + "\\\\"
    } else if unit == 10 {
      out = out + "\\n"
    } else if unit == 13 {
      out = out + "\\r"
    } else if unit == 9 {
      out = out + "\\t"
    } else if unit >= 32 && unit < 127 {
      out = out + unit.unsafe_to_char().to_string()
    } else if unit >= 0x4E00 && unit <= 0x9FFF {
      out = out + unit.unsafe_to_char().to_string()
    } else {
      out = out + "\\u" + unit.to_string()
    }
  }
  out + "\""
}

fn dump_value_list(values : Array[ValueId]) -> String {
  let mut out = "["
  for i, v in values {
    if i > 0 {
      out = out + ","
    }
    out = out + "%" + v.to_int().to_string()
  }
  out + "]"
}

fn dump_slot_list(values : Array[SlotId]) -> String {
  let mut out = "["
  for i, v in values {
    if i > 0 {
      out = out + ","
    }
    out = out + v.to_int().to_string()
  }
  out + "]"
}

fn dump_function_id_list(values : Array[FunctionId]) -> String {
  let mut out = "["
  for i, v in values {
    if i > 0 {
      out = out + ","
    }
    out = out + v.to_int().to_string()
  }
  out + "]"
}

fn dump_type_id_list(ids : Array[TypeId]) -> String {
  let mut out = "["
  for i, id in ids {
    if i > 0 {
      out = out + ","
    }
    out = out + id.to_int().to_string()
  }
  out + "]"
}

fn dump_bool_list(values : Array[Bool]) -> String {
  let mut out = "["
  for i, v in values {
    if i > 0 {
      out = out + ","
    }
    out = out + (if v { "真" } else { "假" })
  }
  out + "]"
}

/// 转储类型；与 `ty_name` 一致，同时保留函数类型与错误结果中的错误类型编号。
fn dump_ty(ty : Ty) -> String {
  match ty {
    TVector(shape) => "向量[" + vec_shape_name(shape) + "]"
    TRefCell(inner) => "引用单元[" + dump_ty(inner) + "]"
    TOption(inner) => "可选[" + dump_ty(inner) + "]"
    TArrayView(elem, ViewReadOnly) => "表视图[" + dump_ty(elem) + "]"
    TArrayView(elem, ViewMutable) => "可变表视图[" + dump_ty(elem) + "]"
    TStringView => "文本视图"
    TBytesView => "字节视图"
    TArray(elem) => "数组[" + dump_ty(elem) + "]"
    TFixedArray(elem, len) =>
      "定长数组[" + dump_ty(elem) + "," + len.to_string() + "]"
    TTable(k, v) => "表[" + dump_ty(k) + "," + dump_ty(v) + "]"
    TMap(k, v) => "映射[" + dump_ty(k) + "," + dump_ty(v) + "]"
    TTuple(items) => "元组[" + dump_ty_list(items) + "]"
    TFunc(params, ret, errors) =>
      "函数[" + dump_ty_list(params) + "]->" + dump_ty(ret) + " 错误" +
      dump_type_id_list(errors)
    TErrorResult(ok, errors) =>
      "错误结果[" + dump_ty(ok) + " 错误" + dump_type_id_list(errors) + "]"
    _ => ty_name(ty)
  }
}

fn dump_ty_list(items : Array[Ty]) -> String {
  let mut out = ""
  for i, item in items {
    if i > 0 {
      out = out + ","
    }
    out = out + dump_ty(item)
  }
  out
}

fn hex_digit(value : Int) -> String {
  let digit = value % 16
  let code = if digit < 10 { 48 + digit } else { 55 + digit }
  code.unsafe_to_char().to_string()
}

fn dump_bytes_hex(data : Bytes) -> String {
  let mut out = "["
  for i, b in bytes_values(data) {
    if i > 0 {
      out = out + ","
    }
    out = out + "0x" + hex_digit(b / 16) + hex_digit(b % 16)
  }
  out + "]"
}

fn dump_table_rows(rows : Array[(String, String)]) -> String {
  let mut out = "["
  for i, row in rows {
    if i > 0 {
      out = out + ","
    }
    out = out + i.to_string() + ":"
    match row {
      (key, value) =>
        out = out + escape_text(key) + "->" + escape_text(value)
    }
  }
  out + "]"
}

fn dump_def(result : ValueId, values : Array[ValueId]) -> String {
  let mut out = " %" + result.to_int().to_string() + "="
  if values.length() > 0 {
    out = out + dump_value_list(values)
  }
  out
}

fn dump_uses(values : Array[ValueId]) -> String {
  if values.length() > 0 {
    dump_value_list(values)
  } else {
    ""
  }
}

fn dump_opt_def(result : ValueId?, values : Array[ValueId]) -> String {
  match result {
    Some(value) => dump_def(value, values)
    None => dump_uses(values)
  }
}

fn dump_target(target : BranchTarget) -> String {
  "块" + target.block.to_int().to_string() + dump_value_list(target.args)
}

fn dump_branch_targets(targets : Array[BranchTarget]) -> String {
  let mut out = " 目标["
  for i, target in targets {
    if i > 0 {
      out = out + ","
    }
    out = out + dump_target(target)
  }
  out + "]"
}

fn dump_switch_cases(cases : Array[SwitchCase]) -> String {
  let mut out = " 分支["
  for i, case_item in cases {
    if i > 0 {
      out = out + ","
    }
    out = out + "判别" + case_item.tag.to_string() + "->" +
      dump_target(case_item.target)
  }
  out + "]"
}

fn vector_half_name(half : VectorHalf) -> String {
  match half {
    LowHalf => "低半"
    HighHalf => "高半"
  }
}

fn dump_pos(pos : SourcePos) -> String {
  if pos.line > 0 || pos.col > 0 {
    " 位置" + pos.line.to_string() + ":" + pos.col.to_string()
  } else {
    ""
  }
}

/// 转储单条指令。
pub fn dump_instr(instr : Instr) -> String {
  let kind = instr.kind
  let mut out = kind_name(kind)
  match kind {
    ConstInt(result~, value~) =>
      out = out + dump_def(result, []) + " 立即" + value.to_string()
    ConstFloat(result~, value~) =>
      out = out + dump_def(result, []) + " 立即" + value.to_string()
    ConstBool(result~, value~) =>
      out = out + dump_def(result, []) + " 立即" +
        (if value { "真" } else { "假" })
    ConstChar(result~, value~) =>
      out = out + dump_def(result, []) + " 码点" + value.to_string()
    ConstText(result~, index~) =>
      out = out + dump_def(result, []) + " 常量" + index.to_int().to_string()
    ConstBytes(result~, index~) =>
      out = out + dump_def(result, []) + " 常量" + index.to_int().to_string()
    ConstTable(result~, index~) =>
      out = out + dump_def(result, []) + " 常量" + index.to_int().to_string()
    GetGlobal(result~, global~) =>
      out = out + dump_def(result, []) + " 全局" + global.to_int().to_string()
    SetGlobal(global~, value~) =>
      out = out + dump_uses([value]) + " 全局" + global.to_int().to_string()
    GlobalAddr(result~, global~) =>
      out = out + dump_def(result, []) + " 全局" + global.to_int().to_string()
    SlotRead(result~, slot~) =>
      out = out + dump_def(result, []) + " 槽" + slot.to_int().to_string()
    SlotWrite(slot~, value~) =>
      out = out + dump_uses([value]) + " 槽" + slot.to_int().to_string()
    SlotAddr(result~, slot~) =>
      out = out + dump_def(result, []) + " 槽" + slot.to_int().to_string()
    FuncAddr(result~, func~) =>
      out = out + dump_def(result, []) + " 函数" + func.to_int().to_string()
    IntBin(op~, result~, lhs~, rhs~) =>
      out = int_bin_name(op) + dump_def(result, [lhs, rhs])
    IntNeg(result~, src~) => out = out + dump_def(result, [src])
    IntCmp(pred~, result~, lhs~, rhs~) =>
      out = out + dump_def(result, [lhs, rhs]) + " 谓词" + pred_name(pred)
    Convert(op~, result~, src~) =>
      out = convert_name(op) + dump_def(result, [src])
    BoolNot(result~, src~) => out = out + dump_def(result, [src])
    BoolBin(op~, result~, lhs~, rhs~) =>
      out = bool_bin_name(op) + dump_def(result, [lhs, rhs])
    FloatBin(op~, result~, lhs~, rhs~) =>
      out = float_bin_name(op) + dump_def(result, [lhs, rhs])
    FloatNeg(result~, src~) => out = out + dump_def(result, [src])
    FloatCmp(pred~, result~, lhs~, rhs~) =>
      out = out + dump_def(result, [lhs, rhs]) + " 谓词" + pred_name(pred)
    VectorMake(result~, low~, high~) =>
      out = out + dump_def(result, [low, high])
    VectorSplat(result~, value~, shape~) =>
      out = out + dump_def(result, [value]) + " 形状" + vec_shape_name(shape)
    VectorHalfExtract(result~, vector~, half~) =>
      out = out + dump_def(result, [vector]) + " 半" + vector_half_name(half)
    VectorBinary(result~, lhs~, rhs~, shape~, ..) =>
      out = out + dump_def(result, [lhs, rhs]) + " 形状" + vec_shape_name(shape)
    VectorUnary(result~, src~, shape~, ..) =>
      out = out + dump_def(result, [src]) + " 形状" + vec_shape_name(shape)
    VectorShift(result~, src~, amount~, shape~, ..) =>
      out = out + dump_def(result, [src]) + " 立即" + amount.to_string() +
        " 形状" + vec_shape_name(shape)
    VectorCompare(result~, lhs~, rhs~, shape~, ..) =>
      out = out + dump_def(result, [lhs, rhs]) + " 形状" + vec_shape_name(shape)
    VectorReduce(result~, src~, shape~, ..) =>
      out = out + dump_def(result, [src]) + " 形状" + vec_shape_name(shape)
    VectorExtractLane(result~, vector~, shape~, lane~, signed~) =>
      out = out + dump_def(result, [vector]) + " 形状" + vec_shape_name(shape) +
        " 通道" + lane.to_string() + " 符号" +
        (if signed { "有符号" } else { "无符号" })
    VectorReplaceLane(result~, vector~, value~, shape~, lane~) =>
      out = out + dump_def(result, [vector, value]) + " 形状" +
        vec_shape_name(shape) + " 通道" + lane.to_string()
    VectorLoad(result~, addr~, shape~) =>
      out = out + dump_def(result, [addr]) + " 形状" + vec_shape_name(shape)
    VectorStore(addr~, vector~, shape~) =>
      out = out + dump_uses([addr, vector]) + " 形状" + vec_shape_name(shape)
    RefIsNull(result~, value~) => out = out + dump_def(result, [value])
    RefNonNull(result~, value~) => out = out + dump_def(result, [value])
    PtrOffset(result~, ptr~, offset~) =>
      out = out + dump_def(result, [ptr, offset])
    MemLoad(result~, addr~, width~, signed~) =>
      out = out + dump_def(result, [addr]) + " 宽度" + width_name(width) +
        " 符号" + (if signed { "有符号" } else { "无符号" })
    MemStore(addr~, value~, width~) =>
      out = out + dump_uses([addr, value]) + " 宽度" + width_name(width)
    MemCopy(dst~, src~, len~) =>
      out = out + dump_uses([dst, src, len])
    MemZero(dst~, len~) => out = out + dump_uses([dst, len])
    AddrOf(result~, slot~) =>
      out = out + dump_def(result, []) + " 槽" + slot.to_int().to_string()
    Deref(result~, ptr~) => out = out + dump_def(result, [ptr])
    Alloc(result~, type_id~) =>
      out = out + dump_def(result, []) + " 类型" + type_id.to_int().to_string()
    ObjectTypeId(result~, object~) =>
      out = out + dump_def(result, [object])
    StructNew(result~, type_id~, fields~) =>
      out = out + dump_def(result, fields) + " 类型" + type_id.to_int().to_string()
    StructGet(result~, object~, field~) =>
      out = out + dump_def(result, [object]) + " 字段" + field.to_string()
    StructSet(object~, field~, value~) =>
      out = out + dump_uses([object, value]) + " 字段" + field.to_string()
    ArrayNew(result~, len~) => out = out + dump_def(result, [len])
    ArrayGet(result~, array~, index~) =>
      out = out + dump_def(result, [array, index])
    ArraySet(array~, index~, value~) =>
      out = out + dump_uses([array, index, value])
    ArrayLen(result~, array~) => out = out + dump_def(result, [array])
    ArrayGrow(array~, capacity~) =>
      out = out + dump_uses([array, capacity])
    FixedArrayNew(result~, len~) => out = out + dump_def(result, [len])
    FixedArrayGet(result~, array~, index~) =>
      out = out + dump_def(result, [array, index])
    FixedArraySet(array~, index~, value~) =>
      out = out + dump_uses([array, index, value])
    FixedArrayLen(result~, array~) => out = out + dump_def(result, [array])
    StringNew(result~, len~) => out = out + dump_def(result, [len])
    TextLen(result~, text~) => out = out + dump_def(result, [text])
    TextCodeUnitAt(result~, text~, index~) =>
      out = out + dump_def(result, [text, index])
    TextConcat(result~, left~, right~) =>
      out = out + dump_def(result, [left, right])
    TextSlice(result~, text~, start~, len~) =>
      out = out + dump_def(result, [text, start, len])
    BytesNew(result~, len~) => out = out + dump_def(result, [len])
    BytesLen(result~, bytes~) => out = out + dump_def(result, [bytes])
    BytesByteAt(result~, bytes~, index~) =>
      out = out + dump_def(result, [bytes, index])
    TableNew(result~, len~) => out = out + dump_def(result, [len])
    TableGet(result~, table~, key~) =>
      out = out + dump_def(result, [table, key])
    TableContains(result~, table~, key~) =>
      out = out + dump_def(result, [table, key])
    MapNew(result~, capacity~) => out = out + dump_def(result, [capacity])
    MapGet(result~, map~, key~) =>
      out = out + dump_def(result, [map, key])
    MapSet(map~, key~, value~) =>
      out = out + dump_uses([map, key, value])
    MapRemove(map~, key~) => out = out + dump_uses([map, key])
    MapLen(result~, map~) => out = out + dump_def(result, [map])
    MapIter(result~, map~) => out = out + dump_def(result, [map])
    TupleNew(result~, elems~) => out = out + dump_def(result, elems)
    TupleGet(result~, tuple~, index~) =>
      out = out + dump_def(result, [tuple]) + " 字段" + index.to_string()
    TupleLen(result~, tuple~) => out = out + dump_def(result, [tuple])
    EnumNew(result~, type_id~, tag~, payload~) =>
      out = out + dump_def(result, payload) + " 类型" + type_id.to_int().to_string() +
        " 判别子" + tag.to_string()
    EnumTag(result~, value~) => out = out + dump_def(result, [value])
    EnumPayload(result~, value~, index~) =>
      out = out + dump_def(result, [value]) + " 字段" + index.to_string()
    EnumPayloadSet(object~, index~, value~) =>
      out = out + dump_uses([object, value]) + " 字段" + index.to_string()
    ErrorNew(result~, type_id~, code~, message~, payload~) =>
      out = out + dump_def(result, [code, message, payload]) + " 类型标识" +
        type_id.text()
    ErrorTypeId(result~, error~) => out = out + dump_def(result, [error])
    ErrorCode(result~, error~) => out = out + dump_def(result, [error])
    ErrorMessage(result~, error~) => out = out + dump_def(result, [error])
    ErrorPayload(result~, error~) =>
      out = out + dump_def(result, [error])
    RefCellNew(result~, value~) => out = out + dump_def(result, [value])
    RefCellGet(result~, cell~) => out = out + dump_def(result, [cell])
    RefCellSet(cell~, value~) => out = out + dump_uses([cell, value])
    ClosureNew(result~, func~, env~) =>
      out = out + dump_def(result, [env]) + " 函数" + func.to_int().to_string()
    ClosureEntry(result~, closure~) => out = out + dump_def(result, [closure])
    ClosureEnv(result~, closure~) => out = out + dump_def(result, [closure])
    Call(result~, func~, args~) =>
      out = out + dump_opt_def(result, args) + " 函数" + func.to_int().to_string()
    CallIndirect(result~, callee~, args~) => {
      let prefix = match result {
        Some(value) => dump_def(value, [])
        None => ""
      }
      out = "调用值函数" + prefix + " 被调%" + callee.to_int().to_string() + " 实参" +
        dump_value_list(args)
    }
    TailCall(func~, args~) =>
      out = out + dump_uses(args) + " 函数" + func.to_int().to_string()
    CallExternal(result~, external~, args~) =>
      out = out + dump_opt_def(result, args) + " 外部" + external.to_int().to_string()
    Syscall(result~, number~, args~) =>
      out = out + dump_opt_def(result, []) + " 编号" + number.to_int().to_string() +
        " 实参" + dump_value_list(args)
    PlatformPrim(result~, intrinsic~, target~, args~) =>
      out = out + dump_opt_def(result, []) + " 原语" +
        platform_primitive_name(intrinsic) + " 函数" +
        target.to_int().to_string() + " 实参" + dump_value_list(args)
    Jump(target~) => out = out + dump_branch_targets([target])
    CondJump(cond~, then_target~, else_target~) =>
      out = out + dump_uses([cond]) +
        dump_branch_targets([then_target, else_target])
    Switch(scrutinee~, cases~) =>
      out = out + dump_uses([scrutinee]) + dump_switch_cases(cases)
    Return(value~) => match value {
      Some(found) => out = out + dump_uses([found])
      None => ()
    }
    CallFallible(result~, func~, args~) =>
      out = out + dump_def(result, args) + " 函数" + func.to_int().to_string()
    BranchError(error~, ok_block~, err_block~) =>
      out = out + dump_uses([error]) + " 目标[块" + ok_block.to_int().to_string() +
        ",块" + err_block.to_int().to_string() + "]"
    NewErrorResult(result~, ok~, error~) =>
      out = out + dump_def(result, [ok, error])
    UnwrapNormal(result~, error_result~) =>
      out = out + dump_def(result, [error_result])
    GetError(result~, error_result~) =>
      out = out + dump_def(result, [error_result])
    Raise(error~) => out = out + dump_uses([error])
    ReturnError(value~) => out = out + dump_uses([value])
    Unreachable => ()
    RefInc(value~) => out = out + dump_uses([value])
    RefDec(value~) => out = out + dump_uses([value])
    RefReplace(slot~, value~) =>
      out = out + dump_uses([value]) + " 槽" + slot.to_int().to_string()
    Safepoint(kind~, live_slots~) =>
      out = out + " 活跃槽" + dump_slot_list(live_slots) + " 种类" +
        safepoint_kind_name(kind)
    RootPush(value~) => out = out + dump_uses([value])
    RootPop(value~) => out = out + dump_uses([value])
    MemBarrier => ()
    PortRead(result~, port~, width~) =>
      out = out + dump_def(result, [port]) + " 宽度" + width_name(width)
    PortWrite(port~, value~, width~) =>
      out = out + dump_uses([port, value]) + " 宽度" + width_name(width)
    CleanupPush(action~) => out = out + " 动作" + action.to_int().to_string()
    CleanupPop => ()
    CleanupExitTo(depth~) => out = out + " 深度" + depth.to_string()
  }
  out + dump_pos(instr.pos)
}

fn dump_type(desc : TypeDesc) -> String {
  let mut out = "  类型#" + desc.id.to_int().to_string() + " " + desc.name + " 种类=" +
    object_kind_name(desc.kind) + " 大小=" + desc.size.to_string() + " 对齐=" +
    desc.align.to_string() + " 错误名=" + escape_text(desc.error_name) + " 模块来源=" +
    escape_text(desc.module_source) + "\n"
  out = out + "    字段["
  for i, field in desc.fields {
    if i > 0 {
      out = out + ","
    }
    out = out + field.name + ":" + dump_ty(field.ty) +
      (if field.mutable { ":可变" } else { ":不可变" })
  }
  out = out + "]\n    构造子["
  for i, item in desc.cases {
    if i > 0 {
      out = out + ","
    }
    out = out + item.name + "#" + item.tag.to_string() + "(" +
      dump_ty_list(item.payload) + ")"
  }
  out = out + "]\n    引用位图" + dump_bool_list(desc.ref_bitmap) + "\n"
  out
}

fn dump_function_flags(func : Function) -> String {
  let parts : Array[String] = []
  if func.is_main {
    parts.push("主函数")
  }
  if func.is_init {
    parts.push("初始化")
  }
  if func.is_external {
    parts.push("外部")
  }
  if func.is_syscall_bridge {
    parts.push("系统调用桥")
  }
  if func.is_platform {
    parts.push("平台")
  }
  if func.is_runtime {
    parts.push("运行库")
  }
  if func.inline_hint {
    parts.push("内联提示")
  }
  if parts.length() == 0 {
    return "无"
  }
  let mut out = ""
  for i, part in parts {
    if i > 0 {
      out = out + ","
    }
    out = out + part
  }
  out
}

fn value_ty_name(func : Function, value : ValueId) -> String {
  if value.is_valid() && value.to_int() < func.values.length() {
    dump_ty(func.values[value.to_int()])
  } else {
    "未知"
  }
}

/// 转储单个函数。
pub fn dump_function(func : Function) -> String {
  let mut out = "函数 " + func.name + "("
  for i, p in func.params {
    if i > 0 {
      out = out + ","
    }
    out = out + p.name + "@槽" + p.slot.to_int().to_string() + ":" + dump_ty(p.ty)
  }
  out = out + ")->" + dump_ty(func.ret_ty) + " 符号=" + func.symbol + " 模式=" +
    (if func.is_value { "值" } else { "原始" }) + " 约定=" + conv_name(func.conv) +
    " 标志=" + dump_function_flags(func) + " 帧大小=" +
    func.frame_size.to_string() + " 根帧=" +
    (if func.root_frame { "真" } else { "假" }) + " 根帧偏移=" +
    func.root_frame_offset.to_string() + " 错误类型=" +
    dump_type_id_list(func.error_types) + " 源=" + escape_text(func.file) + ":" +
    func.line.to_string() + ":" + func.col.to_string() + "{\n"
  for slot in func.slots {
    out = out + "  槽#" + slot.id.to_int().to_string() + " " + slot.name + ":" +
      dump_ty(slot.ty) + (if slot.mutable { " 可变" } else { " 不可变" }) +
      (if slot.root { " 根" } else { " 非根" }) +
      (if slot.is_param { " 参数" } else { " 局部" }) + " 位置" +
      slot.line.to_string() + ":" + slot.col.to_string() + "\n"
  }
  if func.values.length() > 0 {
    out = out + "  值["
    for i, ty in func.values {
      if i > 0 {
        out = out + ","
      }
      out = out + "%" + i.to_string() + ":" + dump_ty(ty)
    }
    out = out + "]\n"
  }
  for sp in func.safepoints {
    out = out + "  安全点 块#" + sp.block.to_int().to_string() + " 指令#" +
      sp.instr_index.to_string() + " 种类=" + safepoint_kind_name(sp.kind) + " 活跃槽" +
      dump_slot_list(sp.live_slots) + "\n"
  }
  for i, action in func.cleanups {
    out = out + "  清理#" + i.to_string() + " 函数#" +
      action.func_index.to_int().to_string() + " 参数" + dump_value_list(action.args) +
      " 位置" + action.line.to_string() + ":" + action.col.to_string() + "\n"
  }
  for block in func.blocks {
    out = out + "  块#" + block.id.to_int().to_string() + " " + block.label + ":\n"
    if block.params.length() > 0 {
      out = out + "    块参数"
      for p in block.params {
        out = out + " %" + p.to_int().to_string() + ":" + value_ty_name(func, p)
      }
      out = out + "\n"
    }
    for i, instr in block.instrs {
      out = out + "    指令#" + i.to_string() + " " + dump_instr(instr) + "\n"
    }
  }
  out + "}\n"
}

fn dump_module_header(md : Module) -> String {
  let mut out = "模块 " + md.name + "{\n"
  out = out + "  源文件=" + escape_text(md.source_file) + "\n"
  if md.entry_func.is_valid() {
    out = out + "  入口=函数" + md.entry_func.to_int().to_string() + "\n"
  } else {
    out = out + "  入口=无\n"
  }
  out = out + "  导出["
  for i, item in md.exports {
    if i > 0 {
      out = out + ","
    }
    out = out + item.name + "->函数" + item.func.to_int().to_string()
  }
  out = out + "]\n  初始化函数" + dump_function_id_list(md.initializers) + "\n"
  for desc in md.types {
    out = out + dump_type(desc)
  }
  for i, global in md.globals {
    out = out + "  全局#" + i.to_string() + " " + global.name + ":" +
      dump_ty(global.ty) + (if global.mutable { " 可变" } else { " 只读" }) +
      (if global.root { " 根" } else { " 非根" }) + " 有初值=" +
      (if global.has_init { "真" } else { "假" }) + " 初值=" +
      global.init_int.to_string() + " 位置" + global.line.to_string() + ":" +
      global.col.to_string() + "\n"
  }
  for i, entry in md.constants {
    out = out + "  常量#" + i.to_string() + " " + const_pool_kind_name(entry) + " "
    match entry {
      CText(text) =>
        out = out + escape_text(text) + " 码元数=" + text.length().to_string()
      CBytes(data) =>
        out = out + "长度=" + data.length().to_string() + " 内容=" +
        dump_bytes_hex(data)
      CTable(rows) =>
        out = out + "行数=" + rows.length().to_string() + " 内容=" +
        dump_table_rows(rows)
    }
    out = out + "\n"
  }
  for i, decl in md.externals {
    out = out + "  外部#" + i.to_string() + " " + decl.name + " 符号=" +
      decl.symbol + "(" + dump_ty_list(decl.params) + ")->" + dump_ty(decl.ret_ty) +
      " 约定=" + conv_name(decl.conv) + " 系统调用=" +
      (if decl.is_syscall { "真" } else { "假" }) + "\n"
  }
  out
}

/// 转储整个模块。
pub fn dump_module(md : Module) -> String {
  let mut out = dump_module_header(md)
  for func in md.functions {
    out = out + dump_function(func)
  }
  out + "}\n"
}

/// 按函数名或符号名筛选后转储模块；`None` 转储全部内容。
/// 指定过滤条件时仅输出最小模块头与匹配函数，避免合并模块的运行库表淹没目标函数。
pub fn dump_module_filtered(md : Module, function_name : String?) -> String {
  match function_name {
    None => dump_module(md)
    Some(target) => {
      let mut out = "模块 " + md.name + "{\n"
      for func in md.functions {
        if func.name == target || func.symbol == target {
          out = out + dump_function(func)
        }
      }
      out + "}\n"
    }
  }
}
