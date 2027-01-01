///|
/// 降级值转换：默认值、类型强制转换与文本化。

fn lower_default_value(ctx : LowerCtx, b : FuncBuilder, ty : Ty, meta : @sem.NodeMeta) -> @ir.ValueId {
  match ty {
    @ir.TUnit => @ir.ValueId::from_int(-1)
    @ir.TBool => {
      let v = b.new_value(@ir.TBool)
      b.emit(instr_const_bool(v, false))
      v
    }
    @ir.TInt(_, _) => {
      let v = b.new_value(ty)
      b.emit(instr_const_int(v, 0L))
      v
    }
    @ir.TFloat(_) => {
      let v = b.new_value(ty)
      b.emit(instr_const_float(v, 0.0))
      v
    }
    @ir.TChar => {
      let v = b.new_value(@ir.TChar)
      b.emit(instr_const_char(v, 0))
      v
    }
    @ir.TRawPtr => {
      let i = b.new_value(ty_i64())
      b.emit(instr_const_int(i, 0L))
      let p = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, p, i))
      p
    }
    @ir.TVector(_) => {
      let zero = b.new_value(ty_i64())
      b.emit(instr_const_int(zero, 0L))
      let v = b.new_value(ty)
      b.emit(instr_vector_splat(v, zero, @ir.V128Bits))
      v
    }
    @ir.TText => {
      let index = ctx.module.add_constant(@ir.CText(""))
      let v = b.new_value(@ir.TText)
      b.emit(instr_const_text(v, index))
      v
    }
    @ir.TBytes => {
      let index = ctx.module.add_constant(
        @ir.CBytes(Bytes::from_array([])),
      )
      let v = b.new_value(@ir.TBytes)
      b.emit(instr_const_bytes(v, index))
      v
    }
    @ir.TArray(elem_ty) => {
      let zero = b.new_value(ty_i64())
      b.emit(instr_const_int(zero, 0L))
      let v = b.new_value(@ir.TArray(elem_ty))
      b.emit(instr_array_new(v, zero))
      v
    }
    @ir.TMap(key_ty, value_ty) => {
      let zero = b.new_value(ty_i64())
      b.emit(instr_const_int(zero, 0L))
      let v = b.new_value(@ir.TMap(key_ty, value_ty))
      b.emit(instr_map_new(v, zero))
      v
    }
    // `Option[T]` 的缺省值应为 `None`；走管理类型分支会得到空引用，
    // 读取其标签/载荷时立即崩溃（迭代器 `size_hint` 槽即因此崩）。
    @ir.TOption(_) => ctx.lower_option_none(b, ty, meta)
    _ => {
      if is_managed(ty) {
        let i = b.new_value(ty_i64())
        b.emit(instr_const_int(i, 0L))
        let p = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.IntToPtr, p, i))
        let r = b.new_value(ty)
        b.emit(instr_convert(@ir.PtrToRef, r, p))
        r
      } else {
        ctx.report(meta, "无法为零值类型“" + ty_name(ty) + "”生成默认值。")
        let v = b.new_value(ty)
        b.emit(instr_const_int(v, 0L))
        v
      }
    }
  }
}

fn lower_view_word(
  ctx : LowerCtx,
  b : FuncBuilder,
  view_ptr : @ir.ValueId,
  offset : Int,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let offset_value = ctx.int_const(b, ty_i64(), offset.to_int64())
  let field_addr = b.new_value(@ir.TRawPtr)
  b.emit(instr_ptr_offset(field_addr, view_ptr, offset_value))
  let word = b.new_value(ty_i64())
  b.emit(instr_mem_load(word, field_addr, @ir.W64, false))
  word
}

///|
/// 结构体布局是否只是泛型实参未定（基名相同、未定实参可按目标实参重新定型）。
fn struct_layout_has_unresolved_args(
  ctx : LowerCtx,
  from_ty : Ty,
  to_ty : Ty,
) -> Bool {
  let from_id = match from_ty {
    @ir.TStruct(found) => found
    _ => return false
  }
  let to_id = match to_ty {
    @ir.TStruct(found) => found
    _ => return false
  }
  let fb = match ctx.specialized_type_base.get(from_id) {
    Some(found) => found
    None => ctx.layout_type_name(from_id)
  }
  let tb = match ctx.specialized_type_base.get(to_id) {
    Some(found) => found
    None => ctx.layout_type_name(to_id)
  }
  if fb != tb {
    return false
  }
  let fa = match ctx.specialized_type_args.get(from_id) {
    Some(found) => found
    None => []
  }
  let ta = match ctx.specialized_type_args.get(to_id) {
    Some(found) => found
    None => []
  }
  if fa.length() != ta.length() || fa.length() == 0 {
    return false
  }
  let mut ok = true
  for ty in fa {
    if !ty_equal(ty, @ir.TRawPtr) && !ty_equal(ty, @ir.TAny) {
      ok = false
    }
  }
  ok
}

///|
/// 定长数组元素是否尚未定型（泛型特化体内 `FixedArray::make(n, None)` 的 `None`
/// 会退成 `可选[原始指针]`）。
fn is_unresolved_fixed_array_elem(elem : Ty) -> Bool {
  ty_equal(elem, @ir.TRawPtr) || ty_equal(elem, @ir.TAny) || (match elem {
    @ir.TOption(inner) =>
      ty_equal(inner, @ir.TRawPtr) || ty_equal(inner, @ir.TAny)
    _ => false
  })
}

fn lower_coerce(
  ctx : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  from_ty : Ty,
  to_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  if lower_ty_equal(from_ty, to_ty) {
    return value
  }
  match (from_ty, to_ty) {
    (@ir.TErrorResult(ok_ty, error_ids), @ir.TErrorResult(to_ok, to_errors)) =>
      if ty_equal(ok_ty, @ir.TRawPtr) && !ty_equal(to_ok, @ir.TRawPtr) {
        let ok = ctx.implicit_unwrap_error(b, value, to_ok, meta)
        let zero_err = lower_default_value(ctx, b, @ir.TError(None), meta)
        let out = b.new_value(to_ty)
        b.emit(instr_new_error_result(out, ok, zero_err))
        out
      } else {
        ctx.lower_error_result_coerce(b, value, ok_ty, to_ok, to_errors, meta)
      }
    (@ir.TErrorResult(ok_ty, _), @ir.TOption(_)) =>
      if lower_ty_equal(ok_ty, to_ty) {
        ctx.implicit_unwrap_error(b, value, to_ty, meta)
      } else {
        ctx.lower_error_result_to_option(b, value, ok_ty, to_ty, meta)
      }
    (@ir.TErrorResult(_, _), @ir.TError(_)) => {
      // 可失败调用作为抛出错误或错误条件时展开错误载荷；若成功路径需要错误值，
      // 由调用点将普通值转成错误对象。
      let ok_ty = match from_ty {
        @ir.TErrorResult(found, _) => found
        _ => @ir.TRawPtr
      }
      let ok = ctx.implicit_unwrap_error(b, value, ok_ty, meta)
      lower_coerce(ctx, b, ok, ok_ty, to_ty, meta)
    }
    (@ir.TErrorResult(@ir.TRawPtr, _), _) =>
      ctx.implicit_unwrap_error(b, value, to_ty, meta)
    (@ir.TErrorResult(ok_ty, _), _) => {
      let ok = ctx.implicit_unwrap_error(b, value, ok_ty, meta)
      lower_coerce(ctx, b, ok, ok_ty, to_ty, meta)
    }
    (@ir.TArray(from_elem), @ir.TArray(to_elem)) =>
      ctx.lower_array_elem_coerce(b, value, from_elem, to_elem, to_ty, meta)
    (@ir.TMap(from_key, from_value), @ir.TMap(to_key, to_value)) if lower_ty_equal(from_key, to_key) && lower_ty_equal(from_value, to_value) => {
      let raw = lower_coerce(ctx, b, value, from_ty, @ir.TRawPtr, meta)
      lower_coerce(ctx, b, raw, @ir.TRawPtr, to_ty, meta)
    }
    (@ir.TMap(@ir.TAny, @ir.TAny), @ir.TMap(_, _)) => {
      let raw = lower_coerce(ctx, b, value, from_ty, @ir.TRawPtr, meta)
      lower_coerce(ctx, b, raw, @ir.TRawPtr, to_ty, meta)
    }
    (@ir.TMap(@ir.TRawPtr, @ir.TRawPtr), @ir.TMap(_, _)) => {
      // 空映射构造在语义未定键值时落入占位键值类型；运行时布局同为映射对象，
      // 按引用重新解释即可。
      let raw = lower_coerce(ctx, b, value, from_ty, @ir.TRawPtr, meta)
      lower_coerce(ctx, b, raw, @ir.TRawPtr, to_ty, meta)
    }
    (@ir.TTuple(from_items), @ir.TTuple(to_items)) if from_items.length() == to_items.length() => {
      let vals : Array[@ir.ValueId] = []
      for i in 0..<to_items.length() {
        let field = b.new_value(from_items[i])
        b.emit(instr_tuple_get(field, value, i))
        vals.push(lower_coerce(ctx, b, field, from_items[i], to_items[i], meta))
      }
      let out = b.new_value(to_ty)
      b.emit(instr_tuple_new(out, vals))
      out
    }
    (@ir.TOption(from_inner), @ir.TOption(to_inner)) =>
      ctx.lower_option_elem_coerce(b, value, from_inner, to_inner, to_ty, meta)
    (_, @ir.TAny) => return ctx.box_any(b, value, from_ty, meta)
    (@ir.TAny, _) => return ctx.unbox_any(b, value, to_ty, meta)
    (@ir.TInt(fw, fs), @ir.TInt(tw, ts)) => {
      let op = if int_width_bits(tw) < int_width_bits(fw) {
        @ir.IntTrunc
      } else if int_width_bits(tw) > int_width_bits(fw) {
        if is_signed(fs) {
          @ir.IntExtend
        } else {
          @ir.IntZext
        }
      } else {
        @ir.IntCast
      }
      let v = b.new_value(to_ty)
      b.emit(instr_convert(op, v, value))
      v
    }
    (@ir.TChar, @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.IntCast, v, value))
      v
    }
    (@ir.TInt(_, _), @ir.TChar) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.IntCast, v, value))
      v
    }
    (@ir.TInt(fw, fs), @ir.TFloat(_)) => {
      let v = b.new_value(to_ty)
      if !is_signed(fs) && int_width_bits(fw) < 64 {
        let wide_ty = @ir.TInt(@ir.I64, @ir.Signed)
        let widened = b.new_value(wide_ty)
        b.emit(instr_convert(@ir.IntZext, widened, value))
        b.emit(instr_convert(@ir.IntToFloat, v, widened))
      } else {
        b.emit(instr_convert(@ir.IntToFloat, v, value))
      }
      v
    }
    (@ir.TFloat(@ir.F32), @ir.TInt(_, _)) => {
      // 后端 FloatToInt 统一在双精度上执行，F32 先无损拓宽。
      let wide = b.new_value(ty_f64())
      b.emit(instr_convert(@ir.FloatCast, wide, value))
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatToInt, v, wide))
      v
    }
    (@ir.TFloat(_), @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatToInt, v, value))
      v
    }
    (@ir.TFloat(_), @ir.TFloat(_)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatCast, v, value))
      v
    }
    (@ir.TRawPtr, @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToInt, v, value))
      v
    }
    (@ir.TInt(_, _), @ir.TRawPtr) => {
      let v = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, v, value))
      v
    }
    (_, @ir.TRawPtr) => {
      if is_managed(from_ty) {
        let v = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, v, value))
        v
      } else {
        ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为原始指针。")
        value
      }
    }
    (_, @ir.TRefCell(inner)) => if ty_equal(from_ty, inner) ||
      lower_ty_equal(from_ty, inner) {
      // 值直接传给 `&T` 形参：包装成引用单元。
      let out = b.new_value(@ir.TRefCell(inner))
      b.emit(instr_ref_cell_new(out, value))
      out
    } else {
      ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为“" + ty_name(to_ty) + "”。")
      value
    }
    (@ir.TRawPtr, _) => {
      if is_managed(to_ty) {
        let v = b.new_value(to_ty)
        b.emit(instr_convert(@ir.PtrToRef, v, value))
        v
      } else {
        ctx.report(meta, "无法把原始指针转换为“" + ty_name(to_ty) + "”。")
        value
      }
    }
    (@ir.TFixedArray(elem, _), @ir.TArray(target)) if lower_ty_equal(elem, target) => {
      let raw = ctx.runtime_call(
        b, "运行库_定长数组转数组", [value], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, @ir.TArray(target), meta)
    }
    (@ir.TFixedArray(elem, _), @ir.TBytes) if ty_equal(
      elem, @ir.TInt(@ir.I8, @ir.Unsigned),
    ) => {
      let len32 = ctx.runtime_call(
        b, "运行库_定长数组长度", [value], ty_i32(), meta,
      )
      let len64 = lower_coerce(ctx, b, len32, ty_i32(), ty_i64(), meta)
      let raw_array = ctx.runtime_call(
        b, "运行库_定长数组转数组", [value], @ir.TRawPtr, meta,
      )
      let array_ty = @ir.TArray(elem)
      let array = lower_coerce(
        ctx, b, raw_array, @ir.TRawPtr, array_ty, meta,
      )
      let raw_bytes = ctx.runtime_call(
        b, "运行库_字节串复制自数组", [array, len64], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw_bytes, @ir.TRawPtr, @ir.TBytes, meta)
    }
    (@ir.TArrayView(elem, _), @ir.TFixedArray(target_elem, _)) => {
      // `unsafe_reinterpret_to_fixed_array` 的 `%identity`：同一内存布局，只重新定型。
      // 元素宽度不同则不能重解释（会改变逐元素布局），报错不拷贝。
      if lower_ty_equal(elem, target_elem) {
        let ptr = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, ptr, value))
        let out = b.new_value(to_ty)
        b.emit(instr_convert(@ir.PtrToRef, out, ptr))
        out
      } else {
        ctx.report(
          meta,
          "无法把“" + ty_name(from_ty) + "”转换为“" + ty_name(to_ty) + "”。",
        )
        lower_default_value(ctx, b, to_ty, meta)
      }
    }
    (@ir.TBytes, @ir.TFixedArray(elem, _)) if ty_equal(
      elem, @ir.TInt(@ir.I8, @ir.Unsigned),
    ) => {
      // `unsafe_from_bytes` 的 `%identity`：字节串与定长字节数组同表示，只重新定型。
      let ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, ptr, value))
      let out = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToRef, out, ptr))
      out
    }
    (@ir.TText, @ir.TStringView) => {
      let len = ctx.runtime_call(b, "运行库_文本长度", [value], ty_i32(), meta)
      let len64 = lower_coerce(ctx, b, len, ty_i32(), ty_i64(), meta)
      let zero = ctx.int_const(b, ty_i64(), 0L)
      let raw = ctx.runtime_call(
        b, "运行库_文本视图构造", [value, zero, len64], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, @ir.TStringView, meta)
    }
    (@ir.TBytes, @ir.TBytesView) => {
      let len = ctx.runtime_call(b, "运行库_字节串长度", [value], ty_i32(), meta)
      let len64 = lower_coerce(ctx, b, len, ty_i32(), ty_i64(), meta)
      let zero = ctx.int_const(b, ty_i64(), 0L)
      let raw = ctx.runtime_call(
        b, "运行库_字节视图构造", [value, zero, len64], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, @ir.TBytesView, meta)
    }
    (@ir.TStringView, @ir.TText) => {
      let view_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, view_ptr, value))
      let source = lower_view_word(
        ctx, b, view_ptr, ctx.module.layout.view_source_offset(), meta,
      )
      let start = lower_view_word(
        ctx, b, view_ptr, ctx.module.layout.view_start_offset(), meta,
      )
      let end = lower_view_word(
        ctx, b, view_ptr, ctx.module.layout.view_end_offset(), meta,
      )
      let length = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntSub, length, end, start))
      let source_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, source_ptr, source))
      let source_text = b.new_value(@ir.TText)
      b.emit(instr_convert(@ir.PtrToRef, source_text, source_ptr))
      let raw = ctx.runtime_call(
        b, "运行库_文本切片", [source_text, start, length], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, @ir.TText, meta)
    }
    // 可变视图宽化为只读视图：两者载荷同为 (ref, start, end) 三槽，只差可变性标记，
    // 因此用 RefToPtr + PtrToRef 做一次无操作的重新定型，让结果值带目标类型。
    (@ir.TArrayView(elem, @ir.ViewMutable), @ir.TArrayView(target_elem, @ir.ViewReadOnly)) if lower_ty_equal(elem, target_elem) => {
      let ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, ptr, value))
      let out = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToRef, out, ptr))
      out
    }
    (@ir.TArray(elem), @ir.TArrayView(target_elem, _)) if lower_ty_equal(elem, target_elem) => {
      let len = ctx.runtime_call(b, "运行库_数组长度", [value], ty_i32(), meta)
      let len64 = lower_coerce(ctx, b, len, ty_i32(), ty_i64(), meta)
      let zero = ctx.int_const(b, ty_i64(), 0L)
      let raw = ctx.runtime_call(
        b, "运行库_数组视图构造", [value, zero, len64], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, to_ty, meta)
    }
    (@ir.TFixedArray(elem, _), @ir.TArrayView(target_elem, _)) if lower_ty_equal(elem, target_elem) => {
      let raw_array = ctx.runtime_call(
        b, "运行库_定长数组转数组", [value], @ir.TRawPtr, meta,
      )
      let arr_ty = @ir.TArray(elem)
      let array = lower_coerce(ctx, b, raw_array, @ir.TRawPtr, arr_ty, meta)
      let len = ctx.runtime_call(b, "运行库_数组长度", [array], ty_i32(), meta)
      let len64 = lower_coerce(ctx, b, len, ty_i32(), ty_i64(), meta)
      let zero = ctx.int_const(b, ty_i64(), 0L)
      let raw = ctx.runtime_call(
        b, "运行库_数组视图构造", [array, zero, len64], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, to_ty, meta)
    }
    (@ir.TBytesView, @ir.TBytes) => {
      let view_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, view_ptr, value))
      let source = lower_view_word(
        ctx, b, view_ptr, ctx.module.layout.view_source_offset(), meta,
      )
      let start = lower_view_word(
        ctx, b, view_ptr, ctx.module.layout.view_start_offset(), meta,
      )
      let end = lower_view_word(
        ctx, b, view_ptr, ctx.module.layout.view_end_offset(), meta,
      )
      let source_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, source_ptr, source))
      let source_bytes = b.new_value(@ir.TBytes)
      b.emit(instr_convert(@ir.PtrToRef, source_bytes, source_ptr))
      let raw = ctx.runtime_call(
        b, "运行库_字节串切片", [source_bytes, start, end], @ir.TRawPtr, meta,
      )
      lower_coerce(ctx, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
    }
    // 泛型特化体内未定元素（如 `FixedArray::make(n, None)` 的 `None` 退成
    // `可选[原始指针]`）按目标元素重新定型：定长数组表示相同，不搬移数据。
    (@ir.TFixedArray(elem, _), @ir.TFixedArray(_, _)) if is_unresolved_fixed_array_elem(elem) => {
      let ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, ptr, value))
      let out = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToRef, out, ptr))
      out
    }
    // 泛型结构体仅有未定实参（如特化体内 `Map[K,V]` 的 K/V 未代入）时按目标实参
    // 重新定型：同一布局，不搬移数据。
    (@ir.TStruct(_), @ir.TStruct(_)) if struct_layout_has_unresolved_args(ctx, from_ty, to_ty) => {
      let ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, ptr, value))
      let out = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToRef, out, ptr))
      out
    }
    _ => {
      ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为“" + ty_name(to_ty) + "”。")
      value
    }
  }
}



///|
/// 对错误结果做结果类型协调：保持错误分支，仅转换正常载荷。
fn LowerCtx::lower_error_result_coerce(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ok_ty : Ty,
  to_ok : Ty,
  to_errors : Array[@ir.TypeId],
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let result_ty = @ir.TErrorResult(to_ok, to_errors)
  if lower_ty_equal(ok_ty, to_ok) {
    let raw = lower_coerce(self, b, value, @ir.TErrorResult(ok_ty, to_errors), @ir.TRawPtr, meta)
    return lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
  }
  let ok_block = b.add_block(b.fresh_label("结果正常"))
  let err_block = b.add_block(b.fresh_label("结果错误"))
  let merge = b.add_block(b.fresh_label("结果合"))
  let slot = b.add_slot(self.fresh("结果槽"), result_ty, true, false)
  b.emit(instr_branch_error(value, ok_block, err_block))
  b.set_block(ok_block)
  let ok_raw = b.new_value(ok_ty)
  b.emit(instr_unwrap_normal(ok_raw, value))
  let converted = lower_coerce(self, b, ok_raw, ok_ty, to_ok, meta)
  let rebuilt = b.new_value(result_ty)
  let zero_err = lower_default_value(self, b, @ir.TError(None), meta)
  b.emit(instr_new_error_result(rebuilt, converted, zero_err))
  b.emit(instr_slot_write(slot, rebuilt))
  b.emit(instr_jump(merge, []))
  b.set_block(err_block)
  let err = b.new_value(@ir.TError(None))
  b.emit(instr_get_error(err, value))
  let failed = b.new_value(result_ty)
  let zero_ok = lower_default_value(self, b, to_ok, meta)
  b.emit(instr_new_error_result(failed, zero_ok, err))
  b.emit(instr_slot_write(slot, failed))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(result_ty)
  b.emit(instr_slot_read(out, slot))
  out
}

///|
/// 将错误结果正常分支转换为可选值，错误分支映射为无值。
fn LowerCtx::lower_error_result_to_option(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ok_ty : Ty,
  option_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let to_inner = match option_ty {
    @ir.TOption(inner) => inner
    _ => ok_ty
  }
  let slot = b.add_slot(self.fresh("结果可选"), option_ty, true, false)
  let ok_block = b.add_block(b.fresh_label("结果有值"))
  let none_block = b.add_block(b.fresh_label("结果无值"))
  let merge = b.add_block(b.fresh_label("结果可选合"))
  b.emit(instr_branch_error(value, ok_block, none_block))
  b.set_block(ok_block)
  let ok_raw = b.new_value(ok_ty)
  b.emit(instr_unwrap_normal(ok_raw, value))
  let converted = lower_coerce(self, b, ok_raw, ok_ty, to_inner, meta)
  let some = self.lower_option_some(b, converted, option_ty, meta)
  b.emit(instr_slot_write(slot, some))
  b.emit(instr_jump(merge, []))
  b.set_block(none_block)
  let none = self.lower_option_none(b, option_ty, meta)
  b.emit(instr_slot_write(slot, none))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(option_ty)
  b.emit(instr_slot_read(out, slot))
  out
}

///|
/// 对数组做元素类型协调：逐项读取、转换并写入新数组。
fn LowerCtx::lower_array_elem_coerce(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  from_elem : Ty,
  to_elem : Ty,
  to_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  if lower_ty_equal(from_elem, to_elem) {
    let raw = lower_coerce(self, b, value, @ir.TArray(from_elem), @ir.TRawPtr, meta)
    return lower_coerce(self, b, raw, @ir.TRawPtr, to_ty, meta)
  }
  let len = b.new_value(ty_i64())
  b.emit(instr_array_len(len, value))
  let result = b.new_value(to_ty)
  b.emit(instr_array_new(result, len))
  let idx_slot = b.add_slot(self.fresh("元素转换索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("元素转换条件"))
  let body_block = b.add_block(b.fresh_label("元素转换体"))
  let exit_block = b.add_block(b.fresh_label("元素转换出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let idx = b.new_value(ty_i64())
  b.emit(instr_slot_read(idx, idx_slot))
  let cond = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cond, idx, len))
  b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
  b.set_block(body_block)
  let element = b.new_value(from_elem)
  b.emit(instr_array_get(element, value, idx))
  let converted = lower_coerce(self, b, element, from_elem, to_elem, meta)
  b.emit(instr_array_set(result, idx, converted))
  let next = b.new_value(ty_i64())
  b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
  b.emit(instr_slot_write(idx_slot, next))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  result
}

///|
/// 对可选值做元素类型协调：逐分支转换正常值，无值保持无值。
fn LowerCtx::lower_option_elem_coerce(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  from_inner : Ty,
  to_inner : Ty,
  to_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  if lower_ty_equal(from_inner, to_inner) {
    let raw = lower_coerce(self, b, value, @ir.TOption(from_inner), @ir.TRawPtr, meta)
    return lower_coerce(self, b, raw, @ir.TRawPtr, to_ty, meta)
  }
  let slot = b.add_slot(self.fresh("可选转换"), to_ty, true, false)
  let some_block = b.add_block(b.fresh_label("可选有值"))
  let none_block = b.add_block(b.fresh_label("可选无值"))
  let merge = b.add_block(b.fresh_label("可选合"))
  b.emit(instr_branch_error(value, some_block, none_block))
  b.set_block(some_block)
  let inner = b.new_value(from_inner)
  b.emit(instr_unwrap_normal(inner, value))
  let converted = lower_coerce(self, b, inner, from_inner, to_inner, meta)
  let some = self.lower_option_some(b, converted, to_ty, meta)
  b.emit(instr_slot_write(slot, some))
  b.emit(instr_jump(merge, []))
  b.set_block(none_block)
  let none = self.lower_option_none(b, to_ty, meta)
  b.emit(instr_slot_write(slot, none))
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(to_ty)
  b.emit(instr_slot_read(out, slot))
  out
}

///|
/// 按类型键查找实现方法：同时尝试全名、短名与布局名，兼容本包与导入类型登记方式。
fn LowerCtx::lower_find_impl_method(
  self : LowerCtx,
  ty : Ty,
  method : String,
) -> String? {
  let key = self.lower_value_type_key(ty)
  let short = last_type_name_segment(key)
  let candidates : Array[String] = [key]
  if short != key {
    candidates.push(short)
  }
  for alias in lower_impl_key_candidates(ty) {
    candidates.push(alias)
  }
  match ty {
    @ir.TEnum(id) | @ir.TStruct(id) => {
      let layout = self.layout_type_name(id)
      if layout.length() > 0 {
        candidates.push(layout)
        let layout_short = last_type_name_segment(layout)
        if layout_short != layout {
          candidates.push(layout_short)
        }
      }
    }
    _ => ()
  }
  let skip_short = key != short &&
    (self.struct_ids.get(short) is Some(_) ||
      self.enum_ids.get(short) is Some(_) ||
      self.error_ids.get(short) is Some(_) ||
      self.aliases.get(short) is Some(_))
  for candidate in candidates {
    if skip_short && candidate == short {
      continue
    }
    match self.impl_methods.get(candidate + "::" + method) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
/// 通过 Show::output 默认实现构造文本：创建 StringBuilder 记录器并调用类型的 output 实现。
fn LowerCtx::lower_show_output_to_string(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId? {
  let local_symbol = self.lower_find_impl_method(value_ty, "output")
  let mut linked_key = ""
  if local_symbol is None {
    let candidates = lower_impl_key_candidates(value_ty)
    let type_key = self.lower_value_type_key(value_ty)
    if !candidates.contains(type_key) {
      candidates.push(type_key)
    }
    let short_key = last_type_name_segment(type_key)
    if !candidates.contains(short_key) {
      candidates.push(short_key)
    }
    match value_ty {
      @ir.TEnum(id) | @ir.TStruct(id) => {
        let layout = self.layout_type_name(id)
        if layout.length() > 0 {
          let layout_short = last_type_name_segment(layout)
          if !candidates.contains(layout_short) {
            candidates.push(layout_short)
          }
        }
      }
      _ => ()
    }
    for candidate in candidates {
      if linked_key.length() > 0 {
        break
      }
      let suffix = "::#impl:" + candidate + "::output"
      for key in self.linked_signatures.keys() {
        if linked_key.length() == 0 && @pub.text_ends_with(key, suffix) {
          linked_key = key
        }
      }
    }
    if linked_key.length() == 0 {
      return None
    }
  }
  let symbol = match local_symbol {
    Some(found) => found
    None => linked_key
  }
  let (logger, logger_ty) = self.lower_string_builder_new(b, meta)
  let self_name = self.fresh("显示接收者")
  let self_slot = b.add_slot(self_name, value_ty, true, false)
  b.emit(instr_slot_write(self_slot, value))
  let logger_name = self.fresh("显示记录器")
  let logger_slot = b.add_slot(logger_name, logger_ty, true, false)
  b.emit(instr_slot_write(logger_slot, logger))
  let synthetic_env : Array[LowerVar] = []
  synthetic_env.push({
    name: self_name,
    slot: self_slot,
    ty: value_ty,
    mutable: true,
  })
  synthetic_env.push({
    name: logger_name,
    slot: logger_slot,
    ty: logger_ty,
    mutable: true,
  })
  let synthetic_args : Array[@sem.Expr] = [
    { kind: @sem.ExprKind::Var(self_name), meta },
    { kind: @sem.ExprKind::Var(logger_name), meta },
  ]
  let synthetic_call : @sem.CallExpr = {
    callee: { kind: @sem.ExprKind::Var(symbol), meta },
    args: synthetic_args,
    arg_labels: [None, None],
    arg_optionals: [false, false],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
  match self.trait_function_decls.get(symbol) {
    Some(decl) => {
      ignore(self.lower_trait_object_function_call(
        b, synthetic_env, synthetic_call, decl, meta, Some(@ir.TUnit),
      ))
    }
    None => if linked_key.length() > 0 {
      match self.linked_signatures.get(linked_key) {
        Some(decl) => {
          let temp_call_args : Array[@sem.Expr] = [{
            kind: @sem.ExprKind::Var(self_name), meta,
          }, {
            kind: @sem.ExprKind::Var(logger_name), meta,
          }]
          let temp_call : @sem.CallExpr = {
            callee: { kind: @sem.ExprKind::Var(logger_name), meta },
            args: temp_call_args,
            arg_labels: [None, None],
            arg_optionals: [false, false],
            style: @sem.CallStyle::Direct,
            type_args: [],
            meta,
          }
          ignore(self.lower_linked_call(
            b, synthetic_env, linked_key, decl, temp_call, meta,
          ))
        }
        None => return None
      }
    } else {
      match self.find_sig(symbol) {
        Some(sig) => {
          let (vals, tys) = self.lower_call_sig_arguments(
            b, synthetic_env, sig, synthetic_args, [None, None], [false, false],
            None, meta,
          )
          ignore(self.call_named(b, sig.name, vals, tys, meta, Some(@ir.TUnit)))
        }
        None => return None
      }
    }
  }
  let text = self.lower_string_builder_text(b, logger, meta)
  Some(text)
}

///|
/// 通过链接签名调用导入类型的 to_string。
fn LowerCtx::lower_linked_to_string(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId? {
  let type_key = self.lower_value_type_key(value_ty)
  let suffix = "::" + type_key + "::to_string"
  let mut found : String? = None
  for key in self.linked_signatures.keys() {
    if @pub.text_ends_with(key, suffix) && found is None {
      found = Some(key)
    }
  }
  match found {
    Some(key) => match self.linked_signatures.get(key) {
      Some(decl) => {
        let temp_name = self.fresh("文本接收者")
        let temp_slot = b.add_slot(temp_name, value_ty, true, false)
        b.emit(instr_slot_write(temp_slot, value))
        let synthetic_args : Array[@sem.Expr] = [{
          kind: @sem.ExprKind::Var(temp_name),
          meta,
        }]
        let synthetic_call : @sem.CallExpr = {
          callee: { kind: @sem.ExprKind::Var(temp_name), meta },
          args: synthetic_args,
          arg_labels: [None],
          arg_optionals: [],
          style: @sem.CallStyle::Direct,
          type_args: [],
          meta,
        }
        let temp_env : Array[LowerVar] = [{
          name: temp_name,
          slot: temp_slot,
          ty: value_ty,
          mutable: true,
        }]
        let (out, out_ty) = self.lower_linked_call(
          b, temp_env, key, decl, synthetic_call, meta,
        )
        Some(lower_coerce(self, b, out, out_ty, @ir.TText, meta))
      }
      None => None
    }
    None => None
  }
}

fn LowerCtx::to_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match ty {
    @ir.TText => value
    @ir.TStringView => lower_coerce(self, b, value, @ir.TStringView, @ir.TText, meta)
    @ir.TInt(@ir.I32, @ir.Signed) => self.runtime_call(b, "运行库_整数转文本", [value], @ir.TText, meta)
    @ir.TInt(@ir.I64, @ir.Signed) => self.runtime_call(b, "运行库_长整数转文本", [value], @ir.TText, meta)
    @ir.TInt(@ir.I64, @ir.Unsigned) =>
      self.runtime_call(b, "运行库_无符号长整数转文本", [value], @ir.TText, meta)
    @ir.TInt(_, _) => {
      let i64 = lower_coerce(self, b, value, ty, ty_i64(), meta)
      self.runtime_call(b, "运行库_长整数转文本", [i64], @ir.TText, meta)
    }
    @ir.TBool => self.runtime_call(b, "运行库_布尔转文本", [value], @ir.TText, meta)
    @ir.TUnit => {
      let idx = self.module.add_constant(@ir.CText("()"))
      let out = b.new_value(@ir.TText)
      b.emit(instr_const_text(out, idx))
      out
    }
    @ir.TChar =>
      self.runtime_call(b, "运行库_字符转文本", [value], @ir.TText, meta)
    @ir.TFloat(@ir.F64) => self.runtime_call(b, "运行库_浮点转文本", [value], @ir.TText, meta)
    @ir.TFloat(@ir.F32) => {
      let f64 = lower_coerce(self, b, value, @ir.TFloat(@ir.F32), ty_f64(), meta)
      self.runtime_call(b, "运行库_浮点转文本", [f64], @ir.TText, meta)
    }
    @ir.TError(_) => self.runtime_call(b, "运行库_错误转文本", [value], @ir.TText, meta)
    @ir.TRawPtr => {
      let i64 = lower_coerce(self, b, value, @ir.TRawPtr, ty_i64(), meta)
      self.runtime_call(b, "运行库_长整数转文本", [i64], @ir.TText, meta)
    }
    @ir.TAny => self.any_to_text(b, value, meta)
    @ir.TArray(elem) => self.sequence_to_text(b, value, @ir.TArray(elem), elem, meta)
    @ir.TFixedArray(elem, _) =>
      self.sequence_to_text(b, value, @ir.TFixedArray(elem, 0), elem, meta)
    @ir.TStruct(id) => if self.is_string_builder_ty(ty) {
      self.lower_string_builder_text(b, value, meta)
    } else {
      match self.lower_find_impl_method(ty, "to_string") {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let result = self.call_named(
              b, sig.name, [value], [ty], meta, Some(@ir.TText),
            )
            result.0
          }
          None => {
            self.report(meta, "输出缺少文本转换函数“" + symbol + "”。")
            let idx = self.module.add_constant(@ir.CText(""))
            let empty = b.new_value(@ir.TText)
            b.emit(instr_const_text(empty, idx))
            empty
          }
        }
        None => match self.lower_show_output_to_string(b, value, ty, meta) {
          Some(out) => out
          None => match self.lower_linked_to_string(b, value, ty, meta) {
            Some(out) => out
            None => {
              self.report(meta, "输出暂不支持类型“" + ty_name(ty) + "”。")
              let idx = self.module.add_constant(@ir.CText(""))
              let empty = b.new_value(@ir.TText)
              b.emit(instr_const_text(empty, idx))
              empty
            }
          }
        }
      }
    }
    _ => {
      match self.lower_find_impl_method(ty, "to_string") {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => {
            let result = self.call_named(
              b, sig.name, [value], [ty], meta, Some(@ir.TText),
            )
            result.0
          }
          None => {
            self.report(meta, "输出缺少文本转换函数“" + symbol + "”。")
            let idx = self.module.add_constant(@ir.CText(""))
            let empty = b.new_value(@ir.TText)
            b.emit(instr_const_text(empty, idx))
            empty
          }
        }
        None => match self.lower_show_output_to_string(b, value, ty, meta) {
          Some(out) => out
          None => match self.lower_linked_to_string(b, value, ty, meta) {
            Some(out) => out
            None => {
              self.report(meta, "输出暂不支持类型“" + ty_name(ty) + "”。")
              let idx = self.module.add_constant(@ir.CText(""))
              let empty = b.new_value(@ir.TText)
              b.emit(instr_const_text(empty, idx))
              empty
            }
          }
        }
      }
    }
  }
}
