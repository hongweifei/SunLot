// SunLot 中间表示降级 · 职责：列表推导、数组展开、正则匹配与折叠循环的降级。

fn LowerCtx::ty_from_i64_bits(
  self : LowerCtx,
  b : FuncBuilder,
  value : Int,
  to_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  match to_ty {
    @ir.TInt(_, _) => lower_coerce(self, b, value, ty_i64(), to_ty, meta)
    @ir.TChar => lower_coerce(self, b, value, ty_i64(), ty_i32(), meta)
    @ir.TBool => {
      let out = b.new_value(@ir.TBool)
      let zero = self.int_const(b, ty_i64(), 0L)
      b.emit(instr_int_cmp(@ir.PNotEqual, out, value, zero))
      out
    }
    @ir.TText | @ir.TBytes | @ir.TArray(_) | @ir.TFixedArray(_, _) |
    @ir.TMap(_, _) | @ir.TStruct(_) | @ir.TEnum(_) | @ir.TError(_) |
    @ir.TErrorResult(_, _) | @ir.TTuple(_) => {
      let ptr = lower_coerce(self, b, value, ty_i64(), @ir.TRawPtr, meta)
      lower_coerce(self, b, ptr, @ir.TRawPtr, to_ty, meta)
    }
    _ => lower_coerce(self, b, value, ty_i64(), to_ty, meta)
  }
}

fn LowerCtx::lower_regex_literal(
  self : LowerCtx,
  b : FuncBuilder,
  pattern : String,
  meta : @ast.NodeMeta,
) -> (Int, Ty) {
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
  rm : @ast.RegexMatchExpr,
  meta : @ast.NodeMeta,
) -> (Int, Ty) {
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
  subject : Int,
  prefix_len : Int,
  case : @ast.LexMatchCase,
  result_ty : Ty,
  result_slot : Int,
  merge : Int,
  meta : @ast.NodeMeta,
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
  lm : @ast.LexMatchExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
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
    -1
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

fn LowerCtx::lower_array_spread_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  lit : @ast.ArraySpreadLiteral,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  if lit.is_fixed {
    self.report(meta, "定长数组暂不支持展开字面量。")
  }
  let mut elem_ty = match expected {
    Some(@ir.TArray(elem)) | Some(@ir.TFixedArray(elem, _)) => elem
    _ => @ir.TRawPtr
  }
  let slots : Array[Int] = []
  let slot_tys : Array[Ty] = []
  let is_spread : Array[Bool] = []
  let mut total_len = self.int_const(b, ty_i64(), 0L)
  for element in lit.elements {
    match element {
      @ast.ArraySpreadElem::Item(expr) => {
        let (value, value_ty) = self.lower_expr(b, env, expr, Some(elem_ty))
        if ty_equal(elem_ty, @ir.TRawPtr) {
          elem_ty = value_ty
        }
        let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
        let slot = b.add_slot(self.fresh("展开项"), elem_ty, true, false)
        b.emit(instr_slot_write(slot, coerced))
        slots.push(slot)
        slot_tys.push(elem_ty)
        is_spread.push(false)
        let one = self.int_const(b, ty_i64(), 1L)
        let next = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntAdd, next, total_len, one))
        total_len = next
      }
      @ast.ArraySpreadElem::Spread(expr) => {
        let (array, array_ty) = self.lower_expr(b, env, expr, None)
        let spread_elem = match array_ty {
          @ir.TArray(t) | @ir.TFixedArray(t, _) => t
          _ => {
            self.report(expr.meta, "数组展开项必须为数组类型。")
            @ir.TRawPtr
          }
        }
        if ty_equal(elem_ty, @ir.TRawPtr) {
          elem_ty = spread_elem
        }
        let slot = b.add_slot(self.fresh("展开数组"), array_ty, true, false)
        b.emit(instr_slot_write(slot, array))
        slots.push(slot)
        slot_tys.push(array_ty)
        is_spread.push(true)
        let len_val = b.new_value(ty_i32())
        match array_ty {
          @ir.TArray(_) => b.emit(instr_array_len(len_val, array))
          @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_len(len_val, array))
          _ => b.emit(instr_const_int(len_val, 0L))
        }
        let len64 = lower_coerce(self, b, len_val, ty_i32(), ty_i64(), meta)
        let next = b.new_value(ty_i64())
        b.emit(instr_bin(@ir.IntAdd, next, total_len, len64))
        total_len = next
      }
    }
  }
  let rty = @ir.TArray(elem_ty)
  let out = b.new_value(rty)
  b.emit(instr_array_new(out, total_len))
  let offset_slot = b.add_slot(self.fresh("展开偏移"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(offset_slot, zero))
  for i in 0..<slots.length() {
    let slot_ty = slot_tys[i]
    let value = b.new_value(slot_ty)
    b.emit(instr_slot_read(value, slots[i]))
    if is_spread[i] {
      let len_val = b.new_value(ty_i32())
      match slot_ty {
        @ir.TArray(_) => b.emit(instr_array_len(len_val, value))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_len(len_val, value))
        _ => b.emit(instr_const_int(len_val, 0L))
      }
      let len64 = lower_coerce(self, b, len_val, ty_i32(), ty_i64(), meta)
      let j_slot = b.add_slot(self.fresh("展开子索引"), ty_i64(), true, false)
      b.emit(instr_slot_write(j_slot, zero))
      let cond = b.add_block(b.fresh_label("展开子条件"))
      let body = b.add_block(b.fresh_label("展开子体"))
      let step = b.add_block(b.fresh_label("展开子步"))
      let exit = b.add_block(b.fresh_label("展开子出"))
      b.emit(instr_jump(cond, []))
      b.set_block(cond)
      let jv = b.new_value(ty_i64())
      b.emit(instr_slot_read(jv, j_slot))
      let cmp = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cmp, jv, len64))
      b.emit(instr_cond_jump(cmp, body, [], exit, []))
      b.set_block(body)
      let spread_elem = match slot_ty {
        @ir.TArray(t) | @ir.TFixedArray(t, _) => t
        _ => elem_ty
      }
      let raw_item = b.new_value(spread_elem)
      match slot_ty {
        @ir.TArray(_) => b.emit(instr_array_get(raw_item, value, jv))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_get(raw_item, value, jv))
        _ => ()
      }
      let item = lower_coerce(self, b, raw_item, spread_elem, elem_ty, meta)
      let off = b.new_value(ty_i64())
      b.emit(instr_slot_read(off, offset_slot))
      b.emit(instr_array_set(out, off, item))
      let one = self.int_const(b, ty_i64(), 1L)
      let next_off = b.new_value(ty_i64())
      b.emit(instr_bin(@ir.IntAdd, next_off, off, one))
      b.emit(instr_slot_write(offset_slot, next_off))
      b.emit(instr_jump(step, []))
      b.set_block(step)
      let jv2 = b.new_value(ty_i64())
      b.emit(instr_slot_read(jv2, j_slot))
      let next_j = b.new_value(ty_i64())
      b.emit(instr_bin(@ir.IntAdd, next_j, jv2, one))
      b.emit(instr_slot_write(j_slot, next_j))
      b.emit(instr_jump(cond, []))
      b.set_block(exit)
    } else {
      let off = b.new_value(ty_i64())
      b.emit(instr_slot_read(off, offset_slot))
      b.emit(instr_array_set(out, off, value))
      let one = self.int_const(b, ty_i64(), 1L)
      let next_off = b.new_value(ty_i64())
      b.emit(instr_bin(@ir.IntAdd, next_off, off, one))
      b.emit(instr_slot_write(offset_slot, next_off))
    }
  }
  (out, rty)
}

fn LowerCtx::collection_len_i64(
  self : LowerCtx,
  b : FuncBuilder,
  coll : Int,
  coll_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  match coll_ty {
    @ir.TMap(_, _) => {
      let len_i32 = self.runtime_call(b, "运行库_映射长度", [coll], ty_i32(), meta)
      lower_coerce(self, b, len_i32, ty_i32(), ty_i64(), meta)
    }
    _ => {
      let len = b.new_value(ty_i32())
      match coll_ty {
        @ir.TArray(_) => b.emit(instr_array_len(len, coll))
        @ir.TFixedArray(_, _) => b.emit(instr_fixed_array_len(len, coll))
        @ir.TText => b.emit(instr_text_len(len, coll))
        @ir.TBytes => b.emit({ ..new_instr(@ir.BytesLen), result: len, operands: [coll] })
        _ => b.emit(instr_const_int(len, 0L))
      }
      lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
    }
  }
}

fn LowerCtx::collection_item_at(
  self : LowerCtx,
  b : FuncBuilder,
  coll : Int,
  coll_ty : Ty,
  index_i64 : Int,
  elem_ty : Ty,
  meta : @ast.NodeMeta,
) -> Int {
  match coll_ty {
    @ir.TArray(_) => {
      let item = b.new_value(elem_ty)
      b.emit(instr_array_get(item, coll, index_i64))
      item
    }
    @ir.TFixedArray(_, _) => {
      let item = b.new_value(elem_ty)
      b.emit(instr_fixed_array_get(item, coll, index_i64))
      item
    }
    @ir.TText => {
      let idx32 = lower_coerce(self, b, index_i64, ty_i64(), ty_i32(), meta)
      let code = b.new_value(ty_i32())
      b.emit(instr_text_code_unit_at(code, coll, idx32))
      lower_coerce(self, b, code, ty_i32(), elem_ty, meta)
    }
    @ir.TBytes => {
      let idx32 = lower_coerce(self, b, index_i64, ty_i64(), ty_i32(), meta)
      let code = b.new_value(ty_i32())
      b.emit(instr_bytes_byte_at(code, coll, idx32))
      lower_coerce(self, b, code, ty_i32(), elem_ty, meta)
    }
    _ => lower_default_value(self, b, elem_ty, meta)
  }
}

fn LowerCtx::lower_list_comprehension(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  comp : @ast.ListComprehensionExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let (src, src_ty) = self.lower_expr(b, env, comp.source, None)
  let (elem_ty, bind_key_value) = match src_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) => (elem, false)
    @ir.TText => (@ir.TChar, false)
    @ir.TBytes => (@ir.TInt(@ir.I8, @ir.Unsigned), false)
    @ir.TMap(key, value) => {
      if comp.patterns.length() == 2 {
        (key, true)
      } else {
        (@ir.TTuple([key, value]), false)
      }
    }
    _ => {
      self.report(meta, "列表推导数据源必须为数组、定长数组、映射或文本。")
      (@ir.TRawPtr, false)
    }
  }
  let body_ty = match expected {
    Some(@ir.TArray(elem)) => elem
    _ => match self.checked_type_of(meta) {
      Some(@ir.TArray(elem)) => elem
      _ => match self.checked_type_of(comp.body.meta) {
        Some(found) => found
        None => @ir.TRawPtr
      }
    }
  }
  let len64 = self.collection_len_i64(b, src, src_ty, meta)
  let out = b.new_value(@ir.TArray(body_ty))
  b.emit(instr_array_new(out, len64))
  let idx_slot = b.add_slot(self.fresh("推导索引"), ty_i64(), true, false)
  let count_slot = b.add_slot(self.fresh("推导计数"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  let one = self.int_const(b, ty_i64(), 1L)
  b.emit(instr_slot_write(idx_slot, zero))
  b.emit(instr_slot_write(count_slot, zero))
  let cond_block = b.add_block(b.fresh_label("推导条件"))
  let body_block = b.add_block(b.fresh_label("推导体"))
  let step_block = b.add_block(b.fresh_label("推导步"))
  let exit_block = b.add_block(b.fresh_label("推导出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let iv = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv, idx_slot))
  let cmp = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cmp, iv, len64))
  b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
  b.set_block(body_block)
  let body_env = env.copy()
  if bind_key_value {
    match src_ty {
      @ir.TMap(key_ty, value_ty) => {
        let key_bits = self.runtime_call(b, "运行库_映射据索引键", [src, iv], ty_i64(), meta)
        let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
        let val_bits = self.runtime_call(b, "运行库_映射据索引值", [src, iv], ty_i64(), meta)
        let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
        let first = self.lower_pattern_test(b, key_val, key_ty, comp.patterns[0], meta)
        let second = self.lower_pattern_test(b, val_val, value_ty, comp.patterns[1], meta)
        for bind in first.1 {
          body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
        }
        for bind in second.1 {
          body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
        }
        let _ = first.0
        let _ = second.0
      }
      _ => ()
    }
  } else {
    let item = if src_ty is @ir.TMap(key_ty, value_ty) {
      let key_bits = self.runtime_call(b, "运行库_映射据索引键", [src, iv], ty_i64(), meta)
      let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
      let val_bits = self.runtime_call(b, "运行库_映射据索引值", [src, iv], ty_i64(), meta)
      let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
      let tuple_val = b.new_value(elem_ty)
      b.emit(instr_tuple_new(tuple_val, [key_val, val_val]))
      tuple_val
    } else {
      self.collection_item_at(b, src, src_ty, iv, elem_ty, meta)
    }
    let pat_test = self.lower_pattern_test(b, item, elem_ty, comp.patterns[0], meta)
    for bind in pat_test.1 {
      body_env.push({ name: bind.name, slot: self.bind_pattern_slot(b, bind), ty: bind.ty, mutable: false })
    }
    let _ = pat_test.0
  }
  match comp.filter {
    Some(filter_expr) => {
      let (fv, ft) = self.lower_expr(b, body_env, filter_expr, Some(@ir.TBool))
      let fbool = lower_coerce(self, b, fv, ft, @ir.TBool, meta)
      let guard_ok = b.add_block(b.fresh_label("推导保留"))
      b.emit(instr_cond_jump(fbool, guard_ok, [], step_block, []))
      b.set_block(guard_ok)
    }
    None => ()
  }
  let (bv, bt) = self.lower_expr(b, body_env, comp.body, Some(body_ty))
  let bval = lower_coerce(self, b, bv, bt, body_ty, meta)
  let count = b.new_value(ty_i64())
  b.emit(instr_slot_read(count, count_slot))
  b.emit(instr_array_set(out, count, bval))
  let next_count = b.new_value(ty_i64())
  b.emit(instr_bin(@ir.IntAdd, next_count, count, one))
  b.emit(instr_slot_write(count_slot, next_count))
  if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
  b.set_block(step_block)
  let iv2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv2, idx_slot))
  let next_i = b.new_value(ty_i64())
  b.emit(instr_bin(@ir.IntAdd, next_i, iv2, one))
  b.emit(instr_slot_write(idx_slot, next_i))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  let count_final = b.new_value(ty_i64())
  b.emit(instr_slot_read(count_final, count_slot))
  let zero2 = self.int_const(b, ty_i64(), 0L)
  let raw = self.runtime_call(
    b, "运行库_数组切片", [out, zero2, count_final], @ir.TRawPtr, meta,
  )
  let result = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TArray(body_ty), meta)
  (result, @ir.TArray(body_ty))
}

fn LowerCtx::bind_pattern_slot(
  self : LowerCtx,
  b : FuncBuilder,
  bind : PatternBind,
) -> Int {
  let _ = self
  let slot = b.add_slot(b.fresh_label("绑定"), bind.ty, true, false)
  b.emit(instr_slot_write(slot, bind.value))
  slot
}

fn LowerCtx::lower_fold_loop_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  fold : @ast.FoldLoopExpr,
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let (src, src_ty) = self.lower_expr(b, env, fold.source, None)
  match src_ty {
    @ir.TFunc([], @ir.TErrorResult(elem_ty, _), _) => {
      let acc_slots : Array[Int] = []
      let acc_tys : Array[Ty] = []
      let loop_env = env.copy()
      for acc in fold.accumulators {
        let (init_val, init_ty) = self.lower_expr(b, loop_env, acc.init, None)
        let slot = b.add_slot(self.fresh(acc.name), init_ty, true, false)
        b.emit(instr_slot_write(slot, init_val))
        acc_slots.push(slot)
        acc_tys.push(init_ty)
        loop_env.push({ name: acc.name, slot, ty: init_ty, mutable: true })
      }
      let cond_block = b.add_block(b.fresh_label("迭代条件"))
      let step_block = b.add_block(b.fresh_label("迭代步"))
      let exit_block = b.add_block(b.fresh_label("迭代出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let option_ty = @ir.TErrorResult(elem_ty, [])
      let option_val = b.new_value(option_ty)
      b.emit(instr_call_indirect(src, [], option_val))
      let some_block = b.add_block(b.fresh_label("迭代有值"))
      let none_block = b.add_block(b.fresh_label("迭代无值"))
      b.emit(instr_branch_error(option_val, some_block, none_block))
      b.set_block(some_block)
      let item = b.new_value(elem_ty)
      b.emit(instr_unwrap_normal(item, option_val))
      let body_env = loop_env.copy()
      let pat_test = self.lower_pattern_test(b, item, elem_ty, fold.pattern, meta)
      for bind in pat_test.1 {
        body_env.push({
          name: bind.name,
          slot: self.bind_pattern_slot(b, bind),
          ty: bind.ty,
          mutable: false,
        })
      }
      let body_ok = b.add_block(b.fresh_label("迭代匹配"))
      b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
      b.set_block(body_ok)
      self.fold_contexts.push({
        acc_slots,
        acc_tys,
        continue_block: step_block,
        cleanup_depth: 0,
        label: None,
      })
      let inner_loops : Array[LowerLoop] = [{
        break_block: exit_block,
        continue_block: step_block,
        cleanup_depth: 0,
        result_slot: -1,
        result_ty: @ir.TUnit,
        label: None,
      }]
      self.lower_stmts_inner(b, body_env, fold.body.stmts, inner_loops, 0)
      self.lower_loop_tail(b, body_env, fold.body.tail, inner_loops, 0)
      ignore(self.fold_contexts.pop())
      if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
      b.set_block(step_block)
      b.emit(instr_jump(cond_block, []))
      b.set_block(none_block)
      b.emit(instr_jump(exit_block, []))
      b.set_block(exit_block)
      let result_ty = match self.checked_type_of(meta) {
        Some(found) => found
        None => match expected {
          Some(found) => found
          None => @ir.TUnit
        }
      }
      match fold.else_block {
        Some(block) => {
          let (value, value_ty) = self.lower_block_value(
            b, loop_env, block, Some(result_ty), [], 0,
          )
          if ty_equal(result_ty, @ir.TUnit) {
            return (-1, @ir.TUnit)
          }
          let coerced = lower_coerce(self, b, value, value_ty, result_ty, meta)
          return (coerced, result_ty)
        }
        None => return (-1, @ir.TUnit)
      }
    }
    _ => ()
  }
  let elem_ty = match src_ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) => elem
    @ir.TText => @ir.TChar
    @ir.TBytes => @ir.TInt(@ir.I8, @ir.Unsigned)
    @ir.TMap(key, value) => @ir.TTuple([key, value])
    _ => {
      self.report(meta, "折叠循环数据源必须为数组、定长数组、映射或文本。")
      @ir.TRawPtr
    }
  }
  let result_ty = match self.checked_type_of(meta) {
    Some(found) => found
    None => match expected {
      Some(found) => found
      None => @ir.TUnit
    }
  }
  let unit_result = ty_equal(result_ty, @ir.TUnit)
  let result_slot = if unit_result {
    -1
  } else {
    let slot = b.add_slot(self.fresh("折叠值"), result_ty, true, false)
    let init = lower_default_value(self, b, result_ty, meta)
    b.emit(instr_slot_write(slot, init))
    slot
  }
  let break_block = b.add_block(b.fresh_label("折叠断"))
  let len64 = self.collection_len_i64(b, src, src_ty, meta)
  let acc_slots : Array[Int] = []
  let acc_tys : Array[Ty] = []
  let loop_env = env.copy()
  for acc in fold.accumulators {
    let (init_val, init_ty) = self.lower_expr(b, loop_env, acc.init, None)
    let slot = b.add_slot(self.fresh(acc.name), init_ty, true, false)
    b.emit(instr_slot_write(slot, init_val))
    acc_slots.push(slot)
    acc_tys.push(init_ty)
    loop_env.push({ name: acc.name, slot, ty: init_ty, mutable: true })
  }
  let idx_slot = b.add_slot(self.fresh("折叠索引"), ty_i64(), true, false)
  let zero = self.int_const(b, ty_i64(), 0L)
  b.emit(instr_slot_write(idx_slot, zero))
  let cond_block = b.add_block(b.fresh_label("折叠条件"))
  let body_block = b.add_block(b.fresh_label("折叠体"))
  let step_block = b.add_block(b.fresh_label("折叠步"))
  let exit_block = b.add_block(b.fresh_label("折叠出"))
  b.emit(instr_jump(cond_block, []))
  b.set_block(cond_block)
  let iv = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv, idx_slot))
  let cmp = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PLess, cmp, iv, len64))
  b.emit(instr_cond_jump(cmp, body_block, [], exit_block, []))
  b.set_block(body_block)
  let body_env = loop_env.copy()
  let item = if src_ty is @ir.TMap(key_ty, value_ty) {
    let key_bits = self.runtime_call(b, "运行库_映射据索引键", [src, iv], ty_i64(), meta)
    let key_val = self.ty_from_i64_bits(b, key_bits, key_ty, meta)
    let val_bits = self.runtime_call(b, "运行库_映射据索引值", [src, iv], ty_i64(), meta)
    let val_val = self.ty_from_i64_bits(b, val_bits, value_ty, meta)
    let tuple_val = b.new_value(elem_ty)
    b.emit(instr_tuple_new(tuple_val, [key_val, val_val]))
    tuple_val
  } else {
    self.collection_item_at(b, src, src_ty, iv, elem_ty, meta)
  }
  let (pat_value, pat_ty) = match src_ty {
    @ir.TMap(_, _) => (item, elem_ty)
    _ => if fold.indexed {
      let idx_i32 = lower_coerce(self, b, iv, ty_i64(), ty_i32(), meta)
      let tuple_ty = @ir.TTuple([ty_i32(), elem_ty])
      let tuple_val = b.new_value(tuple_ty)
      b.emit(instr_tuple_new(tuple_val, [idx_i32, item]))
      (tuple_val, tuple_ty)
    } else {
      (item, elem_ty)
    }
  }
  let pat_test = self.lower_pattern_test(b, pat_value, pat_ty, fold.pattern, meta)
  for bind in pat_test.1 {
    body_env.push({
      name: bind.name,
      slot: self.bind_pattern_slot(b, bind),
      ty: bind.ty,
      mutable: false,
    })
  }
  let body_ok = b.add_block(b.fresh_label("折叠匹配"))
  b.emit(instr_cond_jump(pat_test.0, body_ok, [], step_block, []))
  b.set_block(body_ok)
  self.fold_contexts.push({
    acc_slots,
    acc_tys,
    continue_block: step_block,
    cleanup_depth: 0,
    label: None,
  })
  let inner_loops : Array[LowerLoop] = [{
    break_block: break_block,
    continue_block: step_block,
    cleanup_depth: 0,
    result_slot: result_slot,
    result_ty: result_ty,
    label: None,
  }]
  let _ = self.lower_block_value(b, body_env, fold.body, None, inner_loops, 0)
  ignore(self.fold_contexts.pop())
  if !b.current_terminated() { b.emit(instr_jump(step_block, [])) }
  b.set_block(step_block)
  let iv2 = b.new_value(ty_i64())
  b.emit(instr_slot_read(iv2, idx_slot))
  let one = self.int_const(b, ty_i64(), 1L)
  let next_i = b.new_value(ty_i64())
  b.emit(instr_bin(@ir.IntAdd, next_i, iv2, one))
  b.emit(instr_slot_write(idx_slot, next_i))
  b.emit(instr_jump(cond_block, []))
  b.set_block(exit_block)
  match fold.else_block {
    Some(block) => {
      let (value, value_ty) = self.lower_block_value(
        b, loop_env, block, Some(result_ty), [], 0,
      )
      if !b.current_terminated() {
        if unit_result {
          b.emit(instr_jump(break_block, []))
        } else {
          let coerced = lower_coerce(self, b, value, value_ty, result_ty, meta)
          b.emit(instr_slot_write(result_slot, coerced))
          b.emit(instr_jump(break_block, []))
        }
      }
    }
    None => if !b.current_terminated() {
      b.emit(instr_jump(break_block, []))
    }
  }
  b.set_block(break_block)
  if unit_result {
    (-1, @ir.TUnit)
  } else {
    let out = b.new_value(result_ty)
    b.emit(instr_slot_read(out, result_slot))
    (out, result_ty)
  }
}

fn LowerCtx::lower_iter_literal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  elements : Array[@ast.Expr],
  meta : @ast.NodeMeta,
  expected : Ty?,
) -> (Int, Ty) {
  let elem_ty = match self.checked_type_of(meta) {
    Some(@ir.TFunc([], @ir.TErrorResult(elem, _), _)) => elem
    _ => match expected {
      Some(@ir.TFunc([], @ir.TErrorResult(elem, _), _)) => elem
      _ => @ir.TRawPtr
    }
  }
  if elements.length() > 0 {
    self.report(meta, "非空迭代字面量的降级尚未实现。")
  }
  let option_ty = @ir.TErrorResult(elem_ty, [])
  let iter_ty = @ir.TFunc([], option_ty, [])
  let name = self.fresh("迭代字面量")
  let stub = {
    ..new_function(name, "sunlot_" + name, @ir.CInternal),
    ret_ty: option_ty,
  }
  stub.params.push({ name: "环境", slot: 0, ty: @ir.TRawPtr })
  let index = self.module.add_function(stub)
  let cb = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  cb.set_return_type(option_ty)
  ignore(cb.add_param("环境", @ir.TRawPtr))
  let none = self.lower_option_none(cb, option_ty, meta)
  cb.emit(instr_return(none))
  self.module.functions[index] = cb.finish()
  let env_ptr = lower_default_value(self, b, @ir.TRawPtr, meta)
  let result = b.new_value(iter_ty)
  b.emit(instr_closure_new(result, index, env_ptr))
  (result, iter_ty)
}
