///|
/// 忽略 NodeMeta 的统一语法树结构等价判断。

///|
fn eq_array_string(left : Array[String], right : Array[String]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if left[index] != right[index] {
      return false
    }
  }
  true
}

///|
fn eq_type_array(left : Array[TypeExpr], right : Array[TypeExpr]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_type_expr(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_opt_type(left : TypeExpr?, right : TypeExpr?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => eq_type_expr(a, b)
    _ => false
  }
}

///|
fn eq_type_expr(left : TypeExpr, right : TypeExpr) -> Bool {
  match (left.kind, right.kind) {
    (TypeKind::Named(ln, la, largs), TypeKind::Named(rn, ra, rargs)) =>
      ln == rn && la == ra && eq_type_array(largs, rargs)
    (TypeKind::Tuple(la), TypeKind::Tuple(ra)) =>
      eq_type_array(la, ra)
    (TypeKind::Function(lp, lr, le), TypeKind::Function(rp, rr, re)) =>
      eq_type_array(lp, rp) && eq_opt_type(lr, rr) && eq_effect(le, re)
    (TypeKind::Array(la), TypeKind::Array(ra)) =>
      eq_type_expr(la, ra)
    (TypeKind::FixedArray(la), TypeKind::FixedArray(ra)) =>
      eq_type_expr(la, ra)
    (TypeKind::Map(lk, lv), TypeKind::Map(rk, rv)) =>
      eq_type_expr(lk, rk) && eq_type_expr(lv, rv)
    (TypeKind::Option(la), TypeKind::Option(ra)) =>
      eq_type_expr(la, ra)
    (TypeKind::Result(lok, lerr), TypeKind::Result(rok, rerr)) =>
      eq_type_expr(lok, rok) && eq_type_expr(lerr, rerr)
    (TypeKind::Ref(la), TypeKind::Ref(ra)) =>
      eq_type_expr(la, ra)
    (TypeKind::Unit, TypeKind::Unit) => true
    (TypeKind::Infer, TypeKind::Infer) => true
    (TypeKind::SelfType, TypeKind::SelfType) => true
    _ => false
  }
}

///|
fn eq_type_param(left : TypeParam, right : TypeParam) -> Bool {
  left.name == right.name && eq_type_array(left.constraints, right.constraints)
}

///|
fn eq_type_params(
  left : Array[TypeParam],
  right : Array[TypeParam],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_type_param(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_field_pattern(
  left : FieldPattern,
  right : FieldPattern,
) -> Bool {
  if left.name != right.name || left.is_pun != right.is_pun {
    return false
  }
  match (left.pattern, right.pattern) {
    (None, None) => true
    (Some(a), Some(b)) => eq_pattern(a, b)
    _ => false
  }
}

///|
fn eq_field_patterns(
  left : Array[FieldPattern],
  right : Array[FieldPattern],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_field_pattern(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_pattern_array(
  left : Array[Pattern],
  right : Array[Pattern],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_pattern(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_pattern(left : Pattern, right : Pattern) -> Bool {
  match (left.kind, right.kind) {
    (PatternKind::Wildcard, PatternKind::Wildcard) => true
    (PatternKind::Var(ln), PatternKind::Var(rn)) => ln == rn
    (PatternKind::Literal(la), PatternKind::Literal(ra)) =>
      la == ra
    (PatternKind::Constructor(ln, la, lp), PatternKind::Constructor(rn, ra, rp)) =>
      ln == rn && la == ra && eq_pattern_array(lp, rp)
    (PatternKind::ConstructorFields(ln, la, lf), PatternKind::ConstructorFields(rn, ra, rf)) =>
      ln == rn && la == ra && eq_field_patterns(lf, rf)
    (PatternKind::ConstructorFieldsOpen(ln, la, lf), PatternKind::ConstructorFieldsOpen(rn, ra, rf)) =>
      ln == rn && la == ra && eq_field_patterns(lf, rf)
    (PatternKind::RecordTyped(ln, lf), PatternKind::RecordTyped(rn, rf)) =>
      ln == rn && eq_field_patterns(lf, rf)
    (PatternKind::Tuple(li), PatternKind::Tuple(ri)) =>
      eq_pattern_array(li, ri)
    (PatternKind::Array(li, lr), PatternKind::Array(ri, rr)) =>
      lr == rr && eq_pattern_array(li, ri)
    (PatternKind::ArrayRest(lb, la, lr), PatternKind::ArrayRest(rb, ra, rr)) =>
      lr == rr && eq_pattern_array(lb, rb) && eq_pattern_array(la, ra)
    (PatternKind::BitString(ln, lp), PatternKind::BitString(rn, rp)) =>
      ln == rn && eq_pattern(lp, rp)
    (PatternKind::Record(lf, lr), PatternKind::Record(rf, rr)) =>
      lr == rr && eq_field_patterns(lf, rf)
    (PatternKind::Map(le, lo), PatternKind::Map(re, ro)) => {
      if lo != ro || le.length() != re.length() {
        return false
      }
      for i in 0..<le.length() {
        if le[i].key != re[i].key || !eq_pattern(le[i].pattern, re[i].pattern) {
          return false
        }
      }
      true
    }
    (PatternKind::Range(ls, le, lk), PatternKind::Range(rs, re, rk)) =>
      lk == rk && eq_opt_expr(ls, rs) && eq_opt_expr(le, re)
    (PatternKind::Or(ll, lr), PatternKind::Or(rl, rr)) =>
      eq_pattern(ll, rl) && eq_pattern(lr, rr)
    (PatternKind::As(lp, ln), PatternKind::As(rp, rn)) =>
      ln == rn && eq_pattern(lp, rp)
    (PatternKind::Typed(lp, lt), PatternKind::Typed(rp, rt)) =>
      eq_pattern(lp, rp) && eq_type_expr(lt, rt)
    (PatternKind::With(lp, lb), PatternKind::With(rp, rb)) => {
      if !eq_pattern(lp, rp) || lb.length() != rb.length() {
        return false
      }
      for i in 0..<lb.length() {
        if lb[i].name != rb[i].name || !eq_expr(lb[i].value, rb[i].value) {
          return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn eq_param(left : Param, right : Param) -> Bool {
  if left.name != right.name || left.is_mut != right.is_mut ||
    left.kind != right.kind || left.label != right.label {
    return false
  }
  if !eq_opt_type(left.type_expr, right.type_expr) {
    return false
  }
  match (left.default_value, right.default_value) {
    (None, None) => ()
    (Some(a), Some(b)) => if !eq_expr(a, b) {
      return false
    }
    _ => return false
  }
  match (left.pattern, right.pattern) {
    (None, None) => true
    (Some(a), Some(b)) => eq_pattern(a, b)
    _ => false
  }
}

///|
fn eq_params(left : Array[Param], right : Array[Param]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_param(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_expr_array(left : Array[Expr], right : Array[Expr]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_expr(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_opt_expr(left : Expr?, right : Expr?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => eq_expr(a, b)
    _ => false
  }
}

///|
fn eq_string_part(
  left : StringPart,
  right : StringPart,
) -> Bool {
  match (left, right) {
    (StringPart::Text(a), StringPart::Text(b)) => a == b
    (StringPart::Expr(a), StringPart::Expr(b)) => eq_expr(a, b)
    (StringPart::Callback(a), StringPart::Callback(b)) => eq_expr(a, b)
    _ => false
  }
}

///|
fn eq_string_parts(
  left : Array[StringPart],
  right : Array[StringPart],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_string_part(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_field_init(left : FieldInit, right : FieldInit) -> Bool {
  left.name == right.name && eq_expr(left.value, right.value)
}

///|
fn eq_field_inits(
  left : Array[FieldInit],
  right : Array[FieldInit],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_field_init(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_map_entry(left : MapEntry, right : MapEntry) -> Bool {
  eq_expr(left.key, right.key) && eq_expr(left.value, right.value)
}

///|
fn eq_map_entries(
  left : Array[MapEntry],
  right : Array[MapEntry],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_map_entry(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_match_arm(left : MatchArm, right : MatchArm) -> Bool {
  eq_pattern(left.pattern, right.pattern) &&
  eq_opt_expr(left.guard_expr, right.guard_expr) &&
  eq_expr(left.body, right.body)
}

///|
fn eq_match_arms(
  left : Array[MatchArm],
  right : Array[MatchArm],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_match_arm(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_catch_expr_arm(
  left : CatchExprArm,
  right : CatchExprArm,
) -> Bool {
  eq_pattern(left.pattern, right.pattern) && eq_expr(left.body, right.body)
}

///|
fn eq_catch_expr_arms(
  left : Array[CatchExprArm],
  right : Array[CatchExprArm],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_catch_expr_arm(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_expr(left : Expr, right : Expr) -> Bool {
  match (left.kind, right.kind) {
    (ExprKind::Literal(la), ExprKind::Literal(ra)) => la == ra
    (ExprKind::StringInterp(li), ExprKind::StringInterp(ri)) =>
      eq_opt_expr(li.receiver, ri.receiver) &&
      eq_string_parts(li.parts, ri.parts)
    (ExprKind::Var(ln), ExprKind::Var(rn)) => ln == rn
    (ExprKind::PackageRef(ln), ExprKind::PackageRef(rn)) => ln == rn
    (ExprKind::Binary(lb), ExprKind::Binary(rb)) =>
      lb.op == rb.op && eq_expr(lb.left, rb.left) &&
      eq_expr(lb.right, rb.right)
    (ExprKind::Unary(lu), ExprKind::Unary(ru)) =>
      lu.op == ru.op && eq_expr(lu.operand, ru.operand)
    (ExprKind::Call(lc), ExprKind::Call(rc)) =>
      lc.style == rc.style && eq_expr(lc.callee, rc.callee) &&
      eq_expr_array(lc.args, rc.args) && lc.arg_labels == rc.arg_labels &&
      eq_type_array(lc.type_args, rc.type_args)
    (ExprKind::Member(lm), ExprKind::Member(rm)) =>
      lm.member_name == rm.member_name && eq_expr(lm.object, rm.object)
    (ExprKind::Index(li), ExprKind::Index(ri)) =>
      eq_expr(li.object, ri.object) && eq_expr(li.index, ri.index)
    (ExprKind::Slice(ls), ExprKind::Slice(rs)) =>
      eq_expr(ls.object, rs.object) &&
      eq_opt_expr(ls.start_index, rs.start_index) &&
      eq_opt_expr(ls.end_index, rs.end_index)
    (ExprKind::ArrayLiteral(la), ExprKind::ArrayLiteral(ra)) =>
      la.is_fixed == ra.is_fixed && eq_expr_array(la.elements, ra.elements)
    (ExprKind::MapLiteral(lm), ExprKind::MapLiteral(rm)) =>
      eq_map_entries(lm.entries, rm.entries)
    (ExprKind::StructLiteral(ls), ExprKind::StructLiteral(rs)) =>
      ls.type_name == rs.type_name && ls.package_alias == rs.package_alias &&
      eq_field_inits(ls.fields, rs.fields) && eq_opt_expr(ls.spread, rs.spread)
    (ExprKind::MatchExpr(lm), ExprKind::MatchExpr(rm)) =>
      eq_expr(lm.scrutinee, rm.scrutinee) && eq_match_arms(lm.arms, rm.arms)
    (ExprKind::IfExpr(li), ExprKind::IfExpr(ri)) => {
      if !eq_expr(li.condition, ri.condition) || !eq_block(li.then_block, ri.then_block) {
        return false
      }
      match (li.else_block, ri.else_block) {
        (None, None) => true
        (Some(a), Some(b)) => eq_block(a, b)
        _ => false
      }
    }
    (ExprKind::BlockExpr(lb), ExprKind::BlockExpr(rb)) =>
      eq_block(lb, rb)
    (ExprKind::Closure(lc), ExprKind::Closure(rc)) =>
      eq_params(lc.params, rc.params) &&
      eq_opt_type(lc.return_type, rc.return_type) &&
      eq_block(lc.body, rc.body) && lc.is_async == rc.is_async &&
      eq_effect(lc.effect, rc.effect)
    (ExprKind::Tuple(li), ExprKind::Tuple(ri)) =>
      eq_expr_array(li, ri)
    (ExprKind::Range(lr), ExprKind::Range(rr)) =>
      lr.kind == rr.kind && eq_opt_expr(lr.start, rr.start) &&
      eq_opt_expr(lr.end, rr.end)
    (ExprKind::Propagate(lp), ExprKind::Propagate(rp)) =>
      lp.mode == rp.mode && eq_expr(lp.expr, rp.expr)
    (ExprKind::TryExpr(lt), ExprKind::TryExpr(rt)) =>
      eq_expr(lt.body, rt.body) &&
      eq_catch_expr_arms(lt.catches, rt.catches) &&
      lt.no_error_name == rt.no_error_name &&
      eq_opt_expr(lt.no_error_expr, rt.no_error_expr)
    (ExprKind::IsExpr(li), ExprKind::IsExpr(ri)) =>
      eq_expr(li.expr, ri.expr) && eq_pattern(li.pattern, ri.pattern)
    (ExprKind::Constraint(lc), ExprKind::Constraint(rc)) =>
      eq_expr(lc.expr, rc.expr) && eq_type_expr(lc.type_expr, rc.type_expr)
    (ExprKind::EnumLiteral(le), ExprKind::EnumLiteral(re)) =>
      le.type_name == re.type_name && le.package_alias == re.package_alias &&
      le.constructor == re.constructor && eq_field_inits(le.fields, re.fields)
    (ExprKind::FunctionRef(li), ExprKind::FunctionRef(ri)) =>
      eq_expr(li, ri)
    (ExprKind::Conversion(lc), ExprKind::Conversion(rc)) =>
      lc.type_name == rc.type_name && lc.bit_pattern == rc.bit_pattern &&
      eq_expr(lc.expr, rc.expr)
    _ => false
  }
}

///|
fn eq_block(left : Block, right : Block) -> Bool {
  if !eq_stmt_array(left.stmts, right.stmts) {
    return false
  }
  eq_opt_expr(left.tail, right.tail)
}

///|
fn eq_opt_block(left : Block?, right : Block?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => eq_block(a, b)
    _ => false
  }
}
