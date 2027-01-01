///|
/// 生态包源码编译：解析导入包源码、按依赖接口做语义分析、降级为中间表示，
/// 并为跨包调用补全链接签名。

///|
/// 查找文本中最后一次双冒号的位置。
fn last_double_colon_index(text : String) -> Int {
  let chars = text.to_array()
  let mut found = -1
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      found = i
    }
    i = i + 1
  }
  found
}

///|
/// 把类型名规范化为链接方法键使用的接收者基名。
fn impl_named_base_name(name : String) -> String {
  match @sem.resolve_builtin_scalar_type(name) {
    Some(ty) => @sem.impl_receiver_base(ty)
    None => match @sem.resolve_builtin_generic(name) {
      Some(kind) => @sem.impl_receiver_base(
        @sem.make_builtin_generic_type(kind, []),
      )
      None => name
    }
  }
}

///|
/// 由函数名推导链接方法键；不含双冒号时返回空。
fn summary_function_method_key(
  package_path : String,
  name : String,
) -> String? {
  let index = last_double_colon_index(name)
  if index <= 0 || index + 2 >= name.length() {
    return None
  }
  let chars = name.to_array()
  let base = String::from_array(chars[0:index])
  let method = String::from_array(chars[(index + 2):chars.length()])
  if base.length() == 0 || method.length() == 0 {
    return None
  }
  Some(
    package_path + "::#impl:" + impl_named_base_name(base) + "::" + method,
  )
}

///|
/// 复制类型数组。
fn clone_semantic_types(values : Array[@sem.Type]) -> Array[@sem.Type] {
  let result : Array[@sem.Type] = []
  for value in values {
    result.push(value)
  }
  result
}

///|
/// 由接口摘要构造链接签名；不携带默认表达式信息时对应位置留空。
fn link_signature_from_metadata(
  params : Array[@sem.Type],
  return_type : @sem.Type,
  error_effects : Array[@sem.Type],
  param_labels : Array[String?],
  param_kinds : Array[String],
) -> @sem.LinkedFunctionSignature {
  let labels : Array[String?] = []
  for label in param_labels {
    labels.push(label)
  }
  let kinds : Array[String] = []
  for kind in param_kinds {
    kinds.push(kind)
  }
  let defaults : Array[@sem.LinkedDefaultValue?] = []
  let exprs : Array[@ast.Expr?] = []
  for _ in 0..<params.length() {
    defaults.push(None)
    exprs.push(None)
  }
  {
    params: clone_semantic_types(params),
    ret: return_type,
    fallible: error_effects.length() > 0,
    errors: clone_semantic_types(error_effects),
    param_labels: labels,
    param_kinds: kinds,
    param_defaults: defaults,
    param_default_exprs: exprs,
  }
}

///|
/// 替换接口摘要类型中的特质自身类型。
fn substitute_interface_self_type(
  ty : @sem.Type,
  concrete : @sem.Type,
) -> @sem.Type {
  match ty {
    @sem.Type::GenericParam(name) => if name == "自身类型" {
      concrete
    } else {
      ty
    }
    @sem.Type::Range(inner) =>
      @sem.Type::Range(substitute_interface_self_type(inner, concrete))
    @sem.Type::Refined(id, base) => @sem.Type::Refined(
      id, substitute_interface_self_type(base, concrete),
    )
    @sem.Type::StructInst(id, args) => {
      let mapped : Array[@sem.Type] = []
      for arg in args {
        mapped.push(substitute_interface_self_type(arg, concrete))
      }
      @sem.Type::StructInst(id, mapped)
    }
    @sem.Type::EnumInst(id, args) => {
      let mapped : Array[@sem.Type] = []
      for arg in args {
        mapped.push(substitute_interface_self_type(arg, concrete))
      }
      @sem.Type::EnumInst(id, mapped)
    }
    @sem.Type::TraitObjectInst(id, args) => {
      let mapped : Array[@sem.Type] = []
      for arg in args {
        mapped.push(substitute_interface_self_type(arg, concrete))
      }
      @sem.Type::TraitObjectInst(id, mapped)
    }
    @sem.Type::NamedErrorInst(id, args) => {
      let mapped : Array[@sem.Type] = []
      for arg in args {
        mapped.push(substitute_interface_self_type(arg, concrete))
      }
      @sem.Type::NamedErrorInst(id, mapped)
    }
    @sem.Type::Ref(inner) =>
      @sem.Type::Ref(substitute_interface_self_type(inner, concrete))
    @sem.Type::Array(elem) =>
      @sem.Type::Array(substitute_interface_self_type(elem, concrete))
    @sem.Type::FixedArray(elem) =>
      @sem.Type::FixedArray(substitute_interface_self_type(elem, concrete))
    @sem.Type::ArrayView(elem) =>
      @sem.Type::ArrayView(substitute_interface_self_type(elem, concrete))
    @sem.Type::ArrayViewMut(elem) =>
      @sem.Type::ArrayViewMut(substitute_interface_self_type(elem, concrete))
    @sem.Type::Map(key, value) => @sem.Type::Map(
      substitute_interface_self_type(key, concrete),
      substitute_interface_self_type(value, concrete),
    )
    @sem.Type::Option(inner) =>
      @sem.Type::Option(substitute_interface_self_type(inner, concrete))
    @sem.Type::Result(ok, err) => @sem.Type::Result(
      substitute_interface_self_type(ok, concrete),
      substitute_interface_self_type(err, concrete),
    )
    @sem.Type::Tuple(items) => {
      let result : Array[@sem.Type] = []
      for item in items {
        result.push(substitute_interface_self_type(item, concrete))
      }
      @sem.Type::Tuple(result)
    }
    @sem.Type::Func(ft) => {
      let params : Array[@sem.Type] = []
      for param in ft.params {
        params.push(substitute_interface_self_type(param, concrete))
      }
      let errors : Array[@sem.Type] = []
      for err in ft.errors {
        errors.push(substitute_interface_self_type(err, concrete))
      }
      @sem.Type::Func({
        params,
        ret: substitute_interface_self_type(ft.ret, concrete),
        errors,
      })
    }
    _ => ty
  }
}

///|
/// 由特质方法补出一条实现链接签名，供接口摘要缺失方法体时按需补编译源码包。
fn insert_trait_impl_signature(
  signatures : Map[String, @sem.LinkedFunctionSignature],
  package_path : String,
  for_type : @sem.Type,
  method : @sem.InterfaceMethodSummary,
) -> Unit {
  let base = @sem.impl_receiver_base(for_type)
  if base.length() == 0 {
    return
  }
  let key = package_path + "::#impl:" + base + "::" + method.name
  if signatures.get(key) is Some(_) {
    return
  }
  let params : Array[@sem.Type] = []
  for param_ty in method.param_types {
    params.push(substitute_interface_self_type(param_ty, for_type))
  }
  let errors : Array[@sem.Type] = []
  for error_ty in method.error_effects {
    errors.push(substitute_interface_self_type(error_ty, for_type))
  }
  let labels : Array[String?] = []
  for label in method.param_labels {
    labels.push(label)
  }
  let kinds : Array[String] = []
  for kind in method.param_kinds {
    kinds.push(kind)
  }
  let defaults : Array[@sem.LinkedDefaultValue?] = []
  let exprs : Array[@ast.Expr?] = []
  for _ in 0..<params.length() {
    defaults.push(None)
    exprs.push(None)
  }
  signatures[key] = {
    params,
    ret: substitute_interface_self_type(method.return_type, for_type),
    fallible: errors.length() > 0,
    errors,
    param_labels: labels,
    param_kinds: kinds,
    param_defaults: defaults,
    param_default_exprs: exprs,
  }
}

///|
/// 接口摘要不携带特质实现方法签名与派生实现，按特质摘要补齐链接签名。
pub fn augment_missing_trait_impl_signatures(
  summary : @sem.InterfaceSummary,
  trait_summaries : Map[String, @sem.InterfaceTraitSummary],
  signatures : Map[String, @sem.LinkedFunctionSignature],
) -> Unit {
  for impl_summary in summary.impls {
    match impl_summary.trait_name {
      Some(trait_name) if impl_summary.methods.length() == 0 =>
        match trait_summaries.get(trait_name) {
          Some(trait_summary) =>
            for method in trait_summary.methods {
              insert_trait_impl_signature(
                signatures, summary.package_path, impl_summary.for_type, method,
              )
            }
          None => ()
        }
      _ => ()
    }
  }
  match trait_summaries.get("Debug") {
    Some(debug_trait) =>
      for ty in summary.types {
        if ty.type_params.length() > 0 {
          continue
        }
        let mut has_debug = false
        for derive_name in ty.derives {
          if @pub.text_ends_with(derive_name, "Debug") {
            has_debug = true
          }
        }
        if !has_debug {
          continue
        }
        let id : @sem.NamedTypeId = {
          pkg: summary.package_path,
          name: ty.name,
          display_name: ty.name,
        }
        let for_type = match ty.kind {
          "记录" => @sem.Type::Struct(id)
          "错误类型" | "不透明错误类型" => @sem.Type::NamedError(id)
          _ => @sem.Type::Enum(id)
        }
        for method in debug_trait.methods {
          insert_trait_impl_signature(
            signatures, summary.package_path, for_type, method,
          )
        }
      }
    None => ()
  }
}

///|
/// 由接口摘要构造源码包函数与方法的链接签名表，元数据不完整时返回诊断。
pub fn link_signatures_from_summary(
  summary : @sem.InterfaceSummary,
) -> Result[Map[String, @sem.LinkedFunctionSignature], Array[@pub.Diagnostic]] {
  let validation = @iface.validate_interface_summary(summary)
  if validation.length() > 0 {
    return Err(validation)
  }
  let signatures : Map[String, @sem.LinkedFunctionSignature] = Map([])
  for fn_summary in summary.functions {
    let signature = link_signature_from_metadata(
      fn_summary.param_types,
      fn_summary.return_type,
      fn_summary.error_effects,
      fn_summary.param_labels,
      fn_summary.param_kinds,
    )
    signatures[summary.package_path + "::" + fn_summary.name] = signature
    match summary_function_method_key(summary.package_path, fn_summary.name) {
      Some(method_key) => signatures[method_key] = signature
      None => ()
    }
  }
  for impl_summary in summary.impls {
    let type_base = @sem.impl_receiver_base(impl_summary.for_type)
    if type_base.length() == 0 {
      continue
    }
    for method in impl_summary.methods {
      let impl_key = summary.package_path + "::#impl:" + type_base + "::" +
        method.name
      signatures[impl_key] = link_signature_from_metadata(
        method.param_types,
        method.return_type,
        method.error_effects,
        method.param_labels,
        method.param_kinds,
      )
    }
  }
  Ok(signatures)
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
      package_file: None,
      package_type: Some(@proj.PackageType::Library),
      imports,
    },
    external: true,
  }
}

///|
/// 解析并分析生态包源码，依赖通过接口摘要装载。
pub fn analyze_ecosystem_source(
  roots : @proj.PackageRoots,
  source : @ecoiface.EcosystemSourcePackage,
  compiled_bindings : Map[String, @iface.LoadedModuleBinding],
  cache : @cache.CacheContext?,
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
  let spec = ecosystem_package_spec(roots.project_root, source)
  let contents_all : Map[String, String] = Map([])
  analyze_project_package_cached(
    cache,
    roots,
    spec,
    compiled_bindings,
    contents_all,
    [],
  )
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
    // 导入类型的布局已按规范包路径命名，给源码包加前缀时保持共享名称，
    // 以免与提供该类型源码的包在合并时无法按名称去重。
    let name = if desc.name.contains("::") {
      desc.name
    } else {
      ecosystem_function_name(package_path, desc.name)
    }
    types.push({ ..desc, name })
  }
  let globals : Array[@ir.Global] = []
  for global in module.globals {
    // 降级已按包路径限定全局名（`包::名称`，与 `__外部取值:` 链接项一致）时保持原样，
    // 否则全局会被重复加前缀，跨包取值链接项永远找不到同名全局。
    if global.name.contains("::") {
      globals.push(global)
    } else {
      globals.push({
        ..global,
        name: ecosystem_function_name(package_path, global.name),
      })
    }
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
  module
    .with_types(types)
    .with_globals(globals)
    .with_externals(externals)
    .with_functions(functions)
    .with_exports(exports)
}

///|
/// 把类型表达式中的包别名替换为所属包的完整路径，供其他包解析时直接定位目标类型。
fn qualify_import_aliases_in_type(
  ty : @ast.TypeExpr,
  import_paths : Map[String, String],
) -> @ast.TypeExpr {
  let kind = match ty.kind {
    @ast.TypeKind::Named(name, alias, args) => {
      let resolved_alias = match alias {
        Some(value) => match import_paths.get(value) {
          Some(path) => Some(path)
          None => Some(value)
        }
        None => None
      }
      let converted_args : Array[@ast.TypeExpr] = []
      for arg in args {
        converted_args.push(qualify_import_aliases_in_type(arg, import_paths))
      }
      @ast.TypeKind::Named(name, resolved_alias, converted_args)
    }
    @ast.TypeKind::Tuple(items) => {
      let converted : Array[@ast.TypeExpr] = []
      for item in items {
        converted.push(qualify_import_aliases_in_type(item, import_paths))
      }
      @ast.TypeKind::Tuple(converted)
    }
    @ast.TypeKind::Function(params, ret, effect) => {
      let converted : Array[@ast.TypeExpr] = []
      for param in params {
        converted.push(qualify_import_aliases_in_type(param, import_paths))
      }
      let converted_ret = match ret {
        Some(value) => Some(qualify_import_aliases_in_type(value, import_paths))
        None => None
      }
      @ast.TypeKind::Function(converted, converted_ret, effect)
    }
    @ast.TypeKind::Array(inner) => @ast.TypeKind::Array(
      qualify_import_aliases_in_type(inner, import_paths),
    )
    @ast.TypeKind::FixedArray(inner) => @ast.TypeKind::FixedArray(
      qualify_import_aliases_in_type(inner, import_paths),
    )
    @ast.TypeKind::Map(key, value) => @ast.TypeKind::Map(
      qualify_import_aliases_in_type(key, import_paths),
      qualify_import_aliases_in_type(value, import_paths),
    )
    @ast.TypeKind::Option(inner) => @ast.TypeKind::Option(
      qualify_import_aliases_in_type(inner, import_paths),
    )
    @ast.TypeKind::Result(ok, err) => @ast.TypeKind::Result(
      qualify_import_aliases_in_type(ok, import_paths),
      qualify_import_aliases_in_type(err, import_paths),
    )
    @ast.TypeKind::Ref(inner) => @ast.TypeKind::Ref(
      qualify_import_aliases_in_type(inner, import_paths),
    )
    other => other
  }
  { kind, meta: ty.meta }
}

///|
/// 限定导入类型声明中的字段与别名目标，避免消费包缺少传递依赖导入别名时误解析同名本地类型。
fn qualify_imported_top_item_aliases(
  item : @ast.TopItem,
  import_paths : Map[String, String],
) -> @ast.TopItem {
  match item.kind {
    @ast.TopItemKind::Struct(decl) => {
      let fields : Array[@ast.FieldDecl] = []
      for field in decl.fields {
        fields.push({
          ..field,
          type_expr: qualify_import_aliases_in_type(
            field.type_expr, import_paths,
          ),
        })
      }
      { ..item, kind: @ast.TopItemKind::Struct({ ..decl, fields }) }
    }
    @ast.TopItemKind::Enum(decl) => {
      let variants : Array[@ast.EnumVariantDecl] = []
      for variant in decl.variants {
        let payload = match variant.payload {
          @ast.EnumPayload::Unit => @ast.EnumPayload::Unit
          @ast.EnumPayload::Tuple(types) => {
            let converted : Array[@ast.TypeExpr] = []
            for ty in types {
              converted.push(qualify_import_aliases_in_type(ty, import_paths))
            }
            @ast.EnumPayload::Tuple(converted)
          }
          @ast.EnumPayload::Record(fields) => {
            let converted : Array[@ast.FieldDecl] = []
            for field in fields {
              converted.push({
                ..field,
                type_expr: qualify_import_aliases_in_type(
                  field.type_expr, import_paths,
                ),
              })
            }
            @ast.EnumPayload::Record(converted)
          }
        }
        variants.push({ ..variant, payload })
      }
      { ..item, kind: @ast.TopItemKind::Enum({ ..decl, variants }) }
    }
    @ast.TopItemKind::TypeAlias(decl) => {
      { ..item, kind: @ast.TopItemKind::TypeAlias({
        ..decl,
        target: qualify_import_aliases_in_type(decl.target, import_paths),
      }) }
    }
    @ast.TopItemKind::RefinedType(decl) => {
      { ..item, kind: @ast.TopItemKind::RefinedType({
        ..decl,
        base_type: qualify_import_aliases_in_type(
          decl.base_type, import_paths,
        ),
      }) }
    }
    @ast.TopItemKind::Trait(decl) => {
      let super_traits : Array[@ast.TypeExpr] = []
      for super_trait in decl.super_traits {
        super_traits.push(qualify_import_aliases_in_type(
          super_trait, import_paths,
        ))
      }
      let methods : Array[@ast.MethodSig] = []
      for method in decl.methods {
        let params : Array[@ast.Param] = []
        for param in method.params {
          let type_expr = match param.type_expr {
            Some(type_expr) => Some(qualify_import_aliases_in_type(
              type_expr, import_paths,
            ))
            None => None
          }
          params.push({ ..param, type_expr })
        }
        let return_type = match method.return_type {
          Some(type_expr) => Some(qualify_import_aliases_in_type(
            type_expr, import_paths,
          ))
          None => None
        }
        methods.push({ ..method, params, return_type })
      }
      { ..item, kind: @ast.TopItemKind::Trait({
        ..decl,
        super_traits,
        methods,
      }) }
    }
    _ => item
  }
}

pub fn collect_imported_types(
  package_path : String,
  items : Array[@ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
) -> Unit {
  let import_paths : Map[String, String] = Map([])
  for item in items {
    match item.kind {
      @ast.TopItemKind::Import(decl) => {
        let alias = match decl.package_alias {
          Some(found) => found
          None => @pub.path_last_segment(decl.path)
        }
        import_paths[alias] = decl.path
      }
      _ => ()
    }
  }
  for item in items {
    match item.kind {
      @ast.TopItemKind::Struct(_) | @ast.TopItemKind::Enum(_) |
      @ast.TopItemKind::ErrorType(_) | @ast.TopItemKind::RefinedType(_) |
      @ast.TopItemKind::TypeAlias(_) | @ast.TopItemKind::Trait(_) =>
        match item.kind {
          @ast.TopItemKind::Struct(decl) =>
            imported_types[package_path + "::" + decl.name] =
              qualify_imported_top_item_aliases(item, import_paths)
          @ast.TopItemKind::Enum(decl) =>
            imported_types[package_path + "::" + decl.name] =
              qualify_imported_top_item_aliases(item, import_paths)
          @ast.TopItemKind::ErrorType(decl) =>
            imported_types[package_path + "::" + decl.name] =
              qualify_imported_top_item_aliases(item, import_paths)
          @ast.TopItemKind::RefinedType(decl) =>
            imported_types[package_path + "::" + decl.name] =
              qualify_imported_top_item_aliases(item, import_paths)
          @ast.TopItemKind::TypeAlias(decl) =>
            imported_types[package_path + "::" + decl.name] =
              qualify_imported_top_item_aliases(item, import_paths)
          @ast.TopItemKind::Trait(decl) =>
            imported_types[package_path + "::" + decl.name] =
              qualify_imported_top_item_aliases(item, import_paths)
          _ => ()
        }
      @ast.TopItemKind::Using(decl) => {
        let alias = match decl.package_alias {
          Some(found) => found
          None => decl.path
        }
        let target_path = match import_paths.get(alias) {
          Some(found) => found
          None => alias
        }
        for type_name in decl.types {
          let target : @ast.TypeExpr = {
            kind: @ast.TypeKind::Named(type_name, Some(target_path), []),
            meta: decl.meta,
          }
          let alias_decl : @ast.TypeAliasDecl = {
            name: type_name,
            type_params: [],
            target: target,
            visibility: decl.visibility,
            meta: decl.meta,
          }
          imported_types[package_path + "::" + type_name] = {
            kind: @ast.TopItemKind::TypeAlias(alias_decl),
            meta: decl.meta,
          }
        }
      }
      _ => ()
    }
  }
}

fn impl_summary_matches_base(
  summary : @sem.InterfaceImplSummary,
  base : String,
) -> Bool {
  @sem.impl_receiver_base(summary.for_type) == base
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
        let base = impl_type_base_name(impl_decl.for_type)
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
  lower_options : @lower.LowerOptions,
  runtime_function_names : Array[String],
  linked_signatures : Map[String, @sem.LinkedFunctionSignature],
  linked_values : Map[String, @sem.LinkedValueSignature],
  generic_sources : Map[String, @ast.TopItem],
  imported_types : Map[String, @ast.TopItem],
  required_link_symbols : Map[String, Bool],
  shared_checked_declarations : Array[@sem.CheckedDeclarations],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  let lowered = match lower_semantic_with_required_links(
    item.semantic,
    runtime_declarations,
    target_params,
    linked_signatures,
    linked_values,
    generic_sources,
    imported_types,
    required_link_symbols,
    lower_options,
    shared_checked_declarations,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let entry_name = "__生态包入口_" + @driver.safe_file_stem(item.spec.package_name)
  let detached = detach_module_entry(lowered, entry_name)
  Ok(prefix_ecosystem_module(detached, item.spec.package_name, runtime_function_names))
}

///|
/// 降级语义输出，并按包路径传入导入别名表。
/// 单态化切到声明包后，包引用要按声明包的别名表解析。
pub fn lower_semantic_with_generic_and_aliases(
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
  all_package_aliases : Map[String, Map[String, String]],
) -> Result[@ir.Module, Array[@pub.Diagnostic]] {
  @lower.降级(
    @sem.lowering_input(semantic_output)
      .with_runtime_declarations(runtime_declarations)
      .with_linked_signatures(linked_signatures)
      .with_linked_values(linked_values)
      .with_generic_sources(generic_sources)
      .with_imported_types(imported_types)
      .with_required_link_symbols(required_link_symbols)
      .with_shared_checked_declarations(shared_checked_declarations)
      .with_all_package_aliases(all_package_aliases),
    target_params,
    lower_options,
  )
}

///|
/// 把可静态求值的默认表达式转换为链接默认常量。
fn link_default_value(
  expr : @ast.Expr,
  constants : Map[String, @sem.LinkedDefaultValue],
  depth : Int,
) -> @sem.LinkedDefaultValue? {
  if depth > 32 {
    return None
  }
  match expr.kind {
    @ast.ExprKind::Literal(@ast.Literal::Unit) => Some(@sem.LinkedDefaultValue::Unit)
    @ast.ExprKind::Literal(@ast.Literal::Bool(value)) =>
      Some(@sem.LinkedDefaultValue::Bool(value))
    @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
      Some(@sem.LinkedDefaultValue::Int(value.to_int64()))
    @ast.ExprKind::Literal(@ast.Literal::Byte(value)) =>
      Some(@sem.LinkedDefaultValue::Int(value.to_int64()))
    @ast.ExprKind::Literal(@ast.Literal::UInt(value)) =>
      if value >= 0 {
        Some(@sem.LinkedDefaultValue::Int(value.to_int64()))
      } else {
        None
      }
    @ast.ExprKind::Literal(@ast.Literal::Int64(value)) =>
      Some(@sem.LinkedDefaultValue::Int(value))
    @ast.ExprKind::Literal(@ast.Literal::Float(value)) =>
      Some(@sem.LinkedDefaultValue::Float(value))
    @ast.ExprKind::Literal(@ast.Literal::String(value)) =>
      Some(@sem.LinkedDefaultValue::Text(value))
    @ast.ExprKind::Var(name) => match constants.get(name) {
      Some(value) => Some(value)
      None => None
    }
    @ast.ExprKind::Unary(unary) => {
      let operand = link_default_value(unary.operand, constants, depth + 1)
      match (unary.op, operand) {
        (@ast.UnaryOp::Neg, Some(@sem.LinkedDefaultValue::Int(value))) =>
          Some(@sem.LinkedDefaultValue::Int(-value))
        (@ast.UnaryOp::Neg, Some(@sem.LinkedDefaultValue::Float(value))) =>
          Some(@sem.LinkedDefaultValue::Float(-value))
        (@ast.UnaryOp::Pos, Some(value)) => Some(value)
        (@ast.UnaryOp::Not, Some(@sem.LinkedDefaultValue::Bool(value))) =>
          Some(@sem.LinkedDefaultValue::Bool(!value))
        _ => None
      }
    }
    @ast.ExprKind::Binary(binary) => {
      let left = link_default_value(binary.left, constants, depth + 1)
      let right = link_default_value(binary.right, constants, depth + 1)
      match (binary.op, left, right) {
        (@ast.BinaryOp::Add, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          Some(@sem.LinkedDefaultValue::Int(a + b))
        (@ast.BinaryOp::Sub, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          Some(@sem.LinkedDefaultValue::Int(a - b))
        (@ast.BinaryOp::Mul, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          Some(@sem.LinkedDefaultValue::Int(a * b))
        (@ast.BinaryOp::Div, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          if b == 0L { None } else { Some(@sem.LinkedDefaultValue::Int(a / b)) }
        (@ast.BinaryOp::Mod, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          if b == 0L { None } else { Some(@sem.LinkedDefaultValue::Int(a % b)) }
        (@ast.BinaryOp::Shl, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          if b < 0L || b > 62L { None } else {
            Some(@sem.LinkedDefaultValue::Int(a << b.to_int()))
          }
        (@ast.BinaryOp::Shr, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          if b < 0L || b > 62L { None } else {
            Some(@sem.LinkedDefaultValue::Int(a >> b.to_int()))
          }
        (@ast.BinaryOp::BitAnd, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          Some(@sem.LinkedDefaultValue::Int(a & b))
        (@ast.BinaryOp::BitOr, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          Some(@sem.LinkedDefaultValue::Int(a | b))
        (@ast.BinaryOp::BitXor, Some(@sem.LinkedDefaultValue::Int(a)),
         Some(@sem.LinkedDefaultValue::Int(b))) =>
          Some(@sem.LinkedDefaultValue::Int(a ^ b))
        (@ast.BinaryOp::Add, Some(@sem.LinkedDefaultValue::Text(a)),
         Some(@sem.LinkedDefaultValue::Text(b))) =>
          Some(@sem.LinkedDefaultValue::Text(a + b))
        (@ast.BinaryOp::Add, Some(@sem.LinkedDefaultValue::Float(a)),
         Some(@sem.LinkedDefaultValue::Float(b))) =>
          Some(@sem.LinkedDefaultValue::Float(a + b))
        (@ast.BinaryOp::Sub, Some(@sem.LinkedDefaultValue::Float(a)),
         Some(@sem.LinkedDefaultValue::Float(b))) =>
          Some(@sem.LinkedDefaultValue::Float(a - b))
        (@ast.BinaryOp::Mul, Some(@sem.LinkedDefaultValue::Float(a)),
         Some(@sem.LinkedDefaultValue::Float(b))) =>
          Some(@sem.LinkedDefaultValue::Float(a * b))
        (@ast.BinaryOp::Div, Some(@sem.LinkedDefaultValue::Float(a)),
         Some(@sem.LinkedDefaultValue::Float(b))) =>
          if b == 0.0 { None } else { Some(@sem.LinkedDefaultValue::Float(a / b)) }
        _ => None
      }
    }
    _ => None
  }
}

///|
/// 收集源码包内可静态求值的顶层常量与不可变初值。
fn collect_default_constants(
  items : Array[@ast.TopItem],
) -> Map[String, @sem.LinkedDefaultValue] {
  let constants : Map[String, @sem.LinkedDefaultValue] = Map([])
  for _ in 0..<2 {
    for item in items {
      match item.kind {
        @ast.TopItemKind::VarDecl(decl) =>
          if !decl.is_mut && decl.name.length() > 0 {
            match decl.value {
              Some(value) =>
                match link_default_value(value, constants, 0) {
                  Some(sorted) => constants[decl.name] = sorted
                  None => ()
                }
              None => ()
            }
          }
        @ast.TopItemKind::ConstDecl(decl) =>
          if decl.name.length() > 0 {
            match link_default_value(decl.value, constants, 0) {
              Some(sorted) => constants[decl.name] = sorted
              None => ()
            }
          }
        @ast.TopItemKind::Statement(stmt) => match stmt.kind {
          @ast.StmtKind::VarDecl(decl) =>
            if !decl.is_mut && decl.name.length() > 0 {
              match decl.value {
                Some(value) =>
                  match link_default_value(value, constants, 0) {
                    Some(sorted) => constants[decl.name] = sorted
                    None => ()
                  }
                None => ()
              }
            }
          @ast.StmtKind::ConstDecl(decl) =>
            if decl.name.length() > 0 {
              match link_default_value(decl.value, constants, 0) {
                Some(sorted) => constants[decl.name] = sorted
                None => ()
              }
            }
          _ => ()
        }
        _ => ()
      }
    }
  }
  constants
}

///|
/// 从源码声明提取参数标签、传入方式、默认常量与默认表达式。
fn source_param_metadata(
  decl : @ast.FunctionDecl,
  constants : Map[String, @sem.LinkedDefaultValue],
) -> (
  Array[String?],
  Array[String],
  Array[@sem.LinkedDefaultValue?],
  Array[@ast.Expr?],
) {
  let labels : Array[String?] = []
  let kinds : Array[String] = []
  let defaults : Array[@sem.LinkedDefaultValue?] = []
  let exprs : Array[@ast.Expr?] = []
  for param in decl.params {
    labels.push(@ast.param_label(param))
    let kind = match param.kind {
      @ast.ParamKind::Positional => "positional"
      @ast.ParamKind::Labelled => "labelled"
      @ast.ParamKind::Default => "default"
      @ast.ParamKind::Optional => "optional"
    }
    kinds.push(kind)
    if param.kind == @ast.ParamKind::Default {
      match param.default_value {
        Some(expr) => {
          exprs.push(Some(expr))
          defaults.push(link_default_value(expr, constants, 0))
        }
        None => {
          exprs.push(None)
          defaults.push(None)
        }
      }
    } else {
      exprs.push(None)
      defaults.push(None)
    }
  }
  (labels, kinds, defaults, exprs)
}

///|
/// 由源码检查结果构造链接签名，包含源码参数元数据与默认表达式。
fn checked_source_signature(
  semantic : @sem.SemanticOutput,
  decl : @ast.FunctionDecl,
  type_name : String?,
  constants : Map[String, @sem.LinkedDefaultValue],
) -> @sem.LinkedFunctionSignature? {
  let signature = match type_name {
    Some(base) => {
      let suffix = "::" + base + "::" + decl.name
      let impl_suffix = "::#impl:" + base + "::" + decl.name
      let plain_impl_suffix = "#impl:" + base + "::" + decl.name
      let plain_suffix = base + "::" + decl.name
      let mut found : @sem.FuncType? = None
      for body in semantic.checked_declarations.functions {
        let name = body.symbol_name
        if @pub.text_ends_with(name, suffix) ||
          @pub.text_ends_with(name, impl_suffix) ||
          name == plain_suffix || name == plain_impl_suffix {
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
        } else if decl.name.contains("::") &&
          (@pub.text_ends_with(body.symbol_name, decl.name) ||
            @pub.text_ends_with(body.symbol_name, "#impl:" + decl.name)) {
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
  let (labels, kinds, defaults, exprs) = source_param_metadata(decl, constants)
  if labels.length() != signature.params.length() {
    return None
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
    param_default_exprs: exprs,
  })
}

///|
/// 取实现声明目标类型在方法键中的基名。
fn impl_type_base_name(type_expr : @ast.TypeExpr) -> String {
  match type_expr.kind {
    @ast.TypeKind::Named(name, _, _) => impl_named_base_name(name)
    @ast.TypeKind::Array(_) => "Array"
    @ast.TypeKind::FixedArray(_) => "FixedArray"
    @ast.TypeKind::Map(_, _) => "Map"
    @ast.TypeKind::Option(_) => "Option"
    @ast.TypeKind::Result(_, _) => "Result"
    @ast.TypeKind::Tuple(items) => "Tuple" + items.length().to_string()
    @ast.TypeKind::Ref(_) => "Ref"
    @ast.TypeKind::Function(_, _, _) => "Function"
    @ast.TypeKind::Unit => "Unit"
    _ => ""
  }
}

///|
/// 用源码参数元数据覆盖链接签名；同名重载冲突时保留已有签名。
fn override_signature_from_source(
  existing : @sem.LinkedFunctionSignature,
  decl : @ast.FunctionDecl,
  constants : Map[String, @sem.LinkedDefaultValue],
) -> @sem.LinkedFunctionSignature? {
  let (labels, kinds, defaults, exprs) = source_param_metadata(decl, constants)
  if labels.length() != existing.params.length() {
    return None
  }
  Some({
    ..existing,
    param_labels: labels,
    param_kinds: kinds,
    param_defaults: defaults,
    param_default_exprs: exprs,
  })
}

pub fn link_signatures_from_analyzed(
  item : AnalyzedPackage,
) -> Result[Map[String, @sem.LinkedFunctionSignature], Array[@pub.Diagnostic]] {
  let signatures = match link_signatures_from_summary(
    item.semantic.interface_summary,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let constants = collect_default_constants(item.package_node.items)
  let package_path = item.spec.package_name
  for top_item in item.package_node.items {
    match top_item.kind {
      @ast.TopItemKind::Function(decl) => {
        let keys : Array[String] = [package_path + "::" + decl.name]
        match summary_function_method_key(package_path, decl.name) {
          Some(method_key) => if method_key != keys[0] {
            keys.push(method_key)
          }
          None => ()
        }
        let mut matched = false
        for key in keys {
          match signatures.get(key) {
            Some(existing) => match override_signature_from_source(
              existing, decl, constants,
            ) {
              Some(updated) => {
                signatures[key] = updated
                matched = true
              }
              None => ()
            }
            None => ()
          }
        }
        if !matched {
          match checked_source_signature(
            item.semantic, decl, None, constants,
          ) {
            Some(signature) => signatures[keys[0]] = signature
            None => ()
          }
        }
      }
      @ast.TopItemKind::Impl(impl_decl) => {
        let type_base = impl_type_base_name(impl_decl.for_type)
        if type_base.length() > 0 {
          for method in impl_decl.methods {
            let key = package_path + "::#impl:" + type_base + "::" + method.name
            match checked_source_signature(
              item.semantic, method, Some(type_base), constants,
            ) {
              Some(signature) => signatures[key] = signature
              None => match signatures.get(key) {
                Some(existing) => match override_signature_from_source(
                  existing, method, constants,
                ) {
                  Some(updated) => signatures[key] = updated
                  None => ()
                }
                None => ()
              }
            }
          }
        }
      }
      _ => ()
    }
  }
  Ok(signatures)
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
  module.rename_function(original_index, "__用户入口", "sunlot___用户入口")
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
  Ok(module.with_entry(wrapper_index))
}
