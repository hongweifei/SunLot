///|
/// 生态包源码编译：解析导入包源码、按依赖接口做语义分析、降级为中间表示，
/// 并为跨包调用补全链接签名。

///|
/// 把接口摘要类型映射为链接 ABI 类型；聚合与泛型类型按受管理指针传递。
fn link_signature_ty(ty : @sem.Type) -> @ir.Ty {
  match ty {
    @sem.Type::Unit => @ir.TUnit
    @sem.Type::Bool => @ir.TBool
    @sem.Type::Int(info) =>
      match (info.width, info.signedness) {
        (@sem.IntWidth::Bits8, @sem.IntSignedness::Signed) => @ir.TInt(@ir.I8, @ir.Signed)
        (@sem.IntWidth::Bits8, @sem.IntSignedness::Unsigned) => @ir.TInt(@ir.I8, @ir.Unsigned)
        (@sem.IntWidth::Bits16, @sem.IntSignedness::Signed) => @ir.TInt(@ir.I16, @ir.Signed)
        (@sem.IntWidth::Bits16, @sem.IntSignedness::Unsigned) => @ir.TInt(@ir.I16, @ir.Unsigned)
        (@sem.IntWidth::Bits32, @sem.IntSignedness::Signed) => @ir.ty_i32()
        (@sem.IntWidth::Bits32, @sem.IntSignedness::Unsigned) => @ir.ty_u32()
        (@sem.IntWidth::Bits64, @sem.IntSignedness::Signed) => @ir.ty_i64()
        (@sem.IntWidth::Bits64, @sem.IntSignedness::Unsigned) => @ir.ty_u64()
      }
    @sem.Type::Float(@sem.FloatWidth::Single) => @ir.TFloat(@ir.F32)
    @sem.Type::Float(@sem.FloatWidth::Double) => @ir.TFloat(@ir.F64)
    @sem.Type::Char => @ir.TChar
    @sem.Type::Text => @ir.TText
    @sem.Type::Bytes => @ir.TBytes
    @sem.Type::Option(elem) =>
      @ir.TErrorResult(link_signature_ty(elem), [])
    @sem.Type::Result(ok, _) =>
      @ir.TErrorResult(link_signature_ty(ok), [])
    @sem.Type::Array(_) | @sem.Type::FixedArray(_) | @sem.Type::ArrayView(_) |
    @sem.Type::ArrayViewMut(_) | @sem.Type::BytesView | @sem.Type::StringView |
    @sem.Type::Map(_, _) | @sem.Type::Tuple(_) | @sem.Type::Func(_) |
    @sem.Type::Ref(_) |
    @sem.Type::Struct(_) | @sem.Type::StructInst(_, _) | @sem.Type::Enum(_) |
    @sem.Type::EnumInst(_, _) | @sem.Type::TraitObject(_) |
    @sem.Type::TraitObjectInst(_, _) | @sem.Type::NamedError(_) |
    @sem.Type::NamedErrorInst(_, _) | @sem.Type::ErrorType |
    @sem.Type::GenericParam(_) | @sem.Type::TypeVar(_) | @sem.Type::Any |
    @sem.Type::Json | @sem.Type::BigInt | @sem.Type::V128 | @sem.Type::Regex |
    @sem.Type::Address | @sem.Type::Byte | @sem.Type::Bottom |
    @sem.Type::Range(_) | @sem.Type::Refined(_, _) => @ir.TRawPtr
  }
}

///|
/// 由接口摘要构造源码包函数的链接签名表。
pub fn link_signatures_from_summary(
  summary : @sem.InterfaceSummary,
) -> Map[String, @lower.LinkedFunctionSignature] {
  let signatures : Map[String, @lower.LinkedFunctionSignature] = Map([])
  for fn_summary in summary.functions {
    let params : Array[@ir.Ty] = []
    for ty in fn_summary.param_types {
      params.push(link_signature_ty(ty))
    }
    let kinds : Array[String] = []
    let labels : Array[String?] = []
    if fn_summary.param_kinds.length() == fn_summary.param_types.length() {
      for kind in fn_summary.param_kinds {
        kinds.push(kind)
      }
    } else {
      for _ in fn_summary.param_types {
        kinds.push("positional")
      }
    }
    if fn_summary.param_labels.length() == fn_summary.param_types.length() {
      for label in fn_summary.param_labels {
        labels.push(label)
      }
    } else {
      for _ in fn_summary.param_types {
        labels.push(None)
      }
    }
    let defaults : Array[@lower.LinkedDefaultValue?] = []
    for _ in fn_summary.param_types {
      defaults.push(None)
    }
    signatures[summary.package_path + "::" + fn_summary.name] = {
      params,
      ret: link_signature_ty(fn_summary.return_type),
      fallible: fn_summary.error_effects.length() > 0,
      param_labels: labels,
      param_kinds: kinds,
      param_defaults: defaults,
    }
  }
  signatures
}

///|
/// 构造生态包的工程包规格；导入别名取包路径末段。
fn ecosystem_package_spec(
  project_root : String,
  source : @proj.EcosystemSourcePackage,
) -> @proj.PackageSpec {
  let imports : Array[@proj.SunPkgImport] = []
  for dependency in source.dependencies {
    imports.push({
      path: dependency,
      package_alias: @pub.path_last_segment(dependency),
      members: [],
      line: 1,
    })
  }
  let (module_name, _) = @driver.split_package_name(source.import_path)
  {
    package_name: source.import_path,
    module_name,
    directory: source.directory,
    files: source.files,
    config: {
      project_root: Some(project_root),
      package_file: None,
      package_name: Some(source.import_path),
      package_type: Some(@proj.PackageType::Library),
      backend: None,
      imports,
    },
    external: true,
  }
}

///|
/// 解析并分析生态包源码，依赖通过接口摘要装载。
pub fn analyze_ecosystem_source(
  project_root : String,
  source : @proj.EcosystemSourcePackage,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
  let spec = ecosystem_package_spec(project_root, source)
  let contents_all : Map[String, String] = Map([])
  analyze_project_package(project_root, spec, compiled_bindings, contents_all)
}

///|
/// 生态包函数名前缀：包路径加双冒号。
pub fn ecosystem_function_name(package_path : String, name : String) -> String {
  package_path + "::" + name
}

///|
/// 给生态包中间表示添加包名前缀；运行库声明对应的函数保留原名以参与合并去重。
pub fn prefix_ecosystem_module(
  module : @ir.Module,
  package_path : String,
  runtime_function_names : Array[String],
) -> @ir.Module {
  let types : Array[@ir.TypeDesc] = []
  for desc in module.types {
    types.push({ ..desc, name: ecosystem_function_name(package_path, desc.name) })
  }
  let globals : Array[@ir.Global] = []
  for global in module.globals {
    globals.push({ ..global, name: ecosystem_function_name(package_path, global.name) })
  }
  let externals : Array[@ir.ExternDecl] = []
  for decl in module.externals {
    externals.push({ ..decl, name: ecosystem_function_name(package_path, decl.name) })
  }
  let functions : Array[@ir.Function] = []
  for func in module.functions {
    let mut preserved = @pub.text_starts_with(func.name, "__外部链接:") ||
      @pub.text_starts_with(func.name, "__外部取值:")
    for name in runtime_function_names {
      if name == func.name {
        preserved = true
      }
    }
    if preserved {
      functions.push(func)
    } else {
      let full_name = ecosystem_function_name(package_path, func.name)
      functions.push({
        ..func,
        name: full_name,
        symbol: "sunlot_" + full_name,
      })
    }
  }
  let exports : Array[@ir.Export] = []
  for item in module.exports {
    exports.push({
      ..item,
      name: ecosystem_function_name(package_path, item.name),
    })
  }
  { ..module, types, globals, externals, functions, exports }
}

///|
/// 把源码包中的泛型函数登记到单态化仓库。
pub fn collect_generic_sources(
  package_path : String,
  items : Array[@ast.TopItem],
  generic_sources : Map[String, @ast.TopItem],
) -> Unit {
  for item in items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => if decl.type_params.length() > 0 {
        generic_sources[package_path + "::" + decl.name] = item
      }
      @ast.TopItemKind::Impl(impl_decl) => if impl_decl.type_params.length() > 0 {
        let base = match impl_decl.for_type.kind {
          @ast.TypeKind::Named(name, _, _) => name
          _ => ""
        }
        if base.length() > 0 {
          for method in impl_decl.methods {
            generic_sources[package_path + "::" + base + "::" + method.name] = item
          }
        }
      }
      _ => ()
    }
  }
}

///|
/// 降级生态包源码并添加包名前缀；入口解除绑定，初始化保持合并顺序。
pub fn lower_ecosystem_source(
  item : AnalyzedPackage,
  runtime_declarations : Array[@ast.TopItem],
  target_params : @lower.TargetParams,
  runtime_function_names : Array[String],
  linked_signatures : Map[String, @lower.LinkedFunctionSignature],
  linked_values : Map[String, @lower.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let lowered = match lower_semantic_with_runtime_links_values_generic(
    item.semantic,
    runtime_declarations,
    target_params,
    linked_signatures,
    linked_values,
    generic_sources,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let entry_name = "__生态包入口_" + @driver.safe_file_stem(item.spec.package_name)
  let detached = detach_module_entry(lowered, entry_name)
  Ok(prefix_ecosystem_module(detached, item.spec.package_name, runtime_function_names))
}

///|
/// 把默认参数的字面量初值转换为链接默认值；非字面量保持为空。
fn link_default_literal(expr : @ast.Expr) -> @lower.LinkedDefaultValue? {
  match expr.kind {
    @ast.ExprKind::Literal(@ast.Literal::Unit) => Some(@lower.LinkedDefaultValue::Unit)
    @ast.ExprKind::Literal(@ast.Literal::Bool(value)) => Some(@lower.LinkedDefaultValue::Bool(value))
    @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
      Some(@lower.LinkedDefaultValue::Int(value.to_int64()))
    @ast.ExprKind::Literal(@ast.Literal::Int64(value)) =>
      Some(@lower.LinkedDefaultValue::Int(value))
    @ast.ExprKind::Literal(@ast.Literal::Float(value)) =>
      Some(@lower.LinkedDefaultValue::Float(value))
    @ast.ExprKind::Literal(@ast.Literal::String(value)) =>
      Some(@lower.LinkedDefaultValue::Text(value))
    _ => None
  }
}

///|
/// 由接口摘要与源码声明构造链接签名，补入字面量默认参数值。
pub fn link_signatures_from_analyzed(
  item : AnalyzedPackage,
) -> Map[String, @lower.LinkedFunctionSignature] {
  let signatures = link_signatures_from_summary(item.semantic.interface_summary)
  for top_item in item.package_node.items {
    match top_item.kind {
      @ast.TopItemKind::Function(decl) => {
        let key = item.spec.package_name + "::" + decl.name
        match signatures.get(key) {
          Some(signature) => {
            let defaults : Array[@lower.LinkedDefaultValue?] = []
            for param in decl.params {
              let value = if param.kind == @ast.ParamKind::Default {
                match param.default_value {
                  Some(expr) => link_default_literal(expr)
                  None => None
                }
              } else {
                None
              }
              defaults.push(value)
            }
            signatures[key] = { ..signature, param_defaults: defaults }
          }
          None => ()
        }
      }
      _ => ()
    }
  }
  signatures
}

///|
/// 由接口摘要构造生态包值的链接签名表。
pub fn link_values_from_summary(
  summary : @sem.InterfaceSummary,
) -> Map[String, @lower.LinkedValueSignature] {
  let values : Map[String, @lower.LinkedValueSignature] = Map([])
  for item in summary.values {
    values[summary.package_path + "::" + item.name] = {
      ty: link_signature_ty(item.ty),
      mutable: item.mutable,
    }
  }
  values
}

///|
/// 在程序入口前依次调用源码包初始化函数，确保包级全局值在用户代码前完成初始化。
pub fn prepend_entry_initializers(
  module : @ir.Module,
  init_names : Array[String],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  if init_names.length() == 0 || module.entry_func < 0 {
    return Ok(module)
  }
  let init_indices : Array[Int] = []
  for name in init_names {
    let index = module.find_function(name)
    if index < 0 {
      return Err([
        @driver.config_error("找不到源码包初始化函数「" + name + "」。"),
      ])
    }
    init_indices.push(index)
  }
  let original_index = module.entry_func
  let original = module.functions[original_index]
  module.functions[original_index] = {
    ..original,
    name: "__用户入口",
    symbol: "sunlot___用户入口",
  }
  let builder = @ir.new_func_builder(
    "程序入口",
    "sunlot_程序入口",
    @ir.CInternal,
  )
  builder.set_return_type(@ir.ty_i32())
  for index in init_indices {
    let result = builder.new_value(@ir.ty_i32())
    builder.emit(@ir.instr_call(index, [], result))
  }
  let result = builder.new_value(original.ret_ty)
  builder.emit(@ir.instr_call(original_index, [], result))
  if @ir.ty_equal(original.ret_ty, @ir.TUnit) {
    builder.emit(@ir.instr_return_unit())
  } else {
    builder.emit(@ir.instr_return(result))
  }
  let wrapper_index = module.add_function(builder.finish())
  Ok({ ..module, entry_func: wrapper_index })
}
