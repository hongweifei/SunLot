// SunLot 语义层 · 职责：语句块、局部声明、赋值、追加与条件约束。

///|
/// 检查条件表达式：必须为真伪类型。
fn Checker::check_condition(
  self : Checker,
  expr : @ast.Expr,
) -> Array[ErrorEffect] raise SemanticError {
  let info = self.check_expr(expr, None)
  let ty = self.subst.apply(info.ty)
  if !self.subst.unify(ty, Bool) {
    raise SemanticError(
      meta_diagnostic(
        expr.meta, SE_CONDITION_TYPE,
        "条件表达式类型必须为真伪类型，实际为“" + type_text(ty) + "”",
      ),
    )
  }
  info.effects
}

///|
/// 校验条件分支或语句块结果为空类型或底部类型。
fn Checker::ensure_unit_result(
  self : Checker,
  info : ExprInfo,
  meta : @ast.NodeMeta,
  context : String,
) -> Unit raise SemanticError {
  let ty = self.subst.apply(info.ty)
  match ty {
    Unit | Bottom => ()
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        context + "必须为空类型，实际为“" + type_text(ty) + "”",
      ),
    )
  }
}

///|
/// 语句种类的中文名称。
fn stmt_kind_name(stmt : @ast.Stmt) -> String {
  match stmt.kind {
    @ast.StmtKind::VarDecl(_) => "名称声明"
    @ast.StmtKind::ConstDecl(_) => "固定名称声明"
    @ast.StmtKind::Assign(_) => "赋值"
    @ast.StmtKind::Append(_) => "追加"
    @ast.StmtKind::ExprStmt(_) => "表达式语句"
    @ast.StmtKind::Comment(_) => "注释"
    @ast.StmtKind::If(_) => "条件语句"
    @ast.StmtKind::Loop(_) => "循环语句"
    @ast.StmtKind::Match(_) => "模式匹配语句"
    @ast.StmtKind::Display(_) => "输出语句"
    @ast.StmtKind::Assert(_) => "断言语句"
    @ast.StmtKind::Evaluate(_) => "求值语句"
    @ast.StmtKind::Sequence(_) => "顺序语句组"
    @ast.StmtKind::Return(_) => "返回语句"
    @ast.StmtKind::Break => "跳出语句"
    @ast.StmtKind::BreakValue(_) => "带值跳出语句"
    @ast.StmtKind::Continue => "继续语句"
    @ast.StmtKind::ContinueValue(_) => "带值继续语句"
    @ast.StmtKind::LabeledBreak(_, _) => "带标签的跳出语句"
    @ast.StmtKind::LabeledContinue(_, _) => "带标签的继续语句"
    @ast.StmtKind::ErrorPropagate(_) => "错误传播语句"
    @ast.StmtKind::Raise(_) => "报错语句"
    @ast.StmtKind::TryCatch(_) => "错误捕获语句"
    @ast.StmtKind::Cleanup(_) => "清理语句"
    @ast.StmtKind::Block(_) => "语句块"
    @ast.StmtKind::LocalFunction(_) => "局部函数"
  }
}

///|
/// 检查语句块并记录语句块类型化节点。
fn Checker::check_block(
  self : Checker,
  block : @ast.Block,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let parent_id = self.current_parent
  let node_id = self.alloc_node_id()
  let saved_metadata = self.pending_metadata
  self.pending_metadata = None
  self.current_parent = Some(node_id)
  let info = self.check_block_inner(block, expected)
  let resolved_ty = self.subst.apply(info.ty)
  let node_metadata = self.pending_metadata
  self.pending_metadata = saved_metadata
  self.record_typed_node(
    node_id,
    parent_id,
    "语句块",
    resolved_ty,
    info.effects,
    None,
    None,
    None,
    Some(block),
    node_metadata,
    block.meta,
  )
  self.current_parent = parent_id
  { ty: resolved_ty, effects: info.effects }
}

///|
/// 检查语句块内部实现：按顺序检查语句，推导块结果类型与错误效应。
fn Checker::check_block_inner(
  self : Checker,
  block : @ast.Block,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  self.scopes.push()
  let mut effects : Array[ErrorEffect] = []
  let mut terminated = false
  for stmt in block.stmts {
    if !terminated {
      let stmt_info = self.check_stmt(stmt)
      effects = merge_effects(effects, stmt_info.effects)
      match self.subst.apply(stmt_info.ty) {
        Bottom => terminated = true
        _ => ()
      }
    }
  }
  let mut block_ty = Type::Unit
  if terminated {
    block_ty = Type::Bottom
  } else {
    match block.tail {
      Some(tail) => {
        let tail_info = self.check_expr(tail, expected)
        effects = merge_effects(effects, tail_info.effects)
        block_ty = tail_info.ty
      }
      None => block_ty = Unit
    }
  }
  self.scopes.pop()
  { ty: block_ty, effects: effects }
}

///|
/// 检查单条语句并记录语句类型化节点。
fn Checker::find_active_loop(
  self : Checker,
  label : String?,
) -> Int? {
  let mut index = self.active_loop_labels.length() - 1
  while index >= 0 {
    let matched = match label {
      Some(name) => match self.active_loop_labels[index] {
        Some(found) => found == name
        None => false
      }
      None => true
    }
    if matched {
      return Some(index)
    }
    index = index - 1
  }
  None
}

fn Checker::check_loop_break(
  self : Checker,
  label : String?,
  value : @ast.Expr?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let loop_index = match self.find_active_loop(label) {
    Some(found) => found
    None => raise SemanticError(
      meta_diagnostic(
        meta, SE_LOOP_CONTROL,
        "跳出语句只能出现在匹配的循环内部",
      ),
    )
  }
  let result_index = self.active_loop_result_indices[loop_index]
  match value {
    None => if result_index >= 0 {
      let target = self.subst.apply(self.loop_result_types[result_index])
      if !self.subst.unify(target, Unit) {
        raise SemanticError(
          type_mismatch_diag(meta, self.subst.apply(target), Unit, ""),
        )
      }
      self.break_value_flags[result_index] = true
    }
    Some(expr) => {
      if result_index < 0 {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_LOOP_CONTROL,
            "带值跳出语句只能出现在支持结果值的循环内部",
          ),
        )
      }
      let target = self.loop_result_types[result_index]
      let info = self.check_expr(expr, Some(target))
      let actual = self.subst.apply(info.ty)
      let expected_ty = self.subst.apply(target)
      if !type_equal(actual, Type::Bottom) &&
        !self.subst.unify(actual, expected_ty) {
        raise SemanticError(
          type_mismatch_diag(expr.meta, expected_ty, actual, ""),
        )
      }
      self.break_value_flags[result_index] = true
    }
  }
  { ty: Bottom, effects: [] }
}

fn Checker::check_loop_continue(
  self : Checker,
  label : String?,
  values : Array[@ast.Expr],
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let loop_index = match self.find_active_loop(label) {
    Some(found) => found
    None => raise SemanticError(
      meta_diagnostic(
        meta, SE_LOOP_CONTROL,
        "继续语句只能出现在匹配的循环内部",
      ),
    )
  }
  let state_types = if loop_index < self.active_loop_state_types.length() {
    self.active_loop_state_types[loop_index]
  } else {
    []
  }
  if values.length() != state_types.length() {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_LOOP_CONTROL,
        "继续语句需要更新 " + state_types.length().to_string() +
        " 个循环状态值，实际为 " + values.length().to_string() + " 个",
      ),
    )
  }
  let mut effects : Array[ErrorEffect] = []
  for i in 0..<values.length() {
    let target = state_types[i]
    let info = self.check_expr(values[i], Some(target))
    effects = merge_effects(effects, info.effects)
    let actual = self.subst.apply(info.ty)
    let expected_ty = self.subst.apply(target)
    if !type_equal(actual, Bottom) && !self.subst.unify(actual, expected_ty) {
      raise SemanticError(
        type_mismatch_diag(values[i].meta, expected_ty, actual, "继续状态值"),
      )
    }
  }
  { ty: Bottom, effects: effects }
}

fn Checker::check_stmt(
  self : Checker,
  stmt : @ast.Stmt,
) -> ExprInfo raise SemanticError {
  let parent_id = self.current_parent
  let node_id = self.alloc_node_id()
  let saved_metadata = self.pending_metadata
  self.pending_metadata = None
  self.current_parent = Some(node_id)
  let info = self.check_stmt_inner(stmt)
  let resolved_ty = self.subst.apply(info.ty)
  let node_metadata = self.pending_metadata
  self.pending_metadata = saved_metadata
  self.record_typed_node(
    node_id,
    parent_id,
    stmt_kind_name(stmt),
    resolved_ty,
    info.effects,
    None,
    None,
    Some(stmt),
    None,
    node_metadata,
    stmt.meta,
  )
  self.current_parent = parent_id
  { ty: resolved_ty, effects: info.effects }
}

///|
/// 检查单条语句内部实现，返回语句结果类型（空或底部）与错误效应。
fn Checker::check_stmt_inner(
  self : Checker,
  stmt : @ast.Stmt,
) -> ExprInfo raise SemanticError {
  match stmt.kind {
    @ast.StmtKind::VarDecl(decl) => self.check_var_decl(decl)
    @ast.StmtKind::ConstDecl(decl) => self.check_const_decl(decl)
    @ast.StmtKind::Assign(assign) => self.check_assign_stmt(assign)
    @ast.StmtKind::Append(append) => self.check_append_stmt(append)
    @ast.StmtKind::Comment(_) => { ty: Unit, effects: [] }
    @ast.StmtKind::ExprStmt(expr) => {
      let info = self.check_expr(expr, None)
      let result_ty = match self.subst.apply(info.ty) {
        Bottom => Type::Bottom
        _ => Type::Unit
      }
      { ty: result_ty, effects: info.effects }
    }
    @ast.StmtKind::If(if_stmt) => self.check_if_stmt(if_stmt)
    @ast.StmtKind::Loop(loop_stmt) => self.check_loop_stmt(loop_stmt)
    @ast.StmtKind::Match(match_stmt) => self.check_match_stmt(match_stmt)
    @ast.StmtKind::Display(exprs) => {
      let mut effects : Array[ErrorEffect] = []
      for expr in exprs {
        let info = self.check_expr(expr, None)
        effects = merge_effects(effects, info.effects)
        let ty = self.subst.apply(info.ty)
        self.require_showable_type(ty, expr.meta)
      }
      { ty: Unit, effects: effects }
    }
    @ast.StmtKind::Assert(expr) => {
      let effects = self.check_condition(expr)
      { ty: Unit, effects: effects }
    }
    @ast.StmtKind::Evaluate(expr) => {
      let info = self.check_expr(expr, None)
      let result_ty = match self.subst.apply(info.ty) {
        Bottom => Type::Bottom
        _ => Type::Unit
      }
      { ty: result_ty, effects: info.effects }
    }
    @ast.StmtKind::Sequence(stmts) => {
      let mut effects : Array[ErrorEffect] = []
      let mut terminated = false
      for sub_stmt in stmts {
        if !terminated {
          let sub_info = self.check_stmt(sub_stmt)
          effects = merge_effects(effects, sub_info.effects)
          match self.subst.apply(sub_info.ty) {
            Bottom => terminated = true
            _ => ()
          }
        }
      }
      { ty: if terminated { Bottom } else { Unit }, effects: effects }
    }
    @ast.StmtKind::Return(expr) => self.check_return_stmt(expr, stmt.meta)
    @ast.StmtKind::Break => self.check_loop_break(None, None, stmt.meta)
    @ast.StmtKind::BreakValue(value) =>
      self.check_loop_break(None, Some(value), stmt.meta)
    @ast.StmtKind::LabeledBreak(label, value) =>
      self.check_loop_break(Some(label), value, stmt.meta)
    @ast.StmtKind::Continue => self.check_loop_continue(None, [], stmt.meta)
    @ast.StmtKind::ContinueValue(values) =>
      self.check_loop_continue(None, values, stmt.meta)
    @ast.StmtKind::LabeledContinue(label, values) =>
      self.check_loop_continue(Some(label), values, stmt.meta)
    @ast.StmtKind::ErrorPropagate(expr) => {
      let info = self.check_expr(expr, None)
      self.record_error_flow_resolution(
        self.make_error_flow_resolution(
          info.effects, ErrorPropagateToCaller,
        ),
      )
      let result_ty = match self.subst.apply(info.ty) {
        Bottom => Type::Bottom
        _ => Type::Unit
      }
      { ty: result_ty, effects: info.effects }
    }
    @ast.StmtKind::Raise(expr) => self.check_raise_stmt(expr, stmt.meta)
    @ast.StmtKind::TryCatch(try_stmt) => self.check_try_catch_stmt(try_stmt)
    @ast.StmtKind::Cleanup(cleanup) => self.check_cleanup_stmt(cleanup)
    @ast.StmtKind::Block(block) => {
      let info = self.check_block(block, None)
      self.ensure_unit_result(info, block.meta, "语句块结果")
      let result_ty = match self.subst.apply(info.ty) {
        Bottom => Type::Bottom
        _ => Type::Unit
      }
      { ty: result_ty, effects: info.effects }
    }
    @ast.StmtKind::LocalFunction(decl) =>
      self.check_local_function(decl, stmt.meta)
  }
}

///|
/// 取模式中显式携带的类型标注。
fn pattern_type_annotation(pattern : @ast.Pattern) -> @ast.TypeExpr? {
  match pattern.kind {
    @ast.PatternKind::Typed(_, type_expr) => Some(type_expr)
    _ => None
  }
}

///|
/// 检查名称声明，覆盖名称与解构模式两种形式。
fn Checker::check_var_decl(
  self : Checker,
  decl : @ast.VarDecl,
) -> ExprInfo raise SemanticError {
  let pattern = decl.pattern
  let annotation : Type? = match decl.type_expr {
    Some(type_expr) => Some(self.resolve_type_expr(type_expr, true))
    None => match pattern {
      Some(pat) => match pattern_type_annotation(pat) {
        Some(type_expr) => Some(self.resolve_type_expr(type_expr, true))
        None => None
      }
      None => None
    }
  }
  let value = match decl.value {
    Some(expr) => expr
    None => raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DECLARATION,
        "名称“" + decl.name + "”的声明必须提供初值",
      ),
    )
  }
  let value_info = self.check_expr(value, annotation)
  let var_ty = match annotation {
    Some(ty) => self.subst.apply(ty)
    None => {
      let inferred = self.subst.apply(value_info.ty)
      match inferred {
        Bottom => raise SemanticError(
          meta_diagnostic(
            decl.meta, SE_DECLARATION,
            "名称“" + decl.name + "”的初值表达式不产生正常值，无法推断类型",
          ),
        )
        _ => inferred
      }
    }
  }
  match pattern {
    Some(pat) => {
      let bindings = self.check_pattern(pat, var_ty)
      self.define_pattern_bindings_shadow(bindings)
    }
    None => {
      let symbol = make_symbol(
        self.current_pkg,
        decl.name,
        decl.name,
        LocalVariable(decl.is_mut),
        @ast.Visibility::Public,
        decl.meta,
        Some(var_ty),
      )
      let _ = self.scopes.define_shadow(symbol)
    }
  }
  { ty: Unit, effects: value_info.effects }
}

///|
/// 检查局部固定名称声明。
fn Checker::check_const_decl(
  self : Checker,
  decl : @ast.ConstDecl,
) -> ExprInfo raise SemanticError {
  match self.scopes.lookup_current(decl.name) {
    Some(_) => raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DUPLICATE_DEFINITION,
        "当前作用域已定义名称“" + decl.name + "”",
      ),
    )
    None => ()
  }
  self.validate_local_const(decl)
  let annotated = match decl.type_expr {
    Some(type_expr) => Some(self.resolve_type_expr(type_expr, false))
    None => infer_const_literal_type(decl)
  }
  let value_info = match annotated {
    Some(ann_ty) => self.check_expr(decl.value, Some(ann_ty))
    None => self.check_expr(decl.value, None)
  }
  let ann_ty = match annotated {
    Some(ty) => ty
    None => value_info.ty
  }
  let symbol = make_symbol(
    self.current_pkg,
    decl.name,
    decl.name,
    LocalVariable(false),
    @ast.Visibility::Public,
    decl.meta,
    Some(self.subst.apply(ann_ty)),
  )
  if !self.scopes.define(symbol) {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DUPLICATE_DEFINITION,
        "当前作用域已定义名称“" + decl.name + "”",
      ),
    )
  }
  { ty: Unit, effects: value_info.effects }
}


///|
/// 检查改写目标，返回目标类型与求值副作用。
fn Checker::check_assign_target(
  self : Checker,
  target : @ast.Expr,
) -> (Type, Array[ErrorEffect]) raise SemanticError {
  match target.kind {
    @ast.ExprKind::Var(name) => {
      match self.lookup_local_symbol(name) {
        Some(symbol) => match symbol.kind {
          LocalVariable(mutable) => {
            if !mutable {
              raise SemanticError(
                meta_diagnostic(
                  target.meta, SE_IMMUTABLE_BINDING,
                  "名称“" + symbol.display_name + "”不可变，不能改写",
                ),
              )
            }
            match symbol.ty {
              Some(ty) => (ty, [])
              None => abort("内部错误：局部名称缺少类型")
            }
          }
          _ => raise SemanticError(
            meta_diagnostic(
              target.meta, SE_ASSIGN_TARGET,
              "名称“" + symbol.display_name + "”不是可改写目标",
            ),
          )
        }
        None => match self.table.resolve_value(self.current_pkg, name, None) {
          Found(symbol) => match symbol.kind {
            GlobalVariable(mutable) => {
              if !mutable {
                raise SemanticError(
                  meta_diagnostic(
                    target.meta, SE_IMMUTABLE_BINDING,
                    "模块级名称“" + symbol.display_name + "”不可变，不能改写",
                  ),
                )
              }
              match symbol.ty {
                Some(ty) => (ty, [])
                None => abort("内部错误：模块级名称缺少类型")
              }
            }
            Constant => raise SemanticError(
              meta_diagnostic(
                target.meta, SE_IMMUTABLE_BINDING,
                "固定名称“" + symbol.display_name + "”不可变，不能改写",
              ),
            )
            _ => raise SemanticError(
              meta_diagnostic(
                target.meta, SE_ASSIGN_TARGET,
                "名称“" + symbol.display_name + "”不是可写变量",
              ),
            )
          }
          Invisible(symbol) => raise SemanticError(
            meta_diagnostic(
              target.meta, SE_MEMBER_ERROR,
              "名称“" + symbol.display_name + "”在当前包不可见",
            ),
          )
          _ => raise SemanticError(
            meta_diagnostic(
              target.meta, SE_UNDEFINED_NAME,
              "未定义名称：“" + name + "”",
            ),
          )
        }
      }
    }
    @ast.ExprKind::Member(member) => {
      let object_info = self.check_expr(member.object, None)
      let object_ty = self.strip_refined(object_info.ty)
      match object_ty {
        Any => (Any, object_info.effects)
        ErrorType | NamedError(_) | NamedErrorInst(_, _) => raise SemanticError(
          meta_diagnostic(
            member.meta, SE_IMMUTABLE_BINDING,
            "错误值的字段不可改写",
          ),
        )
        Enum(id) | EnumInst(id, _) =>
          match self.layout_field_target(object_ty, member, object_info.effects) {
            Some(found) => found
            None => {
          let info = match self.enums.get(id.key()) {
            Some(found) => found
            None => abort("内部错误：枚举信息缺失")
          }
          let type_args : Array[Type] = match object_ty {
            EnumInst(_, args) => args
            _ => []
          }
          let mut found_ty : Type? = None
          let mut found_immutable = false
          for variant in info.variants {
            match self.instantiate_variant_payload(info, variant, type_args) {
              RecordPayload(fields) => for field in fields {
                if field.name == member.member_name {
                  if field.mutable {
                    found_ty = Some(self.subst.apply(field.ty))
                  } else {
                    found_immutable = true
                  }
                }
              }
              _ => ()
            }
          }
          match found_ty {
            Some(ty) => (ty, object_info.effects)
            None => if found_immutable {
              raise SemanticError(
                meta_diagnostic(
                  member.meta, SE_IMMUTABLE_BINDING,
                  "枚举“" + id.display_name + "”的字段“" + member.member_name +
                  "”不可改写",
                ),
              )
            } else {
              raise SemanticError(
                meta_diagnostic(
                  member.meta, SE_MEMBER_ERROR,
                  "枚举“" + id.display_name + "”没有字段“" + member.member_name + "”",
                ),
              )
            }
          }
            }
          }
        Ref(inner) => if member.member_name == "val" {
          (inner, object_info.effects)
        } else {
          raise SemanticError(
            meta_diagnostic(
              member.meta, SE_ASSIGN_TARGET,
              "引用类型只有可写字段“val”，不存在字段“" + member.member_name + "”",
            ),
          )
        }
        Struct(id) | StructInst(id, _) => {
          let info = match self.structs.get(id.key()) {
            Some(found) => found
            None => abort("内部错误：记录信息缺失")
          }
          let type_args : Array[Type] = match object_ty {
            StructInst(_, args) => args
            _ => []
          }
          let fields = self.instantiate_struct_fields(info, type_args)
          match find_field_info(fields, member.member_name) {
            None => raise SemanticError(
              meta_diagnostic(
                member.meta, SE_MEMBER_ERROR,
                "记录“" + id.display_name + "”没有字段“" + member.member_name + "”",
              ),
            )
            Some(field) => {
              self.check_field_access_visibility(info, field, member.meta)
              if !field.mutable {
                raise SemanticError(
                  meta_diagnostic(
                    member.meta, SE_IMMUTABLE_BINDING,
                    "字段“" + field.name + "”不可变，不能改写",
                  ),
                )
              }
              (self.subst.apply(field.ty), object_info.effects)
            }
          }
        }
        Array(_) | FixedArray(_) | ArrayView(_) | ArrayViewMut(_) | Map(_, _) |
        Option(_) | Result(_, _) | Ref(_) =>
          // 内建容器类型的字段布局取自本包源码结构体声明。
          match self.builtin_source_layout(object_ty) {
            Some(info) => {
              let fields = self.instantiate_struct_fields(
                info, builtin_source_type_args(object_ty),
              )
              match find_field_info(fields, member.member_name) {
                None => raise SemanticError(
                  meta_diagnostic(
                    member.meta, SE_MEMBER_ERROR,
                    "类型“" + type_text(object_ty) + "”不存在字段“" +
                    member.member_name + "”",
                  ),
                )
                Some(field) => {
                  if !field.mutable {
                    raise SemanticError(
                      meta_diagnostic(
                        member.meta, SE_IMMUTABLE_BINDING,
                        "字段“" + field.name + "”不可变，不能改写",
                      ),
                    )
                  }
                  (self.subst.apply(field.ty), object_info.effects)
                }
              }
            }
            None => raise SemanticError(
              meta_diagnostic(
                member.meta, SE_ASSIGN_TARGET,
                "类型“" + type_text(object_ty) + "”不存在可写字段“" +
                member.member_name + "”",
              ),
            )
          }
        TypeVar(_) => raise SemanticError(
          meta_diagnostic(
            member.meta, SE_ASSIGN_TARGET,
            "无法确定改写目标的字段类型，实际类型为“" + type_text(object_ty) + "”",
          ),
        )
        _ => raise SemanticError(
          meta_diagnostic(
            member.meta, SE_ASSIGN_TARGET,
            "类型“" + type_text(object_ty) + "”不存在可写字段“" +
            member.member_name + "”",
          ),
        )
      }
    }
    @ast.ExprKind::Index(index) => {
      let object_info = self.check_expr(index.object, None)
      let object_ty = self.subst.apply(object_info.ty)
      if object_ty is Any {
        let index_info = self.check_expr(index.index, None)
        let effects = merge_effects(object_info.effects, index_info.effects)
        return (Any, effects)
      }
      match object_ty {
        Struct(_) | StructInst(_, _) | Enum(_) | EnumInst(_, _) => {
          // 接口摘要里的抽象（私有记录）类型以枚举形态出现，同样支持 `_[_]=_` 别名。
          match self.check_custom_index_set(object_info, object_ty, index.index) {
            Some(result) => return result
            None => ()
          }
        }
        _ => ()
      }
      let index_expected : Type = match object_ty {
        Array(_) | FixedArray(_) | ArrayViewMut(_) => signed_int(Bits32)
        Map(key, _) => self.subst.apply(key)
        _ => raise SemanticError(
          meta_diagnostic(
            target.meta, SE_ASSIGN_TARGET,
            "类型“" + type_text(object_ty) + "”不支持下标改写",
          ),
        )
      }
      let index_info = self.check_expr(index.index, Some(index_expected))
      let effects = merge_effects(object_info.effects, index_info.effects)
      match object_ty {
        Array(elem) => (self.subst.apply(elem), effects)
        FixedArray(elem) => (self.subst.apply(elem), effects)
        ArrayViewMut(elem) => (self.subst.apply(elem), effects)
        Map(_, value) => (self.subst.apply(value), effects)
        _ => raise SemanticError(
          meta_diagnostic(
            target.meta, SE_ASSIGN_TARGET,
            "类型“" + type_text(object_ty) + "”不支持下标改写",
          ),
        )
      }
    }
    _ => raise SemanticError(
      meta_diagnostic(
        target.meta, SE_ASSIGN_TARGET,
        "改写目标不是可写位置",
      ),
    )
  }
}

///|
/// 把复合改写运算符映射为二元运算符。
fn assign_op_to_binary(op : @ast.AssignOp) -> @ast.BinaryOp {
  match op {
    @ast.AssignOp::Assign => abort("内部错误：简单改写不是复合改写")
    @ast.AssignOp::AddAssign => @ast.BinaryOp::Add
    @ast.AssignOp::SubAssign => @ast.BinaryOp::Sub
    @ast.AssignOp::MulAssign => @ast.BinaryOp::Mul
    @ast.AssignOp::DivAssign => @ast.BinaryOp::Div
    @ast.AssignOp::ModAssign => @ast.BinaryOp::Mod
    @ast.AssignOp::BitAndAssign => @ast.BinaryOp::BitAnd
    @ast.AssignOp::BitOrAssign => @ast.BinaryOp::BitOr
    @ast.AssignOp::BitXorAssign => @ast.BinaryOp::BitXor
    @ast.AssignOp::ShlAssign => @ast.BinaryOp::Shl
    @ast.AssignOp::ShrAssign => @ast.BinaryOp::Shr
  }
}

///|
/// 检查末尾追加语句：向表追加元素或向可变文本名称追加文本。
fn Checker::check_append_stmt(
  self : Checker,
  append : @ast.AppendStmt,
) -> ExprInfo raise SemanticError {
  let target_info = self.check_expr(append.target, None)
  let target_ty = self.subst.apply(target_info.ty)
  match target_ty {
    Array(elem) => {
      let value_info = self.check_expr(
        append.value, Some(self.subst.apply(elem)),
      )
      {
        ty: Unit,
        effects: merge_effects(target_info.effects, value_info.effects),
      }
    }
    Type::Any => {
      let value_info = self.check_expr(append.value, None)
      {
        ty: Unit,
        effects: merge_effects(target_info.effects, value_info.effects),
      }
    }
    Text => {
      let (_, target_effects) = self.check_assign_target(append.target)
      // 追加到文本名称时值按文本形式拼接，任意具体值均可转换。
      let value_info = self.check_expr(append.value, None)
      let value_ty = self.subst.apply(value_info.ty)
      match value_ty {
        TypeVar(_) | GenericParam(_) | Bottom => raise SemanticError(
          meta_diagnostic(
            append.meta, SE_TYPE_MISMATCH,
            "追加到文本名称的值类型必须确定且可转为文本",
          ),
        )
        _ => ()
      }
      {
        ty: Unit,
        effects: merge_effects(target_effects, value_info.effects),
      }
    }
    _ => raise SemanticError(
      meta_diagnostic(
        append.meta, SE_TYPE_MISMATCH,
        "末尾追加目标必须为表或文本，实际为“" + type_text(target_ty) + "”",
      ),
    )
  }
}

///|
/// 检查改写语句。
fn Checker::check_assign_stmt(
  self : Checker,
  assign : @ast.AssignStmt,
) -> ExprInfo raise SemanticError {
  let (target_ty, target_effects) = self.check_assign_target(assign.target)
  match assign.op {
    @ast.AssignOp::Assign => {
      let value_info = self.check_expr(assign.value, Some(target_ty))
      let effects = merge_effects(target_effects, value_info.effects)
      { ty: Unit, effects: effects }
    }
    _ => {
      // 复合改写的右侧按目标类型定向，数值字面量因此按目标宽度解释。
      let value_info = self.check_expr(assign.value, Some(target_ty))
      let effects = merge_effects(target_effects, value_info.effects)
      let binary_op = assign_op_to_binary(assign.op)
      let result_ty = self.binary_result_type(
        binary_op, target_ty, value_info.ty, assign.meta,
      )
      let resolved_target = self.subst.apply(target_ty)
      let resolved_result = self.subst.apply(result_ty)
      if !self.subst.unify(resolved_target, resolved_result) {
        raise SemanticError(
          type_mismatch_diag(
            assign.meta, resolved_target, resolved_result, "复合改写结果",
          ),
        )
      }
      { ty: Unit, effects: effects }
    }
  }
}
///|
/// 检查局部函数声明：先登记名称以支持递归，再按闭包体检查捕获与签名。
fn Checker::check_local_function(
  self : Checker,
  decl : @ast.FunctionDecl,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if decl.type_params.length() > 0 {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_UNSUPPORTED,
        "当前版本尚未支持带类型参数的局部函数“" + decl.name + "”",
      ),
    )
  }
  let param_types : Array[Type] = []
  for param in decl.params {
    let ty = match param.type_expr {
      Some(type_expr) => self.resolve_type_expr(type_expr, true)
      None => self.fresh_var()
    }
    param_types.push(ty)
  }
  let ret_ty = match decl.return_type {
    Some(type_expr) => self.resolve_type_expr(type_expr, true)
    None => self.fresh_var()
  }
  let errors = self.resolve_effect_spec(decl.effect, decl.meta)
  let provisional = FuncType::{
    params: param_types,
    ret: ret_ty,
    errors: errors,
  }
  let symbol = make_symbol(
    self.current_pkg,
    decl.name,
    decl.name,
    LocalVariable(false),
    @ast.Visibility::Public,
    decl.meta,
    Some(Func(provisional)),
  )
  if !self.scopes.define(symbol) {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DUPLICATE_DEFINITION,
        "局部函数“" + decl.name + "”重复定义",
      ),
    )
  }
  let closure : @ast.ClosureExpr = {
    params: decl.params,
    return_type: decl.return_type,
    body: match decl.body {
      Some(body) => body
      None => raise SemanticError(
        meta_diagnostic(
          decl.meta, SE_DECLARATION,
          "局部函数“" + decl.name + "”缺少函数体",
        ),
      )
    },
    is_async: decl.is_async,
    effect: decl.effect,
    meta: decl.meta,
  }
  let closure_info = self.check_closure(
    closure, Some(Func(provisional)), decl.meta,
  )
  // 局部函数的返回类型可以省略（从函数体推断），降级按声明元数据查签名，
  // 这里把解析后的函数签名导出到已检查函数体集合，键与 `resolve_decl_type`
  // 使用的 `decl.meta` 一致；`symbol_name` 加前缀以免与顶层函数同名误配。
  match self.subst.apply(closure_info.ty) {
    Func(func_type) => {
      let params : Array[Type] = []
      for param_ty in func_type.params {
        params.push(self.subst.apply(param_ty))
      }
      self.checked_functions.push({
        pkg: self.current_pkg,
        name: decl.name,
        symbol_name: "#局部:" + decl.name,
        signature: {
          params: params,
          ret: self.subst.apply(func_type.ret),
          errors: func_type.errors,
        },
        root_node_id: 0,
        node_ids: [],
        meta: decl.meta,
      })
    }
    _ => ()
  }
  let _ = meta
  { ty: Unit, effects: [] }
}
