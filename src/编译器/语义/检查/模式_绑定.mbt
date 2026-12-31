///|
/// 模式绑定：绑定收集、重复检测、作用域定义与记录模式绑定。

///|
/// 在模式绑定列表中追加绑定，检测同一模式内重复绑定。
fn add_pattern_binding(
  bindings : Array[Symbol],
  symbol : Symbol,
) -> Unit raise SemanticError {
  let mut duplicate = false
  for existing in bindings {
    if existing.name == symbol.name {
      duplicate = true
    }
  }
  if duplicate {
    raise SemanticError(
      meta_diagnostic(
        symbol.meta, SE_PATTERN_BINDING,
        "模式中重复绑定名称“" + symbol.display_name + "”",
      ),
    )
  }
  bindings.push(symbol)
}

///|
/// 合并两个模式绑定列表，并检查重复绑定。
fn merge_pattern_bindings(
  target : Array[Symbol],
  source : Array[Symbol],
) -> Unit raise SemanticError {
  for symbol in source {
    add_pattern_binding(target, symbol)
  }
}

///|
/// 在当前作用域定义模式绑定名称。
fn Checker::define_pattern_bindings(
  self : Checker,
  bindings : Array[Symbol],
) -> Unit raise SemanticError {
  for symbol in bindings {
    if !self.scopes.define(symbol) {
      raise SemanticError(
        meta_diagnostic(
          symbol.meta, SE_PATTERN_BINDING,
          "模式绑定名称“" + symbol.display_name + "”在当前作用域重复定义",
        ),
      )
    }
  }
}

///|
/// 在当前作用域定义或遮蔽模式绑定名称，拒绝同一模式内重复名称。
fn Checker::define_pattern_bindings_shadow(
  self : Checker,
  bindings : Array[Symbol],
) -> Unit raise SemanticError {
  let seen : Map[String, Bool] = Map([])
  for symbol in bindings {
    if seen.get(symbol.name) is Some(_) {
      raise SemanticError(
        meta_diagnostic(
          symbol.meta, SE_PATTERN_BINDING,
          "模式绑定名称“" + symbol.display_name + "”在当前作用域重复定义",
        ),
      )
    }
    seen[symbol.name] = true
    let _ = self.scopes.define_shadow(symbol)
  }
}

///|
/// 构造模式绑定符号。
fn Checker::make_pattern_symbol(
  self : Checker,
  name : String,
  ty : Type,
  meta : @ast.NodeMeta,
) -> Symbol {
  make_symbol(
    self.current_pkg,
    name,
    name,
    LocalVariable(false),
    @ast.Visibility::Public,
    meta,
    Some(ty),
  )
}

///|
/// 校验模式期望类型与所需类型是否统一。
fn Checker::expect_pattern_type(
  self : Checker,
  expected : Type,
  required : Type,
  meta : @ast.NodeMeta,
  description : String,
) -> Unit raise SemanticError {
  let e = self.subst.apply(expected)
  let r = self.subst.apply(required)
  // 通用错误值上允许匹配具体 suberror 的构造子（`match err { Failure(..) => }`）。
  let suberror_on_error = match (e, r) {
    (ErrorType, NamedError(_)) | (ErrorType, NamedErrorInst(_, _)) => true
    _ => false
  }
  if suberror_on_error {
    return
  }
  if !self.subst.unify(e, r) {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_PATTERN_TYPE,
        "模式类型不匹配：" + description + "需要匹配类型“" + type_text(r) +
        "”，实际匹配对象类型为“" + type_text(e) + "”",
      ),
    )
  }
}

///|
/// 提取模式绑定名称。
fn pattern_binding_name(pattern : @ast.Pattern) -> String? {
  match pattern.kind {
    @ast.PatternKind::Var(name) => Some(name)
    @ast.PatternKind::As(_, name) => Some(name)
    _ => None
  }
}

///|
/// 将当前模式案例解析结果追加到活动的收集列表。
fn Checker::collect_pattern_case(
  self : Checker,
  resolution : PatternCaseResolution,
) -> Unit {
  match self.pattern_case_collector {
    Some(collector) => collector.push(resolution)
    None => ()
  }
}

///|
/// 收集记录类型模式的字段绑定并检查字段完整性与可见性。
fn Checker::collect_record_pattern_bindings(
  self : Checker,
  info : StructInfo,
  fields : Array[FieldInfo],
  field_patterns : Array[@ast.FieldPattern],
  is_open : Bool,
  meta : @ast.NodeMeta,
) -> Array[Symbol] raise SemanticError {
  let bindings : Array[Symbol] = []
  let specified : Map[String, Bool] = Map([])
  for field_pattern in field_patterns {
    match specified.get(field_pattern.name) {
      Some(_) => raise SemanticError(
        meta_diagnostic(
          field_pattern.meta, SE_PATTERN_BINDING,
          "记录模式中字段“" + field_pattern.name + "”重复匹配",
        ),
      )
      None => ()
    }
    match find_field_info(fields, field_pattern.name) {
      None => raise SemanticError(
        meta_diagnostic(
          field_pattern.meta, SE_MEMBER_ERROR,
          "记录“" + info.id.display_name + "”没有字段“" +
          field_pattern.name + "”",
        ),
      )
      Some(field) => {
        self.check_field_access_visibility(info, field, field_pattern.meta)
        match field_pattern.pattern {
          Some(subpattern) => {
            let sub = self.check_pattern(
              subpattern, self.subst.apply(field.ty),
            )
            merge_pattern_bindings(bindings, sub)
          }
          None => {
            let symbol = self.make_pattern_symbol(
              field_pattern.name, self.subst.apply(field.ty),
              field_pattern.meta,
            )
            add_pattern_binding(bindings, symbol)
          }
        }
      }
    }
    specified[field_pattern.name] = true
  }
  if !is_open {
    for field in fields {
      match specified.get(field.name) {
        Some(_) => ()
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_PATTERN_TYPE,
            "模式类型不匹配：记录模式缺少字段“" + field.name + "”",
          ),
        )
      }
    }
  }
  bindings
}
