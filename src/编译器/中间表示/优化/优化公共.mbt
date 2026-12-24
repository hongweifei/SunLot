/// 优化遍共享的小型判定与常量下标辅助。
///
/// 集中放置跨遍共享的字段标量判定与常量下标解析，避免优化遍之间依赖
/// 其他遍的私有实现。

fn optimizer_field_scalar_ok(ty : Ty) -> Bool {
  match ty {
    TUnit => false
    _ => !@ir.is_managed(ty)
  }
}

fn collect_const_ints(func : Function) -> Array[Option[Int]] {
  let out : Array[Option[Int]] = Array::make(func.values.length(), None)
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        ConstInt(result~, value~) =>
          if result.is_valid() && result.to_int() < out.length() {
            out[result.to_int()] = Some(value.to_int())
          }
        _ => ()
      }
    }
  }
  out
}

fn const_index_value(
  const_ints : Array[Option[Int]],
  value : ValueId,
) -> Int? {
  if !value.is_valid() || value.to_int() >= const_ints.length() {
    return None
  }
  const_ints[value.to_int()]
}
