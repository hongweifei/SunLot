///|
fn Parser::parse_statement(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  self.last_terminated = false
  self.quote_terminal = false
  if self.try_consume_connective() {
    return self.parse_statement()
  }
  if self.scanner.at_text("测试") {
    self.error_here(@pub.SL_SYNTAX, "测试声明只能出现在包顶层，不能嵌套在函数体或其他测试体内。")
  }
  if self.scanner.at_char('“') || self.scanner.at_char('‘') {
    let expr = self.parse_string_expression()
    match expr.kind {
      @ast.ExprKind::Literal(@ast.Literal::String(text)) => {
        self.quote_terminal = string_ends_with_terminal(text)
        let meta = expr.meta
        let stmt : @ast.Stmt = {
          kind: @ast.StmtKind::Comment(text),
          meta: meta,
        }
        return stmt
      }
      _ =>
        self.error_at(
          start,
          @pub.SL_SYNTAX,
          "独立成句的注释引语不能包含文本插值。",
        )
    }
  }
  if self.scanner.at_text("如果") {
    return self.parse_if_stmt()
  }
  if self.scanner.at_text("当") {
    return self.parse_while_stmt()
  }
  if self.scanner.at_text("对于") {
    return self.parse_for_stmt()
  }
  if self.scanner.at_text("按") {
    return self.parse_pattern_classification_stmt()
  }
  if self.scanner.at_text("尝试执行") {
    return self.parse_try_stmt()
  }
  if self.scanner.at_text("离开时") {
    return self.parse_cleanup_stmt()
  }
  if self.scanner.at_text("输出") {
    return self.parse_output_stmt()
  }
  if self.scanner.at_text("返回") {
    return self.parse_return_stmt()
  }
  if self.scanner.at_text("报错") {
    return self.parse_raise_stmt()
  }
  if self.scanner.at_text("将") {
    return self.parse_rethrow_stmt()
  }
  if self.scanner.at_text("断言") {
    return self.parse_assert_stmt()
  }
  if self.scanner.at_text("跳出") {
    ignore(self.scanner.consume_text("跳出"))
    let meta = self.meta_from(start)
    let stmt : @ast.Stmt = { kind: @ast.StmtKind::Break, meta: meta }
    return stmt
  }
  if self.scanner.at_text("继续") {
    ignore(self.scanner.consume_text("继续"))
    let meta = self.meta_from(start)
    let stmt : @ast.Stmt = { kind: @ast.StmtKind::Continue, meta: meta }
    return stmt
  }
  if self.scanner.at_text("以") || self.scanner.at_text("用") {
    let expr = self.parse_tool_expression(start)
    return self.finish_tool_statement(expr, start)
  }
  if self.scanner.at_text("求") {
    // 已登记函数名可能以「求」开头（如「求平台_当前目录」）：按最长已登记名称
    // 整体作为被调用函数，否则名称会在「当」「取」等终止词处被切断。
    let name = match self.scanner.registered_prefix() {
      Some(found) if found.to_array().length() > 1 => found
      _ => "求"
    }
    ignore(self.scanner.consume_text(name))
    let inner = if name == "求" {
      self.parse_expression()
    } else {
      let meta = self.meta_from(start)
      make_expr_var(name, meta)
    }
    let expr = self.ensure_evaluation_call(inner)
    let meta = self.meta_from(start)
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Evaluate(expr),
      meta: meta,
    }
    return stmt
  }
  if self.scanner.at_text("固定") {
    ignore(self.scanner.consume_text("固定"))
    let fixed_name = self.parse_name(["为", "（"], "固定名称声明缺少名称。")
    let fixed_type = self.parse_type_annotation_after_name()
    self.register_name(fixed_name)
    self.expect("为", "固定名称声明缺少关键字「为」。")
    let fixed_value = self.parse_expression()
    let fixed_meta = self.meta_from(start)
    let decl : @ast.ConstDecl = {
      name: fixed_name,
      type_expr: fixed_type,
      value: fixed_value,
      visibility: @ast.Visibility::Private,
      meta: fixed_meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::ConstDecl(decl),
      meta: fixed_meta,
    }
    return stmt
  }
  // 动宾句：已登记函数名直接后接受事实参，可带「，记作名称（类型）」捕获。
  match self.longest_function_prefix() {
    Some(predicate) => {
      let registered = match self.scanner.registered_prefix() {
        Some(value) => value
        None => predicate
      }
      if registered == predicate {
        let call_mark = self.scanner.mark()
        self.scanner.advance_count(predicate.to_array().length())
        if self.is_verb_object_argument_start() {
          let callee_meta = self.meta_between(start, self.scanner.position())
          let callee = make_expr_var(predicate, callee_meta)
          let args : Array[@ast.Expr] = []
          let mut parsing = true
          while parsing {
            args.push(self.parse_expression())
            if self.scanner.consume_char_if('、') ||
              self.scanner.consume_text("和") {
              continue
            }
            parsing = false
          }
          let meta = self.meta_from(start)
          let call = make_call(
            callee,
            args,
            @ast.CallStyle::VerbObject,
            meta,
          )
          return self.finish_tool_statement(call, start)
        }
        self.scanner.restore(call_mark)
      }
    }
    None => ()
  }
  // 名称声明、赋值、追加或表达式语句
  let mark = self.scanner.mark()
  let name = self.parse_name([], "此处应为语句。")
  let ann_mark = self.scanner.mark()
  let type_ann = self.parse_type_annotation_after_name()
  if self.scanner.at_text("固定") {
    ignore(self.scanner.consume_text("固定"))
    self.expect("为", "固定名称声明缺少「为」。")
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let decl : @ast.ConstDecl = {
      name: name,
      type_expr: type_ann,
      value: value,
      visibility: @ast.Visibility::Private,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::ConstDecl(decl),
      meta: meta,
    }
    return stmt
  }
  if self.scanner.at_text("为") {
    self.register_name(name)
    ignore(self.scanner.consume_text("为"))
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let decl : @ast.VarDecl = {
      name: name,
      pattern: None,
      type_expr: type_ann,
      value: Some(value),
      is_mut: true,
      visibility: @ast.Visibility::Private,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::VarDecl(decl),
      meta: meta,
    }
    return stmt
  }
  self.scanner.restore(ann_mark)
  self.scanner.restore(mark)
  let plus_mark = self.scanner.mark()
  let target = self.parse_postfix()
  let assignable = match target.kind {
    @ast.ExprKind::Var(_) |
    @ast.ExprKind::Member(_) |
    @ast.ExprKind::Index(_) => true
    _ => false
  }
  if assignable && self.scanner.at_text("加上") {
    ignore(self.scanner.consume_text("加上"))
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let sum = make_binary(@ast.BinaryOp::Add, target, value)
    let assign : @ast.AssignStmt = {
      target: target,
      op: @ast.AssignOp::Assign,
      value: sum,
      meta: meta,
    }
    return {
      kind: @ast.StmtKind::Assign(assign),
      meta: meta,
    }
  }
  self.scanner.restore(plus_mark)
  let expr = self.parse_expression()
  self.finish_expression_statement(expr, start)
}

///|
 fn Parser::finish_expression_statement(
   self : Parser,
   expr : @ast.Expr,
   start : @pub.SourcePos,
 ) -> @ast.Stmt raise @pub.CompileError {
   let capture_mark = self.scanner.mark()
   self.scanner.skip_trivia()
   if self.scanner.consume_char_if('，') && self.scanner.consume_text("记作") {
     let name = self.parse_name([], "捕获结果缺少名称。")
     let type_expr = self.parse_type_annotation_after_name()
     self.register_name(name)
     let meta = self.meta_from(start)
     let decl : @ast.VarDecl = {
       name: name,
       pattern: None,
       type_expr: type_expr,
       value: Some(expr),
       is_mut: true,
       visibility: @ast.Visibility::Private,
       meta: meta,
     }
     return {
       kind: @ast.StmtKind::VarDecl(decl),
       meta: meta,
     }
   }
   self.scanner.restore(capture_mark)
   if self.scanner.consume_text("变为") {
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let assign : @ast.AssignStmt = {
      target: expr,
      op: @ast.AssignOp::Assign,
      value: value,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Assign(assign),
      meta: meta,
    }
    return stmt
  }
  if self.scanner.consume_text("增加") || self.scanner.consume_text("加上") {
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let target_copy = expr
    let sum = make_binary(@ast.BinaryOp::Add, expr, value)
    let assign : @ast.AssignStmt = {
      target: target_copy,
      op: @ast.AssignOp::Assign,
      value: sum,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Assign(assign),
      meta: meta,
    }
    return stmt
  }
  if self.scanner.at_text("末尾") {
    ignore(self.scanner.consume_text("末尾"))
    self.expect("追加", "末尾追加语句缺少「追加」。")
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let append : @ast.AppendStmt = {
      target: expr,
      value: value,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Append(append),
      meta: meta,
    }
    return stmt
  }
  if self.scanner.consume_text("追加") {
    let value = self.parse_expression()
    let meta = self.meta_from(start)
    let append : @ast.AppendStmt = {
      target: expr,
      value: value,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Append(append),
      meta: meta,
    }
    return stmt
  }
  let meta = self.meta_from(start)
  let call_expr = self.ensure_evaluation_call(expr)
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Evaluate(call_expr),
    meta: meta,
  }
  stmt
}

///|
fn Parser::parse_output_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("输出", "此处应为关键字「输出」。")
   let args : Array[@ast.Expr] = []
   self.scanner.skip_trivia()
   let saved_disambiguation = self.disambiguate_output
   self.disambiguate_output = true
   if !(self.scanner.at_char('。') || self.scanner.at_char('，') ||
     self.scanner.at_char('；') || self.scanner.at_char('？') ||
     self.scanner.at_char('！') || self.scanner.at_end() ||
     self.scanner.at_text("否则")) {
     let mut running = true
     while running {
       args.push(self.parse_expression())
       if self.scanner.consume_char_if('、') {
         continue
       }
       running = false
     }
   }
   self.disambiguate_output = saved_disambiguation
   let meta = self.meta_from(start)
  if args.length() > 0 {
    self.quote_terminal = expr_ends_terminal_string(args[args.length() - 1])
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Display(args),
    meta: meta,
  }
  stmt
}

///|
fn Parser::parse_return_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("返回", "此处应为关键字「返回」。")
  let value = self.parse_expression()
  let meta = self.meta_from(start)
  self.quote_terminal = expr_ends_terminal_string(value)
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Return(Some(value)),
    meta: meta,
  }
  stmt
}

///|
fn Parser::parse_raise_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("报错", "此处应为关键字「报错」。")
  self.scanner.skip_trivia()
  if self.scanner.at_char('“') || self.scanner.at_char('‘') {
    let first = self.parse_string_expression()
    let args : Array[@ast.Expr] = [first]
    // 通用报错最多接受两个文本实参：代码与说明；第三实参交给语义层实参个数诊断。
    while self.scanner.consume_char_if('、') {
      args.push(self.parse_string_expression())
    }
    let meta = self.meta_from(start)
    let callee = make_expr_var("报错", meta)
    let call = make_call(callee, args, @ast.CallStyle::Constructor, meta)
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Raise(call),
      meta: meta,
    }
    return stmt
  }
  // 类型化错误：报错错误类型：构造子、字段为值、...
  let error_type = self.parse_name(["："], "报错语句缺少错误类型名。")
  self.expect("：", "类型化报错缺少冒号「：」。")
  let constructor = self.parse_name(["、", "，", "。", "；", "）"], "类型化报错缺少构造子名。")
  let fields : Array[@ast.FieldInit] = []
  let mut parsing = true
  while parsing {
    if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
      let field_start = self.scanner.position()
      let field_name = self.parse_name(["为"], "类型化报错载荷缺少字段名。")
      self.expect("为", "类型化报错载荷缺少「为」。")
      let value = self.parse_expression()
      fields.push({
        name: field_name,
        value: value,
        meta: self.meta_from(field_start),
      })
    } else {
      parsing = false
    }
  }
  let meta = self.meta_from(start)
  let value : @ast.Expr = {
    kind: @ast.ExprKind::EnumLiteral({
      type_name: Some(error_type),
      package_alias: None,
      constructor: constructor,
      fields: fields,
      meta: meta,
    }),
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Raise(value),
    meta: meta,
  }
  stmt
}

///|
fn Parser::parse_rethrow_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("将", "传播错误语句应以「将」开始。")
  let value = self.parse_expression()
  self.expect("报出", "传播错误语句缺少「报出」。")
  let meta = self.meta_from(start)
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Raise(value),
    meta: meta,
  }
  stmt
}

///|
fn Parser::parse_assert_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("断言", "此处应为关键字「断言」。")
  let value = self.parse_expression()
  let meta = self.meta_from(start)
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Assert(value),
    meta: meta,
  }
  stmt
}

///|
fn Parser::parse_cleanup_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("离开时", "此处应为「离开时」。")
  ignore(self.scanner.consume_char_if('，'))
  let body_stmt = self.parse_statement()
  match body_stmt.kind {
    @ast.StmtKind::Return(_) |
    @ast.StmtKind::Break |
    @ast.StmtKind::Continue |
    @ast.StmtKind::Raise(_) |
    @ast.StmtKind::ErrorPropagate(_) |
    @ast.StmtKind::TryCatch(_) |
    @ast.StmtKind::Cleanup(_) |
    @ast.StmtKind::If(_) |
    @ast.StmtKind::Loop(_) |
    @ast.StmtKind::Match(_) |
    @ast.StmtKind::Sequence(_) |
    @ast.StmtKind::Block(_) |
    @ast.StmtKind::LocalFunction(_) =>
      self.error_at(
        start,
        @pub.SL_SYNTAX,
        "清理语句只能是一条不含控制转移的普通语句或表达式语句。",
      )
    _ => ()
  }
  let body_meta = body_stmt.meta
  let body : @ast.Block = {
    stmts: [body_stmt],
    tail: None,
    meta: body_meta,
  }
  let meta = self.meta_from(start)
  let cleanup : @ast.CleanupStmt = {
    kind: @ast.CleanupKind::Defer,
    body: body,
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Cleanup(cleanup),
    meta: meta,
  }
  stmt
}
