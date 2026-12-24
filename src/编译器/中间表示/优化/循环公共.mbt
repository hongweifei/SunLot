/// 循环优化遍共享的前导识别、前导实参与常量收集辅助。

fn loop_outside_preheader(
  func : Function,
  cfg : CfgInfo,
  loop_set : Array[Bool],
  header : Int,
) -> Int {
  let outside : Array[Int] = []
  for pred in cfg.predecessors[header] {
    if pred >= 0 && pred < loop_set.length() && !loop_set[pred] {
      outside.push(pred)
    }
  }
  if outside.length() != 1 {
    return -1
  }
  let pred = outside[0]
  if pred < 0 || pred >= func.blocks.length() || !cfg.reachable[pred] {
    return -1
  }
  let instrs = func.blocks[pred].instrs
  if instrs.length() == 0 {
    return -1
  }
  match instrs[instrs.length() - 1].kind {
    Jump(target~) if target.block.to_int() == header => pred
    _ => -1
  }
}

fn loop_preheader_args(func : Function, pred : Int) -> Array[ValueId] {
  let instrs = func.blocks[pred].instrs
  let term = instrs[instrs.length() - 1]
  match term.kind {
    Jump(target~) => target.args
    _ => []
  }
}

fn collect_const_int64_values(func : Function) -> Array[Option[Int64]] {
  let out : Array[Option[Int64]] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        ConstInt(result~, value~) =>
          if result.is_valid() && result.to_int() < out.length() {
            out[result.to_int()] = Some(value)
          }
        _ => ()
      }
    }
  }
  out
}
