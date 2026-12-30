// 编译缓存 · 职责：语义分析产物的编解码。
//
// 语法树不写入缓存：它是源码的纯函数，命中时由调用方重新解析后补回，
// 因此缓存只保存语义分析结果。已检查节点的表达式、语句与块字段是只写字段
// （编译管线不读取），同样不写入缓存。

///|
/// 写入可见性。
pub fn encode_visibility(encoder : Encoder, value : @ast.Visibility) -> Unit {
  let tag = match value {
    @ast.Visibility::Private => 0
    @ast.Visibility::Public => 1
    @ast.Visibility::PublicAll => 2
    @ast.Visibility::PublicOpen => 3
  }
  encoder.byte(tag)
}

///|
/// 读取可见性。
pub fn decode_visibility(decoder : Decoder) -> @ast.Visibility {
  match decoder.byte() {
    0 => @ast.Visibility::Private
    1 => @ast.Visibility::Public
    2 => @ast.Visibility::PublicAll
    _ => @ast.Visibility::PublicOpen
  }
}

///|
/// 写入来源语言。
pub fn encode_source_lang(encoder : Encoder, value : @ast.SourceLang) -> Unit {
  match value {
    @ast.SourceLang::SunLot => encoder.byte(0)
    @ast.SourceLang::MoonBit => encoder.byte(1)
  }
}

///|
/// 读取来源语言。
pub fn decode_source_lang(decoder : Decoder) -> @ast.SourceLang {
  if decoder.byte() == 0 {
    @ast.SourceLang::SunLot
  } else {
    @ast.SourceLang::MoonBit
  }
}

///|
/// 写入源位置。
pub fn encode_source_pos(encoder : Encoder, value : @pub.SourcePos) -> Unit {
  encoder.int(value.line)
  encoder.int(value.column)
}

///|
/// 读取源位置。
pub fn decode_source_pos(decoder : Decoder) -> @pub.SourcePos {
  { line: decoder.int(), column: decoder.int() }
}

///|
/// 写入源位置区段。
pub fn encode_span(encoder : Encoder, value : @pub.Span) -> Unit {
  encode_source_pos(encoder, value.start)
  encode_source_pos(encoder, value.end)
}

///|
/// 读取源位置区段。
pub fn decode_span(decoder : Decoder) -> @pub.Span {
  { start: decode_source_pos(decoder), end: decode_source_pos(decoder) }
}

///|
/// 写入节点元信息。
pub fn encode_meta(encoder : Encoder, value : @ast.NodeMeta) -> Unit {
  encoder.string(value.file)
  encode_span(encoder, value.span)
  encode_source_lang(encoder, value.lang)
}

///|
/// 读取节点元信息。
pub fn decode_meta(decoder : Decoder) -> @ast.NodeMeta {
  {
    file: decoder.string(),
    span: decode_span(decoder),
    lang: decode_source_lang(decoder),
  }
}

///|
/// 写入诊断严重程度。
pub fn encode_severity(encoder : Encoder, value : @pub.Severity) -> Unit {
  let tag = match value {
    @pub.Severity::Error => 0
    @pub.Severity::Warning => 1
    @pub.Severity::Hint => 2
  }
  encoder.byte(tag)
}

///|
/// 读取诊断严重程度。
pub fn decode_severity(decoder : Decoder) -> @pub.Severity {
  match decoder.byte() {
    0 => @pub.Severity::Error
    1 => @pub.Severity::Warning
    _ => @pub.Severity::Hint
  }
}

///|
/// 写入诊断阶段。
pub fn encode_stage(encoder : Encoder, value : @pub.Stage) -> Unit {
  let tag = match value {
    @pub.Stage::Lexical => 0
    @pub.Stage::Syntax => 1
    @pub.Stage::Name => 2
    @pub.Stage::Type => 3
    @pub.Stage::Module => 4
    @pub.Stage::Io => 5
    @pub.Stage::Internal => 6
    @pub.Stage::Runtime => 7
  }
  encoder.byte(tag)
}

///|
/// 读取诊断阶段。
pub fn decode_stage(decoder : Decoder) -> @pub.Stage {
  match decoder.byte() {
    0 => @pub.Stage::Lexical
    1 => @pub.Stage::Syntax
    2 => @pub.Stage::Name
    3 => @pub.Stage::Type
    4 => @pub.Stage::Module
    5 => @pub.Stage::Io
    6 => @pub.Stage::Internal
    _ => @pub.Stage::Runtime
  }
}

///|
/// 写入诊断备注。
pub fn encode_diagnostic_note(encoder : Encoder, value : @pub.DiagnosticNote) -> Unit {
  encoder.string(value.file)
  encode_span(encoder, value.span)
  encoder.string(value.message)
}

///|
/// 读取诊断备注。
pub fn decode_diagnostic_note(decoder : Decoder) -> @pub.DiagnosticNote {
  {
    file: decoder.string(),
    span: decode_span(decoder),
    message: decoder.string(),
  }
}

///|
/// 写入诊断。
pub fn encode_diagnostic(encoder : Encoder, value : @pub.Diagnostic) -> Unit {
  encoder.string(value.file)
  encode_source_pos(encoder, value.pos)
  encode_source_pos(encoder, value.end_pos)
  encoder.string(value.code)
  encoder.string(value.message)
  encoder.string(value.source_line)
  encode_severity(encoder, value.severity)
  encode_stage(encoder, value.stage)
  encoder.array(value.notes, encode_diagnostic_note)
}

///|
/// 读取诊断。
pub fn decode_diagnostic(decoder : Decoder) -> @pub.Diagnostic {
  {
    file: decoder.string(),
    pos: decode_source_pos(decoder),
    end_pos: decode_source_pos(decoder),
    code: decoder.string(),
    message: decoder.string(),
    source_line: decoder.string(),
    severity: decode_severity(decoder),
    stage: decode_stage(decoder),
    notes: decoder.array(decode_diagnostic_note),
  }
}

///|
/// 写入整数符号性。
pub fn encode_int_signedness(encoder : Encoder, value : @sem.IntSignedness) -> Unit {
  match value {
    @sem.IntSignedness::Signed => encoder.byte(0)
    @sem.IntSignedness::Unsigned => encoder.byte(1)
  }
}

///|
/// 读取整数符号性。
pub fn decode_int_signedness(decoder : Decoder) -> @sem.IntSignedness {
  if decoder.byte() == 0 {
    @sem.IntSignedness::Signed
  } else {
    @sem.IntSignedness::Unsigned
  }
}

///|
/// 写入整数位宽。
pub fn encode_int_width(encoder : Encoder, value : @sem.IntWidth) -> Unit {
  let tag = match value {
    @sem.IntWidth::Bits8 => 0
    @sem.IntWidth::Bits16 => 1
    @sem.IntWidth::Bits32 => 2
    @sem.IntWidth::Bits64 => 3
  }
  encoder.byte(tag)
}

///|
/// 读取整数位宽。
pub fn decode_int_width(decoder : Decoder) -> @sem.IntWidth {
  match decoder.byte() {
    0 => @sem.IntWidth::Bits8
    1 => @sem.IntWidth::Bits16
    2 => @sem.IntWidth::Bits32
    _ => @sem.IntWidth::Bits64
  }
}

///|
/// 写入浮点位宽。
pub fn encode_float_width(encoder : Encoder, value : @sem.FloatWidth) -> Unit {
  match value {
    @sem.FloatWidth::Single => encoder.byte(0)
    @sem.FloatWidth::Double => encoder.byte(1)
  }
}

///|
/// 读取浮点位宽。
pub fn decode_float_width(decoder : Decoder) -> @sem.FloatWidth {
  if decoder.byte() == 0 {
    @sem.FloatWidth::Single
  } else {
    @sem.FloatWidth::Double
  }
}

///|
/// 写入整数类型。
pub fn encode_int_type(encoder : Encoder, value : @sem.IntType) -> Unit {
  encode_int_signedness(encoder, value.signedness)
  encode_int_width(encoder, value.width)
}

///|
/// 读取整数类型。
pub fn decode_int_type(decoder : Decoder) -> @sem.IntType {
  {
    signedness: decode_int_signedness(decoder),
    width: decode_int_width(decoder),
  }
}

///|
/// 写入命名类型标识。
pub fn encode_named_type_id(encoder : Encoder, value : @sem.NamedTypeId) -> Unit {
  encoder.string(value.pkg)
  encoder.string(value.name)
  encoder.string(value.display_name)
}

///|
/// 读取命名类型标识。
pub fn decode_named_type_id(decoder : Decoder) -> @sem.NamedTypeId {
  {
    pkg: decoder.string(),
    name: decoder.string(),
    display_name: decoder.string(),
  }
}

///|
/// 写入语义类型。
pub fn encode_type(encoder : Encoder, value : @sem.Type) -> Unit {
  match value {
    @sem.Type::Unit => encoder.byte(0)
    @sem.Type::Bool => encoder.byte(1)
    @sem.Type::Int(inner) => {
      encoder.byte(2)
      encode_int_type(encoder, inner)
    }
    @sem.Type::Float(inner) => {
      encoder.byte(3)
      encode_float_width(encoder, inner)
    }
    @sem.Type::Char => encoder.byte(4)
    @sem.Type::Text => encoder.byte(5)
    @sem.Type::Byte => encoder.byte(6)
    @sem.Type::Bytes => encoder.byte(7)
    @sem.Type::BigInt => encoder.byte(8)
    @sem.Type::V128 => encoder.byte(9)
    @sem.Type::Address => encoder.byte(10)
    @sem.Type::Any => encoder.byte(11)
    @sem.Type::Json => encoder.byte(12)
    @sem.Type::Regex => encoder.byte(13)
    @sem.Type::ErrorType => encoder.byte(14)
    @sem.Type::NamedError(id) => {
      encoder.byte(15)
      encode_named_type_id(encoder, id)
    }
    @sem.Type::Ref(inner) => {
      encoder.byte(16)
      encode_type(encoder, inner)
    }
    @sem.Type::Array(inner) => {
      encoder.byte(17)
      encode_type(encoder, inner)
    }
    @sem.Type::FixedArray(inner) => {
      encoder.byte(18)
      encode_type(encoder, inner)
    }
    @sem.Type::ArrayView(inner) => {
      encoder.byte(19)
      encode_type(encoder, inner)
    }
    @sem.Type::ArrayViewMut(inner) => {
      encoder.byte(20)
      encode_type(encoder, inner)
    }
    @sem.Type::BytesView => encoder.byte(21)
    @sem.Type::StringView => encoder.byte(22)
    @sem.Type::Map(key, value_ty) => {
      encoder.byte(23)
      encode_type(encoder, key)
      encode_type(encoder, value_ty)
    }
    @sem.Type::Option(inner) => {
      encoder.byte(24)
      encode_type(encoder, inner)
    }
    @sem.Type::Result(ok, err) => {
      encoder.byte(25)
      encode_type(encoder, ok)
      encode_type(encoder, err)
    }
    @sem.Type::Tuple(items) => {
      encoder.byte(26)
      encoder.array(items, encode_type)
    }
    @sem.Type::Func(func_type) => {
      encoder.byte(27)
      encode_func_type(encoder, func_type)
    }
    @sem.Type::Struct(id) => {
      encoder.byte(28)
      encode_named_type_id(encoder, id)
    }
    @sem.Type::StructInst(id, args) => {
      encoder.byte(29)
      encode_named_type_id(encoder, id)
      encoder.array(args, encode_type)
    }
    @sem.Type::Enum(id) => {
      encoder.byte(30)
      encode_named_type_id(encoder, id)
    }
    @sem.Type::EnumInst(id, args) => {
      encoder.byte(31)
      encode_named_type_id(encoder, id)
      encoder.array(args, encode_type)
    }
    @sem.Type::TraitObject(id) => {
      encoder.byte(32)
      encode_named_type_id(encoder, id)
    }
    @sem.Type::TraitObjectInst(id, args) => {
      encoder.byte(33)
      encode_named_type_id(encoder, id)
      encoder.array(args, encode_type)
    }
    @sem.Type::NamedErrorInst(id, args) => {
      encoder.byte(34)
      encode_named_type_id(encoder, id)
      encoder.array(args, encode_type)
    }
    @sem.Type::TypeVar(index) => {
      encoder.byte(35)
      encoder.int(index)
    }
    @sem.Type::GenericParam(name) => {
      encoder.byte(36)
      encoder.string(name)
    }
    @sem.Type::Bottom => encoder.byte(37)
    @sem.Type::Range(inner) => {
      encoder.byte(38)
      encode_type(encoder, inner)
    }
    @sem.Type::Refined(id, inner) => {
      encoder.byte(39)
      encode_named_type_id(encoder, id)
      encode_type(encoder, inner)
    }
  }
}

///|
/// 读取语义类型。
pub fn decode_type(decoder : Decoder) -> @sem.Type {
  match decoder.byte() {
    0 => @sem.Type::Unit
    1 => @sem.Type::Bool
    2 => @sem.Type::Int(decode_int_type(decoder))
    3 => @sem.Type::Float(decode_float_width(decoder))
    4 => @sem.Type::Char
    5 => @sem.Type::Text
    6 => @sem.Type::Byte
    7 => @sem.Type::Bytes
    8 => @sem.Type::BigInt
    9 => @sem.Type::V128
    10 => @sem.Type::Address
    11 => @sem.Type::Any
    12 => @sem.Type::Json
    13 => @sem.Type::Regex
    14 => @sem.Type::ErrorType
    15 => @sem.Type::NamedError(decode_named_type_id(decoder))
    16 => @sem.Type::Ref(decode_type(decoder))
    17 => @sem.Type::Array(decode_type(decoder))
    18 => @sem.Type::FixedArray(decode_type(decoder))
    19 => @sem.Type::ArrayView(decode_type(decoder))
    20 => @sem.Type::ArrayViewMut(decode_type(decoder))
    21 => @sem.Type::BytesView
    22 => @sem.Type::StringView
    23 => {
      let key = decode_type(decoder)
      @sem.Type::Map(key, decode_type(decoder))
    }
    24 => @sem.Type::Option(decode_type(decoder))
    25 => {
      let ok = decode_type(decoder)
      @sem.Type::Result(ok, decode_type(decoder))
    }
    26 => @sem.Type::Tuple(decoder.array(decode_type))
    27 => @sem.Type::Func(decode_func_type(decoder))
    28 => @sem.Type::Struct(decode_named_type_id(decoder))
    29 => {
      let id = decode_named_type_id(decoder)
      @sem.Type::StructInst(id, decoder.array(decode_type))
    }
    30 => @sem.Type::Enum(decode_named_type_id(decoder))
    31 => {
      let id = decode_named_type_id(decoder)
      @sem.Type::EnumInst(id, decoder.array(decode_type))
    }
    32 => @sem.Type::TraitObject(decode_named_type_id(decoder))
    33 => {
      let id = decode_named_type_id(decoder)
      @sem.Type::TraitObjectInst(id, decoder.array(decode_type))
    }
    34 => {
      let id = decode_named_type_id(decoder)
      @sem.Type::NamedErrorInst(id, decoder.array(decode_type))
    }
    35 => @sem.Type::TypeVar(decoder.int())
    36 => @sem.Type::GenericParam(decoder.string())
    37 => @sem.Type::Bottom
    38 => @sem.Type::Range(decode_type(decoder))
    _ => {
      let id = decode_named_type_id(decoder)
      @sem.Type::Refined(id, decode_type(decoder))
    }
  }
}

///|
/// 写入函数类型。
pub fn encode_func_type(encoder : Encoder, value : @sem.FuncType) -> Unit {
  encoder.array(value.params, encode_type)
  encode_type(encoder, value.ret)
  encoder.array(value.errors, encode_type)
}

///|
/// 读取函数类型。
pub fn decode_func_type(decoder : Decoder) -> @sem.FuncType {
  let params = decoder.array(decode_type)
  let ret = decode_type(decoder)
  { params, ret, errors: decoder.array(decode_type) }
}

///|
/// 写入字符串数组。
pub fn encode_strings(encoder : Encoder, values : Array[String]) -> Unit {
  encoder.array(values, (item_encoder, item) => item_encoder.string(item))
}

///|
/// 读取字符串数组。
pub fn decode_strings(decoder : Decoder) -> Array[String] {
  decoder.array((inner) => inner.string())
}

///|
/// 写入可空字符串数组。
pub fn encode_optional_strings(encoder : Encoder, values : Array[String?]) -> Unit {
  encoder.varint(values.length().to_int64().reinterpret_as_uint64())
  for value in values {
    encoder.optional(value, (item_encoder, item) => item_encoder.string(item))
  }
}

///|
/// 读取可空字符串数组。
pub fn decode_optional_strings(decoder : Decoder) -> Array[String?] {
  decoder.array((inner) => inner.optional((item_decoder) => item_decoder.string()))
}

///|
/// 写入类型数组。
pub fn encode_types(encoder : Encoder, values : Array[@sem.Type]) -> Unit {
  encoder.array(values, encode_type)
}

///|
/// 读取类型数组。
pub fn decode_types(decoder : Decoder) -> Array[@sem.Type] {
  decoder.array(decode_type)
}

///|
/// 写入字符串键映射。
pub fn[T] encode_string_keyed_map(
  encoder : Encoder,
  values : Map[String, T],
  write_value : (Encoder, T) -> Unit,
) -> Unit {
  let keys : Array[String] = []
  for key in values.keys() {
    keys.push(key)
  }
  sort_strings(keys)
  encoder.varint(keys.length().to_int64().reinterpret_as_uint64())
  for key in keys {
    encoder.string(key)
    match values.get(key) {
      Some(value) => write_value(encoder, value)
      None => abort("编译缓存：映射键缺失。")
    }
  }
}

///|
/// 读取字符串键映射。
pub fn[T] decode_string_keyed_map(
  decoder : Decoder,
  read_value : (Decoder) -> T,
) -> Map[String, T] {
  let count = decoder.varint().reinterpret_as_int64().to_int()
  let result : Map[String, T] = Map([])
  let mut index = 0
  while index < count {
    let key = decoder.string()
    result[key] = read_value(decoder)
    index = index + 1
  }
  result
}

///|
/// 写入字符串到类型映射。
pub fn encode_type_map(encoder : Encoder, values : Map[String, @sem.Type]) -> Unit {
  encode_string_keyed_map(encoder, values, encode_type)
}

///|
/// 读取字符串到类型映射。
pub fn decode_type_map(decoder : Decoder) -> Map[String, @sem.Type] {
  decode_string_keyed_map(decoder, decode_type)
}

///|
/// 写入字符串到命名类型标识映射。
pub fn encode_named_type_map(
  encoder : Encoder,
  values : Map[String, @sem.NamedTypeId],
) -> Unit {
  encode_string_keyed_map(encoder, values, encode_named_type_id)
}

///|
/// 读取字符串到命名类型标识映射。
pub fn decode_named_type_map(decoder : Decoder) -> Map[String, @sem.NamedTypeId] {
  decode_string_keyed_map(decoder, decode_named_type_id)
}

///|
/// 写入字符串到函数类型映射。
pub fn encode_func_type_map(
  encoder : Encoder,
  values : Map[String, @sem.FuncType],
) -> Unit {
  encode_string_keyed_map(encoder, values, encode_func_type)
}

///|
/// 读取字符串到函数类型映射。
pub fn decode_func_type_map(decoder : Decoder) -> Map[String, @sem.FuncType] {
  decode_string_keyed_map(decoder, decode_func_type)
}

///|
/// 写入符号引用。
pub fn encode_symbol_reference(
  encoder : Encoder,
  value : @sem.SymbolReference,
) -> Unit {
  encoder.string(value.package_name)
  encoder.string(value.symbol_name)
  encoder.string(value.display_name)
  encoder.string(value.kind)
  encoder.optional(value.ty, encode_type)
  encoder.boolean(value.local)
}

///|
/// 读取符号引用。
pub fn decode_symbol_reference(decoder : Decoder) -> @sem.SymbolReference {
  let package_name = decoder.string()
  let symbol_name = decoder.string()
  let display_name = decoder.string()
  let kind = decoder.string()
  let ty = decoder.optional(decode_type)
  { package_name, symbol_name, display_name, kind, ty, local: decoder.boolean() }
}

///|
/// 写入调用解析结果。
pub fn encode_call_resolution(
  encoder : Encoder,
  value : @sem.CallResolution,
) -> Unit {
  encoder.string(value.callee_symbol_key)
  encoder.string(value.callee_display_name)
  encoder.boolean(value.is_builtin)
  encode_types(encoder, value.type_arguments)
  encoder.boolean(value.trait_dispatch)
  encoder.optional(value.trait_id, encode_named_type_id)
  encoder.optional(value.trait_method_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.impl_target, (item_encoder, item) => item_encoder.string(item))
}

///|
/// 读取调用解析结果。
pub fn decode_call_resolution(decoder : Decoder) -> @sem.CallResolution {
  let callee_symbol_key = decoder.string()
  let callee_display_name = decoder.string()
  let is_builtin = decoder.boolean()
  let type_arguments = decode_types(decoder)
  let trait_dispatch = decoder.boolean()
  let trait_id = decoder.optional(decode_named_type_id)
  let trait_method_name = decoder.optional((inner) => inner.string())
  {
    callee_symbol_key,
    callee_display_name,
    is_builtin,
    type_arguments,
    trait_dispatch,
    trait_id,
    trait_method_name,
    impl_target: decoder.optional((inner) => inner.string()),
  }
}

///|
/// 写入字段宿主种类。
pub fn encode_field_owner_kind(
  encoder : Encoder,
  value : @sem.FieldOwnerKind,
) -> Unit {
  let tag = match value {
    @sem.FieldOwnerKind::FieldOwnerRecord => 0
    @sem.FieldOwnerKind::FieldOwnerEnum => 1
    @sem.FieldOwnerKind::FieldOwnerError => 2
    @sem.FieldOwnerKind::FieldOwnerRef => 3
    @sem.FieldOwnerKind::FieldOwnerBuiltin => 4
    @sem.FieldOwnerKind::FieldOwnerMethod => 5
  }
  encoder.byte(tag)
}

///|
/// 读取字段宿主种类。
pub fn decode_field_owner_kind(decoder : Decoder) -> @sem.FieldOwnerKind {
  match decoder.byte() {
    0 => @sem.FieldOwnerKind::FieldOwnerRecord
    1 => @sem.FieldOwnerKind::FieldOwnerEnum
    2 => @sem.FieldOwnerKind::FieldOwnerError
    3 => @sem.FieldOwnerKind::FieldOwnerRef
    4 => @sem.FieldOwnerKind::FieldOwnerBuiltin
    _ => @sem.FieldOwnerKind::FieldOwnerMethod
  }
}

///|
/// 写入字段访问解析结果。
pub fn encode_field_access_resolution(
  encoder : Encoder,
  value : @sem.FieldAccessResolution,
) -> Unit {
  encoder.optional(value.owner_type_id, encode_named_type_id)
  encode_field_owner_kind(encoder, value.owner_kind)
  encoder.string(value.field_name)
  encoder.optional(value.field_type, encode_type)
  encoder.boolean(value.mutable)
  encoder.optional(value.method_target, (item_encoder, item) => item_encoder.string(item))
}

///|
/// 读取字段访问解析结果。
pub fn decode_field_access_resolution(
  decoder : Decoder,
) -> @sem.FieldAccessResolution {
  let owner_type_id = decoder.optional(decode_named_type_id)
  let owner_kind = decode_field_owner_kind(decoder)
  let field_name = decoder.string()
  let field_type = decoder.optional(decode_type)
  let mutable = decoder.boolean()
  {
    owner_type_id,
    owner_kind,
    field_name,
    field_type,
    mutable,
    method_target: decoder.optional((inner) => inner.string()),
  }
}

///|
/// 写入枚举载荷字段映射。
pub fn encode_payload_field_mapping(
  encoder : Encoder,
  value : @sem.PayloadFieldMapping,
) -> Unit {
  encoder.string(value.field_name)
  encoder.int(value.payload_index)
  encode_type(encoder, value.ty)
  encoder.optional(value.binding_name, (item_encoder, item) => item_encoder.string(item))
}

///|
/// 读取枚举载荷字段映射。
pub fn decode_payload_field_mapping(decoder : Decoder) -> @sem.PayloadFieldMapping {
  let field_name = decoder.string()
  let payload_index = decoder.int()
  let ty = decode_type(decoder)
  {
    field_name,
    payload_index,
    ty,
    binding_name: decoder.optional((inner) => inner.string()),
  }
}

///|
/// 写入枚举构造解析结果。
pub fn encode_enum_construct_resolution(
  encoder : Encoder,
  value : @sem.EnumConstructResolution,
) -> Unit {
  encode_named_type_id(encoder, value.enum_type_id)
  encoder.string(value.variant_name)
  encoder.string(value.variant_display_name)
  encoder.string(value.variant_symbol_key)
  encoder.int(value.discriminant)
  encode_types(encoder, value.type_arguments)
  encoder.array(value.payload_fields, encode_payload_field_mapping)
}

///|
/// 读取枚举构造解析结果。
pub fn decode_enum_construct_resolution(
  decoder : Decoder,
) -> @sem.EnumConstructResolution {
  let enum_type_id = decode_named_type_id(decoder)
  let variant_name = decoder.string()
  let variant_display_name = decoder.string()
  let variant_symbol_key = decoder.string()
  let discriminant = decoder.int()
  let type_arguments = decode_types(decoder)
  {
    enum_type_id,
    variant_name,
    variant_display_name,
    variant_symbol_key,
    discriminant,
    type_arguments,
    payload_fields: decoder.array(decode_payload_field_mapping),
  }
}

///|
/// 写入记录构造解析结果。
pub fn encode_struct_construct_resolution(
  encoder : Encoder,
  value : @sem.StructConstructResolution,
) -> Unit {
  encode_named_type_id(encoder, value.struct_type_id)
  encode_types(encoder, value.type_arguments)
  encoder.array(value.fields, encode_payload_field_mapping)
}

///|
/// 读取记录构造解析结果。
pub fn decode_struct_construct_resolution(
  decoder : Decoder,
) -> @sem.StructConstructResolution {
  let struct_type_id = decode_named_type_id(decoder)
  let type_arguments = decode_types(decoder)
  {
    struct_type_id,
    type_arguments,
    fields: decoder.array(decode_payload_field_mapping),
  }
}

///|
/// 写入单个模式案例解析结果。
pub fn encode_pattern_case_resolution(
  encoder : Encoder,
  value : @sem.PatternCaseResolution,
) -> Unit {
  encoder.optional(value.enum_type_id, encode_named_type_id)
  encoder.optional(value.variant_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.variant_display_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.variant_symbol_key, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.discriminant, (item_encoder, item) => item_encoder.int(item))
  encoder.array(value.payload_fields, encode_payload_field_mapping)
}

///|
/// 读取单个模式案例解析结果。
pub fn decode_pattern_case_resolution(decoder : Decoder) -> @sem.PatternCaseResolution {
  let enum_type_id = decoder.optional(decode_named_type_id)
  let variant_name = decoder.optional((inner) => inner.string())
  let variant_display_name = decoder.optional((inner) => inner.string())
  let variant_symbol_key = decoder.optional((inner) => inner.string())
  let discriminant = decoder.optional((inner) => inner.int())
  {
    enum_type_id,
    variant_name,
    variant_display_name,
    variant_symbol_key,
    discriminant,
    payload_fields: decoder.array(decode_payload_field_mapping),
  }
}

///|
/// 写入模式匹配分支解析结果。
pub fn encode_match_arm_resolution(
  encoder : Encoder,
  value : @sem.MatchArmResolution,
) -> Unit {
  encoder.int(value.arm_index)
  encoder.array(value.cases, encode_pattern_case_resolution)
}

///|
/// 读取模式匹配分支解析结果。
pub fn decode_match_arm_resolution(decoder : Decoder) -> @sem.MatchArmResolution {
  let arm_index = decoder.int()
  { arm_index, cases: decoder.array(decode_pattern_case_resolution) }
}

///|
/// 写入模式匹配解析结果。
pub fn encode_match_resolution(
  encoder : Encoder,
  value : @sem.MatchResolution,
) -> Unit {
  encode_type(encoder, value.scrutinee_type)
  encoder.array(value.arms, encode_match_arm_resolution)
}

///|
/// 读取模式匹配解析结果。
pub fn decode_match_resolution(decoder : Decoder) -> @sem.MatchResolution {
  let scrutinee_type = decode_type(decoder)
  { scrutinee_type, arms: decoder.array(decode_match_arm_resolution) }
}

///|
/// 写入闭包捕获方式。
pub fn encode_closure_capture_mode(
  encoder : Encoder,
  value : @sem.ClosureCaptureMode,
) -> Unit {
  match value {
    @sem.ClosureCaptureMode::ByValue => encoder.byte(0)
    @sem.ClosureCaptureMode::Shared => encoder.byte(1)
  }
}

///|
/// 读取闭包捕获方式。
pub fn decode_closure_capture_mode(decoder : Decoder) -> @sem.ClosureCaptureMode {
  if decoder.byte() == 0 {
    @sem.ClosureCaptureMode::ByValue
  } else {
    @sem.ClosureCaptureMode::Shared
  }
}

///|
/// 写入闭包捕获条目。
pub fn encode_closure_capture(
  encoder : Encoder,
  value : @sem.ClosureCapture,
) -> Unit {
  encoder.string(value.source_symbol_key)
  encoder.string(value.name)
  encoder.string(value.display_name)
  encode_type(encoder, value.ty)
  encode_closure_capture_mode(encoder, value.mode)
  encode_symbol_reference(encoder, value.source)
}

///|
/// 读取闭包捕获条目。
pub fn decode_closure_capture(decoder : Decoder) -> @sem.ClosureCapture {
  let source_symbol_key = decoder.string()
  let name = decoder.string()
  let display_name = decoder.string()
  let ty = decode_type(decoder)
  let mode = decode_closure_capture_mode(decoder)
  {
    source_symbol_key,
    name,
    display_name,
    ty,
    mode,
    source: decode_symbol_reference(decoder),
  }
}

///|
/// 写入闭包元数据。
pub fn encode_closure_metadata(
  encoder : Encoder,
  value : @sem.ClosureMetadata,
) -> Unit {
  encoder.array(value.captures, encode_closure_capture)
}

///|
/// 读取闭包元数据。
pub fn decode_closure_metadata(decoder : Decoder) -> @sem.ClosureMetadata {
  { captures: decoder.array(decode_closure_capture) }
}

///|
/// 写入细化类型校验方式。
pub fn encode_refinement_check_mode(
  encoder : Encoder,
  value : @sem.RefinementCheckMode,
) -> Unit {
  match value {
    @sem.RefinementCheckMode::CompileTime => encoder.byte(0)
    @sem.RefinementCheckMode::Runtime => encoder.byte(1)
  }
}

///|
/// 读取细化类型校验方式。
pub fn decode_refinement_check_mode(decoder : Decoder) -> @sem.RefinementCheckMode {
  if decoder.byte() == 0 {
    @sem.RefinementCheckMode::CompileTime
  } else {
    @sem.RefinementCheckMode::Runtime
  }
}

///|
/// 写入细化类型元数据。
pub fn encode_refinement_metadata(
  encoder : Encoder,
  value : @sem.RefinementMetadata,
) -> Unit {
  encode_named_type_id(encoder, value.refined_type_id)
  encode_type(encoder, value.base_type)
  encoder.string(value.predicate_symbol_key)
  encoder.string(value.predicate_name)
  encode_types(encoder, value.parameter_types)
  encode_refinement_check_mode(encoder, value.mode)
}

///|
/// 读取细化类型元数据。
pub fn decode_refinement_metadata(decoder : Decoder) -> @sem.RefinementMetadata {
  let refined_type_id = decode_named_type_id(decoder)
  let base_type = decode_type(decoder)
  let predicate_symbol_key = decoder.string()
  let predicate_name = decoder.string()
  let parameter_types = decode_types(decoder)
  {
    refined_type_id,
    base_type,
    predicate_symbol_key,
    predicate_name,
    parameter_types,
    mode: decode_refinement_check_mode(decoder),
  }
}

///|
/// 写入错误传播目标。
pub fn encode_error_propagation_target(
  encoder : Encoder,
  value : @sem.ErrorPropagationTarget,
) -> Unit {
  match value {
    @sem.ErrorPropagationTarget::ErrorPropagateToCaller => encoder.byte(0)
    @sem.ErrorPropagationTarget::ErrorConvertToPanic => encoder.byte(1)
  }
}

///|
/// 读取错误传播目标。
pub fn decode_error_propagation_target(
  decoder : Decoder,
) -> @sem.ErrorPropagationTarget {
  if decoder.byte() == 0 {
    @sem.ErrorPropagationTarget::ErrorPropagateToCaller
  } else {
    @sem.ErrorPropagationTarget::ErrorConvertToPanic
  }
}

///|
/// 写入错误效应解析结果。
pub fn encode_error_flow_resolution(
  encoder : Encoder,
  value : @sem.ErrorFlowResolution,
) -> Unit {
  encode_types(encoder, value.effect_types)
  encode_error_propagation_target(encoder, value.target)
  encoder.optional(value.target_function_symbol, (item_encoder, item) => item_encoder.string(item))
}

///|
/// 读取错误效应解析结果。
pub fn decode_error_flow_resolution(decoder : Decoder) -> @sem.ErrorFlowResolution {
  let effect_types = decode_types(decoder)
  let target = decode_error_propagation_target(decoder)
  {
    effect_types,
    target,
    target_function_symbol: decoder.optional((inner) => inner.string()),
  }
}

///|
/// 写入错误捕获解析结果。
pub fn encode_try_catch_resolution(
  encoder : Encoder,
  value : @sem.TryCatchResolution,
) -> Unit {
  encode_type(encoder, value.captured_error_type)
  encode_types(encoder, value.uncaught_error_types)
  encoder.boolean(value.exhaustive)
  encoder.array(value.arms, encode_match_arm_resolution)
}

///|
/// 读取错误捕获解析结果。
pub fn decode_try_catch_resolution(decoder : Decoder) -> @sem.TryCatchResolution {
  let captured_error_type = decode_type(decoder)
  let uncaught_error_types = decode_types(decoder)
  let exhaustive = decoder.boolean()
  {
    captured_error_type,
    uncaught_error_types,
    exhaustive,
    arms: decoder.array(decode_match_arm_resolution),
  }
}

///|
/// 写入节点语义元数据。
pub fn encode_node_semantic_metadata(
  encoder : Encoder,
  value : @sem.NodeSemanticMetadata,
) -> Unit {
  encoder.optional(value.call, encode_call_resolution)
  encoder.optional(value.field, encode_field_access_resolution)
  encoder.optional(value.enum_construct, encode_enum_construct_resolution)
  encoder.optional(value.struct_construct, encode_struct_construct_resolution)
  encoder.optional(value.pattern_match, encode_match_resolution)
  encoder.optional(value.closure, encode_closure_metadata)
  encoder.optional(value.refinement, encode_refinement_metadata)
  encoder.optional(value.error_flow, encode_error_flow_resolution)
  encoder.optional(value.try_catch, encode_try_catch_resolution)
}

///|
/// 读取节点语义元数据。
pub fn decode_node_semantic_metadata(decoder : Decoder) -> @sem.NodeSemanticMetadata {
  let call = decoder.optional(decode_call_resolution)
  let field = decoder.optional(decode_field_access_resolution)
  let enum_construct = decoder.optional(decode_enum_construct_resolution)
  let struct_construct = decoder.optional(decode_struct_construct_resolution)
  let pattern_match = decoder.optional(decode_match_resolution)
  let closure = decoder.optional(decode_closure_metadata)
  let refinement = decoder.optional(decode_refinement_metadata)
  let error_flow = decoder.optional(decode_error_flow_resolution)
  {
    call,
    field,
    enum_construct,
    struct_construct,
    pattern_match,
    closure,
    refinement,
    error_flow,
    try_catch: decoder.optional(decode_try_catch_resolution),
  }
}

///|
/// 写入结构体字段信息。
pub fn encode_field_info(encoder : Encoder, value : @sem.FieldInfo) -> Unit {
  encoder.string(value.name)
  encode_type(encoder, value.ty)
  encoder.boolean(value.mutable)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取结构体字段信息。
pub fn decode_field_info(decoder : Decoder) -> @sem.FieldInfo {
  let name = decoder.string()
  let ty = decode_type(decoder)
  let mutable = decoder.boolean()
  let visibility = decode_visibility(decoder)
  { name, ty, mutable, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入结构体定义信息。
pub fn encode_struct_info(encoder : Encoder, value : @sem.StructInfo) -> Unit {
  encode_named_type_id(encoder, value.id)
  encoder.array(value.fields, encode_field_info)
  encode_visibility(encoder, value.visibility)
  encode_strings(encoder, value.type_params)
  encode_strings(encoder, value.derives)
  encode_meta(encoder, value.meta)
}

///|
/// 读取结构体定义信息。
pub fn decode_struct_info(decoder : Decoder) -> @sem.StructInfo {
  let id = decode_named_type_id(decoder)
  let fields = decoder.array(decode_field_info)
  let visibility = decode_visibility(decoder)
  let type_params = decode_strings(decoder)
  let derives = decode_strings(decoder)
  { id, fields, visibility, type_params, derives, meta: decode_meta(decoder) }
}

///|
/// 写入枚举构造子载荷。
pub fn encode_variant_payload(
  encoder : Encoder,
  value : @sem.VariantPayload,
) -> Unit {
  match value {
    @sem.VariantPayload::UnitPayload => encoder.byte(0)
    @sem.VariantPayload::TuplePayload(items) => {
      encoder.byte(1)
      encode_types(encoder, items)
    }
    @sem.VariantPayload::RecordPayload(items) => {
      encoder.byte(2)
      encoder.array(items, encode_field_info)
    }
  }
}

///|
/// 读取枚举构造子载荷。
pub fn decode_variant_payload(decoder : Decoder) -> @sem.VariantPayload {
  match decoder.byte() {
    0 => @sem.VariantPayload::UnitPayload
    1 => @sem.VariantPayload::TuplePayload(decode_types(decoder))
    _ => @sem.VariantPayload::RecordPayload(decoder.array(decode_field_info))
  }
}

///|
/// 写入枚举构造子信息。
pub fn encode_variant_info(encoder : Encoder, value : @sem.VariantInfo) -> Unit {
  encoder.string(value.name)
  encoder.string(value.display_name)
  encode_variant_payload(encoder, value.payload)
  encode_meta(encoder, value.meta)
}

///|
/// 读取枚举构造子信息。
pub fn decode_variant_info(decoder : Decoder) -> @sem.VariantInfo {
  let name = decoder.string()
  let display_name = decoder.string()
  let payload = decode_variant_payload(decoder)
  { name, display_name, payload, meta: decode_meta(decoder) }
}

///|
/// 写入枚举定义信息。
pub fn encode_enum_info(encoder : Encoder, value : @sem.EnumInfo) -> Unit {
  encode_named_type_id(encoder, value.id)
  encoder.array(value.variants, encode_variant_info)
  encode_visibility(encoder, value.visibility)
  encoder.boolean(value.is_error)
  encode_strings(encoder, value.type_params)
  encode_strings(encoder, value.derives)
  encode_meta(encoder, value.meta)
}

///|
/// 读取枚举定义信息。
pub fn decode_enum_info(decoder : Decoder) -> @sem.EnumInfo {
  let id = decode_named_type_id(decoder)
  let variants = decoder.array(decode_variant_info)
  let visibility = decode_visibility(decoder)
  let is_error = decoder.boolean()
  let type_params = decode_strings(decoder)
  let derives = decode_strings(decoder)
  { id, variants, visibility, is_error, type_params, derives, meta: decode_meta(decoder) }
}

///|
/// 写入结构体定义映射。
pub fn encode_struct_info_map(
  encoder : Encoder,
  values : Map[String, @sem.StructInfo],
) -> Unit {
  encode_string_keyed_map(encoder, values, encode_struct_info)
}

///|
/// 读取结构体定义映射。
pub fn decode_struct_info_map(decoder : Decoder) -> Map[String, @sem.StructInfo] {
  decode_string_keyed_map(decoder, decode_struct_info)
}

///|
/// 写入枚举定义映射。
pub fn encode_enum_info_map(
  encoder : Encoder,
  values : Map[String, @sem.EnumInfo],
) -> Unit {
  encode_string_keyed_map(encoder, values, encode_enum_info)
}

///|
/// 读取枚举定义映射。
pub fn decode_enum_info_map(decoder : Decoder) -> Map[String, @sem.EnumInfo] {
  decode_string_keyed_map(decoder, decode_enum_info)
}

///|
/// 写入类型声明摘要。
pub fn encode_typed_declaration_summary(
  encoder : Encoder,
  value : @sem.TypedDeclarationSummary,
) -> Unit {
  encoder.string(value.node_id)
  encoder.string(value.name)
  encoder.string(value.symbol_name)
  encoder.string(value.kind)
  encoder.string(value.type_text)
  encode_visibility(encoder, value.visibility)
  encoder.boolean(value.public)
  encode_strings(encoder, value.type_params)
  encode_types(encoder, value.error_effects)
  encode_meta(encoder, value.meta)
}

///|
/// 读取类型声明摘要。
pub fn decode_typed_declaration_summary(
  decoder : Decoder,
) -> @sem.TypedDeclarationSummary {
  let node_id = decoder.string()
  let name = decoder.string()
  let symbol_name = decoder.string()
  let kind = decoder.string()
  let type_text = decoder.string()
  let visibility = decode_visibility(decoder)
  let public = decoder.boolean()
  let type_params = decode_strings(decoder)
  let error_effects = decode_types(decoder)
  {
    node_id,
    name,
    symbol_name,
    kind,
    type_text,
    visibility,
    public,
    type_params,
    error_effects,
    meta: decode_meta(decoder),
  }
}

///|
/// 写入已检查类型化节点：表达式、语句与块为只写字段，不写入缓存。
pub fn encode_checked_typed_node(
  encoder : Encoder,
  value : @sem.CheckedTypedNode,
) -> Unit {
  encoder.int(value.node_id)
  encoder.optional(value.parent_id, (item_encoder, item) => item_encoder.int(item))
  encoder.string(value.kind)
  encode_type(encoder, value.ty)
  encode_types(encoder, value.effects)
  encoder.optional(value.symbol, encode_symbol_reference)
  encoder.optional(value.semantic, encode_node_semantic_metadata)
  encode_meta(encoder, value.meta)
}

///|
/// 读取已检查类型化节点：表达式、语句与块保持为空。
pub fn decode_checked_typed_node(decoder : Decoder) -> @sem.CheckedTypedNode {
  let node_id = decoder.int()
  let parent_id = decoder.optional((inner) => inner.int())
  let kind = decoder.string()
  let ty = decode_type(decoder)
  let effects = decode_types(decoder)
  let symbol = decoder.optional(decode_symbol_reference)
  let semantic = decoder.optional(decode_node_semantic_metadata)
  {
    node_id,
    parent_id,
    kind,
    ty,
    effects,
    symbol,
    expression: None,
    statement: None,
    block: None,
    semantic,
    meta: decode_meta(decoder),
  }
}

///|
/// 写入已检查函数体。
pub fn encode_checked_function_body(
  encoder : Encoder,
  value : @sem.CheckedFunctionBody,
) -> Unit {
  encoder.string(value.pkg)
  encoder.string(value.name)
  encoder.string(value.symbol_name)
  encode_func_type(encoder, value.signature)
  encoder.int(value.root_node_id)
  encoder.array(value.node_ids, (item_encoder, item) => item_encoder.int(item))
  encode_meta(encoder, value.meta)
}

///|
/// 读取已检查函数体。
pub fn decode_checked_function_body(decoder : Decoder) -> @sem.CheckedFunctionBody {
  let pkg = decoder.string()
  let name = decoder.string()
  let symbol_name = decoder.string()
  let signature = decode_func_type(decoder)
  let root_node_id = decoder.int()
  let node_ids = decoder.array((inner) => inner.int())
  { pkg, name, symbol_name, signature, root_node_id, node_ids, meta: decode_meta(decoder) }
}

///|
/// 写入已检查顶层语句结果。
pub fn encode_checked_top_level_result(
  encoder : Encoder,
  value : @sem.CheckedTopLevelResult,
) -> Unit {
  encoder.string(value.pkg)
  encoder.string(value.kind)
  encoder.string(value.name)
  encoder.optional(value.root_node_id, (item_encoder, item) => item_encoder.int(item))
  encoder.array(value.node_ids, (item_encoder, item) => item_encoder.int(item))
  encoder.optional(value.ty, encode_type)
  encode_types(encoder, value.effects)
  encode_meta(encoder, value.meta)
}

///|
/// 读取已检查顶层语句结果。
pub fn decode_checked_top_level_result(
  decoder : Decoder,
) -> @sem.CheckedTopLevelResult {
  let pkg = decoder.string()
  let kind = decoder.string()
  let name = decoder.string()
  let root_node_id = decoder.optional((inner) => inner.int())
  let node_ids = decoder.array((inner) => inner.int())
  let ty = decoder.optional(decode_type)
  let effects = decode_types(decoder)
  { pkg, kind, name, root_node_id, node_ids, ty, effects, meta: decode_meta(decoder) }
}

///|
/// 写入已检查模块初始化语句组。
pub fn encode_checked_module_init(
  encoder : Encoder,
  value : @sem.CheckedModuleInit,
) -> Unit {
  encoder.string(value.pkg)
  encoder.int(value.root_node_id)
  encoder.array(value.node_ids, (item_encoder, item) => item_encoder.int(item))
  encode_type(encoder, value.ty)
  encode_types(encoder, value.effects)
  encode_meta(encoder, value.meta)
}

///|
/// 读取已检查模块初始化语句组。
pub fn decode_checked_module_init(decoder : Decoder) -> @sem.CheckedModuleInit {
  let pkg = decoder.string()
  let root_node_id = decoder.int()
  let node_ids = decoder.array((inner) => inner.int())
  let ty = decode_type(decoder)
  let effects = decode_types(decoder)
  { pkg, root_node_id, node_ids, ty, effects, meta: decode_meta(decoder) }
}

///|
/// 写入已检查声明集合。
pub fn encode_checked_declarations(
  encoder : Encoder,
  value : @sem.CheckedDeclarations,
) -> Unit {
  encoder.array(value.nodes, encode_checked_typed_node)
  encoder.array(value.functions, encode_checked_function_body)
  encoder.array(value.top_level, encode_checked_top_level_result)
  encoder.array(value.module_inits, encode_checked_module_init)
  encode_string_keyed_map(encoder, value.refinements, encode_refinement_metadata)
}

///|
/// 读取已检查声明集合。
pub fn decode_checked_declarations(decoder : Decoder) -> @sem.CheckedDeclarations {
  let nodes = decoder.array(decode_checked_typed_node)
  let functions = decoder.array(decode_checked_function_body)
  let top_level = decoder.array(decode_checked_top_level_result)
  let module_inits = decoder.array(decode_checked_module_init)
  {
    nodes,
    functions,
    top_level,
    module_inits,
    refinements: decode_string_keyed_map(decoder, decode_refinement_metadata),
  }
}

///|
/// 写入测试标记。
pub fn encode_test_marker(encoder : Encoder, value : @sem.TestMarker) -> Unit {
  let tag = match value {
    @sem.TestMarker::NormalTest => 0
    @sem.TestMarker::IgnoreTest => 1
    @sem.TestMarker::ExpectFailureTest => 2
  }
  encoder.byte(tag)
}

///|
/// 读取测试标记。
pub fn decode_test_marker(decoder : Decoder) -> @sem.TestMarker {
  match decoder.byte() {
    0 => @sem.TestMarker::NormalTest
    1 => @sem.TestMarker::IgnoreTest
    _ => @sem.TestMarker::ExpectFailureTest
  }
}

///|
/// 写入测试声明检查结果。
pub fn encode_test_declaration_summary(
  encoder : Encoder,
  value : @sem.TestDeclarationSummary,
) -> Unit {
  encoder.string(value.pkg)
  encoder.string(value.name)
  encode_test_marker(encoder, value.marker)
  encode_strings(encoder, value.filter_names)
  encode_type(encoder, value.body_type)
  encode_types(encoder, value.effects)
  encoder.int(value.root_node_id)
  encoder.array(value.node_ids, (item_encoder, item) => item_encoder.int(item))
  encode_meta(encoder, value.meta)
}

///|
/// 读取测试声明检查结果。
pub fn decode_test_declaration_summary(
  decoder : Decoder,
) -> @sem.TestDeclarationSummary {
  let pkg = decoder.string()
  let name = decoder.string()
  let marker = decode_test_marker(decoder)
  let filter_names = decode_strings(decoder)
  let body_type = decode_type(decoder)
  let effects = decode_types(decoder)
  let root_node_id = decoder.int()
  let node_ids = decoder.array((inner) => inner.int())
  {
    pkg,
    name,
    marker,
    filter_names,
    body_type,
    effects,
    root_node_id,
    node_ids,
    meta: decode_meta(decoder),
  }
}

///|
/// 写入内建类型规则。
pub fn encode_builtin_type_rule(
  encoder : Encoder,
  value : @sem.BuiltinTypeRule,
) -> Unit {
  encoder.string(value.name)
  encoder.string(value.source)
  encoder.string(value.params)
  encoder.string(value.result)
  encoder.string(value.purpose)
  encoder.boolean(value.error_effect)
  encoder.boolean(value.constant)
}

///|
/// 读取内建类型规则。
pub fn decode_builtin_type_rule(decoder : Decoder) -> @sem.BuiltinTypeRule {
  let name = decoder.string()
  let source = decoder.string()
  let params = decoder.string()
  let result = decoder.string()
  let purpose = decoder.string()
  let error_effect = decoder.boolean()
  {
    name,
    source,
    params,
    result,
    purpose,
    error_effect,
    constant: decoder.boolean(),
  }
}

///|
/// 写入符号种类。
pub fn encode_symbol_kind(encoder : Encoder, value : @sem.SymbolKind) -> Unit {
  match value {
    @sem.SymbolKind::LocalVariable(mutable) => {
      encoder.byte(0)
      encoder.boolean(mutable)
    }
    @sem.SymbolKind::GlobalVariable(mutable) => {
      encoder.byte(1)
      encoder.boolean(mutable)
    }
    @sem.SymbolKind::Constant => encoder.byte(2)
    @sem.SymbolKind::Function => encoder.byte(3)
    @sem.SymbolKind::StructType => encoder.byte(4)
    @sem.SymbolKind::EnumType => encoder.byte(5)
    @sem.SymbolKind::ErrorType => encoder.byte(6)
    @sem.SymbolKind::Constructor(id) => {
      encoder.byte(7)
      encode_named_type_id(encoder, id)
    }
    @sem.SymbolKind::TraitType => encoder.byte(8)
    @sem.SymbolKind::TraitMethod(id) => {
      encoder.byte(9)
      encode_named_type_id(encoder, id)
    }
    @sem.SymbolKind::TypeAlias => encoder.byte(10)
    @sem.SymbolKind::RefinedType => encoder.byte(11)
  }
}

///|
/// 读取符号种类。
pub fn decode_symbol_kind(decoder : Decoder) -> @sem.SymbolKind {
  match decoder.byte() {
    0 => @sem.SymbolKind::LocalVariable(decoder.boolean())
    1 => @sem.SymbolKind::GlobalVariable(decoder.boolean())
    2 => @sem.SymbolKind::Constant
    3 => @sem.SymbolKind::Function
    4 => @sem.SymbolKind::StructType
    5 => @sem.SymbolKind::EnumType
    6 => @sem.SymbolKind::ErrorType
    7 => @sem.SymbolKind::Constructor(decode_named_type_id(decoder))
    8 => @sem.SymbolKind::TraitType
    9 => @sem.SymbolKind::TraitMethod(decode_named_type_id(decoder))
    10 => @sem.SymbolKind::TypeAlias
    _ => @sem.SymbolKind::RefinedType
  }
}

///|
/// 写入符号。
pub fn encode_symbol(encoder : Encoder, value : @sem.Symbol) -> Unit {
  encoder.string(value.pkg)
  encoder.string(value.name)
  encoder.string(value.display_name)
  encode_symbol_kind(encoder, value.kind)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
  encoder.optional(value.ty, encode_type)
}

///|
/// 读取符号。
pub fn decode_symbol(decoder : Decoder) -> @sem.Symbol {
  let pkg = decoder.string()
  let name = decoder.string()
  let display_name = decoder.string()
  let kind = decode_symbol_kind(decoder)
  let visibility = decode_visibility(decoder)
  let meta = decode_meta(decoder)
  { pkg, name, display_name, kind, visibility, meta, ty: decoder.optional(decode_type) }
}

///|
/// 写入构造子引用。
pub fn encode_constructor_ref(
  encoder : Encoder,
  value : @sem.ConstructorRef,
) -> Unit {
  encoder.string(value.pkg)
  encode_named_type_id(encoder, value.enum_id)
  encoder.string(value.name)
  encoder.string(value.display_name)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取构造子引用。
pub fn decode_constructor_ref(decoder : Decoder) -> @sem.ConstructorRef {
  let pkg = decoder.string()
  let enum_id = decode_named_type_id(decoder)
  let name = decoder.string()
  let display_name = decoder.string()
  let visibility = decode_visibility(decoder)
  { pkg, enum_id, name, display_name, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入 trait 信息。
pub fn encode_trait_info(encoder : Encoder, value : @sem.TraitInfo) -> Unit {
  encode_named_type_id(encoder, value.id)
  encode_strings(encoder, value.methods)
  encode_meta(encoder, value.meta)
}

///|
/// 读取 trait 信息。
pub fn decode_trait_info(decoder : Decoder) -> @sem.TraitInfo {
  let id = decode_named_type_id(decoder)
  let methods = decode_strings(decoder)
  { id, methods, meta: decode_meta(decoder) }
}

///|
/// 写入包作用域。
pub fn encode_package_scope(encoder : Encoder, value : @sem.PackageScope) -> Unit {
  encoder.string(value.full_name)
  encoder.string(value.module_name)
  encoder.string_map(value.imports)
  encoder.string_map(value.member_aliases)
  encode_string_keyed_map(encoder, value.symbols, encode_symbol)
  encode_string_keyed_map(encoder, value.constructors, encode_constructor_ref)
  encode_string_keyed_map(
    encoder,
    value.constructor_groups,
    (item_encoder, items) => item_encoder.array(items, encode_constructor_ref),
  )
  encode_string_keyed_map(
    encoder,
    value.enum_variants,
    (item_encoder, items) => item_encoder.array(items, encode_constructor_ref),
  )
  encode_string_keyed_map(encoder, value.traits, encode_trait_info)
}

///|
/// 读取包作用域。
pub fn decode_package_scope(decoder : Decoder) -> @sem.PackageScope {
  let full_name = decoder.string()
  let module_name = decoder.string()
  let imports = decoder.string_map()
  let member_aliases = decoder.string_map()
  let symbols = decode_string_keyed_map(decoder, decode_symbol)
  let constructors = decode_string_keyed_map(decoder, decode_constructor_ref)
  let constructor_groups = decode_string_keyed_map(
    decoder,
    (inner) => inner.array(decode_constructor_ref),
  )
  let enum_variants = decode_string_keyed_map(
    decoder,
    (inner) => inner.array(decode_constructor_ref),
  )
  let traits = decode_string_keyed_map(decoder, decode_trait_info)
  {
    full_name,
    module_name,
    imports,
    member_aliases,
    symbols,
    constructors,
    constructor_groups,
    enum_variants,
    traits,
  }
}

///|
/// 写入符号表。
pub fn encode_symbol_table(encoder : Encoder, value : @sem.SymbolTable) -> Unit {
  encoder.string_array_map(value.modules)
  encode_string_keyed_map(encoder, value.packages, encode_package_scope)
  encode_strings(encoder, value.package_order)
}

///|
/// 读取符号表。
pub fn decode_symbol_table(decoder : Decoder) -> @sem.SymbolTable {
  let modules = decoder.string_array_map()
  let packages = decode_string_keyed_map(decoder, decode_package_scope)
  { modules, packages, package_order: decode_strings(decoder) }
}

///|
/// 写入语义分析产物，含类型化语法树。
pub fn encode_package_semantic(
  encoder : Encoder,
  value : @sem.SemanticOutput,
) -> Unit {
  encoder.boolean(value.success)
  encoder.string(value.typed_syntax_tree.package_name)
  encode_package_node(encoder, value.typed_syntax_tree.package_node)
  encoder.array(value.typed_syntax_tree.declarations, encode_typed_declaration_summary)
  encode_func_type_map(encoder, value.typed_syntax_tree.functions)
  encode_type_map(encoder, value.typed_syntax_tree.globals)
  encode_named_type_map(encoder, value.typed_syntax_tree.types)
  encode_struct_info_map(encoder, value.typed_syntax_tree.structs)
  encode_enum_info_map(encoder, value.typed_syntax_tree.enums)
  encode_checked_declarations(encoder, value.checked_declarations)
  encoder.array(value.test_declarations, encode_test_declaration_summary)
  encode_symbol_table(encoder, value.symbol_table)
  encode_type_map(encoder, value.type_table)
  encoder.array(value.builtin_rules, encode_builtin_type_rule)
  encoder.string(@iface.interface_summary_to_text(value.interface_summary))
  encode_strings(encoder, value.dependencies)
  encode_strings(encoder, value.initialization_order)
  encoder.array(value.diagnostics, encode_diagnostic)
}

///|
/// 读取语义分析产物，含类型化语法树。
pub fn decode_package_semantic(
  decoder : Decoder,
) -> Result[@sem.SemanticOutput, String] {
  let success = decoder.boolean()
  let package_name = decoder.string()
  let package_node = decode_package_node(decoder)
  let declarations = decoder.array(decode_typed_declaration_summary)
  let functions = decode_func_type_map(decoder)
  let globals = decode_type_map(decoder)
  let types = decode_named_type_map(decoder)
  let structs = decode_struct_info_map(decoder)
  let enums = decode_enum_info_map(decoder)
  let checked_declarations = decode_checked_declarations(decoder)
  let test_declarations = decoder.array(decode_test_declaration_summary)
  let symbol_table = decode_symbol_table(decoder)
  let type_table = decode_type_map(decoder)
  let builtin_rules = decoder.array(decode_builtin_type_rule)
  let summary_text = decoder.string()
  let interface_summary = match @iface.interface_summary_from_text(summary_text) {
    Ok(value) => value
    Err(_) => return Err("编译缓存中的接口摘要无法解析。")
  }
  let dependencies = decode_strings(decoder)
  let initialization_order = decode_strings(decoder)
  let diagnostics = decoder.array(decode_diagnostic)
  let typed_syntax_tree : @sem.TypedSyntaxTree = {
    package_name,
    package_node,
    declarations,
    functions,
    globals,
    types,
    structs,
    enums,
  }
  Ok({
    success,
    typed_syntax_tree,
    checked_declarations,
    test_declarations,
    symbol_table,
    type_table,
    builtin_rules,
    interface_summary,
    dependencies,
    initialization_order,
    diagnostics,
  })
}
