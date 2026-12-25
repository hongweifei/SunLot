///|
/// SunLot 语句与语句组的规范文本输出。

///|
fn expr_ends_terminal_string(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(@ast.Literal::String(text)) =>
      text_ends_terminal(text)
    @ast.ExprKind::StringInterp(interp) => {
      let parts = interp.parts
      if parts.length() == 0 {
        false
      } else {
        match parts[parts.length() - 1] {
          @ast.StringPart::Text(text) => text_ends_terminal(text)
          @ast.StringPart::Expr(_) | @ast.StringPart::Callback(_) => false
        }
      }
    }
    _ => false
  }
}

///|
fn statement_ends_with_terminal_string(stmt : @ast.Stmt) -> Bool {
  match stmt.kind {
    @ast.StmtKind::Display(args) =>
      if args.length() == 0 {
        false
      } else {
        expr_ends_terminal_string(args[args.length() - 1])
      }
    @ast.StmtKind::Return(Some(value)) => expr_ends_terminal_string(value)
    _ => false
  }
}

///|
fn text_ends_terminal(text : String) -> Bool {
  let chars = text.to_array()
  if chars.length() == 0 {
    return false
  }
  let last = chars[chars.length() - 1]
  last == '。' || last == '？' || last == '！'
}

///|
fn append_rendered_line(
  lines : Array[String],
  level : Int,
  prefix : String,
  rendered : String,
  suffix : String,
) -> Unit {
  let parts = split_lines(rendered)
  if parts.length() == 1 {
    lines.push(line_text(level, prefix + rendered + suffix))
    return
  }
  lines.push(line_text(level, prefix + parts[0]))
  for index in 1..<parts.length() {
    let part = parts[index]
    if index + 1 == parts.length() {
      lines.push(part + suffix)
    } else {
      lines.push(part)
    }
  }
}

///|
fn annotation_suffix(type_expr : @ast.TypeExpr?) -> String {
  match type_expr {
    Some(ty) => "（" + type_text(ty) + "）"
    None => ""
  }
}

///|
fn raise_simple_content(
  ctx : FormatContext,
  expr : @ast.Expr,
  level : Int,
) -> String {
  match expr.kind {
    @ast.ExprKind::Call(call) => match call.callee.kind {
      @ast.ExprKind::Var("报错") => {
        let rendered : Array[String] = []
        for arg in call.args {
          rendered.push(expr_text(ctx, arg, level))
        }
        "报错" + rendered.join("、")
      }
      _ => "将" + expr_text(ctx, expr, level) + "报出"
    }
    @ast.ExprKind::EnumLiteral(enum_lit) => {
      let type_name = match enum_lit.type_name {
        Some(name) => name
        None => "枚举"
      }
      let fields : Array[String] = []
      for field in enum_lit.fields {
        fields.push(field_init_text(ctx, field, level))
      }
      if fields.length() == 0 {
        "报错" + type_name + "：" + enum_lit.constructor
      } else {
        "报错" + type_name + "：" + enum_lit.constructor + "、" +
        fields.join("、")
      }
    }
    _ => "将" + expr_text(ctx, expr, level) + "报出"
  }
}

///|
fn simple_statement_content(
  ctx : FormatContext,
  stmt : @ast.Stmt,
  level : Int,
) -> String? {
  match stmt.kind {
    @ast.StmtKind::VarDecl(decl) => {
      let value = match decl.value {
        Some(expr) => expr
        None => return None
      }
      let annotation = annotation_suffix(decl.type_expr)
      match value.kind {
        @ast.ExprKind::Call(call) if call.style == @ast.CallStyle::VerbObject =>
          Some(
            expr_text(ctx, value, level) + "，记作" + decl.name + annotation,
          )
        _ =>
          Some(
            decl.name + annotation + "为" + expr_text(ctx, value, level),
          )
      }
    }
    @ast.StmtKind::ConstDecl(decl) =>
      Some(
        "固定" + decl.name + annotation_suffix(decl.type_expr) + "为" +
        expr_text(ctx, decl.value, level),
      )
    @ast.StmtKind::Assign(assign) =>
      Some(
        expr_text(ctx, assign.target, level) + assign_op_surface(assign.op) +
        expr_text(ctx, assign.value, level),
      )
    @ast.StmtKind::Append(append) =>
      Some(
        expr_text(ctx, append.target, level) + "末尾追加" +
        expr_text(ctx, append.value, level),
      )
    @ast.StmtKind::Display(args) => {
      let rendered : Array[String] = []
      for arg in args {
        rendered.push(expr_text(ctx, arg, level))
      }
      Some("输出" + rendered.join("、"))
    }
    @ast.StmtKind::Assert(value) =>
      Some("断言" + expr_text(ctx, value, level))
    @ast.StmtKind::Return(value) => match value {
      Some(expr) => Some("返回" + expr_text(ctx, expr, level))
      None => Some("返回空")
    }
    @ast.StmtKind::Raise(value) =>
      Some(raise_simple_content(ctx, value, level))
    @ast.StmtKind::Evaluate(value) =>
      Some(expr_text(ctx, value, level))
    @ast.StmtKind::ExprStmt(value) =>
      Some(expr_text(ctx, value, level))
    @ast.StmtKind::Break => Some("跳出")
    @ast.StmtKind::BreakValue(value) =>
      Some("跳出" + expr_text(ctx, value, level))
    @ast.StmtKind::Continue => Some("继续")
    @ast.StmtKind::ContinueValue(values) => {
      let rendered : Array[String] = []
      for value in values {
        rendered.push(expr_text(ctx, value, level))
      }
      Some("继续" + rendered.join("、"))
    }
    @ast.StmtKind::ErrorPropagate(value) =>
      Some("将" + expr_text(ctx, value, level) + "报出")
    @ast.StmtKind::Cleanup(cleanup) => {
      if cleanup.body.stmts.length() == 0 {
        return Some("离开时，")
      }
      let inner = cleanup.body.stmts[0]
      match simple_statement_content(ctx, inner, level) {
        Some(content) => Some("离开时，" + content)
        None => None
      }
    }
    _ => None
  }
}

///|
fn append_if_lines(
  ctx : FormatContext,
  if_stmt : @ast.IfStmt,
  level : Int,
  lines : Array[String],
  prefix : String,
) -> Unit {
  lines.push(
    line_text(
      level,
      prefix + expr_text(ctx, if_stmt.condition, level) + "：",
    ),
  )
  append_block_lines(ctx, if_stmt.then_block, level + 1, lines)
  match if_stmt.else_block {
    Some(block) => {
      let nested_if : @ast.IfStmt? = if block.stmts.length() == 1 &&
        block.tail is None {
        match block.stmts[0].kind {
          @ast.StmtKind::If(nested) => Some(nested)
          _ => None
        }
      } else {
        None
      }
      match nested_if {
        Some(nested) =>
          append_if_lines(ctx, nested, level, lines, "否则如果")
        None => {
          lines.push(line_text(level, "否则："))
          append_block_lines(ctx, block, level + 1, lines)
        }
      }
    }
    None => ()
  }
}

///|
fn append_loop_lines(
  ctx : FormatContext,
  loop_stmt : @ast.LoopStmt,
  level : Int,
  lines : Array[String],
) -> Unit {
  match loop_stmt.kind {
    @ast.LoopStmtKind::While(condition, body) => {
      lines.push(
        line_text(level, "当" + expr_text(ctx, condition, level) + "时："),
      )
      append_block_lines(ctx, body, level + 1, lines)
    }
    @ast.LoopStmtKind::ForInPair(index_pattern, pattern, iterable, body) => {
      let index_name = match index_pattern.kind {
        @ast.PatternKind::Var(value) => value
        _ => pattern_text(ctx, index_pattern, level)
      }
      let name = match pattern.kind {
        @ast.PatternKind::Var(value) => value
        _ => pattern_text(ctx, pattern, level)
      }
      lines.push(
        line_text(
          level,
          "对于" + expr_text(ctx, iterable, level) + "中的每一个" + index_name +
          "、" + name + "：",
        ),
      )
      append_block_lines(ctx, body, level + 1, lines)
    }
    @ast.LoopStmtKind::ForIn(pattern, iterable, body) => {
      let name = match pattern.kind {
        @ast.PatternKind::Var(value) => value
        _ => pattern_text(ctx, pattern, level)
      }
      lines.push(
        line_text(
          level,
          "对于" + expr_text(ctx, iterable, level) + "中的每一个" + name +
          "：",
        ),
      )
      append_block_lines(ctx, body, level + 1, lines)
    }
    @ast.LoopStmtKind::ForRange(pattern, start, end, kind, body) => {
      let name = match pattern.kind {
        @ast.PatternKind::Var(value) => value
        _ => pattern_text(ctx, pattern, level)
      }
      lines.push(
        line_text(
          level,
          "对于从" + expr_text(ctx, start, level) + range_kind_text(kind) +
          expr_text(ctx, end, level) + "的每一个" + name + "：",
        ),
      )
      append_block_lines(ctx, body, level + 1, lines)
    }
    @ast.LoopStmtKind::Forever(body) => {
      lines.push(line_text(level, "当假时："))
      append_block_lines(ctx, body, level + 1, lines)
    }
  }
}

///|
fn append_match_lines(
  ctx : FormatContext,
  match_stmt : @ast.MatchStmt,
  level : Int,
  lines : Array[String],
) -> Unit {
  lines.push(
    line_text(
      level,
      "按" + expr_text(ctx, match_stmt.scrutinee, level) + "分类如下：",
    ),
  )
  for arm_index, arm in match_stmt.arms {
    flush_trivia_before(
      ctx,
      lines,
      arm.meta.span.start.line,
      level + 1,
    )
    lines.push(
      line_text(level + 1, pattern_text(ctx, arm.pattern, level + 1) + "："),
    )
    let arm_terminator = if arm_index + 1 == match_stmt.arms.length() {
      "。"
    } else {
      "；"
    }
    if arm.body.stmts.length() == 0 {
      lines.push(line_text(level + 2, arm_terminator))
    } else {
       for stmt_index, branch_stmt in arm.body.stmts {
         let is_last = stmt_index + 1 == arm.body.stmts.length()
         let terminator = if is_last {
           arm_terminator
         } else {
           "，"
         }
         append_statement_lines(ctx, branch_stmt, level + 2, lines, terminator)
         if is_last && statement_is_group(branch_stmt) {
           append_group_terminator(lines, arm_terminator)
         }
       }
    }
    if arm.body.tail is Some(tail) {
       append_rendered_line(
         lines,
         level + 2,
         "",
         expr_text(ctx, tail, level + 2),
         arm_terminator,
       )
     }
   }
   if match_stmt.arms.length() > 0 {
     append_group_terminator(lines, "。")
   }
 }

///|
fn append_try_catch_lines(
  ctx : FormatContext,
  try_stmt : @ast.TryCatchStmt,
  level : Int,
  lines : Array[String],
) -> Unit {
  lines.push(line_text(level, "尝试执行："))
  match try_stmt.body.kind {
    @ast.ExprKind::BlockExpr(block) =>
      append_block_lines(ctx, block, level + 1, lines)
    _ =>
      append_rendered_line(
        lines,
        level + 1,
        "",
        expr_text(ctx, try_stmt.body, level + 1),
        "。",
      )
  }
  for catch_arm in try_stmt.catches {
    let header = match catch_arm.pattern.kind {
      @ast.PatternKind::Var(name) =>
        "如果出错，将错误记作" + name + "："
      _ => "如果出错："
    }
    lines.push(line_text(level, header))
    append_block_lines(ctx, catch_arm.body, level + 1, lines)
  }
  match (try_stmt.no_error_name, try_stmt.no_error_block) {
    (Some(name), Some(block)) => {
      lines.push(line_text(level, "无错误时，结果为" + name + "："))
      append_block_lines(ctx, block, level + 1, lines)
    }
    (None, Some(block)) => {
      lines.push(line_text(level, "无错误时："))
      append_block_lines(ctx, block, level + 1, lines)
    }
    _ => ()
  }
}

///|
fn append_statement_lines(
  ctx : FormatContext,
  stmt : @ast.Stmt,
  level : Int,
  lines : Array[String],
  terminator : String,
) -> Unit {
  flush_trivia_before(ctx, lines, stmt.meta.span.start.line, level)
  match stmt.kind {
    @ast.StmtKind::Comment(text) => {
      let suffix = if text_ends_terminal(text) && terminator == "。" {
        ""
      } else {
        terminator
      }
      lines.push(line_text(level, string_plain_literal(text) + suffix))
    }
    @ast.StmtKind::If(if_stmt) =>
      append_if_lines(ctx, if_stmt, level, lines, "如果")
    @ast.StmtKind::Loop(loop_stmt) =>
      append_loop_lines(ctx, loop_stmt, level, lines)
    @ast.StmtKind::Match(match_stmt) =>
      append_match_lines(ctx, match_stmt, level, lines)
    @ast.StmtKind::TryCatch(try_stmt) =>
      append_try_catch_lines(ctx, try_stmt, level, lines)
    @ast.StmtKind::Block(block) =>
      append_block_lines(ctx, block, level, lines)
    @ast.StmtKind::Sequence(stmts) =>
      for item in stmts {
        append_statement_lines(ctx, item, level, lines, terminator)
      }
    @ast.StmtKind::LocalFunction(decl) =>
      lines.push(
        line_text(level, function_header_text(ctx, decl, level) + "。"),
      )
    _ => match simple_statement_content(ctx, stmt, level) {
      Some(content) => {
        let suffix = if terminator == "。" &&
          statement_ends_with_terminal_string(stmt) {
          ""
        } else {
          terminator
        }
        append_rendered_line(
          lines,
          level,
          "",
          content,
          suffix,
        )
      }
      None => ()
    }
  }
}

///|
 fn statement_is_group(stmt : @ast.Stmt) -> Bool {
   match stmt.kind {
     @ast.StmtKind::If(_) |
     @ast.StmtKind::Loop(_) |
     @ast.StmtKind::Match(_) |
     @ast.StmtKind::TryCatch(_) |
     @ast.StmtKind::Block(_) => true
     _ => false
   }
 }

 ///|
 fn append_group_terminator(lines : Array[String], terminator : String) -> Unit {
   if lines.length() == 0 {
     return
   }
   let last = lines.length() - 1
   lines[last] = lines[last] + terminator
 }

 ///|
 fn append_block_lines(
   ctx : FormatContext,
   block : @ast.Block,
   level : Int,
   lines : Array[String],
 ) -> Unit {
   let has_tail = block.tail is Some(_)
   let count = block.stmts.length()
   for index, stmt in block.stmts {
     let is_last = index + 1 == count && !has_tail
     let terminator = if is_last { "。" } else { "，" }
     append_statement_lines(ctx, stmt, level, lines, terminator)
     if is_last && statement_is_group(stmt) {
       append_group_terminator(lines, "。")
     }
   }
   match block.tail {
     Some(value) =>
       append_rendered_line(
         lines,
         level,
         "",
         expr_text(ctx, value, level),
         "。",
       )
     None => ()
   }
 }

///|
fn block_to_text(
  ctx : FormatContext,
  block : @ast.Block,
  level : Int,
) -> String {
  let lines : Array[String] = []
  append_block_lines(ctx, block, level, lines)
  lines.join("\n")
}
