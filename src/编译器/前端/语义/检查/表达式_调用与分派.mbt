// SunLot 语义层 · 职责：函数调用、限定名调用与调用目标分派。

///|
/// 取可选参数在函数内部承载的类型。
fn optional_inner_type(ty : Type) -> Type? {
  match ty {
    Option(inner) => Some(inner)
    _ => None
  }
}

///|
/// 按标签与调用方式对齐实参到形参，返回形参下标到实参下标的映射。
fn Checker::align_arguments(
  self : Checker,
  func_type : FuncType,
  args : Array[@ast.Expr],
  labels : Array[String?],
  specs : Array[ParamSpec]?,
  meta : @ast.NodeMeta,
) -> Array[Int] raise SemanticError {
  let count = func_type.params.length()
  let mapping : Array[Int] = []
  let bound : Array[Bool] = []
  for _ in 0..<count {
    mapping.push(-1)
    bound.push(false)
  }
  let use_labels = args.length() == labels.length()
  match specs {
    None => {
      for label in labels {
        match label {
          Some(_) => {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "该调用目标不接受标签实参",
              ),
            )
          }
          None => ()
        }
      }
      if args.length() != count {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "参数数量不匹配：期望 " + count.to_string() + " 个，实际为 " +
            args.length().to_string() + " 个",
          ),
        )
      }
      for i in 0..<count {
        mapping[i] = i
        bound[i] = true
      }
      return mapping
    }
    Some(specs) => {
      if specs.length() != count {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "函数签名参数数量与调用布局不一致",
          ),
        )
      }
      let mut next_positional = 0
      for i in 0..<args.length() {
        let label : String? = if use_labels { labels[i] } else { None }
        match label {
          Some(name) => {
            let mut found = -1
            for j in 0..<specs.length() {
              match specs[j].label {
                Some(candidate) => if candidate == name && !bound[j] {
                  found = j
                }
                None => ()
              }
            }
            if found < 0 {
              raise SemanticError(
                meta_diagnostic(
                  args[i].meta, SE_ARGUMENT_COUNT,
                  "未定义或重复的参数标签“" + name + "”",
                ),
              )
            }
            mapping[found] = i
            bound[found] = true
          }
          None => {
            let mut found = -1
            while next_positional < specs.length() && found < 0 {
              if !bound[next_positional] &&
                specs[next_positional].kind == @ast.ParamKind::Positional {
                found = next_positional
              }
              next_positional = next_positional + 1
            }
            if found < 0 {
              raise SemanticError(
                meta_diagnostic(
                  args[i].meta, SE_ARGUMENT_COUNT,
                  "位置实参超出形参列表：该函数只接受标签实参",
                ),
              )
            }
            mapping[found] = i
            bound[found] = true
          }
        }
      }
      for j in 0..<specs.length() {
        if !bound[j] {
          match specs[j].kind {
            @ast.ParamKind::Positional => {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "缺少位置参数“" + func_type_text_param(j, func_type) + "”",
                ),
              )
            }
            @ast.ParamKind::Labelled => {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "缺少标签参数“" + param_spec_label_text(specs[j]) + "”",
                ),
              )
            }
            _ => ()
          }
        }
      }
      mapping
    }
  }
}

///|
/// 取参数标签文本，用于缺参诊断。
fn param_spec_label_text(spec : ParamSpec) -> String {
  match spec.label {
    Some(label) => label
    None => ""
  }
}

///|
/// 形参的描述文本，用于缺参诊断。
fn func_type_text_param(index : Int, func_type : FuncType) -> String {
  if index < func_type.params.length() {
    type_text(func_type.params[index])
  } else {
    index.to_string()
  }
}

///|
/// 检查函数类型调用：参数数量、标签、参数类型与错误效应传播。
fn Checker::check_function_call(
  self : Checker,
  func_type : FuncType,
  args : Array[@ast.Expr],
  labels : Array[String?],
  specs : Array[ParamSpec]?,
  callee_effects : Array[ErrorEffect],
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let mapping = self.align_arguments(func_type, args, labels, specs, meta)
  let mut effects = callee_effects
  for j in 0..<func_type.params.length() {
    let actual = mapping[j]
    if actual >= 0 {
      let mut param_ty = self.subst.apply(func_type.params[j])
      match specs {
        Some(items) => if j < items.length() &&
          items[j].kind == @ast.ParamKind::Optional {
          match optional_inner_type(param_ty) {
            Some(inner) => param_ty = inner
            None => ()
          }
        }
        None => ()
      }
      let arg_info = self.check_expr(args[actual], Some(param_ty))
      effects = merge_effects(effects, arg_info.effects)
    }
  }
  let ret_ty = self.subst.apply(func_type.ret)
  for error_ty in func_type.errors {
    effects = with_error_effect(effects, self.subst.apply(error_ty), meta)
  }
  { ty: ret_ty, effects: effects }
}

///|
/// 检查调用表达式。
fn Checker::check_call(
  self : Checker,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let saved_pending = self.pending_type_args
  if call.type_args.length() > 0 {
    let resolved_args : Array[Type] = []
    for type_expr in call.type_args {
      resolved_args.push(self.resolve_type_expr(type_expr, false))
    }
    self.pending_type_args = Some(resolved_args)
  } else {
    self.pending_type_args = None
  }
  let result : ExprInfo = match call.callee.kind {
    @ast.ExprKind::Var(name) => self.check_call_var(name, call, expected)
    @ast.ExprKind::Member(member_expr) => self.check_call_member(
      member_expr, call, expected,
    )
    _ => {
      if self.pending_type_args is Some(_) {
        self.pending_type_args = saved_pending
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "调用目标不是泛型函数，不能提供类型实参",
          ),
        )
      }
      let callee_info = self.check_expr(call.callee, None)
      let callee_ty = self.subst.apply(callee_info.ty)
      match callee_ty {
        Func(func_type) => {
          let result = self.check_function_call(
            func_type, call.args, call.arg_labels, None, callee_info.effects,
            call.meta,
          )
          let callee_symbol = self.symbol_reference_for_expr(call.callee, callee_ty)
          let (key, display) = match callee_symbol {
            Some(reference) => (
              full_key(reference.package_name, reference.symbol_name),
              reference.display_name,
            )
            None => ("", "")
          }
          self.record_call_resolution({
            callee_symbol_key: key,
            callee_display_name: display,
            is_builtin: false,
            type_arguments: [],
            trait_dispatch: false,
            trait_id: None,
            trait_method_name: None,
            impl_target: None,
          })
          result
        }
        _ => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_TYPE_MISMATCH,
            "调用目标类型必须为函数类型，实际为“" + type_text(callee_ty) + "”",
          ),
        )
      }
    }
  }
  self.pending_type_args = saved_pending
  result
}

///|
/// 检查元组结构体的位置构造调用；非位置字段记录返回空。
fn Checker::check_tuple_struct_call(
  self : Checker,
  symbol : Symbol,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
) -> ExprInfo? raise SemanticError {
  match symbol.kind {
    StructType => ()
    _ => return None
  }
  let id = NamedTypeId::{
    pkg: symbol.pkg,
    name: symbol.name,
    display_name: symbol.display_name,
  }
  let info = match self.structs.get(id.key()) {
    Some(found) => found
    None => return None
  }
  let mut positional = info.fields.length() > 0
  for index, field in info.fields {
    if field.name != index.to_string() {
      positional = false
    }
  }
  if !positional {
    return None
  }
  if args.length() != info.fields.length() {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "元组结构体“" + symbol.display_name + "”需要 " +
        info.fields.length().to_string() + " 个实参，实际为 " +
        args.length().to_string() + " 个",
      ),
    )
  }
  let type_args : Array[Type] = if info.type_params.length() > 0 {
    self.fresh_type_args(info.type_params.length())
  } else {
    []
  }
  let mapping = build_type_mapping(info.type_params, type_args)
  let mut effects : Array[ErrorEffect] = []
  let field_mappings : Array[PayloadFieldMapping] = []
  for index, field in info.fields {
    let field_ty = self.instantiate_generic_type(field.ty, mapping)
    let arg_info = self.check_expr(args[index], Some(field_ty))
    let actual = self.subst.apply(arg_info.ty)
    if !self.subst.unify(field_ty, actual) {
      raise SemanticError(
        meta_diagnostic(
          args[index].meta, SE_TYPE_MISMATCH,
          "元组结构体“" + symbol.display_name + "”第 " +
          (index + 1).to_string() + " 个字段期望类型“" +
          type_text(self.subst.apply(field_ty)) + "”，实际为“" +
          type_text(actual) + "”",
        ),
      )
    }
    effects = merge_effects(effects, arg_info.effects)
    field_mappings.push({
      field_name: field.name,
      payload_index: index,
      ty: self.subst.apply(field_ty),
      binding_name: None,
    })
  }
  let final_args : Array[Type] = []
  for type_arg in type_args {
    final_args.push(self.subst.apply(type_arg))
  }
  let result_ty = make_struct_type(id, final_args)
  self.record_struct_construct_resolution({
    struct_type_id: id,
    type_arguments: final_args,
    fields: field_mappings,
  })
  Some({ ty: self.subst.apply(result_ty), effects })
}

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
            if existing.key() == trait_id.key() {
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
  let method_key = "moonbitlang/core/builtin::" + type_name + "::" +
    type_name
  let impl_info = match self.impl_methods.get(method_key) {
    Some(found) => found
    None => if type_name == "Array" {
      let elem = self.fresh_var()
      {
        trait_id: None,
        trait_arguments: [],
        symbol_key: method_key,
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
        symbol_key: method_key,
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
          symbol, call.args, call.arg_labels, call.meta,
        )
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_MEMBER_ERROR,
            "名称“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotAType(symbol) => return self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta,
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
                Some(ArrayKind) => "moonbitlang/core/builtin::Array"
                Some(FixedArrayKind) => "moonbitlang/core/builtin::FixedArray"
                Some(ArrayViewKind) => "moonbitlang/core/builtin::ArrayView"
                Some(ArrayViewMutKind) => "moonbitlang/core/builtin::ArrayViewMut"
                Some(MapKind) => "moonbitlang/core/builtin::Map"
                Some(OptionKind) => "moonbitlang/core/builtin::Option"
                Some(ResultKind) => "moonbitlang/core/builtin::Result"
                Some(RefKind) => "moonbitlang/core/builtin::Ref"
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
                  call_type_arguments.push(self.subst.apply(ty))
                }
              }
              let result = self.check_function_call(
                func_type, call.args, call.arg_labels,
                Some(impl_info.param_specs), [], call.meta,
              )
              self.record_call_resolution({
                callee_symbol_key: impl_info.symbol_key,
                callee_display_name: raw_last,
                is_builtin: false,
                type_arguments: call_type_arguments,
                trait_dispatch: impl_info.trait_id is Some(_),
                trait_id: impl_info.trait_id,
                trait_method_name: Some(raw_last),
                impl_target: Some(impl_info.symbol_key),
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
            let specs = match self.functions.get(full_key(symbol.pkg, symbol.name)) {
              Some(info) => Some(info.param_specs)
              None => None
            }
            let result = self.check_function_call(
              func_type, call.args, call.arg_labels, specs, [], call.meta,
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
    match self.table.resolve_value(self.current_pkg, name, None) {
      Found(symbol) => match symbol.kind {
        Constructor(_) => match self.select_user_constructor_call(
          name, None, call, expected,
        ) {
          Some(result) => result
          None => self.dispatch_symbol_call(
            symbol, call.args, call.arg_labels, call.meta,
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
              symbol, call.args, call.arg_labels, call.meta,
            )
          }
        } else {
          self.dispatch_symbol_call(
            symbol, call.args, call.arg_labels, call.meta,
          )
        }
        _ => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta,
        )
      }
      Invisible(symbol) => raise SemanticError(
        meta_diagnostic(
          call.meta, SE_MEMBER_ERROR,
          "名称“" + symbol.display_name + "”在当前包不可见",
        ),
      )
      NotAType(symbol) => match self.check_tuple_struct_call(
        symbol, call.args, call.meta,
      ) {
        Some(info) => info
        None => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta,
        )
      }
      NotFound => match self.check_builtin_generic_constructor_call(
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
/// 检查包限定类型上的关联方法调用，例如 `@float.Float::from_double`。
fn Checker::check_package_type_method_call(
  self : Checker,
  member_expr : @ast.MemberExpr,
  call : @ast.CallExpr,
) -> ExprInfo? raise SemanticError {
  let inner_member = match member_expr.object.kind {
    @ast.ExprKind::Member(inner) => inner
    _ => return None
  }
  let surface_alias = match inner_member.object.kind {
    @ast.ExprKind::PackageRef(alias) => alias
    _ => return None
  }
  let target = match self.table.resolve_package_alias(
    self.current_pkg, surface_alias,
  ) {
    Some(found) => found
    None => raise SemanticError(
      meta_diagnostic(
        call.meta, SE_UNDEFINED_NAME,
        "未定义的包别名：" + surface_alias + "",
      ),
    )
  }
  let _ = target
  let receiver_type = self.resolve_type_expr(
    @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(
        inner_member.member_name, Some(surface_alias), [],
      ),
      meta: inner_member.meta,
    },
    false,
  )
  let receiver_key = type_identity_key(receiver_type)
  let impl_key = receiver_key + "::" + member_expr.member_name
  match self.impl_methods.get(impl_key) {
    Some(impl_info) => {
      let result = self.check_function_call(
        impl_info.func_type, call.args, call.arg_labels,
        Some(impl_info.param_specs), [], call.meta,
      )
      self.record_call_resolution({
        callee_symbol_key: impl_info.symbol_key,
        callee_display_name: inner_member.member_name + "·" +
          member_expr.member_name,
        is_builtin: false,
        type_arguments: impl_info.trait_arguments,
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
  match self.check_package_type_method_call(member_expr, call) {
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
          symbol, call.args, call.arg_labels, call.meta,
        )
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_MEMBER_ERROR,
            "包“" + surface_alias + "”中的成员“" + member_expr.member_name + "”对当前包不可见",
          ),
        )
        NotAType(symbol) => self.dispatch_symbol_call(
          symbol, call.args, call.arg_labels, call.meta,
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
      match self.table.resolve_package_alias(self.current_pkg, qualifier) {
        Some(target) => {
          let actual = self.table.resolve_member_target(
            self.current_pkg, qualifier, member_expr.member_name,
          )
          match self.table.resolve_in_package(target, actual, self.current_pkg) {
            Found(symbol) => self.dispatch_symbol_call(
              symbol, call.args, call.arg_labels, call.meta,
            )
            Invisible(symbol) => raise SemanticError(
              meta_diagnostic(
                call.meta, SE_MEMBER_ERROR,
                "包“" + qualifier + "”中的成员“" + member_expr.member_name +
                "”对当前包不可见",
              ),
            )
            NotAType(symbol) => self.dispatch_symbol_call(
              symbol, call.args, call.arg_labels, call.meta,
            )
            NotFound => match resolve_builtin_scalar_type(member_expr.member_name) {
              Some(scalar_ty) if scalar_constructor_package_matches(
                target, member_expr.member_name,
              ) => self.check_scalar_constructor_call(
                scalar_ty, call, call.meta,
              )
              _ => raise SemanticError(
                meta_diagnostic(
                  call.meta, SE_UNDEFINED_NAME,
                  "包“" + qualifier + "”中未定义函数或构造子“" +
                  member_expr.member_name + "”",
                ),
              )
            }
          }
        }
        None => match self.table.resolve_type(self.current_pkg, qualifier, None) {
          Found(type_symbol) => {
            let impl_key = type_symbol.pkg + "::" + type_symbol.name + "::" +
              member_expr.member_name
            match self.impl_methods.get(impl_key) {
              Some(impl_info) => {
                let result = self.check_function_call(
                  impl_info.func_type, call.args, call.arg_labels,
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

///|
/// 按符号种类分发调用：函数、函数值名称或构造子。
fn Checker::dispatch_symbol_call(
  self : Checker,
  symbol : Symbol,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if self.check_tuple_struct_call(symbol, args, meta) is Some(result) {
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
      let result = self.check_function_call(
        func_type, args, labels, Some(info.param_specs), [], meta,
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
            ctor_symbol, args, labels, meta,
          )
        }
        _ => ()
      }
      let method_key = symbol.pkg + "::" + symbol.name + "::" + symbol.name
      match self.impl_methods.get(method_key) {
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
              call_type_arguments.push(self.subst.apply(ty))
            }
          }
          let result = self.check_function_call(
            func_type, args, labels, Some(impl_info.param_specs), [], meta,
          )
          self.record_call_resolution({
            callee_symbol_key: impl_info.symbol_key,
            callee_display_name: symbol.display_name + "·" + symbol.name,
            is_builtin: false,
            type_arguments: call_type_arguments,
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
