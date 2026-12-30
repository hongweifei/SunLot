///|
/// 降级局部函数：环境变量查找、局部直接调用、函数组提升与名称拆分。

fn find_lower_var(env : Array[LowerVar], name : String) -> (Int, LowerVar)? {
  let mut index = env.length()
  while index > 0 {
    index = index - 1
    if env[index].name == name {
      return Some((index, env[index]))
    }
  }
  None
}


fn LowerCtx::lower_local_direct_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  target_name : String,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let full_sig = match self.find_sig(target_name) {
    Some(sig) => sig
    None => {
      self.report(meta, "局部函数“" + target_name + "”缺少签名。")
      let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
      return (lower_default_value(self, b, ty, meta), ty)
    }
  }
  let user_params : Array[Ty] = []
  for i in 1..<full_sig.params.length() {
    user_params.push(full_sig.params[i])
  }
  let user_sig : LowerSig = {
    ..full_sig,
    params: user_params,
  }
  let (values, tys) = self.lower_call_sig_arguments(
    b, env, user_sig, call.args, call.arg_labels, call.arg_optionals,
    None, meta,
  )
  let all_values : Array[@ir.ValueId] = []
  let all_tys : Array[Ty] = []
  let env_val = match find_lower_var(env, "__直接环境") {
    Some((_, item)) => self.read_lower_var(b, item, meta).0
    None => if self.current_hidden_env >= 0 {
      self.current_hidden_env
    } else {
      lower_default_value(self, b, @ir.TRawPtr, meta)
    }
  }
  all_values.push(env_val)
  all_tys.push(@ir.TRawPtr)
  for value in values { all_values.push(value) }
  for ty in tys { all_tys.push(ty) }
  self.call_named(b, full_sig.name, all_values, all_tys, meta, expected)
}

fn LowerCtx::lower_local_function_group(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  decls : Array[@sem.FunctionDecl],
  meta : @sem.NodeMeta,
) -> Unit {
  let group_names : Map[String, Bool] = Map([])
  for decl in decls { group_names[decl.name] = true }
  let used : Map[String, Bool] = Map([])
  for decl in decls {
    let fn_vars : Map[String, Bool] = Map([])
    match decl.body {
      Some(body) => collect_block_vars(body, fn_vars)
      None => ()
    }
    let excluded : Map[String, Bool] = Map([])
    for param in decl.params { excluded[param.name] = true }
    for name in group_names.keys() { excluded[name] = true }
    for name in fn_vars.keys() {
      if excluded.get(name) is None {
        used[name] = true
      }
    }
  }
  let direct_targets : Map[String, String] = Map([])
  let lifted : Array[(String, LowerSig, Array[@sem.Param], Array[Ty], Ty, Bool, Array[@ir.TypeId], @sem.Block?)] = []
  for decl in decls {
    let lifted_name = self.fresh("局部_" + decl.name)
    direct_targets[decl.name] = lifted_name
    let (ret_ty, param_tys) = self.resolve_decl_type(decl)
    let (fallible, errors) = self.decl_effect_info(decl)
    let (sig, _) = self.add_closure_stub(
      lifted_name, decl.params, param_tys, ret_ty, fallible, errors,
    )
    lifted.push((lifted_name, sig, decl.params, param_tys, ret_ty, fallible, errors, decl.body))
  }
  let captures = self.collect_captures(b, env, used, Map([]), meta)
  let group_members : Array[(String, @ir.FunctionId, Ty)] = []
  for i in 0..<lifted.length() {
    let (_, sig, _, param_tys, ret_ty, _, errors, _) = lifted[i]
    group_members.push(
      (decls[i].name, sig.index, @ir.TFunc(param_tys, ret_ty, errors)),
    )
  }
  for entry in lifted {
    let (name, sig, params, param_tys, ret_ty, fallible, errors, body_opt) = entry
    match body_opt {
      Some(body) =>
        self.compile_closure_body(
          sig, params, param_tys, body, ret_ty, fallible, errors,
          captures, direct_targets, meta, group_members,
        )
      None => ()
    }
    let _ = name
  }
  let env_ptr = self.build_capture_env(b, env, captures, meta)
  for i in 0..<decls.length() {
    let decl = decls[i]
    let (_, sig, _, param_tys, ret_ty, _, errors, _) = lifted[i]
    let closure_ty = @ir.TFunc(param_tys, ret_ty, errors)
    let closure_val = b.new_value(closure_ty)
    b.emit(instr_closure_new(closure_val, sig.index, env_ptr))
    let slot = b.add_slot(decl.name, closure_ty, true, false)
    b.emit(instr_slot_write(slot, closure_val))
    env.push({
      name: decl.name,
      slot,
      ty: closure_ty,
      mutable: false,
    })
  }
}


fn lower_name_prefix(name : String) -> String {
  let chars = name.to_array()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      return String::from_array(chars[0:i])
    }
    i = i - 1
  }
  ""
}

fn lower_primitive_member(name : String) -> String {
  let chars = name.to_array()
  let mut i = chars.length() - 1
  while i >= 0 {
    if chars[i] == '.' || chars[i] == ':' {
      return String::from_array(chars[(i + 1):chars.length()])
    }
    i = i - 1
  }
  name
}

fn lower_last_name_segment(name : String) -> String {
  let chars = name.to_array()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      return String::from_array(chars[i + 2:chars.length()])
    }
    i = i - 1
  }
  name
}
