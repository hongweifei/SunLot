/// SunLot 中间表示文本转储。
///
/// 转储用于调试、测试与实现规范，格式采用中文名称与显式编号。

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
      out = out + Char::from_int(unit).to_string()
    } else if unit >= 0x4E00 && unit <= 0x9FFF {
      out = out + Char::from_int(unit).to_string()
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
    out = out + " 索引" + instr.field_index.to_string()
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
    _ => ()
  }
  if instr.targets.length() > 0 {
    out = out + " 目标["
    for i, t in instr.targets {
      if i > 0 {
        out = out + ","
      }
      out = out + "块" + t.to_string()
      if i < instr.target_args.length() && instr.target_args[i].length() > 0 {
        out = out + dump_value_list(instr.target_args[i])
      }
    }
    out = out + "]"
  }
  out
}

/// 转储单个函数。
pub fn dump_function(func : Function) -> String {
  let mut out = "函数 " + func.name + "("
  for i, p in func.params {
    if i > 0 {
      out = out + ","
    }
    out = out + p.name + ":" + ty_name(p.ty)
  }
  out = out + ")->" + ty_name(func.ret_ty) + " 符号=" + func.symbol + " 模式=" +
    (if func.is_value { "值" } else { "原始" }) + " 约定=" + conv_name(func.conv) + "{\n"
  for slot in func.slots {
    out = out + "  槽" + slot.id.to_string() + " " + slot.name + ":" + ty_name(slot.ty) +
      (if slot.mutable { " 可变" } else { " 不可变" }) +
      (if slot.root { " 根" } else { "" }) +
      (if slot.is_param { " 参数" } else { "" }) + "\n"
  }
  for block in func.blocks {
    out = out + "  " + block.label + ":\n"
    if block.params.length() > 0 {
      out = out + "    块参数"
      for p in block.params {
        out = out + " %" + p.to_string() + ":" + ty_name(func.values[p])
      }
      out = out + "\n"
    }
    for instr in block.instrs {
      out = out + "    " + dump_instr(instr) + "\n"
    }
  }
  out + "}\n"
}

/// 转储整个模块。
pub fn dump_module(module : Module) -> String {
  let mut out = "模块 " + module.name + "{\n"
  for desc in module.types {
    out = out + "  类型#" + desc.id.to_string() + " " + desc.name + " 种类=" +
      object_kind_name(desc.kind) + " 大小=" + desc.size.to_string() + "\n"
  }
  for global in module.globals {
    out = out + "  全局 " + global.name + ":" + ty_name(global.ty) +
      (if global.mutable { " 可变" } else { " 只读" }) + "\n"
  }
  for i, entry in module.constants {
    out = out + "  常量#" + i.to_string() + " " + const_pool_kind_name(entry)
    match entry {
      CText(text) => out = out + " " + escape_text(text)
      CBytes(data) => out = out + " 长度=" + data.length().to_string()
      CTable(rows) => out = out + " 行数=" + rows.length().to_string()
    }
    out = out + "\n"
  }
  for i, decl in module.externals {
    out = out + "  外部#" + i.to_string() + " " + decl.name + " 符号=" + decl.symbol + "("
    for j, ty in decl.params {
      if j > 0 {
        out = out + ","
      }
      out = out + ty_name(ty)
    }
    out = out + ")->" + ty_name(decl.ret_ty) + "\n"
  }
  for func in module.functions {
    out = out + dump_function(func)
  }
  if module.entry_func >= 0 {
    out = out + "  入口=函数" + module.entry_func.to_string() + "\n"
  }
  out + "}\n"
}
