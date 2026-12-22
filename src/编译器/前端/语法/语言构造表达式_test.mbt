test "表达式优先级、一元、比较、位运算与类型转换" {
  let source =
    "平方函数接受甲（数值），返回甲乘甲。\n" +
    "甲（整数）为七。\n" +
    "乙（整数）为甲加二乘三减一。\n" +
    "丙（真伪）为甲大于乙且乙大于零或假。\n" +
    "丁（整数）为甲按位与三按位或四按位异或五。\n" +
    "戊（整数）为甲左移一右移一。\n" +
    "己（整数）为甲除以二的余数。\n" +
    "庚（整数）为甲的二次方。\n" +
    "辛（整数）为五的平方。\n" +
    "壬（整数）为甲取反。\n" +
    "癸（真伪）为甲不成立。\n" +
    "负数（整数）为负五。\n" +
    "倒数（整数）为甲的相反数。\n" +
    "比较结果（真伪）为甲不大于乙。\n" +
    "类型结果（文本）为“值”是文本。\n" +
    "地址值（地址）为甲的长整数转地址。\n" +
    "长整数值（长整数）为地址值的地址转长整数。\n" +
    "形式值（整数）为甲的长整数形式。\n" +
    "位模式值（整数）为甲的长整数位模式。\n"
  let pkg = sun_parse_ok("表达式.sun", source)
  assert_eq(pkg.items.length(), 19)
  match pkg.items[2].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Binary(binary) => {
              assert_eq(binary.op, @ast.BinaryOp::Sub)
              match binary.right.kind {
                @ast.ExprKind::Literal(@ast.Literal::Int(one)) =>
                  assert_eq(one, 1)
                _ => assert_true(false)
              }
              match binary.left.kind {
                @ast.ExprKind::Binary(inner) =>
                  assert_eq(inner.op, @ast.BinaryOp::Add)
                _ => assert_true(false)
              }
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
            @ast.ExprKind::Binary(binary) => {
              assert_eq(binary.op, @ast.BinaryOp::BitOr)
              match binary.left.kind {
                @ast.ExprKind::Binary(inner) =>
                  assert_eq(inner.op, @ast.BinaryOp::BitAnd)
                _ => assert_true(false)
              }
              match binary.right.kind {
                @ast.ExprKind::Binary(inner) =>
                  assert_eq(inner.op, @ast.BinaryOp::BitXor)
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Binary(binary) =>
              assert_eq(binary.op, @ast.BinaryOp::Mod)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Binary(binary) => {
              assert_eq(binary.op, @ast.BinaryOp::Mul)
              match binary.left.kind {
                @ast.ExprKind::Var(name) => assert_eq(name, "甲")
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[8].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Patient)
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[9].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Unary(unary) =>
              assert_eq(unary.op, @ast.UnaryOp::BitNot)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Unary(unary) =>
              assert_eq(unary.op, @ast.UnaryOp::Neg)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[15].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Conversion(conversion) => {
              assert_eq(conversion.type_name, "地址")
              assert_eq(conversion.bit_pattern, false)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[18].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Conversion(conversion) => {
              assert_eq(conversion.type_name, "长整数")
              assert_eq(conversion.bit_pattern, true)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "字面量、容器、字段、索引与可选成败值" {
  let source =
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "人员对象为人员：姓名为“张三”、年龄为十八。\n" +
    "记录值（人员）为记录：［姓名为“李四”、年龄为二十］。\n" +
    "人员对象的姓名变为“王五”。\n" +
    "表值（表）为表：一、二、三。\n" +
    "空表（表）为表：。\n" +
    "元组值（元组（整数、文本））为元组：一、“甲”。\n" +
    "映射值（映射）为映射：［“语文”为九十、“数学”为九十五］。\n" +
    "映射值的“语文”变为九十一。\n" +
    "成绩（整数）为映射值的“数学”。\n" +
    "表值的第一项变为“首”。\n" +
    "首项（文本）为表值的第一项。\n" +
    "形状值（形状）为形状：圆形、半径为三。\n" +
    "枚举名（文本）为形状值的枚举名。\n" +
    "半径值（整数）为形状值的半径。\n" +
    "可选值（可选（整数））为可选：有值、值为三。\n" +
    "空可选（可选（整数））为可选：无值。\n" +
    "成败值（成败（整数、文本））为成败：成功、值为三。\n" +
    "失败值（成败（整数、文本））为成败：失败、原因为“错误消息”。\n" +
    "文本值（文本）为“你好，世界！”。\n" +
    "单引号文本（文本）为‘单引号’。\n" +
    "转义文本（文本）为“行\\n列”。\n" +
    "字符值（字符）为字符‘甲’。\n" +
    "布尔值（真伪）为真。\n" +
    "布尔假（真伪）为假。\n" +
    "空值（空）为空。\n" +
    "整数文本（文本）为“合计为［合计］”。\n" +
    "表值末尾追加四。\n"
  let pkg = sun_parse_ok("数据.sun", source)
  assert_eq(pkg.items.length(), 29)
  match pkg.items[2].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::StructLiteral(lit) => {
              assert_eq(lit.type_name, Some("人员"))
              assert_eq(lit.fields.length(), 2)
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
            @ast.ExprKind::StructLiteral(lit) =>
              assert_eq(lit.type_name, None)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::ArrayLiteral(array) =>
              assert_eq(array.elements.length(), 3)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::ArrayLiteral(array) =>
              assert_eq(array.elements.length(), 0)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Tuple(items) => assert_eq(items.length(), 2)
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[8].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::MapLiteral(map) => {
              assert_eq(map.entries.length(), 2)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[9].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Assign(assign) => {
          assert_eq(assign.op, @ast.AssignOp::Assign)
          match assign.target.kind {
            @ast.ExprKind::Index(_) => ()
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
        @ast.StmtKind::Assign(assign) =>
          match assign.target.kind {
            @ast.ExprKind::Index(index) =>
              match index.index.kind {
                @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
                  assert_eq(value, 0)
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[13].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::EnumLiteral(lit) => {
              assert_eq(lit.constructor, "圆形")
              assert_eq(lit.fields.length(), 1)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[14].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Member(member_expr) =>
              assert_eq(member_expr.member_name, "枚举名")
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[15].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Member(member_expr) =>
              assert_eq(member_expr.member_name, "半径")
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[16].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.callee.kind, @ast.ExprKind::Var("Some"))
              assert_eq(call.args.length(), 1)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[17].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) =>
              assert_eq(call.callee.kind, @ast.ExprKind::Var("None"))
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[18].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) =>
              assert_eq(call.callee.kind, @ast.ExprKind::Var("Ok"))
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[19].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) =>
              assert_eq(call.callee.kind, @ast.ExprKind::Var("Err"))
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[22].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Literal(@ast.Literal::String(text)) =>
              assert_eq(text, "行\n列")
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[23].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Literal(@ast.Literal::Char(ch)) =>
              assert_eq(ch, '甲')
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[27].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::StringInterp(interp) => {
              assert_eq(interp.parts.length(), 2)
              match interp.parts[1] {
                @ast.StringPart::Expr(inner) =>
                  match inner.kind {
                    @ast.ExprKind::Var(name) => assert_eq(name, "合计")
                    _ => assert_true(false)
                  }
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[28].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Append(append) => assert_eq(append.value.kind, @ast.ExprKind::Literal(@ast.Literal::Int(4)))
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}
