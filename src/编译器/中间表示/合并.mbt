/// 中间表示模块合并：按名称去重并重映射类型、常量、外部声明、全局与函数编号。

fn merge_map_get(map : Map[Int, Int], key : Int) -> Int {
  match map.get(key) {
    Some(value) => value
    None => key
  }
}

/// 重映射类型中的类型描述编号。
fn merge_remap_ty(ty : Ty, type_map : Map[Int, Int]) -> Ty {
  match ty {
    TRefCell(inner) => TRefCell(merge_remap_ty(inner, type_map))
    TArray(element) => TArray(merge_remap_ty(element, type_map))
    TFixedArray(element, length) => TFixedArray(merge_remap_ty(element, type_map), length)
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
    TStruct(id) => TStruct(merge_map_get(type_map, id))
    TEnum(id) => TEnum(merge_map_get(type_map, id))
    TError(id_opt) => match id_opt {
      Some(id) => TError(Some(merge_map_get(type_map, id)))
      None => TError(None)
    }
    TFunc(params, ret, errors) => {
      let ps : Array[Ty] = []
      for item in params {
        ps.push(merge_remap_ty(item, type_map))
      }
      let es : Array[TypeId] = []
      for item in errors {
        es.push(merge_map_get(type_map, item))
      }
      TFunc(ps, merge_remap_ty(ret, type_map), es)
    }
    TErrorResult(ok, errors) => {
      let es : Array[TypeId] = []
      for item in errors {
        es.push(merge_map_get(type_map, item))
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
      InstrKind::Alloc(result~, type_id=merge_map_get(type_map, type_id))
    StructNew(result~, type_id~, fields~) =>
      InstrKind::StructNew(
        result~,
        type_id=merge_map_get(type_map, type_id),
        fields~,
      )
    EnumNew(result~, type_id~, tag~, payload~) =>
      InstrKind::EnumNew(
        result~,
        type_id=merge_map_get(type_map, type_id),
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
    error_types.push(merge_map_get(type_map, item))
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

/// 合并两个中间表示模块。
///
/// 类型按名称去重，外部声明、全局、函数按名称去重，常量按内容去重；
/// 第二个模块中的编号引用全部重映射到合并结果。若基础模块已有程序入口，
/// 附加模块中同名“程序入口”映射到基础模块入口，基础入口函数体保持原样。
pub fn 合并模块(base : Module, extra : Module) -> Module {
  let result : Module = {
    ..base,
    types: base.types.copy(),
    globals: base.globals.copy(),
    constants: base.constants.copy(),
    functions: base.functions.copy(),
    externals: base.externals.copy(),
    initializers: base.initializers.copy(),
    exports: base.exports.copy(),
  }
  // 类型编号先统一分配，确保字段与载荷可以引用任意顺序的附加类型。
  let type_map : Map[Int, Int] = Map([])
  let mut max_type_id = -1
  for desc in result.types {
    if desc.id > max_type_id {
      max_type_id = desc.id
    }
  }
  for desc in extra.types {
    let mut existing = -1
    for item in result.types {
      if item.name == desc.name {
        existing = item.id
      }
    }
    if existing >= 0 {
      type_map[desc.id] = existing
    } else {
      max_type_id = max_type_id + 1
      type_map[desc.id] = max_type_id
    }
  }
  for desc in extra.types {
    let mapped_id = merge_map_get(type_map, desc.id)
    if result.find_type(mapped_id) is Some(_) {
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
          id: mapped_id,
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
      func_map[i] = existing
    } else if func.name == "程序入口" && result.entry_func >= 0 {
      func_map[i] = result.entry_func
    } else {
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
    result.initializers.push(merge_map_get(func_map, init))
  }
  for export_item in extra.exports {
    result.exports.push({
      ..export_item,
      func: merge_map_get(func_map, export_item.func),
    })
  }
  let entry = if result.entry_func >= 0 {
    result.entry_func
  } else if extra.entry_func >= 0 {
    merge_map_get(func_map, extra.entry_func)
  } else {
    -1
  }
  { ..result, entry_func: entry }
}
