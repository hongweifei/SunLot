// SunLot 语义层 · 职责：类型表、公开接口摘要、已检查声明集合与语义输出组装。

///|
/// 构建当前包类型表。
fn api_build_type_table(
  checker : Checker,
  full_pkg : String,
) -> Map[String, Type] {
  let type_table : Map[String, Type] = Map([])
  type_table["空"] = Unit
  type_table["真伪"] = Bool
  type_table["整数"] = signed_int(Bits32)
  type_table["长整数"] = signed_int(Bits64)
  type_table["八位有符号整数"] = signed_int(Bits8)
  type_table["十六位有符号整数"] = signed_int(Bits16)
  type_table["八位无符号整数"] = unsigned_int(Bits8)
  type_table["十六位无符号整数"] = unsigned_int(Bits16)
  type_table["三十二位无符号整数"] = unsigned_int(Bits32)
  type_table["六十四位无符号整数"] = unsigned_int(Bits64)
  type_table["单精度数值"] = Float(Single)
  type_table["数值"] = Float(Double)
  type_table["字符"] = Char
  type_table["文本"] = Text
  type_table["字节"] = Byte
  type_table["字节串"] = Bytes
  type_table["错误"] = ErrorType
  type_table["128 位向量"] = V128
  type_table["V128"] = V128
  type_table["表"] = Array(GenericParam("T"))
  type_table["定长表"] = FixedArray(GenericParam("T"))
  type_table["表视图"] = ArrayView(GenericParam("T"))
  type_table["ArrayView"] = ArrayView(GenericParam("T"))
  type_table["可变表视图"] = ArrayViewMut(GenericParam("T"))
  type_table["ArrayViewMut"] = ArrayViewMut(GenericParam("T"))
  type_table["字节视图"] = BytesView
  type_table["BytesView"] = BytesView
  type_table["文本视图"] = StringView
  type_table["StringView"] = StringView
  let prefix = full_pkg + "::"
  for key in checker.structs.keys() {
    if key.starts_with(prefix) {
      match checker.structs.get(key) {
        Some(info) => type_table[info.id.key()] = Struct(info.id)
        None => ()
      }
    }
  }
  for key in checker.enums.keys() {
    if key.starts_with(prefix) {
      match checker.enums.get(key) {
        Some(info) => if info.is_error {
          type_table[info.id.key()] = NamedError(info.id)
        } else {
          type_table[info.id.key()] = Enum(info.id)
        }
        None => ()
      }
    }
  }
  for key in checker.traits.keys() {
    if key.starts_with(prefix) {
      match checker.traits.get(key) {
        Some(info) => type_table[info.id.key()] = TraitObject(info.id)
        None => ()
      }
    }
  }
  for key in checker.aliases.keys() {
    if key.starts_with(prefix) {
      match checker.aliases.get(key) {
        Some(target) => type_table[key] = target
        None => ()
      }
    }
  }
  for key in checker.refined_types.keys() {
    if key.starts_with(prefix) {
      match checker.refined_types.get(key) {
        Some(target) => type_table[key] = target
        None => ()
      }
    }
  }
  type_table
}

///|
/// 构建包公开接口摘要。
fn api_build_interface_summary(
  checker : Checker,
  table : SymbolTable,
  module_name : String,
  package_name : String,
  full_pkg : String,
  dependencies : Array[String],
) -> InterfaceSummary {
  let functions : Array[InterfaceFunctionSummary] = []
  let values : Array[InterfaceValueSummary] = []
  let types : Array[InterfaceTypeSummary] = []
  let error_types : Array[InterfaceTypeSummary] = []
  let traits : Array[InterfaceTraitSummary] = []
  let impls : Array[InterfaceImplSummary] = []
  let scope = match table.package_scope(full_pkg) {
    Some(found) => found
    None => abort("内部错误：当前包作用域缺失")
  }
  let names : Array[String] = []
  for name in scope.symbols.keys() {
    names.push(name)
  }
  api_sort_strings(names)
  for mapped_name in names {
    let symbol = match scope.symbols.get(mapped_name) {
      Some(found) => found
      None => abort("内部错误：符号缺失")
    }
    if api_is_public(symbol.visibility) {
      match symbol.kind {
        Function => {
          let info = match checker.functions.get(full_key(symbol.pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：函数信息缺失")
          }
          let error_effects = if info.raise_polymorphic {
            if info.inferred_errors.length() > 0 {
              info.inferred_errors
            } else {
              [@sem.Type::GenericParam("__raise_polymorphic__")]
            }
          } else {
            info.func_type.errors
          }
          functions.push({
            name: symbol.display_name,
            symbol_name: symbol.name,
            type_params: info.type_param_names,
            param_types: info.func_type.params,
            param_labels: api_param_labels(info.param_specs),
            param_kinds: api_param_kinds(info.param_specs),
            return_type: info.func_type.ret,
            error_effects: error_effects,
            signature: api_func_signature_text(
              symbol.display_name,
              info.type_param_names,
              info.func_type.params,
              info.func_type.ret,
              error_effects,
            ),
          })
        }
        Constant | GlobalVariable(_) => {
          let info = match checker.globals.get(full_key(full_pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：顶层名称信息缺失")
          }
          values.push({
            name: symbol.display_name,
            symbol_name: symbol.name,
            kind: if info.mutable { "可变名称" } else { "固定名称" },
            ty: info.ty,
            mutable: info.mutable,
            visibility: symbol.visibility,
            signature: symbol.display_name + " : " + type_text(info.ty),
          })
        }
        StructType => {
          let info = match checker.structs.get(full_key(full_pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：记录信息缺失")
          }
          let fields = api_public_fields(info.fields)
          let field_texts : Array[String] = []
          for field in fields {
            field_texts.push(field.name + ": " + field.type_text)
          }
          let param_text = if info.type_params.length() > 0 {
            "<" + join_text(info.type_params, ", ") + ">"
          } else {
            ""
          }
          types.push({
            name: symbol.display_name,
            symbol_name: symbol.name,
            kind: "记录",
            type_params: info.type_params,
            derives: info.derives,
            visibility: symbol.visibility,
            fields: fields,
            variants: [],
            base_type: None,
            alias_target: None,
            signature: "记录 " + symbol.display_name + param_text + " { " +
              join_text(field_texts, ", ") + " }",
          })
        }
        EnumType | ErrorType => {
          let info = match checker.enums.get(full_key(full_pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：枚举信息缺失")
          }
          let variants : Array[InterfaceVariantSummary] = []
          for variant in info.variants {
            variants.push(api_variant_summary(variant))
          }
          let variant_texts : Array[String] = []
          for variant in variants {
            variant_texts.push(variant.signature)
          }
          let param_text = if info.type_params.length() > 0 {
            "<" + join_text(info.type_params, ", ") + ">"
          } else {
            ""
          }
          let kind = if info.is_error { "错误类型" } else { "枚举" }
          let summary : InterfaceTypeSummary = {
            name: symbol.display_name,
            symbol_name: symbol.name,
            kind: kind,
            type_params: info.type_params,
            derives: info.derives,
            visibility: symbol.visibility,
            fields: [],
            variants: variants,
            base_type: None,
            alias_target: None,
            signature: kind + " " + symbol.display_name + param_text + " { " +
              join_text(variant_texts, ", ") + " }",
          }
          types.push(summary)
          if info.is_error {
            error_types.push(summary)
          }
        }
        TraitType => {
          let info = match checker.traits.get(full_key(full_pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：特质信息缺失（" + full_pkg + "::" + mapped_name + "）")
          }
          let methods : Array[InterfaceMethodSummary] = []
          for method in info.methods {
            methods.push(api_method_summary(
              method.name, method.type_params, method.func_type,
              api_param_labels(method.param_specs),
              api_param_kinds(method.param_specs),
            ))
          }
          let method_texts : Array[String] = []
          for method in methods {
            method_texts.push(method.signature)
          }
          let param_text = if info.type_params.length() > 0 {
            "<" + join_text(info.type_params, ", ") + ">"
          } else {
            ""
          }
          traits.push({
            name: symbol.display_name,
            symbol_name: symbol.name,
            type_params: info.type_params,
            methods: methods,
            visibility: symbol.visibility,
            signature: "特质 " + symbol.display_name + param_text + " { " +
              join_text(method_texts, "; ") + " }",
          })
        }
        TypeAlias => {
          let target = checker.aliases.get(full_key(full_pkg, mapped_name))
          types.push({
            name: symbol.display_name,
            symbol_name: symbol.name,
            kind: "类型别名",
            type_params: [],
            derives: [],
            visibility: symbol.visibility,
            fields: [],
            variants: [],
            base_type: None,
            alias_target: target,
            signature: match target {
              Some(ty) => "类型别名 " + symbol.display_name + " = " + type_text(ty)
              None => "类型别名 " + symbol.display_name
            },
          })
        }
        RefinedType => {
          let refined = checker.refined_types.get(full_key(full_pkg, mapped_name))
          let base_type = match refined {
            Some(Refined(_, base)) => Some(base)
            _ => None
          }
          types.push({
            name: symbol.display_name,
            symbol_name: symbol.name,
            kind: "细化类型",
            type_params: [],
            derives: [],
            visibility: symbol.visibility,
            fields: [],
            variants: [],
            base_type: base_type,
            alias_target: None,
            signature: match base_type {
              Some(base) => "细化类型 " + symbol.display_name + " 基于 " +
                type_text(base)
              None => "细化类型 " + symbol.display_name
            },
          })
        }
        _ => ()
      }
    }
  }
  for impl_info in checker.checked_impls {
    if impl_info.pkg == full_pkg {
      let trait_public = match impl_info.trait_id {
        Some(trait_id) => {
          match table.package_scope(trait_id.pkg) {
            Some(scope) => match scope.symbols.get(trait_id.name) {
              Some(symbol) => api_is_public(symbol.visibility)
              None => false
            }
            None => false
          }
        }
        None => true
      }
      let visiting : Map[String, Bool] = Map([])
      let for_public = api_type_is_public(
        table, full_pkg, impl_info.for_type, visiting,
      )
      if trait_public && for_public {
        let methods : Array[InterfaceMethodSummary] = []
        let method_texts : Array[String] = []
        for method in impl_info.methods {
          let summary = api_method_summary(
            method.name, method.type_params, method.func_type,
            api_param_labels(method.param_specs),
            api_param_kinds(method.param_specs),
          )
          method_texts.push(summary.signature)
          methods.push(summary)
        }
        let trait_text = match impl_info.trait_id {
          Some(trait_id) => trait_id.display_name
          None => "固有机制"
        }
        let trait_args_text = if impl_info.trait_args.length() > 0 {
          let args : Array[String] = []
          for ty in impl_info.trait_args {
            args.push(type_text(ty))
          }
          "[" + join_text(args, ", ") + "]"
        } else {
          ""
        }
        impls.push({
          trait_name: match impl_info.trait_id {
            Some(trait_id) => Some(trait_id.display_name)
            None => None
          },
          trait_package: match impl_info.trait_id {
            Some(trait_id) => if trait_id.pkg != full_pkg {
              Some(trait_id.pkg)
            } else {
              None
            }
            None => None
          },
          type_params: impl_info.type_params,
          trait_arguments: impl_info.trait_args,
          for_type: impl_info.for_type,
          methods: methods,
          signature: "实现 " + trait_text + trait_args_text + " for " +
            type_text(impl_info.for_type) + " { " +
            join_text(method_texts, "; ") + " }",
        })
      }
    }
  }
  let interface_version = "2"
  let digest = api_stable_digest(api_summary_canonical(
    module_name,
    package_name,
    full_pkg,
    interface_version,
    dependencies,
    functions,
    values,
    types,
    error_types,
    traits,
    impls,
  ))
  {
    module_name: module_name,
    package_name: package_name,
    package_path: full_pkg,
    interface_version: interface_version,
    dependencies: dependencies,
    functions: functions,
    values: values,
    types: types,
    error_types: error_types,
    traits: traits,
    impls: impls,
    digest: digest,
  }
}

///|
/// 构建当前包完整已检查声明体集合。
fn api_build_checked_declarations(
  checker : Checker,
  full_pkg : String,
  tests : Array[TestDeclarationSummary],
) -> CheckedDeclarations {
  let functions : Array[CheckedFunctionBody] = []
  let finalized = checker.finalized_functions()
  for body in checker.checked_functions {
    if body.pkg == full_pkg {
      let signature = match finalized.get(full_key(body.pkg, body.symbol_name)) {
        Some(found) => found
        None => body.signature
      }
      functions.push({
        pkg: body.pkg,
        name: body.name,
        symbol_name: body.symbol_name,
        signature: signature,
        root_node_id: body.root_node_id,
        node_ids: body.node_ids,
        meta: body.meta,
      })
    }
  }
  let top_level : Array[CheckedTopLevelResult] = []
  for item in checker.checked_top_levels {
    if item.pkg == full_pkg {
      top_level.push(item)
    }
  }
  let module_inits : Array[CheckedModuleInit] = []
  for item in checker.checked_module_inits {
    if item.pkg == full_pkg {
      module_inits.push(item)
    }
  }
  let wanted : Map[Int, Bool] = Map([])
  for body in functions {
    for id in body.node_ids {
      wanted[id] = true
    }
  }
  for item in top_level {
    for id in item.node_ids {
      wanted[id] = true
    }
  }
  for item in module_inits {
    for id in item.node_ids {
      wanted[id] = true
    }
  }
  for item in tests {
    for id in item.node_ids {
      wanted[id] = true
    }
  }
  for id in checker.refined_node_ids {
    wanted[id] = true
  }
  let nodes : Array[CheckedTypedNode] = []
  for node in checker.typed_nodes {
    if wanted.get(node.node_id) is Some(_) {
      nodes.push(node)
    }
  }
  for i in 1..<nodes.length() {
    let current = nodes[i]
    let mut j = i
    while j > 0 && nodes[j - 1].node_id > current.node_id {
      nodes[j] = nodes[j - 1]
      j = j - 1
    }
    nodes[j] = current
  }
  let refinements : Map[String, RefinementMetadata] = Map([])
  let prefix = full_pkg + "::"
  for key, metadata in checker.refinements {
    if key.starts_with(prefix) {
      refinements[key] = metadata
    }
  }
  {
    nodes: nodes,
    functions: functions,
    top_level: top_level,
    module_inits: module_inits,
    refinements: refinements,
  }
}

///|
/// 构建语义输出。
fn api_build_output(
  checker : Checker,
  input : PackageAnalysisInput,
  package_node : @ast.PackageNode,
  module_name : String,
  short_name : String,
  full_pkg : String,
  tests : Array[TestDeclarationSummary],
) -> SemanticOutput {
  let dependencies = api_package_dependencies(checker.table, full_pkg)
  let initialization_order = checker.table.topological_order()
  let typed_tree = api_build_typed_tree(
    checker, checker.table, package_node, full_pkg,
  )
  let checked_declarations = api_build_checked_declarations(
    checker, full_pkg, tests,
  )
  let type_table = api_build_type_table(checker, full_pkg)
  let interface_summary = api_build_interface_summary(
    checker,
    checker.table,
    module_name,
    short_name,
    full_pkg,
    dependencies,
  )
  {
    success: true,
    typed_syntax_tree: typed_tree,
    checked_declarations: checked_declarations,
    test_declarations: tests,
    symbol_table: checker.table,
    type_table: type_table,
    builtin_rules: input.builtin_rules,
    interface_summary: interface_summary,
    dependencies: dependencies,
    initialization_order: initialization_order,
    diagnostics: [],
  }
}

///|
/// 提取参数标签列表。
fn api_param_labels(specs : Array[ParamSpec]) -> Array[String?] {
  let result : Array[String?] = []
  for spec in specs {
    result.push(spec.label)
  }
  result
}

///|
/// 提取参数传入方式文本列表。
fn api_param_kinds(specs : Array[ParamSpec]) -> Array[String] {
  let result : Array[String] = []
  for spec in specs {
    result.push(api_param_kind_text(spec.kind))
  }
  result
}
