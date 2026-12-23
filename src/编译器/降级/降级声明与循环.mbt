fn LowerCtx::lower_loop(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  loop_stmt : @sem.LoopStmt,
  meta : @sem.NodeMeta,
  loops : Array[LowerLoop],
  depth : Int,
) -> Unit {
  match loop_stmt.kind {
    @sem.LoopStmtKind::While(cond_expr, body) => {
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
      inner_loops.push({ break_block: exit_block, continue_block: cond_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      let body_env = env.copy()
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(cond_block, [])) }
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::Forever(body) => {
      let body_block = b.add_block(b.fresh_label("永远体"))
      let exit_block = b.add_block(b.fresh_label("永远出"))
      b.emit(instr_jump(body_block, []))
      b.set_block(body_block)
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: body_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      let body_env = env.copy()
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(body_block, [])) }
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::ForRange(pattern, start_expr, end_expr, kind, body) => {
      let var_name = match pattern.kind {
        @sem.PatternKind::Var(n) => n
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
      let reverse = kind == @sem.RangeKind::ReverseExclusive ||
        kind == @sem.RangeKind::ReverseInclusive
      let initial = if kind == @sem.RangeKind::ReverseExclusive {
        let one = self.int_const(b, loop_ty, 1L)
        let shifted = b.new_value(loop_ty)
        b.emit(instr_bin(@ir.IntSub, shifted, start_val, one))
        shifted
      } else {
        start_val
      }
      let var_slot = b.add_slot(var_name, loop_ty, true, false)
      b.emit(instr_slot_write(var_slot, initial))
      let cond_block = b.add_block(b.fresh_label("范围条件"))
      let body_block = b.add_block(b.fresh_label("范围体"))
      let step_block = b.add_block(b.fresh_label("范围步"))
      let exit_block = b.add_block(b.fresh_label("范围出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let cur = b.new_value(loop_ty)
      b.emit(instr_slot_read(cur, var_slot))
      let pred = if reverse {
        @ir.PGreaterEqual
      } else if kind == @sem.RangeKind::Inclusive {
        @ir.PLessEqual
      } else {
        @ir.PLess
      }
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(pred, cmp, cur, end_val))
      b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
      b.set_block(body_block)
      let body_env = env.copy()
      body_env.push({ name: var_name, slot: var_slot, ty: loop_ty, mutable: true })
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      let cur2 = b.new_value(loop_ty)
      b.emit(instr_slot_read(cur2, var_slot))
      let one = self.int_const(b, loop_ty, 1L)
      let next = b.new_value(loop_ty)
      if reverse {
        b.emit(instr_bin(@ir.IntSub, next, cur2, one))
      } else {
        b.emit(instr_bin(@ir.IntAdd, next, cur2, one))
      }
      b.emit(instr_slot_write(var_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
    }
    @sem.LoopStmtKind::ForIn(pattern, coll_expr, body) => {
      let var_name = match pattern.kind {
        @sem.PatternKind::Var(n) => n
        _ => "元素"
      }
      let (coll, coll_ty) = self.lower_expr(b, env, coll_expr, None)
      match coll_ty {
        @ir.TFunc([], @ir.TErrorResult(elem_ty, _), _) => {
          let cond_block = b.add_block(b.fresh_label("迭代条件"))
          let step_block = b.add_block(b.fresh_label("迭代步"))
          let exit_block = b.add_block(b.fresh_label("迭代出"))
          b.emit(instr_jump(cond_block, []))
          b.set_block(cond_block)
          let option_ty = @ir.TErrorResult(elem_ty, [])
          let option_val = b.new_value(option_ty)
          b.emit(instr_call_indirect(coll, [], option_val))
          let some_block = b.add_block(b.fresh_label("迭代有值"))
          let none_block = b.add_block(b.fresh_label("迭代无值"))
          b.emit(instr_branch_error(option_val, some_block, none_block))
          b.set_block(some_block)
          let item = b.new_value(elem_ty)
          b.emit(instr_unwrap_normal(item, option_val))
          let body_env = env.copy()
          let pat_test = self.lower_pattern_test(b, item, elem_ty, pattern, meta)
          for bind in pat_test.1 {
            body_env.push({
              name: bind.name,
              slot: self.bind_pattern_slot(b, bind),
              ty: bind.ty,
              mutable: false,
            })
          }
          let body_ok = b.add_block(b.fresh_label("迭代匹配"))
          b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
          b.set_block(body_ok)
          let inner_loops = loops.copy()
          inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
          self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
          self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
          if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
          b.set_block(step_block)
          b.emit(instr_jump(cond_block, []))
          b.set_block(none_block)
          b.emit(instr_jump(exit_block, []))
          b.set_block(exit_block)
          return
        }
        _ => ()
      }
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
        @ir.TMap(key_ty, value_ty) => {
          let l = self.runtime_call(b, "运行库_映射长度", [coll], ty_i32(), meta)
          (@ir.TTuple([key_ty, value_ty]), l)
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
        @ir.TMap(key_ty, value_ty) => {
          let key_bits = self.runtime_call(
            b, "运行库_映射据索引键", [coll, idx_v], ty_i64(), meta,
          )
          let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
          let val_bits = self.runtime_call(
            b, "运行库_映射据索引值", [coll, idx_v], ty_i64(), meta,
          )
          let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
          b.emit(instr_tuple_new(elem_val, [key_val, val_val]))
        }
        _ => ()
      }
      let var_slot = b.add_slot(var_name, elem_ty, true, false)
      b.emit(instr_slot_write(var_slot, elem_val))
      let body_env = env.copy()
      body_env.push({ name: var_name, slot: var_slot, ty: elem_ty, mutable: true })
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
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
    @sem.LoopStmtKind::ForInPair(index_pattern, value_pattern, coll_expr, body) => {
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
        @ir.TMap(_, value_ty) => {
          let l = self.runtime_call(b, "运行库_映射长度", [coll], ty_i32(), meta)
          (value_ty, l)
        }
        _ => {
          self.report(meta, "带索引遍历循环暂不支持该集合类型。")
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
      let (elem_val, index_match_val, index_match_ty) = match coll_ty {
        @ir.TArray(_) => {
          let elem = b.new_value(elem_ty)
          b.emit(instr_array_get(elem, coll, idx_v))
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
        @ir.TFixedArray(_, _) => {
          let elem = b.new_value(elem_ty)
          b.emit(instr_fixed_array_get(elem, coll, idx_v))
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
        @ir.TText => {
          let elem = b.new_value(elem_ty)
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_text_code_unit_at(elem, coll, i32v))
          (elem, i32v, ty_i32())
        }
        @ir.TBytes => {
          let elem = b.new_value(elem_ty)
          let i32v = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          b.emit(instr_bytes_byte_at(elem, coll, i32v))
          (elem, i32v, ty_i32())
        }
        @ir.TMap(key_ty, value_ty) => {
          let key_bits = self.runtime_call(
            b, "运行库_映射据索引键", [coll, idx_v], ty_i64(), meta,
          )
          let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
          let val_bits = self.runtime_call(
            b, "运行库_映射据索引值", [coll, idx_v], ty_i64(), meta,
          )
          let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
          (val_val, key_val, key_ty)
        }
        _ => {
          let elem = b.new_value(elem_ty)
          let index_val = lower_coerce(self, b, idx_v, ty_i64(), ty_i32(), meta)
          (elem, index_val, ty_i32())
        }
      }
      let idx_test = self.lower_pattern_test(
        b, index_match_val, index_match_ty, index_pattern, meta,
      )
      let value_test_block = b.add_block(b.fresh_label("遍历匹配"))
      b.emit(instr_cond_jump(idx_test.0, value_test_block, [], step_block, []))
      b.set_block(value_test_block)
      let value_test = self.lower_pattern_test(
        b, elem_val, elem_ty, value_pattern, meta,
      )
      let body_ok = b.add_block(b.fresh_label("遍历体就绪"))
      b.emit(instr_cond_jump(value_test.0, body_ok, [], step_block, []))
      b.set_block(body_ok)
      let body_env = env.copy()
      for bind in idx_test.1 {
        body_env.push({
          name: bind.name,
          slot: self.bind_pattern_slot(b, bind),
          ty: bind.ty,
          mutable: false,
        })
      }
      for bind in value_test.1 {
        body_env.push({
          name: bind.name,
          slot: self.bind_pattern_slot(b, bind),
          ty: bind.ty,
          mutable: false,
        })
      }
      let inner_loops = loops.copy()
      inner_loops.push({ break_block: exit_block, continue_block: step_block, cleanup_depth: depth, result_slot: -1, result_ty: @ir.TUnit, label: loop_stmt.label })
      self.lower_stmts_inner(b, body_env, body.stmts, inner_loops, depth)
      self.lower_loop_tail(b, body_env, body.tail, inner_loops, depth)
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
    struct_decls: Map([]),
    enum_decls: Map([]),
    specialized_structs: Map([]),
    specialized_enums: Map([]),
    specialized_type_base: Map([]),
    specialized_type_args: Map([]),
    specialized_enum_payload_types: Map([]),
    checked_semantic_types: Map([]),
    checked_function_types: Map([]),
    checked_enum_constructs: Map([]),
    checked_struct_constructs: Map([]),
    generic_sources: Map([]),
    imported_types: Map([]),
    type_context_package: "",
    specialization_types: Map([]),
    specialized_functions: Map([]),
    checked_calls: Map([]),
    current_package_path: "",
    generic_params: Map([]),
    globals: Map([]),
    diagnostics: [],
    source_file,
    package_aliases,
    package_member_aliases,
    checked_types: Map([]),
    enum_payload_types: Map([]),
    ignore_checked_metadata: false,
    current_fallible: false,
    current_ret: @ir.TUnit,
    current_errors: [],
    error_captures: [],
    fold_contexts: [],
    boxed_vars: Map([]),
    local_call_targets: [],
    trait_names: Map([]),
    trait_function_decls: Map([]),
    trait_methods: Map([]),
    trait_specialized: Map([]),
    string_builder_layout: -1,
    hasher_layout: -1,
    current_hidden_env: -1,
    current_function_name: "",
    active_loops: [],
    active_cleanup_depth: 0,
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

fn stable_error_name_hash(name : String) -> Int {
  let chars = name.to_array()
  let mut hash = 5381
  for i in 0..<chars.length() {
    let code = chars[i].to_int()
    hash = ((hash * 33) % 999983 + (code % 251) + 1) % 999983
  }
  if hash < 0 {
    hash = 0 - hash
  }
  if hash == 0 {
    1
  } else {
    hash
  }
}

fn LowerCtx::error_owner_name(self : LowerCtx, id : Int) -> String {
  let mut short = ""
  let mut canonical = ""
  for name in self.error_ids.keys() {
    if self.error_ids.get(name) is Some(found) && found == id {
      if name.contains("::") {
        canonical = name
      } else {
        short = name
      }
    }
  }
  if canonical.length() > 0 {
    return canonical
  }
  if short.length() > 0 {
    if self.current_package_path.length() > 0 {
      return self.current_package_path + "::" + short
    }
    return short
  }
  ""
}

fn LowerCtx::error_variant_code(self : LowerCtx, owner : Int, tag : Int) -> Int {
  let name = self.error_owner_name(owner)
  let base = stable_error_name_hash(name)
  base * 64 + tag
}

fn LowerCtx::lower_function_impl(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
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
  self.current_fallible = saved_fallible
  self.current_ret = saved_ret
  self.current_errors = saved_errors
  self.current_function_name = saved_name
  self.boxed_vars = saved_boxed
  let finished = b.finish()
  self.module.functions[sig.index] = finished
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
    param_specs: lower_param_specs(decl.params),
  }
  self.funcs[name] = sig
  self.lower_function_impl(decl, sig)
}

fn LowerCtx::collect_types(self : LowerCtx, items : Array[@sem.TopItem]) -> Unit {
  // 第一遍：收集类型名称与类型别名。
  let mut next_id = 0
  for item in items {
    match item.kind {
      @sem.TopItemKind::Struct(decl) => {
        self.struct_ids[decl.name] = next_id
        next_id = next_id + 1
      }
      @sem.TopItemKind::Enum(decl) => {
        self.enum_ids[decl.name] = next_id
        next_id = next_id + 1
      }
      @sem.TopItemKind::ErrorType(decl) => {
        self.enum_ids[decl.name] = next_id
        self.error_ids[decl.name] = next_id
        next_id = next_id + 1
      }
      @sem.TopItemKind::TypeAlias(decl) => {
        self.aliases[decl.name] = decl.target
      }
      @sem.TopItemKind::RefinedType(decl) => {
        self.aliases[decl.name] = decl.base_type
      }
      _ => ()
    }
  }
  // 第二遍：建立类型描述与字段/构造子表。
  for item in items {
    match item.kind {
      @sem.TopItemKind::Struct(decl) => {
        self.struct_decls[decl.name] = decl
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
      @sem.TopItemKind::Enum(decl) => {
        self.enum_decls[decl.name] = decl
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
            @sem.EnumPayload::Unit => ()
            @sem.EnumPayload::Tuple(types) => {
              for t in types {
                payload_types.push(self.resolve_type(t))
              }
            }
            @sem.EnumPayload::Record(fields) => {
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
      @sem.TopItemKind::ErrorType(decl) => {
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
            @sem.EnumPayload::Unit => ()
            @sem.EnumPayload::Tuple(types) => {
              for t in types {
                payload_types.push(self.resolve_type(t))
              }
            }
            @sem.EnumPayload::Record(fields) => {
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

fn LowerCtx::spec_type_args_key(self : LowerCtx, base : String, args : Array[Ty]) -> String {
  let key = StringBuilder::new()
  key.write_string(base)
  for ty in args {
    key.write_string("|")
    key.write_string(ty_name(ty))
  }
  key.to_string()
}

fn LowerCtx::spec_type_name(self : LowerCtx, base : String, args : Array[Ty]) -> String {
  let name = StringBuilder::new()
  name.write_string(base)
  name.write_string("<")
  for i in 0..<args.length() {
    if i > 0 {
      name.write_string(",")
    }
    name.write_string(ty_name(args[i]))
  }
  name.write_string(">")
  name.to_string()
}

///|
/// 为泛型结构体生成具体字段布局与类型描述。
fn LowerCtx::specialize_struct_type(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> Int {
  let key = self.spec_type_args_key(base, args)
  match self.specialized_structs.get(key) {
    Some(id) => return id
    None => ()
  }
  let base_id = match self.struct_ids.get(base) {
    Some(id) => id
    None => return 0
  }
  let decl = match self.struct_decls.get(base) {
    Some(found) => found
    None => return base_id
  }
  if decl.type_params.length() != args.length() {
    return base_id
  }
  let id = self.module.types.length()
  let spec_name = self.spec_type_name(base, args)
  let saved = self.specialization_types
  let mapping : Map[String, Ty] = Map([])
  for i in 0..<decl.type_params.length() {
    mapping[decl.type_params[i].name] = args[i]
  }
  self.specialization_types = mapping
  let field_names : Array[String] = []
  let field_tys : Array[Ty] = []
  let desc_fields : Array[StructFieldDesc] = []
  for field in decl.fields {
    let ty = self.resolve_type(field.type_expr)
    field_names.push(field.name)
    field_tys.push(ty)
    desc_fields.push({ name: field.name, ty, mutable: field.is_mut })
  }
  self.specialization_types = saved
  self.struct_ids[spec_name] = id
  self.struct_fields[spec_name] = field_names
  self.struct_field_types[spec_name] = field_tys
  self.specialized_structs[key] = id
  self.specialized_type_base[id] = base
  self.specialized_type_args[id] = args
  ignore(self.module.add_type(struct_type_desc(id, spec_name, desc_fields, "")))
  id
}

///|
/// 为泛型枚举生成具体载荷布局与类型描述。
fn LowerCtx::specialize_enum_type(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> Int {
  let key = self.spec_type_args_key(base, args)
  match self.specialized_enums.get(key) {
    Some(id) => return id
    None => ()
  }
  let base_id = match self.enum_ids.get(base) {
    Some(id) => id
    None => return 0
  }
  let decl = match self.enum_decls.get(base) {
    Some(found) => found
    None => return base_id
  }
  if decl.type_params.length() != args.length() {
    return base_id
  }
  let id = self.module.types.length()
  let spec_name = self.spec_type_name(base, args)
  let saved = self.specialization_types
  let mapping : Map[String, Ty] = Map([])
  for i in 0..<decl.type_params.length() {
    mapping[decl.type_params[i].name] = args[i]
  }
  self.specialization_types = mapping
  let case_descs : Array[EnumCaseDesc] = []
  let variant_names : Array[String] = []
  for i in 0..<decl.variants.length() {
    let variant = decl.variants[i]
    let payload_types : Array[Ty] = []
    match variant.payload {
      @sem.EnumPayload::Unit => ()
      @sem.EnumPayload::Tuple(types) => for item in types {
        payload_types.push(self.resolve_type(item))
      }
      @sem.EnumPayload::Record(fields) => for field in fields {
        payload_types.push(self.resolve_type(field.type_expr))
      }
    }
    variant_names.push(variant.name)
    self.specialized_enum_payload_types[spec_name + "::" + variant.name] = payload_types
    case_descs.push({ name: variant.name, tag: i, payload: payload_types })
  }
  self.specialization_types = saved
  self.enum_ids[spec_name] = id
  self.enum_variants[spec_name] = variant_names
  self.specialized_enums[key] = id
  self.specialized_type_base[id] = base
  self.specialized_type_args[id] = args
  ignore(self.module.add_type(enum_type_desc(id, spec_name, case_descs, "")))
  id
}

fn canonical_package_of(base : String) -> String {
  let chars = base.to_array()
  let mut cut = -1
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  if cut < 0 {
    ""
  } else {
    String::from_array(chars[0:cut])
  }
}

///|
/// 为跨包导入的结构体或枚举生成共享规范布局。
fn LowerCtx::ensure_imported_layout(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> Int {
  let item = match self.imported_types.get(base) {
    Some(found) => found
    None => {
      self.diagnostics.push(lower_diag(
        "<类型布局>", 1, 1, "未找到导入类型“" + base + "”的声明。",
      ))
      return 0
    }
  }
  match item.kind {
    @sem.TopItemKind::Struct(decl) => {
      let key = self.spec_type_args_key(base, args)
      match self.specialized_structs.get(key) {
        Some(id) => return id
        None => ()
      }
      if decl.type_params.length() != args.length() {
        self.diagnostics.push(lower_diag(
          "<类型布局>", 1, 1,
          "导入结构体“" + base + "”需要 " +
          decl.type_params.length().to_string() + " 个类型实参，实际为 " +
          args.length().to_string() + " 个。",
        ))
        return 0
      }
      let id = self.module.types.length()
      let spec_name = if args.length() > 0 {
        self.spec_type_name(base, args)
      } else {
        base
      }
      let saved_spec = self.specialization_types
      let saved_pkg = self.type_context_package
      let mapping : Map[String, Ty] = Map([])
      for i in 0..<decl.type_params.length() {
        mapping[decl.type_params[i].name] = args[i]
      }
      self.specialization_types = mapping
      self.type_context_package = canonical_package_of(base)
      self.struct_decls[base] = decl
      self.struct_ids[spec_name] = id
      self.specialized_structs[key] = id
      self.specialized_type_base[id] = base
      self.specialized_type_args[id] = args
      ignore(self.module.add_type(struct_type_desc(
        id, spec_name, [], canonical_package_of(base),
      )))
      let field_names : Array[String] = []
      let field_tys : Array[Ty] = []
      let desc_fields : Array[StructFieldDesc] = []
      for field in decl.fields {
        let ty = self.resolve_type(field.type_expr)
        field_names.push(field.name)
        field_tys.push(ty)
        desc_fields.push({ name: field.name, ty, mutable: field.is_mut })
      }
      self.specialization_types = saved_spec
      self.type_context_package = saved_pkg
      self.struct_fields[spec_name] = field_names
      self.struct_field_types[spec_name] = field_tys
      self.module.types[id] = struct_type_desc(
        id, spec_name, desc_fields, canonical_package_of(base),
      )
      id
    }
    @sem.TopItemKind::Enum(decl) => {
      let key = self.spec_type_args_key(base, args)
      match self.specialized_enums.get(key) {
        Some(id) => return id
        None => ()
      }
      if decl.type_params.length() != args.length() {
        self.diagnostics.push(lower_diag(
          "<类型布局>", 1, 1,
          "导入枚举“" + base + "”需要 " +
          decl.type_params.length().to_string() + " 个类型实参，实际为 " +
          args.length().to_string() + " 个。",
        ))
        return 0
      }
      let id = self.module.types.length()
      let spec_name = if args.length() > 0 {
        self.spec_type_name(base, args)
      } else {
        base
      }
      let saved_spec = self.specialization_types
      let saved_pkg = self.type_context_package
      let mapping : Map[String, Ty] = Map([])
      for i in 0..<decl.type_params.length() {
        mapping[decl.type_params[i].name] = args[i]
      }
      self.specialization_types = mapping
      self.type_context_package = canonical_package_of(base)
      self.enum_decls[base] = decl
      self.enum_ids[spec_name] = id
      self.specialized_enums[key] = id
      self.specialized_type_base[id] = base
      self.specialized_type_args[id] = args
      ignore(self.module.add_type(enum_type_desc(
        id, spec_name, [], canonical_package_of(base),
      )))
      let case_descs : Array[EnumCaseDesc] = []
      let variant_names : Array[String] = []
      for i in 0..<decl.variants.length() {
        let variant = decl.variants[i]
        let payload_types : Array[Ty] = []
        match variant.payload {
          @sem.EnumPayload::Unit => ()
          @sem.EnumPayload::Tuple(types) => for item in types {
            payload_types.push(self.resolve_type(item))
          }
          @sem.EnumPayload::Record(fields) => for field in fields {
            payload_types.push(self.resolve_type(field.type_expr))
          }
        }
        variant_names.push(variant.name)
        self.specialized_enum_payload_types[spec_name + "::" + variant.name] = payload_types
        case_descs.push({ name: variant.name, tag: i, payload: payload_types })
      }
      self.specialization_types = saved_spec
      self.type_context_package = saved_pkg
      self.enum_variants[spec_name] = variant_names
      self.module.types[id] = enum_type_desc(
        id, spec_name, case_descs, canonical_package_of(base),
      )
      id
    }
    @sem.TopItemKind::ErrorType(decl) => {
      let key = self.spec_type_args_key(base, args)
      match self.specialized_enums.get(key) {
        Some(id) => return id
        None => ()
      }
      if decl.type_params.length() != args.length() {
        self.diagnostics.push(lower_diag(
          "<类型布局>", 1, 1,
          "导入错误类型“" + base + "”需要 " +
          decl.type_params.length().to_string() + " 个类型实参，实际为 " +
          args.length().to_string() + " 个。",
        ))
        return 0
      }
      let id = self.module.types.length()
      let spec_name = if args.length() > 0 {
        self.spec_type_name(base, args)
      } else {
        base
      }
      let saved_spec = self.specialization_types
      let saved_pkg = self.type_context_package
      let mapping : Map[String, Ty] = Map([])
      for i in 0..<decl.type_params.length() {
        mapping[decl.type_params[i].name] = args[i]
      }
      self.specialization_types = mapping
      self.type_context_package = canonical_package_of(base)
      self.enum_decls[base] = decl
      self.enum_ids[spec_name] = id
      self.error_ids[spec_name] = id
      self.specialized_enums[key] = id
      self.specialized_type_base[id] = base
      self.specialized_type_args[id] = args
      ignore(self.module.add_type(
        error_type_desc(id, spec_name, canonical_package_of(base)),
      ))
      let variant_names : Array[String] = []
      for i in 0..<decl.variants.length() {
        let variant = decl.variants[i]
        let payload_types : Array[Ty] = []
        match variant.payload {
          @sem.EnumPayload::Unit => ()
          @sem.EnumPayload::Tuple(types) => for item in types {
            payload_types.push(self.resolve_type(item))
          }
          @sem.EnumPayload::Record(fields) => for field in fields {
            payload_types.push(self.resolve_type(field.type_expr))
          }
        }
        variant_names.push(variant.name)
        self.specialized_enum_payload_types[spec_name + "::" + variant.name] =
          payload_types
        self.enum_payload_types[variant.name] = payload_types
        self.ctor_owner[variant.name] = id
        self.ctor_tag[variant.name] = i
        self.ctor_fields[variant.name] = []
        self.enum_variant_owner[variant.name] = id
        self.enum_variant_tags[variant.name] = i
        self.enum_variant_fields[variant.name] = []
      }
      self.specialization_types = saved_spec
      self.type_context_package = saved_pkg
      self.enum_variants[spec_name] = variant_names
      let short_name = match last_segment_after_slash(base) {
        Some(found) => found
        None => base
      }
      if self.enum_ids.get(short_name) is None && self.error_ids.get(short_name) is None {
        self.enum_ids[short_name] = id
        self.error_ids[short_name] = id
      }
      id
    }
    _ => 0
  }
}

fn last_segment_after_slash(name : String) -> String? {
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
    Some(String::from_array(chars[(cut + 2):chars.length()]))
  } else {
    None
  }
}

fn LowerCtx::imported_base_for_semantic(
  self : LowerCtx,
  id : @sem.NamedTypeId,
) -> String? {
  if id.pkg == self.current_package_path {
    return None
  }
  let canonical = id.pkg + "::" + id.display_name
  if self.imported_types.get(canonical) is Some(_) {
    Some(canonical)
  } else {
    let mapped = id.pkg + "::" + id.name
    if mapped != canonical && self.imported_types.get(mapped) is Some(_) {
      Some(mapped)
    } else {
      None
    }
  }
}

fn LowerCtx::enum_payload_types_for(
  self : LowerCtx,
  id : Int,
  variant : String,
) -> Array[Ty] {
  let name = self.enum_name_of(id)
  match self.specialized_enum_payload_types.get(name + "::" + variant) {
    Some(types) => types
    None => match self.enum_payload_types.get(variant) {
      Some(types) => types
      None => []
    }
  }
}

fn LowerCtx::generic_type_origin(
  self : LowerCtx,
  ty : Ty,
) -> (String, Array[Ty])? {
  match ty {
    @ir.TStruct(id) | @ir.TEnum(id) =>
      match self.specialized_type_base.get(id) {
        Some(base) => match self.specialized_type_args.get(id) {
          Some(args) => Some((base, args))
          None => None
        }
        None => None
      }
    _ => None
  }
}

fn LowerCtx::infer_top_value_type(self : LowerCtx, expr : @sem.Expr) -> Ty {
  match self.infer_expr_type([], expr) {
    Some(t) => t
    None => @ir.TRawPtr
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
      @sem.TopItemKind::ConstDecl(decl) => {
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

///|
/// 把类型表达式中的 Self 替换为实现目标类型。
fn lower_subst_self_type(
  te : @sem.TypeExpr,
  self_te : @sem.TypeExpr,
) -> @sem.TypeExpr {
  let recurse = fn(inner : @sem.TypeExpr) -> @sem.TypeExpr {
    lower_subst_self_type(inner, self_te)
  }
  match te.kind {
    @sem.TypeKind::SelfType => self_te
    @sem.TypeKind::Named(name, alias, args) => {
      let mapped : Array[@sem.TypeExpr] = []
      for arg in args {
        mapped.push(recurse(arg))
      }
      { ..te, kind: @sem.TypeKind::Named(name, alias, mapped) }
    }
    @sem.TypeKind::Tuple(items) => {
      let mapped : Array[@sem.TypeExpr] = []
      for item in items {
        mapped.push(recurse(item))
      }
      { ..te, kind: @sem.TypeKind::Tuple(mapped) }
    }
    @sem.TypeKind::Array(elem) =>
      { ..te, kind: @sem.TypeKind::Array(recurse(elem)) }
    @sem.TypeKind::FixedArray(elem) =>
      { ..te, kind: @sem.TypeKind::FixedArray(recurse(elem)) }
    @sem.TypeKind::Map(key, value) =>
      { ..te, kind: @sem.TypeKind::Map(recurse(key), recurse(value)) }
    @sem.TypeKind::Option(elem) =>
      { ..te, kind: @sem.TypeKind::Option(recurse(elem)) }
    @sem.TypeKind::Result(ok, err) =>
      { ..te, kind: @sem.TypeKind::Result(recurse(ok), recurse(err)) }
    @sem.TypeKind::Ref(elem) =>
      { ..te, kind: @sem.TypeKind::Ref(recurse(elem)) }
    @sem.TypeKind::Function(params, ret) => {
      let mapped : Array[@sem.TypeExpr] = []
      for param in params {
        mapped.push(recurse(param))
      }
      let mapped_ret : @sem.TypeExpr? = match ret {
        Some(found) => Some(recurse(found))
        None => None
      }
      { ..te, kind: @sem.TypeKind::Function(mapped, mapped_ret) }
    }
    _ => te
  }
}

///|
/// 把声明参数与返回类型中的 Self 替换为具体类型。
fn lower_bind_impl_self(
  decl : @sem.FunctionDecl,
  self_te : @sem.TypeExpr,
) -> @sem.FunctionDecl {
  let params : Array[@sem.Param] = []
  for param in decl.params {
    let type_expr : @sem.TypeExpr? = match param.type_expr {
      Some(found) => Some(lower_subst_self_type(found, self_te))
      None => None
    }
    params.push({ ..param, type_expr })
  }
  let return_type : @sem.TypeExpr? = match decl.return_type {
    Some(found) => Some(lower_subst_self_type(found, self_te))
    None => None
  }
  { ..decl, params, return_type }
}

///|
/// 取实现目标类型在降级层的类型键。
fn lower_impl_type_key(type_expr : @sem.TypeExpr) -> String {
  match type_expr.kind {
    @sem.TypeKind::Named(name, _, _) => name
    @sem.TypeKind::Array(_) => "Array"
    @sem.TypeKind::FixedArray(_) => "FixedArray"
    @sem.TypeKind::Map(_, _) => "Map"
    @sem.TypeKind::Option(_) => "Option"
    @sem.TypeKind::Result(_, _) => "Result"
    @sem.TypeKind::Tuple(_) => "Tuple"
    @sem.TypeKind::Function(_, _) => "Function"
    @sem.TypeKind::SelfType => "Self"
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
      @sem.TopItemKind::Impl(impl_decl) => if impl_decl.type_params.length() == 0 {
        let type_key = lower_impl_type_key(impl_decl.for_type)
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
          let mut bound = lower_bind_impl_self(method, impl_decl.for_type)
          match impl_decl.trait_type {
            Some(trait_te) => match trait_te.kind {
              @sem.TypeKind::Named(trait_name, _, _) =>
                match self.trait_methods.get(trait_name + "::" + method.name) {
                  Some(tm) => {
                    if bound.effect is None && tm.effect is Some(_) {
                      bound = { ..bound, effect: tm.effect }
                    }
                  }
                  None => ()
                }
              _ => ()
            }
            None => ()
          }
          decls.push({ ..bound, name: symbol, type_params: [] })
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
    if is_trait_object_function {
      self.trait_function_decls[decl.name] = decl
      continue
    }
    self.generic_params = Map([])
    for param in decl.type_params {
      self.generic_params[param.name] = true
    }
    let (ret, params) = self.resolve_decl_type(decl)
    let (fallible, errors) = self.decl_effect_info(decl)
    if decl.kind == @sem.FunctionKind::Extern || decl.extern_symbols.length() > 0 {
      let symbol = if decl.extern_symbols.length() > 0 {
        decl.extern_symbols[0]
      } else {
        decl.name
      }
      if symbol.starts_with("%") {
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
        continue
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
