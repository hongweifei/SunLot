/// 计算基本块支配关系。

fn compute_dominators(func : Function) -> Array[Array[Bool]] {
  let n = func.blocks.length()
  let dom : Array[Array[Bool]] = []
  for b in 0..<n {
    let row = Array::make(n, true)
    dom.push(row)
  }
  for b in 0..<n {
    for c in 0..<n {
      if b == 0 {
        dom[b][c] = c == 0
      } else {
        dom[b][c] = true
      }
    }
  }
  // 收集前驱。
  let preds : Array[Array[Int]] = []
  for b in 0..<n {
    preds.push([])
  }
  for b in 0..<n {
    let instrs = func.blocks[b].instrs
    if instrs.length() > 0 {
      let term = instrs[instrs.length() - 1]
      for target in term.successors() {
        let tb = target.to_int()
        if tb >= 0 && tb < n {
          preds[tb].push(b)
        }
      }
    }
  }
  let mut changed = true
  while changed {
    changed = false
    for b in 1..<n {
      let ps = preds[b]
      if ps.length() == 0 {
        continue
      }
      for c in 0..<n {
        let mut value = true
        for p in ps {
          if !dom[p][c] {
            value = false
          }
        }
        let new_value = if c == b {
          true
        } else {
          value
        }
        if dom[b][c] != new_value {
          dom[b][c] = new_value
          changed = true
        }
      }
    }
  }
  dom
}

/// 返回每个值的定义位置：定义块编号与块内指令下标（块参数为 -1）。
fn compute_defs(func : Function) -> (Array[Int], Array[Int]) raise ValidationError {
  let def_block : Array[Int] = Array::make(func.values.length(), -1)
  let def_index : Array[Int] = Array::make(func.values.length(), -1)
  for b in 0..<func.blocks.length() {
    for param in func.blocks[b].params {
      let raw = param.to_int()
      check_value_index(func, raw, "基本块参数")
      check(def_block[raw] < 0, "函数“" + func.name + "”值编号 " + raw.to_string() + " 被重复定义。")
      def_block[raw] = b
      def_index[raw] = -1
    }
    let instrs = func.blocks[b].instrs
    for i in 0..<instrs.length() {
      let r = instrs[i].result_id()
      if r.is_valid() {
        let raw = r.to_int()
        check_value_index(func, raw, "指令结果")
        check(def_block[raw] < 0, "函数“" + func.name + "”值编号 " + raw.to_string() + " 被重复定义。")
        def_block[raw] = b
        def_index[raw] = i
      }
    }
  }
  (def_block, def_index)
}

fn check_dominance(
  func : Function,
  dom : Array[Array[Bool]],
  def_block : Array[Int],
  def_index : Array[Int],
  value : Int,
  use_block : Int,
  use_index : Int,
  msg : String,
) -> Unit raise ValidationError {
  let db = def_block[value]
  check(db >= 0, msg + "：使用了未定义的值 " + value.to_string() + "。")
  if db == use_block {
    check(
      def_index[value] < use_index,
      msg + "：值 " + value.to_string() + " 在定义之前被使用。",
    )
  } else {
    check(
      dom[use_block][db],
      msg + "：值 " + value.to_string() + " 的定义未支配其使用位置。",
    )
  }
}

/// 校验单个函数。
