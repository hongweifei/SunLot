///|
fn supplement_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_program(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn supplement_parse_error(source : String) -> @pub.Diagnostic? {
  try {
    ignore(parse_program("补充错误.sun", source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
}

///|
fn supplement_contains(text : String, needle : String) -> Bool {
  let haystack = text.to_array()
  let target = needle.to_array()
  if target.length() == 0 {
    return true
  }
  let mut start = 0
  while start + target.length() <= haystack.length() {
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
test "中文切片表达式、自身类型与前缀逻辑非" {
  let source =
    "表值（表）为表：一、二、三、四、五。\n" +
    "切片甲（表）为表值的第二项到第四项。\n" +
    "切片乙（表）为表值的开头到第二项。\n" +
    "切片丙（表）为表值的第三项到末尾。\n" +
    "切片丁（表）为表值的开头到末尾。\n" +
    "可呈现特质要求：呈现函数接受自身（自身类型），返回文本。\n" +
    "否定值（真伪）为不真。\n"
  let pkg = supplement_parse_ok("切片补充.sun", source)
  assert_eq(pkg.items.length(), 7)
  match pkg.items[1].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Slice(slice) => {
              assert_eq(slice.object.kind, @ast.ExprKind::Var("表值"))
              match slice.start_index {
                Some(index) =>
                  assert_eq(
                    index.kind,
                    @ast.ExprKind::Literal(@ast.Literal::Int(1)),
                  )
                None => assert_true(false)
              }
              match slice.end_index {
                Some(index) =>
                  assert_eq(
                    index.kind,
                    @ast.ExprKind::Literal(@ast.Literal::Int(4)),
                  )
                None => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Slice(slice) => {
              assert_eq(slice.start_index is None, true)
              match slice.end_index {
                Some(index) =>
                  assert_eq(
                    index.kind,
                    @ast.ExprKind::Literal(@ast.Literal::Int(2)),
                  )
                None => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Slice(slice) => {
              match slice.start_index {
                Some(index) =>
                  assert_eq(
                    index.kind,
                    @ast.ExprKind::Literal(@ast.Literal::Int(2)),
                  )
                None => assert_true(false)
              }
              assert_eq(slice.end_index is None, true)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Slice(slice) => {
              assert_eq(slice.start_index is None, true)
              assert_eq(slice.end_index is None, true)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Trait(decl) =>
      match decl.methods[0].params[0].type_expr {
        Some(ty) => assert_eq(ty.kind, @ast.TypeKind::SelfType)
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Unary(unary) => {
              assert_eq(unary.op, @ast.UnaryOp::Not)
              assert_eq(
                unary.operand.kind,
                @ast.ExprKind::Literal(@ast.Literal::Bool(true)),
              )
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "公开错误类型、记录与别名模式及字面量模式" {
  let source =
    "公开错误类型公开错误分为失败。\n" +
    "失败带有说明（文本）。\n" +
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "形状值（形状）为形状：圆形、半径为三。\n" +
    "人员值（人员）为人员：姓名为“张三”、年龄为十八。\n" +
    "按形状值分类如下：\n" +
    "    圆形记作条目：返回三；\n" +
    "    其余记作其他：返回零。。\n" +
    "按人员值分类如下：\n" +
    "    记录：姓名为姓名、年龄为年龄：返回姓名；\n" +
    "    其余：返回“未知”。。\n" +
    "按形状值分类如下：\n" +
    "    空：返回零；\n" +
    "    负一：返回负一；\n" +
    "    其余：返回一。。\n"
  let pkg = supplement_parse_ok("模式补充.sun", source)
  assert_eq(pkg.items.length(), 8)
  match pkg.items[0].kind {
    @ast.TopItemKind::ErrorType(decl) =>
      assert_eq(decl.visibility, @ast.Visibility::PublicAll)
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Match(match_stmt) => {
          match match_stmt.arms[0].pattern.kind {
            @ast.PatternKind::As(inner, alias) => {
              assert_eq(inner.kind, @ast.PatternKind::Var("圆形"))
              assert_eq(alias, "条目")
            }
            _ => assert_true(false)
          }
          match match_stmt.arms[1].pattern.kind {
            @ast.PatternKind::As(inner, alias) => {
              assert_eq(inner.kind, @ast.PatternKind::Wildcard)
              assert_eq(alias, "其他")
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
        @ast.StmtKind::Match(match_stmt) =>
          match match_stmt.arms[0].pattern.kind {
            @ast.PatternKind::Record(fields, _) => {
              assert_eq(fields.length(), 2)
              assert_eq(fields[0].name, "姓名")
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
        @ast.StmtKind::Match(match_stmt) => {
          match match_stmt.arms[0].pattern.kind {
            @ast.PatternKind::Literal(@ast.Literal::Unit) => ()
            _ => assert_true(false)
          }
          match match_stmt.arms[1].pattern.kind {
            @ast.PatternKind::Literal(@ast.Literal::Int(value)) =>
              assert_eq(value, -1)
            _ => assert_true(false)
          }
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "清理语句、可选成败字面量与切片非法结构诊断" {
  match supplement_parse_error("离开时，返回空。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(supplement_contains(diag.message, "清理语句"))
    }
    None => assert_true(false)
  }
  match supplement_parse_error("离开时，跳出。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(supplement_contains(diag.message, "清理语句"))
    }
    None => assert_true(false)
  }
  match supplement_parse_error("甲为可选：有值、名字为三。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(supplement_contains(diag.message, "值为"))
    }
    None => assert_true(false)
  }
  match supplement_parse_error("甲为成败：可能、值为三。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(supplement_contains(diag.message, "成功"))
    }
    None => assert_true(false)
  }
  match supplement_parse_error("甲为成败：成功、原因为“说明”。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(supplement_contains(diag.message, "值"))
    }
    None => assert_true(false)
  }
  match supplement_parse_error("表值（表）为表：一、二。\n甲（表）为表值的第零项到第一项。") {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_true(supplement_contains(diag.message, "正整数"))
    }
    None => assert_true(false)
  }
}
