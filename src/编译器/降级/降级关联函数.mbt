///|
/// 取限定名最后一段。
fn associated_last_segment(name : String) -> String {
  let chars = name.to_array()
  let mut cut = -1
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut >= 0 {
    String::from_array(chars[(cut + 2):chars.length()])
  } else {
    name
  }
}

///|
/// 按语义调用记录单态化泛型关联函数，例如 Repr(value)。
fn LowerCtx::lower_generic_associated_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  callee_name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let resolution = match self.checked_calls.get(checked_meta_key(meta)) {
    Some(found) => found
    None => return None
  }
  if resolution.impl_target is None {
    return None
  }
  let method_name = match resolution.trait_method_name {
    Some(found) => found
    None => callee_name
  }
  let type_name = associated_last_segment(callee_name)
  let suffix = "::" + type_name + "::" + method_name
  let mut generic_key = ""
  for candidate in self.generic_sources.keys() {
    if @pub.text_ends_with(candidate, suffix) && generic_key.length() == 0 {
      generic_key = candidate
    }
  }
  if generic_key.length() == 0 {
    return None
  }
  let item = match self.generic_sources.get(generic_key) {
    Some(found) => found
    None => return None
  }
  let impl_decl = match item.kind {
    @sem.TopItemKind::Impl(found) => found
    _ => return None
  }
  let mut method : @sem.FunctionDecl? = None
  for candidate in impl_decl.methods {
    if candidate.name == method_name {
      method = Some(candidate)
    }
  }
  let method_decl = match method {
    Some(found) => found
    None => return None
  }
  let type_params = if impl_decl.type_params.length() > 0 {
    impl_decl.type_params
  } else {
    method_decl.type_params
  }
  if type_params.length() == 0 {
    return None
  }
  let mut type_args : Array[Ty] = []
  for tp in type_params {
    let mut found_ty = @ir.TRawPtr
    let mut assigned = false
    for i in 0..<method_decl.params.length() {
      if !assigned && i < call.args.length() {
        match method_decl.params[i].type_expr {
          Some(te) => match te.kind {
            @sem.TypeKind::Named(pname, _, []) => if pname == tp.name {
              match self.infer_expr_type(env, call.args[i]) {
                Some(ty) => if !ty_equal(ty, @ir.TRawPtr) {
                  found_ty = ty
                  assigned = true
                }
                None => ()
              }
              if !assigned {
                match self.checked_type_of(call.args[i].meta) {
                  Some(ty) => if !ty_equal(ty, @ir.TRawPtr) {
                    found_ty = ty
                    assigned = true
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
    if assigned {
      type_args.push(found_ty)
    } else {
      type_args.push(@ir.TRawPtr)
    }
  }
  let mut resolved_all = true
  for ty in type_args {
    if ty_equal(ty, @ir.TRawPtr) {
      resolved_all = false
    }
  }
  if !resolved_all && resolution.type_arguments.length() == type_params.length() {
    type_args = []
    for ty in resolution.type_arguments {
      type_args.push(self.semantic_ty_to_ir(ty))
    }
  }
  match self.specialize_generic_method(
    generic_key, method_name, type_args, @ir.TRawPtr, meta,
  ) {
    Some(sig) => {
      let (vals, tys) = self.lower_call_sig_arguments(
        b, env, sig, call.args, call.arg_labels, call.arg_optionals,
        None, meta,
      )
      Some(self.call_named(b, sig.name, vals, tys, meta, expected))
    }
    None => None
  }
}
