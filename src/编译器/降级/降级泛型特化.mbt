struct SpecCycleGuard {
  counts : Map[String, Int]
  firsts : Map[String, String]
}

let spec_cycle_guard : SpecCycleGuard = {
  counts: Map([]),
  firsts: Map([]),
}

///|
/// 同一泛型方法连续派生超过上限时视为类型实参在展开中不断增生，
/// 复用首次特化的结果，避免无限递归打穿栈。
fn spec_cycle_guard_hit(key : String) -> String? {
  let count = match spec_cycle_guard.counts.get(key) {
    Some(found) => found
    None => 0
  }
  if count < 8 {
    return None
  }
  match spec_cycle_guard.firsts.get(key) {
    Some(first) => Some(first)
    None => None
  }
}

///|
/// 登记一次新的特化后缀。
fn spec_cycle_guard_record(key : String, suffix : String) -> Unit {
  let count = match spec_cycle_guard.counts.get(key) {
    Some(found) => found
    None => 0
  }
  spec_cycle_guard.counts[key] = count + 1
  match spec_cycle_guard.firsts.get(key) {
    Some(_) => ()
    None => spec_cycle_guard.firsts[key] = suffix
  }
}

///|
/// 降级泛型特化：泛型源码函数与实现方法的单态实例化。

///|
/// 为泛型源码函数按具体类型实参生成单态函数。
fn LowerCtx::specialize_generic_function(
  self : LowerCtx,
  key : String,
  type_args : Array[Ty],
  meta : @sem.NodeMeta,
  call~ : @sem.CallExpr? = None,
  env~ : Array[LowerVar]? = None,
) -> LowerSig? {
  let item = match self.generic_sources.get(key) {
    Some(found) => found
    None => return None
  }
  let decl = match item.kind {
    @sem.TopItemKind::Function(found) => found
    _ => return None
  }
  if decl.type_params.length() == 0 {
    return None
  }
  if decl.type_params.length() != type_args.length() {
    self.report(
      meta,
      "泛型函数“" + key + "”需要 " + decl.type_params.length().to_string() +
      " 个类型实参，实际为 " + type_args.length().to_string() + " 个。",
    )
    return None
  }
  let mut unresolved = false
  for ty in type_args {
    if ty_equal(ty, @ir.TRawPtr) || ty_equal(ty, @ir.TAny) {
      unresolved = true
    }
  }
  let resolved_args : Array[Ty] = []
  if unresolved {
    let generics : Map[String, Bool] = Map([])
    for param in decl.type_params {
      generics[param.name] = true
    }
    let bindings : Map[String, Ty] = Map([])
    match (decl.return_type, self.checked_type_of(meta)) {
      (Some(ret_te), Some(concrete)) => ignore(
        self.bind_generic_type_expr(ret_te, concrete, generics, bindings),
      )
      _ => ()
    }
    for i in 0..<decl.type_params.length() {
      match bindings.get(decl.type_params[i].name) {
        Some(found) if !ty_equal(found, @ir.TRawPtr) &&
          !ty_equal(found, @ir.TAny) => resolved_args.push(found)
        _ => resolved_args.push(type_args[i])
      }
    }
    // 返回类型仍不足以定宽时，按调用点实参逐个绑定。
    match (call, env) {
      (Some(found_call), Some(found_env)) => {
        let inferred = self.infer_generic_args_from_decl(
          decl, found_call, found_env, meta,
        )
        for i in 0..<resolved_args.length() {
          if (ty_equal(resolved_args[i], @ir.TRawPtr) ||
            ty_equal(resolved_args[i], @ir.TAny)) && i < inferred.length() &&
            !ty_equal(inferred[i], @ir.TRawPtr) &&
            !ty_equal(inferred[i], @ir.TAny) {
            resolved_args[i] = inferred[i]
          }
        }
      }
      _ => ()
    }
  } else {
    for ty in type_args {
      resolved_args.push(ty)
    }
  }
  let mut suffix = key
  for ty in resolved_args {
    suffix = suffix + "|" + ty_name(ty)
  }
  match self.specialized_functions.get(suffix) {
    Some(existing) => return self.find_sig(existing)
    None => ()
  }
  let spec_name = self.fresh("__单态:")
  let saved_spec = self.specialization_types
  let saved_generic = self.generic_params
  let saved_current = self.current_function_name
  let saved_context = self.type_context_package
  let next_spec : Map[String, Ty] = Map([])
  for i in 0..<decl.type_params.length() {
    next_spec[decl.type_params[i].name] = resolved_args[i]
  }
  self.specialization_types = next_spec
  self.generic_params = Map([])
  self.type_context_package = canonical_package_of(key)
  let (ret, params) = self.resolve_decl_type(decl)
  let (fallible, errors) = self.decl_effect_info_with_key(decl, key)
  let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
  let stub = { ..new_function(spec_name, "sunlot_" + spec_name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
  for i in 0..<params.length() {
    let pname = if i < decl.params.length() { decl.params[i].name } else { "参数" + i.to_string() }
    stub.params.push({ name: pname, slot: i, ty: params[i] })
  }
  let index = self.module.add_function(stub)
  let sig : LowerSig = {
    name: spec_name,
    index,
    params,
    ret,
    fallible,
    errors,
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: self.lower_param_specs(decl.params),
  }
  self.funcs[spec_name] = sig
  self.specialized_functions[suffix] = spec_name
  self.specialize_arg_maps[spec_name] = next_spec
  let specialized_decl = { ..decl, name: spec_name }
  let saved_ignore = self.ignore_checked_metadata
  self.ignore_checked_metadata = true
  self.lower_function_impl(specialized_decl, sig)
  self.ignore_checked_metadata = saved_ignore
  self.specialization_types = saved_spec
  self.generic_params = saved_generic
  self.current_function_name = saved_current
  self.type_context_package = saved_context
  Some(sig)
}

fn base_of_method_key(key : String) -> String {
  let chars = key.to_array()
  let mut cut = chars.length()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  String::from_array(chars[0:cut])
}

///|
/// 取泛型实现方法声明的类型参数数量。
fn LowerCtx::generic_method_type_param_count(
  self : LowerCtx,
  key : String,
  method_name : String,
) -> Int {
  let item = match self.generic_sources.get(key) {
    Some(found) => found
    None => return 0
  }
  let impl_decl = match item.kind {
    @sem.TopItemKind::Impl(found) => found
    _ => return 0
  }
  for method in impl_decl.methods {
    if method.name == method_name {
      if impl_decl.type_params.length() > 0 {
        return impl_decl.type_params.length()
      }
      return method.type_params.length()
    }
  }
  0
}

///|
/// 在已知接收者类型实参基础上，按调用点信息补全实现方法其余类型实参。
fn LowerCtx::complete_generic_method_type_args(
  self : LowerCtx,
  key : String,
  method_name : String,
  known_args : Array[Ty],
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> Array[Ty] {
  let count = self.generic_method_type_param_count(key, method_name)
  if count == 0 {
    return known_args
  }
  let inferred = match self.infer_generic_method_call_args(
    key, method_name, args, meta, expected,
  ) {
    Some(found) => found
    None => []
  }
  let result : Array[Ty] = []
  for i in 0..<count {
    let candidate : Ty = if i < known_args.length() {
      known_args[i]
    } else {
      @ir.TRawPtr
    }
    if (ty_equal(candidate, @ir.TRawPtr) || ty_equal(candidate, @ir.TAny)) &&
      i < inferred.length() &&
      !ty_equal(inferred[i], @ir.TRawPtr) &&
      !ty_equal(inferred[i], @ir.TAny) {
      result.push(inferred[i])
    } else {
      result.push(candidate)
    }
  }
  result
}

///|
/// 为泛型实现方法按具体类型实参生成单态函数。
fn LowerCtx::specialize_generic_method(
  self : LowerCtx,
  key : String,
  method_name : String,
  type_args : Array[Ty],
  receiver_ty : Ty,
  meta : @sem.NodeMeta,
  call~ : @sem.CallExpr? = None,
  env~ : Array[LowerVar]? = None,
) -> LowerSig? {
  // 同一方法在特化过程中又被要求特化同一方法时，说明类型实参在展开中不断增生，
  // 复用首次特化的结果终止递归；完成后清零，正常的多实例化不受影响。
  let count = match spec_cycle_guard.counts.get(key) {
    Some(found) => found
    None => 0
  }
  if count >= 8 {
    match spec_cycle_guard.firsts.get(key) {
      Some(first_suffix) => match self.specialized_functions.get(first_suffix) {
        Some(existing) => return self.find_sig(existing)
        None => ()
      }
      None => ()
    }
  }
  if count == 0 {
    let mut suffix = key
    for ty in type_args {
      suffix = suffix + "|" + ty_name(ty)
    }
    spec_cycle_guard.firsts[key] = suffix
  }
  spec_cycle_guard.counts[key] = count + 1
  let result = self.specialize_generic_method_inner(
    key, method_name, type_args, receiver_ty, meta, call~, env~,
  )
  spec_cycle_guard.counts[key] = 0
  result
}

///|
/// 泛型实现方法的单态实例化主体。
fn LowerCtx::specialize_generic_method_inner(
  self : LowerCtx,
  key : String,
  method_name : String,
  type_args : Array[Ty],
  receiver_ty : Ty,
  meta : @sem.NodeMeta,
  call~ : @sem.CallExpr? = None,
  env~ : Array[LowerVar]? = None,
) -> LowerSig? {
  let item = match self.generic_sources.get(key) {
    Some(found) => found
    None => return None
  }
  let impl_decl = match item.kind {
    @sem.TopItemKind::Impl(found) => found
    _ => return None
  }
  let mut found_method : @sem.FunctionDecl? = None
  for method in impl_decl.methods {
    if method.name == method_name {
      found_method = Some(method)
    }
  }
  let method = match found_method {
    Some(found) => found
    None => return None
  }
  let impl_type_params = if impl_decl.type_params.length() > 0 {
    impl_decl.type_params
  } else {
    method.type_params
  }
  if impl_type_params.length() != type_args.length() {
    self.report(
      meta,
      "泛型实现方法“" + method_name + "”需要 " +
      impl_type_params.length().to_string() + " 个类型实参，实际为 " +
      type_args.length().to_string() + " 个。",
    )
    return None
  }
  let refined_args : Array[Ty] = []
  for ty in type_args {
    refined_args.push(ty)
  }
  let mut origin_args : Array[Ty] = []
  match self.generic_type_origin(receiver_ty) {
    Some((_, found)) => origin_args = found
    None => ()
  }
  for i in 0..<refined_args.length() {
    if (ty_equal(refined_args[i], @ir.TRawPtr) ||
      ty_equal(refined_args[i], @ir.TAny)) &&
      i < origin_args.length() &&
      !ty_equal(origin_args[i], @ir.TRawPtr) &&
      !ty_equal(origin_args[i], @ir.TAny) {
      refined_args[i] = origin_args[i]
    }
  }
  let resolved_args = refined_args
  // 实参未定且调用点可用时，按调用点实参逐个绑定。
  let resolved_args = resolved_args
  match (call, env) {
    (Some(found_call), Some(found_env)) => {
      let mut has_unresolved = false
      for ty in resolved_args {
        if ty_equal(ty, @ir.TRawPtr) || ty_equal(ty, @ir.TAny) {
          has_unresolved = true
        }
      }
      if has_unresolved {
        let inferred = self.infer_generic_args_from_decl(
          method, found_call, found_env, meta,
        )
        for i in 0..<resolved_args.length() {
          if (ty_equal(resolved_args[i], @ir.TRawPtr) ||
            ty_equal(resolved_args[i], @ir.TAny)) && i < inferred.length() &&
            !ty_equal(inferred[i], @ir.TRawPtr) &&
            !ty_equal(inferred[i], @ir.TAny) {
            resolved_args[i] = inferred[i]
          }
        }
      }
    }
    _ => {
      // 无调用点时按已检查的期望类型绑定，覆盖关联构造一类没有实参可推断的路径。
      let mut has_unresolved = false
      for ty in resolved_args {
        if ty_equal(ty, @ir.TRawPtr) || ty_equal(ty, @ir.TAny) {
          has_unresolved = true
        }
      }
      if has_unresolved {
        let generics : Map[String, Bool] = Map([])
        for param in impl_type_params {
          generics[param.name] = true
        }
        let bindings : Map[String, Ty] = Map([])
        match (method.return_type, self.checked_type_of(meta)) {
          (Some(te), Some(ty)) =>
            ignore(self.bind_generic_type_expr(te, ty, generics, bindings))
          _ => ()
        }
        for i in 0..<impl_type_params.length() {
          if i < resolved_args.length() &&
            (ty_equal(resolved_args[i], @ir.TRawPtr) ||
              ty_equal(resolved_args[i], @ir.TAny)) {
            match bindings.get(impl_type_params[i].name) {
              Some(found) if !ty_equal(found, @ir.TRawPtr) &&
                !ty_equal(found, @ir.TAny) => resolved_args[i] = found
              _ => ()
            }
          }
        }
      }
    }
  }
  let mut suffix = key
  for ty in resolved_args {
    suffix = suffix + "|" + ty_name(ty)
  }
  match self.specialized_functions.get(suffix) {
    Some(existing) => return self.find_sig(existing)
    None => ()
  }
  let spec_name = self.fresh("__单态方法:")
  let saved_spec = self.specialization_types
  let saved_generic = self.generic_params
  let saved_current = self.current_function_name
  let saved_context = self.type_context_package
  let next_spec : Map[String, Ty] = Map([])
  for i in 0..<impl_type_params.length() {
    next_spec[impl_type_params[i].name] = resolved_args[i]
  }
  self.specialization_types = next_spec
  self.generic_params = Map([])
  self.type_context_package = canonical_package_of(base_of_method_key(key))
  self.specialize_arg_maps[spec_name] = next_spec
  let bound = lower_bind_impl_self(method, impl_decl.for_type)
  let trait_method : @sem.MethodSig? = match impl_decl.trait_type {
    Some(trait_te) => match trait_te.kind {
      @sem.TypeKind::Named(trait_name, _, _) =>
        self.trait_methods.get(trait_name + "::" + method_name)
      _ => None
    }
    None => None
  }
  let mut bound = bound
  match trait_method {
    Some(tm) => if bound.effect is None && tm.effect is Some(_) {
      bound = { ..bound, effect: tm.effect }
    }
    None => ()
  }
  // 缺省方法体只在语义侧带完整签名：源码参数缺标注时按已检查签名补齐。
  let checked_sig = self.checked_function_types.get(checked_meta_key(method.meta))
  let params : Array[Ty] = []
  for index in 0..<bound.params.length() {
    let param = bound.params[index]
    let ty = match param.type_expr {
      Some(te) => self.resolve_type(te)
      None => match trait_method {
        Some(tm) if index < tm.params.length() => match tm.params[index].type_expr {
          Some(te) => self.resolve_type(lower_subst_self_type(te, impl_decl.for_type))
          None => if index == 0 { receiver_ty } else { @ir.TRawPtr }
        }
        _ => match checked_sig {
          Some(sig) if index < sig.params.length() =>
            self.semantic_ty_to_ir(sig.params[index])
          _ => if index == 0 { receiver_ty } else { @ir.TRawPtr }
        }
      }
    }
    params.push(ty)
  }
  let ret = match bound.return_type {
    Some(te) => self.resolve_type(te)
    None => match trait_method {
      Some(tm) => match tm.return_type {
        Some(te) => self.resolve_type(lower_subst_self_type(te, impl_decl.for_type))
        None => {
          self.report(
            meta,
            "泛型实现方法“" + method_name + "”缺少显式返回类型，无法完成单态化。",
          )
          self.specialization_types = saved_spec
          self.generic_params = saved_generic
          self.current_function_name = saved_current
          self.type_context_package = saved_context
          return None
        }
      }
      None => match checked_sig {
        Some(sig) => self.semantic_ty_to_ir(sig.ret)
        None => {
          self.report(
            meta,
            "泛型实现方法“" + method_name + "”缺少显式返回类型，无法完成单态化。",
          )
          self.specialization_types = saved_spec
          self.generic_params = saved_generic
          self.current_function_name = saved_current
          self.type_context_package = saved_context
          return None
        }
      }
    }
  }
  let (fallible, errors) = self.decl_effect_info_with_key(bound, key)
  let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
  let stub = { ..new_function(spec_name, "sunlot_" + spec_name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
  for i in 0..<params.length() {
    let pname = if i < bound.params.length() { bound.params[i].name } else { "参数" + i.to_string() }
    stub.params.push({ name: pname, slot: i, ty: params[i] })
  }
  let index = self.module.add_function(stub)
  let sig : LowerSig = {
    name: spec_name,
    index,
    params,
    ret,
    fallible,
    errors,
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: self.lower_param_specs(bound.params),
  }
  self.funcs[spec_name] = sig
  self.specialized_functions[suffix] = spec_name
  let specialized_decl = { ..bound, name: spec_name }
  let saved_ignore = self.ignore_checked_metadata
  self.ignore_checked_metadata = true
  self.lower_function_impl(specialized_decl, sig)
  self.ignore_checked_metadata = saved_ignore
  self.specialization_types = saved_spec
  self.generic_params = saved_generic
  self.current_function_name = saved_current
  self.type_context_package = saved_context
  Some(sig)
}
