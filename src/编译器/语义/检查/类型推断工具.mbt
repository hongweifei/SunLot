///|
/// 类型赋值兼容与推断合并工具。

/// 去除细化外壳，得到基础类型。
fn refinement_base_type(ty : Type) -> Type {
  match ty {
    Refined(_, base) => refinement_base_type(base)
    _ => ty
  }
}

/// 判断整数类型是否可无损赋给另一整数类型。
fn int_assignable(actual : IntType, expected : IntType) -> Bool {
  if actual == expected {
    return true
  }
  let actual_bits = match actual.width {
    Bits8 => 8
    Bits16 => 16
    Bits32 => 32
    Bits64 => 64
  }
  let expected_bits = match expected.width {
    Bits8 => 8
    Bits16 => 16
    Bits32 => 32
    Bits64 => 64
  }
  match (actual.signedness, expected.signedness) {
    (Signed, Signed) | (Unsigned, Unsigned) => actual_bits <= expected_bits
    (Unsigned, Signed) => actual_bits < expected_bits
    (Signed, Unsigned) => false
  }
}

/// 判断源类型是否能赋给目标类型，用于类型推断合并与细化基础检查。
fn type_assignable(actual : Type, expected : Type) -> Bool {
  let a = refinement_base_type(actual)
  let e = refinement_base_type(expected)
  match (a, e) {
    (Type::Any, _) | (_, Type::Any) => true
    (TypeVar(_), _) | (_, TypeVar(_)) => true
    (Int(x), Int(y)) => int_assignable(x, y)
    (Byte, Int(y)) => int_assignable({ signedness: Unsigned, width: Bits8 }, y)
    (Int(_), Float(_)) | (Byte, Float(_)) => true
    (Byte, Byte) => true
    _ => type_equal(a, e)
  }
}

/// 合并两个已确定返回类型；无法合并时返回空。
fn merge_inferred_return_types(left : Type, right : Type) -> Type? {
  let a = refinement_base_type(left)
  let b = refinement_base_type(right)
  if type_equal(left, right) {
    return Some(left)
  }
  match (a, b) {
    (Type::Any, _) | (_, Type::Any) => Some(Type::Any)
    (Unit, _) | (_, Unit) => Some(Type::Any)
    _ => if (a is Int(_) || a is Byte) && b is Float(_) ||
      a is Float(_) && (b is Int(_) || b is Byte) {
      Some(Type::Any)
    } else if a is Float(_) && b is Float(_) {
      Some(Type::Any)
    } else if type_assignable(a, b) {
      Some(b)
    } else if type_assignable(b, a) {
      Some(a)
    } else {
      match (a, b) {
        (Array(_), Array(_)) => Some(Array(Type::Any))
        (FixedArray(_), FixedArray(_)) => Some(FixedArray(Type::Any))
        (Map(_, _), Map(_, _)) => Some(Map(Type::Any, Type::Any))
        _ => None
      }
    }
  }
}
