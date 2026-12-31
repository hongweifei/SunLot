// SunLot 语义层 · 职责：包级声明第一遍登记、函数签名、特质声明与实现声明。

///|
/// 预登记包内命名类型与特质的名称，供字段、方法与其他签名互相引用。
fn Checker::predeclare_package_types(
  self : Checker,
  pkg : String,
  package_node : @ast.PackageNode,
) -> Unit {
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Struct(decl) => {
        let id : NamedTypeId = {
          pkg,
          name: map_type_name(decl.name),
          display_name: decl.name,
        }
        let names : Array[String] = []
        for param in decl.type_params {
          names.push(map_type_param_name(param.name))
        }
        self.structs[id.key()] = {
          id,
          fields: [],
          visibility: decl.visibility,
          type_params: names,
          derives: decl.derives,
          meta: decl.meta,
        }
      }
      @ast.TopItemKind::Enum(decl) | @ast.TopItemKind::ErrorType(decl) => {
        let id : NamedTypeId = {
          pkg,
          name: map_type_name(decl.name),
          display_name: decl.name,
        }
        let names : Array[String] = []
        for param in decl.type_params {
          names.push(map_type_param_name(param.name))
        }
        self.enums[id.key()] = {
          id,
          variants: [],
          visibility: decl.visibility,
          is_error: decl.is_error,
          type_params: names,
          derives: decl.derives,
          meta: decl.meta,
        }
      }
      @ast.TopItemKind::Trait(decl) => {
        let id : NamedTypeId = {
          pkg,
          name: map_type_name(decl.name),
          display_name: decl.name,
        }
        let names : Array[String] = []
        for param in decl.type_params {
          names.push(map_type_param_name(param.name))
        }
        self.traits[id.key()] = {
          id,
          methods: [],
          type_params: names,
          super_traits: [],
        }
      }
      _ => ()
    }
  }
}

///|
/// 第一遍：登记包内记录、枚举、错误类型、函数签名与带标注顶层名称。
fn Checker::pass1_package(
  self : Checker,
  pkg : String,
  package_node : @ast.PackageNode,
) -> Unit raise SemanticError {
  self.current_pkg = pkg
  self.predeclare_package_types(pkg, package_node)
  // 类型别名先统一登记：源文件按名称排序，字段类型可能引用排在后面文件里
  // 声明的别名（如 event_loop.mbt 引用 event_loop_windows.mbt 的别名）。
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::TypeAlias(decl) => self.register_type_alias(pkg, decl)
      _ => ()
    }
  }
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Import(_) | @ast.TopItemKind::Impl(_) |
      @ast.TopItemKind::Using(_) => ()
      @ast.TopItemKind::Function(decl) => self.register_function_signature(pkg, decl)
      @ast.TopItemKind::Struct(decl) => self.register_struct_info(pkg, decl)
      @ast.TopItemKind::Enum(decl) => self.register_enum_info(
        pkg, decl, decl.is_error,
      )
      @ast.TopItemKind::ErrorType(decl) => self.register_enum_info(
        pkg, decl, true,
      )
      @ast.TopItemKind::Trait(decl) => self.register_trait_decl(pkg, decl)
      @ast.TopItemKind::TypeAlias(_) => ()
      @ast.TopItemKind::VarDecl(decl) => self.register_global_annotated(
        pkg, decl,
      )
      @ast.TopItemKind::ConstDecl(decl) => self.register_const_annotated(
        pkg, decl,
      )
      @ast.TopItemKind::Statement(stmt) => match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => self.register_global_annotated(
          pkg, decl,
        )
        @ast.StmtKind::ConstDecl(decl) => self.register_const_annotated(
          pkg, decl,
        )
        _ => ()
      }
      @ast.TopItemKind::PublicList(_) => ()
      @ast.TopItemKind::ModuleInit(_) => ()
      @ast.TopItemKind::Test(_) => ()
      @ast.TopItemKind::RefinedType(decl) => self.register_refined_decl(
        pkg, decl,
      )
    }
  }
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Impl(decl) => self.register_impl_decl(pkg, decl)
      _ => ()
    }
  }
}

///|
/// 检查并登记函数签名。
fn Checker::resolve_method_receiver_type(
  self : Checker,
  qualifier : String,
  meta : @ast.NodeMeta,
) -> Type? raise SemanticError {
  let parts = split_text(qualifier, "::")
  let (alias, type_name) = if parts.length() == 2 {
    (Some(parts[0]), parts[1])
  } else {
    (None, qualifier)
  }
  let resolution = self.table.resolve_type(self.current_pkg, type_name, alias)
  match resolution {
    NotFound => if alias is None {
      match resolve_builtin_scalar_type(type_name) {
        Some(found) => return Some(found)
        None => ()
      }
      match resolve_builtin_generic(type_name) {
        Some(kind) => {
          let fresh : Array[Type] = []
          for _ in 0..<builtin_generic_arity(kind) {
            fresh.push(self.fresh_var())
          }
          let builtin_ty : Type = match kind {
            ArrayKind => Array(fresh[0])
            FixedArrayKind => FixedArray(fresh[0])
            ArrayViewKind => ArrayView(fresh[0])
            ArrayViewMutKind => ArrayViewMut(fresh[0])
            MapKind => Map(fresh[0], fresh[1])
            OptionKind => Option(fresh[0])
            ResultKind => Result(fresh[0], fresh[1])
            RefKind => Ref(fresh[0])
          }
          return Some(builtin_ty)
        }
        None => ()
      }
    }
    _ => ()
  }
  match resolution {
    Found(symbol) => match symbol.kind {
      StructType => {
        let id = NamedTypeId::{
          pkg: symbol.pkg,
          name: symbol.name,
          display_name: symbol.display_name,
        }
        match self.structs.get(id.key()) {
          Some(info) =>
            Some(make_struct_type(id, self.fresh_type_args(info.type_params.length())))
          None => Some(make_struct_type(id, []))
        }
      }
      EnumType | ErrorType => {
        let id = NamedTypeId::{
          pkg: symbol.pkg,
          name: symbol.name,
          display_name: symbol.display_name,
        }
        match self.enums.get(id.key()) {
          Some(info) =>
            Some(enum_value_type(info, self.fresh_type_args(info.type_params.length())))
          None => Some(Enum(id))
        }
      }
      TypeAlias => {
        let target = match self.aliases.get(full_key(symbol.pkg, symbol.name)) {
          Some(ty) => ty
          None => Type::Unit
        }
        Some(target)
      }
      _ => None
    }
    _ => None
  }
}

fn Checker::register_function_signature(
  self : Checker,
  pkg : String,
  decl : @ast.FunctionDecl,
) -> Unit raise SemanticError {
  if decl.is_async {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_UNSUPPORTED,
        "当前版本尚未支持异步函数“" + decl.name + "”",
      ),
    )
  }
  let saved_type_params = self.current_type_params
  let saved_self_type = self.current_self_type
  let type_param_names = self.enter_type_params(decl.type_params)
  self.current_self_type = None
  let name_parts = split_text(decl.name, "::")
  let mut method_qualifier : String? = None
  let mut method_receiver : Type? = None
  if name_parts.length() >= 2 {
    let mut qualifier = ""
    for i in 0..<(name_parts.length() - 1) {
      if i > 0 {
        qualifier = qualifier + "::"
      }
      qualifier = qualifier + name_parts[i]
    }
    method_qualifier = Some(qualifier)
    match self.resolve_method_receiver_type(qualifier, decl.meta) {
      Some(receiver_ty) => {
        method_receiver = Some(receiver_ty)
        self.current_self_type = Some(receiver_ty)
      }
      None => ()
    }
  }
  let param_types : Array[Type] = []
  for param in decl.params {
    match param.pattern {
      Some(_) => raise SemanticError(
        meta_diagnostic(
          param.meta, SE_UNSUPPORTED,
          "当前版本尚未支持参数模式",
        ),
      )
      None => ()
    }
    match param.type_expr {
      None => raise SemanticError(
        meta_diagnostic(
          param.meta, SE_SIGNATURE_ANNOTATION,
          "函数签名必须显式标注类型：参数“" + param.name + "”缺少类型标注",
        ),
      )
      Some(type_expr) => param_types.push(
        self.resolve_type_expr(type_expr, false),
      )
    }
  }
  let ret_type = match decl.kind {
    @ast.FunctionKind::Normal => match decl.return_type {
      Some(type_expr) => self.resolve_type_expr(type_expr, false)
      None => self.fresh_var()
    }
    @ast.FunctionKind::Main | @ast.FunctionKind::Init => {
      if decl.params.length() > 0 {
        raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_SIGNATURE_ANNOTATION,
            "主函数与初始化函数不能声明参数",
          ),
        )
      }
      match decl.return_type {
        Some(type_expr) => {
          let ty = self.resolve_type_expr(type_expr, false)
          if !type_equal(ty, Unit) {
            raise SemanticError(
              meta_diagnostic(
                type_expr.meta, SE_SIGNATURE_ANNOTATION,
                "主函数与初始化函数的返回类型必须为空类型，实际为“" +
                type_text(ty) + "”",
              ),
            )
          }
          Unit
        }
        None => Unit
      }
    }
    @ast.FunctionKind::Extern => match decl.return_type {
      Some(type_expr) => self.resolve_type_expr(type_expr, false)
      None => Unit
    }
  }
  let extern_abi = match decl.extern_name {
    Some(name) => !name.symbol.has_prefix("%")
    None => false
  }
  if decl.kind == @ast.FunctionKind::Extern && extern_abi {
    // 外部函数按本机 ABI 传递与返回单个机器字；标量、指针/受管理引用与
    // 单字聚合均可跨边界，128 位向量与函数值须在调用边界显式转换。
    for i in 0..<param_types.length() {
      if !is_external_word_abi_type(param_types[i]) {
        raise SemanticError(
          meta_diagnostic(
            decl.params[i].meta, SE_SIGNATURE_ANNOTATION,
            "外部函数“" + decl.name + "”的参数“" + decl.params[i].name +
            "”类型为“" + type_text(param_types[i]) +
            "”，不能按单个机器字跨外部 ABI 传递；可用类型为标量、指针/受管理引用与单字聚合，128 位向量与函数值须在调用边界显式转换。",
          ),
        )
      }
    }
    if !is_external_word_abi_type(ret_type) {
      raise SemanticError(
        meta_diagnostic(
          decl.meta, SE_SIGNATURE_ANNOTATION,
          "外部函数“" + decl.name + "”的返回类型为“" + type_text(ret_type) +
          "”，不能按单个机器字跨外部 ABI 返回；可用类型为标量、指针/受管理引用与单字聚合，128 位向量与函数值须在调用边界显式转换。",
        ),
      )
    }
  }
  match decl.body {
    None => match decl.kind {
      @ast.FunctionKind::Extern => ()
      _ => raise SemanticError(
        meta_diagnostic(
          decl.meta, SE_DECLARATION,
          "函数“" + decl.name + "”缺少函数体",
        ),
      )
    }
    Some(_) => match decl.kind {
      @ast.FunctionKind::Extern => raise SemanticError(
        meta_diagnostic(
          decl.meta, SE_SIGNATURE_ANNOTATION,
          "外部函数“" + decl.name + "”不能声明函数体",
        ),
      )
      _ => ()
    }
  }
  let raise_polymorphic = match decl.effect {
    Some(@ast.EffectSpec::RaisePolymorphic) => true
    _ => false
  }
  let constraints : Map[String, Array[NamedTypeId]] = Map([])
  for type_param in decl.type_params {
    let mapped_param = map_type_param_name(type_param.name)
    let trait_ids : Array[NamedTypeId] = []
    for constraint in type_param.constraints {
      match constraint.kind {
        @ast.TypeKind::Named(trait_name, constraint_alias, _) => match self.table.resolve_type(
          self.current_pkg, trait_name, constraint_alias,
        ) {
          Found(symbol) => if symbol.kind == TraitType {
            trait_ids.push(NamedTypeId::{
              pkg: symbol.pkg,
              name: symbol.name,
              display_name: symbol.display_name,
            })
          }
          _ => ()
        }
        _ => ()
      }
    }
    if trait_ids.length() > 0 {
      constraints[mapped_param] = trait_ids
    }
  }
  let errors = self.resolve_effect_spec(decl.effect, decl.meta)
  self.restore_type_params(saved_type_params)
  let func_type : FuncType = {
    params: param_types,
    ret: ret_type,
    errors: errors,
  }
  let info : FunctionInfo = {
    pkg: pkg,
    name: decl.name,
    func_type: func_type,
    param_types: param_types,
    param_specs: param_specs_of(decl.params),
    type_param_names: type_param_names,
    type_param_constraints: constraints,
    raise_polymorphic: raise_polymorphic,
    inferred_errors: [],
    intrinsic: decl.intrinsic,
    extern_name: decl.extern_name,
  }
  self.functions[full_key(pkg, decl.name)] = info
  self.result_functions[full_key(pkg, decl.name)] = func_type
  self.table.set_symbol_type(pkg, decl.name, Func(func_type))
  match (method_qualifier, method_receiver) {
    (Some(qualifier), Some(receiver_ty)) => {
      let method_name = name_parts[name_parts.length() - 1]
      // 源码用类型别名书写接收者时（`UninitializedArray`、`MutArrayView` 等），
      // 按声明书写的限定名再登记一份，使 `别名::方法` 形式的调用可解析。
      let identity_key = type_identity_key(receiver_ty) + "::" + method_name
      let written_key = qualifier + "::" + method_name
      let method_info : ImplMethodInfo = {
        trait_id: None,
        trait_arguments: [],
        symbol_key: full_key(pkg, decl.name),
        func_type: func_type,
        param_specs: param_specs_of(decl.params),
        type_params: type_param_names,
      }
      self.impl_methods[identity_key] = method_info
    }
    _ => ()
  }
  self.current_self_type = saved_self_type
}

///|
/// 取类型的稳定标识键，供实现方法表使用。
fn type_identity_key(ty : Type) -> String {
  match ty {
    Struct(id) | StructInst(id, _) => id.key()
    Enum(id) | EnumInst(id, _) => id.key()
    NamedError(id) | NamedErrorInst(id, _) => id.key()
    TraitObject(id) | TraitObjectInst(id, _) => id.key()
    Refined(id, _) => id.key()
    _ => impl_receiver_base(ty)
  }
}

///|
/// 把类型中的 trait 自身类型替换为具体类型。
fn substitute_self_type(ty : Type, concrete : Type) -> Type {
  match ty {
    GenericParam(name) => if name == "自身类型" {
      concrete
    } else {
      ty
    }
    Range(inner) => Range(substitute_self_type(inner, concrete))
    Refined(id, base) => Refined(id, substitute_self_type(base, concrete))
    StructInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(substitute_self_type(arg, concrete))
      }
      StructInst(id, mapped)
    }
    EnumInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(substitute_self_type(arg, concrete))
      }
      EnumInst(id, mapped)
    }
    TraitObjectInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(substitute_self_type(arg, concrete))
      }
      TraitObjectInst(id, mapped)
    }
    NamedErrorInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(substitute_self_type(arg, concrete))
      }
      NamedErrorInst(id, mapped)
    }
    Ref(inner) => Ref(substitute_self_type(inner, concrete))
    Array(elem) => Array(substitute_self_type(elem, concrete))
    FixedArray(elem) => FixedArray(substitute_self_type(elem, concrete))
    ArrayView(elem) => ArrayView(substitute_self_type(elem, concrete))
    ArrayViewMut(elem) => ArrayViewMut(substitute_self_type(elem, concrete))
    Map(key, value) => Map(
      substitute_self_type(key, concrete),
      substitute_self_type(value, concrete),
    )
    Option(inner) => Option(substitute_self_type(inner, concrete))
    Result(ok, err) => Result(
      substitute_self_type(ok, concrete),
      substitute_self_type(err, concrete),
    )
    Tuple(items) => {
      let result : Array[Type] = []
      for item in items {
        result.push(substitute_self_type(item, concrete))
      }
      Tuple(result)
    }
    Func(ft) => {
      let params : Array[Type] = []
      for param in ft.params {
        params.push(substitute_self_type(param, concrete))
      }
      let errors : Array[Type] = []
      for err in ft.errors {
        errors.push(substitute_self_type(err, concrete))
      }
      Func({
        params: params,
        ret: substitute_self_type(ft.ret, concrete),
        errors: errors,
      })
    }
    _ => ty
  }
}

///|
/// 登记特质声明及其方法签名。
fn Checker::register_trait_decl(
  self : Checker,
  pkg : String,
  decl : @ast.TraitDecl,
) -> Unit raise SemanticError {
  let saved_tp = self.current_type_params
  let saved_self = self.current_self_type
  let type_param_names = self.enter_type_params(decl.type_params)
  self.current_self_type = Some(GenericParam("自身类型"))
  let super_traits : Array[NamedTypeId] = []
  for super_trait in decl.super_traits {
    match super_trait.kind {
      @ast.TypeKind::Named(trait_name, alias, _) => match self.table.resolve_type(
        pkg, trait_name, alias,
      ) {
        Found(symbol) => if symbol.kind == TraitType {
          super_traits.push({
            pkg: symbol.pkg,
            name: symbol.name,
            display_name: symbol.display_name,
          })
        }
        _ => ()
      }
      _ => ()
    }
    let _ = self.resolve_type_expr(super_trait, false)
  }
  let methods : Array[TraitMethodInfo] = []
  for method in decl.methods {
    let param_types : Array[Type] = []
    for param in method.params {
      match param.type_expr {
        Some(type_expr) => param_types.push(
          self.resolve_type_expr(type_expr, false),
        )
        None => raise SemanticError(
          meta_diagnostic(
            param.meta, SE_SIGNATURE_ANNOTATION,
            "特质方法签名必须显式标注类型：参数“" + param.name + "”缺少类型标注",
          ),
        )
      }
    }
    let ret_type = match method.return_type {
      Some(type_expr) => self.resolve_type_expr(type_expr, false)
      None => Unit
    }
    let errors = self.resolve_effect_spec(method.effect, method.meta)
    let mapped_method_params : Array[String] = []
    for method_param in method.type_params {
      mapped_method_params.push(map_type_param_name(method_param.name))
    }
    methods.push({
      name: method.name,
      type_params: mapped_method_params,
      func_type: FuncType::{
        params: param_types,
        ret: ret_type,
        errors: errors,
      },
      param_specs: param_specs_of(method.params),
      intrinsic: None,
      extern_name: None,
    })
  }
  let id : NamedTypeId = {
    pkg: pkg,
    name: map_type_name(decl.name),
    display_name: decl.name,
  }
  self.traits[id.key()] = {
    id: id,
    methods: methods,
    type_params: type_param_names,
    super_traits: super_traits,
  }
  self.result_types[id.key()] = id
  self.current_self_type = saved_self
  self.restore_type_params(saved_tp)
}

///|
/// 解析实现声明的接收者类型；类型关联函数 `fn[A] T::f` 的接收者类型
/// 常省略类型实参，这里按声明类型参数补足，保持 Self 与接收者实例一致。
fn Checker::resolve_impl_for_type(
  self : Checker,
  for_type : @ast.TypeExpr,
  type_param_names : Array[String],
) -> Type raise SemanticError {
  match for_type.kind {
    // 特质缺省方法体以实现目标 `Self` 声明，自身类型保持抽象。
    @ast.TypeKind::Named("Self", None, []) => GenericParam("Self")
    @ast.TypeKind::Named(name, alias, args) if args.length() == 0 => {
      match resolve_builtin_generic(name) {
        Some(kind) => {
          let builtin_arity = builtin_generic_arity(kind)
          let resolved_args : Array[Type] = []
          for i in 0..<builtin_arity {
            if i < type_param_names.length() {
              resolved_args.push(GenericParam(type_param_names[i]))
            } else {
              resolved_args.push(self.fresh_var())
            }
          }
          return make_builtin_generic_type(kind, resolved_args)
        }
        None => ()
      }
      let resolution = self.table.resolve_type(self.current_pkg, name, alias)
      match resolution {
        Found(symbol) => {
          let id : NamedTypeId = {
            pkg: symbol.pkg,
            name: symbol.name,
            display_name: symbol.display_name,
          }
          let type_params = match symbol.kind {
            StructType => match self.structs.get(id.key()) {
              Some(info) => info.type_params
              None => []
            }
            EnumType | ErrorType => match self.enums.get(id.key()) {
              Some(info) => info.type_params
              None => []
            }
            _ => []
          }
          if type_params.length() > 0 {
            let resolved : Array[Type] = []
            for i in 0..<type_params.length() {
              if i < type_param_names.length() {
                resolved.push(GenericParam(type_param_names[i]))
              } else {
                resolved.push(self.fresh_var())
              }
            }
            self.named_type_with_args(symbol, resolved, false, for_type.meta)
          } else {
            self.resolve_type_expr(for_type, false)
          }
        }
        _ => self.resolve_type_expr(for_type, false)
      }
    }
    _ => self.resolve_type_expr(for_type, false)
  }
}

///|
/// 解析实现声明的自身类型，并返回省略实现目标时对应的特质信息。
/// `impl X with fn ...` 省略实现目标：X 为特质时是缺省方法体，自身类型保持抽象；
/// X 为类型时是本类型实现，自身类型即该类型。
fn Checker::resolve_impl_self_type(
  self : Checker,
  pkg : String,
  decl : @ast.ImplDecl,
  type_param_names : Array[String],
) -> (Type, CheckedTraitInfo?) raise SemanticError {
  // 省略实现目标的写法以实现目标 `Self` 标记；其余按声明目标解析。
  let omitted = match decl.for_type.kind {
    @ast.TypeKind::Named("Self", None, []) => true
    _ => false
  }
  if !omitted {
    return (self.resolve_impl_for_type(decl.for_type, type_param_names), None)
  }
  match decl.trait_type {
    Some(type_expr) => match type_expr.kind {
      @ast.TypeKind::Named(target_name, target_alias, target_args) =>
        match self.table.resolve_type(pkg, target_name, target_alias) {
          Found(symbol) => if symbol.kind == TraitType {
            let found_info = match self.traits.get(full_key(symbol.pkg, symbol.name)) {
              Some(found) => found
              None => abort(
                "内部错误：特质信息缺失（" + symbol.pkg + "::" + symbol.name +
                "，实现目标 " + target_name + "）"
              )
            }
            if target_args.length() == found_info.type_params.length() {
              (GenericParam("Self"), Some(found_info))
            } else {
              (
                self.resolve_impl_for_type(decl.for_type, type_param_names),
                None,
              )
            }
          } else {
            let resolved_args : Array[Type] = []
            for arg_expr in target_args {
              resolved_args.push(self.resolve_type_expr(arg_expr, false))
            }
            (
              self.named_type_with_args(symbol, resolved_args, false, type_expr.meta),
              None,
            )
          }
          _ => (self.resolve_impl_for_type(decl.for_type, type_param_names), None)
        }
      _ => (self.resolve_impl_for_type(decl.for_type, type_param_names), None)
    }
    None => (self.resolve_impl_for_type(decl.for_type, type_param_names), None)
  }
}

///|
/// 登记实现声明的方法签名并核对特质声明。
fn Checker::register_impl_decl(
  self : Checker,
  pkg : String,
  decl : @ast.ImplDecl,
) -> Unit raise SemanticError {
  let saved_tp = self.current_type_params
  let saved_self = self.current_self_type
  let impl_type_param_names = self.enter_type_params(decl.type_params)
  let (self_type, omitted_trait) = self.resolve_impl_self_type(
    pkg, decl, impl_type_param_names,
  )
  let omitted_marker = match decl.for_type.kind {
    @ast.TypeKind::Named("Self", None, []) => true
    _ => false
  }
  let omitted_inherent : Type? = if omitted_marker && omitted_trait is None {
    Some(self_type)
  } else {
    None
  }
  self.current_self_type = Some(self_type)
  let mut trait_info : CheckedTraitInfo? = omitted_trait
  let mut trait_args : Array[Type] = []
  if omitted_inherent is None {
  match decl.trait_type {
    None => ()
    Some(type_expr) => match type_expr.kind {
      @ast.TypeKind::Named(trait_name, surface_alias, trait_arg_exprs) => match self.table.resolve_type(
        pkg, trait_name, surface_alias,
      ) {
        Found(symbol) => match symbol.kind {
          // `E : Error` 约束内建错误类型，不按特质处理。
          ErrorType => ()
          TraitType => {
            let found_info = match self.traits.get(full_key(symbol.pkg, symbol.name)) {
              Some(found) => found
              None => abort(
                "内部错误：特质信息缺失（" + symbol.pkg + "::" + symbol.name +
                "，实现目标 " + trait_name + "）"
              )
            }
            let resolved_args : Array[Type] = []
            for arg_expr in trait_arg_exprs {
              resolved_args.push(self.resolve_type_expr(arg_expr, false))
            }
            if resolved_args.length() != found_info.type_params.length() {
              raise SemanticError(
                meta_diagnostic(
                  type_expr.meta, SE_ARGUMENT_COUNT,
                  "泛型特质“" + found_info.id.display_name + "”需要 " +
                  found_info.type_params.length().to_string() + " 个类型实参，实际为 " +
                  resolved_args.length().to_string() + " 个",
                ),
              )
            }
            trait_info = Some(found_info)
            trait_args = resolved_args
          }
          _ => raise SemanticError(
            meta_diagnostic(
              type_expr.meta, SE_TYPE_MISMATCH,
              "实现目标“" + trait_name + "”不属于特质类型",
            ),
          )
        }
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            type_expr.meta, SE_MEMBER_ERROR,
            "特质“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        _ => match resolve_builtin_scalar_type(trait_name) {
          // `E : Error` 这类约束约束内建错误类型，按已满足处理。
          Some(ErrorType) => ()
          _ => raise SemanticError(
            meta_diagnostic(
              type_expr.meta, SE_UNDEFINED_NAME,
              "未定义的特质：“" + trait_name + "”",
            ),
          )
        }
      }
      _ => raise SemanticError(
        meta_diagnostic(
          type_expr.meta, SE_TYPE_MISMATCH,
          "实现子句必须引用特质类型",
        ),
      )
    }
  }
  }
  let impl_lookup_key = type_identity_key(self_type)
  let impl_symbol_base = impl_receiver_base(self_type)
  let impl_constraints : Map[String, Array[NamedTypeId]] = Map([])
  // 特质缺省方法体的自身类型按该特质约束，方法体内可用父特质运算。
  match omitted_trait {
    Some(info) => impl_constraints["Self"] = [info.id]
    None => ()
  }
  for type_param in decl.type_params {
    let mapped_param = map_type_param_name(type_param.name)
    let trait_ids : Array[NamedTypeId] = []
    for constraint in type_param.constraints {
      match constraint.kind {
        @ast.TypeKind::Named(trait_name, constraint_alias, _) => match self.table.resolve_type(
          self.current_pkg, trait_name, constraint_alias,
        ) {
          Found(symbol) => if symbol.kind == TraitType || symbol.kind == ErrorType {
            trait_ids.push(NamedTypeId::{
              pkg: symbol.pkg,
              name: symbol.name,
              display_name: symbol.display_name,
            })
          }
          _ => if is_builtin_error_type_name(trait_name) {
            let error_id : NamedTypeId = {
              pkg: "moonbitlang/core/builtin",
              name: "Error",
              display_name: "Error",
            }
            trait_ids.push(error_id)
          }
        }
        _ => ()
      }
    }
    if trait_ids.length() > 0 {
      impl_constraints[mapped_param] = trait_ids
    }
  }
  let impl_method_infos : Array[TraitMethodInfo] = []
  match trait_info {
    Some(info) => {
      self.trait_impls[info.id.key() + "::" + impl_lookup_key] = true
    }
    None => ()
  }
  for method in decl.methods {
    let method_type_param_names = self.enter_extra_type_params(method.type_params)
    let method_constraints : Map[String, Array[NamedTypeId]] = Map([])
    for key in impl_constraints.keys() {
      match impl_constraints.get(key) {
        Some(items) => method_constraints[key] = items
        None => ()
      }
    }
    for type_param in method.type_params {
      let mapped_param = map_type_param_name(type_param.name)
      let trait_ids : Array[NamedTypeId] = []
      for constraint in type_param.constraints {
        match constraint.kind {
          @ast.TypeKind::Named(trait_name, constraint_alias, _) => match self.table.resolve_type(
            self.current_pkg, trait_name, constraint_alias,
          ) {
            Found(symbol) => if symbol.kind == TraitType {
              trait_ids.push(NamedTypeId::{
                pkg: symbol.pkg,
                name: symbol.name,
                display_name: symbol.display_name,
              })
            }
            _ => ()
          }
          _ => ()
        }
      }
      if trait_ids.length() > 0 {
        method_constraints[mapped_param] = trait_ids
      }
    }
    let all_type_param_names : Array[String] = []
    for name in impl_type_param_names {
      all_type_param_names.push(name)
    }
    for name in method_type_param_names {
      all_type_param_names.push(name)
    }
    let mut expected_opt : FuncType? = None
    match trait_info {
      Some(info) => {
        let mut declared : TraitMethodInfo? = None
        for trait_method in info.methods {
          if trait_method.name == method.name {
            declared = Some(trait_method)
          }
        }
        match declared {
          None => raise SemanticError(
            meta_diagnostic(
              method.meta, SE_MEMBER_ERROR,
              "特质“" + info.id.display_name + "”没有方法“" + method.name + "”",
            ),
          )
          Some(trait_method) => {
            let mapping = build_type_mapping(info.type_params, trait_args)
            let mapped_params : Array[Type] = []
            for param_ty in trait_method.func_type.params {
              mapped_params.push(
                substitute_self_type(
                  self.instantiate_generic_type(param_ty, mapping), self_type,
                ),
              )
            }
            let mapped_ret = substitute_self_type(
              self.instantiate_generic_type(trait_method.func_type.ret, mapping),
              self_type,
            )
            let mapped_errors : Array[Type] = []
            for error_ty in trait_method.func_type.errors {
              mapped_errors.push(
                substitute_self_type(
                  self.instantiate_generic_type(error_ty, mapping), self_type,
                ),
              )
            }
            expected_opt = Some(FuncType::{
              params: mapped_params,
              ret: mapped_ret,
              errors: mapped_errors,
            })
          }
        }
      }
      None => ()
    }
    let param_types : Array[Type] = []
    for index in 0..<method.params.length() {
      let param = method.params[index]
      let type_expr = match param.type_expr {
        Some(te) if te.kind == @ast.TypeKind::Infer => None
        Some(te) => Some(te)
        None => None
      }
      match type_expr {
        Some(type_expr) => param_types.push(
          self.resolve_type_expr(type_expr, false),
        )
        None => match expected_opt {
          Some(expected) if index < expected.params.length() => {
            // 形参省略类型标注时按特质签名补齐，并把类型写回语法树，
            // 使降级按同一份签名生成参数类型。
            let filled = expected.params[index]
            match @sem.semantic_type_to_ast(filled, param.meta) {
              Some(te) => method.params[index] = { ..param, type_expr: Some(te) }
              None => ()
            }
            param_types.push(filled)
          }
          _ => if index == 0 && trait_info is None {
            param_types.push(self_type)
          } else {
            raise SemanticError(
              meta_diagnostic(
                param.meta, SE_SIGNATURE_ANNOTATION,
                "实现方法签名必须显式标注类型：参数“" + param.name + "”缺少类型标注",
              ),
            )
          }
        }
      }
    }
    let ret_type = match method.return_type {
      Some(type_expr) => self.resolve_type_expr(type_expr, false)
      None => match expected_opt {
        Some(expected) => expected.ret
        None => self.fresh_var()
      }
    }
    let errors = match method.effect {
      Some(_) => self.resolve_effect_spec(method.effect, method.meta)
      None => match expected_opt {
        Some(expected) => expected.errors
        None => []
      }
    }
    let func_type = FuncType::{
      params: param_types,
      ret: ret_type,
      errors: errors,
    }
    match expected_opt {
      Some(expected) => if !func_type_matches(func_type, expected) {
        match trait_info {
          Some(info) => raise SemanticError(
            meta_diagnostic(
              method.meta, SE_TYPE_MISMATCH,
              "实现方法“" + method.name + "”的签名与特质“" +
              info.id.display_name + "”中的声明不一致",
            ),
          )
          None => ()
        }
      }
      None => ()
    }
    let synthetic_name = "#impl:" + impl_symbol_base + "::" + method.name
    // 内建别名（`UninitializedArray` 与 `FixedArray`）在语义层解析为同一类型，
    // 接收者基名相同；限定调用按声明书写的名字查找，因此按书写名登记，
    // 不按解析后的基名覆盖同名的其它别名条目。
    let written_base = impl_type_expr_base(decl.for_type)
    let method_key = if written_base.length() > 0 && written_base != impl_lookup_key {
      written_base + "::" + method.name
    } else {
      impl_lookup_key + "::" + method.name
    }
    let method_info : ImplMethodInfo = {
      trait_id: match trait_info {
        Some(info) => Some(info.id)
        None => None
      },
      trait_arguments: trait_args,
      symbol_key: full_key(pkg, synthetic_name),
      func_type: func_type,
      param_specs: param_specs_of(method.params),
      type_params: all_type_param_names,
    }
    self.impl_methods[method_key] = method_info
    // 按解析基名也登记一份，使按值接收者的方法调用（`Iter[T]::collect` 之外的方法调用）
    // 同样可查；若该键已被其它内建别名占用则不覆盖。
    if method_key != impl_lookup_key + "::" + method.name {
      let resolved_key = impl_lookup_key + "::" + method.name
      match self.impl_methods.get(resolved_key) {
        Some(_) => ()
        None => self.impl_methods[resolved_key] = method_info
      }
    }
    impl_method_infos.push({
      name: method.name,
      type_params: method_type_param_names,
      func_type: func_type,
      param_specs: param_specs_of(method.params),
      intrinsic: method.intrinsic,
      extern_name: method.extern_name,
    })
    let info : FunctionInfo = {
      pkg: pkg,
      name: synthetic_name,
      func_type: func_type,
      param_types: param_types,
      param_specs: param_specs_of(method.params),
      type_param_names: all_type_param_names,
      type_param_constraints: method_constraints,
      raise_polymorphic: false,
      inferred_errors: [],
      intrinsic: method.intrinsic,
      extern_name: method.extern_name,
    }
    self.functions[full_key(pkg, synthetic_name)] = info
    self.restore_type_params(self.type_params_with(impl_type_param_names))
  }
  self.checked_impls.push({
    pkg: pkg,
    trait_id: match trait_info {
      Some(info) => Some(info.id)
      None => None
    },
    type_params: impl_type_param_names,
    trait_args: trait_args,
    for_type: self_type,
    methods: impl_method_infos,
  })
  self.current_self_type = saved_self
  self.restore_type_params(saved_tp)
}

///|
/// 比较两个函数类型是否一致，在类型变量统一前按结构比较，任一方向均适用。
fn func_type_matches(actual : FuncType, expected : FuncType) -> Bool {
  if actual.params.length() != expected.params.length() {
    false
  } else if actual.errors.length() != expected.errors.length() {
    false
  } else {
    let mut same = type_equal(actual.ret, expected.ret)
    for i in 0..<actual.params.length() {
      if !type_equal(actual.params[i], expected.params[i]) {
        same = false
      }
    }
    for i in 0..<actual.errors.length() {
      if !type_equal(actual.errors[i], expected.errors[i]) {
        same = false
      }
    }
    same
  }
}

///|
/// 外部函数 ABI 允许按单个机器字传递或返回的类型：标量、裸指针、
/// 受管理引用与单字聚合。128 位向量占两个字，函数值须转换为回调 ABI，
/// 泛型参数在具体化前无法确定外部表示，均在声明阶段拒绝。
fn is_external_word_abi_type(ty : Type) -> Bool {
  match ty {
    V128 | Func(_) | GenericParam(_) => false
    Range(inner) => is_external_word_abi_type(inner)
    Refined(_, base) => is_external_word_abi_type(base)
    _ => true
  }
}
