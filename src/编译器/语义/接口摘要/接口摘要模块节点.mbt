// SunLot 语义层 · 职责：接口摘要到统一语法树模块节点与公开函数签名的转换。

///|
/// 将接口摘要类型转换为统一语法树类型表达式。
fn api_summary_type_expr(
  ty : Type,
  current_pkg : String,
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr raise SemanticError {
  let named = fn(
    id : NamedTypeId,
    args : Array[@ast.TypeExpr],
  ) -> @ast.TypeExpr {
    let local = id.pkg.length() == 0 || id.pkg == current_pkg
    // 本包类型按登记名引用，外部类型按原始名称配合包别名引用。
    let type_name = if local { id.name } else { id.display_name }
    let alias = if local {
      None
    } else {
      Some(default_package_alias(id.pkg))
    }
    @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(type_name, alias, args),
      meta: meta,
    }
  }
  match ty {
    Unit => @ast.TypeExpr::{ kind: @ast.TypeKind::Unit, meta: meta }
    Bool => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("真伪", None, []),
      meta: meta,
    }
    Int(int_type) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(int_type_text(int_type), None, []),
      meta: meta,
    }
    Float(width) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(
        match width {
          FloatWidth::Single => "单精度数值"
          FloatWidth::Double => "数值"
        },
        None,
        [],
      ),
      meta: meta,
    }
    Char => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("字符", None, []),
      meta: meta,
    }
    Text => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("文本", None, []),
      meta: meta,
    }
    Byte => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("字节", None, []),
      meta: meta,
    }
    Bytes => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("字节串", None, []),
      meta: meta,
    }
    BigInt => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("BigInt", None, []),
      meta: meta,
    }
    V128 => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("V128", None, []),
      meta: meta,
    }
    Address => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("地址", None, []),
      meta: meta,
    }
    Any => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("任意", None, []),
      meta: meta,
    }
    Json => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("数据", None, []),
      meta: meta,
    }
    Regex => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("正则", None, []),
      meta: meta,
    }
    ErrorType => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("错误", None, []),
      meta: meta,
    }
    NamedError(id) => named(id, [])
    NamedErrorInst(id, args) => {
      let converted : Array[@ast.TypeExpr] = []
      for arg in args {
        converted.push(api_summary_type_expr(arg, current_pkg, meta))
      }
      named(id, converted)
    }
    Ref(inner) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Ref(
        api_summary_type_expr(inner, current_pkg, meta),
      ),
      meta: meta,
    }
    Array(elem) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Array(
        api_summary_type_expr(elem, current_pkg, meta),
      ),
      meta: meta,
    }
    FixedArray(elem) => @ast.TypeExpr::{
      kind: @ast.TypeKind::FixedArray(
        api_summary_type_expr(elem, current_pkg, meta),
      ),
      meta: meta,
    }
    ArrayView(elem) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(
        "ArrayView",
        None,
        [api_summary_type_expr(elem, current_pkg, meta)],
      ),
      meta: meta,
    }
    ArrayViewMut(elem) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(
        "ArrayViewMut",
        None,
        [api_summary_type_expr(elem, current_pkg, meta)],
      ),
      meta: meta,
    }
    BytesView => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("BytesView", None, []),
      meta: meta,
    }
    StringView => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("StringView", None, []),
      meta: meta,
    }
    Map(key, value) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Map(
        api_summary_type_expr(key, current_pkg, meta),
        api_summary_type_expr(value, current_pkg, meta),
      ),
      meta: meta,
    }
    Option(inner) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Option(
        api_summary_type_expr(inner, current_pkg, meta),
      ),
      meta: meta,
    }
    Result(ok, err) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Result(
        api_summary_type_expr(ok, current_pkg, meta),
        api_summary_type_expr(err, current_pkg, meta),
      ),
      meta: meta,
    }
    Tuple(elements) => {
      let converted : Array[@ast.TypeExpr] = []
      for element in elements {
        converted.push(api_summary_type_expr(element, current_pkg, meta))
      }
      @ast.TypeExpr::{ kind: @ast.TypeKind::Tuple(converted), meta: meta }
    }
    Func(func_type) => {
      let params : Array[@ast.TypeExpr] = []
      for param in func_type.params {
        params.push(api_summary_type_expr(param, current_pkg, meta))
      }
      let effect : @ast.EffectSpec? = if func_type.errors.length() == 0 {
        None
      } else {
        let mut polymorphic = false
        let mut any_error = false
        let converted : Array[@ast.TypeExpr] = []
        for error_ty in func_type.errors {
          match error_ty {
            GenericParam(name) if name == "__raise_polymorphic__" =>
              polymorphic = true
            ErrorType => any_error = true
            _ => converted.push(api_summary_type_expr(error_ty, current_pkg, meta))
          }
        }
        if polymorphic {
          Some(@ast.EffectSpec::RaisePolymorphic)
        } else if any_error {
          Some(@ast.EffectSpec::RaiseAny)
        } else {
          Some(@ast.EffectSpec::RaiseTypes(converted))
        }
      }
      @ast.TypeExpr::{
        kind: @ast.TypeKind::Function(
          params,
          Some(api_summary_type_expr(func_type.ret, current_pkg, meta)),
          effect,
        ),
        meta: meta,
      }
    }
    Struct(id) => named(id, [])
    StructInst(id, args) => {
      let converted : Array[@ast.TypeExpr] = []
      for arg in args {
        converted.push(api_summary_type_expr(arg, current_pkg, meta))
      }
      named(id, converted)
    }
    Enum(id) => named(id, [])
    EnumInst(id, args) => {
      let converted : Array[@ast.TypeExpr] = []
      for arg in args {
        converted.push(api_summary_type_expr(arg, current_pkg, meta))
      }
      named(id, converted)
    }
    TraitObject(id) => named(id, [])
    TraitObjectInst(id, args) => {
      let converted : Array[@ast.TypeExpr] = []
      for arg in args {
        converted.push(api_summary_type_expr(arg, current_pkg, meta))
      }
      named(id, converted)
    }
    TypeVar(_) => @ast.TypeExpr::{ kind: @ast.TypeKind::Infer, meta: meta }
    GenericParam(name) => if name == "自身类型" {
      @ast.TypeExpr::{ kind: @ast.TypeKind::SelfType, meta: meta }
    } else {
      @ast.TypeExpr::{
        kind: @ast.TypeKind::Named(name, None, []),
        meta: meta,
      }
    }
    Bottom => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named("错误", None, []),
      meta: meta,
    }
    Range(inner) => @ast.TypeExpr::{
      kind: @ast.TypeKind::Named(
        "范围", None, [api_summary_type_expr(inner, current_pkg, meta)],
      ),
      meta: meta,
    }
    Refined(id, _) => named(id, [])
  }
}

///|
/// 生成接口函数的效应标注。
fn api_summary_effect(
  errors : Array[Type],
  current_pkg : String,
  meta : @ast.NodeMeta,
) -> @ast.EffectSpec? raise SemanticError {
  if errors.length() == 0 {
    None
  } else if errors.length() == 1 &&
    (match errors[0] {
      @sem.Type::GenericParam(name) => name == "__raise_polymorphic__"
      _ => false
    }) {
    Some(@ast.EffectSpec::RaisePolymorphic)
  } else {
    let converted : Array[@ast.TypeExpr] = []
    for error_ty in errors {
      converted.push(api_summary_type_expr(error_ty, current_pkg, meta))
    }
    Some(@ast.EffectSpec::RaiseTypes(converted))
  }
}

///|
/// 生成合成类型参数列表。
fn api_summary_type_params(
  names : Array[String],
  meta : @ast.NodeMeta,
) -> Array[@ast.TypeParam] {
  let result : Array[@ast.TypeParam] = []
  for name in names {
    result.push(@ast.TypeParam::{
      name: name,
      constraints: [],
      meta: meta,
    })
  }
  result
}

///|
/// 生成合成函数参数列表。
fn api_summary_params(
  types : Array[Type],
  labels : Array[String?],
  kinds : Array[String],
  current_pkg : String,
  meta : @ast.NodeMeta,
) -> Array[@ast.Param] raise SemanticError {
  if labels.length() != types.length() || kinds.length() != types.length() {
    raise api_summary_error(
      "参数元数据长度不一致：类型 " + types.length().to_string() + "，标签 " +
      labels.length().to_string() + "，传入方式 " + kinds.length().to_string() +
      "。",
    )
  }
  let result : Array[@ast.Param] = []
  for i in 0..<types.length() {
    let kind = match api_param_kind_from_text(kinds[i]) {
      Some(found) => found
      None =>
        raise api_summary_error(
          "未知参数传入方式：“" + kinds[i] + "”。",
        )
    }
    let label = labels[i]
    result.push(@ast.Param::{
      name: match label { Some(text) => text; None => "参数" + i.to_string() },
      pattern: None,
      type_expr: Some(api_summary_type_expr(types[i], current_pkg, meta)),
      is_mut: false,
      kind: kind,
      label: label,
      default_value: None,
      meta: meta,
    })
  }
  result
}

///|
/// 生成细化类型校验谓词主体。
fn api_summary_true_block(meta : @ast.NodeMeta) -> @ast.Block {
  {
    stmts: [],
    tail: Some(@ast.expr(
      @ast.ExprKind::Literal(@ast.Literal::Bool(true)),
      meta,
    )),
    meta: meta,
  }
}

///|
/// 取接口摘要里函数的语法树名称：类型关联方法按 `类型::方法` 书写，
/// 与源码声明保持一致，避免多个接收者的同名方法互相覆盖。
fn api_summary_function_name(function_summary : @sem.InterfaceFunctionSummary) -> String {
  let symbol_name = function_summary.symbol_name
  let mut cut = -1
  let chars = symbol_name.to_array()
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  if cut <= 0 {
    return function_summary.name
  }
  let base = String::from_array(chars[0:cut])
  let last = @pub.path_last_segment(@pub.normalize_slashes(base))
  if last == function_summary.name || base.length() == 0 {
    function_summary.name
  } else {
    last + "::" + function_summary.name
  }
}

///|
/// 由类型摘要的外部来源构造 `Using` 再导出项；无来源或来源在本包时返回无值。
fn api_summary_external_using(
  ty_summary : InterfaceTypeSummary,
  current_pkg : String,
  meta : @ast.NodeMeta,
) -> @ast.TopItem? {
  let target_pkg = match ty_summary.alias_target {
    Some(@sem.Type::Struct(id)) |
    Some(@sem.Type::StructInst(id, _)) |
    Some(@sem.Type::Enum(id)) |
    Some(@sem.Type::EnumInst(id, _)) |
    Some(@sem.Type::NamedError(id)) |
    Some(@sem.Type::NamedErrorInst(id, _)) =>
      if id.pkg.length() > 0 && id.pkg != current_pkg {
        Some(id.pkg)
      } else {
        None
      }
    _ => None
  }
  match target_pkg {
    Some(path) => Some(@ast.TopItem::{
      kind: @ast.TopItemKind::Using(@ast.UsingDecl::{
        path: path,
        package_alias: Some(@sem.default_package_alias(path)),
        values: [],
        types: [ty_summary.name],
        traits: [],
        visibility: ty_summary.visibility,
        meta: meta,
      }),
      meta: meta,
    })
    None => None
  }
}

///|
/// 由接口摘要构造合成模块节点，承载注入的公开声明。
fn api_summary_module_node(
  summary : InterfaceSummary,
) -> Result[@ast.ModuleNode, Array[@pub.Diagnostic]] {
  try {
    let meta = api_summary_meta()
    let current_pkg = summary.package_path
    let items : Array[@ast.TopItem] = []
    items.push(@ast.TopItem::{
      kind: @ast.TopItemKind::Statement(@ast.Stmt::{
        kind: @ast.StmtKind::Comment(SUNI_INTERFACE_PACKAGE_MARKER),
        meta: meta,
      }),
      meta: meta,
    })
    for dependency in summary.dependencies {
      items.push(@ast.TopItem::{
        kind: @ast.TopItemKind::Import(@ast.ImportDecl::{
          path: dependency,
          package_alias: Some(default_package_alias(dependency)),
          member_aliases: [],
          kind: @ast.ImportKind::Normal,
          meta: meta,
        }),
        meta: meta,
      })
    }
    for ty_summary in summary.types {
      // 带外部来源的类型项是再导出（`pub using`）：按来源包登记，
      // 与来源类型保持同一，不生成本包自有声明。
      if ty_summary.kind != "类型别名" {
        match api_summary_external_using(ty_summary, current_pkg, meta) {
          Some(item) => {
            items.push(item)
            continue
          }
          None => ()
        }
      }
      match ty_summary.kind {
        "记录" => {
          let fields : Array[@ast.FieldDecl] = []
          for field in ty_summary.fields {
            fields.push(@ast.FieldDecl::{
              name: field.name,
              type_expr: api_summary_type_expr(field.ty, current_pkg, meta),
              is_mut: field.mutable,
              visibility: field.visibility,
              meta: meta,
            })
          }
          items.push(@ast.TopItem::{
            kind: @ast.TopItemKind::Struct(@ast.StructDecl::{
              name: ty_summary.name,
              type_params: api_summary_type_params(ty_summary.type_params, meta),
              fields: fields,
              visibility: ty_summary.visibility,
              derives: ty_summary.derives,
              meta: meta,
            }),
            meta: meta,
          })
        }
        "枚举" | "错误类型" | "不透明错误类型" => {
          let variants : Array[@ast.EnumVariantDecl] = []
          for variant in ty_summary.variants {
            let payload = match variant.payload {
              InterfacePayloadSummary::PayloadUnit => @ast.EnumPayload::Unit
              InterfacePayloadSummary::PayloadTuple(types) => {
                let converted : Array[@ast.TypeExpr] = []
                for ty in types {
                  converted.push(api_summary_type_expr(ty, current_pkg, meta))
                }
                @ast.EnumPayload::Tuple(converted)
              }
              InterfacePayloadSummary::PayloadRecord(fields) => {
                let converted : Array[@ast.FieldDecl] = []
                for field in fields {
                  converted.push(@ast.FieldDecl::{
                    name: field.name,
                    type_expr: api_summary_type_expr(field.ty, current_pkg, meta),
                    is_mut: field.mutable,
                    visibility: field.visibility,
                    meta: meta,
                  })
                }
                @ast.EnumPayload::Record(converted)
              }
            }
            variants.push(@ast.EnumVariantDecl::{
              name: variant.name,
              payload: payload,
              tag: None,
              meta: meta,
            })
          }
          let is_error = ty_summary.kind == "错误类型" ||
            ty_summary.kind == "不透明错误类型"
          let decl = @ast.EnumDecl::{
            name: ty_summary.name,
            type_params: api_summary_type_params(ty_summary.type_params, meta),
            variants: variants,
            visibility: ty_summary.visibility,
            derives: ty_summary.derives,
            is_error: is_error,
            meta: meta,
          }
          if is_error {
            items.push(@ast.TopItem::{
              kind: @ast.TopItemKind::ErrorType(decl),
              meta: meta,
            })
          } else {
            items.push(@ast.TopItem::{
              kind: @ast.TopItemKind::Enum(decl),
              meta: meta,
            })
          }
        }
        "不透明类型" => {
          // 不透明类型仍是本包可见的类型声明：消费包可命名它，但不构造、不取字段；
          // 与声明自身可见性无关，合成节点统一按公开类型登记符号。
          items.push(@ast.TopItem::{
            kind: @ast.TopItemKind::Enum(@ast.EnumDecl::{
              name: ty_summary.name,
              type_params: api_summary_type_params(ty_summary.type_params, meta),
              variants: [],
              visibility: @ast.Visibility::Public,
              derives: [],
              is_error: false,
              meta: meta,
            }),
            meta: meta,
          })
        }
        "类型别名" => {
          let mut external_target : String? = None
          match ty_summary.alias_target {
            Some(@sem.Type::Struct(id)) |
            Some(@sem.Type::StructInst(id, _)) |
            Some(@sem.Type::Enum(id)) |
            Some(@sem.Type::EnumInst(id, _)) |
            Some(@sem.Type::NamedError(id)) |
            Some(@sem.Type::NamedErrorInst(id, _)) =>
              if id.pkg.length() > 0 && id.pkg != current_pkg {
                external_target = Some(id.pkg)
              }
            _ => ()
          }
          match external_target {
            Some(target_pkg) => {
              // 外部类型别名（如 `pub using @builtin {type Iter as Iterator}`）
              // 在目标包里以原名登记，`Using` 声明必须给出目标包里的名称。
              let exported_name = match ty_summary.alias_target {
                Some(@sem.Type::Struct(id)) |
                Some(@sem.Type::StructInst(id, _)) |
                Some(@sem.Type::Enum(id)) |
                Some(@sem.Type::EnumInst(id, _)) |
                Some(@sem.Type::NamedError(id)) |
                Some(@sem.Type::NamedErrorInst(id, _)) => id.display_name
                _ => ty_summary.name
              }
              items.push(@ast.TopItem::{
                kind: @ast.TopItemKind::Using(@ast.UsingDecl::{
                  path: target_pkg,
                  package_alias: Some(
                    @sem.default_package_alias(target_pkg),
                  ),
                  values: [],
                  types: [exported_name],
                  traits: [],
                  visibility: ty_summary.visibility,
                  meta: meta,
                }),
                meta: meta,
              })
            }
            None => {
              // 内建类型名的再导出别名会让别名目标（如 `ArrayView[T]`、`BytesView`）
              // 指回自身而无法解析，这里不生成别名项，直接由内建路径解析。
              let builtin_view = @sem.is_builtin_type_name(ty_summary.name)
              let target = match ty_summary.alias_target {
                Some(ty) => api_summary_type_expr(ty, current_pkg, meta)
                None => @ast.TypeExpr::{ kind: @ast.TypeKind::Unit, meta: meta }
              }
              if !builtin_view {
                items.push(@ast.TopItem::{
                  kind: @ast.TopItemKind::TypeAlias(@ast.TypeAliasDecl::{
                    name: ty_summary.name,
                    type_params: api_summary_type_params(ty_summary.type_params, meta),
                    target: target,
                    visibility: ty_summary.visibility,
                    meta: meta,
                  }),
                  meta: meta,
                })
              }
            }
          }
        }
        "细化类型" => {
          let base = match ty_summary.base_type {
            Some(ty) => api_summary_type_expr(ty, current_pkg, meta)
            None => @ast.TypeExpr::{ kind: @ast.TypeKind::Unit, meta: meta }
          }
          items.push(@ast.TopItem::{
            kind: @ast.TopItemKind::RefinedType(@ast.RefinedTypeDecl::{
              name: ty_summary.name,
              type_params: api_summary_type_params(ty_summary.type_params, meta),
              base_type: base,
              value_name: "值",
              compile_time: false,
              body: api_summary_true_block(meta),
              meta: meta,
            }),
            meta: meta,
          })
        }
        _ => ()
      }
    }
    for trait_summary in summary.traits {
      let methods : Array[@ast.MethodSig] = []
      for method in trait_summary.methods {
        methods.push(@ast.MethodSig::{
          name: method.name,
          type_params: api_summary_type_params(method.type_params, meta),
          params: api_summary_params(
            method.param_types, method.param_labels, method.param_kinds,
            current_pkg, meta,
          ),
          return_type: Some(
            api_summary_type_expr(method.return_type, current_pkg, meta),
          ),
          effect: api_summary_effect(method.error_effects, current_pkg, meta),
          meta: meta,
        })
      }
      items.push(@ast.TopItem::{
        kind: @ast.TopItemKind::Trait(@ast.TraitDecl::{
          name: trait_summary.name,
          type_params: api_summary_type_params(trait_summary.type_params, meta),
          super_traits: [],
          methods: methods,
          visibility: trait_summary.visibility,
          meta: meta,
        }),
        meta: meta,
      })
    }
    for impl_summary in summary.impls {
      let trait_type : @ast.TypeExpr? = match impl_summary.trait_name {
        Some(trait_name) => {
          let args : Array[@ast.TypeExpr] = []
          for arg in impl_summary.trait_arguments {
            args.push(api_summary_type_expr(arg, current_pkg, meta))
          }
          let alias = match impl_summary.trait_package {
            Some(pkg) => Some(default_package_alias(pkg))
            None => None
          }
          Some(@ast.TypeExpr::{
            kind: @ast.TypeKind::Named(trait_name, alias, args),
            meta: meta,
          })
        }
        None => None
      }
      let methods : Array[@ast.FunctionDecl] = []
      for method in impl_summary.methods {
        methods.push(@ast.FunctionDecl::{
          autofill_labels: [],
          name: method.name,
          kind: @ast.FunctionKind::Extern,
          type_params: api_summary_type_params(method.type_params, meta),
          params: api_summary_params(
            method.param_types, method.param_labels, method.param_kinds,
            current_pkg, meta,
          ),
          return_type: Some(
            api_summary_type_expr(method.return_type, current_pkg, meta),
          ),
          body: None,
          visibility: @ast.Visibility::Public,
          is_async: false,
          effect: api_summary_effect(method.error_effects, current_pkg, meta),
          extern_platform: None,
          extern_name: method.extern_name,
          intrinsic: method.intrinsic,
          meta: meta,
        })
      }
      items.push(@ast.TopItem::{
        kind: @ast.TopItemKind::Impl(@ast.ImplDecl::{
          type_params: api_summary_type_params(impl_summary.type_params, meta),
          trait_type: trait_type,
          for_type: api_summary_type_expr(
            impl_summary.for_type, current_pkg, meta,
          ),
          methods: methods,
          meta: meta,
        }),
        meta: meta,
      })
    }
    for function_summary in summary.functions {
      items.push(@ast.TopItem::{
        kind: @ast.TopItemKind::Function(@ast.FunctionDecl::{
          autofill_labels: [],
          name: api_summary_function_name(function_summary),
          kind: @ast.FunctionKind::Extern,
          type_params: api_summary_type_params(
            function_summary.type_params, meta,
          ),
          params: api_summary_params(
            function_summary.param_types, function_summary.param_labels,
            function_summary.param_kinds, current_pkg, meta,
          ),
          return_type: Some(api_summary_type_expr(
            function_summary.return_type, current_pkg, meta,
          )),
          body: None,
          visibility: @ast.Visibility::Public,
          is_async: false,
          effect: api_summary_effect(
            function_summary.error_effects, current_pkg, meta,
          ),
          extern_platform: None,
          extern_name: function_summary.extern_name,
          intrinsic: function_summary.intrinsic,
          meta: meta,
        }),
        meta: meta,
      })
    }
    for value_summary in summary.values {
      items.push(@ast.TopItem::{
        kind: @ast.TopItemKind::VarDecl(@ast.VarDecl::{
          name: value_summary.name,
          pattern: None,
          type_expr: Some(api_summary_type_expr(
            value_summary.ty, current_pkg, meta,
          )),
          value: None,
          is_mut: value_summary.mutable,
          visibility: value_summary.visibility,
          meta: meta,
        }),
        meta: meta,
      })
    }
    let package_node = @ast.PackageNode::{
      name: Some(summary.package_name),
      items: items,
      meta: meta,
    }
    Ok(@ast.ModuleNode::{
      name: Some(summary.module_name),
      packages: [package_node],
      meta: meta,
    })
  } catch {
    SemanticError(diag) => Err([diag])
  }
}
