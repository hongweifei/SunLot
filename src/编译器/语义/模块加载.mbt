// SunLot 语义层 · 职责：导入记录、模块与包加载、依赖拓扑和公开名称收集。

///|
/// 解析导入声明并登记包导入别名。
fn register_imports(
  scope : PackageScope,
  items : Array[@ast.TopItem],
) -> Unit raise SemanticError {
  for item in items {
    match item.kind {
      Import(decl) => {
        if decl.path.length() == 0 {
          raise SemanticError(
            meta_diagnostic(decl.meta, SE_MODULE_ERROR, "导入声明缺少包路径"),
          )
        }
        let surface_alias = match decl.package_alias {
          Some(name) => name
          None => default_package_alias(decl.path)
        }
        if surface_alias.length() == 0 {
          raise SemanticError(
            meta_diagnostic(decl.meta, SE_MODULE_ERROR, "导入声明缺少包别名"),
          )
        }
        match scope.imports.get(surface_alias) {
          Some(existing) => {
            if existing != decl.path {
              let message = "包导入别名“" + surface_alias + "”重复用于“" +
                existing + "”与“" + decl.path + "”"
              raise SemanticError(
                meta_diagnostic(decl.meta, SE_ALIAS_CONFLICT, message),
              )
            }
          }
          None => scope.imports[surface_alias] = decl.path
        }
        for member_alias in decl.member_aliases {
          let key = surface_alias + "::" + member_alias.source_name
          match scope.member_aliases.get(key) {
            Some(existing) => {
              if existing != member_alias.target_name {
                let message = "成员别名“" + member_alias.source_name + "”重复映射到“" +
                  existing + "”与“" + member_alias.target_name + "”"
                raise SemanticError(
                  meta_diagnostic(member_alias.meta, SE_ALIAS_CONFLICT, message),
                )
              }
            }
            None => scope.member_aliases[key] = member_alias.target_name
          }
        }
      }
      _ => ()
    }
  }
}

///|
/// 深度优先遍历包导入图，检测循环并生成依赖优先的拓扑顺序。
fn visit_package(
  pkg : String,
  imports_of : Map[String, Array[ImportRecord]],
  states : Map[String, Int],
  stack : Array[String],
  order : Array[String],
) -> Unit raise SemanticError {
  match states.get(pkg) {
    Some(2) => ()
    Some(1) => abort("内部错误：循环依赖应在导入边处拦截")
    _ => {
      states[pkg] = 1
      stack.push(pkg)
      match imports_of.get(pkg) {
        Some(records) => {
          for record in records {
            match states.get(record.target) {
              Some(1) => {
                let mut cycle_text = ""
                let mut started = false
                for name in stack {
                  if name == record.target {
                    started = true
                  }
                  if started {
                    cycle_text = cycle_text + name + " -> "
                  }
                }
                cycle_text = cycle_text + record.target
                raise SemanticError(
                  meta_diagnostic(
                    record.meta, SE_CIRCULAR_IMPORT,
                    "包导入存在循环依赖：" + cycle_text,
                  ),
                )
              }
              _ => visit_package(record.target, imports_of, states, stack, order)
            }
          }
        }
        None => ()
      }
      let _ = stack.pop()
      states[pkg] = 2
      order.push(pkg)
    }
  }
}

///|
/// 登记枚举或错误类型声明及其构造子。
fn register_enum_like(
  scope : PackageScope,
  package_full : String,
  decl : @ast.EnumDecl,
  is_error : Bool,
  visibility : @ast.Visibility,
) -> Unit raise SemanticError {
  let mapped = map_type_name(decl.name)
  // 声明的错误类型（`suberror`）可以共用内建错误别名（如 `Failure` 之于 `Error`），
  // 不视为内建类型冲突。
  if !is_error && is_builtin_type_name(mapped) &&
    !is_core_builtin_shadow_package(package_full) {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_BUILTIN_CONFLICT,
        "类型名“" + decl.name + "”与内建类型冲突",
      ),
    )
  }
  let enum_id : NamedTypeId = {
    pkg: package_full,
    name: mapped,
    display_name: decl.name,
  }
  let kind = if is_error {
    SymbolKind::ErrorType
  } else {
    SymbolKind::EnumType
  }
  let symbol = make_symbol(
    package_full,
    mapped,
    decl.name,
    kind,
    visibility,
    decl.meta,
    None,
  )
  register_symbol(scope, symbol)
  let variants : Array[ConstructorRef] = []
  for variant in decl.variants {
    let mapped_variant = map_constructor_name(variant.name)
    // 用户枚举允许与内置构造子同名的变体（如 `priv enum UnixPrefix { Root None }`），
    // 由匹配对象类型决定同名构造子的归属。
    let constructor_ref : ConstructorRef = {
      pkg: package_full,
      enum_id: enum_id,
      name: mapped_variant,
      display_name: variant.name,
      visibility: visibility,
      meta: variant.meta,
    }
    scope.constructors[mapped_variant] = constructor_ref
    match scope.constructor_groups.get(mapped_variant) {
      Some(group) => group.push(constructor_ref)
      None => scope.constructor_groups[mapped_variant] = [constructor_ref]
    }
    variants.push(constructor_ref)
  }
  scope.enum_variants[enum_id.key()] = variants
}

///|
/// 按再导出声明把目标包的公开值、类型与特质复制到当前包作用域。
///|
/// 复制保留符号的原属包，因此调用在语义层直接绑定到目标包声明的符号，
/// 降级与链接按目标包的源码或内建原语处理。
fn register_using_exports(
  scope : PackageScope,
  scopes : Map[String, PackageScope],
  decl : @ast.UsingDecl,
) -> Unit raise SemanticError {
  let alias = match decl.package_alias {
    Some(value) => value
    None => decl.path
  }
  let target_path = match scope.imports.get(alias) {
    Some(value) => value
    None => decl.path
  }
  let target = match scopes.get(target_path) {
    Some(found) => found
    None => raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_UNDEFINED_NAME,
        "再导出声明引用了未导入的包“" + target_path + "”",
      ),
    )
  }
  let visibility = decl.visibility
  for name in decl.values {
    let resolved = match target.symbols.get(name) {
      Some(symbol) => Some(symbol)
      None => match target.symbols.get(map_constant_name(name)) {
        Some(symbol) => Some(symbol)
        None => target.symbols.get(map_constructor_name(name))
      }
    }
    match resolved {
      Some(symbol) => {
        if scope.symbols.get(symbol.name) is None {
          scope.symbols[symbol.name] = {
            ..symbol,
            visibility,
          }
        }
      }
      None =>
        raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_UNDEFINED_NAME,
            "再导出声明中的名称“" + name + "”未在包“" + target_path + "”声明",
          ),
        )
    }
  }
  for name in decl.types {
    let mapped = map_type_name(name)
    let symbol = match target.symbols.get(mapped) {
      Some(found) => Some(found)
      None => None
    }
    match symbol {
      Some(found) => {
        if scope.symbols.get(mapped) is None {
          scope.symbols[mapped] = {
            ..found,
            visibility,
          }
        }
        match found.kind {
          EnumType | ErrorType => register_using_enum_exports(
            scope, target, found,
          )
          _ => ()
        }
      }
      None =>
        raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_UNDEFINED_NAME,
            "再导出声明中的类型“" + name + "”未在包“" + target_path + "”声明",
          ),
        )
    }
  }
  for name in decl.traits {
    let mapped = map_type_name(name)
    match target.traits.get(mapped) {
      Some(info) => {
        if scope.traits.get(mapped) is None {
          scope.traits[mapped] = info
        }
        if scope.symbols.get(mapped) is None {
          match target.symbols.get(mapped) {
            Some(symbol) => scope.symbols[mapped] = { ..symbol, visibility }
            None => ()
          }
        }
        for method in info.methods {
          let key = mapped + "::" + method
          if scope.symbols.get(key) is None {
            match target.symbols.get(key) {
              Some(symbol) => scope.symbols[key] = { ..symbol, visibility }
              None => ()
            }
          }
        }
      }
      None =>
        raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_UNDEFINED_NAME,
            "再导出声明中的特质“" + name + "”未在包“" + target_path + "”声明",
          ),
        )
    }
  }
}

///|
/// 复制再导出枚举的变体表与构造子登记：键沿用来源枚举的命名类型标识，
/// 使 `包::枚举::构造子` 与未限定构造子访问都能解析到来源枚举。
fn register_using_enum_exports(
  scope : PackageScope,
  target : PackageScope,
  symbol : Symbol,
) -> Unit {
  let key = symbol.pkg + "::" + symbol.name
  match target.enum_variants.get(key) {
    Some(variants) => {
      if scope.enum_variants.get(key) is None {
        scope.enum_variants[key] = variants
      }
      for variant in variants {
        // 构造子的可见性沿用来源枚举自身（`pub(all)` 等），不由再导出声明改写。
        let exported : ConstructorRef = variant
        if scope.constructors.get(variant.name) is None {
          scope.constructors[variant.name] = exported
        }
        match scope.constructor_groups.get(variant.name) {
          Some(group) => group.push(exported)
          None => scope.constructor_groups[variant.name] = [exported]
        }
      }
    }
    None => ()
  }
}

///|
/// 加载模块与包，建立模块表、包表、导入别名、符号与构造子表，并检查重复定义、缺失导入与循环依赖。
pub fn load_symbol_table(
  modules : Array[@ast.ModuleNode],
) -> SymbolTable raise SemanticError {
  let module_packages : Map[String, Array[String]] = Map([])
  let inputs : Array[PackageInput] = []
  let input_index : Map[String, Int] = Map([])
  let scopes : Map[String, PackageScope] = Map([])
  let import_records : Array[ImportRecord] = []
  let imports_of : Map[String, Array[ImportRecord]] = Map([])
  for module in modules {
    let module_name = match module.name {
      Some(name) => if name.length() > 0 {
        name
      } else {
        raise SemanticError(
          meta_diagnostic(module.meta, SE_MODULE_ERROR, "模块名称不能为空"),
        )
      }
      None => raise SemanticError(
        meta_diagnostic(module.meta, SE_MODULE_ERROR, "模块缺少名称"),
      )
    }
    match module_packages.get(module_name) {
      Some(_) => raise SemanticError(
        meta_diagnostic(
          module.meta, SE_DUPLICATE_DEFINITION,
          "模块“" + module_name + "”重复定义",
        ),
      )
      None => ()
    }
    let package_names : Array[String] = []
    module_packages[module_name] = package_names
    for package_node in module.packages {
      let package_name = match package_node.name {
        Some(name) => if name.length() > 0 {
          name
        } else {
          raise SemanticError(
            meta_diagnostic(package_node.meta, SE_MODULE_ERROR, "包名称不能为空"),
          )
        }
        None => raise SemanticError(
          meta_diagnostic(package_node.meta, SE_MODULE_ERROR, "包缺少名称"),
        )
      }
      let full_name = module_name + "/" + package_name
      match scopes.get(full_name) {
        Some(_) => raise SemanticError(
          meta_diagnostic(
            package_node.meta, SE_DUPLICATE_DEFINITION,
            "包“" + full_name + "”重复定义",
          ),
        )
        None => ()
      }
      let scope : PackageScope = {
        full_name: full_name,
        module_name: module_name,
        imports: Map([]),
        member_aliases: Map([]),
        symbols: Map([]),
        constructors: Map([]),
        constructor_groups: Map([]),
        enum_variants: Map([]),
        traits: Map([]),
      }
      register_imports(scope, package_node.items)
      scopes[full_name] = scope
      package_names.push(full_name)
      input_index[full_name] = inputs.length()
      inputs.push({ full_name: full_name, node: package_node })
      let package_imports : Array[ImportRecord] = []
      for item in package_node.items {
        match item.kind {
          Import(decl) => {
            let record = {
              target: decl.path,
              meta: decl.meta,
            }
            package_imports.push(record)
            import_records.push(record)
          }
          _ => ()
        }
      }
      imports_of[full_name] = package_imports
    }
  }
  for record in import_records {
    match scopes.get(record.target) {
      Some(_) => ()
      None => raise SemanticError(
        meta_diagnostic(
          record.meta, SE_MODULE_ERROR,
          "未找到导入的包“" + record.target + "”",
        ),
      )
    }
  }
  let states : Map[String, Int] = Map([])
  let stack : Array[String] = []
  let order : Array[String] = []
  for input in inputs {
    visit_package(input.full_name, imports_of, states, stack, order)
  }
  for input in inputs {
    let scope = match scopes.get(input.full_name) {
      Some(found) => found
      None => abort("内部错误：包记录缺失")
    }
    let public_names = collect_public_names(input.node.items)
    for item in input.node.items {
      match item.kind {
        Import(_) | Impl(_) | PublicList(_) | ModuleInit(_) | Test(_) |
        Using(_) => ()
        Statement(stmt) => match stmt.kind {
          VarDecl(decl) => {
            let mapped = if decl.is_mut {
              decl.name
            } else {
              map_constant_name(decl.name)
            }
            let kind = if decl.is_mut {
              GlobalVariable(true)
            } else {
              Constant
            }
            let visibility = effective_visibility(
              decl.visibility, decl.name, mapped, public_names, false,
            )
            let symbol = make_symbol(
              input.full_name,
              mapped,
              decl.name,
              kind,
              visibility,
              decl.meta,
              None,
            )
            register_symbol(scope, symbol)
          }
          ConstDecl(decl) => {
            let mapped = map_constant_name(decl.name)
            let visibility = effective_visibility(
              decl.visibility, decl.name, mapped, public_names, false,
            )
            let symbol = make_symbol(
              input.full_name,
              mapped,
              decl.name,
              Constant,
              visibility,
              decl.meta,
              None,
            )
            register_symbol(scope, symbol)
          }
          _ => ()
        }
        Function(decl) => {
          let visibility = effective_visibility(
            decl.visibility, decl.name, decl.name, public_names, false,
          )
          let symbol = make_symbol(
            input.full_name,
            decl.name,
            decl.name,
            Function,
            visibility,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
        }
        Struct(decl) => {
          let mapped = map_type_name(decl.name)
          if (is_builtin_type_name(decl.name) ||
            is_builtin_type_name(mapped)) &&
            !is_core_builtin_shadow_package(input.full_name) {
            raise SemanticError(
              meta_diagnostic(
                decl.meta, SE_BUILTIN_CONFLICT,
                "类型名“" + decl.name + "”与内建类型冲突",
              ),
            )
          }
          let visibility = effective_visibility(
            decl.visibility, decl.name, mapped, public_names, true,
          )
          let symbol = make_symbol(
            input.full_name,
            mapped,
            decl.name,
            StructType,
            visibility,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
        }
        Enum(decl) => {
          let visibility = effective_visibility(
            decl.visibility, decl.name, map_type_name(decl.name),
            public_names, true,
          )
          register_enum_like(
            scope, input.full_name, decl, decl.is_error, visibility,
          )
        }
        ErrorType(decl) => {
          let visibility = effective_visibility(
            decl.visibility, decl.name, map_type_name(decl.name),
            public_names, true,
          )
          register_enum_like(scope, input.full_name, decl, true, visibility)
        }
        Trait(decl) => {
          let mapped = map_type_name(decl.name)
          if (is_builtin_type_name(decl.name) ||
            is_builtin_type_name(mapped)) &&
            !is_core_builtin_shadow_package(input.full_name) {
            raise SemanticError(
              meta_diagnostic(
                decl.meta, SE_BUILTIN_CONFLICT,
                "特质名“" + decl.name + "”与内建类型冲突",
              ),
            )
          }
          let visibility = effective_visibility(
            decl.visibility, decl.name, mapped, public_names, true,
          )
          let trait_id : NamedTypeId = {
            pkg: input.full_name,
            name: mapped,
            display_name: decl.name,
          }
          let symbol = make_symbol(
            input.full_name,
            mapped,
            decl.name,
            TraitType,
            visibility,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
          let methods : Array[String] = []
          for method in decl.methods {
            methods.push(method.name)
            let method_symbol = make_symbol(
              input.full_name,
              mapped + "::" + method.name,
              method.name,
              TraitMethod(trait_id),
              visibility,
              method.meta,
              None,
            )
            register_symbol(scope, method_symbol)
          }
          scope.traits[mapped] = {
            id: trait_id,
            methods: methods,
            meta: decl.meta,
          }
        }
        TypeAlias(decl) => {
          let mapped = map_type_name(decl.name)
          if (is_builtin_type_name(decl.name) ||
            is_builtin_type_name(mapped)) &&
            !is_core_builtin_shadow_package(input.full_name) {
            raise SemanticError(
              meta_diagnostic(
                decl.meta, SE_BUILTIN_CONFLICT,
                "类型别名“" + decl.name + "”与内建类型冲突",
              ),
            )
          }
          let visibility = effective_visibility(
            decl.visibility, decl.name, mapped, public_names, true,
          )
          let symbol = make_symbol(
            input.full_name,
            mapped,
            decl.name,
            TypeAlias,
            visibility,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
        }
        RefinedType(decl) => {
          let mapped = map_type_name(decl.name)
          if (is_builtin_type_name(decl.name) ||
            is_builtin_type_name(mapped)) &&
            !is_core_builtin_shadow_package(input.full_name) {
            raise SemanticError(
              meta_diagnostic(
                decl.meta, SE_BUILTIN_CONFLICT,
                "细化类型“" + decl.name + "”与内建类型冲突",
              ),
            )
          }
          let symbol = make_symbol(
            input.full_name,
            mapped,
            decl.name,
            RefinedType,
            @ast.Visibility::Public,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
        }
        VarDecl(decl) => {
          let mapped = if decl.is_mut {
            decl.name
          } else {
            map_constant_name(decl.name)
          }
          let kind = if decl.is_mut {
            GlobalVariable(true)
          } else {
            Constant
          }
          let visibility = effective_visibility(
            decl.visibility, decl.name, mapped, public_names, false,
          )
          let symbol = make_symbol(
            input.full_name,
            mapped,
            decl.name,
            kind,
            visibility,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
        }
        ConstDecl(decl) => {
          let mapped = map_constant_name(decl.name)
          let visibility = effective_visibility(
            decl.visibility, decl.name, mapped, public_names, false,
          )
          let symbol = make_symbol(
            input.full_name,
            mapped,
            decl.name,
            Constant,
            visibility,
            decl.meta,
            None,
          )
          register_symbol(scope, symbol)
        }
      }
    }
    for item in input.node.items {
      match item.kind {
        PublicList(names) => for name in names {
          let mut found = false
          for candidate in [
            name, map_type_name(name), map_constructor_name(name),
            map_constant_name(name),
          ] {
            match scope.symbols.get(candidate) {
              Some(_) => found = true
              None => ()
            }
          }
          if !found {
            raise SemanticError(
              meta_diagnostic(
                item.meta, SE_UNDEFINED_NAME,
                "本模块公开列表中的名称“" + name + "”未在当前包声明",
              ),
            )
          }
        }
        _ => ()
      }
    }
    scopes[input.full_name] = scope
  }
  for package_path in order {
    let scope = match scopes.get(package_path) {
      Some(found) => found
      None => abort("内部错误：包记录缺失")
    }
    for input in inputs {
      if input.full_name == package_path {
        for item in input.node.items {
          match item.kind {
            Using(decl) => register_using_exports(scope, scopes, decl)
            _ => ()
          }
        }
      }
    }
  }
  {
    modules: module_packages,
    packages: scopes,
    package_order: order,
  }
}

///|
/// 查包全名是否在符号表中。
pub fn SymbolTable::has_package(self : SymbolTable, pkg : String) -> Bool {
  match self.packages.get(pkg) {
    Some(_) => true
    None => false
  }
}

///|
/// 返回依赖优先的包拓扑顺序。
pub fn SymbolTable::topological_order(self : SymbolTable) -> Array[String] {
  self.package_order
}

///|
/// 返回模块名对应的包全名列表。
pub fn SymbolTable::module_packages(self : SymbolTable, module_name : String) -> Array[String]? {
  self.modules.get(module_name)
}
