// SunLot 降级层 · 职责：中文表层的短路真值逻辑与内部中文调用。
//
// 中文表层的且、并且、而且、或、或者 短路求值并返回决定结果的操作数；
// 要么 按两侧真值求异或。内部调用名称由解析器直接生成，不参与用户名称解析，
// 只在本模块与语义层按名称识别。

///|
/// 按中文真值把值转换为条件：假与空为假，其余为真。
fn LowerCtx::lower_sun_truthy(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
) -> @ir.ValueId {
  let _ = self
  match value_ty {
    @ir.TBool => value
    @ir.TUnit => self.bool_const(b, false)
    _ => self.bool_const(b, true)
  }
}

///|
/// 中文且与或：左侧先求值，左侧已决定结果时不求值右侧，返回操作数。
fn LowerCtx::lower_sun_logic(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  bin : @sem.BinaryExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let result_ty = match self.checked_type_of(meta) {
    Some(ty) => ty
    None =>
      match expected {
        Some(ty) => ty
        None =>
          match self.infer_expr_type(env, bin.left) {
            Some(ty) => ty
            None => @ir.TBool
          }
      }
  }
  let (left, left_ty) = self.lower_expr(b, env, bin.left, Some(result_ty))
  let left_value = lower_coerce(self, b, left, left_ty, result_ty, meta)
  let condition = self.lower_sun_truthy(b, left_value, result_ty)
  let slot = b.add_slot(self.fresh("中文逻辑值"), result_ty, true, false)
  let right_block = b.add_block(b.fresh_label("中文逻辑右值"))
  let left_block = b.add_block(b.fresh_label("中文逻辑左值"))
  let merge_block = b.add_block(b.fresh_label("中文逻辑合"))
  if bin.op == @sem.BinaryOp::And {
    b.emit(instr_cond_jump(condition, right_block, [], left_block, []))
  } else {
    b.emit(instr_cond_jump(condition, left_block, [], right_block, []))
  }
  b.set_block(right_block)
  let (right, right_ty) = self.lower_expr(b, env, bin.right, Some(result_ty))
  let right_value = lower_coerce(self, b, right, right_ty, result_ty, meta)
  b.emit(instr_slot_write(slot, right_value))
  b.emit(instr_jump(merge_block, []))
  b.set_block(left_block)
  b.emit(instr_slot_write(slot, left_value))
  b.emit(instr_jump(merge_block, []))
  b.set_block(merge_block)
  let result = b.new_value(result_ty)
  b.emit(instr_slot_read(result, slot))
  (result, result_ty)
}

///|
/// 中文要么：两侧按真值求异或，两侧都必须求值。
fn LowerCtx::lower_cn_either(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 2 {
    self.report(meta, "「要么」句式需要两个操作数。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let (left, left_ty) = self.lower_expr(b, env, call.args[0], None)
  let (right, right_ty) = self.lower_expr(b, env, call.args[1], None)
  let left_truth = self.lower_sun_truthy(b, left, left_ty)
  let right_truth = self.lower_sun_truthy(b, right, right_ty)
  let any = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolOr, any, left_truth, right_truth))
  let both = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, both, left_truth, right_truth))
  let not_both = b.new_value(@ir.TBool)
  b.emit(instr_bool_not(not_both, both))
  let result = b.new_value(@ir.TBool)
  b.emit(instr_bool_bin(@ir.BoolAnd, result, any, not_both))
  (result, @ir.TBool)
}

///|
/// 内部中文调用降级：要么目前由本模块处理，其余调用由后续批次补齐。
fn LowerCtx::lower_sun_internal_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match name {
    "__中文要么" => self.lower_cn_either(b, env, call, meta)
    "__中文属于" => self.lower_cn_membership(b, env, call, meta)
    "__中文类型判断" => self.lower_cn_type_test(b, env, call, meta)
    "__中文不是" => {
      let (value, ty) = self.lower_cn_type_test(b, env, call, meta)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(out, value))
      (out, ty)
    }
    _ => {
      self.report(meta, "内部中文调用“" + name + "”尚未接入降级。")
      (self.bool_const(b, false), @ir.TBool)
    }
  }
}

///|
/// 中文容器内置降级：长度、项、取映射与映射含键。
fn LowerCtx::lower_sun_container_builtin(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  match name {
    "长度" => self.lower_sun_length(b, env, call, meta)
    "项" => self.lower_sun_item_get(b, env, call, meta)
    "取映射" => self.lower_sun_map_get(b, env, call, meta)
    "映射含键" => self.lower_sun_map_contains(b, env, call, meta)
    "类型" => self.lower_sun_type_name(b, env, call, meta)
    _ => {
      self.report(meta, "中文容器内置“" + name + "”尚未接入降级。")
      (lower_default_value(self, b, @ir.TAny, meta), @ir.TAny)
    }
  }
}

///|
/// 长度：文本按字符数、表按下标数、映射按键值对数；任意值按运行时种类分派。
fn LowerCtx::lower_sun_length(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 1 {
    self.report(meta, "「长度」需要且仅需要一个实参。")
    return (self.int_const(b, ty_i32(), 0L), ty_i32())
  }
  let (value, value_ty) = self.lower_expr(b, env, call.args[0], None)
  let result = match value_ty {
    @ir.TText => self.runtime_call(b, "运行库_文本长度", [value], ty_i32(), meta)
    @ir.TStringView =>
      self.runtime_call(b, "运行库_文本视图长度", [value], ty_i32(), meta)
    @ir.TBytes => self.runtime_call(b, "运行库_字节串长度", [value], ty_i32(), meta)
    @ir.TBytesView =>
      self.runtime_call(b, "运行库_字节视图长度", [value], ty_i32(), meta)
    @ir.TArray(_) => self.runtime_call(b, "运行库_数组长度", [value], ty_i32(), meta)
    @ir.TFixedArray(_, _) =>
      self.runtime_call(b, "运行库_定长数组长度", [value], ty_i32(), meta)
    @ir.TArrayView(_, _) =>
      self.runtime_call(b, "运行库_数组视图长度", [value], ty_i32(), meta)
    @ir.TMap(_, _) =>
      self.runtime_call(b, "运行库_映射长度", [value], ty_i32(), meta)
    @ir.TAny => {
      self.emit_position(b, meta)
      self.runtime_call(b, "运行库_动态长度", [self.any_raw(b, value)], ty_i32(), meta)
    }
    _ => {
      self.report(meta, "类型“" + ty_name(value_ty) + "”没有长度。")
      self.int_const(b, ty_i32(), 0L)
    }
  }
  (result, ty_i32())
}

///|
/// 项：序号从一算起，按元素类型返回；任意值按运行时种类分派。
fn LowerCtx::lower_sun_item_get(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 2 {
    self.report(meta, "「项」需要一个表实参与一个序号实参。")
    return (lower_default_value(self, b, @ir.TAny, meta), @ir.TAny)
  }
  let (table, table_ty) = self.lower_expr(b, env, call.args[0], None)
  let (index, index_ty) = self.lower_expr(b, env, call.args[1], Some(ty_i32()))
  let index = lower_coerce(self, b, index, index_ty, ty_i32(), meta)
  let one = self.int_const(b, ty_i32(), 1L)
  let zero_based = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntSub, zero_based, index, one))
  let elem_ty = match table_ty {
    @ir.TArray(elem) => elem
    @ir.TFixedArray(elem, _) => elem
    @ir.TAny => @ir.TAny
    _ => {
      self.report(meta, "「项」首实参必须为表。")
      @ir.TAny
    }
  }
  if ty_equal(table_ty, @ir.TAny) {
    self.emit_position(b, meta)
    let raw = self.runtime_call(
      b, "运行库_动态元素读取", [
        self.any_raw(b, table), zero_based,
      ], @ir.TRawPtr, meta,
    )
    let result = b.new_value(@ir.TAny)
    b.emit(instr_convert(@ir.PtrToRef, result, raw))
    return (result, @ir.TAny)
  }
  let i64_index = lower_coerce(self, b, zero_based, ty_i32(), ty_i64(), meta)
  let result = b.new_value(elem_ty)
  b.emit(instr_array_get(result, table, i64_index))
  (result, elem_ty)
}

///|
/// 取映射：按键取映射值，键类型不匹配时运行库报告。
fn LowerCtx::lower_sun_map_get(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 2 {
    self.report(meta, "「取映射」需要一个映射实参与一个键实参。")
    return (lower_default_value(self, b, @ir.TAny, meta), @ir.TAny)
  }
  let (map, map_ty) = self.lower_expr(b, env, call.args[0], None)
  let (key_ty, value_ty) = match map_ty {
    @ir.TMap(k, v) => (k, v)
    _ => (@ir.TAny, @ir.TAny)
  }
  if ty_equal(key_ty, @ir.TAny) || ty_equal(value_ty, @ir.TAny) {
    // 未标注键值类型的映射按运行时取值：键按实际类型装箱后取原始字，
    // 返回值按动态载荷拆箱，与雅言「未标注部分保留动态语义」一致。
    let (key, key_actual) = self.lower_expr(b, env, call.args[1], None)
    let key_word = if ty_equal(key_ty, @ir.TAny) {
      self.any_raw(b, self.box_any(b, key, key_actual, meta))
    } else {
      self.value_to_word(b, key, key_actual, meta)
    }
    let word = self.runtime_call(
      b, "运行库_映射取", [map, key_word], ty_i64(), meta,
    )
    let raw = b.new_value(@ir.TRawPtr)
    b.emit(instr_convert(@ir.IntToPtr, raw, word))
    let any_value = b.new_value(@ir.TAny)
    b.emit(instr_convert(@ir.PtrToRef, any_value, raw))
    return (any_value, @ir.TAny)
  }
  let (key, key_actual) = self.lower_expr(b, env, call.args[1], Some(key_ty))
  let key = lower_coerce(self, b, key, key_actual, key_ty, meta)
  let result = b.new_value(value_ty)
  b.emit(instr_map_get(result, map, key))
  (result, value_ty)
}

///|
/// 映射含键：按键判断映射是否含该键。
fn LowerCtx::lower_sun_map_contains(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 2 {
    self.report(meta, "「映射含键」需要一个映射实参与一个键实参。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let (map, map_ty) = self.lower_expr(b, env, call.args[0], None)
  let key_ty = match map_ty {
    @ir.TMap(k, _) => k
    _ => @ir.TAny
  }
  let (key, key_actual) = self.lower_expr(b, env, call.args[1], Some(key_ty))
  let key = lower_coerce(self, b, key, key_actual, key_ty, meta)
  let key_word = if ty_equal(key_ty, @ir.TAny) {
    self.any_raw(b, self.box_any(b, key, key_actual, meta))
  } else {
    self.value_to_word(b, key, key_ty, meta)
  }
  let result = self.runtime_call(
    b, "运行库_映射含键", [map, key_word], @ir.TBool, meta,
  )
  (result, @ir.TBool)
}

///|
/// 中文加号文本拼接：一侧为文本时另一侧转换为文本后连接。
fn LowerCtx::lower_sun_text_concat(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  bin : @sem.BinaryExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (left, left_ty) = self.lower_expr(b, env, bin.left, None)
  let (right, right_ty) = self.lower_expr(b, env, bin.right, None)
  let left_text = self.to_text(b, left, left_ty, meta)
  let right_text = self.to_text(b, right, right_ty, meta)
  let result = self.runtime_call(
    b, "运行库_文本连接", [left_text, right_text], @ir.TText, meta,
  )
  (result, @ir.TText)
}

///|
/// 中文值相等：文本按内容，标量按值，容器与具名对象按身份。
fn LowerCtx::lower_sun_value_equal(
  self : LowerCtx,
  b : FuncBuilder,
  left : @ir.ValueId,
  right : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match ty {
    @ir.TBool => {
      let both_true = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, both_true, left, right))
      let nl = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(nl, left))
      let nr = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(nr, right))
      let both_false = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, both_false, nl, nr))
      let out = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolOr, out, both_true, both_false))
      out
    }
    @ir.TText =>
      self.runtime_call(b, "运行库_文本相等", [left, right], @ir.TBool, meta)
    @ir.TStringView =>
      self.runtime_call(b, "运行库_文本视图相等", [left, right], @ir.TBool, meta)
    @ir.TBytes =>
      self.runtime_call(b, "运行库_字节串相等", [left, right], @ir.TBool, meta)
    @ir.TBytesView =>
      self.runtime_call(b, "运行库_字节视图相等", [left, right], @ir.TBool, meta)
    @ir.TFloat(_) => {
      let out = b.new_value(@ir.TBool)
      b.emit(instr_float_cmp(@ir.PEqual, out, left, right))
      out
    }
    @ir.TInt(_, _) | @ir.TChar | @ir.TRawPtr => {
      let out = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, out, left, right))
      out
    }
    _ => {
      let lp = lower_coerce(self, b, left, ty, @ir.TRawPtr, meta)
      let rp = lower_coerce(self, b, right, ty, @ir.TRawPtr, meta)
      let li = lower_coerce(self, b, lp, @ir.TRawPtr, ty_i64(), meta)
      let ri = lower_coerce(self, b, rp, @ir.TRawPtr, ty_i64(), meta)
      let out = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, out, li, ri))
      out
    }
  }
}

///|
/// 中文属于：主语只求值一次，候选按书写顺序短路比较。
fn LowerCtx::lower_cn_membership(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() < 2 {
    self.report(meta, "「属于」句需要主语与至少一个候选值。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let (subject, subject_ty) = self.lower_expr(b, env, call.args[0], None)
  let slot = b.add_slot(self.fresh("属于结果"), @ir.TBool, true, false)
  b.emit(instr_slot_write(slot, self.bool_const(b, false)))
  let merge = b.add_block(b.fresh_label("属于合"))
  let next_blocks : Array[@ir.BlockId] = []
  for _ in 1..<call.args.length() {
    next_blocks.push(b.add_block(b.fresh_label("属于续")))
  }
  for i in 1..<call.args.length() {
    if i > 1 {
      b.set_block(next_blocks[i - 2])
    }
    let (candidate, candidate_ty) = self.lower_expr(
      b, env, call.args[i], Some(subject_ty),
    )
    let value = lower_coerce(self, b, candidate, candidate_ty, subject_ty, meta)
    let eq = self.lower_sun_value_equal(b, subject, value, subject_ty, meta)
    let hit = b.add_block(b.fresh_label("属于命中"))
    b.emit(instr_cond_jump(eq, hit, [], next_blocks[i - 1], []))
    b.set_block(hit)
    b.emit(instr_slot_write(slot, self.bool_const(b, true)))
    b.emit(instr_jump(merge, []))
  }
  b.set_block(next_blocks[next_blocks.length() - 1])
  b.emit(instr_jump(merge, []))
  b.set_block(merge)
  let result = b.new_value(@ir.TBool)
  b.emit(instr_slot_read(result, slot))
  (result, @ir.TBool)
}

///|
/// 中文类型判断：具体类型按静态身份折叠，不同类型恒假。
fn LowerCtx::lower_cn_type_test(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 2 {
    self.report(meta, "中文类型判断需要一个主语与一个类型名。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let (subject, subject_ty) = self.lower_expr(b, env, call.args[0], None)
  let type_name = match call.args[1].kind {
    @sem.ExprKind::Var(target) => target
    _ => {
      self.report(meta, "类型判断的目标必须是类型名。")
      ""
    }
  }
  // 细化类型的判断句按校验谓词判定：静态类型已是该细化类型时折叠为真，
  // 否则运行时执行校验谓词；其他类型仍按静态身份折叠。
  if self.refined_runtime.get(type_name) is Some(_) {
    match self.lower_refined_test(
      b, subject, subject_ty, type_name, call.args[0].meta, meta,
    ) {
      Some(cond) => return (cond, @ir.TBool)
      None => ()
    }
  }
  // 主语静态类型为任意时按运行时类型键比较，与雅言「只有静态类型为任意时
  // 才在运行时比较类型键」一致。
  if ty_equal(subject_ty, @ir.TAny) {
    return (self.lower_any_type_test(b, subject, type_name, meta), @ir.TBool)
  }
  let folded = self.fold_sun_type_test(subject_ty, type_name, meta)
  (self.bool_const(b, folded), @ir.TBool)
}

///|
/// 任意值的类型判断：具名类型按运行时类型标识比较，内建类型按种类标签比较。
fn LowerCtx::lower_any_type_test(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  type_name : String,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let raw = self.any_raw(b, value)
  let target = self.resolve_type({
    kind: @sem.TypeKind::Named(type_name, None, []),
    meta,
  })
  match target {
    @ir.TStruct(_) | @ir.TEnum(_) | @ir.TError(Some(_)) => {
      let expected = self.int_const(b, ty_i64(), any_type_id_word(target))
      self.runtime_call(
        b, "运行库_动态判定类型", [raw, expected], @ir.TBool, meta,
      )
    }
    _ => {
      let tag = self.int_const(b, ty_i32(), any_tag_of_ty(target).to_int64())
      self.runtime_call(b, "运行库_动态判定标签", [raw, tag], @ir.TBool, meta)
    }
  }
}

///|
/// 静态类型判断：内建类型与具名类型按身份比较，互不相同的具名类型为假。
fn LowerCtx::fold_sun_type_test(
  self : LowerCtx,
  subject_ty : Ty,
  type_name : String,
  meta : @sem.NodeMeta,
) -> Bool {
  if type_name.length() == 0 {
    return false
  }
  let target = self.resolve_type({
    kind: @sem.TypeKind::Named(type_name, None, []),
    meta,
  })
  if ty_equal(subject_ty, target) {
    return true
  }
  match (self.sun_named_identity(subject_ty), self.sun_named_identity(target)) {
    (Some(a), Some(b)) => a != b
    _ => false
  }
}

///|
/// 具名类型身份键；无身份的类型返回空。
fn LowerCtx::sun_named_identity(self : LowerCtx, ty : Ty) -> String? {
  match ty {
    @ir.TStruct(id) => Some("记录:" + self.struct_name_of(id))
    @ir.TEnum(id) => Some("枚举:" + self.enum_name_of(id))
    @ir.TError(Some(id)) => Some("错误:" + self.error_owner_name(id))
    _ => None
  }
}

///|
/// 类型名的规范全名：定宽整数使用完整规范名，其余类型使用中文显示名。
fn canonical_type_name(ty : Ty) -> String {
  match ty {
    @ir.TUnit => "空"
    @ir.TBool => "真伪"
    @ir.TInt(width, signedness) =>
      match (signedness, width) {
        (@ir.Signed, @ir.I8) => "八位有符号整数"
        (@ir.Signed, @ir.I16) => "十六位有符号整数"
        (@ir.Signed, @ir.I32) => "三十二位有符号整数"
        (@ir.Signed, @ir.I64) => "六十四位有符号整数"
        (@ir.Unsigned, @ir.I8) => "八位无符号整数"
        (@ir.Unsigned, @ir.I16) => "十六位无符号整数"
        (@ir.Unsigned, @ir.I32) => "三十二位无符号整数"
        (@ir.Unsigned, @ir.I64) => "六十四位无符号整数"
      }
    @ir.TFloat(@ir.F32) => "单精度数值"
    @ir.TFloat(@ir.F64) => "数值"
    @ir.TChar => "字符"
    @ir.TText => "文本"
    @ir.TStringView => "文本视图"
    @ir.TBytes => "字节串"
    @ir.TBytesView => "字节视图"
    @ir.TRawPtr => "地址"
    @ir.TAny => "任意"
    @ir.TArray(_) => "表"
    @ir.TFixedArray(_, _) => "定长表"
    @ir.TArrayView(_, _) => "表视图"
    @ir.TMap(_, _) => "映射"
    @ir.TOption(_) => "可选"
    @ir.TErrorResult(_, _) => "成败"
    @ir.TTuple(_) => "元组"
    @ir.TRefCell(_) => "引用"
    @ir.TError(_) => "错误"
    _ => "任意"
  }
}

///|
/// 类型内置：静态类型直接给出规范全名；任意值按运行时种类给出类型名。
fn LowerCtx::lower_sun_type_name(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if call.args.length() != 1 {
    self.report(meta, "「类型」需要且仅需要一个实参。")
    let empty = self.module.add_constant(@ir.CText(""))
    let out = b.new_value(@ir.TText)
    b.emit(instr_const_text(out, empty))
    return (out, @ir.TText)
  }
  let (value, value_ty) = self.lower_expr(b, env, call.args[0], None)
  if ty_equal(value_ty, @ir.TAny) {
    let text = self.runtime_call(
      b, "运行库_动态类型名称", [self.any_raw(b, value)], @ir.TText, meta,
    )
    return (text, @ir.TText)
  }
  let name = match value_ty {
    @ir.TStruct(id) => self.struct_name_of(id)
    @ir.TEnum(id) => self.enum_name_of(id)
    _ => canonical_type_name(value_ty)
  }
  let index = self.module.add_constant(@ir.CText(name))
  let out = b.new_value(@ir.TText)
  b.emit(instr_const_text(out, index))
  (out, @ir.TText)
}
