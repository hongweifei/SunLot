/// 嵌套非逃逸标量聚合扁平化。
///
/// 仅对根分配非逃逸、字段精确，且内层聚合分配唯一作为父字段值使用、
/// 所有聚合字段读取结果继续只用于精确字段操作的嵌套结构执行扁平化。
/// 叶子必须全部为非受管理标量；嵌套定长数组、受管理叶子、内层多用途或外泄、
/// 写嵌套聚合字段等形状保守跳过。

priv struct SroaNestedChild {
  is_leaf : Bool
  leaf_ty : Ty
  initial : ValueId
  node_index : Int
  slot : SlotId
}

priv struct SroaNestedNode {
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
    if optimizer_field_scalar_ok(ty) {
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
  let index_maps : Array[Array[Int]] = []
  for block in clone.blocks {
    let out : Array[Instr] = []
    let index_map : Array[Int] = Array::make(block.instrs.length(), -1)
    for i in 0..<block.instrs.length() {
      let instr = block.instrs[i]
      let before = out.length()
      let result = instr.result_id()
      if result.is_valid() && result.to_int() < value_node.length() &&
        value_node[result.to_int()] >= 0 {
        let node = value_node[result.to_int()]
        if node == 0 {
          sroa_nested_append_writes(nodes, 0, out, instr.pos)
        }
        index_map[i] = -1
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
        index_map[i] = before
      } else if out.length() > before {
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
      let clone = clone_function_for_transform(func)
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
      copy_transformed_state(func, clone)
      return true
    }
  }
  false
}
