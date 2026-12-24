using @ir {
  type TypeId,
}

/// 聚合标量替换（SROA）。
///
/// 对已证明非逃逸且仅通过精确字段操作访问、字段均为非受管理标量的
/// 结构体/元组/枚举载荷/引用单元分配，建立临时合成槽位并复用槽位提升
/// 将其转换为 SSA 值与块参数，随后删除原分配与字段读写。
/// 任何身份/类型/长度观察、受管理字段、动态下标、未知内存访问或提升失败
/// 的候选均保守跳过；函数含不可达块时也跳过以复用槽位提升的可达性前提。

struct SroaTarget {
  value : Int
  kind : Int
  field_count : Int
  field_types : Array[Ty]
  slots : Array[SlotId]
}

fn sroa_field_ok(ty : Ty) -> Bool {
  match ty {
    TUnit => false
    _ => !@ir.is_managed(ty)
  }
}

fn sroa_value_ty(func : Function, raw : Int) -> Ty? {
  if raw < 0 || raw >= func.values.length() {
    None
  } else {
    Some(func.values[raw])
  }
}

fn sroa_uses_exact_struct(func : Function, raw : Int, field_count : Int) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let mut mentions = false
      for used in instr.uses() {
        if used.to_int() == raw {
          mentions = true
        }
      }
      if !mentions {
        continue
      }
      match instr.kind {
        StructGet(object~, field~) =>
          if object.to_int() != raw || field < 0 || field >= field_count {
            return false
          }
        StructSet(object~, field~, value~) =>
          if object.to_int() != raw || value.to_int() == raw || field < 0 ||
            field >= field_count {
            return false
          }
        _ => return false
      }
    }
  }
  true
}

fn sroa_uses_exact_tuple(func : Function, raw : Int, field_count : Int) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let mut mentions = false
      for used in instr.uses() {
        if used.to_int() == raw {
          mentions = true
        }
      }
      if !mentions {
        continue
      }
      match instr.kind {
        TupleGet(tuple~, index~) =>
          if tuple.to_int() != raw || index < 0 || index >= field_count {
            return false
          }
        _ => return false
      }
    }
  }
  true
}

fn sroa_uses_exact_enum(func : Function, raw : Int, field_count : Int) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let mut mentions = false
      for used in instr.uses() {
        if used.to_int() == raw {
          mentions = true
        }
      }
      if !mentions {
        continue
      }
      match instr.kind {
        EnumPayload(value=object, index~) =>
          if object.to_int() != raw || index < 0 || index >= field_count {
            return false
          }
        EnumPayloadSet(object~, index~, value~) =>
          if object.to_int() != raw || value.to_int() == raw || index < 0 ||
            index >= field_count {
            return false
          }
        _ => return false
      }
    }
  }
  true
}

fn sroa_uses_exact_refcell(func : Function, raw : Int) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let mut mentions = false
      for used in instr.uses() {
        if used.to_int() == raw {
          mentions = true
        }
      }
      if !mentions {
        continue
      }
      match instr.kind {
        RefCellGet(cell~) =>
          if cell.to_int() != raw {
            return false
          }
        RefCellSet(cell~, value~) =>
          if cell.to_int() != raw || value.to_int() == raw {
            return false
          }
        _ => return false
      }
    }
  }
  true
}

fn sroa_find_enum_case(module : Module, type_id : TypeId, tag : Int) -> Array[Ty]? {
  match module.find_type(type_id) {
    Some(desc) if desc.kind == KEnum => {
      for item in desc.cases {
        if item.tag == tag {
          return Some(item.payload)
        }
      }
      None
    }
    _ => None
  }
}

fn sroa_collect_targets(
  module : Module,
  func : Function,
  alias : AliasEscapeInfo,
  base_slot : Int,
) -> Array[SroaTarget] {
  let targets : Array[SroaTarget] = []
  let mut next_slot = base_slot
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      if !result.is_valid() || result.to_int() >= func.values.length() {
        continue
      }
      let raw = result.to_int()
      if !alias.allocation_value[raw] || alias.allocation_escapes[raw] ||
        !alias.allocation_field_exact[raw] {
        continue
      }
      let candidate : SroaTarget? = match instr.kind {
        StructNew(result~, type_id~, fields~) => {
          if result.to_int() != raw ||
            !sroa_uses_exact_struct(func, raw, fields.length()) {
            None
          } else {
            match module.find_type(type_id) {
              Some(desc) if desc.kind == KStruct &&
                desc.fields.length() == fields.length() => {
                let types : Array[Ty] = []
                let mut ok = true
                for field in desc.fields {
                  types.push(field.ty)
                  if !sroa_field_ok(field.ty) {
                    ok = false
                  }
                }
                if ok {
                  Some({
                    value: raw,
                    kind: 1,
                    field_count: types.length(),
                    field_types: types,
                    slots: [],
                  })
                } else {
                  None
                }
              }
              _ => None
            }
          }
        }
        TupleNew(result~, elems~) => {
          if result.to_int() != raw ||
            !sroa_uses_exact_tuple(func, raw, elems.length()) {
            None
          } else {
            match sroa_value_ty(func, raw) {
              Some(TTuple(types)) if types.length() == elems.length() => {
                let mut ok = true
                for ty in types {
                  if !sroa_field_ok(ty) {
                    ok = false
                  }
                }
                if ok {
                  Some({
                    value: raw,
                    kind: 2,
                    field_count: types.length(),
                    field_types: types,
                    slots: [],
                  })
                } else {
                  None
                }
              }
              _ => None
            }
          }
        }
        EnumNew(result~, type_id~, tag~, payload~) => {
          if result.to_int() != raw ||
            !sroa_uses_exact_enum(func, raw, payload.length()) {
            None
          } else {
            match sroa_find_enum_case(module, type_id, tag) {
              Some(types) if types.length() == payload.length() => {
                let mut ok = true
                for ty in types {
                  if !sroa_field_ok(ty) {
                    ok = false
                  }
                }
                if ok {
                  Some({
                    value: raw,
                    kind: 3,
                    field_count: types.length(),
                    field_types: types,
                    slots: [],
                  })
                } else {
                  None
                }
              }
              _ => None
            }
          }
        }
        RefCellNew(result~, ..) => {
          if result.to_int() != raw || !sroa_uses_exact_refcell(func, raw) {
            None
          } else {
            match sroa_value_ty(func, raw) {
              Some(TRefCell(inner)) if sroa_field_ok(inner) => {
                Some({
                  value: raw,
                  kind: 4,
                  field_count: 1,
                  field_types: [inner],
                  slots: [],
                })
              }
              _ => None
            }
          }
        }
        _ => None
      }
      match candidate {
        Some(target) => {
          let slots : Array[SlotId] = []
          for i in 0..<target.field_count {
            let id = SlotId::from_int(next_slot)
            next_slot = next_slot + 1
            slots.push(id)
          }
          targets.push({ ..target, slots })
        }
        None => ()
      }
    }
  }
  targets
}

fn sroa_target_index(targets : Array[SroaTarget], raw : Int) -> Int {
  for i in 0..<targets.length() {
    if targets[i].value == raw {
      return i
    }
  }
  -1
}

fn sroa_rewrite_blocks(clone : Function, targets : Array[SroaTarget]) -> Bool {
  for block in clone.blocks {
    let out : Array[Instr] = []
    for instr in block.instrs {
      let mut replaced = false
      match instr.kind {
        StructNew(result~, fields~, ..) => {
          let idx = sroa_target_index(targets, result.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if fields.length() != target.field_count {
              return false
            }
            for i, field in fields {
              out.push({
                ..@ir.instr_slot_write(target.slots[i], field),
                pos: instr.pos,
              })
            }
            replaced = true
          }
        }
        TupleNew(result~, elems~) => {
          let idx = sroa_target_index(targets, result.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if elems.length() != target.field_count {
              return false
            }
            for i, elem in elems {
              out.push({
                ..@ir.instr_slot_write(target.slots[i], elem),
                pos: instr.pos,
              })
            }
            replaced = true
          }
        }
        EnumNew(result~, payload~, ..) => {
          let idx = sroa_target_index(targets, result.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if payload.length() != target.field_count {
              return false
            }
            for i, item in payload {
              out.push({
                ..@ir.instr_slot_write(target.slots[i], item),
                pos: instr.pos,
              })
            }
            replaced = true
          }
        }
        RefCellNew(result~, value~) => {
          let idx = sroa_target_index(targets, result.to_int())
          if idx >= 0 {
            let target = targets[idx]
            out.push({
              ..@ir.instr_slot_write(target.slots[0], value),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        StructGet(result~, object~, field~) => {
          let idx = sroa_target_index(targets, object.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if field < 0 || field >= target.field_count {
              return false
            }
            out.push({
              ..@ir.instr_slot_read(result, target.slots[field]),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        StructSet(object~, field~, value~) => {
          let idx = sroa_target_index(targets, object.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if field < 0 || field >= target.field_count {
              return false
            }
            out.push({
              ..@ir.instr_slot_write(target.slots[field], value),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        TupleGet(result~, tuple~, index~) => {
          let idx = sroa_target_index(targets, tuple.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if index < 0 || index >= target.field_count {
              return false
            }
            out.push({
              ..@ir.instr_slot_read(result, target.slots[index]),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        EnumPayload(result~, value=object, index~) => {
          let idx = sroa_target_index(targets, object.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if index < 0 || index >= target.field_count {
              return false
            }
            out.push({
              ..@ir.instr_slot_read(result, target.slots[index]),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        EnumPayloadSet(object~, index~, value~) => {
          let idx = sroa_target_index(targets, object.to_int())
          if idx >= 0 {
            let target = targets[idx]
            if index < 0 || index >= target.field_count {
              return false
            }
            out.push({
              ..@ir.instr_slot_write(target.slots[index], value),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        RefCellGet(result~, cell~) => {
          let idx = sroa_target_index(targets, cell.to_int())
          if idx >= 0 {
            let target = targets[idx]
            out.push({
              ..@ir.instr_slot_read(result, target.slots[0]),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        RefCellSet(cell~, value~) => {
          let idx = sroa_target_index(targets, cell.to_int())
          if idx >= 0 {
            let target = targets[idx]
            out.push({
              ..@ir.instr_slot_write(target.slots[0], value),
              pos: instr.pos,
            })
            replaced = true
          }
        }
        _ => ()
      }
      if !replaced {
        out.push(instr)
      }
    }
    block.instrs.clear()
    for instr in out {
      block.instrs.push(instr)
    }
  }
  true
}

fn sroa_slot_still_referenced(func : Function, slot : SlotId) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let used = match instr.kind {
        SlotRead(slot=s, ..) | SlotWrite(slot=s, ..) | SlotAddr(slot=s, ..)
        | AddrOf(slot=s, ..) | RefReplace(slot=s, ..) => s == slot
        _ => false
      }
      if used {
        return true
      }
    }
  }
  for sp in func.safepoints {
    for s in sp.live_slots {
      if s == slot {
        return true
      }
    }
  }
  false
}


fn sroa_slot_has_read(func : Function, slot : SlotId) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let read = match instr.kind {
        SlotRead(slot=s, ..) | SlotAddr(slot=s, ..) | AddrOf(slot=s, ..)
        | RefReplace(slot=s, ..) => s == slot
        _ => false
      }
      if read {
        return true
      }
    }
  }
  for sp in func.safepoints {
    for s in sp.live_slots {
      if s == slot {
        return true
      }
    }
  }
  false
}

fn sroa_drop_unused_synthetic_writes(
  func : Function,
  targets : Array[SroaTarget],
) -> Unit {
  let unused : Array[SlotId] = []
  for target in targets {
    for slot in target.slots {
      if !sroa_slot_has_read(func, slot) {
        unused.push(slot)
      }
    }
  }
  if unused.length() == 0 {
    return
  }
  let flags : Array[Array[Bool]] = []
  for block in func.blocks {
    let row = Array::make(block.instrs.length(), false)
    for i in 0..<block.instrs.length() {
      match block.instrs[i].kind {
        SlotWrite(slot~, ..) => {
          for item in unused {
            if slot == item {
              row[i] = true
            }
          }
        }
        _ => ()
      }
    }
    flags.push(row)
  }
  remove_marked_instructions(func, flags)
}

fn scalarize_aggregates_function(module : Module, func : Function) -> Bool {
  let alias = compute_alias_escape(func)
  let cfg = compute_cfg(func)
  if cfg.block_count == 0 {
    return false
  }
  for b in 0..<cfg.block_count {
    if !cfg.reachable[b] {
      return false
    }
  }
  let base_slot = func.slots.length()
  let targets = sroa_collect_targets(module, func, alias, base_slot)
  if targets.length() == 0 {
    return false
  }
  let clone = clone_function_for_promotion(func)
  let mut slot_cursor = base_slot
  for target in targets {
    for i in 0..<target.field_count {
      let id = SlotId::from_int(slot_cursor)
      slot_cursor = slot_cursor + 1
      clone.slots.push({
        id,
        name: "标量替换字段" + id.to_int().to_string(),
        ty: target.field_types[i],
        mutable: true,
        root: false,
        is_param: false,
        line: 0,
        col: 0,
      })
    }
  }
  if !sroa_rewrite_blocks(clone, targets) {
    return false
  }
  sroa_drop_unused_synthetic_writes(clone, targets)
  ignore(promote_slots_function(clone))
  for target in targets {
    for slot in target.slots {
      if sroa_slot_still_referenced(clone, slot) {
        return false
      }
    }
  }
  copy_promoted_state(func, clone)
  true
}

/// 对模块内函数执行聚合标量替换；返回是否发生变化。
pub fn scalarize_aggregates_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if func.is_runtime {
      continue
    }
    if scalarize_aggregates_function(module, func) {
      changed = true
    }
  }
  changed
}
