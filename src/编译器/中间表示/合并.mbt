/// 中间表示模块合并：按名称去重并重映射类型、常量、外部声明、全局与函数编号。
///
/// 合并使用强类型映射表一次完成全部重映射，不使用回退到原编号的宽松查找；
/// 任何缺失映射、重复声明、符号冲突、入口/导出越界或输入索引不一致都会
/// 返回显式诊断文本。成功结果的索引在返回前重建并核对。

fn remap_type(map : Map[TypeId, TypeId], id : TypeId) -> Result[TypeId, String] {
  match map.get(id) {
    Some(value) => Ok(value)
    None => Err("类型编号 #" + id.text() + " 缺少合并映射。")
  }
}

fn remap_const(map : Map[ConstantId, ConstantId], id : ConstantId) -> Result[ConstantId, String] {
  match map.get(id) {
    Some(value) => Ok(value)
    None => Err("常量编号 #" + id.text() + " 缺少合并映射。")
  }
}

fn remap_global(map : Map[GlobalId, GlobalId], id : GlobalId) -> Result[GlobalId, String] {
  match map.get(id) {
    Some(value) => Ok(value)
    None => Err("全局编号 #" + id.text() + " 缺少合并映射。")
  }
}

fn remap_func(map : Map[FunctionId, FunctionId], id : FunctionId) -> Result[FunctionId, String] {
  match map.get(id) {
    Some(value) => Ok(value)
    None => Err("函数编号 #" + id.text() + " 缺少合并映射。")
  }
}

fn remap_external(map : Map[ExternalId, ExternalId], id : ExternalId) -> Result[ExternalId, String] {
  match map.get(id) {
    Some(value) => Ok(value)
    None => Err("外部声明编号 #" + id.text() + " 缺少合并映射。")
  }
}

fn merge_remap_ty(ty : Ty, type_map : Map[TypeId, TypeId]) -> Result[Ty, String] {
  match ty {
    TRefCell(inner) => match merge_remap_ty(inner, type_map) {
      Ok(value) => Ok(TRefCell(value))
      Err(message) => Err(message)
    }
    TArray(element) => match merge_remap_ty(element, type_map) {
      Ok(value) => Ok(TArray(value))
      Err(message) => Err(message)
    }
    TFixedArray(element, length) =>
      match merge_remap_ty(element, type_map) {
        Ok(value) => Ok(TFixedArray(value, length))
        Err(message) => Err(message)
      }
    TArrayView(element, mutability) =>
      match merge_remap_ty(element, type_map) {
        Ok(value) => Ok(TArrayView(value, mutability))
        Err(message) => Err(message)
      }
    TOption(inner) => match merge_remap_ty(inner, type_map) {
      Ok(value) => Ok(TOption(value))
      Err(message) => Err(message)
    }
    TTable(key, value) => match merge_remap_ty(key, type_map) {
      Ok(mapped_key) => match merge_remap_ty(value, type_map) {
        Ok(mapped_value) => Ok(TTable(mapped_key, mapped_value))
        Err(message) => Err(message)
      }
      Err(message) => Err(message)
    }
    TMap(key, value) => match merge_remap_ty(key, type_map) {
      Ok(mapped_key) => match merge_remap_ty(value, type_map) {
        Ok(mapped_value) => Ok(TMap(mapped_key, mapped_value))
        Err(message) => Err(message)
      }
      Err(message) => Err(message)
    }
    TTuple(items) => {
      let out : Array[Ty] = []
      for item in items {
        match merge_remap_ty(item, type_map) {
          Ok(value) => out.push(value)
          Err(message) => return Err(message)
        }
      }
      Ok(TTuple(out))
    }
    TStruct(id) => match remap_type(type_map, id) {
      Ok(value) => Ok(TStruct(value))
      Err(message) => Err(message)
    }
    TEnum(id) => match remap_type(type_map, id) {
      Ok(value) => Ok(TEnum(value))
      Err(message) => Err(message)
    }
    TError(id_opt) => match id_opt {
      Some(id) => match remap_type(type_map, id) {
        Ok(value) => Ok(TError(Some(value)))
        Err(message) => Err(message)
      }
      None => Ok(TError(None))
    }
    TFunc(params, ret, errors) => {
      let ps : Array[Ty] = []
      for item in params {
        match merge_remap_ty(item, type_map) {
          Ok(value) => ps.push(value)
          Err(message) => return Err(message)
        }
      }
      let mapped_ret = match merge_remap_ty(ret, type_map) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      let es : Array[TypeId] = []
      for item in errors {
        match remap_type(type_map, item) {
          Ok(value) => es.push(value)
          Err(message) => return Err(message)
        }
      }
      Ok(TFunc(ps, mapped_ret, es))
    }
    TErrorResult(ok, errors) => {
      let mapped_ok = match merge_remap_ty(ok, type_map) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      let es : Array[TypeId] = []
      for item in errors {
        match remap_type(type_map, item) {
          Ok(value) => es.push(value)
          Err(message) => return Err(message)
        }
      }
      Ok(TErrorResult(mapped_ok, es))
    }
    _ => Ok(ty)
  }
}

fn merge_remap_instr(
  instr : Instr,
  type_map : Map[TypeId, TypeId],
  const_map : Map[ConstantId, ConstantId],
  global_map : Map[GlobalId, GlobalId],
  func_map : Map[FunctionId, FunctionId],
  ext_map : Map[ExternalId, ExternalId],
) -> Result[Instr, String] {
  let base = instr.deep_clone()
  let kind = match base.kind {
    ConstText(result~, index~) => match remap_const(const_map, index) {
      Ok(mapped) => InstrKind::ConstText(result~, index=mapped)
      Err(message) => return Err(message)
    }
    ConstBytes(result~, index~) => match remap_const(const_map, index) {
      Ok(mapped) => InstrKind::ConstBytes(result~, index=mapped)
      Err(message) => return Err(message)
    }
    ConstTable(result~, index~) => match remap_const(const_map, index) {
      Ok(mapped) => InstrKind::ConstTable(result~, index=mapped)
      Err(message) => return Err(message)
    }
    GetGlobal(result~, global~) => match remap_global(global_map, global) {
      Ok(mapped) => InstrKind::GetGlobal(result~, global=mapped)
      Err(message) => return Err(message)
    }
    SetGlobal(global~, value~) => match remap_global(global_map, global) {
      Ok(mapped) => InstrKind::SetGlobal(global=mapped, value~)
      Err(message) => return Err(message)
    }
    GlobalAddr(result~, global~) => match remap_global(global_map, global) {
      Ok(mapped) => InstrKind::GlobalAddr(result~, global=mapped)
      Err(message) => return Err(message)
    }
    FuncAddr(result~, func~) => match remap_func(func_map, func) {
      Ok(mapped) => InstrKind::FuncAddr(result~, func=mapped)
      Err(message) => return Err(message)
    }
    Alloc(result~, type_id~) => match remap_type(type_map, type_id) {
      Ok(mapped) => InstrKind::Alloc(result~, type_id=mapped)
      Err(message) => return Err(message)
    }
    StructNew(result~, type_id~, fields~) =>
      match remap_type(type_map, type_id) {
        Ok(mapped) => InstrKind::StructNew(result~, type_id=mapped, fields~)
        Err(message) => return Err(message)
      }
    EnumNew(result~, type_id~, tag~, payload~) =>
      match remap_type(type_map, type_id) {
        Ok(mapped) => InstrKind::EnumNew(result~, type_id=mapped, tag~, payload~)
        Err(message) => return Err(message)
      }
    ClosureNew(result~, func~, env~) => match remap_func(func_map, func) {
      Ok(mapped) => InstrKind::ClosureNew(result~, func=mapped, env~)
      Err(message) => return Err(message)
    }
    Call(result~, func~, args~) => match remap_func(func_map, func) {
      Ok(mapped) => InstrKind::Call(result~, func=mapped, args~)
      Err(message) => return Err(message)
    }
    TailCall(func~, args~) => match remap_func(func_map, func) {
      Ok(mapped) => InstrKind::TailCall(func=mapped, args~)
      Err(message) => return Err(message)
    }
    CallExternal(result~, external~, args~) =>
      match remap_external(ext_map, external) {
        Ok(mapped) => InstrKind::CallExternal(result~, external=mapped, args~)
        Err(message) => return Err(message)
      }
    CallFallible(result~, func~, args~) => match remap_func(func_map, func) {
      Ok(mapped) => InstrKind::CallFallible(result~, func=mapped, args~)
      Err(message) => return Err(message)
    }
    other => other
  }
  Ok({ ..base, kind })
}

fn merge_clone_function(
  func : Function,
  type_map : Map[TypeId, TypeId],
  const_map : Map[ConstantId, ConstantId],
  global_map : Map[GlobalId, GlobalId],
  func_map : Map[FunctionId, FunctionId],
  ext_map : Map[ExternalId, ExternalId],
) -> Result[Function, String] {
  let params : Array[Param] = []
  for param in func.params {
    let ty = match merge_remap_ty(param.ty, type_map) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    params.push({ ..param, ty })
  }
  let slots : Array[Slot] = []
  for slot in func.slots {
    let ty = match merge_remap_ty(slot.ty, type_map) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    slots.push({ ..slot, ty })
  }
  let values : Array[Ty] = []
  for ty in func.values {
    let mapped = match merge_remap_ty(ty, type_map) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    values.push(mapped)
  }
  let blocks : Array[Block] = []
  for block in func.blocks {
    let instrs : Array[Instr] = []
    for instr in block.instrs {
      let mapped = match merge_remap_instr(
        instr, type_map, const_map, global_map, func_map, ext_map,
      ) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      instrs.push(mapped)
    }
    blocks.push({ ..block, instrs })
  }
  let cleanups : Array[CleanupAction] = []
  for action in func.cleanups {
    let mapped = match remap_func(func_map, action.func_index) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    cleanups.push({ ..action, func_index: mapped })
  }
  let error_types : Array[TypeId] = []
  for item in func.error_types {
    let mapped = match remap_type(type_map, item) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    error_types.push(mapped)
  }
  let mapped_ret = match merge_remap_ty(func.ret_ty, type_map) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  Ok({
    ..func,
    params,
    ret_ty: mapped_ret,
    error_types,
    blocks,
    slots,
    values,
    cleanups,
  })
}

fn check_no_duplicate_functions(module : Module, label : String) -> Result[Unit, String] {
  let names : Map[String, Bool] = Map([])
  let symbols : Map[String, Bool] = Map([])
  for func in module.functions {
    if names.get(func.name) is Some(_) {
      return Err(label + "函数名“" + func.name + "”重复。")
    }
    if symbols.get(func.symbol) is Some(_) {
      return Err(label + "函数符号“" + func.symbol + "”重复。")
    }
    names[func.name] = true
    symbols[func.symbol] = true
  }
  Ok(())
}

fn check_no_duplicate_types(module : Module, label : String) -> Result[Unit, String] {
  let names : Map[String, Bool] = Map([])
  let ids : Map[TypeId, Bool] = Map([])
  for desc in module.types {
    if names.get(desc.name) is Some(_) {
      return Err(label + "类型名“" + desc.name + "”重复。")
    }
    if ids.get(desc.id) is Some(_) {
      return Err(label + "类型编号“" + desc.id.text() + "”重复。")
    }
    names[desc.name] = true
    ids[desc.id] = true
  }
  Ok(())
}

fn check_no_duplicate_globals(module : Module, label : String) -> Result[Unit, String] {
  let names : Map[String, Bool] = Map([])
  for global in module.globals {
    if names.get(global.name) is Some(_) {
      return Err(label + "全局名“" + global.name + "”重复。")
    }
    names[global.name] = true
  }
  Ok(())
}

fn check_no_duplicate_externals(module : Module, label : String) -> Result[Unit, String] {
  let names : Map[String, Bool] = Map([])
  for decl in module.externals {
    if names.get(decl.name) is Some(_) {
      return Err(label + "外部声明名“" + decl.name + "”重复。")
    }
    names[decl.name] = true
  }
  Ok(())
}

fn check_merge_input(module : Module, label : String) -> Result[Unit, String] {
  let issues = module.symbol_table_issues()
  if issues.length() > 0 {
    return Err(label + "索引不一致：" + issues[0])
  }
  match check_no_duplicate_types(module, label) {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  match check_no_duplicate_functions(module, label) {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  match check_no_duplicate_globals(module, label) {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  match check_no_duplicate_externals(module, label) {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  Ok(())
}

fn merge_next_type_id(module : Module) -> TypeId {
  let mut max_id = -1
  for desc in module.types {
    let id = desc.id.to_int()
    if id > max_id {
      max_id = id
    }
  }
  TypeId::from_int(max_id + 1)
}

/// 合并两个中间表示模块。
///
/// 类型按名称去重，外部声明、全局、函数按名称去重，常量按内容去重；
/// 第二个模块中的编号引用全部重映射到合并结果。若基础模块已有程序入口，
/// 附加模块中同名“程序入口”映射到基础模块入口，基础入口函数体保持原样。
/// 输入索引不一致、同模块重名、符号冲突、缺失映射或入口越界返回错误文本。
pub fn 合并模块(base : Module, extra : Module) -> Result[Module, String] {
  match check_merge_input(base, "基础模块：") {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  match check_merge_input(extra, "附加模块：") {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  let result : Module = {
    ..base,
    types: base.types.copy(),
    globals: base.globals.copy(),
    constants: base.constants.copy(),
    functions: base.functions.copy(),
    externals: base.externals.copy(),
    initializers: base.initializers.copy(),
    exports: base.exports.copy(),
    symbols: empty_module_symbols(),
  }
  result.rebuild_symbols()
  let type_map : Map[TypeId, TypeId] = Map([])
  let mut next_type_raw = merge_next_type_id(result).to_int()
  for desc in extra.types {
    let existing = result.find_type_by_name(desc.name)
    if existing.is_valid() {
      type_map[desc.id] = existing
    } else {
      let mapped = TypeId::from_int(next_type_raw)
      next_type_raw = next_type_raw + 1
      type_map[desc.id] = mapped
    }
  }
  for desc in extra.types {
    let mapped_id = match remap_type(type_map, desc.id) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    if result.find_type(mapped_id) is Some(_) {
      continue
    }
    let fields : Array[StructFieldDesc] = []
    for field in desc.fields {
      let ty = match merge_remap_ty(field.ty, type_map) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      fields.push({ ..field, ty })
    }
    let cases : Array[EnumCaseDesc] = []
    for item in desc.cases {
      let payload : Array[Ty] = []
      for ty in item.payload {
        let mapped = match merge_remap_ty(ty, type_map) {
          Ok(value) => value
          Err(message) => return Err(message)
        }
        payload.push(mapped)
      }
      cases.push({ ..item, payload })
    }
    ignore(
      result.add_type(
        normalize_type_desc(result.layout, {
          ..desc,
          id: mapped_id,
          fields,
          cases,
        }),
      ),
    )
  }
  let const_map : Map[ConstantId, ConstantId] = Map([])
  for i, entry in extra.constants {
    const_map[ConstantId::from_int(i)] = result.add_constant(entry)
  }
  let ext_map : Map[ExternalId, ExternalId] = Map([])
  for i, decl in extra.externals {
    let old_id = ExternalId::from_int(i)
    let existing = result.find_external(decl.name)
    if existing.is_valid() {
      ext_map[old_id] = existing
    } else {
      let params : Array[Ty] = []
      for param in decl.params {
        let ty = match merge_remap_ty(param, type_map) {
          Ok(value) => value
          Err(message) => return Err(message)
        }
        params.push(ty)
      }
      let ret_ty = match merge_remap_ty(decl.ret_ty, type_map) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      ext_map[old_id] = result.add_external({ ..decl, params, ret_ty })
    }
  }
  let global_map : Map[GlobalId, GlobalId] = Map([])
  for i, global_item in extra.globals {
    let old_id = GlobalId::from_int(i)
    let existing = result.find_global(global_item.name)
    if existing.is_valid() {
      let remapped_ty = match merge_remap_ty(global_item.ty, type_map) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      let existing_global = result.global_at(existing)
      if !ty_equal(remapped_ty, existing_global.ty) ||
        global_item.mutable != existing_global.mutable ||
        global_item.root != existing_global.root {
        return Err("全局声明冲突：“" + global_item.name + "”的类型或可变性不一致。")
      }
      global_map[old_id] = existing
    } else {
      let typed = match merge_remap_ty(global_item.ty, type_map) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      global_map[old_id] = result.add_global({ ..global_item, ty: typed })
    }
  }
  let func_map : Map[FunctionId, FunctionId] = Map([])
  let pending : Array[FunctionId] = []
  for i, func in extra.functions {
    let old_id = FunctionId::from_int(i)
    let existing = result.find_function(func.name)
    if existing.is_valid() {
      if result.function_at(existing).symbol != func.symbol {
        return Err(
          "函数符号冲突：函数“" + func.name + "”的符号“" + func.symbol +
          "”与基础模块符号“" + result.function_at(existing).symbol + "”不一致。",
        )
      }
      func_map[old_id] = existing
    } else if func.name == "程序入口" && result.entry_func.is_valid() {
      func_map[old_id] = result.entry_func
    } else {
      let same_symbol = result.find_function_by_symbol(func.symbol)
      if same_symbol.is_valid() && result.function_at(same_symbol).name != func.name {
        return Err(
          "函数符号冲突：附加函数“" + func.name + "”的符号“" + func.symbol +
          "”已被函数“" + result.function_at(same_symbol).name + "”使用。",
        )
      }
      let new_index = FunctionId::from_int(result.functions.length() + pending.length())
      func_map[old_id] = new_index
      pending.push(old_id)
    }
  }
  for old_id in pending {
    let func = extra.function_at(old_id)
    let cloned = match merge_clone_function(
      func, type_map, const_map, global_map, func_map, ext_map,
    ) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let expected = match remap_func(func_map, old_id) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let added = result.add_function(cloned)
    if added != expected {
      return Err("合并内部函数编号错位。")
    }
  }
  for init in extra.initializers {
    let mapped = match remap_func(func_map, init) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    if !mapped.is_valid() || mapped.to_int() >= result.functions.length() {
      return Err("初始化函数编号 " + init.text() + " 越界。")
    }
    result.initializers.push(mapped)
  }
  for export_item in extra.exports {
    let mapped = match remap_func(func_map, export_item.func) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    if !mapped.is_valid() || mapped.to_int() >= result.functions.length() {
      return Err("导出项“" + export_item.name + "”指向的函数编号越界。")
    }
    result.exports.push({ ..export_item, func: mapped })
  }
  let entry = if result.entry_func.is_valid() {
    if result.entry_func.to_int() >= result.functions.length() {
      return Err("基础模块入口函数编号越界。")
    }
    result.entry_func
  } else if extra.entry_func.is_valid() {
    let mapped = match remap_func(func_map, extra.entry_func) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    if !mapped.is_valid() || mapped.to_int() >= result.functions.length() {
      return Err("附加模块入口函数编号越界。")
    }
    mapped
  } else {
    FunctionId::from_int(-1)
  }
  let merged = { ..result, entry_func: entry }
  merged.rebuild_symbols()
  let issues = merged.symbol_table_issues()
  if issues.length() > 0 {
    return Err("合并结果索引不一致：" + issues[0])
  }
  Ok(merged)
}
