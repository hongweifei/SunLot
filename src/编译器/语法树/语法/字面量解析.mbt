///|
fn Parser::parse_string_plain_text(self : Parser, message : String) -> String raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  let quote = match self.scanner.peek_raw() {
    Some('“') => '“'
    Some('‘') => '‘'
    _ => self.error_at(start, @pub.SL_SYNTAX, message)
  }
  ignore(self.scanner.advance_raw())
  let closing = if quote == '“' {
    '”'
  } else {
    '’'
  }
  let buffer : Array[Char] = []
  let mut closed = false
  while !closed {
    match self.scanner.peek_raw() {
      None => self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符串字面量缺少右引号。")
      Some('\n') | Some('\r') =>
        self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符串字面量不能跨行。")
      Some(ch) if ch == closing => {
        ignore(self.scanner.advance_raw())
        closed = true
      }
      Some('\\') => {
        ignore(self.scanner.advance_raw())
        buffer.push(self.scanner.parse_escape())
      }
      Some(_) => {
        match self.scanner.advance_raw() {
          Some(ch) => buffer.push(ch)
          None => ()
        }
      }
    }
  }
  String::from_array(buffer[:])
}

///|
fn Parser::parse_string_expression(self : Parser) -> @ast.Expr raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  let quote = match self.scanner.peek_raw() {
    Some('“') => '“'
    Some('‘') => '‘'
    _ => self.error_at(start, @pub.SL_SYNTAX, "此处应为文本字面量。")
  }
  ignore(self.scanner.advance_raw())
  let closing = if quote == '“' {
    '”'
  } else {
    '’'
  }
  let parts : Array[@ast.StringPart] = []
  let mut buffer : Array[Char] = []
  let mut has_interp = false
  let mut closed = false
  while !closed {
    match self.scanner.peek_raw() {
      None => self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符串字面量缺少右引号。")
      Some('\n') | Some('\r') =>
        self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符串字面量不能跨行。")
      Some(ch) if ch == closing => {
        ignore(self.scanner.advance_raw())
        closed = true
      }
      Some('\\') => {
        ignore(self.scanner.advance_raw())
        buffer.push(self.scanner.parse_escape())
      }
      Some('［') => {
        ignore(self.scanner.advance_raw())
        // 连续两个左方括号表示字面量左方括号。
        if self.scanner.at_char_raw('［') {
          ignore(self.scanner.consume_char_raw('［'))
          buffer.push('［')
        } else {
          has_interp = true
          if buffer.length() > 0 {
            parts.push(@ast.StringPart::Text(String::from_array(buffer[:])))
            buffer = []
          }
          let value = self.parse_expression()
          parts.push(@ast.StringPart::Expr(value))
          self.scanner.skip_trivia()
          if !self.scanner.consume_char_if('］') {
            self.error_here(@pub.SL_SYNTAX, "文本插值缺少右方括号「］」。")
          }
        }
      }
      Some('］') => {
        ignore(self.scanner.advance_raw())
        if self.scanner.at_char_raw('］') {
          ignore(self.scanner.consume_char_raw('］'))
          buffer.push('］')
        } else {
          buffer.push('］')
        }
      }
      Some(_) => {
        match self.scanner.advance_raw() {
          Some(ch) => buffer.push(ch)
          None => ()
        }
      }
    }
  }
  let meta = self.meta_from(start)
  if has_interp {
    if buffer.length() > 0 {
      parts.push(@ast.StringPart::Text(String::from_array(buffer[:])))
    }
    let expr : @ast.Expr = {
      kind: @ast.ExprKind::StringInterp({
        parts: parts,
        receiver: None,
        meta: meta,
      }),
      meta: meta,
    }
    expr
  } else {
    let expr : @ast.Expr = {
      kind: @ast.ExprKind::Literal(
        @ast.Literal::String(String::from_array(buffer[:])),
      ),
      meta: meta,
    }
    expr
  }
}

///|
fn Parser::parse_char_literal_expr(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("字符", "此处应为字符字面量。")
  self.scanner.skip_trivia()
  let quote = match self.scanner.peek_raw() {
    Some('‘') => '‘'
    Some('“') => '“'
    _ => self.error_here(@pub.SL_SYNTAX, "字符字面量缺少引号。")
  }
  ignore(self.scanner.advance_raw())
  let closing = if quote == '“' {
    '”'
  } else {
    '’'
  }
  let ch = match self.scanner.peek_raw() {
    None => self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符字面量缺少内容。")
    Some('\\') => {
      ignore(self.scanner.advance_raw())
      self.scanner.parse_escape()
    }
    Some(value) if value == closing =>
      self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符字面量缺少内容。")
    Some(value) => {
      ignore(self.scanner.advance_raw())
      value
    }
  }
  self.scanner.skip_trivia()
  if !self.scanner.consume_char_if(closing) {
    self.error_at(start, @pub.SL_UNCLOSED_LITERAL, "字符字面量缺少右引号。")
  }
  let meta = self.meta_from(start)
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Literal(@ast.Literal::Char(ch)),
    meta: meta,
  }
  expr
}

///|
fn Parser::parse_record_fields(
  self : Parser,
  allow_brackets : Bool,
) -> Array[@ast.FieldInit] raise @pub.CompileError {
  let fields : Array[@ast.FieldInit] = []
  self.scanner.skip_trivia()
  let bracketed = allow_brackets && self.scanner.consume_char_if('［')
  self.scanner.skip_trivia()
  if bracketed && self.scanner.consume_char_if('］') {
    return fields
  }
  if !bracketed &&
    (self.scanner.at_char('。') || self.scanner.at_char('，') ||
    self.scanner.at_char('；') || self.scanner.at_char('？') ||
    self.scanner.at_char('！')) {
    return fields
  }
  let mut running = true
  while running {
    let field_start = self.scanner.position()
    let field_name = self.parse_name(["为"], "记录字面量缺少字段名。")
    self.expect("为", "记录字面量缺少关键字「为」。")
    let value = self.parse_expression()
    fields.push({
      name: field_name,
      value: value,
      meta: self.meta_from(field_start),
    })
    self.scanner.skip_trivia()
    if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
      continue
    }
    if bracketed {
      self.scanner.skip_trivia()
      if !self.scanner.consume_char_if('］') {
        self.error_here(@pub.SL_SYNTAX, "记录字面量缺少右方括号「］」。")
      }
    }
    running = false
  }
  fields
}

///|
fn Parser::parse_map_entries(self : Parser) -> Array[@ast.MapEntry] raise @pub.CompileError {
  let entries : Array[@ast.MapEntry] = []
  self.scanner.skip_trivia()
  let bracketed = self.scanner.consume_char_if('［')
  self.scanner.skip_trivia()
  if bracketed && self.scanner.consume_char_if('］') {
    return entries
  }
  let mut running = true
  while running {
    let entry_start = self.scanner.position()
    let key = self.parse_expression()
    self.expect("为", "映射字面量缺少键值分隔「为」。")
    let value = self.parse_expression()
    entries.push({
      key: key,
      value: value,
      meta: self.meta_from(entry_start),
    })
    self.scanner.skip_trivia()
    if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
      continue
    }
    if bracketed {
      self.scanner.skip_trivia()
      if !self.scanner.consume_char_if('］') {
        self.error_here(@pub.SL_SYNTAX, "映射字面量缺少右方括号「］」。")
      }
    }
    running = false
  }
  entries
}

///|
fn Parser::parse_enum_literal_expr(
  self : Parser,
  type_name : String?,
  start : @pub.SourcePos,
) -> @ast.Expr raise @pub.CompileError {
  let constructor = self.parse_name(["、", "，", "。", "；", "）", "］"], "枚举字面量缺少案例名。")
  let fields : Array[@ast.FieldInit] = []
  let mut parsing_fields = true
  while parsing_fields {
    if self.scanner.consume_char_if('、') {
      // 顿号后为载荷字段
    } else if self.scanner.at_char('，') {
      let mark = self.scanner.mark()
      ignore(self.scanner.consume_char_if('，'))
      self.scanner.skip_trivia()
      let probe = self.scanner.parse_any_name(["为"])
      let is_field = probe.length() > 0 && self.scanner.consume_text("为")
      self.scanner.restore(mark)
      if is_field {
        ignore(self.scanner.consume_char_if('，'))
      } else {
        parsing_fields = false
        continue
      }
    } else {
      parsing_fields = false
      continue
    }
    let field_start = self.scanner.position()
    let field_name = self.parse_name(["为"], "枚举载荷缺少字段名。")
    self.expect("为", "枚举载荷缺少关键字「为」。")
    let value = self.parse_expression()
    fields.push({
      name: field_name,
      value: value,
      meta: self.meta_from(field_start),
    })
  }
  let meta = self.meta_from(start)
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::EnumLiteral({
      type_name: type_name,
      package_alias: None,
      constructor: constructor,
      fields: fields,
      meta: meta,
    }),
    meta: meta,
  }
  expr
}

///|
fn Parser::parse_optional_literal(self : Parser, start : @pub.SourcePos) -> @ast.Expr raise @pub.CompileError {
  self.expect("可选", "此处应为「可选」。")
  self.expect("：", "可选字面量缺少冒号「：」。")
  let ctor = self.parse_name(["、", "，", "。", "；", "）", "］"], "可选字面量缺少有值或无值。")
  if ctor == "无值" {
    let meta = self.meta_from(start)
    let callee = make_expr_var("None", meta)
    return make_call(callee, [], @ast.CallStyle::Constructor, meta)
  }
  if ctor != "有值" {
    self.error_at(start, @pub.SL_SYNTAX, "可选字面量只接受「有值」或「无值」。")
  }
  ignore(self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，'))
  let field_start = self.scanner.position()
  let field_name = self.parse_name(["为"], "可选有值缺少字段名。")
  if field_name != "值" {
    self.error_at(
      field_start,
      @pub.SL_SYNTAX,
      "可选字面量的载荷字段必须写作「值为」。",
    )
  }
  self.expect("为", "可选有值缺少关键字「为」。")
  let value = self.parse_expression()
  let meta = self.meta_from(start)
  let callee = make_expr_var("Some", meta)
  make_call(callee, [value], @ast.CallStyle::Constructor, meta)
}

///|
fn Parser::parse_result_literal(self : Parser, start : @pub.SourcePos) -> @ast.Expr raise @pub.CompileError {
  self.expect("成败", "此处应为「成败」。")
  self.expect("：", "成败字面量缺少冒号「：」。")
  let ctor_start = self.scanner.position()
  let ctor = self.parse_name(["、", "，", "。", "；", "）", "］"], "成败字面量缺少成功或失败。")
  if ctor != "成功" && ctor != "失败" {
    self.error_at(
      ctor_start,
      @pub.SL_SYNTAX,
      "成败字面量只接受「成功」或「失败」。",
    )
  }
  ignore(self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，'))
  let field_start = self.scanner.position()
  let field_name = self.parse_name(["为"], "成败载荷缺少字段名。")
  let expected_field = if ctor == "成功" { "值" } else { "原因" }
  if field_name != expected_field {
    self.error_at(
      field_start,
      @pub.SL_SYNTAX,
      "成败字面量「\{ctor}」的载荷字段必须写作「\{expected_field}为」。",
    )
  }
  self.expect("为", "成败载荷缺少关键字「为」。")
  let value = self.parse_expression()
  let meta = self.meta_from(start)
  let callee = make_expr_var(if ctor == "成功" {
    "Ok"
  } else {
    "Err"
  }, meta)
  make_call(callee, [value], @ast.CallStyle::Constructor, meta)
}
