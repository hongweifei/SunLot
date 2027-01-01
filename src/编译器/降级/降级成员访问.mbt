///|
/// 降级成员访问：链接方法、字符串构建器、字段/枚举成员与下标访问。

fn LowerCtx::linked_method_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  method_name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  match receiver {
    _ => {
      let rv_ty = b.value_ty(receiver)
      match self.generic_type_origin(rv_ty) {
        Some((base, _)) => {
          let type_name = base_type_name(base)
          let key = base_package_of(base) + "::#impl:" + type_name + "::" +
            method_name
          let mut found_key : String? = if self.linked_signatures.get(key) is Some(_) {
            Some(key)
          } else {
            None
          }
          if found_key is None {
            let plain = base_package_of(base) + "::" + type_name + "::" + method_name
            if self.linked_signatures.get(plain) is Some(_) {
              found_key = Some(plain)
            }
          }
          match found_key.map(k => self.linked_signatures.get(k)) {
            Some(Some(decl)) => {
              let use_key = found_key.unwrap()
              let temp_name = self.fresh("方法接收者")
              let temp_slot = b.add_slot(temp_name, rv_ty, true, false)
              b.emit(instr_slot_write(temp_slot, receiver))
              let synthetic_args : Array[@sem.Expr] = [{
                kind: @sem.ExprKind::Var(temp_name),
                meta,
              }]
              for arg in call.args {
                synthetic_args.push(arg)
              }
              let synthetic_labels : Array[String?] = [None]
              for label in call.arg_labels {
                synthetic_labels.push(label)
              }
              let synthetic_call : @sem.CallExpr = {
                callee: { kind: @sem.ExprKind::Var(temp_name), meta },
                args: synthetic_args,
                arg_labels: synthetic_labels,
                arg_optionals: [],
                style: @sem.CallStyle::Direct,
                type_args: [],
                meta,
              }
              let temp_env = env.copy()
              temp_env.push({
                name: temp_name,
                slot: temp_slot,
                ty: rv_ty,
                mutable: true,
              })
              let result = self.lower_linked_call(
                b, temp_env, use_key, decl, synthetic_call, meta,
              )
              return Some(result)
            }
            _ => return None
          }
        }
        None => return None
      }
    }
  }
}

fn base_type_name(base : String) -> String {
  let chars = base.to_array()
  let mut cut = chars.length()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  String::from_array(chars[(cut + 2):chars.length()])
}

fn base_package_of(base : String) -> String {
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

fn LowerCtx::is_string_builder_ty(self : LowerCtx, ty : Ty) -> Bool {
  match ty {
    @ir.TStruct(id) => id == self.string_builder_layout
    _ => false
  }
}

fn LowerCtx::lower_string_builder_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  if !self.is_string_builder_ty(b.value_ty(receiver)) {
    return None
  }
  match name {
    "to_string" => {
      let text = b.new_value(@ir.TText)
      b.emit(instr_struct_get(text, receiver, 0))
      Some((text, @ir.TText))
    }
    "is_empty" => {
      let text = b.new_value(@ir.TText)
      b.emit(instr_struct_get(text, receiver, 0))
      let idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, idx))
      let result = self.runtime_call(
        b, "运行库_文本相等", [text, empty], @ir.TBool, meta,
      )
      Some((result, @ir.TBool))
    }
    "reset" => {
      let idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, idx))
      b.emit(instr_struct_set(receiver, 0, empty))
      Some((-1, @ir.TUnit))
    }
    "write_char" => if call.args.length() > 0 {
      let (ch, _) = self.lower_expr(b, env, call.args[0], Some(@ir.TChar))
      let piece = self.runtime_call(
        b, "运行库_字符转文本", [ch], @ir.TText, meta,
      )
      let current = b.new_value(@ir.TText)
      b.emit(instr_struct_get(current, receiver, 0))
      let next = b.new_value(@ir.TText)
      b.emit(instr_text_concat(next, current, piece))
      b.emit(instr_struct_set(receiver, 0, next))
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_string_interpolation" | "write" | "write_object" => if call.args.length() > 0 {
      // `x <+ "{v}"` 与 `logger.write_object(v)`：把实参按 Show 语义写入接收者。
      let (piece, piece_ty) = self.lower_expr(b, env, call.args[0], None)
      let text = self.to_text(b, piece, piece_ty, meta)
      let current = b.new_value(@ir.TText)
      b.emit(instr_struct_get(current, receiver, 0))
      let next = b.new_value(@ir.TText)
      b.emit(instr_text_concat(next, current, text))
      b.emit(instr_struct_set(receiver, 0, next))
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_string" | "write_view" | "write_stringview" => if call.args.length() > 0 {
      // `write_string`/`write_view` 的实参可能是文本视图；文本连接前统一物化。
      let (raw_piece, raw_ty) = self.lower_expr(b, env, call.args[0], None)
      let piece = self.to_text(b, raw_piece, raw_ty, meta)
      let current = b.new_value(@ir.TText)
      b.emit(instr_struct_get(current, receiver, 0))
      let next = b.new_value(@ir.TText)
      b.emit(instr_text_concat(next, current, piece))
      b.emit(instr_struct_set(receiver, 0, next))
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_substring" => if call.args.length() >= 3 {
      // `buf.write_substring(data, start, len)`：取 `data[start:start+len]` 再连接。
      let (data, data_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
      let text = lower_coerce(self, b, data, data_ty, @ir.TText, meta)
      let (start_v, start_ty) = self.lower_expr(b, env, call.args[1], Some(ty_i32()))
      let start64 = lower_coerce(self, b, start_v, start_ty, ty_i64(), meta)
      let (len_v, len_ty) = self.lower_expr(b, env, call.args[2], Some(ty_i32()))
      let len64 = lower_coerce(self, b, len_v, len_ty, ty_i64(), meta)
      let raw = self.runtime_call(
        b, "运行库_文本切片", [text, start64, len64], @ir.TRawPtr, meta,
      )
      let piece = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TText, meta)
      let current = b.new_value(@ir.TText)
      b.emit(instr_struct_get(current, receiver, 0))
      let next = b.new_value(@ir.TText)
      b.emit(instr_text_concat(next, current, piece))
      b.emit(instr_struct_set(receiver, 0, next))
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    _ => None
  }
}

///|
/// 把一段文本写入 Logger 接收者；当前支持的接收者为 StringBuilder 布局。
fn LowerCtx::write_text_to_logger(
  self : LowerCtx,
  b : FuncBuilder,
  sink : @ir.ValueId,
  text : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> Unit {
  let sink_ty = b.value_ty(sink)
  if self.is_string_builder_ty(sink_ty) {
    let current = b.new_value(@ir.TText)
    b.emit(instr_struct_get(current, sink, 0))
    let next = b.new_value(@ir.TText)
    b.emit(instr_text_concat(next, current, text))
    b.emit(instr_struct_set(sink, 0, next))
  } else {
    self.report(
      meta, "模板写入的接收者类型“" + ty_name(sink_ty) + "”尚未支持。",
    )
  }
}

fn LowerCtx::raw_field_load(
  self : LowerCtx,
  b : FuncBuilder,
  object : @ir.ValueId,
  object_ty : Ty,
  offset : Int,
  result_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let ptr = lower_coerce(self, b, object, object_ty, @ir.TRawPtr, meta)
  let off = self.int_const(b, ty_i64(), offset.to_int64())
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(instr_ptr_offset(addr, ptr, off))
  let r = b.new_value(result_ty)
  b.emit(instr_mem_load(r, addr, @ir.W64, true))
  r
}

fn LowerCtx::enum_variant_names(self : LowerCtx, id : @ir.TypeId) -> Array[String] {
  let enum_name = self.enum_name_of(id)
  match self.enum_variants.get(enum_name) {
    Some(names) => names
    None => match self.enum_variants.get(self.layout_type_name(id)) {
      Some(names) => names
      None => match self.enum_variants.get(last_type_name_segment(enum_name)) {
        Some(names) => names
        None => []
      }
    }
  }
}

fn LowerCtx::enum_payload_field(
  self : LowerCtx,
  id : @ir.TypeId,
  field : String,
) -> (Int, Ty) {
  for variant in self.enum_variant_names(id) {
    let fields = self.variant_fields_for(id, variant)
    for i in 0..<fields.length() {
      if fields[i] == field {
        let payload_types = self.enum_payload_types_for(id, variant)
        let ty = if i < payload_types.length() {
          payload_types[i]
        } else {
          @ir.TRawPtr
        }
        return (i, ty)
      }
    }
  }
  (-1, @ir.TRawPtr)
}

fn LowerCtx::lower_enum_name(
  self : LowerCtx,
  b : FuncBuilder,
  id : @ir.TypeId,
  obj : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let names = self.enum_variant_names(id)
  let slot = b.add_slot(self.fresh("枚举名"), @ir.TText, true, false)
  let empty_index = self.module.add_constant(@ir.CText(""))
  let empty = b.new_value(@ir.TText)
  b.emit(instr_const_text(empty, empty_index))
  b.emit(instr_slot_write(slot, empty))
  let tag = b.new_value(ty_i32())
  b.emit(instr_enum_tag(tag, obj))
  let merge = b.add_block(b.fresh_label("枚举名合"))
  for i in 0..<names.length() {
    let idx_val = self.int_const(b, ty_i32(), i.to_int64())
    let cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, cond, tag, idx_val))
    let arm = b.add_block(b.fresh_label("枚举名臂"))
    let next = b.add_block(b.fresh_label("枚举名下"))
    b.emit(instr_cond_jump(cond, arm, [], next, []))
    b.set_block(arm)
    let text_index = self.module.add_constant(@ir.CText(names[i]))
    let text = b.new_value(@ir.TText)
    b.emit(instr_const_text(text, text_index))
    b.emit(instr_slot_write(slot, text))
    b.emit(instr_jump(merge, []))
    b.set_block(next)
  }
  if !b.current_terminated() {
    b.emit(instr_jump(merge, []))
  }
  b.set_block(merge)
  let out = b.new_value(@ir.TText)
  b.emit(instr_slot_read(out, slot))
  let _ = meta
  (out, @ir.TText)
}

///|
/// 通过外部取值链接项读取外部源码包的全局值。
fn LowerCtx::lower_linked_value(
  self : LowerCtx,
  b : FuncBuilder,
  key : String,
  decl : @sem.LinkedValueSignature,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let value_ty = self.semantic_ty_to_ir(decl.ty)
  let sig = match self.linked_value_stubs.get(key) {
    Some(found) => found
    None => {
      let name = "__外部取值:" + key
      let stub_builder = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
      stub_builder.set_return_type(value_ty)
      let default_value = lower_default_value(self, stub_builder, value_ty, meta)
      if ty_equal(value_ty, @ir.TUnit) {
        stub_builder.emit(instr_return_unit())
      } else {
        stub_builder.emit(instr_return(default_value))
      }
      let index = self.module.add_function(stub_builder.finish())
      let found : LowerSig = {
        name,
        index,
        params: [],
        ret: value_ty,
        fallible: false,
        errors: [],
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: [],
      }
      self.linked_value_stubs[key] = found
      found
    }
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) {
    @ir.ValueId::from_int(-1)
  } else {
    b.new_value(sig.ret)
  }
  b.emit(instr_call(sig.index, [], result))
  (result, sig.ret)
}

///|
/// 判断包限定成员是否为常量值：跨包链接值表中存在同名项即为值。
fn LowerCtx::package_member_is_value(
  self : LowerCtx,
  alias : String,
  name : String,
) -> Bool {
  match self.resolve_package_target(alias) {
    Some(target) => {
      let actual = self.resolve_package_member(alias, name)
      self.linked_values.get(target + "::" + actual) is Some(_)
    }
    None => false
  }
}

///|
/// 把纯十进制数字的成员名解析成元组下标；含非数字字符时返回无值。
fn decimal_member_index(name : String) -> Int? {
  let chars = name.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut value = 0
  for i in 0..<chars.length() {
    let code = chars[i].to_int()
    if code < 48 || code > 57 {
      return None
    }
    value = value * 10 + (code - 48)
  }
  Some(value)
}

fn LowerCtx::lower_member(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  member : @sem.MemberExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  match member.object.kind {
    @sem.ExprKind::PackageRef(alias) => {
      match self.resolve_package_target(alias) {
        Some(target) => {
          let actual = self.resolve_package_member(alias, member.member_name)
          let key = target + "::" + actual
          match self.linked_values.get(key) {
            Some(decl) => return self.lower_linked_value(b, key, decl, meta)
            None => ()
          }
          match self.find_imported_enum_variant(target, actual) {
            Some((base, decl, variant_index)) => {
              let variant = decl.variants[variant_index]
              match variant.payload {
                @sem.EnumPayload::Unit => ()
                _ => {
                  self.report(
                    meta,
                    "导入枚举构造子“" + actual + "”带载荷，需要以调用形式构造。",
                  )
                  return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
                }
              }
              let (r, rty) = self.lower_imported_variant_construct(
                b, env, base, decl, variant_index, [], [], meta, None,
              )
              return (r, rty)
            }
            None => ()
          }
          let func_ty : Ty? = match expected {
            Some(@ir.TFunc(_, _, _) as found) => Some(found)
            _ => match self.checked_type_of(meta) {
              Some(@ir.TFunc(_, _, _) as found) => Some(found)
              _ => None
            }
          }
          match func_ty {
            Some(found_ty) => match self.resolve_package_function_value_target(
              alias, member.member_name, found_ty, meta,
            ) {
              Some(found_target) => return self.lower_function_value_target(
                b, found_target, found_ty, meta,
              )
              None => ()
            }
            None => ()
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  match member.object.kind {
    @sem.ExprKind::Var(type_name) =>
      match self.enum_ids.get(type_name) {
        Some(owner) => match self.ctor_owner.get(member.member_name) {
          Some(ctor_owner) => if ctor_owner == owner {
            let tag = self.enum_case_tag(member.member_name)
            if self.is_error_owner(owner) {
              let message = b.new_value(@ir.TText)
              let msg_index = self.module.add_constant(
                @ir.CText(member.member_name),
              )
              b.emit(instr_const_text(message, msg_index))
              let payload = self.int_const(b, ty_i64(), 0L)
              let type_id = @ir.TypeId::from_int(
                self.error_variant_code(owner, tag),
              )
              let code_text = b.new_value(@ir.TText)
              b.emit(instr_const_text(code_text, msg_index))
              let rty = @ir.TError(Some(owner))
              let r = b.new_value(rty)
              b.emit(instr_error_new(r, type_id, code_text, message, payload))
              return (r, rty)
            }
            let rty = @ir.TEnum(owner)
            let r = b.new_value(rty)
            b.emit(instr_enum_new(r, owner, tag, []))
            return (r, rty)
          }
          None => ()
        }
        None => ()
      }
    _ => ()
  }
  let (obj, obj_ty) = self.lower_expr(b, env, member.object, None)
  let name = member.member_name
  // 元组的数字成员（如 `pair.0`）按元组下标取值，越界时报告。
  match decimal_member_index(name) {
    Some(field_index) => match obj_ty {
      @ir.TTuple(elements) => {
        if field_index < 0 || field_index >= elements.length() {
          self.report(meta, "元组字段下标超出范围。")
          return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
        }
        let field_ty = elements[field_index]
        let r = b.new_value(field_ty)
        b.emit(instr_tuple_get(r, obj, field_index))
        return (r, field_ty)
      }
      _ => ()
    }
    None => ()
  }
  if name == "length" || name == "长度" {
    match obj_ty {
      @ir.TText => {
        let r = b.new_value(ty_i32())
        b.emit(instr_text_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TBytes => {
        let r = b.new_value(ty_i32())
        b.emit(instr_bytes_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TStringView => {
        let r = self.runtime_call(b, "运行库_文本视图长度", [obj], ty_i32(), meta)
        return (r, ty_i32())
      }
      @ir.TBytesView => {
        let r = self.runtime_call(b, "运行库_字节视图长度", [obj], ty_i32(), meta)
        return (r, ty_i32())
      }
      @ir.TArrayView(_, _) => {
        let r = self.runtime_call(b, "运行库_数组视图长度", [obj], ty_i32(), meta)
        return (r, ty_i32())
      }
      @ir.TArray(_) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_array_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TFixedArray(_, _) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_fixed_array_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TTuple(_) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_tuple_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TMap(_, _) => {
        let r = b.new_value(ty_i32())
        b.emit(instr_map_len(r, obj))
        return (r, ty_i32())
      }
      @ir.TAny => {
        self.emit_position(b, meta)
        let r = self.runtime_call(
          b, "运行库_动态长度", [self.any_raw(b, obj)], ty_i32(), meta,
        )
        return (r, ty_i32())
      }
      _ => ()
    }
  }
  let layout = self.module.layout
  let is_view = match obj_ty {
    @ir.TStringView | @ir.TBytesView | @ir.TArrayView(_, _) => true
    _ => false
  }
  if is_view && (name == "start" || name == "end") {
    let offset = if name == "start" {
      layout.view_start_offset()
    } else {
      layout.view_end_offset()
    }
    let r = self.raw_field_load(b, obj, obj_ty, offset, ty_i64(), meta)
    return (r, ty_i64())
  }
  if is_view && (name == "str" || name == "text") {
    let r = self.raw_field_load(
      b, obj, obj_ty, layout.view_source_offset(), @ir.TRawPtr, meta,
    )
    let out = b.new_value(@ir.TText)
    b.emit(instr_convert(@ir.PtrToRef, out, r))
    return (out, @ir.TText)
  }
  if is_view && name == "bytes" {
    let r = self.raw_field_load(
      b, obj, obj_ty, layout.view_source_offset(), @ir.TRawPtr, meta,
    )
    let out = b.new_value(@ir.TBytes)
    b.emit(instr_convert(@ir.PtrToRef, out, r))
    return (out, @ir.TBytes)
  }
  if is_view && name == "buf" {
    let r = self.raw_field_load(
      b, obj, obj_ty, layout.view_source_offset(), @ir.TRawPtr, meta,
    )
    let source_ty = match obj_ty {
      @ir.TArrayView(elem, _) => @ir.TArray(elem)
      _ => @ir.TRawPtr
    }
    let out = b.new_value(source_ty)
    b.emit(instr_convert(@ir.PtrToRef, out, r))
    return (out, source_ty)
  }
  match obj_ty {
    @ir.TRefCell(inner) => {
      if name == "val" {
        let r = b.new_value(inner)
        b.emit(instr_ref_cell_get(r, obj))
        return (r, inner)
      }
      self.report(meta, "引用单元没有字段“" + name + "”。")
      let result_ty = match self.checked_type_of(meta) { Some(t) => t; None => @ir.TRawPtr }
      return (lower_default_value(self, b, result_ty, meta), result_ty)
    }
    @ir.TEnum(id) => {
      if name == "枚举名" {
        return self.lower_enum_name(b, id, obj, meta)
      }
      if name == "枚举序" {
        let r = b.new_value(ty_i32())
        b.emit(instr_enum_tag(r, obj))
        return (r, ty_i32())
      }
      let (field_index, field_ty) = self.enum_payload_field(id, name)
      if field_index >= 0 {
        let result_ty = match field_ty {
          @ir.TRawPtr => match self.checked_type_of(meta) {
            Some(t) => t
            None => @ir.TRawPtr
          }
          _ => field_ty
        }
        let r = b.new_value(result_ty)
        b.emit(instr_enum_payload(r, obj, field_index))
        return (r, result_ty)
      }
      self.report(meta, "枚举“" + self.enum_name_of(id) + "”没有字段“" + name + "”。")
      let result_ty = match self.checked_type_of(meta) { Some(t) => t; None => @ir.TRawPtr }
      (lower_default_value(self, b, result_ty, meta), result_ty)
    }
    @ir.TAny => {
      // 任意值经字段访问时按运行时类型分派：具名记录按已知布局读取字段，
      // 枚举按枚举名、枚举序与载荷字段读取；不匹配时报告 R1001。
      return self.lower_any_member(b, obj, name, meta)
    }
    @ir.TError(_) => {
      if name == "说明" || name == "message" {
        let r = b.new_value(@ir.TText)
        b.emit(instr_error_message(r, obj))
        return (r, @ir.TText)
      }
      if name == "代码" || name == "code" {
        let text = b.new_value(@ir.TText)
        b.emit(instr_error_code(text, obj))
        return (text, @ir.TText)
      }
      match obj_ty {
        @ir.TError(Some(owner)) => {
          let variants = self.variant_names_for(owner)
          for variant_name in variants {
            let field_names = self.variant_fields_for(owner, variant_name)
            let mut field_index = -1
            for i in 0..<field_names.length() {
              if field_names[i] == name {
                field_index = i
              }
            }
            if field_index >= 0 {
              let payload_types = self.enum_payload_types_for(owner, variant_name)
              if field_index < payload_types.length() {
                let field_ty = payload_types[field_index]
                let r = b.new_value(field_ty)
                if payload_types.length() == 1 {
                  b.emit(instr_error_payload(r, obj))
                } else {
                  let tuple_ty = @ir.TTuple(payload_types)
                  let tuple_val = b.new_value(tuple_ty)
                  b.emit(instr_error_payload(tuple_val, obj))
                  b.emit(instr_tuple_get(r, tuple_val, field_index))
                }
                return (r, field_ty)
              }
            }
          }
        }
        _ => ()
      }
      self.report(meta, "错误值没有字段“" + name + "”。")
      let result_ty = match self.checked_type_of(meta) { Some(t) => t; None => @ir.TRawPtr }
      (lower_default_value(self, b, result_ty, meta), result_ty)
    }
    @ir.TStruct(id) => {
      let type_name = self.struct_name_of(id)
      let idx = self.field_index(type_name, name)
      if idx < 0 {
        self.report(meta, "结构体“" + type_name + "”没有字段“" + name + "”。")
        return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
      }
      let declared_ty = self.struct_field_ty(id, idx)
      let fty = match declared_ty {
        @ir.TRawPtr => match self.checked_type_of(meta) {
          Some(t) => t
          None => @ir.TRawPtr
        }
        _ => declared_ty
      }
      let r = b.new_value(fty)
      b.emit(instr_struct_get(r, obj, idx))
      (r, fty)
    }
    @ir.TFixedArray(_, _) | @ir.TArray(_) => if name == "0" {
      // 单字段新类型（`UninitializedArray` 等）消解为内层表示后，`x.0` 即内层值本身。
      (obj, obj_ty)
    } else {
      self.report(meta, "不支持对类型“" + ty_name(obj_ty) + "”访问成员“" + name + "”。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
    _ => {
      self.report(meta, "不支持对类型“" + ty_name(obj_ty) + "”访问成员“" + name + "”。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

///|
/// 解析记录类型上的运算符下标别名方法签名。
fn LowerCtx::resolve_subscript_alias_sig(
  self : LowerCtx,
  receiver_ty : Ty,
  method_name : String,
  meta : @sem.NodeMeta,
) -> LowerSig? {
  match self.generic_type_origin(receiver_ty) {
    Some((base, type_args)) =>
      match self.find_generic_method_key(base, method_name) {
        Some(generic_key) => match self.specialize_generic_method(
          generic_key, method_name, type_args, receiver_ty, meta,
        ) {
          Some(found) => return Some(found)
          None => ()
        }
        None => ()
      }
    None => ()
  }
  match self.lower_find_impl_method(receiver_ty, method_name) {
    Some(symbol) => self.find_sig(symbol)
    None => None
  }
}

///|
/// 按接收者类型解析成员方法签名：泛型方法走泛型来源与单态化，其余走具体实现表。
fn LowerCtx::resolve_member_sig(
  self : LowerCtx,
  receiver_ty : Ty,
  method_name : String,
  meta : @sem.NodeMeta,
) -> LowerSig? {
  match self.generic_type_origin(receiver_ty) {
    Some((base, type_args)) =>
      match self.find_generic_method_key(base, method_name) {
        Some(generic_key) => match self.specialize_generic_method(
          generic_key, method_name, type_args, receiver_ty, meta,
        ) {
          Some(found) => return Some(found)
          None => ()
        }
        None => ()
      }
    None => ()
  }
  match self.lower_find_impl_method(receiver_ty, method_name) {
    Some(symbol) => self.find_sig(symbol)
    None => None
  }
}

///|
/// 使用已求值的接收者与下标/值实参调用别名下标方法。
fn LowerCtx::call_subscript_alias_sig(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  sig : LowerSig,
  receiver : @ir.ValueId,
  arg_values : Array[@ir.ValueId],
  arg_tys : Array[Ty],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let temp_env = env.copy()
  let synthetic_args : Array[@sem.Expr] = []
  let synthetic_labels : Array[String?] = []
  for i in 0..<arg_values.length() {
    let temp_name = self.fresh("下标实参")
    let slot = b.add_slot(temp_name, arg_tys[i], true, false)
    b.emit(instr_slot_write(slot, arg_values[i]))
    temp_env.push({ name: temp_name, slot, ty: arg_tys[i], mutable: true })
    synthetic_args.push({ kind: @sem.ExprKind::Var(temp_name), meta })
    synthetic_labels.push(None)
  }
  let (vals, tys) = self.lower_call_sig_arguments(
    b, temp_env, sig, synthetic_args, synthetic_labels, [], Some(receiver), meta,
  )
  self.call_named(b, sig.name, vals, tys, meta, expected)
}

///|
/// 检查当前下标节点是否绑定了自定义下标别名。
fn LowerCtx::is_subscript_alias_call(
  self : LowerCtx,
  meta : @sem.NodeMeta,
  method_name : String,
) -> Bool {
  match self.checked_calls.get(checked_meta_key(meta)) {
    Some(resolution) => resolution.callee_display_name == method_name
    None => false
  }
}

fn LowerCtx::lower_index(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  index : @sem.IndexExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (obj, obj_ty) = self.lower_expr(b, env, index.object, None)
  let (idx, idx_ty) = self.lower_expr(b, env, index.index, None)
  match obj_ty {
    @ir.TArray(elem) => {
      let len = b.new_value(ty_i32())
      b.emit(instr_array_len(len, obj))
      let i = self.checked_index(
        b, meta, idx, idx_ty, len, ty_i32(), "表序号超出范围。",
      )
      let r = b.new_value(elem)
      b.emit(instr_array_get(r, obj, i))
      (r, elem)
    }
    @ir.TArrayView(elem, _) => {
      let len = self.runtime_call(b, "运行库_数组视图长度", [obj], ty_i32(), meta)
      let i = self.checked_index(
        b, meta, idx, idx_ty, len, ty_i32(), "表视图序号超出范围。",
      )
      let raw = self.runtime_call(b, "运行库_数组视图取", [obj, i], ty_i64(), meta)
      let r = self.ty_from_i64_bits(b, raw, elem, meta)
      (r, elem)
    }
    @ir.TFixedArray(elem, _) => {
      let len = b.new_value(ty_i32())
      b.emit(instr_fixed_array_len(len, obj))
      let i = self.checked_index(
        b, meta, idx, idx_ty, len, ty_i32(), "定长表序号超出范围。",
      )
      let r = b.new_value(elem)
      b.emit(instr_fixed_array_get(r, obj, i))
      (r, elem)
    }
    @ir.TText => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let raw = b.new_value(ty_i32())
      b.emit(instr_text_code_unit_at(raw, obj, i))
      // 与语义类型一致：文本下标返回十六位无符号码元，避免下游按整数窄化丢失类型。
      let r = lower_coerce(
        self, b, raw, ty_i32(), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
      )
      (r, @ir.TInt(@ir.I16, @ir.Unsigned))
    }
    @ir.TBytes => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let raw = b.new_value(ty_i32())
      b.emit(instr_bytes_byte_at(raw, obj, i))
      // 与语义类型一致：字节串下标返回八位无符号字节。
      let r = lower_coerce(
        self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
      )
      (r, @ir.TInt(@ir.I8, @ir.Unsigned))
    }
    @ir.TStringView => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let raw = self.runtime_call(
        b, "运行库_文本视图取码元", [obj, i], ty_i32(), meta,
      )
      let r = lower_coerce(
        self, b, raw, ty_i32(), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
      )
      (r, @ir.TInt(@ir.I16, @ir.Unsigned))
    }
    @ir.TBytesView => {
      let i = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let raw = self.runtime_call(
        b, "运行库_字节视图取字节", [obj, i], ty_i32(), meta,
      )
      let r = lower_coerce(
        self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
      )
      (r, @ir.TInt(@ir.I8, @ir.Unsigned))
    }
    @ir.TStruct(id) => {
      // 调用点元数据只在生产包的语义输出里，跨包单态方法体查不到；直接按接收者
      // 类型查 `_[_]` 别名方法，查得到就按别名调用，查不到才按元组结构体取字段。
      match self.resolve_subscript_alias_sig(obj_ty, "_[_]", meta) {
        Some(sig) =>
          return self.call_subscript_alias_sig(
            b, env, sig, obj, [idx], [idx_ty], meta, None,
          )
        None => ()
      }
      let field_index = match index.index.kind {
        @sem.ExprKind::Literal(@sem.Literal::Int(value)) => value
        _ => {
          self.report(meta, "元组结构体字段下标必须为常量整数。")
          -1
        }
      }
      let type_name = self.struct_name_of(id)
      let field_types = match self.struct_field_types.get(type_name) {
        Some(found) => found
        None => []
      }
      let field_ty = if field_index >= 0 && field_index < field_types.length() {
        field_types[field_index]
      } else {
        @ir.TRawPtr
      }
      if field_index < 0 {
        return (lower_default_value(self, b, field_ty, meta), field_ty)
      }
      let r = b.new_value(field_ty)
      b.emit(instr_struct_get(r, obj, field_index))
      (r, field_ty)
    }
    @ir.TTuple(elements) => {
      let field_index = match index.index.kind {
        @sem.ExprKind::Literal(@sem.Literal::Int(value)) => value
        _ => {
          self.report(meta, "元组字段下标必须为常量整数。")
          -1
        }
      }
      let field_ty = if field_index >= 0 && field_index < elements.length() {
        elements[field_index]
      } else {
        self.report(meta, "元组字段下标超出范围。")
        @ir.TRawPtr
      }
      if field_index < 0 || field_index >= elements.length() {
        return (lower_default_value(self, b, field_ty, meta), field_ty)
      }
      let r = b.new_value(field_ty)
      b.emit(instr_tuple_get(r, obj, field_index))
      (r, field_ty)
    }
    @ir.TAny => {
      self.emit_position(b, meta)
      let index = lower_coerce(self, b, idx, idx_ty, ty_i32(), meta)
      let raw = self.runtime_call(
        b,
        "运行库_动态元素读取",
        [self.any_raw(b, obj), index],
        @ir.TRawPtr,
        meta,
      )
      let result = b.new_value(@ir.TAny)
      b.emit(instr_convert(@ir.PtrToRef, result, raw))
      (result, @ir.TAny)
    }
    @ir.TMap(key_ty, value_ty) => {
      let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
      let r = self.lower_map_index_value(b, obj, key_ty, value_ty, k, meta)
      (r, value_ty)
    }
    @ir.TTable(key_ty, value_ty) => {
      let k = lower_coerce(self, b, idx, idx_ty, key_ty, meta)
      let r = b.new_value(value_ty)
      b.emit(instr_table_get(r, obj, k))
      (r, value_ty)
    }
    _ => {
      self.report(meta, "类型“" + ty_name(obj_ty) + "”不支持下标访问。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}
