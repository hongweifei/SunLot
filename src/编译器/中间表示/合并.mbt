/// 中间表示模块合并：按名称去重并重映射类型、常量、外部声明、全局与函数编号。
///
/// 合并通过模块索引查找同名声明，全部重映射使用表映射一次完成，
/// 不依赖线性名称扫描。重复声明、符号冲突、输入模块索引不一致或非法入口
/// 返回显式诊断文本；成功结果的索引在返回前重建并核对。

fn merge_map_get(map : Map[Int, Int], key : Int) -> Int {
  match map.get(key) {
    Some(value) => value
    None => key
  }
}

fn merge_remap_ty(ty : Ty, type_map : Map[Int, Int]) -> Ty {
  match ty {
    TRefCell(inner) => TRefCell(merge_remap_ty(inner, type_map))
    TArray(element) => TArray(merge_remap_ty(element, type_map))
    TFixedArray(element, length) =>
      TFixedArray(merge_remap_ty(element, type_map), length)
    TArrayView(element, mutability) =>
      TArrayView(merge_remap_ty(element, type_map), mutability)
    TOption(inner) => TOption(merge_remap_ty(inner, type_map))
    TTable(key, value) => TTable(
      merge_remap_ty(key, type_map),
      merge_remap_ty(value, type_map),
    )
    TMap(key, value) => TMap(
      merge_remap_ty(key, type_map),
      merge_remap_ty(value, type_map),
    )
    TTuple(items) => {
      let out : Array[Ty] = []
      for item in items {
        out.push(merge_remap_ty(item, type_map))
      }
      TTuple(out)
    }
    TStruct(id) =>
      TStruct(TypeId::from_int(merge_map_get(type_map, id.to_int())))
    TEnum(id) =>
      TEnum(TypeId::from_int(merge_map_get(type_map, id.to_int())))
    TError(id_opt) => match id_opt {
      Some(id) =>
        TError(Some(TypeId::from_int(merge_map_get(type_map, id.to_int()))))
      None => TError(None)
    }
    TFunc(params, ret, errors) => {
      let ps : Array[Ty] = []
      for item in params {
        ps.push(merge_remap_ty(item, type_map))
      }
      let es : Array[TypeId] = []
      for item in errors {
        es.push(TypeId::from_int(merge_map_get(type_map, item.to_int())))
      }
      TFunc(ps, merge_remap_ty(ret, type_map), es)
    }
    TErrorResult(ok, errors) => {
      let es : Array[TypeId] = []
      for item in errors {
        es.push(TypeId::from_int(merge_map_get(type_map, item.to_int())))
      }
      TErrorResult(merge_remap_ty(ok, type_map), es)
    }
    _ => ty
  }
}

fn merge_remap_instr(
  instr : Instr,
  type_map : Map[Int, Int],
  const_map : Map[Int, Int],
  global_map : Map[Int, Int],
  func_map : Map[Int, Int],
  ext_map : Map[Int, Int],
) -> Instr {
  let base = instr.deep_clone()
  let kind = match base.kind {
    ConstText(result~, index~) =>
      InstrKind::ConstText(result~, index=merge_map_get(const_map, index))
    ConstBytes(result~, index~) =>
      InstrKind::ConstBytes(result~, index=merge_map_get(const_map, index))
    ConstTable(result~, index~) =>
      InstrKind::ConstTable(result~, index=merge_map_get(const_map, index))
    GetGlobal(result~, global~) =>
      InstrKind::GetGlobal(result~, global=merge_map_get(global_map, global))
    SetGlobal(global~, value~) =>
      InstrKind::SetGlobal(global=merge_map_get(global_map, global), value~)
    GlobalAddr(result~, global~) =>
      InstrKind::GlobalAddr(result~, global=merge_map_get(global_map, global))
    FuncAddr(result~, func~) =>
      InstrKind::FuncAddr(result~, func=merge_map_get(func_map, func))
    Alloc(result~, type_id~) =>
      InstrKind::Alloc(
        result~,
        type_id=TypeId::from_int(merge_map_get(type_map, type_id.to_int())),
      )
    StructNew(result~, type_id~, fields~) =>
      InstrKind::StructNew(
        result~,
        type_id=TypeId::from_int(merge_map_get(type_map, type_id.to_int())),
        fields~,
      )
    EnumNew(result~, type_id~, tag~, payload~) =>
      InstrKind::EnumNew(
        result~,
        type_id=TypeId::from_int(merge_map_get(type_map, type_id.to_int())),
        tag~,
        payload~,
      )
    ClosureNew(result~, func~, env~) =>
      InstrKind::ClosureNew(result~, func=merge_map_get(func_map, func), env~)
    Call(result~, func~, args~) =>
      InstrKind::Call(result~, func=merge_map_get(func_map, func), args~)
    TailCall(func~, args~) =>
      InstrKind::TailCall(func=merge_map_get(func_map, func), args~)
    CallExternal(result~, external~, args~) =>
      InstrKind::CallExternal(
        result~,
        external=merge_map_get(ext_map, external),
        args~,
      )
    CallFallible(result~, func~, args~) =>
      InstrKind::CallFallible(
        result~,
        func=merge_map_get(func_map, func),
        args~,
      )
    other => other
  }
  { ..base, kind }
}

fn merge_clone_function(
  func : Function,
  type_map : Map[Int, Int],
  const_map : Map[Int, Int],
  global_map : Map[Int, Int],
  func_map : Map[Int, Int],
  ext_map : Map[Int, Int],
) -> Function {
  let params : Array[Param] = []
  for param in func.params {
    params.push({ ..param, ty: merge_remap_ty(param.ty, type_map) })
  }
  let slots : Array[Slot] = []
  for slot in func.slots {
    slots.push({ ..slot, ty: merge_remap_ty(slot.ty, type_map) })
  }
  let values : Array[Ty] = []
  for ty in func.values {
    values.push(merge_remap_ty(ty, type_map))
  }
  let blocks : Array[Block] = []
  for block in func.blocks {
    let instrs : Array[Instr] = []
    for instr in block.instrs {
      instrs.push(
        merge_remap_instr(instr, type_map, const_map, global_map, func_map, ext_map),
      )
    }
    blocks.push({ ..block, instrs })
  }
  let cleanups : Array[CleanupAction] = []
  for action in func.cleanups {
    cleanups.push({
      ..action,
      func_index: merge_map_get(func_map, action.func_index),
    })
  }
  let error_types : Array[TypeId] = []
  for item in func.error_types {
    error_types.push(TypeId::from_int(merge_map_get(type_map, item.to_int())))
  }
  {
    ..func,
    params,
    ret_ty: merge_remap_ty(func.ret_ty, type_map),
    error_types,
    blocks,
    slots,
    values,
    cleanups,
  }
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
/// 输入索引不一致、同模块重名、函数符号冲突或标签入口越界返回错误文本。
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
  // 类型编号先统一分配，确保字段与载荷可以引用任意顺序的附加类型。
  let type_map : Map[Int, Int] = Map([])
  let mut next_type_id = merge_next_type_id(result).to_int()
  for desc in extra.types {
    match result.find_type_by_name(desc.name) {
      existing if existing.is_valid() =>
        type_map[desc.id.to_int()] = existing.to_int()
      _ => {
        type_map[desc.id.to_int()] = next_type_id
        next_type_id = next_type_id + 1
      }
    }
  }
  for desc in extra.types {
    let mapped_id = merge_map_get(type_map, desc.id.to_int())
    let mapped_type_id = TypeId::from_int(mapped_id)
    if result.find_type(mapped_type_id) is Some(_) {
      continue
    }
    let fields : Array[StructFieldDesc] = []
    for field in desc.fields {
      fields.push({ ..field, ty: merge_remap_ty(field.ty, type_map) })
    }
    let cases : Array[EnumCaseDesc] = []
    for item in desc.cases {
      let payload : Array[Ty] = []
      for ty in item.payload {
        payload.push(merge_remap_ty(ty, type_map))
      }
      cases.push({ ..item, payload })
    }
    ignore(
      result.add_type(
        normalize_type_desc(result.layout, {
          ..desc,
          id: mapped_type_id,
          fields,
          cases,
        }),
      ),
    )
  }
  let const_map : Map[Int, Int] = Map([])
  for i, entry in extra.constants {
    const_map[i] = result.add_constant(entry)
  }
  let ext_map : Map[Int, Int] = Map([])
  for i, decl in extra.externals {
    let existing = result.find_external(decl.name)
    if existing >= 0 {
      ext_map[i] = existing
    } else {
      let params : Array[Ty] = []
      for param in decl.params {
        params.push(merge_remap_ty(param, type_map))
      }
      ext_map[i] = result.add_external({
        ..decl,
        params,
        ret_ty: merge_remap_ty(decl.ret_ty, type_map),
      })
    }
  }
  let global_map : Map[Int, Int] = Map([])
  for i, global_item in extra.globals {
    let existing = result.find_global(global_item.name)
    if existing >= 0 {
      let remapped_ty = merge_remap_ty(global_item.ty, type_map)
      let existing_global = result.globals[existing]
      if !ty_equal(remapped_ty, existing_global.ty) ||
        global_item.mutable != existing_global.mutable ||
        global_item.root != existing_global.root {
        return Err("全局声明冲突：“" + global_item.name + "”的类型或可变性不一致。")
      }
      global_map[i] = existing
    } else {
      global_map[i] = result.add_global({
        ..global_item,
        ty: merge_remap_ty(global_item.ty, type_map),
      })
    }
  }
  let func_map : Map[Int, Int] = Map([])
  let pending : Array[Int] = []
  for i, func in extra.functions {
    let existing = result.find_function(func.name)
    if existing >= 0 {
      if result.functions[existing].symbol != func.symbol {
        return Err(
          "函数符号冲突：函数“" + func.name + "”的符号“" + func.symbol +
          "”与基础模块符号“" + result.functions[existing].symbol + "”不一致。",
        )
      }
      func_map[i] = existing
    } else if func.name == "程序入口" && result.entry_func >= 0 {
      func_map[i] = result.entry_func
    } else {
      let same_symbol = result.find_function_by_symbol(func.symbol)
      if same_symbol >= 0 && result.functions[same_symbol].name != func.name {
        return Err(
          "函数符号冲突：附加函数“" + func.name + "”的符号“" + func.symbol +
          "”已被函数“" + result.functions[same_symbol].name + "”使用。",
        )
      }
      let new_index = result.functions.length() + pending.length()
      func_map[i] = new_index
      pending.push(i)
    }
  }
  for i in pending {
    let func = extra.functions[i]
    let cloned = merge_clone_function(
      func,
      type_map,
      const_map,
      global_map,
      func_map,
      ext_map,
    )
    ignore(result.add_function(cloned))
  }
  for init in extra.initializers {
    let mapped = merge_map_get(func_map, init)
    if mapped < 0 || mapped >= result.functions.length() {
      return Err("初始化函数编号 " + init.to_string() + " 越界。")
    }
    result.initializers.push(mapped)
  }
  for export_item in extra.exports {
    let mapped = merge_map_get(func_map, export_item.func)
    if mapped < 0 || mapped >= result.functions.length() {
      return Err("导出项“" + export_item.name + "”指向的函数编号越界。")
    }
    result.exports.push({
      ..export_item,
      func: mapped,
    })
  }
  let entry = if result.entry_func >= 0 {
    if result.entry_func >= result.functions.length() {
      return Err("基础模块入口函数编号越界。")
    }
    result.entry_func
  } else if extra.entry_func >= 0 {
    let mapped = merge_map_get(func_map, extra.entry_func)
    if mapped < 0 || mapped >= result.functions.length() {
      return Err("附加模块入口函数编号越界。")
    }
    mapped
  } else {
    -1
  }
  let merged = { ..result, entry_func: entry }
  merged.rebuild_symbols()
  let issues = merged.symbol_table_issues()
  if issues.length() > 0 {
    return Err("合并结果索引不一致：" + issues[0])
  }
  Ok(merged)
}
