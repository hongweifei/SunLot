///|
fn cli_ok(args : Array[String]) -> Options {
  let result = parse_command_line(args)
  match result.options {
    Some(value) => value
    None => abort("预期命令行解析成功，实际错误：" + result.message)
  }
}

///|
fn cli_error(args : Array[String]) -> String {
  let result = parse_command_line(args)
  if result.options is Some(_) {
    abort("预期命令行解析失败")
  }
  result.message
}

///|
test "sun 子命令与构建选项解析" {
  let version = cli_ok(["version"])
  assert_eq(version.subcommand, Subcommand::Version)
  let built = cli_ok([
    "build",
    "--target",
    "linux-aarch64",
    "--backend",
    "原生",
    "--profile",
    "release",
    "-O2",
    "-o",
    "out/app",
    "工程目录",
  ])
  assert_eq(built.subcommand, Subcommand::Build)
  assert_eq(built.target, @pub.Target::LinuxAarch64)
  assert_eq(built.backend, "原生")
  assert_eq(built.profile, "release")
  assert_eq(built.release, false)
  assert_eq(built.opt_level, 2)
  assert_eq(built.output, Some("out/app"))
  assert_eq(built.path, Some("工程目录"))
  let formatted = cli_ok(["fmt", "--check", "src/main.sun", "src/辅助.mbt"])
  assert_eq(formatted.subcommand, Subcommand::Format)
  assert_eq(formatted.check_only, true)
  assert_eq(formatted.format_paths.length(), 2)
  let tested = cli_ok(["test", "加法"])
  assert_eq(tested.subcommand, Subcommand::Test)
  assert_eq(tested.test_filter, Some("加法"))
  let workspace = cli_ok([
    "build", "--all", "--locked", "--profile", "交叉", "--target", "windows-x86_64",
  ])
  assert_eq(workspace.all_packages, true)
  assert_eq(workspace.locked, true)
  assert_eq(workspace.profile, "交叉")
  let locked = cli_ok(["lock", "--locked"])
  assert_eq(locked.subcommand, Subcommand::Lock)
  let metadata = cli_ok(["metadata", "--json", "--profile", "子档"])
  assert_eq(metadata.json_output, true)
  assert_eq(metadata.subcommand, Subcommand::Metadata)
  let added = cli_ok(["add", "依赖甲", "../依赖甲"])
  assert_eq(added.add_name, Some("依赖甲"))
  assert_eq(added.add_path, Some("../依赖甲"))
}

///|
test "sun run 程序参数与分隔符" {
  let separated = cli_ok(["run", "--target", "windows-x86_64", "--", "甲", "--乙"])
  assert_eq(separated.program_args.length(), 2)
  assert_eq(separated.program_args[0], "甲")
  assert_eq(separated.program_args[1], "--乙")
  let direct = cli_ok(["run", "参数一", "参数二"])
  assert_eq(direct.path, Some("参数一"))
  assert_eq(direct.program_args, ["参数二"])
}

///|
test "sun 非法选项、目标与子命令返回配置提示" {
  assert_true(cli_error(["unknown"]).contains("无法识别的子命令"))
  assert_true(cli_error(["--version"]).contains("缺少子命令"))
  assert_true(cli_error(["build", "--target", "native"]).contains("非法目标三元组"))
  assert_true(cli_error(["build", "--target", "wasm32"]).contains("非法目标三元组"))
  assert_true(cli_error(["check", "--target", "wasm32"]).contains("wasm32"))
  let other_backend = cli_ok(["build", "--backend", "其他"])
  assert_eq(other_backend.backend_explicit, true)
  assert_eq(other_backend.backend, "其他")
  assert_true(cli_error(["build", "--unknown"]).contains("无法识别的命令行选项"))
  assert_true(cli_error(["new"]).contains("new 子命令需要"))
  assert_true(cli_error(["fmt", "--check", "--bad"]).contains("无法识别的命令行选项"))
}

///|
test "sun IR 转储选项解析与校验" {
  let stages : Array[(String, IrDumpStage)] = [
    ("lowered", IrDumpStage::Lowered),
    ("merged", IrDumpStage::Merged),
    ("linked", IrDumpStage::Linked),
    ("optimized", IrDumpStage::Optimized),
    ("final", IrDumpStage::Final),
    ("all", IrDumpStage::All),
  ]
  for item in stages {
    let (text, expected) = item
    let built = cli_ok([
      "build", "--dump-ir", text, "--dump-ir-function", "核心", "--ir-out", "ir.txt",
    ])
    assert_eq(built.dump_ir, Some(expected))
    assert_eq(built.dump_ir_function, Some("核心"))
    assert_eq(built.ir_out, Some("ir.txt"))
    let checked = cli_ok(["check", "--dump-ir", text])
    assert_eq(checked.dump_ir, Some(expected))
    assert_eq(checked.dump_ir_function, None)
    assert_eq(checked.ir_out, None)
  }
  let defaults = cli_ok(["build", "工程目录"])
  assert_eq(defaults.dump_ir, None)
  assert_eq(defaults.dump_ir_function, None)
  assert_eq(defaults.ir_out, None)
  let checked_defaults = cli_ok(["check"])
  assert_eq(checked_defaults.dump_ir, None)
  assert_true(cli_error(["build", "--dump-ir"]).contains("缺少取值"))
  assert_true(cli_error(["build", "--dump-ir", ""]).contains("取值不能为空"))
  assert_true(cli_error(["build", "--dump-ir", "unknown"]).contains("IR 转储阶段"))
  assert_true(cli_error(["build", "--dump-ir-function", "核心"]).contains("--dump-ir"))
  assert_true(cli_error(["build", "--ir-out", "ir.txt"]).contains("--dump-ir"))
  for command in ["run", "test", "fmt"] {
    assert_true(
      cli_error([command, "--dump-ir", "lowered"]).contains("仅用于 build 或 check"),
    )
    assert_true(
      cli_error([command, "--dump-ir-function", "核心"]).contains("仅用于 build 或 check"),
    )
    assert_true(
      cli_error([command, "--ir-out", "ir.txt"]).contains("仅用于 build 或 check"),
    )
  }
  let run_separated = cli_ok(["run", "--", "--dump-ir", "lowered"])
  assert_eq(run_separated.program_args, ["--dump-ir", "lowered"])
}
