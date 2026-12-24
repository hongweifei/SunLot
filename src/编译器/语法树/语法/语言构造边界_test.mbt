test "外部函数省略符号、实现多方法与范围表元组字符模式" {
  let source =
    "人员由姓名（文本）组成。\n" +
    "输出字符由外部提供，接受字符（整数），返回整数。\n" +
    "可呈现特质要求：呈现函数接受自身（自身类型），返回文本。\n" +
    "为人员实现可呈现如下：\n" +
    "    呈现函数接受自身（人员），返回自身的姓名；\n" +
    "    称呼函数接受自身（人员），返回“先生”。\n" +
    "范围分类函数接受值（整数），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        从一到十：返回“小”；\n" +
    "        其余：返回“大”。。。\n" +
    "表分类函数接受值（表），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        表：一、其余：返回“表”；\n" +
    "        其余：返回“空”。。。\n" +
    "元组分类函数接受值（任意），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        元组：一、二：返回“元组”；\n" +
    "        其余：返回“其他”。。。\n" +
    "字符分类函数接受值（字符），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        字符‘甲’：返回“甲”；\n" +
    "        其余：返回“其他”。。。\n"
  let pkg = sun_parse_ok("模式.sun", source)
  assert_eq(pkg.items.length(), 8)
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.kind, @ast.FunctionKind::Extern)
      assert_eq(decl.extern_name.unwrap().symbol, "输出字符")
      assert_eq(decl.extern_name.unwrap().library, "")
    }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Impl(decl) => {
      assert_eq(decl.methods.length(), 2)
      assert_eq(decl.methods[1].name, "称呼")
    }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => match body.stmts[0].kind {
          @ast.StmtKind::Match(match_stmt) =>
            match match_stmt.arms[0].pattern.kind {
              @ast.PatternKind::Range(_, _, range_kind) =>
                assert_eq(range_kind, @ast.RangeKind::Inclusive)
              _ => assert_true(false)
            }
          _ => assert_true(false)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => match body.stmts[0].kind {
          @ast.StmtKind::Match(match_stmt) =>
            match match_stmt.arms[0].pattern.kind {
              @ast.PatternKind::Array(items, has_rest) => {
                assert_eq(items.length(), 1)
                assert_eq(has_rest, true)
              }
              _ => assert_true(false)
            }
          _ => assert_true(false)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => match body.stmts[0].kind {
          @ast.StmtKind::Match(match_stmt) =>
            match match_stmt.arms[0].pattern.kind {
              @ast.PatternKind::Tuple(items) => assert_eq(items.length(), 2)
              _ => assert_true(false)
            }
          _ => assert_true(false)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => match body.stmts[0].kind {
          @ast.StmtKind::Match(match_stmt) =>
            match match_stmt.arms[0].pattern.kind {
              @ast.PatternKind::Literal(@ast.Literal::Char(ch)) =>
                assert_eq(ch, '甲')
              _ => assert_true(false)
            }
          _ => assert_true(false)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "内联条件分号收束分支" {
  let source = "如果甲大于零，输出“正”；否则输出“负”。\n"
  let pkg = sun_parse_ok("内联分支.sun", source)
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
test "规范同义关键字与句式覆盖" {
  let source =
    "引《moonlit·core·json》为数据。\n" +
    "盒子有值（整数）。\n" +
    "平方函数接受甲（数值），返回类型是数值，返回甲乘以甲。\n" +
    "输出字符由外部提供，接受字符（整数），返回整数，外部名“putchar”。\n" +
    "甲（整数）为七。\n" +
    "总计（数值）为五加上二减去一。\n" +
    "位运算值（整数）为甲位与三按位或四按位异或五。\n" +
    "比较一（真伪）为甲不小于三。\n" +
    "比较二（真伪）为甲不大于二。\n" +
    "比较三（真伪）为甲不低于三。\n" +
    "比较四（真伪）为甲不高于二。\n" +
    "取反值（整数）为甲按位取反。\n" +
    "逻辑值（真伪）为真或者假。\n" +
    "不透明值（整数）为不甲。\n" +
    "属于值（文本）为“值”属于文本。\n" +
    "当假，重复：\n" +
    "    跳出。\n" +
    "对于从一到五的每个数：\n" +
    "    输出数。\n" +
    "对于表：一、二中的每个元素：\n" +
    "    输出元素。\n" +
    "用五求平方。\n" +
    "用五平方。\n"
  let pkg = sun_parse_ok("同义写法.sun", source)
  assert_eq(pkg.items.length(), 20)
  match pkg.items[0].kind {
    @ast.TopItemKind::Import(decl) => assert_eq(decl.path, "moonlit/core/json")
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Struct(decl) => {
      assert_eq(decl.name, "盒子")
      assert_eq(decl.fields.length(), 1)
      assert_eq(decl.fields[0].name, "值")
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Function(decl) =>
      assert_eq(decl.return_type is Some(_), true)
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.kind, @ast.FunctionKind::Extern)
      assert_eq(decl.extern_name, Some({ library: "", symbol: "putchar" }))
    }
    _ => assert_true(false)
  }
}
