///|
/// 执行 `fmt`：按前端统一格式化器写出规范源文本，或按 `--check` 输出差异。

///|
pub fn handle_format(options : @driver.Options) -> CommandOutcome {
  let inputs = options.format_paths.copy()
  let files = match @driver.collect_source_paths(inputs) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if files.length() == 0 {
    return finalize_outcome(
      failure_outcome(@driver.config_error("未找到可格式化的 .sun、.mbt 或 .moon 源文件。")),
      Map([]),
    )
  }
  let contents : Map[String, String] = Map([])
  let diagnostics : Array[@pub.Diagnostic] = []
  let diff_builder = StringBuilder()
  let mut had_changes = false
  for file in files {
    let source = match @driver.read_text_file(file, @driver.SF_READ_SOURCE, "源文件") {
      Ok(text) => text
      Err(diag) => {
        diagnostics.push(diag)
        continue
      }
    }
    contents[file] = source
    if options.check_only {
      let diff = match format_check_text(file, source) {
        Ok(text) => text
        Err(diag) => {
          diagnostics.push(diag)
          continue
        }
      }
      if diff.length() > 0 {
        had_changes = true
        diff_builder.write_string(diff)
      }
    } else {
      let formatted = match format_source_text(file, source) {
        Ok(text) => text
        Err(diag) => {
          diagnostics.push(diag)
          continue
        }
      }
      if formatted == source {
        continue
      }
      had_changes = true
      match @driver.write_text_file(file, formatted) {
        Err(diag) => diagnostics.push(diag)
        Ok(_) => ()
      }
    }
  }
  let exit_code = if diagnostics.length() > 0 {
    0
  } else if options.check_only && had_changes {
    1
  } else {
    0
  }
  finalize_outcome(
    {
      exit_code,
      diagnostics,
      stdout_text: diff_builder.to_string(),
    },
    contents,
  )
}
