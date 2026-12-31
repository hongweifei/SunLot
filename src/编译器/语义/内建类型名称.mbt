// SunLot 语义层 · 职责：内建类型与构造子的规范名称解析。

///|
/// 内建泛型类型种类。
#derive(Eq, Debug)
pub(all) enum BuiltinGeneric {
  ArrayKind
  FixedArrayKind
  ArrayViewKind
  ArrayViewMutKind
  MapKind
  OptionKind
  ResultKind
  RefKind
}

///|
/// 解析非泛型内建类型名称。
pub fn resolve_builtin_scalar_type(name : String) -> Type? {
  match name {
    "空" | "Unit" => Some(Unit)
    "真伪" | "布尔" | "Bool" => Some(Bool)
    "八位有符号整数" | "Int8" => Some(signed_int(Bits8))
    "十六位有符号整数" | "Int16" => Some(signed_int(Bits16))
    "整数" | "Int32" | "Int" => Some(signed_int(Bits32))
    "长整数" | "Int64" => Some(signed_int(Bits64))
    "十六位无符号整数" | "UInt16" => Some(unsigned_int(Bits16))
    "三十二位无符号整数" | "UInt32" | "UInt" => Some(unsigned_int(Bits32))
    "六十四位无符号整数" | "UInt64" => Some(unsigned_int(Bits64))
    "单精度数值" | "Float" => Some(Float(Single))
    "数值" | "Double" => Some(Float(Double))
    "字符" | "Char" => Some(Char)
    "文本" | "String" => Some(Text)
    "八位无符号整数" | "字节" | "Byte" => Some(Byte)
    "字节串" | "Bytes" => Some(Bytes)
    "字节视图" | "BytesView" => Some(BytesView)
    "文本视图" | "StringView" => Some(StringView)
    "128 位向量" | "128位向量" | "向量" | "V128" => Some(V128)
    "地址" | "Address" => Some(Address)
    "任意" | "Any" => Some(Any)
    "错误" | "Error" | "Failure" => Some(ErrorType)
    "数据" | "Json" => Some(Json)
    "正则" | "Regex" => Some(Regex)
    "BigInt" => Some(BigInt)
    _ => None
  }
}

///|
/// 解析内建泛型类型名称。
pub fn resolve_builtin_generic(name : String) -> BuiltinGeneric? {
  match name {
    "表" | "Array" => Some(ArrayKind)
    "定长表" | "FixedArray" | "UninitializedArray" => Some(FixedArrayKind)
    "数组视图" | "表视图" | "ArrayView" | "ReadOnlyArray" => Some(ArrayViewKind)
    "可变数组视图" | "可变表视图" | "ArrayViewMut" | "MutArrayView" =>
      Some(ArrayViewMutKind)
    "映射" | "Map" => Some(MapKind)
    "可选" | "Option" => Some(OptionKind)
    "成败" | "Result" => Some(ResultKind)
    "引用" | "Ref" => Some(RefKind)
    _ => None
  }
}

///|
/// 泛型类型所需类型实参数量。
///|
/// 判断名称是否为内建错误类型名（`Error` 及其中文别名）。
pub fn is_builtin_error_type_name(name : String) -> Bool {
  match resolve_builtin_scalar_type(name) {
    Some(ErrorType) => true
    _ => false
  }
}

pub fn builtin_generic_arity(kind : BuiltinGeneric) -> Int {
  match kind {
    ArrayKind | FixedArrayKind | ArrayViewKind | ArrayViewMutKind |
    OptionKind | RefKind => 1
    MapKind | ResultKind => 2
  }
}

///|
/// 按内建泛型种类与类型实参构造容器类型。
pub fn make_builtin_generic_type(
  kind : BuiltinGeneric,
  args : Array[Type],
) -> Type {
  let first = if args.length() > 0 { args[0] } else { Any }
  let second = if args.length() > 1 { args[1] } else { Any }
  match kind {
    ArrayKind => Type::Array(first)
    FixedArrayKind => Type::FixedArray(first)
    ArrayViewKind => Type::ArrayView(first)
    ArrayViewMutKind => Type::ArrayViewMut(first)
    MapKind => Type::Map(first, second)
    OptionKind => Type::Option(first)
    ResultKind => Type::Result(first, second)
    RefKind => Type::Ref(first)
  }
}

///|
/// 名称是否为内建类型名（含泛型容器）。
pub fn is_builtin_type_name(name : String) -> Bool {
  match resolve_builtin_scalar_type(name) {
    Some(_) => true
    None => match resolve_builtin_generic(name) {
      Some(_) => true
      None => false
    }
  }
}

///|
/// 内置构造子种类。
#derive(Eq, Debug)
pub(all) enum BuiltinConstructor {
  OptionSome
  OptionNone
  ResultOk
  ResultErr
  FailureCtor
}

///|
/// 解析内置构造子名称。
pub fn resolve_builtin_constructor(name : String) -> BuiltinConstructor? {
  match name {
    "有值" | "Some" => Some(OptionSome)
    "无值" | "None" => Some(OptionNone)
    "成功" | "Ok" | "Success" => Some(ResultOk)
    "失败" | "Err" => Some(ResultErr)
    "报错" | "Failure" => Some(FailureCtor)
    _ => None
  }
}

///|
/// 是否为保留的内置构造子名称，作为声明冲突检查的依据。
pub fn is_builtin_constructor_name(name : String) -> Bool {
  match resolve_builtin_constructor(name) {
    Some(_) => true
    None => false
  }
}
