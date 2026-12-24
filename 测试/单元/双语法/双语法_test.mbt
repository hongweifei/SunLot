///|
/// 跨包双语法一致性测试：只使用 `sunlot/编译器/语法树/入口` 与 `sunlot/编译器/语义` 的公开接口。
/// 两侧统一语法树在忽略 `NodeMeta` 与表层调用句式字段后逐项比较；
/// 类型检查与接口摘要比较语义结果；非法样例比较诊断类别。

fn ds_dummy_meta() -> @ast.NodeMeta {
  @ast.meta("归一化", @ast.SourceLang::SunLot, 1, 1, 1, 1)
}

///|
/// 去掉 Debug 文本中的 meta 块与表层调用句式字段，得到忽略元信息的结构文本。
fn ds_strip_surface(text : String) -> String {
  let chars = text.to_array()
  let builder = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    // 跳过 `meta: { ... }` 块（花括号成对匹配）。
    if i + 7 <= chars.length() &&
      String::from_array(chars[i:i + 7]) == "meta: {" {
      let mut depth = 0
      let mut j = i + 6
      while j < chars.length() {
        if chars[j] == '{' {
          depth = depth + 1
        } else if chars[j] == '}' {
          depth = depth - 1
          if depth == 0 {
            j = j + 1
            break
          }
        }
        j = j + 1
      }
      // 规则化删除 meta 块后的逗号、换行与缩进，保持两侧一致。
      i = j
      while i < chars.length() &&
        (chars[i] == ',' || chars[i] == '\n' || chars[i] == '\r' ||
          chars[i] == ' ' || chars[i] == '\t') {
        i = i + 1
      }
      continue
    }
    // 调用句式属于表层信息：跨语法比较时将 style 字段移除。
    if i + 7 <= chars.length() &&
      String::from_array(chars[i:i + 7]) == "style: " {
      while i < chars.length() && chars[i] != ',' && chars[i] != '\n' {
        i = i + 1
      }
      if i < chars.length() && chars[i] == ',' {
        i = i + 1
      }
      continue
    }
    // SunLot 参数默认可改写，MoonBit 语法面不提供参数 mut 标注；比较结构时忽略该表层标记。
    if i + 8 <= chars.length() &&
      String::from_array(chars[i:i + 8]) == "is_mut: " {
      while i < chars.length() && chars[i] != ',' && chars[i] != '\n' {
        i = i + 1
      }
      if i < chars.length() && chars[i] == ',' {
        i = i + 1
      }
      continue
    }
    // MoonBit 类型名与构造子名按公开惯例带 T/V 前缀，中文表层不带；
    // 统一语法树结构比较时在字符串字面量内归一化该前缀（仅对非 ASCII 名称）。
    if chars[i] == '"' {
      let mut j = i + 1
      while j < chars.length() && chars[j] != '"' {
        if chars[j] == '\\' && j + 1 < chars.length() {
          j = j + 2
        } else {
          j = j + 1
        }
      }
      if j < chars.length() {
        let content_start = i + 1
        let content_len = j - content_start
        let first = if content_len >= 1 { chars[content_start] } else { '\u{0}' }
        let second = if content_len >= 2 { chars[content_start + 1] } else { '\u{0}' }
        if (first == 'T' || first == 'V' || first == 'P') && second.to_int() > 127 {
          builder.write_char('"')
          let mut k = content_start + 1
          while k < j {
            builder.write_char(chars[k])
            k = k + 1
          }
          builder.write_char('"')
          i = j + 1
          continue
        }
      }
    }
    builder.write_char(chars[i])
    i = i + 1
  }
  builder.to_string()
}

///|
/// 把尾部的条件或匹配语句规范为表达式尾，使两种语法的值尾结构一致。
fn ds_normalize_value_tail(block : @ast.Block) -> @ast.Block {
  if block.tail is Some(_) || block.stmts.length() == 0 {
    return block
  }
  let last = block.stmts[block.stmts.length() - 1]
  let tail : @ast.Expr? = match last.kind {
    @ast.StmtKind::If(if_stmt) =>
      Some(@ast.expr(
        @ast.ExprKind::IfExpr({
          condition: if_stmt.condition,
          then_block: if_stmt.then_block,
          else_block: if_stmt.else_block,
          meta: if_stmt.meta,
        }),
        if_stmt.meta,
      ))
    @ast.StmtKind::Match(match_stmt) => {
      let arms : Array[@ast.MatchArm] = []
      for arm in match_stmt.arms {
        arms.push({
          pattern: arm.pattern,
          guard_expr: arm.guard_expr,
          body: @ast.expr(@ast.ExprKind::BlockExpr(arm.body), arm.body.meta),
          meta: arm.meta,
        })
      }
      Some(@ast.expr(
        @ast.ExprKind::MatchExpr({
          scrutinee: match_stmt.scrutinee,
          arms,
          meta: match_stmt.meta,
        }),
        match_stmt.meta,
      ))
    }
    _ => None
  }
  match tail {
    Some(value) => {
      let stmts : Array[@ast.Stmt] = []
      for index in 0..<(block.stmts.length() - 1) {
        stmts.push(block.stmts[index])
      }
      { ..block, stmts, tail: Some(value) }
    }
    None => block
  }
}

///|
/// 把尾部条件或匹配语句转换为表达式语句。
fn ds_tail_statement_as_expr_stmt(stmt : @ast.Stmt) -> @ast.Stmt {
  let tail : @ast.Expr? = match stmt.kind {
    @ast.StmtKind::If(if_stmt) =>
      Some(@ast.expr(
        @ast.ExprKind::IfExpr({
          condition: if_stmt.condition,
          then_block: if_stmt.then_block,
          else_block: if_stmt.else_block,
          meta: if_stmt.meta,
        }),
        if_stmt.meta,
      ))
    @ast.StmtKind::Match(match_stmt) => {
      let arms : Array[@ast.MatchArm] = []
      for arm in match_stmt.arms {
        arms.push({
          pattern: arm.pattern,
          guard_expr: arm.guard_expr,
          body: @ast.expr(@ast.ExprKind::BlockExpr(arm.body), arm.body.meta),
          meta: arm.meta,
        })
      }
      Some(@ast.expr(
        @ast.ExprKind::MatchExpr({
          scrutinee: match_stmt.scrutinee,
          arms,
          meta: match_stmt.meta,
        }),
        match_stmt.meta,
      ))
    }
    _ => None
  }
  match tail {
    Some(expr_value) =>
      @ast.stmt(@ast.StmtKind::ExprStmt(expr_value), stmt.meta)
    None => stmt
  }
}

///|
/// 将根包规范为程序级结构：SunLot 顶层声明/语句与 MoonBit 主函数体置于同一层次。
fn ds_canonical_package(pkg : @ast.PackageNode) -> @ast.PackageNode {
  let meta = ds_dummy_meta()
  let items : Array[@ast.TopItem] = []
  for item_index, item in pkg.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) if decl.kind == @ast.FunctionKind::Main =>
        match decl.body {
          Some(raw_body) => {
            let body = ds_normalize_value_tail(raw_body)
            for stmt in body.stmts {
              items.push(@ast.TopItem::{
                kind: @ast.TopItemKind::Statement(stmt),
                meta,
              })
            }
            match body.tail {
              Some(tail) =>
                items.push(@ast.TopItem::{
                  kind: @ast.TopItemKind::Statement(@ast.stmt(
                    @ast.StmtKind::ExprStmt(tail),
                    meta,
                  )),
                  meta,
                })
              None => ()
            }
          }
          None => ()
        }
      @ast.TopItemKind::VarDecl(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Statement(@ast.stmt(
            @ast.StmtKind::VarDecl(decl),
            meta,
          )),
          meta,
        })
      @ast.TopItemKind::ConstDecl(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Statement(@ast.stmt(
            @ast.StmtKind::ConstDecl(decl),
            meta,
          )),
          meta,
        })
      @ast.TopItemKind::Import(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Import(decl),
          meta,
        })
      @ast.TopItemKind::Function(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Function({
            ..decl,
            body: match decl.body {
              Some(body) => Some(ds_normalize_value_tail(body))
              None => None
            },
          }),
          meta,
        })
      @ast.TopItemKind::Statement(stmt) => {
        let normalized = if item_index + 1 == pkg.items.length() {
          ds_tail_statement_as_expr_stmt(stmt)
        } else {
          stmt
        }
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Statement(normalized),
          meta,
        })
      }
      @ast.TopItemKind::Struct(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Struct(decl),
          meta,
        })
      @ast.TopItemKind::Enum(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Enum(decl),
          meta,
        })
      @ast.TopItemKind::ErrorType(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::ErrorType(decl),
          meta,
        })
      @ast.TopItemKind::Trait(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Trait(decl),
          meta,
        })
      @ast.TopItemKind::Impl(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Impl(decl),
          meta,
        })
      @ast.TopItemKind::TypeAlias(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::TypeAlias(decl),
          meta,
        })
      @ast.TopItemKind::Using(_) => ()
      @ast.TopItemKind::ModuleInit(block) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::ModuleInit(block),
          meta,
        })
      @ast.TopItemKind::Test(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::Test(decl),
          meta,
        })
      @ast.TopItemKind::PublicList(names) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::PublicList(names),
          meta,
        })
      @ast.TopItemKind::RefinedType(decl) =>
        items.push(@ast.TopItem::{
          kind: @ast.TopItemKind::RefinedType(decl),
          meta,
        })
    }
  }
  @ast.PackageNode::{ name: Some("主包"), items, meta }
}

fn ds_normalized_ast(pkg : @ast.PackageNode) -> String {
  ds_strip_surface(@debug.to_string(ds_canonical_package(pkg)))
}

fn ds_parse_one(file : String, source : String) -> @ast.PackageNode {
  let out = @entry.parse_package(
    "主包",
    [@entry.SourceFileInput::{ file, source }],
    @entry.default_parse_config(),
  )
  if !out.success {
    let msg = if out.diagnostics.length() > 0 {
      out.diagnostics[0].code + ":" + out.diagnostics[0].message
    } else {
      "无诊断"
    }
    abort("解析失败〔" + file + "〕：" + msg)
  }
  out.package
}

fn ds_analyze_as(pkg : @ast.PackageNode, module_name : String, package_name : String) -> @sem.SemanticOutput {
  match @check.analyze_package_parts(
    pkg,
    module_name,
    package_name,
    [],
    @builtin.builtin_type_rules(),
  ) {
    Ok(out) => out
    Err(diags) => {
      let msg = if diags.length() > 0 { diags[0].code + ":" + diags[0].message } else { "无诊断" }
      abort("语义分析失败：" + msg)
    }
  }
}

fn ds_analyze(pkg : @ast.PackageNode) -> @sem.SemanticOutput {
  ds_analyze_as(pkg, "示例", "主包")
}

///|
/// 语义摘要：只保留与表面语法无关的函数/类型/值签名与声明结果。
fn ds_semantic_summary(out : @sem.SemanticOutput) -> String {
  let builder = StringBuilder()
  let summary = out.interface_summary
  builder.write_string("success=" + (if out.success { "true" } else { "false" }) + "\n")
  builder.write_string("deps=" + summary.dependencies.join(",") + "\n")
  for f in summary.functions {
    builder.write_string("fn " + f.name + " : " + f.signature + "\n")
  }
  for value in summary.values {
    builder.write_string("val " + value.name + " : " + value.signature + "\n")
  }
  for ty in summary.types {
    builder.write_string("type " + ty.name + " " + ty.kind + " " + ty.signature + "\n")
  }
  for err in summary.error_types {
    builder.write_string("err " + err.name + " " + err.signature + "\n")
  }
  for tr in summary.traits {
    builder.write_string("trait " + tr.name + "\n")
  }
  builder.to_string()
}

fn ds_lines(text : String) -> Array[String] {
  let chars = text.to_array()
  let lines : Array[String] = []
  let buf = StringBuilder()
  for ch in chars {
    if ch == '\n' {
      lines.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  lines.push(buf.to_string())
  lines
}

fn ds_assert_pair(name : String, sun_src : String, mbt_src : String) -> Unit raise {
  let sun_pkg = ds_parse_one(name + ".sun", sun_src)
  let mbt_pkg = ds_parse_one(name + ".mbt", mbt_src)
  let sun_norm = ds_normalized_ast(sun_pkg)
  let mbt_norm = ds_normalized_ast(mbt_pkg)
  if sun_norm != mbt_norm {
    let left = ds_lines(sun_norm)
    let right = ds_lines(mbt_norm)
    let mut diff_at = -1
    let mut k = 0
    while k < left.length() && k < right.length() {
      if left[k] != right[k] {
        diff_at = k
        break
      }
      k = k + 1
    }
    if diff_at < 0 { diff_at = if left.length() < right.length() { left.length() } else { right.length() } }
    let mut lstart = diff_at - 4
    if lstart < 0 { lstart = 0 }
    let mut lend = diff_at + 5
    if lend > left.length() { lend = left.length() }
    let mut rstart = diff_at - 4
    if rstart < 0 { rstart = 0 }
    let mut rend = diff_at + 5
    if rend > right.length() { rend = right.length() }
    fail("双语法结构不一致〔" + name + "〕首个差异行 " + diff_at.to_string() +
      "\nSunLot:\n" + left[lstart:lend].join("\n") +
      "\nMoonBit:\n" + right[rstart:rend].join("\n"))
  }
  let sun_sem = ds_analyze(sun_pkg)
  let mbt_sem = ds_analyze(mbt_pkg)
  assert_eq(sun_sem.success, true)
  assert_eq(mbt_sem.success, true)
  assert_eq(ds_semantic_summary(sun_sem), ds_semantic_summary(mbt_sem))
}

test "双语法对等：输出、算术、记录、枚举、控制流、插值" {
  ds_assert_pair(
    "字符串输出",
    "输出“你好，世界！”\n",
    "fn main { println(\"你好，世界！\") }\n",
  )
  ds_assert_pair(
    "函数求和",
    "求和函数接受甲（整数）、乙（整数），返回类型为整数：返回甲加乙。\n" +
    "甲（整数）为十二。乙（整数）为三十。合计（整数）为甲、乙的求和。输出合计。\n",
    "fn 求和(甲 : Int32, 乙 : Int32) -> Int32 { return 甲 + 乙 }\n" +
    "fn main { let mut 甲 : Int32 = 12; let mut 乙 : Int32 = 30; let mut 合计 : Int32 = 求和(甲, 乙); println(合计) }\n",
  )
  ds_assert_pair(
    "记录字段",
    "人员由姓名（文本）、年龄（整数）组成。\n" +
    "人员对象（人员）为人员：姓名为“张三”、年龄为十八。输出人员对象的姓名。输出人员对象的年龄。\n",
    "struct T人员 { mut 姓名 : String; mut 年龄 : Int32 }\n" +
    "fn main { let mut 人员对象 : T人员 = T人员::{ 姓名: \"张三\", 年龄: 18 }; println(人员对象.姓名); println(人员对象.年龄) }\n",
  )
  ds_assert_pair(
    "条件控制",
    "合计（整数）为0。序号（整数）为一。\n" +
    "当序号小于等于三时：\n    合计增加序号，\n    序号增加一。\n" +
    "如果合计等于六：输出“正确”；否则：输出“错误”。\n",
    "fn main { let mut 合计 : Int32 = 0; let mut 序号 : Int32 = 1; " +
    "while 序号 <= 3 { 合计 = 合计 + 序号; 序号 = 序号 + 1 }; " +
    "if 合计 == 6 { println(\"正确\") } else { println(\"错误\") } }\n",
  )
  ds_assert_pair(
    "文本插值",
    "合计（整数）为四十二。输出“合计为［合计］。”\n",
    "fn main { let mut 合计 : Int32 = 42; println(\"合计为\\{合计}。\") }\n",
  )
}

test "四类句式与 MoonBit 直接调用语义一致" {
  let sun_src =
    "相加函数接受甲（整数）、乙（整数），返回甲加乙。\n" +
    "问候函数返回“你好”。\n" +
    "问候值（函数类型返回文本）为取问候的函数值。输出十、四的相加。以六、七求相加，记作结果（整数）。输出结果。求问候值。相加八、九。\n"
  let pkg = ds_parse_one("四类句式.sun", sun_src)
  let styles : Array[String] = []
  let found : Array[Int] = [0]
  fn scan_expr(e : @ast.Expr, styles : Array[String], found : Array[Int]) -> Unit {
    match e.kind {
      @ast.ExprKind::Call(call) => {
        let style_text = match call.style {
          @ast.CallStyle::Direct => "Direct"
          @ast.CallStyle::Patient => "Patient"
          @ast.CallStyle::Evaluation => "Evaluation"
          @ast.CallStyle::Instrument => "Instrument"
          @ast.CallStyle::VerbObject => "VerbObject"
          @ast.CallStyle::Method => "Method"
          @ast.CallStyle::Constructor => "Constructor"
        }
        styles.push(style_text)
        found[0] = found[0] + 1
        scan_expr(call.callee, styles, found)
        for arg in call.args { scan_expr(arg, styles, found) }
      }
      @ast.ExprKind::Binary(b) => {
        scan_expr(b.left, styles, found)
        scan_expr(b.right, styles, found)
      }
      _ => ()
    }
  }
  for item in pkg.items {
    match item.kind {
      @ast.TopItemKind::Statement(stmt) =>
        match stmt.kind {
          @ast.StmtKind::Display(args) =>
            for arg in args { scan_expr(arg, styles, found) }
          @ast.StmtKind::Evaluate(expr) | @ast.StmtKind::ExprStmt(expr) =>
            scan_expr(expr, styles, found)
          @ast.StmtKind::VarDecl(decl) =>
            match decl.value {
              Some(value) => scan_expr(value, styles, found)
              None => ()
            }
          _ => ()
        }
      @ast.TopItemKind::VarDecl(decl) =>
        match decl.value {
          Some(value) => scan_expr(value, styles, found)
          None => ()
        }
      _ => ()
    }
  }
  assert_true(found[0] >= 4)
  assert_true(styles.contains("Patient"))
  assert_true(styles.contains("Evaluation"))
  assert_true(styles.contains("Instrument"))
  assert_true(styles.contains("VerbObject"))
  // 语义结果与等价 MoonBit 程序一致。
  let mbt_src =
    "fn 相加(甲 : Int32, 乙 : Int32) -> Int32 { return 甲 + 乙 }\n" +
    "fn 问候() -> String { return \"你好\" }\n" +
    "fn main { println(相加(10, 4)); let mut 结果 : Int32 = 相加(6, 7); println(结果); println(问候()); ignore(相加(8, 9)) }\n"
  let mbt_pkg = ds_parse_one("四类句式.mbt", mbt_src)
  let sun_sem = ds_analyze(pkg)
  let mbt_sem = ds_analyze(mbt_pkg)
  assert_eq(ds_semantic_summary(sun_sem), ds_semantic_summary(mbt_sem))
}
