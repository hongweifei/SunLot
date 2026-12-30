// SunLot 语义层 · 职责：公开接口符号判定、类型公开性检查、摘要规范文本与摘要哈希。

///|
/// 按声明名称稳定排序字符串数组。
pub fn api_sort_strings(values : Array[String]) -> Unit {
  for i in 1..<values.length() {
    let current = values[i]
    let mut j = i
    while j > 0 && values[j - 1] > current {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
  }
}

///|
/// 判断可见性是否属于公开接口。
pub fn api_is_public(visibility : @ast.Visibility) -> Bool {
  match visibility {
    @ast.Visibility::Private => false
    _ => true
  }
}

///|
/// 取得符号的最终可见性。
pub fn api_symbol_visibility(
  table : SymbolTable,
  pkg : String,
  mapped_name : String,
) -> @ast.Visibility {
  // 与类型同名的关联函数（如 `Array::Array`）可能不占用作用域符号表，
  // 此时按公开处理，避免整包摘要构建因缺符号而中止。
  match table.package_scope(pkg) {
    Some(scope) => match scope.symbols.get(mapped_name) {
      Some(symbol) => symbol.visibility
      None => @ast.Visibility::Public
    }
    None => @ast.Visibility::Public
  }
}

///|
/// 构造函数或方法的规范签名文本。
pub fn api_func_signature_text(
  name : String,
  type_params : Array[String],
  param_types : Array[Type],
  return_type : Type,
  error_effects : Array[Type],
) -> String {
  let mut text = name
  if type_params.length() > 0 {
    text = text + "<" + join_text(type_params, ", ") + ">"
  }
  let param_texts : Array[String] = []
  for param in param_types {
    param_texts.push(type_text(param))
  }
  text = text + "(" + join_text(param_texts, ", ") + ") -> " +
    type_text(return_type)
  if error_effects.length() > 0 {
    let error_texts : Array[String] = []
    for error_ty in error_effects {
      error_texts.push(type_text(error_ty))
    }
    text = text + " 可能失败于 " + join_text(error_texts, "、")
  }
  text
}

///|
/// 构造方法摘要。
///|
/// 参数传入方式在接口摘要中的稳定文本。
pub fn api_param_kind_text(kind : @ast.ParamKind) -> String {
  match kind {
    @ast.ParamKind::Positional => "positional"
    @ast.ParamKind::Labelled => "labelled"
    @ast.ParamKind::Default => "default"
    @ast.ParamKind::Optional => "optional"
  }
}

///|
/// 从接口摘要文本还原参数传入方式。
pub fn api_param_kind_from_text(text : String) -> @ast.ParamKind? {
  match text {
    "positional" => Some(@ast.ParamKind::Positional)
    "labelled" => Some(@ast.ParamKind::Labelled)
    "default" => Some(@ast.ParamKind::Default)
    "optional" => Some(@ast.ParamKind::Optional)
    _ => None
  }
}

///|
/// 构造带调用布局的方法摘要。
pub fn api_method_summary(
  name : String,
  type_params : Array[String],
  func_type : FuncType,
  param_labels : Array[String?],
  param_kinds : Array[String],
  intrinsic : String?,
  extern_name : @ast.ExternName?,
) -> InterfaceMethodSummary {
  {
    name: name,
    type_params: type_params,
    param_types: func_type.params,
    param_labels: param_labels,
    param_kinds: param_kinds,
    return_type: func_type.ret,
    error_effects: func_type.errors,
    signature: api_func_signature_text(
      name, type_params, func_type.params, func_type.ret, func_type.errors,
    ),
    intrinsic: intrinsic,
    extern_name: extern_name,
  }
}

///|
/// 构造公开字段摘要。
pub fn api_public_fields(fields : Array[FieldInfo]) -> Array[InterfaceFieldSummary] {
  let result : Array[InterfaceFieldSummary] = []
  for field in fields {
    if api_is_public(field.visibility) {
      result.push({
        name: field.name,
        ty: field.ty,
        mutable: field.mutable,
        visibility: field.visibility,
        type_text: type_text(field.ty),
      })
    }
  }
  result
}

///|
/// 构造公开枚举载荷摘要。
pub fn api_variant_summary(variant : VariantInfo) -> InterfaceVariantSummary {
  let payload = match variant.payload {
    UnitPayload => {
      InterfacePayloadSummary::PayloadUnit
    }
    TuplePayload(types) => {
      InterfacePayloadSummary::PayloadTuple(types)
    }
    RecordPayload(fields) => {
      // 枚举载荷字段属于构造子签名的一部分，位置字段名（"0"、"1"）
      // 也必须随接口摘要导出，否则消费包无法匹配这些字段。
      let summaries : Array[InterfaceFieldSummary] = []
      for field in fields {
        summaries.push({
          name: field.name,
          ty: field.ty,
          mutable: field.mutable,
          visibility: field.visibility,
          type_text: type_text(field.ty),
        })
      }
      InterfacePayloadSummary::PayloadRecord(summaries)
    }
  }
  let payload_text = match payload {
    InterfacePayloadSummary::PayloadUnit => ""
    InterfacePayloadSummary::PayloadTuple(types) => {
      let texts : Array[String] = []
      for ty in types {
        texts.push(type_text(ty))
      }
      "(" + join_text(texts, ", ") + ")"
    }
    InterfacePayloadSummary::PayloadRecord(fields) => {
      let texts : Array[String] = []
      for field in fields {
        texts.push(field.name + ": " + field.type_text)
      }
      "{ " + join_text(texts, ", ") + " }"
    }
  }
  {
    name: variant.display_name,
    symbol_name: variant.name,
    payload: payload,
    signature: variant.display_name + payload_text,
  }
}

///|
/// 计算稳定接口摘要哈希，采用 64 位 FNV-1a 字符串哈希。
pub fn api_stable_digest(text : String) -> String {
  let mut hash : UInt64 = 14695981039346656037UL
  for ch in text.to_array() {
    hash = (hash ^ ch.to_uint().to_uint64()) * 1099511628211UL
  }
  "fnv1a64-" + hash.to_string()
}

///|
/// 判断细化类型的基础类型是否为公开可见类型。
pub fn api_type_is_public(
  table : SymbolTable,
  current_pkg : String,
  ty : Type,
  visiting : Map[String, Bool],
) -> Bool {
  let named_id : NamedTypeId? = match ty {
    Struct(id) | StructInst(id, _) | Enum(id) | EnumInst(id, _) |
    NamedError(id) | NamedErrorInst(id, _) | TraitObject(id) |
    TraitObjectInst(id, _) | Refined(id, _) => Some(id)
    _ => None
  }
  match named_id {
    Some(id) => {
      if id.pkg != current_pkg {
        return true
      }
      match visiting.get(id.key()) {
        Some(_) => true
        None => {
          visiting[id.key()] = true
          match table.package_scope(id.pkg) {
            Some(scope) => match scope.symbols.get(id.name) {
              Some(symbol) => api_is_public(symbol.visibility)
              None => false
            }
            None => false
          }
        }
      }
    }
    None => match ty {
      Array(inner) | FixedArray(inner) | Option(inner) | Ref(inner) |
      Range(inner) => api_type_is_public(table, current_pkg, inner, visiting)
      Map(key, value) => api_type_is_public(table, current_pkg, key, visiting) &&
        api_type_is_public(table, current_pkg, value, visiting)
      Result(ok, err) => api_type_is_public(table, current_pkg, ok, visiting) &&
        api_type_is_public(table, current_pkg, err, visiting)
      Tuple(items) => {
        let mut ok = true
        for item in items {
          if !api_type_is_public(table, current_pkg, item, visiting) {
            ok = false
          }
        }
        ok
      }
      Func(func_type) => {
        let mut ok = api_type_is_public(
          table, current_pkg, func_type.ret, visiting,
        )
        for param in func_type.params {
          if !api_type_is_public(table, current_pkg, param, visiting) {
            ok = false
          }
        }
        for error_ty in func_type.errors {
          if !api_type_is_public(table, current_pkg, error_ty, visiting) {
            ok = false
          }
        }
        ok
      }
      _ => true
    }
  }
}

///|
/// 拼接接口摘要规范文本，作为稳定摘要哈希的输入。
pub fn api_summary_canonical(
  module_name : String,
  package_name : String,
  package_path : String,
  interface_version : String,
  dependencies : Array[String],
  functions : Array[InterfaceFunctionSummary],
  values : Array[InterfaceValueSummary],
  types : Array[InterfaceTypeSummary],
  error_types : Array[InterfaceTypeSummary],
  traits : Array[InterfaceTraitSummary],
  impls : Array[InterfaceImplSummary],
) -> String {
  let mut text = "version=" + interface_version + "\nmodule=" + module_name +
    "\npackage=" + package_name + "\npath=" + package_path + "\ndeps=" +
    join_text(dependencies, ",") + "\n"
  for fn_summary in functions {
    text = text + "fn:" + fn_summary.symbol_name + ":" + fn_summary.signature + "\n"
  }
  for value in values {
    text = text + "val:" + value.symbol_name + ":" + value.kind + ":" +
      value.signature + "\n"
  }
  for ty in types {
    text = text + "type:" + ty.symbol_name + ":" + ty.kind + ":" +
      ty.signature + "\n"
  }
  for ty in error_types {
    text = text + "error:" + ty.symbol_name + ":" + ty.signature + "\n"
  }
  for trait_summary in traits {
    text = text + "trait:" + trait_summary.symbol_name + ":" +
      trait_summary.signature + "\n"
    for method in trait_summary.methods {
      text = text + "method:" + method.name + ":" + method.signature + "\n"
    }
  }
  for impl_summary in impls {
    text = text + "impl:" + impl_summary.signature + "\n"
  }
  text
}

///|
/// 构建当前包依赖列表。
pub fn api_package_dependencies(
  table : SymbolTable,
  full_pkg : String,
) -> Array[String] {
  let result : Array[String] = []
  match table.package_scope(full_pkg) {
    Some(scope) => {
      for alias in scope.imports.keys() {
        match scope.imports.get(alias) {
          Some(target) => {
            let mut exists = false
            for existing in result {
              if existing == target {
                exists = true
              }
            }
            if !exists {
              result.push(target)
            }
          }
          None => ()
        }
      }
    }
    None => ()
  }
  api_sort_strings(result)
  result
}
