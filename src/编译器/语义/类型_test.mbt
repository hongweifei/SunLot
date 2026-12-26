// SunLot 语义层 · 职责：类型表示、显示、比较与统一替换测试。

fn t_int(sign : IntSignedness, width : IntWidth) -> Type {
  Type::Int(IntType::{ signedness: sign, width: width })
}

test "整数与字节类型显示和取值范围" {
  assert_eq(type_text(t_int(IntSignedness::Signed, IntWidth::Bits8)), "八位有符号整数")
  assert_eq(type_text(t_int(IntSignedness::Signed, IntWidth::Bits16)), "十六位有符号整数")
  assert_eq(type_text(t_int(IntSignedness::Signed, IntWidth::Bits32)), "整数")
  assert_eq(type_text(t_int(IntSignedness::Signed, IntWidth::Bits64)), "长整数")
  assert_eq(type_text(t_int(IntSignedness::Unsigned, IntWidth::Bits16)), "十六位无符号整数")
  assert_eq(type_text(t_int(IntSignedness::Unsigned, IntWidth::Bits32)), "三十二位无符号整数")
  assert_eq(type_text(t_int(IntSignedness::Unsigned, IntWidth::Bits64)), "六十四位无符号整数")
  assert_eq(type_text(Type::Byte), "字节")
  assert_eq(type_text(Type::Float(FloatWidth::Single)), "单精度数值")
  assert_eq(type_text(Type::Float(FloatWidth::Double)), "数值")
  assert_eq(type_text(Type::Address), "地址")
  assert_eq(type_text(Type::Any), "任意")
  assert_eq(type_text(Type::ErrorType), "错误")
  let i8 = IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits8 }
  assert_eq(int_type_contains(i8, -128L), true)
  assert_eq(int_type_contains(i8, 127L), true)
  assert_eq(int_type_contains(i8, 128L), false)
  let u16 = IntType::{ signedness: IntSignedness::Unsigned, width: IntWidth::Bits16 }
  assert_eq(int_type_contains(u16, 65535L), true)
  assert_eq(int_type_contains(u16, 65536L), false)
  let u32 = IntType::{ signedness: IntSignedness::Unsigned, width: IntWidth::Bits32 }
  assert_eq(int_type_contains(u32, 4294967295L), true)
  assert_eq(int_type_contains(u32, -1L), false)
  let i32 = IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits32 }
  assert_eq(uint64_literal_contains(i32, 2147483647UL), true)
  assert_eq(uint64_literal_contains(i32, 2147483648UL), false)
}

test "复合类型显示" {
  let node_id : NamedTypeId = {
    pkg: "示例/几何",
    name: "T节点",
    display_name: "节点",
  }
  assert_eq(type_text(Type::Array(t_int(IntSignedness::Signed, IntWidth::Bits32))), "表[整数]")
  assert_eq(type_text(Type::FixedArray(Type::Text)), "定长表[文本]")
  assert_eq(type_text(Type::Map(Type::Text, t_int(IntSignedness::Signed, IntWidth::Bits32))), "映射[文本, 整数]")
  assert_eq(type_text(Type::Option(Type::Char)), "可选[字符]")
  assert_eq(type_text(Type::Result(t_int(IntSignedness::Signed, IntWidth::Bits32), Type::ErrorType)), "成败[整数, 错误]")
  assert_eq(type_text(Type::Ref(Type::Text)), "引用[文本]")
  assert_eq(type_text(Type::Tuple([t_int(IntSignedness::Signed, IntWidth::Bits32), Type::Text])), "元组[整数, 文本]")
  assert_eq(type_text(Type::Struct(node_id)), "节点")
  assert_eq(
    type_text(Type::Func(FuncType::{
      params: [t_int(IntSignedness::Signed, IntWidth::Bits32)],
      ret: Type::Bool,
      errors: [],
    })),
    "函数类型接受(整数)，返回 真伪",
  )
  assert_eq(
    type_text(Type::Func(FuncType::{
      params: [Type::Text],
      ret: t_int(IntSignedness::Signed, IntWidth::Bits32),
      errors: [Type::ErrorType],
    })),
    "函数类型接受(文本)，返回 整数，可能失败于 错误",
  )
  assert_eq(type_text(Type::TraitObject(node_id)), "节点")
  assert_eq(type_text(Type::GenericParam("元素")), "元素")
  assert_eq(type_text(Type::Bottom), "底部类型")
}

test "实现方法接收者基名采用规范名称" {
  assert_eq(impl_receiver_base(t_int(IntSignedness::Signed, IntWidth::Bits8)), "Int8")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Signed, IntWidth::Bits16)), "Int16")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Signed, IntWidth::Bits32)), "Int32")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Signed, IntWidth::Bits64)), "Int64")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Unsigned, IntWidth::Bits8)), "Byte")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Unsigned, IntWidth::Bits16)), "UInt16")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Unsigned, IntWidth::Bits32)), "UInt32")
  assert_eq(impl_receiver_base(t_int(IntSignedness::Unsigned, IntWidth::Bits64)), "UInt64")
  assert_eq(impl_receiver_base(Type::Float(FloatWidth::Single)), "Float")
  assert_eq(impl_receiver_base(Type::Float(FloatWidth::Double)), "Double")
  assert_eq(impl_receiver_base(Type::Text), "String")
  assert_eq(impl_receiver_base(Type::ArrayView(Type::Text)), "ArrayView")
  assert_eq(impl_receiver_base(Type::ArrayViewMut(Type::Text)), "MutArrayView")
  assert_eq(impl_receiver_base(Type::Array(Type::Text)), "Array")
  assert_eq(impl_receiver_base(Type::FixedArray(Type::Text)), "FixedArray")
  assert_eq(impl_receiver_base(Type::Map(Type::Text, t_int(IntSignedness::Signed, IntWidth::Bits64))), "Map")
  assert_eq(impl_receiver_base(Type::Option(Type::Text)), "Option")
  assert_eq(impl_receiver_base(Type::Result(Type::Text, Type::ErrorType)), "Result")
  assert_eq(impl_receiver_base(Type::Ref(Type::Text)), "Ref")
  assert_eq(
    impl_receiver_base(
      Type::Tuple([
        Type::Text,
        t_int(IntSignedness::Signed, IntWidth::Bits32),
      ]),
    ),
    "Tuple2",
  )
  let id : NamedTypeId = {
    pkg: "示例/几何",
    name: "T盒",
    display_name: "盒",
  }
  assert_eq(impl_receiver_base(Type::Struct(id)), "盒")
  assert_eq(impl_receiver_base(Type::StructInst(id, [Type::Text])), "盒")
  assert_eq(impl_receiver_base(Type::Enum(id)), "盒")
  assert_eq(impl_receiver_base(Type::NamedError(id)), "盒")
  assert_eq(impl_receiver_base(Type::TraitObject(id)), "盒")
  assert_eq(impl_receiver_base(Type::Refined(id, Type::Text)), "盒")
}

test "视图与128位向量类型显示和统一" {
  assert_eq(type_text(Type::ArrayView(Type::Text)), "表视图[文本]")
  assert_eq(type_text(Type::ArrayViewMut(Type::Text)), "可变表视图[文本]")
  assert_eq(type_text(Type::BytesView), "字节视图")
  assert_eq(type_text(Type::StringView), "文本视图")
  assert_eq(type_text(Type::V128), "128 位向量")
  let subst = Subst::new()
  let view = Type::ArrayView(Type::TypeVar(0))
  assert_eq(subst.unify(view, Type::ArrayView(Type::Text)), true)
  assert_eq(type_text(subst.apply(view)), "表视图[文本]")
  let mutable_view = Type::ArrayViewMut(Type::TypeVar(1))
  assert_eq(subst.unify(mutable_view, Type::ArrayViewMut(t_int(IntSignedness::Signed, IntWidth::Bits32))), true)
  assert_eq(type_text(subst.apply(mutable_view)), "可变表视图[整数]")
  assert_eq(type_equal(Type::BytesView, Type::Bytes), false)
  assert_eq(type_equal(Type::StringView, Type::Text), false)
  assert_eq(type_equal(Type::V128, Type::V128), true)
}

test "替换表统一类型变量并执行发生检查" {
  let subst = Subst::new()
  let v0 = Type::TypeVar(0)
  let v1 = Type::TypeVar(1)
  assert_eq(subst.unify(v0, Type::Array(v1)), true)
  assert_eq(subst.unify(v1, t_int(IntSignedness::Signed, IntWidth::Bits32)), true)
  assert_eq(type_text(subst.apply(v0)), "表[整数]")
  assert_eq(subst.unify(v0, v1), false)
  let occurs_subst = Subst::new()
  assert_eq(occurs_subst.unify(Type::TypeVar(2), Type::Array(Type::TypeVar(2))), false)
  assert_eq(type_has_var(Type::TypeVar(3)), true)
  assert_eq(type_has_var(t_int(IntSignedness::Signed, IntWidth::Bits32)), false)
}

test "结构相等与函数类型统一失败" {
  let id : NamedTypeId = {
    pkg: "示例/包",
    name: "T形状",
    display_name: "形状",
  }
  assert_eq(type_equal(Type::Enum(id), Type::Enum(id)), true)
  assert_eq(type_equal(Type::Enum(id), Type::Struct(id)), false)
  assert_eq(type_equal(Type::Float(FloatWidth::Single), Type::Float(FloatWidth::Double)), false)
  let subst = Subst::new()
  let int32 = t_int(IntSignedness::Signed, IntWidth::Bits32)
  let int_to_bool = Type::Func(FuncType::{ params: [int32], ret: Type::Bool, errors: [] })
  let int_to_text = Type::Func(FuncType::{ params: [int32], ret: Type::Text, errors: [] })
  assert_eq(subst.unify(int_to_bool, int_to_text), false)
  assert_eq(
    Subst::new().unify(Type::Tuple([int32]), Type::Tuple([Type::Bool])),
    false,
  )
}
