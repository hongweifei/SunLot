///|
/// 命令执行结果结构、诊断回填排序与退出码映射。

///|
/// 单个子命令的执行结果：退出码、诊断列表与标准输出文本。
pub(all) struct CommandOutcome {
  exit_code : Int
  diagnostics : Array[@pub.Diagnostic]
  stdout_text : String
}

///|
/// 构造成功结果。
pub fn success_outcome(stdout_text : String) -> CommandOutcome {
  { exit_code: 0, diagnostics: [], stdout_text }
}

///|
/// 构造包含一条问题的失败结果。
pub fn failure_outcome(diagnostic : @pub.Diagnostic) -> CommandOutcome {
  { exit_code: 0, diagnostics: [diagnostic], stdout_text: "" }
}

///|
/// 回填源行并稳定排序去重，按诊断映射退出码。
pub fn finalize_outcome(
  outcome : CommandOutcome,
  source_map : Map[String, String],
) -> CommandOutcome {
  let backfilled = @driver.backfill_source_lines(outcome.diagnostics, source_map)
  let diagnostics = @driver.sort_and_dedup_diagnostics(backfilled)
  let mapped = @driver.exit_code_of_diagnostics(diagnostics)
  let exit_code = if mapped != 0 { mapped } else { outcome.exit_code }
  { exit_code, diagnostics, stdout_text: outcome.stdout_text }
}
