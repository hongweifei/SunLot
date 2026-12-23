fn LowerCtx::lower_if_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  ifexpr : @sem.IfExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let cond_env = env.copy()
  let (cond, cond_ty) = self.lower_expr(
    b, cond_env, ifexpr.condition, Some(@ir.TBool),
  )
  let cond_val = lower_coerce(self, b, cond, cond_ty, @ir.TBool, meta)
  let mut result_ty = match expected {
    Some(t) => t
    None => match ifexpr.then_block.tail {
      Some(e) => match self.infer_expr_type(env, e) {
        Some(t) => t
        None => @ir.TUnit
      }
      None => @ir.TUnit
    }
  }
  if ty_equal(result_ty, @ir.TUnit) && ifexpr.else_block is Some(eb) {
    if eb.tail is Some(e) {
      match self.infer_expr_type(env, e) {
        Some(t) => if !ty_equal(t, @ir.TUnit) { result_ty = t }
        None => ()
      }
    }
  }
  let then_block = b.add_block(b.fresh_label("如果真"))
  let else_block = b.add_block(b.fresh_label("如果假"))
  let merge_block = b.add_block(b.fresh_label("如果合"))
  if ty_equal(result_ty, @ir.TUnit) {
    b.emit(instr_cond_jump(cond_val, then_block, [], else_block, []))
    b.set_block(then_block)
    let _ = self.lower_block_value(
      b, cond_env, ifexpr.then_block, None,
      self.active_loops, self.active_cleanup_depth,
    )
    if !b.current_terminated() { b.emit(instr_jump(merge_block, [])) }
    b.set_block(else_block)
    match ifexpr.else_block {
      Some(eb) => {
        let _ = self.lower_block_value(
          b, env, eb, None, self.active_loops, self.active_cleanup_depth,
        )
      }
      None => ()
    }
    if !b.current_terminated() { b.emit(instr_jump(merge_block, [])) }
    b.set_block(merge_block)
    return (-1, @ir.TUnit)
  }
  let slot = b.add_slot(self.fresh("条件值"), result_ty, true, false)
  let init = lower_default_value(self, b, result_ty, meta)
  b.emit(instr_slot_write(slot, init))
  b.emit(instr_cond_jump(cond_val, then_block, [], else_block, []))
  b.set_block(then_block)
  let (tv, tt) = self.lower_block_value(
    b, cond_env, ifexpr.then_block, Some(result_ty),
    self.active_loops, self.active_cleanup_depth,
  )
  if !b.current_terminated() {
    let coerced = lower_coerce(self, b, tv, tt, result_ty, meta)
    b.emit(instr_slot_write(slot, coerced))
    b.emit(instr_jump(merge_block, []))
  }
  b.set_block(else_block)
  match ifexpr.else_block {
    Some(eb) => {
      let (ev, et) = self.lower_block_value(
        b, env, eb, Some(result_ty),
        self.active_loops, self.active_cleanup_depth,
      )
      if !b.current_terminated() {
        let coerced = lower_coerce(self, b, ev, et, result_ty, meta)
        b.emit(instr_slot_write(slot, coerced))
      }
    }
    None => {
      let def = lower_default_value(self, b, result_ty, meta)
      b.emit(instr_slot_write(slot, def))
    }
  }
  if !b.current_terminated() { b.emit(instr_jump(merge_block, [])) }
  b.set_block(merge_block)
  let out = b.new_value(result_ty)
  b.emit(instr_slot_read(out, slot))
  (out, result_ty)
}

fn LowerCtx::lower_match_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  match_expr : @sem.MatchExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let (scrut, scrut_ty) = self.lower_expr(b, env, match_expr.scrutinee, None)
  let result_ty = match expected {
    Some(t) => t
    None => if match_expr.arms.length() > 0 {
      match self.infer_expr_type(env, match_expr.arms[0].body) {
        Some(t) => t
        None => @ir.TUnit
      }
    } else {
      @ir.TUnit
    }
  }
  if ty_equal(result_ty, @ir.TUnit) {
    let merge = b.add_block(b.fresh_label("匹配合"))
    for arm in match_expr.arms {
      let (cond, binds) = self.lower_pattern_test(b, scrut, scrut_ty, arm.pattern, meta)
      let arm_block = b.add_block(b.fresh_label("匹配臂"))
      let next_block = b.add_block(b.fresh_label("匹配下"))
      b.emit(instr_cond_jump(cond, arm_block, [], next_block, []))
      b.set_block(arm_block)
      let arm_env = env.copy()
      self.bind_pattern_values(b, arm_env, binds)
      match arm.guard_expr {
        Some(predicate) => {
          let (gv, gt) = self.lower_expr(b, arm_env, predicate, Some(@ir.TBool))
          let gc = lower_coerce(self, b, gv, gt, @ir.TBool, meta)
          let body_ok = b.add_block(b.fresh_label("守卫真"))
          b.emit(instr_cond_jump(gc, body_ok, [], next_block, []))
          b.set_block(body_ok)
        }
        None => ()
      }
      let _ = self.lower_expr(b, arm_env, arm.body, Some(@ir.TUnit))
      if !b.current_terminated() {
        b.emit(instr_jump(merge, []))
      }
      b.set_block(next_block)
    }
    if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
    b.set_block(merge)
    return (-1, @ir.TUnit)
  }
  let slot = b.add_slot(self.fresh("匹配值"), result_ty, true, false)
  let init = lower_default_value(self, b, result_ty, meta)
  b.emit(instr_slot_write(slot, init))
  let merge = b.add_block(b.fresh_label("匹配合"))
  for arm in match_expr.arms {
    let (cond, binds) = self.lower_pattern_test(b, scrut, scrut_ty, arm.pattern, meta)
    let arm_block = b.add_block(b.fresh_label("匹配臂"))
    let next_block = b.add_block(b.fresh_label("匹配下"))
    b.emit(instr_cond_jump(cond, arm_block, [], next_block, []))
    b.set_block(arm_block)
    let arm_env = env.copy()
    self.bind_pattern_values(b, arm_env, binds)
    match arm.guard_expr {
      Some(predicate) => {
        let (gv, gt) = self.lower_expr(b, arm_env, predicate, Some(@ir.TBool))
        let gc = lower_coerce(self, b, gv, gt, @ir.TBool, meta)
        let body_ok = b.add_block(b.fresh_label("守卫真"))
        b.emit(instr_cond_jump(gc, body_ok, [], next_block, []))
        b.set_block(body_ok)
      }
      None => ()
    }
    let (v, vt) = self.lower_expr(b, arm_env, arm.body, Some(result_ty))
    if !b.current_terminated() {
      let coerced = lower_coerce(self, b, v, vt, result_ty, meta)
      b.emit(instr_slot_write(slot, coerced))
      b.emit(instr_jump(merge, []))
    }
    b.set_block(next_block)
  }
  if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
  b.set_block(merge)
  let out = b.new_value(result_ty)
  b.emit(instr_slot_read(out, slot))
  (out, result_ty)
}

fn LowerCtx::lower_closure_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  cl : @sem.ClosureExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let name = self.fresh("闭包")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  let ps : Array[Ty] = []
  let _env_slot = cb.add_param("环境", @ir.TRawPtr)
  let cenv : Array[LowerVar] = []
  for p in cl.params {
    let ty = match p.type_expr {
      Some(te) => self.resolve_type(te)
      None => @ir.TRawPtr
    }
    ps.push(ty)
    let slot = cb.add_param(p.name, ty)
    cenv.push({ name: p.name, slot, ty, mutable: p.is_mut })
  }
  let ret = match cl.return_type {
    Some(te) => self.resolve_type(te)
    None => @ir.TUnit
  }
  cb.set_return_type(ret)
  let _ = self.lower_block_value(cb, cenv, cl.body, Some(ret), [], 0)
  if !cb.current_terminated() {
    if ty_equal(ret, @ir.TUnit) {
      cb.emit(instr_return_unit())
    } else {
      let def = lower_default_value(self, cb, ret, meta)
      cb.emit(instr_return(def))
    }
  }
  let idx = self.module.add_function(cb.finish())
  let all_params : Array[Ty] = [@ir.TRawPtr]
  for param_ty in ps {
    all_params.push(param_ty)
  }
  self.funcs[name] = {
    name,
    index: idx,
    params: all_params,
    ret,
    fallible: false,
    errors: [],
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: [],
  }
  let zero = lower_default_value(self, b, @ir.TRawPtr, meta)
  let fty = @ir.TFunc(ps, ret, [])
  let result = b.new_value(fty)
  b.emit(instr_closure_new(result, idx, zero))
  (result, fty)
}

///|
/// 读取错误结果是否处于错误状态；结果以布尔值给出，供模式条件使用。
fn LowerCtx::lower_error_flag(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  meta : @sem.NodeMeta,
) -> Int {
  let _ = meta
  let slot = b.add_slot(self.fresh("错误标志"), @ir.TBool, true, false)
  let ok_block = b.add_block(b.fresh_label("结果正常"))
  let err_block = b.add_block(b.fresh_label("结果错误"))
  let merge = b.add_block(b.fresh_label("标志合"))
  b.emit(instr_branch_error(value, ok_block, err_block))
  b.set_block(err_block)
  let yes = self.bool_const(b, true)
  b.emit(instr_slot_write(slot, yes))
  b.emit(instr_jump(merge, []))
  b.set_block(ok_block)
  let no = self.bool_const(b, false)
  b.emit(instr_slot_write(slot, no))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out, slot))
  out
}

fn LowerCtx::resolve_pattern_variant(
  self : LowerCtx,
  value_ty : Ty,
  raw_name : String,
) -> (Int, String)? {
  match value_ty {
    @ir.TEnum(id) => {
      let enum_name = self.enum_name_of(id)
      let names = match self.enum_variants.get(enum_name) {
        Some(found) => found
        None => []
      }
      let mut short = raw_name
      let chars = raw_name.to_array()
      let mut cut = -1
      let mut i = chars.length() - 2
      while i >= 0 {
        if chars[i] == ':' && chars[i + 1] == ':' {
          cut = i
          break
        }
        i = i - 1
      }
      if cut >= 0 {
        short = String::from_array(chars[(cut + 2):chars.length()])
      }
      for i in 0..<names.length() {
        if names[i] == raw_name || names[i] == short {
          return Some((i, names[i]))
        }
      }
    }
    _ => ()
  }
  None
}

fn LowerCtx::lower_array_pattern_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  value_ty : Ty,
  before : Array[@sem.Pattern],
  after : Array[@sem.Pattern],
  rest_binder : String?,
  meta : @sem.NodeMeta,
) -> (Int, Array[PatternBind]) {
  let binds : Array[PatternBind] = []
  let elem_ty : Ty = match value_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) => elem
    @ir.TText => @ir.TChar
    @ir.TBytes => @ir.TInt(@ir.I8, @ir.Unsigned)
    _ => {
      self.report(meta, "数组模式需要数组、文本或字节串类型。")
      @ir.TRawPtr
    }
  }
  let len64 = self.collection_len_i64(b, value, value_ty, meta)
  let needed = before.length() + after.length()
  let needed64 = self.int_const(b, ty_i64(), needed.to_int64())
  let mut cond = b.new_value(@ir.TBool)
  let predicate = if rest_binder is Some(_) || after.length() > 0 {
    @ir.PGreaterEqual
  } else {
    @ir.PEqual
  }
  b.emit(instr_int_cmp(predicate, cond, len64, needed64))
  for i in 0..<before.length() {
    let idx = self.int_const(b, ty_i64(), i.to_int64())
    let elem = self.collection_item_at(b, value, value_ty, idx, elem_ty, meta)
    let (sub_cond, sub_binds) = self.lower_pattern_test(
      b, elem, elem_ty, before[i], meta,
    )
    let combined = b.new_value(@ir.TBool)
    b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
    cond = combined
    for item in sub_binds { binds.push(item) }
  }
  for j in 0..<after.length() {
    let offset = self.int_const(
      b, ty_i64(), (after.length() - j).to_int64(),
    )
    let idx = b.new_value(ty_i64())
    b.emit(instr_bin(@ir.IntSub, idx, len64, offset))
    let elem = self.collection_item_at(b, value, value_ty, idx, elem_ty, meta)
    let (sub_cond, sub_binds) = self.lower_pattern_test(
      b, elem, elem_ty, after[j], meta,
    )
    let combined = b.new_value(@ir.TBool)
    b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
    cond = combined
    for item in sub_binds { binds.push(item) }
  }
  match rest_binder {
    Some(name) => {
      let start = self.int_const(b, ty_i64(), before.length().to_int64())
      let after_len = self.int_const(b, ty_i64(), after.length().to_int64())
      let end = b.new_value(ty_i64())
      b.emit(instr_bin(@ir.IntSub, end, len64, after_len))
      let length = b.new_value(ty_i64())
      b.emit(instr_bin(@ir.IntSub, length, end, start))
      match value_ty {
        @ir.TText => {
          let raw = self.runtime_call(
            b, "运行库_文本切片", [value, start, length], @ir.TRawPtr, meta,
          )
          let sliced = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TText, meta)
          binds.push({ name, value: sliced, ty: @ir.TText })
        }
        @ir.TArray(elem) => {
          let raw = self.runtime_call(
            b, "运行库_数组切片", [value, start, end], @ir.TRawPtr, meta,
          )
          let sliced = lower_coerce(
            self, b, raw, @ir.TRawPtr, @ir.TArray(elem), meta,
          )
          binds.push({ name, value: sliced, ty: @ir.TArray(elem) })
        }
        _ => {
          self.report(meta, "当前集合类型不支持展开模式绑定变量。")
        }
      }
    }
    None => ()
  }
  (cond, binds)
}

fn LowerCtx::lower_constructor_fields_pattern_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  value_ty : Ty,
  name : String,
  fields : Array[@sem.FieldPattern],
  meta : @sem.NodeMeta,
) -> (Int, Array[PatternBind]) {
  let binds : Array[PatternBind] = []
  let mut owner = self.enum_case_owner(name)
  let mut tag = self.enum_case_tag(name)
  let mut variant_name = name
  match self.resolve_pattern_variant(value_ty, name) {
    Some((resolved_tag, resolved_name)) => {
      tag = resolved_tag
      variant_name = resolved_name
      owner = 0
    }
    None => ()
  }
  if owner < 0 || tag < 0 {
    return (self.bool_const(b, true), binds)
  }
  let actual = b.new_value(ty_i32())
  b.emit(instr_enum_tag(actual, value))
  let expected = self.int_const(b, ty_i32(), tag.to_int64())
  let mut cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, cond, actual, expected))
  let payload_types = match value_ty {
    @ir.TEnum(enum_id) => self.enum_payload_types_for(enum_id, variant_name)
    _ => match self.enum_payload_types.get(variant_name) {
      Some(types) => types
      None => []
    }
  }
  let field_names = match self.ctor_fields.get(variant_name) {
    Some(names) => names
    None => []
  }
  for i in 0..<fields.length() {
    let field_pattern = fields[i]
    let mut payload_index = -1
    for k in 0..<field_names.length() {
      if field_names[k] == field_pattern.name {
        payload_index = k
      }
    }
    if payload_index < 0 && i < payload_types.length() {
      payload_index = i
    }
    if payload_index < 0 || payload_index >= payload_types.length() {
      self.report(
        field_pattern.meta,
        "枚举案例“" + variant_name + "”不存在字段“" +
        field_pattern.name + "”。",
      )
      continue
    }
    let payload_ty = payload_types[payload_index]
    let payload = b.new_value(payload_ty)
    b.emit(instr_enum_payload(payload, value, payload_index))
    let sub = match field_pattern.pattern {
      Some(p) => self.lower_pattern_test(
        b, payload, payload_ty, p, meta,
      )
      None => (self.bool_const(b, true), [{
        name: field_pattern.name,
        value: payload,
        ty: payload_ty,
      }])
    }
    let combined = b.new_value(@ir.TBool)
    b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub.0))
    cond = combined
    for item in sub.1 {
      binds.push(item)
    }
  }
  (cond, binds)
}

fn LowerCtx::lower_pattern_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  value_ty : Ty,
  pat : @sem.Pattern,
  meta : @sem.NodeMeta,
) -> (Int, Array[PatternBind]) {
  let binds : Array[PatternBind] = []
  match pat.kind {
    @sem.PatternKind::Wildcard => (self.bool_const(b, true), binds)
    @sem.PatternKind::Var(name) => {
      binds.push({ name, value, ty: value_ty })
      (self.bool_const(b, true), binds)
    }
    @sem.PatternKind::Literal(lit) => {
      match lit {
        @sem.Literal::Bool(bool_value) => match value_ty {
          @ir.TEnum(_) => {
            let variant_name = if bool_value { "True" } else { "False" }
            match self.resolve_pattern_variant(value_ty, variant_name) {
              Some((tag, _)) => {
                let actual_ty = b.new_value(ty_i32())
                b.emit(instr_enum_tag(actual_ty, value))
                let expected_ty = self.int_const(b, ty_i32(), tag.to_int64())
                let cond = b.new_value(@ir.TBool)
                b.emit(instr_int_cmp(@ir.PEqual, cond, actual_ty, expected_ty))
                return (cond, binds)
              }
              None => ()
            }
          }
          _ => ()
        }
        _ => ()
      }
      let lit_expr : @sem.Expr = { kind: @sem.ExprKind::Literal(lit), meta: pat.meta }
      let (lv, lt) = self.lower_expr(b, [], lit_expr, Some(value_ty))
      let coerced = lower_coerce(self, b, lv, lt, value_ty, meta)
      if ty_equal(value_ty, @ir.TText) {
        let eq = self.runtime_call(b, "运行库_文本相等", [value, coerced], @ir.TBool, meta)
        return (eq, binds)
      }
      if ty_equal(value_ty, @ir.TBool) {
        let out = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, out, value, coerced))
        return (out, binds)
      }
      let out = b.new_value(@ir.TBool)
      match value_ty {
        @ir.TFloat(_) => b.emit(instr_float_cmp(@ir.PEqual, out, value, coerced))
        _ => b.emit(instr_int_cmp(@ir.PEqual, out, value, coerced))
      }
      (out, binds)
    }
    @sem.PatternKind::As(inner, name) => {
      let (cond, inner_binds) = self.lower_pattern_test(b, value, value_ty, inner, meta)
      for item in inner_binds { binds.push(item) }
      binds.push({ name, value, ty: value_ty })
      (cond, binds)
    }
    @sem.PatternKind::Typed(inner, _) => self.lower_pattern_test(b, value, value_ty, inner, meta)
    @sem.PatternKind::With(inner, binding_specs) => {
      let (cond, inner_binds) = self.lower_pattern_test(
        b, value, value_ty, inner, meta,
      )
      for item in inner_binds {
        binds.push(item)
      }
      for binding in binding_specs {
        let (bv, bty) = self.lower_expr(b, [], binding.value, None)
        binds.push({
          name: binding.name,
          value: bv,
          ty: bty,
        })
      }
      (cond, binds)
    }
    @sem.PatternKind::Or(left, right) => {
      let cond_slot = b.add_slot(self.fresh("或条件"), @ir.TBool, true, false)
      let (c1, b1) = self.lower_pattern_test(b, value, value_ty, left, meta)
      let bind_slots : Array[Int] = []
      let bind_tys : Array[Ty] = []
      let bind_names : Array[String] = []
      for item in b1 {
        let slot = b.add_slot(self.fresh(item.name), item.ty, true, false)
        bind_slots.push(slot)
        bind_tys.push(item.ty)
        bind_names.push(item.name)
      }
      let left_block = b.add_block(b.fresh_label("或左"))
      let right_block = b.add_block(b.fresh_label("或右"))
      let merge = b.add_block(b.fresh_label("或合"))
      b.emit(instr_cond_jump(c1, left_block, [], right_block, []))
      b.set_block(left_block)
      let yes = self.bool_const(b, true)
      b.emit(instr_slot_write(cond_slot, yes))
      for i in 0..<b1.length() {
        b.emit(instr_slot_write(bind_slots[i], b1[i].value))
      }
      b.emit(instr_jump(merge, []))
      b.set_block(right_block)
      let (c2, b2) = self.lower_pattern_test(b, value, value_ty, right, meta)
      b.emit(instr_slot_write(cond_slot, c2))
      for i in 0..<bind_names.length() {
        let mut found_val = lower_default_value(self, b, bind_tys[i], meta)
        let mut found = false
        for item in b2 {
          if item.name == bind_names[i] {
            found_val = item.value
            found = true
          }
        }
        let _ = found
        b.emit(instr_slot_write(bind_slots[i], found_val))
      }
      b.emit(instr_jump(merge, []))
      b.set_block(merge)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_slot_read(out, cond_slot))
      for i in 0..<bind_slots.length() {
        let bind_value = b.new_value(bind_tys[i])
        b.emit(instr_slot_read(bind_value, bind_slots[i]))
        binds.push({
          name: bind_names[i],
          value: bind_value,
          ty: bind_tys[i],
        })
      }
      (out, binds)
    }
    @sem.PatternKind::Constructor(name, _, args) => {
      match value_ty {
        @ir.TStruct(id) => {
          let sname = self.struct_name_of(id)
          let ftys = match self.struct_field_types.get(sname) {
            Some(found) => found
            None => []
          }
          if args.length() == ftys.length() && ftys.length() > 0 {
            let mut cond = self.bool_const(b, true)
            for i in 0..<args.length() {
              let field = b.new_value(ftys[i])
              b.emit(instr_struct_get(field, value, i))
              let (sub_cond, sub_binds) = self.lower_pattern_test(
                b, field, ftys[i], args[i], pat.meta,
              )
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
              cond = combined
              for item in sub_binds { binds.push(item) }
            }
            return (cond, binds)
          }
        }
        _ => ()
      }
      if name == "Failure" && (value_ty is @ir.TError(_)) {
        let id_val = b.new_value(ty_i64())
        b.emit(instr_error_type_id(id_val, value))
        let zero_id = self.int_const(b, ty_i64(), 0L)
        let mut cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, cond, id_val, zero_id))
        if args.length() > 0 {
          let msg = b.new_value(@ir.TText)
          b.emit(instr_error_message(msg, value))
          let (sub_cond, sub_binds) =
            self.lower_pattern_test(b, msg, @ir.TText, args[0], pat.meta)
          let combined = b.new_value(@ir.TBool)
          b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
          cond = combined
          for item in sub_binds { binds.push(item) }
        }
        return (cond, binds)
      }
      if value_ty is @ir.TError(_) {
        let error_owner = self.enum_case_owner(name)
        if error_owner >= 0 && self.is_error_owner(error_owner) {
          let error_tag = self.enum_case_tag(name)
          let code = self.error_variant_code(error_owner, error_tag)
          let id_val = b.new_value(ty_i64())
          b.emit(instr_error_type_id(id_val, value))
          let expected_id = self.int_const(b, ty_i64(), code.to_int64())
          let mut cond = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PEqual, cond, id_val, expected_id))
          let payload_types = self.enum_payload_types_for(error_owner, name)
          if args.length() > 0 {
            if payload_types.length() == 1 {
              let payload_ty = payload_types[0]
              let payload = b.new_value(payload_ty)
              b.emit(instr_error_payload(payload, value))
              let (sub_cond, sub_binds) =
                self.lower_pattern_test(b, payload, payload_ty, args[0], meta)
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
              cond = combined
              for item in sub_binds { binds.push(item) }
            } else if payload_types.length() > 1 {
              let tuple_ty = @ir.TTuple(payload_types)
              let payload = b.new_value(tuple_ty)
              b.emit(instr_error_payload(payload, value))
              for i in 0..<args.length() {
                if i < payload_types.length() {
                  let field_ty = payload_types[i]
                  let field = b.new_value(field_ty)
                  b.emit(instr_tuple_get(field, payload, i))
                  let (sub_cond, sub_binds) =
                    self.lower_pattern_test(b, field, field_ty, args[i], meta)
                  let combined = b.new_value(@ir.TBool)
                  b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
                  cond = combined
                  for item in sub_binds { binds.push(item) }
                }
              }
            } else {
              let payload_ty = @ir.TRawPtr
              let payload = b.new_value(payload_ty)
              b.emit(instr_error_payload(payload, value))
              let (sub_cond, sub_binds) =
                self.lower_pattern_test(b, payload, payload_ty, args[0], meta)
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
              cond = combined
              for item in sub_binds { binds.push(item) }
            }
          }
          return (cond, binds)
        }
      }
      match value_ty {
        @ir.TErrorResult(ok_ty, _) =>
          if name == "Ok" || name == "Success" || name == "成功" || name == "Some" || name == "有值" {
            let has_error = self.lower_error_flag(b, value, pat.meta)
            let cond = b.new_value(@ir.TBool)
            b.emit(instr_unary(@ir.BoolNot, cond, has_error))
            if args.length() > 0 {
              let ok_val = b.new_value(ok_ty)
              b.emit(instr_unwrap_normal(ok_val, value))
              let (sub_cond, sub_binds) =
                self.lower_pattern_test(b, ok_val, ok_ty, args[0], pat.meta)
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
              for item in sub_binds { binds.push(item) }
              return (combined, binds)
            }
            return (cond, binds)
          } else if name == "Err" || name == "Failure" || name == "错误" || name == "None" || name == "无值" {
            let cond = self.lower_error_flag(b, value, pat.meta)
            if args.length() > 0 {
              let err_val = b.new_value(@ir.TError(None))
              b.emit(instr_get_error(err_val, value))
              let (sub_cond, sub_binds) =
                self.lower_pattern_test(b, err_val, @ir.TError(None), args[0], pat.meta)
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
              for item in sub_binds { binds.push(item) }
              return (combined, binds)
            }
            return (cond, binds)
          }
        _ => ()
      }
      let mut owner = self.enum_case_owner(name)
      let mut tag = self.enum_case_tag(name)
      let mut variant_name = name
      match self.resolve_pattern_variant(value_ty, name) {
        Some((resolved_tag, resolved_name)) => {
          tag = resolved_tag
          variant_name = resolved_name
          owner = 0
        }
        None => ()
      }
      if owner < 0 || tag < 0 {
        self.report(pat.meta, "无法解析模式构造子“" + name + "”。")
        return (self.bool_const(b, true), binds)
      }
      let actual_ty = b.new_value(ty_i32())
      b.emit(instr_enum_tag(actual_ty, value))
      let expected_ty = self.int_const(b, ty_i32(), tag.to_int64())
      let mut cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, cond, actual_ty, expected_ty))
      let payload_types = match value_ty {
        @ir.TEnum(enum_id) => self.enum_payload_types_for(enum_id, variant_name)
        _ => match self.enum_payload_types.get(variant_name) {
          Some(types) => types
          None => []
        }
      }
      for i in 0..<args.length() {
        let payload_ty = if i < payload_types.length() { payload_types[i] } else { @ir.TRawPtr }
        let payload = b.new_value(payload_ty)
        b.emit(instr_enum_payload(payload, value, i))
        let (sub_cond, sub_binds) = self.lower_pattern_test(b, payload, payload_ty, args[i], meta)
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
        cond = combined
        for item in sub_binds { binds.push(item) }
      }
      (cond, binds)
    }
    @sem.PatternKind::Tuple(args) => {
      let mut cond = self.bool_const(b, true)
      let item_tys = match value_ty {
        @ir.TTuple(tys) => tys
        _ => []
      }
      for i in 0..<args.length() {
        let elem_ty = if i < item_tys.length() { item_tys[i] } else { @ir.TRawPtr }
        let elem = b.new_value(elem_ty)
        b.emit(instr_tuple_get(elem, value, i))
        let (sub_cond, sub_binds) = self.lower_pattern_test(b, elem, elem_ty, args[i], meta)
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub_cond))
        cond = combined
        for item in sub_binds { binds.push(item) }
      }
      (cond, binds)
    }
    @sem.PatternKind::Range(start, end, kind) => {
      let mut condition : Int? = None
      match start {
        Some(start_expr) => {
          let (sv, st) = self.lower_expr(b, [], start_expr, Some(value_ty))
          let start_val = lower_coerce(self, b, sv, st, value_ty, meta)
          let ge = b.new_value(@ir.TBool)
          match value_ty {
            @ir.TFloat(_) =>
              b.emit(instr_float_cmp(@ir.PGreaterEqual, ge, value, start_val))
            _ =>
              b.emit(instr_int_cmp(@ir.PGreaterEqual, ge, value, start_val))
          }
          condition = Some(ge)
        }
        None => ()
      }
      match end {
        Some(end_expr) => {
          let (ev, et) = self.lower_expr(b, [], end_expr, Some(value_ty))
          let end_val = lower_coerce(self, b, ev, et, value_ty, meta)
          let le = b.new_value(@ir.TBool)
          let pred = if kind == @sem.RangeKind::Inclusive {
            @ir.PLessEqual
          } else {
            @ir.PLess
          }
          match value_ty {
            @ir.TFloat(_) =>
              b.emit(instr_float_cmp(pred, le, value, end_val))
            _ => b.emit(instr_int_cmp(pred, le, value, end_val))
          }
          condition = match condition {
            Some(found) => {
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bin(@ir.BoolAnd, combined, found, le))
              Some(combined)
            }
            None => Some(le)
          }
        }
        None => ()
      }
      let cond = match condition {
        Some(found) => found
        None => self.bool_const(b, true)
      }
      (cond, binds)
    }
    @sem.PatternKind::ConstructorFields(name, _, fields) |
    @sem.PatternKind::ConstructorFieldsOpen(name, _, fields) =>
      self.lower_constructor_fields_pattern_test(
        b, value, value_ty, name, fields, pat.meta,
      )
    @sem.PatternKind::RecordTyped(_, fields) | @sem.PatternKind::Record(fields, _) => {
      let mut cond = self.bool_const(b, true)
      let struct_owner = match value_ty {
        @ir.TStruct(id) => id
        _ => -1
      }
      for i in 0..<fields.length() {
        let field_ty = if struct_owner >= 0 { self.struct_field_ty(struct_owner, i) } else { @ir.TRawPtr }
        let field = b.new_value(field_ty)
        b.emit(instr_struct_get(field, value, i))
        let sub = match fields[i].pattern {
          Some(p) => self.lower_pattern_test(b, field, field_ty, p, meta)
          None => (self.bool_const(b, true), [{ name: fields[i].name, value: field, ty: field_ty }])
        }
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, combined, cond, sub.0))
        cond = combined
        for item in sub.1 { binds.push(item) }
      }
      (cond, binds)
    }
    @sem.PatternKind::Map(elems, is_open) => {
      let (key_ty, value_ty_elem) = match value_ty {
        @ir.TMap(key_ty, value_ty) => (key_ty, value_ty)
        _ => {
          self.report(meta, "映射模式需要映射类型。")
          (@ir.TRawPtr, @ir.TRawPtr)
        }
      }
      let mut cond = self.bool_const(b, true)
      if !is_open {
        let len_i32 = self.runtime_call(
          b, "运行库_映射长度", [value], ty_i32(), meta,
        )
        let expected_len = self.int_const(
          b, ty_i32(), elems.length().to_int64(),
        )
        let len_ok = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, len_ok, len_i32, expected_len))
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, combined, cond, len_ok))
        cond = combined
      }
      for elem in elems {
        let key_expr : @sem.Expr = {
          kind: @sem.ExprKind::Literal(elem.key),
          meta: elem.meta,
        }
        let (key_raw, key_raw_ty) = self.lower_expr(
          b, [], key_expr, Some(key_ty),
        )
        let key_val = lower_coerce(
          self, b, key_raw, key_raw_ty, key_ty, elem.meta,
        )
        let key_word = self.value_to_word(b, key_val, key_ty, elem.meta)
        let present = self.runtime_call(
          b, "运行库_映射含键", [value, key_word], @ir.TBool, elem.meta,
        )
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, combined, cond, present))
        cond = combined
        let mapped = b.new_value(value_ty_elem)
        b.emit(instr_map_get(mapped, value, key_val))
        let (sub_cond, sub_binds) = self.lower_pattern_test(
          b, mapped, value_ty_elem, elem.pattern, elem.meta,
        )
        let combined_sub = b.new_value(@ir.TBool)
        b.emit(instr_bin(@ir.BoolAnd, combined_sub, cond, sub_cond))
        cond = combined_sub
        for item in sub_binds {
          binds.push(item)
        }
      }
      (cond, binds)
    }
    @sem.PatternKind::Array(subpatterns, _) =>
      self.lower_array_pattern_test(
        b, value, value_ty, subpatterns, [], None, pat.meta,
      )
    @sem.PatternKind::ArrayRest(before, after, rest_binder) =>
      self.lower_array_pattern_test(
        b, value, value_ty, before, after, rest_binder, pat.meta,
      )
  }
}

fn LowerCtx::bind_pattern_values(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  binds : Array[PatternBind],
) -> Unit {
  for item in binds {
    let slot = b.add_slot(self.fresh(item.name), item.ty, true, false)
    b.emit(instr_slot_write(slot, item.value))
    env.push({ name: item.name, slot, ty: item.ty, mutable: true })
  }
}

fn LowerCtx::lower_block_value(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  block : @sem.Block,
  expected : Ty?,
  loops : Array[LowerLoop],
  cleanup_depth : Int,
) -> (Int, Ty) {
  let saved_active_loops = self.active_loops
  let saved_active_depth = self.active_cleanup_depth
  self.active_loops = loops
  self.active_cleanup_depth = cleanup_depth
  let block_env = env.copy()
  self.lower_stmts_inner(b, block_env, block.stmts, loops, cleanup_depth)
  if b.current_terminated() {
    let ty = match expected {
      Some(t) => t
      None => @ir.TUnit
    }
    self.active_loops = saved_active_loops
    self.active_cleanup_depth = saved_active_depth
    return (-1, ty)
  }
  let outcome = match block.tail {
    Some(tail) => self.lower_expr(b, block_env, tail, expected)
    None => match expected {
      Some(@ir.TUnit) | None => (-1, @ir.TUnit)
      Some(ty) => (lower_default_value(self, b, ty, block.meta), ty)
    }
  }
  self.active_loops = saved_active_loops
  self.active_cleanup_depth = saved_active_depth
  outcome
}

fn LowerCtx::lower_stmts(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  stmts : Array[@sem.Stmt],
) -> Unit {
  self.lower_stmts_inner(b, env.copy(), stmts, [], 0)
}

fn LowerCtx::lower_cleanup_function(
  self : LowerCtx,
  block : @sem.Block,
  meta : @sem.NodeMeta,
) -> Int {
  let name = self.fresh("清理动作")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(@ir.TUnit)
  let cenv : Array[LowerVar] = []
  self.lower_stmts_inner(cb, cenv, block.stmts, [], 0)
  if !cb.current_terminated() {
    cb.emit(instr_return_unit())
  }
  self.module.add_function(cb.finish())
}

fn LowerCtx::lower_for_loop_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  state_loop : @sem.ForLoopExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => match expected {
      Some(found) => found
      None => @ir.TUnit
    }
  }
  let loop_env = env.copy()
  let binding_slots : Array[Int] = []
  let binding_tys : Array[Ty] = []
  for binding in state_loop.bindings {
    let (init_val, init_ty) = self.lower_expr(b, loop_env, binding.init, None)
    let slot = b.add_slot(self.fresh(binding.name), init_ty, true, false)
    b.emit(instr_slot_write(slot, init_val))
    binding_slots.push(slot)
    binding_tys.push(init_ty)
    loop_env.push({
      name: binding.name,
      slot,
      ty: init_ty,
      mutable: true,
    })
  }
  let cond_block = b.add_block(b.fresh_label("状态条件"))
  let body_block = b.add_block(b.fresh_label("状态体"))
  let step_block = b.add_block(b.fresh_label("状态步"))
  let normal_block = b.add_block(b.fresh_label("状态常出"))
  let exit_block = b.add_block(b.fresh_label("状态出"))
  let result_slot = if ty_equal(result_ty, @ir.TUnit) {
    -1
  } else {
    let slot = b.add_slot(self.fresh("状态结果"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  match state_loop.condition {
    Some(condition) => {
      let (cv, ct) = self.lower_expr(b, loop_env, condition, Some(@ir.TBool))
      let cond = lower_coerce(self, b, cv, ct, @ir.TBool, meta)
      b.emit(instr_cond_jump(cond, body_block, [], normal_block, []))
    }
    None => b.emit(instr_jump(body_block, []))
  }
  b.set_block(body_block)
  self.fold_contexts.push({
    acc_slots: binding_slots,
    acc_tys: binding_tys,
    continue_block: step_block,
    cleanup_depth: 0,
    label: state_loop.label,
  })
  let inner_loops : Array[LowerLoop] = [{
    break_block: exit_block,
    continue_block: step_block,
    cleanup_depth: 0,
    result_slot,
    result_ty,
    label: state_loop.label,
  }]
  let body_env = loop_env.copy()
  self.lower_stmts_inner(b, body_env, state_loop.body.stmts, inner_loops, 0)
  self.lower_loop_tail(b, body_env, state_loop.body.tail, inner_loops, 0)
  if !b.current_terminated() {
    b.emit(instr_jump(step_block, []))
  }
  ignore(self.fold_contexts.pop())
  b.set_block(step_block)
  for step in state_loop.steps {
    let mut target_slot = -1
    let mut target_ty = @ir.TUnit
    for binding in state_loop.bindings {
      if binding.name == step.name {
        for i in 0..<binding_slots.length() {
          if state_loop.bindings[i].name == step.name {
            target_slot = binding_slots[i]
            target_ty = binding_tys[i]
          }
        }
      }
    }
    if target_slot < 0 {
      self.report(step.meta, "循环步进目标“" + step.name + "”未定义。")
    } else {
      let (sv, st) = self.lower_expr(b, loop_env, step.value, Some(target_ty))
      let coerced = lower_coerce(self, b, sv, st, target_ty, step.meta)
      b.emit(instr_slot_write(target_slot, coerced))
    }
  }
  b.emit(instr_jump(cond_block, []))
  b.set_block(normal_block)
  match state_loop.else_block {
    Some(block) => {
      let (ev, et) = self.lower_block_value(
        b, loop_env.copy(), block, Some(result_ty), [], 0,
      )
      if result_slot >= 0 && !b.current_terminated() {
        let coerced = lower_coerce(self, b, ev, et, result_ty, meta)
        b.emit(instr_slot_write(result_slot, coerced))
      }
    }
    None => if result_slot >= 0 {
      let def = lower_default_value(self, b, result_ty, meta)
      b.emit(instr_slot_write(result_slot, def))
    }
  }
  if !b.current_terminated() {
    b.emit(instr_jump(exit_block, []))
  }
  b.set_block(exit_block)
  if result_slot < 0 {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}
