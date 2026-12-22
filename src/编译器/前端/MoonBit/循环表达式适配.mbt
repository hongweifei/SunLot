///|
fn mb_collect_loop_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
  stmts : Array[@ast.Stmt],
) -> Unit raise @pub.CompileError {
  match expr {
    @mb_ast.Expr::While(loop_cond~, loop_body~, while_else~, label~, loc~) => {
      if while_else is Some(_) || label is Some(_) {
        unsupported_node(file, source, loc, "带否则分支或标签的当型循环")
      }
      let meta = mb_meta(file, source, loc)
      let loop_stmt : @ast.LoopStmt = {
        kind: @ast.LoopStmtKind::While(
          mb_expr(file, source, loop_cond),
          mb_block_of_expr(file, source, loop_body),
        ),
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Loop(loop_stmt),
        meta: meta,
      })
      ()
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
        label is Some(_) ||
        patterns.length() != 1 {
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
      let iterable = mb_expr(file, source, expr)
      let body_block = mb_block_of_expr(file, source, body)
      let loop_stmt : @ast.LoopStmt = match iterable.kind {
        @ast.ExprKind::Range(range) => {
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
            meta: meta,
          }
        }
        _ => {
          kind: @ast.LoopStmtKind::ForIn(pattern, iterable, body_block),
          meta: meta,
        }
      }
      stmts.push({
        kind: @ast.StmtKind::Loop(loop_stmt),
        meta: meta,
      })
      ()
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
      if for_else is Some(_) || where_clause is Some(_) || label is Some(_) {
        unsupported_node(file, source, loc, "带否则分支、条件或标签的计数循环")
      }
      let meta = mb_meta(file, source, loc)
      let block_stmts : Array[@ast.Stmt] = []
      for binding in binders.to_array() {
        let (binder, init_expr) = binding
        let decl_meta = mb_meta(file, source, binder.loc)
        let decl : @ast.VarDecl = {
          name: binder.name,
          pattern: None,
          type_expr: None,
          value: Some(mb_expr(file, source, init_expr)),
          is_mut: true,
          visibility: @ast.Visibility::Private,
          meta: decl_meta,
        }
        block_stmts.push({
          kind: @ast.StmtKind::VarDecl(decl),
          meta: decl_meta,
        })
      }
      let body_block = mb_block_of_expr(file, source, body)
      let step_stmts : Array[@ast.Stmt] = []
      for binding in continue_block.to_array() {
        let (binder, step_expr) = binding
        let step_meta = mb_meta(file, source, binder.loc)
        let target : @ast.Expr = {
          kind: @ast.ExprKind::Var(binder.name),
          meta: step_meta,
        }
        let assign : @ast.AssignStmt = {
          target: target,
          op: @ast.AssignOp::Assign,
          value: mb_expr(file, source, step_expr),
          meta: step_meta,
        }
        step_stmts.push({
          kind: @ast.StmtKind::Assign(assign),
          meta: step_meta,
        })
      }
      let combined_stmts : Array[@ast.Stmt] = []
      for item in body_block.stmts {
        combined_stmts.push(item)
      }
      for item in step_stmts {
        combined_stmts.push(item)
      }
      let combined : @ast.Block = {
        stmts: combined_stmts,
        tail: body_block.tail,
        meta: body_block.meta,
      }
      let loop_stmt : @ast.LoopStmt = match condition {
        Some(cond) => {
          kind: @ast.LoopStmtKind::While(
            mb_expr(file, source, cond),
            combined,
          ),
          meta: meta,
        }
        None => {
          kind: @ast.LoopStmtKind::Forever(combined),
          meta: meta,
        }
      }
      block_stmts.push({
        kind: @ast.StmtKind::Loop(loop_stmt),
        meta: meta,
      })
      let block : @ast.Block = {
        stmts: block_stmts,
        tail: None,
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Block(block),
        meta: meta,
      })
      ()
    }
    _ => unsupported_node(file, source, @mb_ast.loc_of_expression(expr), "内部错误：非循环表达式")
  }
}
