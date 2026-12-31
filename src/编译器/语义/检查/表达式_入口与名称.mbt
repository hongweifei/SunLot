// SunLot 语义层 · 职责：表达式入口、类型化节点与名称引用检查。

///|
/// 表达式种类的中文名称。
fn expr_kind_name(expr : @ast.Expr) -> String {
  match expr.kind {
    @ast.ExprKind::Literal(_) => "字面量"
    @ast.ExprKind::StringInterp(_) => "文本插值"
    @ast.ExprKind::Var(_) => "名称引用"
    @ast.ExprKind::PackageRef(_) => "包引用"
    @ast.ExprKind::Binary(_) => "二元运算"
    @ast.ExprKind::Unary(_) => "一元运算"
    @ast.ExprKind::Call(_) => "调用"
    @ast.ExprKind::Member(_) => "成员访问"
    @ast.ExprKind::Index(_) => "下标访问"
    @ast.ExprKind::Slice(_) => "数组切片"
    @ast.ExprKind::ArrayLiteral(_) => "表字面量"
    @ast.ExprKind::MapLiteral(_) => "映射字面量"
    @ast.ExprKind::StructLiteral(_) => "记录字面量"
    @ast.ExprKind::MatchExpr(_) => "模式匹配表达式"
    @ast.ExprKind::IfExpr(_) => "条件表达式"
    @ast.ExprKind::BlockExpr(_) => "语句块表达式"
    @ast.ExprKind::Closure(_) => "匿名函数"
    @ast.ExprKind::Tuple(_) => "元组"
    @ast.ExprKind::Range(_) => "范围"
    @ast.ExprKind::Propagate(_) => "错误传播"
    @ast.ExprKind::TryExpr(_) => "错误捕获"
    @ast.ExprKind::IsExpr(_) => "类型判断"
    @ast.ExprKind::Constraint(_) => "类型约束"
    @ast.ExprKind::EnumLiteral(_) => "枚举字面量"
    @ast.ExprKind::FunctionRef(_) => "函数引用"
    @ast.ExprKind::Conversion(_) => "类型转换"
    @ast.ExprKind::ListComprehension(_) => "列表推导"
    @ast.ExprKind::ArraySpreadLiteral(_) => "数组展开字面量"
    @ast.ExprKind::RegexLiteral(_) => "正则字面量"
    @ast.ExprKind::RegexMatch(_) => "正则匹配"
    @ast.ExprKind::LexMatch(_) => "词法扫描匹配"
    @ast.ExprKind::IterLiteral(_) => "迭代字面量"
    @ast.ExprKind::FoldLoop(_) => "折叠循环"
    @ast.ExprKind::ForLoop(_) => "状态循环"
  }
}

///|
/// 符号种类的中文名称。
fn symbol_kind_name(kind : SymbolKind) -> String {
  match kind {
    LocalVariable(_) => "局部名称"
    GlobalVariable(_) => "全局变量"
    Constant => "固定名称"
    Function => "函数"
    StructType => "记录类型"
    EnumType => "枚举类型"
    ErrorType => "错误类型"
    Constructor(_) => "构造子"
    TraitType => "特质"
    TraitMethod(_) => "特质方法"
    TypeAlias => "类型别名"
    RefinedType => "细化类型"
  }
}

///|
/// 由统一符号构造符号引用。
fn symbol_reference_from_symbol(
  symbol : Symbol,
  local : Bool,
) -> SymbolReference {
  {
    package_name: symbol.pkg,
    symbol_name: symbol.name,
    display_name: symbol.display_name,
    kind: symbol_kind_name(symbol.kind),
    ty: symbol.ty,
    local: local,
  }
}

///|
/// 由构造子解析结果构造符号引用。
fn symbol_reference_from_constructor(
  ctor : ConstructorRef,
  result_ty : Type,
) -> SymbolReference {
  {
    package_name: ctor.pkg,
    symbol_name: ctor.name,
    display_name: ctor.display_name,
    kind: "构造子",
    ty: Some(result_ty),
    local: false,
  }
}

///|
/// 按名称解析符号引用；解析失败返回空值。
fn Checker::symbol_reference_for_name(
  self : Checker,
  name : String,
  result_ty : Type,
) -> SymbolReference? {
  let segments = split_text(name, "::")
  if segments.length() == 1 {
    match self.scopes.lookup(name) {
      Some(symbol) => return Some(symbol_reference_from_symbol(symbol, true))
      None => ()
    }
    match self.table.resolve_value(self.current_pkg, name, None) {
      Found(symbol) => return Some(symbol_reference_from_symbol(symbol, false))
      NotAType(symbol) => return Some(symbol_reference_from_symbol(symbol, false))
      Invisible(_) => ()
      NotFound => ()
    }
    match self.table.resolve_constructor(self.current_pkg, name, None) {
      Found(ctor) => return Some(symbol_reference_from_constructor(ctor, result_ty))
      Invisible(ctor) => return Some(symbol_reference_from_constructor(ctor, result_ty))
      NotFound | QualifierNotFound => ()
    }
    None
  } else {
    let raw_last = segments[segments.length() - 1]
    let mut qualifier = ""
    for i in 0..<(segments.length() - 1) {
      if i > 0 {
        qualifier = qualifier + "::"
      }
      qualifier = qualifier + segments[i]
    }
    if segments.length() == 2 {
      match self.table.resolve_value(
        self.current_pkg, raw_last, Some(segments[0]),
      ) {
        Found(symbol) => return Some(symbol_reference_from_symbol(symbol, false))
        NotAType(symbol) => return Some(symbol_reference_from_symbol(symbol, false))
        Invisible(_) => ()
        NotFound => ()
      }
    }
    match self.table.resolve_constructor(
      self.current_pkg, raw_last, Some(qualifier),
    ) {
      Found(ctor) => Some(symbol_reference_from_constructor(ctor, result_ty))
      Invisible(ctor) => Some(symbol_reference_from_constructor(ctor, result_ty))
      NotFound | QualifierNotFound => None
    }
  }
}

///|
/// 为表达式解析符号引用。
fn Checker::symbol_reference_for_expr(
  self : Checker,
  expr : @ast.Expr,
  result_ty : Type,
) -> SymbolReference? {
  match expr.kind {
    @ast.ExprKind::Var(name) =>
      self.symbol_reference_for_name(name, result_ty)
    @ast.ExprKind::FunctionRef(inner) =>
      self.symbol_reference_for_expr(inner, result_ty)
    @ast.ExprKind::Call(call) => match call.callee.kind {
      @ast.ExprKind::Var(name) =>
        self.symbol_reference_for_name(name, result_ty)
      @ast.ExprKind::Member(member) => match member.object.kind {
        @ast.ExprKind::PackageRef(surface_alias) => {
          let target = self.table.resolve_package_alias(
            self.current_pkg, surface_alias,
          )
          let actual = self.table.resolve_member_target(
            self.current_pkg, surface_alias, member.member_name,
          )
          match target {
            Some(target_pkg) => match self.table.resolve_in_package(
              target_pkg, actual, self.current_pkg,
            ) {
              Found(symbol) => Some(symbol_reference_from_symbol(symbol, false))
              NotAType(symbol) => Some(symbol_reference_from_symbol(symbol, false))
              Invisible(symbol) => Some(symbol_reference_from_symbol(symbol, false))
              NotFound => None
            }
            None => None
          }
        }
        _ => None
      }
      _ => None
    }
    _ => None
  }
}

///|
/// 检查表达式并按期望类型施加约束，同时记录类型化节点。
fn Checker::check_expr(
  self : Checker,
  expr : @ast.Expr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let parent_id = self.current_parent
  let node_id = self.alloc_node_id()
  let saved_metadata = self.pending_metadata
  self.pending_metadata = None
  self.current_parent = Some(node_id)
  let info = self.check_expr_inner(expr, expected)
  let resolved_ty = self.subst.apply(info.ty)
  let symbol = self.symbol_reference_for_expr(expr, resolved_ty)
  let node_metadata = self.pending_metadata
  self.pending_metadata = saved_metadata
  self.record_typed_node(
    node_id,
    parent_id,
    expr_kind_name(expr),
    resolved_ty,
    info.effects,
    symbol,
    Some(expr),
    None,
    None,
    node_metadata,
    expr.meta,
  )
  self.current_parent = parent_id
  { ty: resolved_ty, effects: info.effects }
}

///|
/// 检查表达式内部实现并按期望类型施加约束。
fn Checker::check_expr_inner(
  self : Checker,
  expr : @ast.Expr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let info = match expr.kind {
    @ast.ExprKind::Literal(lit) => {
      ty: self.check_literal(lit, expected, expr.meta),
      effects: [],
    }
    @ast.ExprKind::StringInterp(interp) => self.check_string_interp(interp)
    @ast.ExprKind::Var(name) => self.check_var_expr(name, expr.meta, expected)
    @ast.ExprKind::PackageRef(_) => raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_UNDEFINED_NAME,
        "包引用不能单独作为值表达式",
      ),
    )
    @ast.ExprKind::Binary(binary) => self.check_binary(binary, expr.meta)
    @ast.ExprKind::Unary(unary) => self.check_unary(unary, expr.meta, expected)
    @ast.ExprKind::Call(call) => self.check_call(call, expected)
    @ast.ExprKind::Member(member_expr) => self.check_member(member_expr, expr.meta)
    @ast.ExprKind::Index(index) => self.check_index(index, expr.meta)
    @ast.ExprKind::Slice(slice) => self.check_slice(slice, expr.meta)
    @ast.ExprKind::ArrayLiteral(array_lit) => self.check_array_literal(
      array_lit, expected, expr.meta,
    )
    @ast.ExprKind::MapLiteral(map_lit) => self.check_map_literal(
      map_lit, expected, expr.meta,
    )
    @ast.ExprKind::StructLiteral(struct_lit) => self.check_struct_literal(
      struct_lit, expected, expr.meta,
    )
    @ast.ExprKind::MatchExpr(match_expr) => self.check_match_expr(
      match_expr, expected, expr.meta,
    )
    @ast.ExprKind::IfExpr(if_expr) => self.check_if_expr(
      if_expr, expected, expr.meta,
    )
    @ast.ExprKind::BlockExpr(block) => self.check_block(block, expected)
    @ast.ExprKind::Closure(closure) => self.check_closure(
      closure, expected, expr.meta,
    )
    @ast.ExprKind::Tuple(items) => self.check_tuple_expr(
      items, expected, expr.meta,
    )
    @ast.ExprKind::Range(range_expr) => self.check_range_expr(
      range_expr, expected, expr.meta,
    )
    @ast.ExprKind::Propagate(propagate) => self.check_propagate(
      propagate, expr.meta,
    )
    @ast.ExprKind::TryExpr(try_expr) => self.check_try_expr(
      try_expr, expected, expr.meta,
    )
    @ast.ExprKind::IsExpr(is_expr) => self.check_is_expr(
      is_expr, expr.meta,
    )
    @ast.ExprKind::Constraint(constraint) => self.check_constraint(
      constraint, expr.meta,
    )
    @ast.ExprKind::EnumLiteral(enum_lit) => self.check_enum_literal(
      enum_lit, expected, expr.meta,
    )
    @ast.ExprKind::FunctionRef(inner) => self.check_function_ref(
      inner, expr.meta,
    )
    @ast.ExprKind::Conversion(conversion) => self.check_conversion(
      conversion, expr.meta,
    )
    @ast.ExprKind::ListComprehension(comp) =>
      self.check_list_comprehension(comp, expected)
    @ast.ExprKind::ArraySpreadLiteral(lit) =>
      self.check_array_spread_literal(lit, expected)
    @ast.ExprKind::RegexLiteral(pattern) =>
      self.check_literal_regex(pattern)
    @ast.ExprKind::RegexMatch(rm) => self.check_regex_match(rm)
    @ast.ExprKind::LexMatch(lm) => self.check_lex_match(lm, expected)
    @ast.ExprKind::IterLiteral(elements) => self.check_iter_literal(
      elements, expected, expr.meta,
    )
    @ast.ExprKind::FoldLoop(fold_loop) => self.check_fold_loop(
      fold_loop, expected,
    )
    @ast.ExprKind::ForLoop(state_loop) => self.check_for_loop(state_loop, expected)
  }
  self.enforce_expected(info, expected, expr, expr.meta)
}

///|
/// 按期望类型校验表达式类型并绑定类型变量。
fn Checker::enforce_expected(
  self : Checker,
  info : ExprInfo,
  expected : Type?,
  expr : @ast.Expr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  match expected {
    None => info
    Some(expected_ty) => {
      let actual = self.subst.apply(info.ty)
      let target = self.subst.apply(expected_ty)
      match actual {
        Bottom => info
        _ => match target {
          Type::Any => { ty: Type::Any, effects: info.effects }
          Refined(id, base) => {
            let resolved_base = self.subst.apply(base)
            if !self.subst.unify(actual, resolved_base) {
              raise SemanticError(
                type_mismatch_diag(meta, target, actual, ""),
              )
            }
            self.validate_refinement_use(expr, actual, target, meta)
            { ty: Refined(id, self.subst.apply(resolved_base)), effects: info.effects }
          }
          TraitObject(id) | TraitObjectInst(id, _) => {
            // &Trait 实参与 Trait 形参等价（特质对象本身即引用语义）。
            let actual_deref = match actual {
              Ref(inner) => self.subst.apply(inner)
              _ => actual
            }
            if type_equal(actual_deref, target) ||
              self.trait_constraint_satisfied(actual_deref, id) {
              { ty: target, effects: info.effects }
            } else {
              raise SemanticError(type_mismatch_diag(meta, target, actual, ""))
            }
          }
          Ref(inner) =>
            // &T 实参可以传入 T 形参（引用按需自动降级为值传递）。
            {
              let concrete = self.subst.apply(inner)
              if !self.subst.unify(concrete, target) {
                raise SemanticError(type_mismatch_diag(meta, target, actual, ""))
              }
              { ty: target, effects: info.effects }
            }
          _ => {
            let coerced_iter2 = match (actual, target) {
              (EnumInst(iter_id, iter_args), StructInst(id, args)) if is_core_iter_type(iter_id) && id.pkg == "moonbitlang/core/builtin" && (id.name == "Iter2" || id.display_name == "Iter2" || id.name == "Iterator2" || id.display_name == "Iterator2") && iter_args.length() > 0 && args.length() == 2 =>
                if self.subst.unify(iter_args[0], Tuple([args[0], args[1]])) {
                  Some(target)
                } else {
                  None
                }
              _ => None
            }
            match coerced_iter2 {
              Some(ty) => { ty: self.subst.apply(ty), effects: info.effects }
              None => if !self.subst.unify(actual, target) {
                // 源位置 `SourceLoc` 在降级层按文本表示，
                // `#callsite(autofill(...))` 合成的位置实参即一段位置文本。
                if type_equal(actual, Text) && is_source_loc_type(target) {
                  { ty: self.subst.apply(info.ty), effects: info.effects }
                } else {
                  // 可变视图按宽化传入只读视图形参（`MutArrayView` 当 `ArrayView` 用）；
                  // 字符数组字面量在期望文本时按字符串使用（`[c1, c2]` 作为 `String`）。
                  let widened = match (actual, target) {
                    (ArrayViewMut(elem), ArrayView(other)) =>
                      if self.subst.unify(self.subst.apply(elem), self.subst.apply(other)) {
                        Some(target)
                      } else {
                        None
                      }
                    (Array(elem), Text) | (Array(elem), StringView) =>
                      match expr.kind {
                        @ast.ExprKind::ArrayLiteral(_) |
                        @ast.ExprKind::ArraySpreadLiteral(_) =>
                          if type_equal(self.subst.apply(elem), Char) {
                            Some(target)
                          } else {
                            None
                          }
                        _ => None
                      }
                    _ => None
                  }
                  match widened {
                    Some(ty) => { ty: self.subst.apply(ty), effects: info.effects }
                    None => raise SemanticError(
                      type_mismatch_diag(meta, target, actual, ""),
                    )
                  }
                }
              } else {
                { ty: self.subst.apply(info.ty), effects: info.effects }
              }
            }
          }
        }
      }
    }
  }
}

///|
/// 去除细化类型外壳以执行基础类型运算或字段访问。
fn Checker::strip_refined(self : Checker, ty : Type) -> Type {
  // 细化链逐层剥离，运算与内建按最内层基类型检查。
  let mut current = self.subst.apply(ty)
  while true {
    match current {
      Refined(_, base) => current = self.subst.apply(base)
      _ => break
    }
  }
  current
}
