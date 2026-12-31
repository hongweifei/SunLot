///|
/// 取 `where` 条件的合取表达式；无条件时返回空。
fn mb_where_condition(
  file : String,
  source : String,
  where_clause : @mb_ast.WhereClause?,
) -> @ast.Expr? raise @pub.CompileError {
  let clause = match where_clause {
    Some(found) => found
    None => return None
  }
  let fields = clause.fields.to_array()
  if fields.length() == 0 {
    return None
  }
  let meta = mb_meta(file, source, clause.loc)
  let mut combined = mb_expr(file, source, fields[0].expr)
  for index in 1..<fields.length() {
    combined = {
      kind: @ast.ExprKind::Binary({
        op: @ast.BinaryOp::And,
        left: combined,
        right: mb_expr(file, source, fields[index].expr),
        meta: meta,
      }),
      meta: meta,
    }
  }
  Some(combined)
}

///|
/// 给循环体加上条件守卫：条件为假时结束循环。
fn mb_guarded_loop_body(
  file : String,
  source : String,
  body : @mb_ast.Expr,
  where_clause : @mb_ast.WhereClause?,
) -> @ast.Block raise @pub.CompileError {
  let body_block = mb_block_of_expr(file, source, body)
  match mb_where_condition(file, source, where_clause) {
    None => body_block
    Some(cond) => {
      let meta = body_block.meta
      let break_stmt : @ast.Stmt = { kind: @ast.StmtKind::Break, meta: meta }
      let else_block : @ast.Block = {
        stmts: [break_stmt],
        tail: None,
        meta: meta,
      }
      let guard_if : @ast.Stmt = {
        kind: @ast.StmtKind::If({
          condition: cond,
          then_block: body_block,
          else_block: Some(else_block),
          meta: meta,
        }),
        meta: meta,
      }
      {
        stmts: [guard_if],
        tail: None,
        meta: meta,
      }
    }
  }
}

///|
fn mb_collect_loop_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
  stmts : Array[@ast.Stmt],
  allow_tail : Bool,
) -> @ast.Expr? raise @pub.CompileError {
  match expr {
    @mb_ast.Expr::While(loop_cond~, loop_body~, while_else~, label~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let loop_label : String? = match label {
        Some(found) => Some(found.name)
        None => None
      }
      match while_else {
        Some(else_expr) => {
          // MoonBit `while ... { ... } nobreak { ... }` 是带结果值的循环表达式：
          // `break value` 从循环返回，条件自然为假时执行 `nobreak` 块。
          // 统一语法树的状态循环已有条件、空绑定/步进、否则块与结果槽，直接复用。
          let loop_expr : @ast.Expr = {
            kind: @ast.ExprKind::ForLoop({
              bindings: [],
              condition: Some(mb_expr(file, source, loop_cond)),
              steps: [],
              body: mb_block_of_expr(file, source, loop_body),
              else_block: Some(mb_block_of_expr(file, source, else_expr)),
              label: loop_label,
              meta: meta,
            }),
            meta: meta,
          }
          if allow_tail {
            Some(loop_expr)
          } else {
            stmts.push({
              kind: @ast.StmtKind::ExprStmt(loop_expr),
              meta: meta,
            })
            None
          }
        }
        None => {
          let loop_stmt : @ast.LoopStmt = {
            kind: @ast.LoopStmtKind::While(
              mb_expr(file, source, loop_cond),
              mb_block_of_expr(file, source, loop_body),
            ),
            label: loop_label,
            meta: meta,
          }
          stmts.push({
            kind: @ast.StmtKind::Loop(loop_stmt),
            meta: meta,
          })
          None
        }
      }
    }
    @mb_ast.Expr::ForEach(
      patterns~,
      expr~,
      init~,
      continue_block~,
      body~,
      else_block~,
      where_clause~,
      label~,
      loc~,
    ) => {
      if init.length() != 0 ||
        continue_block.length() != 0 ||
        patterns.length() < 1 ||
        patterns.length() > 2 {
        unsupported_node(
          file,
          source,
          loc,
          "带初始化、步进或否则分支的遍历循环",
        )
      }
      let meta = mb_meta(file, source, loc)
      let pattern_list = patterns.to_array()
      let pattern = mb_pattern(file, source, pattern_list[0])
      let second_pattern = if pattern_list.length() == 2 {
        Some(mb_pattern(file, source, pattern_list[1]))
      } else {
        None
      }
      let iterable = mb_expr(file, source, expr)
      let body_block = mb_guarded_loop_body(file, source, body, where_clause)
      let loop_label : String? = match label {
        Some(found) => Some(found.name)
        None => None
      }
      match else_block {
        Some(else_expr) => {
          // MoonBit `for x in E { … } nobreak { … }` 是带结果值的遍历循环：
          // 参照 `while … nobreak` 的适配，转成状态循环——绑定游标（初值 E）、
          // 条件为 `游标.next() is <模式>`，自然结束时走 `nobreak` 块求结果。
          let cursor_name = "$遍历"
          let cursor_expr : @ast.Expr = {
            kind: @ast.ExprKind::Var(cursor_name),
            meta: meta,
          }
          let next_member : @ast.Expr = {
            kind: @ast.ExprKind::Member({
              object: cursor_expr,
              member_name: "next",
              meta: meta,
            }),
            meta: meta,
          }
          let next_call : @ast.Expr = {
            kind: @ast.ExprKind::Call({
              callee: next_member,
              args: [],
              arg_labels: [],
              arg_optionals: [],
              style: @ast.CallStyle::Direct,
              type_args: [],
              meta: meta,
            }),
            meta: meta,
          }
          let condition : @ast.Expr = {
            kind: @ast.ExprKind::IsExpr({
              expr: next_call,
              pattern: pattern,
              meta: meta,
            }),
            meta: meta,
          }
          let loop_expr : @ast.Expr = {
            kind: @ast.ExprKind::ForLoop({
              bindings: [
                {
                  name: cursor_name,
                  type_expr: None,
                  init: iterable,
                  meta: meta,
                },
              ],
              condition: Some(condition),
              steps: [],
              body: body_block,
              else_block: Some(mb_block_of_expr(file, source, else_expr)),
              label: loop_label,
              meta: meta,
            }),
            meta: meta,
          }
          if allow_tail {
            return Some(loop_expr)
          }
          stmts.push({
            kind: @ast.StmtKind::ExprStmt(loop_expr),
            meta: meta,
          })
          return None
        }
        None => ()
      }
      let loop_stmt : @ast.LoopStmt = match iterable.kind {
        @ast.ExprKind::Range(range) => {
          if second_pattern is Some(_) {
            unsupported_node(file, source, loc, "带索引绑定的范围循环")
          }
          let start = match range.start {
            None => unsupported_node(file, source, loc, "缺少起点的范围循环")
            Some(value) => value
          }
          let end = match range.end {
            None => unsupported_node(file, source, loc, "缺少终点的范围循环")
            Some(value) => value
          }
          {
            kind: @ast.LoopStmtKind::ForRange(
              pattern,
              start,
              end,
              range.kind,
              body_block,
            ),
            label: loop_label,
            meta: meta,
          }
        }
        _ => match second_pattern {
          Some(value_pattern) => {
            kind: @ast.LoopStmtKind::ForInPair(
              pattern,
              value_pattern,
              iterable,
              body_block,
            ),
            label: loop_label,
            meta: meta,
          }
          None => {
            kind: @ast.LoopStmtKind::ForIn(pattern, iterable, body_block),
            label: loop_label,
            meta: meta,
          }
        }
      }
      let loop_stmt : @ast.LoopStmt = {
        kind: loop_stmt.kind,
        label: loop_label,
        meta: loop_stmt.meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Loop(loop_stmt),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::For(
      binders~,
      condition~,
      continue_block~,
      body~,
      for_else~,
      where_clause~,
      label~,
      loc~,
    ) => {
      let meta = mb_meta(file, source, loc)
      let bindings : Array[@ast.LoopBinding] = []
      for binding in binders.to_array() {
        let (binder, init_expr) = binding
        bindings.push({
          name: binder.name,
          type_expr: None,
          init: mb_expr(file, source, init_expr),
          meta: mb_meta(file, source, binder.loc),
        })
      }
      let steps : Array[@ast.LoopStep] = []
      for binding in continue_block.to_array() {
        let (binder, step_expr) = binding
        steps.push({
          name: binder.name,
          value: mb_expr(file, source, step_expr),
          meta: mb_meta(file, source, binder.loc),
        })
      }
      let else_block = match for_else {
        Some(value) => Some(mb_block_of_expr(file, source, value))
        None => None
      }
      let loop_expr : @ast.Expr = {
        kind: @ast.ExprKind::ForLoop({
          bindings: bindings,
          condition: match condition {
            Some(value) => Some(mb_expr(file, source, value))
            None => None
          },
          steps: steps,
          body: mb_guarded_loop_body(file, source, body, where_clause),
          else_block: else_block,
          label: match label {
            Some(found) => Some(found.name)
            None => None
          },
          meta: meta,
        }),
        meta: meta,
      }
      if allow_tail {
        Some(loop_expr)
      } else {
        stmts.push({
          kind: @ast.StmtKind::ExprStmt(loop_expr),
          meta: meta,
        })
        None
      }
    }
    _ => {
      unsupported_node(file, source, @mb_ast.loc_of_expression(expr), "内部错误：非循环表达式")
      None
    }
  }
}
