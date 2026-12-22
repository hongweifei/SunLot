/// 优化管线。
///
/// 顺序遵循规范：初始校验 → 常量折叠与常量传播 → 死代码删除 → 最终校验。
/// 任一轮校验失败即报告内部错误。

pub fn optimize_module(module : @ir.Module) -> Unit {
  let before = @verify.validate_module(module)
  if !before.通过 {
    abort(before.诊断列表[0].message)
  }
  let _ = fold_module(module)
  let _ = eliminate_dead_module(module)
  let after = @verify.validate_module(module)
  if !after.通过 {
    abort(after.诊断列表[0].message)
  }
}
