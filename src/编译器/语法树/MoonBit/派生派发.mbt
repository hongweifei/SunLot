///|
/// 派生派发：按派生属性生成单个实现并汇总声明派生结果。


///|
/// 生成单个派生属性的实现声明。
fn derive_one(
  type_name : String,
  type_params : Array[@ast.TypeParam],
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
  derive_name : String,
  meta : @ast.NodeMeta,
) -> @ast.TopItem raise @pub.CompileError {
  let raw_derive_name = derive_name
  let mut derive_package : String? = None
  let mut derive_name = raw_derive_name
  let raw_chars = raw_derive_name.to_array()
  let mut cut = -1
  let mut i = 0
  while i + 1 < raw_chars.length() {
    if raw_chars[i] == ':' && raw_chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut >= 0 {
    derive_package = Some(String::from_array(raw_chars[0:cut]))
    derive_name = String::from_array(raw_chars[(cut + 2):raw_chars.length()])
  }
  let methods : Array[@ast.FunctionDecl] = []
  let string_ty = derive_named_type("String", meta)
  let bool_ty = derive_named_type("Bool", meta)
  let int_ty = derive_named_type("Int32", meta)
  match derive_name {
    "Show" => {
      let body = if variants.length() > 0 {
        let arms : Array[@ast.MatchArm] = []
        for variant in variants {
          let (pattern, bindings) = derive_variant_pattern(variant, "", meta)
          arms.push(derive_arm(
            pattern, derive_variant_show(variant, bindings, meta), meta,
          ))
        }
        derive_match(derive_self(meta), arms, meta)
      } else {
        derive_interp(
          derive_struct_show_parts(type_name, fields, meta), meta,
        )
      }
      methods.push(derive_method(
        "to_string", derive_self_params(false, meta), string_ty, body, meta,
      ))
    }
    "Debug" => {
      // Repr 属于 Debug 特质所在包；派生实现必须使用派生命中携带的包别名。
      let repr_ty = derive_type(
        @ast.TypeKind::Named("Repr", derive_package, []), meta,
      )
      methods.push({
        name: "to_repr",
        kind: @ast.FunctionKind::Extern,
        type_params: [],
        params: derive_self_params(false, meta),
        return_type: Some(repr_ty),
        body: None,
        visibility: @ast.Visibility::Public,
        is_async: false,
        effect: None,
        extern_platform: None,
        extern_name: Some({ library: "", symbol: "%derive.debug" }),
        intrinsic: None,
        autofill_labels: [],
        meta,
      })
    }
    "Eq" => {
      let body = if variants.length() > 0 {
        derive_enum_equal(variants, meta)
      } else {
        let mut condition = derive_bool(true, meta)
        for field in fields {
          condition = derive_binary(
            @ast.BinaryOp::And,
            condition,
            derive_field_equal(field.name, field.type_expr, meta),
            meta,
          )
        }
        condition
      }
      methods.push(derive_method(
        "equal", derive_self_params(true, meta), bool_ty, body, meta,
      ))
    }
    "Compare" => {
      let body = if variants.length() > 0 {
        derive_enum_compare(variants, meta)
      } else {
        let mut rest = derive_int(0, meta)
        for k in 0..<fields.length() {
          let i = fields.length() - 1 - k
          rest = derive_field_compare(
            fields[i].name, fields[i].type_expr, rest, meta,
          )
        }
        rest
      }
      methods.push(derive_method(
        "compare", derive_self_params(true, meta), int_ty, body, meta,
      ))
    }
    "Hash" => {
      let body = if variants.length() > 0 {
        let arms : Array[@ast.MatchArm] = []
        for index in 0..<variants.length() {
          let variant = variants[index]
          let (pattern, bindings) = derive_variant_pattern(variant, "", meta)
          let mut hashed = derive_int(index, meta)
          for binding in bindings {
            hashed = derive_binary(
              @ast.BinaryOp::Add,
              derive_binary(
                @ast.BinaryOp::Mul, hashed, derive_int(31, meta), meta,
              ),
              derive_method_call(binding.0, "hash", [], meta),
              meta,
            )
          }
          arms.push(derive_arm(pattern, hashed, meta))
        }
        derive_match(derive_self(meta), arms, meta)
      } else {
        let mut hashed = derive_int(0, meta)
        for field in fields {
          hashed = derive_field_hash(field.name, hashed, meta)
        }
        hashed
      }
      methods.push(derive_method(
        "hash", derive_self_params(false, meta), int_ty, body, meta,
      ))
    }
    "ToJson" => {
      let json_ty = derive_type(
        @ast.TypeKind::Named("Json", derive_package, []), meta,
      )
      let body = derive_to_json_body(
        type_name, fields, variants, derive_package, meta,
      )
      methods.push(derive_method(
        "to_json", derive_self_params(false, meta), json_ty, body, meta,
      ))
    }
    "Default" => {
      if variants.length() > 0 {
        let mut chosen : @ast.EnumVariantDecl? = None
        for variant in variants {
          match variant.payload {
            @ast.EnumPayload::Unit => if chosen is None {
              chosen = Some(variant)
            }
            _ => ()
          }
        }
        match chosen {
          Some(variant) => {
            let callee = derive_var(variant.name, meta)
            let body = derive_call(callee, [], meta)
            methods.push(derive_method(
              "default", [], derive_type(@ast.TypeKind::SelfType, meta), body, meta,
            ))
          }
          None => @pub.raise_error_in_source(
            meta.file, "", meta.span.start, "SE2017",
            "派生 Default 要求枚举存在无载荷构造子。",
          )
        }
      } else {
        let body = derive_struct_default(type_name, fields, meta)
        methods.push(derive_method(
          "default", [], derive_type(@ast.TypeKind::SelfType, meta), body, meta,
        ))
      }
    }
    other => @pub.raise_error_in_source(
      meta.file, "", meta.span.start, "SE2017",
      "不支持的派生属性“" + other + "”。",
    )
  }
  let constraint_name = match derive_name {
    "Show" => Some("Show")
    "Debug" => Some("Debug")
    "Eq" => Some("Eq")
    "Compare" => Some("Compare")
    "Hash" => Some("Hash")
    "Default" => Some("Default")
    "ToJson" => Some("ToJson")
    _ => None
  }
  let constrained_params : Array[@ast.TypeParam] = []
  for param in type_params {
    let constraints : Array[@ast.TypeExpr] = []
    for existing in param.constraints {
      constraints.push(existing)
    }
    let mut used = false
    for field in fields {
      if derive_type_uses_param(field.type_expr, param.name) {
        used = true
      }
    }
    for variant in variants {
      match variant.payload {
        @ast.EnumPayload::Unit => ()
        @ast.EnumPayload::Tuple(types) => for item in types {
          if derive_type_uses_param(item, param.name) {
            used = true
          }
        }
        @ast.EnumPayload::Record(record_fields) => for field in record_fields {
          if derive_type_uses_param(field.type_expr, param.name) {
            used = true
          }
        }
      }
    }
    match constraint_name {
      Some(trait_name) => if used {
        let constraint_alias : String? = if derive_name == "ToJson" {
          derive_package
        } else {
          None
        }
        constraints.push(derive_type(
          @ast.TypeKind::Named(trait_name, constraint_alias, []), meta,
        ))
      }
      None => ()
    }
    constrained_params.push({
      name: param.name,
      constraints: constraints,
      meta: param.meta,
    })
  }
  let self_args : Array[@ast.TypeExpr] = []
  for param in type_params {
    self_args.push(derive_type(
      @ast.TypeKind::Named(param.name, None, []), meta,
    ))
  }
  let for_type = derive_type(
    @ast.TypeKind::Named(type_name, None, self_args), meta,
  )
  let trait_type : @ast.TypeExpr? = match derive_name {
    "ToJson" => Some(derive_type(
      @ast.TypeKind::Named("ToJson", derive_package, []), meta,
    ))
    "Debug" => Some(derive_named_type("Debug", meta))
    _ => None
  }
  let impl_decl : @ast.ImplDecl = {
    type_params: constrained_params,
    trait_type,
    for_type,
    methods,
    meta,
  }
  @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(impl_decl),
    meta,
  }
}


///|
/// 为声明生成全部派生实现。
fn derive_items_for_decl(
  type_name : String,
  type_params : Array[@ast.TypeParam],
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
  derives : Array[String],
  meta : @ast.NodeMeta,
) -> Array[@ast.TopItem] raise @pub.CompileError {
  let result : Array[@ast.TopItem] = []
  for derive_name in derives {
    result.push(derive_one(
      type_name, type_params, fields, variants, derive_name, meta,
    ))
  }
  result
}
