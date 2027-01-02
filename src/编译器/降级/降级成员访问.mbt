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
          // 候选签名须接受实参类型（具名结构/枚举编号须一致）：同名重载里
          // `StringBuilder::write_iter(Iter[Char])` 不应截走 `Iter[枚举]` 的实参。
          let arg_tys : Array[Ty?] = [Some(rv_ty)]
          for arg in call.args {
            arg_tys.push(self.infer_expr_type(env, arg))
          }
          let key = base_package_of(base) + "::#impl:" + type_name + "::" +
            method_name
          let mut found_key : String? = match self.linked_signatures.get(key) {
            Some(decl) => if self.lower_linked_params_accept(decl, arg_tys) {
              Some(key)
            } else {
              None
            }
            None => None
          }
          if found_key is None {
            let plain = base_package_of(base) + "::" + type_name + "::" + method_name
            match self.linked_signatures.get(plain) {
              Some(decl) => if self.lower_linked_params_accept(decl, arg_tys) {
                found_key = Some(plain)
              }
              None => ()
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

fn LowerCtx::string_builder_layout_id(self : LowerCtx) -> @ir.TypeId {
  match self.struct_ids.get("StringBuilder") {
    Some(id) => id
    None => match self.struct_ids.get("moonbitlang/core/builtin::StringBuilder") {
      Some(id) => id
      None => {
        // 其他包中构建器按导入结构登记，键为「包路径::StringBuilder」。
        let mut found = @ir.TypeId::from_int(-1)
        for k in self.struct_ids.keys() {
          if @pub.text_ends_with(k, "::StringBuilder") && !found.is_valid() {
            match self.struct_ids.get(k) {
              Some(id) => found = id
              None => ()
            }
          }
        }
        if found.is_valid() {
          found
        } else {
          // 只编译子包的上下文里 `StringBuilder` 未登记：按源码布局（data/len）补建，
          // 避免 `Logger`/`&Logger` 退化为原始指针。
          let mut next_id = 0
          for desc in self.module.types {
            if desc.id.to_int() >= next_id {
              next_id = desc.id.to_int() + 1
            }
          }
          let id = @ir.TypeId::from_int(next_id)
          let name = "moonbitlang/core/builtin::StringBuilder"
          let fields : Array[StructFieldDesc] = [
            { name: "data", ty: @ir.TFixedArray(@ir.TInt(@ir.I16, @ir.Unsigned), 0), mutable: true },
            { name: "len", ty: ty_i32(), mutable: true },
          ]
          ignore(self.module.add_type(struct_type_desc(
            self.module.layout, id, name, fields, "",
          )))
          self.struct_ids[name] = id
          self.struct_fields[name] = ["data", "len"]
          self.struct_field_types[name] = [
            @ir.TFixedArray(@ir.TInt(@ir.I16, @ir.Unsigned), 0),
            ty_i32(),
          ]
          id
        }
      }
    }
  }
}

fn LowerCtx::is_string_builder_ty(self : LowerCtx, ty : Ty) -> Bool {
  match ty {
    @ir.TStruct(id) => {
      let n = self.struct_name_of(id)
      n == "StringBuilder" || @pub.text_ends_with(n, "::StringBuilder")
    }
    _ => false
  }
}

///|
/// 字符串构建器的源码布局字段下标与缓冲数据类型：`data` 为无符号整数16定长数组，
/// `len` 为已写码元数。布局来自源码声明/接口摘要，不再使用文本替身布局。
fn LowerCtx::string_builder_field_info(
  self : LowerCtx,
  id : @ir.TypeId,
) -> (Int, Int, Ty) {
  let name = self.struct_name_of(id)
  let di = self.field_index(name, "data")
  let li = self.field_index(name, "len")
  let dty = if di >= 0 {
    self.struct_field_ty(id, di)
  } else {
    @ir.TFixedArray(@ir.TInt(@ir.I16, @ir.Unsigned), 0)
  }
  (di, li, dty)
}

///|
/// 新建空字符串构建器：零容量缓冲与长度 0。
fn LowerCtx::lower_string_builder_new(
  self : LowerCtx,
  b : FuncBuilder,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let id = self.string_builder_layout_id()
  if !id.is_valid() {
    self.report(meta, "缺少字符串构建器“StringBuilder”的结构布局。")
    return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
  }
  let (di, li, dty) = self.string_builder_field_info(id)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  let raw = self.runtime_call(
    b, "运行库_定长数组新建", [zero64], @ir.TRawPtr, meta,
  )
  let data = lower_coerce(self, b, raw, @ir.TRawPtr, dty, meta)
  let len0 = self.int_const(b, ty_i32(), 0L)
  let field_count = match self.struct_field_types.get(self.struct_name_of(id)) {
    Some(tys) => tys.length()
    None => if di > li { di + 1 } else { li + 1 }
  }
  let vals : Array[@ir.ValueId] = []
  for i in 0..<field_count {
    if i == di {
      vals.push(data)
    } else if i == li {
      vals.push(len0)
    } else {
      vals.push(lower_default_value(self, b, self.struct_field_ty(id, i), meta))
    }
  }
  let out = b.new_value(@ir.TStruct(id))
  b.emit(instr_struct_new(out, id, vals))
  (out, @ir.TStruct(id))
}

///|
/// 从构建器缓冲读出文本（`data[0..len]`）。
fn LowerCtx::lower_string_builder_text(
  self : LowerCtx,
  b : FuncBuilder,
  builder : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let id = match b.value_ty(builder) {
    @ir.TStruct(id) => id
    _ => @ir.TypeId::from_int(-1)
  }
  if !id.is_valid() {
    return lower_default_value(self, b, @ir.TText, meta)
  }
  let (di, li, dty) = self.string_builder_field_info(id)
  if di < 0 || li < 0 {
    return lower_default_value(self, b, @ir.TText, meta)
  }
  let data = b.new_value(dty)
  b.emit(instr_struct_get(data, builder, di))
  let len32 = b.new_value(ty_i32())
  b.emit(instr_struct_get(len32, builder, li))
  self.runtime_call(b, "运行库_文本自码元表", [data, len32], @ir.TText, meta)
}

fn LowerCtx::string_builder_length(
  self : LowerCtx,
  b : FuncBuilder,
  builder : @ir.ValueId,
) -> @ir.ValueId {
  let id = match b.value_ty(builder) {
    @ir.TStruct(id) => id
    _ => @ir.TypeId::from_int(-1)
  }
  if !id.is_valid() {
    return self.int_const(b, ty_i32(), 0L)
  }
  let (_, li, _) = self.string_builder_field_info(id)
  if li < 0 {
    return self.int_const(b, ty_i32(), 0L)
  }
  let len32 = b.new_value(ty_i32())
  b.emit(instr_struct_get(len32, builder, li))
  len32
}

///|
/// 把文本的码元追加到构建器缓冲末尾：容量不足时按倍数扩容新建缓冲并拷贝已用段，
/// 再把 `text` 的码元写到 `data[len + i]`，最后把 `len` 更新为追加后的长度。
fn LowerCtx::lower_string_builder_append_text(
  self : LowerCtx,
  b : FuncBuilder,
  builder : @ir.ValueId,
  text : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> Unit {
  let id = match b.value_ty(builder) {
    @ir.TStruct(id) => id
    _ => @ir.TypeId::from_int(-1)
  }
  if !id.is_valid() {
    return
  }
  let (di, li, dty) = self.string_builder_field_info(id)
  if di < 0 || li < 0 {
    return
  }
  let elem_ty = match dty {
    @ir.TFixedArray(elem, _) => elem
    _ => @ir.TInt(@ir.I16, @ir.Unsigned)
  }
  let len32 = b.new_value(ty_i32())
  b.emit(instr_struct_get(len32, builder, li))
  let piece32 = b.new_value(ty_i32())
  b.emit(instr_text_len(piece32, text))
  let required32 = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, required32, len32, piece32))
  let old_data = b.new_value(dty)
  b.emit(instr_struct_get(old_data, builder, di))
  let data_slot = b.add_slot(self.fresh("构建缓冲"), dty, true, false)
  b.emit(instr_slot_write(data_slot, old_data))
  let cap32 = b.new_value(ty_i32())
  b.emit(instr_fixed_array_len(cap32, old_data))
  let need_grow = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, need_grow, required32, cap32))
  let grow_block = b.add_block(b.fresh_label("构建器扩容"))
  let cont_block = b.add_block(b.fresh_label("构建器继续"))
  b.emit(instr_cond_jump(need_grow, grow_block, [], cont_block, []))
  b.set_block(grow_block)
  let two32 = self.int_const(b, ty_i32(), 2L)
  let twice32 = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntMul, twice32, cap32, two32))
  let bigger = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, bigger, required32, twice32))
  let newcap32 = self.lower_choose_value(
    b, bigger, required32, twice32, ty_i32(), meta,
  )
  let newcap64 = lower_coerce(self, b, newcap32, ty_i32(), ty_i64(), meta)
  let raw = self.runtime_call(
    b, "运行库_定长数组新建", [newcap64], @ir.TRawPtr, meta,
  )
  let new_data = lower_coerce(self, b, raw, @ir.TRawPtr, dty, meta)
  let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
  let zero64 = self.int_const(b, ty_i64(), 0L)
  let one64 = self.int_const(b, ty_i64(), 1L)
  let copy_header = b.add_block(b.fresh_label("构建复制头"))
  let copy_body = b.add_block(b.fresh_label("构建复制体"))
  let copy_done = b.add_block(b.fresh_label("构建复制尾"))
  let copy_slot = b.add_slot(self.fresh("构建复制"), ty_i64(), true, false)
  b.emit(instr_slot_write(copy_slot, zero64))
  b.emit(instr_jump(copy_header, []))
  b.set_block(copy_header)
  let ci = b.new_value(ty_i64())
  b.emit(instr_slot_read(ci, copy_slot))
  let copy_cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, copy_cond, ci, len64))
  b.emit(instr_cond_jump(copy_cond, copy_body, [], copy_done, []))
  b.set_block(copy_body)
  let ci2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(ci2, copy_slot))
  let old_item = b.new_value(elem_ty)
  b.emit(instr_fixed_array_get(old_item, old_data, ci2))
  b.emit(instr_fixed_array_set(new_data, ci2, old_item))
  let ci_next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, ci_next, ci2, one64))
  b.emit(instr_slot_write(copy_slot, ci_next))
  b.emit(instr_jump(copy_header, []))
  b.set_block(copy_done)
  b.emit(instr_struct_set(builder, di, new_data))
  b.emit(instr_slot_write(data_slot, new_data))
  b.emit(instr_jump(cont_block, []))
  b.set_block(cont_block)
  let data = b.new_value(dty)
  b.emit(instr_slot_read(data, data_slot))
  let zero32 = self.int_const(b, ty_i32(), 0L)
  let one32 = self.int_const(b, ty_i32(), 1L)
  let header = b.add_block(b.fresh_label("构建写入头"))
  let body = b.add_block(b.fresh_label("构建写入体"))
  let done = b.add_block(b.fresh_label("构建写入尾"))
  let idx_slot = b.add_slot(self.fresh("构建写入"), ty_i32(), true, false)
  b.emit(instr_slot_write(idx_slot, zero32))
  b.emit(instr_jump(header, []))
  b.set_block(header)
  let pi = b.new_value(ty_i32())
  b.emit(instr_slot_read(pi, idx_slot))
  let wcond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, wcond, pi, piece32))
  b.emit(instr_cond_jump(wcond, body, [], done, []))
  b.set_block(body)
  let pi2 = b.new_value(ty_i32())
  b.emit(instr_slot_read(pi2, idx_slot))
  let unit32 = b.new_value(ty_i32())
  b.emit(instr_text_code_unit_at(unit32, text, pi2))
  let unit_elem = lower_coerce(self, b, unit32, ty_i32(), elem_ty, meta)
  let dst32 = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, dst32, len32, pi2))
  let dst64 = lower_coerce(self, b, dst32, ty_i32(), ty_i64(), meta)
  b.emit(instr_fixed_array_set(data, dst64, unit_elem))
  let pi_next = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, pi_next, pi2, one32))
  b.emit(instr_slot_write(idx_slot, pi_next))
  b.emit(instr_jump(header, []))
  b.set_block(done)
  b.emit(instr_struct_set(builder, li, required32))
}

///|
/// 字符转文本：平面字符单码元；超出基本平面的字符拆成高低代理码元拼接。
fn LowerCtx::lower_char_to_text(
  self : LowerCtx,
  b : FuncBuilder,
  ch : @ir.ValueId,
  ch_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let code32 = lower_coerce(self, b, ch, ch_ty, ty_i32(), meta)
  let limit = self.int_const(b, ty_i32(), 65535L)
  let is_astral = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreater, is_astral, code32, limit))
  let slot = b.add_slot(self.fresh("字符文本"), @ir.TText, true, false)
  let astral_block = b.add_block(b.fresh_label("字符代理"))
  let plain_block = b.add_block(b.fresh_label("字符平面"))
  let merge_block = b.add_block(b.fresh_label("字符文本合"))
  b.emit(instr_cond_jump(is_astral, astral_block, [], plain_block, []))
  b.set_block(plain_block)
  let plain = self.runtime_call(b, "运行库_字符转文本", [code32], @ir.TText, meta)
  b.emit(instr_slot_write(slot, plain))
  b.emit(instr_jump(merge_block, []))
  b.set_block(astral_block)
  let base = self.int_const(b, ty_i32(), 65536L)
  let diff = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntSub, diff, code32, base))
  let ten = self.int_const(b, ty_i32(), 10L)
  let high_bits = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntShr, high_bits, diff, ten))
  let hi_base = self.int_const(b, ty_i32(), 55296L)
  let hi = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, hi, high_bits, hi_base))
  let mask = self.int_const(b, ty_i32(), 1023L)
  let low_bits = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAnd, low_bits, diff, mask))
  let lo_base = self.int_const(b, ty_i32(), 56320L)
  let lo = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, lo, low_bits, lo_base))
  let hi_text = self.runtime_call(b, "运行库_字符转文本", [hi], @ir.TText, meta)
  let lo_text = self.runtime_call(b, "运行库_字符转文本", [lo], @ir.TText, meta)
  let pair = b.new_value(@ir.TText)
  b.emit(instr_text_concat(pair, hi_text, lo_text))
  b.emit(instr_slot_write(slot, pair))
  b.emit(instr_jump(merge_block, []))
  b.set_block(merge_block)
  let out = b.new_value(@ir.TText)
  b.emit(instr_slot_read(out, slot))
  out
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
      let text = self.lower_string_builder_text(b, receiver, meta)
      Some((text, @ir.TText))
    }
    "length" => {
      let length = self.string_builder_length(b, receiver)
      Some((length, ty_i32()))
    }
    "is_empty" => {
      let length = self.string_builder_length(b, receiver)
      let zero = self.int_const(b, ty_i32(), 0L)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, out, length, zero))
      Some((out, @ir.TBool))
    }
    "reset" => {
      let id = match b.value_ty(receiver) {
        @ir.TStruct(id) => id
        _ => @ir.TypeId::from_int(-1)
      }
      let (_, li, _) = self.string_builder_field_info(id)
      if li >= 0 {
        let zero = self.int_const(b, ty_i32(), 0L)
        b.emit(instr_struct_set(receiver, li, zero))
      }
      Some((-1, @ir.TUnit))
    }
    "write_char" => if call.args.length() > 0 {
      let (ch, ch_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TChar))
      let piece = self.lower_char_to_text(b, ch, ch_ty, meta)
      self.lower_string_builder_append_text(b, receiver, piece, meta)
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_string_interpolation" | "write" | "write_object" => if call.args.length() > 0 {
      let (piece, piece_ty) = self.lower_expr(b, env, call.args[0], None)
      let text = self.to_text(b, piece, piece_ty, meta)
      self.lower_string_builder_append_text(b, receiver, text, meta)
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_string" | "write_view" | "write_stringview" => if call.args.length() > 0 {
      let (raw_piece, raw_ty) = self.lower_expr(b, env, call.args[0], None)
      let text = self.to_text(b, raw_piece, raw_ty, meta)
      self.lower_string_builder_append_text(b, receiver, text, meta)
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    "write_substring" => if call.args.length() >= 3 {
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
      self.lower_string_builder_append_text(b, receiver, piece, meta)
      Some((-1, @ir.TUnit))
    } else {
      None
    }
    _ => None
  }
}

///|
/// 把一段文本写入 Logger 接收者；字符串构建器按缓冲语义追加码元。
fn LowerCtx::write_text_to_logger(
  self : LowerCtx,
  b : FuncBuilder,
  sink : @ir.ValueId,
  text : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> Unit {
  let sink_ty = b.value_ty(sink)
  // `&Logger` 形参在中间表示里是引用单元（内含构建器结构）：先解引用再按构建器追加。
  let actual_sink = match sink_ty {
    @ir.TRefCell(inner) => if self.is_string_builder_ty(inner) {
      let v = b.new_value(inner)
      b.emit(instr_ref_cell_get(v, sink))
      v
    } else {
      sink
    }
    _ => sink
  }
  let actual_ty = b.value_ty(actual_sink)
  if self.is_string_builder_ty(actual_ty) {
    self.lower_string_builder_append_text(b, actual_sink, text, meta)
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
    // 包引用 + 类型名 + 变体：按「包 → 类型 → 变体」构造，包引用不降为值。
    @sem.ExprKind::Member(type_member) => {
      match type_member.object.kind {
        @sem.ExprKind::PackageRef(alias) => {
          match self.resolve_package_target(alias) {
            Some(target) => {
              let type_name = self.resolve_package_member(
                alias, type_member.member_name,
              )
              match self.find_imported_enum_variant_of_type(
                target, type_name, member.member_name,
              ) {
                Some((base, decl, variant_index)) => {
                  match decl.variants[variant_index].payload {
                    @sem.EnumPayload::Unit => ()
                    _ => {
                      self.report(
                        meta,
                        "导入枚举构造子“" + member.member_name +
                        "”带载荷，需要以调用形式构造。",
                      )
                      return (
                        lower_default_value(self, b, @ir.TRawPtr, meta),
                        @ir.TRawPtr,
                      )
                    }
                  }
                  let (r, rty) = self.lower_imported_variant_construct(
                    b, env, base, decl, variant_index, [], [], meta, None,
                  )
                  return (r, rty)
                }
                None => ()
              }
            }
            None => ()
          }
        }
        _ => ()
      }
    }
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
            None => {
              // 再导出只列出类型而未列出构造子（`@mid.Green`）：节点已检查类型给出
              // 拥有该构造子的导入枚举，按类型名定位声明后构造无载荷变体。
              match self.checked_type_of(meta) {
                Some(@ir.TEnum(owner)) => {
                  if !self.is_error_owner(owner) {
                    let owner_name = self.enum_name_of(owner)
                    let mut matched : (String, @sem.EnumDecl, Int)? = None
                    let mut ambiguous = false
                    for key in self.imported_types.keys() {
                      match self.imported_types.get(key) {
                        Some(item) => match item.kind {
                          @sem.TopItemKind::Enum(decl) |
                          @sem.TopItemKind::ErrorType(decl) => {
                            let type_matches = owner_name.length() > 0 &&
                              (key == owner_name || decl.name == owner_name)
                            if type_matches {
                              for i in 0..<decl.variants.length() {
                                if variant_matches_member(
                                     decl.variants[i].name, member.member_name,
                                   ) {
                                  match decl.variants[i].payload {
                                    @sem.EnumPayload::Unit => {
                                      if matched is Some(_) {
                                        ambiguous = true
                                      }
                                      matched = Some((key, decl, i))
                                    }
                                    _ => ()
                                  }
                                }
                              }
                            }
                          }
                          _ => ()
                        }
                        None => ()
                      }
                    }
                    match matched {
                      Some((base, decl, variant_index)) => if !ambiguous {
                        let (r, rty) = self.lower_imported_variant_construct(
                          b, env, base, decl, variant_index, [], [], meta, expected,
                        )
                        return (r, rty)
                      }
                      None => ()
                    }
                  }
                }
                _ => ()
              }
            }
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
      let mut idx = self.field_index(type_name, name)
      if idx < 0 && name.length() > 0 {
        // 元组结构体的位置字段访问（`.0`、`.1`）：按数字名字取第 n 个字段。
        let mut all_digits = true
        for ch in name.to_array() {
          if !(ch >= '0' && ch <= '9') {
            all_digits = false
          }
        }
        if all_digits {
          match self.struct_fields.get(type_name) {
            Some(fields) => {
              let mut pos = 0
              for ch in name.to_array() {
                pos = pos * 10 + (ch.to_int() - '0'.to_int())
              }
              if pos >= 0 && pos < fields.length() {
                idx = pos
              }
            }
            None => ()
          }
        }
      }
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
    } else if name == "len" || name == "length" {
      // 内建容器结构体（`Array`/`UninitializedArray`）的 `len` 字段即序列长度。
      let len = b.new_value(ty_i32())
      match obj_ty {
        @ir.TArray(_) => b.emit(instr_array_len(len, obj))
        _ => b.emit(instr_fixed_array_len(len, obj))
      }
      (len, ty_i32())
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
