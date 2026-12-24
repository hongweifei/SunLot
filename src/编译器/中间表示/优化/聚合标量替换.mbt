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

fn sroa_zero_value_ok(ty : Ty) -> Bool {
  match ty {
    TInt(_, _) | TFloat(_) | TBool | TChar => true
    _ => false
  }
}

fn sroa_zero_instr(result : ValueId, ty : Ty) -> Instr? {
  match ty {
    TInt(_, _) => Some(@ir.instr_const_int(result, 0L))
    TFloat(_) => Some(@ir.instr_const_float(result, 0.0))
    TBool => Some(@ir.instr_const_bool(result, false))
    TChar => Some(@ir.instr_const_char(result, 0))
    _ => None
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

fn sroa_uses_exact_fixed_array(
  func : Function,
  raw : Int,
  field_count : Int,
  const_ints : Array[Option[Int]],
) -> Bool {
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
        FixedArrayGet(array~, index~) => {
          if array.to_int() != raw || index.to_int() == raw ||
            !index.is_valid() || index.to_int() >= const_ints.length() {
            return false
          }
          match const_ints[index.to_int()] {
            Some(idx) =>
              if idx < 0 || idx >= field_count {
                return false
              }
            None => return false
          }
        }
        FixedArraySet(array~, index~, value~) => {
          if array.to_int() != raw || index.to_int() == raw ||
            value.to_int() == raw || !index.is_valid() ||
            index.to_int() >= const_ints.length() {
            return false
          }
          match const_ints[index.to_int()] {
            Some(idx) =>
              if idx < 0 || idx >= field_count {
                return false
              }
            None => return false
          }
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
  const_ints : Array[Option[Int]],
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
        FixedArrayNew(result~, len~) => {
          if result.to_int() != raw || !len.is_valid() ||
            len.to_int() >= const_ints.length() {
            None
          } else {
            match const_ints[len.to_int()] {
              Some(len_value) => if len_value >= 0 && len_value <= 64 {
                match sroa_value_ty(func, raw) {
                  Some(TFixedArray(elem, type_len)) =>
                    if type_len == len_value && sroa_field_ok(elem) &&
                      sroa_zero_value_ok(elem) &&
                      sroa_uses_exact_fixed_array(
                        func, raw, len_value, const_ints,
                      ) {
                      let types : Array[Ty] = []
                      for _ in 0..<len_value {
                        types.push(elem)
                      }
                      Some({
                        value: raw,
                        kind: 5,
                        field_count: len_value,
                        field_types: types,
                        slots: [],
                      })
                    } else {
                      None
                    }
                  _ => None
                }
              } else {
                None
              }
              None => None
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

fn sroa_rewrite_blocks(
  clone : Function,
  targets : Array[SroaTarget],
  const_ints : Array[Option[Int]],
) -> Bool {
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
        FixedArrayNew(result~, ..) => {
          let idx = sroa_target_index(targets, result.to_int())
          if idx >= 0 {
            let target = targets[idx]
            for i in 0..<target.field_count {
              let zero_id = ValueId::from_int(clone.values.length())
              clone.values.push(target.field_types[i])
              match sroa_zero_instr(zero_id, target.field_types[i]) {
                Some(zero_instr) => {
                  out.push({ ..zero_instr, pos: instr.pos })
                  out.push({
                    ..@ir.instr_slot_write(target.slots[i], zero_id),
                    pos: instr.pos,
                  })
                }
                None => return false
              }
            }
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
        FixedArrayGet(result~, array~, index~) => {
          let idx = sroa_target_index(targets, array.to_int())
          if idx >= 0 {
            let target = targets[idx]
            let field = match fm_const_index(const_ints, index) {
              Some(value) => value
              None => return false
            }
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
        FixedArraySet(array~, index~, value~) => {
          let idx = sroa_target_index(targets, array.to_int())
          if idx >= 0 {
            let target = targets[idx]
            let field = match fm_const_index(const_ints, index) {
              Some(value) => value
              None => return false
            }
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

fn sroa_drop_unused_slots(func : Function, slots : Array[SlotId]) -> Unit {
  let unused : Array[SlotId] = []
  for slot in slots {
    if !sroa_slot_has_read(func, slot) {
      unused.push(slot)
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

fn sroa_drop_unused_synthetic_writes(
  func : Function,
  targets : Array[SroaTarget],
) -> Unit {
  let slots : Array[SlotId] = []
  for target in targets {
    for slot in target.slots {
      slots.push(slot)
    }
  }
  sroa_drop_unused_slots(func, slots)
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
  let const_ints = collect_const_ints(func)
  let targets = sroa_collect_targets(
    module, func, alias, base_slot, const_ints,
  )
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
  if !sroa_rewrite_blocks(clone, targets, const_ints) {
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


struct SroaNestedChild {
  is_leaf : Bool
  leaf_ty : Ty
  initial : ValueId
  node_index : Int
  slot : SlotId
}

struct SroaNestedNode {
  value : Int
  kind : Int
  block : Int
  index : Int
  children : Array[SroaNestedChild]
}

fn sroa_nested_type_kind(ty : Ty) -> Int {
  match ty {
    TStruct(_) => 1
    TTuple(_) => 2
    TEnum(_) => 3
    TRefCell(_) => 4
    _ => 0
  }
}

fn sroa_nested_fail(nodes : Array[SroaNestedNode], start : Int) -> Int? {
  while nodes.length() > start {
    ignore(nodes.pop())
  }
  None
}

fn sroa_nested_build_node(
  module : Module,
  func : Function,
  defs : DefUseInfo,
  nodes : Array[SroaNestedNode],
  raw : Int,
  block_index : Int,
  instr_index : Int,
  depth : Int,
) -> Int? {
  let start = nodes.length()
  if depth > 4 || nodes.length() >= 16 || block_index < 0 ||
    block_index >= func.blocks.length() || instr_index < 0 ||
    instr_index >= func.blocks[block_index].instrs.length() {
    return None
  }
  let instr = func.blocks[block_index].instrs[instr_index]
  let result = instr.result_id()
  if !result.is_valid() || result.to_int() != raw {
    return None
  }
  let parsed : (Int, Array[Ty], Array[ValueId])? = match instr.kind {
    StructNew(result~, type_id~, fields~) => {
      if result.to_int() != raw {
        None
      } else {
        match module.find_type(type_id) {
          Some(desc) if desc.kind == KStruct &&
            desc.fields.length() == fields.length() => {
            let types : Array[Ty] = []
            for field in desc.fields {
              types.push(field.ty)
            }
            Some((1, types, fields))
          }
          _ => None
        }
      }
    }
    TupleNew(result~, elems~) => {
      if result.to_int() != raw {
        None
      } else {
        match sroa_value_ty(func, raw) {
          Some(TTuple(types)) if types.length() == elems.length() =>
            Some((2, types, elems))
          _ => None
        }
      }
    }
    EnumNew(result~, type_id~, tag~, payload~) => {
      if result.to_int() != raw {
        None
      } else {
        match sroa_find_enum_case(module, type_id, tag) {
          Some(types) if types.length() == payload.length() =>
            Some((3, types, payload))
          _ => None
        }
      }
    }
    RefCellNew(result~, value~) => {
      if result.to_int() != raw {
        None
      } else {
        match sroa_value_ty(func, raw) {
          Some(TRefCell(inner)) => Some((4, [inner], [value]))
          _ => None
        }
      }
    }
    _ => None
  }
  let (kind, types, initials) = match parsed {
    Some(value) => value
    None => return None
  }
  let node_index = nodes.length()
  nodes.push({
    value: raw,
    kind,
    block: block_index,
    index: instr_index,
    children: [],
  })
  let children : Array[SroaNestedChild] = []
  for i in 0..<types.length() {
    let ty = types[i]
    let initial = initials[i]
    if sroa_field_ok(ty) {
      children.push({
        is_leaf: true,
        leaf_ty: ty,
        initial,
        node_index: -1,
        slot: SlotId::from_int(-1),
      })
    } else {
      let expected_kind = sroa_nested_type_kind(ty)
      if expected_kind == 0 || !initial.is_valid() ||
        initial.to_int() >= defs.use_count.length() ||
        defs.use_count[initial.to_int()] != 1 {
        return sroa_nested_fail(nodes, start)
      }
      let uses = defs.uses[initial.to_int()]
      if uses.length() != 1 {
        return sroa_nested_fail(nodes, start)
      }
      let site = uses[0]
      if site.block != block_index || site.index != instr_index ||
        site.cleanup_index != -1 {
        return sroa_nested_fail(nodes, start)
      }
      let child_raw = initial.to_int()
      let child_block = defs.def_block[child_raw]
      let child_index = defs.def_index[child_raw]
      if child_block < 0 || child_index < 0 {
        return sroa_nested_fail(nodes, start)
      }
      let child_node = match sroa_nested_build_node(
        module, func, defs, nodes, child_raw, child_block, child_index,
        depth + 1,
      ) {
        Some(value) => value
        None => return sroa_nested_fail(nodes, start)
      }
      if nodes[child_node].kind != expected_kind {
        return sroa_nested_fail(nodes, start)
      }
      children.push({
        is_leaf: false,
        leaf_ty: ty,
        initial,
        node_index: child_node,
        slot: SlotId::from_int(-1),
      })
    }
  }
  nodes[node_index] = {
    ..nodes[node_index],
    children,
  }
  Some(node_index)
}

fn sroa_nested_find_child(
  nodes : Array[SroaNestedNode],
  node_index : Int,
  field : Int,
) -> SroaNestedChild? {
  if node_index < 0 || node_index >= nodes.length() || field < 0 ||
    field >= nodes[node_index].children.length() {
    return None
  }
  Some(nodes[node_index].children[field])
}

fn sroa_nested_get_mapping(
  instr : Instr,
  value_node : Array[Int],
  nodes : Array[SroaNestedNode],
  value : ValueId,
) -> Int? {
  let raw = value.to_int()
  if raw < 0 || raw >= value_node.length() {
    return None
  }
  let node = value_node[raw]
  if node < 0 || node >= nodes.length() {
    return None
  }
  let _ = instr
  Some(node)
}

fn sroa_nested_propagate_get(
  instr : Instr,
  value_node : Array[Int],
  nodes : Array[SroaNestedNode],
) -> (Bool, Int) {
  let result = instr.result_id()
  if !result.is_valid() || result.to_int() >= value_node.length() {
    return (false, -1)
  }
  let raw_result = result.to_int()
  let child_node : Int? = match instr.kind {
    StructGet(result~, object~, field~) => {
      if result.to_int() != raw_result {
        None
      } else {
        match sroa_nested_get_mapping(instr, value_node, nodes, object) {
          Some(node) if nodes[node].kind == 1 =>
            match sroa_nested_find_child(nodes, node, field) {
              Some(child) if !child.is_leaf => Some(child.node_index)
              _ => None
            }
          _ => None
        }
      }
    }
    TupleGet(result~, tuple~, index~) => {
      if result.to_int() != raw_result {
        None
      } else {
        match sroa_nested_get_mapping(instr, value_node, nodes, tuple) {
          Some(node) if nodes[node].kind == 2 =>
            match sroa_nested_find_child(nodes, node, index) {
              Some(child) if !child.is_leaf => Some(child.node_index)
              _ => None
            }
          _ => None
        }
      }
    }
    EnumPayload(result~, value=object, index~) => {
      if result.to_int() != raw_result {
        None
      } else {
        match sroa_nested_get_mapping(instr, value_node, nodes, object) {
          Some(node) if nodes[node].kind == 3 =>
            match sroa_nested_find_child(nodes, node, index) {
              Some(child) if !child.is_leaf => Some(child.node_index)
              _ => None
            }
          _ => None
        }
      }
    }
    RefCellGet(result~, cell~) => {
      if result.to_int() != raw_result {
        None
      } else {
        match sroa_nested_get_mapping(instr, value_node, nodes, cell) {
          Some(node) if nodes[node].kind == 4 =>
            match sroa_nested_find_child(nodes, node, 0) {
              Some(child) if !child.is_leaf => Some(child.node_index)
              _ => None
            }
          _ => None
        }
      }
    }
    _ => None
  }
  match child_node {
    Some(node) => {
      if value_node[raw_result] >= 0 && value_node[raw_result] != node {
        return (false, -1)
      }
      let changed = value_node[raw_result] != node
      value_node[raw_result] = node
      (changed, node)
    }
    None => (false, -1)
  }
}

fn sroa_nested_validate_uses(
  func : Function,
  value_node : Array[Int],
  nodes : Array[SroaNestedNode],
) -> Bool {
  for block in func.blocks {
    for instr in block.instrs {
      let result = instr.result_id()
      let is_node_alloc = result.is_valid() &&
        result.to_int() < value_node.length() &&
        value_node[result.to_int()] >= 0
      if is_node_alloc {
        continue
      }
      for used in instr.uses() {
        let raw = used.to_int()
        if raw < 0 || raw >= value_node.length() || value_node[raw] < 0 {
          continue
        }
        let node = value_node[raw]
        let ok = match instr.kind {
          StructGet(object~, field~) | StructSet(object~, field~, ..) =>
            object == used && nodes[node].kind == 1 &&
            sroa_nested_find_child(nodes, node, field) is Some(_)
          TupleGet(tuple~, index~) =>
            tuple == used && nodes[node].kind == 2 &&
            sroa_nested_find_child(nodes, node, index) is Some(_)
          EnumPayload(value=object, index~) =>
            object == used && nodes[node].kind == 3 &&
            sroa_nested_find_child(nodes, node, index) is Some(_)
          EnumPayloadSet(object~, index~, ..) =>
            object == used && nodes[node].kind == 3 &&
            sroa_nested_find_child(nodes, node, index) is Some(_)
          RefCellGet(cell~) =>
            cell == used && nodes[node].kind == 4 &&
            sroa_nested_find_child(nodes, node, 0) is Some(_)
          RefCellSet(cell~, ..) =>
            cell == used && nodes[node].kind == 4 &&
            sroa_nested_find_child(nodes, node, 0) is Some(_)
          _ => false
        }
        if !ok {
          return false
        }
      }
    }
  }
  for action in func.cleanups {
    for arg in action.args {
      let raw = arg.to_int()
      if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
        return false
      }
    }
  }
  true
}

fn sroa_nested_set_writes_ok(
  instr : Instr,
  value_node : Array[Int],
  nodes : Array[SroaNestedNode],
) -> Bool {
  match instr.kind {
    StructSet(object~, field~, value~) => {
      let raw = object.to_int()
      if raw < 0 || raw >= value_node.length() || value_node[raw] < 0 {
        return true
      }
      if value.to_int() >= 0 && value.to_int() < value_node.length() &&
        value_node[value.to_int()] >= 0 {
        return false
      }
      match sroa_nested_find_child(nodes, value_node[raw], field) {
        Some(child) => child.is_leaf && nodes[value_node[raw]].kind == 1
        None => false
      }
    }
    EnumPayloadSet(object~, index~, value~) => {
      let raw = object.to_int()
      if raw < 0 || raw >= value_node.length() || value_node[raw] < 0 {
        return true
      }
      if value.to_int() >= 0 && value.to_int() < value_node.length() &&
        value_node[value.to_int()] >= 0 {
        return false
      }
      match sroa_nested_find_child(nodes, value_node[raw], index) {
        Some(child) => child.is_leaf && nodes[value_node[raw]].kind == 3
        None => false
      }
    }
    RefCellSet(cell~, value~) => {
      let raw = cell.to_int()
      if raw < 0 || raw >= value_node.length() || value_node[raw] < 0 {
        return true
      }
      if value.to_int() >= 0 && value.to_int() < value_node.length() &&
        value_node[value.to_int()] >= 0 {
        return false
      }
      match sroa_nested_find_child(nodes, value_node[raw], 0) {
        Some(child) => child.is_leaf && nodes[value_node[raw]].kind == 4
        None => false
      }
    }
    _ => true
  }
}

fn sroa_nested_append_writes(
  nodes : Array[SroaNestedNode],
  node_index : Int,
  out : Array[Instr],
  pos : SourcePos,
) -> Unit {
  for child in nodes[node_index].children {
    if child.is_leaf {
      out.push({
        ..@ir.instr_slot_write(child.slot, child.initial),
        pos,
      })
    } else {
      sroa_nested_append_writes(nodes, child.node_index, out, pos)
    }
  }
}

fn sroa_nested_rewrite_blocks(
  clone : Function,
  nodes : Array[SroaNestedNode],
  value_node : Array[Int],
) -> Bool {
  for block in clone.blocks {
    let out : Array[Instr] = []
    for instr in block.instrs {
      let result = instr.result_id()
      if result.is_valid() && result.to_int() < value_node.length() &&
        value_node[result.to_int()] >= 0 {
        let node = value_node[result.to_int()]
        if node == 0 {
          sroa_nested_append_writes(nodes, 0, out, instr.pos)
        }
        continue
      }
      let mut replaced = false
      match instr.kind {
        StructGet(result~, object~, field~) => {
          let raw = object.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 1 {
              return false
            }
            match sroa_nested_find_child(nodes, node, field) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_read(result, child.slot),
                  pos: instr.pos,
                })
              } else {
                ()
              }
              None => return false
            }
            replaced = true
          }
        }
        StructSet(object~, field~, value~) => {
          let raw = object.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 1 {
              return false
            }
            match sroa_nested_find_child(nodes, node, field) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_write(child.slot, value),
                  pos: instr.pos,
                })
              } else {
                return false
              }
              None => return false
            }
            replaced = true
          }
        }
        TupleGet(result~, tuple~, index~) => {
          let raw = tuple.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 2 {
              return false
            }
            match sroa_nested_find_child(nodes, node, index) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_read(result, child.slot),
                  pos: instr.pos,
                })
              } else {
                ()
              }
              None => return false
            }
            replaced = true
          }
        }
        EnumPayload(result~, value=object, index~) => {
          let raw = object.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 3 {
              return false
            }
            match sroa_nested_find_child(nodes, node, index) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_read(result, child.slot),
                  pos: instr.pos,
                })
              } else {
                ()
              }
              None => return false
            }
            replaced = true
          }
        }
        EnumPayloadSet(object~, index~, value~) => {
          let raw = object.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 3 {
              return false
            }
            match sroa_nested_find_child(nodes, node, index) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_write(child.slot, value),
                  pos: instr.pos,
                })
              } else {
                return false
              }
              None => return false
            }
            replaced = true
          }
        }
        RefCellGet(result~, cell~) => {
          let raw = cell.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 4 {
              return false
            }
            match sroa_nested_find_child(nodes, node, 0) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_read(result, child.slot),
                  pos: instr.pos,
                })
              } else {
                ()
              }
              None => return false
            }
            replaced = true
          }
        }
        RefCellSet(cell~, value~) => {
          let raw = cell.to_int()
          if raw >= 0 && raw < value_node.length() && value_node[raw] >= 0 {
            let node = value_node[raw]
            if nodes[node].kind != 4 {
              return false
            }
            match sroa_nested_find_child(nodes, node, 0) {
              Some(child) => if child.is_leaf {
                out.push({
                  ..@ir.instr_slot_write(child.slot, value),
                  pos: instr.pos,
                })
              } else {
                return false
              }
              None => return false
            }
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

fn scalarize_nested_aggregates_function(module : Module, func : Function) -> Bool {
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
  let defs = compute_def_use(func)
  for b in 0..<func.blocks.length() {
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      let result = instrs[i].result_id()
      if !result.is_valid() || result.to_int() >= func.values.length() {
        continue
      }
      let raw = result.to_int()
      if !alias.allocation_value[raw] || alias.allocation_escapes[raw] ||
        !alias.allocation_field_exact[raw] {
        continue
      }
      let nodes : Array[SroaNestedNode] = []
      let built = sroa_nested_build_node(
        module, func, defs, nodes, raw, b, i, 0,
      )
      if built is None || nodes.length() <= 1 {
        continue
      }
      let clone = clone_function_for_promotion(func)
      let mut slot_cursor = func.slots.length()
      let leaf_slots : Array[SlotId] = []
      for ni in 0..<nodes.length() {
        for ci in 0..<nodes[ni].children.length() {
          let child = nodes[ni].children[ci]
          if child.is_leaf {
            let id = SlotId::from_int(slot_cursor)
            slot_cursor = slot_cursor + 1
            nodes[ni].children[ci] = { ..child, slot: id }
            leaf_slots.push(id)
            clone.slots.push({
              id,
              name: "标量替换字段" + id.to_int().to_string(),
              ty: child.leaf_ty,
              mutable: true,
              root: false,
              is_param: false,
              line: 0,
              col: 0,
            })
          }
        }
      }
      let value_node : Array[Int] = Array::make(func.values.length(), -1)
      for ni in 0..<nodes.length() {
        value_node[nodes[ni].value] = ni
      }
      let mut changed = true
      let mut rounds = 0
      while changed && rounds < nodes.length() + 4 {
        rounds = rounds + 1
        changed = false
        for block in func.blocks {
          for instr in block.instrs {
            let (did_change, _) = sroa_nested_propagate_get(
              instr, value_node, nodes,
            )
            if did_change {
              changed = true
            }
          }
        }
      }
      let mut valid = true
      for block in func.blocks {
        for instr in block.instrs {
          if !sroa_nested_set_writes_ok(instr, value_node, nodes) {
            valid = false
          }
        }
      }
      if valid {
        valid = sroa_nested_validate_uses(func, value_node, nodes)
      }
      if !valid || !sroa_nested_rewrite_blocks(clone, nodes, value_node) {
        continue
      }
      sroa_drop_unused_slots(clone, leaf_slots)
      ignore(promote_slots_function(clone))
      let mut all_promoted = true
      for slot in leaf_slots {
        if sroa_slot_still_referenced(clone, slot) {
          all_promoted = false
        }
      }
      if !all_promoted {
        continue
      }
      copy_promoted_state(func, clone)
      return true
    }
  }
  false
}

/// 对模块内函数执行聚合标量替换；返回是否发生变化。
pub fn scalarize_aggregates_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if func.is_runtime {
      continue
    }
    for _ in 0..<8 {
      let mut round = false
      if scalarize_aggregates_function(module, func) {
        round = true
        changed = true
      }
      if scalarize_nested_aggregates_function(module, func) {
        round = true
        changed = true
      }
      if !round {
        break
      }
    }
  }
  changed
}
