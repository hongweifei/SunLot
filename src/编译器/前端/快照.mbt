///|
/// 统一语法树规范形式：基于结构化 Debug 表示输出稳定文本，供基线快照比对。
/// 同一输入重复生成的文本完全一致；结构、字段值或源位置变化会反映在快照中。

///|
fn snapshot_normalize_newlines(text : String) -> String {
  let builder = StringBuilder()
  let chars = text.to_array()
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\r' {
      if index + 1 < chars.length() && chars[index + 1] == '\n' {
        index = index + 1
      }
      builder.write_char('\n')
    } else {
      builder.write_char(ch)
    }
    index = index + 1
  }
  builder.to_string()
}

///|
pub fn snapshot_package(pkg : PackageNode) -> String {
  "统一语法树快照 版本=1\n" + snapshot_normalize_newlines(@debug.to_string(pkg))
}

///|
pub fn snapshot_module(mod_node : ModuleNode) -> String {
  "统一语法树模块快照 版本=1\n" + snapshot_normalize_newlines(@debug.to_string(mod_node))
}

///|
pub fn snapshot_diagnostic(diagnostic : @pub.Diagnostic) -> String {
  "前端诊断快照 版本=1\n" + snapshot_normalize_newlines(@debug.to_string(diagnostic))
}
