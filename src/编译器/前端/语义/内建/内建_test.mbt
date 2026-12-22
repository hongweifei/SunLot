// SunLot 语义层 · 职责：内建类型、函数与构造子登记测试。

fn int32_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits32 })
}

fn int64_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits64 })
}

fn int16_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits16 })
}

fn int8_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits8 })
}

fn uint16_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Unsigned, width: IntWidth::Bits16 })
}

fn uint32_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Unsigned, width: IntWidth::Bits32 })
}

fn uint64_ty() -> Type {
  Type::Int(IntType::{ signedness: IntSignedness::Unsigned, width: IntWidth::Bits64 })
}

test "最终规范类型名称解析" {
  assert_eq(resolve_builtin_scalar_type("空"), Some(Type::Unit))
  assert_eq(resolve_builtin_scalar_type("真伪"), Some(Type::Bool))
  assert_eq(resolve_builtin_scalar_type("整数"), Some(int32_ty()))
  assert_eq(resolve_builtin_scalar_type("长整数"), Some(int64_ty()))
  assert_eq(resolve_builtin_scalar_type("十六位有符号整数"), Some(int16_ty()))
  assert_eq(resolve_builtin_scalar_type("八位有符号整数"), Some(int8_ty()))
  assert_eq(resolve_builtin_scalar_type("八位无符号整数"), Some(Type::Byte))
  assert_eq(resolve_builtin_scalar_type("字节"), Some(Type::Byte))
  assert_eq(resolve_builtin_scalar_type("十六位无符号整数"), Some(uint16_ty()))
  assert_eq(resolve_builtin_scalar_type("三十二位无符号整数"), Some(uint32_ty()))
  assert_eq(resolve_builtin_scalar_type("六十四位无符号整数"), Some(uint64_ty()))
  assert_eq(resolve_builtin_scalar_type("数值"), Some(Type::Float(FloatWidth::Double)))
  assert_eq(resolve_builtin_scalar_type("单精度数值"), Some(Type::Float(FloatWidth::Single)))
  assert_eq(resolve_builtin_scalar_type("文本"), Some(Type::Text))
  assert_eq(resolve_builtin_scalar_type("字节串"), Some(Type::Bytes))
  assert_eq(resolve_builtin_scalar_type("字节视图"), Some(Type::BytesView))
  assert_eq(resolve_builtin_scalar_type("StringView"), Some(Type::StringView))
  assert_eq(resolve_builtin_scalar_type("128 位向量"), Some(Type::V128))
  assert_eq(resolve_builtin_scalar_type("地址"), Some(Type::Address))
  assert_eq(resolve_builtin_scalar_type("任意"), Some(Type::Any))
  assert_eq(resolve_builtin_scalar_type("错误"), Some(Type::ErrorType))
  assert_eq(resolve_builtin_scalar_type("Double"), Some(Type::Float(FloatWidth::Double)))
  assert_eq(resolve_builtin_scalar_type("Int32"), Some(int32_ty()))
  assert_eq(resolve_builtin_scalar_type("String"), Some(Type::Text))
  assert_eq(resolve_builtin_scalar_type("未登记类型"), None)
}

test "泛型容器名称与参数数量" {
  assert_eq(resolve_builtin_generic("表"), Some(BuiltinGeneric::ArrayKind))
  assert_eq(resolve_builtin_generic("Array"), Some(BuiltinGeneric::ArrayKind))
  assert_eq(resolve_builtin_generic("定长表"), Some(BuiltinGeneric::FixedArrayKind))
  assert_eq(resolve_builtin_generic("ArrayView"), Some(BuiltinGeneric::ArrayViewKind))
  assert_eq(resolve_builtin_generic("映射"), Some(BuiltinGeneric::MapKind))
  assert_eq(resolve_builtin_generic("可选"), Some(BuiltinGeneric::OptionKind))
  assert_eq(resolve_builtin_generic("成败"), Some(BuiltinGeneric::ResultKind))
  assert_eq(resolve_builtin_generic("引用"), Some(BuiltinGeneric::RefKind))
  assert_eq(resolve_builtin_generic("未登记容器"), None)
  assert_eq(builtin_generic_arity(BuiltinGeneric::ArrayKind), 1)
  assert_eq(builtin_generic_arity(BuiltinGeneric::ArrayViewKind), 1)
  assert_eq(builtin_generic_arity(BuiltinGeneric::MapKind), 2)
}

test "内建原语规则表覆盖关键功能族" {
  let names = [
    "%ignore", "%refeq", "%panic", "%abort", "%println", "%bool_not",
    "%char_to_int", "%byte_to_int", "%i32_add", "%i32_to_i64",
    "%i64_add", "%u32.add", "%u64.mul", "%f64_add", "%f64_to_i32",
    "%string_length", "%string_add", "%bytes_length", "%array.length",
    "%array.get", "%array.set", "%fixedarray.make", "%arrayview.length",
    "%v128.make", "Array::push", "String::compare", "assert_true",
  ]
  for name in names {
    match lookup_builtin_type_rule(name) {
      Some(rule) => {
        assert_eq(rule.name, name)
        assert_eq(rule.params.length() > 0, true)
        assert_eq(rule.result.length() > 0, true)
        assert_eq(rule.source.length() > 0, true)
      }
      None => assert_eq("缺少规则：" + name, "")
    }
  }
  match lookup_builtin_type_rule("%i32_add") {
    Some(rule) => {
      assert_eq(rule.params, "整数, 整数")
      assert_eq(rule.result, "整数")
    }
    None => assert_eq("缺少规则", "")
  }
  assert_eq(resolve_builtin_function("%array.length"), Some(BuiltinFunction::ArrayLength))
  assert_eq(resolve_builtin_function("FixedArray::make"), Some(BuiltinFunction::FixedArrayMake))
  assert_eq(resolve_builtin_function("V128::splat"), Some(BuiltinFunction::V128Splat))
  assert_eq(resolve_builtin_function("%arrayview.length"), Some(BuiltinFunction::ArrayViewLength))
  assert_eq(resolve_builtin_function("%panic"), Some(BuiltinFunction::Panic))
  assert_eq(resolve_builtin_function("表长度"), None)
  assert_eq(
    builtin_function_rule(BuiltinFunction::ArrayLength),
    Some(BuiltinTypeRule::{
      name: "%array.length",
      source: "编译器内建原语",
      params: "表[T]",
      result: "整数",
      purpose: "读取表长度",
      error_effect: false,
      constant: false,
    }),
  )
}

test "内建登记条目注明来源与用途" {
  let entries = builtin_function_entries()
  let mut has_array = false
  let mut has_string = false
  let mut has_panic = false
  for entry in entries {
    assert_eq(entry.source.length() > 0, true)
    assert_eq(entry.purpose.length() > 0, true)
    if entry.name == "%array.length" {
      has_array = true
    }
    if entry.name == "%string_length" {
      has_string = true
    }
    if entry.name == "%panic" {
      has_panic = true
    }
  }
  assert_eq(has_array, true)
  assert_eq(has_string, true)
  assert_eq(has_panic, true)
  let mut has_v128_type = false
  let mut has_array_view_type = false
  for entry in builtin_type_entries() {
    if entry.name == "128 位向量" && entry.moonbit_name == "V128" {
      has_v128_type = true
    }
    if entry.name == "表视图" && entry.moonbit_name == "ArrayView[T]" {
      has_array_view_type = true
    }
  }
  assert_eq(has_v128_type, true)
  assert_eq(has_array_view_type, true)
  assert_eq(resolve_builtin_constructor("Failure"), Some(BuiltinConstructor::FailureCtor))
  assert_eq(resolve_builtin_constructor("Success"), Some(BuiltinConstructor::ResultOk))
  assert_eq(resolve_builtin_constructor("Some"), Some(BuiltinConstructor::OptionSome))
}

test "Int32::abs 登记为内建函数" {
  assert_eq(resolve_builtin_function("Int32::abs"), Some(BuiltinFunction::IntAbs32))
}
