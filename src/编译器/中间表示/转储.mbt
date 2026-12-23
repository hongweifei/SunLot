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

fn dump_value_list(values : Array[Int]) -> String {
  let mut out = "["
  for i, v in values {
    if i > 0 {
      out = out + ","
    }
    out = out + "%" + v.to_string()
  }
  out + "]"
}

fn dump_int_list(values : Array[Int]) -> String {
  let mut out = "["
  for i, v in values {
    if i > 0 {
      out = out + ","
    }
    out = out + v.to_string()
  }
  out + "]"
}

fn dump_type_id_list(ids : Array[TypeId]) -> String {
  let mut out = "["
  for i, id in ids {
    if i > 0 {
      out = out + ","
    }
    out = out + id.to_string()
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

fn op_uses_signed(op : Opcode) -> Bool {
  match op {
    IntDiv | IntRem | IntShr | IntCmp | IntTrunc | IntExtend | IntZext | IntCast
    | FloatToInt | IntToFloat | FloatCast | Bitcast | RefToPtr | PtrToRef
    | PtrToInt | IntToPtr | MemLoad => true
    _ => false
  }
}

/// 转储单条指令。
pub fn dump_instr(instr : Instr) -> String {
  let mut out = opcode_name(instr.op)
  if instr.result >= 0 {
    out = out + " %" + instr.result.to_string() + "="
  }
  if instr.operands.length() > 0 {
    out = out + dump_value_list(instr.operands)
  }
  if instr.slot >= 0 {
    out = out + " 槽" + instr.slot.to_string()
  }
  if instr.global >= 0 {
    out = out + " 全局" + instr.global.to_string()
  }
  if instr.const_index >= 0 {
    out = out + " 常量" + instr.const_index.to_string()
  }
  if instr.func_index >= 0 {
    out = out + " 函数" + instr.func_index.to_string()
  }
  if instr.external_index >= 0 {
    out = out + " 外部" + instr.external_index.to_string()
  }
  if instr.field_index >= 0 {
    out = out + " 字段" + instr.field_index.to_string()
  }
  if instr.type_id >= 0 {
    out = out + " 类型" + instr.type_id.to_string()
  }
  match instr.op {
    ConstInt => out = out + " 立即" + instr.int_value.to_string()
    ConstFloat => out = out + " 立即" + instr.float_value.to_string()
    ConstBool => out = out + " 立即" + (if instr.bool_value { "真" } else { "假" })
    ConstChar => out = out + " 码点" + instr.char_value.to_string()
    IntCmp | FloatCmp => out = out + " 谓词" + pred_name(instr.pred)
    MemLoad | MemStore => out = out + " 宽度" + width_name(instr.width)
    Safepoint => out = out + " 种类" + instr.name
    PlatformPrim => out = out + " 原语" + instr.name
    _ => {
      if instr.name.length() > 0 {
        out = out + " 名称=" + escape_text(instr.name)
      }
      if instr.int_value != 0L {
        out = out + " 整数=" + instr.int_value.to_string()
      }
      if instr.float_value != 0.0 {
        out = out + " 浮点=" + instr.float_value.to_string()
      }
      if instr.bool_value {
        out = out + " 布尔=真"
      }
      if instr.char_value != 0 {
        out = out + " 字符=" + instr.char_value.to_string()
      }
    }
  }
  if op_uses_signed(instr.op) {
    out = out + " 符号" + (if instr.signed { "有符号" } else { "无符号" })
  }
  if instr.targets.length() > 0 {
    out = out + " 目标["
    for i, t in instr.targets {
      if i > 0 {
        out = out + ","
      }
      out = out + "块" + t.to_string()
      if i < instr.target_args.length() {
        out = out + dump_value_list(instr.target_args[i])
      }
    }
    out = out + "]"
  } else if instr.target_args.length() > 0 {
    out = out + " 目标实参["
    for i, args in instr.target_args {
      if i > 0 {
        out = out + ","
      }
      out = out + dump_value_list(args)
    }
    out = out + "]"
  }
  if instr.line > 0 || instr.col > 0 {
    out = out + " 位置" + instr.line.to_string() + ":" + instr.col.to_string()
  }
  out
}

fn dump_type(desc : TypeDesc) -> String {
  let mut out = "  类型#" + desc.id.to_string() + " " + desc.name + " 种类=" +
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

fn value_ty_name(func : Function, value : Int) -> String {
  if value >= 0 && value < func.values.length() {
    dump_ty(func.values[value])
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
    out = out + p.name + "@槽" + p.slot.to_string() + ":" + dump_ty(p.ty)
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
    out = out + "  槽#" + slot.id.to_string() + " " + slot.name + ":" +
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
    out = out + "  安全点 块#" + sp.block.to_string() + " 指令#" +
      sp.instr_index.to_string() + " 种类=" + sp.kind + " 活跃槽" +
      dump_int_list(sp.live_slots) + "\n"
  }
  for i, action in func.cleanups {
    out = out + "  清理#" + i.to_string() + " 函数#" +
      action.func_index.to_string() + " 参数" + dump_value_list(action.args) +
      " 位置" + action.line.to_string() + ":" + action.col.to_string() + "\n"
  }
  for block in func.blocks {
    out = out + "  块#" + block.id.to_string() + " " + block.label + ":\n"
    if block.params.length() > 0 {
      out = out + "    块参数"
      for p in block.params {
        out = out + " %" + p.to_string() + ":" + value_ty_name(func, p)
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
  if md.entry_func >= 0 {
    out = out + "  入口=函数" + md.entry_func.to_string() + "\n"
  } else {
    out = out + "  入口=无\n"
  }
  out = out + "  导出["
  for i, item in md.exports {
    if i > 0 {
      out = out + ","
    }
    out = out + item.name + "->函数" + item.func.to_string()
  }
  out = out + "]\n  初始化函数" + dump_int_list(md.initializers) + "\n"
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
