///|
/// MoonBit 前端统一语法树与非法诊断快照基线测试。

///|
fn mbt_snapshot_read(path : String) -> String {
  try {
    @fs.read_file_to_string(path)
  } catch {
    @fs.IOError(message) => abort("无法读取快照基线「" + path + "」：" + message)
  }
}

///|
fn mbt_snapshot_legal_cases() -> Array[(String, String)] {
  let cases : Array[(String, String)] = []
  cases.push((
    "基础与打印",
    "///| 快照函数\n" +
    "fn add(a : Int, b : Int) -> Int {\n" +
    "  let total = a + b * 2 - 1\n" +
    "  let flag = total >= 3 && !(a == 0) || false\n" +
    "  let tuple_value = (1, \"二\")\n" +
    "  let array_value = [1, 2, 3]\n" +
    "  let first = array_value[0]\n" +
    "  let closure = fn(x : Int) { x + total }\n" +
    "  closure(1)\n" +
    "}\n" +
    "fn main {\n" +
    "  println(\"你好，世界！\")\n" +
    "  println(add(1, 2))\n" +
    "}\n",
  ))
  cases.push((
    "控制流与模式",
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
    "fn with_defer() -> Unit {\n" +
    "  defer ignore(1)\n" +
    "  errdefer ignore(2)\n" +
    "  ignore(3)\n" +
    "}\n",
  ))
  cases
}

///|
fn mbt_snapshot_invalid_cases() -> Array[(String, String)] {
  let cases : Array[(String, String)] = []
  cases.push(("未闭合字符串", "fn main { println(\"缺少结束引号) }\n"))
  cases.push(("缺少表达式", "fn main { let x = }\n"))
  cases
}

///|
fn mbt_snapshot_parse_ok(file : String, source : String) -> @ast.PackageNode {
  try {
    parse_mbt(file, source)
  } catch {
    @pub.CompileError(diag) => abort(@pub.format_diagnostic(diag))
  }
}

///|
fn mbt_snapshot_diagnostic_of(file : String, source : String) -> @pub.Diagnostic {
  try {
    ignore(parse_mbt(file, source))
    abort("非法样例未产生诊断：" + file)
  } catch {
    @pub.CompileError(diag) => diag
  }
}

///|
fn mbt_snapshot_legal_text() -> String {
  let builder = StringBuilder()
  builder.write_string("# MoonBit 统一语法树快照\n")
  for entry in mbt_snapshot_legal_cases() {
    let (name, source) = entry
    let first = @ast.snapshot_package(mbt_snapshot_parse_ok("快照.mbt", source))
    let second = @ast.snapshot_package(mbt_snapshot_parse_ok("快照.mbt", source))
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
fn mbt_snapshot_invalid_text() -> String {
  let builder = StringBuilder()
  builder.write_string("# MoonBit 非法样例诊断快照\n")
  for entry in mbt_snapshot_invalid_cases() {
    let (name, source) = entry
    let first = @ast.snapshot_diagnostic(
      mbt_snapshot_diagnostic_of("非法快照.mbt", source),
    )
    let second = @ast.snapshot_diagnostic(
      mbt_snapshot_diagnostic_of("非法快照.mbt", source),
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
test "MoonBit 统一语法树规范快照" {
  let actual = mbt_snapshot_legal_text()
  let baseline = mbt_snapshot_read("src/编译器/语法树/MoonBit/快照/规范构造.snap")
  if actual != baseline {
    abort("MoonBit 规范构造快照与基线不一致。")
  }
}

///|
test "MoonBit 非法样例诊断快照" {
  let actual = mbt_snapshot_invalid_text()
  let baseline = mbt_snapshot_read("src/编译器/语法树/MoonBit/快照/非法样例.snap")
  if actual != baseline {
    abort("MoonBit 非法样例快照与基线不一致。")
  }
}
