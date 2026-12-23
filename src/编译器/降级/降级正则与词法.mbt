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

struct LexPatternExpansion {
  alternatives : Array[String]
  anchored_end : Bool
  ignore_case : Bool
  error : String?
}

struct LexRegexParser {
  chars : Array[Char]
  mut pos : Int
  mut error : String?
}

fn lex_regex_fail(parser : LexRegexParser, message : String) -> Unit {
  match parser.error {
    None => parser.error = Some(message)
    Some(_) => ()
  }
}

fn lex_regex_char_text(ch : Char) -> String {
  let builder = StringBuilder::new()
  builder.write_char(ch)
  builder.to_string()
}

fn lex_regex_union(
  left : Array[String],
  right : Array[String],
  parser : LexRegexParser,
) -> Array[String] {
  let result : Array[String] = []
  for item in left {
    result.push(item)
  }
  for item in right {
    result.push(item)
  }
  if result.length() > 512 {
    lex_regex_fail(parser, "分支展开超过上限")
    return []
  }
  result
}

fn lex_regex_cross(
  left : Array[String],
  right : Array[String],
  parser : LexRegexParser,
) -> Array[String] {
  if left.length() * right.length() > 512 {
    lex_regex_fail(parser, "分支展开超过上限")
    return []
  }
  let result : Array[String] = []
  for prefix in left {
    for suffix in right {
      result.push(prefix + suffix)
    }
  }
  result
}

fn lex_regex_parse_alt(
  parser : LexRegexParser,
  ignore_case : Bool,
) -> Array[String] {
  let mut result = lex_regex_parse_concat(parser, ignore_case)
  while parser.error is None &&
    parser.pos < parser.chars.length() &&
    parser.chars[parser.pos] == '|' {
    parser.pos = parser.pos + 1
    let right = lex_regex_parse_concat(parser, ignore_case)
    result = lex_regex_union(result, right, parser)
  }
  result
}

fn lex_regex_parse_concat(
  parser : LexRegexParser,
  ignore_case : Bool,
) -> Array[String] {
  let mut result : Array[String] = [""]
  while parser.error is None && parser.pos < parser.chars.length() {
    let ch = parser.chars[parser.pos]
    if ch == '|' || ch == ')' {
      break
    }
    let mut atom = lex_regex_parse_atom(parser, ignore_case)
    if parser.error is Some(_) {
      break
    }
    if parser.pos < parser.chars.length() && parser.chars[parser.pos] == '?' {
      parser.pos = parser.pos + 1
      let optional : Array[String] = []
      for item in atom {
        optional.push(item)
      }
      optional.push("")
      atom = optional
    } else if parser.pos < parser.chars.length() &&
      (parser.chars[parser.pos] == '*' ||
        parser.chars[parser.pos] == '+' ||
        parser.chars[parser.pos] == '{') {
      lex_regex_fail(parser, "重复量词")
      break
    }
    result = lex_regex_cross(result, atom, parser)
  }
  result
}

fn lex_regex_parse_atom(
  parser : LexRegexParser,
  ignore_case : Bool,
) -> Array[String] {
  let chars = parser.chars
  if parser.pos >= chars.length() {
    lex_regex_fail(parser, "缺少正则原子")
    return []
  }
  let ch = chars[parser.pos]
  if ch == '(' {
    parser.pos = parser.pos + 1
    if parser.pos + 1 < chars.length() && chars[parser.pos] == '?' {
      if chars[parser.pos + 1] == ':' {
        parser.pos = parser.pos + 2
      } else {
        lex_regex_fail(parser, "大小写分组须覆盖整个模式")
        return []
      }
    }
    let inner = lex_regex_parse_alt(parser, ignore_case)
    if parser.error is Some(_) {
      return []
    }
    if parser.pos >= chars.length() || chars[parser.pos] != ')' {
      lex_regex_fail(parser, "未闭合分组")
      return []
    }
    parser.pos = parser.pos + 1
    return inner
  }
  if ch == '[' {
    parser.pos = parser.pos + 1
    let options : Array[String] = []
    if parser.pos < chars.length() && chars[parser.pos] == '^' {
      lex_regex_fail(parser, "否定字符类")
      return []
    }
    while parser.pos < chars.length() && chars[parser.pos] != ']' {
      let low = chars[parser.pos]
      parser.pos = parser.pos + 1
      if parser.pos + 1 < chars.length() && chars[parser.pos] == '-' &&
        chars[parser.pos + 1] != ']' {
        parser.pos = parser.pos + 1
        let high = chars[parser.pos]
        parser.pos = parser.pos + 1
        if high.to_int() < low.to_int() ||
          high.to_int() - low.to_int() > 128 {
          lex_regex_fail(parser, "字符范围")
          return []
        }
        let mut code = low.to_int()
        while code <= high.to_int() {
          options.push(lex_regex_char_text(Char::from_int(code)))
          code = code + 1
        }
      } else {
        options.push(lex_regex_char_text(low))
      }
    }
    if parser.pos >= chars.length() || chars[parser.pos] != ']' {
      lex_regex_fail(parser, "未闭合字符类")
      return []
    }
    parser.pos = parser.pos + 1
    return options
  }
  if ch == '.' {
    lex_regex_fail(parser, "任意字符通配")
    return []
  }
  if ch == '^' || ch == '$' {
    lex_regex_fail(parser, "锚点位置")
    return []
  }
  if ch == '\\' {
    if parser.pos + 1 >= chars.length() {
      lex_regex_fail(parser, "转义不完整")
      return []
    }
    parser.pos = parser.pos + 1
    let escaped = chars[parser.pos]
    parser.pos = parser.pos + 1
    return [lex_regex_char_text(escaped)]
  }
  if ch == '?' || ch == '*' || ch == '+' || ch == '{' || ch == '}' {
    lex_regex_fail(parser, "重复量词")
    return []
  }
  parser.pos = parser.pos + 1
  [lex_regex_char_text(ch)]
}

fn lex_regex_char_escaped(chars : Array[Char], index : Int) -> Bool {
  let mut cursor = index
  let mut count = 0
  while cursor > 0 && chars[cursor - 1] == '\\' {
    count = count + 1
    cursor = cursor - 1
  }
  count % 2 == 1
}

fn regex_finite_expand(pattern : String) -> LexPatternExpansion {
  let raw = pattern.to_array()
  let mut start = 0
  let mut finish = raw.length()
  if start < finish && raw[start] == '^' {
    start = start + 1
  }
  let mut anchored_end = false
  if finish > start && raw[finish - 1] == '$' &&
    !lex_regex_char_escaped(raw, finish - 1) {
    anchored_end = true
    finish = finish - 1
  }
  let mut cursor = start
  while cursor < finish {
    let ch = raw[cursor]
    if (ch == '^' || ch == '$') && !lex_regex_char_escaped(raw, cursor) {
      return {
        alternatives: [],
        anchored_end: anchored_end,
        ignore_case: false,
        error: Some("锚点只能位于模式两端"),
      }
    }
    cursor = cursor + 1
  }
  let mut ignore_case = false
  if finish - start >= 5 &&
    raw[start] == '(' && raw[start + 1] == '?' &&
    raw[start + 2] == 'i' && raw[start + 3] == ':' &&
    raw[finish - 1] == ')' {
    ignore_case = true
    start = start + 4
    finish = finish - 1
  }
  let inner : Array[Char] = []
  cursor = start
  while cursor < finish {
    inner.push(raw[cursor])
    cursor = cursor + 1
  }
  cursor = 0
  while cursor + 3 < inner.length() {
    if inner[cursor] == '(' && inner[cursor + 1] == '?' &&
      inner[cursor + 2] == 'i' && inner[cursor + 3] == ':' {
      return {
        alternatives: [],
        anchored_end: anchored_end,
        ignore_case: ignore_case,
        error: Some("大小写分组须覆盖整个模式"),
      }
    }
    cursor = cursor + 1
  }
  let parser : LexRegexParser = {
    chars: inner,
    pos: 0,
    error: None,
  }
  let alternatives = lex_regex_parse_alt(parser, ignore_case)
  if parser.error is None && parser.pos < parser.chars.length() {
    lex_regex_fail(parser, "无法解析的模式片段")
  }
  let success = parser.error is None
  {
    alternatives: if success { alternatives } else { [] },
    anchored_end: anchored_end,
    ignore_case: ignore_case,
    error: parser.error,
  }
}

struct LexCandidate {
  literal : String
  length : Int
  anchored_end : Bool
  ignore_case : Bool
  case_index : Int
  order : Int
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
  let (value, value_ty) = self.lower_expr(b, body_env, case.body, Some(result_ty))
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
  let (subject_value, subject_ty) = self.lower_expr(
    b, env, lm.subject, Some(@ir.TText),
  )
  let subject = lower_coerce(self, b, subject_value, subject_ty, @ir.TText, meta)
  let result_ty = match expected {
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
  let unit_result = ty_equal(result_ty, @ir.TUnit)
  let result_slot = if unit_result {
    @ir.SlotId::from_int(-1)
  } else {
    let slot = b.add_slot(self.fresh("词法值"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  let candidates : Array[LexCandidate] = []
  let mut wildcard : Int? = None
  let mut order = 0
  let mut case_index = 0
  for case in lm.cases {
    match case.pattern {
      None => if wildcard is None { wildcard = Some(case_index) }
      Some(pattern) => {
        let expanded = regex_finite_expand(pattern)
        match expanded.error {
          Some(message) =>
            self.report(case.meta, "词法扫描模式尚不支持：" + message + "。")
          None =>
            for literal in expanded.alternatives {
              candidates.push({
                literal: literal,
                length: literal.length(),
                anchored_end: expanded.anchored_end,
                ignore_case: expanded.ignore_case,
                case_index: case_index,
                order: order,
              })
              order = order + 1
            }
        }
      }
    }
    case_index = case_index + 1
  }
  candidates.mut_view().stable_sort_by(fn(left : LexCandidate, right : LexCandidate) {
    if left.length != right.length {
      right.length - left.length
    } else {
      left.order - right.order
    }
  })
  let merge = b.add_block(b.fresh_label("词法合"))
  let zero = self.int_const(b, ty_i32(), 0L)
  for candidate in candidates {
    let possible = b.add_block(b.fresh_label("词法可能"))
    let next = b.add_block(b.fresh_label("词法下"))
    let literal = self.lower_regex_literal(b, candidate.literal, meta).0
    let prefix_name = if candidate.ignore_case {
      "运行库_文本前缀长度忽略大小写"
    } else {
      "运行库_文本前缀长度"
    }
    let prefix_len = self.runtime_call(
      b, prefix_name, [subject, literal], ty_i32(), meta,
    )
    let matched_prefix = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, matched_prefix, prefix_len, zero))
    b.emit(instr_cond_jump(matched_prefix, possible, [], next, []))
    b.set_block(possible)
    let case = lm.cases[candidate.case_index]
    if candidate.anchored_end {
      let subject_len = self.runtime_call(
        b, "运行库_文本长度", [subject], ty_i32(), meta,
      )
      let exact = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, exact, prefix_len, subject_len))
      let body_block = b.add_block(b.fresh_label("词法体"))
      b.emit(instr_cond_jump(exact, body_block, [], next, []))
      b.set_block(body_block)
      self.lower_lex_case_body(
        b, env, subject, prefix_len, case, result_ty, result_slot, merge, meta,
      )
    } else {
      self.lower_lex_case_body(
        b, env, subject, prefix_len, case, result_ty, result_slot, merge, meta,
      )
    }
    b.set_block(next)
  }
  match wildcard {
    Some(index) =>
      self.lower_lex_case_body(
        b, env, subject, zero, lm.cases[index], result_ty, result_slot, merge, meta,
      )
    None => {
      let message = self.lower_regex_literal(b, "词法扫描无匹配分支", meta).0
      let _ = self.runtime_call(b, "运行库_恐慌", [message], @ir.TUnit, meta)
      if !b.current_terminated() {
        if !unit_result {
          let def = lower_default_value(self, b, result_ty, meta)
          b.emit(instr_slot_write(result_slot, def))
        }
        b.emit(instr_jump(merge, []))
      }
    }
  }
  if !b.current_terminated() { b.emit(instr_jump(merge, [])) }
  b.set_block(merge)
  if unit_result {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}
