/// SunLot 编译器内建原语对照表（对齐 docs/一致性验证.md 的 moonbitlang/core 297 项内建名族分类）。
///
/// 每个内建名映射到编译器直接降级方式或运行库函数。底层对象布局与分配、引用计数、
/// 字符串与字节串、数组与定长数组、闭包、错误与恐慌、退出、根帧、模块描述符与平台原语
/// 均由 运行库/ 下的 SunLot 源码提供；编译器内建表只负责选择指令或调用运行库入口。

pub(all) enum BuiltinFamily {
  FGlobal
  FBoolCharNarrow
  FSignedInt
  FUnsignedInt
  FFloat64
  FString
  FBytes
  FArrayFixed
  FArrayView
  FVector128
}

pub fn builtin_family_name(family : BuiltinFamily) -> String {
  match family {
    FGlobal => "全局与运行"
    FBoolCharNarrow => "布尔、字符与8/16位转换"
    FSignedInt => "有符号32/64位整数"
    FUnsignedInt => "无符号32/64位整数"
    FFloat64 => "双精度浮点"
    FString => "字符串与字符串视图"
    FBytes => "字节串与字节视图"
    FArrayFixed => "数组与定长数组"
    FArrayView => "数组视图"
    FVector128 => "128位向量"
  }
}

fn starts_with(text : String, prefix : String) -> Bool {
  if prefix.length() > text.length() {
    return false
  }
  for i in 0..<prefix.length() {
    if text.at(i) != prefix.at(i) {
      return false
    }
  }
  true
}

/// 返回内建名所属功能族；已知名称返回功能族，其余返回空。
pub fn builtin_family_of(name : String) -> BuiltinFamily? {
  let globals : Array[String] = ["%abort", "%eprintln", "%error.to_string", "%identity", "%ignore", "%loc_to_string", "%panic", "%println", "%refeq", "%unsafe_is_unique_ref"]
  for item in globals {
    if item == name {
      return Some(FGlobal)
    }
  }
  if starts_with(name, "%bool_") || starts_with(name, "%char") || starts_with(name, "%byte_") || starts_with(name, "%u16_") {
    return Some(FBoolCharNarrow)
  }
  if starts_with(name, "%i32") || starts_with(name, "%i64") {
    return Some(FSignedInt)
  }
  if starts_with(name, "%u32") || starts_with(name, "%u64") {
    return Some(FUnsignedInt)
  }
  if starts_with(name, "%f64") {
    return Some(FFloat64)
  }
  if starts_with(name, "%stringview") || starts_with(name, "%string") {
    return Some(FString)
  }
  if starts_with(name, "%bytesview") || starts_with(name, "%bytes") {
    return Some(FBytes)
  }
  if starts_with(name, "%fixedarray") || starts_with(name, "%array.") {
    return Some(FArrayFixed)
  }
  if starts_with(name, "%arrayview") || starts_with(name, "%mutarrayview") || starts_with(name, "%readonlyarray") {
    return Some(FArrayView)
  }
  if starts_with(name, "%v128") {
    return Some(FVector128)
  }
  None
}

/// 返回内建名的编译器降级方式或运行库函数映射。
