///|
/// 构造子模式检查：枚举/构造子实体解析、可用性校验与载荷字段模式。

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
  // 期望类型为内置枚举（`Option`/`Result`）时优先匹配内置构造子，
  // 避免与内置构造子同名的用户变体（如 `UnixPrefix::None`）将其遮蔽。
  if qualifier is None {
    match self.subst.apply(expected) {
      Option(_) | Result(_, _) =>
        match resolve_builtin_constructor(name) {
          Some(ctor) => return PreludeCtor(ctor)
          None => ()
        }
      Enum(id) | EnumInst(id, _) =>
        if id.pkg == "moonbitlang/core/builtin" {
          match resolve_builtin_constructor(name) {
            Some(ctor) => return PreludeCtor(ctor)
            None => ()
          }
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
  // 模块级常量在模式中按等值比较匹配；与类型同名的关联函数不占用作用域符号表，
  // 因此这里直接按常量名查全局信息。
  if surface_alias is None && subpatterns.length() == 0 {
    let mapped = map_constant_name(name)
    match self.globals.get(full_key(self.current_pkg, mapped)) {
      Some(info) => if !info.mutable {
        self.expect_pattern_type(
          expected, info.ty, pattern.meta, "常量模式“" + name + "”",
        )
        return
      }
      None => ()
    }
  }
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
