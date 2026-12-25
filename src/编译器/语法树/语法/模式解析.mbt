///|
/// 在列表项上下文解析子模式，将列表分隔顿号保留为分隔符，避免吸收为枚举构造子字段。
fn Parser::parse_sub_pattern(self : Parser) -> @ast.Pattern raise @pub.CompileError {
  let saved = self.suppress_pattern_fields
  self.suppress_pattern_fields = true
  let pattern = self.parse_pattern()
  self.suppress_pattern_fields = saved
  pattern
}

///|
/// 判断顿号右侧是否为构造子字段绑定「字段名为模式」。
fn Parser::looks_like_constructor_field(self : Parser) -> Bool {
  let mark = self.scanner.mark()
  self.scanner.skip_trivia()
  if !self.scanner.consume_char_if('、') {
    self.scanner.restore(mark)
    return false
  }
  self.scanner.skip_trivia()
  let field_name = self.scanner.parse_long_name(["为", "、", "，", "：", "；", "。", "）"])
  let result = field_name.length() > 0 && self.scanner.consume_text("为")
  self.scanner.restore(mark)
  result
}

///|
/// 解析模式。
fn Parser::parse_pattern(self : Parser) -> @ast.Pattern raise @pub.CompileError {
  let left = self.parse_pattern_atom()
  if self.scanner.consume_text("或") || self.scanner.consume_text("或者") {
    let right = self.parse_pattern()
    let meta = @ast.merge_meta(left.meta, right.meta)
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Or(left, right),
      meta: meta,
    }
    return result
  }
  if self.scanner.consume_text("记作") {
    let name = self.parse_name(["、", "，", "：", "：", "；", "。", "）", "或"], "别名模式缺少名称。")
    let meta = self.meta_between(left.meta.span.start, self.scanner.position())
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::As(left, name),
      meta: meta,
    }
    return result
  }
  left
}

///|
fn Parser::parse_record_pattern_fields(self : Parser) -> Array[@ast.FieldPattern] raise @pub.CompileError {
  let fields : Array[@ast.FieldPattern] = []
  let mut running = true
  while running {
    let field_start = self.scanner.position()
    self.scanner.skip_trivia()
    let field_name = self.parse_name(
      ["为", "、", "，", "：", "；", "。", "）"],
      "记录模式缺少字段名。",
    )
    let sub_pattern = if self.scanner.consume_text("为") {
      self.parse_sub_pattern()
    } else {
      let field_meta = self.meta_from(field_start)
      let var_pat : @ast.Pattern = {
        kind: @ast.PatternKind::Var(field_name),
        meta: field_meta,
      }
      var_pat
    }
    fields.push({
      name: field_name,
      pattern: Some(sub_pattern),
      is_pun: false,
      meta: self.meta_from(field_start),
    })
    if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
      continue
    }
    running = false
  }
  fields
}

///|
fn Parser::parse_pattern_atom(self : Parser) -> @ast.Pattern raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  if self.scanner.consume_text("其余") {
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Wildcard,
      meta: self.meta_from(start),
    }
    return result
  }
  if self.scanner.consume_text("记录") {
    let mark = self.scanner.mark()
    if self.scanner.consume_char_if('：') {
      let fields = self.parse_record_pattern_fields()
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Record(fields, false),
        meta: self.meta_from(start),
      }
      return result
    }
    self.scanner.restore(mark)
  }
  if self.at_exact_word("空") {
    ignore(self.scanner.consume_text("空"))
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Literal(@ast.Literal::Unit),
      meta: self.meta_from(start),
    }
    return result
  }
  if self.scanner.at_text("负") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("负"))
    match self.scanner.try_parse_number() {
      Some(raw) => {
        let literal = match raw {
          @lex.NumberLiteral::Int(value) =>
            @ast.Literal::Int(-value)
          @lex.NumberLiteral::Int64(value) =>
            @ast.Literal::Int64(-value)
          @lex.NumberLiteral::Float(value) =>
            @ast.Literal::Float(-value)
          @lex.NumberLiteral::UInt64(_) =>
            self.error_at(
              start,
              @pub.SL_INVALID_NUMBER,
              "无符号整数不能作为负数模式字面量。",
            )
        }
        let result : @ast.Pattern = {
          kind: @ast.PatternKind::Literal(literal),
          meta: self.meta_from(start),
        }
        return result
      }
      None => self.scanner.restore(mark)
    }
  }
  if self.scanner.consume_text("元组") {
    self.expect("：", "元组模式缺少冒号「：」。")
    let items : Array[@ast.Pattern] = []
    let mut running = true
    while running {
      items.push(self.parse_sub_pattern())
      if self.scanner.consume_char_if('、') {
        continue
      }
      running = false
    }
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Tuple(items),
      meta: self.meta_from(start),
    }
    return result
  }
  if self.scanner.consume_text("真") {
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Literal(@ast.Literal::Bool(true)),
      meta: self.meta_from(start),
    }
    return result
  }
  if self.scanner.consume_text("假") {
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Literal(@ast.Literal::Bool(false)),
      meta: self.meta_from(start),
    }
    return result
  }
  if self.scanner.at_char('“') || self.scanner.at_char('‘') {
    let text = self.parse_string_plain_text("模式缺少字符串字面量。")
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Literal(@ast.Literal::String(text)),
      meta: self.meta_from(start),
    }
    return result
  }
  match self.scanner.try_parse_number() {
    Some(raw) => {
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Literal(number_literal_to_ast(raw)),
        meta: self.meta_from(start),
      }
      return result
    }
    None => ()
  }
  if self.scanner.at_text("表") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("表"))
    if self.scanner.consume_char_if('：') {
      let items : Array[@ast.Pattern] = []
      let mut has_rest = false
      self.scanner.skip_trivia()
      if !(self.scanner.at_char('：') || self.scanner.at_char('；') ||
        self.scanner.at_char('。')) {
        let mut running = true
        while running {
          if self.scanner.consume_text("其余") {
            has_rest = true
          } else {
            items.push(self.parse_sub_pattern())
          }
          if self.scanner.consume_char_if('、') {
            continue
          }
          running = false
        }
      }
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Array(items, has_rest),
        meta: self.meta_from(start),
      }
      return result
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("从") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("从"))
    let start_expr = self.parse_expression()
    if self.scanner.consume_text("到") {
      let end_expr = self.parse_expression()
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Range(
          Some(start_expr),
          Some(end_expr),
          @ast.RangeKind::Inclusive,
        ),
        meta: self.meta_from(start),
      }
      return result
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("字符") {
    let expr = self.parse_char_literal_expr()
    return self.expr_to_pattern(expr)
  }
  if self.scanner.at_text("可选") || self.scanner.at_text("成败") {
    let kind_text = if self.scanner.consume_text("可选") {
      "可选"
    } else {
      ignore(self.scanner.consume_text("成败"))
      "成败"
    }
    self.expect("：", "可选或成败模式缺少冒号「：」。")
    let ctor = self.parse_name(["、", "，", "：", "；", "。", "）"], "可选或成败模式缺少构造子。")
    let canonical = if kind_text == "可选" {
      if ctor == "无值" {
        "None"
      } else {
        "Some"
      }
    } else if ctor == "成功" {
      "Ok"
    } else {
      "Err"
    }
    if self.scanner.consume_char_if('、') {
      let field_name = self.parse_name(["为"], "可选载荷缺少字段名。")
      self.expect("为", "可选载荷缺少「为」。")
      let sub = self.parse_sub_pattern()
      let field_meta = self.meta_from(start)
      let field : @ast.FieldPattern = {
        name: field_name,
        pattern: Some(sub),
        is_pun: false,
        meta: field_meta,
      }
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::ConstructorFields(canonical, None, [field]),
        meta: self.meta_from(start),
      }
      return result
    }
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Constructor(canonical, None, []),
      meta: self.meta_from(start),
    }
    return result
  }
  // 名称、枚举模式、记录模式
  let name = self.parse_name(["、", "：", "为", "（", "；", "。", "，", "）"], "模式缺少名称或字面量。")
  let mut qualified = name
  let mut package_alias : String? = None
  if self.scanner.consume_char_if('·') {
    package_alias = Some(name)
    qualified = self.parse_name(["、", "：", "为", "；", "。", "，", "）"], "限定模式缺少成员名。")
  }
  // 记录模式：已声明的记录类型名后接冒号与字段模式列表。
  if package_alias is None && array_has(self.record_types, qualified) &&
    self.scanner.consume_char_if('：') {
    let fields = self.parse_record_pattern_fields()
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::RecordTyped(qualified, fields),
      meta: self.meta_from(start),
    }
    return result
  }
  // 枚举模式：构造子后顿号加「字段名为模式」时解析字段绑定。
  if !self.suppress_pattern_fields && self.scanner.at_char('、') &&
    self.looks_like_constructor_field() {
    ignore(self.scanner.consume_char_if('、'))
    let fields = self.parse_constructor_pattern_fields()
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::ConstructorFields(qualified, package_alias, fields),
      meta: self.meta_from(start),
    }
    return result
  }
  // 带模块别名的限定模式按枚举构造子处理，避免降格为局部变量绑定。
  if package_alias is Some(_) {
    let result : @ast.Pattern = {
      kind: @ast.PatternKind::Constructor(qualified, package_alias, []),
      meta: self.meta_from(start),
    }
    return result
  }
  // 全部为常见变量名称时按变量绑定，其余名称交由语义层按构造子处理；此处生成变量模式。
  let result : @ast.Pattern = {
    kind: @ast.PatternKind::Var(qualified),
    meta: self.meta_from(start),
  }
  result
}

///|
fn Parser::parse_constructor_pattern_fields(self : Parser) -> Array[@ast.FieldPattern] raise @pub.CompileError {
  let fields : Array[@ast.FieldPattern] = []
  let mut running = true
  while running {
    let start = self.scanner.position()
    let field_name = self.parse_name(["为"], "枚举模式缺少字段名。")
    let sub = if self.scanner.consume_text("为") {
      self.parse_sub_pattern()
    } else {
      let var_pat : @ast.Pattern = {
        kind: @ast.PatternKind::Var(field_name),
        meta: self.meta_from(start),
      }
      var_pat
    }
    fields.push({
      name: field_name,
      pattern: Some(sub),
      is_pun: false,
      meta: self.meta_from(start),
    })
    if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
      continue
    }
    running = false
  }
  fields
}
