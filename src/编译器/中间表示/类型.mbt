/// SunLot 中间表示的类型系统。
///
/// 类型分为标量类型、128 位向量、受管理引用类型、视图与聚合类型。
/// 受管理引用类型在机器层统一表示为指向堆对象的指针，由引用计数管理；
/// 原始指针按目标机器字保存。大小与对齐由目标布局契约计算。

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

/// 128 位向量形状，名称与 MoonBit 核心 SIMD 的通道/位宽一致。
#derive(Eq)
pub(all) enum VecShape {
  V128Bits
  I8x16
  I16x8
  I32x4
  I64x2
  F32x4
  F64x2
}

/// 返回向量形状的总位数。
pub fn vec_shape_bits(shape : VecShape) -> Int {
  let _ = shape
  128
}

/// 返回向量形状的通道数。
pub fn vec_shape_lanes(shape : VecShape) -> Int {
  match shape {
    V128Bits => 1
    I8x16 => 16
    I16x8 => 8
    I32x4 | F32x4 => 4
    I64x2 | F64x2 => 2
  }
}

/// 返回向量形状的规范名称。
pub fn vec_shape_name(shape : VecShape) -> String {
  match shape {
    V128Bits => "v128"
    I8x16 => "i8x16"
    I16x8 => "i16x8"
    I32x4 => "i32x4"
    I64x2 => "i64x2"
    F32x4 => "f32x4"
    F64x2 => "f64x2"
  }
}

/// 表视图可变性。
#derive(Eq)
pub(all) enum ViewMutability {
  ViewReadOnly
  ViewMutable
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
  TVector(VecShape)
  TRawPtr
  /// 裸指针视图：受管理的分配视图（描述符、偏移与可访问长度）。
  TRawView
  TRefCell(Ty)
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
  TOption(Ty)
  TArrayView(Ty, ViewMutability)
  TStringView
  TBytesView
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
    TText | TBytes | TArray(_) | TFixedArray(_, _) | TTable(_, _)
    | TMap(_, _) | TTuple(_) | TStruct(_) | TEnum(_) | TError(_)
    | TFunc(_, _, _) | TErrorResult(_, _) | TOption(_) | TRefCell(_)
    | TArrayView(_, _) | TStringView | TBytesView | TRawView => true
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

/// 判断类型是否为 128 位向量类型。
pub fn is_vector(ty : Ty) -> Bool {
  match ty {
    TVector(_) => true
    _ => false
  }
}

/// 判断类型是否为视图类型。
pub fn is_view(ty : Ty) -> Bool {
  match ty {
    TArrayView(_, _) | TStringView | TBytesView => true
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
    TVector(_) | TTuple(_) | TStruct(_) | TEnum(_) | TArray(_)
    | TFixedArray(_, _) | TTable(_, _) | TMap(_, _) | TError(_)
    | TFunc(_, _, _) | TErrorResult(_, _) | TOption(_) | TRefCell(_)
    | TArrayView(_, _) | TStringView | TBytesView => true
    _ => false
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
    TVector(V128Bits) => "128位向量"
    TVector(shape) => "向量[" + vec_shape_name(shape) + "]"
    TRawPtr => "原始指针"
    TRawView => "裸指针"
    TRefCell(inner) => "引用单元[" + ty_name(inner) + "]"
    TArray(elem) => "数组[" + ty_name(elem) + "]"
    TFixedArray(elem, len) => "定长数组[" + ty_name(elem) + "," + len.to_string() + "]"
    TTable(k, v) => "表[" + ty_name(k) + "," + ty_name(v) + "]"
    TMap(k, v) => "映射[" + ty_name(k) + "," + ty_name(v) + "]"
    TTuple(items) => "元组[" + ty_list_name(items) + "]"
    TStruct(id) => "结构体#" + id.text()
    TEnum(id) => "枚举#" + id.text()
    TError(None) => "错误"
    TError(Some(id)) => "错误#" + id.text()
    TFunc(params, ret, _) => "函数[" + ty_list_name(params) + "]->" + ty_name(ret)
    TErrorResult(ok, _) => "错误结果[" + ty_name(ok) + "]"
    TOption(inner) => "可选[" + ty_name(inner) + "]"
    TArrayView(elem, ViewReadOnly) => "表视图[" + ty_name(elem) + "]"
    TArrayView(elem, ViewMutable) => "可变表视图[" + ty_name(elem) + "]"
    TStringView => "文本视图"
    TBytesView => "字节视图"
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
    | (TBytes, TBytes) | (TStringView, TStringView)
    | (TBytesView, TBytesView) | (TRawPtr, TRawPtr) | (TRawView, TRawView) => true
    (TInt(w1, s1), TInt(w2, s2)) => w1 == w2 && s1 == s2
    (TFloat(w1), TFloat(w2)) => w1 == w2
    (TVector(x), TVector(y)) => x == y
    (TRefCell(x), TRefCell(y)) => ty_equal(x, y)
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
      ty_list_equal(p1, p2) && ty_equal(r1, r2) &&
      type_id_list_equal(e1, e2)
    (TErrorResult(t1, e1), TErrorResult(t2, e2)) =>
      ty_equal(t1, t2) && type_id_list_equal(e1, e2)
    (TOption(x), TOption(y)) => ty_equal(x, y)
    (TArrayView(e1, m1), TArrayView(e2, m2)) => m1 == m2 && ty_equal(e1, e2)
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

fn type_id_list_equal(xs : Array[TypeId], ys : Array[TypeId]) -> Bool {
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
