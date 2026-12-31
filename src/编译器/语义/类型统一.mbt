// SunLot 语义层 · 职责：类型替换统一、范围检查与记录枚举描述结构。

///|
/// 类型变量替换表。
pub(all) struct Subst {
  bindings : Map[Int, Type]
}

///|
/// 新建空替换表。
pub fn Subst::new() -> Subst {
  { bindings: Map([]) }
}

///|
/// 递归应用替换表，得到当前解析后的类型。
pub fn Subst::apply(self : Subst, ty : Type) -> Type {
  match ty {
    TypeVar(id) => {
      // 迭代解引用：变量链可能很长（unify 次数多时），递归解引用会打穿默认栈。
      let resolved = self.deref_var(id)
      match resolved {
        TypeVar(_) => resolved
        _ => {
          // 路径压缩：把该变量直接指向最终类型。
          self.bindings[id] = resolved
          self.apply(resolved)
        }
      }
    }
    Range(inner) => Range(self.apply(inner))
    Refined(id, base) => Refined(id, self.apply(base))
    Ref(inner) => Ref(self.apply(inner))
    Array(elem) => Array(self.apply(elem))
    FixedArray(elem) => FixedArray(self.apply(elem))
    ArrayView(elem) => ArrayView(self.apply(elem))
    ArrayViewMut(elem) => ArrayViewMut(self.apply(elem))
    Map(key, value) => Map(self.apply(key), self.apply(value))
    Option(inner) => Option(self.apply(inner))
    Result(ok, err) => Result(self.apply(ok), self.apply(err))
    Tuple(elements) => {
      let result : Array[Type] = []
      for elem in elements {
        result.push(self.apply(elem))
      }
      Tuple(result)
    }
    Func(func_type) => {
      let params : Array[Type] = []
      for param in func_type.params {
        params.push(self.apply(param))
      }
      let errors : Array[Type] = []
      for err in func_type.errors {
        errors.push(self.apply(err))
      }
      Func({
        params: params,
        ret: self.apply(func_type.ret),
        errors: errors,
      })
    }
    StructInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.apply(arg))
      }
      StructInst(id, mapped)
    }
    EnumInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.apply(arg))
      }
      EnumInst(id, mapped)
    }
    TraitObjectInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.apply(arg))
      }
      TraitObjectInst(id, mapped)
    }
    NamedErrorInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.apply(arg))
      }
      NamedErrorInst(id, mapped)
    }
    _ => ty
  }
}

///|
/// 发生检查：类型变量是否出现在类型内部。
///|
/// 迭代解引用类型变量链，返回最终类型（链长与递归深度无关）。
fn Subst::deref_var(self : Subst, var_id : Int) -> Type {
  let mut current = var_id
  let mut steps = 0
  while true {
    match self.bindings.get(current) {
      Some(TypeVar(next)) => if next == current {
        return TypeVar(current)
      } else {
        current = next
      }
      Some(other) => return other
      None => return TypeVar(current)
    }
    steps = steps + 1
    if steps > 100000 {
      return TypeVar(current)
    }
  }
  TypeVar(current)
}

pub fn Subst::occurs(self : Subst, var_id : Int, ty : Type) -> Bool {
  match self.apply(ty) {
    TypeVar(id) => id == var_id
    Range(inner) => self.occurs(var_id, inner)
    Refined(_, base) => self.occurs(var_id, base)
    Ref(inner) => self.occurs(var_id, inner)
    Array(elem) => self.occurs(var_id, elem)
    FixedArray(elem) => self.occurs(var_id, elem)
    ArrayView(elem) => self.occurs(var_id, elem)
    ArrayViewMut(elem) => self.occurs(var_id, elem)
    Map(key, value) => self.occurs(var_id, key) || self.occurs(var_id, value)
    Option(inner) => self.occurs(var_id, inner)
    Result(ok, err) => self.occurs(var_id, ok) || self.occurs(var_id, err)
    Tuple(elements) => {
      let mut found = false
      for elem in elements {
        if self.occurs(var_id, elem) {
          found = true
        }
      }
      found
    }
    Func(func_type) => {
      let mut found = self.occurs(var_id, func_type.ret)
      for param in func_type.params {
        if self.occurs(var_id, param) {
          found = true
        }
      }
      for err in func_type.errors {
        if self.occurs(var_id, err) {
          found = true
        }
      }
      found
    }
    StructInst(_, args) | EnumInst(_, args) | TraitObjectInst(_, args) |
    NamedErrorInst(_, args) => {
      let mut found = false
      for arg in args {
        if self.occurs(var_id, arg) {
          found = true
        }
      }
      found
    }
    _ => false
  }
}

///|
/// 绑定类型变量；包含发生检查，避免构造无限类型。
fn Subst::bind_var(self : Subst, var_id : Int, bound : Type) -> Bool {
  if self.occurs(var_id, bound) {
    false
  } else {
    self.bindings[var_id] = bound
    true
  }
}

///|
/// 统一两个类型。成功时把绑定写入替换表并返回 true；失败时保留原绑定并返回 false。
pub fn Subst::unify(self : Subst, left : Type, right : Type) -> Bool {
  let a = self.apply(left)
  let b = self.apply(right)
  match (a, b) {
    (TypeVar(x), TypeVar(y)) => if x == y { true } else { self.bind_var(x, b) }
    (TypeVar(x), other) => self.bind_var(x, other)
    (other, TypeVar(y)) => self.bind_var(y, other)
    (Type::Any, _) | (_, Type::Any) => true
    (Struct(x), Struct(y)) => x.key() == y.key()
    (StructInst(x, xs), StructInst(y, ys)) =>
      x.key() == y.key() && self.unify_type_arrays(xs, ys)
    (Enum(x), Enum(y)) => x.key() == y.key()
    (EnumInst(x, xs), EnumInst(y, ys)) =>
      x.key() == y.key() && self.unify_type_arrays(xs, ys)
    (NamedError(x), NamedError(y)) => x.key() == y.key()
    (NamedErrorInst(x, xs), NamedErrorInst(y, ys)) =>
      x.key() == y.key() && self.unify_type_arrays(xs, ys)
    (TraitObject(x), TraitObject(y)) => x.key() == y.key()
    (TraitObjectInst(x, xs), TraitObjectInst(y, ys)) =>
      x.key() == y.key() && self.unify_type_arrays(xs, ys)
    (Range(x), Range(y)) => self.unify(x, y)
    (Refined(id1, base1), Refined(id2, base2)) =>
      id1.key() == id2.key() && self.unify(base1, base2)
    (Refined(_, base), other) => self.unify(base, other)
    (other, Refined(_, base)) => self.unify(other, base)
    (Func(f1), Func(f2)) => {
      if f1.params.length() != f2.params.length() ||
        f1.errors.length() != f2.errors.length() {
        false
      } else {
        let mut ok = self.unify(f1.ret, f2.ret)
        if ok {
          for i in 0..<f1.params.length() {
            if ok {
              ok = self.unify(f1.params[i], f2.params[i])
            }
          }
        }
        if ok {
          for i in 0..<f1.errors.length() {
            if ok {
              ok = self.unify(f1.errors[i], f2.errors[i])
            }
          }
        }
        ok
      }
    }
    (GenericParam(_), _) => true
    (_, GenericParam(_)) => true
    (Array(x), Array(y)) => self.unify(x, y)
    (FixedArray(x), FixedArray(y)) => self.unify(x, y)
    (ArrayView(x), ArrayView(y)) => self.unify(x, y)
    (ArrayViewMut(x), ArrayViewMut(y)) => self.unify(x, y)
    (FixedArray(x), ArrayView(y)) | (ArrayView(x), FixedArray(y)) =>
      self.unify(x, y)
    (Array(x), ArrayView(y)) | (ArrayView(x), Array(y)) => self.unify(x, y)
    (Array(x), ArrayViewMut(y)) | (ArrayViewMut(x), Array(y)) =>
      self.unify(x, y)
    (FixedArray(x), ArrayViewMut(y)) | (ArrayViewMut(x), FixedArray(y)) =>
      self.unify(x, y)
    (Text, StringView) | (StringView, Text) => true
    (Bytes, BytesView) | (BytesView, Bytes) => true
    (Ref(x), Ref(y)) => self.unify(x, y)
    (Option(x), Option(y)) => self.unify(x, y)
    (Map(k1, v1), Map(k2, v2)) => {
      let first = self.unify(k1, k2)
      if first {
        self.unify(v1, v2)
      } else {
        false
      }
    }
    (Result(ok1, err1), Result(ok2, err2)) => {
      let first = self.unify(ok1, ok2)
      if first {
        self.unify(err1, err2)
      } else {
        false
      }
    }
    (Tuple(xs), Tuple(ys)) => {
      if xs.length() != ys.length() {
        false
      } else {
        let mut ok = true
        for i in 0..<xs.length() {
          if ok {
            ok = self.unify(xs[i], ys[i])
          }
        }
        ok
      }
    }
    _ => type_equal(a, b)
  }
}

///|
/// 统一两个类型数组，按顺序逐项统一。
fn Subst::unify_type_arrays(
  self : Subst,
  left : Array[Type],
  right : Array[Type],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  let mut ok = true
  for i in 0..<left.length() {
    if ok {
      ok = self.unify(left[i], right[i])
    }
  }
  ok
}

///|
/// 整数类型是否包含给定字面量值。
pub fn int_type_contains(int_type : IntType, value : Int64) -> Bool {
  match (int_type.signedness, int_type.width) {
    (Signed, Bits8) => value >= -128L && value <= 127L
    (Signed, Bits16) => value >= -32768L && value <= 32767L
    (Signed, Bits32) => value >= -2147483648L && value <= 2147483647L
    (Signed, Bits64) => true
    (Unsigned, Bits8) => value >= 0L && value <= 255L
    (Unsigned, Bits16) => value >= 0L && value <= 65535L
    (Unsigned, Bits32) => value >= 0L && value <= 4294967295L
    (Unsigned, Bits64) => value >= 0L
  }
}

///|
/// 无符号长整数字面量是否落入给定整数类型范围。负数已由调用方排除。
pub fn uint64_literal_contains(int_type : IntType, value : UInt64) -> Bool {
  match (int_type.signedness, int_type.width) {
    (Signed, Bits8) => value <= 127UL
    (Signed, Bits16) => value <= 32767UL
    (Signed, Bits32) => value <= 2147483647UL
    (Signed, Bits64) => value <= 9223372036854775807UL
    (Unsigned, Bits8) => value <= 255UL
    (Unsigned, Bits16) => value <= 65535UL
    (Unsigned, Bits32) => value <= 4294967295UL
    (Unsigned, Bits64) => true
  }
}

///|
/// 结构体字段信息。
pub(all) struct FieldInfo {
  name : String
  ty : Type
  mutable : Bool
  visibility : @ast.Visibility
  meta : @ast.NodeMeta
}

///|
/// 结构体定义信息。
pub(all) struct StructInfo {
  id : NamedTypeId
  fields : Array[FieldInfo]
  visibility : @ast.Visibility
  type_params : Array[String]
  derives : Array[String]
  meta : @ast.NodeMeta
}

///|
/// 枚举构造子载荷。支持无载荷、元组载荷与命名字段载荷。
pub(all) enum VariantPayload {
  UnitPayload
  TuplePayload(Array[Type])
  RecordPayload(Array[FieldInfo])
}

///|
/// 枚举构造子信息。
pub(all) struct VariantInfo {
  name : String
  display_name : String
  payload : VariantPayload
  meta : @ast.NodeMeta
}

///|
/// 枚举定义信息。is_error 为 true 时表示错误类型声明，其值类型为 NamedError。
pub(all) struct EnumInfo {
  id : NamedTypeId
  variants : Array[VariantInfo]
  visibility : @ast.Visibility
  is_error : Bool
  type_params : Array[String]
  derives : Array[String]
  meta : @ast.NodeMeta
}

///|
/// 在枚举中查找构造子。
pub fn find_variant(info : EnumInfo, name : String) -> VariantInfo? {
  let mut found : VariantInfo? = None
  for variant in info.variants {
    if variant.name == name {
      found = Some(variant)
    }
  }
  found
}
