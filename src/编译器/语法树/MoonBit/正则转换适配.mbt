///|
/// 正则转换适配：MoonBit 正则模式文本与捕获绑定收集。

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
fn mb_regex_pattern_with_captures(
  file : String,
  source : String,
  pat : @mb_ast.RegexPattern,
  captures : Array[@ast.RegexCaptureBinding],
) -> String raise @pub.CompileError {
  match pat {
    @mb_ast.RegexPattern::Alias(pat~, binder~, loc~) => {
      let inner = mb_regex_pattern_with_captures(
        file, source, pat, captures,
      )
      captures.push({
        name: binder.name,
        pattern: inner,
        meta: mb_meta(file, source, loc),
      })
      inner
    }
    @mb_ast.RegexPattern::Literal(lit~, ..) => lit
    @mb_ast.RegexPattern::Sequence(pat1~, pat2~, ..) =>
      mb_regex_pattern_with_captures(file, source, pat1, captures) +
      mb_regex_pattern_with_captures(file, source, pat2, captures)
    @mb_ast.RegexPattern::Alternation(pat1~, pat2~, ..) =>
      "(" +
      mb_regex_pattern_with_captures(file, source, pat1, captures) +
      "|" +
      mb_regex_pattern_with_captures(file, source, pat2, captures) +
      ")"
    @mb_ast.RegexPattern::BytesLiteral(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "字节正则匹配")
    @mb_ast.RegexPattern::Reference(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "命名正则引用")
  }
}
