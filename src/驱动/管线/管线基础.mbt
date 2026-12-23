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
pub fn parse_package_node(
  package_name : String,
  files : Array[String],
  contents : Map[String, String],
) -> Result[@ast.PackageNode, Array[@pub.Diagnostic]] {
  if files.length() == 0 {
    return Err([@driver.config_error("源文件清单为空：至少需要一个 .sun 或 .mbt 源文件。")])
  }
  let inputs : Array[@entry.SourceFileInput] = []
  for file in files {
    let source = match contents.get(file) {
      Some(text) => text
      None => ""
    }
    inputs.push({ file, source })
  }
  let output = @entry.parse_package(
    @pub.path_last_segment(package_name),
    inputs,
    @entry.default_parse_config(),
  )
  if !output.success || output.diagnostics.length() > 0 {
    Err(output.diagnostics)
  } else {
    Ok(output.package)
  }
}

///|
/// 调用语义层分析单个包。
pub fn analyze_package_node(
  package_name : String,
  package_node : @ast.PackageNode,
  loaded_modules : Array[@ast.ModuleNode],
) -> Result[@sem.SemanticOutput, Array[@pub.Diagnostic]] {
  let (module_name, package_argument) = @driver.split_package_name(package_name)
  let result = @check.analyze_package_parts(
    package_node,
    module_name,
    package_argument,
    loaded_modules,
    @builtin.builtin_type_rules(),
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
/// 为包导入加载依赖模块：优先使用已编译的本地包接口，其次加载生态包接口。
pub fn load_import_modules(
  project_root : String,
  pkg : @proj.PackageSpec,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
) -> Result[Array[@ast.ModuleNode], Array[@pub.Diagnostic]] {
  let bindings : Array[@iface.LoadedModuleBinding] = []
  let diagnostics : Array[@pub.Diagnostic] = []
  let seen : Map[String, Bool] = Map([])
  let queue : Array[String] = []
  for import_item in pkg.config.imports {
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
    let binding : @iface.LoadedModuleBinding? = match compiled_bindings.get(path) {
      Some(found) => Some(found)
      None =>
        match @proj.load_ecosystem_binding(path, Some(project_root)) {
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
/// 解析并分析单个包，返回语法树与语义输出。
pub fn analyze_project_package(
  project_root : String,
  pkg : @proj.PackageSpec,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
  contents_all : Map[String, String],
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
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
  let package_node = match parse_package_node(pkg.package_name, pkg.files, contents) {
    Ok(node) => node
    Err(diagnostics) => return Err(diagnostics)
  }
  let package_node = @proj.inject_manifest_imports(package_node, pkg.config)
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
  let loaded_modules = match load_import_modules(
    project_root,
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
  ) {
    Ok(output) => output
    Err(diagnostics) => return Err(diagnostics)
  }
  let semantic = patch_semantic_signatures(semantic)
  Ok({ spec: pkg, package_node, semantic })
}

///|
/// 目标对应的中间表示目标参数。
pub fn target_params_for(
  target : @pub.Target,
  debug_info : Bool,
) -> @lower.TargetParams {
  let arch = @pub.target_architecture(target)
  {
    arch,
    pointer_width: @pub.target_pointer_bits(target),
    endian: "little",
    stack_align: 16,
    debug_info,
  }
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
    let blocks : Array[@ir.Block] = []
    for block in func.blocks {
      let instrs : Array[@ir.Instr] = []
      for instr in block.instrs {
        let operands = instr.operands.copy()
        let targets = instr.targets.copy()
        let target_args : Array[Array[Int]] = []
        for args in instr.target_args {
          target_args.push(args.copy())
        }
        instrs.push({ ..instr, operands, targets, target_args })
      }
      blocks.push({ ..block, params: block.params.copy(), instrs })
    }
    functions.push({ ..func, blocks })
  }
  { ..md, functions }
}

///|
/// 调用优化遍并执行降级后与优化后的中间表示校验。
/// 优化开启时在独立副本上执行并返回优化模块，不修改传入模块，便于同时观察链接与优化阶段。
pub fn optimization_stage(
  ir_module : @ir.Module,
  opt_level : Int,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let initial = @verify.校验(ir_module)
  if !initial.通过 {
    return Err(initial.诊断列表)
  }
  if opt_level > 0 {
    let optimized = clone_module_for_optimization(ir_module)
    let _ = @opt.fold_module(optimized)
    let _ = @opt.eliminate_dead_module(optimized)
    let final_check = @verify.校验(optimized)
    if !final_check.通过 {
      return Err(final_check.诊断列表)
    }
    Ok(optimized)
  } else {
    Ok(ir_module)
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
) -> Result[(@ir.Module, Array[@ast.TopItem]), Array[@pub.Diagnostic]] {
  let runtime_root = match @proj.resolve_runtime_root() {
    Ok(directory) => directory
    Err(diag) => return Err([diag])
  }
  compile_runtime_module(target, runtime_root, target_params)
}

///|
/// 将语义输出降级为中间表示模块；降级前把运行库函数声明并入包语法树以解析调用签名。
pub fn lower_semantic_with_runtime(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let package_node = semantic_output.typed_syntax_tree.package_node
  let items : Array[@ast.TopItem] = []
  for item in runtime_declarations {
    items.push(item)
  }
  for item in package_node.items {
    items.push(item)
  }
  let lowering_input : @sem.SemanticOutput = {
    ..semantic_output,
    typed_syntax_tree: {
      ..semantic_output.typed_syntax_tree,
      package_node: { ..package_node, items },
    },
  }
  @lower.降级(
    lowering_input,
    target_params,
    @lower.default_lower_options(),
  )
}

///|
/// 降级语义输出并携带生态源码包函数的链接签名。
pub fn lower_semantic_with_runtime_links(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @lower.LinkedFunctionSignature],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let package_node = semantic_output.typed_syntax_tree.package_node
  let items : Array[@ast.TopItem] = []
  for item in runtime_declarations {
    items.push(item)
  }
  for item in package_node.items {
    items.push(item)
  }
  let lowering_input : @sem.SemanticOutput = {
    ..semantic_output,
    typed_syntax_tree: {
      ..semantic_output.typed_syntax_tree,
      package_node: { ..package_node, items },
    },
  }
  @lower.降级链接(
    lowering_input,
    target_params,
    @lower.default_lower_options(),
    linked_signatures,
  )
}

///|
/// 降级语义输出并携带生态源码包函数与值的链接签名。
pub fn lower_semantic_with_runtime_links_values(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @lower.LinkedFunctionSignature],
  linked_values : Map[String, @lower.LinkedValueSignature],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  lower_semantic_with_runtime_links_values_generic(
    semantic_output,
    runtime_declarations,
    target_params,
    linked_signatures,
    linked_values,
    Map([]),
    Map([]),
  )
}

///|
/// 降级语义输出并携带泛型源码仓库，供调用点生成单态函数。
pub fn lower_semantic_with_runtime_links_values_generic(
  semantic_output : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  linked_signatures : Map[String, @lower.LinkedFunctionSignature],
  linked_values : Map[String, @lower.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let package_node = semantic_output.typed_syntax_tree.package_node
  let items : Array[@ast.TopItem] = []
  for item in runtime_declarations {
    items.push(item)
  }
  for item in package_node.items {
    items.push(item)
  }
  let lowering_input : @sem.SemanticOutput = {
    ..semantic_output,
    typed_syntax_tree: {
      ..semantic_output.typed_syntax_tree,
      package_node: { ..package_node, items },
    },
  }
  @lower.降级链接值泛型(
    lowering_input,
    target_params,
    @lower.default_lower_options(),
    linked_signatures,
    linked_values,
    generic_sources,
    imported_types,
  )
}
