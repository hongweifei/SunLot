fn LowerCtx::lower_loop(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  loop_stmt : @ast.LoopStmt,
  meta : @ast.NodeMeta,
  loops : Array[LowerLoop],
  depth : Int,
) -> Unit {
  match loop_stmt.kind {
    @ast.LoopStmtKind::While(cond_expr, body) => {
      let cond_block = b.add_block(b.fresh_label("当条件"))
      let body_block = b.add_block(b.fresh_label("当体"))
      let exit_block = b.add_block(b.fresh_label("当出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let (cv, ct) = self.lower_expr(b, env, cond_expr, Some(@ir.TBool))
      let cond = lower_coerce(self, b, cv, ct, @ir.TBool, meta)
      b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
      b.set_block(body_block)
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: cond_block, cleanup_depth: depth })
      self.lower_stmts_inner(b, env.copy(), body.stmts, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(cond_block, [])) }
      b.set_block(exit_block)
    }
    @ast.LoopStmtKind::Forever(body) => {
      let body_block = b.add_block(b.fresh_label("永远体"))
      let exit_block = b.add_block(b.fresh_label("永远出"))
      b.emit(instr_jump(body_block, []))
      b.set_block(body_block)
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: body_block, cleanup_depth: depth })
      self.lower_stmts_inner(b, env.copy(), body.stmts, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(body_block, [])) }
      b.set_block(exit_block)
    }
    @ast.LoopStmtKind::ForRange(pattern, start_expr, end_expr, kind, body) => {
      let var_name = match pattern.kind {
        @ast.PatternKind::Var(n) => n
        _ => "循环变量"
      }
      let start_ty = match self.infer_expr_type(env, start_expr) {
        Some(t) => t
        None => ty_i32()
      }
      let loop_ty = match start_ty {
        @ir.TInt(_, _) as t => t
        _ => ty_i64()
      }
      let (sv, st) = self.lower_expr(b, env, start_expr, Some(loop_ty))
      let start_val = lower_coerce(self, b, sv, st, loop_ty, meta)
      let (ev, et) = self.lower_expr(b, env, end_expr, Some(loop_ty))
      let end_val = lower_coerce(self, b, ev, et, loop_ty, meta)
      let var_slot = b.add_slot(var_name, loop_ty, true, false)
      b.emit(instr_slot_write(var_slot, start_val))
      let cond_block = b.add_block(b.fresh_label("范围条件"))
      let body_block = b.add_block(b.fresh_label("范围体"))
      let step_block = b.add_block(b.fresh_label("范围步"))
      let exit_block = b.add_block(b.fresh_label("范围出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let cur = b.new_value(loop_ty)
      b.emit(instr_slot_read(cur, var_slot))
      let pred = if kind == @ast.RangeKind::Inclusive { @ir.PLessEqual } else { @ir.PLess }
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(pred, cmp, cur, end_val))
      b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
      b.set_block(body_block)
      let body_env = env.copy()
      body_env.push({ name: var_name, slot: var_slot, ty: loop_ty, mutable: true })
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      let cur2 = b.new_value(loop_ty)
      b.emit(instr_slot_read(cur2, var_slot))
      let one = self.int_const(b, loop_ty, 1L)
      let next = b.new_value(loop_ty)
      b.emit(instr_bin(@ir.IntAdd, next, cur2, one))
      b.emit(instr_slot_write(var_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
    }
    @ast.LoopStmtKind::ForIn(pattern, coll_expr, body) => {
      let var_name = match pattern.kind {
        @ast.PatternKind::Var(n) => n
        _ => "元素"
      }
      let (coll, coll_ty) = self.lower_expr(b, env, coll_expr, None)
      let (elem_ty, len_val) = match coll_ty {
        @ir.TArray(elem) => {
          let l = b.new_value(ty_i32())
          b.emit(instr_array_len(l, coll))
          (elem, l)
        }
        @ir.TFixedArray(elem, _) => {
          let l = b.new_value(ty_i32())
          b.emit(instr_fixed_array_len(l, coll))
          (elem, l)
        }
        @ir.TText => {
          let l = b.new_value(ty_i32())
          b.emit(instr_text_len(l, coll))
          (ty_i32(), l)
        }
        @ir.TBytes => {
          let l = b.new_value(ty_i32())
          b.emit({ ..new_instr(@ir.BytesLen), result: l, operands: [coll] })
          (ty_i32(), l)
        }
        _ => {
          self.report(meta, "遍历循环暂不支持该集合类型。")
          (@ir.TRawPtr, self.int_const(b, ty_i32(), 0L))
        }
      }
      let idx_slot = b.add_slot(self.fresh("索引"), ty_i64(), true, false)
      let zero = self.int_const(b, ty_i64(), 0L)
      b.emit(instr_slot_write(idx_slot, zero))
      let cond_block = b.add_block(b.fresh_label("遍历条件"))
      let body_block = b.add_block(b.fresh_label("遍历体"))
      let step_block = b.add_block(b.fresh_label("遍历步"))
      let exit_block = b.add_block(b.fresh_label("遍历出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let idx_v = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx_v, idx_slot))
      let len64 = lower_coerce(self, b, len_val, b.value_ty(len_val), ty_i64(), meta)
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cmp, idx_v, len64))
      b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
      b.set_block(body_block)
      let elem_val = b.new_value(elem_ty)
      match coll_ty {
        @ir.TArray(_) => b.emit(instr_array_get(elem_val, coll, idx_v))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_get(elem_val, coll, idx_v))
        @ir.TText => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_text_code_unit_at(elem_val, coll, i32v))
        }
        @ir.TBytes => {
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_bytes_byte_at(elem_val, coll, i32v))
        }
        _ => ()
      }
      let var_slot = b.add_slot(var_name, elem_ty, true, false)
      b.emit(instr_slot_write(var_slot, elem_val))
      let body_env = env.copy()
      body_env.push({ name: var_name, slot: var_slot, ty: elem_ty, mutable: true })
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      let idx2 = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx2, idx_slot))
      let one = self.int_const(b, ty_i64(), 1L)
      let next = b.new_value(ty_i64())
      b.emit(instr_bin(@ir.IntAdd, next, idx2, one))
      b.emit(instr_slot_write(idx_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
    }
  }
}

fn new_lower_ctx(
  module : Module,
  source_file : String,
  package_aliases : Map[String, String],
  package_member_aliases : Map[String, String],
) -> LowerCtx {
  {
    module,
    struct_ids: Map([]),
    enum_ids: Map([]),
    aliases: Map([]),
    error_ids: Map([]),
    struct_fields: Map([]),
    struct_field_types: Map([]),
    enum_variants: Map([]),
    enum_variant_tags: Map([]),
    enum_variant_owner: Map([]),
    enum_variant_fields: Map([]),
    ctor_owner: Map([]),
    ctor_tag: Map([]),
    ctor_fields: Map([]),
    impl_methods: Map([]),
    funcs: Map([]),
    linked_signatures: Map([]),
    linked_stubs: Map([]),
    linked_values: Map([]),
    linked_value_stubs: Map([]),
    generic_params: Map([]),
    globals: Map([]),
    diagnostics: [],
    source_file,
    package_aliases,
    package_member_aliases,
    checked_types: Map([]),
    enum_payload_types: Map([]),
    current_fallible: false,
    current_ret: @ir.TUnit,
    current_errors: [],
    error_captures: [],
    current_function_name: "",
    temp_id: 0,
  }
}

fn LowerCtx::is_error_owner(self : LowerCtx, id : Int) -> Bool {
  for name in self.error_ids.keys() {
    if self.error_ids.get(name) is Some(found) && found == id {
      return true
    }
  }
  false
}

fn LowerCtx::lower_function_impl(
  self : LowerCtx,
  decl : @ast.FunctionDecl,
  sig : LowerSig,
) -> Unit {
  let b = new_func_builder(decl.name, "sunlot_" + decl.name, @ir.CInternal)
  let saved_name = self.current_function_name
  self.current_function_name = decl.name
  let ir_ret = if sig.fallible { @ir.TErrorResult(sig.ret, sig.errors) } else { sig.ret }
  b.set_return_type(ir_ret)
  let saved_fallible = self.current_fallible
  let saved_ret = self.current_ret
  let saved_errors = self.current_errors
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
  match decl.body {
    Some(block) => {
      let (body_val, body_ty) = self.lower_block_value(b, env, block, Some(sig.ret), [], 0)
      if !b.current_terminated() {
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
    None => {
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
  self.current_fallible = saved_fallible
  self.current_ret = saved_ret
  self.current_errors = saved_errors
  self.current_function_name = saved_name
  let finished = b.finish()
  self.module.functions[sig.index] = finished
}

fn LowerCtx::lower_function_decl(
  self : LowerCtx,
  parent_b : FuncBuilder,
  env : Array[LowerVar],
  decl : @ast.FunctionDecl,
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
    param_specs: lower_param_specs(decl.params),
  }
  self.funcs[name] = sig
  self.lower_function_impl(decl, sig)
}

fn LowerCtx::collect_types(self : LowerCtx, items : Array[@ast.TopItem]) -> Unit {
  // 第一遍：收集类型名称与类型别名。
  let mut next_id = 0
  for item in items {
    match item.kind {
      @ast.TopItemKind::Struct(decl) => {
        self.struct_ids[decl.name] = next_id
        next_id = next_id + 1
      }
      @ast.TopItemKind::Enum(decl) => {
        self.enum_ids[decl.name] = next_id
        next_id = next_id + 1
      }
      @ast.TopItemKind::ErrorType(decl) => {
        self.enum_ids[decl.name] = next_id
        self.error_ids[decl.name] = next_id
        next_id = next_id + 1
      }
      @ast.TopItemKind::TypeAlias(decl) => {
        self.aliases[decl.name] = decl.target
      }
      @ast.TopItemKind::RefinedType(decl) => {
        self.aliases[decl.name] = decl.base_type
      }
      _ => ()
    }
  }
  // 第二遍：建立类型描述与字段/构造子表。
  for item in items {
    match item.kind {
      @ast.TopItemKind::Struct(decl) => {
        self.generic_params = Map([])
        for param in decl.type_params {
          self.generic_params[param.name] = true
        }
        let id = match self.struct_ids.get(decl.name) {
          Some(v) => v
          None => 0
        }
        let field_names : Array[String] = []
        let field_tys : Array[Ty] = []
        let desc_fields : Array[StructFieldDesc] = []
        for f in decl.fields {
          let ty = self.resolve_type(f.type_expr)
          field_names.push(f.name)
          field_tys.push(ty)
          desc_fields.push({ name: f.name, ty, mutable: f.is_mut })
        }
        self.struct_fields[decl.name] = field_names
        self.struct_field_types[decl.name] = field_tys
        ignore(self.module.add_type(struct_type_desc(id, decl.name, desc_fields, "")))
      }
      @ast.TopItemKind::Enum(decl) => {
        self.generic_params = Map([])
        for param in decl.type_params {
          self.generic_params[param.name] = true
        }
        let id = match self.enum_ids.get(decl.name) {
          Some(v) => v
          None => 0
        }
        let case_descs : Array[EnumCaseDesc] = []
        let variant_names : Array[String] = []
        let variant_tags : Array[Int] = []
        for i in 0..<decl.variants.length() {
          let variant = decl.variants[i]
          let payload_types : Array[Ty] = []
          let field_names : Array[String] = []
          match variant.payload {
            @ast.EnumPayload::Unit => ()
            @ast.EnumPayload::Tuple(types) => {
              for t in types {
                payload_types.push(self.resolve_type(t))
              }
            }
            @ast.EnumPayload::Record(fields) => {
              for f in fields {
                payload_types.push(self.resolve_type(f.type_expr))
                field_names.push(f.name)
              }
            }
          }
          case_descs.push({ name: variant.name, tag: i, payload: payload_types })
          self.enum_payload_types[variant.name] = payload_types
          variant_names.push(variant.name)
          variant_tags.push(i)
          self.ctor_owner[variant.name] = id
          self.ctor_tag[variant.name] = i
          self.ctor_fields[variant.name] = field_names
          self.enum_variant_owner[variant.name] = id
          self.enum_variant_tags[variant.name] = i
          self.enum_variant_fields[variant.name] = field_names
        }
        self.enum_variants[decl.name] = variant_names
        ignore(self.module.add_type(enum_type_desc(id, decl.name, case_descs, "")))
      }
      @ast.TopItemKind::ErrorType(decl) => {
        self.generic_params = Map([])
        for param in decl.type_params {
          self.generic_params[param.name] = true
        }
        let id = match self.error_ids.get(decl.name) {
          Some(v) => v
          None => 0
        }
        let variant_names : Array[String] = []
        for i in 0..<decl.variants.length() {
          let variant = decl.variants[i]
          let payload_types : Array[Ty] = []
          let field_names : Array[String] = []
          match variant.payload {
            @ast.EnumPayload::Unit => ()
            @ast.EnumPayload::Tuple(types) => {
              for t in types {
                payload_types.push(self.resolve_type(t))
              }
            }
            @ast.EnumPayload::Record(fields) => {
              for f in fields {
                payload_types.push(self.resolve_type(f.type_expr))
                field_names.push(f.name)
              }
            }
          }
          self.enum_payload_types[variant.name] = payload_types
          variant_names.push(variant.name)
          self.ctor_owner[variant.name] = id
          self.ctor_tag[variant.name] = i
          self.ctor_fields[variant.name] = field_names
          self.enum_variant_owner[variant.name] = id
          self.enum_variant_tags[variant.name] = i
          self.enum_variant_fields[variant.name] = field_names
        }
        self.enum_variants[decl.name] = variant_names
        ignore(self.module.add_type(error_type_desc(id, decl.name, "")))
      }
      _ => ()
    }
  }
}

fn LowerCtx::infer_top_value_type(self : LowerCtx, expr : @ast.Expr) -> Ty {
  match self.infer_expr_type([], expr) {
    Some(t) => t
    None => @ir.TRawPtr
  }
}

fn lower_global_init_stmt(name : String, value : @ast.Expr, meta : @ast.NodeMeta) -> @ast.Stmt {
  let target : @ast.Expr = { kind: @ast.ExprKind::Var(name), meta }
  {
    kind: @ast.StmtKind::Assign({ target, op: @ast.AssignOp::Assign, value, meta }),
    meta,
  }
}

fn entry_call_stmt(name : String, meta : @ast.NodeMeta) -> @ast.Stmt {
  let callee : @ast.Expr = { kind: @ast.ExprKind::Var(name), meta }
  let call : @ast.CallExpr = {
    callee,
    args: [],
    arg_labels: [],
    style: @ast.CallStyle::Direct,
    type_args: [],
    meta,
  }
  let expr : @ast.Expr = { kind: @ast.ExprKind::Call(call), meta }
  { kind: @ast.StmtKind::Evaluate(expr), meta }
}

fn LowerCtx::collect_globals_and_entry(
  self : LowerCtx,
  items : Array[@ast.TopItem],
) -> Array[@ast.Stmt] {
  let entry : Array[@ast.Stmt] = []
  let init_calls : Array[@ast.Stmt] = []
  for item in items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => match decl.kind {
        @ast.FunctionKind::Main => entry.push(entry_call_stmt(decl.name, decl.meta))
        @ast.FunctionKind::Init => init_calls.push(entry_call_stmt(decl.name, decl.meta))
        _ => ()
      }
      @ast.TopItemKind::VarDecl(decl) => {
        let ty = match decl.type_expr {
          Some(te) => self.resolve_type(te)
          None => match decl.value {
            Some(e) => self.infer_top_value_type(e)
            None => @ir.TRawPtr
          }
        }
        ignore(self.module.add_global({
          name: decl.name,
          ty,
          mutable: true,
          root: is_managed(ty),
          has_init: false,
          init_int: 0L,
          line: decl.meta.span.start.line,
          col: decl.meta.span.start.column,
        }))
        self.globals[decl.name] = ty
        match decl.value {
          Some(e) => entry.push(lower_global_init_stmt(decl.name, e, decl.meta))
          None => ()
        }
      }
      @ast.TopItemKind::ConstDecl(decl) => {
        let ty = match decl.type_expr {
          Some(te) => self.resolve_type(te)
          None => self.infer_top_value_type(decl.value)
        }
        ignore(self.module.add_global({
          name: decl.name,
          ty,
          mutable: true,
          root: is_managed(ty),
          has_init: false,
          init_int: 0L,
          line: decl.meta.span.start.line,
          col: decl.meta.span.start.column,
        }))
        self.globals[decl.name] = ty
        entry.push(lower_global_init_stmt(decl.name, decl.value, decl.meta))
      }
      @ast.TopItemKind::Statement(stmt) => entry.push(stmt)
      @ast.TopItemKind::ModuleInit(block) => {
        for stmt in block.stmts {
          entry.push(stmt)
        }
      }
      _ => ()
    }
  }
  if init_calls.length() > 0 {
    let combined : Array[@ast.Stmt] = []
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

///|
/// 把类型表达式中的 Self 替换为实现目标类型。
fn lower_subst_self_type(
  te : @ast.TypeExpr,
  self_te : @ast.TypeExpr,
) -> @ast.TypeExpr {
  let recurse = fn(inner : @ast.TypeExpr) -> @ast.TypeExpr {
    lower_subst_self_type(inner, self_te)
  }
  match te.kind {
    @ast.TypeKind::SelfType => self_te
    @ast.TypeKind::Named(name, alias, args) => {
      let mapped : Array[@ast.TypeExpr] = []
      for arg in args {
        mapped.push(recurse(arg))
      }
      { ..te, kind: @ast.TypeKind::Named(name, alias, mapped) }
    }
    @ast.TypeKind::Tuple(items) => {
      let mapped : Array[@ast.TypeExpr] = []
      for item in items {
        mapped.push(recurse(item))
      }
      { ..te, kind: @ast.TypeKind::Tuple(mapped) }
    }
    @ast.TypeKind::Array(elem) =>
      { ..te, kind: @ast.TypeKind::Array(recurse(elem)) }
    @ast.TypeKind::FixedArray(elem) =>
      { ..te, kind: @ast.TypeKind::FixedArray(recurse(elem)) }
    @ast.TypeKind::Map(key, value) =>
      { ..te, kind: @ast.TypeKind::Map(recurse(key), recurse(value)) }
    @ast.TypeKind::Option(elem) =>
      { ..te, kind: @ast.TypeKind::Option(recurse(elem)) }
    @ast.TypeKind::Result(ok, err) =>
      { ..te, kind: @ast.TypeKind::Result(recurse(ok), recurse(err)) }
    @ast.TypeKind::Ref(elem) =>
      { ..te, kind: @ast.TypeKind::Ref(recurse(elem)) }
    @ast.TypeKind::Function(params, ret) => {
      let mapped : Array[@ast.TypeExpr] = []
      for param in params {
        mapped.push(recurse(param))
      }
      let mapped_ret : @ast.TypeExpr? = match ret {
        Some(found) => Some(recurse(found))
        None => None
      }
      { ..te, kind: @ast.TypeKind::Function(mapped, mapped_ret) }
    }
    _ => te
  }
}

///|
/// 把声明参数与返回类型中的 Self 替换为具体类型。
fn lower_bind_impl_self(
  decl : @ast.FunctionDecl,
  self_te : @ast.TypeExpr,
) -> @ast.FunctionDecl {
  let params : Array[@ast.Param] = []
  for param in decl.params {
    let type_expr : @ast.TypeExpr? = match param.type_expr {
      Some(found) => Some(lower_subst_self_type(found, self_te))
      None => None
    }
    params.push({ ..param, type_expr })
  }
  let return_type : @ast.TypeExpr? = match decl.return_type {
    Some(found) => Some(lower_subst_self_type(found, self_te))
    None => None
  }
  { ..decl, params, return_type }
}

///|
/// 取实现目标类型在降级层的类型键。
fn lower_impl_type_key(type_expr : @ast.TypeExpr) -> String {
  match type_expr.kind {
    @ast.TypeKind::Named(name, _, _) => name
    @ast.TypeKind::Array(_) => "Array"
    @ast.TypeKind::FixedArray(_) => "FixedArray"
    @ast.TypeKind::Map(_, _) => "Map"
    @ast.TypeKind::Option(_) => "Option"
    @ast.TypeKind::Result(_, _) => "Result"
    @ast.TypeKind::Tuple(_) => "Tuple"
    @ast.TypeKind::Function(_, _) => "Function"
    @ast.TypeKind::SelfType => "Self"
    _ => "Any"
  }
}

///|
/// 取中间表示类型在降级层的类型键。
fn LowerCtx::lower_value_type_key(self : LowerCtx, ty : Ty) -> String {
  match ty {
    @ir.TStruct(id) => self.struct_name_of(id)
    @ir.TEnum(id) => self.enum_name_of(id)
    @ir.TBool => "Bool"
    @ir.TChar => "Char"
    @ir.TText => "String"
    @ir.TBytes => "Bytes"
    @ir.TInt(@ir.I8, @ir.Signed) => "Int8"
    @ir.TInt(@ir.I16, @ir.Signed) => "Int16"
    @ir.TInt(@ir.I32, @ir.Signed) => "Int"
    @ir.TInt(@ir.I64, @ir.Signed) => "Int64"
    @ir.TInt(@ir.I8, @ir.Unsigned) => "Byte"
    @ir.TInt(@ir.I16, @ir.Unsigned) => "UInt16"
    @ir.TInt(@ir.I32, @ir.Unsigned) => "UInt"
    @ir.TInt(@ir.I64, @ir.Unsigned) => "UInt64"
    @ir.TFloat(@ir.F32) => "Float"
    @ir.TFloat(@ir.F64) => "Double"
    @ir.TUnit => "Unit"
    @ir.TError(_) => "Error"
    _ => ty_name(ty)
  }
}

fn LowerCtx::collect_functions(
  self : LowerCtx,
  items : Array[@ast.TopItem],
) -> Array[@ast.FunctionDecl] {
  let decls : Array[@ast.FunctionDecl] = []
  for item in items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => decls.push(decl)
      @ast.TopItemKind::Impl(impl_decl) => {
        let type_key = lower_impl_type_key(impl_decl.for_type)
        for method in impl_decl.methods {
      let symbol = "#impl:" + type_key + "::" + method.name
      self.impl_methods[type_key + "::" + method.name] = symbol
      let bound = lower_bind_impl_self(method, impl_decl.for_type)
      let type_params : Array[@ast.TypeParam] = []
      for param in impl_decl.type_params {
        type_params.push(param)
      }
      for param in bound.type_params {
        type_params.push(param)
      }
      decls.push({ ..bound, name: symbol, type_params })
        }
      }
      _ => ()
    }
  }
  let normal : Array[@ast.FunctionDecl] = []
  for decl in decls {
    if self.find_sig(decl.name) is Some(_) {
      self.report(decl.meta, "函数“" + decl.name + "”重复定义。")
      continue
    }
    self.generic_params = Map([])
    for param in decl.type_params {
      self.generic_params[param.name] = true
    }
    let (ret, params) = self.resolve_decl_type(decl)
    let (fallible, errors) = self.decl_effect_info(decl)
    if decl.kind == @ast.FunctionKind::Extern || decl.extern_symbols.length() > 0 {
      let symbol = if decl.extern_symbols.length() > 0 {
        decl.extern_symbols[0]
      } else {
        decl.name
      }
      let is_syscall = symbol == "__syscall"
      let conv = if is_syscall { @ir.CSyscall } else { @ir.CExternal }
      let ir_ret = if fallible { @ir.TErrorResult(ret, errors) } else { ret }
      let ext_index = self.module.add_external({
        name: decl.name,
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
        param_specs: lower_param_specs(decl.params),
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
        param_specs: lower_param_specs(decl.params),
      }
      normal.push(decl)
    }
  }
  normal
}
