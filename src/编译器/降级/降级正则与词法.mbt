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

fn LowerCtx::bind_named_slot(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  name : String,
  value : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> Unit {
  let _ = meta
  let slot = b.add_slot(name, ty, true, false)
  b.emit(instr_slot_write(slot, value))
  env.push({
    name: name,
    slot: slot,
    ty: ty,
    mutable: false,
  })
}

///|
/// 正则匹配 `subject =~ (pattern, before=b, after=a, alias=c)`：
/// 使用通用正则引擎搜索结果，成功路径写入真实区间绑定的文本变量。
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
  let result = self.runtime_call(
    b, "运行库_引擎正则搜索结果", [subject_text, pattern], @ir.TRawPtr, meta,
  )
  let found = self.runtime_call(
    b, "运行库_引擎正则有结果", [result], @ir.TBool, meta,
  )
  let empty_index = self.module.add_constant(@ir.CText(""))
  let empty_text = b.new_value(@ir.TText)
  b.emit(instr_const_text(empty_text, empty_index))
  // 先为全部捕获建立槽并写入失败路径默认空文本，命中路径再写真实结果，
  // 使条件作用域内变量在中间表示各汇合路径都有确定初始值。
  let pre_slots : Array[(String, String, Int, @ir.SlotId)] = []
  for binding in rm.bindings {
    match binding.binder {
      Some(name) => {
        let slot = b.add_slot(name, @ir.TText, true, false)
        b.emit(instr_slot_write(slot, empty_text))
        env.push({
          name: name,
          slot: slot,
          ty: @ir.TText,
          mutable: false,
        })
        pre_slots.push((binding.label, name, binding.group_index, slot))
      }
      None => ()
    }
  }
  let ok_block = b.add_block(b.fresh_label("正则命中"))
  let fail_block = b.add_block(b.fresh_label("正则未命中"))
  let merge_block = b.add_block(b.fresh_label("正则合"))
  b.emit(instr_cond_jump(found, ok_block, [], fail_block, []))
  b.set_block(ok_block)
  for entry in pre_slots {
    let (label, _name, group_index, slot) = entry
    let text = if label == "before" || label == "after" {
      if label == "before" {
        self.runtime_call(
          b, "运行库_引擎正则结果领先片段", [subject_text, result], @ir.TText, meta,
        )
      } else {
        self.runtime_call(
          b, "运行库_引擎正则结果尾随片段", [subject_text, result], @ir.TText, meta,
        )
      }
    } else {
      let group = self.int_const(b, ty_i32(), group_index.to_int64())
      self.runtime_call(
        b, "运行库_引擎正则结果取片段",
        [subject_text, result, group], @ir.TText, meta,
      )
    }
    b.emit(instr_slot_write(slot, text))
  }
  b.emit(instr_jump(merge_block, []))
  b.set_block(fail_block)
  b.emit(instr_jump(merge_block, []))
  b.set_block(merge_block)
  (found, @ir.TBool)
}

///|
/// 跳过字符类，返回其后的位置。
fn regex_skip_class(chars : Array[Char], start : Int) -> Int {
  let mut index = start + 1
  if index < chars.length() && chars[index] == '^' {
    index = index + 1
  }
  // 首个 `]` 视为字面字符
  if index < chars.length() && chars[index] == ']' {
    index = index + 1
  }
  while index < chars.length() {
    if chars[index] == '\\' {
      index = index + 2
    } else if chars[index] == ']' {
      return index + 1
    } else {
      index = index + 1
    }
  }
  chars.length()
}

///|
/// 跳过转义序列，返回其后的位置；`\xHH` 与 `\uHHHH` 按整体跳过。
fn regex_skip_escape(chars : Array[Char], start : Int) -> Int {
  let mut index = start + 2
  if index - 1 >= chars.length() {
    return chars.length()
  }
  match chars[start + 1] {
    'x' => {
      let mut count = 0
      while count < 2 && index < chars.length() {
        index = index + 1
        count = count + 1
      }
      index
    }
    'u' => {
      let mut count = 0
      while count < 4 && index < chars.length() {
        index = index + 1
        count = count + 1
      }
      index
    }
    _ => index
  }
}

///|
/// 去掉整体包裹的一层括号（如 `^(.)$` 的内层），非整体包裹时原样返回。
fn regex_strip_outer_group(chars : Array[Char]) -> Array[Char] {
  if chars.length() < 2 || chars[0] != '(' || chars[chars.length() - 1] != ')' {
    return chars
  }
  let mut depth = 0
  let mut index = 0
  while index < chars.length() {
    let current = chars[index]
    if current == '\\' {
      index = index + 2
      continue
    }
    if current == '[' {
      index = regex_skip_class(chars, index)
      continue
    }
    if current == '(' {
      depth = depth + 1
    } else if current == ')' {
      depth = depth - 1
      if depth == 0 && index != chars.length() - 1 {
        return chars
      }
    }
    index = index + 1
  }
  let inner : Array[Char] = []
  let mut cursor = 1
  while cursor < chars.length() - 1 {
    inner.push(chars[cursor])
    cursor = cursor + 1
  }
  inner
}

///|
/// 判断正则子模式是否恰好匹配一个字符（与语义层单字符捕获规则一致）：
/// 单字面字符、单个字符类、`.`、单字符转义，以及整体包裹一层的同类片段为真；
/// 含量词、交替或多于一个原子的片段为假；无法判定时也为假。
fn regex_fragment_single_char(pattern : String) -> Bool {
  let chars = pattern.to_array()
  let mut begin = 0
  let mut finish = chars.length()
  // 行首/行尾锚点为零宽断言
  if begin < finish && chars[begin] == '^' {
    begin = begin + 1
  }
  if finish > begin && chars[finish - 1] == '$' {
    finish = finish - 1
  }
  let trimmed : Array[Char] = []
  let mut cursor = begin
  while cursor < finish {
    trimmed.push(chars[cursor])
    cursor = cursor + 1
  }
  let body = regex_strip_outer_group(trimmed)
  let mut index = 0
  let mut atoms = 0
  while index < body.length() {
    let current = body[index]
    if current == '(' || current == ')' || current == '|' {
      return false
    }
    if current == '*' || current == '+' || current == '?' || current == '{' {
      return false
    }
    if current == '^' || current == '$' {
      index = index + 1
      continue
    }
    if current == '[' {
      index = regex_skip_class(body, index)
    } else if current == '\\' {
      index = regex_skip_escape(body, index)
    } else {
      index = index + 1
    }
    atoms = atoms + 1
    if atoms > 1 {
      return false
    }
  }
  atoms == 1
}

fn LowerCtx::lower_lex_case_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  subject : @ir.ValueId,
  result : @ir.ValueId,
  prefix_len : @ir.ValueId,
  case : @sem.LexMatchCase,
  result_ty : Ty,
  result_slot : @ir.SlotId,
  merge : @ir.BlockId,
  binding_ty : Ty,
  meta : @sem.NodeMeta,
) -> Unit {
  let body_env = env.copy()
  match case.after_name {
    Some(name) => {
      let suffix = self.runtime_call(
        b, "运行库_引擎正则结果尾随片段", [subject, result], @ir.TText, meta,
      )
      let bound = lower_coerce(self, b, suffix, @ir.TText, binding_ty, meta)
      self.bind_named_slot(b, body_env, name, bound, binding_ty, meta)
    }
    None => ()
  }
  let _ = prefix_len
  for capture in case.captures {
    let group = self.int_const(b, ty_i32(), capture.group_index.to_int64())
    let matched_text = self.runtime_call(
      b, "运行库_引擎正则结果取片段",
      [subject, result, group], @ir.TText, meta,
    )
    let capture_ty = if regex_fragment_single_char(capture.pattern) {
      @ir.TChar
    } else {
      binding_ty
    }
    let value = if capture_ty is @ir.TChar {
      let zero64 = self.int_const(b, ty_i64(), 0L)
      let code = self.runtime_call(
        b, "运行库_文本取字符", [matched_text, zero64], ty_i64(), meta,
      )
      self.ty_from_i64_bits(b, code, @ir.TChar, meta)
    } else {
      lower_coerce(self, b, matched_text, @ir.TText, capture_ty, meta)
    }
    self.bind_named_slot(b, body_env, capture.name, value, capture_ty, meta)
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
    [], meta, Some(@ir.TUnit),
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
  // 捕获绑定类型：流式扫描为文本视图，否则跟随输入类型；单字符捕获另取字符。
  let (receiver, receiver_ty, binding_ty) = if streaming {
    let (found, found_ty) = self.lower_expr(b, env, lm.subject, None)
    (found, found_ty, @ir.TStringView)
  } else {
    let (raw, raw_ty) = self.lower_expr(b, env, lm.subject, Some(@ir.TText))
    let bound = if raw_ty is @ir.TStringView {
      @ir.TStringView
    } else {
      @ir.TText
    }
    (lower_coerce(self, b, raw, raw_ty, @ir.TText, meta), @ir.TText, bound)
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
  let best_result_slot = b.add_slot(self.fresh("词法结果"), @ir.TRawPtr, true, false)
  let neg_one = self.int_const(b, ty_i32(), -1L)
  let null_ptr = lower_default_value(self, b, @ir.TRawPtr, meta)
  b.emit(instr_slot_write(best_len_slot, neg_one))
  b.emit(instr_slot_write(best_case_slot, neg_one))
  b.emit(instr_slot_write(best_result_slot, null_ptr))
  let mut wildcard : Int? = None
  let mut case_index = 0
  for case in lm.cases {
    match case.pattern {
      None => if wildcard is None { wildcard = Some(case_index) }
      Some(pattern) => {
        let pattern_val = self.lower_regex_literal(b, pattern, meta).0
        let candidate = self.runtime_call(
          b, "运行库_引擎正则前缀结果", [rest_text, pattern_val], @ir.TRawPtr, meta,
        )
        let matched = self.runtime_call(
          b, "运行库_引擎正则结果长度", [candidate], ty_i32(), meta,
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
        b.emit(instr_slot_write(best_result_slot, candidate))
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
  let selected_result = b.new_value(@ir.TRawPtr)
  b.emit(instr_slot_read(selected_result, best_result_slot))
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
        b, env, rest_text, selected_result, selected_len, case, result_ty,
        result_slot, merge, binding_ty, meta,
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
        b, env, rest_text, selected_result, zero, lm.cases[index], result_ty,
        result_slot, merge, binding_ty, meta,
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
