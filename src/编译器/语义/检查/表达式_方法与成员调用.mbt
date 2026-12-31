///|
/// 方法与成员调用检查：特质限定调用、包类型方法调用与成员调用。


fn Checker::check_trait_qualified_method_call(
  self : Checker,
  trait_symbol : Symbol,
  method_name : String,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let id = NamedTypeId::{
    pkg: trait_symbol.pkg,
    name: trait_symbol.name,
    display_name: trait_symbol.display_name,
  }
  let trait_info = match self.traits.get(id.key()) {
    Some(found) => found
    None => abort("内部错误：特质信息缺失（" + id.key() + "）")
  }
  let mut found_method : TraitMethodInfo? = None
  for method in trait_info.methods {
    if method.name == method_name {
      found_method = Some(method)
    }
  }
  let method = match found_method {
    Some(found) => found
    None => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "特质“" + trait_symbol.display_name + "”没有方法“" + method_name + "”",
      ),
    )
  }
  let self_var = self.fresh_var()
  let param_types : Array[Type] = []
  for param_ty in method.func_type.params {
    param_types.push(substitute_self_type(param_ty, self_var))
  }
  let ret_ty = substitute_self_type(method.func_type.ret, self_var)
  let errors : Array[Type] = []
  for err in method.func_type.errors {
    errors.push(substitute_self_type(err, self_var))
  }
  let instantiated = FuncType::{
    params: param_types,
    ret: ret_ty,
    errors: errors,
  }
  let result = self.check_function_call(
    instantiated, call.args, call.arg_labels, None, [], meta,
  )
  let concrete = self.subst.apply(self_var)
  if !self.trait_constraint_satisfied(concrete, id) {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "类型“" + type_text(concrete) + "”未实现特质“" +
        trait_symbol.display_name + "”",
      ),
    )
  }
  self.record_call_resolution({
    callee_symbol_key: id.key() + "::" + method_name,
    callee_display_name: trait_symbol.display_name + "·" + method_name,
    is_builtin: false,
    type_arguments: [],
    trait_dispatch: true,
    trait_id: Some(id),
    trait_method_name: Some(method_name),
    impl_target: None,
  })
  result
}

///|
/// 降低以当前泛型类型参数限定、由 trait 约束提供的方法调用，例如 `A::from_json(...)`。
fn Checker::check_type_param_method_call(
  self : Checker,
  qualifier : String,
  method_name : String,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo? raise SemanticError {
  let mapped_param = map_type_param_name(qualifier)
  if self.current_type_params.get(mapped_param) is None {
    return None
  }
  let constraints : Array[NamedTypeId] = match self.functions.get(
    self.current_function_symbol,
  ) {
    Some(info) => match info.type_param_constraints.get(mapped_param) {
      Some(items) => items
      None => []
    }
    None => []
  }
  let receiver_ty = Type::GenericParam(mapped_param)
  for trait_id in constraints {
    match self.traits.get(trait_id.key()) {
      Some(trait_info) => {
        let mut found_method : TraitMethodInfo? = None
        for method in trait_info.methods {
          if method.name == method_name {
            found_method = Some(method)
          }
        }
        match found_method {
          Some(method) => {
            let param_types : Array[Type] = []
            for param_ty in method.func_type.params {
              param_types.push(substitute_self_type(param_ty, receiver_ty))
            }
            let ret_ty = substitute_self_type(method.func_type.ret, receiver_ty)
            let errors : Array[Type] = []
            for err in method.func_type.errors {
              errors.push(substitute_self_type(err, receiver_ty))
            }
            let instantiated = FuncType::{
              params: param_types,
              ret: ret_ty,
              errors: errors,
            }
            match expected {
              Some(expected_ty) => ignore(
                self.subst.unify(self.subst.apply(ret_ty), expected_ty),
              )
              None => ()
            }
            let result = self.check_function_call(
              instantiated, call.args, call.arg_labels, None, [], meta,
            )
            let trait_method_key = trait_id.key() + "::" + method_name
            self.record_call_resolution({
              callee_symbol_key: trait_method_key,
              callee_display_name: trait_id.display_name + "·" + method_name,
              is_builtin: false,
              type_arguments: [],
              trait_dispatch: true,
              trait_id: Some(trait_id),
              trait_method_name: Some(method_name),
              impl_target: None,
            })
            return Some(result)
          }
          None => ()
        }
      }
      None => ()
    }
  }
  None
}

///|
/// 检查包限定类型上的关联方法调用，例如 `@float.Float::from_double`。
fn Checker::check_package_type_method_call(
  self : Checker,
  member_expr : @ast.MemberExpr,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo? raise SemanticError {
  let inner_member = match member_expr.object.kind {
    @ast.ExprKind::Member(inner) => inner
    _ => return None
  }
  let surface_alias = match inner_member.object.kind {
    @ast.ExprKind::PackageRef(alias) => alias
    _ => return None
  }
  match self.table.resolve_package_alias(
    self.current_pkg, surface_alias,
  ) {
    Some(_) => ()
    None => raise SemanticError(
      meta_diagnostic(
        call.meta, SE_UNDEFINED_NAME,
        "未定义的包别名：" + surface_alias + "",
      ),
    )
  }
  let qualified_resolution = self.table.resolve_type(
    self.current_pkg, inner_member.member_name, Some(surface_alias),
  )
  match qualified_resolution {
    Found(trait_symbol) if trait_symbol.kind == TraitType =>
      return Some(self.check_trait_qualified_method_call(
        trait_symbol, member_expr.member_name, call, call.meta,
      ))
    _ => ()
  }
  // 包限定成员不是类型时按包限定常量值处理，交由成员访问与接收者方法派发；
  // 内建标量或内建容器名仍按类型解析，保持 `@float.Float::from_double` 等写法。
  let member_is_value = match qualified_resolution {
    NotAType(_) => true
    NotFound => resolve_builtin_scalar_type(inner_member.member_name) is None &&
      resolve_builtin_generic(inner_member.member_name) is None
    _ => false
  }
  if member_is_value {
    return None
  }
  let receiver_type = match qualified_resolution {
    Found(symbol) if symbol.kind == StructType || symbol.kind == EnumType ||
      symbol.kind == ErrorType => {
      let id : NamedTypeId = {
        pkg: symbol.pkg,
        name: symbol.name,
        display_name: symbol.display_name,
      }
      let arity = match symbol.kind {
        StructType => match self.structs.get(id.key()) {
          Some(info) => info.type_params.length()
          None => 0
        }
        _ => match self.enums.get(id.key()) {
          Some(info) => info.type_params.length()
          None => 0
        }
      }
      self.named_type_with_args(
        symbol, self.fresh_type_args(arity), false, inner_member.meta,
      )
    }
    _ => self.resolve_type_expr(
      @ast.TypeExpr::{
        kind: @ast.TypeKind::Named(
          inner_member.member_name, Some(surface_alias), [],
        ),
        meta: inner_member.meta,
      },
      false,
    )
  }
  let receiver_key = type_identity_key(receiver_type)
  let impl_key = receiver_key + "::" + member_expr.member_name
  match self.impl_methods.get(impl_key) {
    Some(impl_info) => {
      let mut func_type = impl_info.func_type
      let call_type_arguments = impl_info.trait_arguments.copy()
      if impl_info.type_params.length() > 0 {
        let type_args : Array[Type] = match self.pending_type_args {
          Some(explicit) => {
            self.pending_type_args = None
            if explicit.length() != impl_info.type_params.length() {
              raise SemanticError(
                meta_diagnostic(
                  call.meta, SE_ARGUMENT_COUNT,
                  "泛型方法“" + member_expr.member_name + "”需要 " +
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
          call_type_arguments.push(ty)
        }
      }
      match expected {
        Some(expected_ty) => ignore(
          self.subst.unify(self.subst.apply(func_type.ret), expected_ty),
        )
        None => ()
      }
      let result = self.check_function_call(
        func_type, call.args, call.arg_labels,
        Some(impl_info.param_specs), [], call.meta,
      )
      let final_type_arguments : Array[Type] = []
      for argument in call_type_arguments {
        final_type_arguments.push(self.subst.apply(argument))
      }
      self.record_call_resolution({
        callee_symbol_key: impl_info.symbol_key,
        callee_display_name: inner_member.member_name + "·" +
          member_expr.member_name,
        is_builtin: false,
        type_arguments: final_type_arguments,
        trait_dispatch: impl_info.trait_id is Some(_),
        trait_id: impl_info.trait_id,
        trait_method_name: Some(member_expr.member_name),
        impl_target: Some(impl_info.symbol_key),
      })
      Some(result)
    }
    None => raise SemanticError(
      meta_diagnostic(
        call.meta, SE_UNDEFINED_NAME,
        "类型“" + type_text(self.subst.apply(receiver_type)) +
        "”未定义方法“" + member_expr.member_name + "”",
      ),
    )
  }
}

///|
/// 按包别名或类型限定名分派调用。
fn Checker::check_call_member(
  self : Checker,
  member_expr : @ast.MemberExpr,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  match member_expr.object.kind {
    @ast.ExprKind::Var(qualifier) =>
      if qualifier == "Failure" && member_expr.member_name == "Failure" {
        return self.check_prelude_constructor_call(
          FailureCtor, call.args, call.meta, expected,
        )
      }
    _ => ()
  }
  // `类型::函数` 形式的静态内建调用优先于同名构造子取值。
  match member_expr.object.kind {
    @ast.ExprKind::Var(qualifier) => match resolve_builtin_function(
      qualifier + "::" + member_expr.member_name,
    ) {
      Some(func) => {
        let callee_key = match lookup_builtin_type_rule(
          qualifier + "::" + member_expr.member_name,
        ) {
          Some(_) => qualifier + "::" + member_expr.member_name
          None => builtin_function_rule_name(func)
        }
        return self.check_builtin_call(
          func, callee_key, call.args, call.meta, expected,
        )
      }
      None => ()
    }
    _ => ()
  }
  match self.check_package_type_method_call(member_expr, call, expected) {
    Some(result) => return result
    None => ()
  }
  match member_expr.object.kind {
    @ast.ExprKind::PackageRef(surface_alias) => {
      let target = match self.table.resolve_package_alias(self.current_pkg, surface_alias) {
        Some(found) => found
        None => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_UNDEFINED_NAME,
            "未定义的包别名：“" + surface_alias + "”",
          ),
        )
      }
      let actual = self.table.resolve_member_target(
        self.current_pkg, surface_alias, member_expr.member_name,
      )
      match self.table.resolve_in_package(target, actual, self.current_pkg) {
        Found(symbol) => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta, expected,
        )
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_MEMBER_ERROR,
            "包“" + surface_alias + "”中的成员“" + member_expr.member_name + "”对当前包不可见",
          ),
        )
        NotAType(symbol) => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta, expected,
        )
        NotFound => if target == "moonbitlang/core/simd" {
          raise SemanticError(
            meta_diagnostic(
              call.meta, SE_UNSUPPORTED,
              "当前版本尚未支持 SIMD 包调用“@simd." +
              member_expr.member_name + "”",
            ),
          )
        } else {
          match resolve_builtin_scalar_type(member_expr.member_name) {
            Some(scalar_ty) if scalar_constructor_package_matches(
              target, member_expr.member_name,
            ) => self.check_scalar_constructor_call(
              scalar_ty, call, call.meta,
            )
            _ => raise SemanticError(
              meta_diagnostic(
                call.meta, SE_UNDEFINED_NAME,
                "包“" + surface_alias + "”中未定义函数或构造子“" + member_expr.member_name + "”",
              ),
            )
          }
        }
      }
    }
    @ast.ExprKind::Var(qualifier) => if !self.name_is_value(qualifier) {
      match self.check_type_param_method_call(
        qualifier, member_expr.member_name, call, call.meta, expected,
      ) {
        Some(result) => return result
        None => ()
      }
      match self.table.resolve_type(self.current_pkg, qualifier, None) {
        Found(type_symbol) => {
          let impl_key = type_symbol.pkg + "::" + type_symbol.name + "::" +
            member_expr.member_name
          match self.impl_methods.get(impl_key) {
            Some(impl_info) => {
              // 泛型实现方法在调用点按类型参数实例化为新类型变量，
              // 使闭包实参的返回类型能回收为类型实参。
              let mapping = build_type_mapping(
                impl_info.type_params,
                self.fresh_type_args(impl_info.type_params.length()),
              )
              let param_types : Array[Type] = []
              for param_ty in impl_info.func_type.params {
                param_types.push(self.instantiate_generic_type(param_ty, mapping))
              }
              let error_types : Array[Type] = []
              for error_ty in impl_info.func_type.errors {
                error_types.push(self.instantiate_generic_type(error_ty, mapping))
              }
              let instantiated : FuncType = {
                params: param_types,
                ret: self.instantiate_generic_type(impl_info.func_type.ret, mapping),
                errors: error_types,
              }
              match expected {
                Some(expected_ty) => ignore(
                  self.subst.unify(
                    self.subst.apply(instantiated.ret), expected_ty,
                  ),
                )
                None => ()
              }
              let result = self.check_function_call(
                instantiated, call.args, call.arg_labels,
                Some(impl_info.param_specs), [], call.meta,
              )
              self.record_call_resolution({
                callee_symbol_key: impl_info.symbol_key,
                callee_display_name: member_expr.member_name,
                is_builtin: false,
                type_arguments: impl_info.trait_arguments,
                trait_dispatch: impl_info.trait_id is Some(_),
                trait_id: impl_info.trait_id,
                trait_method_name: Some(member_expr.member_name),
                impl_target: Some(impl_info.symbol_key),
              })
              return result
            }
            None => ()
          }
          match type_symbol.kind {
            TraitType => self.check_trait_qualified_method_call(
              type_symbol, member_expr.member_name, call, call.meta,
            )
            EnumType | ErrorType => match self.table.resolve_constructor(
              self.current_pkg, member_expr.member_name, Some(qualifier),
            ) {
              Found(ctor) => self.check_user_constructor_call(
                ctor, call.args, call.arg_labels, call.meta,
              )
              Invisible(ctor) => raise SemanticError(
                meta_diagnostic(
                  call.meta, SE_MEMBER_ERROR,
                  "构造子“" + ctor.display_name + "”在当前包不可见",
                ),
              )
              NotFound | QualifierNotFound => raise SemanticError(
                meta_diagnostic(
                  call.meta, SE_UNDEFINED_NAME,
                  "类型“" + type_symbol.display_name + "”没有构造子“" +
                  member_expr.member_name + "”",
                ),
              )
            }
            StructType => match self.check_tuple_struct_call(
              type_symbol, call.args, expected, call.meta,
            ) {
              Some(info) => info
              None => self.check_method_call(
                member_expr.object, member_expr.member_name, call.args,
                call.arg_labels, call.meta, expected,
              )
            }
            _ => self.check_method_call(
              member_expr.object, member_expr.member_name, call.args,
              call.arg_labels, call.meta, expected,
            )
          }
        }
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_MEMBER_ERROR,
            "类型“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotFound => match resolve_builtin_function(
          qualifier + "::" + member_expr.member_name,
        ) {
          Some(func) => {
            let callee_key = match lookup_builtin_type_rule(
              qualifier + "::" + member_expr.member_name,
            ) {
              Some(_) => qualifier + "::" + member_expr.member_name
              None => builtin_function_rule_name(func)
            }
            self.check_builtin_call(
              func, callee_key, call.args, call.meta, expected,
            )
          }
          None => {
            let mut builtin_receiver_key = ""
            match resolve_builtin_scalar_type(qualifier) {
              Some(ty) => builtin_receiver_key = type_identity_key(ty)
              None => match resolve_builtin_generic(qualifier) {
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
                  builtin_receiver_key = type_identity_key(builtin_ty)
                }
                None => ()
              }
            }
            // 静态内建函数（如 `Array::unsafe_make_uninit`）优先按目录解析。
            match resolve_builtin_function(
              qualifier + "::" + member_expr.member_name,
            ) {
              Some(func) if builtin_receiver_key.length() > 0 => {
                let callee_key = match lookup_builtin_type_rule(
                  qualifier + "::" + member_expr.member_name,
                ) {
                  Some(_) => qualifier + "::" + member_expr.member_name
                  None => builtin_function_rule_name(func)
                }
                return self.check_builtin_call(
                  func, callee_key, call.args, call.meta, expected,
                )
              }
              _ => ()
            }
            // 声明书写的限定名优先（内建别名如 `UninitializedArray` 与 `FixedArray`
            // 在语义层是同一类型，按书写名区分各自的签名）。
            var receiver_lookup_key = builtin_receiver_key
            match self.impl_methods.get(
              qualifier + "::" + member_expr.member_name,
            ) {
              Some(_) => receiver_lookup_key = qualifier
              None => ()
            }
            if receiver_lookup_key.length() > 0 {
              match self.impl_methods.get(
                receiver_lookup_key + "::" + member_expr.member_name,
              ) {
                Some(impl_info) => {
                  // 泛型实现方法在调用点按类型参数实例化为新类型变量，
                  // 使闭包实参的返回类型能回收为类型实参。
                  let mapping = build_type_mapping(
                    impl_info.type_params,
                    self.fresh_type_args(impl_info.type_params.length()),
                  )
                  let param_types : Array[Type] = []
                  for param_ty in impl_info.func_type.params {
                    param_types.push(
                      self.instantiate_generic_type(param_ty, mapping),
                    )
                  }
                  let error_types : Array[Type] = []
                  for error_ty in impl_info.func_type.errors {
                    error_types.push(
                      self.instantiate_generic_type(error_ty, mapping),
                    )
                  }
                  let instantiated : FuncType = {
                    params: param_types,
                    ret: self.instantiate_generic_type(
                      impl_info.func_type.ret, mapping,
                    ),
                    errors: error_types,
                  }
                  match expected {
                    Some(expected_ty) => ignore(
                      self.subst.unify(
                        self.subst.apply(instantiated.ret), expected_ty,
                      ),
                    )
                    None => ()
                  }
                  let result = self.check_function_call(
                    instantiated, call.args, call.arg_labels,
                    Some(impl_info.param_specs), [], call.meta,
                  )
                  self.record_call_resolution({
                    callee_symbol_key: impl_info.symbol_key,
                    callee_display_name: member_expr.member_name,
                    is_builtin: false,
                    type_arguments: impl_info.trait_arguments,
                    trait_dispatch: false,
                    trait_id: None,
                    trait_method_name: Some(member_expr.member_name),
                    impl_target: Some(impl_info.symbol_key),
                  })
                  return result
                }
                None => ()
              }
            }
            self.check_method_call(
              member_expr.object, member_expr.member_name, call.args,
              call.arg_labels, call.meta, expected,
            )
          }
        }
        _ => self.check_method_call(
          member_expr.object, member_expr.member_name, call.args,
          call.arg_labels, call.meta, expected,
        )
      }
    } else {
      self.check_method_call(
        member_expr.object, member_expr.member_name, call.args,
        call.arg_labels, call.meta, expected,
      )
    }
    _ => self.check_method_call(
      member_expr.object, member_expr.member_name, call.args, call.arg_labels,
      call.meta, expected,
    )
  }
}
