///|
/// `sun test` 命令处理器：交由编译服务发现、编译并运行测试，仅收口输出与退出码。

///|
/// 执行 `test`：委托编译服务完成测试发现、编译、执行与清单写出。
pub fn handle_test(options : @driver.Options) -> CommandOutcome {
  outcome_from_report(@service.run_tests(options))
}
