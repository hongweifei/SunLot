test "细化类型与按模式分类的枚举分支" {
  let source =
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "矩形带有宽（整数）、高（整数）。\n" +
    "正数（整数）基于整数，值在编译时校验：\n" +
    "    断言值大于零。\n" +
    "按形状分类如下：\n" +
    "    圆形、半径为半径：返回半径；\n" +
    "    矩形、宽为宽、高为高：返回宽；\n" +
    "    其余：返回零。。\n"
  let pkg = sun_parse_ok("分类.sun", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[1].kind {
    @ast.TopItemKind::RefinedType(decl) => {
      assert_eq(decl.name, "正数")
      assert_eq(decl.compile_time, true)
      assert_eq(decl.body.stmts.length(), 1)
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Match(match_stmt) => {
          assert_eq(match_stmt.arms.length(), 3)
          match match_stmt.arms[0].pattern.kind {
            @ast.PatternKind::ConstructorFields(name, _, fields) => {
              assert_eq(name, "圆形")
              assert_eq(fields.length(), 1)
            }
            _ => assert_true(false)
          }
          match match_stmt.arms[2].pattern.kind {
            @ast.PatternKind::Wildcard => ()
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "测试声明名称、测试体与过滤标记" {
  let source =
    "测试“加法交换律”如下：\n" +
    "    甲（整数）为二，\n" +
    "    乙（整数）为三，\n" +
    "    断言甲加乙等于乙加甲。\n" +
    "测试“空测试”如下：。\n" +
    "测试“忽略示例”，忽略，如下：\n" +
    "    输出“不执行”。\n" +
    "测试“除零处理”，期望失败，如下：断言真。\n"
  let pkg = sun_parse_ok("测试声明.sun", source)
  assert_eq(pkg.items.length(), 4)
  match pkg.items[0].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "加法交换律")
      assert_eq(decl.filter.ignored, false)
      assert_eq(decl.filter.expects_failure, false)
      assert_eq(decl.body.stmts.length(), 3)
      assert_eq(decl.meta.file, "测试声明.sun")
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "空测试")
      assert_eq(decl.body.stmts.length(), 0)
      assert_eq(decl.body.tail is None, true)
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "忽略示例")
      assert_eq(decl.filter.ignored, true)
      assert_eq(decl.filter.expects_failure, false)
      assert_eq(decl.body.stmts.length(), 1)
    }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "除零处理")
      assert_eq(decl.filter.ignored, false)
      assert_eq(decl.filter.expects_failure, true)
      assert_eq(decl.body.stmts.length(), 1)
    }
    _ => assert_true(false)
  }
}
test "测试声明非法结构诊断" {
  match sun_parse_error("测试“名称”，忽略，期望失败，如下：。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "只能使用一个测试标记"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("测试“”如下：。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "测试名称不能为空"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("测试“　”如下：。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "测试名称不能为空"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("测试名称如下：。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "字符串形式的测试名称"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("样例函数：测试“嵌套”如下：。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "只能出现在包顶层"))
    }
    None => assert_true(false)
  }
}
test "词法与语法诊断边界" {
  match sun_parse_error("") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_eq(diag.stage, @pub.Stage::Syntax)
      assert_eq(diag.message, "源文件不包含任何语句或声明。")
    }
    None => assert_true(false)
  }
  match sun_parse_error("甲（整数为三。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_eq(diag.stage, @pub.Stage::Syntax)
      assert_true(sun_text_contains(diag.message, "类型标注缺少右括号"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("输出“缺少句号”") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "收束标点"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("如果甲大于零，输出“正”，否则输出“负”。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "成立分支未用句号或分号收束"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("输出“缺少结束引号。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_UNCLOSED_LITERAL)
      assert_eq(diag.stage, @pub.Stage::Lexical)
      assert_true(sun_text_contains(diag.message, "右引号"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("输出“错误转义\\x”。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_INVALID_ESCAPE)
      assert_eq(diag.stage, @pub.Stage::Lexical)
    }
    None => assert_true(false)
  }
  match sun_parse_error("甲（整数）为0x。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
      assert_eq(diag.stage, @pub.Stage::Lexical)
    }
    None => assert_true(false)
  }
  match sun_parse_error("甲（整数）为一二点。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
      assert_eq(diag.stage, @pub.Stage::Lexical)
    }
    None => assert_true(false)
  }
  match sun_parse_error("输出“插值［含有插值。”") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "右方括号"))
    }
    None => assert_true(false)
  }
  match sun_parse_error("“注释［甲］。”") {
    Some(diag) => assert_eq(diag.code, @pub.SL_SYNTAX)
    None => assert_true(false)
  }
  match sun_parse_error("参考（整数）为甲的长整数形式") {
    Some(diag) => assert_eq(diag.code, @pub.SL_SYNTAX)
    None => assert_true(false)
  }
}
test "语法层保留未定义名称" {
  let pkg = sun_parse_ok("未定义名称.sun", "输出合计。\n")
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) =>
          match args[0].kind {
            @ast.ExprKind::Var(name) => assert_eq(name, "合计")
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "连接词、动宾句捕获、零参调用与默认参数类型" {
  let source =
    "比较函数接受甲、乙，返回类型为真伪，返回甲大于乙。\n" +
    "问候函数如下，返回类型为文本：\n" +
    "    返回“你好”。\n" +
    "首先，比较三、二，记作结果（真伪）。\n" +
    "接着，输出结果。\n" +
    "最后，输出问候。\n"
  let pkg = sun_parse_ok("动宾.sun", source)
  assert_eq(pkg.items.length(), 5)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "比较")
      assert_eq(decl.params.length(), 2)
      match decl.params[0].type_expr {
        Some(ty) =>
          match ty.kind {
            @ast.TypeKind::Named(name, alias, args) => {
              assert_eq(name, "任意")
              assert_eq(alias, None)
              assert_eq(args.length(), 0)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::VarDecl(decl) => {
          assert_eq(decl.name, "结果")
          match decl.value {
            Some(value) =>
              match value.kind {
                @ast.ExprKind::Call(call) => {
                  assert_eq(call.style, @ast.CallStyle::VerbObject)
                  assert_eq(call.args.length(), 2)
                  match call.callee.kind {
                    @ast.ExprKind::Var(name) => assert_eq(name, "比较")
                    _ => assert_true(false)
                  }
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
  match pkg.items[3].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Var(name) => assert_eq(name, "结果")
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.args.length(), 0)
              match call.callee.kind {
                @ast.ExprKind::Var(name) => assert_eq(name, "问候")
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
