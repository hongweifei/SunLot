// SunLot 语义层 · 职责：方法调用分派、成员访问与字段可见性检查。

///|
/// 检查特质默认方法在具体类型上的调用。
fn Checker::check_trait_default_method_call(
  self : Checker,
  receiver : @ast.Expr,
  receiver_info : ExprInfo,
  method_name : String,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
) -> ExprInfo? raise SemanticError {
  let receiver_ty = self.subst.apply(receiver_info.ty)
  let receiver_key = type_identity_key(receiver_ty)
  for trait_key in self.traits.keys() {
    let info = match self.traits.get(trait_key) {
      Some(found) => found
      None => continue
    }
    let impl_key = info.id.key() + "::" + receiver_key
    if self.trait_impls.get(impl_key) is None {
      continue
    }
    let mut found : TraitMethodInfo? = None
    for method in info.methods {
      if method.name == method_name {
        found = Some(method)
      }
    }
    let method = match found {
      Some(found) => found
      None => continue
    }
    let all_args : Array[@ast.Expr] = [receiver]
    for arg in args {
      all_args.push(arg)
    }
    let all_labels : Array[String?] = [None]
    for label in labels {
      all_labels.push(label)
    }
    let param_types : Array[Type] = []
    for param_ty in method.func_type.params {
      param_types.push(substitute_self_type(param_ty, receiver_ty))
    }
    let instantiated = FuncType::{
      params: param_types,
      ret: substitute_self_type(method.func_type.ret, receiver_ty),
      errors: method.func_type.errors,
    }
    let result = self.check_function_call(
      instantiated, all_args, all_labels, None, [], meta,
    )
    let trait_method_key = info.id.key() + "::" + method_name
    self.record_call_resolution({
      callee_symbol_key: trait_method_key,
      callee_display_name: info.id.display_name + "·" + method_name,
      is_builtin: false,
      type_arguments: [],
      trait_dispatch: true,
      trait_id: Some(info.id),
      trait_method_name: Some(method_name),
      impl_target: None,
    })
    let combined_effects = merge_effects(receiver_info.effects, result.effects)
    return Some({ ty: result.ty, effects: combined_effects })
  }
  None
}

///|
/// 检查方法调用：先查实现方法表，再查内建类型的方法与特质对象方法。
fn Checker::check_method_call(
  self : Checker,
  receiver : @ast.Expr,
  method_name : String,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let receiver_info = self.check_expr(receiver, None)
  // &Trait 接收者按特质对象方法派发（引用不改变方法集合）。
  let receiver_ty = match self.subst.apply(receiver_info.ty) {
    Ref(inner) => match self.subst.apply(inner) {
      TraitObject(_) | TraitObjectInst(_, _) as found => found
      _ => self.subst.apply(receiver_info.ty)
    }
    found => found
  }
  let receiver_key = type_identity_key(receiver_ty)
  match self.impl_methods.get(receiver_key + "::" + method_name) {
    Some(impl_info) => {
      let all_args : Array[@ast.Expr] = [receiver]
      for arg in args {
        all_args.push(arg)
      }
      let all_labels : Array[String?] = [None]
      for label in labels {
        all_labels.push(label)
      }
      let mut func_type = impl_info.func_type
      let call_type_arguments = impl_info.trait_arguments
      if impl_info.type_params.length() > 0 {
        let type_args : Array[Type] = match self.pending_type_args {
          Some(explicit) => {
            self.pending_type_args = None
            if explicit.length() != impl_info.type_params.length() {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "泛型方法“" + method_name + "”需要 " +
                  impl_info.type_params.length().to_string() +
                  " 个类型实参，实际为 " + explicit.length().to_string() + " 个",
                ),
              )
            }
            explicit
          }
          None => self.fresh_type_args(impl_info.type_params.length())
        }
        let mapping = build_type_mapping(impl_info.type_params, type_args)
        let mapped_params : Array[Type] = []
        for param_ty in func_type.params {
          mapped_params.push(self.instantiate_generic_type(param_ty, mapping))
        }
        func_type = FuncType::{
          params: mapped_params,
          ret: self.instantiate_generic_type(func_type.ret, mapping),
          errors: instantiate_type_array(self, func_type.errors, mapping),
        }
        for ty in type_args {
          call_type_arguments.push(self.subst.apply(ty))
        }
      }
      let result = self.check_function_call(
        func_type, all_args, all_labels, Some(impl_info.param_specs), [], meta,
      )
      self.record_call_resolution({
        callee_symbol_key: impl_info.symbol_key,
        callee_display_name: method_name,
        is_builtin: false,
        type_arguments: call_type_arguments,
        trait_dispatch: impl_info.trait_id is Some(_),
        trait_id: impl_info.trait_id,
        trait_method_name: Some(method_name),
        impl_target: Some(impl_info.symbol_key),
      })
      self.record_field_resolution({
        owner_type_id: named_type_id_of_type(receiver_ty),
        owner_kind: FieldOwnerMethod,
        field_name: method_name,
        field_type: Some(self.subst.apply(impl_info.func_type.ret)),
        mutable: false,
        method_target: Some(impl_info.symbol_key),
      })
      return result
    }
    None => ()
  }
  match receiver_ty {
    Struct(id) | StructInst(id, _) => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录信息缺失")
      }
      let type_args : Array[Type] = match receiver_ty {
        StructInst(_, actual) => actual
        _ => []
      }
      let fields = self.instantiate_struct_fields(info, type_args)
      match find_field_info(fields, method_name) {
        Some(field) => {
          self.check_field_access_visibility(info, field, meta)
          let field_ty = self.subst.apply(field.ty)
          match field_ty {
            Func(func_type) => {
              let result = self.check_function_call(
                func_type, args, labels, None, [], meta,
              )
              self.record_call_resolution({
                callee_symbol_key: "",
                callee_display_name: id.display_name + "·" + method_name,
                is_builtin: false,
                type_arguments: [],
                trait_dispatch: false,
                trait_id: None,
                trait_method_name: Some(method_name),
                impl_target: None,
              })
              self.record_field_resolution({
                owner_type_id: Some(id),
                owner_kind: FieldOwnerRecord,
                field_name: method_name,
                field_type: Some(field_ty),
                mutable: field.mutable,
                method_target: None,
              })
              let effects = merge_effects(receiver_info.effects, result.effects)
              return { ty: result.ty, effects: effects }
            }
            _ => ()
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  match receiver_ty {
    GenericParam(param_name) => {
      let constraints : Array[NamedTypeId] = match self.functions.get(
        self.current_function_symbol,
      ) {
        Some(info) => match info.type_param_constraints.get(param_name) {
          Some(items) => items
          None => []
        }
        None => []
      }
      for trait_id in constraints {
        match self.traits.get(trait_id.key()) {
          Some(trait_info) => {
            let mut found : TraitMethodInfo? = None
            for method in trait_info.methods {
              if method.name == method_name {
                found = Some(method)
              }
            }
            match found {
              Some(method) => {
                let all_args : Array[@ast.Expr] = [receiver]
                for arg in args {
                  all_args.push(arg)
                }
                let all_labels : Array[String?] = [None]
                for label in labels {
                  all_labels.push(label)
                }
                let param_types : Array[Type] = []
                for param_ty in method.func_type.params {
                  param_types.push(substitute_self_type(param_ty, receiver_ty))
                }
                let instantiated = FuncType::{
                  params: param_types,
                  ret: substitute_self_type(method.func_type.ret, receiver_ty),
                  errors: method.func_type.errors,
                }
                let result = self.check_function_call(
                  instantiated, all_args, all_labels, None, [], meta,
                )
                let trait_method_key = trait_id.key() + "::" + method_name
                self.record_call_resolution({
                  callee_symbol_key: trait_method_key,
                  callee_display_name: trait_id.display_name + "·" +
                  method_name,
                  is_builtin: false,
                  type_arguments: [],
                  trait_dispatch: true,
                  trait_id: Some(trait_id),
                  trait_method_name: Some(method_name),
                  impl_target: None,
                })
                self.record_field_resolution({
                  owner_type_id: Some(trait_id),
                  owner_kind: FieldOwnerMethod,
                  field_name: method_name,
                  field_type: Some(self.subst.apply(instantiated.ret)),
                  mutable: false,
                  method_target: Some(trait_method_key),
                })
                return result
              }
              None => ()
            }
          }
          None => ()
        }
      }
    }
    _ => ()
  }
  let scalar_method : (String, Type)? = match receiver_ty {
    Text | StringView | Bytes | BytesView | Char | Bool | Byte |
    Int(_) | Float(_) =>
      match method_name {
        "to_string" => Some(("to_string", Text))
        "hash" => Some(("hash", signed_int(Bits32)))
        "equal" => Some(("equal", Bool))
        "compare" => Some(("compare", signed_int(Bits32)))
        "unsafe_to_char" => match receiver_ty {
          Int(_) | Byte => Some(("unsafe_to_char", Char))
          _ => None
        }
        "to_char" => match receiver_ty {
          Byte => Some(("to_char", Char))
          _ => None
        }
        _ => None
      }
    _ => None
  }
  match scalar_method {
    Some((name, result_ty)) => {
      let mut effects = receiver_info.effects
      if name == "equal" || name == "compare" {
        if args.length() != 1 {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_ARGUMENT_COUNT,
              "标量方法“" + name + "”需要且仅需要一个实参",
            ),
          )
        }
        let arg_info = self.check_expr(args[0], Some(receiver_ty))
        effects = merge_effects(effects, arg_info.effects)
      } else if args.length() != 0 {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "标量方法“" + name + "”不接受实参",
          ),
        )
      }
      self.record_call_resolution({
        callee_symbol_key: name,
        callee_display_name: name,
        is_builtin: true,
        type_arguments: [],
        trait_dispatch: false,
        trait_id: None,
        trait_method_name: Some(name),
        impl_target: None,
      })
      return { ty: result_ty, effects }
    }
    None => ()
  }
  match receiver_ty {
    TraitObject(id) | TraitObjectInst(id, _) => match self.traits.get(id.key()) {
      Some(trait_info) => {
        let mut found : TraitMethodInfo? = None
        for method in trait_info.methods {
          if method.name == method_name {
            found = Some(method)
          }
        }
        match found {
          Some(method) => {
            let all_args : Array[@ast.Expr] = [receiver]
            for arg in args {
              all_args.push(arg)
            }
            let type_args : Array[Type] = match receiver_ty {
              TraitObjectInst(_, actual_args) => actual_args
              _ => []
            }
            let mapping = build_type_mapping(trait_info.type_params, type_args)
            let param_types : Array[Type] = []
            for param_ty in method.func_type.params {
              param_types.push(
                self.instantiate_generic_type(param_ty, mapping),
              )
            }
            let instantiated = FuncType::{
              params: param_types,
              ret: self.instantiate_generic_type(method.func_type.ret, mapping),
              errors: instantiate_type_array(self, method.func_type.errors, mapping),
            }
            let all_labels : Array[String?] = [None]
            for label in labels {
              all_labels.push(label)
            }
            let result = self.check_function_call(
              instantiated, all_args, all_labels, None, [], meta,
            )
            let trait_method_key = id.key() + "::" + method_name
            self.record_call_resolution({
              callee_symbol_key: trait_method_key,
              callee_display_name: id.display_name + "·" + method_name,
              is_builtin: false,
              type_arguments: type_args,
              trait_dispatch: true,
              trait_id: Some(id),
              trait_method_name: Some(method_name),
              impl_target: None,
            })
            self.record_field_resolution({
              owner_type_id: Some(id),
              owner_kind: FieldOwnerMethod,
              field_name: method_name,
              field_type: Some(self.subst.apply(instantiated.ret)),
              mutable: false,
              method_target: Some(trait_method_key),
            })
            return result
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "特质“" + id.display_name + "”没有方法“" + method_name + "”",
            ),
          )
        }
      }
      None => abort("内部错误：特质信息缺失（" + id.key() + "）")
    }
    _ => ()
  }
  let category : String? = match receiver_ty {
    Array(_) => Some("表")
    FixedArray(_) => Some("定长表")
    ArrayView(_) => Some("表视图")
    ArrayViewMut(_) => Some("可变表视图")
    Text => Some("文本")
    StringView => Some("文本视图")
    Bytes => Some("字节串")
    BytesView => Some("字节视图")
    Int(_) | Byte => Some("整数")
    Float(_) => Some("数值")
    _ => None
  }
  match category {
    Some(name) => match resolve_builtin_method(name, method_name) {
      Some(func_kind) => {
        let all_args : Array[@ast.Expr] = [receiver]
        for arg in args {
          all_args.push(arg)
        }
        let result = self.check_builtin_call(
          func_kind, builtin_function_rule_name(func_kind), all_args, meta,
          expected,
        )
        self.record_field_resolution({
          owner_type_id: None,
          owner_kind: FieldOwnerMethod,
          field_name: method_name,
          field_type: Some(result.ty),
          mutable: false,
          method_target: Some(builtin_function_rule_name(func_kind)),
        })
        result
      }
      None => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNSUPPORTED,
          "当前版本尚未支持方法调用“" + type_text(receiver_ty) + "·" +
          method_name + "”（trait 方法尚未支持）",
        ),
      )
    }
    None => match receiver_ty {
      TraitObject(_) => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNSUPPORTED,
          "当前版本尚未支持 trait 方法调用“" + method_name + "”",
        ),
      )
      _ => match self.check_trait_default_method_call(
        receiver, receiver_info, method_name, args, labels, meta,
      ) {
        Some(result) => return result
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNSUPPORTED,
            "当前版本尚未支持方法调用“" + type_text(receiver_ty) + "·" +
            method_name + "”（trait 方法尚未支持）",
          ),
        )
      }
    }
  }
}

///|
/// 检查成员访问表达式：包限定成员、枚举案例值、引用字段或记录字段。
fn Checker::check_member(
  self : Checker,
  member_expr : @ast.MemberExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  match member_expr.object.kind {
    @ast.ExprKind::PackageRef(surface_alias) => {
      let target = match self.table.resolve_package_alias(self.current_pkg, surface_alias) {
        Some(found) => found
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "未定义的包别名：“" + surface_alias + "”",
          ),
        )
      }
      let actual = self.table.resolve_member_target(
        self.current_pkg, surface_alias, member_expr.member_name,
      )
      match self.table.resolve_in_package(target, actual, self.current_pkg) {
        Found(symbol) => self.check_value_symbol(symbol, meta)
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "包“" + surface_alias + "”中的成员“" + member_expr.member_name + "”对当前包不可见",
          ),
        )
        NotAType(symbol) => self.check_value_symbol(symbol, meta)
        NotFound => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "包“" + surface_alias + "”中未定义成员“" + member_expr.member_name + "”",
          ),
        )
      }
    }
    @ast.ExprKind::Var(qualifier) => if !self.name_is_value(qualifier) {
      match self.table.resolve_package_alias(self.current_pkg, qualifier) {
        Some(target) => {
          let actual = self.table.resolve_member_target(
            self.current_pkg, qualifier, member_expr.member_name,
          )
          match self.table.resolve_in_package(target, actual, self.current_pkg) {
            Found(symbol) => self.check_value_symbol(symbol, meta)
            Invisible(symbol) => raise SemanticError(
              meta_diagnostic(
                meta, SE_MEMBER_ERROR,
                "包“" + qualifier + "”中的成员“" + member_expr.member_name +
                "”对当前包不可见",
              ),
            )
            NotAType(symbol) => self.check_value_symbol(symbol, meta)
            NotFound => raise SemanticError(
              meta_diagnostic(
                meta, SE_UNDEFINED_NAME,
                "包“" + qualifier + "”中未定义成员“" + member_expr.member_name + "”",
              ),
            )
          }
        }
        None => match self.table.resolve_type(self.current_pkg, qualifier, None) {
          Found(type_symbol) => match type_symbol.kind {
            EnumType | ErrorType => match self.table.resolve_constructor(
              self.current_pkg, member_expr.member_name, Some(qualifier),
            ) {
              Found(ctor) => self.constructor_value_type(ctor, meta)
              Invisible(ctor) => raise SemanticError(
                meta_diagnostic(
                  meta, SE_MEMBER_ERROR,
                  "构造子“" + ctor.display_name + "”在当前包不可见",
                ),
              )
              NotFound | QualifierNotFound => raise SemanticError(
                meta_diagnostic(
                  meta, SE_UNDEFINED_NAME,
                  "类型“" + type_symbol.display_name + "”没有构造子“" +
                  member_expr.member_name + "”",
                ),
              )
            }
            _ => self.check_field_access(member_expr, meta)
          }
          Invisible(symbol) => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "类型“" + symbol.display_name + "”在当前包不可见",
            ),
          )
          _ => self.check_field_access(member_expr, meta)
        }
      }
    } else {
      self.check_field_access(member_expr, meta)
    }
    _ => self.check_field_access(member_expr, meta)
  }
}

///|
/// 检查字段访问可见性。
fn Checker::check_field_access_visibility(
  self : Checker,
  info : StructInfo,
  field : FieldInfo,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  if info.id.pkg != self.current_pkg {
    match field.visibility {
      @ast.Visibility::Private => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "字段“" + field.name + "”在当前包不可见",
        ),
      )
      _ => ()
    }
  }
}

///|
/// 检查记录字段读取与引用 val 字段读取。
fn Checker::check_field_access(
  self : Checker,
  member_expr : @ast.MemberExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let object_info = self.check_expr(member_expr.object, None)
  let object_ty = self.strip_refined(object_info.ty)
  match object_ty {
    Type::Any => {
      self.record_field_resolution({
        owner_type_id: None,
        owner_kind: FieldOwnerBuiltin,
        field_name: member_expr.member_name,
        field_type: Some(Type::Any),
        mutable: true,
        method_target: None,
      })
      return { ty: Type::Any, effects: object_info.effects }
    }
    ErrorType => match member_expr.member_name {
      "代码" | "说明" => {
        self.record_field_resolution({
          owner_type_id: None,
          owner_kind: FieldOwnerError,
          field_name: member_expr.member_name,
          field_type: Some(Text),
          mutable: false,
          method_target: None,
        })
        { ty: Text, effects: object_info.effects }
      }
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "错误值只有字段“代码”与“说明”，不存在字段“" +
          member_expr.member_name + "”",
        ),
      )
    }
    NamedError(id) | NamedErrorInst(id, _) => match member_expr.member_name {
      "代码" | "说明" => {
        self.record_field_resolution({
          owner_type_id: Some(id),
          owner_kind: FieldOwnerError,
          field_name: member_expr.member_name,
          field_type: Some(Text),
          mutable: false,
          method_target: None,
        })
        { ty: Text, effects: object_info.effects }
      }
      _ => {
        let info = match self.enums.get(id.key()) {
          Some(found) => found
          None => abort("内部错误：错误类型信息缺失")
        }
        let type_args : Array[Type] = match object_ty {
          NamedErrorInst(_, args) => args
          _ => []
        }
        let payload_fields = self.instantiate_variant_payload_field(info, type_args)
        match find_field_info(payload_fields, member_expr.member_name) {
          Some(field) => {
            let field_ty = self.subst.apply(field.ty)
            self.record_field_resolution({
              owner_type_id: Some(id),
              owner_kind: FieldOwnerError,
              field_name: field.name,
              field_type: Some(field_ty),
              mutable: field.mutable,
              method_target: None,
            })
            { ty: field_ty, effects: object_info.effects }
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "错误类型“" + id.display_name + "”不存在字段“" +
              member_expr.member_name + "”",
            ),
          )
        }
      }
    }
    Enum(id) | EnumInst(id, _) => match member_expr.member_name {
      "枚举名" => {
        self.record_field_resolution({
          owner_type_id: Some(id),
          owner_kind: FieldOwnerEnum,
          field_name: member_expr.member_name,
          field_type: Some(Text),
          mutable: false,
          method_target: None,
        })
        { ty: Text, effects: object_info.effects }
      }
      "枚举序" => {
        self.record_field_resolution({
          owner_type_id: Some(id),
          owner_kind: FieldOwnerEnum,
          field_name: member_expr.member_name,
          field_type: Some(signed_int(Bits32)),
          mutable: false,
          method_target: None,
        })
        { ty: signed_int(Bits32), effects: object_info.effects }
      }
      _ => {
        let info = match self.enums.get(id.key()) {
          Some(found) => found
          None => abort("内部错误：枚举信息缺失")
        }
        let type_args : Array[Type] = match object_ty {
          EnumInst(_, args) => args
          _ => []
        }
        let payload_fields = self.instantiate_variant_payload_field(info, type_args)
        match find_field_info(payload_fields, member_expr.member_name) {
          Some(field) => {
            let field_ty = self.subst.apply(field.ty)
            self.record_field_resolution({
              owner_type_id: Some(id),
              owner_kind: FieldOwnerEnum,
              field_name: field.name,
              field_type: Some(field_ty),
              mutable: field.mutable,
              method_target: None,
            })
            { ty: field_ty, effects: object_info.effects }
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "枚举“" + id.display_name + "”不存在字段“" +
              member_expr.member_name + "”",
            ),
          )
        }
      }
    }
    Ref(inner) => if member_expr.member_name == "val" {
      let field_ty = self.subst.apply(inner)
      self.record_field_resolution({
        owner_type_id: None,
        owner_kind: FieldOwnerRef,
        field_name: "val",
        field_type: Some(field_ty),
        mutable: true,
        method_target: None,
      })
      { ty: field_ty, effects: object_info.effects }
    } else {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "引用类型只有字段“val”，不存在字段“" + member_expr.member_name + "”",
        ),
      )
    }
    Struct(id) | StructInst(id, _) => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录信息缺失")
      }
      let type_args : Array[Type] = match object_ty {
        StructInst(_, args) => args
        _ => []
      }
      let fields = self.instantiate_struct_fields(info, type_args)
      match find_field_info(fields, member_expr.member_name) {
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "记录“" + id.display_name + "”没有字段“" + member_expr.member_name + "”",
          ),
        )
        Some(field) => {
          self.check_field_access_visibility(info, field, meta)
          let field_ty = self.subst.apply(field.ty)
          self.record_field_resolution({
            owner_type_id: Some(id),
            owner_kind: FieldOwnerRecord,
            field_name: field.name,
            field_type: Some(field_ty),
            mutable: field.mutable,
            method_target: None,
          })
          { ty: field_ty, effects: object_info.effects }
        }
      }
    }
    TypeVar(_) => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "无法确定字段访问对象的类型，实际类型为“" + type_text(object_ty) + "”",
      ),
    )
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "类型“" + type_text(object_ty) + "”不存在字段“" + member_expr.member_name + "”",
      ),
    )
  }
}
