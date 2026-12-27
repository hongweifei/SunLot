///|
/// 正则转换适配：MoonBit 正则模式文本与捕获绑定收集。

///|
/// 统计嵌套文本模式中的捕获组数（跳过转义、字符类与非捕获组）。
fn regex_pattern_group_count(pattern : String) -> Int {
  let chars = pattern.to_array()
  let mut i = 0
  let mut count = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\\' {
      i = i + 2
      continue
    }
    if ch == '[' {
      i = i + 1
      while i < chars.length() && chars[i] != ']' {
        if chars[i] == '\\' {
          i = i + 1
        }
        i = i + 1
      }
      if i < chars.length() {
        i = i + 1
      }
      continue
    }
    if ch == '(' {
      let non_capture = i + 2 < chars.length() && chars[i + 1] == '?' &&
        (chars[i + 2] == ':' || chars[i + 2] == '=')
      let mut named = false
      if i + 2 < chars.length() && chars[i + 1] == '?' && chars[i + 2] == '<' {
        let mut j = i + 3
        while j < chars.length() && chars[j] != '>' {
          j = j + 1
        }
        if j < chars.length() && j > i + 3 {
          named = true
        }
      }
      if !non_capture {
        count = count + 1
      }
      let _ = named
    }
    i = i + 1
  }
  count
}

fn mb_regex_pattern_text(
  file : String,
  source : String,
  pat : @mb_ast.RegexPattern,
) -> String raise @pub.CompileError {
  match pat {
    @mb_ast.RegexPattern::Literal(lit~, ..) => lit
    @mb_ast.RegexPattern::Sequence(pat1~, pat2~, ..) =>
      mb_regex_pattern_text(file, source, pat1) +
      mb_regex_pattern_text(file, source, pat2)
    @mb_ast.RegexPattern::Alternation(pat1~, pat2~, ..) =>
      "(" + mb_regex_pattern_text(file, source, pat1) + "|" +
      mb_regex_pattern_text(file, source, pat2) + ")"
    @mb_ast.RegexPattern::Alias(pat~, ..) =>
      mb_regex_pattern_text(file, source, pat)
    @mb_ast.RegexPattern::BytesLiteral(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "字节正则匹配")
    @mb_ast.RegexPattern::Reference(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "命名正则引用")
  }
}

///|
/// 收集正则模式中的别名捕获并返回去除别名后的模式文本。
/// 每个别名被包成一个真实捕获组，组号按开括号顺序追踪。
fn mb_regex_pattern_with_captures(
  file : String,
  source : String,
  pat : @mb_ast.RegexPattern,
  captures : Array[@ast.RegexCaptureBinding],
  counter : Ref[Int],
) -> String raise @pub.CompileError {
  match pat {
    @mb_ast.RegexPattern::Alias(pat~, binder~, loc~) => {
      counter.val = counter.val + 1
      let group_index = counter.val
      let inner = mb_regex_pattern_with_captures(
        file, source, pat, captures, counter,
      )
      captures.push({
        name: binder.name,
        pattern: inner,
        group_index,
        meta: mb_meta(file, source, loc),
      })
      "(" + inner + ")"
    }
    @mb_ast.RegexPattern::Literal(lit~, ..) => {
      counter.val = counter.val + regex_pattern_group_count(lit)
      lit
    }
    @mb_ast.RegexPattern::Sequence(pat1~, pat2~, ..) =>
      mb_regex_pattern_with_captures(file, source, pat1, captures, counter) +
      mb_regex_pattern_with_captures(file, source, pat2, captures, counter)
    @mb_ast.RegexPattern::Alternation(pat1~, pat2~, ..) => {
      let left = mb_regex_pattern_with_captures(file, source, pat1, captures, counter)
      let right = mb_regex_pattern_with_captures(file, source, pat2, captures, counter)
      "(" + left + "|" + right + ")"
    }
    @mb_ast.RegexPattern::BytesLiteral(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "字节正则匹配")
    @mb_ast.RegexPattern::Reference(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "命名正则引用")
  }
}
