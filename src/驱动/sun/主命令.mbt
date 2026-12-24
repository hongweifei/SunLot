///|
/// `sun` 命令行入口：解析参数、派发子命令、输出结果与诊断并返回约定退出码。

///|
/// 输出去掉尾部单个换行的文本；空文本跳过输出。
fn emit_stdout(text : String) -> Unit {
  if text.length() == 0 {
    return
  }
  let chars = text.to_array()
  let mut end = chars.length()
  if end > 0 && chars[end - 1] == '\n' {
    end = end - 1
  }
  if end > 0 {
    println(String::from_array(chars[0:end]))
  }
}

///|
/// 按诊断格式输出诊断列表到标准错误。
fn emit_diagnostics(
  diagnostics : Array[@pub.Diagnostic],
  format : @driver.ErrorFormat,
) -> Unit {
  if diagnostics.length() == 0 {
    return
  }
  match format {
    @driver.ErrorFormat::Json =>
      for diag in diagnostics {
        eprintln(@pub.diagnostic_json(diag))
      }
    @driver.ErrorFormat::Text => {
      let text = @driver.diagnostics_text(diagnostics)
      let chars = text.to_array()
      let mut end = chars.length()
      if end > 0 && chars[end - 1] == '\n' {
        end = end - 1
      }
      if end > 0 {
        eprintln(String::from_array(chars[0:end]))
      }
    }
  }
}

///|
/// 执行解析后的子命令。
fn dispatch_command(options : @driver.Options) -> @cmd.CommandOutcome {
  match options.subcommand {
    @driver.Subcommand::Version => @cmd.success_outcome(@pub.version_text())
    @driver.Subcommand::New => @cmd.handle_new(options)
    @driver.Subcommand::Check => @cmd.handle_check(options)
    @driver.Subcommand::Build => @cmd.handle_build(options)
    @driver.Subcommand::Run => @cmd.handle_run(options)
    @driver.Subcommand::Test => @cmd.handle_test(options)
    @driver.Subcommand::Format => @cmd.handle_format(options)
    @driver.Subcommand::Clean => @cmd.handle_clean(options)
    @driver.Subcommand::Add => @cmd.handle_add_module_or_path(options)
    @driver.Subcommand::Remove => @cmd.handle_remove_dependency(options)
    @driver.Subcommand::Lock => @cmd.handle_lock(options)
    @driver.Subcommand::Tree => @cmd.handle_tree(options)
    @driver.Subcommand::Metadata => @cmd.handle_metadata(options)
    @driver.Subcommand::Fetch => @cmd.handle_fetch(options)
    @driver.Subcommand::Update => @cmd.handle_update(options)
  }
}

///|
/// 运行完整命令行：参数为包含程序名的进程参数数组，返回进程退出码。
pub fn run_cli(args : Array[String]) -> Int {
  let command_args : Array[String] = if args.length() > 1 {
    args[1:].to_owned()
  } else {
    []
  }
  let parsed = @driver.parse_command_line(command_args)
  match parsed.options {
    None => {
      let diagnostic = if parsed.message.contains("后端") ||
        parsed.message.contains("目标") || parsed.message.contains("配置档") ||
        parsed.message.contains("--dump-ir") || parsed.message.contains("--ir-out") ||
        parsed.message.contains("IR 转储") {
        @driver.manifest_diagnostic(
          "<命令行>", 1, 1, @driver.SJ_PROFILE, parsed.message,
        )
      } else {
        @driver.config_error(parsed.message)
      }
      let diagnostics = [diagnostic]
      match parsed.error_format {
        @driver.ErrorFormat::Json =>
          for item in diagnostics {
            eprintln(@pub.diagnostic_json(item))
          }
        @driver.ErrorFormat::Text => eprintln(@driver.diagnostics_text(diagnostics))
      }
      @driver.exit_code_of_diagnostics(diagnostics)
    }
    Some(options) => {
      let outcome = dispatch_command(options)
      emit_stdout(outcome.stdout_text)
      emit_diagnostics(outcome.diagnostics, options.error_format)
      outcome.exit_code
    }
  }
}
