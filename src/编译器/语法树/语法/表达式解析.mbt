///|
/// 中文表达式与语句解析。
/// 覆盖受事句、求值句、工具句、动宾句、判断句、中文运算符优先级与各类语句。

///|
fn Parser::at_exact_word(self : Parser, word : String) -> Bool {
  self.scanner.skip_trivia()
  if !self.scanner.starts_text_raw(word) {
    return false
  }
  let next = self.scanner.offset() + word.to_array().length()
  match self.scanner.char_at(next) {
    None => true
    Some(ch) =>
      if @lex.is_ascii_digit(ch) {
        false
      } else if @lex.is_han(ch) {
        let mut starts_stop = false
        for stop in @lex.default_name_stops() {
          if self.scanner.starts_text_at(next, stop) {
            starts_stop = true
          }
        }
        starts_stop
      } else {
        true
      }
  }
}

///|
fn number_literal_to_ast(raw : @lex.NumberLiteral) -> @ast.Literal {
  match raw {
    @lex.NumberLiteral::Int(value) => @ast.Literal::Int(value)
    @lex.NumberLiteral::Int64(value) => @ast.Literal::Int64(value)
    @lex.NumberLiteral::UInt64(value) => @ast.Literal::UInt64(value)
    @lex.NumberLiteral::Float(value) => @ast.Literal::Float(value)
  }
}

///|
fn make_expr_var(name : String, meta : @ast.NodeMeta) -> @ast.Expr {
  let expr : @ast.Expr = { kind: @ast.ExprKind::Var(name), meta: meta }
  expr
}

///|
fn make_binary(op : @ast.BinaryOp, left : @ast.Expr, right : @ast.Expr) -> @ast.Expr {
  let meta = @ast.merge_meta(left.meta, right.meta)
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Binary({
      op: op,
      left: left,
      right: right,
      meta: meta,
    }),
    meta: meta,
  }
  expr
}

///|
fn make_unary(op : @ast.UnaryOp, operand : @ast.Expr) -> @ast.Expr {
  let meta = operand.meta
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Unary({
      op: op,
      operand: operand,
      meta: meta,
    }),
    meta: meta,
  }
  expr
}

///|
fn make_call(
  callee : @ast.Expr,
  args : Array[@ast.Expr],
  style : @ast.CallStyle,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let labels : Array[String?] = []
  let optionals : Array[Bool] = []
  for _ in args {
    labels.push(None)
    optionals.push(false)
  }
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Call({
      callee: callee,
      args: args,
      arg_labels: labels,
      arg_optionals: optionals,
      style: style,
      type_args: [],
      meta: meta,
    }),
    meta: meta,
  }
  expr
}

///|
fn make_member(object : @ast.Expr, member_name : String, meta : @ast.NodeMeta) -> @ast.Expr {
  let expr : @ast.Expr = {
    kind: @ast.ExprKind::Member({
      object: object,
      member_name: member_name,
      meta: meta,
    }),
    meta: meta,
  }
  expr
}

///|
fn array_has(items : Array[String], target : String) -> Bool {
  for item in items {
    if item == target {
      return true
    }
  }
  false
}

///|
fn string_ends_with(text : String, suffix : String) -> Bool {
  let chars = text.to_array()
  let suffix_chars = suffix.to_array()
  if suffix_chars.length() > chars.length() {
    return false
  }
  let offset = chars.length() - suffix_chars.length()
  let mut index = 0
  while index < suffix_chars.length() {
    if chars[offset + index] != suffix_chars[index] {
      return false
    }
    index = index + 1
  }
  true
}

///|
fn string_prefix_without(text : String, suffix : String) -> String {
  let chars = text.to_array()
  let len = chars.length() - suffix.to_array().length()
  String::from_array(chars[0:len])
}

///|
fn string_ends_with_terminal(text : String) -> Bool {
  let chars = text.to_array()
  if chars.length() == 0 {
    return false
  }
  let last = chars[chars.length() - 1]
  last == '。' || last == '？' || last == '！'
}

///|
fn expr_ends_terminal_string(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(@ast.Literal::String(text)) =>
      string_ends_with_terminal(text)
    @ast.ExprKind::StringInterp(interp) => {
      let parts = interp.parts
      if parts.length() == 0 {
        false
      } else {
        match parts[parts.length() - 1] {
          @ast.StringPart::Text(text) => string_ends_with_terminal(text)
          @ast.StringPart::Expr(_) | @ast.StringPart::Callback(_) => false
        }
      }
    }
    _ => false
  }
}

///|
/// 判断当前位置右侧（同一自然句内、括号嵌套范围外）是否出现受事标记「的」。
fn Parser::has_designator_ahead(self : Parser) -> Bool {
  let total = self.scanner.char_count()
  let mut cursor = self.scanner.offset() + 1
  let mut depth = 0
  while cursor < total {
    match self.scanner.char_at(cursor) {
      None => return false
      Some(ch) =>
        if ch == '“' || ch == '‘' {
          let closing = if ch == '“' {
            '”'
          } else {
            '’'
          }
          cursor = cursor + 1
          while cursor < total {
            match self.scanner.char_at(cursor) {
              Some('\\') => cursor = cursor + 2
              Some(found) if found == closing => {
                cursor = cursor + 1
                break
              }
              Some(_) => cursor = cursor + 1
              None => break
            }
          }
          continue
        } else if ch == '（' || ch == '［' {
          depth = depth + 1
        } else if ch == '）' || ch == '］' {
          if depth == 0 {
            return false
          }
          depth = depth - 1
        } else if depth == 0 {
          if ch == '的' {
            if self.scanner.starts_text_at(cursor + 1, "每一个") ||
              self.scanner.starts_text_at(cursor + 1, "每个") {
              cursor = cursor + 1
              continue
            }
            return true
          }
          if ch == '，' || ch == '；' || ch == '。' || ch == '？' || ch == '！' {
            return false
          }
          if ch == '：' {
            return false
          }
        }
    }
    cursor = cursor + 1
  }
  false
}

///|
fn Parser::parse_expression(self : Parser) -> @ast.Expr raise @pub.CompileError {
  self.parse_logical_or()
}

///|
fn Parser::parse_logical_or(self : Parser) -> @ast.Expr raise @pub.CompileError {
  if self.scanner.consume_text("要么") {
    let first = self.parse_logical_and()
    if !self.scanner.consume_text("要么") {
      self.error_here(@pub.SL_SYNTAX, "「要么」句式缺少第二个「要么」。")
    }
    let second = self.parse_logical_and()
    let meta = @ast.merge_meta(first.meta, second.meta)
    let callee : @ast.Expr = { kind: @ast.ExprKind::Var("__中文要么"), meta }
    let args : Array[@ast.Expr] = [first, second]
    let labels : Array[String?] = [None, None]
    let call : @ast.CallExpr = {
      callee,
      args,
      arg_labels: labels,
      arg_optionals: [false, false],
      style: @ast.CallStyle::Direct,
      type_args: [],
      meta,
    }
    return { kind: @ast.ExprKind::Call(call), meta }
  }
  let mut left = self.parse_logical_and()
  let mut running = true
  while running {
    if self.scanner.consume_text("或者") || self.scanner.consume_text("或") {
      let right = self.parse_logical_and()
      left = make_binary(@ast.BinaryOp::Or, left, right)
    } else {
      running = false
    }
  }
  left
}

///|
fn Parser::parse_logical_and(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_comparison()
  while self.scanner.consume_text("且") ||
    self.scanner.consume_text("并且") ||
    self.scanner.consume_text("而且") {
    let right = self.parse_comparison()
    left = make_binary(@ast.BinaryOp::And, left, right)
  }
  left
}

///|
///|
/// 判断类型名形态：简单名称或包限定名称才构成类型判断目标。
fn Parser::type_test_name(self : Parser, expr : @ast.Expr) -> String? {
  let _ = self
  match expr.kind {
    @ast.ExprKind::Var(name) => Some(name)
    @ast.ExprKind::Member(member) => match member.object.kind {
      @ast.ExprKind::PackageRef(_) => Some(member.member_name)
      _ => None
    }
    _ => None
  }
}

///|
/// 构造内部中文调用表达式；名称由解析器直接写入，不参与用户名称解析。
fn Parser::make_cn_call(
  self : Parser,
  name : String,
  args : Array[@ast.Expr],
) -> @ast.Expr {
  let _ = self
  let mut meta = args[0].meta
  for arg in args {
    meta = @ast.merge_meta(meta, arg.meta)
  }
  let callee : @ast.Expr = { kind: @ast.ExprKind::Var(name), meta }
  let labels : Array[String?] = []
  let optionals : Array[Bool] = []
  for _ in args {
    labels.push(None)
    optionals.push(false)
  }
  let call : @ast.CallExpr = {
    callee,
    args,
    arg_labels: labels,
    arg_optionals: optionals,
    style: @ast.CallStyle::Direct,
    type_args: [],
    meta,
  }
  { kind: @ast.ExprKind::Call(call), meta }
}

fn Parser::parse_comparison(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_bit_or()
  // 属于：候选列表用顿号或「或者」分隔。
  if self.scanner.consume_text("属于") {
    let all : Array[@ast.Expr] = [left]
    all.push(self.parse_bit_or())
    let mut running = true
    while running {
      self.scanner.skip_trivia()
      if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') ||
        self.scanner.consume_text("或者") || self.scanner.consume_text("或") {
        all.push(self.parse_bit_or())
      } else {
        running = false
      }
    }
    return self.make_cn_call("__中文属于", all)
  }
  // 是 / 不是 类型判断：右端为简单名称或包限定时按类型判断，否则按模式判断。
  if self.scanner.consume_text("不是") {
    let right = self.parse_bit_or()
    let pattern = self.expr_to_pattern(right)
    let meta = @ast.merge_meta(left.meta, right.meta)
    let is_expr : @ast.Expr = {
      kind: @ast.ExprKind::IsExpr({
        expr: left,
        pattern: pattern,
        meta: meta,
      }),
      meta: meta,
    }
    match self.type_test_name(right) {
      Some(type_name) => {
        let target : @ast.Expr = {
          kind: @ast.ExprKind::Var(type_name),
          meta: right.meta,
        }
        return self.make_cn_call("__中文不是", [left, target])
      }
      None => return make_unary(@ast.UnaryOp::Not, is_expr)
    }
  }
  if self.scanner.consume_text("是") {
    let right = self.parse_bit_or()
    match self.type_test_name(right) {
      Some(type_name) => {
        let target : @ast.Expr = {
          kind: @ast.ExprKind::Var(type_name),
          meta: right.meta,
        }
        return self.make_cn_call("__中文类型判断", [left, target])
      }
      None => {
        let pattern = self.expr_to_pattern(right)
        let meta = @ast.merge_meta(left.meta, right.meta)
        let is_expr : @ast.Expr = {
          kind: @ast.ExprKind::IsExpr({
            expr: left,
            pattern: pattern,
            meta: meta,
          }),
          meta: meta,
        }
        return is_expr
      }
    }
  }
  let op = if self.scanner.consume_text("大于等于") ||
    self.scanner.consume_text("不小于") ||
    self.scanner.consume_text("不低于") {
    Some(@ast.BinaryOp::Ge)
  } else if self.scanner.consume_text("小于等于") ||
    self.scanner.consume_text("不大于") ||
    self.scanner.consume_text("不高于") {
    Some(@ast.BinaryOp::Le)
  } else if self.scanner.consume_text("不等于") {
    Some(@ast.BinaryOp::Ne)
  } else if self.scanner.consume_text("大于") {
    Some(@ast.BinaryOp::Gt)
  } else if self.scanner.consume_text("小于") {
    Some(@ast.BinaryOp::Lt)
  } else if self.scanner.consume_text("等于") {
    Some(@ast.BinaryOp::Eq)
  } else {
    None
  }
  match op {
    Some(binary_op) => {
      let saved_suppress = self.suppress_postfix_not
      self.suppress_postfix_not = true
      let right = self.parse_bit_or()
      self.suppress_postfix_not = saved_suppress
      left = make_binary(binary_op, left, right)
    }
    None => ()
  }
  if self.scanner.consume_text("不成立") {
    left = make_unary(@ast.UnaryOp::Not, left)
  }
  // 比字句：甲比三大 / 甲不比九大
  if self.scanner.at_text("比") || self.scanner.at_text("不比") {
    let negated = self.scanner.consume_text("不比")
    if !negated {
      ignore(self.scanner.consume_text("比"))
    }
    self.scanner.set_direction_stop(true)
    let saved_suppress = self.suppress_postfix_not
    self.suppress_postfix_not = true
    let right = self.parse_bit_or()
    self.suppress_postfix_not = saved_suppress
    self.scanner.set_direction_stop(false)
    let expr = if self.scanner.consume_text("小") {
      make_binary(@ast.BinaryOp::Lt, left, right)
    } else {
      ignore(self.scanner.consume_text("大"))
      make_binary(@ast.BinaryOp::Gt, left, right)
    }
    let expr = if negated {
      make_unary(@ast.UnaryOp::Not, expr)
    } else {
      expr
    }
    if self.scanner.consume_text("不成立") {
      return make_unary(@ast.UnaryOp::Not, expr)
    }
    return expr
  }
  left
}

///|
fn Parser::expr_to_pattern(self : Parser, expr : @ast.Expr) -> @ast.Pattern {
  match expr.kind {
    @ast.ExprKind::Var(name) => {
      let pattern : @ast.Pattern = {
        kind: @ast.PatternKind::Var(name),
        meta: expr.meta,
      }
      pattern
    }
    @ast.ExprKind::Literal(literal) => {
      let pattern : @ast.Pattern = {
        kind: @ast.PatternKind::Literal(literal),
        meta: expr.meta,
      }
      pattern
    }
    @ast.ExprKind::Tuple(items) => {
      let patterns : Array[@ast.Pattern] = []
      for item in items {
        patterns.push(self.expr_to_pattern(item))
      }
      let pattern : @ast.Pattern = {
        kind: @ast.PatternKind::Tuple(patterns),
        meta: expr.meta,
      }
      pattern
    }
    @ast.ExprKind::Call(call) if call.args.length() == 0 => {
      match call.callee.kind {
        @ast.ExprKind::Var(name) => {
          let pattern : @ast.Pattern = {
            kind: @ast.PatternKind::Constructor(name, None, []),
            meta: call.meta,
          }
          pattern
        }
        _ => {
          let pattern : @ast.Pattern = {
            kind: @ast.PatternKind::Wildcard,
            meta: expr.meta,
          }
          pattern
        }
      }
    }
    _ => {
      let pattern : @ast.Pattern = {
        kind: @ast.PatternKind::Wildcard,
        meta: expr.meta,
      }
      pattern
    }
  }
}

///|
fn Parser::parse_bit_or(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_bit_xor()
  while self.scanner.consume_text("按位或") || self.scanner.consume_text("位或") {
    let right = self.parse_bit_xor()
    left = make_binary(@ast.BinaryOp::BitOr, left, right)
  }
  left
}

///|
fn Parser::parse_bit_xor(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_bit_and()
  while self.scanner.consume_text("按位异或") || self.scanner.consume_text("位异或") {
    let right = self.parse_bit_and()
    left = make_binary(@ast.BinaryOp::BitXor, left, right)
  }
  left
}

///|
fn Parser::parse_bit_and(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_shift()
  while self.scanner.consume_text("按位与") || self.scanner.consume_text("位与") {
    let right = self.parse_shift()
    left = make_binary(@ast.BinaryOp::BitAnd, left, right)
  }
  left
}

///|
fn Parser::parse_shift(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_additive()
  let mut running = true
  while running {
    if self.scanner.consume_text("左移") {
      let right = self.parse_additive()
      left = make_binary(@ast.BinaryOp::Shl, left, right)
    } else if self.scanner.consume_text("右移") {
      let right = self.parse_additive()
      left = make_binary(@ast.BinaryOp::Shr, left, right)
    } else {
      running = false
    }
  }
  left
}

///|
fn Parser::parse_additive(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_multiplicative()
  let mut running = true
  while running {
    if self.scanner.consume_text("加上") || self.scanner.consume_text("加") {
      let right = self.parse_multiplicative()
      left = make_binary(@ast.BinaryOp::Add, left, right)
    } else if self.scanner.consume_text("减去") || self.scanner.consume_text("减") {
      let right = self.parse_multiplicative()
      left = make_binary(@ast.BinaryOp::Sub, left, right)
    } else {
      running = false
    }
  }
  if !self.suppress_designator && self.scanner.at_char('的') {
    left = self.parse_postfix_chain(left)
  }
  left
}

///|
fn Parser::parse_multiplicative(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let mut left = self.parse_power()
  let mut running = true
  while running {
    if self.scanner.consume_text("乘以") || self.scanner.consume_text("乘") {
      let right = self.parse_power()
      left = make_binary(@ast.BinaryOp::Mul, left, right)
    } else if self.scanner.consume_text("除以") {
      let right = self.parse_power()
      // `甲除以乙的余数` 中后缀可能已附着在右操作数上，归并为取余。
      match right.kind {
        @ast.ExprKind::Call(call) if call.args.length() == 1 =>
          match call.callee.kind {
            @ast.ExprKind::Var(suffix_name) if suffix_name == "余数" =>
              left = make_binary(@ast.BinaryOp::Mod, left, call.args[0])
            _ => {
              left = make_binary(@ast.BinaryOp::Div, left, right)
            }
          }
        _ => {
          left = make_binary(@ast.BinaryOp::Div, left, right)
        }
      }
    } else if self.scanner.consume_text("除") {
      let right = self.parse_power()
      left = make_binary(@ast.BinaryOp::Div, right, left)
    } else {
      running = false
    }
  }
  left
}

///|
fn Parser::parse_power(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let left = self.parse_unary()
  let mark = self.scanner.mark()
  if self.scanner.consume_char_if('的') {
    let saved = self.suppress_designator
    self.suppress_designator = true
    let exponent = self.parse_unary()
    self.suppress_designator = saved
    if self.scanner.consume_text("次方") {
      let is_square = match exponent.kind {
        @ast.ExprKind::Literal(@ast.Literal::Int(value)) => value == 2
        @ast.ExprKind::Literal(@ast.Literal::Int64(value)) => value == 2L
        _ => false
      }
      if !is_square {
        self.error_here(@pub.SL_UNSUPPORTED_SYNTAX, "目前仅二次方对应自乘，一般幂运算请调用数学包幂函数。")
      }
      let meta = @ast.merge_meta(left.meta, exponent.meta)
      let expr : @ast.Expr = {
        kind: @ast.ExprKind::Binary({
          op: @ast.BinaryOp::Mul,
          left: left,
          right: left,
          meta: meta,
        }),
        meta: meta,
      }
      return expr
    }
  }
  self.scanner.restore(mark)
  left
}

///|
fn Parser::parse_unary(self : Parser) -> @ast.Expr raise @pub.CompileError {
  self.scanner.skip_trivia()
  if self.scanner.consume_text("负") {
    let operand = self.parse_unary()
    return make_unary(@ast.UnaryOp::Neg, operand)
  }
  if self.scanner.consume_text("不成立") {
    let operand = self.parse_unary()
    return make_unary(@ast.UnaryOp::Not, operand)
  }
  if self.scanner.consume_text("不") {
    let operand = self.parse_unary()
    return make_unary(@ast.UnaryOp::Not, operand)
  }
  self.parse_postfix()
}

///|
fn Parser::parse_postfix(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let base = self.parse_primary()
  self.parse_postfix_chain(base)
}
