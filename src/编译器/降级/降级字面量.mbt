///|
/// 降级字面量：数组、映射、结构体与枚举字面量构造。

fn LowerCtx::lower_array_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  arr : @sem.ArrayLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  if expected is Some(@ir.TBytes) {
    let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
    let raw = self.runtime_call(b, "运行库_字节串新建", [len], @ir.TRawPtr, meta)
    let bytes = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
    for i in 0..<arr.elements.length() {
      let (v, vt) = self.lower_expr(b, env, arr.elements[i], Some(@ir.TInt(@ir.I8, @ir.Unsigned)))
      let byte_val = lower_coerce(self, b, v, vt, @ir.TInt(@ir.I8, @ir.Unsigned), meta)
      let byte_i32 = lower_coerce(self, b, byte_val, @ir.TInt(@ir.I8, @ir.Unsigned), ty_i32(), meta)
      let index = self.int_const(b, ty_i64(), i.to_int64())
      let _ = self.runtime_call(
        b, "运行库_字节串设置字节", [bytes, index, byte_i32], @ir.TUnit, meta,
      )
    }
    return (bytes, @ir.TBytes)
  }
  let mut elem_ty = @ir.TRawPtr
  match expected {
    Some(@ir.TArray(t)) => elem_ty = t
    Some(@ir.TFixedArray(t, _)) => elem_ty = t
    _ => ()
  }
  if arr.elements.length() > 0 && ty_equal(elem_ty, @ir.TRawPtr) {
    match self.infer_expr_type(env, arr.elements[0]) {
      Some(t) => elem_ty = t
      None => ()
    }
  }
  if ty_equal(elem_ty, @ir.TAny) {
    let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
    let rty = @ir.TArray(@ir.TAny)
    let result = b.new_value(rty)
    b.emit(instr_array_new(result, len))
    for i in 0..<arr.elements.length() {
      let (v, vt) = self.lower_expr(b, env, arr.elements[i], None)
      let boxed = self.box_any(b, v, vt, meta)
      let idx = self.int_const(b, ty_i64(), i.to_int64())
      b.emit(instr_array_set(result, idx, boxed))
    }
    return (result, rty)
  }
  let expected_fixed = if arr.elements.length() == 0 {
    match expected {
      Some(@ir.TFixedArray(_, _)) => true
      _ => false
    }
  } else {
    false
  }
  let use_fixed = arr.is_fixed || expected_fixed
  let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
  let rty = if use_fixed {
    @ir.TFixedArray(elem_ty, arr.elements.length())
  } else {
    @ir.TArray(elem_ty)
  }
  let result = b.new_value(rty)
  if use_fixed {
    b.emit(instr_fixed_array_new(result, len))
  } else {
    b.emit(instr_array_new(result, len))
  }
  for i in 0..<arr.elements.length() {
    let (v, vt) = self.lower_expr(b, env, arr.elements[i], Some(elem_ty))
    let val = lower_coerce(self, b, v, vt, elem_ty, meta)
    let idx = self.int_const(b, ty_i64(), i.to_int64())
    if use_fixed {
      b.emit(instr_fixed_array_set(result, idx, val))
    } else {
      b.emit(instr_array_set(result, idx, val))
    }
  }
  (result, rty)
}

fn LowerCtx::lower_map_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  map : @sem.MapLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let mut key_ty = @ir.TRawPtr
  let mut value_ty = @ir.TRawPtr
  let mut annotated = false
  match expected {
    Some(@ir.TMap(k, v)) => {
      key_ty = k
      value_ty = v
      annotated = true
    }
    _ => ()
  }
  if !annotated {
    // 目标类型未知时以语义检查记录的映射类型为准，保留未标注键值类型的动态语义。
    match self.checked_type_of(meta) {
      Some(@ir.TMap(k, v)) => {
        key_ty = k
        value_ty = v
      }
      _ => ()
    }
  }
  if map.entries.length() > 0 && ty_equal(key_ty, @ir.TRawPtr) {
    match self.infer_expr_type(env, map.entries[0].key) {
      Some(t) => key_ty = t
      None => ()
    }
    match self.infer_expr_type(env, map.entries[0].value) {
      Some(t) => value_ty = t
      None => ()
    }
  }
  let cap = self.int_const(b, ty_i64(), map.entries.length().to_int64())
  let rty = @ir.TMap(key_ty, value_ty)
  let result = b.new_value(rty)
  b.emit(instr_map_new(result, cap))
  for entry in map.entries {
    let (k, kt) = self.lower_expr(b, env, entry.key, Some(key_ty))
    let kv = lower_coerce(self, b, k, kt, key_ty, meta)
    let (v, vt) = self.lower_expr(b, env, entry.value, Some(value_ty))
    let vv = lower_coerce(self, b, v, vt, value_ty, meta)
    b.emit(instr_map_set(result, kv, vv))
  }
  (result, rty)
}

fn LowerCtx::lower_struct_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lit : @sem.StructLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let mut type_name = match lit.type_name {
    Some(n) => n
    None => ""
  }
  let mut type_id = @ir.TypeId::from_int(-1)
  if type_name.length() > 0 {
    match self.struct_ids.get(type_name) {
      Some(id) => type_id = id
      None => ()
    }
  } else {
    match expected {
      Some(@ir.TStruct(id)) => {
        type_id = id
        type_name = self.struct_name_of(id)
      }
      _ => ()
    }
  }
  if type_id < 0 {
    match expected {
      Some(@ir.TStruct(id)) => {
        type_id = id
        type_name = self.struct_name_of(id)
      }
      _ => ()
    }
  }
  if type_id < 0 {
    self.report(meta, "无法确定结构体字面量类型。")
    return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let fields = match self.struct_fields.get(type_name) {
    Some(f) => f
    None => []
  }
  let field_types = match self.struct_field_types.get(type_name) {
    Some(t) => t
    None => []
  }
  let spread_val = match lit.spread {
    Some(e) => {
      let (v, _) = self.lower_expr(b, env, e, Some(@ir.TStruct(type_id)))
      Some(v)
    }
    None => None
  }
  let vals : Array[@ir.ValueId] = []
  for i in 0..<fields.length() {
    let mut found = -1
    for j in 0..<lit.fields.length() {
      if lit.fields[j].name == fields[i] {
        found = j
      }
    }
    let fty = if i < field_types.length() { field_types[i] } else { @ir.TRawPtr }
    let val = if found >= 0 {
      let (v, vt) = self.lower_expr(b, env, lit.fields[found].value, Some(fty))
      lower_coerce(self, b, v, vt, fty, meta)
    } else {
      match spread_val {
        Some(sv) => {
          let r = b.new_value(fty)
          b.emit(instr_struct_get(r, sv, i))
          r
        }
        None => lower_default_value(self, b, fty, meta)
      }
    }
    vals.push(val)
  }
  let rty = @ir.TStruct(type_id)
  let result = b.new_value(rty)
  b.emit(instr_struct_new(result, type_id, vals))
  (result, rty)
}

fn LowerCtx::lower_enum_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lit : @sem.EnumLiteralExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let mut owner = self.enum_case_owner(lit.constructor)
  if owner < 0 {
    match lit.type_name {
      Some(name) => match self.enum_ids.get(name) {
        Some(id) => owner = id
        None => ()
      }
      None => match expected {
        Some(@ir.TEnum(id)) => owner = id
        _ => ()
      }
    }
  }
  let tag = self.enum_case_tag(lit.constructor)
  if owner < 0 || tag < 0 {
    self.report(meta, "无法解析枚举构造子“" + lit.constructor + "”。")
    return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let field_names = self.enum_case_fields(lit.constructor)
  let vals : Array[@ir.ValueId] = []
  for i in 0..<lit.fields.length() {
    let mut value_expr = lit.fields[i].value
    if field_names.length() == lit.fields.length() {
      for j in 0..<lit.fields.length() {
        if lit.fields[j].name == field_names[i] {
          value_expr = lit.fields[j].value
        }
      }
    }
    let (v, _) = self.lower_expr(b, env, value_expr, None)
    vals.push(v)
  }
  let rty = @ir.TEnum(owner)
  let result = b.new_value(rty)
  b.emit(instr_enum_new(result, owner, tag, vals))
  (result, rty)
}
