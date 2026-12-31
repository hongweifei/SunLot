///|
/// 运行库与平台适配层标准编译：统一前端、语义分析、中间表示降级与公共合并接口。

///|
/// 读取一组运行库源文件的文本内容。
fn read_runtime_sources(
  files : Array[String],
) -> Result[Map[String, String], @pub.Diagnostic] {
  let contents : Map[String, String] = Map([])
  for file in files {
    match @driver.read_text_file(file, @driver.SF_READ_SOURCE, "运行库源文件") {
      Ok(text) => contents[file] = text
      Err(diag) => return Err(diag)
    }
  }
  Ok(contents)
}

///|
/// 通过统一前端解析运行库源码包。
fn parse_runtime_package(
  short_name : String,
  files : Array[String],
  contents : Map[String, String],
) -> Result[@ast.PackageNode, Array[@pub.Diagnostic]] {
  if files.length() == 0 {
    return Err([@driver.config_error("运行库源码清单为空。")])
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
    short_name,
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
/// 通过语义公开入口分析运行库源码包。
fn analyze_runtime_package(
  module_name : String,
  package_path : String,
  package_node : @ast.PackageNode,
) -> Result[@sem.SemanticOutput, Array[@pub.Diagnostic]] {
  match @check.analyze_package({
    package_node,
    module_name,
    package_name: package_path,
    loaded_modules: [],
    builtin_rules: @builtin.builtin_type_rules(),
    file_prefix: "",
  }) {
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
/// 通过中间表示公开入口降级运行库语义输出。
fn lower_runtime_package(
  semantic_output : @sem.SemanticOutput,
  target_params : @lower.TargetParams,
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  @lower.降级(
    @sem.lowering_input(semantic_output),
    target_params,
    { ..@lower.default_lower_options(), instrument_frames: false },
  )
}

///|
/// 将运行库合成入口改名并解除入口绑定，避免占用用户程序入口名称。
pub fn detach_module_entry(
  ir_module : @ir.Module,
  entry_name : String,
) -> @ir.Module {
  if ir_module.entry_func < 0 || ir_module.entry_func >= ir_module.functions.length() {
    return ir_module
  }
  let functions = ir_module.functions.copy()
  let entry_function = functions[ir_module.entry_func.to_int()]
  functions[ir_module.entry_func.to_int()] = {
    ..entry_function,
    name: entry_name,
    symbol: "sunlot_" + entry_name,
  }
  ir_module
    .with_functions(functions)
    .with_entry(@ir.FunctionId::from_int(-1))
}

///|
/// 从运行库源码语法树提取用户包降级所需的运行库函数声明（函数体置空，由最终合并由真实运行库模块替换）。
fn runtime_function_declarations(
  package_node : @ast.PackageNode,
) -> Array[@ast.TopItem] {
  let items : Array[@ast.TopItem] = []
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) =>
        if decl.kind != @ast.FunctionKind::Extern {
          items.push({
            kind: @ast.TopItemKind::Function({
              ..decl,
              body: None,
            }),
            meta: item.meta,
          })
        }
      _ => ()
    }
  }
  items
}

///|
/// 运行库包在缓存中的路径标识。
const RUNTIME_PACKAGE_PATH : String = "运行库/运行时"

///|
/// 分析运行库并写入缓存：未命中时解析分析，失败结论同样缓存。
fn analyze_and_store_runtime(
  ctx : @cache.CacheContext,
  key : String,
  runtime_node : @ast.PackageNode,
) -> Result[@sem.SemanticOutput, Array[@pub.Diagnostic]] {
  match analyze_runtime_package("运行库", RUNTIME_PACKAGE_PATH, runtime_node) {
    Ok(semantic) => {
      let encoder = @cache.Encoder::new()
      @cache.encode_package_semantic(encoder, semantic)
      @cache.write_entry(ctx.root, key, @cache.CacheEntry::Semantic(encoder.finish()))
      Ok(semantic)
    }
    Err(diagnostics) => {
      @cache.write_entry(ctx.root, key, @cache.CacheEntry::Failure(diagnostics))
      Err(diagnostics)
    }
  }
}

///|
/// 运行库语义分析：命中缓存时还原语义产物，未命中或缓存不可用时常规分析。
fn analyze_runtime_package_cached(
  cache : @cache.CacheContext?,
  files : Array[String],
  runtime_node : @ast.PackageNode,
) -> Result[@sem.SemanticOutput, Array[@pub.Diagnostic]] {
  match cache {
    Some(ctx) => {
      let key = @cache.package_key(ctx, RUNTIME_PACKAGE_PATH, files, [])
      match @cache.read_entry(ctx.root, key) {
        Some(entry) =>
          match entry {
            @cache.CacheEntry::Failure(diagnostics) => Err(diagnostics)
            @cache.CacheEntry::Semantic(bytes) => {
              let decoder = @cache.Decoder::new(bytes.to_array())
              match @cache.decode_package_semantic(decoder) {
                Ok(semantic) => Ok(semantic)
                Err(_) => {
                  @cache.remove_entry(ctx.root, key)
                  analyze_and_store_runtime(ctx, key, runtime_node)
                }
              }
            }
          }
        None => analyze_and_store_runtime(ctx, key, runtime_node)
      }
    }
    None => analyze_runtime_package("运行库", RUNTIME_PACKAGE_PATH, runtime_node)
  }
}

///|
/// 编译运行库源码为中间表示模块，并返回供用户包降级解析调用签名的函数声明集合。
pub fn compile_runtime_module(
  target : @pub.Target,
  runtime_root : String,
  target_params : @lower.TargetParams,
  cache : @cache.CacheContext?,
) -> Result[(@ir.Module, Array[@ast.TopItem]), Array[@pub.Diagnostic]] {
  let (core_files, platform_files) = match @proj.runtime_source_lists(runtime_root, target) {
    Ok(files) => files
    Err(diag) => return Err([diag])
  }
  let files : Array[String] = []
  for file in platform_files {
    files.push(file)
  }
  for file in core_files {
    files.push(file)
  }
  let contents = match read_runtime_sources(files) {
    Ok(value) => value
    Err(diag) => return Err([diag])
  }
  let runtime_node = match parse_runtime_package("运行时", files, contents) {
    Ok(node) => node
    Err(diagnostics) => return Err(diagnostics)
  }
  let runtime_semantic = match analyze_runtime_package_cached(
    cache,
    files,
    runtime_node,
  ) {
    Ok(output) => output
    Err(diagnostics) => return Err(diagnostics)
  }
  let runtime_module = match lower_runtime_package(runtime_semantic, target_params) {
    Ok(lowered) => detach_module_entry(lowered, "__运行库_入口")
    Err(diagnostics) => return Err(diagnostics)
  }
  for i in 0..<runtime_module.functions.length() {
    let func = runtime_module.functions[i]
    runtime_module.replace_function(@ir.FunctionId::from_int(i), { ..func, is_runtime: true })
  }
  let signatures = runtime_function_declarations(
    runtime_semantic.typed_syntax_tree.package_node,
  )
  Ok((runtime_module, signatures))
}

///|
/// 按运行库 → 用户包顺序合并中间表示模块；运行库入口已解除，用户入口保持唯一。
pub fn merge_runtime_with_user(
  runtime_module : @ir.Module,
  user_module : @ir.Module,
) -> Result[@ir.Module, String] {
  @ir.合并模块(runtime_module, user_module)
}
