test "MoonBit 测试声明与过滤选项转换" {
  let source =
    "test \"加法交换律\" {\n" +
    "  let a = 1 + 2\n" +
    "  assert_true(a == 3)\n" +
    "}\n" +
    "test \"忽略示例\" (skip) {\n" +
    "  ignore(1)\n" +
    "}\n" +
    "test \"除零处理\" (fail) {\n" +
    "  raise Failure(\"zero\")\n" +
    "}\n"
  let pkg = mbt_parse_ok("测试.mbt", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[0].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "加法交换律")
      assert_eq(decl.filter.ignored, false)
      assert_eq(decl.filter.expects_failure, false)
      assert_eq(decl.meta.lang, @ast.SourceLang::MoonBit)
      assert_eq(decl.body.stmts.length() + 1 <= 3, true)
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "忽略示例")
      assert_eq(decl.filter.ignored, true)
      assert_eq(decl.filter.expects_failure, false)
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "除零处理")
      assert_eq(decl.filter.ignored, false)
      assert_eq(decl.filter.expects_failure, true)
    }
    _ => assert_true(false)
  }
}
test "MoonBit 顶层表达式、标量字面量与函数类型转换" {
  let source =
    "fn apply(f : (Int) -> Int, x : Int) -> Int {\n" +
    "  f(x)\n" +
    "}\n" +
    "let text = \"文本\"\n" +
    "let flag = true\n" +
    "let number = 1.5\n" +
    "let letter = '甲'\n" +
    "let unit_value = ()\n"
  let pkg = mbt_parse_ok("标量.mbt", source)
  assert_eq(pkg.items.length(), 6)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.params.length(), 2)
      match decl.params[0].type_expr {
        Some(ty) =>
          match ty.kind {
            @ast.TypeKind::Function(params, ret, _) => {
              assert_eq(params.length(), 1)
              assert_eq(ret is Some(_), true)
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
      match decl.params[1].type_expr {
        Some(ty) =>
          match ty.kind {
            @ast.TypeKind::Named(name, _, _) => assert_eq(name, "Int")
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Literal(@ast.Literal::String(text)) =>
              assert_eq(text, "文本")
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
            @ast.ExprKind::Literal(@ast.Literal::Bool(flag)) =>
              assert_eq(flag, true)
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
            @ast.ExprKind::Literal(@ast.Literal::Float(number)) =>
              assert_eq(number > 1.0, true)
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
            @ast.ExprKind::Literal(@ast.Literal::Char(letter)) =>
              assert_eq(letter, '甲')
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
            @ast.ExprKind::Literal(@ast.Literal::Unit) => ()
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "MoonBit 语法诊断转换" {
  match mbt_parse_error("fn broken( {\n") {
    Some(diag) => {
      assert_eq(diag.file, "错误用例.mbt")
      assert_eq(diag.code, @pub.SL_SYNTAX)
      assert_eq(diag.stage, @pub.Stage::Syntax)
      assert_eq(diag.pos.line >= 1, true)
      assert_eq(diag.message.length() > 0, true)
      assert_eq(diag.message.to_array()[diag.message.to_array().length() - 1], '。')
    }
    None => assert_true(false)
  }
}
test "空花括号在块上下文为空块，在表达式上下文保留空映射字面量" {
  let source =
    "fn main {\n" +
    "  let 值 : Int? = Some(1)\n" +
    "  match 值 {\n" +
    "    Some(项) => { println(项) }\n" +
    "    None => { }\n" +
    "  }\n" +
    "}\n" +
    "fn 空映射() -> Map[Int, Int] {\n" +
    "  let 结果 : Map[Int, Int] = {}\n" +
    "  结果\n" +
    "}\n"
  let pkg = mbt_parse_ok("空花括号.mbt", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          let mut saw_empty_arm = false
          match body.tail {
            Some(tail) =>
              match tail.kind {
                @ast.ExprKind::MatchExpr(match_expr) =>
                  for arm in match_expr.arms {
                    match arm.body.kind {
                      @ast.ExprKind::BlockExpr(block) =>
                        if block.stmts.length() == 0 && block.tail is None {
                          saw_empty_arm = true
                        }
                      _ => ()
                    }
                  }
                _ => ()
              }
            None => ()
          }
          assert_eq(saw_empty_arm, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => match body.stmts[0].kind {
          @ast.StmtKind::VarDecl(variable) =>
            match variable.value {
              Some(value) =>
                match value.kind {
                  @ast.ExprKind::MapLiteral(map_lit) =>
                    assert_eq(map_lit.entries.length(), 0)
                  _ => assert_true(false)
                }
              None => assert_true(false)
            }
          _ => assert_true(false)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "MoonBit 标签、默认与可选参数转换" {
  let source =
    "fn merge(x : Int32, y~ : Int32, z? : Int32, w~ : Int32 = 5) -> Int32 {\n" +
    "  x + y\n" +
    "}\n" +
    "fn main {\n" +
    "  println(merge(1, y=2, z=3, w=4))\n" +
    "}\n"
  let pkg = mbt_parse_ok("标签参数.mbt", source)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.params.length(), 4)
      assert_eq(decl.params[1].kind, @ast.ParamKind::Labelled)
      assert_eq(decl.params[1].label, Some("y"))
      assert_eq(decl.params[2].kind, @ast.ParamKind::Optional)
      assert_eq(decl.params[2].label, Some("z"))
      match decl.params[2].type_expr {
        Some(ty) =>
          match ty.kind {
            @ast.TypeKind::Option(_) => ()
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
      assert_eq(decl.params[3].kind, @ast.ParamKind::Default)
      assert_eq(decl.params[3].default_value is Some(_), true)
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) =>
          match body.stmts[0].kind {
            @ast.StmtKind::Display(values) =>
              match values[0].kind {
                @ast.ExprKind::Call(call) => {
                  assert_eq(call.args.length(), 4)
                  assert_eq(call.arg_labels.length(), 4)
                  assert_eq(call.arg_labels[1], Some("y"))
                  assert_eq(call.arg_labels[2], Some("z"))
                  assert_eq(call.arg_labels[3], Some("w"))
                }
                _ => assert_true(false)
              }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "MoonBit 大整数字面量与位串构造子模式转换" {
  let source =
    "fn read(x : BytesView) -> Bool {\n" +
    "  x is [u64be(word), ..]\n" +
    "}\n" +
    "fn big() -> BigInt {\n" +
    "  12345678901234567890N\n" +
    "}\n"
  let pkg = mbt_parse_ok("大整数与位串.mbt", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => match decl.body {
      Some(body) => match body.tail {
        Some(expr) => match expr.kind {
          @ast.ExprKind::IsExpr(is_expr) => match is_expr.pattern.kind {
            @ast.PatternKind::ArrayRest(before, after, binder) => {
              assert_eq(before.length(), 1)
              assert_eq(after.length(), 0)
              assert_eq(binder is None, true)
              match before[0].kind {
                @ast.PatternKind::BitString(name, inner) => {
                  assert_eq(name, "u64be")
                  match inner.kind {
                    @ast.PatternKind::Var(bound) =>
                      assert_eq(bound, "word")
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
        None => assert_true(false)
      }
      None => assert_true(false)
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) => match decl.body {
      Some(body) => match body.tail {
        Some(expr) => match expr.kind {
          @ast.ExprKind::Literal(@ast.Literal::BigInt(text)) =>
            assert_eq(text, "12345678901234567890")
          _ => assert_true(false)
        }
        None => assert_true(false)
      }
      None => assert_true(false)
    }
    _ => assert_true(false)
  }
}

test "外部源码包跳过测试体中的未支持节点" {
  let source =
    "test \"内部\" {\n" +
    "  match value { Foo::_ => () }\n" +
    "}\n" +
    "fn answer() -> Int32 {\n" +
    "  42\n" +
    "}\n"
  let pkg = try {
    parse_mbt("外部.mbt", source, include_tests=false)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => assert_eq(decl.name, "answer")
    _ => assert_true(false)
  }
  let error = try {
    ignore(parse_mbt("项目.mbt", source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  assert_true(error is Some(_))
}

test "MoonBit 内建原语属性进入函数声明" {
  let source =
    "#intrinsic(\"%array.length\")\n" +
    "pub fn[T] Array::length(self : Array[T]) -> Int32 {\n" +
    "  self.len\n" +
    "}\n" +
    "#intrinsic(\"%string.unsafe_from_uint16_fixedarray\")\n" +
    "fn 取文本(buffer : FixedArray[UInt16]) -> String = \"%string.unsafe_from_uint16_fixedarray\"\n" +
    "fn 普通函数() -> Int32 {\n" +
    "  1\n" +
    "}\n"
  let pkg = mbt_parse_ok("内建.mbt", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[0].kind {
    @ast.TopItemKind::Impl(实现) => {
      assert_eq(实现.methods.length(), 1)
      assert_eq(实现.methods[0].name, "length")
      assert_eq(实现.methods[0].intrinsic, Some("%array.length"))
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "取文本")
      assert_eq(decl.intrinsic, Some("%string.unsafe_from_uint16_fixedarray"))
      assert_eq(decl.kind, @ast.FunctionKind::Extern)
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "普通函数")
      assert_eq(decl.intrinsic, None)
    }
    _ => assert_true(false)
  }
}

test "节点密集源文件的解析只构建一次行表" {
  let mut source = ""
  for index in 0..<200 {
    source = source + "fn 函数" + index.to_string() + "() -> Int {\n  " +
      index.to_string() + "\n}\n"
  }
  let before = line_index_build_count()
  let pkg = mbt_parse_ok("密集.mbt", source)
  assert_eq(pkg.items.length(), 200)
  assert_eq(line_index_build_count() - before, 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.meta.span.start.line, 1)
      assert_eq(decl.meta.span.start.column, 1)
    }
    _ => assert_true(false)
  }
  match pkg.items[199].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.meta.span.start.line, 598)
      assert_eq(decl.meta.span.start.column, 1)
    }
    _ => assert_true(false)
  }
}
