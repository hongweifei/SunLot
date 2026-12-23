///|
fn lex_contains(items : Array[String], target : String) -> Bool {
  for item in items {
    if item == target {
      return true
    }
  }
  false
}

///|
fn lex_approx(left : Double, right : Double) -> Bool {
  let diff = left - right
  (if diff < 0.0 { -diff } else { diff }) < 0.000001
}

///|
test "字符类别判定" {
  assert_eq(is_han('甲'), true)
  assert_eq(is_han('a'), false)
  assert_eq(is_han('1'), false)
  assert_eq(is_ascii_digit('0'), true)
  assert_eq(is_ascii_digit('9'), true)
  assert_eq(is_ascii_digit('十'), false)
  assert_eq(is_ascii_letter('A'), true)
  assert_eq(is_ascii_letter('z'), true)
  assert_eq(is_ascii_letter('甲'), false)
  assert_eq(is_ascii_ident_continue('_'), true)
  assert_eq(is_ascii_ident_continue('8'), true)
  assert_eq(is_ascii_ident_continue('-'), false)
  assert_eq(is_inline_space(' '), true)
  assert_eq(is_inline_space('\t'), true)
  assert_eq(is_inline_space('\n'), true)
  assert_eq(is_inline_space('　'), true)
  assert_eq(is_inline_space('甲'), false)
  assert_eq(is_chinese_numeral_char('零'), true)
  assert_eq(is_chinese_numeral_char('两'), true)
  assert_eq(is_chinese_numeral_char('亿'), true)
  assert_eq(is_chinese_numeral_char('点'), true)
  assert_eq(is_chinese_numeral_char('十'), true)
  assert_eq(is_chinese_numeral_char('甲'), false)
}

test "中文整数解析覆盖常见进位与补零规则" {
  assert_eq(parse_chinese_integer(""), None)
  assert_eq(parse_chinese_integer("零"), Some(0L))
  assert_eq(parse_chinese_integer("一"), Some(1L))
  assert_eq(parse_chinese_integer("两"), Some(2L))
  assert_eq(parse_chinese_integer("九"), Some(9L))
  assert_eq(parse_chinese_integer("十"), Some(10L))
  assert_eq(parse_chinese_integer("十二"), Some(12L))
  assert_eq(parse_chinese_integer("二十"), Some(20L))
  assert_eq(parse_chinese_integer("四十二"), Some(42L))
  assert_eq(parse_chinese_integer("一百"), Some(100L))
  assert_eq(parse_chinese_integer("一百零五"), Some(105L))
  assert_eq(parse_chinese_integer("一百一十"), Some(110L))
  assert_eq(parse_chinese_integer("一千零一"), Some(1001L))
  assert_eq(parse_chinese_integer("一万零三"), Some(10003L))
  assert_eq(parse_chinese_integer("一亿三千万"), Some(130000000L))
  assert_eq(parse_chinese_integer("一万亿"), Some(1000000000000L))
  assert_eq(parse_chinese_integer("十万"), Some(100000L))
  assert_eq(parse_chinese_integer("一二三"), Some(123L))
  assert_eq(parse_chinese_integer("百"), None)
  assert_eq(parse_chinese_integer("十十"), None)
  assert_eq(parse_chinese_integer("一二"), Some(12L))
  assert_eq(parse_chinese_integer("甲"), None)
  assert_eq(parse_chinese_integer("一甲"), None)
}

test "中文数字字面量解析与字形错误" {
  match parse_chinese_number_literal("示例.sun", "四十二", zhenduan_pos(), "四十二") {
    NumberLiteral::Int(value) => assert_eq(value, 42)
    _ => assert_true(false)
  }
  match parse_chinese_number_literal("示例.sun", "三点五", zhenduan_pos(), "三点五") {
    NumberLiteral::Float(value) => assert_eq(lex_approx(value, 3.5), true)
    _ => assert_true(false)
  }
  let err = try {
    ignore(parse_chinese_number_literal("示例.sun", "一点", zhenduan_pos(), "一点"))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match err {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
    None => assert_true(false)
  }
  let err2 = try {
    ignore(parse_chinese_number_literal("示例.sun", "三点四点", zhenduan_pos(), "三点四点"))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match err2 {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
    None => assert_true(false)
  }
  let err3 = try {
    ignore(parse_chinese_number_literal("示例.sun", "点五", zhenduan_pos(), "点五"))
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match err3 {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
    None => assert_true(false)
  }
}

///|
/// 测试用源位置构造辅助。
fn zhenduan_pos() -> @pub.SourcePos {
  @pub.position(1, 1)
}

test "函数名预登记包含下划线名称" {
  let names = collect_registered_function_names(
    "求和函数接受甲（整数）。\n" +
    "运行库_分配函数接受字节数（长整数）。\n" +
    "停机由外部提供，外部名是“exit”。\n" +
    "无名函数接受甲（整数）：返回甲。\n",
  )
  assert_eq(lex_contains(names, "求和"), true)
  assert_eq(lex_contains(names, "运行库_分配"), true)
  assert_eq(lex_contains(names, "停机"), true)
  assert_eq(lex_contains(names, "无名"), false)
}

test "扫描器游标、位置、标记与子串" {
  let scanner = Scanner::new("游标.sun", "甲\r\n乙")
  assert_eq(scanner.position().line, 1)
  assert_eq(scanner.position().column, 1)
  assert_eq(scanner.offset(), 0)
  assert_eq(scanner.char_count(), 4)
  assert_eq(scanner.peek_raw(), Some('甲'))
  assert_eq(scanner.char_at(0), Some('甲'))
  assert_eq(scanner.char_at(-1), None)
  assert_eq(scanner.char_at(99), None)
  assert_eq(scanner.substring(0, 1), "甲")
  let saved = scanner.mark()
  assert_eq(scanner.advance_raw(), Some('甲'))
  assert_eq(scanner.position().line, 1)
  assert_eq(scanner.position().column, 2)
  assert_eq(scanner.advance_raw(), Some('\n'))
  assert_eq(scanner.position().line, 2)
  assert_eq(scanner.position().column, 1)
  assert_eq(scanner.advance_raw(), Some('乙'))
  assert_eq(scanner.at_end(), true)
  assert_eq(scanner.advance_raw(), None)
  assert_eq(scanner.peek_raw(), None)
  scanner.restore(saved)
  assert_eq(scanner.position().line, 1)
  assert_eq(scanner.position().column, 1)
  scanner.advance_count(1)
  assert_eq(scanner.offset(), 1)
}

test "文本匹配与消费方法" {
  let scanner = Scanner::new("匹配.sun", "  甲乙 丙")
  assert_eq(scanner.starts_text_raw("  "), true)
  assert_eq(scanner.starts_text_at(2, "甲乙"), true)
  assert_eq(scanner.starts_text_at(20, "甲"), false)
  assert_eq(scanner.at_char_raw(' '), true)
  assert_eq(scanner.at_char('甲'), true)
  assert_eq(scanner.skip_space() == (), true)
  assert_eq(scanner.position().column, 3)
  assert_eq(scanner.at_char('甲'), true)
  assert_eq(scanner.at_char_raw(' '), false)
  assert_eq(scanner.at_text("甲乙"), true)
  assert_eq(scanner.at_text_no_trivia("甲乙"), true)
  assert_eq(scanner.consume_text("甲"), true)
  assert_eq(scanner.consume_char_if('乙'), true)
  assert_eq(scanner.at_char_raw(' '), true)
  assert_eq(scanner.consume_char_raw(' '), true)
  assert_eq(scanner.at_char('丙'), true)
  assert_eq(scanner.consume_char_if('丙'), true)
  assert_eq(scanner.at_end(), true)
  let err = try {
    scanner.expect_text("丁", @pub.SL_SYNTAX, "此处应为「丁」。")
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match err {
    Some(diag) => assert_eq(diag.code, @pub.SL_SYNTAX)
    None => assert_true(false)
  }
}

test "注释、附注与空白跳过" {
  let scanner = Scanner::new(
    "注释.sun",
    "# 整行注释\n甲（外层附注（内层附注））乙// 行尾注释\n丙",
  )
  scanner.skip_trivia()
  assert_eq(scanner.peek_raw(), Some('甲'))
  ignore(scanner.advance_raw())
  scanner.skip_trivia()
  assert_eq(scanner.peek_raw(), Some('乙'))
  ignore(scanner.advance_raw())
  scanner.skip_trivia()
  assert_eq(scanner.peek_raw(), Some('丙'))
  assert_eq(scanner.at_end_trivia(), false)
  ignore(scanner.advance_raw())
  assert_eq(scanner.at_end_trivia(), true)
  let empty_scanner = Scanner::new("空.sun", "  \n# 注释\n")
  assert_eq(empty_scanner.at_end_trivia(), true)
}

test "名称扫描：已登记优先、终止词、完整名称与 ASCII" {
  let scanner = Scanner::new("名称.sun", "甲加乙")
  scanner.register_name("甲")
  scanner.register_name("乙")
  assert_eq(scanner.parse_identifier([]), "甲")
  assert_eq(scanner.consume_text("加"), true)
  assert_eq(scanner.parse_identifier([]), "乙")
  assert_eq(scanner.parse_identifier([]), "")

  let stop_scanner = Scanner::new("停止.sun", "甲乙丙")
  assert_eq(stop_scanner.parse_identifier(["乙"]), "甲")

  let long_scanner = Scanner::new("完整.sun", "被除数（整数）、乙")
  assert_eq(long_scanner.parse_long_name(["（", "、"]), "被除数")
  assert_eq(long_scanner.consume_char_raw('（'), true)
  assert_eq(long_scanner.parse_long_name(["）"]), "整数")
  assert_eq(long_scanner.consume_char_raw('）'), true)
  assert_eq(long_scanner.consume_char_raw('、'), true)
  assert_eq(long_scanner.parse_long_name(["、"]), "乙")

  let ascii_scanner = Scanner::new("英文.sun", "parse_value 名字")
  assert_eq(ascii_scanner.parse_any_name([]), "parse_value")
  assert_eq(ascii_scanner.parse_ascii_identifier(), "")
  let mixed_scanner = Scanner::new("混合.sun", "名称甲")
  assert_eq(mixed_scanner.parse_any_name([]), "名称甲")
}

test "转义序列解析与错误" {
  let source = "\\n\\r\\t\\\\\\“\\”\\‘\\’\\［\\］"
  let scanner = Scanner::new("转义.sun", source)
  let expected = ['\n', '\r', '\t', '\\', '“', '”', '‘', '’', '［', '］']
  for ch in expected {
    ignore(scanner.advance_raw())
    assert_eq(scanner.parse_escape(), ch)
  }
  let bad_scanner = Scanner::new("坏转义.sun", "\\x")
  ignore(bad_scanner.advance_raw())
  let bad = try {
    ignore(bad_scanner.parse_escape())
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match bad {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_ESCAPE)
    None => assert_true(false)
  }
  let empty_scanner = Scanner::new("断转义.sun", "\\")
  ignore(empty_scanner.advance_raw())
  let incomplete = try {
    ignore(empty_scanner.parse_escape())
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match incomplete {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_ESCAPE)
    None => assert_true(false)
  }
}

test "阿拉伯数字、十六进制、小数、指数与中文数字扫描" {
  let scanner = Scanner::new("数字.sun", "42 2147483648 9999999999999999999 3.14 1e2 0x1F 四十二 三点五 零址")
  match scanner.try_parse_number() {
    Some(NumberLiteral::Int(value)) => assert_eq(value, 42)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::Int64(value)) => assert_eq(value, 2147483648L)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::UInt64(value)) => assert_eq(value, 9999999999999999999UL)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::Float(value)) => assert_eq(lex_approx(value, 3.14), true)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::Float(value)) => assert_eq(lex_approx(value, 100.0), true)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::Int(value)) => assert_eq(value, 31)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::Int(value)) => assert_eq(value, 42)
    _ => assert_true(false)
  }
  match scanner.try_parse_number() {
    Some(NumberLiteral::Float(value)) => assert_eq(lex_approx(value, 3.5), true)
    _ => assert_true(false)
  }
  assert_eq(scanner.try_parse_number(), None)
  assert_eq(scanner.parse_identifier([]), "零址")
  let end_scanner = Scanner::new("结束.sun", "")
  assert_eq(end_scanner.try_parse_number(), None)
}

test "数字字面量错误与下划线" {
  let grouped = Scanner::new("分组.sun", "1_000_000")
  match grouped.try_parse_number() {
    Some(NumberLiteral::Int(value)) => assert_eq(value, 1000000)
    _ => assert_true(false)
  }
  let hex_bad = Scanner::new("十六.sun", "0x")
  let err = try {
    ignore(hex_bad.try_parse_number())
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match err {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
    None => assert_true(false)
  }
  let huge = Scanner::new("超大.sun", "99999999999999999999")
  let err2 = try {
    ignore(huge.try_parse_number())
    None
  } catch {
    @pub.CompileError(diag) => Some(diag)
  }
  match err2 {
    Some(diag) => assert_eq(diag.code, @pub.SL_INVALID_NUMBER)
    None => assert_true(false)
  }
  let large_hex = Scanner::new("大十六.sun", "0xFFFFFFFFFFFFFFFF")
  match large_hex.try_parse_number() {
    Some(NumberLiteral::UInt64(value)) => assert_eq(value, 18446744073709551615UL)
    _ => assert_true(false)
  }
}

test "行缩进与下一非空行缩进" {
  let scanner = Scanner::new("缩进.sun", "甲\n    乙\n\n  丙")
  assert_eq(scanner.line_indent(1), 0)
  assert_eq(scanner.line_indent(2), 4)
  assert_eq(scanner.line_indent(3), 0)
  assert_eq(scanner.line_indent(4), 2)
  assert_eq(scanner.next_line_indent(), (false, 0))
  ignore(scanner.advance_raw())
  let (has_next, indent) = scanner.next_line_indent()
  assert_eq(has_next, true)
  assert_eq(indent, 4)
  assert_eq(scanner.position().line, 1)
  let no_next = Scanner::new("无下一行.sun", "甲")
  assert_eq(no_next.next_line_indent(), (false, 0))
  let tail = Scanner::new("结尾.sun", "甲\n   ")
  ignore(tail.advance_raw())
  assert_eq(tail.next_line_indent(), (false, 0))
}

test "默认终止词表包含结构关键字" {
  let stops = default_name_stops()
  assert_eq(lex_contains(stops, "的"), true)
  assert_eq(lex_contains(stops, "分为"), true)
  assert_eq(lex_contains(stops, "由"), true)
  assert_eq(lex_contains(stops, "特质"), true)
  assert_eq(lex_contains(stops, "没有字段"), true)
  assert_eq(lex_contains(stops, "返回"), true)
}
