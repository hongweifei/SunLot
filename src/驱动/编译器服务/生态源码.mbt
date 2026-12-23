///|
/// 生态包源码编译：解析导入包源码、按依赖接口做语义分析、降级为中间表示，
/// 并为跨包调用补全链接签名。

///|
/// 由接口摘要构造源码包函数的链接签名表。
pub fn link_signatures_from_summary(
  summary : @sem.InterfaceSummary,
) -> Map[String, @sem.LinkedFunctionSignature] {
  let signatures : Map[String, @sem.LinkedFunctionSignature] = Map([])
  for fn_summary in summary.functions {
    let params : Array[@sem.Type] = []
    for ty in fn_summary.param_types {
      params.push(ty)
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
    let defaults : Array[@sem.LinkedDefaultValue?] = []
    for _ in fn_summary.param_types {
      defaults.push(None)
    }
    let errors : Array[@sem.Type] = []
    for error_ty in fn_summary.error_effects {
      errors.push(error_ty)
    }
    signatures[summary.package_path + "::" + fn_summary.name] = {
      params,
      ret: fn_summary.return_type,
      fallible: fn_summary.error_effects.length() > 0,
      errors,
      param_labels: labels,
      param_kinds: kinds,
      param_defaults: defaults,
    }
  }
  for impl_summary in summary.impls {
    let type_base = match impl_summary.for_type {
      @sem.Type::Struct(id) | @sem.Type::StructInst(id, _) |
      @sem.Type::Enum(id) | @sem.Type::EnumInst(id, _) =>
        id.display_name
      _ => ""
    }
    if type_base.length() == 0 {
      continue
    }
    for method in impl_summary.methods {
      let params : Array[@sem.Type] = []
      for ty in method.param_types {
        params.push(ty)
      }
      let kinds : Array[String] = []
      for _ in method.param_types {
        kinds.push("positional")
      }
      let labels : Array[String?] = []
      for _ in method.param_types {
        labels.push(None)
      }
      let defaults : Array[@sem.LinkedDefaultValue?] = []
      for _ in method.param_types {
        defaults.push(None)
      }
      let impl_key = summary.package_path + "::#impl:" + type_base + "::" +
        method.name
      let errors : Array[@sem.Type] = []
      for error_ty in method.error_effects {
        errors.push(error_ty)
      }
      signatures[impl_key] = {
        params,
        ret: method.return_type,
        fallible: method.error_effects.length() > 0,
        errors,
        param_labels: labels,
        param_kinds: kinds,
        param_defaults: defaults,
      }
    }
  }
  signatures
}

///|
/// 构造生态包的工程包规格；导入别名取包路径末段。
fn ecosystem_package_spec(
  project_root : String,
  source : @ecoiface.EcosystemSourcePackage,
) -> @proj.PackageSpec {
  let imports : Array[@proj.SunPkgImport] = []
  for import_item in source.imports {
    imports.push(import_item)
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
  source : @ecoiface.EcosystemSourcePackage,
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
  let prefixed = { ..module, types, globals, externals, functions, exports }
  // 前缀改写会改变类型、全局、外部声明与函数名称，必须同步重建模块索引。
  prefixed.rebuild_symbols()
  prefixed
}

///|
/// 把源码包中的类型声明登记到跨包共享类型仓库。
pub fn collect_imported_types(
  package_path : String,
  items : Array[@ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
) -> Unit {
  for item in items {
    match item.kind {
      @ast.TopItemKind::Struct(_) | @ast.TopItemKind::Enum(_) |
      @ast.TopItemKind::ErrorType(_) => match item.kind {
        @ast.TopItemKind::Struct(decl) =>
          imported_types[package_path + "::" + decl.name] = item
        @ast.TopItemKind::Enum(decl) =>
          imported_types[package_path + "::" + decl.name] = item
        @ast.TopItemKind::ErrorType(decl) =>
          imported_types[package_path + "::" + decl.name] = item
        _ => ()
      }
      _ => ()
    }
  }
}

fn impl_summary_matches_base(
  summary : @sem.InterfaceImplSummary,
  base : String,
) -> Bool {
  match summary.for_type {
    @sem.Type::Struct(id) | @sem.Type::StructInst(id, _) |
    @sem.Type::Enum(id) | @sem.Type::EnumInst(id, _) =>
      id.display_name == base || id.name == base
    _ => false
  }
}

///|
/// 把源码包中的泛型函数登记到单态化仓库。
pub fn collect_generic_sources(
  package_path : String,
  items : Array[@ast.TopItem],
  impls : Array[@sem.InterfaceImplSummary],
  generic_sources : Map[String, @ast.TopItem],
) -> Unit {
  for item in items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => if decl.type_params.length() > 0 {
        generic_sources[package_path + "::" + decl.name] = item
      }
      @ast.TopItemKind::Impl(impl_decl) => {
        let mut has_generic = impl_decl.type_params.length() > 0
        for candidate in impl_decl.methods {
          if candidate.type_params.length() > 0 {
            has_generic = true
          }
        }
        if !has_generic {
          continue
        }
        let base = match impl_decl.for_type.kind {
          @ast.TypeKind::Named(name, _, _) => name
          @ast.TypeKind::Array(_) => "Array"
          @ast.TypeKind::FixedArray(_) => "FixedArray"
          @ast.TypeKind::Map(_, _) => "Map"
          @ast.TypeKind::Option(_) => "Option"
          @ast.TypeKind::Result(_, _) => "Result"
          @ast.TypeKind::Ref(_) => "Ref"
          @ast.TypeKind::Function(_, _) => "Function"
          @ast.TypeKind::Tuple(items) => "Tuple" + items.length().to_string()
          _ => ""
        }
        if base.length() > 0 {
          let updated_methods : Array[@ast.FunctionDecl] = []
          for method in impl_decl.methods {
            let mut param_typs : Array[@sem.Type] = []
            let mut ret_ty : @sem.Type? = None
            for summary in impls {
              if impl_summary_matches_base(summary, base) {
                for candidate in summary.methods {
                  if candidate.name == method.name {
                    param_typs = candidate.param_types
                    ret_ty = Some(candidate.return_type)
                  }
                }
              }
            }
            let new_params : Array[@ast.Param] = []
            for i in 0..<method.params.length() {
              let param = method.params[i]
              let type_expr = match param.type_expr {
                Some(existing) => Some(existing)
                None => if i < param_typs.length() {
                  match @sem.semantic_type_to_ast(param_typs[i], param.meta) {
                    Some(found) => Some(found)
                    None => None
                  }
                } else {
                  None
                }
              }
              new_params.push({ ..param, type_expr })
            }
            let new_ret = match method.return_type {
              Some(existing) => Some(existing)
              None => match ret_ty {
                Some(found) => match @sem.semantic_type_to_ast(found, method.meta) {
                  Some(te) => Some(te)
                  None => None
                }
                None => None
              }
            }
            updated_methods.push({
              ..method,
              params: new_params,
              return_type: new_ret,
            })
          }
          let updated_item = @ast.TopItem::{
            kind: @ast.TopItemKind::Impl({ ..impl_decl, methods: updated_methods }),
            meta: item.meta,
          }
          for method in updated_methods {
            if impl_decl.type_params.length() > 0 || method.type_params.length() > 0 {
              generic_sources[package_path + "::" + base + "::" + method.name] = updated_item
            }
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
  linked_signatures : Map[String, @sem.LinkedFunctionSignature],
  linked_values : Map[String, @sem.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let lowered = match lower_semantic_with_runtime_links_values_generic(
    item.semantic,
    runtime_declarations,
    target_params,
    linked_signatures,
    linked_values,
    generic_sources,
    imported_types,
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
fn link_default_literal(expr : @ast.Expr) -> @sem.LinkedDefaultValue? {
  match expr.kind {
    @ast.ExprKind::Literal(@ast.Literal::Unit) => Some(@sem.LinkedDefaultValue::Unit)
    @ast.ExprKind::Literal(@ast.Literal::Bool(value)) => Some(@sem.LinkedDefaultValue::Bool(value))
    @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
      Some(@sem.LinkedDefaultValue::Int(value.to_int64()))
    @ast.ExprKind::Literal(@ast.Literal::Int64(value)) =>
      Some(@sem.LinkedDefaultValue::Int(value))
    @ast.ExprKind::Literal(@ast.Literal::Float(value)) =>
      Some(@sem.LinkedDefaultValue::Float(value))
    @ast.ExprKind::Literal(@ast.Literal::String(value)) =>
      Some(@sem.LinkedDefaultValue::Text(value))
    _ => None
  }
}

///|
/// 由接口摘要与源码声明构造链接签名，补入字面量默认参数值。
fn checked_source_signature(
  semantic : @sem.SemanticOutput,
  decl : @ast.FunctionDecl,
  type_name : String?,
) -> @sem.LinkedFunctionSignature? {
  let signature = match type_name {
    Some(base) => {
      let suffix = base + "::" + decl.name
      let mut found : @sem.FuncType? = None
      for body in semantic.checked_declarations.functions {
        if body.name == decl.name &&
          @pub.text_ends_with(body.symbol_name, suffix) {
          found = Some(body.signature)
        }
      }
      found
    }
    None => {
      let mut found : @sem.FuncType? = None
      for body in semantic.checked_declarations.functions {
        if body.name == decl.name {
          found = Some(body.signature)
        }
      }
      found
    }
  }
  let signature = match signature {
    Some(found) => found
    None => return None
  }
  let labels : Array[String?] = []
  let kinds : Array[String] = []
  let defaults : Array[@sem.LinkedDefaultValue?] = []
  for param in decl.params {
    labels.push(@ast.param_label(param))
    let kind = match param.kind {
      @ast.ParamKind::Positional => "positional"
      @ast.ParamKind::Labelled => "labelled"
      @ast.ParamKind::Default => "default"
      @ast.ParamKind::Optional => "optional"
    }
    kinds.push(kind)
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
  let errors : Array[@sem.Type] = []
  for error_ty in signature.errors {
    errors.push(error_ty)
  }
  Some({
    params: signature.params,
    ret: signature.ret,
    fallible: errors.length() > 0,
    errors,
    param_labels: labels,
    param_kinds: kinds,
    param_defaults: defaults,
  })
}

pub fn link_signatures_from_analyzed(
  item : AnalyzedPackage,
) -> Map[String, @sem.LinkedFunctionSignature] {
  let signatures = link_signatures_from_summary(item.semantic.interface_summary)
  for top_item in item.package_node.items {
    match top_item.kind {
      @ast.TopItemKind::Function(decl) => {
        let key = item.spec.package_name + "::" + decl.name
        match signatures.get(key) {
          Some(signature) => {
            let defaults : Array[@sem.LinkedDefaultValue?] = []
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
          None => match checked_source_signature(
            item.semantic, decl, None,
          ) {
            Some(signature) => signatures[key] = signature
            None => ()
          }
        }
      }
      @ast.TopItemKind::Impl(impl_decl) => {
        let type_base = match impl_decl.for_type.kind {
          @ast.TypeKind::Named(name, _, _) => name
          _ => ""
        }
        if type_base.length() > 0 {
          for method in impl_decl.methods {
            let key = item.spec.package_name + "::#impl:" + type_base +
              "::" + method.name
            match checked_source_signature(
              item.semantic, method, Some(type_base),
            ) {
              Some(signature) => signatures[key] = signature
              None => ()
            }
          }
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
) -> Map[String, @sem.LinkedValueSignature] {
  let values : Map[String, @sem.LinkedValueSignature] = Map([])
  for item in summary.values {
    values[summary.package_path + "::" + item.name] = {
      ty: item.ty,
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
  let init_indices : Array[@ir.FunctionId] = []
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
  let original = module.functions[original_index.to_int()]
  module.functions[original_index.to_int()] = {
    ..original,
    name: "__用户入口",
    symbol: "sunlot___用户入口",
  }
  // 原入口改名后立即重建索引，避免旧入口名与新包装入口在索引中错位。
  module.rebuild_symbols()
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
