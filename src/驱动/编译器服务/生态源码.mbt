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
  Some(package_path + "::#impl:" + base + "::" + method)
}

///|
/// 把语义类型映射为链接方法键使用的接收者基名。
fn summary_receiver_base(ty : @sem.Type) -> String {
  match ty {
    @sem.Type::Struct(id) | @sem.Type::StructInst(id, _) |
    @sem.Type::Enum(id) | @sem.Type::EnumInst(id, _) |
    @sem.Type::NamedError(id) | @sem.Type::NamedErrorInst(id, _) |
    @sem.Type::TraitObject(id) | @sem.Type::TraitObjectInst(id, _) |
    @sem.Type::Refined(id, _) => id.display_name
    @sem.Type::Unit => "Unit"
    @sem.Type::Bool => "Bool"
    @sem.Type::Int(int_ty) =>
      match (int_ty.signedness, int_ty.width) {
        (@sem.IntSignedness::Signed, @sem.IntWidth::Bits8) => "Int8"
        (@sem.IntSignedness::Signed, @sem.IntWidth::Bits16) => "Int16"
        (@sem.IntSignedness::Signed, @sem.IntWidth::Bits32) => "Int"
        (@sem.IntSignedness::Signed, @sem.IntWidth::Bits64) => "Int64"
        (@sem.IntSignedness::Unsigned, @sem.IntWidth::Bits8) => "Byte"
        (@sem.IntSignedness::Unsigned, @sem.IntWidth::Bits16) => "UInt16"
        (@sem.IntSignedness::Unsigned, @sem.IntWidth::Bits32) => "UInt"
        (@sem.IntSignedness::Unsigned, @sem.IntWidth::Bits64) => "UInt64"
      }
    @sem.Type::Float(width) =>
      match width {
        @sem.FloatWidth::Single => "Float"
        @sem.FloatWidth::Double => "Double"
      }
    @sem.Type::Char => "Char"
    @sem.Type::Text => "String"
    @sem.Type::Byte => "Byte"
    @sem.Type::Bytes => "Bytes"
    @sem.Type::StringView => "StringView"
    @sem.Type::BytesView => "BytesView"
    @sem.Type::Array(_) => "Array"
    @sem.Type::FixedArray(_) => "FixedArray"
    @sem.Type::ArrayView(_) => "ArrayView"
    @sem.Type::ArrayViewMut(_) => "ArrayViewMut"
    @sem.Type::Map(_, _) => "Map"
    @sem.Type::Option(_) => "Option"
    @sem.Type::Result(_, _) => "Result"
    @sem.Type::Ref(_) => "Ref"
    @sem.Type::V128 => "V128"
    @sem.Type::BigInt => "BigInt"
    @sem.Type::ErrorType => "Error"
    @sem.Type::Func(_) => "Function"
    @sem.Type::Tuple(_) => "Tuple"
    @sem.Type::Range(_) => "Range"
    @sem.Type::GenericParam(name) => name
    _ => ""
  }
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
    let type_base = summary_receiver_base(impl_summary.for_type)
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
) -> Result[AnalyzedPackage, Array[@pub.Diagnostic]] {
  let spec = ecosystem_package_spec(roots.project_root, source)
  let contents_all : Map[String, String] = Map([])
  analyze_project_package(roots, spec, compiled_bindings, contents_all)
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
  module
    .with_types(types)
    .with_globals(globals)
    .with_externals(externals)
    .with_functions(functions)
    .with_exports(exports)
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
      @ast.TopItemKind::ErrorType(_) | @ast.TopItemKind::RefinedType(_) =>
        match item.kind {
          @ast.TopItemKind::Struct(decl) =>
            imported_types[package_path + "::" + decl.name] = item
          @ast.TopItemKind::Enum(decl) =>
            imported_types[package_path + "::" + decl.name] = item
          @ast.TopItemKind::ErrorType(decl) =>
            imported_types[package_path + "::" + decl.name] = item
          @ast.TopItemKind::RefinedType(decl) =>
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
          @ast.TypeKind::Function(_, _, _) => "Function"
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
  lower_options : @lower.LowerOptions,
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
    lower_options,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let entry_name = "__生态包入口_" + @driver.safe_file_stem(item.spec.package_name)
  let detached = detach_module_entry(lowered, entry_name)
  Ok(prefix_ecosystem_module(detached, item.spec.package_name, runtime_function_names))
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
    @ast.TypeKind::Named(name, _, _) => name
    @ast.TypeKind::Array(_) => "Array"
    @ast.TypeKind::FixedArray(_) => "FixedArray"
    @ast.TypeKind::Map(_, _) => "Map"
    @ast.TypeKind::Option(_) => "Option"
    @ast.TypeKind::Result(_, _) => "Result"
    @ast.TypeKind::Tuple(items) => "Tuple" + items.length().to_string()
    @ast.TypeKind::Ref(_) => "Ref"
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
