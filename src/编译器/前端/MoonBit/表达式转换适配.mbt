///|
/// 将 MoonBit 静态方法后的 `[类型]` 片段转换为统一类型实参。
fn mb_method_type_argument(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
) -> @ast.TypeExpr raise @pub.CompileError {
  match expr {
    @mb_ast.Expr::Ident(id~, loc~) => {
      let (package_alias, name) = mb_long_ident_name(id.name)
      let meta = mb_meta(file, source, loc)
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Named(name, package_alias, []),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Constr(constr~, loc~) => {
      let package_alias = match constr.extra_info {
        @mb_ast.ConstructorExtraInfo::Package(pkg) => Some(pkg)
        @mb_ast.ConstructorExtraInfo::TypeNameWithConstrPackage(pkg~, ..) =>
          Some(pkg)
        _ => None
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Named(constr.name.name, package_alias, []),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::ArrayGet(array~, index~, loc~) => {
      let base = mb_method_type_argument(file, source, array)
      let argument = mb_method_type_argument(file, source, index)
      match base.kind {
        @ast.TypeKind::Named(name, package_alias, args) => {
          args.push(argument)
          let result : @ast.TypeExpr = {
            kind: @ast.TypeKind::Named(name, package_alias, args),
            meta: base.meta,
          }
          result
        }
        _ => unsupported_node(file, source, loc, "静态方法类型实参")
      }
    }
    @mb_ast.Expr::Tuple(exprs~, loc~) => {
      let items : Array[@ast.TypeExpr] = []
      for item in exprs.to_array() {
        items.push(mb_method_type_argument(file, source, item))
      }
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Tuple(items),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Expr::Unit(loc~, ..) => {
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Unit,
        meta: mb_meta(file, source, loc),
      }
      result
    }
    _ => unsupported_node(
      file,
      source,
      @mb_ast.loc_of_expression(expr),
      "静态方法类型实参",
    )
  }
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
/// 构造调用表达式，支持管道表达式重用实参适配逻辑。
fn mb_call_expr(
  file : String,
  source : String,
  callee : @ast.Expr,
  style : @ast.CallStyle,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  {
    kind: @ast.ExprKind::Call({
      callee,
      args,
      arg_labels: labels,
      style,
      type_args: [],
      meta,
    }),
    meta,
  }
}

///|
/// 把管道左值作为首个实参并入右侧表达式。
fn mb_pipe_rhs(
  file : String,
  source : String,
  left : @ast.Expr,
  rhs : @mb_ast.Expr,
  loc : @mb_basic.Location,
) -> @ast.Expr raise @pub.CompileError {
  let meta = mb_meta(file, source, loc)
  match rhs {
    @mb_ast.Expr::Apply(func~, args~, ..) => {
      let (values, labels) = mb_arguments(file, source, loc, args)
      let all_values : Array[@ast.Expr] = [left]
      for value in values { all_values.push(value) }
      let all_labels : Array[String?] = [None]
      for label in labels { all_labels.push(label) }
      match func {
        @mb_ast.Expr::Constr(constr~, ..) => {
          let callee = mb_constr_callee(file, source, constr, loc)
          mb_call_expr(
            file, source, callee, @ast.CallStyle::Constructor,
            all_values, all_labels, meta,
          )
        }
        @mb_ast.Expr::DotApply(self~, method_name~, args~, ..) => {
          match self {
            @mb_ast.Expr::Hole(..) => {
              let callee : @ast.Expr = {
                kind: @ast.ExprKind::Member({
                  object: left,
                  member_name: method_name.name,
                  meta,
                }),
                meta,
              }
              let (dot_values, dot_labels) = mb_arguments(file, source, loc, args)
              mb_call_expr(
                file, source, callee, @ast.CallStyle::Method,
                dot_values, dot_labels, meta,
              )
            }
            _ => {
              let callee = mb_expr(file, source, func)
              mb_call_expr(
                file, source, callee, @ast.CallStyle::Direct,
                all_values, all_labels, meta,
              )
            }
          }
        }
        _ => {
          let callee = mb_expr(file, source, func)
          mb_call_expr(
            file, source, callee, @ast.CallStyle::Direct,
            all_values, all_labels, meta,
          )
        }
      }
    }
    @mb_ast.Expr::Constr(constr~, ..) => {
      let callee = mb_constr_callee(file, source, constr, loc)
      mb_call_expr(
        file, source, callee, @ast.CallStyle::Constructor,
        [left], [None], meta,
      )
    }
    @mb_ast.Expr::DotApply(self~, method_name~, args~, ..) => {
      match self {
        @mb_ast.Expr::Hole(..) => {
          let callee : @ast.Expr = {
            kind: @ast.ExprKind::Member({
              object: left,
              member_name: method_name.name,
              meta,
            }),
            meta,
          }
          let (values, labels) = mb_arguments(file, source, loc, args)
          mb_call_expr(
            file, source, callee, @ast.CallStyle::Method,
            values, labels, meta,
          )
        }
        _ => {
          let callee = mb_expr(file, source, rhs)
          mb_call_expr(
            file, source, callee, @ast.CallStyle::Direct,
            [left], [None], meta,
          )
        }
      }
    }
    _ => {
      let callee = mb_expr(file, source, rhs)
      mb_call_expr(
        file, source, callee, @ast.CallStyle::Direct,
        [left], [None], meta,
      )
    }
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

///|
fn mb_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
) -> @ast.Expr raise @pub.CompileError {
  match expr {
    @mb_ast.Expr::Constant(c~, loc~) => {
      let meta = mb_meta(file, source, loc)
      match c {
        @mb_ast.Constant::Regex(lit) => {
          let result : @ast.Expr = {
            kind: @ast.ExprKind::RegexLiteral(lit),
            meta: meta,
          }
          result
        }
        _ => {
          let literal = mb_constant_literal(file, source, c, loc)
          let result : @ast.Expr = {
            kind: @ast.ExprKind::Literal(literal),
            meta: meta,
          }
          result
        }
      }
    }
    @mb_ast.Expr::Ident(id~, ..) => mb_var_to_expr(file, source, id)
    @mb_ast.Expr::Constr(constr~, loc~) =>
      mb_constr_callee(file, source, constr, loc)
    @mb_ast.Expr::Apply(func~, args~, loc~) => {
      let (converted_args, converted_labels) = mb_arguments(file, source, loc, args)
      let (callee, style, type_args) = match func {
        @mb_ast.Expr::ArrayGet(array~, index~, ..) => {
          match array {
            @mb_ast.Expr::Method(..) => {
              let type_arguments : Array[@ast.TypeExpr] = [
                mb_method_type_argument(file, source, index),
              ]
              (
                mb_expr(file, source, array),
                @ast.CallStyle::Direct,
                type_arguments,
              )
            }
            _ => (
              mb_expr(file, source, func),
              @ast.CallStyle::Direct,
              [],
            )
          }
        }
        @mb_ast.Expr::Constr(constr~, ..) => {
          (
            mb_constr_callee(file, source, constr, loc),
            @ast.CallStyle::Constructor,
            [],
          )
        }
        _ => (mb_expr(file, source, func), @ast.CallStyle::Direct, [])
      }
      let meta = mb_meta(file, source, loc)
      let call : @ast.CallExpr = {
        callee: callee,
        args: converted_args,
        arg_labels: converted_labels,
        style: style,
        type_args: type_args,
        meta: meta,
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Call(call),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Infix(op~, lhs~, rhs~, loc~) => {
      let op_name = mb_operator_name(op)
      let meta = mb_meta(file, source, loc)
      if op_name == "..<" || op_name == "..<=" || op_name == "..=" ||
        op_name == ">.." || op_name == ">=.." {
        let kind = match op_name {
          "..<" => @ast.RangeKind::Exclusive
          ">.." => @ast.RangeKind::ReverseExclusive
          ">=.." => @ast.RangeKind::ReverseInclusive
          _ => @ast.RangeKind::Inclusive
        }
        let range : @ast.RangeExpr = {
          start: Some(mb_expr(file, source, lhs)),
          end: Some(mb_expr(file, source, rhs)),
          kind: kind,
          meta: meta,
        }
        let result : @ast.Expr = {
          kind: @ast.ExprKind::Range(range),
          meta: meta,
        }
        result
      } else {
        let binary_op = mb_binary_op(file, source, loc, op_name)
        let binary : @ast.BinaryExpr = {
          op: binary_op,
          left: mb_expr(file, source, lhs),
          right: mb_expr(file, source, rhs),
          meta: meta,
        }
        let result : @ast.Expr = {
          kind: @ast.ExprKind::Binary(binary),
          meta: meta,
        }
        result
      }
    }
    @mb_ast.Expr::Unary(op~, expr~, loc~) => {
      let op_name = mb_operator_name(op)
      if op_name == "-" &&
        expr is @mb_ast.Expr::Constant(c=@mb_ast.Constant::UInt("2147483648"), ..) {
        return {
          kind: @ast.ExprKind::Literal(@ast.Literal::Int(-2147483648)),
          meta: mb_meta(file, source, loc),
        }
      }
      let unary : @ast.UnaryExpr = {
        op: mb_unary_op(file, source, loc, mb_operator_name(op)),
        operand: mb_expr(file, source, expr),
        meta: mb_meta(file, source, loc),
      }
      let meta = unary.meta
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Unary(unary),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Array(exprs~, is_iter~, loc~) => {
      let elements : Array[@ast.Expr] = []
      for item in exprs.to_array() {
        elements.push(mb_expr(file, source, item))
      }
      let meta = mb_meta(file, source, loc)
      if is_iter {
        if elements.length() == 0 {
          {
            kind: @ast.ExprKind::IterLiteral(elements),
            meta: meta,
          }
        } else {
          unsupported_node(file, source, loc, "非空迭代式数组字面量")
        }
      } else {
        {
          kind: @ast.ExprKind::ArrayLiteral({
            elements: elements,
            is_fixed: false,
            meta: meta,
          }),
          meta: meta,
        }
      }
    }
    @mb_ast.Expr::ArrayGet(array~, index~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Index({
          object: mb_expr(file, source, array),
          index: mb_expr(file, source, index),
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Interp(elems~, loc~) => {
      let parts = mb_interp_parts(file, source, elems)
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::StringInterp({
          parts: parts,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::MultilineString(elems~, loc~) => {
      let parts : Array[@ast.StringPart] = []
      for elem in elems.to_array() {
        match elem {
          @mb_ast.MultilineStringElem::String(text) =>
            parts.push(@ast.StringPart::Text(text))
          @mb_ast.MultilineStringElem::Interp(items) => {
            let sub = mb_interp_parts(file, source, items)
            for part in sub {
              parts.push(part)
            }
          }
        }
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::StringInterp({
          parts: parts,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Constraint(expr~, ty~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Constraint({
          expr: mb_expr(file, source, expr),
          type_expr: mb_type(file, source, ty),
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Function(func~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let params = mb_parameters(file, source, Some(func.parameters))
      let return_type = match func.return_type {
        None => None
        Some(value) => Some(mb_type(file, source, value))
      }
      let closure : @ast.ClosureExpr = {
        params: params,
        return_type: return_type,
        body: mb_block_of_expr(file, source, func.body),
        is_async: func.is_async is Some(_),
        effect: mb_effect(file, source, func.error_type),
        meta: meta,
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Closure(closure),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::If(cond~, ifso~, ifnot~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let else_block = match ifnot {
        None => None
        Some(item) => Some(mb_block_of_expr(file, source, item))
      }
      let if_expr : @ast.IfExpr = {
        condition: mb_expr(file, source, cond),
        then_block: mb_block_of_expr(file, source, ifso),
        else_block: else_block,
        meta: meta,
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::IfExpr(if_expr),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Is(expr~, pat~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::IsExpr({
          expr: mb_expr(file, source, expr),
          pattern: mb_pattern(file, source, pat),
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Match(expr~, cases~, loc~, ..) => {
      let meta = mb_meta(file, source, loc)
      let arms : Array[@ast.MatchArm] = []
      for case in cases.to_array() {
        arms.push(mb_case_arm_expr(file, source, case))
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::MatchExpr({
          scrutinee: mb_expr(file, source, expr),
          arms: arms,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Tuple(exprs~, loc~) => {
      let items : Array[@ast.Expr] = []
      for item in exprs.to_array() {
        items.push(mb_expr(file, source, item))
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Tuple(items),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Record(type_name~, fields~, loc~, ..) => {
      let fields_init : Array[@ast.FieldInit] = []
      for field in fields.to_array() {
        fields_init.push(mb_field_init(file, source, field))
      }
      let mut package_alias : String? = None
      let mut type_name_value : String? = None
      match type_name {
        None => ()
        Some(name) => {
          let (pkg, short_name) = mb_type_name_parts(name)
          package_alias = pkg
          type_name_value = Some(short_name)
        }
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::StructLiteral({
          type_name: type_name_value,
          package_alias: package_alias,
          fields: fields_init,
          spread: None,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::RecordUpdate(type_name~, record~, fields~, loc~) => {
      let fields_init : Array[@ast.FieldInit] = []
      for field in fields.to_array() {
        fields_init.push(mb_field_init(file, source, field))
      }
      let mut package_alias : String? = None
      let mut type_name_value : String? = None
      match type_name {
        None => ()
        Some(name) => {
          let (pkg, short_name) = mb_type_name_parts(name)
          package_alias = pkg
          type_name_value = Some(short_name)
        }
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::StructLiteral({
          type_name: type_name_value,
          package_alias: package_alias,
          fields: fields_init,
          spread: Some(mb_expr(file, source, record)),
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Field(record~, accessor~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let object = mb_expr(file, source, record)
      match accessor {
        @mb_ast.Accessor::Label(label) => {
          let result : @ast.Expr = {
            kind: @ast.ExprKind::Member({
              object: object,
              member_name: label.name,
              meta: meta,
            }),
            meta: meta,
          }
          result
        }
        @mb_ast.Accessor::Index(tuple_index~, ..) => {
          let index_expr : @ast.Expr = {
            kind: @ast.ExprKind::Literal(
              @ast.Literal::Int(tuple_index.to_int()),
            ),
            meta: meta,
          }
          let result : @ast.Expr = {
            kind: @ast.ExprKind::Index({
              object: object,
              index: index_expr,
              meta: meta,
            }),
            meta: meta,
          }
          result
        }
        @mb_ast.Accessor::Newtype(..) => object
      }
    }
    @mb_ast.Expr::Method(type_name~, method_name~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let (package_alias, type_name_value) = mb_type_name_parts(type_name)
      let object = match package_alias {
        Some(pkg) => {
          let package_ref : @ast.Expr = {
            kind: @ast.ExprKind::PackageRef(pkg),
            meta: meta,
          }
          let member : @ast.Expr = {
            kind: @ast.ExprKind::Member({
              object: package_ref,
              member_name: type_name_value,
              meta: meta,
            }),
            meta: meta,
          }
          member
        }
        None => {
          let var_expr : @ast.Expr = {
            kind: @ast.ExprKind::Var(type_name_value),
            meta: meta,
          }
          var_expr
        }
      }
      if package_alias is None && is_builtin_scalar_type(type_name_value) {
        return {
          kind: @ast.ExprKind::Var(type_name_value + "::" + method_name.name),
          meta: meta,
        }
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: object,
          member_name: method_name.name,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::DotApply(self~, method_name~, args~, loc~, ..) => {
      let meta = mb_meta(file, source, loc)
      let object = mb_expr(file, source, self)
      let callee : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: object,
          member_name: method_name.name,
          meta: meta,
        }),
        meta: meta,
      }
      let (converted_args, converted_labels) = mb_arguments(file, source, loc, args)
      let call : @ast.CallExpr = {
        callee: callee,
        args: converted_args,
        arg_labels: converted_labels,
        style: @ast.CallStyle::Method,
        type_args: [],
        meta: meta,
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Call(call),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Map(elems~, loc~) => {
      let entries : Array[@ast.MapEntry] = []
      for elem in elems.to_array() {
        entries.push(mb_elem(file, source, elem))
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::MapLiteral({
          entries: entries,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Unit(loc~, ..) => {
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Literal(@ast.Literal::Unit),
        meta: mb_meta(file, source, loc),
      }
      result
    }
    @mb_ast.Expr::TryOperator(body~, loc~, ..) => {
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Propagate({
          expr: mb_expr(file, source, body),
          mode: @ast.PropagateMode::Panic,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Try(body~, catch_~, try_else~, loc~, ..) => {
      let meta = mb_meta(file, source, loc)
      let catches : Array[@ast.CatchExprArm] = []
      for case in catch_.to_array() {
        let pattern = mb_pattern(file, source, case.pattern)
        let body = mb_block_context_value_expr(file, source, case.body)
        let arm_loc = @mb_ast.loc_of_expression(case.body)
        catches.push({
          pattern: pattern,
          body: body,
          meta: mb_meta(file, source, arm_loc),
        })
      }
      let mut no_error_name_value : String? = None
      let no_error_expr : @ast.Expr? = match try_else {
        None => None
        Some(cases) => {
          let list = cases.to_array()
          if list.length() != 1 {
            unsupported_node(file, source, loc, "多分支无错误回调")
          }
          no_error_name_value = match list[0].pattern {
            @mb_ast.Pattern::Var(binder) => Some(binder.name)
            @mb_ast.Pattern::Any(..) => None
            _ => unsupported_node(file, source, loc, "非名称模式的无错误绑定")
          }
          Some(mb_block_context_value_expr(file, source, list[0].body))
        }
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::TryExpr({
          body: mb_block_context_value_expr(file, source, body),
          catches: catches,
          no_error_name: no_error_name_value,
          no_error_expr: no_error_expr,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Group(expr=inner, group~, loc~) => {
      let is_brace = match group {
        @mb_ast.Group::Brace => true
        _ => false
      }
      if is_brace {
        let block = mb_block_of_expr(file, source, inner)
        let meta = mb_meta(file, source, loc)
        let result : @ast.Expr = {
          kind: @ast.ExprKind::BlockExpr(block),
          meta: meta,
        }
        result
      } else {
        mb_expr(file, source, inner)
      }
    }
    @mb_ast.Expr::Let(..) |
    @mb_ast.Expr::LetMut(..) |
    @mb_ast.Expr::LetFn(..) |
    @mb_ast.Expr::LetAnd(..) |
    @mb_ast.Expr::Sequence(..) |
    @mb_ast.Expr::Defer(..) |
    @mb_ast.Expr::ErrDefer(..) |
    @mb_ast.Expr::Return(..) |
    @mb_ast.Expr::Raise(..) |
    @mb_ast.Expr::Break(..) |
    @mb_ast.Expr::Continue(..) |
    @mb_ast.Expr::Assign(..) |
    @mb_ast.Expr::ArraySet(..) |
    @mb_ast.Expr::ArrayAugmentedSet(..) |
    @mb_ast.Expr::Mutate(..) |
    @mb_ast.Expr::While(..) |
    @mb_ast.Expr::For(..) |
    @mb_ast.Expr::ForEach(..) => {
      let block = mb_block_of_expr(file, source, expr)
      let meta = block.meta
      let result : @ast.Expr = {
        kind: @ast.ExprKind::BlockExpr(block),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::ArraySpread(elems~, is_iter~, loc~) => {
      if is_iter {
        unsupported_node(file, source, loc, "迭代式数组展开字面量")
      }
      let converted : Array[@ast.ArraySpreadElem] = []
      for elem in elems.to_array() {
        match elem {
          @mb_ast.SpreadableElem::Regular(value) =>
            converted.push(@ast.ArraySpreadElem::Item(mb_expr(file, source, value)))
          @mb_ast.SpreadableElem::Spread(expr~, ..) =>
            converted.push(@ast.ArraySpreadElem::Spread(mb_expr(file, source, expr)))
        }
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.Expr = {
        kind: @ast.ExprKind::ArraySpreadLiteral({
          elements: converted,
          is_fixed: false,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::ArrayGetSlice(
      array~,
      start_index~,
      end_index~,
      index_loc~,
      loc~,
    ) => {
      let _ = index_loc
      let meta = mb_meta(file, source, loc)
      let start_expr : @ast.Expr? = match start_index {
        None => None
        Some(value) => Some(mb_expr(file, source, value))
      }
      let end_expr : @ast.Expr? = match end_index {
        None => None
        Some(value) => Some(mb_expr(file, source, value))
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Slice({
          object: mb_expr(file, source, array),
          start_index: start_expr,
          end_index: end_expr,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::BytesInterp(loc~, ..) =>
      unsupported_node(file, source, loc, "字节串插值表达式")
    @mb_ast.Expr::LabelledBlock(loc~, ..) =>
      unsupported_node(file, source, loc, "标签块表达式")
    @mb_ast.Expr::ListComprehension(kind~, guard_~, body~, is_iter~, loc~) => {
      if is_iter {
        unsupported_node(file, source, loc, "迭代式列表推导表达式")
      }
      let converted_patterns : Array[@ast.Pattern] = []
      let mut iterable_expr : @mb_ast.Expr? = None
      match kind {
        @mb_ast.ListComprehensionKind::Foreach(
          patterns~, expr~, init~, continue_block~,
        ) => {
          for pattern in patterns.to_array() {
            converted_patterns.push(mb_pattern(file, source, pattern))
          }
          if init.length() != 0 || continue_block.length() != 0 {
            unsupported_node(file, source, loc, "带累加器的列表推导表达式")
          }
          iterable_expr = Some(expr)
        }
        @mb_ast.ListComprehensionKind::For(..) =>
          unsupported_node(file, source, loc, "计数式列表推导表达式")
      }
      let source_expr = match iterable_expr {
        Some(found) => found
        None => unsupported_node(file, source, loc, "缺少列表推导数据源")
      }
      let meta = mb_meta(file, source, loc)
      let filter = match guard_ {
        Some(value) => Some(mb_expr(file, source, value))
        None => None
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::ListComprehension({
          patterns: converted_patterns,
          source: mb_expr(file, source, source_expr),
          filter: filter,
          body: mb_expr(file, source, body),
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Guard(cond~, otherwise~, body~, exclamation~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let else_block = match otherwise {
        Some(otherwise_expr) => mb_block_of_expr(file, source, otherwise_expr)
        None => {
          if !exclamation {
            unsupported_node(file, source, loc, "缺少 else 分支的守卫表达式")
          }
          let panic_callee : @ast.Expr = {
            kind: @ast.ExprKind::Var("%panic"),
            meta: meta,
          }
          let panic_call : @ast.Expr = {
            kind: @ast.ExprKind::Call({
              callee: panic_callee,
              args: [],
              arg_labels: [],
              style: @ast.CallStyle::Direct,
              type_args: [],
              meta: meta,
            }),
            meta: meta,
          }
          {
            stmts: [],
            tail: Some(panic_call),
            meta: meta,
          }
        }
      }
      let if_expr : @ast.IfExpr = {
        condition: mb_expr(file, source, cond),
        then_block: mb_block_of_expr(file, source, body),
        else_block: Some(else_block),
        meta: meta,
      }
      {
        kind: @ast.ExprKind::IfExpr(if_expr),
        meta: meta,
      }
    }
    @mb_ast.Expr::RegexMatch(expr~, pat~, bindings~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let pattern_text = mb_regex_pattern_text(file, source, pat)
      let converted_bindings : Array[@ast.RegexBinding] = []
      for binding in bindings.to_array() {
        let (label, binder) = binding
        let binder_name = match binder {
          Some(found) => Some(found.name)
          None => None
        }
        converted_bindings.push({
          label: label.name,
          binder: binder_name,
          meta: mb_meta(file, source, label.loc),
        })
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::RegexMatch({
          expr: mb_expr(file, source, expr),
          pattern: pattern_text,
          bindings: converted_bindings,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::As(loc~, ..) =>
      unsupported_node(file, source, loc, "trait 转换表达式")
    @mb_ast.Expr::LexScan(
      streaming~,
      strategy~,
      expr~,
      cases~,
      loc~,
      ..
    ) => {
      match strategy {
        Some(label) =>
          if label.name != "longest" {
            unsupported_node(file, source, loc, "词法扫描策略「" + label.name + "」")
          }
        None => ()
      }
      let meta = mb_meta(file, source, loc)
      let converted_cases : Array[@ast.LexMatchCase] = []
      for item in cases.to_array() {
        let case_meta = mb_meta(file, source, item.arrow_loc)
        let mut after_name : String? = None
        for binding in item.bindings.to_array() {
          let (label, binder) = binding
          if label.name != "after" {
            unsupported_node(
              file, source, item.arrow_loc, "词法扫描绑定「" + label.name + "」",
            )
          }
          match binder {
            Some(found) => after_name = Some(found.name)
            None => unsupported_node(file, source, item.arrow_loc, "缺少词法扫描绑定名称")
          }
        }
        let captures : Array[@ast.RegexCaptureBinding] = []
        let pattern : String? = match item.pat {
          @mb_ast.LexScanCasePattern::Pattern(pat) => {
            let text = mb_regex_pattern_with_captures(
              file, source, pat, captures,
            )
            Some(text)
          }
          @mb_ast.LexScanCasePattern::Wildcard(..) => {
            if after_name is Some(_) {
              unsupported_node(file, source, item.arrow_loc, "通配词法分支的 after 绑定")
            }
            None
          }
          @mb_ast.LexScanCasePattern::Binder(_) =>
            unsupported_node(file, source, item.arrow_loc, "词法扫描整体绑定")
        }
        converted_cases.push({
          pattern: pattern,
          after_name: after_name,
          captures,
          body: mb_expr(file, source, item.body),
          meta: case_meta,
        })
      }
      let result : @ast.Expr = {
        kind: @ast.ExprKind::LexMatch({
          subject: mb_expr(file, source, expr),
          cases: converted_cases,
          streaming,
          meta: meta,
        }),
        meta: meta,
      }
      result
    }
    @mb_ast.Expr::Pipe(lhs~, rhs~, loc~) => {
      let left = mb_expr(file, source, lhs)
      mb_pipe_rhs(file, source, left, rhs, loc)
    }
    @mb_ast.Expr::RevPipe(lhs~, rhs~, loc~) => {
      let meta = mb_meta(file, source, loc)
      let callee = mb_expr(file, source, lhs)
      let argument = mb_expr(file, source, rhs)
      mb_call_expr(
        file, source, callee, @ast.CallStyle::Direct,
        [argument], [None], meta,
      )
    }
    @mb_ast.Expr::Hole(loc~, ..) => unsupported_node(file, source, loc, "空缺表达式")
    @mb_ast.Expr::Quantifier(loc~, ..) =>
      unsupported_node(file, source, loc, "量词表达式")
    @mb_ast.Expr::Implies(loc~, ..) =>
      unsupported_node(file, source, loc, "蕴含表达式")
    @mb_ast.Expr::ProofAssert(loc~, ..) =>
      unsupported_node(file, source, loc, "证明断言表达式")
    @mb_ast.Expr::ProofLet(loc~, ..) =>
      unsupported_node(file, source, loc, "证明绑定表达式")
    @mb_ast.Expr::TemplateWriting(expr~, template~, is_conditional~, loc~) => {
      if is_conditional {
        unsupported_node(file, source, loc, "条件模板写入表达式")
      }
      let meta = mb_meta(file, source, loc)
      let receiver = mb_expr(file, source, expr)
      let member : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: receiver,
          member_name: "write_string",
          meta,
        }),
        meta,
      }
      {
        kind: @ast.ExprKind::Call({
          callee: member,
          args: [mb_expr(file, source, template)],
          arg_labels: [None],
          style: @ast.CallStyle::Method,
          type_args: [],
          meta,
        }),
        meta,
      }
    }
    @mb_ast.Expr::StaticAssert(..) =>
      unsupported_node(file, source, @mb_ast.no_location, "静态断言表达式")
  }
}
