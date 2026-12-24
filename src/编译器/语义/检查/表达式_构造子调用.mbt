// SunLot 语义层 · 职责：用户枚举构造子与内建可选、成败、错误构造子调用检查。

///|
/// 确保构造子对当前包可用。
fn Checker::ensure_ctor_usable(
  self : Checker,
  ctor : ConstructorRef,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  if ctor.pkg != self.current_pkg {
    match ctor.visibility {
      @ast.Visibility::PublicAll => ()
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "构造子“" + ctor.display_name + "”在当前包不可访问（需要完全公开可见性）",
        ),
      )
    }
  }
}

///|
/// 解析供调用或模式使用的构造子：先查用户包构造子，再查内置可选与成败构造子。
fn Checker::resolve_ctor_entity(
  self : Checker,
  name : String,
  qualifier : String?,
  meta : @ast.NodeMeta,
) -> ResolvedCtor raise SemanticError {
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

///|
/// 检查用户构造子调用。
fn Checker::check_user_constructor_call(
  self : Checker,
  ctor : ConstructorRef,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  self.ensure_ctor_usable(ctor, meta)
  let info = match self.enums.get(ctor.enum_id.key()) {
    Some(found) => found
    None => abort("内部错误：枚举信息缺失")
  }
  let variant = match find_variant(info, ctor.name) {
    Some(found) => found
    None => abort("内部错误：枚举构造子信息缺失")
  }
  let type_args : Array[Type] = match self.pending_type_args {
    Some(explicit_args) => {
      self.pending_type_args = None
      if explicit_args.length() != info.type_params.length() {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "构造子“" + ctor.display_name + "”需要 " +
            info.type_params.length().to_string() + " 个类型实参，实际为 " +
            explicit_args.length().to_string() + " 个",
          ),
        )
      }
      explicit_args
    }
    None => self.fresh_type_args(info.type_params.length())
  }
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
  if args.length() != payload_types.length() {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "构造子“" + ctor.display_name + "”需要 " +
        payload_types.length().to_string() + " 个参数，实际为 " +
        args.length().to_string() + " 个",
      ),
    )
  }
  let field_names : Array[String] = match payload {
    RecordPayload(fields) => {
      let names : Array[String] = []
      for field in fields {
        names.push(field.name)
      }
      names
    }
    _ => []
  }
  let ordered_args : Array[@ast.Expr?] = []
  let used : Array[Bool] = []
  for _ in payload_types {
    ordered_args.push(None)
    used.push(false)
  }
  for i in 0..<args.length() {
    let label = if i < labels.length() { labels[i] } else { None }
    let mut target = -1
    match label {
      Some(name) => {
        for k in 0..<field_names.length() {
          if field_names[k] == name {
            target = k
          }
        }
        if target < 0 {
          raise SemanticError(
            meta_diagnostic(
              args[i].meta, SE_MEMBER_ERROR,
              "构造子“" + ctor.display_name + "”没有标签参数“" + name + "”",
            ),
          )
        }
      }
      None => {
        for k in 0..<used.length() {
          if target < 0 && !used[k] {
            target = k
          }
        }
        if target < 0 {
          raise SemanticError(
            meta_diagnostic(
              args[i].meta, SE_ARGUMENT_COUNT,
              "构造子“" + ctor.display_name + "”收到了多余的位置参数",
            ),
          )
        }
      }
    }
    if used[target] {
      raise SemanticError(
        meta_diagnostic(
          args[i].meta, SE_ARGUMENT_COUNT,
          "构造子“" + ctor.display_name + "”的参数“" +
          (if target < field_names.length() { field_names[target] } else {
            target.to_string()
          }) + "”重复提供",
        ),
      )
    }
    used[target] = true
    ordered_args[target] = Some(args[i])
  }
  let mut effects : Array[ErrorEffect] = []
  for i in 0..<payload_types.length() {
    let expected_ty = self.subst.apply(payload_types[i])
    let arg = match ordered_args[i] {
      Some(found) => found
      None => raise SemanticError(
        meta_diagnostic(
          meta, SE_ARGUMENT_COUNT,
          "构造子“" + ctor.display_name + "”缺少参数“" +
          (if i < field_names.length() { field_names[i] } else {
            i.to_string()
          }) + "”",
        ),
      )
    }
    let arg_info = self.check_expr(arg, Some(expected_ty))
    effects = merge_effects(effects, arg_info.effects)
  }
  let final_type_args : Array[Type] = []
  for type_arg in type_args {
    final_type_args.push(self.subst.apply(type_arg))
  }
  self.record_call_resolution({
    callee_symbol_key: full_key(ctor.pkg, ctor.name),
    callee_display_name: ctor.display_name,
    is_builtin: false,
    type_arguments: final_type_args,
    trait_dispatch: false,
    trait_id: None,
    trait_method_name: None,
    impl_target: None,
  })
  self.record_enum_construct_resolution({
    enum_type_id: info.id,
    variant_name: variant.name,
    variant_display_name: variant.display_name,
    variant_symbol_key: full_key(ctor.pkg, ctor.name),
    discriminant: enum_variant_discriminant(info, variant.name),
    type_arguments: final_type_args,
    payload_fields: self.payload_field_mappings(payload),
  })
  let value_ty = enum_value_type(info, type_args)
  { ty: self.subst.apply(value_ty), effects: effects }
}

///|
/// 检查内置构造子调用：有值、无值、成功、失败。
fn Checker::check_prelude_constructor_call(
  self : Checker,
  ctor : BuiltinConstructor,
  args : Array[@ast.Expr],
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let ctor_name = match ctor {
    OptionSome => "有值"
    OptionNone => "无值"
    ResultOk => "成功"
    ResultErr => "失败"
    FailureCtor => "报错"
  }
  self.record_call_resolution({
    callee_symbol_key: ctor_name,
    callee_display_name: ctor_name,
    is_builtin: true,
    type_arguments: [],
    trait_dispatch: false,
    trait_id: None,
    trait_method_name: None,
    impl_target: None,
  })
  match ctor {
    OptionSome => {
      self.require_builtin_args(args, 1, "有值", meta)
      let expected_inner : Type? = match expected {
        Some(exp) => match self.subst.apply(exp) {
          Option(inner) => Some(inner)
          TypeVar(_) => {
            let inner = self.fresh_var()
            if !self.subst.unify(exp, Option(inner)) {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_TYPE_MISMATCH,
                  "无法把可选类型与期望类型“" + type_text(self.subst.apply(exp)) +
                  "”统一",
                ),
              )
            }
            Some(inner)
          }
          _ => None
        }
        None => None
      }
      match expected_inner {
        Some(inner) => {
          let arg_info = self.check_expr(args[0], Some(inner))
          {
            ty: Option(self.subst.apply(inner)),
            effects: arg_info.effects,
          }
        }
        None => {
          let arg_info = self.check_expr(args[0], None)
          { ty: Option(self.subst.apply(arg_info.ty)), effects: arg_info.effects }
        }
      }
    }
    OptionNone => {
      self.require_builtin_args(args, 0, "无值", meta)
      let result_ty = match expected {
        Some(exp) => match self.subst.apply(exp) {
          Option(inner) => Type::Option(inner)
          TypeVar(_) => {
            let inner = self.fresh_var()
            let _ = self.subst.unify(exp, Type::Option(inner))
            Type::Option(inner)
          }
          _ => Type::Option(self.fresh_var())
        }
        None => Type::Option(self.fresh_var())
      }
      { ty: result_ty, effects: [] }
    }
    FailureCtor => {
      if args.length() < 1 || args.length() > 2 {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "报错需要 1 个或 2 个文本参数（说明；代码、说明），实际为 " +
            args.length().to_string() + " 个",
          ),
        )
      }
      let mut effects : Array[ErrorEffect] = []
      for index, arg in args {
        let info = self.check_expr(arg, Some(Text))
        let actual = self.subst.apply(info.ty)
        if !type_equal(actual, Text) {
          raise SemanticError(
            meta_diagnostic(
              arg.meta, SE_TYPE_MISMATCH,
              "报错的第 " + (index + 1).to_string() +
              " 个参数应为文本，实际为“" + type_text(actual) + "”",
            ),
          )
        }
        effects = merge_effects(effects, info.effects)
      }
      { ty: ErrorType, effects: effects }
    }
    ResultOk | ResultErr => {
      self.require_builtin_args(args, 1, if ctor == ResultOk { "成功" } else { "失败" }, meta)
      let (ok_ty, err_ty, use_expected) = match expected {
        Some(exp) => match self.subst.apply(exp) {
          Result(ok, err) => (ok, err, true)
          TypeVar(_) => {
            let ok = self.fresh_var()
            let err = self.fresh_var()
            let _ = self.subst.unify(exp, Result(ok, err))
            (ok, err, true)
          }
          _ => (self.fresh_var(), self.fresh_var(), false)
        }
        None => (self.fresh_var(), self.fresh_var(), false)
      }
      match ctor {
        ResultOk => match use_expected {
          true => {
            let arg_info = self.check_expr(args[0], Some(ok_ty))
            {
              ty: Result(self.subst.apply(ok_ty), self.subst.apply(err_ty)),
              effects: arg_info.effects,
            }
          }
          false => {
            let arg_info = self.check_expr(args[0], None)
            {
              ty: Result(self.subst.apply(arg_info.ty), self.subst.apply(err_ty)),
              effects: arg_info.effects,
            }
          }
        }
        _ => match use_expected {
          true => {
            let arg_info = self.check_expr(args[0], Some(err_ty))
            {
              ty: Result(self.subst.apply(ok_ty), self.subst.apply(err_ty)),
              effects: arg_info.effects,
            }
          }
          false => {
            let arg_info = self.check_expr(args[0], None)
            {
              ty: Result(self.subst.apply(ok_ty), self.subst.apply(arg_info.ty)),
              effects: arg_info.effects,
            }
          }
        }
      }
    }
  }
}
