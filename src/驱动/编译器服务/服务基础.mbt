///|
/// 统一编译管线：源文件解析、语义分析、中间表示降级、校验、优化与原生后端写出。

///|
/// 读取源文件清单对应的内容表。
pub fn read_source_contents(
  files : Array[String],
) -> Result[Map[String, String], @pub.Diagnostic] {
  let contents : Map[String, String] = Map([])
  for file in files {
    match @driver.read_text_file(file, @driver.SF_READ_SOURCE, "源文件") {
      Ok(content) => contents[file] = content
      Err(diag) => return Err(diag)
    }
  }
  Ok(contents)
}

///|
/// 调用双前端统一入口解析全部源文件，返回统一语法树包节点。
fn parse_package_node_with_options(
  package_name : String,
  files : Array[String],
  contents : Map[String, String],
  include_tests : Bool,
) -> Result[@ast.PackageNode, Array[@pub.Diagnostic]] {
  if files.length() == 0 {
    return Err([@driver.config_error("源文件清单为空：至少需要一个 .sun、.mbt 或 .moon 源文件。")])
  }
  let inputs : Array[@entry.SourceFileInput] = []
  for file in files {
    let source = match contents.get(file) {
      Some(text) => text
      None => ""
    }
    inputs.push({ file, source })
  }
  let config : @entry.ParseConfig = {
    ..@entry.default_parse_config(),
    include_tests,
  }
  let output = if files.length() > 1 {
    let items : Array[@ast.TopItem] = []
    let diagnostics : Array[@pub.Diagnostic] = []
    // 逐文件解析时也要让调用位置命中别的文件里的声明名：先把整包的函数名汇总，
    // 通过 `prescan_names` 带进每个文件的解析（第二遍解析语句体时生效）。
    let prescan = @entry.collect_package_declared_names(
      inputs.map(fn(input) { input.source }),
    )
    let per_file_config : @entry.ParseConfig = { ..config, prescan_names: prescan }
    for input in inputs {
      let single = @entry.parse_package(@pub.path_last_segment(package_name), [input], per_file_config)
      for item in single.package.items {
        items.push(item)
      }
      for diag in single.diagnostics {
        diagnostics.push(diag)
      }
    }
    let merged_node : @ast.PackageNode = {
      name: Some(@pub.path_last_segment(package_name)),
      items,
      meta: @ast.meta("<源包>", @ast.SourceLang::MoonBit, 1, 1, 1, 1),
    }
    let merged_output : @entry.ParseOutput = {
      package: merged_node,
      diagnostics,
      files: [],
      success: true,
    }
    merged_output
  } else {
    @entry.parse_package(
      @pub.path_last_segment(package_name),
      inputs,
      config,
    )
  }
  if !output.success || output.diagnostics.length() > 0 {
    Err(output.diagnostics)
  } else {
    Ok(output.package)
  }
}

///|
/// 调用双前端统一入口解析全部源文件，返回统一语法树包节点。
pub fn parse_package_node(
  package_name : String,
  files : Array[String],
  contents : Map[String, String],
) -> Result[@ast.PackageNode, Array[@pub.Diagnostic]] {
  parse_package_node_with_options(package_name, files, contents, true)
}

///|
/// 调用语义层分析单个包。
pub fn analyze_package_node(
  package_name : String,
  package_node : @ast.PackageNode,
  loaded_modules : Array[@ast.ModuleNode],
  file_prefix? : String = "",
) -> Result[@sem.SemanticOutput, Array[@pub.Diagnostic]] {
  let (module_name, package_argument) = @driver.split_package_name(package_name)
  let result = @check.analyze_package_parts(
    package_node,
    module_name,
    package_argument,
    loaded_modules,
    @builtin.builtin_type_rules(),
    file_prefix=file_prefix,
  )
  match result {
    Ok(output) =>
      if output.success && output.diagnostics.length() == 0 {
        Ok(output)
      } else {
        Err(output.diagnostics)
      }
    Err(diagnostics) => Err(diagnostics)
  }
}

///|
/// 已解析并分析完成的包。
pub(all) struct AnalyzedPackage {
  spec : @proj.PackageSpec
  package_node : @ast.PackageNode
  semantic : @sem.SemanticOutput
}

///|
/// 由生态包信息构造可分析的源码包描述。
fn ecosystem_source_package_from_info(
  info : @ecoiface.EcosystemPackageInfo,
) -> @ecoiface.EcosystemSourcePackage {
  {
    import_path: info.import_path,
    directory: info.directory,
    files: info.files,
    dependencies: info.dependencies,
    imports: info.imports,
  }
}

///|
/// 分析生态源码并把得到的完整绑定写入编译绑定表；错误直接返回，不做摘要回退。
fn load_ecosystem_source_binding(
  roots : @proj.PackageRoots,
  path : String,
  source : @ecoiface.EcosystemSourcePackage,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let analyzed = match analyze_ecosystem_source(
    roots, source, compiled_bindings, None,
  ) {
    Ok(value) => value
    Err(diagnostics) =>
      return Err(ecosystem_source_failure_diagnostics(path, diagnostics))
  }
  let binding = match @iface.load_interface_summary(
    analyzed.semantic.interface_summary,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  compiled_bindings[path] = binding
  Ok(binding)
}

///|
/// 判断当前包源码是否提及依赖包中 `#doc(hidden)` 的公开函数名。
/// 未提及时只需按确定顺序消费只读接口摘要；提及时才要求源码装载提供完整符号。
fn source_mentions_hidden_public_function(
  info : @ecoiface.EcosystemPackageInfo,
  source_files : Array[String],
) -> Bool {
  let names = source_hidden_public_function_names(info)
  if names.length() == 0 {
    return false
  }
  for file in source_files {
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
    for name in names {
      if name.length() > 0 && text.contains(name) {
        return true
      }
    }
  }
  false
}

///|
/// 加载单个生态包导入绑定。
/// 接口摘要只读元数据按确定顺序直接使用；直接导入且当前包源码提及依赖的 #doc(hidden)
/// 公开符号时，非编译器内建包必须从源码分析取得完整绑定，源码装载错误就地作为诊断返回。
/// 工程包（非外部包）的直接导入另按源码里的再导出声明补写泛型函数归属。
fn load_ecosystem_import_binding(
  roots : @proj.PackageRoots,
  path : String,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
  direct_import : Bool,
  project_package : Bool,
  cached : @iface.LoadedModuleBinding?,
  source_files : Array[String],
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let info = match @ecoiface.ecosystem_package_info(roots, path) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let binding_usable = match info.binding {
    Some(binding) => interface_binding_has_symbols(binding) || !info.has_source()
    None => false
  }
  match info.binding {
    Some(binding) if binding_usable => {
      let require_source = direct_import && info.has_source() &&
        source_mentions_hidden_public_function(info, source_files)
      if require_source {
        match cached {
          Some(found) =>
            match info.binding {
              Some(interface_binding) =>
                if found.interface_summary.digest !=
                  interface_binding.interface_summary.digest {
                  return Ok(found)
                } else {
                  ()
                }
              None => return Ok(found)
            }
          None => ()
        }
        load_ecosystem_source_binding(
          roots,
          path,
          ecosystem_source_package_from_info(info),
          compiled_bindings,
        )
      } else {
        Ok(
          if direct_import && project_package {
            inject_generic_reexport_using(roots, info, binding)
          } else {
            binding
          },
        )
      }
    }
    _ => {
      match cached {
        Some(found) => return Ok(found)
        None => ()
      }
      if !info.has_source() {
        return Err([
          @driver.config_error(
            "生态包「" + path + "」既没有接口摘要，也没有可编译的源文件。",
          ),
        ])
      }
      load_ecosystem_source_binding(
        roots,
        path,
        ecosystem_source_package_from_info(info),
        compiled_bindings,
      )
    }
  }
}

///|
/// 为包导入加载依赖模块：优先使用已编译的本地包接口，其次加载生态包接口或本地源码。
pub fn load_import_modules(
  roots : @proj.PackageRoots,
  pkg : @proj.PackageSpec,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
) -> Result[Array[@ast.ModuleNode], Array[@pub.Diagnostic]] {
  let bindings : Array[@iface.LoadedModuleBinding] = []
  let diagnostics : Array[@pub.Diagnostic] = []
  let seen : Map[String, Bool] = Map([])
  let direct_imports : Map[String, Bool] = Map([])
  let queue : Array[String] = ["moonbitlang/core/builtin"]
  for import_item in pkg.config.imports {
    direct_imports[import_item.path] = true
    queue.push(import_item.path)
  }
  let mut index = 0
  while index < queue.length() {
    let path = queue[index]
    index = index + 1
    if seen.get(path) is Some(_) {
      continue
    }
    seen[path] = true
    let direct_import = direct_imports.get(path) is Some(_)
    let binding : @iface.LoadedModuleBinding? = match compiled_bindings.get(path) {
      Some(found) if !direct_import => Some(found)
      Some(found) =>
        match load_ecosystem_import_binding(
          roots, path, compiled_bindings, true, !pkg.external, Some(found), pkg.files,
        ) {
          Ok(value) => Some(value)
          Err(items) => {
            for item in items {
              diagnostics.push(item)
            }
            None
          }
        }
      None =>
        match load_ecosystem_import_binding(
          roots, path, compiled_bindings, direct_import, !pkg.external, None,
          pkg.files,
        ) {
          Ok(found) => Some(found)
          Err(items) => {
            for item in items {
              diagnostics.push(item)
            }
            None
          }
        }
    }
    match binding {
      Some(found) => {
        bindings.push(found)
        for dependency in found.interface_summary.dependencies {
          if seen.get(dependency) is None {
            queue.push(dependency)
          }
        }
      }
      None => ()
    }
  }
  if diagnostics.length() > 0 {
    Err(diagnostics)
  } else {
    Ok(@iface.loaded_modules_from_interfaces(bindings))
  }
}

///|
/// 解析单个包的语法树：读取源码、按清单注入导入并过滤外部包的测试声明。
pub fn parse_project_package_node(
  pkg : @proj.PackageSpec,
  contents_all : Map[String, String],
) -> Result[@ast.PackageNode, Array[@pub.Diagnostic]] {
  let contents = match read_source_contents(pkg.files) {
    Ok(value) => value
    Err(diag) => return Err([diag])
  }
  for file in pkg.files {
    match contents.get(file) {
      Some(text) => contents_all[file] = text
      None => ()
    }
  }
  let package_node = match parse_package_node_with_options(
    pkg.package_name,
    pkg.files,
    contents,
    !pkg.external,
  ) {
    Ok(node) => node
    Err(diagnostics) => return Err(diagnostics)
  }
  let package_node = inject_manifest_imports(package_node, pkg.config)
  let package_node = if pkg.external {
    let kept : Array[@ast.TopItem] = []
    for item in package_node.items {
      match item.kind {
        @ast.TopItemKind::Test(_) => ()
        _ => kept.push(item)
      }
    }
    { ..package_node, items: kept }
  } else {
    package_node
  }
  Ok(package_node)
}

///|
/// 取包目录相对模块根的逻辑路径，用作源位置文本的文件前缀。
/// 模块根取工程根与各模块根中最长的一个前缀。
fn logical_file_prefix(
  roots : @proj.PackageRoots,
  pkg : @proj.PackageSpec,
) -> String {
  let directory = @pub.normalize_slashes(pkg.directory)
  let candidates : Array[String] = [roots.project_root]
  for module in roots.module_roots {
    candidates.push(module.directory)
  }
  let mut best = ""
  for candidate in candidates {
    let normalized = @pub.normalize_slashes(candidate)
    if normalized.length() == 0 {
      continue
    }
    if directory == normalized || directory.has_prefix(normalized + "/") {
      if normalized.length() > best.length() {
        best = normalized
      }
    }
  }
  if best.length() == 0 {
    return ""
  }
  let mut result = String::from_array(directory.to_array()[best.length():])
  while result.has_prefix("/") {
    result = String::from_array(result.to_array()[1:])
  }
  result
}

///|
/// 解析并分析单个包，返回语法树与语义输出。
pub fn analyze_project_package(
  roots : @proj.PackageRoots,
  pkg : @proj.PackageSpec,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
  contents_all : Map[String, String],
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
  let package_node = match parse_project_package_node(pkg, contents_all) {
    Ok(node) => node
    Err(diagnostics) => return Err(diagnostics)
  }
  let loaded_modules = match load_import_modules(
    roots,
    pkg,
    compiled_bindings,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let semantic = match analyze_package_node(
    pkg.package_name,
    package_node,
    loaded_modules,
    file_prefix=logical_file_prefix(roots, pkg),
  ) {
    Ok(output) => output
    Err(diagnostics) => return Err(diagnostics)
  }
  Ok({ spec: pkg, package_node, semantic })
}

///|
/// 带缓存的包分析：命中时按源码重新解析语法树并还原语义产物；未命中时分析并写入。
///
/// 解析失败同样写入缓存，避免每次构建重复付出解析代价；缓存内容不可用时
/// 删除条目并退回常规分析。
pub fn analyze_project_package_cached(
  context : @cache.CacheContext?,
  roots : @proj.PackageRoots,
  pkg : @proj.PackageSpec,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
  contents_all : Map[String, String],
  dependency_entries : Array[String],
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
  let ctx = match context {
    Some(value) => value
    None => return analyze_project_package(roots, pkg, compiled_bindings, contents_all)
  }
  let key = @cache.package_key(ctx, pkg.package_name, pkg.files, dependency_entries)
  match @cache.read_entry(ctx.root, key) {
    Some(entry) => match entry {
      @cache.CacheEntry::Failure(diagnostics) => Err(diagnostics)
      @cache.CacheEntry::Semantic(bytes) => {
        let decoder = @cache.Decoder::new(bytes.to_array())
        match @cache.decode_package_semantic(decoder) {
          Ok(semantic) => {
            let package_node = semantic.typed_syntax_tree.package_node
            for file in pkg.files {
              match contents_all.get(file) {
                Some(_) => ()
                None => {
                  let text = try {
                    @fs.read_file_to_string(file)
                  } catch {
                    @fs.IOError(_) => ""
                  }
                  contents_all[file] = text
                }
              }
            }
            Ok({ spec: pkg, package_node, semantic })
          }
          Err(_) => {
            @cache.remove_entry(ctx.root, key)
            analyze_project_package(roots, pkg, compiled_bindings, contents_all)
          }
        }
      }
    }
    None => {
      let result = analyze_project_package(roots, pkg, compiled_bindings, contents_all)
      match result {
        Ok(item) => {
          let encoder = @cache.Encoder::new()
          @cache.encode_package_semantic(encoder, item.semantic)
          @cache.write_entry(ctx.root, key, @cache.CacheEntry::Semantic(encoder.finish()))
          Ok(item)
        }
        Err(diagnostics) => {
          @cache.write_entry(ctx.root, key, @cache.CacheEntry::Failure(diagnostics))
          Err(diagnostics)
        }
      }
    }
  }
}

///|
/// 目标对应的中间表示目标参数。
pub fn target_params_for(
  target : @pub.Target,
  debug_info : Bool,
) -> @lower.TargetParams {
  let arch = @pub.target_architecture(target)
  let exit_code_limit = match target {
    @pub.Target::BareMetalX86_64 | @pub.Target::BareMetalAarch64 => 127
    _ => 255
  }
  {
    arch,
    pointer_width: @pub.target_pointer_bits(target),
    stack_align: 16,
    debug_info,
    exit_code_limit,
  }
}

/// 由已解析配置构造用户代码降级选项：发布配置关闭断言求值并启用调用栈诊断。
pub fn user_lower_options(options : @driver.Options) -> @lower.LowerOptions {
  @lower.lower_options_for_profile(build_profile_name(options) == "release")
}

///|
/// 构造目标能力检查失败的内部诊断。
fn unsupported_target_diagnostic(target : @pub.Target) -> @pub.Diagnostic {
  @driver.backend_diagnostic(
    @driver.SB_UNKNOWN_TARGET,
    "当前后端不支持目标「" + @pub.target_text(target) + "」。",
  )
}

///|
/// 校验目标是否由当前原生后端支持。
pub fn ensure_supported_target(
  target : @pub.Target,
) -> Result[Unit, Array[@pub.Diagnostic]] {
  if @proj.backend_target_supported(target) {
    Ok(())
  } else {
    Err([unsupported_target_diagnostic(target)])
  }
}

///|
/// 复制函数基本块内的指令数组，供优化遍在独立副本上原地改写。
fn clone_module_for_optimization(md : @ir.Module) -> @ir.Module {
  let functions : Array[@ir.Function] = []
  for func in md.functions {
    if func.is_runtime {
      // 运行库函数不参与模块优化遍，保持只读共享避免重复深拷贝。
      functions.push(func)
      continue
    }
    let blocks : Array[@ir.Block] = []
    for block in func.blocks {
      let instrs : Array[@ir.Instr] = []
      for instr in block.instrs {
        instrs.push(instr.deep_clone())
      }
      blocks.push({ ..block, params: block.params.copy(), instrs })
    }
    let safepoints : Array[@ir.Safepoint] = []
    for sp in func.safepoints {
      safepoints.push({ ..sp, live_slots: sp.live_slots.copy() })
    }
    let cleanups : Array[@ir.CleanupAction] = []
    for action in func.cleanups {
      cleanups.push({ ..action, args: action.args.copy() })
    }
    functions.push({
      ..func,
      params: func.params.copy(),
      error_types: func.error_types.copy(),
      blocks,
      slots: func.slots.copy(),
      values: func.values.copy(),
      safepoints,
      cleanups,
    })
  }
  md.with_functions(functions)
}

///|
/// 调用优化遍并执行降级后与优化后的中间表示校验。
/// 优化开启时在独立副本上执行并返回优化模块，不修改传入模块，便于同时观察链接与优化阶段。
pub fn optimization_stage(
  ir_module : @ir.Module,
  opt_level : Int,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  if opt_level > 0 {
    let optimized = clone_module_for_optimization(ir_module)
    let config = @opt.optimization_config_for_level(opt_level)
    match @opt.run_optimization_pipeline(optimized, config) {
      Ok(_) => Ok(optimized)
      Err(message) => Err([@verify.内部诊断(message)])
    }
  } else {
    let initial = @verify.校验(ir_module)
    if !initial.通过 {
      Err(initial.诊断列表)
    } else {
      Ok(ir_module)
    }
  }
}

///|
/// 将已通过校验与优化的中间表示模块编译为目标格式字节流。
pub fn compile_ir_module_to_bytes(
  ir_module : @ir.Module,
  target : @pub.Target,
) -> Result[Bytes, Array[@pub.Diagnostic]] {
  match ensure_supported_target(target) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  match @biface.编译到目标(ir_module, target) {
    Ok(bytes) => Ok(Bytes::from_array(bytes))
    Err(diagnostics) => Err(diagnostics)
  }
}

///|
/// 将中间表示模块按优化级别处理后编译为目标格式字节流。
pub fn compile_ir_to_bytes(
  ir_module : @ir.Module,
  target : @pub.Target,
  opt_level : Int,
) -> Result[Bytes, Array[@pub.Diagnostic]] {
  match ensure_supported_target(target) {
    Err(diagnostics) => return Err(diagnostics)
    Ok(_) => ()
  }
  let optimized = match optimization_stage(ir_module, opt_level) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  compile_ir_module_to_bytes(optimized, target)
}

///|
/// 准备编译运行库：编译运行库与平台适配层源码模块并提取降级签名声明。
pub fn compile_runtime_for_target(
  target : @pub.Target,
  target_params : @lower.TargetParams,
  cache : @cache.CacheContext?,
) -> Result[(@ir.Module, Array[@ast.TopItem]), Array[@pub.Diagnostic]] {
  let runtime_root = match @proj.resolve_runtime_root() {
    Ok(directory) => directory
    Err(diag) => return Err([diag])
  }
  compile_runtime_module(target, runtime_root, target_params, cache)
}

///|
/// 构造携带运行库声明的降级输入契约。
fn lowering_input_with_runtime(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
) -> @sem.LoweringInput {
  @sem.lowering_input(semantic_output).with_runtime_declarations(
    runtime_declarations,
  )
}

///|
/// 将语义输出降级为中间表示模块，运行库声明经降级输入契约并入。
pub fn lower_semantic_with_runtime(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  lower_options : @lower.LowerOptions,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  @lower.降级(
    lowering_input_with_runtime(semantic_output, runtime_declarations),
    target_params,
    lower_options,
  )
}

///|
/// 降级语义输出并携带生态源码包函数的链接签名。
pub fn lower_semantic_with_runtime_links(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @sem.LinkedFunctionSignature],
  lower_options : @lower.LowerOptions,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  @lower.降级(
    lowering_input_with_runtime(semantic_output, runtime_declarations)
    .with_linked_signatures(linked_signatures),
    target_params,
    lower_options,
  )
}

///|
/// 降级语义输出并携带生态源码包函数与值的链接签名。
pub fn lower_semantic_with_runtime_links_values(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @sem.LinkedFunctionSignature],
  linked_values : Map[String, @sem.LinkedValueSignature],
  lower_options : @lower.LowerOptions,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  lower_semantic_with_runtime_links_values_generic(
    semantic_output,
    runtime_declarations,
    target_params,
    linked_signatures,
    linked_values,
    Map([]),
    Map([]),
    lower_options,
    [],
  )
}

///|
/// 降级语义输出并携带泛型源码仓库，供调用点生成单态函数。
pub fn lower_semantic_with_runtime_links_values_generic(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @sem.LinkedFunctionSignature],
  linked_values : Map[String, @sem.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
  lower_options : @lower.LowerOptions,
  shared_checked_declarations : Array[@sem.CheckedDeclarations],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  lower_semantic_with_required_links(
    semantic_output,
    runtime_declarations,
    target_params,
    linked_signatures,
    linked_values,
    generic_sources,
    imported_types,
    Map([]),
    lower_options,
    shared_checked_declarations,
  )
}

///|
/// 降级语义输出并携带当前阶段实际请求链接的源码符号集合。
pub fn lower_semantic_with_required_links(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @sem.LinkedFunctionSignature],
  linked_values : Map[String, @sem.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
  required_link_symbols : Map[String, Bool],
  lower_options : @lower.LowerOptions,
  shared_checked_declarations : Array[@sem.CheckedDeclarations],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  @lower.降级(
    lowering_input_with_runtime(semantic_output, runtime_declarations)
    .with_linked_signatures(linked_signatures)
    .with_linked_values(linked_values)
    .with_generic_sources(generic_sources)
    .with_imported_types(imported_types)
    .with_required_link_symbols(required_link_symbols)
    .with_shared_checked_declarations(shared_checked_declarations),
    target_params,
    lower_options,
  )
}
