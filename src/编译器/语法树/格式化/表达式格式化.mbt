///|
/// SunLot 表达式的规范文本输出。

///|
fn qualified_name_text(expr : @ast.Expr) -> String? {
  match expr.kind {
    @ast.ExprKind::Var(name) => Some(name)
    @ast.ExprKind::Member(member) => match qualified_name_text(member.object) {
      Some(prefix) => Some(prefix + "·" + member.member_name)
      None => None
    }
    _ => None
  }
}

///|
fn callee_text(
  ctx : FormatContext,
  callee : @ast.Expr,
  level : Int,
) -> String {
  match qualified_name_text(callee) {
    Some(name) => name
    None => expr_text(ctx, callee, level)
  }
}

///|
fn field_init_text(
  ctx : FormatContext,
  field : @ast.FieldInit,
  level : Int,
) -> String {
  field.name + "为" + expr_text(ctx, field.value, level)
}

///|
fn params_clause(params : Array[@ast.Param]) -> String {
  if params.length() == 0 {
    return ""
  }
  let rendered : Array[String] = []
  for param in params {
    let mut item = param.name
    match param.type_expr {
      Some(ty) => item = item + "（" + type_text(ty) + "）"
      None => ()
    }
    rendered.push(item)
  }
  "接受" + rendered.join("、")
}

///|
fn return_type_clause(return_type : @ast.TypeExpr?) -> String {
  match return_type {
    Some(ty) => "返回类型为" + type_text(ty)
    None => ""
  }
}

///|
fn closure_text(
  ctx : FormatContext,
  closure : @ast.ClosureExpr,
  level : Int,
) -> String {
  let pieces : Array[String] = []
  let params = params_clause(closure.params)
  if params.length() > 0 {
    pieces.push(params)
  }
  let ret = return_type_clause(closure.return_type)
  if ret.length() > 0 {
    pieces.push(ret)
  }
  let effect = effect_clause(closure.effect)
  if effect.length() > 0 {
    pieces.push(effect)
  }
  let shorthand = if closure.body.stmts.length() == 1 &&
    closure.body.tail is None {
    match closure.body.stmts[0].kind {
      @ast.StmtKind::Return(Some(value)) =>
        Some(expr_text(ctx, value, level))
      _ => None
    }
  } else {
    None
  }
  match shorthand {
    Some(value) => {
      pieces.push("返回" + value)
      "无名函数" + pieces.join("，")
    }
    None => {
      let header = if pieces.length() == 0 {
        "无名函数："
      } else {
        "无名函数" + pieces.join("，") + "："
      }
      header + "\n" + block_to_text(ctx, closure.body, level + 1)
    }
  }
}

///|
fn call_text(
  ctx : FormatContext,
  call : @ast.CallExpr,
  level : Int,
) -> String {
  let args : Array[String] = []
  for arg in call.args {
    args.push(expr_text(ctx, arg, level))
  }
  // 内部中文调用还原为表层句式，保证格式化往返一致。
  match call.callee.kind {
    @ast.ExprKind::Var(name) => match name {
      "__中文要么" => if args.length() == 2 {
        return "要么" + args[0] + "要么" + args[1]
      }
      "__中文属于" => if args.length() >= 2 {
        let candidates : Array[String] = []
        for i in 1..<args.length() {
          candidates.push(args[i])
        }
        return args[0] + "属于" + candidates.join("、")
      }
      "__中文类型判断" => if args.length() == 2 {
        return args[0] + "是" + args[1]
      }
      "__中文不是" => if args.length() == 2 {
        return args[0] + "不是" + args[1]
      }
      _ => ()
    }
    _ => ()
  }
  match call.style {
    @ast.CallStyle::Patient => {
      let callee = callee_text(ctx, call.callee, level)
      if args.length() == 0 {
        callee
      } else {
        args.join("、") + "的" + callee
      }
    }
    @ast.CallStyle::Instrument => {
      let callee = callee_text(ctx, call.callee, level)
      if args.length() == 0 {
        "求" + callee
      } else {
        "以" + args.join("、") + "求" + callee
      }
    }
    @ast.CallStyle::VerbObject => {
      let callee = callee_text(ctx, call.callee, level)
      callee + args.join("、")
    }
    @ast.CallStyle::Evaluation => {
      let callee = callee_text(ctx, call.callee, level)
      if args.length() == 0 {
        "求" + callee
      } else {
        "求" + args.join("、") + "的" + callee
      }
    }
    @ast.CallStyle::Direct => {
      let callee = callee_text(ctx, call.callee, level)
      if args.length() == 0 {
        match call.callee.kind {
          @ast.ExprKind::Var(name) =>
            if is_known_function(ctx, name) {
              name
            } else if qualified_name_text(call.callee) is Some(_) {
              "调用" + callee
            } else {
              "调用" + callee
            }
          _ => "调用" + callee
        }
      } else {
        "以" + args.join("、") + "求" + callee
      }
    }
    @ast.CallStyle::Constructor => {
      match (call.callee.kind, call.args.length()) {
        (@ast.ExprKind::Var("Some"), 1) =>
          "可选：有值、值为" + args[0]
        (@ast.ExprKind::Var("None"), 0) => "可选：无值"
        (@ast.ExprKind::Var("Ok"), 1) =>
          "成败：成功、值为" + args[0]
        (@ast.ExprKind::Var("Err"), 1) =>
          "成败：失败、原因为" + args[0]
        _ => {
          let callee = callee_text(ctx, call.callee, level)
          if args.length() == 0 {
            callee
          } else {
            callee + "：" + args.join("、")
          }
        }
      }
    }
    @ast.CallStyle::Method => {
      let callee = expr_text(ctx, call.callee, level)
      callee + "（" + args.join("、") + "）"
    }
  }
}

///|
fn expr_text(
  ctx : FormatContext,
  expr : @ast.Expr,
  level : Int,
) -> String {
  match expr.kind {
    @ast.ExprKind::Literal(literal) => literal_text(literal)
    @ast.ExprKind::StringInterp(interp) => {
      let builder = StringBuilder()
      builder.write_string("“")
      for part in interp.parts {
        match part {
          @ast.StringPart::Text(text) =>
            builder.write_string(quote_text_content(text, true))
          @ast.StringPart::Expr(value) | @ast.StringPart::Callback(value) => {
            builder.write_string("［")
            builder.write_string(expr_text(ctx, value, level))
            builder.write_string("］")
          }
        }
      }
      builder.write_string("”")
      builder.to_string()
    }
    @ast.ExprKind::Var(name) => name
    @ast.ExprKind::PackageRef(name) => name
    @ast.ExprKind::Binary(binary) => match binary.op {
      @ast.BinaryOp::Mod =>
        expr_text(ctx, binary.left, level) + "除以" +
        expr_text(ctx, binary.right, level) + "的余数"
      _ =>
        expr_text(ctx, binary.left, level) + binary_op_text(binary.op) +
        expr_text(ctx, binary.right, level)
    }
    @ast.ExprKind::Unary(unary) => match unary.op {
      @ast.UnaryOp::Neg => "负" + expr_text(ctx, unary.operand, level)
      @ast.UnaryOp::Pos => expr_text(ctx, unary.operand, level)
      @ast.UnaryOp::Not => match unary.operand.kind {
        @ast.ExprKind::IsExpr(is_expr) =>
          expr_text(ctx, is_expr.expr, level) + "不是" +
          pattern_text(ctx, is_expr.pattern, level)
        _ => expr_text(ctx, unary.operand, level) + "不成立"
      }
      @ast.UnaryOp::BitNot =>
        expr_text(ctx, unary.operand, level) + "取反"
    }
    @ast.ExprKind::Call(call) => call_text(ctx, call, level)
    @ast.ExprKind::Member(member) => {
      let object = match member.object.kind {
        @ast.ExprKind::PackageRef(name) => name
        _ => expr_text(ctx, member.object, level)
      }
      if member.member_name == "枚举名" || member.member_name == "枚举序" ||
        member.member_name == "代码" || member.member_name == "说明" ||
        is_known_field(ctx, member.member_name) {
        object + "的" + member.member_name
      } else if member.object.kind is @ast.ExprKind::PackageRef(_) {
        object + "·" + member.member_name
      } else {
        object + "的字段" + string_plain_literal(member.member_name)
      }
    }
    @ast.ExprKind::Index(index) => {
      let object = expr_text(ctx, index.object, level)
      match index.index.kind {
        @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
          if value >= 0 {
            object + "的第" + (value + 1).to_string() + "项"
          } else {
            object + "的第" + signed_decimal_text(value) + "项"
          }
        @ast.ExprKind::Literal(@ast.Literal::String(key)) =>
          object + "的" + string_plain_literal(key)
        _ => object + "的第" + expr_text(ctx, index.index, level) + "项"
      }
    }
    @ast.ExprKind::Slice(slice) => {
      let object = expr_text(ctx, slice.object, level)
      let start_text = match slice.start_index {
        None => "开头"
        Some(index) =>
          match index.kind {
            @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
              "第" + (value + 1).to_string() + "项"
            @ast.ExprKind::Literal(@ast.Literal::Int64(value)) =>
              "第" + (value + 1L).to_string() + "项"
            _ => "第" + expr_text(ctx, index, level) + "项"
          }
      }
      let end_text = match slice.end_index {
        None => "末尾"
        Some(index) =>
          match index.kind {
            @ast.ExprKind::Literal(@ast.Literal::Int(value)) =>
              "第" + value.to_string() + "项"
            @ast.ExprKind::Literal(@ast.Literal::Int64(value)) =>
              "第" + value.to_string() + "项"
            _ => "第" + expr_text(ctx, index, level) + "项"
          }
      }
      object + "的" + start_text + "到" + end_text
    }
    @ast.ExprKind::ArrayLiteral(array) => {
      let rendered : Array[String] = []
      for element in array.elements {
        rendered.push(expr_text(ctx, element, level))
      }
      "表：" + rendered.join("、")
    }
    @ast.ExprKind::MapLiteral(map_lit) => {
      let rendered : Array[String] = []
      for entry in map_lit.entries {
        rendered.push(
          expr_text(ctx, entry.key, level) + "为" +
          expr_text(ctx, entry.value, level),
        )
      }
      "映射：［" + rendered.join("、") + "］"
    }
    @ast.ExprKind::StructLiteral(struct_lit) => {
      let prefix = match struct_lit.type_name {
        Some(name) => {
          let qualifier = match struct_lit.package_alias {
            Some(alias) => alias + "·"
            None => ""
          }
          qualifier + name + "："
        }
        None => "记录："
      }
      let rendered : Array[String] = []
      for field in struct_lit.fields {
        rendered.push(field_init_text(ctx, field, level))
      }
      let spread = match struct_lit.spread {
        Some(value) => "、其余为" + expr_text(ctx, value, level)
        None => ""
      }
      prefix + "［" + rendered.join("、") + spread + "］"
    }
    @ast.ExprKind::MatchExpr(match_expr) => {
      let builder = StringBuilder()
      builder.write_string("按")
      builder.write_string(expr_text(ctx, match_expr.scrutinee, level))
      builder.write_string("分类如下：\n")
      let lines : Array[String] = []
      for arm in match_expr.arms {
        let guard_text = match arm.guard_expr {
          Some(value) => "如果" + expr_text(ctx, value, level + 1)
          None => ""
        }
        lines.push(
          line_text(
            level + 1,
            pattern_text(ctx, arm.pattern, level + 1) + guard_text + "：" +
            expr_text(ctx, arm.body, level + 1),
          ),
        )
      }
      builder.write_string(lines.join("\n"))
      builder.to_string()
    }
    @ast.ExprKind::IfExpr(if_expr) => {
      let builder = StringBuilder()
      builder.write_string("如果")
      builder.write_string(expr_text(ctx, if_expr.condition, level))
      builder.write_string("：\n")
      builder.write_string(block_to_text(ctx, if_expr.then_block, level + 1))
      match if_expr.else_block {
        Some(block) => {
          builder.write_string("\n")
          builder.write_string(line_text(level, "否则："))
          builder.write_string("\n")
          builder.write_string(block_to_text(ctx, block, level + 1))
        }
        None => ()
      }
      builder.to_string()
    }
    @ast.ExprKind::BlockExpr(block) =>
      block_to_text(ctx, block, level + 1)
    @ast.ExprKind::Closure(closure) => closure_text(ctx, closure, level)
    @ast.ExprKind::Tuple(items) => {
      let rendered : Array[String] = []
      for item in items {
        rendered.push(expr_text(ctx, item, level))
      }
      "元组：" + rendered.join("、")
    }
    @ast.ExprKind::Range(range) => {
      let start = match range.start {
        Some(value) => expr_text(ctx, value, level)
        None => ""
      }
      let end = match range.end {
        Some(value) => expr_text(ctx, value, level)
        None => ""
      }
      "从" + start + range_kind_text(range.kind) + end
    }
    @ast.ExprKind::Propagate(propagate) =>
      "将" + expr_text(ctx, propagate.expr, level) + "报出"
    @ast.ExprKind::TryExpr(try_expr) => {
      let builder = StringBuilder()
      builder.write_string("尝试执行：\n")
      builder.write_string(expr_text(ctx, try_expr.body, level + 1))
      for arm in try_expr.catches {
        builder.write_string("\n")
        builder.write_string(line_text(level, "如果出错："))
        builder.write_string("\n")
        builder.write_string(expr_text(ctx, arm.body, level + 1))
      }
      match try_expr.no_error_expr {
        Some(value) => {
          builder.write_string("\n")
          builder.write_string(line_text(level, "无错误时："))
          builder.write_string("\n")
          builder.write_string(expr_text(ctx, value, level + 1))
        }
        None => ()
      }
      builder.to_string()
    }
    @ast.ExprKind::IsExpr(is_expr) =>
      expr_text(ctx, is_expr.expr, level) + "是" +
      pattern_text(ctx, is_expr.pattern, level)
    @ast.ExprKind::Constraint(constraint) =>
      expr_text(ctx, constraint.expr, level) + "：" +
      type_text(constraint.type_expr)
    @ast.ExprKind::EnumLiteral(enum_lit) => {
      let prefix = match enum_lit.type_name {
        Some(name) => {
          let qualifier = match enum_lit.package_alias {
            Some(alias) => alias + "·"
            None => ""
          }
          qualifier + name + "："
        }
        None => "枚举："
      }
      let fields : Array[String] = []
      for field in enum_lit.fields {
        fields.push(field_init_text(ctx, field, level))
      }
      if fields.length() == 0 {
        prefix + enum_lit.constructor
      } else {
        prefix + enum_lit.constructor + "、" + fields.join("、")
      }
    }
    @ast.ExprKind::FunctionRef(inner) => {
      let name = match qualified_name_text(inner) {
        Some(value) => value
        None => expr_text(ctx, inner, level)
      }
      "取" + name + "的函数值"
    }
    @ast.ExprKind::Conversion(conversion) =>
      expr_text(ctx, conversion.expr, level) + "的" + conversion.type_name +
      (if conversion.bit_pattern { "位模式" } else { "形式" })
    @ast.ExprKind::ListComprehension(comp) =>
      "列表推导：" + expr_text(ctx, comp.body, level)
    @ast.ExprKind::ArraySpreadLiteral(lit) => {
      let rendered : Array[String] = []
      for item in lit.elements {
        match item {
          @ast.ArraySpreadElem::Item(value) =>
            rendered.push(expr_text(ctx, value, level))
          @ast.ArraySpreadElem::Spread(value) =>
            rendered.push("展开" + expr_text(ctx, value, level))
        }
      }
      "数组展开：［" + rendered.join("、") + "］"
    }
    @ast.ExprKind::RegexLiteral(pattern) => "正则：" + pattern
    @ast.ExprKind::RegexMatch(rm) =>
      expr_text(ctx, rm.expr, level) + "匹配正则：" + rm.pattern
    @ast.ExprKind::LexMatch(lm) =>
      "词法扫描：" + expr_text(ctx, lm.subject, level)
    @ast.ExprKind::IterLiteral(_) => "迭代字面量"
    @ast.ExprKind::FoldLoop(fold) => "折叠循环"
    @ast.ExprKind::ForLoop(_) => "状态循环"
  }
}
