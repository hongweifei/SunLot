///|
/// 双语法构造与诊断测试（辅助函数位于 双语法_test.mbt）。

test "模式分类、错误与清理、泛型与特质的双语法写法" {
  // 模式分类：字面量分支与通配分支。
  ds_assert_pair(
    "模式分类",
    "分类函数接受合计（整数），返回类型为文本：\n" +
    "    按合计分类如下：\n" +
    "        一：返回“一”；\n" +
    "        二：返回“二”；\n" +
    "        其余：返回“其他”。\n",
    "fn 分类(合计 : Int32) -> String {\n" +
    "  match 合计 {\n    1 => return \"一\"\n    2 => return \"二\"\n    _ => return \"其他\"\n  }\n}\n",
  )
  // 枚举无载荷构造子的双语法结构一致。
  ds_assert_pair(
    "枚举分类",
    "形状分为圆形、矩形。\n",
    "enum T形状 { V圆形; V矩形 }\n",
  )
  // 清理语句：离开时清理的双语法结构一致。
  ds_assert_pair(
    "离开时清理",
    "清理函数如下：\n    离开时，输出“清理”。\n    输出“主体”。\n",
    "fn 清理() {\n  defer println(\"清理\")\n  println(\"主体\")\n}\n",
  )
  // 错误处理：两套写法语义摘要一致，且两侧均包含抛错与尝试捕获结构。
  let sun_err = ds_parse_one(
    "错误处理.sun",
    "安全除法函数接受被除数（整数）、除数（整数），可能失败，返回类型为整数：\n" +
    "    如果除数等于零：\n        报错“除数为零”。\n    返回被除数除以除数。\n" +
    "尝试执行：\n    结果（整数）为十、零的安全除法。\n" +
    "如果出错，将错误记作原因：\n    输出原因的说明。\n",
  )
  let mbt_err = ds_parse_one(
    "错误处理.mbt",
    "fn 安全除法(被除数 : Int32, 除数 : Int32) -> Int32 raise {\n" +
    "  if 除数 == 0 { raise Failure(\"除数为零\") }\n  return 被除数 / 除数\n}\n" +
    "fn main {\n  try 安全除法(10, 0) catch {\n    Failure(说明) => { println(说明) }\n" +
    "  } noraise {\n    结果 => { println(结果) }\n  }\n}\n",
  )
  let sun_err_norm = ds_normalized_ast(sun_err)
  let mbt_err_norm = ds_normalized_ast(mbt_err)
  assert_true(sun_err_norm.contains("Raise"))
  assert_true(sun_err_norm.contains("TryCatch"))
  assert_true(mbt_err_norm.contains("Raise"))
  assert_true(mbt_err_norm.contains("TryCatch"))
  let sun_err_sem = ds_analyze(sun_err)
  let mbt_err_sem = ds_analyze(mbt_err)
  assert_true(sun_err_sem.success && mbt_err_sem.success)
  assert_eq(ds_semantic_summary(sun_err_sem), ds_semantic_summary(mbt_err_sem))
  // 泛型函数与泛型记录。
  ds_assert_pair(
    "泛型",
    "恒等函数具有类型参数元素，接受值（元素），返回类型为元素，返回值。\n" +
    "盒子具有类型参数元素，由值（元素）组成。\n",
    "fn[P元素] 恒等(值 : P元素) -> P元素 { return 值 }\n" +
    "struct T盒子[P元素] { mut 值 : P元素 }\n",
  )
  // 特质与实现。
  ds_assert_pair(
    "特质",
    "人员由姓名（文本）组成。\n" +
    "可呈现特质要求：呈现函数接受自身（人员），返回文本。\n" +
    "为人员实现可呈现如下：\n" +
    "    呈现函数接受自身（人员），返回类型为文本：返回自身的姓名。\n",
    "struct T人员 { mut 姓名 : String }\n" +
    "trait T可呈现 { 呈现(自身 : T人员) -> String }\n" +
    "impl T可呈现 for T人员 with 呈现(自身 : T人员) -> String { return 自身.姓名 }\n",
  )
}

test "混合包跨语法互相调用" {
  let sun_tool =
    "本模块公开求差。\n" +
    "求差函数接受甲（整数）、乙（整数），返回甲减乙。\n"
  let sun_app =
    "结果（整数）为十、四的计算。\n输出结果。\n"
  let mbt_helper =
    "pub fn 求和(甲 : Int32, 乙 : Int32) -> Int32 { return 甲 + 乙 }\n" +
    "pub fn 计算(甲 : Int32, 乙 : Int32) -> Int32 { return 求差(甲, 乙) + 求和(甲, 乙) }\n"
  let parsed = @entry.parse_package(
    "应用",
    [
      @entry.SourceFileInput::{ file: "工具.sun", source: sun_tool },
      @entry.SourceFileInput::{ file: "辅助.mbt", source: mbt_helper },
      @entry.SourceFileInput::{ file: "应用.sun", source: sun_app },
    ],
    @entry.default_parse_config(),
  )
  assert_eq(parsed.success, true)
  assert_eq(parsed.files.length(), 3)
  let out = ds_analyze_as(parsed.package, "示例", "应用")
  assert_eq(out.success, true)
  let summary = ds_semantic_summary(out)
  assert_true(summary.contains("求差"))
  assert_true(summary.contains("计算"))
  assert_true(summary.contains("求和"))
}

test "非法样例双语法诊断类别一致" {
  let cases : Array[(String, String, String, String)] = [
    ("类型不匹配", "甲（整数）为“文本”。\n", "fn main { let 甲 : Int32 = \"文本\" }\n", "SE2"),
    ("未定义名称", "输出合计。\n", "fn main { println(合计) }\n", "SE1"),
    ("实参数量", "相加函数接受甲（整数）、乙（整数），返回甲加乙。输出以一、二、三求相加。\n", "fn 相加(甲 : Int32, 乙 : Int32) -> Int32 { return 甲 + 乙 }\nfn main { println(相加(1, 2, 3)) }\n", "SE2"),
    ("返回类型", "取值函数接受甲（整数），返回类型为整数，返回“文本”。\n", "fn 取值(甲 : Int32) -> Int32 { return \"文本\" }\n", "SE2"),
    ("未知字段", "人员由姓名（文本）组成。人员对象为人员：姓名为“张三”、年龄为十八。\n", "struct T人员 { 姓名 : String }\nfn main { let 人员对象 : T人员 = T人员::{ 姓名: \"张三\", 年龄: 18 }; println(人员对象.姓名) }\n", "SE2"),
  ]
  for case in cases {
    let (name, sun_src, mbt_src, prefix) = case
    let sun_out = @entry.parse_package("主包", [@entry.SourceFileInput::{ file: name + ".sun", source: sun_src }], @entry.default_parse_config())
    let mbt_out = @entry.parse_package("主包", [@entry.SourceFileInput::{ file: name + ".mbt", source: mbt_src }], @entry.default_parse_config())
    assert_eq(sun_out.success, true)
    assert_eq(mbt_out.success, true)
    let sun_errs : Array[@pub.Diagnostic] = match @check.analyze_package_parts(sun_out.package, "示例", "主包", [], @builtin.builtin_type_rules()) {
      Ok(_) => []
      Err(diags) => diags
    }
    let mbt_errs : Array[@pub.Diagnostic] = match @check.analyze_package_parts(mbt_out.package, "示例", "主包", [], @builtin.builtin_type_rules()) {
      Ok(_) => []
      Err(diags) => diags
    }
    if sun_errs.length() == 0 { fail("SunLot 未拒绝：" + name) }
    if mbt_errs.length() == 0 { fail("MoonBit 未拒绝：" + name) }
    if !sun_errs[0].code.has_prefix(prefix) {
      fail("SunLot 诊断类别不一致：" + name + " 实际 " + sun_errs[0].code)
    }
    if !mbt_errs[0].code.has_prefix(prefix) {
      fail("MoonBit 诊断类别不一致：" + name + " 实际 " + mbt_errs[0].code)
    }
  }
  // 纯语法错误：SunLot 缺少句号对应 SL 类诊断；MoonBit 无对应写法，验证单独解析拒绝。
  let syntax_err = @entry.parse_package("主包", [@entry.SourceFileInput::{ file: "缺少句号.sun", source: "输出“缺少句号”" }], @entry.default_parse_config())
  assert_eq(syntax_err.success, false)
  assert_eq(syntax_err.diagnostics.length(), 1)
  assert_true(syntax_err.diagnostics[0].code.has_prefix("SL2"))
  let lex_err = @entry.parse_package("主包", [@entry.SourceFileInput::{ file: "词法错误.sun", source: "输出“缺少结束引号。" }], @entry.default_parse_config())
  assert_eq(lex_err.success, false)
  assert_true(lex_err.diagnostics[0].code.has_prefix("SL1"))
}
