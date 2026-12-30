///|
fn mbt_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_mbt(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn mbt_parse_error(source : String) -> @pub.Diagnostic? {
  try {
    ignore(parse_mbt("错误用例.mbt", source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
}

test "MoonBit 函数、字面量、运算符调用与闭包转换" {
  let source =
    "///| 注释\n" +
    "fn add(a : Int, b : Int) -> Int {\n" +
    "  let total = a + b * 2 - 1\n" +
    "  let flag = total >= 3 && !(a == 0) || false\n" +
    "  let negative = -a\n" +
    "  let bits = (1 << 2) | 3 & 4 ^ 5\n" +
    "  let tuple_value = (1, \"二\")\n" +
    "  let array_value = [1, 2, 3]\n" +
    "  let first = array_value[0]\n" +
    "  let closure = fn(x : Int) { x + total }\n" +
    "  let called = closure(1)\n" +
    "  add(1, 2)\n" +
    "}\n"
  let pkg = mbt_parse_ok("函数.mbt", source)
  assert_eq(pkg.meta.lang, @ast.SourceLang::MoonBit)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "add")
      assert_eq(decl.params.length(), 2)
      assert_eq(decl.return_type is Some(_), true)
      match decl.body {
        Some(body) => {
          assert_eq(body.stmts.length(), 9)
          match body.tail {
            Some(tail_expr) =>
              match tail_expr.kind {
                @ast.ExprKind::Call(call) =>
                  assert_eq(call.callee.kind, @ast.ExprKind::Var("add"))
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
          match body.stmts[1].kind {
            @ast.StmtKind::VarDecl(variable) => {
              assert_eq(variable.name, "flag")
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Binary(binary) =>
                      assert_eq(binary.op, @ast.BinaryOp::Or)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
          match body.stmts[4].kind {
            @ast.StmtKind::VarDecl(variable) => {
              assert_eq(variable.name, "tuple_value")
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Tuple(items) =>
                      assert_eq(items.length(), 2)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
          match body.stmts[6].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Index(index) =>
                      assert_eq(index.index.kind, @ast.ExprKind::Literal(@ast.Literal::Int(0)))
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[7].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Closure(closure) =>
                      assert_eq(closure.params.length(), 1)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
        }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
}
test "MoonBit 结构体、枚举、错误类型、别名、常量、特质与实现转换" {
  let source =
    "import {\n" +
    "  \"moonbitlang/core/string\",\n" +
    "}\n" +
    "struct Point {\n" +
    "  x : Int\n" +
    "  mut y : Int\n" +
    "}\n" +
    "enum Shape {\n" +
    "  Circle(Double)\n" +
    "  Rect(Double, Double)\n" +
    "  Empty\n" +
    "}\n" +
    "type Alias = Int\n" +
    "const Limit : Int = 10\n" +
    "suberror CalcError {\n" +
    "  DivZero(String)\n" +
    "  Overflow\n" +
    "}\n" +
    "trait Named {\n" +
    "  fn name(Self) -> String\n" +
    "}\n" +
    "impl Named for Point with fn name(self) {\n" +
    "  \"point\"\n" +
    "}\n" +
    "extern \"C\" fn putchar(ch : Int) -> Int = \"putchar\"\n" +
    "let origin : Point = Point::{ x: 0, y: 0 }\n"
  let pkg = mbt_parse_ok("声明.mbt", source)
  assert_eq(pkg.items.length() >= 8, true)
  let mut saw_struct = false
  let mut saw_enum = false
  let mut saw_error = false
  let mut saw_alias = false
  let mut saw_const = false
  let mut saw_trait = false
  let mut saw_impl = false
  let mut saw_extern = false
  let mut saw_import = false
  let mut saw_var = false
  for item in pkg.items {
    match item.kind {
      @ast.TopItemKind::Struct(decl) => {
        saw_struct = true
        assert_eq(decl.name, "Point")
        assert_eq(decl.fields.length(), 2)
      }
      @ast.TopItemKind::Enum(decl) => {
        saw_enum = true
        assert_eq(decl.name, "Shape")
        assert_eq(decl.variants.length(), 3)
        match decl.variants[0].payload {
          @ast.EnumPayload::Tuple(types) => assert_eq(types.length(), 1)
          _ => assert_true(false)
        }
        match decl.variants[2].payload {
          @ast.EnumPayload::Unit => ()
          _ => assert_true(false)
        }
      }
      @ast.TopItemKind::ErrorType(decl) => {
        saw_error = true
        assert_eq(decl.name, "CalcError")
        assert_eq(decl.is_error, true)
      }
      @ast.TopItemKind::TypeAlias(decl) => {
        saw_alias = true
        assert_eq(decl.name, "Alias")
      }
      @ast.TopItemKind::ConstDecl(decl) => {
        saw_const = true
        assert_eq(decl.name, "Limit")
      }
      @ast.TopItemKind::Trait(decl) => {
        saw_trait = true
        assert_eq(decl.name, "Named")
        assert_eq(decl.methods.length(), 1)
      }
      @ast.TopItemKind::Impl(decl) => {
        saw_impl = true
        assert_eq(decl.methods.length(), 1)
        assert_eq(decl.methods[0].name, "name")
      }
      @ast.TopItemKind::Function(decl) => {
        if decl.kind == @ast.FunctionKind::Extern {
          saw_extern = true
        }
      }
      @ast.TopItemKind::Import(_) => {
        saw_import = true
      }
      @ast.TopItemKind::VarDecl(decl) => {
        saw_var = true
        assert_eq(decl.name, "origin")
        match decl.value {
          Some(value) =>
            match value.kind {
              @ast.ExprKind::StructLiteral(lit) => {
                assert_eq(lit.type_name, Some("Point"))
                assert_eq(lit.fields.length(), 2)
              }
              _ => assert_true(false)
            }
          None => assert_true(false)
        }
      }
      _ => ()
    }
  }
  assert_eq(saw_struct, true)
  assert_eq(saw_enum, true)
  assert_eq(saw_error, true)
  assert_eq(saw_alias, true)
  assert_eq(saw_const, true)
  assert_eq(saw_trait, true)
  assert_eq(saw_impl, true)
  assert_eq(saw_extern, true)
  assert_eq(saw_import, true)
  assert_eq(saw_var, true)
}
test "MoonBit 控制流、模式与错误捕获转换" {
  let source =
    "fn flow(x : Int) -> Int {\n" +
    "  let mut total = 0\n" +
    "  for i in 0..<x {\n" +
    "    total = total + i\n" +
    "  }\n" +
    "  while total > 10 {\n" +
    "    total = total - 1\n" +
    "  }\n" +
    "  if total == 0 {\n" +
    "    1\n" +
    "  } else {\n" +
    "    total\n" +
    "  }\n" +
    "}\n" +
    "fn maybe_fail(value : Int) -> Int raise {\n" +
    "  if value == 0 {\n" +
    "    raise Failure(\"zero\")\n" +
    "  }\n" +
    "  value\n" +
    "}\n" +
    "fn rescued(value : Int) -> Int {\n" +
    "  try maybe_fail(value) catch {\n" +
    "    Failure(message) => 0\n" +
    "  } noraise {\n" +
    "    result => result\n" +
    "  }\n" +
    "}\n" +
    "fn pick(opt : Int?) -> Int {\n" +
    "  match opt {\n" +
    "    Some(v) => v\n" +
    "    None => 0\n" +
    "  }\n" +
    "}\n" +
    "fn classify(pair : (Int, String)) -> String {\n" +
    "  let (a, b) = pair\n" +
    "  match a {\n" +
    "    0 => b\n" +
    "    1 | 2 => \"small\"\n" +
    "    n => {\n" +
    "      let _ = n\n" +
    "      \"other\"\n" +
    "    }\n" +
    "  }\n" +
    "}\n" +
    "fn with_defer() -> Unit {\n" +
    "  defer ignore(1)\n" +
    "  errdefer ignore(2)\n" +
    "  ignore(3)\n" +
    "}\n"
  let pkg = mbt_parse_ok("控制流.mbt", source)
  assert_eq(pkg.items.length(), 6)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          let mut saw_loop = false
          let mut saw_while = false
          let mut saw_if = false
          for stmt in body.stmts {
            match stmt.kind {
              @ast.StmtKind::Loop(loop_stmt) =>
                match loop_stmt.kind {
                  @ast.LoopStmtKind::ForRange(_, _, _, _, _) => saw_loop = true
                  @ast.LoopStmtKind::While(_, _) => saw_while = true
                  _ => ()
                }
              _ => ()
            }
          }
          match body.tail {
            Some(tail) =>
              match tail.kind {
                @ast.ExprKind::IfExpr(_) => saw_if = true
                _ => ()
              }
            None => ()
          }
          assert_eq(saw_loop, true)
          assert_eq(saw_while, true)
          assert_eq(saw_if, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.effect is Some(_), true)
      match decl.body {
        Some(body) => {
          let mut saw_raise = false
          for stmt in body.stmts {
            match stmt.kind {
              @ast.StmtKind::Raise(_) => saw_raise = true
              @ast.StmtKind::If(if_stmt) =>
                for inner in if_stmt.then_block.stmts {
                  match inner.kind {
                    @ast.StmtKind::Raise(_) => saw_raise = true
                    _ => ()
                  }
                }
              _ => ()
            }
          }
          assert_eq(saw_raise, true)
        }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          let mut saw_try = false
          match body.tail {
            Some(tail) => match tail.kind {
              @ast.ExprKind::TryExpr(try_expr) => {
                saw_try = true
                assert_eq(try_expr.catches.length(), 1)
                match try_expr.catches[0].pattern.kind {
                  @ast.PatternKind::Constructor(name, _, args) => {
                    assert_eq(name, "Failure")
                    assert_eq(args.length(), 1)
                  }
                  _ => assert_true(false)
                }
                assert_eq(try_expr.no_error_expr is Some(_), true)
              }
              _ => ()
            }
            None => ()
          }
          assert_eq(saw_try, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          let mut saw_match = false
          match body.tail {
            Some(tail) =>
              match tail.kind {
                @ast.ExprKind::MatchExpr(match_expr) => {
                  saw_match = true
                  assert_eq(match_expr.arms.length(), 2)
                  match match_expr.arms[0].pattern.kind {
                    @ast.PatternKind::Constructor(name, _, args) => {
                      assert_eq(name, "Some")
                      assert_eq(args.length(), 1)
                    }
                    _ => assert_true(false)
                  }
                  match match_expr.arms[1].pattern.kind {
                    @ast.PatternKind::Constructor(name, _, args) => {
                      assert_eq(name, "None")
                      assert_eq(args.length(), 0)
                    }
                    _ => assert_true(false)
                  }
                }
                _ => ()
              }
            None => ()
          }
          assert_eq(saw_match, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          match body.stmts[0].kind {
            @ast.StmtKind::VarDecl(decl_value) =>
              match decl_value.pattern {
                Some(pattern) =>
                  match pattern.kind {
                    @ast.PatternKind::Tuple(items) =>
                      assert_eq(items.length(), 2)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          let mut saw_match = false
          match body.tail {
            Some(tail) =>
              match tail.kind {
                @ast.ExprKind::MatchExpr(match_expr) => {
                  saw_match = true
                  assert_eq(match_expr.arms.length(), 3)
                  match match_expr.arms[0].pattern.kind {
                    @ast.PatternKind::Literal(@ast.Literal::Int(value)) =>
                      assert_eq(value, 0)
                    _ => assert_true(false)
                  }
                  match match_expr.arms[1].pattern.kind {
                    @ast.PatternKind::Or(_, _) => ()
                    _ => assert_true(false)
                  }
                  match match_expr.arms[2].pattern.kind {
                    @ast.PatternKind::Var(name) => assert_eq(name, "n")
                    _ => assert_true(false)
                  }
                }
                _ => ()
              }
            None => ()
          }
          assert_eq(saw_match, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          let mut saw_defer = false
          let mut saw_errdefer = false
          for stmt in body.stmts {
            match stmt.kind {
              @ast.StmtKind::Cleanup(cleanup) =>
                match cleanup.kind {
                  @ast.CleanupKind::Defer => saw_defer = true
                  @ast.CleanupKind::ErrDefer => saw_errdefer = true
                  _ => ()
                }
              _ => ()
            }
          }
          assert_eq(saw_defer, true)
          assert_eq(saw_errdefer, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}

test "MoonBit 内建标量类型静态方法转换为内建函数名" {
  let source =
    "fn absolute(x : Int32) -> Int32 {\n" +
    "  Int32::abs(x)\n" +
    "}\n"
  let pkg = mbt_parse_ok("内建静态方法.mbt", source)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) =>
          match body.tail {
            Some(tail_expr) =>
              match tail_expr.kind {
                @ast.ExprKind::Call(call) =>
                  assert_eq(call.callee.kind, @ast.ExprKind::Var("Int32::abs"))
                _ => abort("静态方法调用未转换为调用表达式")
              }
            None => abort("缺少函数体尾表达式")
          }
        None => abort("缺少函数体")
      }
    _ => abort("缺少函数声明")
  }
}

test "MoonBit 元组结构体、关联函数、extend 与模板写入转换" {
  let source =
    "struct Pair(Int32, Int32)\n" +
    "pub fn Pair::sum(self : Pair) -> Int32 { self.0 + self.1 }\n" +
    "pub extend Pair with Show::{output}\n" +
    "fn log_value(x : Int32) -> Unit {\n" +
    "  let logger = x\n" +
    "  logger <+ \"值\"\n" +
    "}\n"
  let pkg = mbt_parse_ok("扩展构造.mbt", source)
  assert_eq(pkg.items.length(), 3)
  match pkg.items[0].kind {
    @ast.TopItemKind::Struct(decl) => {
      assert_eq(decl.name, "Pair")
      assert_eq(decl.fields.length(), 2)
      assert_eq(decl.fields[0].name, "0")
      assert_eq(decl.fields[1].name, "1")
    }
    _ => abort("元组结构体未转换为记录声明")
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Impl(impl_decl) => {
      assert_eq(impl_decl.trait_type is None, true)
      assert_eq(impl_decl.methods.length(), 1)
      assert_eq(impl_decl.methods[0].name, "sum")
    }
    _ => abort("关联函数未转换为固有实现方法")
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) =>
          match body.tail {
            Some(tail) =>
              match tail.kind {
                @ast.ExprKind::StringInterp(interp) => {
                  match interp.receiver {
                    Some(receiver) =>
                      match receiver.kind {
                        @ast.ExprKind::Var(name) =>
                          assert_eq(name, "logger")
                        _ => abort("模板写入接收者应为变量")
                      }
                    None => abort("模板写入缺少接收者")
                  }
                  assert_eq(interp.parts.length(), 1)
                  match interp.parts[0] {
                    @ast.StringPart::Text(text) =>
                      assert_eq(text, "值")
                    _ => abort("模板写入文本片段丢失")
                  }
                }
                _ => abort("模板写入未转换为插值表达式")
              }
            None => abort("缺少模板写入尾表达式")
          }
        None => abort("缺少函数体")
      }
    _ => abort("缺少函数声明")
  }
}

test "MoonBit 词法扫描、反向范围、索引遍历与模式守卫转换" {
  let source =
    "fn syntax(n : Int) -> Int {\n" +
    "  let pair = (1, 2)\n" +
    "  let first = pair.0\n" +
    "  let mut total = 0\n" +
    "  for i in n>..0 {\n" +
    "    total += i\n" +
    "  }\n" +
    "  for index, value in [1, 2] {\n" +
    "    total += index + value\n" +
    "  }\n" +
    "  let found = for index, value in [1, 2] {\n" +
    "    if index == 1 { break value }\n" +
    "  } nobreak { 0 }\n" +
    "  let text : StringView = \"0xFF\"\n" +
    "  let parsed = lexmatch text with longest {\n" +
    "    (re\"^0[xX]\", after=rest) => 1\n" +
    "    _ => 0\n" +
    "  }\n" +
    "  let guarded = match total {\n" +
    "    x if x > 0 => 1\n" +
    "    _ => 0\n" +
    "  }\n" +
    "  let code = UInt16('A')\n" +
    "  total + first + found + parsed + guarded + code.to_int()\n" +
    "}\n"
  let pkg = mbt_parse_ok("语法扩展.mbt", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          let mut saw_reverse = false
          let mut saw_indexed_loop = false
          let mut saw_fold_indexed = false
          let mut saw_lexmatch = false
          let mut saw_guard = false
          let mut saw_conversion = false
          let mut saw_tuple_index = false
          for stmt in body.stmts {
            match stmt.kind {
              @ast.StmtKind::Loop(loop_stmt) =>
                match loop_stmt.kind {
                  @ast.LoopStmtKind::ForRange(_, _, _, kind, _) =>
                    if kind == @ast.RangeKind::ReverseExclusive {
                      saw_reverse = true
                    }
                  @ast.LoopStmtKind::ForInPair(_, _, _, _) =>
                    saw_indexed_loop = true
                  _ => ()
                }
              @ast.StmtKind::VarDecl(variable) =>
                match variable.value {
                  Some(value) => match value.kind {
                    @ast.ExprKind::FoldLoop(fold) =>
                      if fold.indexed {
                        saw_fold_indexed = true
                      }
                    @ast.ExprKind::BlockExpr(block) =>
                      match block.tail {
                        Some(tail) => match tail.kind {
                          @ast.ExprKind::FoldLoop(fold) =>
                            if fold.indexed {
                              saw_fold_indexed = true
                            }
                          _ => ()
                        }
                        None => ()
                      }
                    @ast.ExprKind::LexMatch(lm) =>
                      if lm.cases.length() == 2 &&
                        lm.cases[0].after_name == Some("rest") {
                        saw_lexmatch = true
                      }
                    @ast.ExprKind::MatchExpr(me) =>
                      if me.arms.length() > 0 &&
                        me.arms[0].guard_expr is Some(_) {
                        saw_guard = true
                      }
                    @ast.ExprKind::Call(call) => match call.callee.kind {
                      @ast.ExprKind::Var(name) if name == "UInt16" =>
                        saw_conversion = true
                      _ => ()
                    }
                    // `.0` 映射为数字成员访问，`x[i]` 才是下标表达式；
                    // 此处按数字成员名识别元组位置字段访问。
                    @ast.ExprKind::Member(member) =>
                      if member.member_name == "0" {
                        saw_tuple_index = true
                      }
                    _ => ()
                  }
                  None => ()
                }
              _ => ()
            }
          }
          assert_eq(saw_reverse, true)
          assert_eq(saw_indexed_loop, true)
          assert_eq(saw_fold_indexed, true)
          assert_eq(saw_lexmatch, true)
          assert_eq(saw_guard, true)
          assert_eq(saw_conversion, true)
          assert_eq(saw_tuple_index, true)
        }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
}
test "MoonBit 守卫、内建抽象类型与十六进制字面量转换" {
  let source =
    "#builtin\n" +
    "pub type Scalar\n" +
    "pub type Opaque\n" +
    "fn pick(x : Int) -> Int {\n" +
    "  let mask = 0xFFFF\n" +
    "  guard! x >= 0\n" +
    "  guard mask > x else { 0 }\n" +
    "  x\n" +
    "}\n"
  let pkg = mbt_parse_ok("守卫.mbt", source)
  assert_eq(pkg.items.length(), 2)
  match pkg.items[0].kind {
    @ast.TopItemKind::Enum(decl) => {
      assert_eq(decl.name, "Opaque")
      assert_eq(decl.variants.length(), 0)
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "pick")
      match decl.body {
        Some(body) => {
          let mut mask_value = -1
          for stmt in body.stmts {
            match stmt.kind {
              @ast.StmtKind::VarDecl(variable) => if variable.name == "mask" {
                match variable.value {
                  Some(value) => match value.kind {
                    @ast.ExprKind::Literal(@ast.Literal::Int(parsed)) =>
                      mask_value = parsed
                    _ => ()
                  }
                  None => ()
                }
              }
              _ => ()
            }
          }
          assert_eq(mask_value, 65535)
          match body.tail {
            Some(tail_expr) =>
              match tail_expr.kind {
                @ast.ExprKind::IfExpr(_) => ()
                _ => assert_true(false)
              }
            None => assert_true(false)
          }
        }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
}

test "MoonBit 向量静态方法名称作为函数值转换为内建函数名" {
  let source =
    "fn main {\n" +
    "  let make = V128::make\n" +
    "  let splat = V128::splat\n" +
    "}\n"
  let pkg = mbt_parse_ok("向量函数值.mbt", source)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          assert_eq(body.stmts.length(), 2)
          match body.stmts[0].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  assert_eq(value.kind, @ast.ExprKind::Var("V128::make"))
                None => abort("缺少 V128::make 绑定值")
              }
            _ => abort("首条语句应为变量声明")
          }
          match body.stmts[1].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  assert_eq(value.kind, @ast.ExprKind::Var("V128::splat"))
                None => abort("缺少 V128::splat 绑定值")
              }
            _ => abort("第二条语句应为变量声明")
          }
        }
        None => abort("缺少函数体")
      }
    _ => abort("缺少函数声明")
  }
}

test "MoonBit 十六进制浮点与宽整数字面量转换" {
  let source =
    "fn main {\n" +
    "  let h1 = 0x1.8p+1\n" +
    "  let h2 = 0x1.0p-3\n" +
    "  let h3 = 0x3.243F6A8885A308CA8A54\n" +
    "  let h4 = -0x1.9fe368p6\n" +
    "  let w1 : UInt64 = 0xFFFF_FFFF_0000_0000\n" +
    "  let w2 : UInt64 = 18446744073709551615\n" +
    "  let w3 : Int64 = 9223372036854775807L\n" +
    "  let w4 = 0x43500000_00000000\n" +
    "}\n"
  let pkg = mbt_parse_ok("十六进制浮点.mbt", source)
  assert_eq(pkg.items.length(), 1)
  match pkg.items[0].kind {
    @ast.TopItemKind::Function(decl) =>
      match decl.body {
        Some(body) => {
          assert_eq(body.stmts.length(), 8)
          match body.stmts[0].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Literal(@ast.Literal::Float(number)) =>
                      assert_eq(number, 3.0)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[1].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Literal(@ast.Literal::Float(number)) =>
                      assert_eq(number, 0.125)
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
                    @ast.ExprKind::Literal(@ast.Literal::Float(number)) =>
                      assert_true(number > 3.141592653589790 && number < 3.141592653589795)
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
                    @ast.ExprKind::Literal(@ast.Literal::Float(number)) =>
                      assert_true(number < -102.0 && number > -104.0)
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
                    @ast.ExprKind::Literal(@ast.Literal::UInt64(number)) =>
                      assert_eq(number, 0xFFFF_FFFF_0000_0000UL)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[5].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Literal(@ast.Literal::UInt64(number)) =>
                      assert_eq(number, 18446744073709551615UL)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[6].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Literal(@ast.Literal::Int64(number)) =>
                      assert_eq(number, 9223372036854775807L)
                    _ => assert_true(false)
                  }
                None => assert_true(false)
              }
            _ => assert_true(false)
          }
          match body.stmts[7].kind {
            @ast.StmtKind::VarDecl(variable) =>
              match variable.value {
                Some(value) =>
                  match value.kind {
                    @ast.ExprKind::Literal(@ast.Literal::UInt64(number)) =>
                      assert_eq(number, 0x43500000_00000000UL)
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

test "MoonBit 十六进制长整数字面量按位模式解析" {
  let source =
    "const INF : Int64 = 0x7FF0000000000000L\n" +
    "const NEG_INF : Int64 = 0xFFF0000000000000L\n" +
    "const MIN_BITS : Int64 = 0x8000000000000000L\n" +
    "const MAX_BITS : Int64 = 0x7FFFFFFFFFFFFFFFL\n" +
    "const MAX_FINITE : Int64 = 0x7FEFFFFFFFFFFFFFL\n" +
    "const MIN_FINITE : Int64 = 0xFFEFFFFFFFFFFFFFL\n" +
    "const ALL_ONES : Int64 = 0xFFFF_FFFF_FFFF_FFFFL\n" +
    "const NEG_ALL_ONES : Int64 = -0xFFFFFFFFFFFFFFFFL\n" +
    "const OCTAL_ONES : Int64 = 0o1777777777777777777777L\n" +
    "const UPPER_HEX : Int64 = 0X7feF_FFFF_FFFF_FFFFL\n" +
    "const DECIMAL_MIN : Int64 = -9223372036854775808L\n" +
    "fn reinterpret_infinity() -> Double {\n" +
    "  0x7FF0000000000000L.reinterpret_as_double()\n" +
    "}\n"
  let pkg = mbt_parse_ok("长整数字面量.mbt", source)
  assert_eq(pkg.items.length(), 12)
  let expected : Array[Int64] = [
    0x7FF0000000000000L, -4503599627370496L, -9223372036854775808L,
    0x7FFFFFFFFFFFFFFFL, 0x7FEFFFFFFFFFFFFFL, -4503599627370497L, -1L, 1L,
    -1L, 0x7FEFFFFFFFFFFFFFL, -9223372036854775808L,
  ]
  for i, value in expected {
    match pkg.items[i].kind {
      @ast.TopItemKind::ConstDecl(decl) =>
        match decl.value.kind {
          @ast.ExprKind::Literal(@ast.Literal::Int64(actual)) =>
            assert_eq(actual, value)
          _ => assert_true(false)
        }
      _ => assert_true(false)
    }
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::Function(decl) =>
      assert_eq(decl.name, "reinterpret_infinity")
    _ => assert_true(false)
  }
  let too_wide = mbt_parse_error(
    "fn main {\n  let too_wide = 0x10000000000000000L\n}\n",
  )
  match too_wide {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_UNSUPPORTED_SYNTAX)
      assert_true(diag.message.contains("整数字面量超出六十四位范围"))
    }
    None => assert_true(false)
  }
  assert_true(
    mbt_parse_error(
      "fn main {\n  let too_wide = 9223372036854775808L\n}\n",
    )
    is Some(_),
  )
}
