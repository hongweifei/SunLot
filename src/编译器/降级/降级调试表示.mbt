///|
/// 降级调试表示：Repr 节点构造与错误值到 Repr 的转换。

///|
/// 构造文本常量值。
fn LowerCtx::repr_text_constant(
  self : LowerCtx,
  b : FuncBuilder,
  text : String,
) -> @ir.ValueId {
  let index = self.module.add_constant(@ir.CText(text))
  let value = b.new_value(@ir.TText)
  b.emit(instr_const_text(value, index))
  value
}

///|
/// 构造 Repr 的 Literal 节点。
fn LowerCtx::make_repr_literal(self : LowerCtx, b : FuncBuilder, text : @ir.ValueId, repr_ty : Ty, repr_id : @ir.TypeId) -> @ir.ValueId {
  let tag = match self.ctor_tag.get("Literal") {
    Some(found) => found
    None => 0
  }
  let result = b.new_value(repr_ty)
  b.emit(instr_enum_new(result, repr_id, tag, [text]))
  result
}

///|
/// 构造带标签参数数组，用于 Repr::Enum。
fn LowerCtx::make_repr_ctor_args(
  self : LowerCtx,
  b : FuncBuilder,
  items : Array[(String?, @ir.ValueId)],
  repr_ty : Ty,
  repr_id : @ir.TypeId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let array_ty = @ir.TArray(repr_ty)
  let len = self.int_const(b, ty_i64(), items.length().to_int64())
  let array = b.new_value(array_ty)
  b.emit(instr_array_new(array, len))
  let labeled_tag = match self.ctor_tag.get("EnumLabeledArg") {
    Some(found) => found
    None => {
      self.report(meta, "错误分解需要 Repr::EnumLabeledArg 构造子。")
      0
    }
  }
  for i in 0..<items.length() {
    let (label, repr_val) = items[i]
    let elem = match label {
      Some(name) => {
        let text = self.repr_text_constant(b, name)
        let tagged = b.new_value(repr_ty)
        b.emit(instr_enum_new(tagged, repr_id, labeled_tag, [text, repr_val]))
        tagged
      }
      None => repr_val
    }
    let index = self.int_const(b, ty_i64(), i.to_int64())
    b.emit(instr_array_set(array, index, elem))
  }
  array
}

///|
/// 构造 Repr 的 Enum 节点。
fn LowerCtx::make_repr_enum_node(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  items : Array[(String?, @ir.ValueId)],
  repr_ty : Ty,
  repr_id : @ir.TypeId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let tag = match self.ctor_tag.get("Enum") {
    Some(found) => found
    None => 0
  }
  let name_val = self.repr_text_constant(b, name)
  let args = self.make_repr_ctor_args(b, items, repr_ty, repr_id, meta)
  let result = b.new_value(repr_ty)
  b.emit(instr_enum_new(result, repr_id, tag, [name_val, args]))
  result
}

///|
/// 对错误载荷值调用 Debug 特质生成 Repr；缺少实现时报告精确诊断并中止降级。
fn LowerCtx::debug_repr_of_payload(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  repr_ty : Ty,
  repr_id : @ir.TypeId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let result : (@ir.ValueId, Ty)? = self.lower_trait_dispatch_core(
    b, [], value, value_ty, "to_repr", [], [], [], meta, None,
  )
  match result {
    Some((repr_val, _)) => repr_val
    None => {
      self.report(
        meta,
        "错误载荷类型“" + ty_name(value_ty) + "”缺少 Debug 实现，无法生成 Repr。",
      )
      lower_default_value(self, b, repr_ty, meta)
    }
  }
}

///|
/// 把错误值转换为 Repr，供 %error.to_repr 原语使用。
fn LowerCtx::lower_error_to_repr(
  self : LowerCtx,
  b : FuncBuilder,
  error_value : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let repr_id = match self.enum_ids.get("Repr") {
    Some(found) => found
    None => {
      self.report(meta, "错误分解需要 Repr 类型。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  let repr_ty = @ir.TEnum(repr_id)
  let slot = b.add_slot(self.fresh("错误表示"), repr_ty, true, false)
  let message = b.new_value(@ir.TText)
  b.emit(instr_error_message(message, error_value))
  let default_repr = self.make_repr_literal(b, message, repr_ty, repr_id)
  b.emit(instr_slot_write(slot, default_repr))
  let merge = b.add_block(b.fresh_label("错误表示合"))
  let seen_owners : Map[String, Bool] = Map([])
  let error_owner_keys : Array[String] = []
  for key in self.error_ids.keys() {
    error_owner_keys.push(key)
  }
  for key in error_owner_keys {
    let owner = match self.error_ids.get(key) {
      Some(found) => found
      None => continue
    }
    let owner_name = self.error_owner_name(owner)
    if seen_owners.get(owner_name) is Some(_) {
      continue
    }
    seen_owners[owner_name] = true
    let variants = match self.enum_variants.get(owner_name) {
      Some(list) => list
      None => match self.enum_variants.get(last_type_name_segment(owner_name)) {
        Some(list) => list
        None => []
      }
    }
    if variants.length() == 0 {
      continue
    }
    let id_val = b.new_value(ty_i64())
    b.emit(instr_error_type_id(id_val, error_value))
    for tag in 0..<variants.length() {
      let variant_name = variants[tag]
      let code = self.error_variant_code(owner, tag)
      let expected_id = self.int_const(b, ty_i64(), code.to_int64())
      let cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, cond, id_val, expected_id))
      let match_block = b.add_block(b.fresh_label("错误分支"))
      let next_block = b.add_block(b.fresh_label("错误下支"))
      b.emit(instr_cond_jump(cond, match_block, [], next_block, []))
      b.set_block(match_block)
      let payload_types = self.enum_payload_types_for(owner, variant_name)
      let field_names = match self.ctor_fields.get(variant_name) {
        Some(found) => found
        None => []
      }
      let literal_items : Array[(String?, @ir.ValueId)] = []
      if payload_types.length() == 1 {
        let payload_ty = payload_types[0]
        let payload = b.new_value(payload_ty)
        b.emit(instr_error_payload(payload, error_value))
        let repr_val = self.debug_repr_of_payload(
          b, payload, payload_ty, repr_ty, repr_id, meta,
        )
        let label : String? = if field_names.length() > 0 {
          Some(field_names[0])
        } else {
          None
        }
        literal_items.push((label, repr_val))
      } else if payload_types.length() > 1 {
        let tuple_ty = @ir.TTuple(payload_types)
        let payload = b.new_value(tuple_ty)
        b.emit(instr_error_payload(payload, error_value))
        for i in 0..<payload_types.length() {
          let field_ty = payload_types[i]
          let field = b.new_value(field_ty)
          b.emit(instr_tuple_get(field, payload, i))
          let repr_val = self.debug_repr_of_payload(
            b, field, field_ty, repr_ty, repr_id, meta,
          )
          let label : String? = if i < field_names.length() {
            Some(field_names[i])
          } else {
            None
          }
          literal_items.push((label, repr_val))
        }
      }
      let built = self.make_repr_enum_node(
        b, variant_name, literal_items, repr_ty, repr_id, meta,
      )
      b.emit(instr_slot_write(slot, built))
      b.emit(instr_jump(merge, []))
      b.set_block(next_block)
    }
  }
  if !b.current_terminated() {
    b.emit(instr_jump(merge, []))
  }
  b.set_block(merge)
  let out = b.new_value(repr_ty)
  b.emit(instr_slot_read(out, slot))
  (out, repr_ty)
}

///|
/// 取得或建立 core/debug 的 Repr 枚举布局。
fn LowerCtx::ensure_repr_layout(self : LowerCtx) -> @ir.TypeId {
  match self.enum_ids.get("Repr") {
    Some(id) => return id
    None => ()
  }
  let base = "moonbitlang/core/debug::Repr"
  if self.imported_types.get(base) is Some(_) {
    return self.ensure_imported_layout(base, [])
  }
  match self.specialized_enums.get(base) {
    Some(id) => return id
    None => ()
  }
  let id = @ir.TypeId::from_int(self.module.types.length())
  self.enum_ids[base] = id
  self.specialized_enums[base] = id
  let repr_ty = @ir.TEnum(id)
  let arr_repr = @ir.TArray(repr_ty)
  let names = [
    "UnitLit", "Integer", "DoubleLit", "FloatLit", "BoolLit", "CharLit",
    "StringLit", "Tuple", "Array", "Record", "Enum", "Map", "RecordField",
    "EnumLabeledArg", "Opaque", "Literal", "MapEntry", "Omitted",
  ]
  let payloads : Array[Array[Ty]] = [
    [], [@ir.TText], [ty_f64()], [@ir.TFloat(@ir.F32)], [@ir.TBool],
    [@ir.TChar], [@ir.TText], [arr_repr], [arr_repr], [arr_repr],
    [@ir.TText, arr_repr], [arr_repr], [@ir.TText, repr_ty],
    [@ir.TText, repr_ty], [@ir.TText, repr_ty], [@ir.TText],
    [repr_ty, repr_ty], [],
  ]
  let cases : Array[EnumCaseDesc] = []
  let variants : Array[String] = []
  for i in 0..<names.length() {
    variants.push(names[i])
    cases.push({ name: names[i], tag: i, payload: payloads[i] })
    self.ctor_owner[names[i]] = id
    self.ctor_tag[names[i]] = i
    self.enum_payload_types[names[i]] = payloads[i]
    self.ctor_fields[names[i]] = []
  }
  self.enum_variants[base] = variants
  ignore(self.module.add_type(
    enum_type_desc(self.module.layout, id, base, cases, "moonbitlang/core/debug"),
  ))
  id
}

///|
/// 构造 Repr 枚举节点。
fn LowerCtx::emit_repr_node(
  self : LowerCtx,
  b : FuncBuilder,
  repr_id : @ir.TypeId,
  variant : String,
  args : Array[@ir.ValueId],
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let repr_ty = @ir.TEnum(repr_id)
  let tag = match self.ctor_tag.get(variant) {
    Some(found) => found
    None => {
      self.report(meta, "Repr 缺少构造子“" + variant + "”。")
      0
    }
  }
  let result = b.new_value(repr_ty)
  b.emit(instr_enum_new(result, repr_id, tag, args))
  result
}

///|
/// 为派生 Debug 把字段值转换为 Repr。
fn LowerCtx::derive_debug_repr_value(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  repr_id : @ir.TypeId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match value_ty {
    @ir.TUnit => self.emit_repr_node(b, repr_id, "UnitLit", [], meta)
    @ir.TBool => self.emit_repr_node(b, repr_id, "BoolLit", [value], meta)
    @ir.TChar => self.emit_repr_node(b, repr_id, "CharLit", [value], meta)
    @ir.TFloat(@ir.F64) =>
      self.emit_repr_node(b, repr_id, "DoubleLit", [value], meta)
    @ir.TFloat(@ir.F32) =>
      self.emit_repr_node(b, repr_id, "FloatLit", [value], meta)
    @ir.TText => self.emit_repr_node(b, repr_id, "StringLit", [value], meta)
    @ir.TInt(@ir.I8, @ir.Unsigned) => {
      let hex = self.runtime_call(b, "运行库_字节转十六进制", [value], @ir.TText, meta)
      let prefix_idx = self.module.add_constant(@ir.CText("0x"))
      let prefix = b.new_value(@ir.TText)
      b.emit(instr_const_text(prefix, prefix_idx))
      let text = b.new_value(@ir.TText)
      b.emit(instr_text_concat(text, prefix, hex))
      self.emit_repr_node(b, repr_id, "Literal", [text], meta)
    }
    @ir.TInt(_, _) => {
      let text = self.to_text(b, value, value_ty, meta)
      self.emit_repr_node(b, repr_id, "Integer", [text], meta)
    }
    _ => match self.lower_trait_dispatch_core(
      b, [], value, value_ty, "to_repr", [], [], [], meta, None,
    ) {
      Some((repr_val, _)) => repr_val
      None => {
        self.report(
          meta,
          "派生 Debug 需要类型“" + ty_name(value_ty) + "”实现 Debug 特质。",
        )
        self.emit_repr_node(b, repr_id, "Omitted", [], meta)
      }
    }
  }
}

///|
/// 构造带字段标签的 Record 或枚举参数数组。
fn LowerCtx::derive_debug_fields_array(
  self : LowerCtx,
  b : FuncBuilder,
  values : Array[@ir.ValueId],
  repr_id : @ir.TypeId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let repr_ty = @ir.TEnum(repr_id)
  let arr_ty = @ir.TArray(repr_ty)
  let len = self.int_const(b, ty_i64(), values.length().to_int64())
  let arr = b.new_value(arr_ty)
  b.emit(instr_array_new(arr, len))
  for i in 0..<values.length() {
    let idx = self.int_const(b, ty_i64(), i.to_int64())
    b.emit(instr_array_set(arr, idx, values[i]))
  }
  arr
}

///|
/// 为派生 Debug 生成 Repr 构造。
fn LowerCtx::lower_derive_debug_body(
  self : LowerCtx,
  b : FuncBuilder,
  self_val : @ir.ValueId,
  self_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let repr_id = self.ensure_repr_layout()
  let repr_ty = @ir.TEnum(repr_id)
  match self_ty {
    @ir.TStruct(id) => {
      let full = self.struct_name_of(id)
      let base_name = match self.specialized_type_base.get(id) {
        Some(base) => last_type_name_segment(base)
        None => last_type_name_segment(full)
      }
      let fields = match self.struct_fields.get(full) {
        Some(found) => found
        None => []
      }
      let ftys = match self.struct_field_types.get(full) {
        Some(found) => found
        None => []
      }
      let mut tuple_like = fields.length() > 0
      for name in fields {
        let mut all_digits = name.length() > 0
        for ch in name {
          if ch < '0' || ch > '9' {
            all_digits = false
          }
        }
        if !all_digits {
          tuple_like = false
        }
      }
      let repr_fields : Array[@ir.ValueId] = []
      for i in 0..<fields.length() {
        let fty = if i < ftys.length() { ftys[i] } else { @ir.TRawPtr }
        let fval = b.new_value(fty)
        b.emit(instr_struct_get(fval, self_val, i))
        let repr_val = self.derive_debug_repr_value(b, fval, fty, repr_id, meta)
        if tuple_like {
          repr_fields.push(repr_val)
        } else {
          let name_val = self.repr_text_constant(b, fields[i])
          let field_node = self.emit_repr_node(
            b, repr_id, "RecordField", [name_val, repr_val], meta,
          )
          repr_fields.push(field_node)
        }
      }
      let arr = self.derive_debug_fields_array(b, repr_fields, repr_id, meta)
      if tuple_like {
        let name_val = self.repr_text_constant(b, base_name)
        self.emit_repr_node(b, repr_id, "Enum", [name_val, arr], meta)
      } else {
        self.emit_repr_node(b, repr_id, "Record", [arr], meta)
      }
    }
    @ir.TEnum(id) => {
      let full = self.enum_name_of(id)
      let variants = match self.enum_variants.get(full) {
        Some(found) => found
        None => []
      }
      let slot = b.add_slot(self.fresh("派生表示"), repr_ty, true, false)
      let tag_val = b.new_value(ty_i32())
      b.emit(instr_enum_tag(tag_val, self_val))
      let merge = b.add_block(b.fresh_label("派生表示合"))
      for i in 0..<variants.length() {
        let tag_const = self.int_const(b, ty_i32(), i.to_int64())
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, cond, tag_val, tag_const))
        let arm = b.add_block(b.fresh_label("派生表示臂"))
        let next = b.add_block(b.fresh_label("派生表示下"))
        b.emit(instr_cond_jump(cond, arm, [], next, []))
        b.set_block(arm)
        let variant = variants[i]
        let payload_types = self.enum_payload_types_for(id, variant)
        let field_names = match self.ctor_fields.get(variant) {
          Some(found) => found
          None => []
        }
        let items : Array[@ir.ValueId] = []
        for j in 0..<payload_types.length() {
          let pty = payload_types[j]
          let pval = b.new_value(pty)
          b.emit(instr_enum_payload(pval, self_val, j))
          let repr_val = self.derive_debug_repr_value(b, pval, pty, repr_id, meta)
          if j < field_names.length() {
            let label = self.repr_text_constant(b, field_names[j])
            let labeled = self.emit_repr_node(
              b, repr_id, "EnumLabeledArg", [label, repr_val], meta,
            )
            items.push(labeled)
          } else {
            items.push(repr_val)
          }
        }
        let arr = self.derive_debug_fields_array(b, items, repr_id, meta)
        let name_val = self.repr_text_constant(b, variant)
        let node = self.emit_repr_node(b, repr_id, "Enum", [name_val, arr], meta)
        b.emit(instr_slot_write(slot, node))
        b.emit(instr_jump(merge, []))
        b.set_block(next)
      }
      if !b.current_terminated() {
        let name_val = self.repr_text_constant(b, "Omitted")
        let node = self.emit_repr_node(b, repr_id, "Omitted", [], meta)
        let _ = name_val
        b.emit(instr_slot_write(slot, node))
        b.emit(instr_jump(merge, []))
      }
      b.set_block(merge)
      let out = b.new_value(repr_ty)
      b.emit(instr_slot_read(out, slot))
      out
    }
    @ir.TError(Some(id)) => {
      // 命名错误类型与带载荷枚举同构：构造子名加载荷列表。
      let full = self.error_owner_name(id)
      let variants = match self.enum_variants.get(full) {
        Some(found) => found
        None => []
      }
      let ctor_name = if variants.length() == 1 {
        variants[0]
      } else {
        last_type_name_segment(full)
      }
      let payload_tys = match self.enum_payload_types_by_owner.get(
        full + "::" + ctor_name,
      ) {
        Some(found) => found
        None => match self.specialized_enum_payload_types.get(
          full + "::" + ctor_name,
        ) {
          Some(found) => found
          None => match self.enum_payload_types.get(ctor_name) {
            Some(found) => found
            None => []
          }
        }
      }
      let items : Array[@ir.ValueId] = []
      if payload_tys.length() == 1 {
        let pty = payload_tys[0]
        let pval = b.new_value(pty)
        b.emit(instr_error_payload(pval, self_val))
        items.push(self.derive_debug_repr_value(b, pval, pty, repr_id, meta))
      } else if payload_tys.length() > 1 {
        let tuple_ty = @ir.TTuple(payload_tys)
        let tuple = b.new_value(tuple_ty)
        b.emit(instr_error_payload(tuple, self_val))
        for i in 0..<payload_tys.length() {
          let pty = payload_tys[i]
          let elem = b.new_value(pty)
          b.emit(instr_tuple_get(elem, tuple, i))
          items.push(self.derive_debug_repr_value(b, elem, pty, repr_id, meta))
        }
      }
      let arr = self.derive_debug_fields_array(b, items, repr_id, meta)
      let name_val = self.repr_text_constant(b, ctor_name)
      self.emit_repr_node(b, repr_id, "Enum", [name_val, arr], meta)
    }
    _ => {
      self.report(meta, "派生 Debug 不支持目标类型“" + ty_name(self_ty) + "”。")
      self.emit_repr_node(b, repr_id, "Omitted", [], meta)
    }
  }
}
