/// SunLot 中间表示的类型系统。
///
/// 类型分为标量类型、受管理引用类型、原始指针与聚合类型。
/// 受管理引用类型在机器层统一表示为指向堆对象的指针，由引用计数管理；
/// 引用计数追踪覆盖受管理引用；原始指针按机器字保存。

/// 命名类型编号。
pub type TypeId = Int

/// 整数符号性。
#derive(Eq)
pub(all) enum Signedness {
  Signed
  Unsigned
}

/// 整数位宽。
#derive(Eq)
pub(all) enum IntWidth {
  I8
  I16
  I32
  I64
}

/// 浮点位宽。
#derive(Eq)
pub(all) enum FloatWidth {
  F32
  F64
}

/// 中间表示的值类型。
pub(all) enum Ty {
  TUnit
  TBool
  TInt(IntWidth, Signedness)
  TFloat(FloatWidth)
  TChar
  TText
  TBytes
  TRawPtr
  TRef(TypeId)
  TArray(Ty)
  TFixedArray(Ty, Int)
  TTable(Ty, Ty)
  TMap(Ty, Ty)
  TTuple(Array[Ty])
  TStruct(TypeId)
  TEnum(TypeId)
  TError(Option[TypeId])
  TFunc(Array[Ty], Ty, Array[TypeId])
  TErrorResult(Ty, Array[TypeId])
}

/// 常用类型简写。
pub fn ty_i32() -> Ty {
  TInt(I32, Signed)
}

pub fn ty_i64() -> Ty {
  TInt(I64, Signed)
}

pub fn ty_u32() -> Ty {
  TInt(I32, Unsigned)
}

pub fn ty_u64() -> Ty {
  TInt(I64, Unsigned)
}

pub fn ty_f64() -> Ty {
  TFloat(F64)
}

/// 判断整数符号性是否为有符号。
pub fn is_signed(s : Signedness) -> Bool {
  match s {
    Signed => true
    Unsigned => false
  }
}

/// 返回整数位宽的位数。
pub fn int_width_bits(w : IntWidth) -> Int {
  match w {
    I8 => 8
    I16 => 16
    I32 => 32
    I64 => 64
  }
}

/// 返回浮点位宽的位数。
pub fn float_width_bits(w : FloatWidth) -> Int {
  match w {
    F32 => 32
    F64 => 64
  }
}

/// 判断类型是否属于受管理引用类型。
/// 受管理对象由引用计数维护生存期，槽位需要根标志并在安全点进入根映射。
pub fn is_managed(ty : Ty) -> Bool {
  match ty {
    TText | TBytes | TArray(_) | TFixedArray(_, _) | TTable(_, _) | TMap(_, _)
    | TTuple(_) | TStruct(_) | TEnum(_) | TError(_) | TFunc(_, _, _)
    | TErrorResult(_, _) | TRef(_) => true
    _ => false
  }
}

/// 判断类型是否为整数类型。
pub fn is_integer(ty : Ty) -> Bool {
  match ty {
    TInt(_, _) => true
    _ => false
  }
}

/// 判断类型是否为浮点类型。
pub fn is_float(ty : Ty) -> Bool {
  match ty {
    TFloat(_) => true
    _ => false
  }
}

/// 判断类型是否为标量类型；标量按机器字直接传递，引用计数追踪覆盖受管理引用。
pub fn is_scalar(ty : Ty) -> Bool {
  match ty {
    TUnit | TBool | TInt(_, _) | TFloat(_) | TChar | TRawPtr => true
    _ => false
  }
}

/// 判断类型是否为聚合类型。
pub fn is_aggregate(ty : Ty) -> Bool {
  match ty {
    TTuple(_) | TStruct(_) | TEnum(_) | TArray(_) | TFixedArray(_, _) | TTable(_, _)
    | TMap(_, _) | TError(_) | TFunc(_, _, _) | TErrorResult(_, _) => true
    _ => false
  }
}

/// 返回类型的语义字节大小；聚合类型需要结合类型描述计算，此处返回指针或字段总长。
pub fn ty_size(ty : Ty) -> Int {
  match ty {
    TUnit => 0
    TBool => 1
    TInt(w, _) => int_width_bits(w) / 8
    TFloat(w) => float_width_bits(w) / 8
    TChar => 4
    TText | TBytes | TRawPtr | TRef(_) | TArray(_) | TFixedArray(_, _)
    | TTable(_, _) | TMap(_, _) | TTuple(_) | TStruct(_) | TEnum(_)
    | TError(_) | TFunc(_, _, _) | TErrorResult(_, _) => 8
  }
}

/// 返回类型的自然对齐字节数。
pub fn ty_align(ty : Ty) -> Int {
  let size = ty_size(ty)
  if size <= 1 {
    1
  } else if size <= 2 {
    2
  } else if size <= 4 {
    4
  } else {
    8
  }
}

/// 返回类型的可读名称。
pub fn ty_name(ty : Ty) -> String {
  match ty {
    TUnit => "单元"
    TBool => "布尔"
    TInt(I8, Signed) => "整数8"
    TInt(I16, Signed) => "整数16"
    TInt(I32, Signed) => "整数32"
    TInt(I64, Signed) => "整数64"
    TInt(I8, Unsigned) => "无符号整数8"
    TInt(I16, Unsigned) => "无符号整数16"
    TInt(I32, Unsigned) => "无符号整数32"
    TInt(I64, Unsigned) => "无符号整数64"
    TFloat(F32) => "单精度浮点数"
    TFloat(F64) => "双精度浮点数"
    TChar => "字符"
    TText => "文本"
    TBytes => "字节串"
    TRawPtr => "原始指针"
    TRef(id) => "引用[" + id.to_string() + "]"
    TArray(elem) => "数组[" + ty_name(elem) + "]"
    TFixedArray(elem, len) => "定长数组[" + ty_name(elem) + "," + len.to_string() + "]"
    TTable(k, v) => "表[" + ty_name(k) + "," + ty_name(v) + "]"
    TMap(k, v) => "映射[" + ty_name(k) + "," + ty_name(v) + "]"
    TTuple(items) => "元组[" + ty_list_name(items) + "]"
    TStruct(id) => "结构体#" + id.to_string()
    TEnum(id) => "枚举#" + id.to_string()
    TError(None) => "错误"
    TError(Some(id)) => "错误#" + id.to_string()
    TFunc(params, ret, _) => "函数[" + ty_list_name(params) + "]->" + ty_name(ret)
    TErrorResult(ok, _) => "错误结果[" + ty_name(ok) + "]"
  }
}

fn ty_list_name(items : Array[Ty]) -> String {
  let mut out = ""
  for i, item in items {
    if i > 0 {
      out = out + ","
    }
    out = out + ty_name(item)
  }
  out
}

/// 判断两个类型是否结构相等。
pub fn ty_equal(a : Ty, b : Ty) -> Bool {
  match (a, b) {
    (TUnit, TUnit) | (TBool, TBool) | (TChar, TChar) | (TText, TText)
    | (TBytes, TBytes) | (TRawPtr, TRawPtr) => true
    (TInt(w1, s1), TInt(w2, s2)) => w1 == w2 && s1 == s2
    (TFloat(w1), TFloat(w2)) => w1 == w2
    (TRef(i), TRef(j)) => i == j
    (TArray(x), TArray(y)) => ty_equal(x, y)
    (TFixedArray(x, n), TFixedArray(y, m)) => n == m && ty_equal(x, y)
    (TTable(k1, v1), TTable(k2, v2)) => ty_equal(k1, k2) && ty_equal(v1, v2)
    (TMap(k1, v1), TMap(k2, v2)) => ty_equal(k1, k2) && ty_equal(v1, v2)
    (TTuple(xs), TTuple(ys)) => ty_list_equal(xs, ys)
    (TStruct(i), TStruct(j)) => i == j
    (TEnum(i), TEnum(j)) => i == j
    (TError(None), TError(None)) => true
    (TError(Some(i)), TError(Some(j))) => i == j
    (TFunc(p1, r1, e1), TFunc(p2, r2, e2)) =>
      ty_list_equal(p1, p2) && ty_equal(r1, r2) && int_list_equal(e1, e2)
    (TErrorResult(t1, e1), TErrorResult(t2, e2)) =>
      ty_equal(t1, t2) && int_list_equal(e1, e2)
    _ => false
  }
}

fn ty_list_equal(xs : Array[Ty], ys : Array[Ty]) -> Bool {
  if xs.length() != ys.length() {
    return false
  }
  for i in 0..<xs.length() {
    if !ty_equal(xs[i], ys[i]) {
      return false
    }
  }
  true
}

fn int_list_equal(xs : Array[Int], ys : Array[Int]) -> Bool {
  if xs.length() != ys.length() {
    return false
  }
  for i in 0..<xs.length() {
    if xs[i] != ys[i] {
      return false
    }
  }
  true
}

/// 判断两个符号性是否相等。
pub fn signedness_equal(a : Signedness, b : Signedness) -> Bool {
  match (a, b) {
    (Signed, Signed) | (Unsigned, Unsigned) => true
    _ => false
  }
}
