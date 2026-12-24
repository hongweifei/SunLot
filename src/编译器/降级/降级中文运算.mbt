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
  let folded = self.fold_sun_type_test(subject_ty, type_name, meta)
  (self.bool_const(b, folded), @ir.TBool)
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
