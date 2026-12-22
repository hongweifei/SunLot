///|
/// 基于语义层接口摘要模型生成 `SUNI1` 文本格式的 `.suni` 文件。

///|
/// 将语义输出转换为 `.suni` 文本。
pub fn interface_text_from_output(output : @sem.SemanticOutput) -> String {
  @iface.interface_summary_to_text(output.interface_summary)
}

///|
/// 写出语义输出的 `.suni` 接口摘要。
pub fn write_interface_summary(
  path : String,
  output : @sem.SemanticOutput,
) -> Result[Unit, @pub.Diagnostic] {
  @driver.write_text_file(path, interface_text_from_output(output))
}

///|
/// 从单个源文件解析、语义分析并生成 `.suni` 文本，供接口摘要往返测试使用。
pub fn interface_text_from_source(
  file : String,
  source : String,
  package_name : String,
) -> Result[String, Array[@pub.Diagnostic]] {
  let package_node = try {
    @entry.parse_source(file, source)
  } catch {
    @pub.CompileError(diag) => return Err([diag])
  }
  let (module_name, package_argument) = @driver.split_package_name(package_name)
  match @check.analyze_package_parts(
    package_node,
    module_name,
    package_argument,
    [],
    @builtin.builtin_type_rules(),
  ) {
    Ok(output) =>
      if output.success && output.diagnostics.length() == 0 {
        Ok(interface_text_from_output(output))
      } else {
        Err(output.diagnostics)
      }
    Err(diagnostics) => Err(diagnostics)
  }
}
