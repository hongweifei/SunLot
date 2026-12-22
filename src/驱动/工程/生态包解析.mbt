///|
/// 解析 `.mbti` 类型文本为统一语法树类型表达式。
fn mbti_type_expr(text : String) -> @ast.TypeExpr? {
  let trimmed = text.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  let chars = trimmed.to_array()
  if chars.length() > 1 && chars[chars.length() - 1] == '?' {
    let inner = String::from_array(chars[0:chars.length() - 1])
    match mbti_type_expr(inner) {
      Some(inner_expr) => {
        let meta = summary_meta("<接口摘要>", 1)
        return Some({
          kind: @ast.TypeKind::Option(inner_expr),
          meta,
        })
      }
      None => return None
    }
  }
  let meta = summary_meta("<接口摘要>", 1)
  if chars[0] == '(' && chars[chars.length() - 1] == ')' {
    let inner = String::from_array(chars[1:chars.length() - 1])
    let parts = split_top_level(inner, ',')
    if parts.length() == 1 && parts[0].trim().to_owned().length() == 0 {
      return Some({ kind: @ast.TypeKind::Unit, meta })
    }
    let items : Array[@ast.TypeExpr] = []
    for part in parts {
      match mbti_type_expr(part) {
        Some(parsed) => items.push(parsed)
        None => return None
      }
    }
    if items.length() == 1 {
      return Some(items[0])
    }
    return Some({ kind: @ast.TypeKind::Tuple(items), meta })
  }
  // 查找顶层泛型方括号。
  let mut open_index = -1
  let mut depth = 0
  for index, ch in chars {
    if ch == '[' {
      if open_index < 0 {
        open_index = index
      }
      depth = depth + 1
    } else if ch == ']' {
      depth = depth - 1
    }
  }
  if open_index > 0 && depth == 0 && chars[chars.length() - 1] == ']' {
    let base = String::from_array(chars[0:open_index]).trim().to_owned()
    let arg_text = String::from_array(chars[open_index + 1:chars.length() - 1])
    let args : Array[@ast.TypeExpr] = []
    for part in split_top_level(arg_text, ',') {
      match mbti_type_expr(part) {
        Some(parsed) => args.push(parsed)
        None => return None
      }
    }
    return Some({
      kind: @ast.TypeKind::Named(base, None, args),
      meta,
    })
  }
  Some({
    kind: @ast.TypeKind::Named(trimmed, None, []),
    meta,
  })
}

///|
/// 解析一条 `.mbti` 公开函数声明为统一语法树函数声明；识别失败时返回 None。
fn mbti_function_decl(line : String, file : String, line_number : Int) -> @ast.FunctionDecl? {
  let trimmed = line.trim().to_owned()
  if !@pub.text_starts_with(trimmed, "pub fn") {
    return None
  }
  let chars = trimmed.to_array()
  let mut index = skip_spaces(chars, 6)
  let type_params : Array[@ast.TypeParam] = []
  if index < chars.length() && chars[index] == '[' {
    let mut depth = 1
    let begin = index + 1
    index = index + 1
    while index < chars.length() && depth > 0 {
      if chars[index] == '[' {
        depth = depth + 1
      } else if chars[index] == ']' {
        depth = depth - 1
      }
      index = index + 1
    }
    if depth != 0 {
      return None
    }
    let param_text = String::from_array(chars[begin:index - 1])
    for part in split_top_level(param_text, ',') {
      let raw = part.trim().to_owned()
      if raw.length() == 0 {
        continue
      }
      let name_chars = raw.to_array()
      let mut name_end = name_chars.length()
      // 约束部分从 `:` 开始；类型参数解析保留参数名。
      let colon_index = @pub.text_index_of_char(raw, ':')
      if colon_index >= 0 {
        name_end = colon_index
      }
      let name = String::from_array(name_chars[0:name_end]).trim().to_owned()
      if name.length() > 0 {
        type_params.push({
          name,
          constraints: [],
          meta: summary_meta(file, line_number),
        })
      }
    }
  }
  index = skip_spaces(chars, index)
  let name_start = index
  while index < chars.length() && chars[index] != '(' && chars[index] != ' ' {
    index = index + 1
  }
  let name = String::from_array(chars[name_start:index])
  if name.length() == 0 {
    return None
  }
  index = skip_spaces(chars, index)
  if index >= chars.length() || chars[index] != '(' {
    return None
  }
  let param_start = index + 1
  let mut depth = 1
  index = param_start
  while index < chars.length() && depth > 0 {
    let ch = chars[index]
    if ch == '(' {
      depth = depth + 1
    } else if ch == ')' {
      depth = depth - 1
    }
    index = index + 1
  }
  if depth != 0 {
    return None
  }
  let params_text = String::from_array(chars[param_start:index - 1])
  let meta = summary_meta(file, line_number)
  let params : Array[@ast.Param] = []
  let mut param_index = 0
  for part in split_top_level(params_text, ',') {
    let raw = part.trim().to_owned()
    if raw.length() == 0 {
      continue
    }
    // 参数类型取顶层冒号之后内容；冒号缺省时以整体作为类型。
    let mut type_text = raw
    let label = "p" + param_index.to_string()
    // 查找顶层冒号。
    let raw_chars = raw.to_array()
    let mut bracket_depth = 0
    let mut colon_pos = -1
    for pos, ch in raw_chars {
      if ch == '[' || ch == '(' {
        bracket_depth = bracket_depth + 1
      } else if ch == ']' || ch == ')' {
        if bracket_depth > 0 {
          bracket_depth = bracket_depth - 1
        }
      } else if ch == ':' && bracket_depth == 0 {
        colon_pos = pos
        break
      }
    }
    if colon_pos >= 0 {
      type_text = String::from_array(
        raw_chars[colon_pos + 1:raw_chars.length()],
      ).trim().to_owned()
    }
    let param_ty = match mbti_type_expr(type_text) {
      Some(parsed) => parsed
      None => return None
    }
    params.push({
      name: label,
      pattern: None,
      type_expr: Some(param_ty),
      is_mut: false,
      kind: @ast.ParamKind::Positional,
      label: None,
      default_value: None,
      meta,
    })
    param_index = param_index + 1
  }
  let rest = String::from_array(chars[index:chars.length()]).trim().to_owned()
  let mut return_type : @ast.TypeExpr? = None
  if @pub.text_starts_with(rest, "->") {
    let ret_text = String::from_array(rest.to_array()[2:rest.length()]).trim().to_owned()
    // 去掉 `raise ...` 尾部。
    let mut clean_ret = ret_text
    let raise_index = clean_ret.find(" raise ")
    match raise_index {
      Some(position) => {
        let ret_chars = clean_ret.to_array()
        clean_ret = String::from_array(ret_chars[0:position]).trim().to_owned()
      }
      None => ()
    }
    return_type = mbti_type_expr(clean_ret)
  }
  let decl : @ast.FunctionDecl = {
    name,
    kind: @ast.FunctionKind::Extern,
    type_params,
    params,
    return_type,
    body: None,
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_symbols: [],
    meta,
  }
  Some(decl)
}

///|
/// 从 `.mbti` 文本生成合成接口摘要绑定：解析公开函数声明并交给语义层分析生成摘要。
fn load_mbti_interface(
  import_path : String,
  mbti_path : String,
  mbti_text : String,
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let items : Array[@ast.TopItem] = []
  let lines = @pub.text_split_char(@pub.normalize_newlines(mbti_text), '\n')
  let mut line_number = 1
  for line in lines {
    match mbti_function_decl(line, mbti_path, line_number) {
      Some(decl) => {
        let meta = decl.meta
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Function(decl),
          meta,
        })
      }
      None => ()
    }
    line_number = line_number + 1
  }
  let short_name = @pub.path_last_segment(import_path)
  let meta = summary_meta(mbti_path, 1)
  let package_node : @ast.PackageNode = {
    name: Some(short_name),
    items,
    meta,
  }
  let (module_name, _) = @driver.split_package_name(import_path)
  match @check.analyze_package_parts(
    package_node,
    module_name,
    import_path,
    [],
    @builtin.builtin_type_rules(),
  ) {
    Err(diagnostics) => Err(diagnostics)
    Ok(output) =>
      if !output.success || output.diagnostics.length() > 0 {
        Err(output.diagnostics)
      } else {
        let text = @iface.interface_summary_to_text(output.interface_summary)
        @iface.load_interface_summary_text(text)
      }
  }
}

///|
/// 列出目录内的 `.suni` 与 `pkg.generated.mbti` 文件。
fn directory_interface_candidates(directory : String) -> (Array[String], Array[String]) {
  let suni_files : Array[String] = []
  let mbti_files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    if @pub.text_ends_with(name, ".suni") {
      suni_files.push(@pub.path_join(directory, name))
    } else if name == "pkg.generated.mbti" {
      mbti_files.push(@pub.path_join(directory, name))
    }
  }
  (suni_files, mbti_files)
}

///|
/// 在工程根、本地依赖目录与标准库目录中解析生态包目录。
fn resolve_ecosystem_directory(
  import_path : String,
  project_root : String?,
) -> String? {
  let segments = @pub.text_split_char(import_path, '/')
  if segments.length() == 0 {
    return None
  }
  let candidates : Array[String] = []
  // 常规 mooncakes 模块布局：前两段为模块目录，其余为包相对路径。
  if segments.length() >= 2 {
    let module_dir = segments[0] + "/" + segments[1]
    let mut package_rel = ""
    for index in 2..<segments.length() {
      if package_rel.length() > 0 {
        package_rel = package_rel + "/"
      }
      package_rel = package_rel + segments[index]
    }
    match project_root {
      Some(root) => {
        let base = @pub.path_join(@pub.path_join(root, "third_party"), module_dir)
        if package_rel.length() > 0 {
          candidates.push(@pub.path_join(base, package_rel))
        } else {
          candidates.push(base)
        }
      }
      None => ()
    }
  }
  // 核心标准库位于 MoonBit 环境 lib/core。
  if @pub.text_starts_with(import_path, "moonbitlang/core/") {
    let chars = import_path.to_array()
    let rel = String::from_array(chars[17:chars.length()])
    match @env.get_env_var("MOON_HOME") {
      Some(moon_home) =>
        candidates.push(@pub.path_join(@pub.path_join(moon_home, "lib/core"), rel))
      None => ()
    }
    let base_dirs : Array[String] = []
    match @env.current_dir() {
      Some(cwd) => base_dirs.push(@pub.normalize_slashes(cwd))
      None => ()
    }
    let args = @env.args()
    if args.length() > 0 {
      let exe_dir = @pub.path_parent(@pub.normalize_slashes(args[0]))
      if exe_dir.length() > 0 {
        base_dirs.push(exe_dir)
      }
    }
    for base in base_dirs {
      candidates.push(@pub.path_join(base, ".tmp/moon/lib/core/" + rel))
      let mut ancestor = base
      let mut steps = 0
      while ancestor.length() > 0 && steps < 10 {
        steps = steps + 1
        candidates.push(@pub.path_join(ancestor, ".tmp/moon/lib/core/" + rel))
        let parent = @pub.path_parent(@pub.normalize_slashes(ancestor))
        if parent.length() == 0 || parent == ancestor {
          break
        }
        ancestor = parent
      }
    }
  }
  if segments.length() == 2 {
    match project_root {
      Some(root) => {
        candidates.push(@pub.path_join(@pub.path_join(root, "third_party"), import_path))
      }
      None => ()
    }
  }
  for candidate in candidates {
    if @fs.path_exists(candidate) {
      let is_dir = try @fs.is_dir(candidate) catch { _ => false }
      if is_dir {
        return Some(candidate)
      }
    }
  }
  None
}

///|
/// 按导入包路径加载生态包接口摘要绑定。
pub fn load_ecosystem_binding(
  import_path : String,
  project_root : String?,
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory(import_path, project_root) {
    Some(value) => value
    None =>
      return Err([
        @driver.config_error(
          "无法解析包导入「" +
          import_path +
          "」：未在工程本地路径依赖或标准库目录中找到对应包目录。",
        ),
      ])
  }
  let (suni_files, mbti_files) = directory_interface_candidates(directory)
  if suni_files.length() > 0 {
    let text = match @driver.read_text_file(
      suni_files[0],
      @driver.SF_READ_INTERFACE,
      "生态包接口摘要",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    return @iface.load_interface_summary_text(text)
  }
  if mbti_files.length() > 0 {
    let text = match @driver.read_text_file(
      mbti_files[0],
      @driver.SF_READ_CONFIG,
      "生态包接口描述",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    return load_mbti_interface(import_path, mbti_files[0], text)
  }
  Err([
    @driver.config_error(
      "无法加载包导入「" +
      import_path +
      "」的接口摘要：目录「" +
      directory +
      "」不包含 .suni 或 pkg.generated.mbti。",
    ),
  ])
}
