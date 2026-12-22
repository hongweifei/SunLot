///|
/// M1 中文表层验收用例与语法诊断测试。

///|
fn m1_text_contains(text : String, needle : String) -> Bool {
  let haystack = text.to_array()
  let target = needle.to_array()
  if target.length() == 0 {
    return true
  }
  if target.length() > haystack.length() {
    return false
  }
  let max_start = haystack.length() - target.length()
  let mut start = 0
  while start <= max_start {
    let mut offset = 0
    let mut matched = true
    while offset < target.length() {
      if haystack[start + offset] != target[offset] {
        matched = false
      }
      offset = offset + 1
    }
    if matched {
      return true
    }
    start = start + 1
  }
  false
}

///|
fn m1_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_program(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn m1_parse_error(source : String) -> @pub.Diagnostic? {
  try {
    ignore(parse_program("错误用例.sun", source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
}

///|
fn m1_check_error(
  source : String,
  expected_code : String,
  expected_fragment : String,
) -> Unit raise {
  match m1_parse_error(source) {
    Some(diag) => {
      assert_eq(diag.code, expected_code)
      assert_eq(diag.file, "错误用例.sun")
      assert_true(diag.pos.line >= 1)
      assert_true(diag.pos.column >= 1)
      assert_true(m1_text_contains(diag.message, expected_fragment))
    }
    None => assert_true(false)
  }
}

test "M1-01 字符串输出" {
  let pkg = m1_parse_ok("M1-01.sun", "输出“你好，世界！”")
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) => {
          assert_eq(args.length(), 1)
          match args[0].kind {
            @ast.ExprKind::Literal(@ast.Literal::String(text)) =>
              assert_eq(text, "你好，世界！")
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-02 函数定义、受事句调用与输出" {
  let source =
    "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "甲（整数）为十二。\n" +
    "乙（整数）为三十。\n" +
    "合计（整数）为甲、乙的求和。\n" +
    "输出合计。\n"
  let pkg = m1_parse_ok("M1-02.sun", source)
  assert_eq(pkg.items.length(), 5)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "求和")
      assert_eq(decl.params.length(), 2)
      match decl.body {
        Some(body) => {
          assert_eq(body.stmts.length(), 1)
          match body.stmts[0].kind {
            @ast.StmtKind::Return(Some(value)) =>
              match value.kind {
                @ast.ExprKind::Binary(binary) =>
                  assert_eq(binary.op, @ast.BinaryOp::Add)
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
        }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.args.length(), 2)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-03 记录定义、字面量与字段访问" {
  let source =
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "人员对象为人员：姓名为“张三”、年龄为十八。\n" +
    "输出人员对象的姓名。\n" +
    "输出人员对象的年龄。\n"
  let pkg = m1_parse_ok("M1-03.sun", source)
  assert_eq(pkg.items.length(), 4)
  match pkg.items[1].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::StructLiteral(lit) => {
              assert_eq(lit.fields.length(), 2)
              assert_eq(lit.type_name, Some("人员"))
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) =>
          match args[0].kind {
            @ast.ExprKind::Member(member) =>
              assert_eq(member.member_name, "姓名")
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-04 枚举定义、构造与载荷读取" {
  let source =
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "矩形带有宽（整数）、高（整数）。\n" +
    "形状值（形状）为形状：圆形、半径为三。\n" +
    "输出形状值的枚举名。\n" +
    "输出形状值的半径。\n"
  let pkg = m1_parse_ok("M1-04.sun", source)
  assert_eq(pkg.items.length(), 4)
  match pkg.items[0].kind {
    @ast.TopItemKind::Enum(decl) => {
      assert_eq(decl.variants.length(), 2)
      match decl.variants[0].payload {
        @ast.EnumPayload::Record(fields) => {
          assert_eq(fields.length(), 1)
          assert_eq(fields[0].name, "半径")
        }
        _ => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) =>
          match args[0].kind {
            @ast.ExprKind::Member(member) => {
              assert_eq(member.member_name, "枚举名")
              match member.object.kind {
                @ast.ExprKind::Var(name) => assert_eq(name, "形状值")
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-05 控制流与累加" {
  let source =
    "合计（整数）为0。\n" +
    "序号（整数）为一。\n" +
    "当序号小于等于三时：\n" +
    "    合计增加序号。\n" +
    "    序号增加一。\n" +
    "如果合计等于六：\n" +
    "    输出“正确”。\n" +
    "否则：\n" +
    "    输出“错误”。\n"
  let pkg = m1_parse_ok("M1-05.sun", source)
  assert_eq(pkg.items.length(), 4)
  match pkg.items[2].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Loop(loop_stmt) =>
          match loop_stmt.kind {
            @ast.LoopStmtKind::While(_, body) => assert_eq(body.stmts.length(), 2)
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(if_stmt) => {
          assert_eq(if_stmt.then_block.stmts.length(), 1)
          assert_eq(if_stmt.else_block is Some(_), true)
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-06 工具句调用与结果捕获" {
  let source =
    "相加函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "以五、七求相加，记作合计（整数）。\n" +
    "输出合计。\n"
  let pkg = m1_parse_ok("M1-06.sun", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::VarDecl(decl) =>
          match decl.value {
            Some(value) =>
              match value.kind {
                @ast.ExprKind::Call(call) => {
                  assert_eq(call.style, @ast.CallStyle::Instrument)
                  assert_eq(call.args.length(), 2)
                }
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-08 错误处理与清理" {
  let source =
    "安全除法函数接受被除数（整数）、除数（整数），可能失败，返回类型为整数：\n" +
    "    如果除数等于零：\n" +
    "        报错“除数为零”。\n" +
    "    返回被除数除以除数。\n" +
    "尝试执行：\n" +
    "    结果（整数）为十、零的安全除法。\n" +
    "如果出错，将错误记作原因：\n" +
    "    输出原因的说明。\n"
  let pkg = m1_parse_ok("M1-08.sun", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      assert_eq(decl.effect is Some(_), true)
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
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
}

test "M1-09 退出码调用" {
  let source = "输出“退出测试”。\n以七求设置退出码。\n"
  let pkg = m1_parse_ok("M1-09.sun", source)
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

test "M1-10 文本插值输出" {
  let source = "合计（整数）为四十二。\n输出“合计为［合计］。”\n"
  let pkg = m1_parse_ok("M1-10.sun", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Display(args) =>
          match args[0].kind {
            @ast.ExprKind::StringInterp(interp) => {
              assert_eq(interp.parts.length(), 3)
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "M1-E02 语法层允许未定义名称交由语义层报告" {
  let pkg = m1_parse_ok("M1-E02.sun", "输出合计。\n")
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

test "M1-E03 缺少句号诊断" {
  m1_check_error("输出“缺少句号”", "SL2001", "收束标点")
}

test "M1-E04 否则前未收束诊断" {
  m1_check_error(
    "如果甲大于零，输出“正”，否则输出“负”。",
    "SL2001",
    "成立分支未用句号或分号收束",
  )
}

test "M1-E08 未闭合字符串诊断" {
  m1_check_error("输出“缺少结束引号。", "SL1001", "右引号")
}

test "括号不匹配诊断" {
  m1_check_error(
    "甲（整数为三。",
    "SL2001",
    "类型标注缺少右括号",
  )
}
