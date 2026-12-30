///|
/// MoonBit 源文件前端入口：调用 moonbitlang/parser 解析源码，转换为统一语法树。
/// 解析报告转换为统一中文诊断，遇到第一个报告即就地抛出。
pub fn parse_mbt(
  file : String,
  source : String,
  include_tests? : Bool = true,
) -> @ast.PackageNode raise @pub.CompileError {
  let (impls, reports) = @parser.parse_string(source, name=file)
  if reports.length() > 0 {
    raise @pub.CompileError(mb_report_diagnostic(file, source, reports[0]))
  }
  // 行表按源文件建立一次，位置换算不再逐节点扫描整份源文本。
  reset_line_index(source)
  let items : Array[@ast.TopItem] = []
  for impl_ in impls.to_array() {
    let converted = mb_impl_items(file, source, impl_, include_tests)
    for item in converted {
      items.push(item)
    }
  }
  let expanded : Array[@ast.TopItem] = []
  for item in items {
    expanded.push(item)
    match item.kind {
      @ast.TopItemKind::Struct(decl) => {
        for generated in derive_items_for_decl(
          decl.name, decl.type_params, decl.fields, [], decl.derives, decl.meta,
        ) {
          expanded.push(generated)
        }
      }
      @ast.TopItemKind::Enum(decl) | @ast.TopItemKind::ErrorType(decl) => {
        for generated in derive_items_for_decl(
          decl.name, decl.type_params, [], decl.variants, decl.derives, decl.meta,
        ) {
          expanded.push(generated)
        }
      }
      _ => ()
    }
  }
  let start : @pub.SourcePos = { line: 1, column: 1 }
  let end = source_end_position(source)
  let meta : @ast.NodeMeta = {
    file: file,
    lang: @ast.SourceLang::MoonBit,
    span: { start: start, end: end },
  }
  {
    name: None,
    items: expanded,
    meta: meta,
  }
}

///|
/// 计算源文本结束位置，作为包节点整体位置。
fn source_end_position(source : String) -> @pub.SourcePos {
  let chars = source.to_array()
  let mut line = 1
  let mut column = 1
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == '\r' {
      if index + 1 < chars.length() && chars[index + 1] == '\n' {
        index = index + 1
      }
      line = line + 1
      column = 1
    } else if ch == '\n' {
      line = line + 1
      column = 1
    } else {
      column = column + 1
    }
    index = index + 1
  }
  { line: line, column: column }
}
