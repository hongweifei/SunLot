///|
/// 包清单文件读取：读取并解析单个 `sun.pkg` 文件。

///|
/// 读取并解析单个 `sun.pkg` 文件；解析失败按配置错误报告。
pub fn load_sun_pkg_file(
  path : String,
) -> Result[SunPkgData, @pub.Diagnostic] {
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "包清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match parse_sun_pkg_text(text) {
    Ok(data) => Ok(data)
    Err(message) =>
      if message.contains("后端") {
        Err(
          @driver.backend_selection_error(
            "无法解析包清单「" + path + "」：" + message,
          ),
        )
      } else {
        Err(
          @driver.input_error(
            path,
            @driver.SF_CONFIG_ERROR,
            "无法解析包清单「" + path + "」：" + message,
          ),
        )
      }
  }
}
