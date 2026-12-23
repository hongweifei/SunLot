///|
/// SunLot 规范格式化入口：从统一语法树生成规范 `.sun` 文本。
/// MoonBit 源文件保留原始排版与必要空格，仅统一换行符。

///|
fn package_is_moonbit(pkg : @ast.PackageNode) -> Bool {
  if pkg.meta.lang == @ast.SourceLang::MoonBit {
    return true
  }
  for item in pkg.items {
    if item.meta.lang == @ast.SourceLang::MoonBit {
      return true
    }
  }
  false
}

///|
pub fn format_package(
  pkg : @ast.PackageNode,
  original_text : String,
) -> String {
  if package_is_moonbit(pkg) {
    return normalize_newlines(original_text)
  }
  let ctx = format_context_of(pkg, original_text)
  let lines : Array[String] = []
  for item in pkg.items {
    append_top_item_lines(ctx, item, 0, lines)
  }
  flush_remaining_trivia(ctx, lines, 0)
  if lines.length() == 0 {
    return normalize_newlines(original_text)
  }
  lines.join("\n") + "\n"
}
