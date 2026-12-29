///|
/// 构造子调用检查：泛型实现匹配、构造子选择与标量构造调用。

///|
/// 判断具体类型是否匹配泛型实现的类型模式。
fn type_matches_generic_impl(
  pattern : Type,
  concrete : Type,
  type_params : Array[String],
  bindings : Map[String, Type],
) -> Bool {
  match pattern {
    GenericParam(name) => {
      let mut is_param = false
      for param in type_params {
        if param == name {
          is_param = true
        }
      }
      if is_param {
        match bindings.get(name) {
          Some(existing) => type_equal(existing, concrete)
          None => {
            bindings[name] = concrete
            true
          }
        }
      } else {
        false
      }
    }
    Tuple(items) => match concrete {
      Tuple(actual) => {
        if items.length() != actual.length() {
          false
        } else {
          let mut ok = true
          for i in 0..<items.length() {
            if ok && !type_matches_generic_impl(
              items[i], actual[i], type_params, bindings,
            ) {
              ok = false
            }
          }
          ok
        }
      }
      _ => false
    }
    Array(elem) => match concrete {
      Array(actual) =>
        type_matches_generic_impl(elem, actual, type_params, bindings)
      _ => false
    }
    FixedArray(elem) => match concrete {
      FixedArray(actual) =>
        type_matches_generic_impl(elem, actual, type_params, bindings)
      _ => false
    }
    ArrayView(elem) => match concrete {
      ArrayView(actual) =>
        type_matches_generic_impl(elem, actual, type_params, bindings)
      _ => false
    }
    ArrayViewMut(elem) => match concrete {
      ArrayViewMut(actual) =>
        type_matches_generic_impl(elem, actual, type_params, bindings)
      _ => false
    }
    Map(key, value) => match concrete {
      Map(actual_key, actual_value) =>
        type_matches_generic_impl(
          key, actual_key, type_params, bindings,
        ) && type_matches_generic_impl(
          value, actual_value, type_params, bindings,
        )
      _ => false
    }
    Option(elem) => match concrete {
      Option(actual) =>
        type_matches_generic_impl(elem, actual, type_params, bindings)
      _ => false
    }
    Result(ok, err) => match concrete {
      Result(actual_ok, actual_err) =>
        type_matches_generic_impl(
          ok, actual_ok, type_params, bindings,
        ) && type_matches_generic_impl(
          err, actual_err, type_params, bindings,
        )
      _ => false
    }
    Ref(elem) => match concrete {
      Ref(actual) =>
        type_matches_generic_impl(elem, actual, type_params, bindings)
      _ => false
    }
    StructInst(id, args) => match concrete {
      StructInst(actual_id, actual_args) =>
        id.key() == actual_id.key() && args_match(
          args, actual_args, type_params, bindings,
        )
      _ => false
    }
    EnumInst(id, args) => match concrete {
      EnumInst(actual_id, actual_args) =>
        id.key() == actual_id.key() && args_match(
          args, actual_args, type_params, bindings,
        )
      _ => false
    }
    NamedErrorInst(id, args) => match concrete {
      NamedErrorInst(actual_id, actual_args) =>
        id.key() == actual_id.key() && args_match(
          args, actual_args, type_params, bindings,
        )
      _ => false
    }
    _ => type_equal(pattern, concrete)
  }
}

///|
/// 判断类型实参数组是否匹配泛型实现的类型模式。
fn args_match(
  patterns : Array[Type],
  actuals : Array[Type],
  type_params : Array[String],
  bindings : Map[String, Type],
) -> Bool {
  if patterns.length() != actuals.length() {
    return false
  }
  let mut ok = true
  for i in 0..<patterns.length() {
    if ok && !type_matches_generic_impl(
      patterns[i], actuals[i], type_params, bindings,
    ) {
      ok = false
    }
  }
  ok
}

///|
/// 判断特质约束是否包含目标特质，父特质按声明传递。
fn Checker::trait_satisfies(
  self : Checker,
  constraint : NamedTypeId,
  target : NamedTypeId,
) -> Bool {
  if constraint.key() == target.key() {
    return true
  }
  match self.traits.get(constraint.key()) {
    Some(info) => {
      for super_id in info.super_traits {
        if self.trait_satisfies(super_id, target) {
          return true
        }
      }
      false
    }
    None => false
  }
}

///|
/// 判断具体类型或当前泛型参数是否满足指定特质约束。
fn Checker::trait_constraint_satisfied(
  self : Checker,
  concrete : Type,
  trait_id : NamedTypeId,
) -> Bool {
  match concrete {
    TypeVar(_) => true
    GenericParam(name) => match self.functions.get(self.current_function_symbol) {
      Some(info) => match info.type_param_constraints.get(name) {
        Some(traits) => {
          let mut found = false
          for existing in traits {
            if self.trait_satisfies(existing, trait_id) {
              found = true
            }
          }
          found
        }
        None => false
      }
      None => false
    }
    _ => {
      let impl_key = trait_id.key() + "::" + type_identity_key(concrete)
      if self.trait_impls.get(impl_key) is Some(_) {
        return true
      }
      for impl_info in self.checked_impls {
        match impl_info.trait_id {
          Some(found) => if found.key() == trait_id.key() &&
            impl_info.type_params.length() > 0 {
            let bindings : Map[String, Type] = Map([])
            if type_matches_generic_impl(
              impl_info.for_type, concrete, impl_info.type_params, bindings,
            ) {
              return true
            }
          }
          None => ()
        }
      }
      false
    }
  }
}

///|
/// 根据期望类型与参数形状从同名枚举构造子中选择可调用的候选。
fn Checker::select_user_constructor_call(
  self : Checker,
  name : String,
  surface_alias : String?,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo? raise SemanticError {
  let mapped = map_constructor_name(name)
  let candidates : Array[ConstructorRef] = []
  let mut found_group = false
  if surface_alias is None {
    match self.table.packages.get(self.current_pkg) {
      Some(scope) => match scope.constructor_groups.get(mapped) {
        Some(group) => {
          found_group = true
          for ctor in group {
            candidates.push(ctor)
          }
        }
        None => ()
      }
      None => ()
    }
    if !found_group && self.current_pkg != "moonbitlang/core/builtin" {
      match self.table.packages.get("moonbitlang/core/builtin") {
        Some(scope) => match scope.constructor_groups.get(mapped) {
          Some(group) => for ctor in group {
            candidates.push(ctor)
          }
          None => ()
        }
        None => ()
      }
    }
  } else {
    let alias = match surface_alias {
      Some(value) => value
      None => ""
    }
    match self.table.resolve_package_alias(self.current_pkg, alias) {
      Some(target) => match self.table.packages.get(target) {
        Some(scope) => match scope.constructor_groups.get(mapped) {
          Some(group) => for ctor in group {
            candidates.push(ctor)
          }
          None => ()
        }
        None => ()
      }
      None => ()
    }
  }
  if candidates.length() == 0 {
    return None
  }
  let expected_ty = match expected {
    Some(ty) => Some(self.subst.apply(ty))
    None => None
  }
  let compatible : Array[ConstructorRef] = []
  for ctor in candidates {
    let info = match self.enums.get(ctor.enum_id.key()) {
      Some(found) => found
      None => continue
    }
    let variant = match find_variant(info, ctor.name) {
      Some(found) => found
      None => continue
    }
    let (arity, field_names) = match variant.payload {
      UnitPayload => (0, ([] : Array[String]))
      TuplePayload(types) => {
        let names : Array[String] = []
        for i in 0..<types.length() {
          names.push(i.to_string())
        }
        (types.length(), names)
      }
      RecordPayload(fields) => {
        let names : Array[String] = []
        for field in fields {
          names.push(field.name)
        }
        (fields.length(), names)
      }
    }
    if call.args.length() != arity {
      continue
    }
    let mut label_ok = true
    for label in call.arg_labels {
      match label {
        Some(label_name) => {
          let mut known = false
          for field_name in field_names {
            if field_name == label_name {
              known = true
            }
          }
          if !known {
            label_ok = false
          }
        }
        None => ()
      }
    }
    if !label_ok {
      continue
    }
    match expected_ty {
      Some(actual) => match actual {
        Enum(id) | EnumInst(id, _) => if id.key() == ctor.enum_id.key() {
          return Some(
            self.check_user_constructor_call(
              ctor, call.args, call.arg_labels, call.meta,
            ),
          )
        }
        _ => ()
      }
      None => ()
    }
    compatible.push(ctor)
  }
  if compatible.length() > 0 {
    return Some(
      self.check_user_constructor_call(
        compatible[0], call.args, call.arg_labels, call.meta,
      ),
    )
  }
  None
}

///|
/// 根据期望的枚举或具名错误类型解析未限定构造子调用。
fn Checker::check_expected_type_constructor_call(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo? raise SemanticError {
  let expected_ty = match expected {
    Some(found) => self.subst.apply(found)
    None => return None
  }
  let (id, type_args) = match expected_ty {
    Enum(id) | NamedError(id) => (id, ([] : Array[Type]))
    EnumInst(id, args) | NamedErrorInst(id, args) => (id, args)
    _ => return None
  }
  let info = match self.enums.get(id.key()) {
    Some(found) => found
    None => return None
  }
  let mapped = map_constructor_name(name)
  let mut matched : VariantInfo? = None
  for variant in info.variants {
    if variant.name == mapped || variant.display_name == name {
      matched = Some(variant)
    }
  }
  match matched {
    None => None
    Some(variant) => {
      let ctor : ConstructorRef = {
        pkg: info.id.pkg,
        enum_id: info.id,
        name: variant.name,
        display_name: variant.display_name,
        visibility: info.visibility,
        meta: variant.meta,
      }
      let saved_pending = self.pending_type_args
      if type_args.length() > 0 {
        self.pending_type_args = Some(type_args)
      } else {
        self.pending_type_args = None
      }
      let result = self.check_user_constructor_call(
        ctor, call.args, call.arg_labels, call.meta,
      )
      self.pending_type_args = saved_pending
      Some(result)
    }
  }
}

///|
/// 检查内建泛型类型构造调用，例如 `Array(capacity=...)` 与 `Map(entries)`。
fn Checker::check_builtin_generic_constructor_call(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
  expected : Type?,
  force : Bool,
) -> ExprInfo? raise SemanticError {
  let type_name = match name {
    "Array" => if resolve_builtin_generic(name) is Some(ArrayKind) {
      "Array"
    } else {
      return None
    }
    "Map" => if resolve_builtin_generic(name) is Some(MapKind) {
      "Map"
    } else {
      return None
    }
    _ => return None
  }
  let mut prefer = force
  for label in call.arg_labels {
    match label {
      Some("capacity") | Some("len") => prefer = true
      _ => ()
    }
  }
  match expected {
    Some(ty) => match self.subst.apply(ty) {
      Array(_) | FixedArray(_) | ArrayView(_) | ArrayViewMut(_) =>
        if type_name == "Array" {
          prefer = true
        }
      Map(_, _) => if type_name == "Map" {
        prefer = true
      }
      _ => ()
    }
    None => ()
  }
  if !prefer {
    return None
  }
  let lookup_key = type_name + "::" + type_name
  let fallback_symbol = full_key(
    "moonbitlang/core/builtin",
    "#impl:" + lookup_key,
  )
  let impl_info = match self.impl_methods.get(lookup_key) {
    Some(found) => found
    None => if type_name == "Array" {
      let elem = self.fresh_var()
      {
        trait_id: None,
        trait_arguments: [],
        symbol_key: fallback_symbol,
        func_type: FuncType::{
          params: [signed_int(Bits32)],
          ret: Array(elem),
          errors: [],
        },
        param_specs: [{
          label: Some("capacity"),
          kind: @ast.ParamKind::Optional,
          default_value: None,
        }],
        type_params: [],
      }
    } else {
      let key = self.fresh_var()
      let value = self.fresh_var()
      {
        trait_id: None,
        trait_arguments: [],
        symbol_key: fallback_symbol,
        func_type: FuncType::{
          params: [ArrayView(Tuple([key, value])), signed_int(Bits32)],
          ret: Map(key, value),
          errors: [],
        },
        param_specs: [
          {
            label: None,
            kind: @ast.ParamKind::Positional,
            default_value: None,
          },
          {
            label: Some("capacity"),
            kind: @ast.ParamKind::Optional,
            default_value: None,
          },
        ],
        type_params: [],
      }
    }
  }
  let mut func_type = impl_info.func_type
  let call_type_arguments = impl_info.trait_arguments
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
      call_type_arguments.push(self.subst.apply(ty))
    }
  }
  let final_type_arguments : Array[Type] = []
  for argument in call_type_arguments {
    final_type_arguments.push(self.subst.apply(argument))
  }
  let result = self.check_function_call(
    func_type, call.args, call.arg_labels,
    Some(impl_info.param_specs), [], call.meta,
  )
  self.record_call_resolution({
    callee_symbol_key: impl_info.symbol_key,
    callee_display_name: type_name + "·" + type_name,
    is_builtin: false,
    type_arguments: final_type_arguments,
    trait_dispatch: false,
    trait_id: None,
    trait_method_name: Some(type_name),
    impl_target: Some(impl_info.symbol_key),
  })
  Some(result)
}

fn scalar_conversion_allowed(ty : Type) -> Bool {
  match ty {
    Int(_) | Float(_) | Char | Byte | Bool => true
    _ => false
  }
}

///|
/// 判断包路径与成员名是否对应内置标量构造调用。
fn scalar_constructor_package_matches(target : String, member : String) -> Bool {
  match target {
    "moonbitlang/core/builtin" => true
    "moonbitlang/core/float" => member == "Float"
    "moonbitlang/core/double" => member == "Double"
    "moonbitlang/core/int16" => member == "Int16" || member == "UInt16"
    "moonbitlang/core/int64" => member == "Int64" || member == "UInt64"
    "moonbitlang/core/uint16" => member == "UInt16"
    "moonbitlang/core/uint64" => member == "UInt64"
    _ => false
  }
}

fn Checker::check_scalar_constructor_call(
  self : Checker,
  scalar_ty : Type,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if call.args.length() != 1 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "标量构造调用需要且仅需要一个实参",
      ),
    )
  }
  let arg_info = self.check_expr(call.args[0], Some(scalar_ty))
  let actual = self.subst.apply(arg_info.ty)
  if !self.subst.unify(scalar_ty, actual) {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "标量构造实参期望类型“" + type_text(self.subst.apply(scalar_ty)) +
        "”，实际为“" + type_text(actual) + "”",
      ),
    )
  }
  self.record_call_resolution({
    callee_symbol_key: type_text(scalar_ty),
    callee_display_name: type_text(scalar_ty),
    is_builtin: true,
    type_arguments: [],
    trait_dispatch: false,
    trait_id: None,
    trait_method_name: None,
    impl_target: None,
  })
  {
    ty: self.subst.apply(scalar_ty),
    effects: arg_info.effects,
  }
}
