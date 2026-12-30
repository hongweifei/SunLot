// SunLot 语义层 · 职责：接口摘要 SUNI2 文本记号读取、类型解码与摘要结构解析。

///|
/// 接口摘要记号读取器。
struct SummaryTokenReader {
  chars : Array[Char]
  mut pos : Int
}

///|
/// 创建记号读取器。
fn SummaryTokenReader::new(text : String) -> SummaryTokenReader {
  { chars: text.to_array(), pos: 0 }
}

///|
/// 读取下一个长度前缀记号。
fn SummaryTokenReader::read_token(
  self : SummaryTokenReader,
) -> String raise SemanticError {
  while self.pos < self.chars.length() {
    let c = self.chars[self.pos]
    if c == ' ' || c == '\n' || c == '\r' || c == '\t' {
      self.pos = self.pos + 1
    } else {
      break
    }
  }
  if self.pos >= self.chars.length() {
    raise api_summary_error("缺少预期记号")
  }
  let mut length = 0
  let mut digits = 0
  while self.pos < self.chars.length() && self.chars[self.pos] != ':' {
    let c = self.chars[self.pos]
    let code = c.to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      raise api_summary_error("记号长度字段包含非数字字符")
    }
    length = length * 10 + (code - '0'.to_int())
    digits = digits + 1
    self.pos = self.pos + 1
  }
  if self.pos >= self.chars.length() || digits == 0 {
    raise api_summary_error("记号缺少长度分隔冒号")
  }
  self.pos = self.pos + 1
  if self.pos + length > self.chars.length() {
    raise api_summary_error("记号长度超过摘要文本剩余长度")
  }
  let slice = self.chars[self.pos:self.pos + length]
  self.pos = self.pos + length
  String::from_array(slice)
}

///|
/// 将记号解析为非负整数。
fn api_parse_int(token : String) -> Int raise SemanticError {
  if token.length() == 0 {
    raise api_summary_error("需要整数记号，实际为空")
  }
  let chars = token.to_array()
  let mut value = 0
  let mut index = 0
  let mut negative = false
  if chars[0] == '-' {
    negative = true
    index = 1
  }
  if index >= chars.length() {
    raise api_summary_error("需要整数记号，实际为负号")
  }
  while index < chars.length() {
    let code = chars[index].to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      raise api_summary_error("需要整数记号，实际包含非数字字符")
    }
    value = value * 10 + (code - '0'.to_int())
    index = index + 1
  }
  if negative { -value } else { value }
}

///|
/// 读取非负整数。
fn SummaryTokenReader::read_int(self : SummaryTokenReader) -> Int raise SemanticError {
  api_parse_int(self.read_token())
}

///|
/// 读取布尔值。
fn SummaryTokenReader::read_bool(self : SummaryTokenReader) -> Bool raise SemanticError {
  let token = self.read_token()
  if token == "1" {
    true
  } else if token == "0" {
    false
  } else {
    raise api_summary_error("布尔记号必须为 0 或 1")
  }
}

///|
/// 读取可选文本。
fn SummaryTokenReader::read_optional_string(
  self : SummaryTokenReader,
) -> String? raise SemanticError {
  if self.read_bool() {
    Some(self.read_token())
  } else {
    None
  }
}

///|
/// 读取字符串列表。
fn SummaryTokenReader::read_strings(
  self : SummaryTokenReader,
) -> Array[String] raise SemanticError {
  let count = self.read_int()
  if count < 0 {
    raise api_summary_error("列表长度不能为负数")
  }
  let result : Array[String] = []
  for _ in 0..<count {
    result.push(self.read_token())
  }
  result
}

///|
/// 读取可见性。
fn SummaryTokenReader::read_visibility(
  self : SummaryTokenReader,
) -> @ast.Visibility raise SemanticError {
  let token = self.read_token()
  match token {
    "private" => @ast.Visibility::Private
    "public" => @ast.Visibility::Public
    "public_all" => @ast.Visibility::PublicAll
    "public_open" => @ast.Visibility::PublicOpen
    _ => raise api_summary_error("未知可见性记号：“" + token + "”")
  }
}

///|
/// 读取命名类型标识。
fn SummaryTokenReader::read_named_id(
  self : SummaryTokenReader,
) -> NamedTypeId raise SemanticError {
  {
    pkg: self.read_token(),
    name: self.read_token(),
    display_name: self.read_token(),
  }
}

///|
/// 读取类型列表。
fn SummaryTokenReader::read_types(
  self : SummaryTokenReader,
) -> Array[Type] raise SemanticError {
  let count = self.read_int()
  if count < 0 {
    raise api_summary_error("类型列表长度不能为负数")
  }
  let result : Array[Type] = []
  for _ in 0..<count {
    result.push(self.read_type())
  }
  result
}

///|
/// 读取语义类型。
fn SummaryTokenReader::read_type(
  self : SummaryTokenReader,
) -> Type raise SemanticError {
  let tag = self.read_token()
  match tag {
    "Unit" => Unit
    "Bool" => Bool
    "Int" => {
      let signedness = match self.read_token() {
        "Signed" => IntSignedness::Signed
        "Unsigned" => IntSignedness::Unsigned
        _ => raise api_summary_error("未知整数符号性")
      }
      let width = match self.read_token() {
        "Bits8" => IntWidth::Bits8
        "Bits16" => IntWidth::Bits16
        "Bits32" => IntWidth::Bits32
        "Bits64" => IntWidth::Bits64
        _ => raise api_summary_error("未知整数位宽")
      }
      Int({ signedness: signedness, width: width })
    }
    "Float" => {
      let width = match self.read_token() {
        "Single" => FloatWidth::Single
        "Double" => FloatWidth::Double
        _ => raise api_summary_error("未知浮点位宽")
      }
      Float(width)
    }
    "Char" => Char
    "Text" => Text
    "Byte" => Byte
    "Bytes" => Bytes
    "BigInt" => BigInt
    "V128" => V128
    "Address" => Address
    "Any" => Any
    "Json" => Json
    "Regex" => Regex
    "ErrorType" => ErrorType
    "NamedError" => NamedError(self.read_named_id())
    "NamedErrorInst" => {
      let id = self.read_named_id()
      let args = self.read_types()
      NamedErrorInst(id, args)
    }
    "Ref" => Ref(self.read_type())
    "Array" => Array(self.read_type())
    "FixedArray" => FixedArray(self.read_type())
    "ArrayView" => ArrayView(self.read_type())
    "ArrayViewMut" => ArrayViewMut(self.read_type())
    "BytesView" => BytesView
    "StringView" => StringView
    "Map" => {
      let key = self.read_type()
      let value = self.read_type()
      Map(key, value)
    }
    "Option" => Option(self.read_type())
    "Result" => {
      let ok = self.read_type()
      let err = self.read_type()
      Result(ok, err)
    }
    "Tuple" => Tuple(self.read_types())
    "Func" => {
      let params = self.read_types()
      let ret = self.read_type()
      let errors = self.read_types()
      Func({ params: params, ret: ret, errors: errors })
    }
    "Struct" => Struct(self.read_named_id())
    "StructInst" => {
      let id = self.read_named_id()
      let args = self.read_types()
      StructInst(id, args)
    }
    "Enum" => Enum(self.read_named_id())
    "EnumInst" => {
      let id = self.read_named_id()
      let args = self.read_types()
      EnumInst(id, args)
    }
    "TraitObject" => TraitObject(self.read_named_id())
    "TraitObjectInst" => {
      let id = self.read_named_id()
      let args = self.read_types()
      TraitObjectInst(id, args)
    }
    "TypeVar" => TypeVar(self.read_int())
    "GenericParam" => GenericParam(self.read_token())
    "Bottom" => Bottom
    "Range" => Range(self.read_type())
    "Refined" => {
      let id = self.read_named_id()
      let base = self.read_type()
      Refined(id, base)
    }
    _ => raise api_summary_error("未知类型记号：“" + tag + "”")
  }
}

///|
/// 读取字段摘要。
fn SummaryTokenReader::read_field_summary(
  self : SummaryTokenReader,
) -> InterfaceFieldSummary raise SemanticError {
  {
    name: self.read_token(),
    ty: self.read_type(),
    mutable: self.read_bool(),
    visibility: self.read_visibility(),
    type_text: self.read_token(),
  }
}

///|
/// 读取字段摘要列表。
fn SummaryTokenReader::read_field_summaries(
  self : SummaryTokenReader,
) -> Array[InterfaceFieldSummary] raise SemanticError {
  let count = self.read_int()
  if count < 0 {
    raise api_summary_error("字段列表长度不能为负数")
  }
  let result : Array[InterfaceFieldSummary] = []
  for _ in 0..<count {
    result.push(self.read_field_summary())
  }
  result
}

///|
/// 读取构造子摘要。
fn SummaryTokenReader::read_variant_summary(
  self : SummaryTokenReader,
) -> InterfaceVariantSummary raise SemanticError {
  let name = self.read_token()
  let symbol_name = self.read_token()
  let payload = match self.read_token() {
    "unit" => InterfacePayloadSummary::PayloadUnit
    "tuple" => InterfacePayloadSummary::PayloadTuple(self.read_types())
    "record" => InterfacePayloadSummary::PayloadRecord(self.read_field_summaries())
    _ => raise api_summary_error("未知构造子载荷记号")
  }
  let signature = self.read_token()
  {
    name: name,
    symbol_name: symbol_name,
    payload: payload,
    signature: signature,
  }
}

///|
/// 读取类型摘要。
fn SummaryTokenReader::read_type_summary(
  self : SummaryTokenReader,
) -> InterfaceTypeSummary raise SemanticError {
  let name = self.read_token()
  let symbol_name = self.read_token()
  let kind = self.read_token()
  let type_params = self.read_strings()
  let derives = self.read_strings()
  let visibility = self.read_visibility()
  let fields = self.read_field_summaries()
  let variant_count = self.read_int()
  if variant_count < 0 {
    raise api_summary_error("构造子列表长度不能为负数")
  }
  let variants : Array[InterfaceVariantSummary] = []
  for _ in 0..<variant_count {
    variants.push(self.read_variant_summary())
  }
  let base_type = if self.read_bool() { Some(self.read_type()) } else { None }
  let alias_target = if self.read_bool() { Some(self.read_type()) } else { None }
  let signature = self.read_token()
  {
    name: name,
    symbol_name: symbol_name,
    kind: kind,
    type_params: type_params,
    derives: derives,
    visibility: visibility,
    fields: fields,
    variants: variants,
    base_type: base_type,
    alias_target: alias_target,
    signature: signature,
  }
}

///|
/// 读取可选字符串列表。
fn SummaryTokenReader::read_optional_strings(
  self : SummaryTokenReader,
) -> Array[String?] raise SemanticError {
  let count = self.read_int()
  if count < 0 {
    raise api_summary_error("可选字符串列表长度不能为负数")
  }
  let result : Array[String?] = []
  for _ in 0..<count {
    result.push(self.read_optional_string())
  }
  result
}

///|
/// 读取外部符号名。
fn SummaryTokenReader::read_extern_name(
  self : SummaryTokenReader,
) -> @ast.ExternName? raise SemanticError {
  if self.read_bool() {
    let library = self.read_token()
    let symbol = self.read_token()
    Some({ library: library, symbol: symbol })
  } else {
    None
  }
}

///|
/// 读取方法摘要。
fn SummaryTokenReader::read_method_summary(
  self : SummaryTokenReader,
) -> InterfaceMethodSummary raise SemanticError {
  {
    name: self.read_token(),
    type_params: self.read_strings(),
    param_types: self.read_types(),
    param_labels: self.read_optional_strings(),
    param_kinds: self.read_strings(),
    return_type: self.read_type(),
    error_effects: self.read_types(),
    signature: self.read_token(),
    intrinsic: self.read_optional_string(),
    extern_name: self.read_extern_name(),
  }
}

///|
/// 读取函数摘要。
fn SummaryTokenReader::read_function_summary(
  self : SummaryTokenReader,
) -> InterfaceFunctionSummary raise SemanticError {
  {
    name: self.read_token(),
    symbol_name: self.read_token(),
    type_params: self.read_strings(),
    param_types: self.read_types(),
    param_labels: self.read_optional_strings(),
    param_kinds: self.read_strings(),
    return_type: self.read_type(),
    error_effects: self.read_types(),
    signature: self.read_token(),
    intrinsic: self.read_optional_string(),
    extern_name: self.read_extern_name(),
  }
}

///|
/// 从 `.suni` 文本解析接口摘要。
pub fn interface_summary_from_text(
  text : String,
) -> Result[InterfaceSummary, Array[@pub.Diagnostic]] {
  try {
    let reader = SummaryTokenReader::new(text)
    let header = reader.read_token()
    if header != "SUNI2" {
      raise api_summary_error("不支持的接口摘要格式版本：“" + header + "”")
    }
    let module_name = reader.read_token()
    let package_name = reader.read_token()
    let package_path = reader.read_token()
    let interface_version = reader.read_token()
    if interface_version != "2" {
      raise api_summary_error(
        "接口摘要版本必须为 2，实际为：" + interface_version,
      )
    }
    let digest = reader.read_token()
    let dependencies = reader.read_strings()
    let function_count = reader.read_int()
    if function_count < 0 {
      raise api_summary_error("函数列表长度不能为负数")
    }
    let functions : Array[InterfaceFunctionSummary] = []
    for _ in 0..<function_count {
      functions.push(reader.read_function_summary())
    }
    let value_count = reader.read_int()
    if value_count < 0 {
      raise api_summary_error("值列表长度不能为负数")
    }
    let values : Array[InterfaceValueSummary] = []
    for _ in 0..<value_count {
      values.push({
        name: reader.read_token(),
        symbol_name: reader.read_token(),
        kind: reader.read_token(),
        ty: reader.read_type(),
        mutable: reader.read_bool(),
        visibility: reader.read_visibility(),
        signature: reader.read_token(),
      })
    }
    let type_count = reader.read_int()
    if type_count < 0 {
      raise api_summary_error("类型列表长度不能为负数")
    }
    let types : Array[InterfaceTypeSummary] = []
    for _ in 0..<type_count {
      types.push(reader.read_type_summary())
    }
    let error_count = reader.read_int()
    if error_count < 0 {
      raise api_summary_error("错误类型列表长度不能为负数")
    }
    let error_types : Array[InterfaceTypeSummary] = []
    for _ in 0..<error_count {
      error_types.push(reader.read_type_summary())
    }
    let trait_count = reader.read_int()
    if trait_count < 0 {
      raise api_summary_error("特质列表长度不能为负数")
    }
    let traits : Array[InterfaceTraitSummary] = []
    for _ in 0..<trait_count {
      let name = reader.read_token()
      let symbol_name = reader.read_token()
      let type_params = reader.read_strings()
      let method_count = reader.read_int()
      if method_count < 0 {
        raise api_summary_error("特质方法列表长度不能为负数")
      }
      let methods : Array[InterfaceMethodSummary] = []
      for _ in 0..<method_count {
        methods.push(reader.read_method_summary())
      }
      let visibility = reader.read_visibility()
      let signature = reader.read_token()
      traits.push({
        name: name,
        symbol_name: symbol_name,
        type_params: type_params,
        methods: methods,
        visibility: visibility,
        signature: signature,
      })
    }
    let impl_count = reader.read_int()
    if impl_count < 0 {
      raise api_summary_error("实现列表长度不能为负数")
    }
    let impls : Array[InterfaceImplSummary] = []
    for _ in 0..<impl_count {
      let trait_name = reader.read_optional_string()
      let trait_package = reader.read_optional_string()
      let impl_type_params = reader.read_strings()
      let trait_arguments = reader.read_types()
      let for_type = reader.read_type()
      let method_count = reader.read_int()
      if method_count < 0 {
        raise api_summary_error("实现方法列表长度不能为负数")
      }
      let methods : Array[InterfaceMethodSummary] = []
      for _ in 0..<method_count {
        methods.push(reader.read_method_summary())
      }
      let signature = reader.read_token()
      impls.push({
        trait_name: trait_name,
        trait_package: trait_package,
        type_params: impl_type_params,
        trait_arguments: trait_arguments,
        for_type: for_type,
        methods: methods,
        signature: signature,
      })
    }
    let summary : InterfaceSummary = {
      module_name: module_name,
      package_name: package_name,
      package_path: package_path,
      interface_version: interface_version,
      dependencies: dependencies,
      functions: functions,
      values: values,
      types: types,
      error_types: error_types,
      traits: traits,
      impls: impls,
      digest: digest,
    }
    let problems = validate_interface_summary(summary)
    if problems.length() > 0 {
      Err(problems)
    } else {
      Ok(summary)
    }
  } catch {
    SemanticError(diag) => Err([diag])
  }
}
