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
    (@ir.TErrorResult(ok_ty, _), _) if lower_ty_equal(ok_ty, to_ty) =>
      ctx.implicit_unwrap_error(b, value, ok_ty, meta)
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
    _ => {
      ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为“" + ty_name(to_ty) + "”。")
      value
    }
  }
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

///|
/// 把容器或动态值装箱后调用动态文本化，输出与运行时一致的中文表示。
fn LowerCtx::dynamic_text_of(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  _value_ty : Ty,
  tag : Int,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let tag_value = self.int_const(b, ty_i32(), tag.to_int64())
  let type_id = self.int_const(b, ty_i64(), 0L)
  let payload = lower_coerce(self, b, value, _value_ty, ty_i64(), meta)
  let boxed = self.runtime_call(
    b, "运行库_动态装箱", [tag_value, type_id, payload], @ir.TRawPtr, meta,
  )
  let text = self.runtime_call(b, "运行库_动态转文本", [boxed], @ir.TText, meta)
  (text, @ir.TText)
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
    @ir.TInt(_, _) => {
      let i64 = lower_coerce(self, b, value, ty, ty_i64(), meta)
      self.runtime_call(b, "运行库_长整数转文本", [i64], @ir.TText, meta)
    }
    @ir.TBool => self.runtime_call(b, "运行库_布尔转文本", [value], @ir.TText, meta)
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
    @ir.TArray(elem) => {
      let text = self.dynamic_text_of(b, value, @ir.TArray(elem), 7, meta)
      text.0
    }
    @ir.TFixedArray(elem, _) => {
      let text = self.dynamic_text_of(b, value, @ir.TFixedArray(elem, 0), 7, meta)
      text.0
    }
    @ir.TMap(_, _) => {
      let text = self.dynamic_text_of(b, value, ty, 8, meta)
      text.0
    }
    @ir.TStruct(id) => if id == self.string_builder_layout {
      let text = b.new_value(@ir.TText)
      b.emit(instr_struct_get(text, value, 0))
      text
    } else {
      let type_key = self.lower_value_type_key(ty)
      let method_key = type_key + "::to_string"
      match self.impl_methods.get(method_key) {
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
    _ => {
      let type_key = self.lower_value_type_key(ty)
      let method_key = type_key + "::to_string"
      match self.impl_methods.get(method_key) {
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
