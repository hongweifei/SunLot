///|
fn Parser::parse_primary(self : Parser) -> @ast.Expr raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  // 无名函数
  if self.scanner.at_text("无名函数") {
    return self.parse_anonymous_function(start)
  }
  // 字符字面量
  if self.scanner.at_text("字符") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("字符"))
    self.scanner.skip_trivia()
    if self.scanner.at_char('“') || self.scanner.at_char('‘') {
      self.scanner.restore(mark)
      return self.parse_char_literal_expr()
    }
    self.scanner.restore(mark)
  }
  // 字符串字面量
  if self.scanner.at_char('“') || self.scanner.at_char('‘') {
    return self.parse_string_expression()
  }
  // 表、元组、记录、映射、枚举、可选、成败字面量
  if self.scanner.at_text("表") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("表"))
    if self.scanner.consume_char_if('：') {
      let elements : Array[@ast.Expr] = []
      self.scanner.skip_trivia()
      if !(self.scanner.at_char('。') || self.scanner.at_char('，') ||
        self.scanner.at_char('；') || self.scanner.at_char('？') ||
        self.scanner.at_char('！')) {
        let mut running = true
        while running {
          elements.push(self.parse_expression())
          if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
            continue
          }
          running = false
        }
      }
      let meta = self.meta_from(start)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::ArrayLiteral({
          elements: elements,
          is_fixed: false,
          meta: meta,
        }),
        meta: meta,
      }
      return expr
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("元组") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("元组"))
    if self.scanner.consume_char_if('：') {
      let items : Array[@ast.Expr] = []
      let mut running = true
      while running {
        items.push(self.parse_expression())
        if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
          continue
        }
        running = false
      }
      let meta = self.meta_from(start)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::Tuple(items),
        meta: meta,
      }
      return expr
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("记录") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("记录"))
    if self.scanner.consume_char_if('：') {
      let fields = self.parse_record_fields(true)
      let meta = self.meta_from(start)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::StructLiteral({
          type_name: None,
          package_alias: None,
          fields: fields,
          spread: None,
          meta: meta,
        }),
        meta: meta,
      }
      return expr
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("映射") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("映射"))
    if self.scanner.consume_char_if('：') {
      let entries = self.parse_map_entries()
      let meta = self.meta_from(start)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::MapLiteral({
          entries: entries,
          meta: meta,
        }),
        meta: meta,
      }
      return expr
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("枚举") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("枚举"))
    if self.scanner.consume_char_if('：') {
      return self.parse_enum_literal_expr(None, start)
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("可选") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("可选"))
    if self.scanner.at_char('：') {
      self.scanner.restore(mark)
      return self.parse_optional_literal(start)
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("成败") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("成败"))
    if self.scanner.at_char('：') {
      self.scanner.restore(mark)
      return self.parse_result_literal(start)
    }
    self.scanner.restore(mark)
  }
  // 布尔与空字面量
  if self.at_exact_word("真") {
    ignore(self.scanner.consume_text("真"))
    let meta = self.meta_from(start)
    let expr : @ast.Expr = {
      kind: @ast.ExprKind::Literal(@ast.Literal::Bool(true)),
      meta: meta,
    }
    return expr
  }
  if self.at_exact_word("假") {
    ignore(self.scanner.consume_text("假"))
    let meta = self.meta_from(start)
    let expr : @ast.Expr = {
      kind: @ast.ExprKind::Literal(@ast.Literal::Bool(false)),
      meta: meta,
    }
    return expr
  }
  if self.at_exact_word("空") {
    ignore(self.scanner.consume_text("空"))
    let meta = self.meta_from(start)
    let expr : @ast.Expr = {
      kind: @ast.ExprKind::Literal(@ast.Literal::Unit),
      meta: meta,
    }
    return expr
  }
  // 数字字面量
  match self.scanner.try_parse_number() {
    Some(raw) => {
      let meta = self.meta_from(start)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::Literal(number_literal_to_ast(raw)),
        meta: meta,
      }
      return expr
    }
    None => ()
  }
  // 函数值：取限定名的函数值
  if self.scanner.at_text("取") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("取"))
    let callee = self.parse_qualified_name_expr()
    if self.scanner.consume_text("的函数值") {
      let meta = self.meta_from(start)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::FunctionRef(callee),
        meta: meta,
      }
      return expr
    }
    self.scanner.restore(mark)
  }
  // 工具句表达式
  if self.scanner.at_text("以") || self.scanner.at_text("用") {
    return self.parse_tool_expression(start)
  }
  // 调用函数值
  if self.scanner.at_text("调用") {
    ignore(self.scanner.consume_text("调用"))
    let callee = self.parse_postfix()
    let meta = self.meta_from(start)
    return make_call(callee, [], @ast.CallStyle::Direct, meta)
  }
  // 求值句作为表达式
  if self.scanner.at_text("求") {
    ignore(self.scanner.consume_text("求"))
    let inner = self.parse_expression()
    let meta = self.meta_from(start)
    match inner.kind {
      @ast.ExprKind::Var(_) | @ast.ExprKind::Member(_) =>
        make_call(inner, [], @ast.CallStyle::Evaluation, meta)
      _ => inner
    }
  } else {
    // 名称、类型引导字面量
    let name = self.parse_name(["：", "的", "、", "，", "。", "；", "？", "！", "）", "］", "和"], "此处应为表达式。")
    let type_literal_name = name == "记录" || name == "映射" || name == "枚举" ||
      array_has(self.record_types, name) || array_has(self.map_types, name) ||
      array_has(self.enum_types, name)
    if type_literal_name && self.scanner.consume_char_if('：') {
      if array_has(self.record_types, name) {
        let fields = self.parse_record_fields(true)
        let meta = self.meta_from(start)
        let expr : @ast.Expr = {
          kind: @ast.ExprKind::StructLiteral({
            type_name: Some(name),
            package_alias: None,
            fields: fields,
            spread: None,
            meta: meta,
          }),
          meta: meta,
        }
        return expr
      }
      if name == "记录" {
        let fields = self.parse_record_fields(true)
        let meta = self.meta_from(start)
        let expr : @ast.Expr = {
          kind: @ast.ExprKind::StructLiteral({
            type_name: None,
            package_alias: None,
            fields: fields,
            spread: None,
            meta: meta,
          }),
          meta: meta,
        }
        return expr
      }
      if name == "映射" || array_has(self.map_types, name) {
        let entries = self.parse_map_entries()
        let meta = self.meta_from(start)
        let expr : @ast.Expr = {
          kind: @ast.ExprKind::MapLiteral({
            entries: entries,
            meta: meta,
          }),
          meta: meta,
        }
        return expr
      }
      if array_has(self.enum_types, name) || name == "枚举" {
        return self.parse_enum_literal_expr(Some(name), start)
      }
    }
    let meta = self.meta_from(start)
    if self.is_known_function(name) {
      let callee = make_expr_var(name, meta)
      make_call(callee, [], @ast.CallStyle::Direct, meta)
    } else {
      make_expr_var(name, meta)
    }
  }
}

///|
fn Parser::parse_anonymous_function(self : Parser, start : @pub.SourcePos) -> @ast.Expr raise @pub.CompileError {
  self.expect("无名函数", "此处应为「无名函数」。")
  let base_indent = self.line_indent()
  let mut params : Array[@ast.Param] = []
  let mut return_type : @ast.TypeExpr? = None
  let mut effect : @ast.EffectSpec? = None
  let mut body : @ast.Block? = None
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    if self.scanner.at_char('：') {
      ignore(self.scanner.consume_char_if('：'))
      body = Some(self.parse_group_after_colon(base_indent))
      running = false
      continue
    }
    if self.scanner.consume_text("接受") {
      params = self.parse_params()
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.consume_text("如下") {
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.at_text("可能失败") {
      ignore(self.scanner.consume_text("可能失败"))
      if self.scanner.consume_text("于") {
        let error_type = self.parse_type()
        effect = Some(@ast.EffectSpec::RaiseTypes([error_type]))
      } else {
        effect = Some(@ast.EffectSpec::RaiseAny)
      }
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.consume_text("返回类型为") || self.scanner.consume_text("返回类型是") {
      return_type = Some(self.parse_type())
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.at_text("返回") {
      ignore(self.scanner.consume_text("返回"))
      let value = self.parse_expression()
      let meta = self.meta_from(start)
      let ret_stmt : @ast.Stmt = {
        kind: @ast.StmtKind::Return(Some(value)),
        meta: meta,
      }
      body = Some({
        stmts: [ret_stmt],
        tail: None,
        meta: meta,
      })
      running = false
      continue
    }
    if self.scanner.consume_char_if('，') {
      continue
    }
    running = false
  }
  let meta = self.meta_from(start)
  let block = match body {
    Some(value) => value
    None => {
      let block : @ast.Block = {
        stmts: [],
        tail: None,
        meta: meta,
      }
      block
    }
  }
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Closure({
      params: params,
      return_type: return_type,
      body: block,
      is_async: false,
      effect: effect,
      meta: meta,
    }),
    meta: meta,
  }
  expr
}
