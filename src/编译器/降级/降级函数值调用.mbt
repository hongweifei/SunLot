///|
/// 降级函数值调用：函数引用名称、函数值构造与间接调用。

fn function_ref_name(inner : @sem.Expr) -> String {
  match inner.kind {
    @sem.ExprKind::Var(name) => name
    @sem.ExprKind::Member(member) => {
      let head = function_ref_name(member.object)
      if head.length() > 0 {
        head + "::" + member.member_name
      } else {
        member.member_name
      }
    }
    _ => ""
  }
}

///|
/// 将函数名转换为值函数对象，供函数类型参数传递与间接调用。
fn LowerCtx::lower_function_value(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (ps, ret, errors) = match func_ty {
    @ir.TFunc(params, ret_ty, errs) => (params, ret_ty, errs)
    _ => {
      self.report(meta, "函数值需要函数类型。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  if errors.length() > 0 {
    self.report(meta, "带错误效应的函数值暂不支持间接调用。")
    return (lower_default_value(self, b, func_ty, meta), func_ty)
  }
  let wrapper_name = self.fresh("函数值包装:")
  let wb = new_func_builder(wrapper_name, "sunlot_" + wrapper_name, @ir.CInternal)
  wb.set_return_type(ret)
  ignore(wb.add_param("环境", @ir.TRawPtr))
  let wrapper_env : Array[LowerVar] = []
  let wrapper_param_vals : Array[@ir.ValueId] = []
  let wrapper_param_tys : Array[Ty] = []
  for i in 0..<ps.length() {
    let pname = "参数" + i.to_string()
    let slot = wb.add_param(pname, ps[i])
    wrapper_env.push({ name: pname, slot, ty: ps[i], mutable: false })
    let v = wb.new_value(ps[i])
    wb.emit(instr_slot_read(v, slot))
    wrapper_param_vals.push(v)
    wrapper_param_tys.push(ps[i])
  }
  let mut produced = false
  match @builtin.resolve_builtin_function(name) {
    Some(func) => {
      let args : Array[@sem.Expr] = []
      for i in 0..<ps.length() {
        args.push({ kind: @sem.ExprKind::Var("参数" + i.to_string()), meta })
      }
      let (value, value_ty) = self.lower_semantic_builtin(
        wb, wrapper_env, func, args, meta, Some(ret),
      )
      if !wb.current_terminated() {
        if ty_equal(ret, @ir.TUnit) {
          wb.emit(instr_return_unit())
        } else {
          let coerced = lower_coerce(self, wb, value, value_ty, ret, meta)
          wb.emit(instr_return(coerced))
        }
      }
      produced = true
    }
    None => ()
  }
  if !produced {
    match self.find_sig(name) {
      Some(target) => {
        let result = self.call_named(
          wb, target.name, wrapper_param_vals, wrapper_param_tys, meta, Some(ret),
        )
        if !wb.current_terminated() {
          if ty_equal(ret, @ir.TUnit) {
            wb.emit(instr_return_unit())
          } else {
            wb.emit(instr_return(result.0))
          }
        }
        produced = true
      }
      None => ()
    }
  }
  if !produced {
    self.report(meta, "找不到函数值目标“" + name + "”。")
    return (lower_default_value(self, b, func_ty, meta), func_ty)
  }
  let wrapper_idx = self.module.add_function(wb.finish())
  let all_params : Array[Ty] = [@ir.TRawPtr]
  for pty in ps {
    all_params.push(pty)
  }
  self.funcs[wrapper_name] = {
    name: wrapper_name,
    index: wrapper_idx,
    params: all_params,
    ret,
    fallible: false,
    errors: [],
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: [],
  }
  let env_zero = lower_default_value(self, b, @ir.TRawPtr, meta)
  let result = b.new_value(func_ty)
  b.emit(instr_closure_new(result, wrapper_idx, env_zero))
  (result, func_ty)
}

fn LowerCtx::lower_indirect_value_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  callee_val : @ir.ValueId,
  callee_ty : Ty,
) -> (@ir.ValueId, Ty) {
  let (ps, ret, errors) = match callee_ty {
    @ir.TFunc(params, ret_ty, errs) => (params, ret_ty, errs)
    _ => return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  if errors.length() > 0 {
    self.report(meta, "带错误效应的函数值暂不支持间接调用。")
    return (lower_default_value(self, b, ret, meta), ret)
  }
  let values : Array[@ir.ValueId] = []
  for i in 0..<call.args.length() {
    let expected_ty = if i < ps.length() { Some(ps[i]) } else { None }
    let (v, vt) = self.lower_expr(b, env, call.args[i], expected_ty)
    let coerced = if i < ps.length() {
      lower_coerce(self, b, v, vt, ps[i], meta)
    } else {
      v
    }
    values.push(coerced)
  }
  let result = if ty_equal(ret, @ir.TUnit) {
    @ir.ValueId::from_int(-1)
  } else {
    b.new_value(ret)
  }
  b.emit(instr_call_indirect(callee_val, values, result))
  if ty_equal(ret, @ir.TUnit) {
    (@ir.ValueId::from_int(-1), @ir.TUnit)
  } else {
    (result, ret)
  }
}

fn LowerCtx::lower_function_value_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  callee_ty : Ty,
) -> (@ir.ValueId, Ty) {
  let callee_name = match call.callee.kind {
    @sem.ExprKind::Var(name) => name
    _ => ""
  }
  let callee_item = match find_lower_var(env, callee_name) {
    Some((_, item)) => Some(item)
    None => None
  }
  let item = match callee_item {
    Some(found) => found
    None => {
      let ret = match callee_ty {
        @ir.TFunc(_, ret_ty, _) => ret_ty
        _ => @ir.TRawPtr
      }
      self.report(meta, "函数值“" + callee_name + "”不在当前作用域。")
      return (lower_default_value(self, b, ret, meta), ret)
    }
  }
  let (callee_val, _) = self.read_lower_var(b, item, meta)
  self.lower_indirect_value_call(b, env, call, meta, callee_val, callee_ty)
}
