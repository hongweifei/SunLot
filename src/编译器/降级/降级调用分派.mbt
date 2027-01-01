///|
/// 降级调用分派：按调用形态分发到函数、成员、内建与构造调用。

///|
/// 构造迭代器闭包值：首实参为步进函数，其余实参作为闭包捕获进入环境元组。
fn LowerCtx::lower_iter_constructor_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  // 元素类型来自调用点期望或已检查类型；都不能确定时用原始指针占位。
  let from_expected = match expected {
    Some(ty) => self.iter_elem_of_ty(ty)
    None => None
  }
  let elem_ty = match from_expected {
    Some(elem) => elem
    None => match self.checked_type_of(meta) {
      Some(ty) => match self.iter_elem_of_ty(ty) {
        Some(elem) => elem
        None => @ir.TRawPtr
      }
      None => @ir.TRawPtr
    }
  }
  let step_expected = @ir.TFunc([], @ir.TOption(elem_ty), [])
  let (closure, _) = self.lower_expr(b, env, call.args[0], Some(step_expected))
  for i in 1..<call.args.length() {
    let _ = self.lower_expr(b, env, call.args[i], None)
  }
  self.wrap_iter_closure(b, closure, elem_ty, meta)
}

/// 从语义实现符号键提取当前包内使用的本地符号键。
fn local_impl_symbol(qualified : String) -> String {
  let marker = "#impl:"
  let marker_chars = marker.to_array()
  let chars = qualified.to_array()
  let mut found = -1
  if chars.length() >= marker_chars.length() {
    for i in 0..=(chars.length() - marker_chars.length()) {
      let mut same = true
      for j in 0..<marker_chars.length() {
        if chars[i + j] != marker_chars[j] {
          same = false
        }
      }
      if same {
        found = i
      }
    }
  }
  if found < 0 {
    return qualified
  }
  let suffix = String::from_array(chars[(found + 6):chars.length()])
  let parts : Array[String] = []
  for part in suffix.split("::") {
    parts.push(part.to_string())
  }
  if parts.length() >= 2 {
    "#impl:" + parts[parts.length() - 2] + "::" + parts[parts.length() - 1]
  } else {
    qualified
  }
}


///|
/// 把带包前缀的符号键映射为当前模块内的本地函数键。
fn local_symbol_key_for_package(qualified : String, pkg : String) -> String {
  if pkg.length() > 0 && @pub.text_starts_with(qualified, pkg + "::") {
    String::from_array(qualified.to_array()[pkg.length() + 2:qualified.to_array().length()])
  } else {
    qualified
  }
}

///|
/// 降低跨包限定类型方法、关联方法以及特质静态调用。
fn LowerCtx::lower_package_type_member_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let (alias, type_name, method_name) = match call.callee.kind {
    @sem.ExprKind::Member(outer) => match outer.object.kind {
      @sem.ExprKind::Member(inner) => match inner.object.kind {
        @sem.ExprKind::PackageRef(alias) => (alias, inner.member_name, outer.member_name)
        _ => return None
      }
      _ => return None
    }
    _ => return None
  }
  // 包限定成员为常量值时按接收者方法调用处理，例如 `@byte.MAX_VALUE.to_int()`。
  if self.package_member_is_value(alias, type_name) {
    return None
  }
  let resolution = self.checked_calls.get(checked_meta_key(meta))
  let _ = (alias, type_name)
  let trait_method : String? = match resolution {
    Some(found) => found.trait_method_name
    None => None
  }
  let method_display = match trait_method {
    Some(found) => found
    None => method_name
  }
  if type_name == "UninitializedArray" && method_name == "make_and_blit" {
    return Some(self.lower_uninitialized_make_and_blit(
      b, env, call, meta, expected,
    ))
  }
  if type_name.length() > 0 && method_display.length() > 0 {
    match self.lower_generic_associated_call(
      b, env, type_name + "::" + method_display, call, meta, expected,
    ) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  match resolution {
    Some(found) => if found.trait_dispatch && found.impl_target is None {
      if call.args.length() == 0 {
        self.report(meta, "特质静态调用“" + method_display + "”缺少接收者实参。")
        let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
        return Some((lower_default_value(self, b, ty, meta), ty))
      }
      let (rv, rv_ty) = self.lower_expr(b, env, call.args[0], None)
      match self.lower_trait_method_dispatch(
        b, env, rv, rv_ty, method_display, call, meta, expected,
      ) {
        Some(result) => return Some(result)
        None => ()
      }
    } else {
      ()
    }
    None => ()
  }
  let symbol_key = match resolution {
    Some(found) => if found.impl_target is Some(target) {
      target
    } else {
      found.callee_symbol_key
    }
    None => ""
  }
  let candidates : Array[String] = []
  if symbol_key.length() > 0 {
    candidates.push(symbol_key)
    candidates.push(lower_stripped_impl_symbol(symbol_key))
    candidates.push(local_impl_symbol(symbol_key))
    candidates.push(local_symbol_key_for_package(symbol_key, self.current_package_path))
    candidates.push(local_symbol_key_for_package(local_impl_symbol(symbol_key), self.current_package_path))
    // 导入包的类型关联函数在泛型源码仓库中以 `包::类型::方法` 登记，
    // 而调用记录保存的是 `包::#impl:类型::方法`；两种键都要尝试。
    if symbol_key.contains("#impl:") {
      let parts : Array[String] = []
      for part in symbol_key.split("#impl:") {
        parts.push(part.to_string())
      }
      if parts.length() == 2 && parts[1].contains("::") {
        candidates.push(parts[0] + parts[1])
      }
    }
  }
  if alias.length() > 0 && type_name.length() > 0 {
    match self.resolve_package_target(alias) {
      Some(target) => {
        candidates.push(target + "::" + type_name + "::" + method_name)
        candidates.push(target + "::#impl:" + type_name + "::" + method_name)
      }
      None => ()
    }
  }
  let type_args : Array[Ty] = match resolution {
    Some(found) => {
      let converted : Array[Ty] = []
      for ty in found.type_arguments {
        converted.push(self.semantic_ty_to_ir(ty))
      }
      converted
    }
    None => []
  }
  for key in candidates {
    if key.length() == 0 {
      continue
    }
    if self.generic_sources.get(key) is Some(item) {
      let matches_shape = match item.kind {
        @sem.TopItemKind::Function(decl) => decl.type_params.length() == type_args.length()
        _ => false
      }
      if matches_shape {
        match self.specialize_generic_function(key, type_args, meta, call=Some(call), env=Some(env)) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, call.args, call.arg_labels, call.arg_optionals,
              None, meta,
            )
            return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
          }
          None => ()
        }
      }
    }
    match self.find_sig(key) {
      Some(sig) => {
        let (vals, tys) = self.lower_call_sig_arguments(
          b, env, sig, call.args, call.arg_labels, call.arg_optionals,
          None, meta,
        )
        return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
      }
      None => ()
    }
    match self.linked_signatures.get(key) {
      Some(decl) =>
        return Some(self.lower_linked_call(b, env, key, decl, call, meta))
      None => ()
    }
  }
  // 默认处理按类型名与方法名匹配已登记的导入签名或泛型源码。
  let suffix = "::" + type_name + "::" + method_name
  let impl_suffix = "::#impl:" + type_name + "::" + method_name
  for key in self.linked_signatures.keys() {
    if @pub.text_ends_with(key, suffix) || @pub.text_ends_with(key, impl_suffix) {
      match self.linked_signatures.get(key) {
        Some(decl) =>
          return Some(self.lower_linked_call(b, env, key, decl, call, meta))
        None => ()
      }
    }
  }
  for key in self.generic_sources.keys() {
    if @pub.text_ends_with(key, suffix) || @pub.text_ends_with(key, impl_suffix) {
      let item = match self.generic_sources.get(key) {
        Some(found) => found
        None => continue
      }
      let matches_shape = match item.kind {
        @sem.TopItemKind::Function(decl) => decl.type_params.length() == type_args.length()
        _ => false
      }
      if matches_shape {
        match self.specialize_generic_function(key, type_args, meta, call=Some(call), env=Some(env)) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, call.args, call.arg_labels, call.arg_optionals,
              None, meta,
            )
            return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
          }
          None => ()
        }
      }
    }
  }
  let fallback_ty = match expected { Some(t) => t; None => @ir.TRawPtr }
  self.report(
    meta,
    "包限定类型方法“@" + alias + "." + type_name + "::" + method_name +
    "”未找到可用的源码实现或链接签名。",
  )
  Some((lower_default_value(self, b, fallback_ty, meta), fallback_ty))
}

///|
/// 去掉实现符号键中的包路径限定。
fn lower_stripped_impl_symbol(qualified : String) -> String {
  let marker = "#impl:"
  let chars = qualified.to_array()
  let marker_chars = marker.to_array()
  let mut found = -1
  if chars.length() >= marker_chars.length() {
    for i in 0..=(chars.length() - marker_chars.length()) {
      let mut same = true
      for j in 0..<marker_chars.length() {
        if chars[i + j] != marker_chars[j] {
          same = false
        }
      }
      if same {
        found = i
      }
    }
  }
  if found < 0 {
    return qualified
  }
  let rest = String::from_array(chars[found:chars.length()])
  // 实现符号中类型标识本身可带包前缀，取最后两段组成本地方法键。
  let parts : Array[String] = []
  for part in rest.split("::") {
    parts.push(part.to_string())
  }
  if parts.length() >= 3 {
    let type_part = parts[parts.length() - 2]
    let method_part = parts[parts.length() - 1]
    let type_short = if type_part.contains("/") {
      let sub = type_part.split("/")
      let collected : Array[String] = []
      for s in sub { collected.push(s.to_string()) }
      collected[collected.length() - 1]
    } else {
      type_part
    }
    "#impl:" + type_short + "::" + method_part
  } else {
    rest
  }
}

fn LowerCtx::lower_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  // 无实参的特质静态方法按期望类型派发，例如 `Default::default()`。
  match call.callee.kind {
    @sem.ExprKind::Member(member) => match member.object.kind {
      @sem.ExprKind::Var(type_name) =>
        if call.args.length() == 0 && self.name_is_trait(type_name) {
          let target_ty = match expected {
            Some(found) => Some(found)
            None => self.checked_type_of(meta)
          }
          match target_ty {
            Some(found) =>
              match self.lower_trait_static_by_type(
                b, env, found, member.member_name, meta, expected,
              ) {
                Some(result) => return result
                None => ()
              }
            None => ()
          }
        }
      _ => ()
    }
    _ => ()
  }
  // 类型参数限定的特质方法调用 `T::方法(...)`：限定名不是局部变量且属于当前
  // 单态实例的类型参数时，有实参按首个实参派发，无实参按具体化类型派发。
  match call.callee.kind {
    @sem.ExprKind::Member(member) => match member.object.kind {
      @sem.ExprKind::Var(type_name) => {
        if find_lower_var(env, type_name) is None {
          match self.specialization_types.get(type_name) {
            Some(concrete) => {
              if call.args.length() == 0 {
                let result_ty = match expected {
                  Some(found) => found
                  None => match self.checked_type_of(meta) {
                    Some(found) => found
                    None => concrete
                  }
                }
                match self.lower_user_operator_call(
                  b, member.member_name, [], [], concrete, result_ty, meta,
                ) {
                  Some(found) => return found
                  None => ()
                }
              } else {
                let (rv, rv_ty) = self.lower_expr(b, env, call.args[0], None)
                match self.lower_trait_method_dispatch(
                  b, env, rv, rv_ty, member.member_name, call, meta, expected,
                ) {
                  Some(found) => return found
                  None => ()
                }
              }
            }
            None => ()
          }
        }
      }
      _ => ()
    }
    _ => ()
  }
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) => if @sem.sun_internal_call(callee_name) {
      return self.lower_sun_internal_call(b, env, callee_name, call, meta)
    }
    _ => ()
  }
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) => if @sem.sun_container_builtin(
      callee_name,
    ) {
      return self.lower_sun_container_builtin(
        b, env, callee_name, call, meta,
      )
    }
    _ => ()
  }
  match self.lower_package_type_member_call(b, env, call, meta, expected) {
    Some(found) => return found
    None => ()
  }
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) if callee_name == "UninitializedArray::make_and_blit" =>
      return self.lower_uninitialized_make_and_blit(
        b, env, call, meta, expected,
      )
    @sem.ExprKind::Member(member) if member.member_name == "make_and_blit" => {
      let is_uninit = match member.object.kind {
        @sem.ExprKind::Var(type_name) => type_name == "UninitializedArray"
        _ => false
      }
      if is_uninit {
        return self.lower_uninitialized_make_and_blit(
          b, env, call, meta, expected,
        )
      }
    }
    _ => ()
  }
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) => {
      match find_lower_var(env, callee_name) {
        Some((_, item)) => match item.ty {
          @ir.TFunc(_, _, _) =>
            return self.lower_function_value_call(b, env, call, meta, item.ty)
          _ => ()
        }
        None => ()
      }
      match self.lower_builtin_container_constructor(
        b, env, callee_name, call, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
      match self.lower_generic_associated_call(
        b, env, callee_name, call, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
      match self.lower_qualified_scalar_call(
        b, env, callee_name, call, meta,
      ) {
        Some(found) => return found
        None => ()
      }
      match scalar_conversion_target(callee_name) {
        Some(target_ty) if call.args.length() == 1 &&
          find_lower_var(env, callee_name) is None &&
          self.find_sig(callee_name) is None => {
          // 期望类型是枚举且名字是该枚举的变体构造子（与内建类型同名，如
          // `Char(RecharSet)`）：按枚举构造处理，优先于内建类型转换。
          // 期望类型未由调用点给出时（如元组元素、词法扫描分支体），按已检查类型判定。
          let expected_enum = match expected {
            Some(@ir.TEnum(id)) => Some(id)
            None => match self.checked_type_of(meta) {
              Some(@ir.TEnum(id)) => Some(id)
              _ => None
            }
            _ => None
          }
          match expected_enum {
            Some(id) => {
              let variants = self.variant_names_for(id)
              let mut tag = -1
              for i in 0..<variants.length() {
                if variants[i] == callee_name {
                  tag = i
                }
              }
              if tag >= 0 {
                let payload_tys = self.enum_payload_types_for(id, callee_name)
                let vals : Array[@ir.ValueId] = []
                for i in 0..<call.args.length() {
                  let exp = if i < payload_tys.length() {
                    Some(payload_tys[i])
                  } else {
                    None
                  }
                  let (v, vt) = self.lower_expr(b, env, call.args[i], exp)
                  match exp {
                    Some(et) => vals.push(lower_coerce(self, b, v, vt, et, meta))
                    None => vals.push(v)
                  }
                }
                let rty = @ir.TEnum(id)
                let r = b.new_value(rty)
                b.emit(instr_enum_new(r, id, tag, vals))
                return (r, rty)
              }
            }
            _ => ()
          }
          let (value, value_ty) = self.lower_expr(b, env, call.args[0], None)
          let out = lower_coerce(self, b, value, value_ty, target_ty, meta)
          return (out, target_ty)
        }
        _ => ()
      }
      if callee_name == "Iter" &&
        self.find_sig(callee_name) is None &&
        find_lower_var(env, callee_name) is None && call.args.length() >= 1 {
        return self.lower_iter_constructor_call(b, env, call, meta, expected)
      }
      if callee_name == "StringBuilder" &&
        self.find_sig(callee_name) is None &&
        self.struct_ids.get(callee_name) is None &&
        find_lower_var(env, callee_name) is None {
        return self.lower_string_builder_new(b, meta)
      }
      if callee_name.contains("::") {
        let method_name = associated_last_segment(callee_name)
        let qualifier = lower_name_prefix(callee_name)
        let is_trait = self.trait_names.get(qualifier) is Some(_) ||
          qualifier == "Debug" || qualifier == "Show" ||
          qualifier == "Eq" || qualifier == "Compare" ||
          qualifier == "Hash" || qualifier == "Default"
        if is_trait && call.args.length() > 0 {
          let (rv, rv_ty) = self.lower_expr(b, env, call.args[0], None)
          match self.lower_trait_method_dispatch(
            b, env, rv, rv_ty, method_name, call, meta, expected,
          ) {
            Some(found) => return found
            None => ()
          }
        }
      }
      match self.trait_function_decls.get(callee_name) {
        Some(trait_decl) => {
          let is_param = find_lower_var(env, callee_name) is Some(_)
          if !is_param {
            return self.lower_trait_object_function_call(
              b, env, call, trait_decl, meta, expected,
            )
          }
        }
        None => ()
      }
      // 本地泛型函数按调用点语义给出的类型实参单态化，避免把泛型返回值退化为原始指针。
      if find_lower_var(env, callee_name) is None {
        match self.checked_calls.get(checked_meta_key(meta)) {
          Some(resolution) if resolution.type_arguments.length() > 0 ||
            resolution.callee_symbol_key.length() > 0 => {
            let ir_args : Array[Ty] = []
            for sem_ty in resolution.type_arguments {
              ir_args.push(self.semantic_ty_to_ir(sem_ty))
            }
            let candidate_keys : Array[String] = [
              resolution.callee_symbol_key,
              self.current_package_path + "::" + callee_name,
              callee_name,
            ]
            for key in candidate_keys {
              if key.length() == 0 {
                continue
              }
              match self.generic_sources.get(key) {
                Some(item) => match item.kind {
                  @sem.TopItemKind::Function(decl) => {
                    let mut use_args = ir_args
                    if decl.type_params.length() > 0 {
                      let inferred = self.infer_generic_args_from_call(
                        decl, call, meta,
                      )
                      if use_args.length() == 0 {
                        use_args = inferred
                      } else {
                        for i in 0..<use_args.length() {
                          if i < inferred.length() &&
                            ty_equal(use_args[i], @ir.TRawPtr) &&
                            !ty_equal(inferred[i], @ir.TRawPtr) {
                            use_args[i] = inferred[i]
                          }
                        }
                      }
                    }
                    if decl.type_params.length() == use_args.length() && use_args.length() > 0 {
                      match self.specialize_generic_function(key, use_args, meta, call=Some(call), env=Some(env)) {
                        Some(sig) => {
                          let (vals, tys) = self.lower_call_sig_arguments(
                            b, env, sig, call.args, call.arg_labels, call.arg_optionals,
                            None, meta,
                          )
                          return self.call_named(b, sig.name, vals, tys, meta, expected)
                        }
                        None => ()
                      }
                    }
                  }
                  _ => ()
                }
                None => ()
              }
            }
          }
          _ => ()
        }
      }
      if self.local_call_targets.length() > 0 {
        let targets = self.local_call_targets[self.local_call_targets.length() - 1]
        match targets.get(callee_name) {
          Some(target_name) =>
            return self.lower_local_direct_call(
              b, env, call, target_name, meta, expected,
            )
          None => ()
        }
      }
    }
    _ => ()
  }
  let mut name = ""
  let mut receiver : @ir.ValueId? = None
  let mut package_type_qualified = false
  match call.callee.kind {
    @sem.ExprKind::Var(n) => name = n
    @sem.ExprKind::Member(member) => {
      match member.object.kind {
        @sem.ExprKind::Member(inner) => match inner.object.kind {
          @sem.ExprKind::PackageRef(alias) =>
            // 包限定成员为常量值时接收者按值降级，其余按包限定类型处理。
            package_type_qualified = !self.package_member_is_value(
              alias, inner.member_name,
            )
          _ => ()
        }
        _ => ()
      }
      match member.object.kind {
        @sem.ExprKind::Var(type_name) => {
          // 同名局部变量遮蔽类型名：成员调用按接收者方法分派，不走类型静态分派。
          let is_trait = find_lower_var(env, type_name) is None &&
            (self.trait_names.get(type_name) is Some(_) ||
              type_name == "Debug" || type_name == "Show" ||
              type_name == "Eq" || type_name == "Compare" ||
              type_name == "Hash" || type_name == "Default")
          if is_trait && call.args.length() > 0 {
            let (rv, rv_ty) = self.lower_expr(b, env, call.args[0], None)
            match self.lower_trait_method_dispatch(
              b, env, rv, rv_ty, member.member_name, call, meta, expected,
            ) {
              Some(found) => return found
              None => ()
            }
          }
          // `Default::default()` 无接收者，按期望类型构造零值。
          if is_trait && call.args.length() == 0 &&
            (member.member_name == "default" || member.member_name == "默认") {
            match expected {
              Some(found) =>
                return (lower_default_value(self, b, found, meta), found)
              None => ()
            }
          }
        }
        _ => ()
      }
      match member.object.kind {
        @sem.ExprKind::PackageRef(alias) =>
          return self.lower_package_call(
            b, env, alias, member.member_name, call, meta, expected,
          )
        @sem.ExprKind::Var(type_name) if find_lower_var(env, type_name) is None => {
          let generic_kind = @sem.resolve_builtin_generic(type_name)
          if generic_kind is Some(@sem.BuiltinGeneric::MapKind) &&
            member.member_name == "from_iter" {
            return self.lower_map_from_iter_call(b, env, call, meta, expected)
          }
          if member.member_name == "makei" && type_name == "FixedArray" {
            return self.lower_array_makei_call(b, env, call, meta, expected)
          }
          if member.member_name == "from_array" {
            if type_name == "String" {
              return self.lower_static_string_from_array(b, env, call, meta)
            }
            if type_name == "ReadOnlyArray" || type_name == "ArrayView" ||
              type_name == "MutArrayView" || type_name == "ArrayViewMut" {
              return self.lower_static_view_from_array(
                b, env, call, meta, expected,
              )
            }
            if type_name == "FixedArray" {
              return self.lower_fixed_array_from_view(
                b, env, call, meta, expected,
              )
            }
          }
          if (member.member_name == "from_iter" ||
            member.member_name == "from_iterator") && type_name == "String" {
            return self.lower_static_string_from_iter(b, env, call, meta)
          }
          match @builtin.resolve_builtin_function(type_name + "::" + member.member_name) {
            Some(func) =>
              return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
            None => ()
          }
        }
        _ => ()
      }
      name = member.member_name
      if self.ctor_owner.get(member.member_name) is Some(_) {
        // 枚举构造子的类型名前缀用于限定，运行时直接使用构造子值。
      } else {
        match member.object.kind {
          @sem.ExprKind::Var(type_name) => {
            let builtin_error_ctor = match self.checked_calls.get(
              checked_meta_key(meta),
            ) {
              Some(resolution) => resolution.is_builtin &&
                (resolution.callee_display_name == "报错" ||
                  resolution.callee_symbol_key == "报错")
              None => false
            }
            let context_type_visible = self.ignore_checked_metadata &&
              self.type_context_package.length() > 0 &&
              self.imported_types.get(
                self.type_context_package + "::" + type_name,
              ) is Some(_)
            let is_local_variable = find_lower_var(env, type_name) is Some(_)
            let mut is_type = !is_local_variable &&
              (self.struct_ids.get(type_name) is Some(_) ||
                self.enum_ids.get(type_name) is Some(_) ||
                self.aliases.get(type_name) is Some(_) ||
                @sem.resolve_builtin_generic(type_name) is Some(_) ||
                @sem.is_builtin_type_name(type_name) ||
                builtin_error_ctor || context_type_visible)
            if !is_local_variable {
              match self.impl_methods.get(type_name + "::" + member.member_name) {
                Some(symbol) => {
                  name = symbol
                  is_type = true
                }
                None => ()
              }
            }
            if is_type {
              let combined = type_name + "." + member.member_name
              if name.length() == 0 && self.find_sig(combined) is Some(_) {
                name = combined
              }
              if name.length() > 0 && self.find_sig(name) is None &&
                self.ignore_checked_metadata &&
                self.type_context_package.length() > 0 {
                let qualified = type_name + "::" + member.member_name
                let impl_qualified = "#impl:" + qualified
                let context_key = self.type_context_package + "::" + qualified
                let impl_context_key = self.type_context_package + "::" + impl_qualified
                if self.find_sig(context_key) is Some(_) ||
                  self.linked_signatures.get(context_key) is Some(_) ||
                  self.generic_sources.get(context_key) is Some(_) {
                  name = context_key
                } else if self.find_sig(impl_context_key) is Some(_) ||
                  self.linked_signatures.get(impl_context_key) is Some(_) ||
                  self.generic_sources.get(impl_context_key) is Some(_) {
                  name = impl_context_key
                } else if self.find_sig(qualified) is Some(_) {
                  name = qualified
                } else if self.find_sig(impl_qualified) is Some(_) {
                  name = impl_qualified
                } else if type_name == "Failure" || type_name == "报错" ||
                  type_name == "Error" || type_name == "错误" {
                  // 内建错误类型的关联构造由语言层提供，不登记源码链接项。
                  name = "报错"
                } else {
                  // 单态化方法体引用的所属包关联函数不在接口摘要中时，
                  // 按调用点实参类型登记外部函数链接项，由合并阶段改写为真实调用。
                  let arg_vals : Array[@ir.ValueId] = []
                  let arg_tys : Array[Ty] = []
                  for arg in call.args {
                    let (v, t) = self.lower_expr(b, env, arg, None)
                    arg_vals.push(v)
                    arg_tys.push(t)
                  }
                  let stub_ret = match expected {
                    Some(t) => t
                    None => @ir.TRawPtr
                  }
                  // 内建容器名别名（`UninitializedArray` ≡ 定长数组 ≡ `FixedArray`）：
                  // 按别名查泛型源/链接签名，命中后按调用点特化或链接。
                  let mut alias_handled = false
                  let alias_names : Array[String] = [
                    "FixedArray", "定长表", "Array", "表",
                    "UninitializedArray", "未初始化数组",
                  ]
                  for alias_name in alias_names {
                    if !alias_handled {
                      let gkey = self.type_context_package + "::" + alias_name +
                        "::" + member.member_name
                      let gkey_impl = self.type_context_package + "::#impl:" +
                        alias_name + "::" + member.member_name
                      for key_form in [gkey, gkey_impl] {
                        match self.generic_sources.get(key_form) {
                          Some(item) => match item.kind {
                            @sem.TopItemKind::Function(decl) => if decl.type_params.length() > 0 {
                              let type_args = self.infer_generic_args_from_call_with_env(
                                decl, call, env, expected, meta,
                              )
                              match self.specialize_generic_function(
                                key_form, type_args, meta, call=Some(call), env=Some(env),
                              ) {
                                Some(sig) => {
                                  let (vals, tys) = self.lower_call_sig_arguments(
                                    b, env, sig, call.args, call.arg_labels,
                                    call.arg_optionals, None, meta,
                                  )
                                  alias_handled = true
                                  return self.call_named(
                                    b, sig.name, vals, tys, meta, expected,
                                  )
                                }
                                None => ()
                              }
                            }
                            _ => ()
                          }
                          None => ()
                        }
                        match self.linked_signatures.get(key_form) {
                          Some(decl) => {
                            alias_handled = true
                            return self.lower_linked_call(
                              b, env, key_form, decl, call, meta,
                            )
                          }
                          None => ()
                        }
                      }
                    }
                  }
                  let _ = alias_handled
                  let sig = self.ensure_linked_stub(
                    impl_context_key, false, stub_ret, arg_tys, [], meta,
                  )
                  let result = if ty_equal(sig.ret, @ir.TUnit) {
                    @ir.ValueId::from_int(-1)
                  } else {
                    b.new_value(sig.ret)
                  }
                  b.emit(instr_call(sig.index, arg_vals, result))
                  return (result, sig.ret)
                }
              }
            } else {
              let (rv, rv_ty) = self.lower_expr(b, env, member.object, None)
              receiver = Some(rv)
              match self.lower_find_impl_method(rv_ty, member.member_name) {
                Some(symbol) =>
                  match self.find_sig(symbol) {
                    Some(sig) => {
                      let cand_arg_tys : Array[Ty?] = [Some(rv_ty)]
                      for item in call.args {
                        cand_arg_tys.push(self.infer_expr_type(env, item))
                      }
                      if self.lower_sig_accepts(sig, cand_arg_tys) {
                        name = symbol
                      }
                    }
                    None => name = symbol
                  }
                None => ()
              }
            }
          }
          _ => if !package_type_qualified {
            let (rv, rv_ty) = self.lower_expr(b, env, member.object, None)
            receiver = Some(rv)
            match self.lower_find_impl_method(rv_ty, member.member_name) {
              Some(symbol) =>
                match self.find_sig(symbol) {
                  Some(sig) => {
                    let cand_arg_tys : Array[Ty?] = [Some(rv_ty)]
                    for item in call.args {
                      cand_arg_tys.push(self.infer_expr_type(env, item))
                    }
                    if self.lower_sig_accepts(sig, cand_arg_tys) {
                      name = symbol
                    }
                  }
                  None => name = symbol
                }
              None => ()
            }
          }
        }
      }
    }
    @sem.ExprKind::FunctionRef(inner) => match inner.kind {
      @sem.ExprKind::Var(n) => name = n
      _ => ()
    }
    _ => ()
  }
  match call.callee.kind {
    @sem.ExprKind::Var(callee_name) => if callee_name.contains("::") &&
      @builtin.resolve_builtin_function(callee_name) is None &&
      self.find_sig(callee_name) is None && call.args.length() > 0 {
      let method_name = lower_last_name_segment(callee_name)
      let qualifier = lower_name_prefix(callee_name)
      match self.impl_methods.get(qualifier + "::" + method_name) {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, call.args, call.arg_labels, call.arg_optionals,
        None, meta,
            )
            return self.call_named(b, sig.name, vals, tys, meta, expected)
          }
          None => ()
        }
        None => ()
      }
      match self.infer_expr_type(env, call.args[0]) {
        Some(arg_ty) => {
          let type_key = self.lower_value_type_key(arg_ty)
          match self.impl_methods.get(type_key + "::" + method_name) {
            Some(symbol) => match self.find_sig(symbol) {
              Some(sig) => {
                let (vals, tys) = self.lower_call_sig_arguments(
                  b, env, sig, call.args, call.arg_labels, call.arg_optionals,
        None, meta,
                )
                return self.call_named(b, sig.name, vals, tys, meta, expected)
              }
              None => ()
            }
            None => ()
          }
        }
        None => ()
      }
      match self.lower_qualified_default_body_call(
        b, env, call, method_name, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
    }
    _ => ()
  }
  // 单态化源码函数体忽略调用点元数据：无接收者调用按所属源码包上下文
  // 解析同包自由函数（含私有函数）链接签名；普通源码只补充类型关联函数
  // 的同名构造形式（如 `Repr(x)` → `Repr::Repr`），不抢占语义已解析的再导出值。
  let context_package = if self.ignore_checked_metadata &&
    self.type_context_package.length() > 0 {
    self.type_context_package
  } else {
    self.current_package_path
  }
  if receiver is None && name.length() > 0 &&
    self.find_sig(name) is None && context_package.length() > 0 {
    let context_key = if @pub.text_starts_with(
      name, context_package + "::",
    ) {
      name
    } else {
      context_package + "::" + name
    }
    let context_keys : Array[String] = []
    if self.ignore_checked_metadata {
      context_keys.push(context_key)
    }
    if !name.contains("::") {
      context_keys.push(context_package + "::" + name + "::" + name)
      context_keys.push(context_package + "::#impl:" + name + "::" + name)
    }
    for candidate_key in context_keys {
      match self.generic_sources.get(candidate_key) {
        Some(item) => match item.kind {
          @sem.TopItemKind::Function(decl) => if decl.type_params.length() > 0 {
            let type_args = self.infer_generic_args_from_call_with_env(
              decl, call, env, expected, meta,
            )
            match self.specialize_generic_function(
              candidate_key, type_args, meta, call=Some(call), env=Some(env),
            ) {
              Some(sig) => {
                let (vals, tys) = self.lower_call_sig_arguments(
                  b, env, sig, call.args, call.arg_labels, call.arg_optionals,
                  None, meta,
                )
                return self.call_named(b, sig.name, vals, tys, meta, expected)
              }
              None => ()
            }
          }
          _ => ()
        }
        None => ()
      }
      match self.linked_signatures.get(candidate_key) {
        Some(decl) =>
          return self.lower_linked_call(
            b, env, candidate_key, decl, call, meta,
          )
        None => ()
      }
    }
  }
  if name.length() == 0 {
    self.report(meta, "无法解析调用目标。")
    let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
    return (lower_default_value(self, b, ty, meta), ty)
  }
  match receiver {
    Some(rv) => {
      let rv_ty = b.value_ty(rv)
      match rv_ty {
        @ir.TStruct(id) => {
          let idx = self.field_index(self.struct_name_of(id), name)
          if idx >= 0 {
            let fty = self.struct_field_ty(id, idx)
            match fty {
              @ir.TFunc(_, _, _) => {
                let callee_val = b.new_value(fty)
                b.emit(instr_struct_get(callee_val, rv, idx))
                return self.lower_indirect_value_call(
                  b, env, call, meta, callee_val, fty,
                )
              }
              _ => ()
            }
          }
        }
        _ => ()
      }
      match self.generic_type_origin(rv_ty) {
        Some((base, type_args)) => {
          let generic_key = self.current_package_path + "::" + base + "::" + name
          let mut resolved_key = ""
          if self.generic_sources.get(generic_key) is Some(_) {
            resolved_key = generic_key
          } else if self.generic_sources.get(base + "::" + name) is Some(_) {
            resolved_key = base + "::" + name
          } else {
            let suffix = "::" + base + "::" + name
            for candidate in self.generic_sources.keys() {
              if @pub.text_ends_with(candidate, suffix) && resolved_key.length() == 0 {
                resolved_key = candidate
              }
            }
          }
          if resolved_key.length() > 0 {
            let completed_args = self.complete_generic_method_type_args(
              resolved_key, name, type_args, call.args, meta, expected,
            )
            match self.specialize_generic_method(
              resolved_key, name, completed_args, rv_ty, meta, call=Some(call), env=Some(env),
            ) {
              Some(sig) => {
                let (vals, tys) = self.lower_call_sig_arguments(
                  b, env, sig, call.args, call.arg_labels, call.arg_optionals,
                  Some(rv), meta,
                )
                return self.call_named(b, sig.name, vals, tys, meta, expected)
              }
              None => ()
            }
          }
        }
        None => ()
      }
    }
    None => ()
  }
  match receiver {
    Some(rv) => {
      match self.lower_builtin_receiver_method(
        b, env, rv, name, call, meta, expected,
      ) {
        Some(found) => return found
        None => ()
      }
      // `&Logger` 形参（引用单元）上的构建器方法调用：先解引用再按构建器分派。
      let builder_recv = match b.value_ty(rv) {
        @ir.TRefCell(inner) => if self.is_string_builder_ty(inner) {
          let v = b.new_value(inner)
          b.emit(instr_ref_cell_get(v, rv))
          v
        } else {
          rv
        }
        _ => rv
      }
      match self.lower_string_builder_method(b, env, builder_recv, name, call, meta) {
        Some(result) => return result
        None => ()
      }
      match self.linked_method_call(b, env, rv, name, call, meta, expected) {
        Some(result) => return result
        None => ()
      }
      if self.ignore_checked_metadata && name.length() > 0 &&
        self.find_sig(name) is None {
        match self.lower_trait_dispatch_core(
          b, env, rv, b.value_ty(rv), name, call.args, call.arg_labels,
          call.arg_optionals, meta, expected,
        ) {
          Some(result) => return result
          None => ()
        }
        // 特质派发无可用候选时，回退到按名匹配的泛型关联函数/泛型实现方法
        // （如 `&Logger::write_iter[T]`）：按调用实参推断类型实参后特化，接收者作首参传入。
        let generic_suffix = "::" + name
        for gkey in self.generic_sources.keys() {
          if !@pub.text_ends_with(gkey, generic_suffix) {
            continue
          }
          match self.generic_sources.get(gkey) {
            Some(item) => match item.kind {
              @sem.TopItemKind::Impl(impl_decl) => {
                let mut has_method = false
                for method in impl_decl.methods {
                  if method.name == name {
                    has_method = true
                  }
                }
                if has_method {
                  match self.infer_generic_method_call_args(
                    gkey, name, call.args, meta, expected,
                    receiver_ty=Some(b.value_ty(rv)),
                  ) {
                    Some(type_args) => if !generic_type_args_unresolved(type_args) {
                      let completed = self.complete_generic_method_type_args(
                        gkey, name, type_args, call.args, meta, expected,
                      )
                      match self.specialize_generic_method(
                        gkey, name, completed, b.value_ty(rv), meta,
                        call=Some(call), env=Some(env),
                      ) {
                        Some(sig) => {
                          let (vals, tys) = self.lower_call_sig_arguments(
                            b, env, sig, call.args, call.arg_labels,
                            call.arg_optionals, Some(rv), meta,
                          )
                          return self.call_named(
                            b, sig.name, vals, tys, meta, expected,
                          )
                        }
                        None => ()
                      }
                    }
                    None => ()
                  }
                }
              }
              @sem.TopItemKind::Function(decl) => if decl.type_params.length() > 0 {
                let type_args = self.infer_generic_args_from_call_with_env(
                  decl, call, env, expected, meta,
                )
                match self.specialize_generic_function(
                  gkey, type_args, meta, call=Some(call), env=Some(env),
                ) {
                  Some(sig) => {
                    let (vals, tys) = self.lower_call_sig_arguments(
                      b, env, sig, call.args, call.arg_labels,
                      call.arg_optionals, Some(rv), meta,
                    )
                    return self.call_named(
                      b, sig.name, vals, tys, meta, expected,
                    )
                  }
                  None => ()
                }
              }
              _ => ()
            }
            None => ()
          }
        }
      }
      match @builtin.resolve_builtin_function(name) {
        Some(func) =>
          return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
        None => ()
      }
    }
    None => match @builtin.resolve_builtin_function(name) {
      Some(func) =>
        return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
      None => ()
    }
  }
  // `Failure::Failure(msg)` 与 `报错` 是同一内建错误构造，限定名不应再走变量查找。
  if self.checked_calls.get(checked_meta_key(meta)) is Some(resolution) &&
    resolution.is_builtin &&
    (resolution.callee_display_name == "报错" ||
      resolution.callee_symbol_key == "报错") {
    name = "报错"
  }
  // 内建错误类型的关联构造（`Failure::Failure`）与 `报错` 同源；单态化方法体
  // 缺少调用点元数据时按限定名末段识别，交由运行库构造错误值。
  let error_ctor_tail = associated_last_segment(name)
  if error_ctor_tail == "报错" || error_ctor_tail == "Failure" {
    name = "报错"
  }
  if name == "报错" || name == "Failure" {
    if call.args.length() < 1 || call.args.length() > 2 {
      self.report(meta, "报错需要 1 个或 2 个文本实参。")
      let ty = @ir.TError(None)
      return (lower_default_value(self, b, ty, meta), ty)
    }
    let mut code_text = self.text_constant(b, "失败")
    let message_expr = if call.args.length() == 2 {
      let (code_value, code_ty) =
        self.lower_expr(b, env, call.args[0], Some(@ir.TText))
      code_text = lower_coerce(self, b, code_value, code_ty, @ir.TText, meta)
      call.args[1]
    } else {
      call.args[0]
    }
    let (message_value, message_ty) =
      self.lower_expr(b, env, message_expr, Some(@ir.TText))
    let message = lower_coerce(
      self, b, message_value, message_ty, @ir.TText, meta,
    )
    let payload = self.int_const(b, ty_i64(), 0L)
    let result = b.new_value(@ir.TError(None))
    b.emit(instr_error_new(
      result, @ir.TypeId::from_int(0), code_text, message, payload,
    ))
    return (result, @ir.TError(None))
  }
  if name == "Err" {
    if call.args.length() != 1 {
      self.report(meta, "失败构造需要一个实参。")
      let ty = match expected {
        Some(@ir.TErrorResult(_, _) as result_ty) => result_ty
        _ => @ir.TErrorResult(@ir.TRawPtr, [])
      }
      return (lower_default_value(self, b, ty, meta), ty)
    }
    let ty = match expected {
      Some(@ir.TErrorResult(_, _) as result_ty) => result_ty
      _ => @ir.TErrorResult(@ir.TRawPtr, [])
    }
    let (err_value, _) = self.lower_expr(b, env, call.args[0], None)
    let result = b.new_value(ty)
    let ok = self.int_const(b, ty_i32(), 0L)
    b.emit(instr_new_error_result(result, ok, err_value))
    return (result, ty)
  }
  if name == "Ok" || name == "Success" || name == "成功" {
    let value_ty = if call.args.length() > 0 {
      let (arg, ty) = self.lower_expr(b, env, call.args[0], None)
      let zero = lower_default_value(self, b, @ir.TError(None), meta)
      let ok = if arg < 0 {
        let dummy = b.new_value(ty_i32())
        b.emit(instr_const_int(dummy, 0L))
        dummy
      } else {
        arg
      }
      let res = b.new_value(@ir.TErrorResult(ty, []))
      b.emit(instr_new_error_result(res, ok, zero))
      return (res, @ir.TErrorResult(ty, []))
    } else {
      @ir.TUnit
    }
    let dummy = b.new_value(ty_i32())
    b.emit(instr_const_int(dummy, 0L))
    let zero = lower_default_value(self, b, @ir.TError(None), meta)
    let res = b.new_value(@ir.TErrorResult(value_ty, []))
    b.emit(instr_new_error_result(res, dummy, zero))
    return (res, @ir.TErrorResult(value_ty, []))
  }
  if name == "Some" || name == "有值" {
    if call.args.length() != 1 {
      self.report(meta, "有值构造需要一个实参。")
      let ty = match expected {
        Some(@ir.TOption(_) as t) => t
        _ => @ir.TOption(@ir.TRawPtr)
      }
      return (lower_default_value(self, b, ty, meta), ty)
    }
    let inner_ty = match expected {
      Some(@ir.TOption(inner)) => inner
      Some(@ir.TErrorResult(inner, _)) => inner
      Some(other) => other
      None => match self.checked_type_of(meta) {
        Some(@ir.TOption(inner)) => inner
        _ => @ir.TRawPtr
      }
    }
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(inner_ty))
    let coerced = lower_coerce(self, b, value, value_ty, inner_ty, meta)
    let ty = @ir.TOption(inner_ty)
    let result = self.lower_option_some(b, coerced, ty, meta)
    return (result, ty)
  }
  if name == "None" || name == "无值" {
    if call.args.length() != 0 {
      self.report(meta, "无值构造不接受实参。")
    }
    let ty = match expected {
      Some(@ir.TOption(_) as result_ty) => result_ty
      _ => match self.checked_type_of(meta) {
        Some(@ir.TOption(_) as result_ty) => result_ty
        _ => @ir.TOption(@ir.TRawPtr)
      }
    }
    let result = self.lower_option_none(b, ty, meta)
    return (result, ty)
  }
  if self.try_lower_tuple_struct_ctor(b, env, name, call, meta) is Some(result) {
    return result
  }
  if receiver is None {
    match self.lower_generic_type_constructor_call(
      b, env, name, call, meta, expected,
    ) {
      Some(result) => return result
      None => ()
    }
  }
  if name == "设置退出码" {
    if call.args.length() == 1 {
      let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
      let code = self.guard_exit_code(b, meta, value, value_ty)
      let _ = self.runtime_call(b, "运行库_设置退出码", [code], @ir.TUnit, meta)
    } else {
      self.report(meta, "设置退出码需要且仅需要一个整数实参。")
    }
    return (-1, @ir.TUnit)
  }
  if name == "断言" || name == "assert_true" {
    if call.args.length() == 1 && self.assertions_enabled {
      let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TBool))
      let cond = lower_coerce(self, b, value, value_ty, @ir.TBool, meta)
      let negated = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(negated, cond))
      ignore(self.guard_runtime_error(
        b, meta, negated, 2, "R4001", "断言失败。",
      ))
    }
    return (-1, @ir.TUnit)
  }
  if name == "写出错误" {
    if call.args.length() == 1 {
      let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
      let text = lower_coerce(self, b, value, value_ty, @ir.TText, meta)
      let _ = self.runtime_call(b, "写出错误", [text], @ir.TUnit, meta)
    } else {
      self.report(meta, "写出错误需要且仅需要一个文本实参。")
    }
    return (-1, @ir.TUnit)
  }
  match receiver {
    Some(rv) => {
      if name == "length" || name == "长度" {
        let rv_ty = b.value_ty(rv)
        if ty_equal(rv_ty, @ir.TAny) {
          self.emit_position(b, meta)
          let result = self.runtime_call(
            b, "运行库_动态长度", [self.any_raw(b, rv)], ty_i32(), meta,
          )
          return (result, ty_i32())
        }
        let result = match rv_ty {
          @ir.TText => self.runtime_call(b, "运行库_文本长度", [rv], ty_i32(), meta)
          @ir.TBytes => self.runtime_call(b, "运行库_字节串长度", [rv], ty_i32(), meta)
          @ir.TStringView =>
            self.runtime_call(b, "运行库_文本视图长度", [rv], ty_i32(), meta)
          @ir.TBytesView =>
            self.runtime_call(b, "运行库_字节视图长度", [rv], ty_i32(), meta)
          @ir.TArray(_) => self.runtime_call(b, "运行库_数组长度", [rv], ty_i32(), meta)
          @ir.TTable(_, _) => self.runtime_call(b, "运行库_数组长度", [rv], ty_i32(), meta)
          @ir.TArrayView(_, _) =>
            self.runtime_call(b, "运行库_数组视图长度", [rv], ty_i32(), meta)
          @ir.TFixedArray(_, _) =>
            self.runtime_call(b, "运行库_定长数组长度", [rv], ty_i32(), meta)
          @ir.TMap(_, _) => self.runtime_call(b, "运行库_映射长度", [rv], ty_i32(), meta)
          _ => {
            self.report(meta, "类型“" + ty_name(rv_ty) + "”没有长度成员。")
            lower_default_value(self, b, ty_i32(), meta)
          }
        }
        return (result, ty_i32())
      }
      let rv_ty = b.value_ty(rv)
      match name {
        "to_byte" | "to_int" | "to_int16" | "to_int64" | "to_uint" |
        "to_uint16" | "to_uint64" | "to_double" | "to_float" |
        "unsafe_to_char" | "to_char" => {
          if call.args.length() == 0 {
            let target : Ty = match name {
              "unsafe_to_char" | "to_char" => @ir.TChar
              "to_byte" => @ir.TInt(@ir.I8, @ir.Unsigned)
              "to_int" => ty_i32()
              "to_int16" => @ir.TInt(@ir.I16, @ir.Signed)
              "to_int64" => ty_i64()
              "to_uint" => @ir.TInt(@ir.I32, @ir.Unsigned)
              "to_uint16" => @ir.TInt(@ir.I16, @ir.Unsigned)
              "to_uint64" => ty_u64()
              "to_double" => ty_f64()
              _ => @ir.TFloat(@ir.F32)
            }
            let converted = if rv_ty is @ir.TBool {
              let as_int = self.lower_bool_int(b, rv)
              lower_coerce(self, b, as_int, ty_i32(), target, meta)
            } else {
              lower_coerce(self, b, rv, rv_ty, target, meta)
            }
            return (converted, target)
          }
        }
        "reinterpret_as_uint" | "reinterpret_as_int" |
        "reinterpret_as_uint64" | "reinterpret_as_int64" |
        "reinterpret_as_uint16" | "reinterpret_as_int16" |
        "reinterpret_as_uint8" | "reinterpret_as_int8" |
        "reinterpret_as_double" | "reinterpret_as_float" => {
          if call.args.length() == 0 {
            let target = match name {
              "reinterpret_as_double" => ty_f64()
              "reinterpret_as_float" => @ir.TFloat(@ir.F32)
              "reinterpret_as_uint64" | "reinterpret_as_int64" =>
                @ir.TInt(@ir.I64, @ir.Unsigned)
              "reinterpret_as_uint16" => @ir.TInt(@ir.I16, @ir.Unsigned)
              "reinterpret_as_int16" => @ir.TInt(@ir.I16, @ir.Signed)
              "reinterpret_as_uint8" => @ir.TInt(@ir.I8, @ir.Unsigned)
              "reinterpret_as_int8" => @ir.TInt(@ir.I8, @ir.Signed)
              "reinterpret_as_uint" => @ir.TInt(@ir.I32, @ir.Unsigned)
              _ => @ir.TInt(@ir.I32, @ir.Signed)
            }
            let result = b.new_value(target)
            match (rv_ty, target) {
              (@ir.TFloat(_), @ir.TInt(_, _)) | (@ir.TInt(_, _), @ir.TFloat(_)) =>
                b.emit(instr_convert(@ir.Bitcast, result, rv))
              _ => b.emit(instr_convert(@ir.IntCast, result, rv))
            }
            return (result, target)
          }
        }
        "lnot" => if call.args.length() == 0 {
          let minus_one = self.int_const(b, rv_ty, -1L)
          let result = b.new_value(rv_ty)
          b.emit(instr_int_bin(@ir.IntXor, result, rv, minus_one))
          return (result, rv_ty)
        }
        "clz" | "ctz" | "popcnt" => if call.args.length() == 0 {
          let value = lower_coerce(self, b, rv, rv_ty, ty_i32(), meta)
          let runtime_name = match name {
            "clz" => "运行库_整数前导零"
            "ctz" => "运行库_整数尾随零"
            _ => "运行库_整数置位数"
          }
          let result = self.runtime_call(b, runtime_name, [value], ty_i32(), meta)
          return (result, ty_i32())
        }
        "pow" => if call.args.length() == 1 && (rv_ty is @ir.TFloat(_)) {
          let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], Some(ty_f64()))
          let right = lower_coerce(self, b, arg, arg_ty, ty_f64(), meta)
          let left = if rv_ty is @ir.TFloat(@ir.F32) {
            let wide = b.new_value(ty_f64())
            b.emit(instr_convert(@ir.FloatCast, wide, rv))
            wide
          } else { rv }
          let powered = self.runtime_call(
            b, "运行库_数值幂", [left, right], ty_f64(), meta,
          )
          let result = if rv_ty is @ir.TFloat(@ir.F32) {
            let narrow = b.new_value(@ir.TFloat(@ir.F32))
            b.emit(instr_convert(@ir.FloatCast, narrow, powered))
            narrow
            } else { powered }
          return (result, rv_ty)
        }
        "max" | "min" => if call.args.length() == 1 {
          let (other, other_ty) = self.lower_expr(b, env, call.args[0], Some(rv_ty))
          let right = lower_coerce(self, b, other, other_ty, rv_ty, meta)
          let cond = b.new_value(@ir.TBool)
          let pred = if name == "max" {
            match rv_ty {
              @ir.TFloat(_) => @ir.PGreaterEqual
              _ => @ir.PGreaterEqual
            }
          } else {
            @ir.PLessEqual
          }
          match rv_ty {
            @ir.TFloat(_) => b.emit(instr_float_cmp(pred, cond, rv, right))
            _ => b.emit(instr_int_cmp(pred, cond, rv, right))
          }
          let chosen = self.lower_choose_value(b, cond, rv, right, rv_ty, meta)
          return (chosen, rv_ty)
        }
        _ => ()
      }
      if rv_ty is @ir.TText {
        match name {
          "code_units" => {
            let raw = self.runtime_call(b, "运行库_文本转码元数组", [rv], @ir.TRawPtr, meta)
            let ty_elem = @ir.TInt(@ir.I16, @ir.Unsigned)
            let result_ty = @ir.TArray(ty_elem)
            let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
            return (result, result_ty)
          }
          "to_owned" => { return (rv, @ir.TText) }
          _ => ()
        }
      }
      if rv_ty is @ir.TBytes {
        match name {
          "data" => return (rv, @ir.TBytes)
          "start_offset" => return (self.int_const(b, ty_i32(), 0L), ty_i32())
          "to_array" => {
            let raw = self.runtime_call(b, "运行库_字节串转数组", [rv], @ir.TRawPtr, meta)
            let ty_elem = @ir.TInt(@ir.I8, @ir.Unsigned)
            let result_ty = @ir.TArray(ty_elem)
            let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
            return (result, result_ty)
          }
          "to_unchecked_string" => {
            let result = self.runtime_call(b, "运行库_字节串转文本", [rv], @ir.TText, meta)
            return (result, @ir.TText)
          }
          _ => ()
        }
      }
      match rv_ty {
        @ir.TStruct(id) => if id == self.hasher_layout &&
          (name.starts_with("combine_") || name == "combine" ||
            name == "finalize") {
          // 布局里 `acc` 字段是无符号整数32，取出来先转成长整数算混合。
          let acc_ty = @ir.TInt(@ir.I32, @ir.Unsigned)
          let acc_raw = b.new_value(acc_ty)
          b.emit(instr_struct_get(acc_raw, rv, 0))
          let current = lower_coerce(self, b, acc_raw, acc_ty, ty_i64(), meta)
          if name == "finalize" {
            let result = lower_coerce(self, b, current, ty_i64(), ty_i32(), meta)
            return (result, ty_i32())
          }
          let mut piece = self.int_const(b, ty_i64(), 0L)
          if call.args.length() > 0 {
            let (arg, arg_ty) = self.lower_expr(b, env, call.args[0], None)
            piece = match arg_ty {
              @ir.TInt(_, _) | @ir.TChar =>
                lower_coerce(self, b, arg, arg_ty, ty_i64(), meta)
              @ir.TBool => self.lower_bool_int64(b, arg)
              @ir.TFloat(_) => {
                let bits = b.new_value(ty_i64())
                b.emit(instr_convert(@ir.Bitcast, bits, arg))
                bits
              }
              _ => self.int_const(b, ty_i64(), 1L)
            }
          }
          let multiplier = self.int_const(b, ty_i64(), 31L)
          let mixed = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntMul, mixed, current, multiplier))
          let next = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, next, mixed, piece))
          let next32 = lower_coerce(self, b, next, ty_i64(), acc_ty, meta)
          b.emit(instr_struct_set(rv, 0, next32))
          return (-1, @ir.TUnit)
        }
        _ => ()
      }
      match rv_ty {
        @ir.TFixedArray(elem_ty, _) => {
          if (name == "blit_from_bytes" || name == "blit_from_bytesview") &&
            call.args.length() >= 4 {
            let (dst, dst_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
            let dst64 = lower_coerce(self, b, dst, dst_ty, ty_i64(), meta)
            let (src, _) = self.lower_expr(b, env, call.args[1], None)
            let (src_off, src_off_ty) = self.lower_expr(b, env, call.args[2], Some(ty_i32()))
            let src_off64 = lower_coerce(self, b, src_off, src_off_ty, ty_i64(), meta)
            let (count, count_ty) = self.lower_expr(b, env, call.args[3], Some(ty_i32()))
            let count64 = lower_coerce(self, b, count, count_ty, ty_i64(), meta)
            let _ = self.runtime_call(
              b, "运行库_定长数组从字节串复制",
              [rv, dst64, src, src_off64, count64], @ir.TUnit, meta,
            )
            return (-1, @ir.TUnit)
          }
          if (name == "unsafe_set" || name == "set") && call.args.length() >= 2 {
            let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
            let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
            let (value, value_ty) = self.lower_expr(b, env, call.args[1], Some(elem_ty))
            let word = self.value_to_word(b, value, value_ty, meta)
            let _ = self.runtime_call(
              b, "运行库_定长数组置", [rv, index64, word], @ir.TUnit, meta,
            )
            return (-1, @ir.TUnit)
          }
        }
        _ => ()
      }
      if name == "to_string" {
        let text = self.to_text(b, rv, rv_ty, meta)
        return (text, @ir.TText)
      }
      if name == "hash" {
        // 标量与文本直接取哈希；容器按元素折叠（与核心库 `Hash for Array`
        // 的 `hash_combine` 语义一致：逐元素累积）。
        let result = match rv_ty {
          @ir.TInt(_, _) => lower_coerce(self, b, rv, rv_ty, ty_i32(), meta)
          @ir.TChar => lower_coerce(self, b, rv, rv_ty, ty_i32(), meta)
          @ir.TBool => self.lower_bool_int(b, rv)
          @ir.TText => self.runtime_call(
            b, "运行库_文本哈希", [rv], ty_i32(), meta,
          )
          @ir.TArray(elem) => self.lower_container_hash(
            b, rv, elem, 0, meta,
          )
          @ir.TFixedArray(elem, _) => self.lower_container_hash(
            b, rv, elem, 1, meta,
          )
          @ir.TArrayView(elem, mutable) => self.lower_container_hash(
            b, rv, elem, 2, meta,
          )
          _ => {
            self.report(meta, "类型“" + ty_name(rv_ty) + "”没有哈希成员。")
            self.int_const(b, ty_i32(), 0L)
          }
        }
        return (result, ty_i32())
      }
      if name == "equal" || name == "compare" {
        if call.args.length() != 1 {
          self.report(meta, "标量方法需要且仅需要一个实参。")
          let out = lower_default_value(self, b, @ir.TBool, meta)
          return (out, @ir.TBool)
        }
        let (other, other_ty) = self.lower_expr(b, env, call.args[0], Some(rv_ty))
        let right = lower_coerce(self, b, other, other_ty, rv_ty, meta)
        if name == "equal" {
          let out = b.new_value(@ir.TBool)
          match rv_ty {
            @ir.TText => {
              let eq = self.runtime_call(
                b, "运行库_文本相等", [rv, right], @ir.TBool, meta,
              )
              return (eq, @ir.TBool)
            }
            @ir.TFloat(_) => b.emit(instr_float_cmp(@ir.PEqual, out, rv, right))
            @ir.TArray(elem) => {
              return (
                self.lower_container_equal(b, rv, right, elem, 0, meta),
                @ir.TBool,
              )
            }
            @ir.TFixedArray(elem, _) => {
              return (
                self.lower_container_equal(b, rv, right, elem, 1, meta),
                @ir.TBool,
              )
            }
            @ir.TArrayView(elem, _) => {
              return (
                self.lower_container_equal(b, rv, right, elem, 2, meta),
                @ir.TBool,
              )
            }
            _ => b.emit(instr_int_cmp(@ir.PEqual, out, rv, right))
          }
          return (out, @ir.TBool)
        }
        let result = match rv_ty {
          @ir.TText => self.runtime_call(
            b, "运行库_文本比较", [rv, right], ty_i32(), meta,
          )
          @ir.TFloat(_) => {
            let less = b.new_value(@ir.TBool)
            b.emit(instr_float_cmp(@ir.PLess, less, rv, right))
            let greater = b.new_value(@ir.TBool)
            b.emit(instr_float_cmp(@ir.PGreater, greater, rv, right))
            self.lower_three_way(b, less, greater, meta)
          }
          @ir.TArray(elem) => self.lower_container_compare(
            b, rv, right, elem, 0, meta,
          )
          @ir.TFixedArray(elem, _) => self.lower_container_compare(
            b, rv, right, elem, 1, meta,
          )
          @ir.TArrayView(elem, _) => self.lower_container_compare(
            b, rv, right, elem, 2, meta,
          )
          _ => {
            let less = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(@ir.PLess, less, rv, right))
            let greater = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(@ir.PGreater, greater, rv, right))
            self.lower_three_way(b, less, greater, meta)
          }
        }
        return (result, ty_i32())
      }
    }
    None => ()
  }
  // Show 默认 to_string 可能由源码 `extend ... with Show::{to_string}` 隐式提供，
  // 实际类型仅实现 output：成员 to_string 找不到显式实现时按 Show 默认桥接 output。
  if receiver is Some(rv) && name == "to_string" && self.find_sig(name) is None {
    match self.lower_show_output_to_string(b, rv, b.value_ty(rv), meta) {
      Some(out) => return (out, @ir.TText)
      None => ()
    }
  }
  match self.checked_calls.get(checked_meta_key(meta)) {
    Some(resolution) => {
      match resolution.impl_target {
        Some(target) if self.find_sig(name) is None => {
          let belongs_current = !target.contains("::") ||
            @pub.text_starts_with(target, self.current_package_path + "::")
          if belongs_current {
            let local = local_impl_symbol(target)
            if self.find_sig(local) is Some(_) {
              name = local
            } else if self.find_sig(target) is Some(_) {
              name = target
            }
          } else if self.find_sig(target) is Some(_) {
            name = target
          }
        }
        _ => ()
      }
    }
    None => ()
  }
  // 非泛型接收者上的泛型方法（如 StringView::fold_digits[T]）不存在
  // 静态单态签名，按调用点实参/返回类型推断类型实参后生成单态实例。
  if receiver is Some(rv) && name.length() > 0 && self.find_sig(name) is None {
    let rv_ty = b.value_ty(rv)
    let base = self.lower_value_type_key(rv_ty)
    match self.find_generic_method_key(base, name) {
      Some(generic_key) => {
        let has_generic_method = match self.generic_sources.get(generic_key) {
          Some(item) => match item.kind {
            @sem.TopItemKind::Impl(impl_decl) => {
              let mut found = false
              let impl_has_params = impl_decl.type_params.length() > 0
              for method in impl_decl.methods {
                if method.name == name &&
                  (impl_has_params || method.type_params.length() > 0) {
                  found = true
                }
              }
              found
            }
            _ => false
          }
          None => false
        }
        if has_generic_method {
          match self.infer_generic_method_call_args(
            generic_key, name, call.args, meta, expected,
            receiver_ty=Some(rv_ty),
          ) {
            Some(type_args) => if !generic_type_args_unresolved(type_args) {
              let completed_args = self.complete_generic_method_type_args(
                generic_key, name, type_args, call.args, meta, expected,
              )
              match self.specialize_generic_method(
                generic_key, name, completed_args, rv_ty, meta, call=Some(call), env=Some(env),
              ) {
                Some(sig) => {
                  let (vals, tys) = self.lower_call_sig_arguments(
                    b, env, sig, call.args, call.arg_labels, call.arg_optionals,
                    Some(rv), meta,
                  )
                  return self.call_named(b, sig.name, vals, tys, meta, expected)
                }
                None => ()
              }
            }
            None => ()
          }
        }
      }
      None => ()
    }
  }
  // 再导出声明使本地名称绑定到目标包符号：按符号属包全名解析本模块函数或链接签名。
  // 成员调用在此路径需先补入接收者实参，否则普通链接实参列表会缺首参数。
  if name.length() > 0 && self.find_sig(name) is None {
    match self.checked_calls.get(checked_meta_key(meta)) {
      Some(resolution) if resolution.callee_symbol_key.length() > 0 => {
        let key = resolution.callee_symbol_key
        if self.find_sig(key) is Some(_) {
          name = key
        } else {
          match self.linked_signatures.get(key) {
            Some(decl) => match receiver {
              Some(rv) => {
                let temp_name = self.fresh("方法接收者")
                let rv_ty = b.value_ty(rv)
                let temp_slot = b.add_slot(temp_name, rv_ty, true, false)
                b.emit(instr_slot_write(temp_slot, rv))
                let synthetic_args : Array[@sem.Expr] = [{
                  kind: @sem.ExprKind::Var(temp_name),
                  meta,
                }]
                for arg in call.args {
                  synthetic_args.push(arg)
                }
                let synthetic_labels : Array[String?] = [None]
                for label in call.arg_labels {
                  synthetic_labels.push(label)
                }
                let synthetic_call : @sem.CallExpr = {
                  callee: { kind: @sem.ExprKind::Var(temp_name), meta },
                  args: synthetic_args,
                  arg_labels: synthetic_labels,
                  arg_optionals: [],
                  style: @sem.CallStyle::Direct,
                  type_args: [],
                  meta,
                }
                let temp_env = env.copy()
                temp_env.push({
                  name: temp_name,
                  slot: temp_slot,
                  ty: rv_ty,
                  mutable: true,
                })
                return self.lower_linked_call(
                  b, temp_env, key, decl, synthetic_call, meta,
                )
              }
              None => return self.lower_linked_call(b, env, key, decl, call, meta)
            }
            None => ()
          }
        }
      }
      _ => ()
    }
  }
  if lower_builtin_name(name) {
    let expected_args = legacy_builtin_param_types(name)
    let vals : Array[@ir.ValueId] = []
    for i in 0..<call.args.length() {
      let exp = if i < expected_args.length() { Some(expected_args[i]) } else { None }
      let (v, vt) = self.lower_expr(b, env, call.args[i], exp)
      let coerced = if i < expected_args.length() {
        lower_coerce(self, b, v, vt, expected_args[i], meta)
      } else {
        v
      }
      vals.push(coerced)
    }
    return self.lower_builtin(b, name, vals, meta)
  }
  let ctor_base = self.ctor_resolution_owner(name, meta)
  if ctor_base is Some(_) {
    let base_owner = match ctor_base {
      Some(found) => found
      None => @ir.TypeId::from_int(-1)
    }
    let mut owner = base_owner
    let mut tag = match self.checked_enum_constructs.get(checked_meta_key(meta)) {
      Some(resolution) => resolution.discriminant
      None => self.enum_case_tag(name)
    }
    let mut fields = match self.checked_enum_constructs.get(checked_meta_key(meta)) {
      Some(resolution) => {
        let names : Array[String] = []
        for item in resolution.payload_fields {
          names.push(item.field_name)
        }
        names
      }
      None => self.enum_case_fields(name)
    }
    let mut payload_types = self.enum_payload_types_for(owner, name)
    match self.checked_enum_constructs.get(checked_meta_key(meta)) {
      Some(resolution) => {
        if resolution.type_arguments.length() > 0 {
          let ir_args : Array[Ty] = []
          for arg in resolution.type_arguments {
            ir_args.push(self.semantic_ty_to_ir(arg))
          }
          match self.semantic_enum_owner(resolution.enum_type_id, ir_args) {
            Some(resolved) => owner = resolved
            None => ()
          }
          tag = resolution.discriminant
          payload_types = self.enum_payload_types_for(owner, name)
          let resolved_fields : Array[String] = []
          for item in resolution.payload_fields {
            resolved_fields.push(item.field_name)
          }
          fields = resolved_fields
        }
      }
      None => ()
    }
    let ordered_args : Array[@sem.Expr?] = []
    let used_args : Array[Bool] = []
    for _ in payload_types {
      ordered_args.push(None)
      used_args.push(false)
    }
    for i in 0..<call.args.length() {
      let label = if i < call.arg_labels.length() {
        call.arg_labels[i]
      } else {
        None
      }
      let mut target = -1
      match label {
        Some(name) => {
          for k in 0..<fields.length() {
            if fields[k] == name {
              target = k
            }
          }
        }
        None => {
          for k in 0..<used_args.length() {
            if target < 0 && !used_args[k] {
              target = k
            }
          }
        }
      }
      if target >= 0 && target < used_args.length() && !used_args[target] {
        used_args[target] = true
        ordered_args[target] = Some(call.args[i])
      } else if i < ordered_args.length() && ordered_args[i] is None {
        used_args[i] = true
        ordered_args[i] = Some(call.args[i])
      }
    }
    let vals : Array[@ir.ValueId] = []
    for j in 0..<payload_types.length() {
      let pty = payload_types[j]
      let coerced = match ordered_args[j] {
        Some(arg_expr) => {
          let (v, vt) = self.lower_expr(b, env, arg_expr, Some(pty))
          lower_coerce(self, b, v, vt, pty, meta)
        }
        None => lower_default_value(self, b, pty, meta)
      }
      vals.push(coerced)
    }
    if self.is_error_owner(owner) {
      let msg_index = self.module.add_constant(@ir.CText(name))
      let message = b.new_value(@ir.TText)
      b.emit(instr_const_text(message, msg_index))
      let payload = if vals.length() == 0 {
        self.int_const(b, ty_i64(), 0L)
      } else if vals.length() == 1 {
        let value_ty = b.value_ty(vals[0])
        if ty_equal(value_ty, @ir.TUnit) {
          self.int_const(b, ty_i64(), 0L)
        } else {
          vals[0]
        }
      } else {
        let tuple_ty = @ir.TTuple(payload_types)
        let tuple_val = b.new_value(tuple_ty)
        b.emit(instr_tuple_new(tuple_val, vals))
        tuple_val
      }
      let type_id = @ir.TypeId::from_int(self.error_variant_code(owner, tag))
      let code_index = self.module.add_constant(@ir.CText(name))
      let code_text = b.new_value(@ir.TText)
      b.emit(instr_const_text(code_text, code_index))
      let rty = match self.checked_type_of(meta) {
        Some(@ir.TError(_) as found) => found
        _ => @ir.TError(Some(owner))
      }
      let r = b.new_value(rty)
      b.emit(instr_error_new(r, type_id, code_text, message, payload))
      return (r, rty)
    }
    let rty = @ir.TEnum(owner)
    let r = b.new_value(rty)
    b.emit(instr_enum_new(r, owner, tag, vals))
    let _ = fields
    return (r, rty)
  }
  if (name == "Iter2" || name == "Iterator2") && call.args.length() == 1 {
    // `Iter2[X, Y](Iter[(X, Y)])` 是单字段新类型，按内层 `Iter` 表示消解；
    // 实参用调用点期望类型（`Iter[(X, Y)]` 结构体）定型，保证结构体字面量取同一特化 id。
    return self.lower_expr(b, env, call.args[0], expected)
  }
  match self.struct_ids.get(name) {
    Some(id) => if self.find_sig(name) is None {
      let vals : Array[@ir.ValueId] = []
      for arg in call.args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        vals.push(v)
      }
      let rty = @ir.TStruct(id)
      let r = b.new_value(rty)
      b.emit(instr_struct_new(r, id, vals))
      return (r, rty)
    }
    None => ()
  }
  let sig_opt = match self.find_sig(name) {
    Some(s) => Some(s)
    None => if receiver is Some(_) {
      match self.find_sig(name) {
        Some(s) => Some(s)
        None => None
      }
    } else { None }
  }
  match sig_opt {
    Some(sig) => {
      let (vals, tys) = self.lower_call_sig_arguments(
        b, env, sig, call.args, call.arg_labels, call.arg_optionals,
        receiver, meta,
      )
      self.call_named(b, name, vals, tys, meta, expected)
    }
    None => match self.trait_function_decls.get(name) {
      Some(trait_decl) => {
        let mut use_env = env
        let mut use_call = call
        match receiver {
          Some(rv) => {
            let rv_ty = b.value_ty(rv)
            let temp_name = self.fresh("方法接收者")
            let temp_slot = b.add_slot(temp_name, rv_ty, true, false)
            b.emit(instr_slot_write(temp_slot, rv))
            let synthetic_args : Array[@sem.Expr] = [{
              kind: @sem.ExprKind::Var(temp_name),
              meta,
            }]
            for arg in call.args {
              synthetic_args.push(arg)
            }
            let synthetic_labels : Array[String?] = [None]
            for label in call.arg_labels {
              synthetic_labels.push(label)
            }
            let synthetic_optionals : Array[Bool] = [false]
            for opt in call.arg_optionals {
              synthetic_optionals.push(opt)
            }
            let temp_env = env.copy()
            temp_env.push({
              name: temp_name,
              slot: temp_slot,
              ty: rv_ty,
              mutable: true,
            })
            use_env = temp_env
            use_call = {
              callee: call.callee,
              args: synthetic_args,
              arg_labels: synthetic_labels,
              arg_optionals: synthetic_optionals,
              style: call.style,
              type_args: call.type_args,
              meta: call.meta,
            }
          }
          None => ()
        }
        self.lower_trait_object_function_call(
          b, use_env, use_call, trait_decl, meta, expected,
        )
      }
      None => {
        self.report(meta, "未定义的函数“" + name + "”。")
        let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
        (lower_default_value(self, b, ty, meta), ty)
      }
    }
  }
}
