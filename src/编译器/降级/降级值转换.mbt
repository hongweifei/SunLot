///|
/// 降级值转换：默认值、类型强制转换与文本化。

fn lower_default_value(ctx : LowerCtx, b : FuncBuilder, ty : Ty, meta : @sem.NodeMeta) -> Int {
  match ty {
    @ir.TUnit => -1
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
      b.emit(instr_convert(@ir.IntToPtr, p, i, true))
      p
    }
    _ => {
      if is_managed(ty) {
        let i = b.new_value(ty_i64())
        b.emit(instr_const_int(i, 0L))
        let p = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.IntToPtr, p, i, true))
        let r = b.new_value(ty)
        b.emit(instr_convert(@ir.PtrToRef, r, p, true))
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

fn lower_coerce(
  ctx : LowerCtx,
  b : FuncBuilder,
  value : Int,
  from_ty : Ty,
  to_ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  if lower_ty_equal(from_ty, to_ty) {
    return value
  }
  match (from_ty, to_ty) {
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
      b.emit(instr_convert(op, v, value, is_signed(ts)))
      v
    }
    (@ir.TChar, @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.IntCast, v, value, true))
      v
    }
    (@ir.TInt(_, _), @ir.TChar) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.IntCast, v, value, true))
      v
    }
    (@ir.TInt(fw, fs), @ir.TFloat(_)) => {
      let v = b.new_value(to_ty)
      if !is_signed(fs) && int_width_bits(fw) < 64 {
        let wide_ty = @ir.TInt(@ir.I64, @ir.Signed)
        let widened = b.new_value(wide_ty)
        b.emit(instr_convert(@ir.IntZext, widened, value, false))
        b.emit(instr_convert(@ir.IntToFloat, v, widened, true))
      } else {
        b.emit(instr_convert(@ir.IntToFloat, v, value, is_signed(fs)))
      }
      v
    }
    (@ir.TFloat(_), @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatToInt, v, value, true))
      v
    }
    (@ir.TFloat(_), @ir.TFloat(_)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.FloatCast, v, value, true))
      v
    }
    (@ir.TRawPtr, @ir.TInt(_, _)) => {
      let v = b.new_value(to_ty)
      b.emit(instr_convert(@ir.PtrToInt, v, value, true))
      v
    }
    (@ir.TInt(_, _), @ir.TRawPtr) => {
      let v = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, v, value, true))
      v
    }
    (_, @ir.TRawPtr) => {
      if is_managed(from_ty) {
        let v = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, v, value, true))
        v
      } else {
        ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为原始指针。")
        value
      }
    }
    (@ir.TRawPtr, _) => {
      if is_managed(to_ty) {
        let v = b.new_value(to_ty)
        b.emit(instr_convert(@ir.PtrToRef, v, value, true))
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
    _ => {
      ctx.report(meta, "无法把“" + ty_name(from_ty) + "”转换为“" + ty_name(to_ty) + "”。")
      value
    }
  }
}


fn LowerCtx::to_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> Int {
  match ty {
    @ir.TText => value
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
        None => {
          self.report(meta, "输出暂不支持类型“" + ty_name(ty) + "”。")
          let idx = self.module.add_constant(@ir.CText(""))
          let empty = b.new_value(@ir.TText)
          b.emit(instr_const_text(empty, idx))
          empty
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
