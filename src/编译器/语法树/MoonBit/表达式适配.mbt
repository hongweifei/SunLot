///|
fn mb_var_to_expr(
  file : String,
  source : String,
  var_ : @mb_ast.Var,
) -> @ast.Expr {
  let meta = mb_meta(file, source, var_.loc)
  match var_.name {
    @mb_ast.LongIdent::Ident(name~) => {
      let result : @ast.Expr = { kind: @ast.ExprKind::Var(name), meta: meta }
      result
    }
    @mb_ast.LongIdent::Dot(pkg~, id~) => {
      let package_ref : @ast.Expr = {
        kind: @ast.ExprKind::PackageRef(pkg),
        meta: meta,
      }
      let member : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: package_ref,
          member_name: id,
          meta: meta,
        }),
        meta: meta,
      }
      member
    }
  }
}

///|
fn mb_operator_name(var_ : @mb_ast.Var) -> String {
  match var_.name {
    @mb_ast.LongIdent::Ident(name~) => name
    @mb_ast.LongIdent::Dot(pkg~, id~) => pkg + "." + id
  }
}

///|
fn mb_binary_op(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  op_name : String,
) -> @ast.BinaryOp raise @pub.CompileError {
  match op_name {
    "+" => @ast.BinaryOp::Add
    "-" => @ast.BinaryOp::Sub
    "*" => @ast.BinaryOp::Mul
    "/" => @ast.BinaryOp::Div
    "%" => @ast.BinaryOp::Mod
    "==" => @ast.BinaryOp::Eq
    "!=" => @ast.BinaryOp::Ne
    "<" => @ast.BinaryOp::Lt
    "<=" => @ast.BinaryOp::Le
    ">" => @ast.BinaryOp::Gt
    ">=" => @ast.BinaryOp::Ge
    "&&" => @ast.BinaryOp::And
    "||" => @ast.BinaryOp::Or
    "&" => @ast.BinaryOp::BitAnd
    "|" => @ast.BinaryOp::BitOr
    "^" => @ast.BinaryOp::BitXor
    "<<" => @ast.BinaryOp::Shl
    ">>" => @ast.BinaryOp::Shr
    other => unsupported_node(file, source, loc, "二元运算符「\{other}」")
  }
}

///|
fn mb_assign_op(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  augmented_by : @mb_ast.Var?,
) -> @ast.AssignOp raise @pub.CompileError {
  match augmented_by {
    None => @ast.AssignOp::Assign
    Some(op) =>
      match mb_operator_name(op) {
        "+" => @ast.AssignOp::AddAssign
        "-" => @ast.AssignOp::SubAssign
        "*" => @ast.AssignOp::MulAssign
        "/" => @ast.AssignOp::DivAssign
        "%" => @ast.AssignOp::ModAssign
        "&" => @ast.AssignOp::BitAndAssign
        "|" => @ast.AssignOp::BitOrAssign
        "^" => @ast.AssignOp::BitXorAssign
        "<<" => @ast.AssignOp::ShlAssign
        ">>" => @ast.AssignOp::ShrAssign
        other => unsupported_node(file, source, loc, "复合赋值运算符「\{other}」")
      }
  }
}

///|
fn mb_unary_op(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  op_name : String,
) -> @ast.UnaryOp raise @pub.CompileError {
  match op_name {
    "-" => @ast.UnaryOp::Neg
    "+" => @ast.UnaryOp::Pos
    "!" => @ast.UnaryOp::Not
    "~" => @ast.UnaryOp::BitNot
    other => unsupported_node(file, source, loc, "一元运算符「\{other}」")
  }
}

///|
fn mb_arguments(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  args : @list.List[@mb_ast.Argument],
) -> (Array[@ast.Expr], Array[String?], Array[Bool]) raise @pub.CompileError {
  let _ = loc
  let values : Array[@ast.Expr] = []
  let labels : Array[String?] = []
  let optionals : Array[Bool] = []
  for arg in args.to_array() {
    let (label, optional) : (String?, Bool) = match arg.kind {
      @mb_ast.ArgumentKind::Positional => (None, false)
      @mb_ast.ArgumentKind::Labelled(label) => (Some(label.name), false)
      @mb_ast.ArgumentKind::LabelledPun(label) => (Some(label.name), false)
      @mb_ast.ArgumentKind::LabelledOption(label~, ..) =>
        (Some(label.name), true)
      @mb_ast.ArgumentKind::LabelledOptionPun(label~, question_loc~) => {
        let _ = question_loc
        (Some(label.name), true)
      }
    }
    values.push(mb_expr(file, source, arg.value))
    labels.push(label)
    optionals.push(optional)
  }
  (values, labels, optionals)
}

///|
fn mb_constr_callee(
  file : String,
  source : String,
  constr : @mb_ast.Constructor,
  loc : @mb_basic.Location,
) -> @ast.Expr {
  let meta = mb_meta(file, source, loc)
  match constr.extra_info {
    @mb_ast.ConstructorExtraInfo::Package(pkg) => {
      let package_ref : @ast.Expr = {
        kind: @ast.ExprKind::PackageRef(pkg),
        meta: meta,
      }
      let member : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: package_ref,
          member_name: constr.name.name,
          meta: meta,
        }),
        meta: meta,
      }
      member
    }
    @mb_ast.ConstructorExtraInfo::TypeNameWithConstrPackage(pkg~, ..) => {
      let package_ref : @ast.Expr = {
        kind: @ast.ExprKind::PackageRef(pkg),
        meta: meta,
      }
      let member : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: package_ref,
          member_name: constr.name.name,
          meta: meta,
        }),
        meta: meta,
      }
      member
    }
    @mb_ast.ConstructorExtraInfo::TypeName(type_name) => {
      let (package_alias, type_name_text) = mb_type_name_parts(type_name)
      let type_owner : @ast.Expr = match package_alias {
        None => {
          let result : @ast.Expr = {
            kind: @ast.ExprKind::Var(type_name_text),
            meta: meta,
          }
          result
        }
        Some(pkg) => {
          let package_ref : @ast.Expr = {
            kind: @ast.ExprKind::PackageRef(pkg),
            meta: meta,
          }
          let qualified : @ast.Expr = {
            kind: @ast.ExprKind::Member({
              object: package_ref,
              member_name: type_name_text,
              meta: meta,
            }),
            meta: meta,
          }
          qualified
        }
      }
      let member : @ast.Expr = {
        kind: @ast.ExprKind::Member({
          object: type_owner,
          member_name: constr.name.name,
          meta: meta,
        }),
        meta: meta,
      }
      member
    }
    _ => {
      let result : @ast.Expr = {
        kind: @ast.ExprKind::Var(constr.name.name),
        meta: meta,
      }
      result
    }
  }
}

///|
fn mb_interp_parts(
  file : String,
  source : String,
  elems : @list.List[@mb_ast.InterpElem],
) -> Array[@ast.StringPart] raise @pub.CompileError {
  let parts : Array[@ast.StringPart] = []
  for elem in elems.to_array() {
    match elem {
      @mb_ast.InterpElem::Literal(repr~, loc~) => {
        let decoded = decode_string_escapes(file, source, loc, repr)
        parts.push(@ast.StringPart::Text(decoded))
      }
      @mb_ast.InterpElem::Expr(expr~, ..) =>
        parts.push(@ast.StringPart::Expr(mb_expr(file, source, expr)))
      @mb_ast.InterpElem::Source(source_info) => {
        let lexed = @mb_lex.tokens_from_string(
          source_info.source,
          name=file,
          start_pos=source_info.loc.start,
          comment=false,
        )
        let (inner_expr, reports) = @mb_hand.parse_expr(lexed.tokens)
        if reports.length() > 0 {
          raise @pub.CompileError(
            mb_report_diagnostic(file, source, reports[0]),
          )
        }
        parts.push(@ast.StringPart::Expr(mb_expr(file, source, inner_expr)))
      }
    }
  }
  parts
}

///|
fn mb_elem(
  file : String,
  source : String,
  elem : @mb_ast.MapExprElem,
) -> @ast.MapEntry raise @pub.CompileError {
  let key_literal = mb_constant_literal(file, source, elem.key, elem.key_loc)
  let key_meta = mb_meta(file, source, elem.key_loc)
  let key : @ast.Expr = {
    kind: @ast.ExprKind::Literal(key_literal),
    meta: key_meta,
  }
  let value = mb_expr(file, source, elem.expr)
  {
    key: key,
    value: value,
    meta: mb_meta(file, source, elem.loc),
  }
}

///|
fn mb_field_init(
  file : String,
  source : String,
  field : @mb_ast.FieldDef,
) -> @ast.FieldInit raise @pub.CompileError {
  let value = mb_expr(file, source, field.expr)
  {
    name: field.label.name,
    value: value,
    meta: mb_meta(file, source, field.loc),
  }
}

///|
fn mb_case_arm_expr(
  file : String,
  source : String,
  case : @mb_ast.Case,
) -> @ast.MatchArm raise @pub.CompileError {
  let pattern = mb_pattern(file, source, case.pattern)
  let guard_expr = match case.guard_ {
    None => None
    Some(expr) => Some(mb_expr(file, source, expr))
  }
  let body = mb_block_context_value_expr(file, source, case.body)
  let loc = @mb_ast.loc_of_expression(case.body)
  {
    pattern: pattern,
    guard_expr: guard_expr,
    body: body,
    meta: mb_meta(file, source, loc),
  }
}

///|
/// 判断表达式在语句上下文中是否需要展开为块。
fn mb_is_block_like(expr : @mb_ast.Expr) -> Bool {
  match expr {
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
    @mb_ast.Expr::ForEach(..) => true
    @mb_ast.Expr::Group(group~, ..) =>
      match group {
        @mb_ast.Group::Brace => true
        _ => false
      }
    _ => false
  }
}

///|
/// MoonBit 解析器把空花括号 `{}` 统一表示为空映射节点；在块上下文中应还原为空语句块，
/// 映射字面量只在表达式上下文由 `mb_expr` 生成。
fn mb_empty_map_as_block(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
) -> @ast.Block? {
  match expr {
    @mb_ast.Expr::Map(elems~, loc~) => if elems.length() == 0 {
      let meta = mb_meta(file, source, loc)
      Some({ stmts: [], tail: None, meta: meta })
    } else {
      None
    }
    _ => None
  }
}

///|
fn mb_block_of_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
) -> @ast.Block raise @pub.CompileError {
  match mb_empty_map_as_block(file, source, expr) {
    Some(block) => return block
    None => ()
  }
  let loc = @mb_ast.loc_of_expression(expr)
  let stmts : Array[@ast.Stmt] = []
  let tail = mb_collect_expr(file, source, expr, stmts, true)
  {
    stmts: stmts,
    tail: tail,
    meta: mb_meta(file, source, loc),
  }
}

///|
fn mb_value_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
) -> @ast.Expr raise @pub.CompileError {
  if mb_is_block_like(expr) {
    let block = mb_block_of_expr(file, source, expr)
    let meta = block.meta
    let result : @ast.Expr = {
      kind: @ast.ExprKind::BlockExpr(block),
      meta: meta,
    }
    result
  } else {
    mb_expr(file, source, expr)
  }
}

///|
/// 分支体、错误捕获体等需要块语义的位置：空花括号按空块表达式处理。
fn mb_block_context_value_expr(
  file : String,
  source : String,
  expr : @mb_ast.Expr,
) -> @ast.Expr raise @pub.CompileError {
  match mb_empty_map_as_block(file, source, expr) {
    Some(block) => {
      let meta = block.meta
      { kind: @ast.ExprKind::BlockExpr(block), meta: meta }
    }
    None => mb_value_expr(file, source, expr)
  }
}
