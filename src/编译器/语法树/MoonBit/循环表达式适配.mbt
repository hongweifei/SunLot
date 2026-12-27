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
        else_block is Some(_) ||
        where_clause is Some(_) ||
        patterns.length() < 1 ||
        patterns.length() > 2 {
        unsupported_node(
          file,
          source,
          loc,
          "带初始化、步进、否则分支、条件或标签的遍历循环",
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
      let body_block = mb_block_of_expr(file, source, body)
      let loop_label : String? = match label {
        Some(found) => Some(found.name)
        None => None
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
      if where_clause is Some(_) {
        unsupported_node(file, source, loc, "带条件的计数循环")
      }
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
          body: mb_block_of_expr(file, source, body),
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
