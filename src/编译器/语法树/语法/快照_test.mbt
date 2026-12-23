///|
/// SunLot 前端统一语法树与非法诊断快照基线测试。

///|
fn sun_snapshot_read(path : String) -> String {
  try {
    @fs.read_file_to_string(path)
  } catch {
    @fs.IOError(message) => abort("无法读取快照基线「" + path + "」：" + message)
  }
}

///|
fn sun_snapshot_legal_cases() -> Array[(String, String)] {
  let cases : Array[(String, String)] = []
  cases.push((
    "声明与类型",
    "# 快照声明样例\n" +
    "“模块说明。”\n" +
    "引入《moonbitlang·core·json》为接口数据。\n" +
    "本模块公开求和、人员。\n" +
    "空记录没有字段。\n" +
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "成绩将文本映射到数值。\n" +
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（数值）。\n" +
    "错误类型计算错误分为除零、溢出。\n" +
    "除零带有说明（文本）。\n" +
    "固定上限为十。\n" +
    "盒子具有类型参数元素，由值（元素）组成。\n" +
    "可呈现特质要求：呈现函数接受自身（自身类型），返回文本。\n" +
    "为人员实现可呈现如下：\n" +
    "    呈现函数接受自身（人员），返回自身的姓名。\n" +
    "正数（整数）基于整数，值在编译时校验：\n" +
    "    断言值大于零。\n" +
    "模块初始化：\n" +
    "    输出“初始化”。\n",
  ))
  cases.push((
    "表达式与控制流",
    "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "检查函数接受值（整数），返回类型为文本：\n" +
    "    返回“已检查”。\n" +
    "问候函数如下，返回类型为文本：\n" +
    "    返回“你好”。\n" +
    "安全除法函数接受被除数（整数）、除数（整数），可能失败，返回类型为整数：\n" +
    "    如果除数等于零：\n" +
    "        报错“除数为零”。\n" +
    "    返回被除数除以除数。\n" +
    "合计（整数）为四十二。\n" +
    "名称（文本）为“快照”。\n" +
    "甲（整数）为七。\n" +
    "乙（整数）为甲除以二。\n" +
    "结论（真伪）为甲大于乙且乙大于零。\n" +
    "输出“合计为［合计］。”\n" +
    "输出甲、“　”、乙。\n" +
    "合计变为合计加一。\n" +
    "名称末尾追加“示例”。\n" +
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
    "首先，甲、乙的求和，记作结果（整数）。\n" +
    "接着，检查结果。\n" +
    "最后，输出问候。\n" +
    "尝试执行：\n" +
    "    值（整数）为十、零的安全除法。\n" +
    "如果出错，将错误记作原因：\n" +
    "    输出原因的说明。\n" +
    "释放缓冲区函数接受缓冲（任意），返回类型为空：\n" +
    "    返回空。\n" +
    "离开时，以缓冲释放缓冲区。\n" +
    "按合计分类如下：\n" +
    "    一：输出“一”；\n" +
    "    从二到九：输出“多”；\n" +
    "    其余：输出“其他”。。\n",
  ))
  cases.push((
    "泛型闭包与模式",
    "形状分为圆形、矩形。\n" +
    "圆形带有半径（整数）。\n" +
    "矩形带有宽（整数）、高（整数）。\n" +
    "恒等函数具有类型参数元素，接受值（元素），返回类型为元素，返回值。\n" +
    "输出字符由外部提供，接受字符（整数），返回整数。\n" +
    "平方函数接受甲（数值），返回甲乘甲。\n" +
    "平方值（函数类型接受数值，返回数值）为取平方的函数值。\n" +
    "调用结果（数值）为以五调用平方值。\n" +
    "匿名（函数类型接受数值，返回数值）为无名函数接受甲（数值），返回甲乘甲。\n" +
    "测试“加法交换律”如下：\n" +
    "    断言甲加乙等于乙加甲。\n" +
    "测试“忽略示例”，忽略，如下：\n" +
    "    输出“不执行”。\n" +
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
    "        其余：返回“其他”。。。\n",
  ))
  cases
}

///|
fn sun_snapshot_invalid_cases() -> Array[(String, String)] {
  let cases : Array[(String, String)] = []
  cases.push(("未闭合字符串", "输出“缺少结束引号。"))
  cases.push(("缺少句号", "输出“缺少句号”"))
  cases.push(("分支未收束", "如果甲大于零，输出“正”，否则输出“负”。"))
  cases.push(("非法数字", "甲（整数）为0x。"))
  cases.push(("错误转义", "输出“错误转义\\x”。"))
  cases.push(("插值未闭合", "输出“插值［含有插值。”"))
  cases
}

///|
fn sun_snapshot_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_program(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn sun_snapshot_diagnostic_of(file : String, source : String) -> @pub.Diagnostic {
  try {
    ignore(parse_program(file, source))
    abort("非法样例未产生诊断：" + file)
  } catch {
    @pub.CompileError(diag) => diag
  }
}

///|
fn sun_snapshot_legal_text() -> String {
  let builder = StringBuilder()
  builder.write_string("# SunLot 统一语法树快照\n")
  for entry in sun_snapshot_legal_cases() {
    let (name, source) = entry
    let first = @ast.snapshot_package(sun_snapshot_parse_ok("快照.sun", source))
    let second = @ast.snapshot_package(sun_snapshot_parse_ok("快照.sun", source))
    if first != second {
      abort("快照不稳定：" + name)
    }
    builder.write_string("\n## " + name + "\n")
    builder.write_string(first)
    if !first.has_suffix("\n") {
      builder.write_string("\n")
    }
  }
  builder.to_string()
}

///|
fn sun_snapshot_invalid_text() -> String {
  let builder = StringBuilder()
  builder.write_string("# SunLot 非法样例诊断快照\n")
  for entry in sun_snapshot_invalid_cases() {
    let (name, source) = entry
    let first = @ast.snapshot_diagnostic(
      sun_snapshot_diagnostic_of("非法快照.sun", source),
    )
    let second = @ast.snapshot_diagnostic(
      sun_snapshot_diagnostic_of("非法快照.sun", source),
    )
    if first != second {
      abort("诊断快照不稳定：" + name)
    }
    builder.write_string("\n## " + name + "\n")
    builder.write_string(first)
    if !first.has_suffix("\n") {
      builder.write_string("\n")
    }
  }
  builder.to_string()
}

///|
test "SunLot 统一语法树规范快照" {
  let actual = sun_snapshot_legal_text()
  let baseline = sun_snapshot_read("src/编译器/语法树/语法/快照/规范构造.snap")
  if actual != baseline {
    abort("SunLot 规范构造快照与基线不一致。")
  }
}

///|
test "SunLot 非法样例诊断快照" {
  let actual = sun_snapshot_invalid_text()
  let baseline = sun_snapshot_read("src/编译器/语法树/语法/快照/非法样例.snap")
  if actual != baseline {
    abort("SunLot 非法样例快照与基线不一致。")
  }
}
