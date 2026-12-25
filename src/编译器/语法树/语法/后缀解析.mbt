///|
/// 解析切片序号。中文切片使用从一计数的序号，写入统一语法树时转换为从零计数。
fn Parser::slice_index_value(
  self : Parser,
  raw : @lex.NumberLiteral,
  pos : @pub.SourcePos,
) -> Int raise @pub.CompileError {
  let value = match raw {
    @lex.NumberLiteral::Int(value) => value
    @lex.NumberLiteral::Int64(value) =>
      if value > 0L && value <= 2147483647L {
        value.to_int()
      } else {
        self.error_at(pos, @pub.SL_SYNTAX, "切片序号超出可表示范围。")
      }
    @lex.NumberLiteral::UInt64(value) =>
      if value > 0UL && value <= 2147483647UL {
        value.to_int()
      } else {
        self.error_at(pos, @pub.SL_SYNTAX, "切片序号超出可表示范围。")
      }
    @lex.NumberLiteral::Float(_) =>
      self.error_at(pos, @pub.SL_SYNTAX, "切片序号必须为正整数。")
  }
  if value < 1 {
    self.error_at(pos, @pub.SL_SYNTAX, "切片序号必须为正整数。")
  }
  value
}

///|
/// 尝试解析 `的<起点>到<终点>` 切片后缀；起点写作 `开头` 或 `第N项`，
/// 终点写作 `末尾` 或 `第N项`。失败时恢复到 `的` 右侧位置，交由字段与下标规则处理。
fn Parser::parse_slice_suffix(
  self : Parser,
  current : @ast.Expr,
) -> @ast.Expr? raise @pub.CompileError {
  let mark = self.scanner.mark()
  self.scanner.skip_trivia()
  ignore(self.scanner.consume_text("从"))
  let mut start_index : @ast.Expr? = None
  if self.scanner.consume_text("开头") {
    // 起点省略。
  } else if self.scanner.consume_text("第") {
    let item_start = self.scanner.position()
    match self.scanner.try_parse_number() {
      Some(raw) => {
        let value = self.slice_index_value(raw, item_start)
        self.scanner.skip_trivia()
        if !self.scanner.consume_text("项") {
          self.scanner.restore(mark)
          return None
        }
        let item_meta = self.meta_between(item_start, self.scanner.position())
        start_index = Some({
          kind: @ast.ExprKind::Literal(@ast.Literal::Int(value - 1)),
          meta: item_meta,
        })
      }
      None => {
        self.scanner.restore(mark)
        return None
      }
    }
  } else {
    self.scanner.restore(mark)
    return None
  }
  self.scanner.skip_trivia()
  if !self.scanner.consume_text("到") {
    self.scanner.restore(mark)
    return None
  }
  let mut end_index : @ast.Expr? = None
  self.scanner.skip_trivia()
  if !self.scanner.consume_text("末尾") {
    if !self.scanner.consume_text("第") {
      self.scanner.restore(mark)
      return None
    }
    let item_start = self.scanner.position()
    match self.scanner.try_parse_number() {
      Some(raw) => {
        let value = self.slice_index_value(raw, item_start)
        self.scanner.skip_trivia()
        if !self.scanner.consume_text("项") {
          self.scanner.restore(mark)
          return None
        }
        let item_meta = self.meta_between(item_start, self.scanner.position())
        end_index = Some({
          kind: @ast.ExprKind::Literal(@ast.Literal::Int(value)),
          meta: item_meta,
        })
      }
      None => {
        self.scanner.restore(mark)
        return None
      }
    }
  }
  let meta = self.meta_from(current.meta.span.start)
  let slice : @ast.Expr = {
    kind: @ast.ExprKind::Slice({
      object: current,
      start_index: start_index,
      end_index: end_index,
      meta: meta,
    }),
    meta: meta,
  }
  Some(slice)
}

///|
fn Parser::parse_postfix_chain(self : Parser, base : @ast.Expr) -> @ast.Expr raise @pub.CompileError {
  let mut current = base
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    if !self.suppress_designator && self.scanner.at_char('·') {
      // 中文模块限定名使用间隔号连接模块别名与成员。
      let object = match current.kind {
        @ast.ExprKind::Var(name) => {
          let package_ref : @ast.Expr = {
            kind: @ast.ExprKind::PackageRef(name),
            meta: current.meta,
          }
          package_ref
        }
        _ => current
      }
      ignore(self.scanner.consume_char_if('·'))
      let member_start = self.scanner.position()
      let member_name = self.scanner.parse_long_name(
        ["的", "、", "，", "。", "；", "？", "！", "：", "］", "）"],
      )
      if member_name.length() == 0 {
        self.error_at(member_start, @pub.SL_SYNTAX, "限定名缺少成员名。")
      }
      let meta = self.meta_from(current.meta.span.start)
      current = make_member(object, member_name, meta)
      continue
    }
    if !self.suppress_designator && self.scanner.at_char('的') {
      let designator_mark = self.scanner.mark()
      ignore(self.scanner.consume_char_if('的'))
      self.scanner.skip_trivia()
      if self.scanner.at_text("每一个") || self.scanner.at_text("每个") ||
        self.scanner.at_text("时候") {
        self.scanner.restore(designator_mark)
        running = false
        continue
      }
      // 幂运算：的 N 次方交由 parse_power 处理。
      let exponent_mark = self.scanner.mark()
      let is_exponent = match self.scanner.try_parse_number() {
        Some(_) => self.scanner.consume_text("次方")
        None => false
      }
      if is_exponent {
        self.scanner.restore(designator_mark)
        running = false
        continue
      }
      self.scanner.restore(exponent_mark)
      match self.parse_slice_suffix(current) {
        Some(slice_expr) => {
          current = slice_expr
          continue
        }
        None => ()
      }
      // 字段访问：的字段“名称”
      if self.scanner.at_text("字段") {
        let field_mark = self.scanner.mark()
        ignore(self.scanner.consume_text("字段"))
        self.scanner.skip_trivia()
        if self.scanner.at_char('“') || self.scanner.at_char('‘') {
          let field_name = self.parse_string_plain_text("字段访问缺少字段名文本。")
          let meta = self.meta_from(current.meta.span.start)
          current = make_member(current, field_name, meta)
          continue
        }
        self.scanner.restore(field_mark)
      }
      // 表项访问：的第 N 项或第 N 项（序号从一算起）
      let ordinal_mark = self.scanner.mark()
      let _ = self.scanner.consume_text("第")
      match self.scanner.try_parse_number() {
        Some(@lex.NumberLiteral::Int(value)) => {
          if self.scanner.consume_text("项") {
            let index_expr : @ast.Expr = {
              kind: @ast.ExprKind::Literal(
                @ast.Literal::Int(if value > 0 { value - 1 } else { 0 }),
              ),
              meta: current.meta,
            }
            let meta = self.meta_from(current.meta.span.start)
            let indexed : @ast.Expr = {
              kind: @ast.ExprKind::Index({
                object: current,
                index: index_expr,
                meta: meta,
              }),
              meta: meta,
            }
            current = indexed
            continue
          }
        }
        Some(@lex.NumberLiteral::Int64(value)) => {
          if self.scanner.consume_text("项") {
            let index_expr : @ast.Expr = {
              kind: @ast.ExprKind::Literal(
                @ast.Literal::Int(if value > 0L { (value - 1L).to_int() } else { 0 }),
              ),
              meta: current.meta,
            }
            let meta = self.meta_from(current.meta.span.start)
            let indexed : @ast.Expr = {
              kind: @ast.ExprKind::Index({
                object: current,
                index: index_expr,
                meta: meta,
              }),
              meta: meta,
            }
            current = indexed
            continue
          }
        }
        Some(_) | None => ()
      }
      self.scanner.restore(ordinal_mark)
      // 映射或通用键访问：的“键”
      if self.scanner.at_char('“') || self.scanner.at_char('‘') {
        let key_start = self.scanner.position()
        let key = self.parse_string_plain_text("映射键访问缺少键文本。")
        let key_meta = @ast.meta_of(self.file, @ast.SunLot, key_start, self.scanner.position())
        let key_expr : @ast.Expr = {
          kind: @ast.ExprKind::Literal(@ast.Literal::String(key)),
          meta: key_meta,
        }
        let indexed_meta = self.meta_from(current.meta.span.start)
        let indexed : @ast.Expr = {
          kind: @ast.ExprKind::Index({
            object: current,
            index: key_expr,
            meta: indexed_meta,
          }),
          meta: indexed_meta,
        }
        current = indexed
        continue
      }
      // 其他后缀：单受事句调用、一元后缀或类型转换
      let suffix_start = self.scanner.position()
      let suffix_name = self.parse_name(
        ["、", "，", "；", "。", "？", "！", "）", "］", "：", "次方"],
        "「的」后缺少谓语或字段名。",
      )
      let suffix_end = self.scanner.position()
      let suffix_meta = self.meta_between(suffix_start, suffix_end)
      let suffix_callee = make_expr_var(suffix_name, suffix_meta)
      if suffix_name == "相反数" {
        current = make_unary(@ast.UnaryOp::Neg, current)
      } else if suffix_name == "不成立" {
        current = make_unary(@ast.UnaryOp::Not, current)
      } else if suffix_name == "取反" || suffix_name == "按位取反" {
        current = make_unary(@ast.UnaryOp::BitNot, current)
      } else if suffix_name == "枚举名" || suffix_name == "枚举序" ||
        suffix_name == "代码" || suffix_name == "说明" {
        let meta = @ast.merge_meta(current.meta, suffix_meta)
        current = make_member(current, suffix_name, meta)
      } else if string_ends_with(suffix_name, "形式") ||
        string_ends_with(suffix_name, "位模式") {
        let bit_pattern = string_ends_with(suffix_name, "位模式")
        let suffix_text = if bit_pattern {
          "位模式"
        } else {
          "形式"
        }
        let type_name = string_prefix_without(suffix_name, suffix_text)
        let meta = @ast.merge_meta(current.meta, suffix_meta)
        let converted : @ast.Expr = {
          kind: @ast.ExprKind::Conversion({
            expr: current,
            type_name: type_name,
            bit_pattern: bit_pattern,
            meta: meta,
          }),
          meta: meta,
        }
        current = converted
      } else if self.suffix_conversion_target(suffix_name) is Some(target_type) {
        let meta = @ast.merge_meta(current.meta, suffix_meta)
        let converted : @ast.Expr = {
          kind: @ast.ExprKind::Conversion({
            expr: current,
            type_name: target_type,
            bit_pattern: false,
            meta: meta,
          }),
          meta: meta,
        }
        current = converted
      } else if array_has(self.field_names, suffix_name) {
        let meta = @ast.merge_meta(current.meta, suffix_meta)
        current = make_member(current, suffix_name, meta)
      } else {
        let meta = @ast.merge_meta(current.meta, suffix_callee.meta)
        current = make_call(suffix_callee, [current], @ast.CallStyle::Patient, meta)
      }
    } else if !self.suppress_designator &&
       (self.scanner.at_char('、') || self.scanner.at_text("和")) &&
       self.has_designator_ahead() {
       let group_mark = self.scanner.mark()
       let args : Array[@ast.Expr] = [current]
       let mut collecting = true
      while collecting {
        if self.scanner.consume_char_if('、') || self.scanner.consume_text("和") {
          let saved = self.suppress_designator
          self.suppress_designator = true
          let arg = self.parse_expression()
          self.suppress_designator = saved
          args.push(arg)
        } else {
          collecting = false
        }
      }
       self.expect("的", "受事句缺少结构助词「的」。")
       let callee = self.parse_qualified_name_expr()
       if self.disambiguate_output {
         match self.callee_arity(callee) {
           Some(arity) =>
             if args.length() != arity {
               self.scanner.restore(group_mark)
               running = false
               continue
             }
           None => ()
         }
       }
       let meta = @ast.merge_meta(current.meta, callee.meta)
       current = make_call(callee, args, @ast.CallStyle::Patient, meta)
    } else if self.scanner.consume_text("取反") || self.scanner.consume_text("按位取反") {
      current = make_unary(@ast.UnaryOp::BitNot, current)
    } else if !self.suppress_postfix_not && self.scanner.consume_text("不成立") {
      current = make_unary(@ast.UnaryOp::Not, current)
    } else {
      running = false
    }
  }
  current
}

///|
fn Parser::is_known_type_name(self : Parser, name : String) -> Bool {
  if array_has(self.record_types, name) || array_has(self.map_types, name) ||
    array_has(self.enum_types, name) {
    return true
  }
  array_has(
    [
      "数值", "单精度数值", "八位有符号整数", "八位无符号整数", "十六位有符号整数",
      "十六位无符号整数", "三十二位有符号整数", "三十二位无符号整数", "整数",
      "长整数", "字节", "地址", "字符", "文本", "字节串", "真伪", "布尔", "空",
      "任意", "数据", "正则", "错误",
    ],
    name,
  )
}

///|
/// 解析 `源类型转目标类型` 形式的转换后缀，返回目标类型名。
fn Parser::suffix_conversion_target(self : Parser, suffix : String) -> String? {
  let chars = suffix.to_array()
  let mut index = 1
  while index < chars.length() - 1 {
    if chars[index] == '转' {
      let source = String::from_array(chars[0:index])
      let target = String::from_array(chars[index + 1:chars.length()])
      if self.is_known_type_name(source) && self.is_known_type_name(target) {
        return Some(target)
      }
    }
    index = index + 1
  }
  None
}

///|
fn Parser::parse_qualified_name_expr(self : Parser) -> @ast.Expr raise @pub.CompileError {
  let start = self.scanner.position()
  let stops = ["·", "的", "、", "，", "。", "；", "？", "！", "：", "］", "）"]
  self.scanner.skip_trivia()
  let name = self.scanner.parse_long_name(stops)
  if name.length() == 0 {
    self.error_at(start, @pub.SL_SYNTAX, "限定名缺少名称。")
  }
  let end = self.scanner.position()
  let base_meta = self.meta_between(start, end)
  let mut current = make_expr_var(name, base_meta)
  while self.scanner.consume_char_if('·') {
    // 中文模块限定名使用间隔号连接模块别名与成员。
    match current.kind {
      @ast.ExprKind::Var(package_alias) => {
        let package_ref : @ast.Expr = {
          kind: @ast.ExprKind::PackageRef(package_alias),
          meta: base_meta,
        }
        current = package_ref
      }
      _ => ()
    }
    self.scanner.skip_trivia()
    let member_start = self.scanner.position()
    let member_name = self.scanner.parse_long_name(stops)
    if member_name.length() == 0 {
      self.error_at(member_start, @pub.SL_SYNTAX, "限定名缺少成员名。")
    }
    let meta = self.meta_between(start, self.scanner.position())
    current = make_member(current, member_name, meta)
  }
  current
}
