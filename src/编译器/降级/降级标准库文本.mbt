///|
/// 标准库文本与数组辅助降级：字符串解析、查找/替换/分割/修剪与迭代物化。

///|
/// 降低文本实参为拥有所有权的文本。
fn LowerCtx::lower_text_arg(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let (raw, ty) = self.lower_expr(b, env, expr, None)
  self.lower_text_source(b, raw, ty, meta)
}

///|
/// 构造解析失败的错误结果。
fn LowerCtx::lower_parse_failure(
  self : LowerCtx,
  b : FuncBuilder,
  ret_ty : Ty,
  message : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let zero = self.int_const(b, ty_i64(), 0L)
  let empty_code = self.text_constant(b, "")
  let raw = self.runtime_call(
    b, "运行库_构造错误", [zero, empty_code, message, zero], @ir.TRawPtr, meta,
  )
  let err = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TError(None), meta)
  let ok = lower_default_value(self, b, ret_ty, meta)
  let res_ty = @ir.TErrorResult(ret_ty, [])
  let res = b.new_value(res_ty)
  b.emit(instr_new_error_result(res, ok, err))
  res
}

///|
/// 降低 `@string.parse_int/parse_int64/parse_uint/parse_uint64/parse_bool/parse_double`。
fn LowerCtx::lower_string_parse_builtin(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  func : @builtin.BuiltinFunction,
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let call : @sem.CallExpr = {
    callee: @sem.Expr::{ kind: @sem.ExprKind::Var(""), meta },
    args,
    arg_labels: [],
    arg_optionals: [],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
  let member = match func {
    @builtin.BuiltinFunction::StringParseInt => "parse_int"
    @builtin.BuiltinFunction::StringParseInt64 => "parse_int64"
    @builtin.BuiltinFunction::StringParseUint => "parse_uint"
    @builtin.BuiltinFunction::StringParseUint64 => "parse_uint64"
    @builtin.BuiltinFunction::StringParseBool => "parse_bool"
    _ => "parse_double"
  }
  let integer_ret : Ty? = match member {
    "parse_int" => Some(ty_i32())
    "parse_int64" => Some(ty_i64())
    "parse_uint" => Some(ty_u32())
    "parse_uint64" => Some(ty_u64())
    _ => None
  }
  match integer_ret {
    Some(ret_ty) => {
      if call.args.length() < 1 {
        self.report(meta, "文本解析需要源文本实参。")
        let res_ty = @ir.TErrorResult(ret_ty, [])
        return (lower_default_value(self, b, res_ty, meta), res_ty)
      }
      let source = self.lower_text_arg(b, env, call.args[0], meta)
      let radix_expr = match call_optional_arg(call, "radix", 1) {
        Some(_) => call_optional_arg(call, "radix", 1)
        None => call_optional_arg(call, "base", 1)
      }
      let radix = match radix_expr {
        Some(expr) => {
          let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
          lower_coerce(self, b, v, vt, ty_i32(), meta)
        }
        None => self.int_const(b, ty_i32(), 0L)
      }
      let signed = self.bool_const(
        b, member == "parse_int" || member == "parse_int64",
      )
      let width = self.int_const(
        b, ty_i32(), if member == "parse_int64" || member == "parse_uint64" { 64L } else { 32L },
      )
      let raw = self.runtime_call(
        b, "运行库_文本转数", [source, radix, signed, width], @ir.TRawPtr, meta,
      )
      let arr_ty = @ir.TArray(ty_i64())
      let arr = lower_coerce(self, b, raw, @ir.TRawPtr, arr_ty, meta)
      let zero64 = self.int_const(b, ty_i64(), 0L)
      let one64 = self.int_const(b, ty_i64(), 1L)
      let status = b.new_value(ty_i64())
      b.emit(instr_array_get(status, arr, zero64))
      let value = b.new_value(ty_i64())
      b.emit(instr_array_get(value, arr, one64))
      let ok_cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, ok_cond, status, zero64))
      let res_ty = @ir.TErrorResult(ret_ty, [])
      let slot = b.add_slot(self.fresh("解析结果"), res_ty, true, false)
      let ok_block = b.add_block(b.fresh_label("解析成功"))
      let err_block = b.add_block(b.fresh_label("解析失败"))
      let merge = b.add_block(b.fresh_label("解析合"))
      b.emit(instr_cond_jump(ok_cond, ok_block, [], err_block, []))
      b.set_block(ok_block)
      let ok_value = lower_coerce(self, b, value, ty_i64(), ret_ty, meta)
      let zero_err = lower_default_value(self, b, @ir.TError(None), meta)
      let res = b.new_value(res_ty)
      b.emit(instr_new_error_result(res, ok_value, zero_err))
      b.emit(instr_slot_write(slot, res))
      b.emit(instr_jump(merge, []))
      b.set_block(err_block)
      let one_status = self.int_const(b, ty_i64(), 1L)
      let two_status = self.int_const(b, ty_i64(), 2L)
      let syntax_cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, syntax_cond, status, one_status))
      let range_cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, range_cond, status, two_status))
      let syn_idx = self.module.add_constant(@ir.CText("invalid syntax"))
      let syn_val = b.new_value(@ir.TText)
      b.emit(instr_const_text(syn_val, syn_idx))
      let rng_idx = self.module.add_constant(@ir.CText("value out of range"))
      let rng_val = b.new_value(@ir.TText)
      b.emit(instr_const_text(rng_val, rng_idx))
      let base_idx = self.module.add_constant(@ir.CText("invalid base"))
      let base_val = b.new_value(@ir.TText)
      b.emit(instr_const_text(base_val, base_idx))
      let inner = self.lower_choose_value(b, range_cond, rng_val, base_val, @ir.TText, meta)
      let msg = self.lower_choose_value(b, syntax_cond, syn_val, inner, @ir.TText, meta)
      let failure = self.lower_parse_failure(b, ret_ty, msg, meta)
      b.emit(instr_slot_write(slot, failure))
      b.emit(instr_jump(merge, []))
      b.set_block(merge)
      let out = b.new_value(res_ty)
      b.emit(instr_slot_read(out, slot))
      return (out, res_ty)
    }
    None => ()
  }
  if member == "parse_bool" {
    let ret_ty = @ir.TBool
    let res_ty = @ir.TErrorResult(ret_ty, [])
    if call.args.length() < 1 {
      self.report(meta, "布尔解析需要源文本实参。")
      return (lower_default_value(self, b, res_ty, meta), res_ty)
    }
    let source = self.lower_text_arg(b, env, call.args[0], meta)
    let status = self.runtime_call(b, "运行库_文本解析布尔", [source], ty_i32(), meta)
    let zero = self.int_const(b, ty_i32(), 0L)
    let ok_cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, ok_cond, status, zero))
    let slot = b.add_slot(self.fresh("布尔结果"), res_ty, true, false)
    let ok_block = b.add_block(b.fresh_label("布尔成功"))
    let err_block = b.add_block(b.fresh_label("布尔失败"))
    let merge = b.add_block(b.fresh_label("布尔合"))
    b.emit(instr_cond_jump(ok_cond, ok_block, [], err_block, []))
    b.set_block(ok_block)
    let one = self.int_const(b, ty_i32(), 1L)
    let flag = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, flag, status, one))
    let zero_err = lower_default_value(self, b, @ir.TError(None), meta)
    let res = b.new_value(res_ty)
    b.emit(instr_new_error_result(res, flag, zero_err))
    b.emit(instr_slot_write(slot, res))
    b.emit(instr_jump(merge, []))
    b.set_block(err_block)
    let idx = self.module.add_constant(@ir.CText("invalid syntax"))
    let msg = b.new_value(@ir.TText)
    b.emit(instr_const_text(msg, idx))
    let failure = self.lower_parse_failure(b, ret_ty, msg, meta)
    b.emit(instr_slot_write(slot, failure))
    b.emit(instr_jump(merge, []))
    b.set_block(merge)
    let out = b.new_value(res_ty)
    b.emit(instr_slot_read(out, slot))
    return (out, res_ty)
  }
  if member == "parse_double" {
    let ret_ty = @ir.TFloat(@ir.F64)
    let res_ty = @ir.TErrorResult(ret_ty, [])
    if call.args.length() < 1 {
      self.report(meta, "浮点解析需要源文本实参。")
      return (lower_default_value(self, b, res_ty, meta), res_ty)
    }
    let source = self.lower_text_arg(b, env, call.args[0], meta)
    let status = self.runtime_call(b, "运行库_文本转浮点状态", [source], ty_i32(), meta)
    let zero = self.int_const(b, ty_i32(), 0L)
    let ok_cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, ok_cond, status, zero))
    let slot = b.add_slot(self.fresh("浮点结果"), res_ty, true, false)
    let ok_block = b.add_block(b.fresh_label("浮点成功"))
    let err_block = b.add_block(b.fresh_label("浮点失败"))
    let merge = b.add_block(b.fresh_label("浮点合"))
    b.emit(instr_cond_jump(ok_cond, ok_block, [], err_block, []))
    b.set_block(ok_block)
    let value = self.runtime_call(b, "运行库_文本转浮点值", [source], ret_ty, meta)
    let zero_err = lower_default_value(self, b, @ir.TError(None), meta)
    let res = b.new_value(res_ty)
    b.emit(instr_new_error_result(res, value, zero_err))
    b.emit(instr_slot_write(slot, res))
    b.emit(instr_jump(merge, []))
    b.set_block(err_block)
    let two = self.int_const(b, ty_i32(), 2L)
    let range_cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, range_cond, status, two))
    let rng_idx = self.module.add_constant(@ir.CText("value out of range"))
    let rng_val = b.new_value(@ir.TText)
    b.emit(instr_const_text(rng_val, rng_idx))
    let syn_idx = self.module.add_constant(@ir.CText("invalid syntax"))
    let syn_val = b.new_value(@ir.TText)
    b.emit(instr_const_text(syn_val, syn_idx))
    let msg = self.lower_choose_value(b, range_cond, rng_val, syn_val, @ir.TText, meta)
    let failure = self.lower_parse_failure(b, ret_ty, msg, meta)
    b.emit(instr_slot_write(slot, failure))
    b.emit(instr_jump(merge, []))
    b.set_block(merge)
    let out = b.new_value(res_ty)
    b.emit(instr_slot_read(out, slot))
    return (out, res_ty)
  }
  self.report(meta, "文本解析内建收到未知解析种类。")
  let res_ty = @ir.TErrorResult(ty_i32(), [])
  (lower_default_value(self, b, res_ty, meta), res_ty)
}

///|
/// 构造文本分割结果的惰性迭代闭包。
fn LowerCtx::make_text_split_iterator(
  self : LowerCtx,
  b : FuncBuilder,
  segments : @ir.ValueId,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let option_ty = @ir.TOption(@ir.TStringView)
  let iter_ty = @ir.TFunc([], option_ty, [])
  let box_ty = @ir.TArray(ty_i64())
  let tuple_ty = @ir.TTuple([@ir.TArray(@ir.TText), box_ty])
  let name = self.fresh("分割迭代")
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  let env_slot = cb.add_param("环境", @ir.TRawPtr)
  let env_val = cb.new_value(@ir.TRawPtr)
  cb.emit(instr_slot_read(env_val, env_slot))
  let tuple_val = lower_coerce(self, cb, env_val, @ir.TRawPtr, tuple_ty, meta)
  let arr_val = cb.new_value(@ir.TArray(@ir.TText))
  cb.emit(instr_tuple_get(arr_val, tuple_val, 0))
  let box_val = cb.new_value(box_ty)
  cb.emit(instr_tuple_get(box_val, tuple_val, 1))
  let zero64 = self.int_const(cb, ty_i64(), 0L)
  let idx_val = cb.new_value(ty_i64())
  cb.emit(instr_array_get(idx_val, box_val, zero64))
  let len32 = cb.new_value(ty_i32())
  cb.emit(instr_array_len(len32, arr_val))
  let len64 = lower_coerce(self, cb, len32, ty_i32(), ty_i64(), meta)
  let cond = cb.new_value(@ir.TBool)
  cb.emit(instr_int_cmp(@ir.PLess, cond, idx_val, len64))
  let some_block = cb.add_block(cb.fresh_label("分割有"))
  let none_block = cb.add_block(cb.fresh_label("分割无"))
  let merge = cb.add_block(cb.fresh_label("分割合"))
  let slot = cb.add_slot(self.fresh("分割项"), option_ty, true, false)
  cb.emit(instr_cond_jump(cond, some_block, [], none_block, []))
  cb.set_block(some_block)
  let text = cb.new_value(@ir.TText)
  cb.emit(instr_array_get(text, arr_val, idx_val))
  let view = lower_coerce(self, cb, text, @ir.TText, @ir.TStringView, meta)
  let some = self.lower_option_some(cb, view, option_ty, meta)
  cb.emit(instr_slot_write(slot, some))
  let one64 = self.int_const(cb, ty_i64(), 1L)
  let next = cb.new_value(ty_i64())
  cb.emit(instr_int_bin(@ir.IntAdd, next, idx_val, one64))
  cb.emit(instr_array_set(box_val, zero64, next))
  cb.emit(instr_jump(merge, []))
  cb.set_block(none_block)
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_slot_write(slot, none))
  cb.emit(instr_jump(merge, []))
  cb.set_block(merge)
  let out = cb.new_value(option_ty)
  cb.emit(instr_slot_read(out, slot))
  cb.emit(instr_return(out))
  let func_index = self.module.add_function(cb.finish())
  let box = b.new_value(box_ty)
  let one_len = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_array_new(box, one_len))
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_array_set(box, zero, zero))
  let env_tuple = b.new_value(tuple_ty)
  b.emit(instr_tuple_new(env_tuple, [segments, box]))
  let env_ptr = lower_coerce(self, b, env_tuple, tuple_ty, @ir.TRawPtr, meta)
  let closure_val = b.new_value(iter_ty)
  b.emit(instr_closure_new(closure_val, func_index, env_ptr))
  let iter_elem = match option_ty {
    @ir.TOption(e) => e
    _ => @ir.TRawPtr
  }
  self.wrap_iter_closure(b, closure_val, iter_elem, meta)
}

///|
/// 降低文本接收者的替换、分割、查找、包含与子串方法。
fn LowerCtx::lower_text_extension_method(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  rv_ty : Ty,
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let _ = expected
  if name == "trim_start" || name == "trim_end" || name == "trim_space" {
    let source = self.lower_text_source(b, receiver, rv_ty, meta)
    let chars = if name == "trim_space" {
      let idx = self.module.add_constant(@ir.CText("\t\n\r "))
      let v = b.new_value(@ir.TText)
      b.emit(instr_const_text(v, idx))
      v
    } else {
      let expr = match call_optional_arg(call, "chars", 0) {
        Some(found) => Some(found)
        None => call_optional_arg(call, "char_set", 0)
      }
      match expr {
        Some(arg) => self.lower_text_arg(b, env, arg, meta)
        None => {
          let idx = self.module.add_constant(@ir.CText("\t\n\r "))
          let v = b.new_value(@ir.TText)
          b.emit(instr_const_text(v, idx))
          v
        }
      }
    }
    let runtime_name = if name == "trim_start" {
      "运行库_文本左修剪"
    } else if name == "trim_end" {
      "运行库_文本右修剪"
    } else {
      "运行库_文本修剪"
    }
    let trimmed = self.runtime_call(b, runtime_name, [source, chars], @ir.TText, meta)
    let out = lower_coerce(self, b, trimmed, @ir.TText, @ir.TStringView, meta)
    return Some((out, @ir.TStringView))
  }
  if name == "replace" || name == "replace_all" {
    let source = self.lower_text_source(b, receiver, rv_ty, meta)
    let old_arg = match call_optional_arg(call, "old", 0) {
      Some(found) => Some(found)
      None => call_optional_arg(call, "from", 0)
    }
    let new_arg = match call_optional_arg(call, "new", 1) {
      Some(found) => Some(found)
      None => call_optional_arg(call, "to", 1)
    }
    let old_expr = match old_arg {
      Some(found) => found
      None => {
        self.report(meta, "文本替换缺少旧片段实参。")
        return Some((lower_default_value(self, b, @ir.TText, meta), @ir.TText))
      }
    }
    let new_expr = match new_arg {
      Some(found) => found
      None => {
        self.report(meta, "文本替换缺少新片段实参。")
        return Some((lower_default_value(self, b, @ir.TText, meta), @ir.TText))
      }
    }
    let old = self.lower_text_arg(b, env, old_expr, meta)
    let fresh = self.lower_text_arg(b, env, new_expr, meta)
    let all = self.bool_const(b, name == "replace_all")
    let replaced = self.runtime_call(
      b, "运行库_文本替换", [source, old, fresh, all], @ir.TText, meta,
    )
    if rv_ty is @ir.TStringView {
      let out = lower_coerce(self, b, replaced, @ir.TText, @ir.TStringView, meta)
      return Some((out, @ir.TStringView))
    }
    return Some((replaced, @ir.TText))
  }
  if name == "split" {
    if call.args.length() < 1 {
      self.report(meta, "文本分割需要分隔符实参。")
      return Some((lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr))
    }
    let source = self.lower_text_source(b, receiver, rv_ty, meta)
    let sep = self.lower_text_arg(b, env, call.args[0], meta)
    let raw = self.runtime_call(
      b, "运行库_文本分割", [source, sep], @ir.TRawPtr, meta,
    )
    let seg_ty = @ir.TArray(@ir.TText)
    let segments = lower_coerce(self, b, raw, @ir.TRawPtr, seg_ty, meta)
    return Some(self.make_text_split_iterator(b, segments, meta))
  }
  if name == "contains_code_unit" && call.args.length() >= 1 {
    // 按码元逐位扫描文本或文本视图，命中即返回真。
    let (needle, needle_ty) = self.lower_expr(
      b, env, call.args[0], Some(@ir.TInt(@ir.I16, @ir.Unsigned)),
    )
    let unit_needle = lower_coerce(
      self, b, needle, needle_ty, @ir.TInt(@ir.I16, @ir.Unsigned), meta,
    )
    let target = lower_coerce(
      self, b, unit_needle, @ir.TInt(@ir.I16, @ir.Unsigned), ty_i32(), meta,
    )
    let source = self.lower_text_owner(b, receiver, rv_ty, meta)
    let base = if rv_ty is @ir.TStringView {
      lower_coerce(
        self, b, self.lower_text_view_base(b, receiver, meta), ty_i64(), ty_i32(), meta,
      )
    } else {
      self.int_const(b, ty_i32(), 0L)
    }
    let limit = if rv_ty is @ir.TStringView {
      let end_word = self.lower_text_view_end_word(b, receiver, meta)
      lower_coerce(self, b, end_word, ty_i64(), ty_i32(), meta)
    } else {
      let len = b.new_value(ty_i32())
      b.emit(instr_text_len(len, source))
      len
    }
    let idx_slot = b.add_slot(self.fresh("码元查找索引"), ty_i32(), true, false)
    let found_slot = b.add_slot(self.fresh("码元查找命中"), @ir.TBool, true, false)
    let zero = self.int_const(b, ty_i32(), 0L)
    b.emit(instr_slot_write(idx_slot, base))
    b.emit(instr_slot_write(found_slot, self.bool_const(b, false)))
    let cond_block = b.add_block(b.fresh_label("码元查找条件"))
    let body_block = b.add_block(b.fresh_label("码元查找体"))
    let hit_block = b.add_block(b.fresh_label("码元查找命中块"))
    let next_block = b.add_block(b.fresh_label("码元查找下"))
    let exit_block = b.add_block(b.fresh_label("码元查找出"))
    b.emit(instr_jump(cond_block, []))
    b.set_block(cond_block)
    let idx = b.new_value(ty_i32())
    b.emit(instr_slot_read(idx, idx_slot))
    let cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PLess, cond, idx, limit))
    b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
    b.set_block(body_block)
    let unit = self.runtime_call(b, "运行库_文本取码元", [source, idx], ty_i32(), meta)
    let same = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, same, unit, target))
    b.emit(instr_cond_jump(same, hit_block, [], next_block, []))
    b.set_block(hit_block)
    b.emit(instr_slot_write(found_slot, self.bool_const(b, true)))
    b.emit(instr_jump(exit_block, []))
    b.set_block(next_block)
    let one = self.int_const(b, ty_i32(), 1L)
    let next = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
    b.emit(instr_slot_write(idx_slot, next))
    b.emit(instr_jump(cond_block, []))
    b.set_block(exit_block)
    let out = b.new_value(@ir.TBool)
    b.emit(instr_slot_read(out, found_slot))
    return Some((out, @ir.TBool))
  }
  if name == "contains" || name == "find" {
    if call.args.length() < 1 {
      self.report(meta, "文本查找需要目标实参。")
      return Some((lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr))
    }
    if name == "contains" {
      let result = self.lower_text_contains_arg(
        b, env, receiver, rv_ty, call, meta,
      )
      return Some(result)
    }
    let source = self.lower_text_owner(b, receiver, rv_ty, meta)
    let (raw, raw_ty) = self.lower_expr(b, env, call.args[0], None)
    let needle = self.lower_text_owner(b, raw, raw_ty, meta)
    let base = if rv_ty is @ir.TStringView {
      self.lower_text_view_base(b, receiver, meta)
    } else {
      self.int_const(b, ty_i64(), 0L)
    }
    let base32 = lower_coerce(self, b, base, ty_i64(), ty_i32(), meta)
    let end_limit = if rv_ty is @ir.TStringView {
      let base64 = base
      let end_word = self.lower_text_view_end_word(b, receiver, meta)
      let span = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntSub, span, end_word, base64))
      lower_coerce(self, b, span, ty_i64(), ty_i32(), meta)
    } else {
      let l = b.new_value(ty_i32())
      b.emit(instr_text_len(l, source))
      l
    }
    let start = if rv_ty is @ir.TStringView {
      base32
    } else {
      self.int_const(b, ty_i32(), 0L)
    }
    let idx_abs = self.runtime_call(
      b, "运行库_文本查找", [source, start, needle], ty_i32(), meta,
    )
    let needle_len = self.runtime_call(
      b, "运行库_文本长度", [needle], ty_i32(), meta,
    )
    let match_end = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntAdd, match_end, idx_abs, needle_len))
    let within = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PLessEqual, within, match_end, end_limit))
    let not_found = b.new_value(@ir.TBool)
    let zero_neg = self.int_const(b, ty_i32(), -1L)
    b.emit(instr_int_cmp(@ir.PLess, not_found, idx_abs, zero_neg))
    let outside = b.new_value(@ir.TBool)
    b.emit(instr_bool_not(outside, within))
    let reject = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolOr, reject, not_found, outside))
    let idx_abs2 = self.lower_choose_value(
      b, reject, zero_neg, idx_abs, ty_i32(), meta,
    )
    let idx = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntSub, idx, idx_abs2, start))
    let option_ty = @ir.TOption(ty_i32())
    let zero2 = self.int_const(b, ty_i32(), 0L)
    let cond = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, cond, idx, zero2))
    let slot = b.add_slot(self.fresh("查找结果"), option_ty, true, false)
    let some_block = b.add_block(b.fresh_label("查找有"))
    let none_block = b.add_block(b.fresh_label("查找无"))
    let merge = b.add_block(b.fresh_label("查找合"))
    b.emit(instr_cond_jump(cond, some_block, [], none_block, []))
    b.set_block(some_block)
    let some = self.lower_option_some(b, idx, option_ty, meta)
    b.emit(instr_slot_write(slot, some))
    b.emit(instr_jump(merge, []))
    b.set_block(none_block)
    let none = self.lower_option_none(b, option_ty, meta)
    b.emit(instr_slot_write(slot, none))
    b.emit(instr_jump(merge, []))
    b.set_block(merge)
    let out = b.new_value(option_ty)
    b.emit(instr_slot_read(out, slot))
    return Some((out, option_ty))
  }
  if name == "substring" && rv_ty is @ir.TText {
    let source = receiver
    let len32 = self.runtime_call(b, "运行库_文本长度", [source], ty_i32(), meta)
    let start_expr = call_optional_arg(call, "start", 0)
    let end_expr = call_optional_arg(call, "end", 1)
    let start32 = match start_expr {
      Some(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
        lower_coerce(self, b, v, vt, ty_i32(), meta)
      }
      None => self.int_const(b, ty_i32(), 0L)
    }
    let end32 = match end_expr {
      Some(expr) => {
        let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
        lower_coerce(self, b, v, vt, ty_i32(), meta)
      }
      None => len32
    }
    let slice_len = b.new_value(ty_i32())
    b.emit(instr_int_bin(@ir.IntSub, slice_len, end32, start32))
    let out = self.runtime_call(
      b, "运行库_提取片段", [source, start32, slice_len], @ir.TText, meta,
    )
    return Some((out, @ir.TText))
  }
  None
}
