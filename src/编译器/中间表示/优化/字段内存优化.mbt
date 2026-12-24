/// 字段内存局部转发与冗余存储消除。
///
/// 仅对已证明非逃逸且只经精确字段操作访问的分配值工作，且只处理字段值
/// 为非受管理标量的读写。在基本块内跟踪已知字段值与最近一次存储位置：
/// 读取命中已知值时删除读取并改写使用；同一字段被再次存储且中间没有屏障时
/// 删除前一次存储。调用、分配、安全点、引用计数、未知内存访问与块终止均作为
/// 屏障清空已知状态，从而对 GC/引用计数可见性与外部副作用保持保守。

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

fn optimize_field_memory_function(func : Function) -> Bool {
  let alias = compute_alias_escape(func)
  let const_ints = collect_const_ints(func)
  let flags : Array[Array[Bool]] = []
  for block in func.blocks {
    flags.push(Array::make(block.instrs.length(), false))
  }
  let alias_values : Array[Int] = Array::make(func.values.length(), -1)
  let mut any_change = false
  for b in 0..<func.blocks.length() {
    let block = func.blocks[b]
    let mut known : Map[String, ValueId] = Map([])
    let mut last_store : Map[String, Int] = Map([])
    let mut instr_index = 0
    for instr in block.instrs {
      let mut handled = false
      match instr.kind {
        StructNew(result~, fields~, ..) => {
          known = Map([])
          last_store = Map([])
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
          last_store = Map([])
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
          last_store = Map([])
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
          last_store = Map([])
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
            let key = fm_key_struct(raw, field)
            match last_store.get(key) {
              Some(prev) if prev >= 0 && prev < flags[b].length() => {
                flags[b][prev] = true
                any_change = true
              }
              _ => ()
            }
            known[key] = value
            last_store[key] = instr_index
          } else {
            known = Map([])
            last_store = Map([])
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
              Some(value) => {
                alias_values[result.to_int()] = fm_resolve(
                  alias_values, value.to_int(),
                )
                flags[b][instr_index] = true
                any_change = true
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
              Some(value) => {
                alias_values[result.to_int()] = fm_resolve(
                  alias_values, value.to_int(),
                )
                flags[b][instr_index] = true
                any_change = true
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
              Some(value) => {
                alias_values[result.to_int()] = fm_resolve(
                  alias_values, value.to_int(),
                )
                flags[b][instr_index] = true
                any_change = true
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
            let key = fm_key_enum(raw, index)
            match last_store.get(key) {
              Some(prev) if prev >= 0 && prev < flags[b].length() => {
                flags[b][prev] = true
                any_change = true
              }
              _ => ()
            }
            known[key] = value
            last_store[key] = instr_index
          } else {
            known = Map([])
            last_store = Map([])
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
              Some(value) => {
                alias_values[result.to_int()] = fm_resolve(
                  alias_values, value.to_int(),
                )
                flags[b][instr_index] = true
                any_change = true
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
            let key = fm_key_refcell(raw)
            match last_store.get(key) {
              Some(prev) if prev >= 0 && prev < flags[b].length() => {
                flags[b][prev] = true
                any_change = true
              }
              _ => ()
            }
            known[key] = value
            last_store[key] = instr_index
          } else {
            known = Map([])
            last_store = Map([])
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
                  Some(value) => {
                    alias_values[result.to_int()] = fm_resolve(
                      alias_values, value.to_int(),
                    )
                    flags[b][instr_index] = true
                    any_change = true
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
              Some(idx) => {
                let key = fm_key_fixed(raw, idx)
                match last_store.get(key) {
                  Some(prev) if prev >= 0 && prev < flags[b].length() => {
                    flags[b][prev] = true
                    any_change = true
                  }
                  _ => ()
                }
                known[key] = value
                last_store[key] = instr_index
              }
              None => {
                known = Map([])
                last_store = Map([])
              }
            }
          } else {
            known = Map([])
            last_store = Map([])
          }
          handled = true
        }
        _ => ()
      }
      if !handled {
        if @ir.has_side_effect(instr) || @ir.is_terminator(instr) {
          known = Map([])
          last_store = Map([])
        }
      }
      instr_index = instr_index + 1
    }
  }
  if !any_change {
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

/// 对模块内函数执行字段内存局部转发与冗余存储消除；返回是否发生变化。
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
