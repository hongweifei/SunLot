/// 循环分析：回边、自然循环、嵌套、前导块与出口。
///
/// 仅根据支配关系识别自然循环；不可约控制流保守标记 `irreducible = true`，
/// 循环优化在不可约函数上必须跳过变换。所有块列表按编号升序，保证确定性。

/// 循环回边：从循环体内块跳回循环头。
pub(all) struct LoopBackEdge {
  from : Int
  header : Int
}

/// 单个自然循环。
pub(all) struct NaturalLoop {
  header : Int
  /// 循环体全部块（含循环头），按块编号升序。
  blocks : Array[Int]
  /// 归入该循环头的回边，按 (from, header) 升序。
  back_edges : Array[LoopBackEdge]
  /// 离开循环体的后继块，按块编号升序。
  exits : Array[Int]
  /// 现有前导块编号；不存在时为 -1。
  preheader : Int
  /// 直接外层循环在 `LoopInfo.loops` 中的下标；无外层为 -1。
  parent : Int
  /// 循环嵌套深度，最外层为 1。
  depth : Int
  /// 是否由不可约控制流产生；为真时禁止循环变换。
  irreducible : Bool
}

/// 函数循环分析结果。
pub(all) struct LoopInfo {
  /// 每个块所属循环深度（不包含在任何自然循环中为 0）。
  loop_depth : Array[Int]
  /// 自然循环列表，按循环头编号升序。
  loops : Array[NaturalLoop]
  /// 是否存在不可约循环区域。
  irreducible : Bool
  /// 回边全集，按 (from, header) 升序。
  back_edges : Array[LoopBackEdge]
}

fn loop_contains(blocks : Array[Int], block : Int) -> Bool {
  for item in blocks {
    if item == block {
      return true
    }
  }
  false
}

fn sorted_unique_ints(items : Array[Int]) -> Array[Int] {
  let copy = items.copy()
  copy.mut_view().stable_sort_by(fn(a : Int, b : Int) -> Int {
    if a < b { -1 } else if a > b { 1 } else { 0 }
  })
  let out : Array[Int] = []
  for item in copy {
    if out.length() == 0 || out[out.length() - 1] != item {
      out.push(item)
    }
  }
  out
}

fn natural_loop_blocks(
  cfg : CfgInfo,
  header : Int,
  from : Int,
) -> Array[Int] {
  let in_loop : Array[Bool] = Array::make(cfg.block_count, false)
  let stack : Array[Int] = [from]
  in_loop[header] = true
  in_loop[from] = true
  while stack.length() > 0 {
    let current = match stack.pop() {
      Some(v) => v
      None => break
    }
    for pred in cfg.predecessors[current] {
      if pred >= 0 && pred < cfg.block_count && pred != header && !in_loop[pred] {
        in_loop[pred] = true
        stack.push(pred)
      }
    }
  }
  let out : Array[Int] = []
  for b in 0..<cfg.block_count {
    if in_loop[b] {
      out.push(b)
    }
  }
  out
}

fn loop_parent_index(loops : Array[NaturalLoop], index : Int) -> Int {
  let blocks = loops[index].blocks
  let mut best = -1
  let mut best_len = 0
  for j in 0..<loops.length() {
    if j == index || loops[j].blocks.length() <= blocks.length() {
      continue
    }
    let mut contains = true
    for b in blocks {
      if !loop_contains(loops[j].blocks, b) {
        contains = false
        break
      }
    }
    if contains && (best < 0 || loops[j].blocks.length() < best_len) {
      best = j
      best_len = loops[j].blocks.length()
    }
  }
  best
}

fn loop_preheader(func : Function, cfg : CfgInfo, blocks : Array[Int], header : Int) -> Int {
  let outside : Array[Int] = []
  for pred in cfg.predecessors[header] {
    if !loop_contains(blocks, pred) {
      outside.push(pred)
    }
  }
  if outside.length() != 1 {
    return -1
  }
  let candidate = outside[0]
  if candidate == header || loop_contains(blocks, candidate) {
    return -1
  }
  if cfg.successors[candidate].length() != 1 ||
    cfg.successors[candidate][0] != header {
    return -1
  }
  let instrs = func.blocks[candidate].instrs
  if instrs.length() == 0 {
    return -1
  }
  match instrs[instrs.length() - 1].kind {
    Jump(target~) if target.block.to_int() == header && target.args.length() == 0 =>
      candidate
    _ => -1
  }
}

/// 计算函数的自然循环、嵌套与不可约标记。
pub fn compute_loop_info(func : Function) -> LoopInfo {
  let cfg = compute_cfg(func)
  let dom = compute_dominators(func)
  let n = cfg.block_count
  let back_edges : Array[LoopBackEdge] = []
  for from in 0..<n {
    if !cfg.reachable[from] {
      continue
    }
    for target in cfg.successors[from] {
      if target >= 0 && target < n && cfg.reachable[target] &&
        dom.dominates(target, from) {
        back_edges.push({ from, header: target })
      }
    }
  }
  back_edges.mut_view().stable_sort_by(fn(a : LoopBackEdge, b : LoopBackEdge) -> Int {
    if a.header != b.header {
      return if a.header < b.header { -1 } else { 1 }
    }
    if a.from != b.from { return if a.from < b.from { -1 } else { 1 } }
    0
  })
  let headers : Array[Int] = []
  for edge in back_edges {
    if !loop_contains(headers, edge.header) {
      headers.push(edge.header)
    }
  }
  headers.mut_view().stable_sort_by(fn(a : Int, b : Int) -> Int {
    if a < b { -1 } else if a > b { 1 } else { 0 }
  })
  let loops : Array[NaturalLoop] = []
  for header in headers {
    let edges : Array[LoopBackEdge] = []
    let body_set : Array[Int] = []
    for edge in back_edges {
      if edge.header == header {
        edges.push(edge)
        for b in natural_loop_blocks(cfg, header, edge.from) {
          body_set.push(b)
        }
      }
    }
    let blocks = sorted_unique_ints(body_set)
    let exits : Array[Int] = []
    for b in blocks {
      for succ in cfg.successors[b] {
        if succ >= 0 && succ < n && !loop_contains(blocks, succ) {
          exits.push(succ)
        }
      }
    }
    let preheader = loop_preheader(func, cfg, blocks, header)
    loops.push({
      header,
      blocks,
      back_edges: edges,
      exits: sorted_unique_ints(exits),
      preheader,
      parent: -1,
      depth: 1,
      irreducible: false,
    })
  }
  // 不可约循环检测：含环强连通分量若存在多个外部入口或没有支配全部块的循环头，
  // 则标记为不可约，所有循环优化保守跳过。
  let mut irreducible = false
  for b in 0..<n {
    if !cfg.reachable[b] {
      continue
    }
    // 通过反向可达集合近似强连通分量：b 与可达且可回 b 的块同属环区。
    let forward : Array[Bool] = Array::make(n, false)
    let queue : Array[Int] = [b]
    forward[b] = true
    let mut head = 0
    while head < queue.length() {
      let cur = queue[head]
      head = head + 1
      for succ in cfg.successors[cur] {
        if succ >= 0 && succ < n && cfg.reachable[succ] && !forward[succ] {
          forward[succ] = true
          queue.push(succ)
        }
      }
    }
    let backward : Array[Bool] = Array::make(n, false)
    let rqueue : Array[Int] = [b]
    backward[b] = true
    let mut rhead = 0
    while rhead < rqueue.length() {
      let cur = rqueue[rhead]
      rhead = rhead + 1
      for pred in cfg.predecessors[cur] {
        if pred >= 0 && pred < n && cfg.reachable[pred] && !backward[pred] {
          backward[pred] = true
          rqueue.push(pred)
        }
      }
    }
    let scc : Array[Int] = []
    for x in 0..<n {
      if forward[x] && backward[x] {
        scc.push(x)
      }
    }
    if scc.length() <= 1 {
      // 自环由回边分析处理，不视为不可约。
      continue
    }
    let entries : Array[Int] = []
    for x in scc {
      for pred in cfg.predecessors[x] {
        if !loop_contains(scc, pred) {
          entries.push(x)
          break
        }
      }
    }
    let has_header = entries.length() == 1 &&
      loop_contains(scc, entries[0]) &&
      cfg.predecessors[entries[0]].length() > 0
    let header = if entries.length() == 1 { entries[0] } else { -1 }
    let mut single_header_dominates = header >= 0
    if single_header_dominates {
      for x in scc {
        if !dom.dominates(header, x) {
          single_header_dominates = false
          break
        }
      }
    }
    if !has_header || !single_header_dominates {
      irreducible = true
      break
    }
  }
  let loop_depth : Array[Int] = Array::make(n, 0)
  for index in 0..<loops.length() {
    for b in loops[index].blocks {
      loop_depth[b] = loop_depth[b] + 1
    }
  }
  // 计算父子关系与深度。
  let parents : Array[Int] = Array::make(loops.length(), -1)
  for index in 0..<loops.length() {
    parents[index] = loop_parent_index(loops, index)
  }
  for index in 0..<loops.length() {
    let mut depth = 1
    let mut parent = parents[index]
    let mut steps = 0
    while parent >= 0 && steps < loops.length() {
      depth = depth + 1
      parent = parents[parent]
      steps = steps + 1
    }
    loops[index] = { ..loops[index], parent: parents[index], depth, irreducible }
  }
  { loop_depth, loops, irreducible, back_edges }
}
