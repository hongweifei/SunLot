///|
/// 降级字面量：数组、映射、结构体与枚举字面量构造。

///|
/// 查找结构体字段名在布局中的下标。
fn lower_field_index(names : Array[String], target : String) -> Int {
  let mut found = -1
  for i in 0..<names.length() {
    if names[i] == target {
      found = i
    }
  }
  found
}

///|
/// 解析大整数字面量文本为 2^32 进制低位在前幅值数组；支持十进制与 0x/0o/0b 前缀。
fn bigint_literal_limbs32(text : String) -> Array[UInt64]? {
  let chars = text.to_array()
  let mut radix = 10
  let mut start = 0
  if chars.length() >= 2 && chars[0] == '0' {
    match chars[1] {
      'x' | 'X' => {
        radix = 16
        start = 2
      }
      'o' | 'O' => {
        radix = 8
        start = 2
      }
      'b' | 'B' => {
        radix = 2
        start = 2
      }
      _ => ()
    }
  }
  let limbs : Array[UInt64] = [0UL]
  let mut digits = 0
  let mut index = start
  while index < chars.length() {
    let ch = chars[index]
    index = index + 1
    if ch == '_' {
      continue
    }
    let digit = match ch {
      '0'..='9' => ch.to_int() - '0'.to_int()
      'a'..='f' => ch.to_int() - 'a'.to_int() + 10
      'A'..='F' => ch.to_int() - 'A'.to_int() + 10
      _ => -1
    }
    if digit < 0 || digit >= radix {
      return None
    }
    digits = digits + 1
    let radix_u = radix.to_uint64()
    let mut carry = digit.to_uint64()
    for i in 0..<limbs.length() {
      let current = limbs[i] * radix_u + carry
      limbs[i] = current & 0xFFFF_FFFFUL
      carry = current >> 32
    }
    while carry > 0UL {
      limbs.push(carry & 0xFFFF_FFFFUL)
      carry = carry >> 32
    }
  }
  if digits == 0 {
    return None
  }
  let mut last = limbs.length() - 1
  while last > 0 && limbs[last] == 0UL {
    last = last - 1
  }
  let trimmed : Array[UInt64] = []
  for i in 0..=last {
    trimmed.push(limbs[i])
  }
  Some(trimmed)
}

///|
/// 把大整数字面量按当前 BigInt 记录布局构造为真实结构体值。
fn LowerCtx::lower_bigint_literal(
  self : LowerCtx,
  b : FuncBuilder,
  text : String,
  expected : Ty?,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let target = match expected {
    Some(found) => found
    None => match self.checked_type_of(meta) {
      Some(found) => found
      None => @ir.TRawPtr
    }
  }
  let id = match target {
    @ir.TStruct(found) => found
    _ => match self.imported_types.get("moonbitlang/core/bigint::BigInt") {
      Some(item) => match item.kind {
        @sem.TopItemKind::Struct(_) =>
          self.ensure_imported_layout(
            "moonbitlang/core/bigint::BigInt", [],
          )
        _ => {
          self.report(meta, "无法确定大整数字面量的结构体类型布局。")
          return (lower_default_value(self, b, target, meta), target)
        }
      }
      None => {
        self.report(meta, "无法确定大整数字面量的结构体类型布局。")
        return (lower_default_value(self, b, target, meta), target)
      }
    }
  }
  let target_ty = @ir.TStruct(id)
  let target = target_ty
  let field_key = self.layout_type_name(id)
  let field_names = match self.struct_fields.get(field_key) {
    Some(found) => found
    None => match self.struct_fields.get(self.struct_name_of(id)) {
      Some(found) => found
      None => []
    }
  }
  let field_types = match self.struct_field_types.get(field_key) {
    Some(found) => found
    None => match self.struct_field_types.get(self.struct_name_of(id)) {
      Some(found) => found
      None => []
    }
  }
  let limbs32 = match bigint_literal_limbs32(text) {
    Some(found) => found
    None => {
      self.report(meta, "大整数字面量“" + text + "”不是有效数字文本。")
      return (lower_default_value(self, b, target, meta), target)
    }
  }
  let limbs_index = lower_field_index(field_names, "limbs")
  let sign_index = lower_field_index(field_names, "sign")
  let len_index = lower_field_index(field_names, "len")
  if limbs_index < 0 || sign_index < 0 || len_index < 0 ||
    field_names.length() != field_types.length() {
    self.report(
      meta,
      "当前 BigInt 类型缺少 limbs、sign、len 字段，无法构造大整数字面量。",
    )
    return (lower_default_value(self, b, target, meta), target)
  }
  let values : Array[@ir.ValueId] = []
  for field_index in 0..<field_names.length() {
    let field_ty = field_types[field_index]
    let value = if field_index == limbs_index {
      match field_ty {
        @ir.TFixedArray(elem_ty, _) => {
          let width = match elem_ty {
            @ir.TInt(@ir.I64, _) => 64
            @ir.TInt(@ir.I32, _) => 32
            _ => 0
          }
          if width == 0 {
            self.report(meta, "BigInt 的 limbs 字段元素类型必须为三十二位或六十四位整数。")
            lower_default_value(self, b, field_ty, meta)
          } else {
            let count = if width == 64 {
              (limbs32.length() + 1) / 2
            } else {
              limbs32.length()
            }
            let len_val = self.int_const(b, ty_i64(), count.to_int64())
            let array = b.new_value(@ir.TFixedArray(elem_ty, count))
            b.emit(instr_fixed_array_new(array, len_val))
            for i in 0..<count {
              let limb_value = if width == 64 {
                let low = limbs32[i * 2]
                let high = if i * 2 + 1 < limbs32.length() {
                  limbs32[i * 2 + 1] << 32
                } else {
                  0UL
                }
                low | high
              } else {
                limbs32[i]
              }
              let element = self.int_const(
                b, elem_ty, limb_value.reinterpret_as_int64(),
              )
              let index_val = self.int_const(b, ty_i64(), i.to_int64())
              b.emit(instr_fixed_array_set(array, index_val, element))
            }
            array
          }
        }
        _ => {
          self.report(meta, "BigInt 的 limbs 字段必须为定长整数表。")
          lower_default_value(self, b, field_ty, meta)
        }
      }
    } else if field_index == sign_index {
      match field_ty {
        @ir.TEnum(enum_id) => {
          let variants = self.variant_names_for(enum_id)
          let mut tag = 0
          for i in 0..<variants.length() {
            if variants[i] == "Positive" || variants[i] == "正" {
              tag = i
            }
          }
          let sign = b.new_value(field_ty)
          b.emit(instr_enum_new(sign, enum_id, tag, []))
          sign
        }
        _ => {
          self.report(meta, "BigInt 的 sign 字段必须为符号枚举。")
          lower_default_value(self, b, field_ty, meta)
        }
      }
    } else if field_index == len_index {
      let count = if width_of_limbs_ty(field_types[limbs_index]) == 64 {
        (limbs32.length() + 1) / 2
      } else {
        limbs32.length()
      }
      self.int_const(b, field_ty, count.to_int64())
    } else {
      lower_default_value(self, b, field_ty, meta)
    }
    values.push(value)
  }
  let result = b.new_value(@ir.TStruct(id))
  b.emit(instr_struct_new(result, id, values))
  (result, @ir.TStruct(id))
}

///|
/// 读取 limbs 字段元素宽度。
fn width_of_limbs_ty(ty : Ty) -> Int {
  match ty {
    @ir.TFixedArray(elem_ty, _) => match elem_ty {
      @ir.TInt(@ir.I64, _) => 64
      @ir.TInt(@ir.I32, _) => 32
      _ => 0
    }
    _ => 0
  }
}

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
  // 元素为字符、目标为文本时按码元直接构造文本（如 `[to_hex_digit(a), to_hex_digit(b)]`）。
  if expected is Some(@ir.TText) || expected is Some(@ir.TStringView) {
    let len64 = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
    let raw = self.runtime_call(b, "运行库_文本新建", [len64], @ir.TRawPtr, meta)
    let text = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TText, meta)
    let text_ptr = b.new_value(@ir.TRawPtr)
    b.emit(instr_convert(@ir.RefToPtr, text_ptr, text))
    let base = self.int_const(b, ty_i64(), 24L)
    for i in 0..<arr.elements.length() {
      let (value, value_ty) = self.lower_expr(b, env, arr.elements[i], Some(@ir.TChar))
      let code = lower_coerce(self, b, value, value_ty, ty_i32(), meta)
      let doubled = self.int_const(b, ty_i64(), 2L * i.to_int64())
      let offset = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, offset, doubled, base))
      let addr = b.new_value(@ir.TRawPtr)
      b.emit(instr_ptr_offset(addr, text_ptr, offset))
      b.emit(instr_mem_store(addr, code, @ir.W16))
    }
    if expected is Some(@ir.TStringView) {
      let view = lower_coerce(self, b, text, @ir.TText, @ir.TStringView, meta)
      return (view, @ir.TStringView)
    }
    return (text, @ir.TText)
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
  let expected_fixed = match expected {
    Some(@ir.TFixedArray(_, _)) => true
    _ => false
  }
  let use_fixed = arr.is_fixed || expected_fixed
  let len = self.int_const(b, ty_i64(), arr.elements.length().to_int64())
  let rty = if use_fixed {
    @ir.TFixedArray(elem_ty, 0)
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

///|
/// 目标类型是源码 `Map[K, V]` 结构体时返回 `(K, V)`；否则返回空。
fn LowerCtx::source_map_struct_args(self : LowerCtx, ty : Ty) -> (Ty, Ty)? {
  match ty {
    @ir.TStruct(id) => {
      // 特化布局名带类型实参（如 `…::Map[文本, 结构体#3]`），按登记的特化基名判定。
      let base = match self.specialized_type_base.get(id) {
        Some(found) => found
        None => self.layout_type_name(id)
      }
      let args = match self.specialized_type_args.get(id) {
        Some(found) => found
        None => []
      }
      if last_type_name_segment(base) == "Map" && args.length() == 2 {
        Some((args[0], args[1]))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// 按源码 API 构造映射：条目落成 `Array[(K, V)]`，转视图后调用 `Map::Map(视图)`
/// （`core/builtin/linked_hash_map.mbt` 里没有公开的 `make`，只有 `Map::Map`）。
fn LowerCtx::lower_source_map_from_pairs(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  pairs : Array[(@ir.ValueId, @ir.ValueId)],
  key_ty : Ty,
  value_ty : Ty,
  result_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let pair_ty = @ir.TTuple([key_ty, value_ty])
  let cap = self.int_const(b, ty_i64(), pairs.length().to_int64())
  let arr = b.new_value(@ir.TArray(pair_ty))
  b.emit(instr_array_new(arr, cap))
  let mut index = 0
  for pair in pairs {
    let tuple = b.new_value(pair_ty)
    b.emit(instr_tuple_new(tuple, [pair.0, pair.1]))
    let idx = self.int_const(b, ty_i64(), index.to_int64())
    b.emit(instr_array_set(arr, idx, tuple))
    index = index + 1
  }
  let view_ty = @ir.TArrayView(pair_ty, @ir.ViewReadOnly)
  let view = lower_coerce(self, b, arr, @ir.TArray(pair_ty), view_ty, meta)
  self.lower_source_map_from_view(b, env, view, view_ty, result_ty, meta)
}

///|
/// 按源码 API 从 `(K, V)` 视图构造映射：调用 `Map::Map(视图)` 的单态实例。
fn LowerCtx::lower_source_map_from_view(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  view : @ir.ValueId,
  view_ty : Ty,
  result_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let view_name = self.fresh("映射视图")
  let view_slot = b.add_slot(view_name, view_ty, true, false)
  b.emit(instr_slot_write(view_slot, view))
  let call_env = env.copy()
  call_env.push({
    name: view_name,
    slot: view_slot,
    ty: view_ty,
    mutable: false,
  })
  let call : @sem.CallExpr = {
    callee: { kind: @sem.ExprKind::Var("Map::Map"), meta },
    args: [{ kind: @sem.ExprKind::Var(view_name), meta }],
    arg_labels: [None],
    arg_optionals: [false],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
  // 合成调用没有 `checked_calls` 元数据（`lower_generic_associated_call` 依赖它），
  // 因此按 `Map::Map` 的源码泛型项直接单态化后调用。
  let mut source_key = ""
  for key in self.generic_sources.keys() {
    if @pub.text_ends_with(key, "::Map::Map") && source_key.length() == 0 {
      source_key = key
    }
  }
  if source_key.length() > 0 {
    match self.source_map_struct_args(result_ty) {
      Some((key_ty, value_ty)) => {
        let type_args : Array[Ty] = [key_ty, value_ty]
        let sig = match self.generic_sources.get(source_key) {
          Some(item) => match item.kind {
            @sem.TopItemKind::Function(_) =>
              self.specialize_generic_function(source_key, type_args, meta)
            @sem.TopItemKind::Impl(_) =>
              self.specialize_generic_method(
                source_key, "Map", type_args, @ir.TRawPtr, meta,
              )
            _ => None
          }
          None => None
        }
        match sig {
          Some(found) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, call_env, found, call.args, [None], [false], None, meta,
            )
            let (result, _) = self.call_named(
              b, found.name, vals, tys, meta, Some(result_ty),
            )
            return result
          }
          None => ()
        }
      }
      None => ()
    }
  }
  let (result, _) = self.lower_call(b, call_env, call, meta, Some(result_ty))
  result
}

///|
/// 调用点目标类型是源码 `Map` 结构体时返回该类型；否则返回空。
fn LowerCtx::source_map_target_ty(
  self : LowerCtx,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> Ty? {
  match expected {
    Some(found) => match self.source_map_struct_args(found) {
      Some(_) => Some(found)
      None => None
    }
    None => match self.checked_type_of(meta) {
      Some(found) => match self.source_map_struct_args(found) {
        Some(_) => Some(found)
        None => None
      }
      None => None
    }
  }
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
    let payload_tys = self.enum_payload_types_for(id, "Object")
    let payload_ty = if payload_tys.length() > 0 {
      payload_tys[0]
    } else {
      @ir.TMap(text, json_ty)
    }
    let entries = match self.source_map_struct_args(payload_ty) {
      Some((key_ty, value_ty)) => {
        let pairs : Array[(@ir.ValueId, @ir.ValueId)] = []
        for entry in map.entries {
          let (k, kt) = self.lower_expr(b, env, entry.key, Some(key_ty))
          let kv = lower_coerce(self, b, k, kt, key_ty, meta)
          let vv = self.lower_json_value(b, env, entry.value, json_ty, meta)
          pairs.push((kv, vv))
        }
        self.lower_source_map_from_pairs(
          b, env, pairs, key_ty, value_ty, payload_ty, meta,
        )
      }
      None => {
        let cap = self.int_const(b, ty_i64(), map.entries.length().to_int64())
        let entries = b.new_value(@ir.TMap(text, json_ty))
        b.emit(instr_map_new(entries, cap))
        for entry in map.entries {
          let (k, kt) = self.lower_expr(b, env, entry.key, Some(text))
          let kv = lower_coerce(self, b, k, kt, text, meta)
          let vv = self.lower_json_value(b, env, entry.value, json_ty, meta)
          self.lower_map_set_value(b, entries, text, json_ty, kv, vv, meta)
        }
        entries
      }
    }
    let tag = match self.ctor_tag.get("Object") {
      Some(found) => found
      None => 0
    }
    let result = b.new_value(json_ty)
    b.emit(instr_enum_new(result, id, tag, [entries]))
    return (result, json_ty)
  }
  // 目标类型是源码 `Map` 结构体时按 `Map::Map` 构造，不再走内建 `TMap` 表示。
  let source_target : Ty? = match expected {
    Some(found) => Some(found)
    None => self.checked_type_of(meta)
  }
  match source_target {
    Some(found) => match self.source_map_struct_args(found) {
      Some((source_key, source_value)) => {
        let pairs : Array[(@ir.ValueId, @ir.ValueId)] = []
        for entry in map.entries {
          let (k, kt) = self.lower_expr(b, env, entry.key, Some(source_key))
          let kv = lower_coerce(self, b, k, kt, source_key, meta)
          let (v, vt) = self.lower_expr(b, env, entry.value, Some(source_value))
          let vv = lower_coerce(self, b, v, vt, source_value, meta)
          pairs.push((kv, vv))
        }
        let result = self.lower_source_map_from_pairs(
          b, env, pairs, source_key, source_value, found, meta,
        )
        return (result, found)
      }
      None => ()
    }
    None => ()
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
  // 内建容器形态的 `{ buf, len }` 字面量（`Array`/`表` 的构造）：按内建 `TArray` 构造。
  match expected {
    Some(@ir.TArray(elem)) => {
      let mut buf_field : @sem.Expr? = None
      let mut len_field : @sem.Expr? = None
      for field in lit.fields {
        if field.name == "buf" {
          buf_field = Some(field.value)
        }
        if field.name == "len" {
          len_field = Some(field.value)
        }
      }
      match (buf_field, len_field) {
        (Some(buf_expr), Some(len_expr)) => {
          let (bufv, buft) = self.lower_expr(b, env, buf_expr, None)
          let (lenv, lent) = self.lower_expr(b, env, len_expr, Some(ty_i32()))
          let len32 = lower_coerce(self, b, lenv, lent, ty_i32(), meta)
          let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
          let out = b.new_value(@ir.TArray(elem))
          b.emit(instr_array_new(out, len64))
          let idx_slot = b.add_slot(self.fresh("数组字面量索引"), ty_i64(), true, false)
          let zero = self.int_const(b, ty_i64(), 0L)
          b.emit(instr_slot_write(idx_slot, zero))
          let cond_block = b.add_block(b.fresh_label("数组字面量条件"))
          let body_block = b.add_block(b.fresh_label("数组字面量体"))
          let step_block = b.add_block(b.fresh_label("数组字面量步"))
          let exit_block = b.add_block(b.fresh_label("数组字面量出"))
          b.emit(instr_jump(cond_block, []))
          b.set_block(cond_block)
          let idx = b.new_value(ty_i64())
          b.emit(instr_slot_read(idx, idx_slot))
          let cond = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
          b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
          b.set_block(body_block)
          let item = b.new_value(elem)
          match buft {
            @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_get(item, bufv, idx))
            @ir.TArray(_) => b.emit(instr_array_get(item, bufv, idx))
            _ => {
              // 缓冲值为原始指针（如由运行库新建）：`buf` 字段语义是定长数组，按定长数组取元素。
              let buf_arr = lower_coerce(
                self, b, bufv, buft, @ir.TFixedArray(elem, 0), meta,
              )
              b.emit(instr_fixed_array_get(item, buf_arr, idx))
            }
          }
          b.emit(instr_array_set(out, idx, item))
          b.emit(instr_jump(step_block, []))
          b.set_block(step_block)
          let one = self.int_const(b, ty_i64(), 1L)
          let next = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
          b.emit(instr_slot_write(idx_slot, next))
          b.emit(instr_jump(cond_block, []))
          b.set_block(exit_block)
          return (out, @ir.TArray(elem))
        }
        _ => ()
      }
    }
    _ => ()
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
  if type_id < 0 && base_name.length() == 0 {
    match self.checked_type_of(meta) {
      Some(@ir.TStruct(found)) => {
        type_id = found
        base_name = match self.specialized_type_base.get(found) {
          Some(base) => base
          None => self.layout_type_name(found)
        }
      }
      _ => ()
    }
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
