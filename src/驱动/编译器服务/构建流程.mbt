///|
/// 编译服务构建流程：目标产物路径、工程分析、运行库与生态源码合并、降级校验优化与后端写出。

///|
/// `sun build`、`sun check` 与 `sun run`：工程构建流程、库包接口生成与产物执行。

///|
/// 根据目标三元组追加默认可执行扩展名。
fn target_executable_extension(target : @pub.Target) -> String {
  match target {
    @pub.Target::WindowsX86_64 | @pub.Target::WindowsAarch64 => ".exe"
    @pub.Target::BareMetalX86_64 | @pub.Target::BareMetalAarch64 => ".elf"
    _ => ""
  }
}

///|
/// 构建配置档名称：取命令行与清单解析后的配置档名称。
pub fn build_profile_name(options : @driver.Options) -> String {
  options.profile
}

///|
/// 默认构建产物路径：`_build/<目标>/<配置档>/bin/<名称><扩展名>`。
pub fn default_output_path_for(
  project : @proj.SunProject,
  options : @driver.Options,
  package_name : String,
) -> String {
  let profile = build_profile_name(options)
  let target = @pub.target_text(options.target)
  let extension = target_executable_extension(options.target)
  let stem = if package_name.length() > 0 { package_name } else { project.module_name }
  let name = @driver.safe_file_stem(stem) + extension
  let base = @pub.path_join(
    @pub.path_join(@pub.path_join(project.root, "_build"), target),
    profile,
  )
  @pub.path_join(@pub.path_join(base, "bin"), name)
}

///|
/// 默认构建产物路径：`_build/<目标>/<配置档>/bin/<名称><扩展名>`。
pub fn default_output_path(
  project : @proj.SunProject,
  options : @driver.Options,
) -> String {
  default_output_path_for(project, options, project.main_package)
}

///|
/// 计算本次构建的有效输出路径：显式 `-o` 优先。
pub fn build_output_path_for(
  project : @proj.SunProject,
  options : @driver.Options,
  package_name : String,
) -> String {
  match options.output {
    Some(path) => path
    None => default_output_path_for(project, options, package_name)
  }
}

///|
/// 计算本次构建的默认主包输出路径。
pub fn build_output_path(
  project : @proj.SunProject,
  options : @driver.Options,
) -> String {
  build_output_path_for(project, options, project.main_package)
}

///|
/// 库包接口摘要写出路径。
fn library_interface_path(
  project : @proj.SunProject,
  options : @driver.Options,
  package_name : String,
) -> String {
  let profile = build_profile_name(options)
  let target = @pub.target_text(options.target)
  let base = @pub.path_join(
    @pub.path_join(@pub.path_join(project.root, "_build"), target),
    profile,
  )
  let file_name = @driver.safe_file_stem(package_name) + ".suni"
  @pub.path_join(@pub.path_join(base, "lib"), file_name)
}

///|
/// 构建过程结果：成功时包含产物字节、输出路径与源文件内容表。
pub(all) struct BuildOutput {
  bytes : Bytes
  output_path : String
  contents : Map[String, String]
}

///|
/// 分析工程中的全部包并生成库包接口摘要，返回按依赖排序的分析结果。
fn analyze_project(
  project : @proj.SunProject,
  contents_all : Map[String, String],
) -> Result[Array[AnalyzedPackage], Array[@pub.Diagnostic]] {
  let bindings : Map[String, @iface.LoadedModuleBinding] = Map([])
  let analyzed : Array[AnalyzedPackage] = []
  for pkg in project.packages {
    let item = match analyze_project_package(
      project.package_roots,
      pkg,
      bindings,
      contents_all,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match @iface.load_interface_summary(item.semantic.interface_summary) {
      Ok(binding) => bindings[pkg.package_name] = binding
      Err(diagnostics) => return Err(diagnostics)
    }
    analyzed.push(item)
  }
  Ok(analyzed)
}

///|
/// 写出所有非主包的接口摘要。
fn write_library_interfaces(
  project : @proj.SunProject,
  options : @driver.Options,
  analyzed : Array[AnalyzedPackage],
  main_package : String,
) -> Result[Unit, @pub.Diagnostic] {
  for item in analyzed {
    if item.spec.package_name == main_package {
      continue
    }
    let path = library_interface_path(project, options, item.spec.package_name)
    match write_interface_summary(path, item.semantic) {
      Ok(_) => ()
      Err(diag) => return Err(diag)
    }
  }
  Ok(())
}

///|
/// 查找分析后的主包。
fn find_analyzed_package(
  analyzed : Array[AnalyzedPackage],
  package_name : String,
) -> AnalyzedPackage? {
  for item in analyzed {
    if item.spec.package_name == package_name {
      return Some(item)
    }
  }
  None
}

///|
/// 目标参数与优化选项的缓存材料：只由配置决定。
fn target_params_material(target_params : @lower.TargetParams, opt_level : Int) -> String {
  let debug_text = if target_params.debug_info { "真" } else { "假" }
  "指针宽度=" +
  target_params.pointer_width.to_string() +
  "；栈对齐=" +
  target_params.stack_align.to_string() +
  "；调试信息=" +
  debug_text +
  "；退出码上限=" +
  target_params.exit_code_limit.to_string() +
  "；优化级别=" +
  opt_level.to_string()
}

///|
/// 运行库缓存上下文：运行库分析不依赖生态接口，材料只含目标与选项。
fn make_cache_context(
  project : @proj.SunProject,
  options : @driver.Options,
  target_params : @lower.TargetParams,
) -> @cache.CacheContext? {
  Some(@cache.make_context(
    project.root,
    @pub.target_text(options.target),
    build_profile_name(options),
    target_params_material(target_params, options.opt_level),
  ))
}

///|
/// 生态包缓存上下文：材料追加全部基座包的接口摘要，任一接口内容变化即整体失效。
fn make_ecosystem_cache_context(
  project : @proj.SunProject,
  options : @driver.Options,
  target_params : @lower.TargetParams,
  ordered_nodes : Array[EcosystemDependencyNode],
) -> @cache.CacheContext? {
  let builder = StringBuilder()
  builder.write_string(target_params_material(target_params, options.opt_level))
  for node in ordered_nodes {
    builder.write_char('\n')
    builder.write_string(node.path)
    builder.write_char(':')
    match node.info.interface_file {
      Some(file) => builder.write_string(@cache.file_digest(file))
      None => builder.write_string("无接口")
    }
  }
  Some(@cache.make_context(
    project.root,
    @pub.target_text(options.target),
    build_profile_name(options),
    builder.to_string(),
  ))
}

///|
/// 运行库函数名集合，用于生态包模块合并时保留运行库声明。
fn runtime_function_names(
  declarations : Array[@ast.TopItem],
) -> Array[String] {
  let names : Array[String] = []
  for item in declarations {
    match item.kind {
      @ast.TopItemKind::Function(decl) => names.push(decl.name)
      _ => ()
    }
  }
  names
}

///|
/// 按模块筛选参与降级的包，保留模块自身包、外部依赖与主包。
fn analyzed_for_module(
  analyzed : Array[AnalyzedPackage],
  module_name : String,
  main_package : String,
) -> Array[AnalyzedPackage] {
  let result : Array[AnalyzedPackage] = []
  for item in analyzed {
    if item.spec.module_name == module_name || item.spec.external ||
      (main_package.length() > 0 && item.spec.package_name == main_package) {
      result.push(item)
    }
  }
  result
}

///|
/// 收集需要在降级前完成源码分析与签名登记的包集合：
/// 源码编译包的传递依赖即使接口可消费，其源码 impl 方法签名（如 Show::output）
/// 仍可能被依赖包降级时引用，因此需要先分析源码并登记 link_signatures。
fn source_signature_registration_set(
  ordered_nodes : Array[EcosystemDependencyNode],
  compile_sources : Map[String, Bool],
) -> Map[String, Bool] {
  let by_path : Map[String, EcosystemDependencyNode] = Map([])
  for node in ordered_nodes {
    by_path[node.path] = node
  }
  let selected : Map[String, Bool] = Map([])
  let queue : Array[String] = []
  for path in compile_sources.keys() {
    if compile_sources.get(path) is Some(_) {
      selected[path] = true
      queue.push(path)
    }
  }
  let mut index = 0
  while index < queue.length() {
    let path = queue[index]
    index = index + 1
    match by_path.get(path) {
      Some(node) =>
        for dependency in node.info.dependencies {
          if selected.get(dependency) is None {
            selected[dependency] = true
            queue.push(dependency)
          }
        }
      None => ()
    }
  }
  selected
}

///|
/// 执行降级、合并、外部链接、优化并收集请求阶段的转储；返回送入后端的最终模块。
fn run_ir_pipeline(
  project : @proj.SunProject,
  options : @driver.Options,
  analyzed : Array[AnalyzedPackage],
  main_package : String,
  owner : String,
  sections : Array[String],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let dump_collector = new_ir_dump_collector()
  let target_params = target_params_for(
    options.target,
    options.debug_info || build_profile_name(options) == "debug",
  )
  let lower_options = user_lower_options(options)
  let cache_context = make_cache_context(project, options, target_params)
  let (runtime_module, runtime_declarations) = match compile_runtime_for_target(
    options.target,
    target_params,
    cache_context,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let mut merged = runtime_module
  let preserved_names = runtime_function_names(runtime_declarations)
  let link_signatures : Map[String, @sem.LinkedFunctionSignature] = Map([])
  let link_values : Map[String, @sem.LinkedValueSignature] = Map([])
  let generic_sources : Map[String, @ast.TopItem] = Map([])
  // 各包的导入别名表：单态化切到声明包后，包引用要按声明包的别名表解析。
  let all_package_aliases : Map[String, Map[String, String]] = Map([])
  for item in analyzed {
    let pkg_path = item.semantic.interface_summary.package_path
    if pkg_path.length() > 0 && all_package_aliases.get(pkg_path) is None {
      match item.semantic.symbol_table.package_scope(pkg_path) {
        Some(scope) => {
          let aliases : Map[String, String] = Map([])
          for alias in scope.imports.keys() {
            if scope.imports.get(alias) is Some(target) {
              aliases[alias] = target
            }
          }
          all_package_aliases[pkg_path] = aliases
        }
        None => ()
      }
    }
  }
  let imported_types : Map[String, @ast.TopItem] = Map([])
  let project_packages = project_package_set(analyzed)
  let seeds = ecosystem_graph_seeds(analyzed)
  let direct_packages : Map[String, Bool] = Map([])
  for seed in seeds {
    direct_packages[seed] = true
  }
  let nodes = match collect_ecosystem_dependency_nodes(
    project.package_roots, seeds, project_packages,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let reexport_targets = generic_reexport_targets(nodes, direct_packages)
  let compile_sources = ecosystem_source_compile_set(
    nodes, seeds, project_packages, direct_packages, reexport_targets,
  )
  let ordered_nodes = order_ecosystem_dependency_nodes(nodes)
  let ecosystem_cache_context = make_ecosystem_cache_context(
    project,
    options,
    target_params,
    ordered_nodes,
  )
  let signature_registration = source_signature_registration_set(
    ordered_nodes, compile_sources,
  )
  let known_bindings : Map[String, @iface.LoadedModuleBinding] = Map([])
  for item in analyzed {
    match @iface.load_interface_summary(item.semantic.interface_summary) {
      Ok(value) => known_bindings[item.spec.package_name] = value
      Err(diagnostics) => return Err(diagnostics)
    }
  }
  for node in ordered_nodes {
    match node.info.binding {
      Some(binding) => known_bindings[node.path] = binding
      None => ()
    }
  }
  match register_ecosystem_interface_metadata(
    ordered_nodes, link_signatures, link_values, imported_types,
  ) {
    Ok(_) => ()
    Err(diagnostics) => return Err(diagnostics)
  }
  match register_project_interface_metadata(
    analyzed,
    main_package,
    link_signatures,
    link_values,
    generic_sources,
    imported_types,
  ) {
    Ok(_) => ()
    Err(diagnostics) => return Err(diagnostics)
  }
  let source_initializers : Array[String] = []
  let analyzed_sources : Map[String, AnalyzedPackage] = Map([])
  let source_order : Array[String] = []
  for node in ordered_nodes {
    if !node.info.has_source() {
      continue
    }
    let selected_for_compile = compile_sources.get(node.path) is Some(_)
    let needs_symbol_analysis = node_requires_symbol_analysis(node)
    let needs_signature_registration =
      signature_registration.get(node.path) is Some(_)
    if !selected_for_compile && !needs_symbol_analysis &&
      !needs_signature_registration {
      continue
    }
    // 走编译器内建路径的包由内建原语提供实现，接口摘要足够时不再解析源码：
    // 这类包的源码解析既不产出可用语义，又可能代价高昂。
    if @lower.生态包使用编译器内建(node.path) {
      let interface_sufficient = match node.info.binding {
        Some(binding) => interface_binding_has_symbols(binding)
        None => false
      }
      if interface_sufficient {
        continue
      }
    }
    let analysis = analyze_and_register_ecosystem_source(
      project.package_roots,
      node,
      known_bindings,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
      ecosystem_cache_context,
    )
    match analysis {
      Ok(source_item) => {
        analyzed_sources[node.path] = source_item
        match @iface.load_interface_summary(
          source_item.semantic.interface_summary,
        ) {
          Ok(binding) => known_bindings[node.path] = binding
          Err(_) => ()
        }
        if selected_for_compile {
          source_order.push(node.path)
        }
      }
      Err(diagnostics) => {
        if selected_for_compile {
          return Err(diagnostics)
        }
        // 仅为补全隐藏公开符号的预分析失败时保留接口绑定；
        // 若同模块源码实际引用这些符号，后续降级链接会给出精确诊断。
      }
    }
  }
  let shared_checked : Array[@sem.CheckedDeclarations] = []
  for node in ordered_nodes {
    match analyzed_sources.get(node.path) {
      Some(source_item) =>
        shared_checked.push(source_item.semantic.checked_declarations)
      None => ()
    }
  }
  // 泛型源码仓库须在首次降级之前登记，否则源码包内部对泛型函数的调用
  // 会退化为外部函数链接项，而这些链接项没有可调用的特化产物。
  for item in analyzed {
    let package_key = if item.semantic.interface_summary.package_path.length() > 0 {
      item.semantic.interface_summary.package_path
    } else {
      item.spec.package_name
    }
    collect_generic_sources(
      package_key,
      item.package_node.items,
      item.semantic.interface_summary.impls,
      generic_sources,
    )
  }
  // 依赖包按 `#intrinsic` 标注替换函数体，主包不按标注重定向，与官方工具链一致。
  let dependency_lower_options = { ..lower_options, honor_intrinsic: true }
  let lowered_sources : Map[String, Bool] = Map([])
  for path in source_order {
    let source_item = match analyzed_sources.get(path) {
      Some(value) => value
      None => continue
    }
    let source_ir = match lower_ecosystem_source(
      source_item,
      runtime_declarations,
      target_params,
      dependency_lower_options,
      preserved_names,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
      Map([]),
      shared_checked,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match append_ir_stage_dump(
      dump_collector,
      options,
      @driver.IrDumpStage::Lowered,
      "包 " + path,
      source_ir,
    ) {
      Err(diagnostics) => return Err(diagnostics)
      Ok(_) => ()
    }
    let entry_name = "__生态包入口_" + @driver.safe_file_stem(path)
    source_initializers.push(ecosystem_function_name(path, entry_name))
    merged = match @ir.合并模块(merged, source_ir) {
      Ok(value) => value
      Err(message) =>
        return Err([
          @driver.internal_error("SI1001", "中间表示合并失败：" + message, None),
        ])
    }
    lowered_sources[path] = true
  }
  for item in analyzed {
    if item.spec.package_name == main_package {
      continue
    }
    let lowered = match lower_semantic_with_generic_and_aliases(
      item.semantic,
      runtime_declarations,
      target_params,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
      Map([]),
      dependency_lower_options,
      shared_checked,
      all_package_aliases,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match append_ir_stage_dump(
      dump_collector,
      options,
      @driver.IrDumpStage::Lowered,
      "包 " + item.spec.package_name,
      lowered,
    ) {
      Err(diagnostics) => return Err(diagnostics)
      Ok(_) => ()
    }
    let entry_name = "__模块入口_" + @driver.safe_file_stem(item.spec.package_name)
    let had_entry = lowered.entry_func >= 0
    let detached = detach_module_entry(lowered, entry_name)
    let prefixed = prefix_ecosystem_module(
      detached, item.spec.package_name, preserved_names,
    )
    if had_entry {
      source_initializers.push(
        ecosystem_function_name(item.spec.package_name, entry_name),
      )
    }
    merged = match @ir.合并模块(merged, prefixed) {
      Ok(value) => value
      Err(message) =>
        return Err([
          @driver.internal_error("SI1001", "中间表示合并失败：" + message, None),
        ])
    }
  }
  if main_package.length() > 0 {
    let main_item = match find_analyzed_package(analyzed, main_package) {
      Some(value) => value
      None => return Err([@driver.config_error("未找到主可执行包「" + main_package + "」。")])
    }
    let main_ir = match lower_semantic_with_generic_and_aliases(
      main_item.semantic,
      runtime_declarations,
      target_params,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
      Map([]),
      lower_options,
      shared_checked,
      all_package_aliases,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match append_ir_stage_dump(
      dump_collector,
      options,
      @driver.IrDumpStage::Lowered,
      "包 " + main_item.spec.package_name,
      main_ir,
    ) {
      Err(diagnostics) => return Err(diagnostics)
      Ok(_) => ()
    }
    merged = match @ir.合并模块(merged, main_ir) {
      Ok(value) => value
      Err(message) =>
        return Err([
          @driver.internal_error("SI1001", "中间表示合并失败：" + message, None),
        ])
    }
  }
  // 核心包按接口消费时，若已编译源码实际链接到其他本地核心包，
  // 按确定性顺序补充编译这些包并重复到闭包稳定；此轮需覆盖此前
  // 仅做符号分析或主包已分析但尚未降级的依赖包。
  let mut missing = @lower.缺失链接包(merged)
  while missing.length() > 0 {
    let pending : Array[String] = []
    for path in sorted_unique_paths(missing) {
      if lowered_sources.get(path) is Some(_) {
        continue
      }
      match nodes.get(path) {
        Some(node) =>
          if node.info.has_source() &&
            !@lower.生态包使用编译器内建(path) {
            pending.push(path)
          }
        None => ()
      }
    }
    if pending.length() == 0 {
      break
    }
    let mut compiled_any = false
    for path in pending {
      let node = match nodes.get(path) {
        Some(found) => found
        None => continue
      }
      let source_item = match analyzed_sources.get(path) {
        Some(cached) => cached
        None => {
          let analyzed_source = match analyze_and_register_ecosystem_source(
            project.package_roots,
            node,
            known_bindings,
            link_signatures,
            link_values,
            generic_sources,
            imported_types,
            ecosystem_cache_context,
          ) {
            Ok(value) => value
            Err(diagnostics) => return Err(diagnostics)
          }
          analyzed_sources[path] = analyzed_source
          shared_checked.push(analyzed_source.semantic.checked_declarations)
          // 补充编译成功说明源码语义可用，登记其后源码符号以服务后续链接。
          match @iface.load_interface_summary(analyzed_source.semantic.interface_summary) {
            Ok(binding) => known_bindings[path] = binding
            Err(_) => ()
          }
          analyzed_source
        }
      }
      let required_link_symbols : Map[String, Bool] = Map([])
      let prefix = path + "::"
      for symbol in @lower.缺失链接符号(merged) {
        if @pub.text_starts_with(symbol, prefix) {
          required_link_symbols[symbol] = true
        }
      }
      let source_ir = match lower_ecosystem_source(
        source_item,
        runtime_declarations,
        target_params,
        dependency_lower_options,
        preserved_names,
        link_signatures,
        link_values,
        generic_sources,
        imported_types,
        required_link_symbols,
        shared_checked,
      ) {
        Ok(value) => value
        Err(diagnostics) => return Err(diagnostics)
      }
      let entry_name = "__生态包入口_" + @driver.safe_file_stem(path)
      source_initializers.push(ecosystem_function_name(path, entry_name))
      merged = match @ir.合并模块(merged, source_ir) {
        Ok(value) => value
        Err(message) =>
          return Err([
            @driver.internal_error("SI1001", "中间表示合并失败：" + message, None),
          ])
      }
      lowered_sources[path] = true
      compiled_any = true
    }
    if !compiled_any {
      break
    }
    missing = @lower.缺失链接包(merged)
  }
  if missing.length() > 0 {
    return Err(interface_only_missing_diagnostics(missing, nodes))
  }
  match append_ir_stage_dump(
    dump_collector,
    options,
    @driver.IrDumpStage::Merged,
    "模块 " + owner,
    merged,
  ) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  let linked = match @lower.链接外部调用(merged) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let linked = match prepend_entry_initializers(
    linked, source_initializers,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  match append_ir_stage_dump(
    dump_collector,
    options,
    @driver.IrDumpStage::Linked,
    "模块 " + owner,
    linked,
  ) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  let optimized = match optimization_stage(linked, options.opt_level) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  match append_ir_stage_dump(
    dump_collector,
    options,
    @driver.IrDumpStage::Optimized,
    "模块 " + owner,
    optimized,
  ) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  let final_module = if options.opt_level > 0 { optimized } else { linked }
  match append_ir_stage_dump(
    dump_collector,
    options,
    @driver.IrDumpStage::Final,
    "模块 " + owner,
    final_module,
  ) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  flush_ir_dump_collector(dump_collector, options, sections)
  Ok(final_module)
}

///|
/// 编译工程主包为原生可执行字节流；库包生成接口并按依赖顺序合并其中间表示。
fn compile_project(
  project : @proj.SunProject,
  options : @driver.Options,
  main_package : String,
  owner : String,
  sections : Array[String],
) -> Result[BuildOutput, Array[@pub.Diagnostic]] {
  match ensure_supported_target(options.target) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  let contents_all : Map[String, String] = Map([])
  let analyzed = match analyze_project(project, contents_all) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  match write_library_interfaces(project, options, analyzed, main_package) {
    Err(diag) => return Err([diag])
    Ok(_) => ()
  }
  let output_path = build_output_path_for(project, options, main_package)
  if main_package.length() == 0 && options.dump_ir is None {
    return Ok({
      bytes: Bytes::from_array([]),
      output_path: "",
      contents: contents_all,
    })
  }
  let pipeline_analyzed = if options.dump_ir is Some(_) {
    analyzed_for_module(analyzed, owner, main_package)
  } else {
    analyzed
  }
  let final_module = match run_ir_pipeline(
    project,
    options,
    pipeline_analyzed,
    main_package,
    owner,
    sections,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  if main_package.length() == 0 {
    return Ok({
      bytes: Bytes::from_array([]),
      output_path: "",
      contents: contents_all,
    })
  }
  let bytes = match compile_ir_module_to_bytes(final_module, options.target) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  match @driver.write_binary_file(output_path, bytes) {
    Err(diag) => return Err([diag])
    Ok(_) => ()
  }
  Ok({ bytes, output_path, contents: contents_all })
}


///|
/// 在已解析配置档上构造有效命令行选项。
fn effective_options(
  options : @driver.Options,
  profile : @proj.ResolvedProfile,
) -> @driver.Options {
  {
    ..options,
    profile: profile.name,
    target: profile.target,
    backend: profile.backend,
    opt_level: profile.opt_level,
    debug_info: profile.debug_info,
    target_explicit: true,
    backend_explicit: true,
    opt_explicit: true,
    debug_explicit: true,
  }
}

///|
/// 锁文件同步与冻结依赖校验：`--frozen` 禁止网络并要求本地依赖与缓存归档完全一致；
/// `--locked` 要求锁文件与当前解析结果一致；其余情况刷新锁文件。
fn sync_lock(
  project : @proj.SunProject,
  options : @driver.Options,
) -> Result[Unit, @pub.Diagnostic] {
  if project.modules.length() == 0 {
    return Ok(())
  }
  if options.frozen {
    match @proj.verify_frozen_dependencies(project) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
  }
  let has_manifest = @fs.path_exists(project.modules[0].manifest.file)
  if options.locked || options.frozen {
    if !@fs.path_exists(project.lock_path) || !has_manifest {
      return @proj.verify_lock_file(project)
    }
    return @proj.verify_lock_file(project)
  }
  if !has_manifest {
    return Ok(())
  }
  match @proj.write_lock_file(project) {
    Ok(_) => Ok(())
    Err(diag) => Err(diag)
  }
}

///|
fn prepare_selected(
  project : @proj.SunProject,
  options : @driver.Options,
) -> Result[Array[(@proj.ModuleProject, @proj.ResolvedProfile)], Array[@pub.Diagnostic]] {
  let selected = match @proj.select_modules(project, options) {
    Ok(value) => value
    Err(diag) => return Err([diag])
  }
  let result : Array[(@proj.ModuleProject, @proj.ResolvedProfile)] = []
  for module in selected {
    let profile = match @proj.resolve_project_profile(project, module, options) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    result.push((module, profile))
  }
  Ok(result)
}

///|
/// 执行 `check`：解析全部包并执行语义检查，输出诊断。
