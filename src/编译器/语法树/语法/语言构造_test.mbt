///|
fn sun_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_program(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn sun_parse_error(source : String) -> @pub.Diagnostic? {
  try {
    ignore(parse_program("构造错误.sun", source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
}

///|
fn sun_text_contains(text : String, needle : String) -> Bool {
  let haystack = text.to_array()
  let target = needle.to_array()
  if target.length() == 0 {
    return true
  }
  if target.length() > haystack.length() {
    return false
  }
  let mut start = 0
  while start <= haystack.length() - target.length() {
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

test "模块导入、公开列表、模块初始化与独立注释" {
  let source =
    "# 模块说明\n" +
    "“模块初始化前的说明。”\n" +
    "引入《moonbitlang·core·json》为接口数据。\n" +
    "引入《单位换算》。\n" +
    "本模块公开求和、人员。\n" +
    "人员由姓名（文本）组成。\n" +
    "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "模块初始化：\n" +
    "    输出“初始化”。\n"
  let pkg = sun_parse_ok("模块.sun", source)
  assert_eq(pkg.items.length(), 7)
  match pkg.items[0].kind {
    @ast.TopItemKind::Statement(stmt) =>
      match stmt.kind {
        @ast.StmtKind::Comment(text) => assert_eq(text, "模块初始化前的说明。")
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Import(decl) => {
      assert_eq(decl.path, "moonbitlang/core/json")
      assert_eq(decl.package_alias, Some("接口数据"))
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::Import(decl) => {
      assert_eq(decl.path, "单位换算")
      assert_eq(decl.package_alias, None)
    }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::PublicList(names) => {
      assert_eq(names.length(), 2)
      assert_eq(names[0], "求和")
      assert_eq(names[1], "人员")
    }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::ModuleInit(block) =>
      assert_eq(block.stmts.length(), 1)
    _ => assert_true(false)
  }
}
test "记录、映射、枚举、错误类型与固定名称声明" {
  let source =
    "空记录没有字段。\n" +
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "成绩将文本映射到数值。\n" +
    "候选的键是文本，值是整数。\n" +
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（数值）。\n" +
    "错误类型计算错误分为除零、溢出。\n" +
    "除零带有说明（文本）。\n" +
    "固定上限为十。\n" +
    "最大次数（整数）固定为一百。\n" +
    "盒子具有类型参数元素，由值（元素）组成。\n"
  let pkg = sun_parse_ok("声明.sun", source)
  assert_eq(pkg.items.length(), 9)
  match pkg.items[0].kind {
    @ast.TopItemKind::Struct(decl) => {
      assert_eq(decl.name, "空记录")
      assert_eq(decl.fields.length(), 0)
    }
    _ => assert_true(false)
  }
  match pkg.items[1].kind {
    @ast.TopItemKind::Struct(decl) => {
      assert_eq(decl.name, "人员")
      assert_eq(decl.fields.length(), 2)
      assert_eq(decl.fields[0].name, "姓名")
      match decl.fields[1].type_expr.kind {
        @ast.TypeKind::Named(name, _, _) => assert_eq(name, "Int32")
        _ => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[2].kind {
    @ast.TopItemKind::TypeAlias(decl) =>
      match decl.target.kind {
        @ast.TypeKind::Map(_, value) =>
          match value.kind {
            @ast.TypeKind::Named(name, _, _) => assert_eq(name, "Double")
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[3].kind {
    @ast.TopItemKind::TypeAlias(decl) => assert_eq(decl.name, "候选")
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Enum(decl) => {
      assert_eq(decl.name, "形状")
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
  match pkg.items[5].kind {
    @ast.TopItemKind::ErrorType(decl) => {
      assert_eq(decl.name, "计算错误")
      assert_eq(decl.is_error, true)
      assert_eq(decl.variants.length(), 2)
      match decl.variants[0].payload {
        @ast.EnumPayload::Record(fields) => assert_eq(fields[0].name, "说明")
        _ => assert_true(false)
      }
    }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::ConstDecl(decl) => {
      assert_eq(decl.name, "上限")
      assert_eq(decl.visibility, @ast.Visibility::Private)
    }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::ConstDecl(decl) => assert_eq(decl.name, "最大次数")
    _ => assert_true(false)
  }
  match pkg.items[8].kind {
    @ast.TopItemKind::Struct(decl) => {
      assert_eq(decl.type_params.length(), 1)
      assert_eq(decl.type_params[0].name, "元素")
    }
    _ => assert_true(false)
  }
}
test "函数、泛型、外部函数、特质、实现与闭包" {
  let source =
    "人员由姓名（文本）组成。\n" +
    "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "问候函数返回“你好”。\n" +
    "平方显式函数接受甲（数值），返回类型为数值：\n" +
    "    返回甲乘甲。\n" +
    "取错函数可能失败：\n" +
    "    报错“没有结果”。\n" +
    "恒等函数具有类型参数元素，接受值（元素），返回类型为元素，返回值。\n" +
    "求最大值函数具有类型参数元素属于可比较，接受甲（元素）、乙（元素），返回类型为元素：\n" +
    "    如果甲大于乙：\n" +
    "        返回甲。\n" +
    "    返回乙。\n" +
    "输出字符由外部提供，接受字符（整数），返回整数，外部名是“putchar”。\n" +
    "可呈现特质要求：呈现函数接受自身（自身类型），返回文本。\n" +
    "为人员实现可呈现如下：\n" +
    "    呈现函数接受自身（人员），返回自身的姓名。\n" +
    "平方函数接受甲（数值），返回甲乘甲。\n" +
    "平方值（函数类型接受数值，返回数值）为取平方的函数值。\n" +
    "结果（数值）为以五调用平方值。\n" +
    "匿名（函数类型接受数值，返回数值）为无名函数接受甲（数值），返回甲乘甲。\n"
  let pkg = sun_parse_ok("函数.sun", source)
  assert_eq(pkg.items.length(), 14)
  match pkg.items[2].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "问候")
      assert_eq(decl.params.length(), 0)
    }
    _ => assert_true(false)
  }
  match pkg.items[4].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "取错")
      assert_eq(decl.effect, Some(@ast.EffectSpec::RaiseAny))
    }
    _ => assert_true(false)
  }
  match pkg.items[5].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.name, "恒等")
      assert_eq(decl.type_params.length(), 1)
      assert_eq(decl.return_type is Some(_), true)
    }
    _ => assert_true(false)
  }
  match pkg.items[6].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.type_params[0].constraints.length(), 1)
    }
    _ => assert_true(false)
  }
  match pkg.items[7].kind {
    @ast.TopItemKind::Function(decl) => {
      assert_eq(decl.kind, @ast.FunctionKind::Extern)
      assert_eq(decl.extern_name.unwrap().symbol, "putchar")
      assert_eq(decl.extern_name.unwrap().library, "")
    }
    _ => assert_true(false)
  }
  match pkg.items[8].kind {
    @ast.TopItemKind::Trait(decl) => {
      assert_eq(decl.name, "可呈现")
      assert_eq(decl.methods.length(), 1)
      assert_eq(decl.methods[0].name, "呈现")
    }
    _ => assert_true(false)
  }
  match pkg.items[9].kind {
    @ast.TopItemKind::Impl(decl) => {
      assert_eq(decl.methods.length(), 1)
      assert_eq(decl.methods[0].name, "呈现")
    }
    _ => assert_true(false)
  }
  match pkg.items[11].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.type_expr {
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
    _ => assert_true(false)
  }
  match pkg.items[12].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
        Some(value) =>
          match value.kind {
            @ast.ExprKind::Call(call) => {
              assert_eq(call.style, @ast.CallStyle::Instrument)
              assert_eq(call.callee.kind, @ast.ExprKind::Var("平方值"))
            }
            _ => assert_true(false)
          }
        None => assert_true(false)
      }
    _ => assert_true(false)
  }
  match pkg.items[13].kind {
    @ast.TopItemKind::VarDecl(decl) =>
      match decl.value {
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

///|
test "「求」开头的已登记函数名整体作为调用目标" {
  // 名称含终止词「当」：整名登记后，调用位置不得在「当」处切断。
  let contains_when = "#语言 中文\n" +
    "求平台_当前目录函数返回类型为文本：\n" +
    "    返回“A”。\n" +
    "输出函数返回类型为空：\n" +
    "    求平台_当前目录。\n"
  let node = sun_parse_ok("求前缀当.sun", contains_when)
  assert_eq(node.items.length() >= 2, true)
  // 名称含终止词「取」，同一规则。
  let contains_take = "#语言 中文\n" +
    "求平台_号_取当前目录函数返回类型为文本：\n" +
    "    返回“A”。\n" +
    "输出函数返回类型为空：\n" +
    "    求平台_号_取当前目录。\n"
  let other = sun_parse_ok("求前缀取.sun", contains_take)
  assert_eq(other.items.length() >= 2, true)
  // 长名称含「取」「字」「长」等关键字子串：调用位置与形参位置都必须整体识别，
  // 只在没有更长已登记名称匹配时才把关键字子串当终止词。
  let long_names = "#语言 中文\n" +
    "求平台_取环境变量表函数返回类型为整数：\n" +
    "    返回1。\n" +
    "辅助函数接受缓冲字节（字节串）、源长度（整数）、首位置（地址），返回类型为整数：\n" +
    "    返回源长度。\n" +
    "输出函数返回类型为空：\n" +
    "    求平台_取环境变量表。\n" +
    "    以缓冲字节、源长度、首位置求辅助。\n"
  let long_node = sun_parse_ok("长名称.sun", long_names)
  assert_eq(long_node.items.length() >= 3, true)
}

///|
test "同一文件里后声明的变量名在调用位置整体识别" {
  // 第一遍声明名登记也覆盖本文件：`平台_取环境变量表` 声明在返回语句之后，
  // 调用位置仍须整体命中，不得在 `取` 处按关键字截断。
  let source = "#语言 中文\n" +
    "输出函数返回类型为整数：\n" +
    "    返回平台_取环境变量表。\n" +
    "平台_取环境变量表（整数）为1。\n"
  let node = sun_parse_ok("后声明.sun", source)
  assert_eq(node.items.length(), 2)
}
