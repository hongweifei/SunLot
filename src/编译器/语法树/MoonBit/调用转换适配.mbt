///|
/// 调用转换适配：静态方法类型实参与管道调用表达式构造。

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
  let _ = file
  let _ = source
  let optionals : Array[Bool] = []
  for _ in args {
    optionals.push(false)
  }
  {
    kind: @ast.ExprKind::Call({
      callee,
      args,
      arg_labels: labels,
      arg_optionals: optionals,
      style,
      type_args: [],
      meta,
    }),
    meta,
  }
}

///|
/// 构造保留可选标签标记的调用表达式。
fn mb_call_expr_with_optionals(
  callee : @ast.Expr,
  style : @ast.CallStyle,
  args : Array[@ast.Expr],
  labels : Array[String?],
  optionals : Array[Bool],
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  {
    kind: @ast.ExprKind::Call({
      callee,
      args,
      arg_labels: labels,
      arg_optionals: optionals,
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
      let (values, labels, optionals) = mb_arguments(file, source, loc, args)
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
              let (dot_values, dot_labels, dot_optionals) = mb_arguments(file, source, loc, args)
              mb_call_expr_with_optionals(
                callee, @ast.CallStyle::Method,
                dot_values, dot_labels, dot_optionals, meta,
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
          let (values, labels, optionals) = mb_arguments(file, source, loc, args)
          mb_call_expr_with_optionals(
            callee, @ast.CallStyle::Method,
            values, labels, optionals, meta,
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
