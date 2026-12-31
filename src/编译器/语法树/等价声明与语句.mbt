///|
fn eq_stmt_array(left : Array[Stmt], right : Array[Stmt]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_stmt(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_var_decl(left : VarDecl, right : VarDecl) -> Bool {
  if left.name != right.name || left.is_mut != right.is_mut ||
    left.visibility != right.visibility {
    return false
  }
  if !eq_opt_type(left.type_expr, right.type_expr) ||
    !eq_opt_expr(left.value, right.value) {
    return false
  }
  match (left.pattern, right.pattern) {
    (None, None) => true
    (Some(a), Some(b)) => eq_pattern(a, b)
    _ => false
  }
}

///|
fn eq_const_decl(left : ConstDecl, right : ConstDecl) -> Bool {
  left.name == right.name && left.visibility == right.visibility &&
  eq_opt_type(left.type_expr, right.type_expr) &&
  eq_expr(left.value, right.value)
}

///|
fn eq_if_stmt(left : IfStmt, right : IfStmt) -> Bool {
  eq_expr(left.condition, right.condition) &&
  eq_block(left.then_block, right.then_block) &&
  eq_opt_block(left.else_block, right.else_block)
}

///|
fn eq_loop_stmt(left : LoopStmt, right : LoopStmt) -> Bool {
  match (left.kind, right.kind) {
    (LoopStmtKind::While(lc, lb), LoopStmtKind::While(rc, rb)) =>
      eq_expr(lc, rc) && eq_block(lb, rb)
    (LoopStmtKind::ForIn(lp, le, lb), LoopStmtKind::ForIn(rp, re, rb)) =>
      eq_pattern(lp, rp) && eq_expr(le, re) && eq_block(lb, rb)
    (LoopStmtKind::ForInPair(lip, lvp, le, lb), LoopStmtKind::ForInPair(rip, rvp, re, rb)) =>
      eq_pattern(lip, rip) && eq_pattern(lvp, rvp) && eq_expr(le, re) &&
      eq_block(lb, rb)
    (LoopStmtKind::ForRange(lp, ls, le, lk, lb), LoopStmtKind::ForRange(rp, rs, re, rk, rb)) =>
      lk == rk && eq_pattern(lp, rp) && eq_expr(ls, rs) &&
      eq_expr(le, re) && eq_block(lb, rb)
    (LoopStmtKind::Forever(lb), LoopStmtKind::Forever(rb)) =>
      eq_block(lb, rb)
    _ => false
  }
}

///|
fn eq_match_stmt_arm(
  left : MatchStmtArm,
  right : MatchStmtArm,
) -> Bool {
  eq_pattern(left.pattern, right.pattern) &&
  eq_opt_expr(left.guard_expr, right.guard_expr) &&
  eq_block(left.body, right.body)
}

///|
fn eq_match_stmt_arms(
  left : Array[MatchStmtArm],
  right : Array[MatchStmtArm],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_match_stmt_arm(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_catch_arm(left : CatchArm, right : CatchArm) -> Bool {
  eq_pattern(left.pattern, right.pattern) && eq_block(left.body, right.body)
}

///|
fn eq_catch_arms(left : Array[CatchArm], right : Array[CatchArm]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_catch_arm(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_stmt(left : Stmt, right : Stmt) -> Bool {
  match (left.kind, right.kind) {
    (StmtKind::VarDecl(ld), StmtKind::VarDecl(rd)) =>
      eq_var_decl(ld, rd)
    (StmtKind::ConstDecl(ld), StmtKind::ConstDecl(rd)) =>
      eq_const_decl(ld, rd)
    (StmtKind::Assign(la), StmtKind::Assign(ra)) =>
      la.op == ra.op && eq_expr(la.target, ra.target) &&
      eq_expr(la.value, ra.value)
    (StmtKind::Append(la), StmtKind::Append(ra)) =>
      eq_expr(la.target, ra.target) && eq_expr(la.value, ra.value)
    (StmtKind::ExprStmt(le), StmtKind::ExprStmt(re)) =>
      eq_expr(le, re)
    (StmtKind::Comment(lt), StmtKind::Comment(rt)) => lt == rt
    (StmtKind::If(li), StmtKind::If(ri)) =>
      eq_if_stmt(li, ri)
    (StmtKind::Loop(ll), StmtKind::Loop(rl)) =>
      eq_loop_stmt(ll, rl)
    (StmtKind::Match(lm), StmtKind::Match(rm)) =>
      eq_expr(lm.scrutinee, rm.scrutinee) &&
      eq_match_stmt_arms(lm.arms, rm.arms)
    (StmtKind::Display(la), StmtKind::Display(ra)) =>
      eq_expr_array(la, ra)
    (StmtKind::Assert(le), StmtKind::Assert(re)) =>
      eq_expr(le, re)
    (StmtKind::Evaluate(le), StmtKind::Evaluate(re)) =>
      eq_expr(le, re)
    (StmtKind::Sequence(ls), StmtKind::Sequence(rs)) =>
      eq_stmt_array(ls, rs)
    (StmtKind::Return(lv), StmtKind::Return(rv)) =>
      eq_opt_expr(lv, rv)
    (StmtKind::Break, StmtKind::Break) => true
    (StmtKind::Continue, StmtKind::Continue) => true
    (StmtKind::ErrorPropagate(le), StmtKind::ErrorPropagate(re)) =>
      eq_expr(le, re)
    (StmtKind::Raise(le), StmtKind::Raise(re)) =>
      eq_expr(le, re)
    (StmtKind::TryCatch(lt), StmtKind::TryCatch(rt)) =>
      eq_expr(lt.body, rt.body) && eq_catch_arms(lt.catches, rt.catches) &&
      lt.no_error_name == rt.no_error_name &&
      eq_opt_block(lt.no_error_block, rt.no_error_block)
    (StmtKind::Cleanup(lc), StmtKind::Cleanup(rc)) =>
      lc.kind == rc.kind && eq_block(lc.body, rc.body)
    (StmtKind::Block(lb), StmtKind::Block(rb)) =>
      eq_block(lb, rb)
    (StmtKind::LocalFunction(lf), StmtKind::LocalFunction(rf)) =>
      eq_function_decl(lf, rf)
    _ => false
  }
}

///|
fn eq_effect(left : EffectSpec?, right : EffectSpec?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(EffectSpec::NoRaise), Some(EffectSpec::NoRaise)) => true
    (Some(EffectSpec::RaiseAny), Some(EffectSpec::RaiseAny)) => true
    (Some(EffectSpec::RaisePolymorphic), Some(EffectSpec::RaisePolymorphic)) => true
    (Some(EffectSpec::RaiseTypes(lt)), Some(EffectSpec::RaiseTypes(rt))) =>
      eq_type_array(lt, rt)
    _ => false
  }
}

///|
fn eq_function_decl(left : FunctionDecl, right : FunctionDecl) -> Bool {
  if left.name != right.name || left.kind != right.kind ||
    left.visibility != right.visibility || left.is_async != right.is_async ||
    left.extern_platform != right.extern_platform ||
    left.extern_name != right.extern_name ||
    left.intrinsic != right.intrinsic ||
    left.autofill_labels.length() != right.autofill_labels.length() ||
    !eq_type_params(left.type_params, right.type_params) ||
    !eq_params(left.params, right.params) ||
    !eq_opt_type(left.return_type, right.return_type) ||
    !eq_opt_block(left.body, right.body) ||
    !eq_effect(left.effect, right.effect) {
    return false
  }
  true
}

///|
fn eq_field_decl(left : FieldDecl, right : FieldDecl) -> Bool {
  left.name == right.name && left.is_mut == right.is_mut &&
  left.visibility == right.visibility &&
  eq_type_expr(left.type_expr, right.type_expr)
}

///|
fn eq_field_decls(left : Array[FieldDecl], right : Array[FieldDecl]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_field_decl(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_struct_decl(left : StructDecl, right : StructDecl) -> Bool {
  left.name == right.name && left.visibility == right.visibility &&
  left.derives == right.derives &&
  eq_type_params(left.type_params, right.type_params) &&
  eq_field_decls(left.fields, right.fields)
}

///|
fn eq_enum_payload(left : EnumPayload, right : EnumPayload) -> Bool {
  match (left, right) {
    (EnumPayload::Unit, EnumPayload::Unit) => true
    (EnumPayload::Tuple(la), EnumPayload::Tuple(ra)) =>
      eq_type_array(la, ra)
    (EnumPayload::Record(lf), EnumPayload::Record(rf)) =>
      eq_field_decls(lf, rf)
    _ => false
  }
}

///|
fn eq_enum_variant(left : EnumVariantDecl, right : EnumVariantDecl) -> Bool {
  left.name == right.name && eq_enum_payload(left.payload, right.payload)
}

///|
fn eq_enum_variants(
  left : Array[EnumVariantDecl],
  right : Array[EnumVariantDecl],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for index in 0..<left.length() {
    if !eq_enum_variant(left[index], right[index]) {
      return false
    }
  }
  true
}

///|
fn eq_enum_decl(left : EnumDecl, right : EnumDecl) -> Bool {
  left.name == right.name && left.visibility == right.visibility &&
  left.derives == right.derives && left.is_error == right.is_error &&
  eq_type_params(left.type_params, right.type_params) &&
  eq_enum_variants(left.variants, right.variants)
}

///|
fn eq_method_sig(left : MethodSig, right : MethodSig) -> Bool {
  left.name == right.name && eq_type_params(left.type_params, right.type_params) &&
  eq_params(left.params, right.params) &&
  eq_opt_type(left.return_type, right.return_type) &&
  eq_effect(left.effect, right.effect)
}

///|
fn eq_trait_decl(left : TraitDecl, right : TraitDecl) -> Bool {
  if left.name != right.name || left.visibility != right.visibility ||
    !eq_type_params(left.type_params, right.type_params) ||
    !eq_type_array(left.super_traits, right.super_traits) ||
    left.methods.length() != right.methods.length() {
    return false
  }
  for index in 0..<left.methods.length() {
    if !eq_method_sig(left.methods[index], right.methods[index]) {
      return false
    }
  }
  true
}

///|
fn eq_impl_decl(left : ImplDecl, right : ImplDecl) -> Bool {
  if !eq_type_params(left.type_params, right.type_params) ||
    !eq_opt_type(left.trait_type, right.trait_type) ||
    !eq_type_expr(left.for_type, right.for_type) ||
    left.methods.length() != right.methods.length() {
    return false
  }
  for index in 0..<left.methods.length() {
    if !eq_function_decl(left.methods[index], right.methods[index]) {
      return false
    }
  }
  true
}

///|
fn eq_import_decl(left : ImportDecl, right : ImportDecl) -> Bool {
  if left.path != right.path || left.package_alias != right.package_alias ||
    left.kind != right.kind || left.member_aliases.length() != right.member_aliases.length() {
    return false
  }
  for index in 0..<left.member_aliases.length() {
    let lm = left.member_aliases[index]
    let rm = right.member_aliases[index]
    if lm.source_name != rm.source_name || lm.target_name != rm.target_name {
      return false
    }
  }
  true
}

///|
fn eq_type_alias(left : TypeAliasDecl, right : TypeAliasDecl) -> Bool {
  left.name == right.name && left.visibility == right.visibility &&
  eq_type_params(left.type_params, right.type_params) &&
  eq_type_expr(left.target, right.target)
}

///|
fn eq_test_decl(left : TestDecl, right : TestDecl) -> Bool {
  left.name == right.name && left.filter.ignored == right.filter.ignored &&
  left.filter.expects_failure == right.filter.expects_failure &&
  eq_block(left.body, right.body)
}

///|
fn eq_using_decl(left : UsingDecl, right : UsingDecl) -> Bool {
  left.path == right.path && left.package_alias == right.package_alias &&
  eq_array_string(left.values, right.values) &&
  eq_array_string(left.types, right.types) &&
  eq_array_string(left.traits, right.traits) &&
  left.visibility == right.visibility
}

///|
fn eq_refined_decl(
  left : RefinedTypeDecl,
  right : RefinedTypeDecl,
) -> Bool {
  left.name == right.name && left.value_name == right.value_name &&
  left.compile_time == right.compile_time &&
  eq_type_params(left.type_params, right.type_params) &&
  eq_type_expr(left.base_type, right.base_type) &&
  eq_block(left.body, right.body)
}

///|
fn eq_top_item(left : TopItem, right : TopItem) -> Bool {
  match (left.kind, right.kind) {
    (TopItemKind::Import(la), TopItemKind::Import(ra)) =>
      eq_import_decl(la, ra)
    (TopItemKind::Function(la), TopItemKind::Function(ra)) =>
      eq_function_decl(la, ra)
    (TopItemKind::Struct(la), TopItemKind::Struct(ra)) =>
      eq_struct_decl(la, ra)
    (TopItemKind::Enum(la), TopItemKind::Enum(ra)) =>
      eq_enum_decl(la, ra)
    (TopItemKind::ErrorType(la), TopItemKind::ErrorType(ra)) =>
      eq_enum_decl(la, ra)
    (TopItemKind::Trait(la), TopItemKind::Trait(ra)) =>
      eq_trait_decl(la, ra)
    (TopItemKind::Impl(la), TopItemKind::Impl(ra)) =>
      eq_impl_decl(la, ra)
    (TopItemKind::TypeAlias(la), TopItemKind::TypeAlias(ra)) =>
      eq_type_alias(la, ra)
    (TopItemKind::VarDecl(la), TopItemKind::VarDecl(ra)) =>
      eq_var_decl(la, ra)
    (TopItemKind::ConstDecl(la), TopItemKind::ConstDecl(ra)) =>
      eq_const_decl(la, ra)
    (TopItemKind::Statement(la), TopItemKind::Statement(ra)) =>
      eq_stmt(la, ra)
    (TopItemKind::PublicList(la), TopItemKind::PublicList(ra)) =>
      eq_array_string(la, ra)
    (TopItemKind::ModuleInit(la), TopItemKind::ModuleInit(ra)) =>
      eq_block(la, ra)
    (TopItemKind::RefinedType(la), TopItemKind::RefinedType(ra)) =>
      eq_refined_decl(la, ra)
    (TopItemKind::Test(la), TopItemKind::Test(ra)) =>
      eq_test_decl(la, ra)
    (TopItemKind::Using(la), TopItemKind::Using(ra)) =>
      eq_using_decl(la, ra)
    _ => false
  }
}

///|
/// 比较两个包节点；忽略所有 NodeMeta 中的文件、语言与源位置。
pub fn equal_package_ignoring_meta(
  left : PackageNode,
  right : PackageNode,
) -> Bool {
  if left.name != right.name || left.items.length() != right.items.length() {
    return false
  }
  for index in 0..<left.items.length() {
    if !eq_top_item(left.items[index], right.items[index]) {
      return false
    }
  }
  true
}
