using @ir {
  type TypeId,
}

/// 聚合标量替换共享辅助：零初始化、精确使用判定、安全点重映射与合成槽位清理。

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

fn sroa_remap_safepoints(
  func : Function,
  index_maps : Array[Array[Int]],
) -> Unit {
  let old = func.safepoints.copy()
  func.safepoints.clear()
  for sp in old {
    let b = sp.block.to_int()
    if b >= 0 && b < index_maps.length() && sp.instr_index >= 0 &&
      sp.instr_index < index_maps[b].length() {
      let mapped = index_maps[b][sp.instr_index]
      if mapped >= 0 {
        func.safepoints.push({ ..sp, instr_index: mapped })
      }
    }
  }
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
