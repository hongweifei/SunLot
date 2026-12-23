///|
fn Parser::parse_if_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("如果", "此处应为关键字「如果」。")
  let condition = self.parse_expression()
  let mut then_block : @ast.Block? = None
  let mut consumed_terminator = false
  self.scanner.skip_trivia()
  let mut has_then_word = false
  if self.scanner.consume_char_if('，') {
    if self.scanner.consume_text("则") {
      has_then_word = true
    }
  } else if self.scanner.consume_text("则") {
    has_then_word = true
  }
  if self.scanner.consume_char_if('：') {
    let block = self.parse_group_after_colon()
    then_block = Some(block)
    consumed_terminator = true
  } else {
    let _ = has_then_word
    let stmt = self.parse_statement()
    let meta = stmt.meta
    then_block = Some({
      stmts: [stmt],
      tail: None,
      meta: meta,
    })
    self.scanner.skip_trivia()
    if self.scanner.at_char('，') {
      let comma_mark = self.scanner.mark()
      let comma_pos = self.scanner.position()
      ignore(self.scanner.consume_char_if('，'))
      self.scanner.skip_trivia()
      if self.scanner.at_text("否则") {
        self.error_at(
          comma_pos,
          @pub.SL_SYNTAX,
          "成立分支未用句号或分号收束，不能在逗号后直接写「否则」。",
        )
      }
      self.scanner.restore(comma_mark)
    }
    if self.scanner.consume_char_if('。') ||
      self.scanner.consume_char_if('？') ||
      self.scanner.consume_char_if('！') ||
      self.scanner.consume_char_if('；') {
      consumed_terminator = true
    } else if self.quote_terminal {
      consumed_terminator = true
    }
    self.quote_terminal = false
    if !consumed_terminator && self.scanner.at_text("否则") {
      self.error_here(
        @pub.SL_SYNTAX,
        "成立分支未用句号或分号收束，不能在缺少收束标点后直接写「否则」。",
      )
    }
  }
  let mut else_block : @ast.Block? = None
  self.scanner.skip_trivia()
  if self.scanner.consume_text("否则") {
    if self.scanner.consume_char_if('：') {
      else_block = Some(self.parse_group_after_colon())
    } else if self.scanner.at_text("如果") {
      let nested = self.parse_if_stmt()
      let nested_meta = nested.meta
      else_block = Some({
        stmts: [nested],
        tail: None,
        meta: nested_meta,
      })
    } else {
      let stmt = self.parse_statement()
      let quote_ended = self.quote_terminal
      self.quote_terminal = false
      let meta = stmt.meta
      else_block = Some({
        stmts: [stmt],
        tail: None,
        meta: meta,
      })
      self.scanner.skip_trivia()
      let punctuation_ended = self.scanner.consume_char_if('。') ||
        self.scanner.consume_char_if('？') ||
        self.scanner.consume_char_if('！') ||
        self.scanner.consume_char_if('；')
      if !punctuation_ended && !quote_ended && !self.scanner.at_char('，') {
        self.error_here(
          @pub.SL_SYNTAX,
          "否则分支缺少收束句号「。」。",
        )
      }
    }
    consumed_terminator = true
  }
  self.quote_terminal = false
  let meta = self.meta_from(start)
  let if_stmt : @ast.IfStmt = {
    condition: condition,
    then_block: match then_block {
      Some(value) => value
      None => {
        stmts: [],
        tail: None,
        meta: meta,
      }
    },
    else_block: else_block,
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::If(if_stmt),
    meta: meta,
  }
  self.last_terminated = consumed_terminator
  stmt
}

///|
fn Parser::parse_while_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("当", "此处应为关键字「当」。")
  let condition = self.parse_expression()
  self.scanner.skip_trivia()
  if self.scanner.consume_text("的时候") {
    // 完成条件子句
  } else if self.scanner.consume_text("时") {
    // 完成条件子句
  } else if self.scanner.consume_char_if('，') {
    if !self.scanner.consume_text("重复") {
      ignore(self.scanner.consume_text("执行"))
    }
  }
  self.expect("：", "当型循环缺少冒号「：」。")
  let body = self.parse_group_after_colon()
  let meta = self.meta_from(start)
  let loop_stmt : @ast.LoopStmt = {
    kind: @ast.LoopStmtKind::While(condition, body),
    label: None,
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Loop(loop_stmt),
    meta: meta,
  }
  self.last_terminated = true
  stmt
}

///|
fn Parser::parse_for_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("对于", "此处应为关键字「对于」。")
  self.scanner.skip_trivia()
  if self.scanner.consume_text("从") {
    // 计数循环
    let start_value = self.parse_expression()
    self.expect("到", "计数循环缺少关键字「到」。")
    let end_value = self.parse_expression()
    self.expect("的", "计数循环缺少结构助词「的」。")
    if !(self.scanner.consume_text("每一个") || self.scanner.consume_text("每个")) {
      self.error_here(@pub.SL_SYNTAX, "计数循环缺少关键字「每一个」或「每个」。")
    }
    self.scanner.skip_trivia()
    let var_start = self.scanner.position()
    let var_name = self.parse_name(["：", "，"], "计数循环缺少循环变量名。")
    self.register_name(var_name)
    let var_meta = self.meta_between(var_start, self.scanner.position())
    if self.scanner.consume_char_if('，') {
      if !self.scanner.consume_text("每次") {
        ignore(self.scanner.consume_text("重复"))
      }
    }
    self.expect("：", "计数循环缺少冒号「：」。")
    let body = self.parse_group_after_colon()
    let meta = self.meta_from(start)
    let pattern : @ast.Pattern = {
      kind: @ast.PatternKind::Var(var_name),
      meta: var_meta,
    }
    let loop_stmt : @ast.LoopStmt = {
      kind: @ast.LoopStmtKind::ForRange(
        pattern,
        start_value,
        end_value,
        @ast.RangeKind::Inclusive,
        body,
      ),
      label: None,
      meta: meta,
    }
    let stmt : @ast.Stmt = {
      kind: @ast.StmtKind::Loop(loop_stmt),
      meta: meta,
    }
    self.last_terminated = true
    return stmt
  }
  // 遍历循环
  let iterable = self.parse_expression()
  self.expect("中的", "遍历循环缺少「中的」。")
  if !(self.scanner.consume_text("每一个") || self.scanner.consume_text("每个")) {
    self.error_here(@pub.SL_SYNTAX, "遍历循环缺少关键字「每一个」或「每个」。")
  }
  self.scanner.skip_trivia()
  let var_start = self.scanner.position()
  let var_name = self.parse_name(["：", "，"], "遍历循环缺少元素名称。")
  self.register_name(var_name)
  let var_meta = self.meta_between(var_start, self.scanner.position())
  self.expect("：", "遍历循环缺少冒号「：」。")
  let body = self.parse_group_after_colon()
  let meta = self.meta_from(start)
  let pattern : @ast.Pattern = {
    kind: @ast.PatternKind::Var(var_name),
    meta: var_meta,
  }
  let loop_stmt : @ast.LoopStmt = {
    kind: @ast.LoopStmtKind::ForIn(pattern, iterable, body),
    label: None,
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Loop(loop_stmt),
    meta: meta,
  }
  self.last_terminated = true
  stmt
}

///|
fn Parser::parse_pattern_classification_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("按", "模式分类应以「按」开始。")
  let scrutinee = self.parse_expression()
  self.expect("分类如下", "模式分类缺少「分类如下」。")
  self.expect("：", "模式分类缺少冒号「：」。")
  let arms : Array[@ast.MatchStmtArm] = []
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    let arm_start = self.scanner.position()
    let pattern = self.parse_pattern()
    self.expect("：", "分类分支缺少冒号「：」。")
    let branch_stmts : Array[@ast.Stmt] = []
    let mut body_running = true
    while body_running {
      branch_stmts.push(self.parse_statement())
      let statement_closed = self.last_terminated
      let quote_terminal = self.quote_terminal
      self.last_terminated = false
      self.quote_terminal = false
      self.scanner.skip_trivia()
      if self.scanner.consume_char_if('，') {
        continue
      }
      if self.scanner.at_char('；') ||
        self.scanner.at_char('。') ||
        self.scanner.at_char('？') ||
        self.scanner.at_char('！') ||
        self.scanner.at_end() {
        body_running = false
      } else if statement_closed {
        // 复合语句已结束自身语句组，分类分支直接接续下一条语句。
        continue
      } else {
        let _ = quote_terminal
        body_running = false
      }
    }
    let arm_meta = self.meta_from(arm_start)
    let body_block : @ast.Block = {
      stmts: branch_stmts,
      tail: None,
      meta: arm_meta,
    }
    arms.push({
      pattern: pattern,
      guard_expr: None,
      body: body_block,
      meta: arm_meta,
    })
    self.scanner.skip_trivia()
    if self.scanner.consume_char_if('；') {
      continue
    }
    if self.scanner.consume_char_if('。') ||
      self.scanner.consume_char_if('？') ||
      self.scanner.consume_char_if('！') {
      self.scanner.skip_trivia()
      if !(self.scanner.consume_char_if('。') ||
        self.scanner.consume_char_if('？') ||
        self.scanner.consume_char_if('！')) {
        self.error_here(
          @pub.SL_SYNTAX,
          "分类语句缺少收束句号「。」。",
        )
      }
      running = false
      continue
    }
    if self.scanner.at_end() {
      self.error_here(@pub.SL_SYNTAX, "分类语句缺少收束句号「。」。")
    }
    self.error_here(@pub.SL_SYNTAX, "分类分支缺少分隔分号「；」或收束句号「。」。")
  }
  let meta = self.meta_from(start)
  let match_stmt : @ast.MatchStmt = {
    scrutinee: scrutinee,
    arms: arms,
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::Match(match_stmt),
    meta: meta,
  }
  self.last_terminated = true
  stmt
}

///|
fn Parser::parse_try_stmt(self : Parser) -> @ast.Stmt raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("尝试执行", "此处应为「尝试执行」。")
  self.expect("：", "尝试执行缺少冒号「：」。")
  let try_block = self.parse_group_after_colon()
  let try_meta = try_block.meta
  let body : @ast.Expr = {
    kind: @ast.ExprKind::BlockExpr(try_block),
    meta: try_meta,
  }
  let catches : Array[@ast.CatchArm] = []
  self.scanner.skip_trivia()
  if self.scanner.at_text("如果出错") {
    let err_start = self.scanner.position()
    ignore(self.scanner.consume_text("如果出错"))
    let mut pattern : @ast.Pattern = {
      kind: @ast.PatternKind::Wildcard,
      meta: self.meta_from(err_start),
    }
    let mut has_binding = false
    self.scanner.skip_trivia()
    if self.scanner.consume_char_if('，') {
      if self.scanner.consume_text("将错误记作") {
        let name = self.parse_name(["："], "错误绑定缺少名称。")
        self.register_name(name)
        pattern = {
          kind: @ast.PatternKind::Var(name),
          meta: self.meta_from(err_start),
        }
        has_binding = true
      }
    } else if self.scanner.consume_text("将错误记作") {
      let name = self.parse_name(["："], "错误绑定缺少名称。")
      self.register_name(name)
      pattern = {
        kind: @ast.PatternKind::Var(name),
        meta: self.meta_from(err_start),
      }
      has_binding = true
    }
    let _ = has_binding
    self.expect("：", "错误处理块缺少冒号「：」。")
    let handler = self.parse_group_after_colon()
    let arm_meta = self.meta_from(err_start)
    catches.push({
      pattern: pattern,
      body: handler,
      meta: arm_meta,
    })
  }
  let meta = self.meta_from(start)
  let try_stmt : @ast.TryCatchStmt = {
    body: body,
    catches: catches,
    no_error_name: None,
    no_error_block: None,
    meta: meta,
  }
  let stmt : @ast.Stmt = {
    kind: @ast.StmtKind::TryCatch(try_stmt),
    meta: meta,
  }
  self.last_terminated = true
  stmt
}
