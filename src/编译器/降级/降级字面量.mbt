///|
/// 降级字面量：数组、映射、结构体与枚举字面量构造。

///|
/// 把任意值按 ToJson 特质转换为 core/json 的 Json 值。
fn LowerCtx::lower_json_value(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  json_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let (v, vt) = self.lower_expr(b, env, expr, None)
  if ty_equal(vt, json_ty) {
    return v
  }
  match self.lower_trait_dispatch_core(
    b, env, v, vt, "to_json", [], [], [], meta, Some(json_ty),
  ) {
    Some((result, _)) => lower_coerce(self, b, result, b.value_ty(result), json_ty, meta)
    None => {
      self.report(meta, "JSON 字面量元素需要类型“" + ty_name(vt) + "”实现 ToJson 特质。")
      lower_default_value(self, b, json_ty, meta)
    }
  }
}

fn LowerCtx::lower_array_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  arr : @sem.ArrayLiteral,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  // JSON 数组字面量直接构造 core/json 的 Array 构造子；
  // 期望为表[Json] 时（Json::Array 构造实参）逐元素定向到 Json。
  if expected is Some(@ir.TArray(@ir.TEnum(id))) &&
    lower_type_is_package_enum(self.enum_name_of(id), "moonbitlang/core/json", "Json") {
    let json_ty = @ir.TEnum(id)
    let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
    let result = b.new_value(@ir.TArray(json_ty))
    b.emit(instr_array_new(result, len))
    for i in 0..<arr.elements.length() {
      let val = self.lower_json_value(b, env, arr.elements[i], json_ty, meta)
      let idx = self.int_const(b, ty_i64(), i.to_int64())
      b.emit(instr_array_set(result, idx, val))
    }
    return (result, @ir.TArray(json_ty))
  }
  // JSON 数组字面量直接构造 core/json 的 Array 构造子。
  if expected is Some(@ir.TEnum(id)) &&
    lower_type_is_package_enum(self.enum_name_of(id), "moonbitlang/core/json", "Json") {
    let elem_ty = @ir.TEnum(id)
    let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
    let array = b.new_value(@ir.TArray(elem_ty))
    b.emit(instr_array_new(array, len))
    for i in 0..<arr.elements.length() {
      let val = self.lower_json_value(b, env, arr.elements[i], elem_ty, meta)
      let idx = self.int_const(b, ty_i64(), i.to_int64())
      b.emit(instr_array_set(array, idx, val))
    }
    let tag = match self.ctor_tag.get("Array") {
      Some(found) => found
      None => 0
    }
    let result = b.new_value(elem_ty)
    b.emit(instr_enum_new(result, id, tag, [array]))
    return (result, elem_ty)
  }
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
    Some(@ir.TArrayView(t, _)) => elem_ty = t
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
  // JSON 对象字面量构造 core/json 的 Object 构造子。
  if expected is Some(@ir.TEnum(id)) &&
    lower_type_is_package_enum(self.enum_name_of(id), "moonbitlang/core/json", "Json") {
    let json_ty = @ir.TEnum(id)
    let text = @ir.TText
    let cap = self.int_const(b, ty_i64(), map.entries.length().to_int64())
    let entries = b.new_value(@ir.TMap(text, json_ty))
    b.emit(instr_map_new(entries, cap))
    for entry in map.entries {
      let (k, kt) = self.lower_expr(b, env, entry.key, Some(text))
      let kv = lower_coerce(self, b, k, kt, text, meta)
      let vv = self.lower_json_value(b, env, entry.value, json_ty, meta)
      self.lower_map_set_value(b, entries, text, json_ty, kv, vv, meta)
    }
    let tag = match self.ctor_tag.get("Object") {
      Some(found) => found
      None => 0
    }
    let result = b.new_value(json_ty)
    b.emit(instr_enum_new(result, id, tag, [entries]))
    return (result, json_ty)
  }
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
    self.lower_map_set_value(b, result, key_ty, value_ty, kv, vv, meta)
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
  let mut base_name = match lit.type_name {
    Some(n) => n
    None => ""
  }
  let mut type_id = @ir.TypeId::from_int(-1)
  match expected {
    Some(@ir.TStruct(id)) => {
      type_id = id
      if base_name.length() == 0 {
        base_name = match self.specialized_type_base.get(id) {
          Some(base) => base
          None => self.struct_name_of(id)
        }
      }
    }
    _ => ()
  }
  if type_id < 0 && base_name.length() > 0 {
    match self.struct_ids.get(base_name) {
      Some(id) => type_id = id
      None => ()
    }
  }
  if type_id < 0 {
    self.report(meta, "无法确定结构体字面量类型。")
    return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  // 解析记录字面量的泛型实参，并统一以布局类型名称查询字段表；
  // 导入布局名称已含包前缀与类型实参，不能再次拼装实参。
  let mut ir_args : Array[Ty] = []
  match self.checked_semantic_types.get(checked_meta_key(meta)) {
    Some(@sem.Type::StructInst(_, args)) => for arg in args {
      ir_args.push(self.semantic_ty_to_ir(arg))
    }
    _ => match self.checked_struct_constructs.get(checked_meta_key(meta)) {
      Some(resolution) => for arg in resolution.type_arguments {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      None => ()
    }
  }
  let decl : @sem.StructDecl? = match self.struct_decls.get(base_name) {
    Some(found) => Some(found)
    None => match self.imported_types.get(base_name) {
      Some(item) => match item.kind {
        @sem.TopItemKind::Struct(found) => Some(found)
        _ => None
      }
      None => None
    }
  }
  match decl {
    Some(found) => if found.type_params.length() > 0 {
      if ir_args.length() != found.type_params.length() {
        match expected {
          Some(@ir.TStruct(expected_id)) => {
            match self.specialized_type_base.get(expected_id) {
              Some(base) if base == base_name =>
                match self.specialized_type_args.get(expected_id) {
                  Some(args_expected) => ir_args = args_expected
                  None => ()
                }
              _ => ()
            }
          }
          _ => ()
        }
      }
      if ir_args.length() != found.type_params.length() && found.fields.length() > 0 {
        // 单态化主体缺少调用点元数据时，按字段值类型反推记录泛型实参。
        let generics : Map[String, Bool] = Map([])
        for tp in found.type_params {
          generics[tp.name] = true
        }
        let bindings : Map[String, Ty] = Map([])
        for field in found.fields {
          for item in lit.fields {
            if item.name == field.name {
              let actual = match self.infer_expr_type(env, item.value) {
                Some(actual_ty) => actual_ty
                None => @ir.TRawPtr
              }
              if !ty_equal(actual, @ir.TRawPtr) {
                ignore(self.bind_generic_type_expr(field.type_expr, actual, generics, bindings))
              }
            }
          }
        }
        ir_args = []
        for tp in found.type_params {
          match bindings.get(tp.name) {
            Some(bound) => ir_args.push(bound)
            None => ir_args.push(@ir.TRawPtr)
          }
        }
      }
      if ir_args.length() == found.type_params.length() {
        if self.struct_ids.get(base_name) is Some(_) &&
          self.struct_decls.get(base_name) is Some(_) {
          type_id = self.specialize_struct_type(base_name, ir_args)
        } else if self.imported_types.get(base_name) is Some(_) {
          type_id = self.ensure_imported_layout(base_name, ir_args)
        }
      }
    }
    None => ()
  }
  let field_key = if type_id >= 0 {
    self.layout_type_name(type_id)
  } else {
    base_name
  }
  let fields = match self.struct_fields.get(field_key) {
    Some(f) => f
    None => []
  }
  let field_types = match self.struct_field_types.get(field_key) {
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
