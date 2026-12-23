///|
/// SunLot 规范性格式化测试。

///|
fn fmt_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    @parse.parse_program(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn fmt_source(file : String, source : String) -> String {
  let pkg = fmt_parse_ok(file, source)
  format_package(pkg, source)
}

///|
fn rich_source() -> String {
  (
    "#语言 中文\n" +
    "# 规范格式化样例\n" +
    "“模块说明。”\n" +
    "引入《moonbitlang·core·json》为接口数据。\n" +
    "本模块公开求和、人员。\n" +
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "成绩将文本映射到数值。\n" +
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "矩形带有宽（整数）、高（整数）。\n" +
    "可呈现特质要求：呈现函数接受自身（自身类型），返回文本。\n" +
    "为人员实现可呈现如下：\n" +
    "    呈现函数接受自身（人员），返回自身的姓名；\n" +
    "    称呼函数接受自身（人员），返回“先生”。\n" +
    "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "安全除法函数接受被除数（整数）、除数（整数），可能失败，返回类型为整数：\n" +
    "    如果除数等于零：\n" +
    "        报错“除数为零”。\n" +
    "    返回被除数除以除数。\n" +
    "问候函数如下，返回类型为文本：\n" +
    "    返回“你好”。\n" +
    "合计（整数）为四十二。\n" +
    "名称（文本）为“快照”。\n" +
    "甲（整数）为七。\n" +
    "乙（整数）为甲加二乘三减一。\n" +
    "合计变为合计加一。\n" +
    "名称末尾追加“示例”。\n" +
    "输出“合计为［合计］。”\n" +
    "如果合计大于四十：\n" +
    "    输出“大”。\n" +
    "否则如果合计等于四十：\n" +
    "    输出“等”。\n" +
    "否则：\n" +
    "    输出“小”。\n" +
    "当序号小于十时：\n" +
    "    序号增加一。\n" +
    "对于从一到五的每一个数：\n" +
    "    输出数。\n" +
    "对于数列中的每一个元素：\n" +
    "    输出元素。\n" +
    "尝试执行：\n" +
    "    结果（整数）为十、零的安全除法。\n" +
    "如果出错，将错误记作原因：\n" +
    "    输出原因的说明。\n" +
    "离开时，以缓冲求释放缓冲区。\n" +
    "按形状分类如下：\n" +
    "    圆形、半径为半径：返回半径；\n" +
    "    矩形、宽为宽、高为高：返回宽；\n" +
    "    其余：返回零。。\n" +
    "元组分类函数接受值（任意），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        元组：一、二：返回“元组”；\n" +
    "        其余：返回“其他”。。。\n" +
    "表分类函数接受值（表），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        表：一、其余：返回“表”；\n" +
    "        其余：返回“空”。。。\n" +
    "范围分类函数接受值（整数），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        从一到十：返回“小”；\n" +
    "        其余：返回“大”。。。\n" +
    "字符分类函数接受值（字符），返回类型为文本：\n" +
    "    按值分类如下：\n" +
    "        字符‘甲’：返回“甲”；\n" +
    "        其余：返回“其他”。。。\n" +
    "测试“加法交换律”如下：\n" +
    "    断言甲加乙等于乙加甲。\n" +
    "测试“空测试”如下：。\n"
  )
}

///|
test "基础格式化往返与幂等" {
  let source = rich_source()
  let first = fmt_source("规范.sun", source)
  let second = fmt_source("规范.sun", first)
  if first != second {
    abort("格式化不幂等：\n" + first + "\n---\n" + second)
  }
}

///|
fn focus_source() -> String {
  (
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "矩形带有宽（整数）、高（整数）。\n" +
    "盒子具有类型参数元素属于可比较，由值（元素）组成。\n" +
    "恒等函数具有类型参数元素，接受值（元素），返回类型为元素，返回值。\n" +
    "平方函数接受甲（数值），返回甲乘甲。\n" +
    "人员对象为人员：姓名为“张三”、年龄为十八。\n" +
    "记录值（人员）为记录：［姓名为“李四”、年龄为二十］。\n" +
    "表值（表）为表：一、二、三。\n" +
    "空表（表）为表：。\n" +
    "元组值（元组（整数、文本））为元组：一、“甲”。\n" +
    "映射值（映射）为映射：［“语文”为九十、“数学”为九十五］。\n" +
    "成绩（整数）为映射值的“数学”。\n" +
    "形状值（形状）为形状：圆形、半径为三。\n" +
    "可选值（可选（整数））为可选：有值、值为三。\n" +
    "空可选（可选（整数））为可选：无值。\n" +
    "成败值（成败（整数、文本））为成败：成功、值为三。\n" +
    "失败值（成败（整数、文本））为成败：失败、原因为“错误消息”。\n" +
    "字符值（字符）为字符‘甲’。\n" +
    "转义文本（文本）为“行\\n列”。\n" +
    "整数文本（文本）为“合计为［合计］”。\n" +
    "甲（整数）为七。\n" +
    "位与值（整数）为甲按位与三按位或四按位异或五。\n" +
    "移位（整数）为甲左移一右移一。\n" +
    "余数（整数）为甲除以二的余数。\n" +
    "平方（整数）为五的平方。\n" +
    "取反（整数）为甲取反。\n" +
    "否定（真伪）为甲不成立。\n" +
    "负数（整数）为负五。\n" +
    "相反数（整数）为甲的相反数。\n" +
    "判断（文本）为“值”是文本。\n" +
    "形式值（整数）为甲的长整数形式。\n" +
    "位模式值（整数）为甲的长整数位模式。\n" +
    "平方值（函数类型接受数值，返回数值）为取平方的函数值。\n" +
    "调用结果（数值）为以五求平方值。\n" +
    "匿名（函数类型接受数值，返回数值）为无名函数接受甲（数值），返回甲乘甲。\n" +
    "正数（整数）基于整数，值在编译时校验：\n" +
    "    断言值大于零。\n" +
    "错误类型计算错误分为除零、溢出。\n" +
    "除零带有说明（文本）。\n" +
    "报错计算错误：除零、说明为“除数为零”。\n" +
    "将“原因”报出。\n" +
    "输出。\n" +
    "输出“姓名”、甲、“，”。\n" +
    "种子（文本）为表：一、二的第一项。\n" +
    "固定上限（整数）为十。\n" +
    "模块初始化：\n" +
    "    输出“初始化”。\n"
  )
}

///|
fn format_snapshot_text() -> String {
  let builder = StringBuilder()
  builder.write_string("# SunLot 规范格式化快照\n")
  builder.write_string("\n## 综合构造\n")
  builder.write_string(fmt_source("规范.sun", rich_source()))
  builder.write_string("\n## 类型表达式与模式\n")
  builder.write_string(fmt_source("聚焦.sun", focus_source()))
  builder.to_string()
}

///|
test "往返 AST 忽略源位置等价" {
  let source = rich_source()
  let first_pkg = fmt_parse_ok("规范.sun", source)
  let first = format_package(first_pkg, source)
  let second_pkg = fmt_parse_ok("规范.sun", first)
  if !@ast.equal_package_ignoring_meta(first_pkg, second_pkg) {
    abort("格式化前后 AST 不一致")
  }
  let second = format_package(second_pkg, first)
  if first != second {
    abort("格式化不幂等")
  }
  let focus_pkg = fmt_parse_ok("聚焦.sun", focus_source())
  let formatted_focus = format_package(focus_pkg, focus_source())
  let reparsed_focus = fmt_parse_ok("聚焦.sun", formatted_focus)
  if !@ast.equal_package_ignoring_meta(focus_pkg, reparsed_focus) {
    abort("聚焦样例格式化前后 AST 不一致")
  }
  if format_package(reparsed_focus, formatted_focus) != formatted_focus {
    abort("聚焦样例格式化不幂等")
  }
}

///|
test "嵌套语句组格式化补齐收束并保持幂等" {
  let source =
    "检查函数返回类型为空：\n" +
    "    如果真：\n" +
    "        返回空。。\n" +
    "停机函数返回类型为空：\n" +
    "    当假：\n" +
    "        跳出。。\n"
  let first = fmt_source("嵌套组.sun", source)
  let second = fmt_source("嵌套组.sun", first)
  assert_eq(second, first)
  let original = fmt_parse_ok("嵌套组.sun", source)
  let reparsed = fmt_parse_ok("嵌套组.sun", first)
  assert_true(@ast.equal_package_ignoring_meta(original, reparsed))
}

///|
test "规范构造快照" {
  let actual = format_snapshot_text()
  let baseline = try {
    @fs.read_file_to_string("src/编译器/语法树/格式化/快照/规范构造.snap")
  } catch {
    @fs.IOError(message) => abort("无法读取格式化快照基线：" + message)
  }
  if actual != baseline {
    abort("规范格式快照与基线不一致。")
  }
}

///|
test "中文名称、关键字与注释附注保留" {
  let source = "#语言 中文\n# 注释说明\n“独立注释。”\n甲（整数）为三。\n"
  let formatted = fmt_source("注释.sun", source)
  if !formatted.has_prefix("#语言 中文\n# 注释说明\n“独立注释。”\n") {
    abort("指令或注释未保留：" + formatted)
  }
  if !formatted.contains("甲（整数）为3。") {
    abort("中文名称或语句格式异常：" + formatted)
  }
}

///|
test "MoonBit 语法面保留必要空格" {
  let source = "fn add(a : Int, b : Int) -> Int {\n    let total = a + b\n    total\n}\n"
  let pkg = try {
    @mbt.parse_mbt("保留空格.mbt", source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
  let formatted = format_package(pkg, source)
  if formatted != source {
    abort("MoonBit 源格式未保留必要空格")
  }
  let crlf = "fn add(a : Int, b : Int) -> Int {\r\n    a + b\r\n}\r\n"
  let pkg_crlf = try {
    @mbt.parse_mbt("保留空格.mbt", crlf)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
  let formatted_crlf = format_package(pkg_crlf, crlf)
  if formatted_crlf.contains("\r") || !formatted_crlf.contains("a + b") {
    abort("MoonBit 换行统一失败")
  }
}

///|
test "测试体与模块初始化组内用逗号分隔" {
  let source =
    "测试“多语句”如下：\n" +
    "甲（整数）为一，\n" +
    "输出甲。\n" +
    "模块初始化：\n" +
    "乙（整数）为二，\n" +
    "输出乙。\n"
  let first = fmt_source("初始化组.sun", source)
  let second = fmt_source("初始化组.sun", first)
  assert_eq(second, first)
  let original = fmt_parse_ok("初始化组.sun", source)
  let reparsed = fmt_parse_ok("初始化组.sun", first)
  assert_true(@ast.equal_package_ignoring_meta(original, reparsed))
}
