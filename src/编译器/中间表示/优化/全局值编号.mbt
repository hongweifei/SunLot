/// 基于支配树的全局公共子表达式消除。
///
/// 沿支配树携带表达式值编号表，在支配块内复用完全相同的纯计算；
/// 表在进入子块时复制，退出子块后不影响兄弟分支。替换只改写使用，
/// 重复定义由后续死代码删除移除；内存读写、分配、调用、陷阱与浮点
/// 交换律差异均不参与合并。

fn gvn_visit(
  func : Function,
  block_index : Int,
  dom : DominatorInfo,
  const_tokens : Array[String?],
  canonical : Array[Int],
  alias : Array[Int],
  table : Map[String, Int],
) -> Bool {
  let mut changed = false
  let block = func.blocks[block_index]
  for instr in block.instrs {
    let result = instr.result_id()
    if !result.is_valid() || result.to_int() >= func.values.length() {
      continue
    }
    let raw_result = result.to_int()
    match expression_key(instr, func, const_tokens, canonical) {
      Some(key) =>
        match table.get(key) {
          Some(existing) =>
            if existing != raw_result {
              alias[raw_result] = existing
              canonical[raw_result] = resolve_canonical(canonical, existing)
              changed = true
            }
          None => table[key] = raw_result
        }
      None => ()
    }
  }
  for child in dom.children[block_index] {
    let child_table = table.copy()
    if gvn_visit(func, child, dom, const_tokens, canonical, alias, child_table) {
      changed = true
    }
  }
  changed
}

fn gvn_function(func : Function) -> Bool {
  let dom = compute_dominators(func)
  let const_tokens = direct_constant_tokens(func)
  let canonical = identity_map(func.values.length())
  let alias = identity_map(func.values.length())
  let table : Map[String, Int] = Map([])
  let changed = if func.blocks.length() > 0 {
    gvn_visit(func, 0, dom, const_tokens, canonical, alias, table)
  } else {
    false
  }
  let resolved = resolve_value_map(alias)
  if has_use_change(func, resolved) {
    rewrite_value_uses(func, resolved)
    true
  } else {
    changed
  }
}

/// 对单个函数执行全局值编号；返回是否发生变化。
pub fn eliminate_gvn_function(func : Function) -> Bool {
  let mut changed = false
  for _ in 0..<16 {
    if gvn_function(func) {
      changed = true
    } else {
      break
    }
  }
  changed
}

/// 对整个模块执行全局值编号。
pub fn eliminate_gvn_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && eliminate_gvn_function(func) {
      changed = true
    }
  }
  changed
}
