test "控制流：条件、循环、分类、错误捕获与清理" {
  let source =
    "合计（整数）为0。\n" +
    "序号（整数）为一。\n" +
    "如果合计等于零，则输出“零”。\n" +
    "如果合计等于一：\n" +
    "    输出“一”。\n" +
    "否则如果合计等于二：\n" +
    "    输出“二”。\n" +
    "否则：\n" +
    "    输出“其他”。\n" +
    "当序号小于十时：\n" +
    "    合计增加序号，\n" +
    "    序号增加一。\n" +
    "当假，重复：\n" +
    "    跳出。\n" +
    "对于从一到五的每一个数：\n" +
    "    输出数。\n" +
    "对于表：一、二中的每一个元素：\n" +
    "    继续。\n" +
    "按合计分类如下：\n" +
    "    一：输出“一”；\n" +
    "    二：输出“二”；\n" +
    "    其余：输出“其他”。。\n" +
    "安全除法函数接受甲（整数）、乙（整数），可能失败，返回类型为整数：\n" +
    "    如果乙等于零：\n" +
    "        报错“除数为零”。\n" +
    "    返回甲除以乙。\n" +
    "尝试执行：\n" +
    "    结果（整数）为十、零的安全除法。\n" +
    "如果出错，将错误记作原因：\n" +
    "    输出原因的说明。\n" +
    "离开时，以序号、合计求输出结果。\n" +
    "断言真。\n"
  let pkg = sun_parse_ok("控制流.sun", source)
  assert_eq(pkg.items.length(), 13)
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(if_stmt) => {
          assert_eq(if_stmt.then_block.stmts.length(), 1)
          assert_eq(if_stmt.else_block, None)
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(if_stmt) =>
          assert_eq(if_stmt.else_block is Some(_), true)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Loop(loop_stmt) =>
          match loop_stmt.kind {
            @ast.LoopStmtKind::While(_, body) =>
              assert_eq(body.stmts.length(), 2)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Loop(loop_stmt) =>
          match loop_stmt.kind {
            @ast.LoopStmtKind::While(_, body) =>
              match body.stmts[0].kind {
                @ast.StmtKind::Break => ()
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Loop(loop_stmt) =>
          match loop_stmt.kind {
            @ast.LoopStmtKind::ForRange(_, _, _, kind, body) => {
              assert_eq(kind, @ast.RangeKind::Inclusive)
              assert_eq(body.stmts.length(), 1)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Loop(loop_stmt) =>
          match loop_stmt.kind {
            @ast.LoopStmtKind::ForIn(_, _, body) =>
              match body.stmts[0].kind {
                @ast.StmtKind::Continue => ()
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[8].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Match(match_stmt) =>
          assert_eq(match_stmt.arms.length(), 3)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[10].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::TryCatch(try_stmt) => {
          assert_eq(try_stmt.catches.length(), 1)
          assert_eq(try_stmt.catches[0].body.stmts.length(), 1)
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Cleanup(cleanup) => {
          assert_eq(cleanup.kind, @ast.CleanupKind::Defer)
          assert_eq(cleanup.body.stmts.length(), 1)
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[12].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Assert(expr) =>
          assert_eq(expr.kind, @ast.ExprKind::Literal(@ast.Literal::Bool(true)))
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "语句：赋值、累加、追加、返回、报错与传播" {
  let source =
    "甲（整数）为三。\n" +
    "甲变为四。\n" +
    "甲增加二。\n" +
    "甲加上三。\n" +
    "甲（文本）为“首”。\n" +
    "甲末尾追加“尾”。\n" +
    "返回甲。\n" +
    "报错“说明”。\n" +
    "报错“代码”、“说明”。\n" +
    "错误类型计算错误分为除零。\n" +
    "除零带有说明（文本）。\n" +
    "报错计算错误：除零、说明为“除数为零”。\n" +
    "将“原因”报出。\n" +
    "输出。\n" +
    "输出“姓名”、甲、“，”。\n" +
    "求五、七的相加。\n" +
    "用五、七相加。\n" +
    "相加函数接受甲（整数）、乙（整数），返回甲加乙。\n"
  let pkg = sun_parse_ok("语句.sun", source)
  assert_eq(pkg.items.length(), 17)
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Assign(assign) =>
          assert_eq(assign.op, @ast.AssignOp::Assign)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Assign(assign) =>
          match assign.value.kind {
            @ast.ExprKind::Binary(binary) =>
              assert_eq(binary.op, @ast.BinaryOp::Add)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Append(_) => ()
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Return(Some(expr)) =>
          assert_eq(expr.kind, @ast.ExprKind::Var("甲"))
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Raise(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => assert_eq(call.args.length(), 1)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[8].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Raise(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => assert_eq(call.args.length(), 2)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[10].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Raise(expr) =>
          match expr.kind {
            @ast.ExprKind::EnumLiteral(lit) => {
              assert_eq(lit.type_name, Some("计算错误"))
              assert_eq(lit.constructor, "除零")
              assert_eq(lit.fields.length(), 1)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Raise(expr) =>
          match expr.kind {
            @ast.ExprKind::Literal(@ast.Literal::String(text)) =>
              assert_eq(text, "原因")
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[12].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => assert_eq(args.length(), 0)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[13].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => assert_eq(args.length(), 3)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[14].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[15].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) =>
              assert_eq(call.style, @ast.CallStyle::Instrument)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "语法规约：顶层表达式、注释与复合表达式语句" {
  let source =
    "平方函数接受甲（数值），返回甲乘甲。\n" +
    "五的平方。\n" +
    "甲、乙的相加。\n" +
    "问候。\n" +
    "“独立注释。”\n" +
    "如果真：\n" +
    "    “分支注释”，\n" +
    "    输出“完成”。\n" +
    "表：一、二、三。\n"
  let pkg = sun_parse_ok("语法规约.sun", source)
  assert_eq(pkg.items.length(), 7)
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              match call.args[0].kind {
                @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
                  assert_eq(value, 5)
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => assert_eq(call.args.length(), 2)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.callee.kind, @ast.ExprKind::Var("问候"))
              assert_eq(call.args.length(), 0)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Comment(text) => assert_eq(text, "独立注释。")
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::ArrayLiteral(array) =>
              assert_eq(array.elements.length(), 3)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
