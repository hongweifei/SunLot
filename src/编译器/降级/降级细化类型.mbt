///|
/// 降级细化类型：运行时校验函数生成、绑定处校验与判断句判定。

///|
/// 细化类型运行时校验函数的降级名称。
fn refined_runtime_name(display_name : String) -> String {
  "细化_" + display_name
}

///|
/// 取节点已核对语义类型中的细化类型显示名；非细化类型返回空。
fn LowerCtx::refined_display_of_meta(
  self : LowerCtx,
  meta : @sem.NodeMeta,
) -> String? {
  match self.checked_semantic_types.get(checked_meta_key(meta)) {
    Some(@sem.Type::Refined(id, _)) => Some(id.display_name)
    _ => None
  }
}

///|
/// 判断函数是否为细化类型生成的运行时校验函数。
fn is_refined_runtime_function(name : String) -> Bool {
  @pub.text_starts_with(name, "细化_")
}

///|
/// 细化类型校验失败：写出带类型名的运行错误并终止当前路径。
fn LowerCtx::emit_refined_violation(
  self : LowerCtx,
  b : FuncBuilder,
  display_name : String,
  meta : @sem.NodeMeta,
) -> Unit {
  // 只在违反路径上设置位置：诊断携带违规绑定处的源位置。
  self.emit_position(b, meta)
  let index = self.module.add_constant(@ir.CText(display_name))
  let text = b.new_value(@ir.TText)
  b.emit(instr_const_text(text, index))
  let _ = self.runtime_call(b, "运行库_细化失败", [text], @ir.TUnit, meta)
  b.emit(instr_unreachable())
}

///|
/// 生成运行时细化类型的校验函数：先校验细化链内层，再执行本层谓词。
fn LowerCtx::lower_refined_function(
  self : LowerCtx,
  decl : @sem.RefinedTypeDecl,
  sig : LowerSig,
) -> Unit {
  let display_name = decl.name
  let b = new_func_builder(
    refined_runtime_name(display_name),
    "sunlot_" + refined_runtime_name(display_name),
    @ir.CInternal,
  )
  b.set_return_type(@ir.TBool)
  let saved_name = self.current_function_name
  let saved_fallible = self.current_fallible
  let saved_ret = self.current_ret
  let saved_errors = self.current_errors
  let saved_boxed = self.boxed_vars
  self.current_function_name = refined_runtime_name(display_name)
  self.current_fallible = false
  self.current_ret = @ir.TBool
  self.current_errors = []
  self.boxed_vars = Map([])
  let env : Array[LowerVar] = []
  let ty = if sig.params.length() > 0 { sig.params[0] } else { @ir.TAny }
  let slot = b.add_param(decl.value_name, ty)
  env.push({ name: decl.value_name, slot, ty, mutable: false })
  let value = if sig.params.length() > 0 {
    let out = b.new_value(sig.params[0])
    b.emit(instr_slot_read(out, b.func.params[0].slot))
    Some(out)
  } else {
    None
  }
  match (self.refined_inner.get(display_name), value) {
    (Some(inner), Some(inner_value)) => match self.find_sig(
      refined_runtime_name(inner),
    ) {
      Some(inner_sig) => {
        let arg = lower_coerce(
          self, b, inner_value, sig.params[0], inner_sig.params[0], decl.meta,
        )
        let ok = self.runtime_call(
          b, refined_runtime_name(inner), [arg], @ir.TBool, decl.meta,
        )
        let bad = b.new_value(@ir.TBool)
        b.emit(instr_bool_not(bad, ok))
        let violation = b.add_block(b.fresh_label("细化内层失败"))
        let pass = b.add_block(b.fresh_label("细化内层通过"))
        b.emit(instr_cond_jump(bad, violation, [], pass, []))
        b.set_block(violation)
        self.emit_refined_violation(b, inner, decl.meta)
        b.set_block(pass)
      }
      None => ()
    }
    _ => ()
  }
  let (body_val, body_ty) =
    self.lower_block_value(b, env, decl.body, Some(@ir.TBool), [], 0)
  if !b.current_terminated() {
    let result = if ty_equal(body_ty, @ir.TBool) {
      body_val
    } else if ty_equal(body_ty, @ir.TUnit) {
      self.bool_const(b, false)
    } else {
      lower_coerce(self, b, body_val, body_ty, @ir.TBool, decl.meta)
    }
    b.emit(instr_return(result))
  }
  self.current_function_name = saved_name
  self.current_fallible = saved_fallible
  self.current_ret = saved_ret
  self.current_errors = saved_errors
  self.boxed_vars = saved_boxed
  let finished = b.finish()
  self.module.replace_function(sig.index, finished)
}

///|
/// 绑定位置的细化类型校验：目标静态类型为运行时细化类型时调用校验函数。
fn LowerCtx::validate_refined_binding(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  display_name : String,
  meta : @sem.NodeMeta,
) -> Unit {
  let function_name = match self.refined_runtime.get(display_name) {
    Some(found) => found
    None => return
  }
  let sig = match self.find_sig(function_name) {
    Some(found) => found
    None => return
  }
  let base_ty = if sig.params.length() > 0 { sig.params[0] } else { value_ty }
  let arg = lower_coerce(self, b, value, value_ty, base_ty, meta)
  let flag = self.runtime_call(b, function_name, [arg], @ir.TBool, meta)
  let bad = b.new_value(@ir.TBool)
  b.emit(instr_bool_not(bad, flag))
  let violation = b.add_block(b.fresh_label("细化校验失败"))
  let pass = b.add_block(b.fresh_label("细化校验通过"))
  b.emit(instr_cond_jump(bad, violation, [], pass, []))
  b.set_block(violation)
  self.emit_refined_violation(b, display_name, meta)
  b.set_block(pass)
}

///|
/// 判断句对细化类型的判定：静态类型已是该细化类型时折叠为真，否则运行校验函数。
fn LowerCtx::lower_refined_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  display_name : String,
  subject_meta : @sem.NodeMeta,
  meta : @sem.NodeMeta,
) -> @ir.ValueId? {
  let function_name = match self.refined_runtime.get(display_name) {
    Some(found) => found
    None => return None
  }
  // 静态类型已是该细化类型时，判断句折叠为真。
  match self.checked_semantic_types.get(checked_meta_key(subject_meta)) {
    Some(@sem.Type::Refined(id, _)) =>
      if id.display_name == display_name {
        return Some(self.bool_const(b, true))
      }
    _ => ()
  }
  let sig = match self.find_sig(function_name) {
    Some(found) => found
    None => return None
  }
  let base_ty = if sig.params.length() > 0 { sig.params[0] } else { value_ty }
  let arg = lower_coerce(self, b, value, value_ty, base_ty, meta)
  Some(self.runtime_call(b, function_name, [arg], @ir.TBool, meta))
}

///|
/// 收集细化类型并为其生成运行时校验函数。
fn LowerCtx::collect_refined_types(
  self : LowerCtx,
  items : Array[@sem.TopItem],
) -> Array[(@sem.RefinedTypeDecl, LowerSig)] {
  let pending : Array[(@sem.RefinedTypeDecl, LowerSig)] = []
  let refined_names : Map[String, Bool] = Map([])
  for item in items {
    match item.kind {
      @sem.TopItemKind::RefinedType(decl) => refined_names[decl.name] = true
      _ => ()
    }
  }
  for item in self.imported_types.values() {
    match item.kind {
      @sem.TopItemKind::RefinedType(decl) => refined_names[decl.name] = true
      _ => ()
    }
  }
  for item in items {
    match item.kind {
      @sem.TopItemKind::RefinedType(decl) => {
        let function_name = refined_runtime_name(decl.name)
        self.refined_runtime[decl.name] = function_name
        self.refined_runtime[@sem.map_type_name(decl.name)] = function_name
        self.refined_mode[decl.name] = !decl.compile_time
        match decl.base_type.kind {
          @sem.TypeKind::Named(base_name, _, _) =>
            if refined_names.get(base_name) is Some(_) {
              self.refined_inner[decl.name] = base_name
            }
          _ => ()
        }
        if self.find_sig(function_name) is Some(_) {
          continue
        }
        let base_ty = self.resolve_type(decl.base_type)
        let stub = {
          ..new_function(function_name, "sunlot_" + function_name, @ir.CInternal),
          ret_ty: @ir.TBool,
        }
        stub.params.push({ name: decl.value_name, slot: 0, ty: base_ty })
        let index = self.module.add_function(stub)
        let sig : LowerSig = {
          name: function_name,
          index,
          params: [base_ty],
          ret: @ir.TBool,
          fallible: false,
          errors: [],
          is_external: false,
          external_index: -1,
          is_syscall: false,
          param_specs: [],
        }
        self.funcs[function_name] = sig
        pending.push((decl, sig))
      }
      _ => ()
    }
  }
  pending
}

///|
/// 在绑定位置按语义类型执行运行时细化校验。
fn LowerCtx::validate_refined_value(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  semantic_ty : @sem.Type,
  meta : @sem.NodeMeta,
) -> Unit {
  let display_name = match semantic_ty {
    @sem.Type::Refined(id, _) => id.display_name
    _ => return
  }
  if self.refined_mode.get(display_name) is Some(false) {
    return
  }
  self.validate_refined_binding(b, value, value_ty, display_name, meta)
}

///|
/// 从已核对语义类型取节点细化校验目标；非细化类型返回空。
fn refined_validation_target(
  semantic : @sem.Type?,
) -> String? {
  match semantic {
    Some(@sem.Type::Refined(id, _)) => Some(id.display_name)
    _ => None
  }
}

///|
/// 返回位置的细化类型校验：返回表达式静态类型为运行时细化类型时执行校验。
fn LowerCtx::validate_refined_return(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  expr : @sem.Expr,
  meta : @sem.NodeMeta,
) -> Unit {
  match self.checked_semantic_types.get(checked_meta_key(expr.meta)) {
    Some(sem_ty) => self.validate_refined_value(b, value, value_ty, sem_ty, meta)
    None => ()
  }
}

///|
/// 调用实参位置的细化类型校验：形参静态类型为运行时细化类型时执行校验。
fn LowerCtx::validate_refined_argument(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  semantic_ty : @sem.Type,
  meta : @sem.NodeMeta,
) -> Unit {
  self.validate_refined_value(b, value, value_ty, semantic_ty, meta)
}
