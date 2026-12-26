///|
/// 降级正则与词法匹配：正则文本/模式匹配与词法匹配表达式。

fn LowerCtx::lower_regex_literal(
  self : LowerCtx,
  b : FuncBuilder,
  pattern : String,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let _ = meta
  let index = self.module.add_constant(@ir.CText(pattern))
  let value = b.new_value(@ir.TText)
  b.emit(instr_const_text(value, index))
  (value, @ir.TText)
}

fn regex_pattern_unsupported(pattern : String) -> String? {
  let chars = pattern.to_array()
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\\' {
      i = i + 2
      continue
    }
    if ch == '[' {
      i = i + 1
      while i < chars.length() && chars[i] != ']' {
        if chars[i] == '\\' {
          i = i + 1
        }
        i = i + 1
      }
      if i < chars.length() {
        i = i + 1
      }
      continue
    }
    if ch == '(' || ch == ')' {
      return Some("分组")
    }
    if ch == '|' {
      return Some("分支选择")
    }
    if ch == '{' || ch == '}' {
      return Some("重复次数")
    }
    i = i + 1
  }
  None
}

fn LowerCtx::lower_regex_match(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  rm : @sem.RegexMatchExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (subject, subject_ty) = self.lower_expr(b, env, rm.expr, Some(@ir.TText))
  let subject_text = lower_coerce(self, b, subject, subject_ty, @ir.TText, meta)
  let pattern = self.lower_regex_literal(b, rm.pattern, meta).0
  match regex_pattern_unsupported(rm.pattern) {
    Some(feature) => {
      self.report(meta, "正则模式包含尚未支持的构造：" + feature + "。")
    }
    None => ()
  }
  if rm.bindings.length() > 0 {
    self.report(meta, "正则捕获绑定尚未支持。")
  }
  let result = self.runtime_call(
    b, "运行库_正则匹配", [subject_text, pattern], @ir.TBool, meta,
  )
  (result, @ir.TBool)
}

fn LowerCtx::lower_lex_case_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  subject : @ir.ValueId,
  prefix_len : @ir.ValueId,
  case : @sem.LexMatchCase,
  result_ty : Ty,
  result_slot : @ir.SlotId,
  merge : @ir.BlockId,
  meta : @sem.NodeMeta,
) -> Unit {
  let body_env = env.copy()
  match case.after_name {
    Some(name) => {
      let suffix = self.runtime_call(
        b, "运行库_文本后缀", [subject, prefix_len], @ir.TText, meta,
      )
      let slot = b.add_slot(name, @ir.TText, true, false)
      b.emit(instr_slot_write(slot, suffix))
      body_env.push({
        name: name,
        slot: slot,
        ty: @ir.TText,
        mutable: false,
      })
    }
    None => ()
  }
  for capture in case.captures {
    let matched_text = self.runtime_call(
      b, "运行库_提取片段", [subject, self.int_const(b, ty_i32(), 0L), prefix_len], @ir.TText, meta,
    )
    let slot = b.add_slot(self.fresh(capture.name), @ir.TText, true, false)
    b.emit(instr_slot_write(slot, matched_text))
    body_env.push({
      name: capture.name,
      slot: slot,
      ty: @ir.TText,
      mutable: false,
    })
  }
  let (value, value_ty) = self.lower_expr(b, body_env, case.body, Some(result_ty))
  // 泛型可失败分支体（如 unexpected_char）语义上已确定结果类型，可失败标记
  // 由当前函数错误效应承担；无论正常载荷是目标类型还是未定泛型，都展开正常值。
  let (value, value_ty) = match value_ty {
    @ir.TErrorResult(inner_ok, _) if
      ty_equal(result_ty, inner_ok) || ty_equal(inner_ok, @ir.TRawPtr) =>
      (self.implicit_unwrap_error(b, value, inner_ok, meta), inner_ok)
    _ => (value, value_ty)
  }
  if !b.current_terminated() {
    if ty_equal(result_ty, @ir.TUnit) {
      b.emit(instr_jump(merge, []))
    } else {
      let coerced = lower_coerce(self, b, value, value_ty, result_ty, meta)
      b.emit(instr_slot_write(result_slot, coerced))
      b.emit(instr_jump(merge, []))
    }
  }
}

fn LowerCtx::lower_lex_match(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lm : @sem.LexMatchExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  self.lower_lex_match_dynamic(b, env, lm, meta, expected, lm.streaming)
}

///|
/// 构造无实参合成调用，供词法扫描通过 Scannable 特质协议读取输入与游标。
fn make_empty_lex_call(meta : @sem.NodeMeta) -> @sem.CallExpr {
  {
    callee: { kind: @sem.ExprKind::Var(""), meta },
    args: [],
    arg_labels: [],
    arg_optionals: [],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
}

///|
/// 通过特质协议调用 `scan_input`、`scan_cursor` 或 `set_scan_cursor`。
fn LowerCtx::lower_scannable_protocol_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  method_name : String,
  arg_exprs : Array[@sem.Expr],
  labels : Array[String?],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty)? {
  let empty = make_empty_lex_call(meta)
  let call : @sem.CallExpr = {
    ..empty,
    args: arg_exprs,
    arg_labels: labels,
  }
  self.lower_trait_dispatch_core(
    b, env, receiver, receiver_ty, method_name, arg_exprs, labels,
    [], meta, None,
  )
}

///|
/// 流式词法扫描：按 Scannable 协议读取输入和游标，用运行库正则计算最长前缀，
/// 选定分支后写回结束游标再执行分支主体；无匹配时回退游标并进入通配分支。
fn LowerCtx::lower_lex_match_dynamic(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lm : @sem.LexMatchExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
  streaming : Bool,
) -> (@ir.ValueId, Ty) {
  let (receiver, receiver_ty) = if streaming {
    self.lower_expr(b, env, lm.subject, None)
  } else {
    let (raw, raw_ty) = self.lower_expr(b, env, lm.subject, Some(@ir.TText))
    (lower_coerce(self, b, raw, raw_ty, @ir.TText, meta), @ir.TText)
  }
  let (input_view, input_view_ty) = if receiver_ty is @ir.TStringView {
    (receiver, @ir.TStringView)
  } else if receiver_ty is @ir.TText {
    let view = lower_coerce(self, b, receiver, @ir.TText, @ir.TStringView, meta)
    (view, @ir.TStringView)
  } else {
    match self.lower_scannable_protocol_call(
      b, env, receiver, receiver_ty, "scan_input", [], [], meta,
    ) {
      Some(found) => found
      None => {
        self.report(meta, "流式词法扫描目标必须实现 Scannable::scan_input。")
        (lower_default_value(self, b, @ir.TStringView, meta), @ir.TStringView)
      }
    }
  }
  let (cursor_val, cursor_ty) = if receiver_ty is @ir.TStringView ||
    receiver_ty is @ir.TText || !streaming {
    (self.int_const(b, ty_i32(), 0L), ty_i32())
  } else {
    match self.lower_scannable_protocol_call(
      b, env, receiver, receiver_ty, "scan_cursor", [], [], meta,
    ) {
      Some(found) => found
      None => {
        self.report(meta, "流式词法扫描目标必须实现 Scannable::scan_cursor。")
        (self.int_const(b, ty_i32(), 0L), ty_i32())
      }
    }
  }
  let cursor = lower_coerce(self, b, cursor_val, cursor_ty, ty_i32(), meta)
  let input_text = lower_coerce(
    self, b, input_view, input_view_ty, @ir.TText, meta,
  )
  let rest_text = self.runtime_call(
    b, "运行库_文本后缀", [input_text, cursor], @ir.TText, meta,
  )
  let result_ty = match expected {
    Some(t) => t
    None => match self.checked_type_of(meta) {
      Some(t) => t
      None => if lm.cases.length() > 0 {
        match self.infer_expr_type(env, lm.cases[0].body) {
          Some(t) => t
          None => @ir.TUnit
        }
      } else {
        @ir.TUnit
      }
    }
  }
  let unit_result = ty_equal(result_ty, @ir.TUnit)
  let result_slot = if unit_result {
    @ir.SlotId::from_int(-1)
  } else {
    let slot = b.add_slot(self.fresh("词法值"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  let best_len_slot = b.add_slot(self.fresh("词法最长"), ty_i32(), true, false)
  let best_case_slot = b.add_slot(self.fresh("词法分支"), ty_i32(), true, false)
  let neg_one = self.int_const(b, ty_i32(), -1L)
  b.emit(instr_slot_write(best_len_slot, neg_one))
  b.emit(instr_slot_write(best_case_slot, neg_one))
  let mut wildcard : Int? = None
  let mut case_index = 0
  for case in lm.cases {
    match case.pattern {
      None => if wildcard is None { wildcard = Some(case_index) }
      Some(pattern) => {
        let pattern_val = self.lower_regex_literal(b, pattern, meta).0
        let matched = self.runtime_call(
          b, "运行库_正则前缀长度", [rest_text, pattern_val], ty_i32(), meta,
        )
        let current_best = b.new_value(ty_i32())
        b.emit(instr_slot_read(current_best, best_len_slot))
        let better = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, better, matched, current_best))
        let update_block = b.add_block(b.fresh_label("词法更优"))
        let skip_block = b.add_block(b.fresh_label("词法不优"))
        let merged = b.add_block(b.fresh_label("词法评比合"))
        b.emit(instr_cond_jump(better, update_block, [], skip_block, []))
        b.set_block(update_block)
        b.emit(instr_slot_write(best_len_slot, matched))
        let idx_val = self.int_const(b, ty_i32(), case_index.to_int64())
        b.emit(instr_slot_write(best_case_slot, idx_val))
        b.emit(instr_jump(merged, []))
        b.set_block(skip_block)
        b.emit(instr_jump(merged, []))
        b.set_block(merged)
      }
    }
    case_index = case_index + 1
  }
  let selected_len = b.new_value(ty_i32())
  b.emit(instr_slot_read(selected_len, best_len_slot))
  let selected_case = b.new_value(ty_i32())
  b.emit(instr_slot_read(selected_case, best_case_slot))
  let zero = self.int_const(b, ty_i32(), 0L)
  let has_match = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PGreaterEqual, has_match, selected_len, zero))
  let match_block = b.add_block(b.fresh_label("词法命中"))
  let wildcard_block = b.add_block(b.fresh_label("词法通配"))
  let merge = b.add_block(b.fresh_label("词法合"))
  b.emit(instr_cond_jump(has_match, match_block, [], wildcard_block, []))
  // 命中分支：写回 cursor + matched_len，再按分支序号执行对应主体。
  b.set_block(match_block)
  let end_cursor = b.new_value(ty_i32())
  b.emit(instr_int_bin(@ir.IntAdd, end_cursor, cursor, selected_len))
  let end_slot = b.add_slot(self.fresh("词法游标"), ty_i32(), true, false)
  b.emit(instr_slot_write(end_slot, end_cursor))
  let end_var = "词法游标_" + end_slot.to_int().to_string()
  let end_env = env.copy()
  end_env.push({
    name: end_var,
    slot: end_slot,
    ty: ty_i32(),
    mutable: true,
  })
  let end_expr : @sem.Expr = {
    kind: @sem.ExprKind::Var(end_var),
    meta,
  }
  if streaming && !(receiver_ty is @ir.TStringView || receiver_ty is @ir.TText) {
    ignore(self.lower_scannable_protocol_call(
      b, end_env, receiver, receiver_ty, "set_scan_cursor", [end_expr], [None], meta,
    ))
  }
  let mut arm_index = 0
  for case in lm.cases {
    if case.pattern is Some(_) {
      let idx_val = self.int_const(b, ty_i32(), arm_index.to_int64())
      let is_this = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, is_this, selected_case, idx_val))
      let this_block = b.add_block(b.fresh_label("词法臂"))
      let next_block = b.add_block(b.fresh_label("词法下臂"))
      b.emit(instr_cond_jump(is_this, this_block, [], next_block, []))
      b.set_block(this_block)
      self.lower_lex_case_body(
        b, env, rest_text, selected_len, case, result_ty, result_slot, merge, meta,
      )
      b.set_block(next_block)
    }
    arm_index = arm_index + 1
  }
  // 所有模式分支都未匹配时，当前块落到通配分支或诊断无匹配。
  b.emit(instr_jump(wildcard_block, []))
  // 通配分支：回退游标到起始位置后执行通配主体。
  b.set_block(wildcard_block)
  match wildcard {
    Some(index) => {
      let start_slot = b.add_slot(self.fresh("词法起点值"), ty_i32(), true, false)
      b.emit(instr_slot_write(start_slot, cursor))
      let start_var = "词法起点_" + start_slot.to_int().to_string()
      let start_expr : @sem.Expr = {
        kind: @sem.ExprKind::Var(start_var),
        meta,
      }
      let start_env = env.copy()
      start_env.push({
        name: start_var,
        slot: start_slot,
        ty: ty_i32(),
        mutable: true,
      })
      if streaming && !(receiver_ty is @ir.TStringView || receiver_ty is @ir.TText) {
        ignore(self.lower_scannable_protocol_call(
          b, start_env, receiver, receiver_ty, "set_scan_cursor",
          [start_expr], [None], meta,
        ))
      }
      self.lower_lex_case_body(
        b, env, rest_text, zero, lm.cases[index], result_ty, result_slot,
        merge, meta,
      )
    }
    None => {
      self.emit_runtime_error(b, meta, 2, "R2001", "词法扫描无匹配分支。")
    }
  }
  b.set_block(merge)
  if unit_result {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}
