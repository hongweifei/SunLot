// SunLot 语义层 · 职责：模式绑定、模式类型检查、构造子、记录、元组、范围模式规则。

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


///|
/// 检查字面量模式与匹配对象类型是否一致。
fn Checker::check_literal_pattern(
  self : Checker,
  lit : @ast.Literal,
  expected : Type,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  match lit {
    @ast.Literal::Unit => self.expect_pattern_type(expected, Unit, meta, "空值模式")
    @ast.Literal::Bool(value) => {
      let e = self.subst.apply(expected)
      match e {
        Bool => ()
        TypeVar(_) => {
          let _ = self.subst.unify(e, Bool)
        }
        Enum(id) | EnumInst(id, _) => {
          let variant_name = if value { "True" } else { "False" }
          let mut accepted = false
          if id.display_name == "Json" || id.name == "Json" {
            match self.enums.get(id.key()) {
              Some(info) => match find_variant(info, variant_name) {
                Some(variant) => match variant.payload {
                  UnitPayload => accepted = true
                  _ => ()
                }
                None => ()
              }
              None => ()
            }
          }
          if !accepted {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_PATTERN_TYPE,
                "模式类型不匹配：真伪模式需要匹配类型“真伪”，实际匹配对象类型为“" +
                type_text(e) + "”",
              ),
            )
          }
        }
        _ =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_PATTERN_TYPE,
              "模式类型不匹配：真伪模式需要匹配类型“真伪”，实际匹配对象类型为“" +
              type_text(e) + "”",
            ),
          )
      }
    }
    @ast.Literal::Char(_) => self.expect_pattern_type(expected, Char, meta, "字符模式")
    @ast.Literal::String(_) => self.expect_pattern_type(expected, Text, meta, "文本模式")
    @ast.Literal::Bytes(_) => self.expect_pattern_type(expected, Bytes, meta, "字节串模式")
    @ast.Literal::Float(_) => {
      let e = self.subst.apply(expected)
      match e {
        Float(_) => ()
        TypeVar(_) => {
          let ty = Type::Float(FloatWidth::Double)
          let _ = self.subst.unify(e, ty)
        }
        _ => raise SemanticError(
          meta_diagnostic(
            meta, SE_PATTERN_TYPE,
            "模式类型不匹配：数值模式不能匹配类型“" + type_text(e) + "”",
          ),
        )
      }
    }
    @ast.Literal::UInt(_) => self.expect_pattern_type(expected, unsigned_int(Bits32), meta, "数字模式")
    @ast.Literal::Byte(value) =>
      if value < 0 || value > 255 {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_LITERAL_RANGE,
            "字节字面量“" + value.to_string() + "”超出取值范围",
          ),
        )
      } else {
        self.expect_pattern_type(expected, Byte, meta, "字节模式")
      }
    @ast.Literal::Int(value) => {
      let e = self.subst.apply(expected)
      match e {
        Int(int_type) => if !int_type_contains(int_type, value.to_int64()) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量模式“" + value.to_string() + "”超出类型“" +
              int_type_text(int_type) + "”的取值范围",
            ),
          )
        }
        Byte => if !int_type_contains(
          { signedness: Unsigned, width: Bits8 }, value.to_int64(),
        ) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量模式“" + value.to_string() + "”超出类型“字节”的取值范围",
            ),
          )
        }
        Float(_) => ()
        TypeVar(_) => {
          let ty = signed_int(Bits32)
          let _ = self.subst.unify(e, ty)
        }
        _ => raise SemanticError(
          meta_diagnostic(
            meta, SE_PATTERN_TYPE,
            "模式类型不匹配：数字模式不能匹配类型“" + type_text(e) + "”",
          ),
        )
      }
    }
    @ast.Literal::Int64(value) => {
      let e = self.subst.apply(expected)
      match e {
        Int(int_type) => if !int_type_contains(int_type, value) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量模式“" + value.to_string() + "”超出类型“" +
              int_type_text(int_type) + "”的取值范围",
            ),
          )
        }
        Byte => if !int_type_contains(
          { signedness: Unsigned, width: Bits8 }, value,
        ) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量模式“" + value.to_string() + "”超出类型“字节”的取值范围",
            ),
          )
        }
        Float(_) => ()
        TypeVar(_) => {
          let ty = signed_int(Bits64)
          let _ = self.subst.unify(e, ty)
        }
        _ => raise SemanticError(
          meta_diagnostic(
            meta, SE_PATTERN_TYPE,
            "模式类型不匹配：数字模式不能匹配类型“" + type_text(e) + "”",
          ),
        )
      }
    }
    @ast.Literal::UInt64(value) => {
      let e = self.subst.apply(expected)
      match e {
        Int(int_type) => if !uint64_literal_contains(int_type, value) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量模式“" + value.to_string() + "”超出类型“" +
              int_type_text(int_type) + "”的取值范围",
            ),
          )
        }
        Byte => if value > 255UL {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_LITERAL_RANGE,
              "数字字面量模式“" + value.to_string() + "”超出类型“字节”的取值范围",
            ),
          )
        }
        Float(_) => ()
        TypeVar(_) => {
          let ty = unsigned_int(Bits64)
          let _ = self.subst.unify(e, ty)
        }
        _ => raise SemanticError(
          meta_diagnostic(
            meta, SE_PATTERN_TYPE,
            "模式类型不匹配：数字模式不能匹配类型“" + type_text(e) + "”",
          ),
        )
      }
    }
  }
}

///|
/// 检查模式并返回其绑定名称列表；绑定名称由调用者在分支作用域中定义。
fn Checker::check_pattern(
  self : Checker,
  pattern : @ast.Pattern,
  expected : Type,
) -> Array[Symbol] raise SemanticError {
  let bindings : Array[Symbol] = []
  match pattern.kind {
    @ast.PatternKind::Wildcard => ()
    @ast.PatternKind::Var(name) => {
      let ty = self.subst.apply(expected)
      let symbol = self.make_pattern_symbol(name, ty, pattern.meta)
      add_pattern_binding(bindings, symbol)
    }
    @ast.PatternKind::Literal(lit) => self.check_literal_pattern(
      lit, expected, pattern.meta,
    )
    @ast.PatternKind::Constructor(name, surface_alias, subpatterns) =>
      self.check_constructor_pattern(
        name, surface_alias, subpatterns, pattern, expected, bindings,
      )
    @ast.PatternKind::Tuple(subpatterns) => {
      let element_types : Array[Type] = match self.subst.apply(expected) {
        Tuple(types) => {
          if types.length() != subpatterns.length() {
            raise SemanticError(
              meta_diagnostic(
                pattern.meta, SE_PATTERN_TYPE,
                "模式类型不匹配：元组模式有 " + subpatterns.length().to_string() +
                " 个分量，而匹配对象类型有 " + types.length().to_string() + " 个分量",
              ),
            )
          }
          types
        }
        TypeVar(_) => {
          let fresh_types : Array[Type] = []
          for _ in subpatterns {
            fresh_types.push(self.fresh_var())
          }
          let _ = self.subst.unify(expected, Tuple(fresh_types))
          fresh_types
        }
        other => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "模式类型不匹配：元组模式不能匹配类型“" + type_text(other) + "”",
          ),
        )
      }
      for i in 0..<subpatterns.length() {
        let sub = self.check_pattern(
          subpatterns[i], self.subst.apply(element_types[i]),
        )
        merge_pattern_bindings(bindings, sub)
      }
    }
    @ast.PatternKind::Record(field_patterns, is_open) => match self.subst.apply(expected) {
      Struct(id) | StructInst(id, _) => {
        let info = match self.structs.get(id.key()) {
          Some(found) => found
          None => abort("内部错误：记录信息缺失")
        }
        let type_args : Array[Type] = match self.subst.apply(expected) {
          StructInst(_, args) => args
          _ => []
        }
        let fields = self.instantiate_struct_fields(info, type_args)
        let field_bindings = self.collect_record_pattern_bindings(
          info, fields, field_patterns, is_open, pattern.meta,
        )
        merge_pattern_bindings(bindings, field_bindings)
      }
      other => raise SemanticError(
        meta_diagnostic(
          pattern.meta, SE_PATTERN_TYPE,
          "模式类型不匹配：记录模式需要记录类型，实际为“" +
          type_text(other) + "”",
        ),
      )
    }
    @ast.PatternKind::RecordTyped(type_name, field_patterns) => {
      let kind = match self.table.resolve_type(self.current_pkg, type_name, None) {
        Found(symbol) => symbol.kind
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_MEMBER_ERROR,
            "记录类型“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotAType(symbol) => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "名称“" + symbol.display_name + "”不属于记录类型",
          ),
        )
        NotFound => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_UNDEFINED_NAME,
            "未定义的记录类型：“" + type_name + "”",
          ),
        )
      }
      let id = match kind {
        StructType => NamedTypeId::{
          pkg: self.current_pkg,
          name: map_type_name(type_name),
          display_name: type_name,
        }
        _ => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "名称“" + type_name + "”不属于记录类型",
          ),
        )
      }
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录信息缺失")
      }
      let type_args : Array[Type] = match self.expected_named_args(Some(expected), info.id) {
        Some(found) => found
        None => self.fresh_type_args(info.type_params.length())
      }
      let required_ty = make_struct_type(info.id, type_args)
      self.expect_pattern_type(
        expected, required_ty, pattern.meta, "记录模式",
      )
      let fields = self.instantiate_struct_fields(info, type_args)
      let field_bindings = self.collect_record_pattern_bindings(
        info, fields, field_patterns, false, pattern.meta,
      )
      merge_pattern_bindings(bindings, field_bindings)
    }
    @ast.PatternKind::Map(elems, is_open) => {
      let _ = is_open
      let subject = self.subst.apply(expected)
      let (key_ty, value_ty) : (Type, Type) = match subject {
        Map(key_ty, value_ty) => (key_ty, value_ty)
        TypeVar(_) => {
          let key_ty = self.fresh_var()
          let value_ty = self.fresh_var()
          let _ = self.subst.unify(expected, Map(key_ty, value_ty))
          match self.subst.apply(expected) {
            Map(resolved_key, resolved_value) => (resolved_key, resolved_value)
            _ => (key_ty, value_ty)
          }
        }
        other => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "模式类型不匹配：映射模式需要映射类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      for elem in elems {
        let key_expr : @ast.Expr = {
          kind: @ast.ExprKind::Literal(elem.key),
          meta: elem.meta,
        }
        let key_info = self.check_expr(
          key_expr, Some(self.subst.apply(key_ty)),
        )
        if !self.subst.unify(key_ty, key_info.ty) {
          raise SemanticError(
            meta_diagnostic(
              elem.meta, SE_PATTERN_TYPE,
              "映射模式键类型不匹配：键为“" + type_text(key_info.ty) +
              "”，映射键类型为“" + type_text(self.subst.apply(key_ty)) + "”",
            ),
          )
        }
        let sub = self.check_pattern(
          elem.pattern, self.subst.apply(value_ty),
        )
        merge_pattern_bindings(bindings, sub)
      }
    }
    @ast.PatternKind::ConstructorFields(name, surface_alias, field_patterns) =>
      self.check_constructor_fields_pattern(
        name, surface_alias, field_patterns, pattern, expected, bindings,
        false,
      )
    @ast.PatternKind::ConstructorFieldsOpen(name, surface_alias, field_patterns) =>
      self.check_constructor_fields_pattern(
        name, surface_alias, field_patterns, pattern, expected, bindings,
        true,
      )
    @ast.PatternKind::Or(left, right) => {
      let left_bindings = self.check_pattern(left, expected)
      let right_bindings = self.check_pattern(right, expected)
      if left_bindings.length() != right_bindings.length() {
        raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_BINDING,
            "或模式两侧绑定的名称数量不一致",
          ),
        )
      }
      let merged : Array[Symbol] = []
      for left_symbol in left_bindings {
        let mut found : Symbol? = None
        for right_symbol in right_bindings {
          if right_symbol.name == left_symbol.name {
            found = Some(right_symbol)
          }
        }
        match found {
          None => raise SemanticError(
            meta_diagnostic(
              pattern.meta, SE_PATTERN_BINDING,
              "或模式右侧缺少名称绑定“" + left_symbol.display_name + "”",
            ),
          )
          Some(right_symbol) => {
            let left_ty = match left_symbol.ty {
              Some(ty) => self.subst.apply(ty)
              None => abort("内部错误：模式绑定缺少类型")
            }
            let right_ty = match right_symbol.ty {
              Some(ty) => self.subst.apply(ty)
              None => abort("内部错误：模式绑定缺少类型")
            }
            if !type_equal(left_ty, right_ty) {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_PATTERN_BINDING,
                  "或模式两侧名称“" + left_symbol.display_name +
                  "”的类型不一致：" + type_text(left_ty) + " 与 " +
                  type_text(right_ty),
                ),
              )
            }
            add_pattern_binding(merged, left_symbol)
          }
        }
      }
      for symbol in merged {
        bindings.push(symbol)
      }
    }
    @ast.PatternKind::As(inner, name) => {
      let inner_bindings = self.check_pattern(inner, expected)
      merge_pattern_bindings(bindings, inner_bindings)
      let symbol = self.make_pattern_symbol(
        name, self.subst.apply(expected), pattern.meta,
      )
      add_pattern_binding(bindings, symbol)
    }
    @ast.PatternKind::With(inner, binding_specs) => {
      let inner_bindings = self.check_pattern(inner, expected)
      merge_pattern_bindings(bindings, inner_bindings)
      for binding in binding_specs {
        let info = self.check_expr(binding.value, None)
        let ty = self.subst.apply(info.ty)
        let symbol = self.make_pattern_symbol(binding.name, ty, binding.meta)
        add_pattern_binding(bindings, symbol)
      }
    }
    @ast.PatternKind::Typed(inner, type_expr) => {
      let annotated = self.resolve_type_expr(type_expr, false)
      self.expect_pattern_type(
        expected, annotated, pattern.meta, "类型标注模式",
      )
      let inner_bindings = self.check_pattern(inner, annotated)
      merge_pattern_bindings(bindings, inner_bindings)
    }
    @ast.PatternKind::Array(subpatterns, _) => {
      let elem_ty : Type = match self.subst.apply(expected) {
        Array(elem) | FixedArray(elem) | ArrayView(elem) => elem
        Bytes => Byte
        Text | StringView => Char
        TypeVar(_) => {
          let elem = self.fresh_var()
          let _ = self.subst.unify(expected, Array(elem))
          elem
        }
        other => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "模式类型不匹配：表模式需要数组类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      for subpattern in subpatterns {
        let sub = self.check_pattern(subpattern, self.subst.apply(elem_ty))
        merge_pattern_bindings(bindings, sub)
      }
    }
    @ast.PatternKind::ArrayRest(before, after, rest_binder) => {
      let subject = self.subst.apply(expected)
      let elem_ty : Type = match subject {
        Array(elem) | FixedArray(elem) | ArrayView(elem) => elem
        Bytes => Byte
        Text | StringView => Char
        TypeVar(_) => {
          let elem = self.fresh_var()
          let _ = self.subst.unify(expected, Array(elem))
          elem
        }
        other => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "模式类型不匹配：展开表模式需要数组或文本类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      for subpattern in before {
        let sub = self.check_pattern(subpattern, self.subst.apply(elem_ty))
        merge_pattern_bindings(bindings, sub)
      }
      for subpattern in after {
        let sub = self.check_pattern(subpattern, self.subst.apply(elem_ty))
        merge_pattern_bindings(bindings, sub)
      }
      match rest_binder {
        Some(name) => {
          let rest_ty = match subject {
            Text | StringView => subject
            Array(elem) | FixedArray(elem) | ArrayView(elem) =>
              @sem.Type::Array(elem)
            _ => @sem.Type::Array(self.subst.apply(elem_ty))
          }
          let symbol = self.make_pattern_symbol(name, rest_ty, pattern.meta)
          add_pattern_binding(bindings, symbol)
        }
        None => ()
      }
    }
    @ast.PatternKind::Range(start, end, _) => {
      let subject = self.subst.apply(expected)
      let _ = match subject {
        Int(_) | Byte | Char => ()
        TypeVar(_) => ()
        other => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "模式类型不匹配：范围模式只能匹配整数或字符类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      let bound_expected = match subject {
        Int(_) | Byte | Char => Some(subject)
        _ => None
      }
      let numeric_subject = match subject {
        Int(_) | Byte => true
        _ => false
      }
      let mut bound_ty : Type? = None
      let mut effects : Array[ErrorEffect] = []
      let start_info = match start {
        Some(start_expr) => {
          let start_expected = if numeric_subject &&
            start_expr.kind is @ast.ExprKind::Literal(@ast.Literal::Char(_)) {
            Some(Type::Char)
          } else {
            bound_expected
          }
          let info = self.check_expr(start_expr, start_expected)
          effects = merge_effects(effects, info.effects)
          bound_ty = Some(self.subst.apply(info.ty))
          Some(self.subst.apply(info.ty))
        }
        None => None
      }
      let end_info = match end {
        Some(end_expr) => {
          let expected_bound = match bound_ty {
            Some(found) => Some(found)
            None => if numeric_subject &&
              end_expr.kind is @ast.ExprKind::Literal(@ast.Literal::Char(_)) {
              Some(Type::Char)
            } else {
              bound_expected
            }
          }
          let info = self.check_expr(end_expr, expected_bound)
          effects = merge_effects(effects, info.effects)
          let end_ty = self.subst.apply(info.ty)
          match start_info {
            Some(start_ty) => if !self.subst.unify(start_ty, end_ty) {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_PATTERN_TYPE,
                  "范围模式两端类型必须一致，实际为“" + type_text(start_ty) +
                  "”与“" + type_text(end_ty) + "”",
                ),
              )
            }
            None => bound_ty = Some(end_ty)
          }
          Some(self.subst.apply(end_ty))
        }
        None => None
      }
      let resolved_bound = match bound_ty {
        Some(found) => self.subst.apply(found)
        None => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "范围模式至少需要一个边界",
          ),
        )
      }
      match resolved_bound {
        Int(_) | Byte | Char => {
          if !(numeric_subject && resolved_bound is Char) {
            self.expect_pattern_type(
              expected, resolved_bound, pattern.meta, "范围模式",
            )
          }
        }
        other => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "范围模式边界必须为整数或字符类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
      let _ = end_info
      if effects.length() > 0 {
        raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "范围模式边界必须为无副作用的常量表达式",
          ),
        )
      }
    }
  }
  bindings
}


///|
/// 在模式匹配中按期望枚举类型解析未限定构造子，允许只读枚举的公开变体。
fn Checker::resolve_pattern_ctor_entity(
  self : Checker,
  name : String,
  qualifier : String?,
  expected : Type,
  meta : @ast.NodeMeta,
) -> ResolvedCtor raise SemanticError {
  if qualifier is None {
    match self.subst.apply(expected) {
      Enum(id) | EnumInst(id, _) | NamedError(id) |
      NamedErrorInst(id, _) => match self.enums.get(id.key()) {
        Some(info) => {
          let mapped = map_constructor_name(name)
          for variant in info.variants {
            if variant.name == mapped || variant.display_name == name {
              return UserCtor(ConstructorRef::{
                pkg: id.pkg,
                enum_id: id,
                name: variant.name,
                display_name: variant.display_name,
                visibility: @ast.Visibility::PublicAll,
                meta: variant.meta,
              })
            }
          }
        }
        None => ()
      }
      _ => ()
    }
  }
  match self.table.resolve_constructor(self.current_pkg, name, qualifier) {
    Found(ctor) => UserCtor(ctor)
    Invisible(ctor) => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "构造子“" + ctor.display_name + "”在当前包不可见",
      ),
    )
    NotFound | QualifierNotFound => match qualifier {
      None => match resolve_builtin_constructor(name) {
        Some(ctor) => PreludeCtor(ctor)
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "未定义的构造子：“" + name + "”",
          ),
        )
      }
      Some(text) => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "未定义的构造子：“" + text + "·" + name + "”",
        ),
      )
    }
  }
}

fn Checker::ensure_ctor_pattern_usable(
  self : Checker,
  ctor : ConstructorRef,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  if ctor.pkg != self.current_pkg && ctor.visibility == @ast.Visibility::Private {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "构造子“" + ctor.display_name + "”在当前包不可见",
      ),
    )
  }
}

///|
/// 检查用户枚举或内置构造子的位置参数模式。
fn Checker::check_constructor_pattern(
  self : Checker,
  name : String,
  surface_alias : String?,
  subpatterns : Array[@ast.Pattern],
  pattern : @ast.Pattern,
  expected : Type,
  bindings : Array[Symbol],
) -> Unit raise SemanticError {
      match self.table.resolve_type(self.current_pkg, name, surface_alias) {
        Found(symbol) if symbol.kind == StructType => {
          let id = NamedTypeId::{
            pkg: symbol.pkg,
            name: symbol.name,
            display_name: symbol.display_name,
          }
          match self.structs.get(id.key()) {
            Some(info) => {
              let mut positional = info.fields.length() > 0
              for index, field in info.fields {
                if field.name != index.to_string() {
                  positional = false
                }
              }
              if positional {
                if subpatterns.length() != info.fields.length() {
                  raise SemanticError(
                    meta_diagnostic(
                      pattern.meta, SE_ARGUMENT_COUNT,
                      "元组结构体模式“" + symbol.display_name + "”需要 " +
                      info.fields.length().to_string() + " 个子模式，实际为 " +
                      subpatterns.length().to_string() + " 个",
                    ),
                  )
                }
                let type_args : Array[Type] = match self.expected_named_args(Some(expected), id) {
                  Some(found) => found
                  None => self.fresh_type_args(info.type_params.length())
                }
                let fields = self.instantiate_struct_fields(info, type_args)
                let required_ty = make_struct_type(id, type_args)
                self.expect_pattern_type(
                  expected, required_ty, pattern.meta,
                  "元组结构体模式“" + symbol.display_name + "”",
                )
                for i in 0..<subpatterns.length() {
                  let sub = self.check_pattern(
                    subpatterns[i], self.subst.apply(fields[i].ty),
                  )
                  merge_pattern_bindings(bindings, sub)
                }
                return
              }
            }
            None => ()
          }
        }
        _ => ()
      }
      let entity = self.resolve_pattern_ctor_entity(
        name, surface_alias, expected, pattern.meta,
      )
      match entity {
        UserCtor(ctor) => {
          self.ensure_ctor_pattern_usable(ctor, pattern.meta)
          let info = match self.enums.get(ctor.enum_id.key()) {
            Some(found) => found
            None => abort("内部错误：枚举信息缺失")
          }
          let variant = match find_variant(info, ctor.name) {
            Some(found) => found
            None => abort("内部错误：枚举构造子信息缺失")
          }
          let type_args : Array[Type] = match self.expected_named_args(Some(expected), info.id) {
            Some(found) => found
            None => self.fresh_type_args(info.type_params.length())
          }
          let required_ty = enum_value_type(info, type_args)
          self.expect_pattern_type(
            expected, required_ty, pattern.meta,
            "构造子模式“" + ctor.display_name + "”",
          )
          let payload = self.instantiate_variant_payload(info, variant, type_args)
          let payload_types : Array[Type] = match payload {
            UnitPayload => []
            TuplePayload(types) => types
            RecordPayload(fields) => {
              let field_types : Array[Type] = []
              for field in fields {
                field_types.push(field.ty)
              }
              field_types
            }
          }
          let wildcard_payload = subpatterns.length() == 1 &&
            subpatterns[0].kind is @ast.PatternKind::Wildcard &&
            payload_types.length() > 1
          if subpatterns.length() != payload_types.length() && !wildcard_payload {
            raise SemanticError(
              meta_diagnostic(
                pattern.meta, SE_ARGUMENT_COUNT,
                "构造子模式“" + ctor.display_name + "”需要 " +
                payload_types.length().to_string() + " 个子模式，实际为 " +
                subpatterns.length().to_string() + " 个",
              ),
            )
          }
          let raw_mappings = self.payload_field_mappings(payload)
          let pattern_mappings : Array[PayloadFieldMapping] = []
          for i in 0..<raw_mappings.length() {
            let raw = raw_mappings[i]
            let binding = if i < subpatterns.length() {
              pattern_binding_name(subpatterns[i])
            } else {
              None
            }
            pattern_mappings.push({
              field_name: raw.field_name,
              payload_index: raw.payload_index,
              ty: raw.ty,
              binding_name: binding,
            })
          }
          self.collect_pattern_case({
            enum_type_id: Some(info.id),
            variant_name: Some(variant.name),
            variant_display_name: Some(variant.display_name),
            variant_symbol_key: Some(full_key(ctor.pkg, ctor.name)),
            discriminant: Some(enum_variant_discriminant(info, variant.name)),
            payload_fields: pattern_mappings,
          })
          if !wildcard_payload {
            for i in 0..<subpatterns.length() {
              let payload_ty = self.subst.apply(payload_types[i])
              let sub_bindings = self.check_pattern(subpatterns[i], payload_ty)
              merge_pattern_bindings(bindings, sub_bindings)
            }
          }
        }
        PreludeCtor(ctor) => match ctor {
          OptionSome => {
            if subpatterns.length() != 1 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "构造子模式“有值”需要 1 个子模式，实际为 " +
                  subpatterns.length().to_string() + " 个",
                ),
              )
            }
            let elem_ty = match self.subst.apply(expected) {
              Option(inner) => inner
              TypeVar(_) => {
                let inner = self.fresh_var()
                let _ = self.subst.unify(expected, Option(inner))
                inner
              }
              other => raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_PATTERN_TYPE,
                  "模式类型不匹配：构造子模式“有值”需要可选类型，实际为“" +
                  type_text(other) + "”",
                ),
              )
            }
            self.collect_pattern_case({
              enum_type_id: None,
              variant_name: Some("Some"),
              variant_display_name: Some("有值"),
              variant_symbol_key: Some("Some"),
              discriminant: Some(0),
              payload_fields: [{
                field_name: "0",
                payload_index: 0,
                ty: self.subst.apply(elem_ty),
                binding_name: pattern_binding_name(subpatterns[0]),
              }],
            })
            let sub = self.check_pattern(subpatterns[0], elem_ty)
            merge_pattern_bindings(bindings, sub)
          }
          OptionNone => {
            if subpatterns.length() != 0 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "构造子模式“无值”不接受子模式，实际为 " +
                  subpatterns.length().to_string() + " 个",
                ),
              )
            }
            let elem = self.fresh_var()
            self.expect_pattern_type(
              expected, Option(elem), pattern.meta, "构造子模式“无值”",
            )
            self.collect_pattern_case({
              enum_type_id: None,
              variant_name: Some("None"),
              variant_display_name: Some("无值"),
              variant_symbol_key: Some("None"),
              discriminant: Some(1),
              payload_fields: [],
            })
          }
          FailureCtor => {
            if subpatterns.length() != 1 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "构造子模式“报错”需要 1 个子模式，实际为 " +
                  subpatterns.length().to_string() + " 个",
                ),
              )
            }
            self.expect_pattern_type(
              expected, ErrorType, pattern.meta, "构造子模式“报错”",
            )
            self.collect_pattern_case({
              enum_type_id: None,
              variant_name: Some("Failure"),
              variant_display_name: Some("报错"),
              variant_symbol_key: Some("Failure"),
              discriminant: Some(1),
              payload_fields: [{
                field_name: "说明",
                payload_index: 0,
                ty: Text,
                binding_name: pattern_binding_name(subpatterns[0]),
              }],
            })
            let sub = self.check_pattern(subpatterns[0], Text)
            merge_pattern_bindings(bindings, sub)
          }
          ResultOk | ResultErr => {
            if subpatterns.length() != 1 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "构造子模式“" + pattern_ctor_text(ctor) + "”需要 1 个子模式，实际为 " +
                  subpatterns.length().to_string() + " 个",
                ),
              )
            }
            let (ok_ty, err_ty) = match self.subst.apply(expected) {
              Result(ok, err) => (ok, err)
              TypeVar(_) => {
                let ok = self.fresh_var()
                let err = self.fresh_var()
                let _ = self.subst.unify(expected, Result(ok, err))
                (ok, err)
              }
              other => raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_PATTERN_TYPE,
                  "模式类型不匹配：构造子模式“" + pattern_ctor_text(ctor) +
                  "”需要成败类型，实际为“" + type_text(other) + "”",
                ),
              )
            }
            let inner_ty = if ctor == ResultOk { ok_ty } else { err_ty }
            self.collect_pattern_case({
              enum_type_id: None,
              variant_name: Some(if ctor == ResultOk { "Ok" } else { "Err" }),
              variant_display_name: Some(pattern_ctor_text(ctor)),
              variant_symbol_key: Some(
                if ctor == ResultOk { "Ok" } else { "Err" },
              ),
              discriminant: Some(if ctor == ResultOk { 0 } else { 1 }),
              payload_fields: [{
                field_name: "0",
                payload_index: 0,
                ty: self.subst.apply(inner_ty),
                binding_name: pattern_binding_name(subpatterns[0]),
              }],
            })
            let sub = self.check_pattern(subpatterns[0], inner_ty)
            merge_pattern_bindings(bindings, sub)
          }
        }
      }
}

///|
/// 检查用户枚举或内置构造子的命名字段模式。
fn Checker::check_constructor_fields_pattern(
  self : Checker,
  name : String,
  surface_alias : String?,
  field_patterns : Array[@ast.FieldPattern],
  pattern : @ast.Pattern,
  expected : Type,
  bindings : Array[Symbol],
  is_open : Bool,
) -> Unit raise SemanticError {
      let entity = self.resolve_pattern_ctor_entity(
        name, surface_alias, expected, pattern.meta,
      )
      match entity {
        UserCtor(ctor) => {
          self.ensure_ctor_pattern_usable(ctor, pattern.meta)
          let info = match self.enums.get(ctor.enum_id.key()) {
            Some(found) => found
            None => abort("内部错误：枚举信息缺失")
          }
          let variant = match find_variant(info, ctor.name) {
            Some(found) => found
            None => abort("内部错误：枚举案例信息缺失")
          }
          let type_args : Array[Type] = match self.expected_named_args(Some(expected), info.id) {
            Some(found) => found
            None => self.fresh_type_args(info.type_params.length())
          }
          let required_ty = enum_value_type(info, type_args)
          self.expect_pattern_type(
            expected, required_ty, pattern.meta,
            "构造子模式“" + ctor.display_name + "”",
          )
          let instantiated_payload = self.instantiate_variant_payload(
            info, variant, type_args,
          )
          match instantiated_payload {
            UnitPayload => if field_patterns.length() != 0 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "枚举案例“" + ctor.display_name + "”不接受字段模式",
                ),
              )
            }
            TuplePayload(_) => raise SemanticError(
              meta_diagnostic(
                pattern.meta, SE_PATTERN_TYPE,
                "枚举案例“" + ctor.display_name + "”具有位置载荷，应使用位置模式",
              ),
            )
            RecordPayload(fields) => {
              let specified : Map[String, Bool] = Map([])
              let pattern_mappings : Array[PayloadFieldMapping] = []
              for i in 0..<fields.length() {
                let field = fields[i]
                let mut binding : String? = None
                for field_pattern in field_patterns {
                  if field_pattern.name == field.name {
                    binding = match field_pattern.pattern {
                      Some(subpattern) => pattern_binding_name(subpattern)
                      None => Some(field_pattern.name)
                    }
                  }
                }
                pattern_mappings.push({
                  field_name: field.name,
                  payload_index: i,
                  ty: self.subst.apply(field.ty),
                  binding_name: binding,
                })
              }
              self.collect_pattern_case({
                enum_type_id: Some(info.id),
                variant_name: Some(variant.name),
                variant_display_name: Some(variant.display_name),
                variant_symbol_key: Some(full_key(ctor.pkg, ctor.name)),
                discriminant: Some(enum_variant_discriminant(info, variant.name)),
                payload_fields: pattern_mappings,
              })
              for field_pattern in field_patterns {
                match specified.get(field_pattern.name) {
                  Some(_) => raise SemanticError(
                    meta_diagnostic(
                      field_pattern.meta, SE_PATTERN_BINDING,
                      "枚举案例模式中字段“" + field_pattern.name + "”重复匹配",
                    ),
                  )
                  None => ()
                }
                match find_field_info(fields, field_pattern.name) {
                  None => raise SemanticError(
                    meta_diagnostic(
                      field_pattern.meta, SE_MEMBER_ERROR,
                      "枚举案例“" + ctor.display_name + "”没有字段“" +
                      field_pattern.name + "”",
                    ),
                  )
                  Some(field) => match field_pattern.pattern {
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
                specified[field_pattern.name] = true
              }
              if !is_open {
                for field in fields {
                  match specified.get(field.name) {
                    Some(_) => ()
                    None => raise SemanticError(
                      meta_diagnostic(
                        pattern.meta, SE_PATTERN_TYPE,
                        "枚举案例“" + ctor.display_name + "”的字段“" + field.name +
                        "”未在模式中绑定",
                      ),
                    )
                  }
                }
              }
            }
          }
        }
        PreludeCtor(ctor) => match ctor {
          OptionNone => {
            if field_patterns.length() != 0 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "构造子模式“无值”不接受字段模式",
                ),
              )
            }
            let elem = self.fresh_var()
            self.expect_pattern_type(
              expected, Option(elem), pattern.meta, "构造子模式“无值”",
            )
            self.collect_pattern_case({
              enum_type_id: None,
              variant_name: Some("None"),
              variant_display_name: Some("无值"),
              variant_symbol_key: Some("None"),
              discriminant: Some(1),
              payload_fields: [],
            })
          }
          OptionSome | ResultOk | ResultErr | FailureCtor => {
            if field_patterns.length() != 1 {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_ARGUMENT_COUNT,
                  "构造子模式“" + pattern_ctor_text(ctor) + "”需要 1 个字段模式",
                ),
              )
            }
            let inner_ty : Type = match ctor {
              OptionSome => match self.subst.apply(expected) {
                Option(inner) => inner
                TypeVar(_) => {
                  let inner = self.fresh_var()
                  let _ = self.subst.unify(expected, Option(inner))
                  inner
                }
                other => raise SemanticError(
                  meta_diagnostic(
                    pattern.meta, SE_PATTERN_TYPE,
                    "模式类型不匹配：构造子模式“有值”需要可选类型，实际为“" +
                    type_text(other) + "”",
                  ),
                )
              }
              FailureCtor => {
                self.expect_pattern_type(
                  expected, ErrorType, pattern.meta, "构造子模式“报错”",
                )
                Text
              }
              _ => match self.subst.apply(expected) {
                Result(ok, err) => if ctor == ResultOk { ok } else { err }
                TypeVar(_) => {
                  let ok = self.fresh_var()
                  let err = self.fresh_var()
                  let _ = self.subst.unify(expected, Result(ok, err))
                  if ctor == ResultOk { ok } else { err }
                }
                other => raise SemanticError(
                  meta_diagnostic(
                    pattern.meta, SE_PATTERN_TYPE,
                    "模式类型不匹配：构造子模式“" + pattern_ctor_text(ctor) +
                    "”需要成败类型，实际为“" + type_text(other) + "”",
                  ),
                )
              }
            }
            let field_pattern = field_patterns[0]
            let binding_name = match field_pattern.pattern {
              Some(subpattern) => pattern_binding_name(subpattern)
              None => Some(field_pattern.name)
            }
            self.collect_pattern_case({
              enum_type_id: None,
              variant_name: Some(match ctor {
                OptionSome => "Some"
                ResultOk => "Ok"
                ResultErr => "Err"
                FailureCtor => "Failure"
                OptionNone => "None"
              }),
              variant_display_name: Some(pattern_ctor_text(ctor)),
              variant_symbol_key: Some(match ctor {
                OptionSome => "Some"
                ResultOk => "Ok"
                ResultErr => "Err"
                FailureCtor => "Failure"
                OptionNone => "None"
              }),
              discriminant: Some(if ctor == ResultOk || ctor == OptionSome {
                0
              } else {
                1
              }),
              payload_fields: [{
                field_name: if ctor == FailureCtor {
                  "说明"
                } else {
                  field_pattern.name
                },
                payload_index: 0,
                ty: self.subst.apply(inner_ty),
                binding_name: binding_name,
              }],
            })
            match field_pattern.pattern {
              Some(subpattern) => {
                let sub = self.check_pattern(
                  subpattern, self.subst.apply(inner_ty),
                )
                merge_pattern_bindings(bindings, sub)
              }
              None => {
                let symbol = self.make_pattern_symbol(
                  field_pattern.name, self.subst.apply(inner_ty),
                  field_pattern.meta,
                )
                add_pattern_binding(bindings, symbol)
              }
            }
          }
        }
      }
}
