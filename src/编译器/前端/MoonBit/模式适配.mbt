///|
/// 把 MoonBit 解析报告转换为统一中文诊断。
fn mb_report_diagnostic(
  file : String,
  source : String,
  report : @mb_basic.Report,
) -> @pub.Diagnostic {
  let pos = mb_position(source, report.loc.start)
  @pub.diagnostic(
    file,
    source,
    pos,
    @pub.SL_SYNTAX,
    "MoonBit 源码无法通过词法或语法解析，请检查该位置附近的写法（原始信息：\{report.msg}）。",
  )
}

///|
fn mb_pattern(
  file : String,
  source : String,
  pattern : @mb_ast.Pattern,
) -> @ast.Pattern raise @pub.CompileError {
  match pattern {
    @mb_ast.Pattern::Any(loc~) => {
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Wildcard,
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Var(binder) => {
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Var(binder.name),
        meta: mb_meta(file, source, binder.loc),
      }
      result
    }
    @mb_ast.Pattern::Constant(c~, loc~) => {
      let literal = mb_constant_literal(file, source, c, loc)
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Literal(literal),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Constr(constr~, args~, loc~, ..) => {
      let package_alias = match constr.extra_info {
        @mb_ast.ConstructorExtraInfo::Package(pkg) => Some(pkg)
        @mb_ast.ConstructorExtraInfo::TypeName(type_name) => {
          let (pkg, _) = mb_type_name_parts(type_name)
          pkg
        }
        @mb_ast.ConstructorExtraInfo::TypeNameWithConstrPackage(pkg~, ..) => Some(pkg)
        @mb_ast.ConstructorExtraInfo::NoExtraInfo => None
      }
      let patterns : Array[@ast.Pattern] = []
      match args {
        None => ()
        Some(list) =>
          for arg in list.to_array() {
            patterns.push(mb_pattern(file, source, arg.pat))
          }
      }
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Constructor(constr.name.name, package_alias, patterns),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Tuple(pats~, loc~) => {
      let patterns : Array[@ast.Pattern] = []
      for item in pats.to_array() {
        patterns.push(mb_pattern(file, source, item))
      }
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Tuple(patterns),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Array(pats~, loc~) => {
      match pats {
        @mb_ast.ArrayPatterns::Closed(items) => {
          let patterns : Array[@ast.Pattern] = []
          for item in items.to_array() {
            mb_array_pattern_into(file, source, item, patterns)
          }
          let result : @ast.Pattern = {
            kind: @ast.PatternKind::Array(patterns, false),
            meta: mb_meta(file, source, loc),
          }
          result
        }
        @mb_ast.ArrayPatterns::Open(before, after, dotdot) => {
          let before_patterns : Array[@ast.Pattern] = []
          for item in before.to_array() {
            mb_array_pattern_into(file, source, item, before_patterns)
          }
          let after_patterns : Array[@ast.Pattern] = []
          for item in after.to_array() {
            mb_array_pattern_into(file, source, item, after_patterns)
          }
          let binder = match dotdot {
            @mb_ast.DotDotBinder::Binder(found) => Some(found.name)
            @mb_ast.DotDotBinder::BinderAs(found) => Some(found.name)
            _ => None
          }
          let result : @ast.Pattern = {
            kind: @ast.PatternKind::ArrayRest(
              before_patterns, after_patterns, binder,
            ),
            meta: mb_meta(file, source, loc),
          }
          result
        }
      }
    }
    @mb_ast.Pattern::Record(fields~, is_closed~, loc~) => {
      let field_patterns : Array[@ast.FieldPattern] = []
      for field in fields.to_array() {
        let sub = mb_pattern(file, source, field.pattern)
        field_patterns.push({
          name: field.label.name,
          pattern: Some(sub),
          is_pun: field.is_pun,
          meta: mb_meta(file, source, field.loc),
        })
      }
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Record(field_patterns, !is_closed),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Or(pat1~, pat2~, loc~) => {
      let left = mb_pattern(file, source, pat1)
      let right = mb_pattern(file, source, pat2)
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Or(left, right),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Alias(pat~, alias_~, loc~) => {
      let inner = mb_pattern(file, source, pat)
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::As(inner, alias_.name),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Constraint(pat~, ty~, loc~) => {
      let inner = mb_pattern(file, source, pat)
      let type_expr = mb_type(file, source, ty)
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Typed(inner, type_expr),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Range(lhs~, rhs~, kind~, loc~) => {
      let left = mb_pattern_bound_expr(file, source, lhs)
      let right = mb_pattern_bound_expr(file, source, rhs)
      let range_kind = match kind {
        @mb_ast.RangeKind::Inclusive => @ast.RangeKind::Inclusive
        @mb_ast.RangeKind::Exclusive => @ast.RangeKind::Exclusive
        @mb_ast.RangeKind::InclusiveReverse => @ast.RangeKind::Inclusive
        @mb_ast.RangeKind::ExclusiveReverse => @ast.RangeKind::Exclusive
        @mb_ast.RangeKind::InclusiveMissingEqual => @ast.RangeKind::Inclusive
      }
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Range(left, right, range_kind),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Map(loc~, ..) =>
      unsupported_node(file, source, loc, "映射模式")
    @mb_ast.Pattern::With(loc~, ..) =>
      unsupported_node(file, source, loc, "带更新的模式")
    @mb_ast.Pattern::ConstrAny(loc~, ..) =>
      unsupported_node(file, source, loc, "构造子通配模式")
    @mb_ast.Pattern::ConstrUnknown(loc~, ..) =>
      unsupported_node(file, source, loc, "构造子未知模式")
    @mb_ast.Pattern::SpecialConstr(loc~, ..) =>
      unsupported_node(file, source, loc, "特殊构造子模式")
  }
}

///|
fn mb_array_pattern_into(
  file : String,
  source : String,
  item : @mb_ast.ArrayPattern,
  patterns : Array[@ast.Pattern],
) -> Unit raise @pub.CompileError {
  match item {
    @mb_ast.ArrayPattern::Pattern(pat) =>
      patterns.push(mb_pattern(file, source, pat))
    @mb_ast.ArrayPattern::StringSpread(str~, loc~) => {
      let text = decode_string_escapes(file, source, loc, str)
      for ch in text.to_array() {
        patterns.push({
          kind: @ast.PatternKind::Literal(@ast.Literal::Char(ch)),
          meta: mb_meta(file, source, loc),
        })
      }
    }
    @mb_ast.ArrayPattern::BytesSpread(loc~, ..) =>
      unsupported_node(file, source, loc, "字节串展开数组模式")
    @mb_ast.ArrayPattern::ConstSpread(binder~, loc~, ..) =>
      patterns.push({
        kind: @ast.PatternKind::Var(binder.name),
        meta: mb_meta(file, source, loc),
      })
  }
}

fn mb_array_pattern(
  file : String,
  source : String,
  item : @mb_ast.ArrayPattern,
) -> @ast.Pattern raise @pub.CompileError {
  match item {
    @mb_ast.ArrayPattern::Pattern(pat) => mb_pattern(file, source, pat)
    @mb_ast.ArrayPattern::StringSpread(loc~, ..) =>
      unsupported_node(file, source, loc, "字符串展开数组模式")
    @mb_ast.ArrayPattern::BytesSpread(loc~, ..) =>
      unsupported_node(file, source, loc, "字节串展开数组模式")
    @mb_ast.ArrayPattern::ConstSpread(binder~, loc~, ..) => {
      let result : @ast.Pattern = {
        kind: @ast.PatternKind::Var(binder.name),
        meta: mb_meta(file, source, loc),
      }
      result
    }
  }
}

///|
fn mb_pattern_bound_expr(
  file : String,
  source : String,
  pat : @mb_ast.Pattern,
) -> @ast.Expr raise @pub.CompileError {
  match pat {
    @mb_ast.Pattern::Constant(c~, loc~) => {
      let literal = mb_constant_literal(file, source, c, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Literal(literal),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Pattern::Var(binder) => {
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Var(binder.name),
        meta: mb_meta(file, source, binder.loc),
      }
      result
    }
    _ => unsupported_node(file, source, @mb_ast.no_location, "范围模式边界")
  }
}
