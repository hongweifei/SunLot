///|
/// 生态源码包依赖图：从工程包导入、生态包清单与接口摘要中发现传递本地源码依赖。

///|
/// 依赖图节点：包路径与已解析的目录、源码、接口和依赖集合。
struct EcosystemDependencyNode {
  path : String
  info : @ecoiface.EcosystemPackageInfo
}

///|
/// 去重并按字典序排列包路径。
fn sorted_unique_paths(paths : Array[String]) -> Array[String] {
  let sorted = paths.copy()
  sorted.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let result : Array[String] = []
  for path in sorted {
    if path.length() == 0 {
      continue
    }
    let mut duplicate = false
    for existing in result {
      if existing == path {
        duplicate = true
      }
    }
    if !duplicate {
      result.push(path)
    }
  }
  result
}

///|
/// 收集从初始导入可达的全部生态包节点；跳过工程自带包与运行库映射包。
fn collect_ecosystem_dependency_nodes(
  roots : @proj.PackageRoots,
  seeds : Array[String],
  project_packages : Map[String, Bool],
) -> Result[Map[String, EcosystemDependencyNode], Array[@pub.Diagnostic]] {
  let nodes : Map[String, EcosystemDependencyNode] = Map([])
  let queue : Array[String] = sorted_unique_paths(seeds)
  let queued : Map[String, Bool] = Map([])
  for path in queue {
    queued[path] = true
  }
  let mut index = 0
  while index < queue.length() {
    let path = queue[index]
    index = index + 1
    if project_packages.get(path) is Some(_) {
      continue
    }
    if nodes.get(path) is Some(_) {
      continue
    }
    let info = match @ecoiface.ecosystem_package_info(roots, path) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    let dependencies = sorted_unique_paths(info.dependencies)
    nodes[path] = { path, info }
    if @lower.生态包使用编译器内建(path) {
      continue
    }
    for dependency in dependencies {
      if queued.get(dependency) is None &&
        project_packages.get(dependency) is None {
        queued[dependency] = true
        queue.push(dependency)
      }
    }
  }
  Ok(nodes)
}

///|
/// 判断接口绑定是否声明了可消费的公开符号。
fn interface_binding_has_symbols(
  binding : @iface.LoadedModuleBinding,
) -> Bool {
  let summary = binding.interface_summary
  summary.functions.length() > 0 ||
  summary.values.length() > 0 ||
  summary.types.length() > 0 ||
  summary.error_types.length() > 0 ||
  summary.traits.length() > 0 ||
  summary.impls.length() > 0
}
///|
/// 提取源码文本中 `#doc(hidden)` 标注的公开函数名。
/// `.mbti` 不导出这类符号，依赖方仅在源码实际提及它们时才必须装载源码。
fn source_text_hidden_public_function_names(text : String) -> Array[String] {
  let lines = @pub.text_split_char(text, '\n')
  let names : Array[String] = []
  for index in 0..<lines.length() {
    let trimmed = lines[index].trim()
    if trimmed == "#doc(hidden)" || trimmed.has_prefix("#doc(hidden)") {
      let mut cursor = index + 1
      let limit = if index + 8 < lines.length() {
        index + 8
      } else {
        lines.length()
      }
      while cursor < limit {
        let candidate = lines[cursor].trim()
        if candidate.length() == 0 || candidate.has_prefix("///") ||
          candidate.has_prefix("#") {
          cursor = cursor + 1
          continue
        }
        if !candidate.has_prefix("pub fn ") && !candidate.has_prefix("pub fn\t") {
          cursor = cursor + 1
          continue
        }
        let chars = candidate.to_array()
        let char_len = chars.length()
        let mut i = 7
        while i < char_len && (chars[i] == ' ' || chars[i] == '\t') {
          i = i + 1
        }
        if i < char_len && chars[i] == '[' {
          let mut depth = 0
          while i < char_len {
            if chars[i] == '[' {
              depth = depth + 1
            } else if chars[i] == ']' {
              depth = depth - 1
              i = i + 1
              if depth == 0 {
                break
              }
              continue
            }
            i = i + 1
          }
          while i < char_len && (chars[i] == ' ' || chars[i] == '\t') {
            i = i + 1
          }
        }
        let start = i
        while i < char_len && chars[i] != '(' && chars[i] != ' ' &&
          chars[i] != '\t' && chars[i] != '[' && chars[i] != '<' &&
          chars[i] != '{' {
          i = i + 1
        }
        let token = String::from_array(chars[start:i])
        if token.length() > 0 {
          names.push(token)
          let segments = @pub.text_split_char(token, ':')
          if segments.length() > 1 {
            let tail = segments[segments.length() - 1]
            if tail.length() > 0 && tail != token {
              names.push(tail)
            }
          }
        }
        break
      }
    }
  }
  names
}

///|
/// 判断源码文本中是否存在 `#doc(hidden)` 标注的公开函数。
/// `.mbti` 不导出这类符号，依赖方必须改从本地源码分析。
fn source_text_has_hidden_public_function(text : String) -> Bool {
  source_text_hidden_public_function_names(text).length() > 0
}

///|
/// 读取本地源码中声明的接口摘要不可见公开函数名。
fn source_hidden_public_function_names(
  info : @ecoiface.EcosystemPackageInfo,
) -> Array[String] {
  let names : Array[String] = []
  if !info.has_source() {
    return names
  }
  for file in info.files {
    if !@pub.text_ends_with(file, ".mbt") &&
      !@pub.text_ends_with(file, ".moon") &&
      !@pub.text_ends_with(file, ".sun") {
      continue
    }
    let text = try {
      @fs.read_file_to_string(file)
    } catch {
      _ => ""
    }
    for name in source_text_hidden_public_function_names(text) {
      names.push(name)
    }
  }
  names
}

///|
/// 判断本地源码是否声明了接口摘要不可见的公开函数。
fn source_has_hidden_public_function(
  info : @ecoiface.EcosystemPackageInfo,
) -> Bool {
  source_hidden_public_function_names(info).length() > 0
}

///|
/// 把再导出声明里的包名解析为导入路径：含路径分隔符时按完整路径，否则查清单导入的别名。
fn resolve_reexport_target_path(
  alias : String,
  imports : Array[@proj.SunPkgImport],
) -> String? {
  if alias.contains("/") {
    return Some(alias)
  }
  for item in imports {
    let surface_alias = if item.package_alias.length() > 0 {
      item.package_alias
    } else {
      @pub.path_last_segment(item.path)
    }
    if surface_alias == alias || item.path == alias {
      return Some(item.path)
    }
  }
  None
}
///|
/// 解析本地源码中的再导出声明，返回「目标包路径 → 再导出的值名」。
/// 源码缺失或解析失败时返回空表，交由既有的接口摘要路径处理。
fn source_reexport_targets(
  info : @ecoiface.EcosystemPackageInfo,
) -> Array[(String, Array[String])] {
  let result : Array[(String, Array[String])] = []
  if !info.has_source() {
    return result
  }
  let contents = match read_source_contents(info.files) {
    Ok(value) => value
    Err(_) => return result
  }
  // 源码未出现再导出关键字时无需解析语法树：该关键字只出现在 `using` 声明中。
  let mut has_using = false
  for file in info.files {
    match contents.get(file) {
      Some(text) => if text.contains("using") {
        has_using = true
      }
      None => ()
    }
  }
  if !has_using {
    return result
  }
  let node = match parse_package_node_with_options(
    info.import_path,
    info.files,
    contents,
    false,
  ) {
    Ok(value) => value
    Err(_) => return result
  }
  for item in node.items {
    match item.kind {
      @ast.TopItemKind::Using(decl) => {
        let target = match resolve_reexport_target_path(decl.path, info.imports) {
          Some(value) => value
          None => continue
        }
        let mut merged = false
        for index in 0..<result.length() {
          let (path, names) = result[index]
          if path == target {
            for name in decl.values {
              names.push(name)
            }
            merged = true
          }
        }
        if !merged {
          let names : Array[String] = []
          for name in decl.values {
            names.push(name)
          }
          result.push((target, names))
        }
      }
      _ => ()
    }
  }
  result
}
///|
/// 判断接口摘要是否声明了指定名称的泛型函数。
fn interface_declares_generic_function(
  binding : @iface.LoadedModuleBinding,
  name : String,
) -> Bool {
  for func in binding.interface_summary.functions {
    if func.name == name && func.type_params.length() > 0 {
      return true
    }
  }
  false
}
///|
/// 判断接口摘要是否声明了指定名称的函数。
fn interface_declares_function(
  binding : @iface.LoadedModuleBinding,
  name : String,
) -> Bool {
  for func in binding.interface_summary.functions {
    if func.name == name {
      return true
    }
  }
  false
}
///|
/// 筛选目标包源码可补全的泛型再导出名：
/// 本包接口摘要声明了该泛型函数，目标包接口摘要声明了同名函数。
fn generic_reexport_names(
  parent : @iface.LoadedModuleBinding,
  target : @iface.LoadedModuleBinding,
  names : Array[String],
) -> Array[String] {
  let result : Array[String] = []
  for name in names {
    if !interface_declares_generic_function(parent, name) {
      continue
    }
    if !interface_declares_function(target, name) {
      continue
    }
    let mut repeated = false
    for existing in result {
      if existing == name {
        repeated = true
      }
    }
    if !repeated {
      result.push(name)
    }
  }
  result
}
///|
/// 为直接导入的源码包补写泛型再导出声明：
/// 接口摘要把再导出的泛型函数记作本包函数，语义因此把调用绑定到本包，
/// 而泛型源码仓库只登记声明包，单态化会查不到函数体。
/// 补写后调用绑定到声明包，与本包源码里 `pub using` 的语义一致。
fn inject_generic_reexport_using(
  roots : @proj.PackageRoots,
  info : @ecoiface.EcosystemPackageInfo,
  binding : @iface.LoadedModuleBinding,
) -> @iface.LoadedModuleBinding {
  let dependencies : Array[String] = []
  for dependency in binding.interface_summary.dependencies {
    dependencies.push(dependency)
  }
  let removed : Map[String, Bool] = Map([])
  let using_items : Array[@ast.TopItem] = []
  for pair in source_reexport_targets(info) {
    let (target, names) = pair
    if @lower.生态包使用编译器内建(target) {
      continue
    }
    let target_info = match @ecoiface.ecosystem_package_info(roots, target) {
      Ok(value) => value
      Err(_) => continue
    }
    if !target_info.has_source() {
      continue
    }
    let target_binding = match target_info.binding {
      Some(value) => value
      None => continue
    }
    let kept = generic_reexport_names(binding, target_binding, names)
    if kept.length() == 0 {
      continue
    }
    for name in kept {
      removed[name] = true
    }
    let mut has_dependency = false
    for dependency in dependencies {
      if dependency == target {
        has_dependency = true
      }
    }
    if !has_dependency {
      dependencies.push(target)
    }
    let meta = match binding.module_node.packages.length() {
      length => if length > 0 {
        binding.module_node.packages[0].meta
      } else {
        binding.module_node.meta
      }
    }
    using_items.push(@ast.TopItem::{
      kind: @ast.TopItemKind::Using(@ast.UsingDecl::{
        path: target,
        package_alias: None,
        values: kept,
        types: [],
        traits: [],
        visibility: @ast.Visibility::Public,
        meta: meta,
      }),
      meta: meta,
    })
  }
  if using_items.length() == 0 {
    return binding
  }
  let packages : Array[@ast.PackageNode] = []
  for pkg in binding.module_node.packages {
    let items : Array[@ast.TopItem] = []
    for item in pkg.items {
      match item.kind {
        @ast.TopItemKind::Function(decl) =>
          if removed.get(decl.name) is None {
            items.push(item)
          }
        _ => items.push(item)
      }
    }
    for item in using_items {
      items.push(item)
    }
    packages.push({ ..pkg, items })
  }
  let summary = { ..binding.interface_summary, dependencies }
  {
    ..binding,
    interface_summary: summary,
    module_node: { ..binding.module_node, packages },
  }
}
///|
/// 计算直接依赖包的泛型再导出目标：
/// 父包接口声明的泛型函数由目标包的泛型源码声明时，目标包必须进入源码编译集，
/// 否则单态化在泛型源码仓库中查不到函数体。
fn generic_reexport_targets(
  nodes : Map[String, EcosystemDependencyNode],
  direct_packages : Map[String, Bool],
) -> Map[String, Array[String]] {
  let result : Map[String, Array[String]] = Map([])
  for path in direct_packages.keys() {
    let node = match nodes.get(path) {
      Some(value) => value
      None => continue
    }
    let parent = match node.info.binding {
      Some(value) => value
      None => continue
    }
    let targets : Array[String] = []
    for pair in source_reexport_targets(node.info) {
      let (target, names) = pair
      if @lower.生态包使用编译器内建(target) {
        continue
      }
      let target_node = match nodes.get(target) {
        Some(value) => value
        None => continue
      }
      if !target_node.info.has_source() {
        continue
      }
      let target_binding = match target_node.info.binding {
        Some(value) => value
        None => continue
      }
      if generic_reexport_names(parent, target_binding, names).length() > 0 {
        targets.push(target)
      }
    }
    if targets.length() > 0 {
      result[path] = targets
    }
  }
  result
}
///|
/// 判断节点是否需要源码分析以取得完整接口符号：
/// 接口缺失符号或源码含 `#doc(hidden)` 公开函数。仅登记接口绑定，不决定源码降级。
fn node_requires_symbol_analysis(node : EcosystemDependencyNode) -> Bool {
  if @lower.生态包使用编译器内建(node.path) || !node.info.has_source() {
    return false
  }
  match node.info.binding {
    None => true
    Some(binding) =>
      !interface_binding_has_symbols(binding) ||
      source_has_hidden_public_function(node.info)
  }
}
///|
/// 判断依赖是否因接口符号缺失或泛型再导出而必须进入源码编译集。
fn dependency_requires_source(
  nodes : Map[String, EcosystemDependencyNode],
  parent : String,
  dependency : String,
  reexport_targets : Map[String, Array[String]],
) -> Bool {
  if @lower.生态包使用编译器内建(dependency) {
    return false
  }
  // 直接依赖包把泛型函数再导出自该依赖时，声明包必须源码编译：
  // 单态化按声明包登记，仅凭接口摘要取不到函数体。
  match reexport_targets.get(parent) {
    Some(targets) =>
      for target in targets {
        if target == dependency {
          return true
        }
      }
    None => ()
  }
  match nodes.get(dependency) {
    Some(node) => {
      if !node.info.has_source() {
        false
      } else {
        match node.info.binding {
          None => true
          Some(binding) => !interface_binding_has_symbols(binding)
        }
      }
    }
    None => false
  }
}
///|
/// 计算需要源码降级的包集合：核心包之间的标准库依赖默认按接口消费，
/// 仅当接口摘要暂缺公开符号、本地有源码，或该依赖是直接依赖包的泛型再导出目标时
/// 纳入源码编译；隐藏公开函数包只做符号分析，待实际链接缺口出现后再补编译源码。
fn ecosystem_source_compile_set(
  nodes : Map[String, EcosystemDependencyNode],
  seeds : Array[String],
  project_packages : Map[String, Bool],
  direct_packages : Map[String, Bool],
  reexport_targets : Map[String, Array[String]],
) -> Map[String, Bool] {
  let compile : Map[String, Bool] = Map([])
  let queue : Array[String] = sorted_unique_paths(seeds)
  let queued : Map[String, Bool] = Map([])
  for path in queue {
    queued[path] = true
  }
  let mut index = 0
  while index < queue.length() {
    let path = queue[index]
    index = index + 1
    if project_packages.get(path) is Some(_) ||
      @lower.生态包使用编译器内建(path) ||
      compile.get(path) is Some(_) {
      continue
    }
    let node = match nodes.get(path) {
      Some(found) => found
      None => continue
    }
    compile[path] = true
    let parent_is_core = @pub.text_starts_with(path, "moonbitlang/core/")
    for dependency in sorted_unique_paths(node.info.dependencies) {
       if parent_is_core &&
        @pub.text_starts_with(dependency, "moonbitlang/core/") &&
        direct_packages.get(dependency) is None &&
        !dependency_requires_source(nodes, path, dependency, reexport_targets) {
        continue
      }
      if queued.get(dependency) is None &&
        project_packages.get(dependency) is None &&
        !@lower.生态包使用编译器内建(dependency) {
        queued[dependency] = true
        queue.push(dependency)
      }
    }
  }
  compile
}

///|
/// 计算依赖图的确定性编译顺序：依赖优先，循环依赖按字典序打破。
fn order_ecosystem_dependency_nodes(
  nodes : Map[String, EcosystemDependencyNode],
) -> Array[EcosystemDependencyNode] {
  let paths : Array[String] = []
  for path in nodes.keys() {
    paths.push(path)
  }
  paths.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let remaining : Array[String] = []
  for path in paths {
    remaining.push(path)
  }
  let emitted : Map[String, Bool] = Map([])
  let ordered : Array[EcosystemDependencyNode] = []
  while remaining.length() > 0 {
    let next_remaining : Array[String] = []
    let mut progressed = false
    for path in remaining {
      let node = match nodes.get(path) {
        Some(found) => found
        None => continue
      }
      let mut ready = true
      for dependency in node.info.dependencies {
        if dependency != path &&
          nodes.get(dependency) is Some(_) &&
          emitted.get(dependency) is None {
          ready = false
          break
        }
      }
      if ready {
        ordered.push(node)
        emitted[path] = true
        progressed = true
      } else {
        next_remaining.push(path)
      }
    }
    if !progressed {
      for path in next_remaining {
        match nodes.get(path) {
          Some(node) => {
            ordered.push(node)
            emitted[path] = true
          }
          None => ()
        }
      }
      break
    }
    remaining.clear()
    for path in next_remaining {
      remaining.push(path)
    }
  }
  ordered
}

///|
/// 登记依赖图中接口摘要提供的值、类型、泛型与方法链接签名。
fn register_ecosystem_interface_metadata(
  nodes : Array[EcosystemDependencyNode],
  link_signatures : Map[String, @sem.LinkedFunctionSignature],
  link_values : Map[String, @sem.LinkedValueSignature],
  imported_types : Map[String, @ast.TopItem],
) -> Result[Unit, Array[@pub.Diagnostic]] {
  let trait_summaries : Map[String, @sem.InterfaceTraitSummary] = Map([])
  for node in nodes {
    match node.info.binding {
      Some(binding) =>
        for trait_summary in binding.interface_summary.traits {
          trait_summaries[trait_summary.name] = trait_summary
        }
      None => ()
    }
  }
  for node in nodes {
    match node.info.binding {
      Some(binding) => {
        for package_node in binding.module_node.packages {
          collect_imported_types(
            node.path, package_node.items, imported_types,
          )
        }
        if @lower.生态包使用编译器内建(node.path) {
          continue
        }
        let signatures = match link_signatures_from_summary(
          binding.interface_summary,
        ) {
          Ok(value) => value
          Err(diagnostics) => return Err(diagnostics)
        }
        augment_missing_trait_impl_signatures(
          binding.interface_summary, trait_summaries, signatures,
        )
        for key in signatures.keys() {
          if signatures.get(key) is Some(value) {
            link_signatures[key] = value
          }
        }
        let values = link_values_from_summary(binding.interface_summary)
        for key in values.keys() {
          if values.get(key) is Some(value) {
            link_values[key] = value
          }
        }
      }
      None => ()
    }
  }
  Ok(())
}

///|
/// 清除指定包此前登记的接口摘要元数据，避免源码声明被陈旧接口覆盖。
fn clear_package_metadata(
  package_path : String,
  link_signatures : Map[String, @sem.LinkedFunctionSignature],
  link_values : Map[String, @sem.LinkedValueSignature],
  imported_types : Map[String, @ast.TopItem],
) -> Unit {
  let prefix = package_path + "::"
  let signature_keys : Array[String] = []
  for key in link_signatures.keys() {
    if @pub.text_starts_with(key, prefix) {
      signature_keys.push(key)
    }
  }
  for key in signature_keys {
    link_signatures.remove(key)
  }
  let value_keys : Array[String] = []
  for key in link_values.keys() {
    if @pub.text_starts_with(key, prefix) {
      value_keys.push(key)
    }
  }
  for key in value_keys {
    link_values.remove(key)
  }
  let type_keys : Array[String] = []
  for key in imported_types.keys() {
    if @pub.text_starts_with(key, prefix) {
      type_keys.push(key)
    }
  }
  for key in type_keys {
    imported_types.remove(key)
  }
}

///|
/// 登记工程本地非主包源码分析得到的接口元数据，供跨包链接与布局使用。
fn register_project_interface_metadata(
  analyzed : Array[AnalyzedPackage],
  main_package : String,
  link_signatures : Map[String, @sem.LinkedFunctionSignature],
  link_values : Map[String, @sem.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
) -> Result[Unit, Array[@pub.Diagnostic]] {
  for item in analyzed {
    if item.spec.package_name == main_package {
      continue
    }
    let signatures = match link_signatures_from_analyzed(item) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    for key in signatures.keys() {
      if signatures.get(key) is Some(value) {
        link_signatures[key] = value
      }
    }
    let values = link_values_from_summary(item.semantic.interface_summary)
    for key in values.keys() {
      if values.get(key) is Some(value) {
        link_values[key] = value
      }
    }
    collect_generic_sources(
      item.spec.package_name,
      item.package_node.items,
      item.semantic.interface_summary.impls,
      generic_sources,
    )
    collect_imported_types(
      item.spec.package_name, item.package_node.items, imported_types,
    )
  }
  Ok(())
}

///|
/// 由依赖节点构造生态源码包描述。
fn ecosystem_source_from_node(
  node : EcosystemDependencyNode,
) -> @ecoiface.EcosystemSourcePackage {
  {
    import_path: node.info.import_path,
    directory: node.info.directory,
    files: node.info.files,
    dependencies: node.info.dependencies,
    imports: node.info.imports,
  }
}

///|
/// 为生态源码分析诊断补充包路径上下文。
fn ecosystem_source_failure_diagnostics(
  path : String,
  diagnostics : Array[@pub.Diagnostic],
) -> Array[@pub.Diagnostic] {
  let wrapped : Array[@pub.Diagnostic] = []
  for diag in diagnostics {
    wrapped.push({
      ..diag,
      message: "生态源码包「" + path + "」分析失败：" + diag.message,
    })
  }
  wrapped
}

///|
/// 分析单个生态源码包并登记其源码优先的接口元数据。
fn analyze_and_register_ecosystem_source(
  roots : @proj.PackageRoots,
  node : EcosystemDependencyNode,
  known_bindings : Map[String, @iface.LoadedModuleBinding],
  link_signatures : Map[String, @sem.LinkedFunctionSignature],
  link_values : Map[String, @sem.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
  cache : @cache.CacheContext?,
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
  let source = ecosystem_source_from_node(node)
  let source_item = match analyze_ecosystem_source(
    roots, source, known_bindings, cache,
  ) {
    Ok(value) => value
    Err(diagnostics) =>
      return Err(ecosystem_source_failure_diagnostics(node.path, diagnostics))
  }
  match @iface.load_interface_summary(source_item.semantic.interface_summary) {
    Ok(binding) => known_bindings[node.path] = binding
    Err(diagnostics) => return Err(diagnostics)
  }
  clear_package_metadata(
    node.path, link_signatures, link_values, imported_types,
  )
  let signatures = match link_signatures_from_analyzed(source_item) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  for key in signatures.keys() {
    if signatures.get(key) is Some(value) {
      link_signatures[key] = value
    }
  }
  let values = link_values_from_summary(
    source_item.semantic.interface_summary,
  )
  for key in values.keys() {
    if values.get(key) is Some(value) {
      link_values[key] = value
    }
  }
  collect_generic_sources(
    source.import_path,
    source_item.package_node.items,
    source_item.semantic.interface_summary.impls,
    generic_sources,
  )
  collect_imported_types(
    source.import_path, source_item.package_node.items, imported_types,
  )
  Ok(source_item)
}

///|
/// 收集全部工程包导入路径作为依赖图种子。
fn ecosystem_graph_seeds(analyzed : Array[AnalyzedPackage]) -> Array[String] {
  let seeds : Array[String] = []
  for item in analyzed {
    for import_item in item.spec.config.imports {
      seeds.push(import_item.path)
    }
  }
  sorted_unique_paths(seeds)
}

///|
/// 由分析结果构造工程包路径集合。
fn project_package_set(analyzed : Array[AnalyzedPackage]) -> Map[String, Bool] {
  let result : Map[String, Bool] = Map([])
  for item in analyzed {
    result[item.spec.package_name] = true
  }
  result
}

///|
/// 为接口包缺失源码实现生成精确诊断。
fn interface_only_missing_diagnostics(
  missing : Array[String],
  nodes : Map[String, EcosystemDependencyNode],
) -> Array[@pub.Diagnostic] {
  let diagnostics : Array[@pub.Diagnostic] = []
  let sorted = sorted_unique_paths(missing)
  for path in sorted {
    match nodes.get(path) {
      Some(node) =>
        if node.info.has_source() {
          diagnostics.push(
            @driver.internal_error(
              "SI1001",
              "生态源码包「" + path + "」已发现本地源码但缺少链接实现。",
              None,
            ),
          )
        } else if node.info.has_interface() {
          diagnostics.push(
            @driver.config_error(
              "生态包「" + path + "」仅提供接口摘要，缺少可编译的 .mbt 或 .moon 源码实现，无法完成跨包调用链接。",
            ),
          )
        } else {
          diagnostics.push(
            @driver.config_error(
              "生态包「" + path + "」缺少源码实现，无法完成跨包调用链接。",
            ),
          )
        }
      None =>
        diagnostics.push(
          @driver.config_error(
            "生态包「" + path + "」缺少源码实现，无法完成跨包调用链接。",
          ),
        )
    }
  }
  diagnostics
}
