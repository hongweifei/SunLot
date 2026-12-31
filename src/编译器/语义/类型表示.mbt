// SunLot 语义层 · 职责：类型标识、函数类型、核心类型表示、显示文本与结构比较。

///|
/// 整数符号性。Byte 在类型表示中单独表示无符号 8 位标量。
#derive(Eq, Debug)
pub(all) enum IntSignedness {
  Signed
  Unsigned
}

///|
/// 整数位宽。
#derive(Eq, Debug)
pub(all) enum IntWidth {
  Bits8
  Bits16
  Bits32
  Bits64
}

///|
/// 整数类型：符号性与位宽。
#derive(Eq, Debug)
pub(all) struct IntType {
  signedness : IntSignedness
  width : IntWidth
}

///|
/// 浮点宽度。
#derive(Eq, Debug)
pub(all) enum FloatWidth {
  Single
  Double
}

///|
/// 命名类型标识：包全名与统一符号表中的映射名。display_name 保存诊断显示的原始名称。
#derive(Eq, Debug)
pub(all) struct NamedTypeId {
  pkg : String
  name : String
  display_name : String
}

///|
/// 判断命名类型是否为核心内建的迭代器类型（按核心包与类型名识别）。
pub fn is_core_iter_type(id : NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "Iter" || id.display_name == "Iter" ||
      id.name == "Iterator" || id.display_name == "Iterator")
}

///|
/// 判断类型名是否由内建规则或核心抽象类型提供：
/// 内建标量与内建泛型（`Array`、`Map`、`ArrayView` 等），以及遍历协议、
/// 字符串构建器、哈希器等核心抽象类型（`Iter`、`StringBuilder`、`Hasher` 等）。
/// 这类类型名不登记源码声明，只把源码结构体当作字段布局来源。
pub fn is_builtin_mapped_type_name(name : String) -> Bool {
  if is_builtin_type_name(name) {
    return true
  }
  match name {
    "Iter" | "Iterator" | "Iter2" | "Iterator2" | "StringBuilder" | "Hasher" => true
    _ => false
  }
}

///|
/// 判断命名类型是否为核心源位置类型 `SourceLoc`。
/// 该类型在降级层按文本表示，源位置实参即一段位置文本。
pub fn is_source_loc_type_id(id : NamedTypeId) -> Bool {
  id.name == "SourceLoc" || id.display_name == "SourceLoc"
}

///|
/// 判断类型是否为核心源位置类型 `SourceLoc`。
pub fn is_source_loc_type(ty : Type) -> Bool {
  match ty {
    Struct(id) | StructInst(id, _) | Enum(id) | EnumInst(id, _) |
    NamedError(id) | NamedErrorInst(id, _) => is_source_loc_type_id(id)
    _ => false
  }
}

///|
/// 判断包是否属于可声明核心内建同名类型的 MoonBit 核心包。
/// `core/builtin` 只提供语言内建类型声明，不允许源码覆盖内建类型名。
pub fn is_core_builtin_shadow_package(pkg : String) -> Bool {
  pkg != "moonbitlang/core/builtin" &&
    (pkg == "moonbitlang/core" || pkg.has_prefix("moonbitlang/core/"))
}

///|
/// 判断命名类型是否为核心内建字符串构建器类型。
pub fn is_core_string_builder_type(id : NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "StringBuilder" || id.display_name == "StringBuilder")
}

///|
/// 判断命名类型是否为核心内建哈希器类型。
pub fn is_core_hasher_type(id : NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "Hasher" || id.display_name == "Hasher")
}

///|
/// 判断命名类型是否为核心的文本记录器特质。
pub fn is_core_logger_type(id : NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "Logger" || id.display_name == "Logger")
}

///|
/// 命名类型标识的全键，用作类型环境与枚举构造子表的键。
pub fn NamedTypeId::key(self : NamedTypeId) -> String {
  self.pkg + "::" + self.name
}

///|
/// 函数类型。errors 为错误效应集合中的错误类型列表。
#derive(Eq, Debug)
pub(all) struct FuncType {
  params : Array[Type]
  ret : Type
  errors : Array[Type]
}

///|
/// 语义类型。
#derive(Eq, Debug)
pub(all) enum Type {
  Unit
  Bool
  Int(IntType)
  Float(FloatWidth)
  Char
  Text
  Byte
  Bytes
  BigInt
  V128
  Address
  Any
  Json
  Regex
  ErrorType
  NamedError(NamedTypeId)
  Ref(Type)
  Array(Type)
  FixedArray(Type)
  ArrayView(Type)
  ArrayViewMut(Type)
  BytesView
  StringView
  Map(Type, Type)
  Option(Type)
  Result(Type, Type)
  Tuple(Array[Type])
  Func(FuncType)
  Struct(NamedTypeId)
  StructInst(NamedTypeId, Array[Type])
  Enum(NamedTypeId)
  EnumInst(NamedTypeId, Array[Type])
  TraitObject(NamedTypeId)
  TraitObjectInst(NamedTypeId, Array[Type])
  NamedErrorInst(NamedTypeId, Array[Type])
  TypeVar(Int)
  GenericParam(String)
  Bottom
  Range(Type)
  Refined(NamedTypeId, Type)
}

///|
/// 构造记录类型，存在类型实参时生成实例化类型。
pub fn make_struct_type(id : NamedTypeId, args : Array[Type]) -> Type {
  if args.length() == 0 {
    Struct(id)
  } else {
    StructInst(id, args)
  }
}

///|
/// 构造枚举类型，存在类型实参时生成实例化类型。
pub fn make_enum_type(id : NamedTypeId, args : Array[Type]) -> Type {
  if args.length() == 0 {
    Enum(id)
  } else {
    EnumInst(id, args)
  }
}

///|
/// 构造命名错误类型，存在类型实参时生成实例化类型。
pub fn make_named_error_type(id : NamedTypeId, args : Array[Type]) -> Type {
  if args.length() == 0 {
    NamedError(id)
  } else {
    NamedErrorInst(id, args)
  }
}

///|
/// 构造特质对象类型，存在类型实参时生成实例化类型。
pub fn make_trait_object_type(id : NamedTypeId, args : Array[Type]) -> Type {
  if args.length() == 0 {
    TraitObject(id)
  } else {
    TraitObjectInst(id, args)
  }
}

///|
/// 提取实例化命名类型的标识与类型实参；无类型实参的命名类型返回空实参列表。
pub fn named_type_parts(ty : Type) -> (NamedTypeId, Array[Type])? {
  match ty {
    Struct(id) | Enum(id) | TraitObject(id) | NamedError(id) => Some((id, []))
    StructInst(id, args) | EnumInst(id, args) | TraitObjectInst(id, args) |
    NamedErrorInst(id, args) => Some((id, args))
    _ => None
  }
}

///|
/// 取实现方法符号与链接签名使用的规范接收者基名。
/// 内建类型采用核心规范名称，命名类型保留源码显示名称。
pub fn impl_receiver_base(ty : Type) -> String {
  match ty {
    Unit => "Unit"
    Bool => "Bool"
    Int(int_type) => match (int_type.signedness, int_type.width) {
      (Signed, Bits8) => "Int8"
      (Signed, Bits16) => "Int16"
      (Signed, Bits32) => "Int32"
      (Signed, Bits64) => "Int64"
      (Unsigned, Bits8) => "Byte"
      (Unsigned, Bits16) => "UInt16"
      (Unsigned, Bits32) => "UInt32"
      (Unsigned, Bits64) => "UInt64"
    }
    Float(width) => match width {
      Single => "Float"
      Double => "Double"
    }
    Char => "Char"
    Text => "String"
    Byte => "Byte"
    Bytes => "Bytes"
    BigInt => "BigInt"
    V128 => "V128"
    Address => "Address"
    Any => "Any"
    Json => "Json"
    Regex => "Regex"
    ErrorType => "Error"
    NamedError(id) | NamedErrorInst(id, _) => id.display_name
    Ref(_) => "Ref"
    Array(_) => "Array"
    FixedArray(_) => "FixedArray"
    ArrayView(_) => "ArrayView"
    ArrayViewMut(_) => "MutArrayView"
    BytesView => "BytesView"
    StringView => "StringView"
    Map(_, _) => "Map"
    Option(_) => "Option"
    Result(_, _) => "Result"
    Tuple(items) => "Tuple" + items.length().to_string()
    Func(_) => "Function"
    Struct(id) | StructInst(id, _) => id.display_name
    Enum(id) | EnumInst(id, _) => id.display_name
    TraitObject(id) | TraitObjectInst(id, _) => id.display_name
    Refined(id, _) => id.display_name
    TypeVar(_) => "TypeVar"
    GenericParam(name) => name
    Bottom => "Bottom"
    Range(_) => "Range"
  }
}

///|
/// 构造有符号整数类型。
pub fn signed_int(width : IntWidth) -> Type {
  Int({ signedness: Signed, width: width })
}

///|
/// 构造无符号整数类型。
pub fn unsigned_int(width : IntWidth) -> Type {
  Int({ signedness: Unsigned, width: width })
}

///|
/// 整数位宽名称。
pub fn int_width_text(width : IntWidth) -> String {
  match width {
    Bits8 => "8"
    Bits16 => "16"
    Bits32 => "32"
    Bits64 => "64"
  }
}

///|
/// 整数类型中文显示，采用最终规范中的完整类型名。
pub fn int_type_text(int_type : IntType) -> String {
  match (int_type.signedness, int_type.width) {
    (Signed, Bits8) => "八位有符号整数"
    (Signed, Bits16) => "十六位有符号整数"
    (Signed, Bits32) => "整数"
    (Signed, Bits64) => "长整数"
    (Unsigned, Bits8) => "八位无符号整数"
    (Unsigned, Bits16) => "十六位无符号整数"
    (Unsigned, Bits32) => "三十二位无符号整数"
    (Unsigned, Bits64) => "六十四位无符号整数"
  }
}

///|
/// 用分隔符连接字符串数组。
pub fn join_text(parts : Array[String], separator : String) -> String {
  let mut result = ""
  let mut first = true
  for part in parts {
    if !first {
      result = result + separator
    }
    result = result + part
    first = false
  }
  result
}

///|
/// 类型的中文显示，写入诊断信息。
pub fn type_text(ty : Type) -> String {
  match ty {
    Unit => "空"
    Bool => "真伪"
    Int(int_type) => int_type_text(int_type)
    Float(Single) => "单精度数值"
    Float(Double) => "数值"
    Char => "字符"
    Text => "文本"
    Byte => "字节"
    Bytes => "字节串"
    BigInt => "BigInt"
    V128 => "128 位向量"
    Address => "地址"
    Any => "任意"
    Json => "数据"
    Regex => "正则"
    ErrorType => "错误"
    NamedError(id) => id.display_name
    NamedErrorInst(id, args) => {
      let texts : Array[String] = []
      for arg in args {
        texts.push(type_text(arg))
      }
      id.display_name + "[" + join_text(texts, ", ") + "]"
    }
    Ref(inner) => "引用[" + type_text(inner) + "]"
    Array(elem) => "表[" + type_text(elem) + "]"
    FixedArray(elem) => "定长表[" + type_text(elem) + "]"
    ArrayView(elem) => "表视图[" + type_text(elem) + "]"
    ArrayViewMut(elem) => "可变表视图[" + type_text(elem) + "]"
    BytesView => "字节视图"
    StringView => "文本视图"
    Map(key, value) => "映射[" + type_text(key) + ", " + type_text(value) + "]"
    Option(inner) => "可选[" + type_text(inner) + "]"
    Result(ok, err) => "成败[" + type_text(ok) + ", " + type_text(err) + "]"
    Tuple(elements) => {
      let texts : Array[String] = []
      for elem in elements {
        texts.push(type_text(elem))
      }
      "元组[" + join_text(texts, ", ") + "]"
    }
    Func(func_type) => {
      let texts : Array[String] = []
      for param in func_type.params {
        texts.push(type_text(param))
      }
      let base = "函数类型接受(" + join_text(texts, ", ") + ")，返回 " +
        type_text(func_type.ret)
      if func_type.errors.length() == 0 {
        base
      } else {
        let errors : Array[String] = []
        for err in func_type.errors {
          errors.push(type_text(err))
        }
        base + "，可能失败于 " + join_text(errors, "、")
      }
    }
    Struct(id) => id.display_name
    StructInst(id, args) => {
      let texts : Array[String] = []
      for arg in args {
        texts.push(type_text(arg))
      }
      id.display_name + "[" + join_text(texts, ", ") + "]"
    }
    Enum(id) => id.display_name
    EnumInst(id, args) => {
      let texts : Array[String] = []
      for arg in args {
        texts.push(type_text(arg))
      }
      id.display_name + "[" + join_text(texts, ", ") + "]"
    }
    TraitObject(id) => id.display_name
    TraitObjectInst(id, args) => {
      let texts : Array[String] = []
      for arg in args {
        texts.push(type_text(arg))
      }
      id.display_name + "[" + join_text(texts, ", ") + "]"
    }
    TypeVar(id) => "类型变量" + id.to_string()
    GenericParam(name) => name
    Bottom => "底部类型"
    Range(inner) => "范围[" + type_text(inner) + "]"
    Refined(id, _) => id.display_name
  }
}

///|
/// 类型是否含未求解类型变量。
pub fn type_has_var(ty : Type) -> Bool {
  match ty {
    TypeVar(_) => true
    Range(inner) => type_has_var(inner)
    Refined(_, base) => type_has_var(base)
    Ref(inner) => type_has_var(inner)
    Array(elem) => type_has_var(elem)
    FixedArray(elem) => type_has_var(elem)
    ArrayView(elem) => type_has_var(elem)
    ArrayViewMut(elem) => type_has_var(elem)
    Map(key, value) => type_has_var(key) || type_has_var(value)
    Option(inner) => type_has_var(inner)
    Result(ok, err) => type_has_var(ok) || type_has_var(err)
    Tuple(elements) => {
      let mut found = false
      for elem in elements {
        if type_has_var(elem) {
          found = true
        }
      }
      found
    }
    Func(func_type) => {
      let mut found = type_has_var(func_type.ret)
      for param in func_type.params {
        if type_has_var(param) {
          found = true
        }
      }
      for err in func_type.errors {
        if type_has_var(err) {
          found = true
        }
      }
      found
    }
    StructInst(_, args) | EnumInst(_, args) | TraitObjectInst(_, args) |
    NamedErrorInst(_, args) => {
      let mut found = false
      for arg in args {
        if type_has_var(arg) {
          found = true
        }
      }
      found
    }
    _ => false
  }
}

///|
/// 结构化类型相等判断。类型变量按编号比较，命名类型按包全名与映射名比较。
pub fn type_equal(left : Type, right : Type) -> Bool {
  match (left, right) {
    (Unit, Unit) => true
    (Bool, Bool) => true
    (Int(a), Int(b)) => a == b
    (Float(a), Float(b)) => a == b
    (Char, Char) => true
    (Text, Text) => true
    (Byte, Byte) => true
    (Bytes, Bytes) => true
    (BigInt, BigInt) => true
    (V128, V128) => true
    (Address, Address) => true
    (Any, Any) => true
    (Json, Json) => true
    (Regex, Regex) => true
    (ErrorType, ErrorType) => true
    (NamedError(a), NamedError(b)) => a.key() == b.key()
    (Ref(a), Ref(b)) => type_equal(a, b)
    (Array(a), Array(b)) => type_equal(a, b)
    (FixedArray(a), FixedArray(b)) => type_equal(a, b)
    (ArrayView(a), ArrayView(b)) => type_equal(a, b)
    (ArrayViewMut(a), ArrayViewMut(b)) => type_equal(a, b)
    (BytesView, BytesView) => true
    (StringView, StringView) => true
    (Map(k1, v1), Map(k2, v2)) => type_equal(k1, k2) && type_equal(v1, v2)
    (Option(a), Option(b)) => type_equal(a, b)
    (Result(ok1, err1), Result(ok2, err2)) => type_equal(ok1, ok2) &&
      type_equal(err1, err2)
    (Tuple(a), Tuple(b)) => {
      if a.length() != b.length() {
        false
      } else {
        let mut same = true
        for i in 0..<a.length() {
          if !type_equal(a[i], b[i]) {
            same = false
          }
        }
        same
      }
    }
    (Func(a), Func(b)) => {
      if a.params.length() != b.params.length() ||
        a.errors.length() != b.errors.length() {
        false
      } else {
        let mut same = type_equal(a.ret, b.ret)
        for i in 0..<a.params.length() {
          if !type_equal(a.params[i], b.params[i]) {
            same = false
          }
        }
        for i in 0..<a.errors.length() {
          if !type_equal(a.errors[i], b.errors[i]) {
            same = false
          }
        }
        same
      }
    }
    (Struct(a), Struct(b)) => a.key() == b.key()
    (StructInst(a, xs), StructInst(b, ys)) =>
      a.key() == b.key() && type_array_equal(xs, ys)
    (Enum(a), Enum(b)) => a.key() == b.key()
    (EnumInst(a, xs), EnumInst(b, ys)) =>
      a.key() == b.key() && type_array_equal(xs, ys)
    (TraitObject(a), TraitObject(b)) => a.key() == b.key()
    (TraitObjectInst(a, xs), TraitObjectInst(b, ys)) =>
      a.key() == b.key() && type_array_equal(xs, ys)
    (NamedErrorInst(a, xs), NamedErrorInst(b, ys)) =>
      a.key() == b.key() && type_array_equal(xs, ys)
    (Range(a), Range(b)) => type_equal(a, b)
    (Refined(a, ab), Refined(b, bb)) =>
      a.key() == b.key() && type_equal(ab, bb)
    (TypeVar(a), TypeVar(b)) => a == b
    (GenericParam(a), GenericParam(b)) => a == b
    (Bottom, Bottom) => true
    _ => false
  }
}

///|
/// 逐项比较类型数组。
fn type_array_equal(left : Array[Type], right : Array[Type]) -> Bool {
  if left.length() != right.length() {
    false
  } else {
    let mut same = true
    for i in 0..<left.length() {
      if !type_equal(left[i], right[i]) {
        same = false
      }
    }
    same
  }
}
