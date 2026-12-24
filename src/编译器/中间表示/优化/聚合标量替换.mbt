/// 聚合标量替换（SROA）基础分配路径。
///
/// 对已证明非逃逸且仅通过精确字段操作访问、字段均为非受管理标量的
/// 结构体/元组/枚举载荷/引用单元/定长数组分配，建立临时合成槽位并复用
/// 槽位提升转换为 SSA 值与块参数，随后删除原分配与字段读写。
/// 任何身份/类型/长度观察、受管理字段、动态下标、越界常量下标、未知内存访问、
/// 清理边界或提升失败均保守跳过；函数含不可达块时也跳过。

priv struct SroaTarget {
  value : Int
  kind : Int
  field_count : Int
  field_types : Array[Ty]
  slots : Array[SlotId]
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
                  if !optimizer_field_scalar_ok(field.ty) {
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
                  if !optimizer_field_scalar_ok(ty) {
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
                  if !optimizer_field_scalar_ok(ty) {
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
              Some(TRefCell(inner)) if optimizer_field_scalar_ok(inner) => {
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
                    if type_len == len_value && optimizer_field_scalar_ok(elem) &&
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
  let index_maps : Array[Array[Int]] = []
  for block in clone.blocks {
    let out : Array[Instr] = []
    let index_map : Array[Int] = Array::make(block.instrs.length(), -1)
    for i in 0..<block.instrs.length() {
      let instr = block.instrs[i]
      let before = out.length()
      let mut keep_index = true
      let mut replaced = false
      match instr.kind {
        StructNew(result~, fields~, ..) => {
          let idx = sroa_target_index(targets, result.to_int())
          if idx >= 0 {
            let target = targets[idx]
            keep_index = false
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
            keep_index = false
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
            keep_index = false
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
            keep_index = false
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
            keep_index = false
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
            let field = match const_index_value(const_ints, index) {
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
            let field = match const_index_value(const_ints, index) {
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
        index_map[i] = before
      } else if keep_index && out.length() > before {
        index_map[i] = before
      } else {
        index_map[i] = -1
      }
    }
    block.instrs.clear()
    for instr in out {
      block.instrs.push(instr)
    }
    index_maps.push(index_map)
  }
  sroa_remap_safepoints(clone, index_maps)
  true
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
  let clone = clone_function_for_transform(func)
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
  copy_transformed_state(func, clone)
  true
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
