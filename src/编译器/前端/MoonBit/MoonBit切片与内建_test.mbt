///|
test "MoonBit 切片表达式、定长数组与向量内建类型转换" {
  let source =
    "fn main {\n" +
    "  let values = [1, 2, 3, 4]\n" +
    "  let left = values[:2]\n" +
    "  let mid = values[1:3]\n" +
    "  let right = values[2:]\n" +
    "  let whole = values[:]\n" +
    "  let fixed : FixedArray[Int32] = FixedArray::make(3, 1)\n" +
    "  let vector : V128 = V128::splat(0)\n" +
    "  let view : ArrayView[Int32] = values\n" +
    "  let mutable_view : ArrayViewMut[Int32] = values\n" +
    "  let typed_fixed = FixedArray::make[Int32](3, 1)\n" +
    "  panic()\n" +
    "}\n"
  let pkg = mbt_parse_ok("切片与内建.mbt", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => match decl.body {
      Some(body) => {
        assert_eq(body.stmts.length(), 10)
        match body.stmts[1].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::Slice(slice) => {
                    assert_eq(slice.object.kind, @ast.ExprKind::Var("values"))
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
        match body.stmts[2].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::Slice(slice) => {
                    assert_eq(slice.start_index is Some(_), true)
                    assert_eq(slice.end_index is Some(_), true)
                  }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          _ => assert_true(false)
        }
        match body.stmts[3].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::Slice(slice) => {
                    assert_eq(slice.start_index is Some(_), true)
                    assert_eq(slice.end_index is None, true)
                  }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          _ => assert_true(false)
        }
        match body.stmts[4].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.value {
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
        match body.stmts[5].kind {
          @ast.StmtKind::VarDecl(variable) => {
            assert_eq(variable.name, "fixed")
            match variable.type_expr {
              Some(ty) =>
                match ty.kind {
                  @ast.TypeKind::Named(name, alias, args) => {
                    assert_eq(name, "FixedArray")
                    assert_eq(alias, None)
                    assert_eq(args.length(), 1)
                  }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::Call(call) =>
                    match call.callee.kind {
                      @ast.ExprKind::Member(member) => {
                        assert_eq(
                          member.object.kind,
                          @ast.ExprKind::Var("FixedArray"),
                        )
                        assert_eq(member.member_name, "make")
                      }
                      _ => assert_true(false)
                    }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          }
          _ => assert_true(false)
        }
        match body.stmts[6].kind {
          @ast.StmtKind::VarDecl(variable) => {
            assert_eq(variable.name, "vector")
            match variable.type_expr {
              Some(ty) =>
                match ty.kind {
                  @ast.TypeKind::Named(name, alias, args) => {
                    assert_eq(name, "V128")
                    assert_eq(alias, None)
                    assert_eq(args.length(), 0)
                  }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::Call(call) =>
                    match call.callee.kind {
                      @ast.ExprKind::Member(member) => {
                        assert_eq(
                          member.object.kind,
                          @ast.ExprKind::Var("V128"),
                        )
                        assert_eq(member.member_name, "splat")
                      }
                      _ => assert_true(false)
                    }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          }
          _ => assert_true(false)
        }
        match body.stmts[7].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.type_expr {
              Some(ty) =>
                match ty.kind {
                  @ast.TypeKind::Named(name, alias, args) => {
                    assert_eq(name, "ArrayView")
                    assert_eq(alias, None)
                    assert_eq(args.length(), 1)
                  }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          _ => assert_true(false)
        }
        match body.stmts[8].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.type_expr {
              Some(ty) =>
                match ty.kind {
                  @ast.TypeKind::Named(name, alias, args) => {
                    assert_eq(name, "ArrayViewMut")
                    assert_eq(alias, None)
                    assert_eq(args.length(), 1)
                  }
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          _ => assert_true(false)
        }
        match body.stmts[9].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::Call(call) => {
                    assert_eq(call.type_args.length(), 1)
                    match call.type_args[0].kind {
                      @ast.TypeKind::Named(name, alias, args) => {
                        assert_eq(name, "Int32")
                        assert_eq(alias, None)
                        assert_eq(args.length(), 0)
                      }
                      _ => assert_true(false)
                    }
                    match call.callee.kind {
                      @ast.ExprKind::Member(member) => {
                        assert_eq(
                          member.object.kind,
                          @ast.ExprKind::Var("FixedArray"),
                        )
                        assert_eq(member.member_name, "make")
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
        match body.tail {
          Some(tail) =>
            match tail.kind {
              @ast.ExprKind::Call(call) => {
                assert_eq(call.callee.kind, @ast.ExprKind::Var("panic"))
                assert_eq(call.args.length(), 0)
              }
              _ => assert_true(false)
            }
          None => assert_true(false)
        }
      }
      None => assert_true(false)
    }
    _ => assert_true(false)
  }
}

///|
test "MoonBit 特质自身类型映射为 SelfType" {
  let source =
    "trait TShow {\n" +
    "  show(self : Self) -> String\n" +
    "}\n"
  let pkg = mbt_parse_ok("特质自身类型.mbt", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Trait(decl) =>
      match decl.methods[0].params[0].type_expr {
        Some(ty) =>
          assert_eq(ty.kind, @ast.TypeKind::SelfType)
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}
