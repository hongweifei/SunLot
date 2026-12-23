// SunLot 语义层 · 职责：类型表达式解析、内建泛型解析与类型、细化、记录、枚举、别名声明检查。

///|
/// 将符号解析结果转换为类型。
fn Checker::type_from_resolution(
  self : Checker,
  resolution : Resolution,
  raw_name : String,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  match resolution {
    Found(symbol) => match symbol.kind {
      StructType => {
        let id = NamedTypeId::{
          pkg: symbol.pkg,
          name: symbol.name,
          display_name: symbol.display_name,
        }
        match self.structs.get(id.key()) {
          Some(info) => if info.type_params.length() > 0 {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "泛型记录“" + symbol.display_name + "”需要 " +
                info.type_params.length().to_string() + " 个类型实参，请显式标注类型实参",
              ),
            )
          } else {
            Struct(id)
          }
          None => abort("内部错误：记录类型信息缺失")
        }
      }
      EnumType => {
        let id = NamedTypeId::{
          pkg: symbol.pkg,
          name: symbol.name,
          display_name: symbol.display_name,
        }
        match self.enums.get(id.key()) {
          Some(info) => if info.type_params.length() > 0 {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "泛型枚举“" + symbol.display_name + "”需要 " +
                info.type_params.length().to_string() + " 个类型实参，请显式标注类型实参",
              ),
            )
          } else {
            Enum(id)
          }
          None => abort("内部错误：枚举类型信息缺失")
        }
      }
      ErrorType => {
        let id = NamedTypeId::{
          pkg: symbol.pkg,
          name: symbol.name,
          display_name: symbol.display_name,
        }
        match self.enums.get(id.key()) {
          Some(info) => if info.type_params.length() > 0 {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "泛型错误类型“" + symbol.display_name + "”需要 " +
                info.type_params.length().to_string() + " 个类型实参，请显式标注类型实参",
              ),
            )
          } else {
            NamedError(id)
          }
          None => abort("内部错误：错误类型信息缺失")
        }
      }
      TraitType => {
        let id = NamedTypeId::{
          pkg: symbol.pkg,
          name: symbol.name,
          display_name: symbol.display_name,
        }
        match self.traits.get(id.key()) {
          Some(info) => if info.type_params.length() > 0 {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "泛型特质“" + symbol.display_name + "”需要 " +
                info.type_params.length().to_string() + " 个类型实参，请显式标注类型实参",
              ),
            )
          } else {
            TraitObject(id)
          }
          None => abort("内部错误：特质信息缺失（" + id.key() + "）")
        }
      }
      RefinedType => self.ensure_refined_type(
        symbol.pkg, symbol.name, symbol.display_name, meta,
      )
      TypeAlias => match self.aliases.get(full_key(symbol.pkg, symbol.name)) {
        Some(target) => target
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "类型别名“" + symbol.display_name + "”尚未完成解析",
          ),
        )
      }
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "名称“" + symbol.display_name + "”不是类型",
        ),
      )
    }
    Invisible(symbol) => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "类型“" + symbol.display_name + "”在当前包不可见",
      ),
    )
    NotAType(symbol) => raise SemanticError(
      meta_diagnostic(
        meta, SE_UNDEFINED_NAME,
        "名称“" + symbol.display_name + "”不是类型",
      ),
    )
    NotFound => raise SemanticError(
      meta_diagnostic(
        meta, SE_UNDEFINED_NAME,
        "未定义的类型名：“" + raw_name + "”",
      ),
    )
  }
}

///|
/// 检查泛型类型实参数量并返回对应内建容器类型。
fn Checker::resolve_builtin_generic_type(
  self : Checker,
  kind : BuiltinGeneric,
  name : String,
  args : Array[@ast.TypeExpr],
  meta : @ast.NodeMeta,
  allow_infer : Bool,
) -> Type raise SemanticError {
  let arity = builtin_generic_arity(kind)
  if args.length() != arity {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "内建类型“" + name + "”需要 " + arity.to_string() + " 个类型参数，实际为 " +
        args.length().to_string() + " 个",
      ),
    )
  }
  let resolved : Array[Type] = []
  for arg in args {
    resolved.push(self.resolve_type_expr(arg, allow_infer))
  }
  match kind {
    ArrayKind => Array(resolved[0])
    FixedArrayKind => FixedArray(resolved[0])
    ArrayViewKind => ArrayView(resolved[0])
    ArrayViewMutKind => ArrayViewMut(resolved[0])
    MapKind => Map(resolved[0], resolved[1])
    OptionKind => Option(resolved[0])
    ResultKind => Result(resolved[0], resolved[1])
    RefKind => Ref(resolved[0])
  }
}

///|
/// 按符号与类型实参构造命名类型实例，并核对类型参数数量。
fn Checker::named_type_with_args(
  self : Checker,
  symbol : Symbol,
  resolved_args : Array[Type],
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  let id = NamedTypeId::{
    pkg: symbol.pkg,
    name: symbol.name,
    display_name: symbol.display_name,
  }
  match symbol.kind {
    StructType => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录信息缺失")
      }
      if info.type_params.length() != resolved_args.length() {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "泛型记录“" + symbol.display_name + "”需要 " +
            info.type_params.length().to_string() + " 个类型实参，实际为 " +
            resolved_args.length().to_string() + " 个",
          ),
        )
      }
      make_struct_type(id, resolved_args)
    }
    EnumType | ErrorType => {
      let info = match self.enums.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：枚举信息缺失")
      }
      if info.type_params.length() != resolved_args.length() {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "泛型枚举“" + symbol.display_name + "”需要 " +
            info.type_params.length().to_string() + " 个类型实参，实际为 " +
            resolved_args.length().to_string() + " 个",
          ),
        )
      }
      enum_value_type(info, resolved_args)
    }
    TraitType => {
      let info = match self.traits.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：特质信息缺失（" + id.key() + "）")
      }
      if info.type_params.length() != resolved_args.length() {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "泛型特质“" + symbol.display_name + "”需要 " +
            info.type_params.length().to_string() + " 个类型实参，实际为 " +
            resolved_args.length().to_string() + " 个",
          ),
        )
      }
      make_trait_object_type(id, resolved_args)
    }
    RefinedType => if resolved_args.length() > 0 {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_ARGUMENT_COUNT,
          "细化类型“" + symbol.display_name + "”不接受类型实参",
        ),
      )
    } else {
      self.ensure_refined_type(symbol.pkg, symbol.name, symbol.display_name, meta)
    }
    TypeAlias => raise SemanticError(
      meta_diagnostic(
        meta, SE_UNSUPPORTED,
        "当前版本尚未支持泛型类型别名实例“" + symbol.display_name + "”",
      ),
    )
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_UNDEFINED_NAME,
        "名称“" + symbol.display_name + "”不是类型",
      ),
    )
  }
}

///|
/// 解析类型表达式。
fn Checker::resolve_type_expr(
  self : Checker,
  type_expr : @ast.TypeExpr,
  allow_infer : Bool,
) -> Type raise SemanticError {
  match type_expr.kind {
    @ast.TypeKind::Unit => Unit
    @ast.TypeKind::Infer => if allow_infer {
      self.fresh_var()
    } else {
      raise SemanticError(
        meta_diagnostic(
          type_expr.meta, SE_SIGNATURE_ANNOTATION,
          "函数签名与导出类型必须显式标注类型",
        ),
      )
    }
    @ast.TypeKind::SelfType => match self.current_self_type {
      Some(found) => found
      None => GenericParam("自身类型")
    }
    @ast.TypeKind::Tuple(items) => if items.length() == 0 {
      Unit
    } else {
      let resolved : Array[Type] = []
      for item in items {
        resolved.push(self.resolve_type_expr(item, allow_infer))
      }
      Tuple(resolved)
    }
    @ast.TypeKind::Function(params, ret) => {
      let param_types : Array[Type] = []
      for param in params {
        param_types.push(self.resolve_type_expr(param, allow_infer))
      }
      let ret_type = match ret {
        Some(expr) => self.resolve_type_expr(expr, allow_infer)
        None => Unit
      }
      Func({ params: param_types, ret: ret_type, errors: [] })
    }
    @ast.TypeKind::Array(elem) => Array(
      self.resolve_type_expr(elem, allow_infer),
    )
    @ast.TypeKind::FixedArray(elem) => FixedArray(
      self.resolve_type_expr(elem, allow_infer),
    )
    @ast.TypeKind::Map(key, value) => Map(
      self.resolve_type_expr(key, allow_infer),
      self.resolve_type_expr(value, allow_infer),
    )
    @ast.TypeKind::Option(inner) => Option(
      self.resolve_type_expr(inner, allow_infer),
    )
    @ast.TypeKind::Result(ok, err) => Result(
      self.resolve_type_expr(ok, allow_infer),
      self.resolve_type_expr(err, allow_infer),
    )
    @ast.TypeKind::Ref(inner) => Ref(
      self.resolve_type_expr(inner, allow_infer),
    )
    @ast.TypeKind::Named(name, surface_alias, args) => match surface_alias {
      None => {
        if name == "Self" {
          match self.current_self_type {
            Some(self_ty) => self_ty
            None => raise SemanticError(
              meta_diagnostic(
                type_expr.meta, SE_TYPE_MISMATCH,
                "名称“Self”只能出现在特质或类型方法签名中",
              ),
            )
          }
        } else {
        match resolve_builtin_generic(name) {
          Some(kind) => if args.length() == 0 {
            let arity = builtin_generic_arity(kind)
            let fresh : Array[Type] = []
            for _ in 0..<arity {
              fresh.push(self.fresh_var())
            }
            match kind {
              ArrayKind => Array(fresh[0])
              FixedArrayKind => FixedArray(fresh[0])
              ArrayViewKind => ArrayView(fresh[0])
              ArrayViewMutKind => ArrayViewMut(fresh[0])
              MapKind => Map(fresh[0], fresh[1])
              OptionKind => Option(fresh[0])
              ResultKind => Result(fresh[0], fresh[1])
              RefKind => Ref(fresh[0])
            }
          } else {
            self.resolve_builtin_generic_type(
              kind, name, args, type_expr.meta, allow_infer,
            )
          }
          None => if args.length() == 0 {
            let prefer_symbol = if name == "Json" {
              match self.table.resolve_type(self.current_pkg, name, None) {
                Found(_) | Invisible(_) => true
                _ => false
              }
            } else {
              false
            }
            if prefer_symbol {
              let resolution = self.table.resolve_type(
                self.current_pkg, name, None,
              )
              self.type_from_resolution(resolution, name, type_expr.meta)
            } else {
              match resolve_builtin_scalar_type(name) {
                Some(builtin_ty) => builtin_ty
                None => {
                  let resolution = self.table.resolve_type(
                    self.current_pkg, name, None,
                  )
                  match resolution {
                    NotFound => {
                      let mapped_param = map_type_param_name(name)
                      match self.current_type_params.get(mapped_param) {
                        Some(_) => GenericParam(mapped_param)
                        None => self.type_from_resolution(
                          resolution, name, type_expr.meta,
                        )
                      }
                    }
                    _ => self.type_from_resolution(
                      resolution, name, type_expr.meta,
                    )
                  }
                }
              }
            }
          } else {
            let resolution = self.table.resolve_type(
              self.current_pkg, name, None,
            )
            match resolution {
              Found(symbol) => {
                let resolved_args : Array[Type] = []
                for arg in args {
                  resolved_args.push(self.resolve_type_expr(arg, allow_infer))
                }
                self.named_type_with_args(symbol, resolved_args, type_expr.meta)
              }
              Invisible(symbol) => raise SemanticError(
                meta_diagnostic(
                  type_expr.meta, SE_MEMBER_ERROR,
                  "类型“" + symbol.display_name + "”在当前包不可见",
                ),
              )
              NotAType(symbol) => raise SemanticError(
                meta_diagnostic(
                  type_expr.meta, SE_UNDEFINED_NAME,
                  "名称“" + symbol.display_name + "”不是类型",
                ),
              )
              NotFound => {
                let mapped_param = map_type_param_name(name)
                match self.current_type_params.get(mapped_param) {
                  Some(_) => GenericParam(mapped_param)
                  None => raise SemanticError(
                    meta_diagnostic(
                      type_expr.meta, SE_UNDEFINED_NAME,
                      "未定义的类型名：“" + name + "”",
                    ),
                  )
                }
              }
            }
          }
        }
        }
      }
      Some(alias_name) => {
        let resolution = self.table.resolve_type(
          self.current_pkg, name, Some(alias_name),
        )
        if args.length() > 0 {
          match resolution {
            Found(symbol) => {
              let resolved_args : Array[Type] = []
              for arg in args {
                resolved_args.push(self.resolve_type_expr(arg, allow_infer))
              }
              self.named_type_with_args(symbol, resolved_args, type_expr.meta)
            }
            Invisible(symbol) => raise SemanticError(
              meta_diagnostic(
                type_expr.meta, SE_MEMBER_ERROR,
                "类型“" + symbol.display_name + "”在当前包不可见",
              ),
            )
            NotAType(symbol) => raise SemanticError(
              meta_diagnostic(
                type_expr.meta, SE_UNDEFINED_NAME,
                "名称“" + symbol.display_name + "”不是类型",
              ),
            )
            NotFound => match self.table.resolve_package_alias(
              self.current_pkg, alias_name,
            ) {
              Some(_) => raise SemanticError(
                meta_diagnostic(
                  type_expr.meta, SE_UNDEFINED_NAME,
                  "未定义的类型名：“" + alias_name + "·" + name + "”",
                ),
              )
              None => raise SemanticError(
                meta_diagnostic(
                  type_expr.meta, SE_UNDEFINED_NAME,
                  "未定义的包别名：“" + alias_name + "”",
                ),
              )
            }
          }
        } else {
          match resolution {
            NotFound => match resolve_builtin_scalar_type(name) {
              Some(builtin_ty) => builtin_ty
              None => match self.table.resolve_package_alias(
                self.current_pkg, alias_name,
              ) {
                Some(_) => raise SemanticError(
                  meta_diagnostic(
                    type_expr.meta, SE_UNDEFINED_NAME,
                    "未定义的类型名：“" + alias_name + "·" + name + "”",
                  ),
                )
                None => raise SemanticError(
                  meta_diagnostic(
                    type_expr.meta, SE_UNDEFINED_NAME,
                    "未定义的包别名：“" + alias_name + "”",
                  ),
                )
              }
            }
            _ => self.type_from_resolution(
              resolution, alias_name + "·" + name, type_expr.meta,
            )
          }
        }
      }
    }
  }
}

///|
/// 解析函数错误效应声明。
fn Checker::resolve_effect_spec(
  self : Checker,
  effect : @ast.EffectSpec?,
  meta : @ast.NodeMeta,
) -> Array[Type] raise SemanticError {
  match effect {
    None => []
    Some(@ast.EffectSpec::NoRaise) => []
    Some(@ast.EffectSpec::RaiseAny) => [ErrorType]
    Some(@ast.EffectSpec::RaisePolymorphic) => []
    Some(@ast.EffectSpec::RaiseTypes(types)) => {
      if types.length() == 0 {
        raise SemanticError(
          meta_diagnostic(meta, SE_ERROR_EFFECT, "错误效应类型列表不能为空"),
        )
      }
      let errors : Array[Type] = []
      for type_expr in types {
        let ty = self.resolve_type_expr(type_expr, false)
        if !is_error_type(ty) {
          raise SemanticError(
            meta_diagnostic(
              type_expr.meta, SE_ERROR_EFFECT,
              "错误效应类型必须为错误类型，实际为“" + type_text(ty) + "”",
            ),
          )
        }
        let mut exists = false
        for existing in errors {
          if type_equal(existing, ty) {
            exists = true
          }
        }
        if !exists {
          errors.push(ty)
        }
      }
      errors
    }
  }
}


///|
/// 解析类型参数列表并建立当前泛型参数表。
fn Checker::enter_type_params(
  self : Checker,
  type_params : Array[@ast.TypeParam],
) -> Array[String] raise SemanticError {
  let names : Array[String] = []
  let saved = self.current_type_params
  let next : Map[String, Bool] = Map([])
  for type_param in type_params {
    let mapped = map_type_param_name(type_param.name)
    if next.get(mapped) is Some(_) {
      raise SemanticError(
        meta_diagnostic(
          type_param.meta, SE_DUPLICATE_DEFINITION,
          "类型参数“" + type_param.name + "”重复声明",
        ),
      )
    }
    next[mapped] = true
    names.push(mapped)
    for constraint in type_param.constraints {
      match constraint.kind {
        @ast.TypeKind::Named(trait_name, constraint_alias, []) => match self.table.resolve_type(
          self.current_pkg, trait_name, constraint_alias,
        ) {
          Found(symbol) => match symbol.kind {
            TraitType => ()
            _ => raise SemanticError(
              meta_diagnostic(
                constraint.meta, SE_TYPE_MISMATCH,
                "类型参数约束“" + trait_name + "”不属于特质类型",
              ),
            )
          }
          Invisible(symbol) => raise SemanticError(
            meta_diagnostic(
              constraint.meta, SE_MEMBER_ERROR,
              "特质“" + symbol.display_name + "”在当前包不可见",
            ),
          )
          _ => raise SemanticError(
            meta_diagnostic(
              constraint.meta, SE_UNDEFINED_NAME,
              "未定义的特质“" + trait_name + "”",
            ),
          )
        }
        _ => raise SemanticError(
          meta_diagnostic(
            constraint.meta, SE_TYPE_MISMATCH,
            "类型参数约束必须为特质名称",
          ),
        )
      }
    }
  }
  self.current_type_params = next
  let _ = saved
  names
}

///|
/// 恢复类型参数表。
fn Checker::restore_type_params(self : Checker, saved : Map[String, Bool]) -> Unit {
  self.current_type_params = saved
}

///|
/// 以名称列表重建当前类型参数表。
fn Checker::type_params_with(
  self : Checker,
  names : Array[String],
) -> Map[String, Bool] {
  let result : Map[String, Bool] = Map([])
  for name in names {
    result[name] = true
  }
  result
}

///|
/// 在已有类型参数表上追加方法类型参数。
fn Checker::enter_extra_type_params(
  self : Checker,
  type_params : Array[@ast.TypeParam],
) -> Array[String] raise SemanticError {
  let saved = self.current_type_params
  let next : Map[String, Bool] = Map([])
  for name in saved.keys() {
    if saved.get(name) is Some(_) {
      next[name] = true
    }
  }
  self.current_type_params = next
  let names : Array[String] = []
  for type_param in type_params {
    let mapped = map_type_param_name(type_param.name)
    if next.get(mapped) is Some(_) {
      raise SemanticError(
        meta_diagnostic(
          type_param.meta, SE_DUPLICATE_DEFINITION,
          "类型参数“" + type_param.name + "”重复声明",
        ),
      )
    }
    next[mapped] = true
    names.push(mapped)
    for constraint in type_param.constraints {
      match constraint.kind {
        @ast.TypeKind::Named(trait_name, constraint_alias, []) => match self.table.resolve_type(
          self.current_pkg, trait_name, constraint_alias,
        ) {
          Found(symbol) => match symbol.kind {
            TraitType => ()
            _ => raise SemanticError(
              meta_diagnostic(
                constraint.meta, SE_TYPE_MISMATCH,
                "类型参数约束“" + trait_name + "”不属于特质类型",
              ),
            )
          }
          Invisible(symbol) => raise SemanticError(
            meta_diagnostic(
              constraint.meta, SE_MEMBER_ERROR,
              "特质“" + symbol.display_name + "”在当前包不可见",
            ),
          )
          _ => raise SemanticError(
            meta_diagnostic(
              constraint.meta, SE_UNDEFINED_NAME,
              "未定义的特质：“" + trait_name + "”",
            ),
          )
        }
        _ => raise SemanticError(
          meta_diagnostic(
            constraint.meta, SE_TYPE_MISMATCH,
            "类型参数约束必须引用特质类型",
          ),
        )
      }
    }
  }
  self.current_type_params = next
  names
}

///|
/// 判断表达式是否为可常量求值的纯表达式。
fn expr_is_constant(expr : @ast.Expr, value_name : String) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(_) => true
    @ast.ExprKind::Var(name) => name == value_name
    @ast.ExprKind::Unary(unary) => expr_is_constant(unary.operand, value_name)
    @ast.ExprKind::Binary(binary) =>
      expr_is_constant(binary.left, value_name) &&
      expr_is_constant(binary.right, value_name)
    @ast.ExprKind::Tuple(items) => {
      let mut ok = true
      for item in items {
        if !expr_is_constant(item, value_name) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::Range(range) => {
      let ok_start = match range.start {
        Some(start) => expr_is_constant(start, value_name)
        None => true
      }
      let ok_end = match range.end {
        Some(end) => expr_is_constant(end, value_name)
        None => true
      }
      ok_start && ok_end
    }
    @ast.ExprKind::Conversion(conversion) =>
      expr_is_constant(conversion.expr, value_name)
    _ => false
  }
}

///|
/// 判断细化类型校验谓词是否满足编译期常量求值约束。
fn block_is_constant_predicate(block : @ast.Block, value_name : String) -> Bool {
  for stmt in block.stmts {
    match stmt.kind {
      @ast.StmtKind::Comment(_) => ()
      @ast.StmtKind::ExprStmt(expr) => if !expr_is_constant(expr, value_name) {
        return false
      }
      _ => return false
    }
  }
  match block.tail {
    Some(expr) => expr_is_constant(expr, value_name)
    None => false
  }
}

///|
/// 判断细化类型基础类型是否合法。
fn is_valid_refined_base(ty : Type) -> Bool {
  match ty {
    Unit | Bottom | ErrorType | NamedError(_) | NamedErrorInst(_, _) | Range(_) =>
      false
    _ => true
  }
}

///|
/// 登记并检查细化类型声明。
fn Checker::register_refined_decl(
  self : Checker,
  pkg : String,
  decl : @ast.RefinedTypeDecl,
) -> Unit raise SemanticError {
  let mapped = map_type_name(decl.name)
  let key = full_key(pkg, mapped)
  self.refined_asts[key] = decl
  match self.refined_types.get(key) {
    Some(_) => return
    None => ()
  }
  match self.refined_visiting.get(key) {
    Some(_) => raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DECLARATION,
        "细化类型“" + decl.name + "”存在循环细化定义",
      ),
    )
    None => ()
  }
  self.refined_visiting[key] = true
  let saved_tp = self.current_type_params
  let saved_self = self.current_self_type
  let saved_return = self.current_return
  let saved_allowed = self.current_return_allowed
  let saved_function = self.current_function_name
  let _ = self.enter_type_params(decl.type_params)
  self.current_self_type = None
  let base_ty = self.resolve_type_expr(decl.base_type, false)
  if !is_valid_refined_base(base_ty) {
    raise SemanticError(
      meta_diagnostic(
        decl.base_type.meta, SE_TYPE_MISMATCH,
        "细化类型“" + decl.name + "”的基础类型必须为值类型，实际为“" +
        type_text(base_ty) + "”",
      ),
    )
  }
  let id : NamedTypeId = {
    pkg: pkg,
    name: mapped,
    display_name: decl.name,
  }
  self.scopes.push()
  let symbol = make_symbol(
    pkg,
    decl.value_name,
    decl.value_name,
    LocalVariable(false),
    @ast.Visibility::Public,
    decl.meta,
    Some(self.subst.apply(base_ty)),
  )
  if !self.scopes.define(symbol) {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_DUPLICATE_DEFINITION,
        "细化类型“" + decl.name + "”的校验值名称“" + decl.value_name +
        "”重复定义",
      ),
    )
  }
  self.current_return = Bool
  self.current_return_allowed = []
  self.current_function_name = decl.name
  let predicate_info = self.check_block(decl.body, Some(Bool))
  let predicate_ty = self.subst.apply(predicate_info.ty)
  if !type_equal(predicate_ty, Bool) {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_RETURN_TYPE,
        "细化类型“" + decl.name + "”的校验谓词必须返回真伪，实际返回“" +
        type_text(predicate_ty) + "”",
      ),
    )
  }
  if predicate_info.effects.length() > 0 {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_ERROR_EFFECT,
        "细化类型“" + decl.name + "”的校验谓词不能产生错误效应",
      ),
    )
  }
  if decl.compile_time && !block_is_constant_predicate(decl.body, decl.value_name) {
    raise SemanticError(
      meta_diagnostic(
        decl.body.meta, SE_DECLARATION,
        "编译期细化类型“" + decl.name +
        "”的校验谓词必须为可常量求值的纯表达式",
      ),
    )
  }
  self.scopes.pop()
  self.current_return = saved_return
  self.current_return_allowed = saved_allowed
  self.current_function_name = saved_function
  self.current_self_type = saved_self
  self.restore_type_params(saved_tp)
  let refined_base = self.subst.apply(base_ty)
  self.refined_types[key] = Refined(id, refined_base)
  self.refinements[key] = {
    refined_type_id: id,
    base_type: refined_base,
    predicate_symbol_key: full_key(
      pkg, "#refine:" + mapped + "::" + decl.value_name,
    ),
    predicate_name: decl.value_name,
    parameter_types: [refined_base],
    mode: if decl.compile_time {
      RefinementCheckMode::CompileTime
    } else {
      RefinementCheckMode::Runtime
    },
  }
  self.refined_visiting[key] = false
}

///|
/// 确保细化类型已解析并返回对应类型；解析过程检测循环细化。
fn Checker::ensure_refined_type(
  self : Checker,
  pkg : String,
  mapped_name : String,
  display_name : String,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  let key = full_key(pkg, mapped_name)
  match self.refined_types.get(key) {
    Some(found) => found
    None => match self.refined_asts.get(key) {
      Some(decl) => {
        self.register_refined_decl(pkg, decl)
        match self.refined_types.get(key) {
          Some(found) => found
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNDEFINED_NAME,
              "细化类型“" + display_name + "”尚未完成解析",
            ),
          )
        }
      }
      None => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "细化类型“" + display_name + "”尚未完成注册",
        ),
      )
    }
  }
}

///|
/// 检查并登记记录类型定义。
fn Checker::register_struct_info(
  self : Checker,
  pkg : String,
  decl : @ast.StructDecl,
) -> Unit raise SemanticError {
  let id : NamedTypeId = {
    pkg: pkg,
    name: map_type_name(decl.name),
    display_name: decl.name,
  }
  let saved_type_params = self.current_type_params
  let type_param_names = self.enter_type_params(decl.type_params)
  self.structs[id.key()] = {
    id: id,
    fields: [],
    visibility: decl.visibility,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  let fields : Array[FieldInfo] = []
  for field in decl.fields {
    for existing in fields {
      if existing.name == field.name {
        raise SemanticError(
          meta_diagnostic(
            field.meta, SE_DUPLICATE_DEFINITION,
            "记录“" + decl.name + "”重复声明字段“" + field.name + "”",
          ),
        )
      }
    }
    let field_ty = self.resolve_type_expr(field.type_expr, false)
    fields.push({
      name: field.name,
      ty: field_ty,
      mutable: field.is_mut,
      visibility: field.visibility,
      meta: field.meta,
    })
  }
  self.restore_type_params(saved_type_params)
  self.structs[id.key()] = {
    id: id,
    fields: fields,
    visibility: decl.visibility,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  self.result_types[id.key()] = id
}

///|
/// 检查并登记枚举或错误类型定义。
fn Checker::register_enum_info(
  self : Checker,
  pkg : String,
  decl : @ast.EnumDecl,
  is_error : Bool,
) -> Unit raise SemanticError {
  let id : NamedTypeId = {
    pkg: pkg,
    name: map_type_name(decl.name),
    display_name: decl.name,
  }
  let saved_type_params = self.current_type_params
  let type_param_names = self.enter_type_params(decl.type_params)
  self.enums[id.key()] = {
    id: id,
    variants: [],
    visibility: decl.visibility,
    is_error: is_error,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  let variants : Array[VariantInfo] = []
  for variant in decl.variants {
    let payload = match variant.payload {
      @ast.EnumPayload::Unit => VariantPayload::UnitPayload
      @ast.EnumPayload::Tuple(types) => {
        let payload_types : Array[Type] = []
        for type_expr in types {
          payload_types.push(self.resolve_type_expr(type_expr, false))
        }
        VariantPayload::TuplePayload(payload_types)
      }
      @ast.EnumPayload::Record(fields) => {
        let field_infos : Array[FieldInfo] = []
        for field in fields {
          for existing in field_infos {
            if existing.name == field.name {
              raise SemanticError(
                meta_diagnostic(
                  field.meta, SE_DUPLICATE_DEFINITION,
                  "枚举案例“" + variant.name + "”重复声明字段“" + field.name + "”",
                ),
              )
            }
          }
          let field_ty = self.resolve_type_expr(field.type_expr, false)
          field_infos.push({
            name: field.name,
            ty: field_ty,
            mutable: field.is_mut,
            visibility: field.visibility,
            meta: field.meta,
          })
        }
        VariantPayload::RecordPayload(field_infos)
      }
    }
    variants.push({
      name: map_constructor_name(variant.name),
      display_name: variant.name,
      payload: payload,
      meta: variant.meta,
    })
  }
  self.restore_type_params(saved_type_params)
  self.enums[id.key()] = {
    id: id,
    variants: variants,
    visibility: decl.visibility,
    is_error: is_error,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  self.result_types[id.key()] = id
}

///|
/// 登记无类型参数的类型别名。
fn Checker::register_type_alias(
  self : Checker,
  pkg : String,
  decl : @ast.TypeAliasDecl,
) -> Unit raise SemanticError {
  if decl.type_params.length() > 0 {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_UNSUPPORTED,
        "当前版本尚未支持泛型类型别名“" + decl.name + "”",
      ),
    )
  }
  let target = self.resolve_type_expr(decl.target, false)
  let mapped = map_type_name(decl.name)
  self.aliases[full_key(pkg, mapped)] = target
  self.result_types[full_key(pkg, mapped)] = NamedTypeId::{
    pkg: pkg,
    name: mapped,
    display_name: decl.name,
  }
}
