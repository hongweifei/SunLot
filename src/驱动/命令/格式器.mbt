///|
/// 源文本规范格式化：统一换行并调用前端统一语法树格式化与差异检查入口。

///|
/// 校验格式化源文件扩展名。
fn ensure_format_source(file : String) -> Result[Unit, @pub.Diagnostic] {
  if @driver.is_source_file(file) {
    Ok(())
  } else {
    Err(
      @driver.config_error(
        "无法格式化「" + file + "」：仅支持扩展名为 .sun 或 .mbt 的源文件。",
      ),
    )
  }
}

///|
/// 按文件扩展名解析并通过统一语法树格式化器输出规范源文本。
pub fn format_source_text(
  file : String,
  source : String,
) -> Result[String, @pub.Diagnostic] {
  match ensure_format_source(file) {
    Err(diag) => Err(diag)
    Ok(_) =>
      try {
        Ok(@entry.format_source(file, source))
      } catch {
        @pub.CompileError(diag) => Err(diag)
      }
  }
}

///|
/// 将前端差异项渲染为中文差异文本。
fn render_format_diffs(
  file : String,
  diffs : Array[@entry.FormatDiff],
) -> String {
  let builder = StringBuilder()
  builder.write_string("文件「" + file + "」存在规范格式差异：\n")
  for diff in diffs {
    builder.write_string("第 " + diff.line.to_string() + " 行：\n")
    builder.write_string("- 原文：" + diff.original + "\n")
    builder.write_string("+ 规范：" + diff.formatted + "\n")
  }
  builder.to_string()
}

///|
/// 按前端格式差异检查入口检查文件格式；差异为空时返回空文本，存在差异时返回中文差异文本。
pub fn format_check_text(
  file : String,
  source : String,
) -> Result[String, @pub.Diagnostic] {
  match ensure_format_source(file) {
    Err(diag) => Err(diag)
    Ok(_) =>
      try {
        let diffs = @entry.check_format_diff_for_file(file, source)
        if diffs.length() == 0 {
          Ok("")
        } else {
          Ok(render_format_diffs(file, diffs))
        }
      } catch {
        @pub.CompileError(diag) => Err(diag)
      }
  }
}
