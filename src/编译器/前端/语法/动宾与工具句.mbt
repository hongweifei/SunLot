///|
fn Parser::parse_tool_expression(self : Parser, start : @pub.SourcePos) -> @ast.Expr raise @pub.CompileError {
  if !self.scanner.consume_text("以") {
    self.expect("用", "工具句应以「以」或「用」开始。")
  }
  let args : Array[@ast.Expr] = []
  let mut parsing = true
  self.scanner.set_function_name_stop(true)
  while parsing {
    args.push(self.parse_expression())
    if self.scanner.consume_char_if('、') || self.scanner.consume_text("和") {
      continue
    }
    parsing = false
  }
  self.scanner.set_function_name_stop(false)
  let callee = if self.scanner.consume_text("求") {
    self.parse_qualified_name_expr()
  } else if self.scanner.consume_text("调用") {
    self.parse_postfix()
  } else {
    self.parse_qualified_name_expr()
  }
  let meta = self.meta_from(start)
  make_call(callee, args, @ast.CallStyle::Instrument, meta)
}

///|
fn Parser::ensure_evaluation_call(self : Parser, expr : @ast.Expr) -> @ast.Expr {
  let _ = self
  match expr.kind {
    @ast.ExprKind::Var(_) | @ast.ExprKind::Member(_) =>
      make_call(expr, [], @ast.CallStyle::Evaluation, expr.meta)
    _ => expr
  }
}

///|
/// 消费语句开头的篇章连接词及其逗号；连接词独立于表达式与语句节点。
fn Parser::try_consume_connective(self : Parser) -> Bool {
  let words = [
    "接着", "随后", "然后", "于是", "因此", "然而", "而且", "首先", "另外",
    "例如", "总之", "最后",
  ]
  for word in words {
    let mark = self.scanner.mark()
    self.scanner.skip_trivia()
    if self.scanner.consume_text(word) && self.scanner.consume_char_if('，') {
      return true
    }
    self.scanner.restore(mark)
  }
  false
}

///|
fn Parser::is_verb_object_argument_start(self : Parser) -> Bool {
  match self.scanner.peek_raw() {
    Some(ch) =>
      (@lex.is_han(ch) && ch != '的') || @lex.is_ascii_digit(ch) ||
      ch == '“' || ch == '‘'
    None => false
  }
}

///|
fn Parser::finish_tool_statement(
  self : Parser,
  expr : @ast.Expr,
  start : @pub.SourcePos,
) -> @ast.Stmt raise @pub.CompileError {
  let mark = self.scanner.mark()
  self.scanner.skip_trivia()
  if self.scanner.consume_char_if('，') && self.scanner.consume_text("记作") {
    let var_start = self.scanner.position()
    let name = self.parse_name([], "捕获结果缺少名称。")
    let type_expr = self.parse_type_annotation_after_name()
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
    self.register_name(name);
    let _ = var_start;
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::VarDecl(decl),
      meta: meta,
    }
    return stmt
  }
  self.scanner.restore(mark)
  let meta = self.meta_from(start)
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Evaluate(expr),
    meta: meta,
  }
  stmt
}
