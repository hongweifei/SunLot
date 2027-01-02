///|
fn entry_parse_source_error(file : String, source : String) -> @pub.Diagnostic? {
  try {
    ignore(parse_source(file, source))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
}

///|
test "源语言按扩展名判定" {
  assert_eq(source_lang_of("主程序.sun"), Some(@ast.SourceLang::SunLot))
  assert_eq(source_lang_of("工具.mbt"), Some(@ast.SourceLang::MoonBit))
  assert_eq(source_lang_of("工程.moon"), Some(@ast.SourceLang::MoonBit))
  assert_eq(source_lang_of("说明.txt"), None)
  assert_eq(source_lang_of(".sun"), Some(@ast.SourceLang::SunLot))
  assert_eq(source_lang_of("sun"), None)
  let config = default_parse_config()
  assert_eq(config.max_diagnostics_per_file, 200)
  assert_eq(config.continue_on_error, true)
}

test "单文件分派解析与未知扩展名诊断" {
  let sun_pkg = parse_source("甲.sun", "输出“你好”。")
  assert_eq(sun_pkg.meta.lang, @ast.SourceLang::SunLot)
  assert_eq(sun_pkg.items.length(), 1)
  let mbt_pkg = parse_source("乙.mbt", "fn answer() -> Int {\n  42\n}\n")
  assert_eq(mbt_pkg.meta.lang, @ast.SourceLang::MoonBit)
  assert_eq(mbt_pkg.items.length(), 1)
  let moon_pkg = parse_source("丙.moon", "fn answer() -> Int {\n  42\n}\n")
  assert_eq(moon_pkg.meta.lang, @ast.SourceLang::MoonBit)
  assert_eq(moon_pkg.items.length(), 1)
  let unknown = try {
    ignore(parse_source("说明.txt", "内容"))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match unknown {
    Some(diag) => {
      assert_eq(diag.code, @pub.SL_UNSUPPORTED_SYNTAX)
      assert_eq(diag.stage, @pub.Stage::Syntax)
      assert_eq(diag.file, "说明.txt")
      assert_true(diag.message.contains(".moon"))
    }
    None => assert_true(false)
  }
}

test "包级解析汇总双前端并保留节点来源" {
  let files : Array[SourceFileInput] = [
    { file: "主程序.sun", source: "输出“来自中文”。\n" },
    { file: "辅助.mbt", source: "fn add(a : Int, b : Int) -> Int {\n  a + b\n}\n" },
  ]
  let result = parse_package("示例/应用", files, default_parse_config())
  assert_eq(result.success, true)
  assert_eq(result.diagnostics.length(), 0)
  assert_eq(result.files.length(), 2)
  assert_eq(result.package.name, Some("示例/应用"))
  assert_eq(result.package.items.length(), 2)
  assert_eq(result.package.items[0].meta.lang, @ast.SourceLang::SunLot)
  assert_eq(result.package.items[1].meta.lang, @ast.SourceLang::MoonBit)
  assert_eq(result.files[0].lang, @ast.SourceLang::SunLot)
  assert_eq(result.files[1].lang, @ast.SourceLang::MoonBit)
  assert_eq(result.package.meta.file, "主程序.sun")
}

test "入口合并双前端测试声明并保留过滤信息" {
  let result = parse_package(
    "测试包",
    [
      { file: "中文测试.sun", source: "测试“中文用例”，期望失败，如下：断言真。\n" },
      { file: "英文测试.mbt", source: "test \"moonbit_case\" (skip) {\n  ignore(1)\n}\n" },
    ],
    default_parse_config(),
  )
  assert_eq(result.success, true)
  assert_eq(result.diagnostics.length(), 0)
  assert_eq(result.files.length(), 2)
  assert_eq(result.package.items.length(), 2)
  match result.package.items[0].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "中文用例")
      assert_eq(decl.filter.expects_failure, true)
      assert_eq(decl.filter.ignored, false)
      assert_eq(decl.meta.lang, @ast.SourceLang::SunLot)
    }
    _ => assert_true(false)
  }
  match result.package.items[1].kind {
    @ast.TopItemKind::Test(decl) => {
      assert_eq(decl.name, "moonbit_case")
      assert_eq(decl.filter.ignored, true)
      assert_eq(decl.filter.expects_failure, false)
      assert_eq(decl.meta.lang, @ast.SourceLang::MoonBit)
    }
    _ => assert_true(false)
  }
}

test "外部源码包角色同时跳过双前端测试声明" {
  let result = parse_package(
    "外部依赖",
    [
      {
        file: "中文.sun",
        source: "测试“外部中文测试”如下：输出“不应分析”。\n输出“保留”。\n",
      },
      {
        file: "英文.mbt",
        source: "test \"external_english\" {\n  match x { Foo::_ => () }\n}\nfn keep_value() -> Int32 {\n  7\n}\n",
      },
    ],
    { ..default_parse_config(), include_tests: false },
  )
  assert_eq(result.success, true)
  assert_eq(result.diagnostics.length(), 0)
  assert_eq(result.package.items.length(), 2)
  match result.package.items[0].kind {
    @ast.TopItemKind::Test(_) => assert_true(false)
    _ => assert_true(true)
  }
  match result.package.items[1].kind {
    @ast.TopItemKind::Function(decl) => assert_eq(decl.name, "keep_value")
    _ => assert_true(false)
  }
}

test "空源文件、未知扩展名与解析错误均返回诊断列表" {
  let empty = parse_package("空包", [], default_parse_config())
  assert_eq(empty.success, false)
  assert_eq(empty.diagnostics.length(), 1)
  assert_eq(empty.diagnostics[0].code, @pub.SL_SYNTAX)
  assert_eq(empty.package.items.length(), 0)
  assert_eq(empty.package.name, Some("空包"))

  let unknown = parse_package(
    "混合包",
    [{ file: "说明.txt", source: "内容" }],
    default_parse_config(),
  )
  assert_eq(unknown.success, false)
  assert_eq(unknown.diagnostics.length(), 1)
  assert_eq(unknown.diagnostics[0].code, @pub.SL_UNSUPPORTED_SYNTAX)
  assert_eq(unknown.diagnostics[0].file, "说明.txt")

  let failed = parse_package(
    "错误包",
    [
      { file: "错误.sun", source: "输出“缺少句号”" },
      { file: "正常.mbt", source: "let value = 1\n" },
    ],
    default_parse_config(),
  )
  assert_eq(failed.success, false)
  assert_eq(failed.diagnostics.length(), 1)
  assert_eq(failed.diagnostics[0].code, @pub.SL_SYNTAX)
  assert_eq(failed.files.length(), 1)
  assert_eq(failed.files[0].file, "正常.mbt")
  assert_eq(failed.package.items.length(), 1)
}

test "配置控制出错停止与诊断上限" {
  let stopped = parse_package(
    "停止包",
    [
      { file: "错误.sun", source: "输出“缺少句号”" },
      { file: "第二.mbt", source: "let value = 1\n" },
    ],
    {
      max_diagnostics_per_file: 200,
      continue_on_error: false,
      include_tests: true,
      prescan_names: [],
    },
  )
  assert_eq(stopped.success, false)
  assert_eq(stopped.diagnostics.length(), 1)
  assert_eq(stopped.files.length(), 0)
  assert_eq(stopped.package.items.length(), 0)

  let limited = parse_package(
    "上限包",
    [
      { file: "重复.sun", source: "输出“缺少句号”" },
      { file: "重复.sun", source: "输出“缺少句号”" },
    ],
    {
      max_diagnostics_per_file: 1,
      continue_on_error: true,
      include_tests: true,
      prescan_names: [],
    },
  )
  assert_eq(limited.success, false)
  assert_eq(limited.diagnostics.length(), 2)
  assert_eq(limited.diagnostics[0].severity, @pub.Severity::Error)
  assert_eq(limited.diagnostics[1].severity, @pub.Severity::Warning)
  assert_eq(limited.diagnostics[1].stage, @pub.Stage::Syntax)
}

test "空包名与未知扩展名错误路径" {
  let unnamed = parse_package("", [], default_parse_config())
  assert_eq(unnamed.diagnostics.length(), 1)
  assert_eq(unnamed.diagnostics[0].file, "<源包>")
  assert_eq(unnamed.success, false)
  let config : ParseConfig = {
    max_diagnostics_per_file: 0,
    continue_on_error: true,
    include_tests: true,
    prescan_names: [],
  }
  let many = parse_package(
    "无上限包",
    [
      { file: "坏.sun", source: "输出“缺少句号”" },
      { file: "坏.sun", source: "输出“缺少句号”" },
    ],
    config,
  )
  assert_eq(many.diagnostics.length(), 2)
  assert_eq(many.diagnostics[0].severity, @pub.Severity::Error)
  assert_eq(many.diagnostics[1].severity, @pub.Severity::Error)
  let source_error = entry_parse_source_error("错误.sun", "输出“缺少句号”")
  match source_error {
    Some(diag) => assert_eq(diag.code, @pub.SL_SYNTAX)
    None => assert_true(false)
  }
}

///|
test "调用位置的已登记函数名可命中别的文件里声明的同名函数" {
  // 声明在「平台.sun」，调用在「主程序.sun」，且声明文件排在调用文件之后：
  // 第一遍声明名登记必须跨文件生效，否则 `平台_取环境变量表` 会在 `取` 处被
  // 截断并报「语句缺少分隔标点」。
  let result = parse_package(
    "环境",
    [
      { file: "主程序.sun", source: "#语言 中文\n输出函数返回类型为整数：\n    求平台_取环境变量表。\n" },
      { file: "平台.sun", source: "#语言 中文\n求平台_取环境变量表函数返回类型为整数：\n    返回1。\n" },
    ],
    default_parse_config(),
  )
  assert_eq(result.success, true)
  assert_eq(result.diagnostics.length(), 0)
  assert_eq(result.package.items.length(), 2)
}
