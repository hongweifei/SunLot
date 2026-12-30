///|
fn mb_collect_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
  stmts : Array[@ast.Stmt],
  allow_tail : Bool,
) -> @ast.Expr? raise @pub.CompileError {
  if allow_tail {
    match expr {
      @mb_ast.Expr::Match(..) |
      @mb_ast.Expr::If(..) =>
        return Some(mb_expr(file, source, expr))
      _ => ()
    }
  }
  match expr {
    @mb_ast.Expr::Let(pattern~, expr~, body~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let value = mb_expr(file, source, expr)
      match pattern {
        @mb_ast.Pattern::Var(binder) => {
          let decl : @ast.VarDecl = {
            name: binder.name,
            pattern: None,
            type_expr: None,
            value: Some(value),
            is_mut: false,
            visibility: @ast.Visibility::Private,
            meta: meta,
          }
          stmts.push({
            kind: @ast.StmtKind::VarDecl(decl),
            meta: meta,
          })
        }
        @mb_ast.Pattern::Constraint(pat~, ty~, ..) =>
          match pat {
            @mb_ast.Pattern::Var(binder) => {
              let decl : @ast.VarDecl = {
                name: binder.name,
                pattern: None,
                type_expr: Some(mb_type(file, source, ty)),
                value: Some(value),
                is_mut: false,
                visibility: @ast.Visibility::Private,
                meta: meta,
              }
              stmts.push({
                kind: @ast.StmtKind::VarDecl(decl),
                meta: meta,
              })
            }
            _ => {
              let pat_value = mb_pattern(file, source, pattern)
              let decl : @ast.VarDecl = {
                name: "_",
                pattern: Some(pat_value),
                type_expr: None,
                value: Some(value),
                is_mut: false,
                visibility: @ast.Visibility::Private,
                meta: meta,
              }
              stmts.push({
                kind: @ast.StmtKind::VarDecl(decl),
                meta: meta,
              })
            }
          }
        _ => {
          let pat = mb_pattern(file, source, pattern)
          let decl : @ast.VarDecl = {
            name: "_",
            pattern: Some(pat),
            type_expr: None,
            value: Some(value),
            is_mut: false,
            visibility: @ast.Visibility::Private,
            meta: meta,
          }
          stmts.push({
            kind: @ast.StmtKind::VarDecl(decl),
            meta: meta,
          })
        }
      }
      mb_collect_expr(file, source, body, stmts, allow_tail)
    }
    @mb_ast.Expr::LetMut(binder~, ty~, expr~, body~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let value = mb_expr(file, source, expr)
      let type_expr = match ty {
        None => None
        Some(value_ty) => Some(mb_type(file, source, value_ty))
      }
      let decl : @ast.VarDecl = {
        name: binder.name,
        pattern: None,
        type_expr: type_expr,
        value: Some(value),
        is_mut: true,
        visibility: @ast.Visibility::Private,
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::VarDecl(decl),
        meta: meta,
      })
      mb_collect_expr(file, source, body, stmts, allow_tail)
    }
    @mb_ast.Expr::LetFn(name~, func~, body~, loc~) => {
      let decl = mb_func_from_ast(file, source, name.name, func, loc, @ast.Visibility::Private)
      let meta = decl.meta
      stmts.push({
        kind: @ast.StmtKind::LocalFunction(decl),
        meta: meta,
      })
      mb_collect_expr(file, source, body, stmts, allow_tail)
    }
    @mb_ast.Expr::LetAnd(bindings~, body~, loc~) => {
      for binding in bindings.to_array() {
        let (binder, _ty, func) = binding
        let decl = mb_func_from_ast(file, source, binder.name, func, loc, @ast.Visibility::Private)
        let meta = decl.meta
        stmts.push({
          kind: @ast.StmtKind::LocalFunction(decl),
          meta: meta,
        })
      }
      mb_collect_expr(file, source, body, stmts, allow_tail)
    }
    @mb_ast.Expr::Sequence(exprs~, last_expr~, ..) => {
      for item in exprs.to_array() {
        ignore(mb_collect_expr(file, source, item, stmts, false))
      }
      mb_collect_expr(file, source, last_expr, stmts, allow_tail)
    }
    @mb_ast.Expr::Defer(expr~, body~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let cleanup : @ast.CleanupStmt = {
        kind: @ast.CleanupKind::Defer,
        body: mb_block_of_expr(file, source, expr),
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Cleanup(cleanup),
        meta: meta,
      })
      mb_collect_expr(file, source, body, stmts, allow_tail)
    }
    @mb_ast.Expr::ErrDefer(expr~, body~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let cleanup : @ast.CleanupStmt = {
        kind: @ast.CleanupKind::ErrDefer,
        body: mb_block_of_expr(file, source, expr),
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Cleanup(cleanup),
        meta: meta,
      })
      mb_collect_expr(file, source, body, stmts, allow_tail)
    }
    @mb_ast.Expr::Return(return_value~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let value = match return_value {
        None => None
        Some(item) => Some(mb_expr(file, source, item))
      }
      stmts.push({
        kind: @ast.StmtKind::Return(value),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::Break(arg~, label~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let value = match arg {
        None => None
        Some(item) => Some(mb_expr(file, source, item))
      }
      match label {
        Some(found) => stmts.push({
          kind: @ast.StmtKind::LabeledBreak(found.name, value),
          meta: meta,
        })
        None => match value {
          None => stmts.push({ kind: @ast.StmtKind::Break, meta: meta })
          Some(item) => stmts.push({
            kind: @ast.StmtKind::BreakValue(item),
            meta: meta,
          })
        }
      }
      None
    }
    @mb_ast.Expr::Continue(args~, label~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let values : Array[@ast.Expr] = []
      for arg in args.to_array() {
        values.push(mb_expr(file, source, arg))
      }
      match label {
        Some(found) => stmts.push({
          kind: @ast.StmtKind::LabeledContinue(found.name, values),
          meta: meta,
        })
        None => if values.length() == 0 {
          stmts.push({ kind: @ast.StmtKind::Continue, meta: meta })
        } else {
          stmts.push({ kind: @ast.StmtKind::ContinueValue(values), meta: meta })
        }
      }
      None
    }
    @mb_ast.Expr::Raise(err_value~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let value = mb_expr(file, source, err_value)
      stmts.push({
        kind: @ast.StmtKind::Raise(value),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::Assign(var_~, expr~, augmented_by~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let target = mb_var_to_expr(file, source, var_)
      let op = mb_assign_op(file, source, loc, augmented_by)
      let value = mb_expr(file, source, expr)
      let assign : @ast.AssignStmt = {
        target: target,
        op: op,
        value: value,
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Assign(assign),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::ArraySet(array~, index~, value~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let object = mb_expr(file, source, array)
      let idx = mb_expr(file, source, index)
      let target : @ast.Expr = {
        kind: @ast.ExprKind::Index({
          object: object,
          index: idx,
          meta: meta,
        }),
        meta: meta,
      }
      let assign : @ast.AssignStmt = {
        target: target,
        op: @ast.AssignOp::Assign,
        value: mb_expr(file, source, value),
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Assign(assign),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::ArrayAugmentedSet(op~, array~, index~, value~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let object = mb_expr(file, source, array)
      let idx = mb_expr(file, source, index)
      let target : @ast.Expr = {
        kind: @ast.ExprKind::Index({
          object: object,
          index: idx,
          meta: meta,
        }),
        meta: meta,
      }
      let assign : @ast.AssignStmt = {
        target: target,
        op: mb_assign_op(file, source, loc, Some(op)),
        value: mb_expr(file, source, value),
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Assign(assign),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::Mutate(record~, accessor~, field~, augmented_by~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let record_expr = mb_expr(file, source, record)
      let target = match accessor {
        @mb_ast.Accessor::Label(label) => {
          let member : @ast.Expr = {
            kind: @ast.ExprKind::Member({
              object: record_expr,
              member_name: label.name,
              meta: meta,
            }),
            meta: meta,
          }
          member
        }
        @mb_ast.Accessor::Index(tuple_index~, ..) => {
          let index_expr : @ast.Expr = {
            kind: @ast.ExprKind::Literal(
              @ast.Literal::Int(tuple_index.to_int()),
            ),
            meta: meta,
          }
          let indexed : @ast.Expr = {
            kind: @ast.ExprKind::Index({
              object: record_expr,
              index: index_expr,
              meta: meta,
            }),
            meta: meta,
          }
          indexed
        }
        @mb_ast.Accessor::Newtype(..) => record_expr
      }
      let assign : @ast.AssignStmt = {
        target: target,
        op: mb_assign_op(file, source, loc, augmented_by),
        value: mb_expr(file, source, field),
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Assign(assign),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::While(..) => {
      match mb_collect_loop_expr(file, source, expr, stmts, allow_tail) {
        Some(loop_expr) => Some(loop_expr)
        None => None
      }
    }
    @mb_ast.Expr::For(..) => {
      match mb_collect_loop_expr(file, source, expr, stmts, allow_tail) {
        Some(loop_expr) => Some(loop_expr)
        None => None
      }
    }
    @mb_ast.Expr::ForEach(
      patterns~,
      expr=iterable,
      init~,
      continue_block~,
      body~,
      else_block~,
      where_clause~,
      label~,
      loc~,
    ) => {
      let meta = mb_meta(file, source, loc)
      if init.length() != 0 || continue_block.length() != 0 ||
        else_block is Some(_) {
        let pattern_list = patterns.to_array()
        let indexed = pattern_list.length() == 2
        let pattern = match pattern_list.length() {
          1 => mb_pattern(file, source, pattern_list[0])
          2 => {
            let first = mb_pattern(file, source, pattern_list[0])
            let second = mb_pattern(file, source, pattern_list[1])
            {
              kind: @ast.PatternKind::Tuple([first, second]),
              meta: meta,
            }
          }
          _ => unsupported_node(file, source, loc, "异常数量的折叠循环模式")
        }
        let accumulators : Array[@ast.LoopAccumulator] = []
        for binding in init.to_array() {
          let (binder, init_expr) = binding
          accumulators.push({
            name: binder.name,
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
        let body_block = mb_block_of_expr(file, source, body)
        let else_block_ast = match else_block {
          Some(value) => Some(mb_block_of_expr(file, source, value))
          None => None
        }
        let fold : @ast.Expr = {
          kind: @ast.ExprKind::FoldLoop({
            pattern: pattern,
            source: mb_expr(file, source, iterable),
            accumulators: accumulators,
            steps: steps,
            body: body_block,
            else_block: else_block_ast,
            indexed: indexed,
            meta: meta,
          }),
          meta: meta,
        }
        if allow_tail {
          return Some(fold)
        } else {
          stmts.push({
            kind: @ast.StmtKind::ExprStmt(fold),
            meta: meta,
          })
          return None
        }
      }
      ignore(mb_collect_loop_expr(file, source, expr, stmts, false))
      None
    }
    @mb_ast.Expr::If(cond~, ifso~, ifnot~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let else_block = match ifnot {
        None => None
        Some(item) => Some(mb_block_of_expr(file, source, item))
      }
      let if_stmt : @ast.IfStmt = {
        condition: mb_expr(file, source, cond),
        then_block: mb_block_of_expr(file, source, ifso),
        else_block: else_block,
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::If(if_stmt),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::Match(expr~, cases~, loc~, ..) => {
      let meta = mb_meta(file, source, loc)
      let arms : Array[@ast.MatchStmtArm] = []
      for case in cases.to_array() {
        let pattern = mb_pattern(file, source, case.pattern)
        let guard_expr = match case.guard_ {
          None => None
          Some(item) => Some(mb_expr(file, source, item))
        }
        let body = mb_block_of_expr(file, source, case.body)
        let arm_loc = @mb_ast.loc_of_expression(case.body)
        arms.push({
          pattern: pattern,
          guard_expr: guard_expr,
          body: body,
          meta: mb_meta(file, source, arm_loc),
        })
      }
      let match_stmt : @ast.MatchStmt = {
        scrutinee: mb_expr(file, source, expr),
        arms: arms,
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::Match(match_stmt),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::Try(body~, catch_~, try_else~, loc~, ..) => {
      if allow_tail {
        return Some(mb_expr(file, source, expr))
      }
      let meta = mb_meta(file, source, loc)
      let catches : Array[@ast.CatchArm] = []
      for case in catch_.to_array() {
        let pattern = mb_pattern(file, source, case.pattern)
        let handler = mb_block_of_expr(file, source, case.body)
        let arm_loc = @mb_ast.loc_of_expression(case.body)
        catches.push({
          pattern: pattern,
          body: handler,
          meta: mb_meta(file, source, arm_loc),
        })
      }
      let no_error_name : String? = None
      let no_error_block : @ast.Block? = None
      let mut no_error_name_value = no_error_name
      let mut no_error_block_value = no_error_block
      match try_else {
        None => ()
        Some(cases) => {
          let list = cases.to_array()
          if list.length() == 1 {
            let case = list[0]
            match case.pattern {
              @mb_ast.Pattern::Var(binder) => no_error_name_value = Some(binder.name)
              @mb_ast.Pattern::Any(..) => ()
              _ => unsupported_node(file, source, loc, "非名称模式的无错误绑定")
            }
            no_error_block_value = Some(mb_block_of_expr(file, source, case.body))
          } else {
            // 多分支无错误回调：绑定临时名后对其做 match。
            let tmp = "__无错_" + loc.start.lnum.to_int().to_string() + "_" +
              loc.start.cnum.to_int().to_string()
            no_error_name_value = Some(tmp)
            let arms : Array[@ast.MatchStmtArm] = []
            for case in list {
              let pattern = mb_pattern(file, source, case.pattern)
              let guard_expr = match case.guard_ {
                None => None
                Some(item) => Some(mb_expr(file, source, item))
              }
              let body = mb_block_of_expr(file, source, case.body)
              let arm_loc = @mb_ast.loc_of_expression(case.body)
              arms.push({
                pattern: pattern,
                guard_expr: guard_expr,
                body: body,
                meta: mb_meta(file, source, arm_loc),
              })
            }
            let scrutinee : @ast.Expr = {
              kind: @ast.ExprKind::Var(tmp),
              meta: meta,
            }
            let match_stmt : @ast.MatchStmt = {
              scrutinee: scrutinee,
              arms: arms,
              meta: meta,
            }
            let match_item : @ast.Stmt = {
              kind: @ast.StmtKind::Match(match_stmt),
              meta: meta,
            }
            no_error_block_value = Some({
              stmts: [match_item],
              tail: None,
              meta: meta,
            })
          }
        }
      }
      let try_stmt : @ast.TryCatchStmt = {
        body: mb_block_context_value_expr(file, source, body),
        catches: catches,
        no_error_name: no_error_name_value,
        no_error_block: no_error_block_value,
        meta: meta,
      }
      stmts.push({
        kind: @ast.StmtKind::TryCatch(try_stmt),
        meta: meta,
      })
      None
    }
    @mb_ast.Expr::Apply(func~, args~, loc~) => {
      let is_println = match func {
        @mb_ast.Expr::Ident(id~, ..) =>
          match id.name {
            @mb_ast.LongIdent::Ident(name~) => name == "println"
            _ => false
          }
        _ => false
      }
      let arg_list = args.to_array()
      let printed_value : @ast.Expr? = if is_println &&
        arg_list.length() == 1 {
        match arg_list[0].kind {
          @mb_ast.ArgumentKind::Positional =>
            Some(mb_expr(file, source, arg_list[0].value))
          _ => None
        }
      } else {
        None
      }
      match printed_value {
        Some(value) => {
          let meta = mb_meta(file, source, loc)
          stmts.push({
            kind: @ast.StmtKind::Display([value]),
            meta: meta,
          })
          None
        }
        None => {
          let meta = mb_meta(file, source, loc)
          if allow_tail {
            Some(mb_expr(file, source, expr))
          } else {
            stmts.push({
              kind: @ast.StmtKind::ExprStmt(mb_expr(file, source, expr)),
              meta: meta,
            })
            None
          }
        }
      }
    }
    @mb_ast.Expr::Map(elems~, loc~) => if elems.length() == 0 {
      let meta = mb_meta(file, source, loc)
      let block : @ast.Block = { stmts: [], tail: None, meta: meta }
      if allow_tail {
        Some({ kind: @ast.ExprKind::BlockExpr(block), meta: meta })
      } else {
        stmts.push({
          kind: @ast.StmtKind::Block(block),
          meta: meta,
        })
        None
      }
    } else {
      let meta = mb_meta(file, source, loc)
      if allow_tail {
        Some(mb_expr(file, source, expr))
      } else {
        stmts.push({
          kind: @ast.StmtKind::ExprStmt(mb_expr(file, source, expr)),
          meta: meta,
        })
        None
      }
    }
    @mb_ast.Expr::Group(expr=inner, group~, loc~) => {
      let is_brace = match group {
        @mb_ast.Group::Brace => true
        _ => false
      }
      if is_brace {
        let meta = mb_meta(file, source, loc)
        let block = mb_block_of_expr(file, source, inner)
        if allow_tail {
          let expr_value : @ast.Expr = {
            kind: @ast.ExprKind::BlockExpr(block),
            meta: meta,
          }
          Some(expr_value)
        } else {
          stmts.push({
            kind: @ast.StmtKind::Block(block),
            meta: meta,
          })
          None
        }
      } else if allow_tail {
        Some(mb_expr(file, source, expr))
      } else {
        let meta = mb_meta(file, source, loc)
        stmts.push({
          kind: @ast.StmtKind::ExprStmt(mb_expr(file, source, expr)),
          meta: meta,
        })
        None
      }
    }
    _ => {
      let meta = mb_meta(file, source, @mb_ast.loc_of_expression(expr))
      if allow_tail {
        Some(mb_expr(file, source, expr))
      } else {
        stmts.push({
          kind: @ast.StmtKind::ExprStmt(mb_expr(file, source, expr)),
          meta: meta,
        })
        None
      }
    }
  }
}
