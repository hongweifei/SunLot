// SunLot 语义层 · 职责：接口摘要 SUNI2 文本编码写出。

///|
/// 接口摘要加载诊断使用的合成节点元信息。
fn api_summary_meta() -> @ast.NodeMeta {
  @ast.meta("<接口摘要>", @ast.SourceLang::SunLot, 1, 1, 1, 1)
}

///|
/// 构造接口摘要格式错误诊断。
fn api_summary_diagnostic(message : String) -> @pub.Diagnostic {
  meta_diagnostic(
    api_summary_meta(), SE_MODULE_ERROR, "接口摘要加载失败：" + message,
  )
}

///|
/// 构造接口摘要格式错误。
fn api_summary_error(message : String) -> SemanticError {
  SemanticError(api_summary_diagnostic(message))
}

///|
/// 写入一个长度前缀记号。
fn api_write_token(builder : StringBuilder, value : String) -> Unit {
  let chars = value.to_array()
  builder.write_string(chars.length().to_string())
  builder.write_char(':')
  builder.write_string(value)
  builder.write_char('\n')
}

///|
/// 写入布尔记号。
fn api_write_bool(builder : StringBuilder, value : Bool) -> Unit {
  api_write_token(builder, if value { "1" } else { "0" })
}

///|
/// 写入可选文本记号。
fn api_write_optional_string(
  builder : StringBuilder,
  value : String?,
) -> Unit {
  match value {
    Some(text) => {
      api_write_token(builder, "1")
      api_write_token(builder, text)
    }
    None => api_write_token(builder, "0")
  }
}

///|
/// 写入可选字符串列表。
fn api_write_optional_strings(
  builder : StringBuilder,
  values : Array[String?],
) -> Unit {
  api_write_token(builder, values.length().to_string())
  for value in values {
    api_write_optional_string(builder, value)
  }
}

///|
/// 写入字符串列表。
fn api_write_strings(builder : StringBuilder, values : Array[String]) -> Unit {
  api_write_token(builder, values.length().to_string())
  for value in values {
    api_write_token(builder, value)
  }
}

///|
/// 写入可见性记号。
fn api_write_visibility(
  builder : StringBuilder,
  visibility : @ast.Visibility,
) -> Unit {
  match visibility {
    @ast.Visibility::Private => api_write_token(builder, "private")
    @ast.Visibility::Public => api_write_token(builder, "public")
    @ast.Visibility::PublicAll => api_write_token(builder, "public_all")
    @ast.Visibility::PublicOpen => api_write_token(builder, "public_open")
  }
}

///|
/// 写入命名类型标识。
fn api_write_named_id(
  builder : StringBuilder,
  id : NamedTypeId,
) -> Unit {
  api_write_token(builder, id.pkg)
  api_write_token(builder, id.name)
  api_write_token(builder, id.display_name)
}

///|
/// 写入类型列表。
fn api_write_types(builder : StringBuilder, types : Array[Type]) -> Unit {
  api_write_token(builder, types.length().to_string())
  for ty in types {
    api_write_type(builder, ty)
  }
}

///|
/// 写入语义类型的规范记号表示。
fn api_write_type(builder : StringBuilder, ty : Type) -> Unit {
  match ty {
    Unit => api_write_token(builder, "Unit")
    Bool => api_write_token(builder, "Bool")
    Int(int_type) => {
      api_write_token(builder, "Int")
      match int_type.signedness {
        IntSignedness::Signed => api_write_token(builder, "Signed")
        IntSignedness::Unsigned => api_write_token(builder, "Unsigned")
      }
      match int_type.width {
        IntWidth::Bits8 => api_write_token(builder, "Bits8")
        IntWidth::Bits16 => api_write_token(builder, "Bits16")
        IntWidth::Bits32 => api_write_token(builder, "Bits32")
        IntWidth::Bits64 => api_write_token(builder, "Bits64")
      }
    }
    Float(width) => {
      api_write_token(builder, "Float")
      match width {
        FloatWidth::Single => api_write_token(builder, "Single")
        FloatWidth::Double => api_write_token(builder, "Double")
      }
    }
    Char => api_write_token(builder, "Char")
    Text => api_write_token(builder, "Text")
    Byte => api_write_token(builder, "Byte")
    Bytes => api_write_token(builder, "Bytes")
    BigInt => api_write_token(builder, "BigInt")
    V128 => api_write_token(builder, "V128")
    Address => api_write_token(builder, "Address")
    Any => api_write_token(builder, "Any")
    Json => api_write_token(builder, "Json")
    Regex => api_write_token(builder, "Regex")
    ErrorType => api_write_token(builder, "ErrorType")
    NamedError(id) => {
      api_write_token(builder, "NamedError")
      api_write_named_id(builder, id)
    }
    NamedErrorInst(id, args) => {
      api_write_token(builder, "NamedErrorInst")
      api_write_named_id(builder, id)
      api_write_types(builder, args)
    }
    Ref(inner) => {
      api_write_token(builder, "Ref")
      api_write_type(builder, inner)
    }
    Array(elem) => {
      api_write_token(builder, "Array")
      api_write_type(builder, elem)
    }
    FixedArray(elem) => {
      api_write_token(builder, "FixedArray")
      api_write_type(builder, elem)
    }
    ArrayView(elem) => {
      api_write_token(builder, "ArrayView")
      api_write_type(builder, elem)
    }
    ArrayViewMut(elem) => {
      api_write_token(builder, "ArrayViewMut")
      api_write_type(builder, elem)
    }
    BytesView => api_write_token(builder, "BytesView")
    StringView => api_write_token(builder, "StringView")
    Map(key, value) => {
      api_write_token(builder, "Map")
      api_write_type(builder, key)
      api_write_type(builder, value)
    }
    Option(inner) => {
      api_write_token(builder, "Option")
      api_write_type(builder, inner)
    }
    Result(ok, err) => {
      api_write_token(builder, "Result")
      api_write_type(builder, ok)
      api_write_type(builder, err)
    }
    Tuple(elements) => {
      api_write_token(builder, "Tuple")
      api_write_types(builder, elements)
    }
    Func(func_type) => {
      api_write_token(builder, "Func")
      api_write_types(builder, func_type.params)
      api_write_type(builder, func_type.ret)
      api_write_types(builder, func_type.errors)
    }
    Struct(id) => {
      api_write_token(builder, "Struct")
      api_write_named_id(builder, id)
    }
    StructInst(id, args) => {
      api_write_token(builder, "StructInst")
      api_write_named_id(builder, id)
      api_write_types(builder, args)
    }
    Enum(id) => {
      api_write_token(builder, "Enum")
      api_write_named_id(builder, id)
    }
    EnumInst(id, args) => {
      api_write_token(builder, "EnumInst")
      api_write_named_id(builder, id)
      api_write_types(builder, args)
    }
    TraitObject(id) => {
      api_write_token(builder, "TraitObject")
      api_write_named_id(builder, id)
    }
    TraitObjectInst(id, args) => {
      api_write_token(builder, "TraitObjectInst")
      api_write_named_id(builder, id)
      api_write_types(builder, args)
    }
    TypeVar(id) => {
      api_write_token(builder, "TypeVar")
      api_write_token(builder, id.to_string())
    }
    GenericParam(name) => {
      api_write_token(builder, "GenericParam")
      api_write_token(builder, name)
    }
    Bottom => api_write_token(builder, "Bottom")
    Range(inner) => {
      api_write_token(builder, "Range")
      api_write_type(builder, inner)
    }
    Refined(id, base) => {
      api_write_token(builder, "Refined")
      api_write_named_id(builder, id)
      api_write_type(builder, base)
    }
  }
}

///|
/// 写入字段摘要。
fn api_write_field_summary(
  builder : StringBuilder,
  field : InterfaceFieldSummary,
) -> Unit {
  api_write_token(builder, field.name)
  api_write_type(builder, field.ty)
  api_write_bool(builder, field.mutable)
  api_write_visibility(builder, field.visibility)
  api_write_token(builder, field.type_text)
}

///|
/// 写入字段摘要列表。
fn api_write_field_summaries(
  builder : StringBuilder,
  fields : Array[InterfaceFieldSummary],
) -> Unit {
  api_write_token(builder, fields.length().to_string())
  for field in fields {
    api_write_field_summary(builder, field)
  }
}

///|
/// 写入构造子摘要。
fn api_write_variant_summary(
  builder : StringBuilder,
  variant : InterfaceVariantSummary,
) -> Unit {
  api_write_token(builder, variant.name)
  api_write_token(builder, variant.symbol_name)
  match variant.payload {
    InterfacePayloadSummary::PayloadUnit => api_write_token(builder, "unit")
    InterfacePayloadSummary::PayloadTuple(types) => {
      api_write_token(builder, "tuple")
      api_write_types(builder, types)
    }
    InterfacePayloadSummary::PayloadRecord(fields) => {
      api_write_token(builder, "record")
      api_write_field_summaries(builder, fields)
    }
  }
  api_write_token(builder, variant.signature)
}

///|
/// 写入类型摘要。
fn api_write_type_summary(
  builder : StringBuilder,
  item : InterfaceTypeSummary,
) -> Unit {
  api_write_token(builder, item.name)
  api_write_token(builder, item.symbol_name)
  api_write_token(builder, item.kind)
  api_write_strings(builder, item.type_params)
  api_write_strings(builder, item.derives)
  api_write_visibility(builder, item.visibility)
  api_write_field_summaries(builder, item.fields)
  api_write_token(builder, item.variants.length().to_string())
  for variant in item.variants {
    api_write_variant_summary(builder, variant)
  }
  match item.base_type {
    Some(ty) => {
      api_write_token(builder, "1")
      api_write_type(builder, ty)
    }
    None => api_write_token(builder, "0")
  }
  match item.alias_target {
    Some(ty) => {
      api_write_token(builder, "1")
      api_write_type(builder, ty)
    }
    None => api_write_token(builder, "0")
  }
  api_write_token(builder, item.signature)
}

///|
/// 写入外部符号名；库名与符号名各占一个记号。
fn api_write_extern_name(
  builder : StringBuilder,
  value : @ast.ExternName?,
) -> Unit {
  match value {
    Some(name) => {
      api_write_token(builder, "1")
      api_write_token(builder, name.library)
      api_write_token(builder, name.symbol)
    }
    None => api_write_token(builder, "0")
  }
}

///|
/// 写入方法摘要。
fn api_write_method_summary(
  builder : StringBuilder,
  method : InterfaceMethodSummary,
) -> Unit {
  api_write_token(builder, method.name)
  api_write_strings(builder, method.type_params)
  api_write_types(builder, method.param_types)
  api_write_optional_strings(builder, method.param_labels)
  api_write_strings(builder, method.param_kinds)
  api_write_type(builder, method.return_type)
  api_write_types(builder, method.error_effects)
  api_write_token(builder, method.signature)
  api_write_optional_string(builder, method.intrinsic)
  api_write_extern_name(builder, method.extern_name)
}

///|
/// 写入函数摘要。
fn api_write_function_summary(
  builder : StringBuilder,
  item : InterfaceFunctionSummary,
) -> Unit {
  api_write_token(builder, item.name)
  api_write_token(builder, item.symbol_name)
  api_write_strings(builder, item.type_params)
  api_write_types(builder, item.param_types)
  api_write_optional_strings(builder, item.param_labels)
  api_write_strings(builder, item.param_kinds)
  api_write_type(builder, item.return_type)
  api_write_types(builder, item.error_effects)
  api_write_token(builder, item.signature)
  api_write_optional_string(builder, item.intrinsic)
  api_write_extern_name(builder, item.extern_name)
}

///|
/// 序列化接口摘要为 `.suni` 文本。
pub fn interface_summary_to_text(summary : InterfaceSummary) -> String {
  let builder = StringBuilder()
  api_write_token(builder, "SUNI2")
  api_write_token(builder, summary.module_name)
  api_write_token(builder, summary.package_name)
  api_write_token(builder, summary.package_path)
  api_write_token(builder, summary.interface_version)
  api_write_token(builder, summary.digest)
  api_write_strings(builder, summary.dependencies)
  api_write_token(builder, summary.functions.length().to_string())
  for item in summary.functions {
    api_write_function_summary(builder, item)
  }
  api_write_token(builder, summary.values.length().to_string())
  for item in summary.values {
    api_write_token(builder, item.name)
    api_write_token(builder, item.symbol_name)
    api_write_token(builder, item.kind)
    api_write_type(builder, item.ty)
    api_write_bool(builder, item.mutable)
    api_write_visibility(builder, item.visibility)
    api_write_token(builder, item.signature)
  }
  api_write_token(builder, summary.types.length().to_string())
  for item in summary.types {
    api_write_type_summary(builder, item)
  }
  api_write_token(builder, summary.error_types.length().to_string())
  for item in summary.error_types {
    api_write_type_summary(builder, item)
  }
  api_write_token(builder, summary.traits.length().to_string())
  for item in summary.traits {
    api_write_token(builder, item.name)
    api_write_token(builder, item.symbol_name)
    api_write_strings(builder, item.type_params)
    api_write_token(builder, item.methods.length().to_string())
    for method in item.methods {
      api_write_method_summary(builder, method)
    }
    api_write_visibility(builder, item.visibility)
    api_write_token(builder, item.signature)
  }
  api_write_token(builder, summary.impls.length().to_string())
  for item in summary.impls {
    api_write_optional_string(builder, item.trait_name)
    api_write_optional_string(builder, item.trait_package)
    api_write_strings(builder, item.type_params)
    api_write_types(builder, item.trait_arguments)
    api_write_type(builder, item.for_type)
    api_write_token(builder, item.methods.length().to_string())
    for method in item.methods {
      api_write_method_summary(builder, method)
    }
    api_write_token(builder, item.signature)
  }
  builder.to_string()
}
