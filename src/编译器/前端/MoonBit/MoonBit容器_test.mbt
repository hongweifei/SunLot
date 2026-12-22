test "MoonBit 容器、字符串插值、映射与表达式节点转换" {
  let source =
    "struct Point {\n" +
    "  x : Int\n" +
    "  mut y : Int\n" +
    "}\n" +
    "fn containers() -> Int {\n" +
    "  let text = \"合计为\\{1 + 2}。\"\n" +
    "  let array = [1, 2, 3]\n" +
    "  array[0] = 5\n" +
    "  let point : Point = Point::{ x: 1, y: 2 }\n" +
    "  let updated = { ..point, x: 3 }\n" +
    "  point.y = 4\n" +
    "  let field = point.x\n" +
    "  let chosen = match field {\n" +
    "    0 => 1\n" +
    "    _ => 2\n" +
    "  }\n" +
    "  let is_number = field is Int\n" +
    "  let mut total = 0\n" +
    "  for item in array {\n" +
    "    total = total + item\n" +
    "  }\n" +
    "  let values : Map[String, Int] = { \"a\": 1, \"b\": 2 }\n" +
    "  total + chosen\n" +
    "}\n" +
    "fn maybe(value : Int) -> Int raise {\n" +
    "  let checked = try! value\n" +
    "  checked\n" +
    "}\n" +
    "fn main {\n" +
    "  ignore(containers())\n" +
    "}\n" +
    "fn init {\n" +
    "  ignore(1)\n" +
    "}\n"
  let pkg = mbt_parse_ok("容器.mbt", source)
  assert_eq(pkg.items.length(), 5)
  let mut saw_main = false
  let mut saw_init = false
  for item in pkg.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => {
        if decl.kind == @ast.FunctionKind::Main {
          saw_main = true
        }
        if decl.kind == @ast.FunctionKind::Init {
          saw_init = true
        }
      }
      _ => ()
    }
  }
  assert_eq(saw_main, true)
  assert_eq(saw_init, true)
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          match body.stmts[0].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::StringInterp(interp) => {
                      assert_eq(interp.parts.length(), 3)
                      match interp.parts[1] {
                        @ast.StringPart::Expr(inner) =>
                          match inner.kind {
                            @ast.ExprKind::Binary(binary) =>
                              assert_eq(binary.op, @ast.BinaryOp::Add)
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
          match body.stmts[1].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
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
          match body.stmts[2].kind {
            @ast.StmtKind::Assign(assign) =>
              match assign.target.kind {
                @ast.ExprKind::Index(_) => ()
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[3].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::StructLiteral(lit) =>
                      assert_eq(lit.fields.length(), 2)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[4].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::StructLiteral(lit) =>
                      assert_eq(lit.spread is Some(_), true)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[5].kind {
            @ast.StmtKind::Assign(assign) =>
              match assign.target.kind {
                @ast.ExprKind::Member(member_expr) =>
                  assert_eq(member_expr.member_name, "y")
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[6].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Member(member_expr) =>
                      assert_eq(member_expr.member_name, "x")
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[7].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::MatchExpr(match_expr) =>
                      assert_eq(match_expr.arms.length(), 2)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[8].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::IsExpr(_) => ()
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          let mut saw_for_in = false
          for stmt in body.stmts {
            match stmt.kind {
              @ast.StmtKind::Loop(loop_stmt) =>
                match loop_stmt.kind {
                  @ast.LoopStmtKind::ForIn(_, _, _) => saw_for_in = true
                  _ => ()
                }
              @ast.StmtKind::VarDecl(decl_value) => {
                if decl_value.name == "values" {
                  match decl_value.value {
                    Some(value) =>
                      match value.kind {
                        @ast.ExprKind::MapLiteral(map_lit) =>
                          assert_eq(map_lit.entries.length(), 2)
                        _ => assert_true(false)
                      }
                    None => assert_true(false)
                  }
                }
              }
              _ => ()
            }
          }
          assert_eq(saw_for_in, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          match body.stmts[0].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Propagate(_) => ()
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}
