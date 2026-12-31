///|
/// 类型表达式解析：符号类型转换、内建泛型与类型表达式求值。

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
      TypeAlias => {
        let key = full_key(symbol.pkg, symbol.name)
        match self.alias_params.get(key) {
          Some(params) => if params.length() > 0 {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "泛型类型别名“" + symbol.display_name + "”需要 " +
                params.length().to_string() + " 个类型实参",
              ),
            )
          }
          None => ()
        }
        match self.aliases.get(key) {
          Some(target) => target
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNDEFINED_NAME,
              "类型别名“" + symbol.display_name + "”尚未完成解析",
            ),
          )
        }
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
/// 把类型实参应用到当前接收者类型上，保持其命名类型标识。
fn Checker::apply_self_type_args(
  self : Checker,
  self_ty : Type,
  args : Array[Type],
) -> Type {
  match self_ty {
    Struct(id) | StructInst(id, _) => StructInst(id, args)
    Enum(id) | EnumInst(id, _) => EnumInst(id, args)
    NamedError(id) | NamedErrorInst(id, _) => NamedErrorInst(id, args)
    TraitObject(id) | TraitObjectInst(id, _) => TraitObjectInst(id, args)
    Refined(_, base) => self.apply_self_type_args(base, args)
    _ => self_ty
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
/// 判断类型实参中是否含 `_` 推断写法。
fn type_args_have_infer(args : Array[@ast.TypeExpr]) -> Bool {
  for arg in args {
    if arg.kind is @ast.TypeKind::Infer {
      return true
    }
  }
  false
}

///|
/// 类型实参含 `_` 时按声明参数个数补齐为新的推断变量。
fn Checker::pad_infer_type_args(
  self : Checker,
  args : Array[Type],
  expected : Int,
  has_infer : Bool,
) -> Array[Type] {
  if !has_infer || args.length() >= expected {
    return args
  }
  let result = args.copy()
  while result.length() < expected {
    result.push(self.fresh_var())
  }
  result
}

///|
/// 按符号与类型实参构造命名类型实例，并核对类型参数数量。
fn Checker::named_type_with_args(
  self : Checker,
  symbol : Symbol,
  resolved_args : Array[Type],
  has_infer : Bool,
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
      let resolved_args = self.pad_infer_type_args(
        resolved_args, info.type_params.length(), has_infer,
      )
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
      let resolved_args = self.pad_infer_type_args(
        resolved_args, info.type_params.length(), has_infer,
      )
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
      let resolved_args = self.pad_infer_type_args(
        resolved_args, info.type_params.length(), has_infer,
      )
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
    TypeAlias => {
      let key = full_key(symbol.pkg, symbol.name)
      let params = match self.alias_params.get(key) {
        Some(found) => found
        None => []
      }
      if params.length() != resolved_args.length() {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "类型别名“" + symbol.display_name + "”需要 " +
            params.length().to_string() + " 个类型实参，实际为 " +
            resolved_args.length().to_string() + " 个",
          ),
        )
      }
      let target = match self.aliases.get(key) {
        Some(found) => found
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "类型别名“" + symbol.display_name + "”尚未完成解析",
          ),
        )
      }
      let mapping : Map[String, Type] = Map([])
      for i in 0..<params.length() {
        mapping[params[i]] = resolved_args[i]
      }
      self.instantiate_generic_type(target, mapping)
    }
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
    // 接口摘要里语义层的类型变量会投影成推断占位（`接口摘要模块节点` 的投影），
    // 摘要派生的签名因此允许推断，按新变量处理。
    @ast.TypeKind::Infer => if allow_infer ||
      type_expr.meta.file == "<接口摘要>" {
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
    @ast.TypeKind::Function(params, ret, effect) => {
      let param_types : Array[Type] = []
      for param in params {
        param_types.push(self.resolve_type_expr(param, allow_infer))
      }
      let ret_type = match ret {
        Some(expr) => self.resolve_type_expr(expr, allow_infer)
        None => Unit
      }
      let errors = self.resolve_effect_spec(effect, type_expr.meta)
      Func({ params: param_types, ret: ret_type, errors: errors })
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
        // 显式声明的类型形参可以叫 `Self`（如 `fn[Self : Debug] to_repr(Self)`），
        // 此时按类型形参解析，不当作方法接收者类型。
        if name == "Self" &&
          self.current_type_params.get(map_type_param_name(name)) is Some(_) {
          return GenericParam(map_type_param_name(name))
        }
        if name == "Self" {
          match self.current_self_type {
            Some(self_ty) =>
              if args.length() == 0 {
                self_ty
              } else {
                // `Self[实参]` 表示把实参应用到当前接收者类型上。
                let resolved_args : Array[Type] = []
                for arg in args {
                  resolved_args.push(self.resolve_type_expr(arg, allow_infer))
                }
                self.apply_self_type_args(self_ty, resolved_args)
              }
            None => raise SemanticError(
              meta_diagnostic(
                type_expr.meta, SE_TYPE_MISMATCH,
                "名称“Self”只能出现在特质或类型方法签名中",
              ),
            )
          }
        } else {
        // 声明的错误类型（`suberror`）优先于内建错误别名：`Failure` 既是内建 `Error`
        // 的别名，也可能是本包声明的具体错误类型。子错误类型的类型符号由模块加载登记，
        // 这里再按语义层的错误类型登记兜底，保证自身类型落到具体类型上。
        match self.enums.get(full_key(self.current_pkg, map_type_name(name))) {
          Some(info) => if info.is_error && args.length() == 0 {
            return NamedError(info.id)
          }
          None => ()
        }
        if is_builtin_type_name(name) {
          match self.table.resolve_type(self.current_pkg, name, None) {
            Found(symbol) => {
              let resolved_args : Array[Type] = []
              for arg in args {
                resolved_args.push(self.resolve_type_expr(arg, allow_infer))
              }
              return if args.length() == 0 {
                self.type_from_resolution(
                  Found(symbol), name, type_expr.meta,
                )
              } else {
                self.named_type_with_args(
                  symbol, resolved_args, type_args_have_infer(args),
                  type_expr.meta,
                )
              }
            }
            Invisible(symbol) => raise SemanticError(
              meta_diagnostic(
                type_expr.meta, SE_MEMBER_ERROR,
                "类型“" + symbol.display_name + "”在当前包不可见",
              ),
            )
            _ => ()
          }
        }
        match resolve_builtin_generic(name) {
          Some(kind) => if args.length() == 0 {
            let arity = builtin_generic_arity(kind)
            let fresh : Array[Type] = []
            for _ in 0..<arity {
              fresh.push(self.fresh_var())
            }
            match kind {
              ArrayKind => Array(Type::Any)
              MapKind => Map(Type::Any, Type::Any)
              FixedArrayKind => FixedArray(fresh[0])
              ArrayViewKind => ArrayView(fresh[0])
              ArrayViewMutKind => ArrayViewMut(fresh[0])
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
                self.named_type_with_args(
                  symbol, resolved_args, type_args_have_infer(args),
                  type_expr.meta,
                )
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
              self.named_type_with_args(
                  symbol, resolved_args, type_args_have_infer(args),
                  type_expr.meta,
                )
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
