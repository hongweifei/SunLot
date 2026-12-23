// SunLot 中间表示降级 · 职责：闭包捕获、局部函数提升与递归调用。

struct LowerCapture {
  name : String
  ty : Ty
  field_ty : Ty
  boxed : Bool
  mutable : Bool
}

struct ClosureCompileResult {
  sig : LowerSig
  param_tys : Array[Ty]
  closure_ty : Ty
}

fn collect_pattern_vars(pattern : @sem.Pattern, names : Map[String, Bool]) -> Unit {
  match pattern.kind {
    @sem.PatternKind::Constructor(_, _, items) => {
      for item in items { collect_pattern_vars(item, names) }
    }
    @sem.PatternKind::ConstructorFields(_, _, fields) |
    @sem.PatternKind::ConstructorFieldsOpen(_, _, fields) => {
      for field in fields {
        match field.pattern {
          Some(inner) => collect_pattern_vars(inner, names)
          None => ()
        }
      }
    }
    @sem.PatternKind::Map(elems, _) => {
      for elem in elems {
        collect_pattern_vars(elem.pattern, names)
      }
    }
    @sem.PatternKind::With(inner, bindings) => {
      collect_pattern_vars(inner, names)
      for binding in bindings {
        collect_expr_vars(binding.value, names)
      }
    }
    @sem.PatternKind::RecordTyped(_, fields) |
    @sem.PatternKind::Record(fields, _) => {
      for field in fields {
        match field.pattern {
          Some(inner) => collect_pattern_vars(inner, names)
          None => ()
        }
      }
    }
    @sem.PatternKind::Tuple(items) | @sem.PatternKind::Array(items, _) => {
      for item in items { collect_pattern_vars(item, names) }
    }
    @sem.PatternKind::ArrayRest(before, after, _) => {
      for item in before { collect_pattern_vars(item, names) }
      for item in after { collect_pattern_vars(item, names) }
    }
    @sem.PatternKind::Range(start, end, _) => {
      match start {
        Some(value) => collect_expr_vars(value, names)
        None => ()
      }
      match end {
        Some(value) => collect_expr_vars(value, names)
        None => ()
      }
    }
    @sem.PatternKind::Or(left, right) => {
      collect_pattern_vars(left, names)
      collect_pattern_vars(right, names)
    }
    @sem.PatternKind::As(inner, _) | @sem.PatternKind::Typed(inner, _) =>
      collect_pattern_vars(inner, names)
    _ => ()
  }
}

fn collect_expr_vars(expr : @sem.Expr, names : Map[String, Bool]) -> Unit {
  match expr.kind {
    @sem.ExprKind::Var(name) => names[name] = true
    @sem.ExprKind::StringInterp(interp) => {
      for part in interp.parts {
        match part {
          @sem.StringPart::Text(_) => ()
          @sem.StringPart::Expr(inner) => collect_expr_vars(inner, names)
        }
      }
    }
    @sem.ExprKind::Binary(bin) => {
      collect_expr_vars(bin.left, names)
      collect_expr_vars(bin.right, names)
    }
    @sem.ExprKind::Unary(un) => collect_expr_vars(un.operand, names)
    @sem.ExprKind::Call(call) => {
      collect_expr_vars(call.callee, names)
      for arg in call.args { collect_expr_vars(arg, names) }
    }
    @sem.ExprKind::Member(member) => collect_expr_vars(member.object, names)
    @sem.ExprKind::Index(index) => {
      collect_expr_vars(index.object, names)
      collect_expr_vars(index.index, names)
    }
    @sem.ExprKind::Slice(slice) => {
      collect_expr_vars(slice.object, names)
      match slice.start_index { Some(v) => collect_expr_vars(v, names); None => () }
      match slice.end_index { Some(v) => collect_expr_vars(v, names); None => () }
    }
    @sem.ExprKind::ArrayLiteral(arr) => {
      for item in arr.elements { collect_expr_vars(item, names) }
    }
    @sem.ExprKind::MapLiteral(map) => {
      for entry in map.entries {
        collect_expr_vars(entry.key, names)
        collect_expr_vars(entry.value, names)
      }
    }
    @sem.ExprKind::StructLiteral(lit) => {
      for field in lit.fields { collect_expr_vars(field.value, names) }
      match lit.spread { Some(v) => collect_expr_vars(v, names); None => () }
    }
    @sem.ExprKind::MatchExpr(m) => {
      collect_expr_vars(m.scrutinee, names)
      for arm in m.arms {
        collect_pattern_vars(arm.pattern, names)
        match arm.guard_expr { Some(v) => collect_expr_vars(v, names); None => () }
        collect_expr_vars(arm.body, names)
      }
    }
    @sem.ExprKind::IfExpr(i) => {
      collect_expr_vars(i.condition, names)
      collect_block_vars(i.then_block, names)
      match i.else_block { Some(b) => collect_block_vars(b, names); None => () }
    }
    @sem.ExprKind::BlockExpr(b) => collect_block_vars(b, names)
    @sem.ExprKind::Closure(cl) => collect_block_vars(cl.body, names)
    @sem.ExprKind::Tuple(items) => {
      for item in items { collect_expr_vars(item, names) }
    }
    @sem.ExprKind::Range(r) => {
      match r.start { Some(v) => collect_expr_vars(v, names); None => () }
      match r.end { Some(v) => collect_expr_vars(v, names); None => () }
    }
    @sem.ExprKind::Propagate(p) => collect_expr_vars(p.expr, names)
    @sem.ExprKind::TryExpr(t) => {
      collect_expr_vars(t.body, names)
      for arm in t.catches {
        collect_pattern_vars(arm.pattern, names)
        collect_expr_vars(arm.body, names)
      }
      match t.no_error_expr { Some(v) => collect_expr_vars(v, names); None => () }
    }
    @sem.ExprKind::IsExpr(i) => {
      collect_expr_vars(i.expr, names)
      collect_pattern_vars(i.pattern, names)
    }
    @sem.ExprKind::Constraint(c) => collect_expr_vars(c.expr, names)
    @sem.ExprKind::EnumLiteral(lit) => {
      for field in lit.fields { collect_expr_vars(field.value, names) }
    }
    @sem.ExprKind::FunctionRef(inner) => collect_expr_vars(inner, names)
    @sem.ExprKind::Conversion(c) => collect_expr_vars(c.expr, names)
    @sem.ExprKind::ListComprehension(comp) => {
      collect_expr_vars(comp.source, names)
      for pat in comp.patterns { collect_pattern_vars(pat, names) }
      match comp.filter { Some(v) => collect_expr_vars(v, names); None => () }
      collect_expr_vars(comp.body, names)
    }
    @sem.ExprKind::ArraySpreadLiteral(lit) => {
      for elem in lit.elements {
        match elem {
          @sem.ArraySpreadElem::Item(v) | @sem.ArraySpreadElem::Spread(v) =>
            collect_expr_vars(v, names)
        }
      }
    }
    @sem.ExprKind::RegexMatch(rm) => collect_expr_vars(rm.expr, names)
    @sem.ExprKind::LexMatch(lm) => {
      collect_expr_vars(lm.subject, names)
      for case in lm.cases { collect_expr_vars(case.body, names) }
    }
    @sem.ExprKind::FoldLoop(fold) => {
      collect_pattern_vars(fold.pattern, names)
      collect_expr_vars(fold.source, names)
      for acc in fold.accumulators { collect_expr_vars(acc.init, names) }
      collect_block_vars(fold.body, names)
      match fold.else_block { Some(b) => collect_block_vars(b, names); None => () }
    }
    _ => ()
  }
}

fn collect_block_vars(block : @sem.Block, names : Map[String, Bool]) -> Unit {
  for stmt in block.stmts { collect_stmt_vars(stmt, names) }
  match block.tail { Some(expr) => collect_expr_vars(expr, names); None => () }
}

fn collect_stmt_vars(stmt : @sem.Stmt, names : Map[String, Bool]) -> Unit {
  match stmt.kind {
    @sem.StmtKind::VarDecl(decl) => {
      match decl.pattern { Some(p) => collect_pattern_vars(p, names); None => () }
      match decl.value { Some(v) => collect_expr_vars(v, names); None => () }
    }
    @sem.StmtKind::ConstDecl(decl) => collect_expr_vars(decl.value, names)
    @sem.StmtKind::Assign(assign) => {
      collect_expr_vars(assign.target, names)
      collect_expr_vars(assign.value, names)
    }
    @sem.StmtKind::Append(app) => {
      collect_expr_vars(app.target, names)
      collect_expr_vars(app.value, names)
    }
    @sem.StmtKind::ExprStmt(expr) | @sem.StmtKind::Evaluate(expr) |
    @sem.StmtKind::Assert(expr) | @sem.StmtKind::ErrorPropagate(expr) |
    @sem.StmtKind::Raise(expr) => collect_expr_vars(expr, names)
    @sem.StmtKind::Display(args) => {
      for arg in args { collect_expr_vars(arg, names) }
    }
    @sem.StmtKind::If(if_stmt) => {
      collect_expr_vars(if_stmt.condition, names)
      collect_block_vars(if_stmt.then_block, names)
      match if_stmt.else_block {
        Some(block) => collect_block_vars(block, names)
        None => ()
      }
    }
    @sem.StmtKind::Loop(loop_stmt) => match loop_stmt.kind {
      @sem.LoopStmtKind::While(cond, body) => {
        collect_expr_vars(cond, names)
        collect_block_vars(body, names)
      }
      @sem.LoopStmtKind::ForIn(pattern, src, body) => {
        collect_pattern_vars(pattern, names)
        collect_expr_vars(src, names)
        collect_block_vars(body, names)
      }
      @sem.LoopStmtKind::ForInPair(index_pattern, pattern, src, body) => {
        collect_pattern_vars(index_pattern, names)
        collect_pattern_vars(pattern, names)
        collect_expr_vars(src, names)
        collect_block_vars(body, names)
      }
      @sem.LoopStmtKind::ForRange(pattern, start, end, _, body) => {
        collect_pattern_vars(pattern, names)
        collect_expr_vars(start, names)
        collect_expr_vars(end, names)
        collect_block_vars(body, names)
      }
      @sem.LoopStmtKind::Forever(body) => collect_block_vars(body, names)
    }
    @sem.StmtKind::Match(m) => {
      collect_expr_vars(m.scrutinee, names)
      for arm in m.arms {
        collect_pattern_vars(arm.pattern, names)
        match arm.guard_expr { Some(v) => collect_expr_vars(v, names); None => () }
        collect_block_vars(arm.body, names)
      }
    }
    @sem.StmtKind::Sequence(stmts) => {
      for inner in stmts { collect_stmt_vars(inner, names) }
    }
    @sem.StmtKind::Return(expr_opt) => match expr_opt {
      Some(expr) => collect_expr_vars(expr, names)
      None => ()
    }
    @sem.StmtKind::ContinueValue(values) => {
      for value in values { collect_expr_vars(value, names) }
    }
    @sem.StmtKind::TryCatch(t) => {
      collect_expr_vars(t.body, names)
      for arm in t.catches {
        collect_pattern_vars(arm.pattern, names)
        collect_block_vars(arm.body, names)
      }
      match t.no_error_block { Some(b) => collect_block_vars(b, names); None => () }
    }
    @sem.StmtKind::Cleanup(c) => collect_block_vars(c.body, names)
    @sem.StmtKind::Block(b) => collect_block_vars(b, names)
    @sem.StmtKind::LocalFunction(decl) => match decl.body {
      Some(body) => collect_block_vars(body, names)
      None => ()
    }
    _ => ()
  }
}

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

fn LowerCtx::ensure_boxed_var(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  index : Int,
  meta : @sem.NodeMeta,
) -> LowerVar {
  let item = env[index]
  if self.boxed_vars.get(item.slot) is Some(_) {
    return item
  }
  let current = b.new_value(item.ty)
  b.emit(instr_slot_read(current, item.slot))
  let box_ty = @ir.TArray(item.ty)
  let box_val = b.new_value(box_ty)
  let one = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_array_new(box_val, one))
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_set(box_val, zero, current))
  let slot = b.add_slot(self.fresh(item.name + "框"), box_ty, true, false)
  b.emit(instr_slot_write(slot, box_val))
  self.boxed_vars[slot] = true
  let updated : LowerVar = {
    name: item.name,
    slot,
    ty: item.ty,
    mutable: item.mutable,
  }
  env[index] = updated
  let _ = meta
  updated
}

fn LowerCtx::read_lower_var(
  self : LowerCtx,
  b : FuncBuilder,
  item : LowerVar,
  meta : @sem.NodeMeta,
) -> (Int, Ty) {
  if self.boxed_vars.get(item.slot) is Some(_) {
    let box_ty = @ir.TArray(item.ty)
    let box_val = b.new_value(box_ty)
    b.emit(instr_slot_read(box_val, item.slot))
    let zero = self.int_const(b, ty_i64(), 0L)
    let out = b.new_value(item.ty)
    b.emit(instr_array_get(out, box_val, zero))
    (out, item.ty)
  } else {
    let result = b.new_value(item.ty)
    b.emit(instr_slot_read(result, item.slot))
    let _ = meta
    (result, item.ty)
  }
}

fn LowerCtx::write_lower_var(
  self : LowerCtx,
  b : FuncBuilder,
  item : LowerVar,
  value : Int,
  meta : @sem.NodeMeta,
) -> Unit {
  if self.boxed_vars.get(item.slot) is Some(_) {
    let box_ty = @ir.TArray(item.ty)
    let box_val = b.new_value(box_ty)
    b.emit(instr_slot_read(box_val, item.slot))
    let zero = self.int_const(b, ty_i64(), 0L)
    b.emit(instr_array_set(box_val, zero, value))
  } else {
    b.emit(instr_slot_write(item.slot, value))
  }
  let _ = meta
}

fn LowerCtx::collect_captures(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  used : Map[String, Bool],
  excluded : Map[String, Bool],
  meta : @sem.NodeMeta,
) -> Array[LowerCapture] {
  let captures : Array[LowerCapture] = []
  let seen : Map[String, Bool] = Map([])
  let mut index = env.length()
  while index > 0 {
    index = index - 1
    let item = env[index]
    let wanted = used.get(item.name) is Some(_) &&
      excluded.get(item.name) is None &&
      seen.get(item.name) is None
    if wanted {
      seen[item.name] = true
      let mut updated = item
      let boxed = item.mutable
      if boxed {
        updated = self.ensure_boxed_var(b, env, index, meta)
      }
      let field_ty = if boxed { @ir.TArray(updated.ty) } else { updated.ty }
      captures.push({
        name: updated.name,
        ty: updated.ty,
        field_ty,
        boxed,
        mutable: updated.mutable,
      })
    }
  }
  captures
}

fn LowerCtx::build_capture_env(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  captures : Array[LowerCapture],
  meta : @sem.NodeMeta,
) -> Int {
  if captures.length() == 0 {
    return lower_default_value(self, b, @ir.TRawPtr, meta)
  }
  let field_tys : Array[Ty] = []
  let values : Array[Int] = []
  for capture in captures {
    if capture.name == "__直接环境" {
      let value = match find_lower_var(env, "__直接环境") {
        Some((_, item)) => {
          let v = b.new_value(@ir.TRawPtr)
          b.emit(instr_slot_read(v, item.slot))
          v
        }
        None => if self.current_hidden_env >= 0 {
          self.current_hidden_env
        } else {
          lower_default_value(self, b, capture.field_ty, meta)
        }
      }
      values.push(value)
      field_tys.push(capture.field_ty)
      continue
    }
    match find_lower_var(env, capture.name) {
      Some((_, item)) => {
        let value = b.new_value(capture.field_ty)
        b.emit(instr_slot_read(value, item.slot))
        values.push(value)
        field_tys.push(capture.field_ty)
      }
      None => {
        self.report(meta, "捕获变量“" + capture.name + "”不在当前作用域。")
        values.push(lower_default_value(self, b, capture.field_ty, meta))
        field_tys.push(capture.field_ty)
      }
    }
  }
  let tuple_ty = @ir.TTuple(field_tys)
  let tuple_val = b.new_value(tuple_ty)
  b.emit(instr_tuple_new(tuple_val, values))
  lower_coerce(self, b, tuple_val, tuple_ty, @ir.TRawPtr, meta)
}

fn LowerCtx::closure_effect_info(
  self : LowerCtx,
  effect : @sem.EffectSpec?,
) -> (Bool, Array[Int]) {
  match effect {
    Some(@sem.EffectSpec::RaiseAny) | Some(@sem.EffectSpec::RaisePolymorphic) =>
      (true, [])
    Some(@sem.EffectSpec::RaiseTypes(types)) => {
      let ids : Array[Int] = []
      for type_expr in types {
        match type_expr.kind {
          @sem.TypeKind::Named(name, _, _) =>
            match self.error_ids.get(name) {
              Some(id) => ids.push(id)
              None => ids.push(0)
            }
          _ => ids.push(0)
        }
      }
      (true, ids)
    }
    _ => (false, [])
  }
}

fn LowerCtx::add_closure_stub(
  self : LowerCtx,
  func_name : String,
  params : Array[@sem.Param],
  param_tys : Array[Ty],
  ret_ty : Ty,
  fallible : Bool,
  errors : Array[Int],
) -> (LowerSig, Int) {
  let ir_ret = if fallible { @ir.TErrorResult(ret_ty, errors) } else { ret_ty }
  let stub = {
    ..new_function(func_name, "sunlot_" + func_name, @ir.CInternal),
    ret_ty: ir_ret,
    error_types: errors,
  }
  stub.params.push({ name: "环境", slot: 0, ty: @ir.TRawPtr })
  for i in 0..<params.length() {
    let ty = if i < param_tys.length() { param_tys[i] } else { @ir.TRawPtr }
    stub.params.push({ name: params[i].name, slot: i + 1, ty })
  }
  let index = self.module.add_function(stub)
  let all_params : Array[Ty] = [@ir.TRawPtr]
  for ty in param_tys { all_params.push(ty) }
  let sig : LowerSig = {
    name: func_name,
    index,
    params: all_params,
    ret: ret_ty,
    fallible,
    errors,
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: lower_param_specs(params),
  }
  self.funcs[func_name] = sig
  (sig, index)
}

fn LowerCtx::compile_closure_body(
  self : LowerCtx,
  sig : LowerSig,
  params : Array[@sem.Param],
  param_tys : Array[Ty],
  body : @sem.Block,
  ret_ty : Ty,
  fallible : Bool,
  errors : Array[Int],
  captures : Array[LowerCapture],
  direct_targets : Map[String, String],
  meta : @sem.NodeMeta,
) -> Unit {
  let cb = new_func_builder(sig.name, "sunlot_" + sig.name, @ir.CInternal)
  let saved_name = self.current_function_name
  let saved_fallible = self.current_fallible
  let saved_ret = self.current_ret
  let saved_errors = self.current_errors
  let saved_env = self.current_hidden_env
  let saved_boxed = self.boxed_vars
  self.boxed_vars = Map([])
  self.current_function_name = sig.name
  self.current_fallible = fallible
  self.current_ret = ret_ty
  self.current_errors = errors
  let ir_ret = if fallible { @ir.TErrorResult(ret_ty, errors) } else { ret_ty }
  cb.set_return_type(ir_ret)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_val = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_val, env_slot))
  self.current_hidden_env = env_val
  let cenv : Array[LowerVar] = []
  if captures.length() > 0 {
    let field_tys : Array[Ty] = []
    for capture in captures { field_tys.push(capture.field_ty) }
    let tuple_ty = @ir.TTuple(field_tys)
    let tuple_val = lower_coerce(
      self, cb, env_val, @ir.TRawPtr, tuple_ty, meta,
    )
    for i in 0..<captures.length() {
      let capture = captures[i]
      let field_val = cb.new_value(capture.field_ty)
      cb.emit(instr_tuple_get(field_val, tuple_val, i))
      let slot = cb.add_slot(
        capture.name, capture.field_ty, true, false,
      )
      cb.emit(instr_slot_write(slot, field_val))
      if capture.boxed {
        self.boxed_vars[slot] = true
      }
      cenv.push({
        name: capture.name,
        slot,
        ty: capture.ty,
        mutable: capture.mutable,
      })
    }
  }
  for i in 0..<params.length() {
    let param = params[i]
    let ty = if i < param_tys.length() { param_tys[i] } else { @ir.TRawPtr }
    let slot = cb.add_param(param.name, ty)
    cenv.push({ name: param.name, slot, ty, mutable: param.is_mut })
  }
  self.local_call_targets.push(direct_targets)
  let (body_val, body_ty) = self.lower_block_value(
    cb, cenv, body, Some(ret_ty), [], 0,
  )
  ignore(self.local_call_targets.pop())
  if !cb.current_terminated() {
    if fallible {
      let ok_val = if ty_equal(ret_ty, @ir.TUnit) {
        let dummy = cb.new_value(ty_i32())
        cb.emit(instr_const_int(dummy, 0L))
        dummy
      } else {
        lower_coerce(self, cb, body_val, body_ty, ret_ty, meta)
      }
      let zero = lower_default_value(self, cb, @ir.TError(None), meta)
      let res = cb.new_value(@ir.TErrorResult(ret_ty, errors))
      cb.emit(instr_new_error_result(res, ok_val, zero))
      cb.emit(instr_return(res))
    } else if ty_equal(ret_ty, @ir.TUnit) {
      cb.emit(instr_return_unit())
    } else {
      let coerced = lower_coerce(self, cb, body_val, body_ty, ret_ty, meta)
      cb.emit(instr_return(coerced))
    }
  }
  self.current_hidden_env = saved_env
  self.current_errors = saved_errors
  self.current_ret = saved_ret
  self.current_fallible = saved_fallible
  self.current_function_name = saved_name
  self.boxed_vars = saved_boxed
  let finished = cb.finish()
  self.module.functions[sig.index] = finished
}

fn LowerCtx::lower_local_direct_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  target_name : String,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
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
    b, env, user_sig, call.args, call.arg_labels, None, meta,
  )
  let all_values : Array[Int] = []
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
  let captures = self.collect_captures(b, env, used, Map([]), meta)
  let direct_targets : Map[String, String] = Map([])
  let lifted : Array[(String, LowerSig, Array[@sem.Param], Array[Ty], Ty, Bool, Array[Int], @sem.Block?)] = []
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
  for entry in lifted {
    let (name, sig, params, param_tys, ret_ty, fallible, errors, body_opt) = entry
    match body_opt {
      Some(body) =>
        self.compile_closure_body(
          sig, params, param_tys, body, ret_ty, fallible, errors,
          captures, direct_targets, meta,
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

fn LowerCtx::lower_closure_with_captures(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  cl : @sem.ClosureExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let used : Map[String, Bool] = Map([])
  collect_block_vars(cl.body, used)
  let excluded : Map[String, Bool] = Map([])
  for param in cl.params { excluded[param.name] = true }
  let captures = self.collect_captures(b, env, used, excluded, meta)
  let inherited_targets : Map[String, String] = if self.local_call_targets.length() > 0 {
    self.local_call_targets[self.local_call_targets.length() - 1]
  } else {
    Map([])
  }
  if self.local_call_targets.length() > 0 {
    captures.push({
      name: "__直接环境",
      ty: @ir.TRawPtr,
      field_ty: @ir.TRawPtr,
      boxed: false,
      mutable: false,
    })
  }
  let expected_func = match expected {
    Some(@ir.TFunc(_, _, _) as found) => Some(found)
    _ => match self.checked_type_of(meta) {
      Some(@ir.TFunc(_, _, _) as found) => Some(found)
      _ => None
    }
  }
  let expected_params = match expected_func {
    Some(@ir.TFunc(params, _, _)) => params
    _ => []
  }
  let param_tys : Array[Ty] = []
  for i in 0..<cl.params.length() {
    let param = cl.params[i]
    let ty = match param.type_expr {
      Some(te) => self.resolve_type(te)
      None => if i < expected_params.length() {
        expected_params[i]
      } else {
        @ir.TRawPtr
      }
    }
    param_tys.push(ty)
  }
  let ret_ty = match cl.return_type {
    Some(te) => self.resolve_type(te)
    None => match expected_func {
      Some(@ir.TFunc(_, ret, _)) => ret
      _ => @ir.TUnit
    }
  }
  let (fallible, errors) = self.closure_effect_info(cl.effect)
  let name = self.fresh("闭包")
  let (sig, _) = self.add_closure_stub(
    name, cl.params, param_tys, ret_ty, fallible, errors,
  )
  self.compile_closure_body(
    sig, cl.params, param_tys, cl.body, ret_ty, fallible, errors,
    captures, inherited_targets, meta,
  )
  let env_ptr = self.build_capture_env(b, env, captures, meta)
  let closure_ty = @ir.TFunc(param_tys, ret_ty, errors)
  let result = b.new_value(closure_ty)
  b.emit(instr_closure_new(result, sig.index, env_ptr))
  (result, closure_ty)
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
fn LowerCtx::populate_trait_names(
  self : LowerCtx,
  semantic_output : @sem.SemanticOutput,
) -> Unit {
  for pkg_key in semantic_output.symbol_table.packages.keys() {
    match semantic_output.symbol_table.packages.get(pkg_key) {
      Some(scope) => {
        for key in scope.traits.keys() {
          match scope.traits.get(key) {
            Some(info) => {
              self.trait_names[info.id.name] = true
              self.trait_names[info.id.display_name] = true
            }
            None => ()
          }
        }
      }
      None => ()
    }
  }
}

fn semantic_type_is_trait_object(ty : @sem.Type) -> Bool {
  match ty {
    @sem.Type::TraitObject(_) | @sem.Type::TraitObjectInst(_, _) => true
    @sem.Type::Ref(inner) => semantic_type_is_trait_object(inner)
    _ => false
  }
}

fn LowerCtx::param_is_trait_object(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  index : Int,
) -> Bool {
  match decl.params[index].type_expr {
    Some(te) => match te.kind {
      @sem.TypeKind::Named(name, _, _) =>
        self.trait_names.get(name) is Some(_) &&
        self.struct_ids.get(name) is None &&
        self.enum_ids.get(name) is None
      _ => false
    }
    None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
      Some(sig) =>
        if index < sig.params.length() {
          semantic_type_is_trait_object(sig.params[index])
        } else {
          false
        }
      None => false
    }
  }
}

fn LowerCtx::function_has_trait_object_param(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
) -> Bool {
  for i in 0..<decl.params.length() {
    if self.param_is_trait_object(decl, i) {
      return true
    }
  }
  false
}

fn LowerCtx::lower_trait_object_function_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  decl : @sem.FunctionDecl,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let arg_tys : Array[Ty] = []
  for i in 0..<decl.params.length() {
    let param = decl.params[i]
    let mut ty = match param.type_expr {
      Some(te) => self.resolve_type(te)
      None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
        Some(sig) =>
          if i < sig.params.length() {
            self.semantic_ty_to_ir(sig.params[i])
          } else {
            @ir.TRawPtr
          }
        None => @ir.TRawPtr
      }
    }
    let is_trait_object = self.param_is_trait_object(decl, i)
    if is_trait_object && i < call.args.length() {
      match self.infer_expr_type(env, call.args[i]) {
        Some(concrete) => ty = concrete
        None => ()
      }
    }
    arg_tys.push(ty)
  }
  let mut suffix = decl.name
  for ty in arg_tys { suffix = suffix + "|" + ty_name(ty) }
  let spec_name = match self.trait_specialized.get(suffix) {
    Some(found) => found
    None => {
      let created = self.fresh("__特质特化:")
      self.trait_specialized[suffix] = created
      let ret_ty = match decl.return_type {
        Some(te) => self.resolve_type(te)
        None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
          Some(sig) => self.semantic_ty_to_ir(sig.ret)
          None => @ir.TUnit
        }
      }
      let (fallible, errors) = self.decl_effect_info(decl)
      let ir_ret = if fallible { @ir.TErrorResult(ret_ty, errors) } else { ret_ty }
      let stub = {
        ..new_function(created, "sunlot_" + created, @ir.CInternal),
        ret_ty: ir_ret,
        error_types: errors,
      }
      for i in 0..<arg_tys.length() {
        let pname = if i < decl.params.length() {
          decl.params[i].name
        } else {
          "参数" + i.to_string()
        }
        stub.params.push({ name: pname, slot: i, ty: arg_tys[i] })
      }
      let index = self.module.add_function(stub)
      let sig : LowerSig = {
        name: created,
        index,
        params: arg_tys,
        ret: ret_ty,
        fallible,
        errors,
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: lower_param_specs(decl.params),
      }
      self.funcs[created] = sig
      let specialized_decl = { ..decl, name: created }
      self.lower_function_impl(specialized_decl, sig)
      created
    }
  }
  let sig = match self.find_sig(spec_name) {
    Some(found) => found
    None => {
      self.report(meta, "特质对象函数特化缺少签名：" + spec_name)
      let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
      return (lower_default_value(self, b, ty, meta), ty)
    }
  }
  let (values, tys) = self.lower_call_sig_arguments(
    b, env, sig, call.args, call.arg_labels, None, meta,
  )
  self.call_named(b, sig.name, values, tys, meta, expected)
}
