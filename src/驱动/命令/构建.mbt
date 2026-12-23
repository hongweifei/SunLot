///|
/// `sun build`、`sun check` 与 `sun run`：工程构建编排、库包接口生成与产物执行。

///|
/// 根据目标三元组追加默认可执行扩展名。
fn target_executable_extension(target : @pub.Target) -> String {
  match target {
    @pub.Target::WindowsX86_64 | @pub.Target::WindowsAarch64 => ".exe"
    @pub.Target::BareMetalX86_64 | @pub.Target::BareMetalAarch64 => ".elf"
    @pub.Target::Wasm32 => ".wasm"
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
) -> Result[Array[@pipe.AnalyzedPackage], Array[@pub.Diagnostic]] {
  let bindings : Map[String, @iface.LoadedModuleBinding] = Map([])
  let analyzed : Array[@pipe.AnalyzedPackage] = []
  for pkg in project.packages {
    let item = match @pipe.analyze_project_package(
      project.root,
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
  analyzed : Array[@pipe.AnalyzedPackage],
  main_package : String,
) -> Result[Unit, @pub.Diagnostic] {
  for item in analyzed {
    if item.spec.package_name == main_package {
      continue
    }
    let path = library_interface_path(project, options, item.spec.package_name)
    match @pipe.write_interface_summary(path, item.semantic) {
      Ok(_) => ()
      Err(diag) => return Err(diag)
    }
  }
  Ok(())
}

///|
/// 查找分析后的主包。
fn find_analyzed_package(
  analyzed : Array[@pipe.AnalyzedPackage],
  package_name : String,
) -> @pipe.AnalyzedPackage? {
  for item in analyzed {
    if item.spec.package_name == package_name {
      return Some(item)
    }
  }
  None
}

///|
/// 收集需要源码编译的生态包导入；已有运行库映射的包保持原语路径。
fn ecosystem_source_imports(
  project : @proj.SunProject,
  analyzed : Array[@pipe.AnalyzedPackage],
) -> Array[String] {
  let paths : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for item in analyzed {
    for import_item in item.spec.config.imports {
      let path = import_item.path
      if @lower.生态包使用运行库映射(path) || seen.get(path) is Some(_) {
        continue
      }
      seen[path] = true
      match @proj.ecosystem_source_package(path, Some(project.root)) {
        Ok(_) => paths.push(path)
        Err(_) => ()
      }
    }
  }
  paths
}

///|
/// 装载源码包依赖的接口签名，供跨包调用生成链接桩。
fn load_dependency_signatures(
  project_root : String,
  source : @proj.EcosystemSourcePackage,
  link_signatures : Map[String, @lower.LinkedFunctionSignature],
  link_values : Map[String, @lower.LinkedValueSignature],
  imported_types : Map[String, @ast.TopItem],
  loaded : Map[String, Bool],
) -> Unit {
  for dependency in source.dependencies {
    if loaded.get(dependency) is Some(_) {
      continue
    }
    loaded[dependency] = true
    match @proj.load_ecosystem_binding(dependency, Some(project_root)) {
      Ok(binding) => {
        for package_node in binding.module_node.packages {
          @pipe.collect_imported_types(
            binding.package_path, package_node.items, imported_types,
          )
        }
        if @lower.生态包使用运行库映射(dependency) {
          continue
        }
        let signatures = @pipe.link_signatures_from_summary(
          binding.interface_summary,
        )
        for key in signatures.keys() {
          if signatures.get(key) is Some(value) {
            link_signatures[key] = value
          }
        }
        let values = @pipe.link_values_from_summary(
          binding.interface_summary,
        )
        for key in values.keys() {
          if values.get(key) is Some(value) {
            link_values[key] = value
          }
        }
      }
      Err(_) => ()
    }
  }
}

///|
/// 把源码包路径加入待编译队列，已入队或已编译的路径跳过。
fn enqueue_source(
  root : String,
  path : String,
  queued : Map[String, Bool],
  compiled : Map[String, Bool],
  queue : Array[String],
) -> Unit {
  if queued.get(path) is Some(_) || compiled.get(path) is Some(_) {
    return
  }
  if @lower.生态包使用运行库映射(path) {
    return
  }
  match @proj.ecosystem_source_package(path, Some(root)) {
    Ok(_) => {
      queued[path] = true
      queue.push(path)
    }
    Err(_) => ()
  }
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
  analyzed : Array[@pipe.AnalyzedPackage],
  module_name : String,
  main_package : String,
) -> Array[@pipe.AnalyzedPackage] {
  let result : Array[@pipe.AnalyzedPackage] = []
  for item in analyzed {
    if item.spec.module_name == module_name || item.spec.external ||
      (main_package.length() > 0 && item.spec.package_name == main_package) {
      result.push(item)
    }
  }
  result
}

///|
/// 执行降级、合并、外部链接、优化并收集请求阶段的转储；返回送入后端的最终模块。
fn run_ir_pipeline(
  project : @proj.SunProject,
  options : @driver.Options,
  analyzed : Array[@pipe.AnalyzedPackage],
  main_package : String,
  owner : String,
  sections : Array[String],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let target_params = @pipe.target_params_for(
    options.target,
    options.debug_info || build_profile_name(options) == "debug",
  )
  let (runtime_module, runtime_declarations) = match @pipe.compile_runtime_for_target(
    options.target,
    target_params,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let mut merged = runtime_module
  let preserved_names = runtime_function_names(runtime_declarations)
  let link_signatures : Map[String, @lower.LinkedFunctionSignature] = Map([])
  let link_values : Map[String, @lower.LinkedValueSignature] = Map([])
  let generic_sources : Map[String, @ast.TopItem] = Map([])
  let imported_types : Map[String, @ast.TopItem] = Map([])
  let source_initializers : Array[String] = []
  let source_queue : Array[String] = []
  let queued : Map[String, Bool] = Map([])
  let compiled_sources : Map[String, Bool] = Map([])
  let loaded_signatures : Map[String, Bool] = Map([])
  for path in ecosystem_source_imports(project, analyzed) {
    enqueue_source(project.root, path, queued, compiled_sources, source_queue)
  }
  let mut source_index = 0
  while source_index < source_queue.length() {
    let path = source_queue[source_index]
    source_index = source_index + 1
    if compiled_sources.get(path) is Some(_) {
      continue
    }
    let source = match @proj.ecosystem_source_package(path, Some(project.root)) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    load_dependency_signatures(
      project.root, source, link_signatures, link_values, imported_types,
      loaded_signatures,
    )
    let source_item = match @pipe.analyze_ecosystem_source(
      project.root, source, Map([]),
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    let signatures = @pipe.link_signatures_from_analyzed(source_item)
    for key in signatures.keys() {
      if signatures.get(key) is Some(value) {
        link_signatures[key] = value
      }
    }
    let values = @pipe.link_values_from_summary(
      source_item.semantic.interface_summary,
    )
    for key in values.keys() {
      if values.get(key) is Some(value) {
        link_values[key] = value
      }
    }
    @pipe.collect_generic_sources(
      source.import_path,
      source_item.package_node.items,
      source_item.semantic.interface_summary.impls,
      generic_sources,
    )
    @pipe.collect_imported_types(
      source.import_path, source_item.package_node.items, imported_types,
    )
    let source_ir = match @pipe.lower_ecosystem_source(
      source_item,
      runtime_declarations,
      target_params,
      preserved_names,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match append_ir_stage_dump(
      sections,
      options,
      @driver.IrDumpStage::Lowered,
      "包 " + source.import_path,
      source_ir,
    ) {
      Err(diagnostics) => return Err(diagnostics)
      Ok(_) => ()
    }
    let entry_name = "__生态包入口_" + @driver.safe_file_stem(source.import_path)
    source_initializers.push(
      @pipe.ecosystem_function_name(source.import_path, entry_name),
    )
    merged = @ir.合并模块(merged, source_ir)
    compiled_sources[path] = true
    for dependency in @lower.缺失链接包(merged) {
      enqueue_source(
        project.root, dependency, queued, compiled_sources, source_queue,
      )
    }
  }
  for item in analyzed {
    @pipe.collect_generic_sources(
      item.spec.package_name,
      item.package_node.items,
      item.semantic.interface_summary.impls,
      generic_sources,
    )
  }
  for item in analyzed {
    if item.spec.package_name == main_package {
      continue
    }
    let lowered = match @pipe.lower_semantic_with_runtime_links_values_generic(
      item.semantic,
      runtime_declarations,
      target_params,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match append_ir_stage_dump(
      sections,
      options,
      @driver.IrDumpStage::Lowered,
      "包 " + item.spec.package_name,
      lowered,
    ) {
      Err(diagnostics) => return Err(diagnostics)
      Ok(_) => ()
    }
    let entry_name = "__模块入口_" + @driver.safe_file_stem(item.spec.package_name)
    let detached = @pipe.detach_module_entry(lowered, entry_name)
    merged = @ir.合并模块(merged, detached)
  }
  if main_package.length() > 0 {
    let main_item = match find_analyzed_package(analyzed, main_package) {
      Some(value) => value
      None => return Err([@driver.config_error("未找到主可执行包「" + main_package + "」。")])
    }
    let main_ir = match @pipe.lower_semantic_with_runtime_links_values_generic(
      main_item.semantic,
      runtime_declarations,
      target_params,
      link_signatures,
      link_values,
      generic_sources,
      imported_types,
    ) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    match append_ir_stage_dump(
      sections,
      options,
      @driver.IrDumpStage::Lowered,
      "包 " + main_item.spec.package_name,
      main_ir,
    ) {
      Err(diagnostics) => return Err(diagnostics)
      Ok(_) => ()
    }
    merged = @ir.合并模块(merged, main_ir)
  }
  match append_ir_stage_dump(
    sections,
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
  let linked = match @pipe.prepend_entry_initializers(
    linked, source_initializers,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  match append_ir_stage_dump(
    sections,
    options,
    @driver.IrDumpStage::Linked,
    "模块 " + owner,
    linked,
  ) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  let optimized = match @pipe.optimization_stage(linked, options.opt_level) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  match append_ir_stage_dump(
    sections,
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
    sections,
    options,
    @driver.IrDumpStage::Final,
    "模块 " + owner,
    final_module,
  ) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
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
  match @pipe.ensure_supported_target(options.target) {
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
  let bytes = match @pipe.compile_ir_module_to_bytes(final_module, options.target) {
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
/// 锁文件同步作用于包含 sun.mod 的模块工程。
fn sync_lock(
  project : @proj.SunProject,
  options : @driver.Options,
) -> Result[Unit, @pub.Diagnostic] {
  if project.modules.length() == 0 {
    return Ok(())
  }
  if !@fs.path_exists(project.modules[0].manifest.file) {
    return Ok(())
  }
  if options.locked {
    @proj.verify_lock_file(project)
  } else {
    match @proj.write_lock_file(project) {
      Ok(_) => Ok(())
      Err(diag) => Err(diag)
    }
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
pub fn handle_check(options : @driver.Options) -> CommandOutcome {
  let path = match options.path {
    Some(value) => value
    None => "."
  }
  let project = match @proj.load_sun_project(path) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return finalize_outcome(
      { exit_code: 0, diagnostics, stdout_text: "" }, Map([]),
    )
  }
  let selected_modules : Array[String] = []
  for (module, _) in selected {
    selected_modules.push(module.manifest.name)
  }
  let contents : Map[String, String] = Map([])
  let diagnostics : Array[@pub.Diagnostic] = []
  let bindings : Map[String, @iface.LoadedModuleBinding] = Map([])
  let analyzed_all : Array[@pipe.AnalyzedPackage] = []
  for pkg in project.packages {
    if !pkg.external {
      let mut belongs = false
      for name in selected_modules {
        if name == pkg.module_name {
          belongs = true
        }
      }
      if !belongs {
        continue
      }
    }
    match @pipe.analyze_project_package(project.root, pkg, bindings, contents) {
      Err(items) =>
        for item in items {
          diagnostics.push(item)
        }
      Ok(item) => {
        analyzed_all.push(item)
        match @iface.load_interface_summary(item.semantic.interface_summary) {
          Ok(binding) => bindings[pkg.package_name] = binding
          Err(items) =>
            for error in items {
              diagnostics.push(error)
            }
        }
      }
    }
  }
  if diagnostics.length() > 0 {
    return finalize_outcome(
      { exit_code: 0, diagnostics, stdout_text: "" },
      contents,
    )
  }
  match sync_lock(project, options) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), contents)
    Ok(_) => ()
  }
  if options.dump_ir is Some(_) {
    let all_sections : Array[String] = []
    for (module, profile) in selected {
      let effective = effective_options(options, profile)
      match @pipe.ensure_supported_target(effective.target) {
        Err(diagnostics) =>
          return finalize_outcome(
            { exit_code: 0, diagnostics, stdout_text: "" },
            contents,
          )
        Ok(_) => ()
      }
      let module_analyzed = analyzed_for_module(
        analyzed_all,
        module.manifest.name,
        module.main_package,
      )
      let module_sections : Array[String] = []
      match run_ir_pipeline(
        project,
        effective,
        module_analyzed,
        module.main_package,
        module.manifest.name,
        module_sections,
      ) {
        Err(diagnostics) =>
          return finalize_outcome(
            { exit_code: 0, diagnostics, stdout_text: "" },
            contents,
          )
        Ok(_) => ()
      }
      append_module_dump_sections(
        all_sections,
        module.manifest.name,
        module_sections,
      )
    }
    return finish_ir_dump_outcome(options, all_sections)
  }
  finalize_outcome(success_outcome(""), contents)
}

///|
/// 执行 `build`：编译工程并写出原生可执行产物。
pub fn handle_build(options : @driver.Options) -> CommandOutcome {
  if options.check_only {
    return handle_check(options)
  }
  let path = match options.path {
    Some(value) => value
    None => "."
  }
  let project = match @proj.load_sun_project(path) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return finalize_outcome(
      { exit_code: 0, diagnostics, stdout_text: "" }, Map([]),
    )
  }
  match sync_lock(project, options) {
    Ok(_) => ()
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let all_sections : Array[String] = []
  for (module, profile) in selected {
    if module.main_package.length() == 0 && options.dump_ir is None {
      continue
    }
    let effective = effective_options(options, profile)
    let module_sections : Array[String] = []
    match compile_project(
      project,
      effective,
      module.main_package,
      module.manifest.name,
      module_sections,
    ) {
      Ok(_) => ()
      Err(diagnostics) =>
        return finalize_outcome(
          { exit_code: 0, diagnostics, stdout_text: "" },
          Map([]),
        )
    }
    append_module_dump_sections(
      all_sections,
      module.manifest.name,
      module_sections,
    )
  }
  if options.dump_ir is Some(_) {
    return finish_ir_dump_outcome(options, all_sections)
  }
  success_outcome("")
}

///|
/// 执行 `run`：构建工程并启动产物，透传参数、标准流与退出码。
pub fn handle_run(options : @driver.Options) -> CommandOutcome {
  let mut project_path = "."
  let program_args : Array[String] = []
  match options.path {
    Some(candidate) =>
      if @fs.path_exists(candidate) {
        project_path = candidate
        for arg in options.program_args {
          program_args.push(arg)
        }
      } else {
        // 位置参数指向现有路径时作为工程路径，其余情况作为程序参数。
        program_args.push(candidate)
        for arg in options.program_args {
          program_args.push(arg)
        }
      }
    None =>
      for arg in options.program_args {
        program_args.push(arg)
      }
  }
  run_project_with_args(options, project_path, program_args)
}

///|
/// 以显式程序参数构建并运行工程。
fn run_project_with_args(
  options : @driver.Options,
  project_path : String,
  program_args : Array[String],
) -> CommandOutcome {
  let project = match @proj.load_sun_project(project_path) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return finalize_outcome(
      { exit_code: 0, diagnostics, stdout_text: "" }, Map([]),
    )
  }
  if selected.length() == 0 {
    return finalize_outcome(failure_outcome(@driver.config_error("没有可运行的模块。")), Map([]))
  }
  match sync_lock(project, options) {
    Ok(_) => ()
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let (module, profile) = selected[0]
  let effective = effective_options(options, profile)
  let sections : Array[String] = []
  let output = match compile_project(
    project,
    effective,
    module.main_package,
    module.manifest.name,
    sections,
  ) {
    Ok(value) => value
    Err(diagnostics) =>
      return finalize_outcome(
        { exit_code: 0, diagnostics, stdout_text: "" },
        Map([]),
      )
  }
  if output.output_path.length() == 0 {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error(
          "工程「" + project.root + "」未定义可执行包：请在根包清单中声明 pkgtype(kind: \"executable\")。",
        ),
      ),
      Map([]),
    )
  }
  let exit_code = @pipe.run_host_process(output.output_path, program_args)
  { exit_code, diagnostics: [], stdout_text: "" }
}
