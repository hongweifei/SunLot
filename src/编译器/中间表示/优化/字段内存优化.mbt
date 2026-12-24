/// 字段内存跨块转发与冗余存储消除。
///
/// 仅对已证明非逃逸且只经精确字段操作访问的分配值工作，且只处理字段值
/// 为非受管理标量的读写。前向可用值数据流按所有前驱交集传播已知字段值，
/// 读取命中已知值时删除读取并改写使用；后向活跃性数据流按字段键判断存储
/// 是否在任意路径被读取或可观察屏障使用，从而删除跨块冗余存储。
/// 调用、分配、安全点、引用计数、根/清理/错误、受管理字段写入、动态下标与
/// 未知内存访问均作为屏障，保持 GC/引用计数可见性与外部副作用保守。

fn fm_value_ok(ty : Ty) -> Bool {
  match ty {
    TUnit => false
    _ => !@ir.is_managed(ty)
  }
}

fn fm_eligible(alias : AliasEscapeInfo, raw : Int) -> Bool {
  raw >= 0 && raw < alias.allocation_value.length() &&
  alias.allocation_value[raw] && !alias.allocation_escapes[raw] &&
  alias.allocation_field_exact[raw]
}

fn fm_resolve(alias : Array[Int], raw : Int) -> Int {
  let mut current = raw
  let mut steps = 0
  while current >= 0 && current < alias.length() && alias[current] >= 0 &&
    steps < alias.length() {
    current = alias[current]
    steps = steps + 1
  }
  current
}

fn fm_key_struct(object : Int, field : Int) -> String {
  "s:" + object.to_string() + ":" + field.to_string()
}

fn fm_key_tuple(tuple : Int, index : Int) -> String {
  "t:" + tuple.to_string() + ":" + index.to_string()
}

fn fm_key_enum(object : Int, index : Int) -> String {
  "e:" + object.to_string() + ":" + index.to_string()
}

fn fm_key_refcell(cell : Int) -> String {
  "r:" + cell.to_string()
}

fn fm_key_fixed(array : Int, index : Int) -> String {
  "f:" + array.to_string() + ":" + index.to_string()
}

fn fm_const_index(const_ints : Array[Option[Int]], value : ValueId) -> Int? {
  if !value.is_valid() || value.to_int() >= const_ints.length() {
    return None
  }
  const_ints[value.to_int()]
}

fn fm_instr_barrier(instr : Instr) -> Bool {
  match instr.kind {
    Jump(..) | CondJump(..) | Switch(..) | BranchError(..) | Return(..)
    | Unreachable => false
    TailCall(..) | Raise(..) | ReturnError(..) => true
    _ => @ir.has_side_effect(instr)
  }
}

fn fm_copy_map(source : Map[String, ValueId]) -> Map[String, ValueId] {
  let out : Map[String, ValueId] = Map([])
  for key in source.keys() {
    match source.get(key) {
      Some(value) => out[key] = value
      None => ()
    }
  }
  out
}

fn fm_map_equal(
  left : Map[String, ValueId],
  right : Map[String, ValueId],
) -> Bool {
  let mut left_count = 0
  for _ in left.keys() {
    left_count = left_count + 1
  }
  let mut right_count = 0
  for _ in right.keys() {
    right_count = right_count + 1
  }
  if left_count != right_count {
    return false
  }
  for key in left.keys() {
    match (left.get(key), right.get(key)) {
      (Some(a), Some(b)) => if a != b {
        return false
      }
      _ => return false
    }
  }
  true
}

fn fm_opt_map_equal(
  left : Map[String, ValueId]?,
  right : Map[String, ValueId]?,
) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => fm_map_equal(a, b)
    _ => false
  }
}

fn fm_merge_pred_maps(
  preds : Array[Int],
  out_maps : Array[Map[String, ValueId]?],
) -> Map[String, ValueId]? {
  let mut first : Map[String, ValueId]? = None
  for pred in preds {
    if pred < 0 || pred >= out_maps.length() {
      continue
    }
    match out_maps[pred] {
      None => ()
      Some(incoming) => match first {
        None => first = Some(fm_copy_map(incoming))
        Some(accumulated) => {
          let next : Map[String, ValueId] = Map([])
          for key in accumulated.keys() {
            match (accumulated.get(key), incoming.get(key)) {
              (Some(a), Some(b)) => if a == b {
                next[key] = a
              }
              _ => ()
            }
          }
          first = Some(next)
        }
      }
    }
  }
  first
}

/// 单个块内的字段已知值转移；`record` 为真时同时记录可删除读取与值别名。
fn fm_transfer_block(
  func : Function,
  block_index : Int,
  input : Map[String, ValueId],
  const_ints : Array[Option[Int]],
  alias : AliasEscapeInfo,
  record : Bool,
  flags : Array[Bool],
  alias_values : Array[Int],
) -> Map[String, ValueId] {
  let mut known = fm_copy_map(input)
  let instrs = func.blocks[block_index].instrs
  let mut instr_index = 0
  for instr in instrs {
    let mut handled = false
    match instr.kind {
      StructNew(result~, fields~, ..) => {
        known = Map([])
        let raw = result.to_int()
        if fm_eligible(alias, raw) {
          for i, field in fields {
            if field.is_valid() && field.to_int() < func.values.length() &&
              fm_value_ok(func.values[field.to_int()]) {
              known[fm_key_struct(raw, i)] = field
            }
          }
        }
        handled = true
      }
      TupleNew(result~, elems~) => {
        known = Map([])
        let raw = result.to_int()
        if fm_eligible(alias, raw) {
          for i, elem in elems {
            if elem.is_valid() && elem.to_int() < func.values.length() &&
              fm_value_ok(func.values[elem.to_int()]) {
              known[fm_key_tuple(raw, i)] = elem
            }
          }
        }
        handled = true
      }
      EnumNew(result~, payload~, ..) => {
        known = Map([])
        let raw = result.to_int()
        if fm_eligible(alias, raw) {
          for i, item in payload {
            if item.is_valid() && item.to_int() < func.values.length() &&
              fm_value_ok(func.values[item.to_int()]) {
              known[fm_key_enum(raw, i)] = item
            }
          }
        }
        handled = true
      }
      RefCellNew(result~, value~) => {
        known = Map([])
        let raw = result.to_int()
        if fm_eligible(alias, raw) && value.is_valid() &&
          value.to_int() < func.values.length() &&
          fm_value_ok(func.values[value.to_int()]) {
          known[fm_key_refcell(raw)] = value
        }
        handled = true
      }
      StructSet(object~, field~, value~) => {
        let raw = object.to_int()
        if fm_eligible(alias, raw) && value.is_valid() &&
          value.to_int() < func.values.length() &&
          fm_value_ok(func.values[value.to_int()]) {
          known[fm_key_struct(raw, field)] = value
        } else {
          known = Map([])
        }
        handled = true
      }
      StructGet(result~, object~, field~) => {
        let raw = object.to_int()
        if fm_eligible(alias, raw) && result.is_valid() &&
          result.to_int() < func.values.length() &&
          fm_value_ok(func.values[result.to_int()]) {
          let key = fm_key_struct(raw, field)
          match known.get(key) {
            Some(value) => if record {
              alias_values[result.to_int()] = fm_resolve(
                alias_values, value.to_int(),
              )
              flags[instr_index] = true
            } else {
              ()
            }
            None => ()
          }
        }
        handled = true
      }
      TupleGet(result~, tuple~, index~) => {
        let raw = tuple.to_int()
        if fm_eligible(alias, raw) && result.is_valid() &&
          result.to_int() < func.values.length() &&
          fm_value_ok(func.values[result.to_int()]) {
          let key = fm_key_tuple(raw, index)
          match known.get(key) {
            Some(value) => if record {
              alias_values[result.to_int()] = fm_resolve(
                alias_values, value.to_int(),
              )
              flags[instr_index] = true
            } else {
              ()
            }
            None => ()
          }
        }
        handled = true
      }
      EnumPayload(result~, value=object, index~) => {
        let raw = object.to_int()
        if fm_eligible(alias, raw) && result.is_valid() &&
          result.to_int() < func.values.length() &&
          fm_value_ok(func.values[result.to_int()]) {
          let key = fm_key_enum(raw, index)
          match known.get(key) {
            Some(value) => if record {
              alias_values[result.to_int()] = fm_resolve(
                alias_values, value.to_int(),
              )
              flags[instr_index] = true
            } else {
              ()
            }
            None => ()
          }
        }
        handled = true
      }
      EnumPayloadSet(object~, index~, value~) => {
        let raw = object.to_int()
        if fm_eligible(alias, raw) && value.is_valid() &&
          value.to_int() < func.values.length() &&
          fm_value_ok(func.values[value.to_int()]) {
          known[fm_key_enum(raw, index)] = value
        } else {
          known = Map([])
        }
        handled = true
      }
      RefCellGet(result~, cell~) => {
        let raw = cell.to_int()
        if fm_eligible(alias, raw) && result.is_valid() &&
          result.to_int() < func.values.length() &&
          fm_value_ok(func.values[result.to_int()]) {
          let key = fm_key_refcell(raw)
          match known.get(key) {
            Some(value) => if record {
              alias_values[result.to_int()] = fm_resolve(
                alias_values, value.to_int(),
              )
              flags[instr_index] = true
            } else {
              ()
            }
            None => ()
          }
        }
        handled = true
      }
      RefCellSet(cell~, value~) => {
        let raw = cell.to_int()
        if fm_eligible(alias, raw) && value.is_valid() &&
          value.to_int() < func.values.length() &&
          fm_value_ok(func.values[value.to_int()]) {
          known[fm_key_refcell(raw)] = value
        } else {
          known = Map([])
        }
        handled = true
      }
      FixedArrayGet(result~, array~, index~) => {
        let raw = array.to_int()
        if fm_eligible(alias, raw) && result.is_valid() &&
          result.to_int() < func.values.length() &&
          fm_value_ok(func.values[result.to_int()]) {
          match fm_const_index(const_ints, index) {
            Some(idx) => {
              let key = fm_key_fixed(raw, idx)
              match known.get(key) {
                Some(value) => if record {
                  alias_values[result.to_int()] = fm_resolve(
                    alias_values, value.to_int(),
                  )
                  flags[instr_index] = true
                } else {
                  ()
                }
                None => ()
              }
            }
            None => ()
          }
        }
        handled = true
      }
      FixedArraySet(array~, index~, value~) => {
        let raw = array.to_int()
        if fm_eligible(alias, raw) && value.is_valid() &&
          value.to_int() < func.values.length() &&
          fm_value_ok(func.values[value.to_int()]) {
          match fm_const_index(const_ints, index) {
            Some(idx) => known[fm_key_fixed(raw, idx)] = value
            None => known = Map([])
          }
        } else {
          known = Map([])
        }
        handled = true
      }
      _ => ()
    }
    if !handled && fm_instr_barrier(instr) {
      known = Map([])
    }
    instr_index = instr_index + 1
  }
  known
}

/// 跨块前向字段值转发；返回是否删除读取或改写使用。
fn fm_forward_function(func : Function) -> Bool {
  let alias = compute_alias_escape(func)
  let const_ints = collect_const_ints(func)
  let cfg = compute_cfg(func)
  let n = cfg.block_count
  if n == 0 {
    return false
  }
  let in_maps : Array[Map[String, ValueId]?] = Array::make(n, None)
  let out_maps : Array[Map[String, ValueId]?] = Array::make(n, None)
  let empty_flags : Array[Bool] = []
  let empty_alias : Array[Int] = []
  let mut changed = true
  let mut rounds = 0
  let max_rounds = n * 16 + 32
  while changed && rounds < max_rounds {
    rounds = rounds + 1
    changed = false
    for b in 0..<n {
      let new_in : Map[String, ValueId]? = if b == 0 {
        Some(Map([]))
      } else {
        fm_merge_pred_maps(cfg.predecessors[b], out_maps)
      }
      let new_out : Map[String, ValueId]? = match new_in {
        None => None
        Some(input) =>
          Some(fm_transfer_block(
            func, b, input, const_ints, alias, false, empty_flags,
            empty_alias,
          ))
      }
      if !fm_opt_map_equal(in_maps[b], new_in) ||
        !fm_opt_map_equal(out_maps[b], new_out) {
        in_maps[b] = new_in
        out_maps[b] = new_out
        changed = true
      }
    }
  }
  if changed {
    return false
  }
  let flags : Array[Array[Bool]] = []
  for block in func.blocks {
    flags.push(Array::make(block.instrs.length(), false))
  }
  let alias_values : Array[Int] = Array::make(func.values.length(), -1)
  for b in 0..<n {
    match in_maps[b] {
      Some(input) => {
        let _ = fm_transfer_block(
          func, b, input, const_ints, alias, true, flags[b], alias_values,
        )
      }
      None => ()
    }
  }
  let mut any = false
  for row in flags {
    for item in row {
      if item {
        any = true
      }
    }
  }
  if !any {
    return false
  }
  remove_marked_instructions(func, flags)
  for i in 0..<alias_values.length() {
    if alias_values[i] >= 0 {
      alias_values[i] = fm_resolve(alias_values, alias_values[i])
    }
  }
  rewrite_value_uses(func, alias_values)
  true
}

fn fm_action_for_instr(
  instr : Instr,
  func : Function,
  const_ints : Array[Option[Int]],
  alias : AliasEscapeInfo,
) -> (Int, String) {
  if is_allocation_instruction(instr) {
    return (3, "")
  }
  match instr.kind {
    StructSet(object~, field~, value~) => {
      let raw = object.to_int()
      if fm_eligible(alias, raw) && value.is_valid() &&
        value.to_int() < func.values.length() &&
        fm_value_ok(func.values[value.to_int()]) {
        (2, fm_key_struct(raw, field))
      } else {
        (3, "")
      }
    }
    StructGet(result~, object~, field~) => {
      let raw = object.to_int()
      if fm_eligible(alias, raw) && result.is_valid() &&
        result.to_int() < func.values.length() &&
        fm_value_ok(func.values[result.to_int()]) {
        (1, fm_key_struct(raw, field))
      } else {
        (0, "")
      }
    }
    TupleGet(result~, tuple~, index~) => {
      let raw = tuple.to_int()
      if fm_eligible(alias, raw) && result.is_valid() &&
        result.to_int() < func.values.length() &&
        fm_value_ok(func.values[result.to_int()]) {
        (1, fm_key_tuple(raw, index))
      } else {
        (0, "")
      }
    }
    EnumPayload(result~, value=object, index~) => {
      let raw = object.to_int()
      if fm_eligible(alias, raw) && result.is_valid() &&
        result.to_int() < func.values.length() &&
        fm_value_ok(func.values[result.to_int()]) {
        (1, fm_key_enum(raw, index))
      } else {
        (0, "")
      }
    }
    EnumPayloadSet(object~, index~, value~) => {
      let raw = object.to_int()
      if fm_eligible(alias, raw) && value.is_valid() &&
        value.to_int() < func.values.length() &&
        fm_value_ok(func.values[value.to_int()]) {
        (2, fm_key_enum(raw, index))
      } else {
        (3, "")
      }
    }
    RefCellGet(result~, cell~) => {
      let raw = cell.to_int()
      if fm_eligible(alias, raw) && result.is_valid() &&
        result.to_int() < func.values.length() &&
        fm_value_ok(func.values[result.to_int()]) {
        (1, fm_key_refcell(raw))
      } else {
        (0, "")
      }
    }
    RefCellSet(cell~, value~) => {
      let raw = cell.to_int()
      if fm_eligible(alias, raw) && value.is_valid() &&
        value.to_int() < func.values.length() &&
        fm_value_ok(func.values[value.to_int()]) {
        (2, fm_key_refcell(raw))
      } else {
        (3, "")
      }
    }
    FixedArrayGet(result~, array~, index~) => {
      let raw = array.to_int()
      if fm_eligible(alias, raw) && result.is_valid() &&
        result.to_int() < func.values.length() &&
        fm_value_ok(func.values[result.to_int()]) {
        match fm_const_index(const_ints, index) {
          Some(idx) => (1, fm_key_fixed(raw, idx))
          None => (0, "")
        }
      } else {
        (0, "")
      }
    }
    FixedArraySet(array~, index~, value~) => {
      let raw = array.to_int()
      if fm_eligible(alias, raw) && value.is_valid() &&
        value.to_int() < func.values.length() &&
        fm_value_ok(func.values[value.to_int()]) {
        match fm_const_index(const_ints, index) {
          Some(idx) => (2, fm_key_fixed(raw, idx))
          None => (3, "")
        }
      } else {
        (3, "")
      }
    }
    _ =>
      if fm_instr_barrier(instr) {
        (3, "")
      } else {
        (0, "")
      }
  }
}

fn fm_contains_key(keys : Array[String], key : String) -> Bool {
  for item in keys {
    if item == key {
      return true
    }
  }
  false
}

/// 跨块字段存储活跃性消除；返回是否删除冗余存储。
fn fm_dse_function(func : Function) -> Bool {
  let alias = compute_alias_escape(func)
  let const_ints = collect_const_ints(func)
  let cfg = compute_cfg(func)
  let n = func.blocks.length()
  if n == 0 {
    return false
  }
  let keys : Array[String] = []
  for block in func.blocks {
    for instr in block.instrs {
      let (action, key) = fm_action_for_instr(
        instr, func, const_ints, alias,
      )
      if action == 2 && !fm_contains_key(keys, key) {
        keys.push(key)
      }
    }
  }
  if keys.length() == 0 {
    return false
  }
  let flags : Array[Array[Bool]] = []
  for block in func.blocks {
    flags.push(Array::make(block.instrs.length(), false))
  }
  let mut any = false
  for key in keys {
    let live_in : Array[Bool] = Array::make(n, false)
    let mut changed = true
    let mut rounds = 0
    let max_rounds = n * 8 + 16
    while changed && rounds < max_rounds {
      rounds = rounds + 1
      changed = false
      for b in 0..<n {
        let instrs = func.blocks[b].instrs
        let mut live = false
        for s in cfg.successors[b] {
          if s >= 0 && s < n && live_in[s] {
            live = true
          }
        }
        for step in 0..<instrs.length() {
          let idx = instrs.length() - 1 - step
          let (action, instr_key) = fm_action_for_instr(
            instrs[idx], func, const_ints, alias,
          )
          if action == 3 {
            live = true
          } else if action == 1 && instr_key == key {
            live = true
          } else if action == 2 && instr_key == key {
            live = false
          }
        }
        if live_in[b] != live {
          live_in[b] = live
          changed = true
        }
      }
    }
    if changed {
      return false
    }
    for b in 0..<n {
      let instrs = func.blocks[b].instrs
      let mut live = false
      for s in cfg.successors[b] {
        if s >= 0 && s < n && live_in[s] {
          live = true
        }
      }
      for step in 0..<instrs.length() {
        let idx = instrs.length() - 1 - step
        let (action, instr_key) = fm_action_for_instr(
          instrs[idx], func, const_ints, alias,
        )
        if action == 2 && instr_key == key && !live {
          flags[b][idx] = true
          any = true
        }
        if action == 3 {
          live = true
        } else if action == 1 && instr_key == key {
          live = true
        } else if action == 2 && instr_key == key {
          live = false
        }
      }
    }
  }
  if !any {
    return false
  }
  remove_marked_instructions(func, flags)
  true
}

fn optimize_field_memory_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<8 {
    let mut round_changed = false
    if fm_forward_function(func) {
      round_changed = true
      changed = true
    }
    if fm_dse_function(func) {
      round_changed = true
      changed = true
    }
    if !round_changed {
      break
    }
  }
  changed
}

/// 对模块内函数执行字段内存转发与冗余存储消除；返回是否发生变化。
pub fn optimize_field_memory_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if func.is_runtime {
      continue
    }
    if optimize_field_memory_function(func) {
      changed = true
    }
  }
  changed
}
