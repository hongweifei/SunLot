///|
/// 双前端统一入口：按源文件扩展名分派 SunLot 中文前端与 MoonBit 前端，
/// 汇总为统一包语法树并返回诊断列表。

///|
pub(all) struct SourceFileInput {
  file : String
  source : String
}

///|
pub(all) struct ParsedSource {
  file : String
  lang : @ast.SourceLang
  package : @ast.PackageNode
}

///|
pub(all) struct ParseConfig {
  max_diagnostics_per_file : Int
  continue_on_error : Bool
  include_tests : Bool
  /// 逐文件解析时由调用方（驱动）带入的跨文件声明名，见 `collect_package_declared_names`。
  prescan_names : Array[String]
}

///|
pub fn default_parse_config() -> ParseConfig {
  {
    max_diagnostics_per_file: 200,
    continue_on_error: true,
    include_tests: true,
    prescan_names: [],
  }
}

///|
pub(all) struct ParseOutput {
  package : @ast.PackageNode
  diagnostics : Array[@pub.Diagnostic]
  files : Array[ParsedSource]
  success : Bool
}

///|
fn path_has_suffix(path : String, suffix : String) -> Bool {
  let path_chars = path.to_array()
  let suffix_chars = suffix.to_array()
  if suffix_chars.length() > path_chars.length() {
    return false
  }
  let offset = path_chars.length() - suffix_chars.length()
  let mut index = 0
  while index < suffix_chars.length() {
    if path_chars[offset + index] != suffix_chars[index] {
      return false
    }
    index = index + 1
  }
  true
}

///|
fn is_moonbit_file(file : String) -> Bool {
  path_has_suffix(file, ".mbt") || path_has_suffix(file, ".moon")
}

///|
/// 按路径扩展名判定源语言；`.mbt` 与 `.moon` 均属于 MoonBit 语法，未知扩展名返回 None。
pub fn source_lang_of(file : String) -> @ast.SourceLang? {
  if path_has_suffix(file, ".sun") {
    Some(@ast.SourceLang::SunLot)
  } else if is_moonbit_file(file) {
    Some(@ast.SourceLang::MoonBit)
  } else {
    None
  }
}

///|
fn unsupported_extension_diagnostic(
  file : String,
  source : String,
) -> @pub.Diagnostic {
  @pub.diagnostic(
    file,
    source,
    @pub.position(1, 1),
    @pub.SL_UNSUPPORTED_SYNTAX,
    "无法识别源文件「\{file}」的扩展名：应为「.sun」、「.mbt」或「.moon」。",
  )
}

///|
/// 去掉被同包函数定义覆盖的外部声明。
/// MoonBit 用 `declare fn` 给出外部声明、再用 `#cfg` 选中的 `fn` 提供实现，
/// 两者同名时以带函数体的实现为准。
fn drop_shadowed_external_declarations(
  items : Array[@ast.TopItem],
) -> Array[@ast.TopItem] {
  let defined : Map[String, Bool] = Map([])
  for item in items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => if decl.body is Some(_) {
        defined[decl.name] = true
      }
      _ => ()
    }
  }
  if defined.keys().length() == 0 {
    return items
  }
  let result : Array[@ast.TopItem] = []
  for item in items {
    match item.kind {
      @ast.TopItemKind::Function(decl) =>
        if !(decl.body is None && defined.get(decl.name) is Some(_)) {
          result.push(item)
        }
      _ => result.push(item)
    }
  }
  result
}

///|
/// 解析单个源文件，返回统一语法树包节点；失败时抛出统一诊断错误。
fn parse_source_with_tests(
  file : String,
  source : String,
  include_tests : Bool,
  seed : Array[String],
) -> @ast.PackageNode raise @pub.CompileError {
  if path_has_suffix(file, ".sun") {
    let package_node = @parse.parse_program_with_seed(file, source, seed)
    if include_tests {
      package_node
    } else {
      let kept : Array[@ast.TopItem] = []
      for item in package_node.items {
        match item.kind {
          @ast.TopItemKind::Test(_) => ()
          _ => kept.push(item)
        }
      }
      { ..package_node, items: kept }
    }
  } else if is_moonbit_file(file) {
    @mbt.parse_mbt(file, source, include_tests=include_tests)
  } else {
    raise @pub.CompileError(unsupported_extension_diagnostic(file, source))
  }
}

///|
/// 解析单个源文件，返回统一语法树包节点；失败时抛出统一诊断错误。
pub fn parse_source(
  file : String,
  source : String,
) -> @ast.PackageNode raise @pub.CompileError {
  let seed : Array[String] = if path_has_suffix(file, ".sun") {
    @parse.collect_package_declared_names([source])
  } else {
    []
  }
  parse_source_with_tests(file, source, true, seed)
}

///|
fn package_meta_placeholder(package_name : String) -> @ast.NodeMeta {
  {
    file: package_name,
    lang: @ast.SourceLang::SunLot,
    span: @pub.span(1, 1, 1, 1),
  }
}

///|
/// 汇总同包全部源文件的函数名，供驱动在「逐文件解析」时把跨文件声明名带进每个文件
/// （`ParseConfig::prescan_names`）。只收集名称，切分规则不变。
pub fn collect_package_declared_names(sources : Array[String]) -> Array[String] {
  @parse.collect_package_declared_names(sources)
}

///|
/// 包级统一解析入口：按清单顺序解析源文件，汇总统一语法树并收集诊断。
/// 词法或语法错误通过诊断列表返回，调用方接收诊断值。
pub fn parse_package(
  package_name : String,
  files : Array[SourceFileInput],
  config : ParseConfig,
) -> ParseOutput {
  let diagnostics : Array[@pub.Diagnostic] = []
  let parsed_files : Array[ParsedSource] = []
  let items : Array[@ast.TopItem] = []
  let mut first_meta : @ast.NodeMeta? = None
  if files.length() == 0 {
    let file_label = if package_name.length() > 0 {
      package_name
    } else {
      "<源包>"
    }
    diagnostics.push(
      @pub.diagnostic(
        file_label,
        "",
        @pub.position(1, 1),
        @pub.SL_SYNTAX,
        "源包「\{package_name}」不包含任何源文件：请提供至少一个「.sun」、「.mbt」或「.moon」文件。",
      ),
    )
  }
  // 第一遍：跨同包全部「.sun」文件扫描声明位置（函数名、变量名），汇总成共享的
  // 已登记名称集合；第二遍解析语句体时，调用位置的最长已登记名称即可整体命中，
  // 不再因声明落在别的文件、或落在本文件更靠后的位置而退回关键字截断。
  let package_names : Array[String] = []
  for name in config.prescan_names {
    package_names.push(name)
  }
  for name in @parse.collect_package_declared_names(
    files.map(fn(input) { if path_has_suffix(input.file, ".sun") { input.source } else { "" } }),
  ) {
    package_names.push(name)
  }
  let mut running = true
  for input in files {
    if !running {
      continue
    }
    let lang = match source_lang_of(input.file) {
      Some(value) => value
      None => {
        diagnostics.push(unsupported_extension_diagnostic(input.file, input.source))
        if !config.continue_on_error {
          running = false
        }
        continue
      }
    }
    let result : Result[@ast.PackageNode, @pub.Diagnostic] = try {
      Ok(parse_source_with_tests(input.file, input.source, config.include_tests, package_names))
    } catch {
      @pub.CompileError(diag) => Err(diag)
    }
    match result {
      Ok(node) => {
        if first_meta is None {
          first_meta = Some(node.meta)
        }
        for item in node.items {
          items.push(item)
        }
        parsed_files.push({
          file: input.file,
          lang: lang,
          package: node,
        })
      }
      Err(diag) => {
        let limit = config.max_diagnostics_per_file
        let mut file_diag_count = 0
        for existing in diagnostics {
          if existing.file == input.file {
            file_diag_count = file_diag_count + 1
          }
        }
        if limit == 0 || file_diag_count < limit {
          diagnostics.push(diag)
        } else if file_diag_count == limit {
          diagnostics.push(
            @pub.diagnostic_full(
              input.file,
              @pub.span(1, 1, 1, 1),
              @pub.Severity::Warning,
              @pub.Stage::Syntax,
              @pub.SL_SYNTAX,
              "文件「\{input.file}」的诊断数量达到上限 \{limit} 条，其余诊断已省略。",
              "",
              [],
            ),
          )
        }
        if !config.continue_on_error {
          running = false
        }
      }
    }
  }
  let meta = match first_meta {
    Some(value) => value
    None => package_meta_placeholder(package_name)
  }
  let package_node : @ast.PackageNode = {
    name: Some(package_name),
    items: items,
    meta: meta,
  }
  let mut has_error = false
  for diag in diagnostics {
    if diag.severity == @pub.Severity::Error {
      has_error = true
    }
  }
  {
    package: { ..package_node, items: drop_shadowed_external_declarations(package_node.items) },
    diagnostics: diagnostics,
    files: parsed_files,
    success: !has_error,
  }
}
