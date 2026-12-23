// SunLot 语义层 · 职责：列表推导、数组展开、正则匹配与折叠循环表达式的检查。

fn Checker::iterable_binding_types(
  self : Checker,
  source_ty : Type,
  pattern_count : Int,
  meta : @ast.NodeMeta,
) -> Array[Type] raise SemanticError {
  match source_ty {
    Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) => {
      let _ = pattern_count
      [self.subst.apply(elem)]
    }
    Map(key, value) => {
      if pattern_count == 2 {
        [self.subst.apply(key), self.subst.apply(value)]
      } else {
        [self.subst.apply(Tuple([key, value]))]
      }
    }
    TypeVar(_) => {
      let elem = self.fresh_var()
      let _ = self.subst.unify(source_ty, Array(elem))
      [elem]
    }
    other => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "遍历表达式类型必须为数组、定长数组或映射，实际为“" +
        type_text(other) + "”",
      ),
    )
  }
}

fn Checker::check_list_comprehension(
  self : Checker,
  comp : @ast.ListComprehensionExpr,
) -> ExprInfo raise SemanticError {
  let source_info = self.check_expr(comp.source, None)
  let source_ty = self.subst.apply(source_info.ty)
  let binding_types = self.iterable_binding_types(
    source_ty, comp.patterns.length(), comp.meta,
  )
  self.scopes.push()
  for i in 0..<comp.patterns.length() {
    let ty = if i < binding_types.length() {
      binding_types[i]
    } else if binding_types.length() == 1 {
      binding_types[0]
    } else {
      self.fresh_var()
    }
    let bindings = self.check_pattern(comp.patterns[i], ty)
    self.define_pattern_bindings(bindings)
  }
  let mut effects = source_info.effects
  match comp.filter {
    Some(filter_expr) => {
      let guard_info = self.check_expr(filter_expr, Some(Bool))
      match self.subst.apply(guard_info.ty) {
        Bool | TypeVar(_) => ()
        other => raise SemanticError(
          meta_diagnostic(
            filter_expr.meta, SE_TYPE_MISMATCH,
            "列表推导过滤条件必须为真伪类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      effects = merge_effects(effects, guard_info.effects)
    }
    None => ()
  }
  let body_info = self.check_expr(comp.body, None)
  let body_ty = self.subst.apply(body_info.ty)
  effects = merge_effects(effects, body_info.effects)
  self.scopes.pop()
  { ty: Array(body_ty), effects }
}

fn Checker::check_array_spread_literal(
  self : Checker,
  lit : @ast.ArraySpreadLiteral,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let mut elem_ty : Type = match expected {
    Some(Array(t)) | Some(FixedArray(t)) => self.subst.apply(t)
    _ => self.fresh_var()
  }
  let mut effects : Array[ErrorEffect] = []
  for element in lit.elements {
    match element {
      @ast.ArraySpreadElem::Item(expr) => {
        let info = self.check_expr(expr, Some(elem_ty))
        effects = merge_effects(effects, info.effects)
        let actual = self.subst.apply(info.ty)
        if !self.subst.unify(elem_ty, actual) {
          raise SemanticError(
            meta_diagnostic(
              expr.meta, SE_TYPE_MISMATCH,
              "数组展开字面量元素类型不一致：“" + type_text(elem_ty) +
              "”与“" + type_text(actual) + "”",
            ),
          )
        }
        elem_ty = self.subst.apply(elem_ty)
      }
      @ast.ArraySpreadElem::Spread(expr) => {
        let info = self.check_expr(expr, None)
        effects = merge_effects(effects, info.effects)
        let spread_ty = self.subst.apply(info.ty)
        let spread_elem = match spread_ty {
          Array(t) | FixedArray(t) | ArrayView(t) => self.subst.apply(t)
          other => raise SemanticError(
            meta_diagnostic(
              expr.meta, SE_TYPE_MISMATCH,
              "数组展开项必须为数组类型，实际为“" +
              type_text(other) + "”",
            ),
          )
        }
        if !self.subst.unify(elem_ty, spread_elem) {
          raise SemanticError(
            meta_diagnostic(
              expr.meta, SE_TYPE_MISMATCH,
              "数组展开项元素类型不一致：“" + type_text(elem_ty) +
              "”与“" + type_text(spread_elem) + "”",
            ),
          )
        }
        elem_ty = self.subst.apply(elem_ty)
      }
    }
  }
  let result_ty = if lit.is_fixed {
    @sem.Type::FixedArray(elem_ty)
  } else {
    @sem.Type::Array(elem_ty)
  }
  { ty: result_ty, effects }
}

fn Checker::check_regex_match(
  self : Checker,
  rm : @ast.RegexMatchExpr,
) -> ExprInfo raise SemanticError {
  let info = self.check_expr(rm.expr, Some(Text))
  let subject = self.subst.apply(info.ty)
  match subject {
    Text | StringView | TypeVar(_) => ()
    other => raise SemanticError(
      meta_diagnostic(
        rm.expr.meta, SE_TYPE_MISMATCH,
        "正则匹配对象必须为文本类型，实际为“" + type_text(other) + "”",
      ),
    )
  }
  for binding in rm.bindings {
    match binding.binder {
      Some(name) => {
        let symbol = self.make_pattern_symbol(name, Text, binding.meta)
        if !self.scopes.define(symbol) {
          raise SemanticError(
            meta_diagnostic(
              binding.meta, SE_DUPLICATE_DEFINITION,
              "正则匹配绑定“" + name + "”重复定义",
            ),
          )
        }
      }
      None => ()
    }
  }
  { ty: Bool, effects: info.effects }
}

fn Checker::check_fold_loop(
  self : Checker,
  fold : @ast.FoldLoopExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let source_info = self.check_expr(fold.source, None)
  let source_ty = self.subst.apply(source_info.ty)
  let binding_types = self.iterable_binding_types(source_ty, 1, fold.meta)
  self.scopes.push()
  let mut effects = source_info.effects
  for acc in fold.accumulators {
    let init_info = self.check_expr(acc.init, None)
    effects = merge_effects(effects, init_info.effects)
    let init_ty = self.subst.apply(init_info.ty)
    let symbol = make_symbol(
      self.current_pkg,
      acc.name,
      acc.name,
      LocalVariable(true),
      @ast.Visibility::Public,
      acc.meta,
      Some(init_ty),
    )
    if !self.scopes.define(symbol) {
      raise SemanticError(
        meta_diagnostic(
          acc.meta, SE_DUPLICATE_DEFINITION,
          "折叠循环累加名称“" + acc.name + "”重复定义",
        ),
      )
    }
  }
  if self.subst.apply(source_ty) is Map(_, _) {
    // Map 键值绑定保留给单模式（元组）或未来双模式扩展。
  }
  let pattern_ty = if binding_types.length() == 1 {
    binding_types[0]
  } else {
    self.fresh_var()
  }
  let bindings = self.check_pattern(fold.pattern, pattern_ty)
  self.define_pattern_bindings(bindings)
  self.loop_depth = self.loop_depth + 1
  let body_info = self.check_block(fold.body, Some(Unit))
  self.loop_depth = self.loop_depth - 1
  effects = merge_effects(effects, body_info.effects)
  let result_info = match fold.else_block {
    Some(block) => self.check_block(block, expected)
    None => { ty: Unit, effects: [] }
  }
  effects = merge_effects(effects, result_info.effects)
  let result_ty = self.subst.apply(result_info.ty)
  self.scopes.pop()
  { ty: result_ty, effects }
}

fn Checker::check_literal_regex(
  self : Checker,
  pattern : String,
) -> ExprInfo {
  let _ = pattern
  { ty: Regex, effects: [] }
}
