///|
/// 降级模式：模式变体解析、模式测试与绑定值写回。

fn pattern_ctor_short_name(raw_name : String) -> String {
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
    String::from_array(chars[(cut + 2):chars.length()])
  } else {
    raw_name
  }
}

fn variant_name_matches(name : String, raw_name : String, short : String) -> Bool {
  name == raw_name || name == short || @sem.map_constructor_name(name) == raw_name ||
  @sem.map_constructor_name(name) == short
}

fn LowerCtx::find_variant_in_owner(
  self : LowerCtx,
  owner : @ir.TypeId,
  raw_name : String,
  short : String,
) -> (Int, String)? {
  let names = self.variant_names_for(owner)
  for i in 0..<names.length() {
    if variant_name_matches(names[i], raw_name, short) {
      return Some((i, names[i]))
    }
  }
  None
}

///|
/// 取出整型字面量固定名称的取值：正负号包裹的整数字面量按符号求值。
fn LowerCtx::const_int_literal_value(self : LowerCtx, expr : @sem.Expr) -> Int64? {
  let _ = self
  match expr.kind {
    @sem.ExprKind::Literal(@sem.Literal::Int(value)) => Some(value.to_int64())
    @sem.ExprKind::Unary(un) => match un.op {
      @sem.UnaryOp::Neg => match self.const_int_literal_value(un.operand) {
        Some(value) => Some(-value)
        None => None
      }
      @sem.UnaryOp::Pos => self.const_int_literal_value(un.operand)
      _ => None
    }
    @sem.ExprKind::Constraint(c) => self.const_int_literal_value(c.expr)
    _ => None
  }
}

///|
/// 常量模式：模式名解析为模块级整型固定名称时，按等值比较生成匹配分支。
/// 语义侧已保证此类模式的名称是不可变全局且类型与判别值一致，此处只取字面量取值。
fn LowerCtx::lower_const_pattern_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  name : String,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Array[PatternBind])? {
  match self.const_int_values.get(name) {
    Some(constant) => match value_ty {
      @ir.TInt(_, _) | @ir.TChar => {
        let expected = self.int_const(b, ty_i64(), constant)
        let left = lower_coerce(self, b, value, value_ty, ty_i64(), meta)
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, cond, left, expected))
        Some((cond, []))
      }
      _ => None
    }
    None => None
  }
}

fn LowerCtx::resolve_pattern_ctor(
  self : LowerCtx,
  value_ty : Ty,
  raw_name : String,
) -> (@ir.TypeId, Int, String, Bool)? {
  let short = pattern_ctor_short_name(raw_name)
  match value_ty {
    @ir.TEnum(id) => match self.find_variant_in_owner(id, raw_name, short) {
      Some((tag, name)) => Some((id, tag, name, false))
      None => None
    }
    @ir.TError(Some(id)) => match self.find_variant_in_owner(id, raw_name, short) {
      Some((tag, name)) => Some((id, tag, name, true))
      None => None
    }
    @ir.TError(None) => {
      let seen : Map[Int, Bool] = Map([])
      let mut found : (@ir.TypeId, Int, String, Bool)? = None
      for key in self.error_ids.keys() {
        match self.error_ids.get(key) {
          Some(owner) => if seen.get(owner.to_int()) is None {
            seen[owner.to_int()] = true
            if found is None {
              match self.find_variant_in_owner(owner, raw_name, short) {
                Some((tag, name)) => found = Some((owner, tag, name, true))
                None => ()
              }
            }
          }
          None => ()
        }
      }
      found
    }
    _ => None
  }
}

fn LowerCtx::resolve_pattern_variant(
  self : LowerCtx,
  value_ty : Ty,
  raw_name : String,
) -> (Int, String)? {
  let short = pattern_ctor_short_name(raw_name)
  match value_ty {
    @ir.TEnum(id) => self.find_variant_in_owner(id, raw_name, short)
    @ir.TError(Some(id)) => self.find_variant_in_owner(id, raw_name, short)
    _ => None
  }
}

///|
/// 位串构造子模式的字节宽度、有无符号与大端序标志。
fn lower_bitstring_pattern_spec(
  name : String,
) -> (Int, Bool, Bool) {
  match name {
    "u8" | "u8be" | "u8le" => (1, false, true)
    "i8" | "i8be" | "i8le" => (1, true, true)
    "u16" | "u16be" | "u16le" => (2, false, !name.has_suffix("le"))
    "i16" | "i16be" | "i16le" => (2, true, !name.has_suffix("le"))
    "u32" | "u32be" | "u32le" => (4, false, !name.has_suffix("le"))
    "i32" | "i32be" | "i32le" => (4, true, !name.has_suffix("le"))
    "u64" | "u64be" | "u64le" => (8, false, !name.has_suffix("le"))
    "i64" | "i64be" | "i64le" => (8, true, !name.has_suffix("le"))
    "v128le" => (16, false, false)
    _ => (1, false, true)
  }
}

///|
/// 模式在字节序列中占用的字节数；普通元素模式占一个字节。
fn array_pattern_byte_width(pattern : @sem.Pattern) -> Int {
  match pattern.kind {
    @sem.PatternKind::BitString(name, _) => {
      let (width, _, _) = lower_bitstring_pattern_spec(name)
      width
    }
    _ => 1
  }
}

///|
/// 数组前后模式合计占用的字节数。
fn array_patterns_byte_width(patterns : Array[@sem.Pattern]) -> Int {
  let mut total = 0
  for pattern in patterns {
    total = total + array_pattern_byte_width(pattern)
  }
  total
}

///|
/// 位串构造子模式读取后绑定的标量类型。
fn bitstring_scalar_type(
  width : Int,
  signed : Bool,
) -> Ty {
  match width {
    1 => if signed {
      @ir.TInt(@ir.I8, @ir.Signed)
    } else {
      @ir.TInt(@ir.I8, @ir.Unsigned)
    }
    2 => if signed {
      @ir.TInt(@ir.I16, @ir.Signed)
    } else {
      @ir.TInt(@ir.I16, @ir.Unsigned)
    }
    4 => if signed {
      @ir.TInt(@ir.I32, @ir.Signed)
    } else {
      @ir.TInt(@ir.I32, @ir.Unsigned)
    }
    _ => if signed {
      @ir.TInt(@ir.I64, @ir.Signed)
    } else {
      @ir.TInt(@ir.I64, @ir.Unsigned)
    }
  }
}

///|
/// 从字节序列的指定起始下标按端序读取位串构造子模式对应的整数。
fn LowerCtx::lower_bitstring_scalar(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  start : @ir.ValueId,
  width : Int,
  big_endian : Bool,
  signed : Bool,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let byte_ty = @ir.TInt(@ir.I8, @ir.Unsigned)
  // 位串向量模式按两个 64 位字装载：小端序下字节 i 位于第 i 个位字节。
  if width == 16 {
    let wide_ty = @ir.TInt(@ir.I64, @ir.Unsigned)
    let mut low = self.int_const(b, wide_ty, 0L)
    let mut high = self.int_const(b, wide_ty, 0L)
    for i in 0..<16 {
      let offset = self.int_const(b, ty_i64(), i.to_int64())
      let index = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, index, start, offset))
      let byte_val = self.collection_item_at(
        b, value, value_ty, index, byte_ty, meta,
      )
      let widened = lower_coerce(self, b, byte_val, byte_ty, wide_ty, meta)
      let position = if big_endian { 15 - i } else { i }
      let amount = self.int_const(
        b, wide_ty, ((position % 8) * 8).to_int64(),
      )
      let placed = b.new_value(wide_ty)
      b.emit(instr_int_bin(@ir.IntShl, placed, widened, amount))
      let merged = b.new_value(wide_ty)
      if position < 8 {
        b.emit(instr_int_bin(@ir.IntOr, merged, low, placed))
        low = merged
      } else {
        b.emit(instr_int_bin(@ir.IntOr, merged, high, placed))
        high = merged
      }
    }
    let vector = b.new_value(@ir.TVector(@ir.V128Bits))
    b.emit(instr_vector_make(vector, low, high))
    return (vector, @ir.TVector(@ir.V128Bits))
  }
  let wide_ty = @ir.TInt(@ir.I64, @ir.Unsigned)
  let result_ty = bitstring_scalar_type(width, signed)
  let mut acc = self.int_const(b, wide_ty, 0L)
  for i in 0..<width {
    let offset = self.int_const(b, ty_i64(), i.to_int64())
    let index = b.new_value(ty_i64())
    b.emit(instr_int_bin(@ir.IntAdd, index, start, offset))
    let byte_val = self.collection_item_at(
      b, value, value_ty, index, byte_ty, meta,
    )
    let widened = lower_coerce(self, b, byte_val, byte_ty, wide_ty, meta)
    let shifted = if big_endian {
      let left = b.new_value(wide_ty)
      let eight = self.int_const(b, wide_ty, 8L)
      b.emit(instr_int_bin(@ir.IntShl, left, acc, eight))
      let next = b.new_value(wide_ty)
      b.emit(instr_int_bin(@ir.IntOr, next, left, widened))
      next
    } else {
      let amount = self.int_const(b, wide_ty, (i * 8).to_int64())
      let placed = b.new_value(wide_ty)
      b.emit(instr_int_bin(@ir.IntShl, placed, widened, amount))
      let next = b.new_value(wide_ty)
      b.emit(instr_int_bin(@ir.IntOr, next, acc, placed))
      next
    }
    acc = shifted
  }
  let scalar = lower_coerce(self, b, acc, wide_ty, result_ty, meta)
  (scalar, result_ty)
}

fn LowerCtx::lower_array_pattern_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  before : Array[@sem.Pattern],
  after : Array[@sem.Pattern],
  rest_binder : String?,
  is_open : Bool,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Array[PatternBind]) {
  let binds : Array[PatternBind] = []
  let elem_ty : Ty = match value_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) |
    @ir.TArrayView(elem, _) => elem
    @ir.TText => @ir.TChar
    @ir.TBytes | @ir.TBytesView => @ir.TInt(@ir.I8, @ir.Unsigned)
    @ir.TStringView => @ir.TInt(@ir.I16, @ir.Unsigned)
    _ => {
      self.report(meta, "数组模式需要数组、文本或字节串类型。")
      @ir.TRawPtr
    }
  }
  let len64 = self.collection_len_i64(b, value, value_ty, meta)
  let before_width = array_patterns_byte_width(before)
  let after_width = array_patterns_byte_width(after)
  let needed = before_width + after_width
  let needed64 = self.int_const(b, ty_i64(), needed.to_int64())
  let predicate = if is_open {
    @ir.PGreaterEqual
  } else {
    @ir.PEqual
  }
  let elem_cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(predicate, elem_cond, len64, needed64))
  let result_slot = b.add_slot(b.fresh_label("模式结果"), @ir.TBool, true, false)
  let miss_block = b.add_block(b.fresh_label("模式不满足"))
  let matched_block = b.add_block(b.fresh_label("模式元素"))
  let merged_block = b.add_block(b.fresh_label("模式汇合"))
  b.emit(instr_cond_jump(elem_cond, matched_block, [], miss_block, []))
  // 先降级匹配分支以取得绑定槽位，再补写不满足分支的默认值，
  // 使槽位初始化数据流在汇合点成立。
  b.set_block(matched_block)
  let slots : Array[PatternSlotBind] = []
  self.lower_array_element_conditions(
    b, value, value_ty, before, after, elem_ty, len64, result_slot, meta, slots,
  )
  b.emit(instr_jump(merged_block, []))
  b.set_block(miss_block)
  let fail_flag = self.bool_const(b, false)
  b.emit(instr_slot_write(result_slot, fail_flag))
  for item in slots {
    let fallback = lower_default_value(self, b, item.ty, meta)
    b.emit(instr_slot_write(item.slot, fallback))
  }
  b.emit(instr_jump(merged_block, []))
  b.set_block(merged_block)
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(cond, result_slot))
  for item in slots {
    let value = b.new_value(item.ty)
    b.emit(instr_slot_read(value, item.slot))
    binds.push({ name: item.name, value, ty: item.ty })
  }
  match rest_binder {
    Some(name) => {
      let start = self.int_const(b, ty_i64(), before_width.to_int64())
      let after_len = self.int_const(b, ty_i64(), after_width.to_int64())
      let end = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntSub, end, len64, after_len))
      let length = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntSub, length, end, start))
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
        @ir.TStringView => {
          let abs_start = start
          let abs_end = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, abs_end, start, length))
          let raw = self.runtime_call(
            b, "运行库_文本视图构造", [value, abs_start, abs_end], @ir.TRawPtr, meta,
          )
          let sliced = lower_coerce(
            self, b, raw, @ir.TRawPtr, @ir.TStringView, meta,
          )
          binds.push({ name, value: sliced, ty: @ir.TStringView })
        }
        @ir.TArrayView(elem, mutability) => {
          let view_ptr = b.new_value(@ir.TRawPtr)
          b.emit(instr_convert(@ir.RefToPtr, view_ptr, value))
          let source_word = lower_view_word(
            self, b, view_ptr, self.module.layout.view_source_offset(), meta,
          )
          let base = lower_view_word(
            self, b, view_ptr, self.module.layout.view_start_offset(), meta,
          )
          let source_ptr = b.new_value(@ir.TRawPtr)
          b.emit(instr_convert(@ir.IntToPtr, source_ptr, source_word))
          let source = b.new_value(@ir.TArray(elem))
          b.emit(instr_convert(@ir.PtrToRef, source, source_ptr))
          let abs_start = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start))
          let abs_end = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end))
          let raw = self.runtime_call(
            b, "运行库_数组视图构造", [source, abs_start, abs_end], @ir.TRawPtr, meta,
          )
          let sliced_ty = @ir.TArrayView(elem, mutability)
          let sliced = lower_coerce(self, b, raw, @ir.TRawPtr, sliced_ty, meta)
          binds.push({ name, value: sliced, ty: sliced_ty })
        }
        @ir.TBytes => {
          let raw = self.runtime_call(
            b, "运行库_字节视图构造", [value, start, end], @ir.TRawPtr, meta,
          )
          let sliced = lower_coerce(
            self, b, raw, @ir.TRawPtr, @ir.TBytesView, meta,
          )
          binds.push({ name, value: sliced, ty: @ir.TBytesView })
        }
        @ir.TBytesView => {
          let view_ptr = b.new_value(@ir.TRawPtr)
          b.emit(instr_convert(@ir.RefToPtr, view_ptr, value))
          let source_word = lower_view_word(
            self, b, view_ptr, self.module.layout.view_source_offset(), meta,
          )
          let base = lower_view_word(
            self, b, view_ptr, self.module.layout.view_start_offset(), meta,
          )
          let source_ptr = b.new_value(@ir.TRawPtr)
          b.emit(instr_convert(@ir.IntToPtr, source_ptr, source_word))
          let source = b.new_value(@ir.TBytes)
          b.emit(instr_convert(@ir.PtrToRef, source, source_ptr))
          let abs_start = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start))
          let abs_end = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end))
          let raw = self.runtime_call(
            b, "运行库_字节视图构造", [source, abs_start, abs_end], @ir.TRawPtr, meta,
          )
          let sliced = lower_coerce(
            self, b, raw, @ir.TRawPtr, @ir.TBytesView, meta,
          )
          binds.push({ name, value: sliced, ty: @ir.TBytesView })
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
  value : @ir.ValueId,
  value_ty : Ty,
  name : String,
  fields : Array[@sem.FieldPattern],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Array[PatternBind]) {
  let binds : Array[PatternBind] = []
  let (owner, tag, variant_name, is_error) = match self.resolve_pattern_ctor(
    value_ty, name,
  ) {
    Some(found) => found
    None => {
      self.report(meta, "无法解析模式构造子“" + name + "”。")
      return (self.bool_const(b, true), binds)
    }
  }
  let mut cond = if is_error {
    let code = self.error_variant_code(owner, tag)
    let id_val = b.new_value(ty_i64())
    b.emit(instr_error_type_id(id_val, value))
    let expected = self.int_const(b, ty_i64(), code.to_int64())
    let out = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, out, id_val, expected))
    out
  } else {
    let actual = b.new_value(ty_i32())
    b.emit(instr_enum_tag(actual, value))
    let expected = self.int_const(b, ty_i32(), tag.to_int64())
    let out = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, out, actual, expected))
    out
  }
  let payload_types = self.enum_payload_types_for(owner, variant_name)
  let field_names = self.variant_fields_for(owner, variant_name)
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
    if is_error {
      if payload_types.length() == 1 {
        b.emit(instr_error_payload(payload, value))
      } else {
        let tuple_ty = @ir.TTuple(payload_types)
        let tuple_val = b.new_value(tuple_ty)
        b.emit(instr_error_payload(tuple_val, value))
        b.emit(instr_tuple_get(payload, tuple_val, payload_index))
      }
    } else {
      b.emit(instr_enum_payload(payload, value, payload_index))
    }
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
    b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub.0))
    cond = combined
    for item in sub.1 {
      binds.push(item)
    }
  }
  (cond, binds)
}

///|
/// 计算数组模式元素子条件并写入结果槽位；调用方位于已进入的块。
fn LowerCtx::lower_array_element_conditions(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  before : Array[@sem.Pattern],
  after : Array[@sem.Pattern],
  elem_ty : Ty,
  len64 : @ir.ValueId,
  result_slot : @ir.SlotId,
  meta : @sem.NodeMeta,
  slots : Array[PatternSlotBind],
) -> Unit {
  let mut cond = self.bool_const(b, true)
  let mut before_cursor = 0
  for i in 0..<before.length() {
    let pattern = before[i]
    let (sub_cond, sub_binds) = match pattern.kind {
      @sem.PatternKind::BitString(name, inner) => {
        let (width, signed, big_endian) = lower_bitstring_pattern_spec(name)
        let start = self.int_const(b, ty_i64(), before_cursor.to_int64())
        let (scalar, scalar_ty) = self.lower_bitstring_scalar(
          b, value, value_ty, start, width, big_endian, signed, meta,
        )
        before_cursor = before_cursor + width
        self.lower_pattern_test(b, scalar, scalar_ty, inner, meta)
      }
      _ => {
        let idx = self.int_const(b, ty_i64(), before_cursor.to_int64())
        let elem = self.collection_item_at(
          b, value, value_ty, idx, elem_ty, meta,
        )
        before_cursor = before_cursor + 1
        self.lower_pattern_test(b, elem, elem_ty, pattern, meta)
      }
    }
    let combined = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub_cond))
    cond = combined
    for item in sub_binds {
      slots.push(self.bind_pattern_slot_read(b, item))
    }
  }
  let total_after_width = array_patterns_byte_width(after)
  let mut after_consumed = 0
  for j in 0..<after.length() {
    let pattern = after[j]
    let (sub_cond, sub_binds) =
      match pattern.kind {
        @sem.PatternKind::BitString(name, inner) => {
          let (width, signed, big_endian) = lower_bitstring_pattern_spec(name)
          let start_offset = total_after_width - after_consumed
          let offset = self.int_const(b, ty_i64(), start_offset.to_int64())
          let idx = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntSub, idx, len64, offset))
          after_consumed = after_consumed + width
          let (scalar, scalar_ty) = self.lower_bitstring_scalar(
            b, value, value_ty, idx, width, big_endian, signed, meta,
          )
          self.lower_pattern_test(b, scalar, scalar_ty, inner, meta)
        }
        _ => {
          let width = array_pattern_byte_width(pattern)
          let start_offset = total_after_width - after_consumed
          let offset = self.int_const(b, ty_i64(), start_offset.to_int64())
          let idx = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntSub, idx, len64, offset))
          after_consumed = after_consumed + width
          let elem = self.collection_item_at(
            b, value, value_ty, idx, elem_ty, meta,
          )
          self.lower_pattern_test(b, elem, elem_ty, pattern, meta)
        }
      }
    let combined = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub_cond))
    cond = combined
    for item in sub_binds {
      slots.push(self.bind_pattern_slot_read(b, item))
    }
  }
  b.emit(instr_slot_write(result_slot, cond))
}

///|
/// 判断中间表示类型是否为 core/json 的 Json 枚举。
fn LowerCtx::is_json_enum_ty(self : LowerCtx, ty : Ty) -> Bool {
  match ty {
    @ir.TEnum(id) => lower_type_is_package_enum(self.enum_name_of(id), "moonbitlang/core/json", "Json")
    _ => false
  }
}

///|
/// 提取 Json 枚举指定构造子的载荷，并返回构造子序号条件。
fn LowerCtx::lower_json_variant_payload(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  variant : String,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, @ir.ValueId, Ty) {
  let id = match value_ty {
    @ir.TEnum(found) => found
    _ => @ir.TypeId::from_int(-1)
  }
  let tag = self.enum_case_tag(variant)
  let actual = b.new_value(ty_i32())
  b.emit(instr_enum_tag(actual, value))
  let expected = self.int_const(b, ty_i32(), tag.to_int64())
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, cond, actual, expected))
  let payload_types = self.enum_payload_types_for(id, variant)
  let payload_ty = if payload_types.length() > 0 {
    payload_types[0]
  } else {
    @ir.TRawPtr
  }
  let payload = b.new_value(payload_ty)
  b.emit(instr_enum_payload(payload, value, 0))
  let _ = meta
  (cond, payload, payload_ty)
}

///|
/// 匹配 Json 数组字面量模式：构造子为 Array 且元素数组长度与子模式一致。
fn LowerCtx::lower_json_array_pattern(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  subpatterns : Array[@sem.Pattern],
  meta : @sem.NodeMeta,
  binds : Array[PatternBind],
) -> (@ir.ValueId, Array[PatternBind]) {
  let (tag_cond, payload, payload_ty) =
    self.lower_json_variant_payload(b, value, value_ty, "Array", meta)
  let elem_ty = match payload_ty {
    @ir.TArray(inner) => inner
    _ => @ir.TRawPtr
  }
  let local : Array[PatternBind] = []
  let inner_cond = self.lower_array_pattern_test(
    b, payload, payload_ty, subpatterns, [], None, false, meta,
  )
  let combined = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, combined, tag_cond, inner_cond.0))
  for item in inner_cond.1 { local.push(item) }
  let _ = elem_ty
  for item in local { binds.push(item) }
  (combined, binds)
}

///|
/// 匹配 Json 对象字面量模式：构造子为 Object 且映射含全部指定键。
fn LowerCtx::lower_json_object_pattern(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  elems : Array[@sem.MapPatternElem],
  is_open : Bool,
  meta : @sem.NodeMeta,
  binds : Array[PatternBind],
) -> (@ir.ValueId, Array[PatternBind]) {
  let _ = is_open
  let (tag_cond, payload, payload_ty) =
    self.lower_json_variant_payload(b, value, value_ty, "Object", meta)
  let (key_ty, value_elem_ty) = match payload_ty {
    @ir.TMap(k, v) => (k, v)
    _ => (@ir.TText, value_ty)
  }
  let mut cond = tag_cond
  for elem in elems {
    let key_expr : @sem.Expr = {
      kind: @sem.ExprKind::Literal(elem.key),
      meta: elem.meta,
    }
    let (key_raw, key_raw_ty) = self.lower_expr(b, [], key_expr, Some(key_ty))
    let key_val = lower_coerce(self, b, key_raw, key_raw_ty, key_ty, elem.meta)
    let present = self.lower_map_contains_key(
      b, payload, key_ty, key_val, elem.meta,
    )
    let combined = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, present))
    cond = combined
    let mapped = self.lower_map_index_value(
      b, payload, key_ty, value_elem_ty, key_val, elem.meta,
    )
    let (sub_cond, sub_binds) = self.lower_pattern_test(
      b, mapped, value_elem_ty, elem.pattern, elem.meta,
    )
    let combined_sub = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, combined_sub, cond, sub_cond))
    cond = combined_sub
    for item in sub_binds { binds.push(item) }
  }
  (cond, binds)
}

///|
/// 仅在守卫条件成立时求值子模式与载荷解包，避免 None/Err 路径读取空载荷；
/// 子模式绑定通过槽位汇入守卫后的控制流。
fn LowerCtx::lower_guarded_pattern_block(
  self : LowerCtx,
  b : FuncBuilder,
  guard_cond : @ir.ValueId,
  run : (FuncBuilder) -> (@ir.ValueId, Array[PatternBind]),
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Array[PatternBind]) {
  let result_slot = b.add_slot(
    b.fresh_label("模式守卫结果"), @ir.TBool, true, false,
  )
  let matched_block = b.add_block(b.fresh_label("模式守卫命中"))
  let miss_block = b.add_block(b.fresh_label("模式守卫失败"))
  let merged_block = b.add_block(b.fresh_label("模式守卫汇合"))
  b.emit(instr_cond_jump(guard_cond, matched_block, [], miss_block, []))
  b.set_block(matched_block)
  let (sub_cond, sub_binds) = run(b)
  b.emit(instr_slot_write(result_slot, sub_cond))
  let slots : Array[PatternSlotBind] = []
  for item in sub_binds {
    slots.push(self.bind_pattern_slot_read(b, item))
  }
  b.emit(instr_jump(merged_block, []))
  b.set_block(miss_block)
  let fail_flag = self.bool_const(b, false)
  b.emit(instr_slot_write(result_slot, fail_flag))
  for item in slots {
    let fallback = lower_default_value(self, b, item.ty, meta)
    b.emit(instr_slot_write(item.slot, fallback))
  }
  b.emit(instr_jump(merged_block, []))
  b.set_block(merged_block)
  let out_cond = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(out_cond, result_slot))
  let out_binds : Array[PatternBind] = []
  for item in slots {
    let value = b.new_value(item.ty)
    b.emit(instr_slot_read(value, item.slot))
    out_binds.push({ name: item.name, value, ty: item.ty })
  }
  (out_cond, out_binds)
}

fn LowerCtx::lower_pattern_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  pat : @sem.Pattern,
  meta : @sem.NodeMeta,
  env~ : Array[LowerVar] = [],
) -> (@ir.ValueId, Array[PatternBind]) {
  if value_ty is @ir.TErrorResult(ok_ty, _) {
    match pat.kind {
      @sem.PatternKind::Constructor(name, _, args) if name == "Some" || name == "有值" => {
        let flag = self.lower_error_flag(b, value, pat.meta)
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_bool_not(cond, flag))
        if args.length() > 0 {
          let (combined, sub_binds) = self.lower_guarded_pattern_block(
            b, cond, fn(inner_b : FuncBuilder) {
              let ok_val = inner_b.new_value(ok_ty)
              inner_b.emit(instr_unwrap_normal(ok_val, value))
              self.lower_pattern_test(
                inner_b, ok_val, ok_ty, args[0], pat.meta,
      env=env,
    )
            }, pat.meta,
          )
          return (combined, sub_binds)
        }
        return (cond, [])
      }
      @sem.PatternKind::Constructor(name, _, args) if name == "None" || name == "无值" => {
        let binds : Array[PatternBind] = []
        let cond = self.lower_error_flag(b, value, pat.meta)
        return (cond, binds)
      }
      _ => ()
    }
  }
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
      if ty_equal(value_ty, @ir.TStringView) {
        let eq = self.runtime_call(
          b, "运行库_文本视图相等", [value, coerced], @ir.TBool, meta,
        )
        return (eq, binds)
      }
      if ty_equal(value_ty, @ir.TBytesView) {
        let eq = self.runtime_call(
          b, "运行库_字节视图相等", [value, coerced], @ir.TBool, meta,
        )
        return (eq, binds)
      }
      if ty_equal(value_ty, @ir.TBool) {
        let out = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, out, value, coerced))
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
      let (cond, inner_binds) = self.lower_pattern_test(b, value, value_ty, inner, meta, env=env)
      for item in inner_binds { binds.push(item) }
      binds.push({ name, value, ty: value_ty })
      (cond, binds)
    }
    @sem.PatternKind::Typed(inner, _) => self.lower_pattern_test(b, value, value_ty, inner, meta, env=env)
    @sem.PatternKind::With(inner, binding_specs) => {
      let (cond, inner_binds) = self.lower_pattern_test(
        b, value, value_ty, inner, meta,
      env=env,
    )
      for item in inner_binds {
        binds.push(item)
      }
      for binding in binding_specs {
        let (bv, bty) = self.lower_expr(b, env, binding.value, None)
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
      let (c1, b1) = self.lower_pattern_test(b, value, value_ty, left, meta, env=env)
      let bind_slots : Array[@ir.SlotId] = []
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
      let (c2, b2) = self.lower_pattern_test(b, value, value_ty, right, meta, env=env)
      b.emit(instr_slot_write(cond_slot, c2))
      for i in 0..<bind_names.length() {
        let mut found_val = lower_default_value(self, b, bind_tys[i], meta)
        let mut found = false
        for item in b2 {
          if item.name == bind_names[i] {
            // 或模式的另一支绑定类型可能与槽位不同（如 `Some(msg)` 绑定文本视图、
            // `None with msg = "…"` 绑定文本），写入槽前按槽位类型强转。
            found_val = lower_coerce(self, b, item.value, item.ty, bind_tys[i], meta)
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
      // 常量模式：名字不是构造子而是模块级整型固定名称时按等值比较匹配。
      // 构造子优先，避免与同名的模块固定名称冲突。
      let 非常量名 = match self.resolve_pattern_ctor(value_ty, name) {
        Some(_) => true
        None => args.length() != 0
      }
      if !非常量名 {
        match self.lower_const_pattern_test(b, value, value_ty, name, pat.meta) {
          Some(found) => return found
          None => ()
        }
      }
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
      env=env,
    )
              let combined = b.new_value(@ir.TBool)
              b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub_cond))
              cond = combined
              for item in sub_binds { binds.push(item) }
            }
            return (cond, binds)
          }
        }
        _ => ()
      }
      if value_ty is @ir.TError(_) {
        match self.resolve_pattern_ctor(value_ty, name) {
          Some((error_owner, error_tag, variant_name, _)) => {
            let code = self.error_variant_code(error_owner, error_tag)
            let id_val = b.new_value(ty_i64())
            b.emit(instr_error_type_id(id_val, value))
            let expected_id = self.int_const(b, ty_i64(), code.to_int64())
            let cond = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(@ir.PEqual, cond, id_val, expected_id))
            let payload_types = self.enum_payload_types_for(
              error_owner, variant_name,
            )
            let wildcard_payload = args.length() == 1 &&
              args[0].kind is @sem.PatternKind::Wildcard &&
              payload_types.length() > 1
            if args.length() > 0 && !wildcard_payload {
              if payload_types.length() == 0 {
                self.report(meta, "错误构造子“" + variant_name + "”不带载荷。")
                return (cond, binds)
              }
              let (guarded_cond, guarded_binds) = self.lower_guarded_pattern_block(
                b, cond, fn(inner_b : FuncBuilder) {
                  if payload_types.length() == 1 {
                    let payload_ty = payload_types[0]
                    let payload = inner_b.new_value(payload_ty)
                    inner_b.emit(instr_error_payload(payload, value))
                    self.lower_pattern_test(
                      inner_b, payload, payload_ty, args[0], meta,
      env=env,
    )
                  } else {
                    let tuple_ty = @ir.TTuple(payload_types)
                    let payload = inner_b.new_value(tuple_ty)
                    inner_b.emit(instr_error_payload(payload, value))
                    let mut inner_cond = self.bool_const(inner_b, true)
                    let inner_binds : Array[PatternBind] = []
                    for i in 0..<args.length() {
                      if i < payload_types.length() {
                        let field_ty = payload_types[i]
                        let field = inner_b.new_value(field_ty)
                        inner_b.emit(instr_tuple_get(field, payload, i))
                        let (sub_cond, sub_binds) =
                          self.lower_pattern_test(
                            inner_b, field, field_ty, args[i], meta,
      env=env,
    )
                        let combined = inner_b.new_value(@ir.TBool)
                        inner_b.emit(instr_bool_bin(
                          @ir.BoolAnd, combined, inner_cond, sub_cond,
                        ))
                        inner_cond = combined
                        for item in sub_binds { inner_binds.push(item) }
                      } else {
                        self.report(meta, "错误构造子多出载荷子模式。")
                      }
                    }
                    (inner_cond, inner_binds)
                  }
                }, meta,
              )
              return (guarded_cond, guarded_binds)
            }
            return (cond, binds)
          }
          None => if name == "Failure" || name == "报错" {
            let id_val = b.new_value(ty_i64())
            b.emit(instr_error_type_id(id_val, value))
            let zero_id = self.int_const(b, ty_i64(), 0L)
            let cond = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(@ir.PEqual, cond, id_val, zero_id))
            if args.length() > 0 {
              let (guarded_cond, guarded_binds) = self.lower_guarded_pattern_block(
                b, cond, fn(inner_b : FuncBuilder) {
                  let msg = inner_b.new_value(@ir.TText)
                  inner_b.emit(instr_error_message(msg, value))
                  self.lower_pattern_test(
                    inner_b, msg, @ir.TText, args[0], pat.meta,
      env=env,
    )
                }, pat.meta,
              )
              return (guarded_cond, guarded_binds)
            }
            return (cond, binds)
          } else {
            self.report(meta, "无法解析错误构造子“" + name + "”。")
            return (self.bool_const(b, true), binds)
          }
        }
      }
      match value_ty {
        @ir.TOption(ok_ty) =>
          if name == "Some" || name == "有值" {
            let has_error = self.lower_error_flag(b, value, pat.meta)
            let cond = b.new_value(@ir.TBool)
            b.emit(instr_bool_not(cond, has_error))
            if args.length() > 0 {
              let (combined, sub_binds) = self.lower_guarded_pattern_block(
                b, cond, fn(inner_b : FuncBuilder) {
                  let ok_val = inner_b.new_value(ok_ty)
                  inner_b.emit(instr_unwrap_normal(ok_val, value))
                  self.lower_pattern_test(
                    inner_b, ok_val, ok_ty, args[0], pat.meta,
      env=env,
    )
                }, pat.meta,
              )
              return (combined, sub_binds)
            }
            return (cond, binds)
          } else if name == "None" || name == "无值" {
            let cond = self.lower_error_flag(b, value, pat.meta)
            return (cond, binds)
          }
        @ir.TErrorResult(ok_ty, _) =>
          if name == "Ok" || name == "Success" || name == "成功" {
            let has_error = self.lower_error_flag(b, value, pat.meta)
            let cond = b.new_value(@ir.TBool)
            b.emit(instr_bool_not(cond, has_error))
            if args.length() > 0 {
              let (combined, sub_binds) = self.lower_guarded_pattern_block(
                b, cond, fn(inner_b : FuncBuilder) {
                  let ok_val = inner_b.new_value(ok_ty)
                  inner_b.emit(instr_unwrap_normal(ok_val, value))
                  self.lower_pattern_test(
                    inner_b, ok_val, ok_ty, args[0], pat.meta,
      env=env,
    )
                }, pat.meta,
              )
              return (combined, sub_binds)
            }
            return (cond, binds)
          } else if name == "Err" || name == "Failure" || name == "错误" {
            let cond = self.lower_error_flag(b, value, pat.meta)
            if args.length() > 0 {
              let (combined, sub_binds) = self.lower_guarded_pattern_block(
                b, cond, fn(inner_b : FuncBuilder) {
                  let err_val = inner_b.new_value(@ir.TError(None))
                  inner_b.emit(instr_get_error(err_val, value))
                  self.lower_pattern_test(
                    inner_b, err_val, @ir.TError(None), args[0], pat.meta,
      env=env,
    )
                }, pat.meta,
              )
              return (combined, sub_binds)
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
      let tag_cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, tag_cond, actual_ty, expected_ty))
      let payload_types = match value_ty {
        @ir.TEnum(enum_id) => self.enum_payload_types_for(enum_id, variant_name)
        _ => match self.enum_payload_types.get(variant_name) {
          Some(types) => types
          None => []
        }
      }
      // 载荷子模式仅在与构造子序号匹配的分支内求值，避免读取空载荷。
      let matched_block = b.add_block(b.fresh_label("构造子载荷"))
      let miss_block = b.add_block(b.fresh_label("构造子不匹配"))
      let merged_block = b.add_block(b.fresh_label("构造子汇合"))
      let result_slot = b.add_slot(
        b.fresh_label("构造子结果"), @ir.TBool, true, false,
      )
      b.emit(instr_cond_jump(tag_cond, matched_block, [], miss_block, []))
      b.set_block(matched_block)
      let mut cond = tag_cond
      let slots : Array[PatternSlotBind] = []
      for i in 0..<args.length() {
        let payload_ty = if i < payload_types.length() {
          payload_types[i]
        } else {
          @ir.TRawPtr
        }
        let payload = b.new_value(payload_ty)
        b.emit(instr_enum_payload(payload, value, i))
        let (sub_cond, sub_binds) = self.lower_pattern_test(
          b, payload, payload_ty, args[i], meta,
      env=env,
    )
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub_cond))
        cond = combined
        for item in sub_binds {
          slots.push(self.bind_pattern_slot_read(b, item))
        }
      }
      b.emit(instr_slot_write(result_slot, cond))
      b.emit(instr_jump(merged_block, []))
      b.set_block(miss_block)
      let fail_flag = self.bool_const(b, false)
      b.emit(instr_slot_write(result_slot, fail_flag))
      for item in slots {
        let fallback = lower_default_value(self, b, item.ty, meta)
        b.emit(instr_slot_write(item.slot, fallback))
      }
      b.emit(instr_jump(merged_block, []))
      b.set_block(merged_block)
      let cond_out = b.new_value(@ir.TBool)
      b.emit(instr_slot_read(cond_out, result_slot))
      for item in slots {
        let bound = b.new_value(item.ty)
        b.emit(instr_slot_read(bound, item.slot))
        binds.push({ name: item.name, value: bound, ty: item.ty })
      }
      (cond_out, binds)
    }
    @sem.PatternKind::Tuple(args) => match value_ty {
      @ir.TTuple(item_tys) => {
        let mut cond = self.bool_const(b, true)
        for i in 0..<args.length() {
          if i < item_tys.length() {
            let elem_ty = item_tys[i]
            let elem = b.new_value(elem_ty)
            b.emit(instr_tuple_get(elem, value, i))
            let (sub_cond, sub_binds) =
              self.lower_pattern_test(b, elem, elem_ty, args[i], meta, env=env)
            let combined = b.new_value(@ir.TBool)
            b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub_cond))
            cond = combined
            for item in sub_binds { binds.push(item) }
          } else {
            self.report(meta, "元组模式元素数量超出元组长度。")
          }
        }
        (cond, binds)
      }
      _ => {
        self.report(meta, "元组模式需要元组类型。")
        (self.bool_const(b, false), binds)
      }
    }
    @sem.PatternKind::Range(start, end, kind) => {
      let mut condition : @ir.ValueId? = None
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
              b.emit(instr_bool_bin(@ir.BoolAnd, combined, found, le))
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
      let struct_key = if struct_owner >= 0 {
        self.struct_name_of(struct_owner)
      } else {
        ""
      }
      for i in 0..<fields.length() {
        let mut field_index = i
        if struct_owner >= 0 && struct_key.length() > 0 {
          let found = self.field_index(struct_key, fields[i].name)
          if found >= 0 {
            field_index = found
          }
        }
        let field_ty = if struct_owner >= 0 {
          self.struct_field_ty(struct_owner, field_index)
        } else {
          @ir.TRawPtr
        }
        let field = b.new_value(field_ty)
        b.emit(instr_struct_get(field, value, field_index))
        let sub = match fields[i].pattern {
          Some(p) => self.lower_pattern_test(b, field, field_ty, p, meta, env=env)
          None => (self.bool_const(b, true), [{ name: fields[i].name, value: field, ty: field_ty }])
        }
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, sub.0))
        cond = combined
        for item in sub.1 { binds.push(item) }
      }
      (cond, binds)
    }
    @sem.PatternKind::Map(elems, is_open) => {
      if self.is_json_enum_ty(value_ty) {
        return self.lower_json_object_pattern(
          b, value, value_ty, elems, is_open, pat.meta, binds,
        )
      }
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
        b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, len_ok))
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
        let present = self.lower_map_contains_key(
          b, value, key_ty, key_val, elem.meta,
        )
        let combined = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, combined, cond, present))
        cond = combined
        let mapped = self.lower_map_index_value(
          b, value, key_ty, value_ty_elem, key_val, elem.meta,
        )
        let (sub_cond, sub_binds) = self.lower_pattern_test(
          b, mapped, value_ty_elem, elem.pattern, elem.meta,
      env=env,
    )
        let combined_sub = b.new_value(@ir.TBool)
        b.emit(instr_bool_bin(@ir.BoolAnd, combined_sub, cond, sub_cond))
        cond = combined_sub
        for item in sub_binds {
          binds.push(item)
        }
      }
      (cond, binds)
    }
    @sem.PatternKind::Array(subpatterns, _) =>
      if self.is_json_enum_ty(value_ty) {
        self.lower_json_array_pattern(b, value, value_ty, subpatterns, pat.meta, binds)
      } else {
        self.lower_array_pattern_test(
          b, value, value_ty, subpatterns, [], None, false, pat.meta,
        )
      }
    @sem.PatternKind::ArrayRest(before, after, rest_binder) =>
      if self.is_json_enum_ty(value_ty) {
        self.lower_json_array_pattern(b, value, value_ty, before, pat.meta, binds)
      } else {
        self.lower_array_pattern_test(
          b, value, value_ty, before, after, rest_binder, true, pat.meta,
        )
      }
    @sem.PatternKind::BitString(name, inner) => {
      let (width, signed, big_endian) = lower_bitstring_pattern_spec(name)
      let subject_ok = match value_ty {
        @ir.TBytes | @ir.TBytesView => true
        @ir.TArray(@ir.TInt(@ir.I8, @ir.Unsigned)) |
        @ir.TFixedArray(@ir.TInt(@ir.I8, @ir.Unsigned), _) |
        @ir.TArrayView(@ir.TInt(@ir.I8, @ir.Unsigned), _) => true
        _ => false
      }
      if !subject_ok {
        self.report(meta, "位串构造子模式需要字节串、字节视图或字节数组类型。")
        return (self.bool_const(b, true), binds)
      }
      let len64 = self.collection_len_i64(b, value, value_ty, meta)
      let needed = self.int_const(b, ty_i64(), width.to_int64())
      let len_cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PGreaterEqual, len_cond, len64, needed))
      let start = self.int_const(b, ty_i64(), 0L)
      let (scalar, scalar_ty) = self.lower_bitstring_scalar(
        b, value, value_ty, start, width, big_endian, signed, meta,
      )
      let (inner_cond, inner_binds) = self.lower_pattern_test(
        b, scalar, scalar_ty, inner, meta,
      env=env,
    )
      let combined = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, combined, len_cond, inner_cond))
      for item in inner_binds {
        binds.push(item)
      }
      (combined, binds)
    }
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

struct PatternBind {
  name : String
  value : @ir.ValueId
  ty : Ty
}

struct PatternSlotBind {
  name : String
  slot : @ir.SlotId
  ty : Ty
}
