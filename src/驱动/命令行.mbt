///|
/// `sun` 命令行解析：统一子命令、配置档、工作区选择与构建选项。

///|
/// 支持的子命令。
#derive(Eq, @debug.Debug)
pub(all) enum Subcommand {
  Version
  New
  Check
  Build
  Run
  Test
  Format
  Clean
  Add
  Remove
  Lock
  Tree
  Metadata
  Fetch
  Update
}

///|
/// 诊断输出格式。
#derive(Eq, @debug.Debug)
pub(all) enum ErrorFormat {
  Json
  Text
}

///|
/// 中间表示文本转储阶段。
#derive(Eq, @debug.Debug)
pub(all) enum IrDumpStage {
  Lowered
  Merged
  Linked
  Optimized
  Final
  All
}

///|
/// 解析后的命令行选项。
pub(all) struct Options {
  subcommand : Subcommand
  error_format : ErrorFormat
  profile : String
  target : @pub.Target
  backend : String
  opt_level : Int
  debug_info : Bool
  release : Bool
  target_explicit : Bool
  backend_explicit : Bool
  opt_explicit : Bool
  debug_explicit : Bool
  output : String?
  path : String?
  dump_ir : IrDumpStage?
  dump_ir_function : String?
  ir_out : String?
  check_only : Bool
  format_paths : Array[String]
  test_filter : String?
  program_args : Array[String]
  packages : Array[String]
  all_packages : Bool
  locked : Bool
  json_output : Bool
  library : Bool
  add_name : String?
  add_path : String?
  /// 只使用本地缓存，不访问注册表。
  offline : Bool
  /// 要求依赖与本地缓存完全一致。
  frozen : Bool
}

///|
/// 命令行解析结果。
pub(all) struct CommandLineOutcome {
  options : Options?
  error_format : ErrorFormat
  message : String
}

///|
fn command_line_failure(format : ErrorFormat, message : String) -> CommandLineOutcome {
  { options: None, error_format: format, message }
}

///|
fn parse_subcommand_name(text : String) -> Subcommand? {
  match text {
    "version" => Some(Subcommand::Version)
    "new" => Some(Subcommand::New)
    "check" => Some(Subcommand::Check)
    "build" => Some(Subcommand::Build)
    "run" => Some(Subcommand::Run)
    "test" => Some(Subcommand::Test)
    "fmt" => Some(Subcommand::Format)
    "clean" => Some(Subcommand::Clean)
    "add" => Some(Subcommand::Add)
    "remove" => Some(Subcommand::Remove)
    "lock" => Some(Subcommand::Lock)
    "tree" => Some(Subcommand::Tree)
    "metadata" => Some(Subcommand::Metadata)
    "fetch" => Some(Subcommand::Fetch)
    "update" => Some(Subcommand::Update)
    _ => None
  }
}

///|
fn parse_error_format_value(text : String) -> ErrorFormat? {
  match text {
    "json" => Some(ErrorFormat::Json)
    "text" => Some(ErrorFormat::Text)
    _ => None
  }
}

///|
fn option_requires_value(name : String) -> Bool {
  match name {
    "--profile" | "--target" | "--backend" | "--package" | "-p" | "--包" | "-o" |
    "-error-format" | "--error-format" | "--dump-ir" | "--dump-ir-function" |
    "--ir-out" => true
    _ => false
  }
}

///|
fn parse_ir_dump_stage(text : String) -> IrDumpStage? {
  match text {
    "lowered" => Some(IrDumpStage::Lowered)
    "merged" => Some(IrDumpStage::Merged)
    "linked" => Some(IrDumpStage::Linked)
    "optimized" => Some(IrDumpStage::Optimized)
    "final" => Some(IrDumpStage::Final)
    "all" => Some(IrDumpStage::All)
    _ => None
  }
}

///|
/// 解析调用方传入的子命令起命令行参数。
pub fn parse_command_line(args : Array[String]) -> CommandLineOutcome {
  if args.length() == 0 {
    return command_line_failure(
      ErrorFormat::Json,
      "缺少子命令：应为 version、new、check、build、run、test、fmt、clean、add、remove、lock、tree、metadata、fetch 或 update 之一。",
    )
  }
  if @pub.text_starts_with(args[0], "-") {
    return command_line_failure(ErrorFormat::Json, "缺少子命令：首个参数不能是选项。")
  }
  let subcommand = match parse_subcommand_name(args[0]) {
    Some(value) => value
    None =>
      return command_line_failure(
        ErrorFormat::Json,
        "无法识别的子命令「" + args[0] + "」。",
      )
  }
  let mut error_format = ErrorFormat::Json
  let mut profile = "debug"
  let mut target : @pub.Target? = None
  let mut backend : String? = None
  let mut opt_level : Int? = None
  let debug_info : Bool? = None
  let mut target_explicit = false
  let mut backend_explicit = false
  let mut opt_explicit = false
  let debug_explicit = false
  let mut output : String? = None
  let mut dump_ir : IrDumpStage? = None
  let mut dump_ir_function : String? = None
  let mut ir_out : String? = None
  let mut check_only = false
  let positional : Array[String] = []
  let program_args : Array[String] = []
  let packages : Array[String] = []
  let mut all_packages = false
  let mut locked = false
  let mut json_output = false
  let mut library = false
  let mut offline = false
  let mut frozen = false
  let mut after_separator = false
  let mut index = 1
  while index < args.length() {
    let raw = args[index]
    if !after_separator && raw == "--" {
      if subcommand != Subcommand::Run {
        return command_line_failure(error_format, "当前子命令不接受「--」参数分隔符。")
      }
      after_separator = true
      index = index + 1
      continue
    }
    if after_separator {
      program_args.push(raw)
      index = index + 1
      continue
    }
    if !@pub.text_starts_with(raw, "-") {
      positional.push(raw)
      index = index + 1
      continue
    }
    if raw == "--dump-ir" || raw == "--dump-ir-function" || raw == "--ir-out" {
      if subcommand != Subcommand::Check && subcommand != Subcommand::Build {
        return command_line_failure(
          error_format,
          "选项「" + raw + "」仅用于 build 或 check 子命令。",
        )
      }
    }
    if raw == "--check" {
      if subcommand != Subcommand::Format && subcommand != Subcommand::Build {
        return command_line_failure(error_format, "选项「--check」仅用于 build 或 fmt 子命令。")
      }
      check_only = true
      index = index + 1
      continue
    }
    if raw == "--all" || raw == "--全部" {
      all_packages = true
      index = index + 1
      continue
    }
    if raw == "--locked" {
      locked = true
      index = index + 1
      continue
    }
    if raw == "--offline" || raw == "--离线" {
      match subcommand {
        Subcommand::Fetch | Subcommand::Update | Subcommand::Add | Subcommand::Tree |
        Subcommand::Lock => {
          offline = true
          index = index + 1
          continue
        }
        _ =>
          return command_line_failure(
            error_format, "选项「--offline」仅用于 fetch、update、add、tree 或 lock 子命令。",
          )
      }
    }
    if raw == "--frozen" || raw == "--冻结" {
      match subcommand {
        Subcommand::Fetch | Subcommand::Tree | Subcommand::Check | Subcommand::Build |
        Subcommand::Lock => {
          frozen = true
          index = index + 1
          continue
        }
        _ =>
          return command_line_failure(
            error_format, "选项「--frozen」仅用于 fetch、tree、check、build 或 lock 子命令。",
          )
      }
    }
    if raw == "--json" {
      json_output = true
      index = index + 1
      continue
    }
    if raw == "--库" {
      if subcommand != Subcommand::New {
        return command_line_failure(error_format, "选项「--库」仅用于 new 子命令。")
      }
      library = true
      index = index + 1
      continue
    }
    if raw == "-O0" || raw == "-O1" || raw == "-O2" {
      opt_level = match raw {
        "-O0" => Some(0)
        "-O1" => Some(1)
        _ => Some(2)
      }
      opt_explicit = true
      index = index + 1
      continue
    }
    if !option_requires_value(raw) {
      return command_line_failure(error_format, "无法识别的命令行选项「" + raw + "」。")
    }
    if index + 1 >= args.length() {
      return command_line_failure(error_format, "命令行选项「" + raw + "」缺少取值。")
    }
    let value = args[index + 1]
    if value.length() == 0 {
      return command_line_failure(error_format, "命令行选项「" + raw + "」的取值不能为空。")
    }
    index = index + 2
    match raw {
      "-error-format" | "--error-format" =>
        match parse_error_format_value(value) {
          Some(format) => error_format = format
          None =>
            return command_line_failure(error_format, "诊断格式应为 json 或 text。")
        }
      "--profile" => profile = value
      "--target" => {
        match @pub.parse_target(value) {
          Some(parsed) => {
            target = Some(parsed)
            target_explicit = true
          }
          None =>
            return command_line_failure(
              error_format,
              "非法目标三元组「" + value + "」。",
            )
        }
      }
      "--backend" => {
        backend = Some(value)
        backend_explicit = true
      }
      "--package" | "-p" | "--包" => packages.push(value)
      "-o" => output = Some(value)
      "--dump-ir" =>
        match parse_ir_dump_stage(value) {
          Some(stage) => dump_ir = Some(stage)
          None =>
            return command_line_failure(
              error_format,
              "无法识别的 IR 转储阶段「" + value +
              "」：应为 lowered、merged、linked、optimized、final 或 all。",
            )
        }
      "--dump-ir-function" => dump_ir_function = Some(value)
      "--ir-out" => ir_out = Some(value)
      _ => ()
    }
  }
  if all_packages && packages.length() > 0 {
    return command_line_failure(error_format, "选项「--all」与「--package」不能同时使用。")
  }
  if dump_ir is None {
    if dump_ir_function is Some(_) {
      return command_line_failure(
        error_format,
        "选项「--dump-ir-function」需要与「--dump-ir」同时使用。",
      )
    }
    if ir_out is Some(_) {
      return command_line_failure(
        error_format,
        "选项「--ir-out」需要与「--dump-ir」同时使用。",
      )
    }
  }
  let mut path : String? = None
  let mut test_filter : String? = None
  let format_paths : Array[String] = []
  let mut add_name : String? = None
  let mut add_path : String? = None
  match subcommand {
    Subcommand::Version | Subcommand::Lock | Subcommand::Tree | Subcommand::Metadata |
    Subcommand::Fetch | Subcommand::Update => {
      if positional.length() > 0 {
        return command_line_failure(error_format, "该子命令不接受位置参数。")
      }
    }
    Subcommand::New => {
      if positional.length() != 1 {
        return command_line_failure(error_format, "new 子命令需要一个工程目录路径。")
      }
      path = Some(positional[0])
    }
    Subcommand::Check | Subcommand::Build | Subcommand::Clean => {
      if positional.length() > 1 {
        return command_line_failure(error_format, "该子命令最多接受一个路径参数。")
      } else if positional.length() == 1 {
        path = Some(positional[0])
      }
    }
    Subcommand::Run => {
      if positional.length() > 0 {
        path = Some(positional[0])
        for i in 1..<positional.length() {
          program_args.push(positional[i])
        }
      }
    }
    Subcommand::Test => {
      if positional.length() > 1 {
        return command_line_failure(error_format, "test 子命令最多接受一个测试过滤条件。")
      } else if positional.length() == 1 {
        test_filter = Some(positional[0])
      }
    }
    Subcommand::Format => {
      for item in positional {
        format_paths.push(item)
      }
      if format_paths.length() == 0 {
        format_paths.push(".")
      }
    }
    Subcommand::Add => {
      if positional.length() < 1 || positional.length() > 2 {
        return command_line_failure(
          error_format,
          "add 子命令需要 <owner/module[@version]>，或 SunLot 本地依赖的 <名称> <路径>。",
        )
      }
      add_name = Some(positional[0])
      if positional.length() == 2 {
        add_path = Some(positional[1])
      }
    }
    Subcommand::Remove => {
      if positional.length() != 1 {
        return command_line_failure(error_format, "remove 子命令需要一个依赖名称。")
      }
      add_name = Some(positional[0])
    }
  }
  {
    options: Some({
      subcommand,
      error_format,
      profile,
      target: match target {
        Some(value) => value
        None => @pub.default_host_target()
      },
      backend: match backend {
        Some(value) => value
        None => "原生"
      },
      opt_level: match opt_level {
        Some(value) => value
        None => 0
      },
      debug_info: match debug_info {
        Some(value) => value
        None => true
      },
      release: false,
      target_explicit,
      backend_explicit,
      opt_explicit,
      debug_explicit,
      output,
      path,
      dump_ir,
      dump_ir_function,
      ir_out,
      check_only,
      format_paths,
      test_filter,
      program_args,
      packages,
      all_packages,
      locked,
      json_output,
      library,
      add_name,
      add_path,
      offline,
      frozen,
    }),
    error_format,
    message: "",
  }
}
