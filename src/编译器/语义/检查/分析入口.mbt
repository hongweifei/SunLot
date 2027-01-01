// SunLot 语义层 · 职责：类型化语法树构建、模块准备、包分析与公开入口。

///|
/// 构建类型化语法树摘要。
fn api_build_typed_tree(
  checker : Checker,
  table : SymbolTable,
  package_node : @ast.PackageNode,
  full_pkg : String,
) -> TypedSyntaxTree {
  let declarations : Array[TypedDeclarationSummary] = []
  let finalized = checker.finalized_functions()
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => {
        // 与类型同名的关联函数等可能未登记签名，跳过以免整包摘要构建中止。
        if checker.functions.get(full_key(full_pkg, decl.name)) is None {
          continue
        }
        let info = match checker.functions.get(full_key(full_pkg, decl.name)) {
          Some(found) => found
          None => abort("内部错误：函数签名缺失「" + decl.name + "」")
        }
        let visibility = api_symbol_visibility(
          table, full_pkg, decl.name,
        )
        let func_type = match finalized.get(full_key(full_pkg, decl.name)) {
          Some(found) => found
          None => info.func_type
        }
        declarations.push({
          node_id: full_key(full_pkg, decl.name),
          name: decl.name,
          symbol_name: decl.name,
          kind: "函数",
          type_text: api_func_signature_text(
            decl.name,
            info.type_param_names,
            func_type.params,
            func_type.ret,
            func_type.errors,
          ),
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: info.type_param_names,
          error_effects: func_type.errors,
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::Struct(decl) => {
        let id = NamedTypeId::{
          pkg: full_pkg,
          name: map_type_name(decl.name),
          display_name: decl.name,
        }
        let visibility = api_symbol_visibility(
          table, full_pkg, id.name,
        )
        declarations.push({
          node_id: id.key(),
          name: decl.name,
          symbol_name: id.name,
          kind: "记录",
          type_text: "记录 " + decl.name,
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: match checker.structs.get(id.key()) {
            Some(info) => info.type_params
            None => []
          },
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::Enum(decl) | @ast.TopItemKind::ErrorType(decl) => {
        let id = NamedTypeId::{
          pkg: full_pkg,
          name: map_type_name(decl.name),
          display_name: decl.name,
        }
        let visibility = api_symbol_visibility(
          table, full_pkg, id.name,
        )
        let kind = if decl.is_error { "错误类型" } else { "枚举" }
        declarations.push({
          node_id: id.key(),
          name: decl.name,
          symbol_name: id.name,
          kind: kind,
          type_text: kind + " " + decl.name,
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: match checker.enums.get(id.key()) {
            Some(info) => info.type_params
            None => []
          },
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::Trait(decl) => {
        let id = NamedTypeId::{
          pkg: full_pkg,
          name: map_type_name(decl.name),
          display_name: decl.name,
        }
        let visibility = api_symbol_visibility(
          table, full_pkg, id.name,
        )
        declarations.push({
          node_id: id.key(),
          name: decl.name,
          symbol_name: id.name,
          kind: "特质",
          type_text: "特质 " + decl.name,
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: match checker.traits.get(id.key()) {
            Some(info) => info.type_params
            None => []
          },
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::Impl(decl) => {
        declarations.push({
          node_id: full_pkg + "::impl:" + decl.meta.span.start.line.to_string() +
            ":" + decl.meta.span.start.column.to_string(),
          name: "实现",
          symbol_name: "impl",
          kind: "实现",
          type_text: "实现子句",
          visibility: @ast.Visibility::Public,
          public: true,
          type_params: [],
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::TypeAlias(decl) => {
        let mapped = map_type_name(decl.name);
        let visibility = api_symbol_visibility(
          table, full_pkg, mapped,
        )
        let target = checker.aliases.get(full_key(full_pkg, mapped))
        declarations.push({
          node_id: full_key(full_pkg, mapped),
          name: decl.name,
          symbol_name: mapped,
          kind: "类型别名",
          type_text: match target {
            Some(ty) => "类型别名 " + decl.name + " = " + type_text(ty)
            None => "类型别名 " + decl.name
          },
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: [],
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::RefinedType(decl) => {
        let mapped = map_type_name(decl.name);
        let visibility = api_symbol_visibility(
          table, full_pkg, mapped,
        )
        let refined = checker.refined_types.get(full_key(full_pkg, mapped))
        let refined_text = match refined {
          Some(ty) => {
            let base_text = match ty {
              Refined(_, base) => type_text(base)
              other => type_text(other)
            }
            "细化类型 " + decl.name + " 基于 " + base_text
          }
          None => "细化类型 " + decl.name
        }
        declarations.push({
          node_id: full_key(full_pkg, mapped),
          name: decl.name,
          symbol_name: mapped,
          kind: "细化类型",
          type_text: refined_text,
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: [],
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::Test(decl) => {
        let marker_text = if decl.filter.ignored {
          "忽略"
        } else if decl.filter.expects_failure {
          "期望失败"
        } else {
          "普通"
        }
        declarations.push({
          node_id: full_pkg + "::test:" + decl.name,
          name: decl.name,
          symbol_name: "",
          kind: "测试",
          type_text: "测试“" + decl.name + "” " + marker_text,
          visibility: @ast.Visibility::Private,
          public: false,
          type_params: [],
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::VarDecl(decl) => {
        let mapped = if decl.is_mut {
          decl.name
        } else {
          map_constant_name(decl.name)
        }
        let visibility = api_symbol_visibility(
          table, full_pkg, mapped,
        )
        let ty = match checker.globals.get(full_key(full_pkg, mapped)) {
          Some(info) => info.ty
          None => continue
        }
        declarations.push({
          node_id: full_key(full_pkg, mapped),
          name: decl.name,
          symbol_name: mapped,
          kind: if decl.is_mut { "可变名称" } else { "固定名称" },
          type_text: decl.name + " : " + type_text(ty),
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: [],
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::ConstDecl(decl) => {
        let mapped = map_constant_name(decl.name)
        let visibility = api_symbol_visibility(
          table, full_pkg, mapped,
        )
        let ty = match checker.globals.get(full_key(full_pkg, mapped)) {
          Some(info) => info.ty
          None => continue
        }
        declarations.push({
          node_id: full_key(full_pkg, mapped),
          name: decl.name,
          symbol_name: mapped,
          kind: "固定名称",
          type_text: "固定名称 " + decl.name + " : " + type_text(ty),
          visibility: visibility,
          public: api_is_public(visibility),
          type_params: [],
          error_effects: [],
          meta: decl.meta,
        })
      }
      @ast.TopItemKind::Statement(stmt) => match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => {
          let mapped = if decl.is_mut {
            decl.name
          } else {
            map_constant_name(decl.name)
          }
          let visibility = api_symbol_visibility(
            table, full_pkg, mapped,
          )
          let ty = match checker.globals.get(full_key(full_pkg, mapped)) {
            Some(info) => info.ty
            None => continue
          }
          declarations.push({
            node_id: full_key(full_pkg, mapped),
            name: decl.name,
            symbol_name: mapped,
            kind: if decl.is_mut { "可变名称" } else { "固定名称" },
            type_text: decl.name + " : " + type_text(ty),
            visibility: visibility,
            public: api_is_public(visibility),
            type_params: [],
            error_effects: [],
            meta: decl.meta,
          })
        }
        @ast.StmtKind::ConstDecl(decl) => {
          let mapped = map_constant_name(decl.name)
          let visibility = api_symbol_visibility(
            table, full_pkg, mapped,
          )
          let ty = match checker.globals.get(full_key(full_pkg, mapped)) {
            Some(info) => info.ty
            None => continue
          }
          declarations.push({
            node_id: full_key(full_pkg, mapped),
            name: decl.name,
            symbol_name: mapped,
            kind: "固定名称",
            type_text: "固定名称 " + decl.name + " : " + type_text(ty),
            visibility: visibility,
            public: api_is_public(visibility),
            type_params: [],
            error_effects: [],
            meta: decl.meta,
          })
        }
        _ => ()
      }
      _ => ()
    }
  }
  let functions : Map[String, FuncType] = Map([])
  let prefix = full_pkg + "::"
  for key in checker.functions.keys() {
    if key.starts_with(prefix) {
      match checker.functions.get(key) {
        Some(info) => functions[key] = match finalized.get(key) {
          Some(final_type) => final_type
          None => info.func_type
        }
        None => ()
      }
    }
  }
  let globals : Map[String, Type] = Map([])
  for key in checker.globals.keys() {
    if key.starts_with(prefix) {
      match checker.globals.get(key) {
        Some(info) => globals[key] = info.ty
        None => ()
      }
    }
  }
  let types : Map[String, NamedTypeId] = Map([])
  for key in checker.result_types.keys() {
    if key.starts_with(prefix) {
      match checker.result_types.get(key) {
        Some(id) => types[key] = id
        None => ()
      }
    }
  }
  let structs : Map[String, StructInfo] = Map([])
  for key in checker.structs.keys() {
    if key.starts_with(prefix) {
      match checker.structs.get(key) {
        Some(info) => structs[key] = info
        None => ()
      }
    }
  }
  let enums : Map[String, EnumInfo] = Map([])
  for key in checker.enums.keys() {
    if key.starts_with(prefix) {
      match checker.enums.get(key) {
        Some(info) => enums[key] = info
        None => ()
      }
    }
  }
  {
    package_name: full_pkg,
    package_node: package_node,
    declarations: declarations,
    functions: functions,
    globals: globals,
    types: types,
    structs: structs,
    enums: enums,
  }
}

///|
/// 取顶层类型声明的类型名；非类型声明时返回空串。
fn type_item_name(item : @ast.TopItem) -> String {
  match item.kind {
    @ast.TopItemKind::Struct(decl) => map_type_name(decl.name)
    @ast.TopItemKind::Enum(decl) | @ast.TopItemKind::ErrorType(decl) =>
      map_type_name(decl.name)
    @ast.TopItemKind::TypeAlias(decl) => map_type_name(decl.name)
    @ast.TopItemKind::RefinedType(decl) => map_type_name(decl.name)
    @ast.TopItemKind::Trait(decl) => map_type_name(decl.name)
    _ => ""
  }
}
///|
/// 判断类型名是否为核心抽象类型（`Iter`、`StringBuilder`、`Hasher` 等）。
/// 这类类型只有源码结构体提供字段布局，摘要需按布局携带字段。
fn is_abstract_core_type_name(name : String) -> Bool {
  match name {
    "Iter" | "Iterator" | "StringBuilder" | "Hasher" => true
    _ => false
  }
}

///|
/// 判断顶层项是否为内建映射类型的源码声明：
/// 这类声明只作字段布局来源，类型名仍由内建规则与摘要提供。
fn is_builtin_mapped_type_item(item : @ast.TopItem) -> Bool {
  // 声明的错误类型（如核心包的 `pub(all) suberror Failure`）是具体类型，
  // 即使名字与内建错误别名同名也按源码声明保留。
  let declared_error = is_declared_error_item(item)
  let name = type_item_name(item)
  !declared_error && name.length() > 0 && is_builtin_mapped_type_name(name)
}
///|
/// 判断类型声明是否为声明的错误类型（`suberror`）。
/// 这类声明不按内建错误别名处理，名字可以与之同名。
fn is_declared_error_item(item : @ast.TopItem) -> Bool {
  match item.kind {
    @ast.TopItemKind::ErrorType(decl) => decl.is_error
    _ => false
  }
}
///|
/// 取实现声明目标类型的基名；无法识别时返回空串。
fn impl_type_expr_base(ty : @ast.TypeExpr) -> String {
  match ty.kind {
    @ast.TypeKind::Named(name, _, _) => name
    _ => ""
  }
}
///|
/// 判断摘要类型声明是否由源码声明覆盖：
/// 内建映射类型保留摘要的抽象声明，其余类型以源码为准。
fn keeps_source_shadow(name : String, source_types : Map[String, Bool]) -> Bool {
  source_types.get(name) is Some(_) && !is_builtin_mapped_type_name(name)
}
///|
/// 合并同包的接口摘要声明与源码声明：源码优先，摘要补缺。
/// 摘要侧的接口标记不再保留，使源码函数体参与检查与返回类型推断。
fn merge_interface_and_source_items(
  interface_items : Array[@ast.TopItem],
  source_items : Array[@ast.TopItem],
) -> Array[@ast.TopItem] {
  let source_functions : Map[String, Bool] = Map([])
  let source_types : Map[String, Bool] = Map([])
  let source_values : Map[String, Bool] = Map([])
  let source_impls : Map[String, Bool] = Map([])
  let source_imports : Map[String, Bool] = Map([])
  for item in source_items {
    match item.kind {
      // 接口摘要把类型关联方法记作裸方法名，源码按 `类型::方法` 声明，
      // 两者视为同一函数，保留源码声明。
      @ast.TopItemKind::Function(decl) => {
        source_functions[decl.name] = true
        source_functions[@pub.path_last_segment(decl.name)] = true
      }
      @ast.TopItemKind::Struct(decl) => source_types[map_type_name(decl.name)] = true
      @ast.TopItemKind::Enum(decl) | @ast.TopItemKind::ErrorType(decl) =>
        source_types[map_type_name(decl.name)] = true
      @ast.TopItemKind::TypeAlias(decl) => source_types[map_type_name(decl.name)] = true
      @ast.TopItemKind::RefinedType(decl) => source_types[map_type_name(decl.name)] = true
      @ast.TopItemKind::Trait(decl) => source_types[map_type_name(decl.name)] = true
      @ast.TopItemKind::VarDecl(decl) => source_values[decl.name] = true
      @ast.TopItemKind::ConstDecl(decl) =>
        source_values[map_constant_name(decl.name)] = true
      @ast.TopItemKind::Impl(decl) =>
        source_impls[impl_type_expr_base(decl.for_type)] = true
      @ast.TopItemKind::Import(decl) => {
        let surface_alias = match decl.package_alias {
          Some(name) => name
          None => default_package_alias(decl.path)
        }
        source_imports[surface_alias] = true
      }
      _ => ()
    }
  }
  let result : Array[@ast.TopItem] = []
  for item in interface_items {
    match item.kind {
      @ast.TopItemKind::Statement(stmt) => match stmt.kind {
        @ast.StmtKind::Comment(text) => if text != SUNI_INTERFACE_PACKAGE_MARKER {
          result.push(item)
        }
        _ => result.push(item)
      }
      @ast.TopItemKind::Import(decl) => {
        let surface_alias = match decl.package_alias {
          Some(name) => name
          None => default_package_alias(decl.path)
        }
        if source_imports.get(surface_alias) is None {
          result.push(item)
        }
      }
      @ast.TopItemKind::Function(decl) =>
        if source_functions.get(decl.name) is None {
          result.push(item)
        }
      @ast.TopItemKind::Struct(decl) =>
        if !keeps_source_shadow(map_type_name(decl.name), source_types) {
          result.push(item)
        }
      @ast.TopItemKind::Enum(decl) | @ast.TopItemKind::ErrorType(decl) =>
        if !keeps_source_shadow(map_type_name(decl.name), source_types) {
          result.push(item)
        }
      @ast.TopItemKind::TypeAlias(decl) =>
        if !keeps_source_shadow(map_type_name(decl.name), source_types) {
          result.push(item)
        }
      @ast.TopItemKind::RefinedType(decl) =>
        if !keeps_source_shadow(map_type_name(decl.name), source_types) {
          result.push(item)
        }
      @ast.TopItemKind::Trait(decl) =>
        if !keeps_source_shadow(map_type_name(decl.name), source_types) {
          result.push(item)
        }
      @ast.TopItemKind::VarDecl(decl) =>
        if source_values.get(decl.name) is None {
          result.push(item)
        }
      @ast.TopItemKind::Impl(decl) =>
        if source_impls.get(impl_type_expr_base(decl.for_type)) is None {
          result.push(item)
        }
      _ => result.push(item)
    }
  }
  for item in source_items {
    // 内建映射类型（`Array`、`ArrayView`、`Iter` 等）的源码声明只作字段布局来源，
    // 类型名仍由内建规则与摘要的抽象声明提供。
    if !is_builtin_mapped_type_item(item) {
      result.push(item)
    }
  }
  result
}

///|
/// 组装模块表，并使当前包存在且名称正确。
fn api_prepare_modules(
  input : PackageAnalysisInput,
  module_name : String,
  short_name : String,
  package_node : @ast.PackageNode,
) -> Array[@ast.ModuleNode] {
  let mut found_package = false
  let mut found_module = false
  for module in input.loaded_modules {
    match module.name {
      Some(name) => if name == module_name {
        found_module = true
        for pkg in module.packages {
          match pkg.name {
            Some(pkg_name) => if pkg_name == short_name {
              found_package = true
            }
            None => ()
          }
        }
      }
      None => ()
    }
  }
  let result : Array[@ast.ModuleNode] = []
  if found_package {
    // 摘要与源码同包：合并两侧声明后仍作为本包的包节点，
    // 使源码里的私有声明与函数体参与检查与降级。
    for module in input.loaded_modules {
      match module.name {
        Some(name) => if name == module_name {
          let packages : Array[@ast.PackageNode] = []
          for pkg in module.packages {
            match pkg.name {
              Some(pkg_name) => if pkg_name == short_name {
                 let merged = merge_interface_and_source_items(
                  pkg.items, package_node.items,
                )
                packages.push({ ..pkg, items: merged })
              } else {
                packages.push(pkg)
              }
              None => packages.push(pkg)
            }
          }
          result.push(@ast.ModuleNode::{
            name: module.name,
            packages: packages,
            meta: module.meta,
          })
        } else {
          result.push(module)
        }
        None => result.push(module)
      }
    }
    return result
  }
  for module in input.loaded_modules {
    match module.name {
      Some(name) => if name == module_name {
        let packages : Array[@ast.PackageNode] = []
        for pkg in module.packages {
          packages.push(pkg)
        }
        packages.push(package_node)
        result.push(@ast.ModuleNode::{
          name: module.name,
          packages: packages,
          meta: module.meta,
        })
      } else {
        result.push(module)
      }
      None => result.push(module)
    }
  }
  if !found_module {
    result.push(@ast.ModuleNode::{
      name: Some(module_name),
      packages: [package_node],
      meta: package_node.meta,
    })
  }
  result
}

///|
/// 分析单个包并输出语义结果与 `.suni` 接口摘要数据（可附带测试声明）。
fn analyze_package_internal(
  input : PackageAnalysisInput,
  tests : Array[TestDeclarationInput],
) -> Result[SemanticOutput, Array[@pub.Diagnostic]] {
  let package_node = input.package_node
  if input.module_name.length() == 0 {
    return Err([
      meta_diagnostic(
        package_node.meta, SE_DECLARATION, "语义分析的模块名称不能为空",
      ),
    ])
  }
  if input.package_name.length() == 0 {
    return Err([
      meta_diagnostic(
        package_node.meta, SE_DECLARATION, "语义分析的包名称不能为空",
      ),
    ])
  }
  if input.builtin_rules.length() == 0 {
    return Err([
      meta_diagnostic(
        package_node.meta, SE_DECLARATION, "语义分析的内建规则表不能为空",
      ),
    ])
  }
  let segments = split_text(input.package_name, "/")
  let short_name = segments[segments.length() - 1]
  let full_pkg = if segments.length() > 1 {
    input.package_name
  } else {
    input.module_name + "/" + input.package_name
  }
  let normalized_node : @ast.PackageNode = match package_node.name {
    Some(name) => if name == short_name {
      package_node
    } else {
      return Err([
        meta_diagnostic(
          package_node.meta, SE_DECLARATION,
          "包节点名称“" + name + "”与请求包名“" + short_name + "”不一致",
        ),
      ])
    }
    None => {
      @ast.PackageNode::{
        name: Some(short_name),
        items: package_node.items,
        meta: package_node.meta,
      }
    }
  }
  let modules = api_prepare_modules(
    input, input.module_name, short_name, normalized_node,
  )
  try {
    let table = load_symbol_table(modules)
    let package_nodes : Map[String, @ast.PackageNode] = Map([])
    for module in modules {
      let module_name = match module.name {
        Some(name) => name
        None => abort("内部错误：模块名称在加载后缺失")
      }
      for pkg in module.packages {
        let package_name = match pkg.name {
          Some(name) => name
          None => abort("内部错误：包名称在加载后缺失")
        }
        package_nodes[module_name + "/" + package_name] = pkg
      }
    }
    match package_nodes.get(full_pkg) {
      Some(_) => ()
      None => return Err([
        meta_diagnostic(
          normalized_node.meta, SE_MODULE_ERROR,
          "语义分析未找到目标包“" + full_pkg + "”",
        ),
      ])
    }
    let source_nodes : Map[String, @ast.PackageNode] = Map([
      (full_pkg, normalized_node),
    ])
    let checker = Checker::make(
      table,
      package_nodes,
      source_package_nodes=source_nodes,
      module_name=input.module_name,
      file_prefix=input.file_prefix,
    )
    checker.check_all()
      let combined_tests : Array[TestDeclarationInput] = []
    for item in api_tests_from_package(normalized_node) {
      combined_tests.push(item)
    }
    for item in tests {
      combined_tests.push(item)
    }
      let test_summaries = api_check_test_declarations(
      checker, full_pkg, combined_tests,
    )
      Ok(api_build_output(
      checker,
      input,
      normalized_node,
      input.module_name,
      short_name,
      full_pkg,
      test_summaries,
    ))
  } catch {
    SemanticError(diag) => Err([diag])
  }
}

///|
/// 分析单个包并输出语义结果与 `.suni` 接口摘要数据。
pub fn analyze_package(
  input : PackageAnalysisInput,
) -> Result[SemanticOutput, Array[@pub.Diagnostic]] {
  analyze_package_internal(input, [])
}

///|
/// 以位置参数形式分析单个包。
pub fn analyze_package_parts(
  package_node : @ast.PackageNode,
  module_name : String,
  package_name : String,
  loaded_modules : Array[@ast.ModuleNode],
  builtin_rules : Array[BuiltinTypeRule],
  file_prefix? : String = "",
) -> Result[SemanticOutput, Array[@pub.Diagnostic]] {
  let input = package_analysis_input(
    package_node,
    module_name,
    package_name,
    loaded_modules,
    builtin_rules,
  )
  analyze_package({ ..input, file_prefix })
}
