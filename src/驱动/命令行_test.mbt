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
  let other_backend = cli_ok(["build", "--backend", "其他"])
  assert_eq(other_backend.backend_explicit, true)
  assert_eq(other_backend.backend, "其他")
  assert_true(cli_error(["build", "--unknown"]).contains("无法识别的命令行选项"))
  assert_true(cli_error(["new"]).contains("new 子命令需要"))
  assert_true(cli_error(["fmt", "--check", "--bad"]).contains("无法识别的命令行选项"))
}
