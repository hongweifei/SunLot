///|
/// `sun build`、`sun check` 与 `sun run` 命令处理器：仅做选项映射、输出与退出码收口。

///|
fn outcome_from_report(report : @service.ServiceReport) -> CommandOutcome {
  finalize_outcome(
    {
      exit_code: report.exit_code,
      diagnostics: report.diagnostics,
      stdout_text: report.stdout_text,
    },
    report.contents,
  )
}

///|
/// 执行 `check`：由编译服务完成工程分析、锁同步与按需中间表示转储。
pub fn handle_check(options : @driver.Options) -> CommandOutcome {
  outcome_from_report(@service.check_project(options))
}

///|
/// 执行 `build`：由编译服务编译工程并写出原生可执行产物。
pub fn handle_build(options : @driver.Options) -> CommandOutcome {
  outcome_from_report(@service.build_project(options))
}

///|
/// 执行 `run`：区分工程路径与程序参数后交由编译服务构建并运行。
pub fn handle_run(options : @driver.Options) -> CommandOutcome {
  let mut project_path = "."
  let program_args : Array[String] = []
  match options.path {
    Some(candidate) =>
      if @fs.path_exists(candidate) {
        project_path = candidate
        for arg in options.program_args {
          program_args.push(arg)
        }
      } else {
        // 位置参数指向现有路径时作为工程路径，其余情况作为程序参数。
        program_args.push(candidate)
        for arg in options.program_args {
          program_args.push(arg)
        }
      }
    None =>
      for arg in options.program_args {
        program_args.push(arg)
      }
  }
  outcome_from_report(
    @service.run_project(options, project_path, program_args),
  )
}
