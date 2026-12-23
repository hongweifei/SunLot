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
/// 对错误载荷值调用 Debug 特质生成 Repr，缺少实现时返回文本字面量。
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
    b, [], value, value_ty, "to_repr", [], [], meta, None,
  )
  match result {
    Some((repr_val, _)) => repr_val
    None => {
      let text = self.repr_text_constant(b, "<错误载荷>")
      self.make_repr_literal(b, text, repr_ty, repr_id)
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
