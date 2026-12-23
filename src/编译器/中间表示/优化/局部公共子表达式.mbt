/// 局部公共子表达式消除。
///
/// 在同一基本块内复用相同纯计算的结果；只处理可安全删除的纯计算，
/// 并保留首次定义的位置。重复定义本身由后续死代码删除移除。

fn cse_key(instr : Instr, func : Function) -> String? {
  if !is_dead_removable(instr) {
    return None
  }
  let result = instr.result_id()
  if !result.is_valid() || result.to_int() >= func.values.length() {
    return None
  }
  let rty = @ir.ty_name(func.value_ty_at(result))
  let suffix = "|" + rty
  match instr.kind {
    IntBin(op~, lhs~, rhs~, ..) =>
      Some("intbin|" + @ir.int_bin_name(op) + "|" + lhs.to_int().to_string() + "|" +
        rhs.to_int().to_string() + suffix)
    IntNeg(src~, ..) =>
      Some("intneg|" + src.to_int().to_string() + suffix)
    IntCmp(pred~, lhs~, rhs~, ..) => {
      let lty = if lhs.is_valid() && lhs.to_int() < func.values.length() {
        @ir.ty_name(func.value_ty_at(lhs))
      } else {
        "?"
      }
      Some("intcmp|" + @ir.pred_name(pred) + "|" + lhs.to_int().to_string() + "|" +
        rhs.to_int().to_string() + "|" + lty + suffix)
    }
    Convert(op~, src~, ..) => {
      let sty = if src.is_valid() && src.to_int() < func.values.length() {
        @ir.ty_name(func.value_ty_at(src))
      } else {
        "?"
      }
      Some("convert|" + @ir.convert_name(op) + "|" + src.to_int().to_string() + "|" +
        sty + suffix)
    }
    BoolNot(src~, ..) =>
      Some("boolnot|" + src.to_int().to_string() + suffix)
    BoolBin(op~, lhs~, rhs~, ..) =>
      Some("boolbin|" + @ir.bool_bin_name(op) + "|" + lhs.to_int().to_string() + "|" +
        rhs.to_int().to_string() + suffix)
    FloatBin(op~, lhs~, rhs~, ..) =>
      Some("floatbin|" + @ir.float_bin_name(op) + "|" + lhs.to_int().to_string() +
        "|" + rhs.to_int().to_string() + suffix)
    FloatNeg(src~, ..) =>
      Some("floatneg|" + src.to_int().to_string() + suffix)
    FloatCmp(pred~, lhs~, rhs~, ..) => {
      let lty = if lhs.is_valid() && lhs.to_int() < func.values.length() {
        @ir.ty_name(func.value_ty_at(lhs))
      } else {
        "?"
      }
      Some("floatcmp|" + @ir.pred_name(pred) + "|" + lhs.to_int().to_string() + "|" +
        rhs.to_int().to_string() + "|" + lty + suffix)
    }
    VectorMake(low~, high~, ..) =>
      Some("vecmake|" + low.to_int().to_string() + "|" + high.to_int().to_string() + suffix)
    VectorSplat(value~, shape~, ..) =>
      Some("vecsplat|" + value.to_int().to_string() + "|" + @ir.vec_shape_name(shape) +
        suffix)
    VectorHalfExtract(vector~, half~, ..) =>
      Some("vechalf|" + vector.to_int().to_string() + "|" +
        (if half is LowHalf { "lo" } else { "hi" }) + suffix)
    RefIsNull(value~, ..) =>
      Some("refnull|" + value.to_int().to_string() + suffix)
    RefNonNull(value~, ..) =>
      Some("refnonnull|" + value.to_int().to_string() + suffix)
    PtrOffset(ptr~, offset~, ..) =>
      Some("ptroffset|" + ptr.to_int().to_string() + "|" + offset.to_int().to_string() + suffix)
    _ => None
  }
}

fn cse_function(func : Function) -> Bool {
  let alias : Array[Int] = identity_map(func.values.length())
  let mut changed = false
  for block in func.blocks {
    let table : Map[String, Int] = Map([])
    for instr in block.instrs {
      let result = instr.result_id()
      if !result.is_valid() {
        continue
      }
      let raw_result = result.to_int()
      match cse_key(instr, func) {
        Some(key) => match table.get(key) {
          Some(existing) => {
            if existing != raw_result {
              alias[raw_result] = existing
            }
          }
          None => table[key] = raw_result
        }
        None => ()
      }
    }
  }
  let resolved = resolve_value_map(alias)
  if has_use_change(func, resolved) {
    rewrite_value_uses(func, resolved)
    changed = true
  }
  changed
}

/// 对整个模块执行局部公共子表达式消除。
pub fn eliminate_cse_module(module : Module) -> Bool {
  let mut changed = false
  for func in module.functions {
    if !func.is_runtime && cse_function(func) {
      changed = true
    }
  }
  changed
}
