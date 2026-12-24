/// 内建目录查询与语义分派。
///
/// 所有查询均读取统一目录或静态分派表，不再维护平行分类表。

///|
/// 返回内建名所属功能族；目录外名称返回空。
pub fn builtin_family_of(name : String) -> BuiltinFamily? {
  match lookup_builtin_spec(name) {
    Some(spec) => spec.family
    None => None
  }
}

///|
/// 返回内建名的编译器降级方式或运行库符号说明。
pub fn builtin_lowering(name : String) -> String {
  match lookup_builtin_spec(name) {
    Some(spec) => spec.lowering
    None => "未知内建名"
  }
}

///|
/// 规范名称到内建运算种类的附加别名表。
fn builtin_function_aliases() -> Array[(String, BuiltinFunction)] {
  [
    ("FixedArray::make", FixedArrayMake),
    ("ArrayView::length", ArrayViewLength),
    ("MutArrayView::length", ArrayViewLength),
    ("ArrayView::get", ArrayViewGet),
    ("MutArrayView::get", ArrayViewGet),
    ("MutArrayView::set", MutArrayViewSet),
    ("BytesView::length", BytesViewLength),
    ("StringView::length", StringViewLength),
    ("V128::make", V128Make),
    ("%v128.splat", V128Splat),
    ("Ref", RefNew),
    ("Int32::abs", IntAbs32),
    ("panic", Panic),
    ("abort", Panic),
    ("parse_int", StringParseInt),
    ("parse_int64", StringParseInt64),
    ("parse_uint", StringParseUint),
    ("parse_uint64", StringParseUint64),
    ("parse_bool", StringParseBool),
    ("parse_double", StringParseDouble),
    ("exit", Exit),
    ("退出", Exit),
    ("println", Println),
    ("eprintln", Eprintln),
    ("写出错误", WriteError),
    ("ignore", Ignore),
    ("设置退出码", Exit),
    ("读内存六十四位", MemRead64),
    ("写内存六十四位", MemWrite64),
    ("读内存十六位", MemRead16),
    ("写内存十六位", MemWrite16),
    ("读内存八位", MemRead8),
    ("读内存字节", MemReadByte),
    ("写内存字节", MemWriteByte),
    ("读内存半字", MemReadHalf),
    ("写内存半字", MemWriteHalf),
    ("读内存双字", MemReadWord),
    ("写内存双字", MemWriteWord),
    ("读内存长字", MemReadLong),
    ("写内存长字", MemWriteLong),
    ("读内存数值", MemReadNumber),
    ("写内存数值", MemWriteNumber),
    ("读端口字节", PortReadByte),
    ("写端口字节", PortWriteByte),
    ("读端口双字", PortReadWord),
    ("写端口双字", PortWriteWord),
    ("内存屏障", MemBarrier),
    ("文本地址", TextAddress),
    ("写内存八位", MemWrite8),
    ("地址转长整数", AddressToInt64),
    ("长整数转地址", Int64ToAddress),
    ("文本转长整数", TextToInt64),
    ("长整数转文本", Int64ToText),
    ("文本长度", TextLength),
    ("文本取码元", TextCodeUnit),
    ("整数转长整数", ToInt64),
    ("长整数转整数", ToInt32),
    ("数值转长整数", FloatToInt64),
    ("长整数转数值", Int64ToDouble),
  ]
}

///|
/// 解析编译器原语、core 导入名称或内建方法别名到内建运算种类。
pub fn resolve_builtin_function(name : String) -> BuiltinFunction? {
  match lookup_builtin_spec(name) {
    Some(spec) => match spec.function_kind {
      Some(func) => return Some(func)
      None => ()
    }
    None => ()
  }
  for item in builtin_function_aliases() {
    if item.0 == name {
      return Some(item.1)
    }
  }
  None
}

///|
/// 内建运算对应的规则名称表。
fn builtin_function_rule_name_table() -> Array[(BuiltinFunction, String)] {
  [
    (ArrayLength, "%array.length"),
    (ArrayPush, "Array::push"),
    (ArrayPop, "Array::pop"),
    (ArrayMake, "Array::make"),
    (ArrayGet, "%array.get"),
    (ArraySet, "%array.set"),
    (FixedArrayLength, "%fixedarray.length"),
    (FixedArrayMake, "%fixedarray.make"),
    (FixedArrayMakeAndBlit, "FixedArray::make_and_blit"),
    (FixedArrayGet, "%fixedarray.get"),
    (FixedArraySet, "%fixedarray.set"),
    (ArrayViewLength, "%arrayview.length"),
    (ArrayViewGet, "%arrayview.get"),
    (MutArrayViewSet, "%mutarrayview.set"),
    (BytesViewLength, "%bytesview.length"),
    (StringViewLength, "%stringview.length"),
    (V128Make, "%v128.make"),
    (V128Splat, "V128::splat"),
    (TextLength, "%string_length"),
    (TextConcat, "%string_add"),
    (TextSubstring, "%string.substring"),
    (TextCharAt, "%string_get"),
    (TextCompare, "String::compare"),
    (BytesLength, "%bytes_length"),
    (BytesFromArray, "Bytes::from_array"),
    (BytesGet, "%bytes_get"),
    (RefNew, "Ref::Ref"),
    (RefGet, "Ref.val"),
    (ToInt16, "%i32_to_u16"),
    (ToInt32, "%i64_to_i32"),
    (ToInt64, "%i32_to_i64"),
    (FloatToInt32, "%f64_to_i32"),
    (FloatToInt64, "%f64_to_i64"),
    (ToUInt8, "%i32_to_byte"),
    (ToUInt16, "%i32_to_u16"),
    (ToUInt32, "%u32.to_u32_reinterpret"),
    (ToUInt64, "%u32.to_u64"),
    (ToFloat, "%f64_to_i32"),
    (ToDouble, "%i32_to_f64"),
    (Panic, "%panic"),
    (Assert, "assert_true"),
    (AssertEq, "assert_eq"),
    (Println, "%println"),
    (Eprintln, "%eprintln"),
    (WriteError, "写出错误"),
    (Ignore, "%ignore"),
    (Exit, "%exit"),
    (MemRead64, "读内存六十四位"),
    (MemWrite64, "写内存六十四位"),
    (MemRead16, "读内存十六位"),
    (MemWrite16, "写内存十六位"),
    (MemRead8, "读内存八位"),
    (MemReadByte, "读内存字节"),
    (MemWriteByte, "写内存字节"),
    (MemReadHalf, "读内存半字"),
    (MemWriteHalf, "写内存半字"),
    (MemReadWord, "读内存双字"),
    (MemWriteWord, "写内存双字"),
    (MemReadLong, "读内存长字"),
    (MemWriteLong, "写内存长字"),
    (MemReadNumber, "读内存数值"),
    (MemWriteNumber, "写内存数值"),
    (PortReadByte, "读端口字节"),
    (PortWriteByte, "写端口字节"),
    (PortReadWord, "读端口双字"),
    (PortWriteWord, "写端口双字"),
    (MemBarrier, "内存屏障"),
    (TextAddress, "文本地址"),
    (MemWrite8, "写内存八位"),
    (AddressToInt64, "地址转长整数"),
    (Int64ToAddress, "长整数转地址"),
    (TextToInt64, "文本转长整数"),
    (Int64ToText, "长整数转文本"),
    (TextCodeUnit, "文本取码元"),
    (StringParseInt, "String::parse_int"),
    (StringParseInt64, "String::parse_int64"),
    (StringParseUint, "String::parse_uint"),
    (StringParseUint64, "String::parse_uint64"),
    (StringParseBool, "String::parse_bool"),
    (StringParseDouble, "String::parse_double"),
    (Int64ToDouble, "长整数转数值"),
    (IntAbs32, "%i32.abs"),
  ]
}

///|
/// 内建运算对应的规则名称。
pub fn builtin_function_rule_name(func : BuiltinFunction) -> String {
  for item in builtin_function_rule_name_table() {
    if item.0 == func {
      return item.1
    }
  }
  ""
}

///|
/// 内建类型名称方法到内建运算种类的对应表。
fn builtin_method_table() -> Array[(String, String, BuiltinFunction)] {
  [
    ("表", "length", ArrayLength),
    ("表", "push", ArrayPush),
    ("表", "pop", ArrayPop),
    ("表", "unsafe_get", ArrayGet),
    ("表", "unsafe_set", ArraySet),
    ("定长表", "length", FixedArrayLength),
    ("定长表", "unsafe_get", FixedArrayGet),
    ("定长表", "unsafe_set", FixedArraySet),
    ("表视图", "length", ArrayViewLength),
    ("表视图", "get", ArrayViewGet),
    ("可变表视图", "length", ArrayViewLength),
    ("可变表视图", "get", ArrayViewGet),
    ("可变表视图", "set", MutArrayViewSet),
    ("字节视图", "length", BytesViewLength),
    ("文本视图", "length", StringViewLength),
    ("文本", "length", TextLength),
    ("文本", "substring", TextSubstring),
    ("文本", "compare", TextCompare),
    ("文本", "unsafe_get", TextCharAt),
    ("文本", "at", TextCharAt),
    ("字节串", "length", BytesLength),
    ("字节串", "unsafe_get", BytesGet),
    ("整数", "to_int", ToInt32),
    ("整数", "to_int16", ToInt16),
    ("整数", "to_int64", ToInt64),
    ("整数", "to_uint", ToUInt32),
    ("整数", "to_uint16", ToUInt16),
    ("整数", "to_uint64", ToUInt64),
    ("整数", "to_byte", ToUInt8),
    ("整数", "to_double", ToDouble),
    ("数值", "to_int", ToInt32),
    ("数值", "to_int64", ToInt64),
    ("数值", "to_uint", ToUInt32),
    ("数值", "to_uint64", ToUInt64),
    ("数值", "to_double", ToDouble),
    ("数值", "to_float", ToFloat),
  ]
}

///|
/// 解析内建类型方法到内建运算种类。
pub fn resolve_builtin_method(
  receiver_name : String,
  method_name : String,
) -> BuiltinFunction? {
  for item in builtin_method_table() {
    if item.0 == receiver_name && item.1 == method_name {
      return Some(item.2)
    }
  }
  None
}
