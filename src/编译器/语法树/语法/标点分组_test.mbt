///|
test "语句组按逗号、分号与句号分组，缩进不参与" {
  let source =
    "合计（整数）为0。\n" +
    "如果真：\n" +
    "        合计变为一，\n" +
    "合计变为二；\n" +
    "        合计变为三。\n" +
    "输出合计。\n"
  let pkg = sun_parse_ok("标点分组.sun", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(if_stmt) =>
          assert_eq(if_stmt.then_block.stmts.length(), 3)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "嵌套组位于外层组非末尾时直接接续外层语句" {
  let source =
    "如果真：\n" +
    "    如果真：\n" +
    "        合计变为一。\n" +
    "    合计变为二。\n" +
    "输出合计。\n"
  let pkg = sun_parse_ok("嵌套组接续.sun", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(outer) => {
          assert_eq(outer.then_block.stmts.length(), 2)
          match outer.then_block.stmts[0].kind {
            @ast.StmtKind::If(inner) =>
              assert_eq(inner.then_block.stmts.length(), 1)
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "嵌套组位于外层组末尾时连续收束" {
  let source =
    "如果真：\n" +
    "    如果真：\n" +
    "        合计变为一。。\n" +
    "输出合计。\n"
  let pkg = sun_parse_ok("嵌套组收束.sun", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(outer) => {
          assert_eq(outer.then_block.stmts.length(), 1)
          match outer.then_block.stmts[0].kind {
            @ast.StmtKind::If(inner) =>
              assert_eq(inner.then_block.stmts.length(), 1)
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "函数体、测试体与模块初始化按标点分组" {
  let source =
    "检查函数接受值（整数），返回类型为空：\n" +
    "    如果真：\n" +
    "        返回空。。\n" +
    "测试“空测试”如下：。\n" +
    "测试“多语句测试”如下：\n" +
    "    甲（整数）为一，\n" +
    "    输出甲。\n" +
    "模块初始化：\n" +
    "    乙（整数）为二，\n" +
    "    输出乙。\n"
  let pkg = sun_parse_ok("多类语句组.sun", source)
  assert_eq(pkg.items.length(), 4)
  match pkg.items[2].kind {
    @ast.TopItemKind::Test(decl) =>
      assert_eq(decl.body.stmts.length(), 2)
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::ModuleInit(block) =>
      assert_eq(block.stmts.length(), 2)
    _ => assert_true(false)
  }
}

///|
test "循环体作为函数体末条时补齐外层收束" {
  let source =
    "停机函数返回类型为空：\n" +
    "    当假：\n" +
    "        跳出。。\n"
  let pkg = sun_parse_ok("循环末条.sun", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          assert_eq(body.stmts.length(), 1)
          match body.stmts[0].kind {
            @ast.StmtKind::Loop(loop_stmt) =>
              match loop_stmt.kind {
                @ast.LoopStmtKind::While(_, loop_body) =>
                  assert_eq(loop_body.stmts.length(), 1)
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "条件语句作为函数体末条时补齐外层收束" {
  let source =
    "检查函数返回类型为空：\n" +
    "    如果真：\n" +
    "        返回空。\n" +
    "    否则：\n" +
    "        返回空。。\n"
  let pkg = sun_parse_ok("条件末条.sun", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          assert_eq(body.stmts.length(), 1)
          match body.stmts[0].kind {
            @ast.StmtKind::If(if_stmt) =>
              assert_eq(if_stmt.else_block is Some(_), true)
            _ => assert_true(false)
          }
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "问号与叹号关闭当前语句组" {
  let source =
    "如果真：输出“甲”？\n" +
    "如果真：输出“乙”！\n" +
    "输出“丙”。\n"
  let pkg = sun_parse_ok("语气收束.sun", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(if_stmt) =>
          assert_eq(if_stmt.then_block.stmts.length(), 1)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::If(if_stmt) =>
          assert_eq(if_stmt.then_block.stmts.length(), 1)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "实现方法列表按分号与句号分隔" {
  let source =
    "人员由姓名（文本）组成。\n" +
    "为人员实现可呈现如下：\n" +
    "呈现函数接受自身（人员），返回“甲”；\n" +
    "比较函数接受自身（人员）、其他（人员），返回真。\n"
  let pkg = sun_parse_ok("实现分组.sun", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[1].kind {
    @ast.TopItemKind::Impl(decl) => {
      assert_eq(decl.methods.length(), 2)
      assert_eq(decl.methods[1].name, "比较")
    }
    _ => assert_true(false)
  }
}

///|
test "成立分支缺少收束标点时报语法错误" {
  match sun_parse_error("如果真：输出“一”否则：输出“二”。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(sun_text_contains(diag.message, "成立分支未用句号或分号收束"))
    }
    None => assert_true(false)
  }
}

///|
test "成立分支用分号收束后接否则" {
  let source =
    "如果真：合计变为一；否则：合计变为二。\n"
  let pkg = sun_parse_ok("否则分支.sun", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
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
