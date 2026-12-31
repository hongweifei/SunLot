///|
/// 符号调用分派：限定名调用、符号种类分派与函数值引用。

///|
/// 检查以限定名称为被调对象的调用。
fn Checker::check_call_var(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let segments = split_text(name, "::")
  if segments.length() > 1 {
    let raw_last = segments[segments.length() - 1]
    let mut qualifier = ""
    for i in 0..<(segments.length() - 1) {
      if i > 0 {
        qualifier = qualifier + "::"
      }
      qualifier = qualifier + segments[i]
    }
    if segments.length() == 2 {
      match self.table.resolve_value(self.current_pkg, raw_last, Some(segments[0])) {
        Found(symbol) => return self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta, expected,
        )
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_MEMBER_ERROR,
            "名称“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotAType(symbol) => return self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta, expected,
        )
        NotFound => ()
      }
    }
    match self.table.resolve_constructor(self.current_pkg, raw_last, Some(qualifier)) {
      Found(ctor) => self.check_user_constructor_call(ctor, call.args, call.arg_labels, call.meta)
      Invisible(ctor) => raise SemanticError(
        meta_diagnostic(
          call.meta, SE_MEMBER_ERROR,
          "构造子“" + ctor.display_name + "”在当前包不可见",
        ),
      )
      NotFound | QualifierNotFound => match resolve_builtin_function(name) {
        Some(func) => {
          let callee_key = match lookup_builtin_type_rule(name) {
            Some(_) => name
            None => builtin_function_rule_name(func)
          }
          self.check_builtin_call(
            func, callee_key, call.args, call.meta, expected,
          )
        }
        None => {
          match self.table.resolve_type(self.current_pkg, qualifier, None) {
            Found(trait_symbol) if trait_symbol.kind == TraitType =>
              return self.check_trait_qualified_method_call(
                trait_symbol, raw_last, call, call.meta,
              )
            _ => ()
          }
          let type_name = segments[segments.length() - 1 - 1]
          let type_key = match self.table.resolve_type(
            self.current_pkg, type_name, None,
          ) {
            Found(type_symbol) => match type_symbol.kind {
              StructType | EnumType | ErrorType => type_symbol.pkg + "::" + type_symbol.name
              _ => type_text(self.resolve_type_expr(
                @ast.TypeExpr::{
                  kind: @ast.TypeKind::Named(type_name, None, []),
                  meta: call.meta,
                },
                false,
              ))
            }
            _ => match resolve_builtin_scalar_type(type_name) {
              Some(builtin_ty) => type_identity_key(builtin_ty)
              None => match resolve_builtin_generic(type_name) {
                Some(kind) => type_identity_key(
                  make_builtin_generic_type(kind, []),
                )
                None => ""
              }
            }
          }
          match self.impl_methods.get(type_key + "::" + raw_last) {
            Some(impl_info) => {
              let mut func_type = impl_info.func_type
              let call_type_arguments = impl_info.trait_arguments
              if impl_info.type_params.length() > 0 {
                let type_args : Array[Type] = match self.pending_type_args {
                  Some(explicit) => {
                    self.pending_type_args = None
                    if explicit.length() != impl_info.type_params.length() {
                      raise SemanticError(
                        meta_diagnostic(
                          call.meta, SE_ARGUMENT_COUNT,
                          "泛型方法“" + raw_last + "”需要 " +
                          impl_info.type_params.length().to_string() +
                          " 个类型实参，实际为 " + explicit.length().to_string() +
                          " 个",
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
                callee_display_name: raw_last,
                is_builtin: false,
                type_arguments: final_type_arguments,
                trait_dispatch: impl_info.trait_id is Some(_),
                trait_id: impl_info.trait_id,
                trait_method_name: Some(raw_last),
                impl_target: Some(impl_info.symbol_key),
              })
              result
            }
            None => match resolve_builtin_scalar_type(type_name) {
              Some(scalar_ty) => match scalar_numeric_method_types(
                scalar_ty, raw_last,
              ) {
                Some(sig) => {
                  let params : Array[Type] = [scalar_ty]
                  for param in sig.params {
                    params.push(param)
                  }
                  let specs : Array[ParamSpec] = [scalar_positional_spec()]
                  for spec in sig.specs {
                    specs.push(spec)
                  }
                  let func_type : FuncType = {
                    params,
                    ret: sig.ret,
                    errors: [],
                  }
                  match expected {
                    Some(expected_ty) => ignore(
                      self.subst.unify(self.subst.apply(sig.ret), expected_ty),
                    )
                    None => ()
                  }
                  let result = self.check_function_call(
                    func_type, call.args, call.arg_labels, Some(specs), [],
                    call.meta,
                  )
                  self.record_call_resolution({
                    callee_symbol_key: raw_last,
                    callee_display_name: raw_last,
                    is_builtin: true,
                    type_arguments: [],
                    trait_dispatch: false,
                    trait_id: None,
                    trait_method_name: Some(raw_last),
                    impl_target: None,
                  })
                  result
                }
                None => raise SemanticError(
                  meta_diagnostic(
                    call.meta, SE_UNDEFINED_NAME,
                    "未定义的函数或构造子：“" + name + "”",
                  ),
                )
              }
              None => raise SemanticError(
                meta_diagnostic(
                  call.meta, SE_UNDEFINED_NAME,
                  "未定义的函数或构造子：“" + name + "”",
                ),
              )
            }
          }
        }
      }
    }
  } else {
    match self.check_builtin_generic_constructor_call(name, call, expected, false) {
      Some(result) => return result
      None => ()
    }
    match self.lookup_local_symbol(name) {
      Some(symbol) => match symbol.ty {
        Some(ty) => match self.subst.apply(ty) {
          Func(func_type) => {
            // 局部函数与局部函数值按自身签名对齐实参：
            // 再查包级签名表会让同名顶层函数覆盖局部签名（参数个数不同）。
            let is_local = match symbol.kind {
              LocalVariable(_) => true
              _ => false
            }
            let specs = if is_local {
              None
            } else {
              match self.functions.get(full_key(symbol.pkg, symbol.name)) {
                Some(info) => Some(info.param_specs)
                None => None
              }
            }
            let autofill_labels = if is_local {
              []
            } else {
              self.autofill_labels_of(symbol.pkg, symbol.name)
            }
            let result = self.check_function_call(
              func_type, call.args, call.arg_labels, specs, [], call.meta,
              autofill_labels=autofill_labels,
            )
            self.record_call_resolution({
              callee_symbol_key: full_key(symbol.pkg, symbol.name),
              callee_display_name: symbol.display_name,
              is_builtin: false,
              type_arguments: [],
              trait_dispatch: false,
              trait_id: None,
              trait_method_name: None,
              impl_target: None,
            })
            return result
          }
          other => raise SemanticError(
            meta_diagnostic(
              call.meta, SE_TYPE_MISMATCH,
              "名称“" + symbol.display_name + "”的类型为“" + type_text(other) +
              "”，不是函数",
            ),
          )
        }
        None => abort("内部错误：局部名称缺少类型")
      }
      None => ()
    }
    match self.check_expected_type_method_ctor_call(name, call, expected) {
      Some(result) => return result
      None => ()
    }
    match self.table.resolve_value(self.current_pkg, name, None) {
      Found(symbol) => match symbol.kind {
        Constructor(_) => match self.select_user_constructor_call(
          name, None, call, expected,
        ) {
          Some(result) => result
          None => self.dispatch_symbol_call(
            symbol, call.args, call.arg_labels, call.meta, expected,
          )
        }
        Function => if symbol.pkg == "moonbitlang/core/builtin" &&
          self.current_pkg != "moonbitlang/core/builtin" {
          match resolve_builtin_function(name) {
            Some(func) => {
              let callee_key = match lookup_builtin_type_rule(name) {
                Some(_) => name
                None => builtin_function_rule_name(func)
              }
              self.check_builtin_call(
                func, callee_key, call.args, call.meta, expected,
              )
            }
            None => self.dispatch_symbol_call(
              symbol, call.args, call.arg_labels, call.meta, expected,
            )
          }
        } else {
          self.dispatch_symbol_call(
            symbol, call.args, call.arg_labels, call.meta, expected,
          )
        }
        _ => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta, expected,
        )
      }
      Invisible(symbol) => raise SemanticError(
        meta_diagnostic(
          call.meta, SE_MEMBER_ERROR,
          "名称“" + symbol.display_name + "”在当前包不可见",
        ),
      )
      NotAType(symbol) => match self.check_tuple_struct_call(
        symbol, call.args, expected, call.meta,
      ) {
        Some(info) => info
        None => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta, expected,
        )
      }
      NotFound => {
        match self.check_expected_type_constructor_call(name, call, expected) {
          Some(result) => result
          None => match self.check_expected_type_associated_call(
            name, call, expected,
          ) {
            Some(result) => result
            None => match self.check_builtin_generic_constructor_call(
              name, call, expected, true,
            ) {
              Some(result) => result
              None => match resolve_builtin_scalar_type(name) {
                Some(target_ty) if call.args.length() == 1 &&
                  scalar_conversion_allowed(target_ty) => {
                  let info = self.check_expr(call.args[0], None)
                  let actual = self.subst.apply(info.ty)
                  let ok = match actual {
                    Int(_) | Float(_) | Char | Byte | Bool => true
                    _ => false
                  }
                  if !ok {
                    raise SemanticError(
                      meta_diagnostic(
                        call.meta, SE_TYPE_MISMATCH,
                        "标量类型转换不能接受类型“" + type_text(actual) + "”",
                      ),
                    )
                  }
                  { ty: target_ty, effects: info.effects }
                }
                _ => match resolve_builtin_constructor(name) {
                  Some(ctor) => self.check_prelude_constructor_call(
                    ctor, call.args, call.meta, expected,
                  )
                  None => match resolve_builtin_function(name) {
                    Some(func) => {
                      let callee_key = match lookup_builtin_type_rule(name) {
                        Some(_) => name
                        None => builtin_function_rule_name(func)
                      }
                      self.check_builtin_call(
                        func, callee_key, call.args, call.meta, expected,
                      )
                    }
                    None => raise SemanticError(
                      meta_diagnostic(
                        call.meta, SE_UNDEFINED_NAME,
                        "未定义的函数或构造子：“" + name + "”",
                      ),
                    )
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

///|
/// 在类型名未找到时按期望类型查找同名类型关联函数。
/// MoonBit 允许在已知目标类型上下文省略导入包别名，例如在
/// `inner : @deque.Deque[A]` 字段初始化中写 `Deque(...)`。
fn Checker::check_expected_type_associated_call(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo? raise SemanticError {
  let expected_ty = match expected {
    Some(found) => self.subst.apply(found)
    None => return None
  }
  let receiver_key = type_identity_key(expected_ty)
  let impl_key = receiver_key + "::" + name
  let impl_info = match self.impl_methods.get(impl_key) {
    Some(found) => found
    None => return None
  }
  // 期望类型上的关联方法若首个形参就是期望类型本身，说明它是带接收者的方法
  // （如 `Iter::iter(self : Iter[X])`）；没有接收者的自由调用不能按它分派，
  // 否则自由函数 `iter(...)` 会被误当成方法调用。
  if impl_info.func_type.params.length() > 0 &&
    type_identity_key(self.subst.apply(impl_info.func_type.params[0])) == receiver_key {
    return None
  }
  {
      let mut func_type = impl_info.func_type
      let call_type_arguments = impl_info.trait_arguments.copy()
      if impl_info.type_params.length() > 0 {
        let type_args = self.fresh_type_args(impl_info.type_params.length())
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
      ignore(self.subst.unify(self.subst.apply(func_type.ret), expected_ty))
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
        callee_display_name: name,
        is_builtin: false,
        type_arguments: final_type_arguments,
        trait_dispatch: impl_info.trait_id is Some(_),
        trait_id: impl_info.trait_id,
        trait_method_name: Some(name),
        impl_target: Some(impl_info.symbol_key),
      })
    Some(result)
  }
}

///|
/// 按符号种类分发调用：函数、函数值名称或构造子。
fn Checker::dispatch_symbol_call(
  self : Checker,
  symbol : Symbol,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  if self.check_tuple_struct_call(symbol, args, expected, meta) is Some(result) {
    return result
  }
  match symbol.kind {
    Function => {
      let info = self.function_info_of_symbol(symbol)
      let mut func_type = info.func_type
      let mut inferred_mapping : Map[String, Type]? = None
      let mut call_type_arguments : Array[Type] = []
      if info.type_param_names.length() > 0 {
        match self.pending_type_args {
          Some(explicit_args) => {
            self.pending_type_args = None
            if explicit_args.length() != info.type_param_names.length() {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "泛型函数“" + symbol.display_name + "”需要 " +
                  info.type_param_names.length().to_string() +
                  " 个类型实参，实际为 " + explicit_args.length().to_string() +
                  " 个",
                ),
              )
            }
            for i in 0..<info.type_param_names.length() {
              match info.type_param_constraints.get(info.type_param_names[i]) {
                Some(trait_ids) => {
                  let concrete = self.subst.apply(explicit_args[i])
                  for trait_id in trait_ids {
                    if !self.trait_constraint_satisfied(concrete, trait_id) {
                      raise SemanticError(
                        meta_diagnostic(
                          meta, SE_TYPE_MISMATCH,
                          "类型实参“" + type_text(concrete) + "”不满足类型参数“" +
                          info.type_param_names[i] + "”的特质约束“" +
                          trait_id.display_name + "”",
                        ),
                      )
                    }
                  }
                }
                None => ()
              }
            }
            let mapping = build_type_mapping(info.type_param_names, explicit_args)
            call_type_arguments = explicit_args
            let mapped_params : Array[Type] = []
            for param_ty in func_type.params {
              mapped_params.push(self.instantiate_generic_type(param_ty, mapping))
            }
            func_type = FuncType::{
              params: mapped_params,
              ret: self.instantiate_generic_type(func_type.ret, mapping),
              errors: instantiate_type_array(self, func_type.errors, mapping),
            }
          }
          None => {
            let fresh_args = self.fresh_type_args(info.type_param_names.length())
            let mapping = build_type_mapping(info.type_param_names, fresh_args)
            inferred_mapping = Some(mapping)
            let mapped_params : Array[Type] = []
            for param_ty in func_type.params {
              mapped_params.push(self.instantiate_generic_type(param_ty, mapping))
            }
            func_type = FuncType::{
              params: mapped_params,
              ret: self.instantiate_generic_type(func_type.ret, mapping),
              errors: instantiate_type_array(self, func_type.errors, mapping),
            }
          }
        }
      } else {
        match self.pending_type_args {
          Some(_) => {
            self.pending_type_args = None
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "函数“" + symbol.display_name + "”不是泛型函数，不能提供类型实参",
              ),
            )
          }
          None => ()
        }
      }
      // 期望类型先约束返回类型，使省略的类型实参可先从上下文确定，
      // 再检查实参与之统一。
      match expected {
        Some(expected_ty) =>
          ignore(self.subst.unify(self.subst.apply(func_type.ret), expected_ty))
        None => ()
      }
      let result = self.check_function_call(
        func_type, args, labels, Some(info.param_specs), [], meta,
        autofill_labels=self.autofill_labels_of(info.pkg, info.name),
      )
      match inferred_mapping {
        Some(mapping) => {
          for param_name in info.type_param_names {
            match mapping.get(param_name) {
              Some(mapped_ty) => call_type_arguments.push(self.subst.apply(mapped_ty))
              None => ()
            }
          }
          for param_name in info.type_param_names {
            match info.type_param_constraints.get(param_name) {
              Some(trait_ids) => match mapping.get(param_name) {
                Some(mapped_ty) => {
                  let concrete = self.subst.apply(mapped_ty)
                  match concrete {
                    TypeVar(_) => ()
                    _ => for trait_id in trait_ids {
                      if !self.trait_constraint_satisfied(concrete, trait_id) {
                        raise SemanticError(
                          meta_diagnostic(
                            meta, SE_TYPE_MISMATCH,
                            "推断的类型实参“" + type_text(concrete) +
                            "”不满足类型参数“" + param_name + "”的特质约束“" +
                            trait_id.display_name + "”",
                          ),
                        )
                      }
                    }
                  }
                }
                None => ()
              }
              None => ()
            }
          }
        }
        None => ()
      }
      let final_arguments : Array[Type] = []
      for argument in call_type_arguments {
        final_arguments.push(self.subst.apply(argument))
      }
      self.record_call_resolution({
        callee_symbol_key: full_key(symbol.pkg, symbol.name),
        callee_display_name: symbol.display_name,
        is_builtin: false,
        type_arguments: final_arguments,
        trait_dispatch: false,
        trait_id: None,
        trait_method_name: None,
        impl_target: None,
      })
      if info.raise_polymorphic {
        let mut effects = result.effects
        for error_ty in info.inferred_errors {
          effects = with_error_effect(effects, self.subst.apply(error_ty), meta)
        }
        { ty: result.ty, effects: effects }
      } else {
        result
      }
    }
    Constant | GlobalVariable(_) => {
      let ty = match symbol.ty {
        Some(found) => found
        None => match self.globals.get(full_key(symbol.pkg, symbol.name)) {
          Some(info) => info.ty
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNDEFINED_NAME,
              "全局名称“" + symbol.display_name + "”的类型尚未确定",
            ),
          )
        }
      }
      match self.subst.apply(ty) {
        Func(func_type) => {
          let result = self.check_function_call(
            func_type, args, labels, None, [], meta,
          )
          self.record_call_resolution({
            callee_symbol_key: full_key(symbol.pkg, symbol.name),
            callee_display_name: symbol.display_name,
            is_builtin: false,
            type_arguments: [],
            trait_dispatch: false,
            trait_id: None,
            trait_method_name: None,
            impl_target: None,
          })
          result
        }
        other => raise SemanticError(
          meta_diagnostic(
            meta, SE_TYPE_MISMATCH,
            "名称“" + symbol.display_name + "”的类型为“" + type_text(other) +
            "”，不是函数",
          ),
        )
      }
    }
    Constructor(enum_id) => {
      let ctor : ConstructorRef = {
        pkg: symbol.pkg,
        enum_id: enum_id,
        name: symbol.name,
        display_name: symbol.display_name,
        visibility: symbol.visibility,
        meta: symbol.meta,
      }
      self.check_user_constructor_call(ctor, args, labels, meta)
    }
    EnumType | StructType | ErrorType => {
      match self.table.resolve_constructor(
        self.current_pkg, symbol.name, None,
      ) {
        Found(ctor) if ctor.pkg == symbol.pkg => {
          let ctor_symbol = Symbol::{
            pkg: ctor.pkg,
            name: ctor.name,
            display_name: ctor.display_name,
            kind: Constructor(ctor.enum_id),
            visibility: ctor.visibility,
            meta: ctor.meta,
            ty: None,
          }
          return self.dispatch_symbol_call(
            ctor_symbol, args, labels, meta, expected,
          )
        }
        _ => ()
      }
      let method_key = symbol.pkg + "::" + symbol.name + "::" +
        symbol.display_name
      match self.impl_methods.get(method_key) {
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
                      meta, SE_ARGUMENT_COUNT,
                      "泛型函数“" + symbol.display_name + "”需要 " +
                      impl_info.type_params.length().to_string() +
                      " 个类型实参，实际为 " + explicit.length().to_string() +
                      " 个",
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
            func_type, args, labels, Some(impl_info.param_specs), [], meta,
          )
          let final_type_arguments : Array[Type] = []
          for argument in call_type_arguments {
            final_type_arguments.push(self.subst.apply(argument))
          }
          self.record_call_resolution({
            callee_symbol_key: impl_info.symbol_key,
            callee_display_name: symbol.display_name + "·" + symbol.name,
            is_builtin: false,
            type_arguments: final_type_arguments,
            trait_dispatch: false,
            trait_id: None,
            trait_method_name: Some(symbol.name),
            impl_target: Some(impl_info.symbol_key),
          })
          result
        }
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_TYPE_MISMATCH,
            "名称“" + symbol.display_name + "”不是函数或构造子",
          ),
        )
      }
    }
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "名称“" + symbol.display_name + "”不是函数或构造子",
      ),
    )
  }
}

///|
/// 检查取函数值表达式。
fn Checker::check_function_ref(
  self : Checker,
  inner : @ast.Expr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let info = self.check_expr(inner, None)
  let ty = self.subst.apply(info.ty)
  match ty {
    Func(_) => { ty: ty, effects: info.effects }
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "取函数值表达式必须引用函数，实际类型为“" + type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 期望类型驱动的构造调用：`T(...)` 在期望类型为其它包的同名类型时，
/// 按该类型所属实现解析其构造方法。MoonBit 以期望类型消解同名类型
/// （如 `@cancellable_queue.Queue()` 与本地 `Queue` 并存时按字段类型取用）。
/// 接口摘要中的私有记录类型以枚举形式出现，故两种类型形态都要处理。
fn Checker::check_expected_type_method_ctor_call(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo? raise SemanticError {
  let expected_ty = match expected {
    Some(found) => self.subst.apply(found)
    None => return None
  }
  let (id, expected_args) = match expected_ty {
    Struct(found) => (found, ([] : Array[Type]))
    StructInst(found, args) => (found, args)
    Enum(found) => (found, ([] : Array[Type]))
    EnumInst(found, args) => (found, args)
    _ => return None
  }
  if id.name != name || id.pkg == self.current_pkg {
    return None
  }
  let impl_info = match self.impl_methods.get(id.key() + "::" + name) {
    Some(found) => found
    None => return None
  }
  let mut func_type = impl_info.func_type
  let call_type_arguments : Array[Type] = []
  if impl_info.type_params.length() > 0 {
    let type_args : Array[Type] = if expected_args.length() ==
      impl_info.type_params.length() {
      expected_args
    } else {
      self.fresh_type_args(impl_info.type_params.length())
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
    Some(expected_inner) => ignore(
      self.subst.unify(self.subst.apply(func_type.ret), expected_inner),
    )
    None => ()
  }
  let result = self.check_function_call(
    func_type, call.args, call.arg_labels, Some(impl_info.param_specs), [],
    call.meta,
  )
  let final_type_arguments : Array[Type] = []
  for argument in call_type_arguments {
    final_type_arguments.push(self.subst.apply(argument))
  }
  self.record_call_resolution({
    callee_symbol_key: impl_info.symbol_key,
    callee_display_name: name,
    is_builtin: false,
    type_arguments: final_type_arguments,
    trait_dispatch: impl_info.trait_id is Some(_),
    trait_id: impl_info.trait_id,
    trait_method_name: Some(name),
    impl_target: Some(impl_info.symbol_key),
  })
  Some(result)
}
