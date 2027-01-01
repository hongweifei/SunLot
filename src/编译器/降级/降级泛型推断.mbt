///|
/// 通用泛型方法/函数类型实参推断：把调用点实参（含函数值回调、容器、
/// 期望类型）与形参类型逐一对照，绑定方法声明的泛型参数。

///|
/// 在函数值类型中，将形参方向的泛型参数与实参方向的同位置类型对照；
/// 返回方向再与对应位置的闭包返回类型对照，兼容协变/逆变位置。
fn LowerCtx::bind_generic_type_expr_bidirectional(
  self : LowerCtx,
  formal : @sem.TypeExpr,
  actual : Ty,
  generics : Map[String, Bool],
  bindings : Map[String, Ty],
) -> Bool {
  match formal.kind {
    @sem.TypeKind::Function(fparams, fret, _) => match actual {
      @ir.TFunc(aparams, aret, _) => {
        if fparams.length() != aparams.length() {
          return false
        }
        let mut ok = true
        for i in 0..<fparams.length() {
          if ok && !self.bind_generic_type_expr_bidirectional(
            fparams[i], aparams[i], generics, bindings,
          ) {
            ok = false
          }
        }
        match fret {
          Some(return_te) =>
            if ok && !ty_equal(aret, @ir.TRawPtr) &&
              !ty_equal(aret, @ir.TAny) {
              if !self.bind_generic_type_expr_bidirectional(
                return_te, aret, generics, bindings,
              ) {
                ok = false
              }
            } else {
              ()
            }
          None => ()
        }
        ok
      }
      _ => false
    }
    _ => self.bind_generic_type_expr(formal, actual, generics, bindings)
  }
}

///|
/// 从泛型函数体闭包表达式的参数标注/返回标注中提取局部绑定；
/// 用于实参本身是闭包、但调用点仅给出弱/原始指针类型时补齐泛型参数。
fn LowerCtx::bind_generic_from_closure_templates(
  self : LowerCtx,
  formal : @sem.TypeExpr,
  arg_expr : @sem.Expr,
  generics : Map[String, Bool],
  bindings : Map[String, Ty],
) -> Bool {
  let closure = match arg_expr.kind {
    @sem.ExprKind::Closure(found) => found
    _ => return false
  }
  let formal_params : Array[@sem.TypeExpr] = match formal.kind {
    @sem.TypeKind::Function(params, _, _) => params
    @sem.TypeKind::Named(_, _, _) => return false
    _ => return false
  }
  let mut ok = formal_params.length() == closure.params.length()
  for i in 0..<closure.params.length() {
    let annotated = match closure.params[i].type_expr {
      Some(te) => self.resolve_type(te)
      None => @ir.TRawPtr
    }
    if !ty_equal(annotated, @ir.TRawPtr) && !ty_equal(annotated, @ir.TAny) {
      if ok && !self.bind_generic_type_expr_bidirectional(
        formal_params[i], annotated, generics, bindings,
      ) {
        ok = false
      }
    }
  }
  match closure.return_type {
    Some(ret_te) => {
      let annotated_ret = self.resolve_type(ret_te)
      let formal_ret : @sem.TypeExpr? = match formal.kind {
        @sem.TypeKind::Function(_, Some(found), _) => Some(found)
        _ => None
      }
      match formal_ret {
        Some(found) if !ty_equal(annotated_ret, @ir.TRawPtr) &&
          !ty_equal(annotated_ret, @ir.TAny) =>
          if ok && !self.bind_generic_type_expr_bidirectional(
            found, annotated_ret, generics, bindings,
          ) {
            ok = false
          }
        _ => ()
      }
    }
    None => ()
  }
  ok
}

///|
/// 推断已解析泛型实现方法（`generic_sources` 中的 Impl 项）的调用点
/// 类型实参。支持非泛型接收者上的泛型方法：按结果/期望类型、实参已检查
/// 类型、实参表达式推断和闭包标注联合求解。
fn LowerCtx::infer_generic_method_call_args(
  self : LowerCtx,
  key : String,
  method_name : String,
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
  expected : Ty?,
  receiver_ty~ : Ty? = None,
) -> Array[Ty]? {
  let item = match self.generic_sources.get(key) {
    Some(found) => found
    None => return None
  }
  let impl_decl = match item.kind {
    @sem.TopItemKind::Impl(found) => found
    _ => return None
  }
  let mut method_opt : @sem.FunctionDecl? = None
  for candidate in impl_decl.methods {
    if candidate.name == method_name {
      method_opt = Some(candidate)
    }
  }
  let method = match method_opt {
    Some(found) => found
    None => return None
  }
  let type_params = if impl_decl.type_params.length() > 0 {
    impl_decl.type_params
  } else {
    method.type_params
  }
  if type_params.length() == 0 {
    return None
  }
  let generics : Map[String, Bool] = Map([])
  for param in type_params {
    generics[param.name] = true
  }
  let bindings : Map[String, Ty] = Map([])
  // 期望类型优先于已检查类型（`Iter[String]` 作为 `Iter[StringView]` 的实参时，
  // `String`/`StringView` 在 IR 里是不同的文本类型，应以调用点期望为准）。
  match (method.return_type, expected) {
    (Some(te), Some(concrete)) => ignore(
      self.bind_generic_type_expr(te, concrete, generics, bindings),
    )
    _ => ()
  }
  match (method.return_type, self.checked_type_of(meta)) {
    (Some(te), Some(concrete)) => ignore(
      self.bind_generic_type_expr(te, concrete, generics, bindings),
    )
    _ => ()
  }
  // 接收者类型也参与绑定（如 `ArrayView[T]` 上的方法：`T` 只出现在 self 形参上）。
  match (method.params.length() > 0, receiver_ty) {
    (true, Some(rty)) => match method.params[0].type_expr {
      Some(te) => ignore(
        self.bind_generic_type_expr_bidirectional(te, rty, generics, bindings),
      )
      None => ()
    }
    _ => ()
  }
  // 带接收者的调用实参不含 self：从第 1 个形参起按顺序绑定；默认参数在尾部，
  // 不能用「形参数减实参数」的偏移（会错位到 trailing 之类的默认形参上）。
  let arg_param_start = if receiver_ty is Some(_) && method.params.length() > 0 {
    1
  } else {
    0
  }
  let offset = if receiver_ty is Some(_) {
    0
  } else if method.params.length() > args.length() {
    method.params.length() - args.length()
  } else {
    0
  }
  for i in 0..<args.length() {
    let pi = i + offset + arg_param_start
    if pi >= method.params.length() {
      continue
    }
    let param_te = match method.params[pi].type_expr {
      Some(found) => found
      None => continue
    }
    match self.checked_type_of(args[i].meta) {
      Some(found) if !ty_equal(found, @ir.TRawPtr) &&
        !ty_equal(found, @ir.TAny) => ignore(
        self.bind_generic_type_expr_bidirectional(
          param_te, found, generics, bindings,
        ),
      )
      _ => match self.infer_expr_type([], args[i]) {
        Some(found) if !ty_equal(found, @ir.TRawPtr) &&
          !ty_equal(found, @ir.TAny) => ignore(
          self.bind_generic_type_expr_bidirectional(
            param_te, found, generics, bindings,
          ),
        )
        _ => {
          ignore(
            self.bind_generic_from_closure_templates(
              param_te, args[i], generics, bindings,
            ),
          )
        }
      }
    }
  }
  let fallback : Ty = match expected {
    Some(found) if !ty_equal(found, @ir.TRawPtr) &&
      !ty_equal(found, @ir.TAny) => found
    _ => match self.current_ret {
      @ir.TRawPtr | @ir.TAny => @ir.TUnit
      found => found
    }
  }
  let result : Array[Ty] = []
  for param in type_params {
    match bindings.get(param.name) {
      Some(found) => result.push(found)
      None => result.push(fallback)
    }
  }
  Some(result)
}

///|
/// 判断泛型方法调用推断是否有未解析的类型实参。
fn generic_type_args_unresolved(args : Array[Ty]) -> Bool {
  for ty in args {
    if ty_equal(ty, @ir.TRawPtr) || ty_equal(ty, @ir.TAny) {
      return true
    }
  }
  false
}
