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
/// 判断符号种类是否为类型符号。
fn api_is_type_symbol_kind(kind : SymbolKind) -> Bool {
  match kind {
    StructType | EnumType | ErrorType | TraitType | TypeAlias | RefinedType => true
    _ => false
  }
}

///|
/// 把公开签名引用的本包类型名加入可达集合，并递归展开被引用类型的字段/载荷。
fn api_mark_reachable_type(
  checker : Checker,
  table : SymbolTable,
  full_pkg : String,
  ty : Type,
  reachable : Map[String, Bool],
) -> Unit {
  let visiting : Map[String, Bool] = Map([])
  api_mark_reachable_type_inner(checker, table, full_pkg, ty, reachable, visiting)
}

fn api_mark_reachable_type_inner(
  checker : Checker,
  table : SymbolTable,
  full_pkg : String,
  ty : Type,
  reachable : Map[String, Bool],
  visiting : Map[String, Bool],
) -> Unit {
  match ty {
    Struct(id) | StructInst(id, _) | Enum(id) | EnumInst(id, _) |
    NamedError(id) | NamedErrorInst(id, _) => {
      if id.pkg != full_pkg {
        return
      }
      if visiting.get(id.key()) is Some(_) {
        return
      }
      visiting[id.key()] = true
      reachable[id.name] = true
      let key = id.key()
      match checker.structs.get(key) {
        Some(info) => for field in info.fields {
          api_mark_reachable_type_inner(
            checker, table, full_pkg, field.ty, reachable, visiting,
          )
        }
        None => ()
      }
      match checker.enums.get(key) {
        Some(info) => for variant in info.variants {
          match variant.payload {
            UnitPayload => ()
            TuplePayload(types) => for item in types {
              api_mark_reachable_type_inner(
                checker, table, full_pkg, item, reachable, visiting,
              )
            }
            RecordPayload(fields) => for field in fields {
              api_mark_reachable_type_inner(
                checker, table, full_pkg, field.ty, reachable, visiting,
              )
            }
          }
        }
        None => ()
      }
    }
    Refined(id, base) => {
      if id.pkg == full_pkg {
        reachable[id.name] = true
      }
      api_mark_reachable_type_inner(
        checker, table, full_pkg, base, reachable, visiting,
      )
    }
    Array(inner) | FixedArray(inner) | ArrayView(inner) | ArrayViewMut(inner) |
    Option(inner) | Ref(inner) | Range(inner) =>
      api_mark_reachable_type_inner(
        checker, table, full_pkg, inner, reachable, visiting,
      )
    Map(key, value) => {
      api_mark_reachable_type_inner(
        checker, table, full_pkg, key, reachable, visiting,
      )
      api_mark_reachable_type_inner(
        checker, table, full_pkg, value, reachable, visiting,
      )
    }
    Result(ok, err) => {
      api_mark_reachable_type_inner(
        checker, table, full_pkg, ok, reachable, visiting,
      )
      api_mark_reachable_type_inner(
        checker, table, full_pkg, err, reachable, visiting,
      )
    }
    Tuple(items) => for item in items {
      api_mark_reachable_type_inner(
        checker, table, full_pkg, item, reachable, visiting,
      )
    }
    Func(func_type) => {
      for param in func_type.params {
        api_mark_reachable_type_inner(
          checker, table, full_pkg, param, reachable, visiting,
        )
      }
      api_mark_reachable_type_inner(
        checker, table, full_pkg, func_type.ret, reachable, visiting,
      )
      for err in func_type.errors {
        api_mark_reachable_type_inner(
          checker, table, full_pkg, err, reachable, visiting,
        )
      }
    }
    _ => ()
  }
}

///|
/// 判断类型是否落在可达类型集合中：覆盖命名类型本身与其实例化实参。
fn api_type_is_reachable(
  reachable : Map[String, Bool],
  ty : Type,
) -> Bool {
  match ty {
    Struct(id) | StructInst(id, _) | Enum(id) | EnumInst(id, _) |
    NamedError(id) | NamedErrorInst(id, _) | TraitObject(id) |
    TraitObjectInst(id, _) | Refined(id, _) =>
      reachable.get(id.name) is Some(_) || reachable.get(id.display_name) is Some(_)
    Array(inner) | FixedArray(inner) | ArrayView(inner) | ArrayViewMut(inner) |
    Option(inner) | Ref(inner) | Range(inner) =>
      api_type_is_reachable(reachable, inner)
    Map(key, value) =>
      api_type_is_reachable(reachable, key) || api_type_is_reachable(reachable, value)
    Result(ok, err) =>
      api_type_is_reachable(reachable, ok) || api_type_is_reachable(reachable, err)
    Tuple(items) => {
      let mut hit = false
      for item in items {
        if api_type_is_reachable(reachable, item) {
          hit = true
        }
      }
      hit
    }
    Func(func_type) => {
      let mut hit = api_type_is_reachable(reachable, func_type.ret)
      for param in func_type.params {
        if api_type_is_reachable(reachable, param) {
          hit = true
        }
      }
      hit
    }
    _ => false
  }
}

///|
/// 按公开签名计算本包必须公开的类型名集合。
fn api_reachable_type_names(
  checker : Checker,
  table : SymbolTable,
  full_pkg : String,
  symbol_names : Array[String],
) -> Map[String, Bool] {
  let reachable : Map[String, Bool] = Map([])
  for mapped_name in symbol_names {
    let symbol = match table.package_scope(full_pkg) {
      Some(scope) => match scope.symbols.get(mapped_name) {
        Some(found) => found
        None => continue
      }
      None => continue
    }
    if !api_is_public(symbol.visibility) {
      continue
    }
    match symbol.kind {
      Function => {
        let info = match checker.functions.get(full_key(symbol.pkg, mapped_name)) {
          Some(found) => found
          None => continue
        }
        for param in info.func_type.params {
          api_mark_reachable_type(checker, table, full_pkg, param, reachable)
        }
        api_mark_reachable_type(
          checker, table, full_pkg, info.func_type.ret, reachable,
        )
        for err in info.func_type.errors {
          api_mark_reachable_type(checker, table, full_pkg, err, reachable)
        }
      }
      Constant | GlobalVariable(_) => {
        let info = match checker.globals.get(full_key(symbol.pkg, mapped_name)) {
          Some(found) => found
          None => continue
        }
        api_mark_reachable_type(checker, table, full_pkg, info.ty, reachable)
      }
      _ => ()
    }
  }
  for impl_info in checker.checked_impls {
    if impl_info.pkg != full_pkg {
      continue
    }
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
    if trait_public {
      api_mark_reachable_type(
        checker, table, full_pkg, impl_info.for_type, reachable,
      )
      // 实现方法签名中的私有类型同样必须可被消费包命名，
      // 否则接口摘要无法解析这些签名（例如 core/json 的私有记录）。
      for method in impl_info.methods {
        for param in method.func_type.params {
          api_mark_reachable_type(checker, table, full_pkg, param, reachable)
        }
        api_mark_reachable_type(
          checker, table, full_pkg, method.func_type.ret, reachable,
        )
        for err in method.func_type.errors {
          api_mark_reachable_type(checker, table, full_pkg, err, reachable)
        }
      }
    }
  }
  reachable
}

///|
/// 记录公开接口类型引用到的外部包，供接口摘要装载时建立对应导入别名。
fn api_note_interface_dependency(
  pkg : String,
  full_pkg : String,
  dependencies : Array[String],
) -> Unit {
  if pkg.length() == 0 || pkg == full_pkg {
    return
  }
  for existing in dependencies {
    if existing == pkg {
      return
    }
  }
  dependencies.push(pkg)
}

///|
fn api_collect_interface_type_dependency(
  ty : Type,
  full_pkg : String,
  dependencies : Array[String],
) -> Unit {
  match ty {
    NamedError(id) | Struct(id) | Enum(id) | TraitObject(id) => {
      api_note_interface_dependency(id.pkg, full_pkg, dependencies)
    }
    StructInst(id, args) | EnumInst(id, args) |
    NamedErrorInst(id, args) | TraitObjectInst(id, args) => {
      api_note_interface_dependency(id.pkg, full_pkg, dependencies)
      for arg in args {
        api_collect_interface_type_dependency(arg, full_pkg, dependencies)
      }
    }
    Ref(inner) | Array(inner) | FixedArray(inner) | ArrayView(inner) |
    ArrayViewMut(inner) | Option(inner) | Range(inner) => {
      api_collect_interface_type_dependency(inner, full_pkg, dependencies)
    }
    Map(key, value) | Result(key, value) => {
      api_collect_interface_type_dependency(key, full_pkg, dependencies)
      api_collect_interface_type_dependency(value, full_pkg, dependencies)
    }
    Tuple(items) => for item in items {
      api_collect_interface_type_dependency(item, full_pkg, dependencies)
    }
    Func(func_type) => {
      for param in func_type.params {
        api_collect_interface_type_dependency(param, full_pkg, dependencies)
      }
      api_collect_interface_type_dependency(
        func_type.ret, full_pkg, dependencies,
      )
      for err in func_type.errors {
        api_collect_interface_type_dependency(err, full_pkg, dependencies)
      }
    }
    Refined(id, base) => {
      api_note_interface_dependency(id.pkg, full_pkg, dependencies)
      api_collect_interface_type_dependency(base, full_pkg, dependencies)
    }
    _ => ()
  }
}

///|
fn api_collect_interface_method_dependencies(
  method : InterfaceMethodSummary,
  full_pkg : String,
  dependencies : Array[String],
) -> Unit {
  for ty in method.param_types {
    api_collect_interface_type_dependency(ty, full_pkg, dependencies)
  }
  api_collect_interface_type_dependency(
    method.return_type, full_pkg, dependencies,
  )
  for ty in method.error_effects {
    api_collect_interface_type_dependency(ty, full_pkg, dependencies)
  }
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
) -> InterfaceSummary raise SemanticError {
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
  // 类型符号即使自身非 pub，只要出现在公开签名里也必须进入摘要，
  // 否则消费包无法解析类型名（例如 core/buffer 的非 pub 记录 Buffer）。
  let reachable_types = api_reachable_type_names(checker, table, full_pkg, names)
  for mapped_name in names {
    let symbol = match scope.symbols.get(mapped_name) {
      Some(found) => found
      None => abort("内部错误：符号缺失")
    }
    let type_reachable = api_is_type_symbol_kind(symbol.kind) &&
      reachable_types.get(symbol.name) is Some(_)
    if api_is_public(symbol.visibility) || type_reachable {
      // 再导出类型（`pub using`）在符号表里保留来源包；摘要必须带上来源，
      // 消费侧才会登记为指向来源包的 `Using`，与来源类型保持同一。
      let named_id = NamedTypeId::{
        pkg: symbol.pkg,
        name: symbol.name,
        display_name: symbol.display_name,
      }
      let reexport_target : Type? = if symbol.pkg != full_pkg {
        match symbol.kind {
          StructType => Some(Struct(named_id))
          EnumType => Some(Enum(named_id))
          ErrorType => Some(NamedError(named_id))
          _ => None
        }
      } else {
        None
      }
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
            intrinsic: info.intrinsic,
            extern_name: info.extern_name,
          })
        }
        Constant | GlobalVariable(_) => {
          let info = match checker.globals.get(full_key(symbol.pkg, mapped_name)) {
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
          let info = match checker.structs.get(full_key(symbol.pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：记录信息缺失")
          }
          // 私有记录仅以不透明类型对外公开：消费包可命名类型，但看不到字段。
          if !api_is_public(symbol.visibility) {
            let summary : InterfaceTypeSummary = {
              name: symbol.display_name,
              symbol_name: symbol.name,
              kind: "不透明类型",
              type_params: info.type_params,
              derives: info.derives,
              visibility: symbol.visibility,
              fields: [],
              variants: [],
              base_type: None,
              alias_target: reexport_target,
              signature: "不透明类型 " + symbol.display_name,
            }
            types.push(summary)
            continue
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
            alias_target: reexport_target,
            signature: "记录 " + symbol.display_name + param_text + " { " +
              join_text(field_texts, ", ") + " }",
          })
        }
        EnumType | ErrorType => {
          let info = match checker.enums.get(full_key(symbol.pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：枚举信息缺失")
          }
          // 私有枚举仅以不透明类型对外公开：构造子不导出，仅供类型标注与特质。
          if !api_is_public(symbol.visibility) && !info.is_error {
            types.push({
              name: symbol.display_name,
              symbol_name: symbol.name,
              kind: "不透明类型",
              type_params: info.type_params,
              derives: info.derives,
              visibility: symbol.visibility,
              fields: [],
              variants: [],
              base_type: None,
              alias_target: reexport_target,
              signature: "不透明类型 " + symbol.display_name,
            })
            continue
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
          // 抽象核心类型（`Iter`、`StringBuilder`、`Hasher` 等）在类型模型里是
          // 抽象枚举，字段布局来自核心包源码结构体；摘要携带字段供消费方读取。
          let layout_fields : Array[InterfaceFieldSummary] =
            if is_abstract_core_type_name(symbol.name) {
              let node = match checker.source_package_nodes.get(full_pkg) {
                Some(found) => Some(found)
                None => checker.package_nodes.get(full_pkg)
              }
              match node {
                Some(found) => {
                  let mut layout : Array[InterfaceFieldSummary] = []
                  for item in found.items {
                    match item.kind {
                      @ast.TopItemKind::Struct(decl) =>
                        if map_type_name(decl.name) == mapped_name {
                          let info = checker.struct_layout_of(full_pkg, decl)
                          // 抽象核心类型的字段对消费方可见（如降级侧读取 `len`/`data`），
                          // 因此不按可见性过滤。
                          let items : Array[InterfaceFieldSummary] = []
                          for field in info.fields {
                            items.push({
                              name: field.name,
                              ty: field.ty,
                              mutable: field.mutable,
                              visibility: field.visibility,
                              type_text: type_text(field.ty),
                            })
                          }
                          layout = items
                        }
                      _ => ()
                    }
                  }
                  layout
                }
                None => []
              }
            } else {
              []
            }
          let summary : InterfaceTypeSummary = {
            name: symbol.display_name,
            symbol_name: symbol.name,
            kind: kind,
            type_params: info.type_params,
            derives: info.derives,
            visibility: symbol.visibility,
            fields: layout_fields,
            variants: variants,
            base_type: None,
            alias_target: reexport_target,
            signature: kind + " " + symbol.display_name + param_text + " { " +
              join_text(variant_texts, ", ") + " }",
          }
          types.push(summary)
          if info.is_error {
            error_types.push(summary)
          }
        }
        TraitType => {
          let info = match checker.traits.get(full_key(symbol.pkg, mapped_name)) {
            Some(found) => found
            None => abort("内部错误：特质信息缺失（" + full_pkg + "::" + mapped_name + "）")
          }
          let methods : Array[InterfaceMethodSummary] = []
          for method in info.methods {
            methods.push(api_method_summary(
              method.name, method.type_params, method.func_type,
              api_param_labels(method.param_specs),
              api_param_kinds(method.param_specs),
              method.intrinsic, method.extern_name,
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
          let target = checker.aliases.get(full_key(symbol.pkg, mapped_name))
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
          let refined = checker.refined_types.get(full_key(symbol.pkg, mapped_name))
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
      // 非 pub 但出现在公开签名中的类型仍需公开其实现方法，
      // 否则消费包无法调用构造函数与方法（例如 core/buffer 的 Buffer）。
      let for_reachable = api_type_is_reachable(
        reachable_types, impl_info.for_type,
      )
      if trait_public && (for_public || for_reachable) {
        let methods : Array[InterfaceMethodSummary] = []
        let method_texts : Array[String] = []
        for method in impl_info.methods {
          let summary = api_method_summary(
            method.name, method.type_params, method.func_type,
            api_param_labels(method.param_specs),
            api_param_kinds(method.param_specs),
            method.intrinsic, method.extern_name,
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
  let final_dependencies = dependencies.copy()
  for func_summary in functions {
    for ty in func_summary.param_types {
      api_collect_interface_type_dependency(
        ty, full_pkg, final_dependencies,
      )
    }
    api_collect_interface_type_dependency(
      func_summary.return_type, full_pkg, final_dependencies,
    )
    for ty in func_summary.error_effects {
      api_collect_interface_type_dependency(
        ty, full_pkg, final_dependencies,
      )
    }
  }
  for value_summary in values {
    api_collect_interface_type_dependency(
      value_summary.ty, full_pkg, final_dependencies,
    )
  }
  for type_summary in types {
    for field in type_summary.fields {
      api_collect_interface_type_dependency(
        field.ty, full_pkg, final_dependencies,
      )
    }
    for variant in type_summary.variants {
      match variant.payload {
        PayloadUnit => ()
        PayloadTuple(items) => for item in items {
          api_collect_interface_type_dependency(
            item, full_pkg, final_dependencies,
          )
        }
        PayloadRecord(fields) => for field in fields {
          api_collect_interface_type_dependency(
            field.ty, full_pkg, final_dependencies,
          )
        }
      }
    }
    match type_summary.base_type {
      Some(base) => api_collect_interface_type_dependency(
        base, full_pkg, final_dependencies,
      )
      None => ()
    }
    match type_summary.alias_target {
      Some(target) => api_collect_interface_type_dependency(
        target, full_pkg, final_dependencies,
      )
      None => ()
    }
  }
  for type_summary in error_types {
    for field in type_summary.fields {
      api_collect_interface_type_dependency(
        field.ty, full_pkg, final_dependencies,
      )
    }
    for variant in type_summary.variants {
      match variant.payload {
        PayloadUnit => ()
        PayloadTuple(items) => for item in items {
          api_collect_interface_type_dependency(
            item, full_pkg, final_dependencies,
          )
        }
        PayloadRecord(fields) => for field in fields {
          api_collect_interface_type_dependency(
            field.ty, full_pkg, final_dependencies,
          )
        }
      }
    }
    match type_summary.base_type {
      Some(base) => api_collect_interface_type_dependency(
        base, full_pkg, final_dependencies,
      )
      None => ()
    }
    match type_summary.alias_target {
      Some(target) => api_collect_interface_type_dependency(
        target, full_pkg, final_dependencies,
      )
      None => ()
    }
  }
  for trait_summary in traits {
    for method in trait_summary.methods {
      api_collect_interface_method_dependencies(
        method, full_pkg, final_dependencies,
      )
    }
  }
  for impl_summary in impls {
    for ty in impl_summary.trait_arguments {
      api_collect_interface_type_dependency(
        ty, full_pkg, final_dependencies,
      )
    }
    api_collect_interface_type_dependency(
      impl_summary.for_type, full_pkg, final_dependencies,
    )
    for method in impl_summary.methods {
      api_collect_interface_method_dependencies(
        method, full_pkg, final_dependencies,
      )
    }
  }
  api_sort_strings(final_dependencies)
  let interface_version = "2"
  let digest = api_stable_digest(api_summary_canonical(
    module_name,
    package_name,
    full_pkg,
    interface_version,
    final_dependencies,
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
    dependencies: final_dependencies,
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
/// 已检查节点的排序键（按节点编号升序）。
fn compare_typed_node_id(a : CheckedTypedNode, b : CheckedTypedNode) -> Int {
  if a.node_id < b.node_id {
    -1
  } else if a.node_id > b.node_id {
    1
  } else {
    0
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
      // 节点在检查当期已应用过一次替换，但之后的语句可能继续绑定其类型变量；
      // 导出已检查声明时以最终替换表收敛类型，避免残留未绑定类型变量。
      nodes.push({
        ..node,
        ty: checker.subst.apply(node.ty),
        effects: node.effects.map(fn(effect) { checker.subst.apply(effect) }),
      })
    }
  }
  // 按节点编号稳定排序（节点数上万时插入排序是 O(n²)，会让核心包编译长时间空转）。
  nodes.mut_view().stable_sort_by(compare_typed_node_id)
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
) -> SemanticOutput raise SemanticError {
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
