///|
/// `sun` 可执行入口：解析命令行、执行子命令并以约定退出码结束进程。
fn main {
  let code = run_cli(@env.args())
  @env.exit(code)
}
