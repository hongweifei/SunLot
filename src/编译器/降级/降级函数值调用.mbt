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
/// 函数值目标类别。
enum FunctionValueTarget {
  FunctionValueLocal(String)
  FunctionValueBuiltin(@builtin.BuiltinFunction)
  FunctionValueLinked(String, @sem.LinkedFunctionSignature)
}

///|
/// 按源码泛型结构体/枚举实例保存的类型实参绑定泛型名；具体类型不是同名源码实例时返回假。
fn LowerCtx::bind_generic_source_instance(
  self : LowerCtx,
  name : String,
  args : Array[@sem.TypeExpr],
  concrete : Ty,
  generics : Map[String, Bool],
  bindings : Map[String, Ty],
) -> Bool {
  match concrete {
    @ir.TStruct(id) | @ir.TEnum(id) =>
      match self.specialized_type_base.get(id) {
        Some(base) if args.length() > 0 &&
          (base == name || last_type_name_segment(base) == name) =>
          match self.specialized_type_args.get(id) {
            Some(concrete_args) if concrete_args.length() == args.length() => {
              let mut ok = true
              for i in 0..<args.length() {
                if ok && !self.bind_generic_type_expr(
                  args[i], concrete_args[i], generics, bindings,
                ) {
                  ok = false
                }
              }
              ok
            }
            _ => false
          }
        _ => false
      }
    _ => false
  }
}

///|
/// 将类型表达式与具体类型对照，绑定泛型函数引用的类型实参。
fn LowerCtx::bind_generic_type_expr(
  self : LowerCtx,
  te : @sem.TypeExpr,
  concrete : Ty,
  generics : Map[String, Bool],
  bindings : Map[String, Ty],
) -> Bool {
  match te.kind {
    @sem.TypeKind::Named(name, _, args) => {
      if generics.get(name) is Some(_) {
        match bindings.get(name) {
          Some(existing) => ty_equal(existing, concrete)
          None => {
            bindings[name] = concrete
            true
          }
        }
      } else {
        match name {
          "Array" | "表" => match concrete {
            @ir.TArray(elem) =>
              args.length() == 1 &&
              self.bind_generic_type_expr(args[0], elem, generics, bindings)
            _ => false
          }
          "ArrayView" | "只读表视图" | "ReadOnlyArray" | "ArrayViewMut" |
          "MutArrayView" | "可变表视图" | "可变数组视图" => match concrete {
            @ir.TArrayView(elem, _) =>
              args.length() == 1 &&
              self.bind_generic_type_expr(args[0], elem, generics, bindings)
            _ => false
          }
          "FixedArray" | "定长表" => match concrete {
            @ir.TFixedArray(elem, _) =>
              args.length() == 1 &&
              self.bind_generic_type_expr(args[0], elem, generics, bindings)
            _ => false
          }
          "Option" | "选项" => match concrete {
            @ir.TOption(elem) =>
              args.length() == 1 &&
              self.bind_generic_type_expr(args[0], elem, generics, bindings)
            _ => false
          }
          "Result" | "结果" => match concrete {
            @ir.TErrorResult(ok, _) =>
              args.length() >= 1 &&
              self.bind_generic_type_expr(args[0], ok, generics, bindings)
            _ => false
          }
          "Ref" | "引用" => match concrete {
            @ir.TRefCell(elem) =>
              args.length() == 1 &&
              self.bind_generic_type_expr(args[0], elem, generics, bindings)
            _ => false
          }
          "Map" | "映射" => match concrete {
            @ir.TMap(k, v) =>
              args.length() == 2 &&
              self.bind_generic_type_expr(args[0], k, generics, bindings) &&
              self.bind_generic_type_expr(args[1], v, generics, bindings)
            _ => self.bind_generic_source_instance(
              name, args, concrete, generics, bindings,
            )
          }
          _ => match @sem.resolve_builtin_generic(name) {
            Some(@sem.BuiltinGeneric::FixedArrayKind) => match concrete {
              @ir.TFixedArray(elem, _) =>
                args.length() == 1 &&
                self.bind_generic_type_expr(args[0], elem, generics, bindings)
              _ => false
            }
            Some(_) => false
            None => match @sem.resolve_builtin_scalar_type(name) {
              Some(scalar) => ty_equal(self.semantic_ty_to_ir(scalar), concrete)
              None => {
                if args.length() > 0 {
                  self.bind_generic_source_instance(
                    name, args, concrete, generics, bindings,
                  )
                } else {
                  let resolved = self.resolve_type(te)
                  ty_equal(resolved, concrete)
                }
              }
            }
          }
        }
      }
    }
    @sem.TypeKind::Option(inner) => match concrete {
      @ir.TOption(elem) => self.bind_generic_type_expr(inner, elem, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Array(inner) => match concrete {
      @ir.TArray(elem) => self.bind_generic_type_expr(inner, elem, generics, bindings)
      _ => false
    }
    @sem.TypeKind::FixedArray(inner) => match concrete {
      @ir.TFixedArray(elem, _) => self.bind_generic_type_expr(inner, elem, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Map(key_te, value_te) => match concrete {
      @ir.TMap(k, v) =>
        self.bind_generic_type_expr(key_te, k, generics, bindings) &&
        self.bind_generic_type_expr(value_te, v, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Ref(inner) => match concrete {
      @ir.TRefCell(elem) => self.bind_generic_type_expr(inner, elem, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Result(ok_te, _) => match concrete {
      @ir.TErrorResult(ok, _) =>
        self.bind_generic_type_expr(ok_te, ok, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Tuple(items) => match concrete {
      @ir.TTuple(elems) =>
        items.length() == elems.length() &&
        {
          let mut ok = true
          for i in 0..<items.length() {
            if ok && !self.bind_generic_type_expr(
              items[i], elems[i], generics, bindings,
            ) {
              ok = false
            }
          }
          ok
        }
      _ => false
    }
    @sem.TypeKind::Array(elem) => match concrete {
      @ir.TArray(inner) =>
        self.bind_generic_type_expr(elem, inner, generics, bindings)
      _ => false
    }
    @sem.TypeKind::FixedArray(elem) => match concrete {
      @ir.TFixedArray(inner, _) =>
        self.bind_generic_type_expr(elem, inner, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Map(key, value) => match concrete {
      @ir.TMap(k, v) =>
        self.bind_generic_type_expr(key, k, generics, bindings) &&
        self.bind_generic_type_expr(value, v, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Option(inner) => match concrete {
      @ir.TOption(elem) =>
        self.bind_generic_type_expr(inner, elem, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Result(ok, _) => match concrete {
      @ir.TErrorResult(ok_ty, _) =>
        self.bind_generic_type_expr(ok, ok_ty, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Ref(inner) => match concrete {
      @ir.TRefCell(elem) =>
        self.bind_generic_type_expr(inner, elem, generics, bindings)
      _ => false
    }
    @sem.TypeKind::Function(params, ret, _) => match concrete {
      @ir.TFunc(cparams, cret, _) =>
        params.length() == cparams.length() &&
        {
          let mut ok = true
          for i in 0..<params.length() {
            if ok && !self.bind_generic_type_expr(
              params[i], cparams[i], generics, bindings,
            ) {
              ok = false
            }
          }
          if ok {
            match ret {
              Some(ret_expr) => ok = self.bind_generic_type_expr(
                ret_expr, cret, generics, bindings,
              )
              None => ok = ty_equal(cret, @ir.TUnit)
            }
          }
          ok
        }
      _ => false
    }
    @sem.TypeKind::Unit => ty_equal(concrete, @ir.TUnit)
    _ => false
  }
}

///|
/// 根据期望函数类型推断泛型函数的类型实参。
fn LowerCtx::infer_generic_function_args(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> Array[Ty]? {
  let (params, ret) = match func_ty {
    @ir.TFunc(found_params, found_ret, _) => (found_params, found_ret)
    _ => return None
  }
  if decl.params.length() != params.length() {
    return None
  }
  let generics : Map[String, Bool] = Map([])
  for type_param in decl.type_params {
    generics[type_param.name] = true
  }
  let bindings : Map[String, Ty] = Map([])
  for i in 0..<decl.params.length() {
    match decl.params[i].type_expr {
      Some(te) => if !self.bind_generic_type_expr(
        te, params[i], generics, bindings,
      ) {
        self.report(meta, "泛型函数引用的参数类型无法与目标函数类型匹配。")
        return None
      }
      None => ()
    }
  }
  match decl.return_type {
    Some(te) => if !self.bind_generic_type_expr(te, ret, generics, bindings) {
      self.report(meta, "泛型函数引用的返回类型无法与目标函数类型匹配。")
      return None
    }
    None => ()
  }
  let result : Array[Ty] = []
  for type_param in decl.type_params {
    match bindings.get(type_param.name) {
      Some(found) => result.push(found)
      None => {
        self.report(
          meta,
          "泛型函数引用缺少类型参数“" + type_param.name + "”的具体类型。",
        )
        return None
      }
    }
  }
  Some(result)
}

///|
/// 解析链接签名键对应的函数值目标。
fn LowerCtx::resolve_key_function_value_target(
  self : LowerCtx,
  key : String,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> FunctionValueTarget? {
  match self.generic_sources.get(key) {
    Some(item) => match item.kind {
      @sem.TopItemKind::Function(decl) => if decl.type_params.length() > 0 {
        match self.infer_generic_function_args(decl, func_ty, meta) {
          Some(type_args) => {
            match self.specialize_generic_function(key, type_args, meta) {
              Some(sig) => return Some(FunctionValueLocal(sig.name))
              None => return None
            }
          }
          None => return None
        }
      }
      _ => ()
    }
    None => ()
  }
  match self.linked_signatures.get(key) {
    Some(decl) => {
      let mut generic = false
      for ty in decl.params {
        if ty is @sem.Type::GenericParam(_) {
          generic = true
        }
      }
      if decl.ret is @sem.Type::GenericParam(_) {
        generic = true
      }
      if generic {
        self.report(
          meta,
          "泛型函数“" + key + "”缺少可单态化的源码实现。",
        )
        return None
      }
      Some(FunctionValueLinked(key, decl))
    }
    None => None
  }
}

///|
/// 解析包限定函数值目标。
fn LowerCtx::resolve_package_function_value_target(
  self : LowerCtx,
  alias : String,
  member : String,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> FunctionValueTarget? {
  let target = match self.resolve_package_target(alias) {
    Some(found) => found
    None => return None
  }
  let actual = self.resolve_package_member(alias, member)
  self.resolve_key_function_value_target(target + "::" + actual, func_ty, meta)
}

///|
/// 按限定名称解析函数值目标。
fn LowerCtx::resolve_function_value_target(
  self : LowerCtx,
  name : String,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> FunctionValueTarget? {
  match @builtin.resolve_builtin_function(name) {
    Some(func) => return Some(FunctionValueBuiltin(func))
    None => ()
  }
  if self.find_sig(name) is Some(_) {
    return Some(FunctionValueLocal(name))
  }
  if name.contains("::") {
    let qualifier = lower_name_prefix(name)
    let member = lower_last_name_segment(name)
    match self.lookup_package_alias(qualifier) {
      Some(_) => match self.resolve_package_function_value_target(
        qualifier, member, func_ty, meta,
      ) {
        Some(found) => return Some(found)
        None => ()
      }
      None => ()
    }
    match self.impl_methods.get(qualifier + "::" + member) {
      Some(symbol) => if self.find_sig(symbol) is Some(_) {
        return Some(FunctionValueLocal(symbol))
      }
      None => ()
    }
    match self.resolve_key_function_value_target(name, func_ty, meta) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
/// 解析函数引用表达式对应的函数值目标。
fn LowerCtx::resolve_function_value_expr_target(
  self : LowerCtx,
  env : Array[LowerVar],
  expr : @sem.Expr,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> FunctionValueTarget? {
  match expr.kind {
    @sem.ExprKind::Var(name) =>
      self.resolve_function_value_target(name, func_ty, meta)
    @sem.ExprKind::PackageRef(_) => None
    @sem.ExprKind::Member(member) => match member.object.kind {
      @sem.ExprKind::PackageRef(alias) =>
        self.resolve_package_function_value_target(
          alias, member.member_name, func_ty, meta,
        )
      @sem.ExprKind::Var(qualifier) =>
        match self.impl_methods.get(qualifier + "::" + member.member_name) {
          Some(symbol) => if self.find_sig(symbol) is Some(_) {
            Some(FunctionValueLocal(symbol))
          } else {
            None
          }
          None => None
        }
      _ => {
        let name = function_ref_name(expr)
        if name.length() > 0 {
          self.resolve_function_value_target(name, func_ty, meta)
        } else {
          None
        }
      }
    }
    _ => None
  }
}

///|
/// 生成函数值包装函数的返回路径。
fn LowerCtx::emit_function_value_return(
  self : LowerCtx,
  wb : FuncBuilder,
  result : @ir.ValueId,
  result_ty : Ty,
  ret : Ty,
  errors : Array[@ir.TypeId],
  meta : @sem.NodeMeta,
) -> Unit {
  if wb.current_terminated() {
    return
  }
  let fallible = errors.length() > 0
  let wrapper_ret = if fallible {
    @ir.TErrorResult(ret, errors)
  } else {
    ret
  }
  match result_ty {
    @ir.TErrorResult(_, _) => if fallible {
      if ty_equal(result_ty, wrapper_ret) {
        wb.emit(instr_return(result))
      } else {
        self.report(meta, "函数值错误效应与目标函数不一致。")
        wb.emit(instr_return(lower_default_value(self, wb, wrapper_ret, meta)))
      }
    } else {
      self.report(meta, "函数值声明不带错误效应，但目标函数可能失败。")
      wb.emit(instr_return(lower_default_value(self, wb, wrapper_ret, meta)))
    }
    _ => if fallible {
      let ok_val = if ty_equal(ret, @ir.TUnit) {
        let dummy = wb.new_value(ty_i32())
        wb.emit(instr_const_int(dummy, 0L))
        dummy
      } else {
        lower_coerce(self, wb, result, result_ty, ret, meta)
      }
      let zero = lower_default_value(self, wb, @ir.TError(None), meta)
      let packed = wb.new_value(wrapper_ret)
      wb.emit(instr_new_error_result(packed, ok_val, zero))
      wb.emit(instr_return(packed))
    } else if ty_equal(ret, @ir.TUnit) {
      wb.emit(instr_return_unit())
    } else {
      let coerced = lower_coerce(self, wb, result, result_ty, ret, meta)
      wb.emit(instr_return(coerced))
    }
  }
}

///|
/// 将解析出的函数值目标包装为闭包对象。
fn LowerCtx::lower_function_value_target(
  self : LowerCtx,
  b : FuncBuilder,
  target : FunctionValueTarget,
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
  let fallible = errors.length() > 0
  let wrapper_name = self.fresh("函数值包装:")
  let wb = new_func_builder(wrapper_name, "sunlot_" + wrapper_name, @ir.CInternal)
  let wrapper_ir_ret = if fallible {
    @ir.TErrorResult(ret, errors)
  } else {
    ret
  }
  wb.set_return_type(wrapper_ir_ret)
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
  match target {
    FunctionValueBuiltin(func) => {
      let args : Array[@sem.Expr] = []
      for i in 0..<ps.length() {
        args.push({
          kind: @sem.ExprKind::Var("参数" + i.to_string()),
          meta,
        })
      }
      let (value, value_ty) = self.lower_semantic_builtin(
        wb, wrapper_env, func, args, meta, Some(ret),
      )
      self.emit_function_value_return(
        wb, value, value_ty, ret, errors, meta,
      )
      produced = true
    }
    FunctionValueLocal(name) => match self.find_sig(name) {
      Some(sig) => {
        let (result, result_ty) = self.call_named(
          wb, sig.name, wrapper_param_vals, wrapper_param_tys, meta, Some(ret),
        )
        self.emit_function_value_return(
          wb, result, result_ty, ret, errors, meta,
        )
        produced = true
      }
      None => ()
    }
    FunctionValueLinked(key, decl) => {
      let (result, result_ty) = self.call_linked_values(
        wb, key, decl, wrapper_param_vals, wrapper_param_tys, ret, meta,
      )
      self.emit_function_value_return(
        wb, result, result_ty, ret, errors, meta,
      )
      produced = true
    }
  }
  if !produced {
    self.report(meta, "找不到函数值目标。")
    return (lower_default_value(self, b, func_ty, meta), func_ty)
  }
  let finished = { ..wb.finish(), error_types: errors }
  let wrapper_idx = self.module.add_function(finished)
  let all_params : Array[Ty] = [@ir.TRawPtr]
  for pty in ps {
    all_params.push(pty)
  }
  self.funcs[wrapper_name] = {
    name: wrapper_name,
    index: wrapper_idx,
    params: all_params,
    ret,
    fallible,
    errors,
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

///|
/// 按名称生成函数值包装。
fn LowerCtx::lower_function_value(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match self.resolve_function_value_target(name, func_ty, meta) {
    Some(target) =>
      self.lower_function_value_target(b, target, func_ty, meta)
    None => {
      self.report(meta, "找不到函数值目标“" + name + "”。")
      (lower_default_value(self, b, func_ty, meta), func_ty)
    }
  }
}

///|
/// 按表达式（局部、内置或跨包引用）生成函数值包装。
fn LowerCtx::lower_function_value_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  inner : @sem.Expr,
  func_ty : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match self.resolve_function_value_expr_target(env, inner, func_ty, meta) {
    Some(target) =>
      self.lower_function_value_target(b, target, func_ty, meta)
    None => {
      self.report(meta, "找不到函数值目标“" + function_ref_name(inner) + "”。")
      (lower_default_value(self, b, func_ty, meta), func_ty)
    }
  }
}

///|
/// 间接调用函数值；带错误效应时按错误结果返回并参与错误传播。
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
    _ => {
      self.report(meta, "间接调用目标必须为函数类型。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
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
  let result_ty = if errors.length() > 0 {
    @ir.TErrorResult(ret, errors)
  } else {
    ret
  }
  let unit_result = ty_equal(result_ty, @ir.TUnit)
  let result = if unit_result {
    @ir.ValueId::from_int(-1)
  } else {
    b.new_value(result_ty)
  }
  b.emit(instr_call_indirect(callee_val, values, result))
  if unit_result {
    (@ir.ValueId::from_int(-1), @ir.TUnit)
  } else {
    (result, result_ty)
  }
}

///|
/// 调用局部函数值变量。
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
