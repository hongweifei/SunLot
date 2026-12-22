///|
fn natural_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_program(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn natural_parse_error(source : String) -> @pub.Diagnostic? {
  try {
    ignore(parse_program("自然句式错误.sun", source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
}

///|
test "受事句、求值句、零参数调用与表达式记作捕获" {
  let source =
    "甲（数值）为三。\n" +
    "乙（数值）为四。\n" +
    "横（文本）为“横”。\n" +
    "数列（表）为表：一、二。\n" +
    "序（整数）为二。\n" +
    "输出五的平方。\n" +
    "输出求五的平方。\n" +
    "输出甲的字段“横”。\n" +
    "数列、序的项。\n" +
    "一、二、三的合计。\n" +
    "一、二、三的合计，记作和值（数值）。\n" +
    "甲的介绍。\n" +
    "问候。\n" +
    "平方函数接受数值，返回数值。\n" +
    "合计函数接受甲（数值）、乙（数值）、丙（数值），返回甲。\n" +
    "介绍函数接受甲（数值），返回文本。\n" +
    "问候函数返回文本。\n"
  let pkg = natural_parse_ok("自然句式.sun", source)
  assert_eq(pkg.items.length(), 17)
  match pkg.items[5].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("平方"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("平方"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) =>
          match args[0].kind {
            @ast.ExprKind::Member(member) => {
              assert_eq(member.member_name, "横")
              assert_eq(member.object.kind, @ast.ExprKind::Var("甲"))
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
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("项"))
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[9].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("合计"))
              assert_eq(call.args.length(), 3)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[10].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => {
          assert_eq(decl.name, "和值")
          match decl.value {
            Some(value) =>
              match value.kind {
                @ast.ExprKind::Call(call) => {
                  assert_eq(call.style, @ast.CallStyle::Patient)
                  assert_eq(call.callee.kind, @ast.ExprKind::Var("合计"))
                  assert_eq(call.args.length(), 3)
                }
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
          match decl.type_expr {
            Some(ty) =>
              match ty.kind {
                @ast.TypeKind::Named(name, _, _) => assert_eq(name, "Double")
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("介绍"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[12].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Direct)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("问候"))
              assert_eq(call.args.length(), 0)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "工具句求省略与输出顿号消歧" {
  let source =
    "址（地址）为0x1000。\n" +
    "甲（数值）为三。\n" +
    "乙（数值）为四。\n" +
    "以五求平方。\n" +
    "以五平方。\n" +
    "以二、三求最大值。\n" +
    "以二、三最大值。\n" +
    "以址读内存数值。\n" +
    "用址读内存数值。\n" +
    "以一、二、三求合计三。\n" +
    "输出三、四的较大者。\n" +
    "输出甲、乙的相加。\n" +
    "输出甲、乙。\n" +
    "输出甲、“乙”。\n" +
    "输出甲、乙的文本。\n" +
    "输出求甲、乙的相加。\n" +
    "平方函数接受甲（数值），返回甲乘甲。\n" +
    "最大值函数接受甲（数值）、乙（数值），返回甲。\n" +
    "合计三函数接受甲（数值）、乙（数值）、丙（数值），返回甲。\n" +
    "较大者函数接受甲（数值）、乙（数值），返回甲。\n" +
    "相加函数接受甲（数值）、乙（数值），返回甲。\n"
  let pkg = natural_parse_ok("工具与输出.sun", source)
  assert_eq(pkg.items.length(), 21)
  match pkg.items[3].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("平方"))
              assert_eq(call.args.length(), 1)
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
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("平方"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("最大值"))
              assert_eq(call.args.length(), 2)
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
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("最大值"))
              assert_eq(call.args.length(), 2)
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
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("读内存数值"))
              assert_eq(call.args.length(), 1)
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
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("读内存数值"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[9].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("合计三"))
              assert_eq(call.args.length(), 3)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[10].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("较大者"))
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("相加"))
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[12].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => assert_eq(args.length(), 2)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[13].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => assert_eq(args.length(), 2)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[14].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 2)
          assert_eq(args[0].kind, @ast.ExprKind::Var("甲"))
          match args[1].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("文本"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[15].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("相加"))
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "动宾句与结果捕获" {
  let source =
    "显示甲。\n" +
    "显示七。\n" +
    "相加三、四。\n" +
    "介绍“大黄”、“柴犬”。\n" +
    "作狗“大黄”、“柴犬”。\n" +
    "比较字节甲、乙、甲长、乙长，记作果（长整数）。\n" +
    "作狗“大黄”、“柴犬”，记作狗名（文本）。\n" +
    "显示函数接受甲（文本），返回空。\n" +
    "相加函数接受甲（数值）、乙（数值），返回数值。\n" +
    "介绍函数接受甲（文本）、乙（文本），返回文本。\n" +
    "作狗函数接受甲（文本）、乙（文本），返回文本。\n" +
    "比较字节函数接受甲（字节串）、乙（字节串）、甲长（长整数）、乙长（长整数），返回长整数。\n"
  let pkg = natural_parse_ok("动宾.sun", source)
  assert_eq(pkg.items.length(), 12)
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::VerbObject)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("显示"))
              assert_eq(call.args.length(), 1)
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
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::VerbObject)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("相加"))
              assert_eq(call.args.length(), 2)
            }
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
              assert_eq(call.style, @ast.CallStyle::VerbObject)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("介绍"))
              assert_eq(call.args.length(), 2)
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
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::VerbObject)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("作狗"))
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => {
          assert_eq(decl.name, "果")
          match decl.value {
            Some(value) =>
              match value.kind {
                @ast.ExprKind::Call(call) => {
                  assert_eq(call.style, @ast.CallStyle::VerbObject)
                  assert_eq(call.callee.kind, @ast.ExprKind::Var("比较字节"))
                  assert_eq(call.args.length(), 4)
                }
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => {
          assert_eq(decl.name, "狗名")
          match decl.value {
            Some(value) =>
              match value.kind {
                @ast.ExprKind::Call(call) => {
                  assert_eq(call.style, @ast.CallStyle::VerbObject)
                  assert_eq(call.callee.kind, @ast.ExprKind::Var("作狗"))
                  assert_eq(call.args.length(), 2)
                }
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "工具句调用退出码设置" {
  let source = "输出“退出测试”。\n以七求设置退出码。\n"
  let pkg = natural_parse_ok("退出码.sun", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Evaluate(expr) =>
          match expr.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "工具句缺少谓语与输出分隔错误诊断" {
  match natural_parse_error("以五。") {
    Some(diag) => assert_eq(diag.code, @pub.SL_SYNTAX)
    None => assert_true(false)
  }
  match natural_parse_error("用址。") {
    Some(diag) => assert_eq(diag.code, @pub.SL_SYNTAX)
    None => assert_true(false)
  }
}
