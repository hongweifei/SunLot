///|
/// 降级内建方法：内建容器/文本接收者方法与限定标量静态方法调用。

///|
/// 处理内建容器、文本与标量接收者方法。
fn LowerCtx::lower_builtin_receiver_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let rv_ty = b.value_ty(receiver)
  match rv_ty {
    @ir.TArray(elem_ty) => {
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "filter" {
        return Some(self.lower_array_filter(b, env, receiver, elem_ty, call, meta, expected))
      }
      if name == "all" {
        return Some(self.lower_array_all(b, env, receiver, elem_ty, call, meta))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_数组长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "unsafe_get" || name == "get") && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组取", [receiver, index64], ty_i64(), meta,
        )
        let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        return Some((result, elem_ty))
      }
      if (name == "unsafe_set" || name == "set") && call.args.length() >= 2 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let (value, value_ty) = self.lower_expr(b, env, call.args[1], Some(elem_ty))
        let word = self.value_to_word(b, value, value_ty, meta)
        let _ = self.runtime_call(
          b, "运行库_数组置", [receiver, index64, word], @ir.TUnit, meta,
        )
        return Some((-1, @ir.TUnit))
      }
      if name == "push" && call.args.length() >= 1 {
        let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(elem_ty))
        let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
        let word = self.value_to_word(b, coerced, elem_ty, meta)
        let _ = self.runtime_call(
          b, "运行库_数组压入", [receiver, word], @ir.TRawPtr, meta,
        )
        return Some((-1, @ir.TUnit))
      }
      if name == "append" && call.args.length() >= 1 {
        let (other, other_ty) = self.lower_expr(b, env, call.args[0], None)
        match other_ty {
          @ir.TArray(_) | @ir.TFixedArray(_, _) => {
            let _ = self.runtime_call(
              b, "运行库_数组汇入", [receiver, other], @ir.TRawPtr, meta,
            )
            return Some((-1, @ir.TUnit))
          }
          _ => {
            self.report(meta, "追加方法需要数组实参。")
            return Some((-1, @ir.TUnit))
          }
        }
      }
      if name == "repeat" && call.args.length() >= 1 {
        let (count, count_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let count32 = lower_coerce(self, b, count, count_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组倍构", [receiver, count32], @ir.TRawPtr, meta,
        )
        let out_ty = @ir.TArray(elem_ty)
        let out = lower_coerce(self, b, raw, @ir.TRawPtr, out_ty, meta)
        return Some((out, out_ty))
      }
      if name == "join" && call.args.length() >= 1 {
        let (sep, sep_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let sep_text = lower_coerce(self, b, sep, sep_ty, @ir.TText, meta)
        let out = self.runtime_call(
          b, "运行库_表连接文本", [receiver, sep_text], @ir.TText, meta,
        )
        return Some((out, @ir.TText))
      }
    }
    @ir.TText => {
      if (name == "unsafe_get" || name == "at") && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_文本取码元", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I16, @ir.Unsigned)))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_文本长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if name == "trim" {
        let chars = match call_optional_arg(call, "chars", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TText))
            lower_coerce(self, b, v, vt, @ir.TText, meta)
          }
          None => {
            let idx = self.module.add_constant(@ir.CText("\t\n\r "))
            let v = b.new_value(@ir.TText)
            b.emit(instr_const_text(v, idx))
            v
          }
        }
        let out = self.runtime_call(b, "运行库_文本修剪", [receiver, chars], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "escape" {
        let quote = match call_optional_arg(call, "quote", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
            lower_coerce(self, b, v, vt, @ir.TBool, meta)
          }
          None => self.bool_const(b, true)
        }
        let out = self.runtime_call(b, "运行库_文本转义", [receiver, quote], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "repeat" && call.args.length() >= 1 {
        let (count, count_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let count32 = lower_coerce(self, b, count, count_ty, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_文本倍构", [receiver, count32], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "has_suffix" && call.args.length() >= 1 {
        let (suf, suf_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let suffix = lower_coerce(self, b, suf, suf_ty, @ir.TText, meta)
        let out = self.runtime_call(b, "运行库_尾段匹配", [receiver, suffix], @ir.TBool, meta)
        return Some((out, @ir.TBool))
      }
      if name == "strip_prefix" && call.args.length() >= 1 {
        let (pre, pre_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let prefix = lower_coerce(self, b, pre, pre_ty, @ir.TText, meta)
        let plen = self.runtime_call(b, "运行库_文本前缀长度", [receiver, prefix], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreaterEqual, cond, plen, zero))
        let slot = b.add_slot(self.fresh("去前缀结果"), @ir.TOption(@ir.TText), true, false)
        let yes_block = b.add_block(b.fresh_label("去前缀有"))
        let no_block = b.add_block(b.fresh_label("去前缀无"))
        let merge = b.add_block(b.fresh_label("去前缀合"))
        b.emit(instr_cond_jump(cond, yes_block, [], no_block, []))
        b.set_block(yes_block)
        let rest = self.runtime_call(b, "运行库_文本后缀", [receiver, plen], @ir.TText, meta)
        let some = self.lower_option_some(b, rest, @ir.TOption(@ir.TText), meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(no_block)
        let none = self.lower_option_none(b, @ir.TOption(@ir.TText), meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(@ir.TOption(@ir.TText))
        b.emit(instr_slot_read(out, slot))
        return Some((out, @ir.TOption(@ir.TText)))
      }
      if name == "strip_suffix" && call.args.length() >= 1 {
        let (suf, suf_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TText))
        let suffix = lower_coerce(self, b, suf, suf_ty, @ir.TText, meta)
        let matched = self.runtime_call(b, "运行库_尾段匹配", [receiver, suffix], @ir.TBool, meta)
        let slot = b.add_slot(self.fresh("去后缀结果"), @ir.TOption(@ir.TText), true, false)
        let yes_block = b.add_block(b.fresh_label("去后缀有"))
        let no_block = b.add_block(b.fresh_label("去后缀无"))
        let merge = b.add_block(b.fresh_label("去后缀合"))
        b.emit(instr_cond_jump(matched, yes_block, [], no_block, []))
        b.set_block(yes_block)
        let src_len = self.runtime_call(b, "运行库_文本长度", [receiver], ty_i32(), meta)
        let suf_len = self.runtime_call(b, "运行库_文本长度", [suffix], ty_i32(), meta)
        let diff = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntSub, diff, src_len, suf_len))
        let diff64 = lower_coerce(self, b, diff, ty_i32(), ty_i64(), meta)
        let zero64 = self.int_const(b, ty_i64(), 0L)
        let raw = self.runtime_call(
          b, "运行库_文本切片", [receiver, zero64, diff64], @ir.TRawPtr, meta,
        )
        let text = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TText, meta)
        let some = self.lower_option_some(b, text, @ir.TOption(@ir.TText), meta)
        b.emit(instr_slot_write(slot, some))
        b.emit(instr_jump(merge, []))
        b.set_block(no_block)
        let none = self.lower_option_none(b, @ir.TOption(@ir.TText), meta)
        b.emit(instr_slot_write(slot, none))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(@ir.TOption(@ir.TText))
        b.emit(instr_slot_read(out, slot))
        return Some((out, @ir.TOption(@ir.TText)))
      }
    }
    @ir.TBytes => {
      if name == "unsafe_get" && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_字节串取字节", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I8, @ir.Unsigned)))
      }
      if name == "map" {
        return Some(self.lower_sequence_map(b, env, receiver, rv_ty, call, meta, expected))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_字节串长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
    }
    @ir.TArrayView(elem_ty, mutability) => {
      if name == "length" || name == "长度" {
        let len = self.runtime_call(b, "运行库_数组视图长度", [receiver], ty_i32(), meta)
        return Some((len, ty_i32()))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_数组视图长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "get" || name == "unsafe_get") && call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
        let raw = self.runtime_call(
          b, "运行库_数组视图取", [receiver, index64], ty_i64(), meta,
        )
        let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
        return Some((result, elem_ty))
      }
      if (name == "set" || name == "unsafe_set") && call.args.length() >= 2 {
        if mutability is @ir.ViewMutable {
          let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
          let index64 = lower_coerce(self, b, index, index_ty, ty_i64(), meta)
          let (value, value_ty) = self.lower_expr(b, env, call.args[1], Some(elem_ty))
          let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
          let word = self.value_to_word(b, coerced, elem_ty, meta)
          let _ = self.runtime_call(
            b, "运行库_数组视图置", [receiver, index64, word], @ir.TUnit, meta,
          )
          return Some((-1, @ir.TUnit))
        }
        self.report(meta, "只读表视图不支持写入。")
        return Some((-1, @ir.TUnit))
      }
    }
    @ir.TStringView => {
      if name == "length" || name == "长度" {
        let len = self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
        return Some((len, ty_i32()))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_文本视图长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "get" || name == "at" || name == "unsafe_get") &&
        call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_文本视图取码元", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I16, @ir.Unsigned)))
      }
    }
    @ir.TBytesView => {
      if name == "length" || name == "长度" {
        let len = self.runtime_call(b, "运行库_字节视图长度", [receiver], ty_i32(), meta)
        return Some((len, ty_i32()))
      }
      if name == "is_empty" {
        let len = self.runtime_call(b, "运行库_字节视图长度", [receiver], ty_i32(), meta)
        let zero = self.int_const(b, ty_i32(), 0L)
        let out = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PEqual, out, len, zero))
        return Some((out, @ir.TBool))
      }
      if (name == "get" || name == "at" || name == "unsafe_get") &&
        call.args.length() >= 1 {
        let (index, index_ty) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
        let index32 = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
        let raw = self.runtime_call(
          b, "运行库_字节视图取字节", [receiver, index32], ty_i32(), meta,
        )
        let result = lower_coerce(
          self, b, raw, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        )
        return Some((result, @ir.TInt(@ir.I8, @ir.Unsigned)))
      }
    }
    @ir.TOption(ok_ty) => {
      if name == "unwrap_or" && call.args.length() >= 1 {
        let (fallback, fallback_ty) = self.lower_expr(b, env, call.args[0], Some(ok_ty))
        let default_val = lower_coerce(self, b, fallback, fallback_ty, ok_ty, meta)
        let slot = b.add_slot(self.fresh("取值结果"), ok_ty, true, false)
        let ok_block = b.add_block(b.fresh_label("取值有"))
        let err_block = b.add_block(b.fresh_label("取值无"))
        let merge = b.add_block(b.fresh_label("取值合"))
        b.emit(instr_branch_error(receiver, ok_block, err_block))
        b.set_block(ok_block)
        let ok_val = b.new_value(ok_ty)
        b.emit(instr_unwrap_normal(ok_val, receiver))
        b.emit(instr_slot_write(slot, ok_val))
        b.emit(instr_jump(merge, []))
        b.set_block(err_block)
        b.emit(instr_slot_write(slot, default_val))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(ok_ty)
        b.emit(instr_slot_read(out, slot))
        return Some((out, ok_ty))
      }
    }
    @ir.TErrorResult(ok_ty, _) => {
      if name == "unwrap_or" && call.args.length() >= 1 {
        let (fallback, fallback_ty) = self.lower_expr(b, env, call.args[0], Some(ok_ty))
        let default_val = lower_coerce(self, b, fallback, fallback_ty, ok_ty, meta)
        let slot = b.add_slot(self.fresh("取值结果"), ok_ty, true, false)
        let ok_block = b.add_block(b.fresh_label("取值有"))
        let err_block = b.add_block(b.fresh_label("取值无"))
        let merge = b.add_block(b.fresh_label("取值合"))
        b.emit(instr_branch_error(receiver, ok_block, err_block))
        b.set_block(ok_block)
        let ok_val = b.new_value(ok_ty)
        b.emit(instr_unwrap_normal(ok_val, receiver))
        b.emit(instr_slot_write(slot, ok_val))
        b.emit(instr_jump(merge, []))
        b.set_block(err_block)
        b.emit(instr_slot_write(slot, default_val))
        b.emit(instr_jump(merge, []))
        b.set_block(merge)
        let out = b.new_value(ok_ty)
        b.emit(instr_slot_read(out, slot))
        return Some((out, ok_ty))
      }
    }
    @ir.TChar => {
      if name == "escape" {
        let quote = match call_optional_arg(call, "quote", 0) {
          Some(expr) => {
            let (v, vt) = self.lower_expr(b, env, expr, Some(@ir.TBool))
            lower_coerce(self, b, v, vt, @ir.TBool, meta)
          }
          None => self.bool_const(b, true)
        }
        let code = lower_coerce(self, b, receiver, @ir.TChar, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_字符转义", [code, quote], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
    }
    @ir.TInt(width, signedness) => {
      if name == "to_hex" {
        let code = lower_coerce(self, b, receiver, rv_ty, ty_i32(), meta)
        let out = self.runtime_call(b, "运行库_字节转十六进制", [code], @ir.TText, meta)
        return Some((out, @ir.TText))
      }
      if name == "abs" {
        if signedness is @ir.Signed && width != @ir.I8 {
          let zero = self.int_const(b, ty_i32(), 0L)
          let wide = lower_coerce(self, b, receiver, rv_ty, ty_i32(), meta)
          let neg = b.new_value(ty_i32())
          b.emit(instr_int_neg(neg, wide))
          let less = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PLess, less, wide, zero))
          let chosen = self.lower_choose_value(b, less, neg, wide, ty_i32(), meta)
          let out = lower_coerce(self, b, chosen, ty_i32(), rv_ty, meta)
          return Some((out, rv_ty))
        }
        return Some((receiver, rv_ty))
      }
    }
    @ir.TFloat(@ir.F64) => {
      if name == "abs" {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, receiver))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let out = b.new_value(@ir.TFloat(@ir.F64))
        b.emit(instr_convert(@ir.Bitcast, out, masked))
        return Some((out, @ir.TFloat(@ir.F64)))
      }
    }
    @ir.TFloat(@ir.F32) => {
      if name == "abs" {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, receiver))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let out = b.new_value(@ir.TFloat(@ir.F32))
        b.emit(instr_convert(@ir.Bitcast, out, masked))
        return Some((out, @ir.TFloat(@ir.F32)))
      }
    }
    _ => ()
  }
  None
}

///|
/// 处理限定标量静态方法调用，例如 Double::max、Int32::min。
fn LowerCtx::lower_qualified_scalar_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  let sep = associated_last_segment(name)
  if sep == name {
    return None
  }
  let mut cut = -1
  let chars = name.to_array()
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut < 0 {
    return None
  }
  let qualifier = String::from_array(chars[0:cut])
  let method_name = String::from_array(chars[(cut + 2):chars.length()])
  let target_ty : Ty? = match qualifier {
    "Int32" | "Int" | "整数" => Some(ty_i32())
    "Int64" | "长整数" => Some(ty_i64())
    "Int16" | "整数16" => Some(@ir.TInt(@ir.I16, @ir.Signed))
    "UInt16" | "无符号整数16" => Some(@ir.TInt(@ir.I16, @ir.Unsigned))
    "UInt32" | "UInt" | "无符号整数32" => Some(ty_u32())
    "UInt64" | "无符号整数64" => Some(ty_u64())
    "Byte" | "字节" => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
    "Double" | "数值" | "浮点数" => Some(@ir.TFloat(@ir.F64))
    "Float" => Some(@ir.TFloat(@ir.F32))
    _ => None
  }
  let ty = match target_ty {
    Some(found) => found
    None => return None
  }
  if method_name == "to_hex" && call.args.length() == 1 {
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let coerced = lower_coerce(self, b, value, value_ty, ty, meta)
    let code = lower_coerce(self, b, coerced, ty, ty_i32(), meta)
    let out = self.runtime_call(b, "运行库_字节转十六进制", [code], @ir.TText, meta)
    return Some((out, @ir.TText))
  }
  if method_name == "abs" && call.args.length() == 1 {
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let coerced = lower_coerce(self, b, value, value_ty, ty, meta)
    match ty {
      @ir.TInt(_, signedness) => if signedness is @ir.Signed {
        let zero = self.int_const(b, ty, 0L)
        let less = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, less, coerced, zero))
        let neg = b.new_value(ty)
        b.emit(instr_int_neg(neg, coerced))
        let chosen = self.lower_choose_value(b, less, neg, coerced, ty, meta)
        return Some((chosen, ty))
      } else {
        return Some((coerced, ty))
      }
      @ir.TFloat(@ir.F64) => {
        let bits = b.new_value(ty_i64())
        b.emit(instr_convert(@ir.Bitcast, bits, coerced))
        let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
        let masked = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(ty)
        b.emit(instr_convert(@ir.Bitcast, result, masked))
        return Some((result, ty))
      }
      @ir.TFloat(@ir.F32) => {
        let bits = b.new_value(ty_i32())
        b.emit(instr_convert(@ir.Bitcast, bits, coerced))
        let mask = self.int_const(b, ty_i32(), 2147483647L)
        let masked = b.new_value(ty_i32())
        b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
        let result = b.new_value(ty)
        b.emit(instr_convert(@ir.Bitcast, result, masked))
        return Some((result, ty))
      }
      _ => return Some((coerced, ty))
    }
  }
  if (method_name == "max" || method_name == "min") && call.args.length() == 2 {
    let (left, left_ty) = self.lower_expr(b, env, call.args[0], Some(ty))
    let (right, right_ty) = self.lower_expr(b, env, call.args[1], Some(ty))
    let lv = lower_coerce(self, b, left, left_ty, ty, meta)
    let rv = lower_coerce(self, b, right, right_ty, ty, meta)
    let cond = b.new_value(@ir.TBool)
    let pred = if method_name == "max" { @ir.PGreaterEqual } else { @ir.PLessEqual }
    match ty {
      @ir.TFloat(_) => b.emit(instr_float_cmp(pred, cond, lv, rv))
      _ => b.emit(instr_int_cmp(pred, cond, lv, rv))
    }
    let chosen = self.lower_choose_value(b, cond, lv, rv, ty, meta)
    return Some((chosen, ty))
  }
  None
}
