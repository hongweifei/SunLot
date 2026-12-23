///|
/// 派生 JSON：ToJson 的字段与枚举编码表达式。


///|
/// 判断字段名是否为位置载荷的合成编号。
fn derive_is_index_field_name(name : String) -> Bool {
  let chars = name.to_array()
  if chars.length() == 0 {
    return false
  }
  for ch in chars {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
/// 构造即零表达式。
fn derive_package_ref(package_alias : String, meta : @ast.NodeMeta) -> @ast.Expr {
  derive_expr(@ast.ExprKind::PackageRef(package_alias), meta)
}

///|
/// 构造 Json 类型名表达式。
fn derive_json_type_expr(
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  match package_alias {
    Some(alias) => derive_member(
      derive_package_ref(alias, meta), "Json", meta,
    )
    None => derive_var("Json", meta)
  }
}

///|
/// 构造 Json 命名空间调用。
fn derive_json_call(
  method : String,
  args : Array[@ast.Expr],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_method_call(derive_json_type_expr(package_alias, meta), method, args, meta)
}

///|
/// 构造 Json 文本节点。
fn derive_json_string(
  text : String,
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  derive_json_call("string", [derive_text(text, meta)], package_alias, meta)
}

///|
/// 构造 Json 数组节点。
fn derive_json_array(
  elements : Array[@ast.Expr],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let array_expr : @ast.Expr = {
    kind: @ast.ExprKind::ArrayLiteral({
      elements,
      is_fixed: false,
      meta,
    }),
    meta,
  }
  derive_json_call("array", [array_expr], package_alias, meta)
}

///|
/// 构造 Json 对象节点。
fn derive_json_object(
  entries : Array[(String, @ast.Expr)],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let map_entries : Array[@ast.MapEntry] = []
  for entry in entries {
    map_entries.push({
      key: derive_text(entry.0, meta),
      value: entry.1,
      meta,
    })
  }
  let map_expr : @ast.Expr = {
    kind: @ast.ExprKind::MapLiteral({
      entries: map_entries,
      meta,
    }),
    meta,
  }
  derive_json_call("object", [map_expr], package_alias, meta)
}

///|
/// 构造 ToJson::to_json 调用。
fn derive_to_json_call(
  value : @ast.Expr,
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let callee : @ast.Expr = match package_alias {
    Some(alias) => {
      let trait_ref = derive_member(
        derive_package_ref(alias, meta), "ToJson", meta,
      )
      derive_member(trait_ref, "to_json", meta)
    }
    None => derive_member(derive_var("ToJson", meta), "to_json", meta)
  }
  derive_call(callee, [value], meta)
}

///|
/// 生成 ToJson 实现方法体。
fn derive_to_json_body(
  type_name : String,
  fields : Array[@ast.FieldDecl],
  variants : Array[@ast.EnumVariantDecl],
  package_alias : String?,
  meta : @ast.NodeMeta,
) -> @ast.Expr {
  let _ = type_name
  if variants.length() == 0 {
    let entries : Array[(String, @ast.Expr)] = []
    for field in fields {
      let value = derive_member(derive_self(meta), field.name, meta)
      entries.push((field.name, derive_to_json_call(value, package_alias, meta)))
    }
    return derive_json_object(entries, package_alias, meta)
  }
  let arms : Array[@ast.MatchArm] = []
  for variant in variants {
    match variant.payload {
      @ast.EnumPayload::Unit => {
        arms.push(derive_arm(
          derive_pattern(
            @ast.PatternKind::Constructor(variant.name, None, []), meta,
          ),
          derive_json_string(variant.name, package_alias, meta),
          meta,
        ))
      }
      @ast.EnumPayload::Tuple(types) => {
        let patterns : Array[@ast.Pattern] = []
        let elements : Array[@ast.Expr] = [
          derive_json_string(variant.name, package_alias, meta),
        ]
        for i in 0..<types.length() {
          let bound = "字段" + i.to_string()
          patterns.push(derive_pattern(
            @ast.PatternKind::Var(bound), meta,
          ))
          elements.push(derive_to_json_call(
            derive_var(bound, meta), package_alias, meta,
          ))
        }
        arms.push(derive_arm(
          derive_pattern(
            @ast.PatternKind::Constructor(variant.name, None, patterns), meta,
          ),
          derive_json_array(elements, package_alias, meta),
          meta,
        ))
      }
      @ast.EnumPayload::Record(record_fields) => {
        let field_patterns : Array[@ast.FieldPattern] = []
        let elements : Array[@ast.Expr] = [
          derive_json_string(variant.name, package_alias, meta),
        ]
        let labeled_entries : Array[(String, @ast.Expr)] = []
        for field in record_fields {
          let bound = "字段" + field.name
          field_patterns.push({
            name: field.name,
            pattern: Some(derive_pattern(
              @ast.PatternKind::Var(bound), meta,
            )),
            is_pun: false,
            meta,
          })
          let value = derive_to_json_call(
            derive_var(bound, meta), package_alias, meta,
          )
          if derive_is_index_field_name(field.name) {
            elements.push(value)
          } else {
            labeled_entries.push((field.name, value))
          }
        }
        if labeled_entries.length() > 0 {
          elements.push(derive_json_object(
            labeled_entries, package_alias, meta,
          ))
        }
        arms.push(derive_arm(
          derive_pattern(
            @ast.PatternKind::ConstructorFields(
              variant.name, None, field_patterns,
            ),
            meta,
          ),
          derive_json_array(elements, package_alias, meta),
          meta,
        ))
      }
    }
  }
  derive_match(derive_self(meta), arms, meta)
}
