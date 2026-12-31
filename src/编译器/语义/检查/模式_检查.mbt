///|
/// 模式检查：字面量、通配、变量、元组、数组与范围模式规则。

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
    @ast.Literal::Char(_) => {
      let e = self.subst.apply(expected)
      match e {
        Char => ()
        Int(_) | Byte => ()
        TypeVar(_) => {
          let _ = self.subst.unify(e, Char)
        }
        _ => raise SemanticError(
          meta_diagnostic(
            meta, SE_PATTERN_TYPE,
            "模式类型不匹配：字符模式需要匹配类型“字符”或整数，实际匹配对象类型为“" +
            type_text(e) + "”",
          ),
        )
      }
    }
    @ast.Literal::String(_) => self.expect_pattern_type(expected, Text, meta, "文本模式")
    @ast.Literal::Bytes(_) => self.expect_pattern_type(expected, Bytes, meta, "字节串模式")
    @ast.Literal::BigInt(_) => {
      let e = self.subst.apply(expected)
      match e {
        Type::BigInt => ()
        TypeVar(_) => {
          let ty = self.bigint_literal_type(meta)
          let _ = self.subst.unify(e, ty)
        }
        _ => if !is_bigint_literal_named_type(e) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_PATTERN_TYPE,
              "模式类型不匹配：大整数模式不能匹配类型“" + type_text(e) + "”",
            ),
          )
        }
      }
    }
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
/// 位串构造子模式读取的结果类型。
fn bitstring_pattern_type(
  name : String,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  // 位串模式绑定的类型由读取宽度决定，但不超过机器字长：1/2/4 字节读写
  // 绑定 `Int`/`UInt`，8 字节绑定 `Int64`/`UInt64`，16 字节绑定 `V128`。
  match @ast.bitstring_pattern_spec(name) {
    Some(spec) => match spec.width_bytes {
      16 => V128
      8 => if spec.signed {
        signed_int(Bits64)
      } else {
        unsigned_int(Bits64)
      }
      _ => if spec.signed {
        signed_int(Bits32)
      } else {
        unsigned_int(Bits32)
      }
    }
    None =>
      raise SemanticError(
        meta_diagnostic(
          meta, SE_PATTERN_TYPE,
          "未知的位串构造子模式：“" + name + "”",
        ),
      )
  }
}

///|
/// 检查位串构造子模式的主体是否为字节序列并核对载荷模式绑定。
fn Checker::check_bitstring_pattern(
  self : Checker,
  name : String,
  inner : @ast.Pattern,
  expected : Type,
  meta : @ast.NodeMeta,
  bindings : Array[Symbol],
) -> Unit raise SemanticError {
  let subject = self.subst.apply(expected)
  let subject_ok = match subject {
    Bytes | BytesView => true
    Array(Byte) | FixedArray(Byte) | ArrayView(Byte) | ArrayViewMut(Byte) =>
      true
    TypeVar(_) => true
    _ => false
  }
  if !subject_ok {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_PATTERN_TYPE,
        "位串构造子模式需要字节串、字节视图或字节数组类型，实际为“" +
        type_text(subject) + "”",
      ),
    )
  }
  let scalar_ty = bitstring_pattern_type(name, meta)
  let sub_bindings = self.check_pattern(inner, scalar_ty)
  merge_pattern_bindings(bindings, sub_bindings)
}

///|
/// 检查模式并返回其绑定名称列表；绑定名称由调用者在分支作用域中定义。
///|
/// 记录模式（`{ field: p }`）的检查，独立成函数以缩小 `check_pattern` 的栈帧。
fn Checker::check_record_pattern(
  self : Checker,
  field_patterns : Array[@ast.FieldPattern],
  is_open : Bool,
  pattern : @ast.Pattern,
  expected : Type,
  bindings : Array[Symbol],
) -> Unit raise SemanticError {
  match self.subst.apply(expected) {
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
    other => {
      // 按名解析的内建类型（`Map`、`Array`、`Iter`、`Hasher` 等）字段布局取自本包
      // 源码结构体声明，记录模式按该布局解构。
      match self.builtin_source_layout(expected) {
        Some(info) => {
          let type_args = builtin_source_type_args(self.subst.apply(expected))
          let fields = self.instantiate_struct_fields(info, type_args)
          let field_bindings = self.collect_record_pattern_bindings(
            info, fields, field_patterns, is_open, pattern.meta,
          )
          merge_pattern_bindings(bindings, field_bindings)
        }
        None => raise SemanticError(
          meta_diagnostic(
            pattern.meta, SE_PATTERN_TYPE,
            "模式类型不匹配：记录模式需要记录类型，实际为“" +
            type_text(other) + "”",
          ),
        )
      }
    }
  }
}

///|
/// 具名记录模式（`Type:: { field: p }`）的检查，独立成函数以缩小 `check_pattern` 的栈帧。
fn Checker::check_record_typed_pattern(
  self : Checker,
  type_name : String,
  field_patterns : Array[@ast.FieldPattern],
  pattern : @ast.Pattern,
  expected : Type,
  bindings : Array[Symbol],
) -> Unit raise SemanticError {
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
  self.expect_pattern_type(expected, required_ty, pattern.meta, "记录模式")
  let fields = self.instantiate_struct_fields(info, type_args)
  let field_bindings = self.collect_record_pattern_bindings(
    info, fields, field_patterns, false, pattern.meta,
  )
  merge_pattern_bindings(bindings, field_bindings)
}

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
    @ast.PatternKind::Record(field_patterns, is_open) =>
      self.check_record_pattern(field_patterns, is_open, pattern, expected, bindings)
    @ast.PatternKind::RecordTyped(type_name, field_patterns) =>
      self.check_record_typed_pattern(
        type_name, field_patterns, pattern, expected, bindings,
      )
    @ast.PatternKind::Map(elems, is_open) => {
      let _ = is_open
      let subject = self.subst.apply(expected)
      let (key_ty, value_ty) : (Type, Type) = match subject {
        found if is_json_enum(found) => (Type::Text, found)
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
            if !self.subst.unify(left_ty, right_ty) {
              raise SemanticError(
                meta_diagnostic(
                  pattern.meta, SE_PATTERN_BINDING,
                  "或模式两侧名称“" + left_symbol.display_name +
                  "”的类型不一致：" + type_text(self.subst.apply(left_ty)) +
                  " 与 " + type_text(self.subst.apply(right_ty)),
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
    @ast.PatternKind::BitString(name, inner) =>
      self.check_bitstring_pattern(name, inner, expected, pattern.meta, bindings)
    @ast.PatternKind::Array(subpatterns, _) => {
      let elem_ty : Type = match self.subst.apply(expected) {
        found if is_json_enum(found) => found
        Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) => elem
        Bytes | BytesView => Byte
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
        match subpattern.kind {
          @ast.PatternKind::BitString(name, inner) =>
            self.check_bitstring_pattern(
              name, inner, expected, subpattern.meta, bindings,
            )
          _ => {
            let sub = self.check_pattern(subpattern, self.subst.apply(elem_ty))
            merge_pattern_bindings(bindings, sub)
          }
        }
      }
    }
    @ast.PatternKind::ArrayRest(before, after, rest_binder) => {
      let subject = self.subst.apply(expected)
      let elem_ty : Type = match subject {
        Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) => elem
        Bytes | BytesView => Byte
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
        match subpattern.kind {
          @ast.PatternKind::BitString(name, inner) =>
            self.check_bitstring_pattern(
              name, inner, subject, subpattern.meta, bindings,
            )
          _ => {
            let sub = self.check_pattern(subpattern, self.subst.apply(elem_ty))
            merge_pattern_bindings(bindings, sub)
          }
        }
      }
      for subpattern in after {
        match subpattern.kind {
          @ast.PatternKind::BitString(name, inner) =>
            self.check_bitstring_pattern(
              name, inner, subject, subpattern.meta, bindings,
            )
          _ => {
            let sub = self.check_pattern(subpattern, self.subst.apply(elem_ty))
            merge_pattern_bindings(bindings, sub)
          }
        }
      }
      match rest_binder {
        Some(name) => {
          let rest_ty = match subject {
            Text | StringView | BytesView => subject
            Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) =>
              @sem.Type::Array(elem)
            Bytes => @sem.Type::Bytes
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
