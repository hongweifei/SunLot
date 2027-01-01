///|
/// 降级函数声明：函数实现与声明、全局入口收集及函数声明集合构建。

fn LowerCtx::lower_function_impl(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  sig : LowerSig,
) -> Unit {
  let b = new_func_builder(decl.name, "sunlot_" + decl.name, @ir.CInternal)
  let saved_name = self.current_function_name
  self.current_function_name = decl.name
  self.emit_frame_enter(b, decl.meta)
  let ir_ret = if sig.fallible { @ir.TErrorResult(sig.ret, sig.errors) } else { sig.ret }
  b.set_return_type(ir_ret)
  let saved_fallible = self.current_fallible
  let saved_ret = self.current_ret
  let saved_errors = self.current_errors
  let saved_boxed = self.boxed_vars
  self.boxed_vars = Map([])
  self.current_fallible = sig.fallible
  self.current_ret = sig.ret
  self.current_errors = sig.errors
  let env : Array[LowerVar] = []
  for i in 0..<decl.params.length() {
    let p = decl.params[i]
    let ty = if i < sig.params.length() { sig.params[i] } else { @ir.TRawPtr }
    let slot = b.add_param(p.name, ty)
    env.push({ name: p.name, slot, ty, mutable: p.is_mut })
  }
  // MoonBit 允许实现方法省略返回类型（由 trait 声明补齐）且直接写字符串原语体
  // `= "%符号"`。此处统一将这种字符串体识别为原语函数体，避免生成返回字符串的
  // 错误指令；返回类型由调用点已检查类型或 trait 签名补齐。
  let primitive_symbol : String? = match decl.intrinsic {
    // `#intrinsic("%符号")` 标注的函数以标注为准，函数体只是占位。
    Some(found) if self.honor_intrinsic && (found.has_prefix("%") ||
      found.has_prefix("$moonbit.") || found == "moonbit_rt_get_random") => Some(found)
    _ => match decl.extern_name {
    Some(found) if found.symbol.has_prefix("%") ||
      found.symbol.has_prefix("$moonbit.") || found.symbol == "moonbit_rt_get_random" =>
      Some(found.symbol)
    _ => match decl.body {
      Some(block) if block.stmts.length() == 0 =>
        match block.tail {
          Some(expr) => match expr.kind {
            @sem.ExprKind::Literal(@sem.Literal::String(symbol)) =>
              if symbol.length() > 0 && (symbol.has_prefix("%") ||
                symbol.has_prefix("$moonbit.") || symbol == "moonbit_rt_get_random") {
                Some(symbol)
              } else {
                None
              }
            _ => None
          }
          None => None
        }
      _ => None
    }
    }
  }
  let handled_primitive = match primitive_symbol {
    Some(symbol) =>
      self.try_lower_primitive_body(
        b,
        env,
        { ..decl, kind: @sem.FunctionKind::Extern,
          extern_name: Some({ library: "", symbol }) },
        sig,
      )
    None => false
  }
  if handled_primitive {
    ()
  } else {
    match decl.body {
    Some(block) => {
      let (body_val, body_ty) = self.lower_block_value(b, env, block, Some(sig.ret), [], 0)
      if !b.current_terminated() {
        self.emit_frame_leave(b, decl.meta)
        if sig.fallible {
          let ok_val = if ty_equal(sig.ret, @ir.TUnit) {
            let dummy = b.new_value(ty_i32())
            b.emit(instr_const_int(dummy, 0L))
            dummy
          } else {
            lower_coerce(self, b, body_val, body_ty, sig.ret, decl.meta)
          }
          let zero = lower_default_value(self, b, @ir.TError(None), decl.meta)
          let res = b.new_value(@ir.TErrorResult(sig.ret, sig.errors))
          b.emit(instr_new_error_result(res, ok_val, zero))
          b.emit(instr_return(res))
        } else if ty_equal(sig.ret, @ir.TUnit) {
          b.emit(instr_return_unit())
        } else {
          let coerced = lower_coerce(self, b, body_val, body_ty, sig.ret, decl.meta)
          b.emit(instr_return(coerced))
        }
      }
    }
    None => if self.try_lower_primitive_body(b, env, decl, sig) {
      ()
    } else {
      if sig.fallible {
        let dummy = b.new_value(ty_i32())
        b.emit(instr_const_int(dummy, 0L))
        let zero = lower_default_value(self, b, @ir.TError(None), decl.meta)
        let res = b.new_value(@ir.TErrorResult(sig.ret, sig.errors))
        b.emit(instr_new_error_result(res, dummy, zero))
        b.emit(instr_return(res))
      } else if ty_equal(sig.ret, @ir.TUnit) {
        b.emit(instr_return_unit())
      } else {
        let def = lower_default_value(self, b, sig.ret, decl.meta)
        b.emit(instr_return(def))
      }
    }
    }
  }
  self.current_fallible = saved_fallible
  self.current_ret = saved_ret
  self.current_errors = saved_errors
  self.current_function_name = saved_name
  self.boxed_vars = saved_boxed
  let finished = {
    ..b.finish(),
    error_types: if sig.fallible { sig.errors } else { [] },
  }
  self.module.replace_function(sig.index, finished)
}

fn LowerCtx::lower_function_decl(
  self : LowerCtx,
  parent_b : FuncBuilder,
  env : Array[LowerVar],
  decl : @sem.FunctionDecl,
) -> Unit {
  let _ = parent_b
  let _ = env
  let (ret, params) = self.resolve_decl_type(decl)
  let (fallible, errors) = self.decl_effect_info(decl)
  let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
  let name = decl.name
  if self.find_sig(name) is Some(_) {
    self.report(decl.meta, "函数“" + name + "”重复定义。")
    return
  }
  let stub = { ..new_function(name, "sunlot_" + name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
  for i in 0..<params.length() {
    let pname = if i < decl.params.length() { decl.params[i].name } else { "参数" + i.to_string() }
    stub.params.push({ name: pname, slot: i, ty: params[i] })
  }
  let index = self.module.add_function(stub)
  let sig : LowerSig = {
    name,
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
  self.funcs[name] = sig
  self.lower_function_impl(decl, sig)
}

fn LowerCtx::infer_top_value_type(self : LowerCtx, expr : @sem.Expr) -> Ty {
  match self.infer_expr_type([], expr) {
    Some(t) => t
    None => @ir.TAny
  }
}

fn lower_global_init_stmt(name : String, value : @sem.Expr, meta : @sem.NodeMeta) -> @sem.Stmt {
  let target : @sem.Expr = { kind: @sem.ExprKind::Var(name), meta }
  {
    kind: @sem.StmtKind::Assign({ target, op: @sem.AssignOp::Assign, value, meta }),
    meta,
  }
}

fn entry_call_stmt(name : String, meta : @sem.NodeMeta) -> @sem.Stmt {
  let callee : @sem.Expr = { kind: @sem.ExprKind::Var(name), meta }
  let call : @sem.CallExpr = {
    callee,
    args: [],
    arg_labels: [],
    arg_optionals: [],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
  let expr : @sem.Expr = { kind: @sem.ExprKind::Call(call), meta }
  { kind: @sem.StmtKind::Evaluate(expr), meta }
}

fn LowerCtx::collect_globals_and_entry(
  self : LowerCtx,
  items : Array[@sem.TopItem],
) -> Array[@sem.Stmt] {
  let entry : Array[@sem.Stmt] = []
  let init_calls : Array[@sem.Stmt] = []
  for item in items {
    match item.kind {
      @sem.TopItemKind::Function(decl) => match decl.kind {
        @sem.FunctionKind::Main => entry.push(entry_call_stmt(decl.name, decl.meta))
        @sem.FunctionKind::Init => init_calls.push(entry_call_stmt(decl.name, decl.meta))
        _ => ()
      }
      @sem.TopItemKind::VarDecl(decl) => {
        let ty = match decl.type_expr {
          Some(te) => self.resolve_type(te)
          None => match decl.value {
            Some(e) => self.infer_top_value_type(e)
            None => @ir.TRawPtr
          }
        }
        let gname = if self.current_package_path.length() > 0 {
          self.current_package_path + "::" + decl.name
        } else {
          decl.name
        }
        ignore(self.module.add_global({
          name: gname,
          ty,
          mutable: true,
          root: is_managed(ty),
          has_init: false,
          init_int: 0L,
          line: decl.meta.span.start.line,
          col: decl.meta.span.start.column,
        }))
        self.globals[decl.name] = ty
        self.globals[gname] = ty
        match decl.value {
          Some(e) => entry.push(lower_global_init_stmt(gname, e, decl.meta))
          None => ()
        }
      }
      @sem.TopItemKind::ConstDecl(decl) => {
        // 顶层固定名称按普通全局登记并生成初始化语句，令外部取值链接项能解析到同名全局；
        // 内联展开只用于局部固定名称的降级路径，模块全局保持单一权威定义。
        let ty = match decl.type_expr {
          Some(te) => self.resolve_type(te)
          None => self.infer_top_value_type(decl.value)
        }
        let gname = if self.current_package_path.length() > 0 {
          self.current_package_path + "::" + decl.name
        } else {
          decl.name
        }
        ignore(self.module.add_global({
          name: gname,
          ty,
          mutable: true,
          root: is_managed(ty),
          has_init: false,
          init_int: 0L,
          line: decl.meta.span.start.line,
          col: decl.meta.span.start.column,
        }))
        self.globals[decl.name] = ty
        self.globals[gname] = ty
        match self.const_int_literal_value(decl.value) {
          Some(value) => self.const_int_values[decl.name] = value
          None => ()
        }
        entry.push(lower_global_init_stmt(gname, decl.value, decl.meta))
      }
      @sem.TopItemKind::Statement(stmt) => entry.push(stmt)
      @sem.TopItemKind::ModuleInit(block) => {
        for stmt in block.stmts {
          entry.push(stmt)
        }
      }
      _ => ()
    }
  }
  if init_calls.length() > 0 {
    let combined : Array[@sem.Stmt] = []
    for stmt in init_calls {
      combined.push(stmt)
    }
    for stmt in entry {
      combined.push(stmt)
    }
    return combined
  }
  entry
}

fn LowerCtx::collect_functions(
  self : LowerCtx,
  items : Array[@sem.TopItem],
) -> Array[@sem.FunctionDecl] {
  let decls : Array[@sem.FunctionDecl] = []
  for item in items {
    match item.kind {
      @sem.TopItemKind::Trait(decl) => {
        for method in decl.methods {
          self.trait_methods[decl.name + "::" + method.name] = method
        }
      }
      @sem.TopItemKind::Function(decl) => if decl.type_params.length() == 0 {
        decls.push(decl)
      }
      // 顶层固定名称的初值先登记，供默认参数表达式在声明包上下文折叠。
      @sem.TopItemKind::ConstDecl(decl) =>
        self.const_inits[decl.name] = decl.value
      @sem.TopItemKind::Impl(impl_decl) => {
        // `impl X with fn ...` 省略实现目标：X 为特质时是缺省方法体，不在本包具体降级；
        // X 为类型时按本类型实现降级，接收者类型取该类型名。
        let inherent_target : String? = match impl_decl.trait_type {
          Some(type_expr) => match type_expr.kind {
            @sem.TypeKind::Named(name, _, _) =>
              if self.name_is_trait(name) { None } else { Some(name) }
            _ => None
          }
          None => None
        }
        let is_generic = match inherent_target {
          Some(_) => false
          None => impl_decl.type_params.length() > 0
        }
        if is_generic {
          continue
        }
        let self_type_expr : @sem.TypeExpr = match inherent_target {
          Some(name) => {
            kind: @sem.TypeKind::Named(name, None, []),
            meta: impl_decl.meta,
          }
          None => impl_decl.for_type
        }
        let type_key = match inherent_target {
          Some(name) => name
          None => lower_impl_type_key(impl_decl.for_type)
        }
        let inherent_names : Map[String, Bool] = Map([])
        for candidate in items {
          match candidate.kind {
            @sem.TopItemKind::Impl(other) =>
              if other.type_params.length() == 0 &&
                other.trait_type is None {
                let other_key = lower_impl_type_key(other.for_type)
                for method in other.methods {
                  inherent_names[other_key + "::" + method.name] = true
                }
              }
            _ => ()
          }
        }
        for method in impl_decl.methods {
          if method.type_params.length() > 0 {
            continue
          }
          let method_key = type_key + "::" + method.name
          if impl_decl.trait_type is Some(_) &&
            inherent_names.get(method_key) is Some(_) {
            continue
          }
          let symbol = "#impl:" + type_key + "::" + method.name
          if impl_decl.trait_type is None ||
            self.impl_methods.get(method_key) is None {
            self.impl_methods[method_key] = symbol
          }
          // 特质限定键：同一类型在不同特质下可能有同名方法（如 Show::output 与
          // Leb128::output），按「特质::类型::方法」单独登记才能按语义归属区分。
          match impl_decl.trait_type {
            Some(trait_te) => match trait_te.kind {
              @sem.TypeKind::Named(trait_name, _, _) => {
                let trait_short = last_type_name_segment(trait_name)
                self.trait_impl_methods[trait_short + "::" + method_key] = symbol
                self.trait_impl_methods[trait_name + "::" + method_key] = symbol
              }
              _ => ()
            }
            None => ()
          }
          let mut bound = lower_bind_impl_self(method, self_type_expr)
          match (inherent_target, impl_decl.trait_type) {
            (Some(_), _) => ()
            (None, Some(trait_te)) => match trait_te.kind {
              @sem.TypeKind::Named(trait_name, _, _) =>
                match self.trait_methods.get(trait_name + "::" + method.name) {
                  Some(tm) => {
                    if bound.effect is None && tm.effect is Some(_) {
                      bound = { ..bound, effect: tm.effect }
                    }
                    if bound.return_type is None {
                      match tm.return_type {
                        Some(te) => {
                          bound = {
                            ..bound,
                            return_type: Some(
                              lower_subst_self_type(te, impl_decl.for_type),
                            ),
                          }
                        }
                        None => ()
                      }
                    }
                    // 实现方法省略的形参类型从 trait 方法签名补齐（如 `output(self, logger)`
                    // 的 `logger` 取 `&Logger`），否则会退成原始指针，方法分派失败。
                    let filled = bound.params
                    for i in 0..<filled.length() {
                      if i < tm.params.length() && filled[i].type_expr is None {
                        match tm.params[i].type_expr {
                          Some(te) => {
                            filled[i] = {
                              ..filled[i],
                              type_expr: Some(
                                lower_subst_self_type(te, impl_decl.for_type),
                              ),
                            }
                          }
                          None => ()
                        }
                      }
                    }
                    bound = { ..bound, params: filled }
                  }
                  None => ()
                }
              _ => ()
            }
            (None, None) => ()
          }
          decls.push({ ..bound, name: symbol, type_params: [] })
        }
      }
      _ => ()
    }
  }
  // 单态化发生在调用方模块：被使用特质的声明包是导入项，本包未声明该特质。
  // 从导入类型仓库登记其方法签名，供省略标注的实现方法按签名定型；本包优先。
  for item in self.imported_types.values() {
    match item.kind {
      @sem.TopItemKind::Trait(decl) => {
        for method in decl.methods {
          let key = decl.name + "::" + method.name
          if self.trait_methods.get(key) is None {
            self.trait_methods[key] = method
          }
        }
      }
      _ => ()
    }
  }
  let normal : Array[@sem.FunctionDecl] = []
  for decl in decls {
    if self.find_sig(decl.name) is Some(_) ||
      self.trait_function_decls.get(decl.name) is Some(_) {
      self.report(decl.meta, "函数“" + decl.name + "”重复定义。")
      continue
    }
    let is_trait_object_function = self.function_has_trait_object_param(decl)
    // 只含 Logger 特质对象参数的函数：Logger 在中间表示中按字符串构建器具体化，可直接
    // 生成源码符号；同包内其他函数引用它时无需依赖跨包「所需符号」清单，故一律生成。
    if is_trait_object_function && !self.function_trait_params_all_logger(decl) {
      self.trait_function_decls[decl.name] = decl
      continue
    }
    self.generic_params = Map([])
    for param in decl.type_params {
      self.generic_params[param.name] = true
    }
    let (ret, params) = self.resolve_decl_type(decl)
    let (fallible, errors) = self.decl_effect_info(decl)
    let extern_parts = match decl.extern_name {
      Some(found) => Some((found.library, found.symbol))
      None => None
    }
    if decl.kind == @sem.FunctionKind::Extern || extern_parts is Some(_) {
      let (library, symbol) = match extern_parts {
        Some(found) => found
        None => ("", decl.name)
      }
      // `$moonbit.*` 与 `moonbit_rt_get_random` 是 core 的 C 侧运行原语：按原语函数体降级到
      // 本仓库运行库实现，不能登记成外部导入（否则链接时落到默认导入库）。
      if symbol.starts_with("%") || symbol.has_prefix("$moonbit.") ||
        symbol == "moonbit_rt_get_random" {
        let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
        let stub = { ..new_function(decl.name, "sunlot_" + decl.name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
        for i in 0..<params.length() {
          let pname = if i < decl.params.length() { decl.params[i].name } else { "参数" + i.to_string() }
          stub.params.push({ name: pname, slot: i, ty: params[i] })
        }
        let index = self.module.add_function(stub)
        self.funcs[decl.name] = {
          name: decl.name,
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
        normal.push(decl)
        continue
      }
      let is_syscall = symbol == "__syscall"
      let conv = if is_syscall { @ir.CSyscall } else { @ir.CExternal }
      let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
      let ext_index = self.module.add_external({
        name: decl.name,
        library,
        symbol,
        params,
        ret_ty: ir_ret,
        conv,
        is_syscall,
      })
      self.funcs[decl.name] = {
        name: decl.name,
        index: -1,
        params,
        ret,
        fallible,
        errors,
        is_external: true,
        external_index: ext_index,
        is_syscall,
        param_specs: self.lower_param_specs(decl.params),
      }
    } else {
      let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
      let stub = { ..new_function(decl.name, "sunlot_" + decl.name, @ir.CInternal), ret_ty: ir_ret, error_types: errors }
      for i in 0..<params.length() {
        let pname = if i < decl.params.length() { decl.params[i].name } else { "参数" + i.to_string() }
        stub.params.push({ name: pname, slot: i, ty: params[i] })
      }
      let index = self.module.add_function(stub)
      self.funcs[decl.name] = {
        name: decl.name,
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
      normal.push(decl)
    }
  }
  normal
}
