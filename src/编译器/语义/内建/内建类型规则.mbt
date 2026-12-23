// SunLot 语义层 · 职责：内建类型规则、错误效应标记、可常量性标记与规则查询。

///|
fn make_rule(
name : String,
source : String,
params : String,
result : String,
purpose : String,
) -> BuiltinTypeRule {
  // 运行期错误效应只来自可能触发陷阱、越界、除零、断言失败或程序中止的运算。
  let error_effect = match name {
    "%panic" | "%abort" | "assert_true" | "assert_eq" =>
      true
    "%i32_div" | "%i32_mod" | "%i64_div" | "%i64_mod" |
    "%u32.div" | "%u32.mod" | "%u64.div" | "%u64.mod" =>
      true
    "%array.get" | "%array.set" | "%fixedarray.get" | "%fixedarray.set" |
    "%fixedarray.copy" | "%fixedarray.fill" | "%arrayview.get" |
    "%mutarrayview.set" | "%string_get" | "%string.substring" | "%bytes_get" |
    "String::substring" =>
      true
    "%f64_to_i32" | "%f64_to_i64" =>
      true
    _ => false
  }
  // 可常量折叠标记覆盖无错误效应的标量纯运算与长度、比较查询。
  let constant = !error_effect &&
    (name.starts_with("%i32") || name.starts_with("%i64") ||
      name.starts_with("%u32") || name.starts_with("%u64") ||
      name.starts_with("%f64") || name.starts_with("%bool") ||
      name.starts_with("%char") || name.starts_with("%byte") ||
      name.starts_with("%u16") || name == "%identity" ||
      name == "%string_length" || name == "%bytes_length" ||
      name == "%string_eq" || name == "%bytes.equal" ||
      name == "Array::length" ||
      name == "String::length" || name == "String::compare" ||
      name == "Bytes::length")
  make_rule_full(name, source, params, result, purpose, error_effect, constant)
}

///|
/// 完整字段构造规则条目，显式记录错误效应与可常量性。
fn make_rule_full(
name : String,
source : String,
params : String,
result : String,
purpose : String,
error_effect : Bool,
constant : Bool,
) -> BuiltinTypeRule {
  {
    name: name,
    source: source,
    params: params,
    result: result,
    purpose: purpose,
    error_effect: error_effect,
    constant: constant,
  }
}

///|
/// 按功能族列出内建名及其参数与返回类型规则。来源限定为编译器内建原语与 moonbitlang/core 导入。
pub fn builtin_type_rules() -> Array[BuiltinTypeRule] {
  let intrinsic = "编译器内建原语"
  let core_import = "moonbitlang/core 导入"
  let rules : Array[BuiltinTypeRule] = [
    make_rule("%identity", intrinsic, "T", "T", "原样返回值"),
    make_rule("%ignore", intrinsic, "T", "空", "求值并丢弃结果"),
    make_rule("%refeq", intrinsic, "引用[A], 引用[B]", "真伪", "判断两个引用是否指向同一对象"),
    make_rule("%panic", intrinsic, "空", "底部类型", "触发运行期错误"),
    make_rule("%abort", intrinsic, "文本", "底部类型", "立即终止程序"),
    make_rule("%println", intrinsic, "文本", "空", "输出文本并换行"),
    make_rule("%eprintln", intrinsic, "文本", "空", "向标准错误输出文本并换行"),
    make_rule("%exit", intrinsic, "整数", "空", "设置进程退出码并终止程序"),
    make_rule("%error.to_string", intrinsic, "错误", "文本", "取得错误文本表示"),
    make_rule("%bool_not", intrinsic, "真伪", "真伪", "逻辑非"),
    make_rule("%bool_eq", intrinsic, "真伪, 真伪", "真伪", "真伪相等比较"),
    make_rule("%bool_compare", intrinsic, "真伪, 真伪", "整数", "真伪比较"),
    make_rule("%char_to_int", intrinsic, "字符", "整数", "字符转整数"),
    make_rule("%char_from_int", intrinsic, "整数", "字符", "整数转字符"),
    make_rule("%char.to_string", intrinsic, "字符", "文本", "字符转文本"),
    make_rule("%char_eq", intrinsic, "字符, 字符", "真伪", "字符相等比较"),
    make_rule("%char_compare", intrinsic, "字符, 字符", "整数", "字符比较"),
    make_rule("%byte_to_int", intrinsic, "字节", "整数", "八位无符号整数扩展为整数"),
    make_rule("%byte_to_u16", intrinsic, "字节", "十六位无符号整数", "八位无符号整数扩展为十六位无符号整数"),
    make_rule("%u16_to_byte", intrinsic, "十六位无符号整数", "字节", "十六位无符号整数截断为字节"),
    make_rule("%u16_to_i32", intrinsic, "十六位无符号整数", "整数", "十六位无符号整数扩展为整数"),
    make_rule("%u16_to_i64", intrinsic, "十六位无符号整数", "长整数", "十六位无符号整数扩展为长整数"),
    make_rule("%i32_add", intrinsic, "整数, 整数", "整数", "整数加法"),
    make_rule("%i32_sub", intrinsic, "整数, 整数", "整数", "整数减法"),
    make_rule("%i32_mul", intrinsic, "整数, 整数", "整数", "整数乘法"),
    make_rule("%i32_div", intrinsic, "整数, 整数", "整数", "整数除法"),
    make_rule("%i32_mod", intrinsic, "整数, 整数", "整数", "整数取余"),
    make_rule("%i32_neg", intrinsic, "整数", "整数", "整数取负"),
    make_rule("%i32_land", intrinsic, "整数, 整数", "整数", "整数按位与"),
    make_rule("%i32_lor", intrinsic, "整数, 整数", "整数", "整数按位或"),
    make_rule("%i32_lxor", intrinsic, "整数, 整数", "整数", "整数按位异或"),
    make_rule("%i32_lnot", intrinsic, "整数", "整数", "整数按位取反"),
    make_rule("%i32_shl", intrinsic, "整数, 整数", "整数", "整数左移"),
    make_rule("%i32_shr", intrinsic, "整数, 整数", "整数", "整数右移"),
    make_rule("%i32.eq", intrinsic, "整数, 整数", "真伪", "整数相等比较"),
    make_rule("%i32.ne", intrinsic, "整数, 整数", "真伪", "整数不等比较"),
    make_rule("%i32.lt", intrinsic, "整数, 整数", "真伪", "整数小于比较"),
    make_rule("%i32.le", intrinsic, "整数, 整数", "真伪", "整数小于等于比较"),
    make_rule("%i32.gt", intrinsic, "整数, 整数", "真伪", "整数大于比较"),
    make_rule("%i32.ge", intrinsic, "整数, 整数", "真伪", "整数大于等于比较"),
    make_rule("%i32_compare", intrinsic, "整数, 整数", "整数", "整数比较"),
    make_rule("%i32.abs", intrinsic, "整数", "整数", "整数绝对值"),
    make_rule("%i32_to_i64", intrinsic, "整数", "长整数", "整数扩展为长整数"),
    make_rule("%i32_to_byte", intrinsic, "整数", "字节", "整数截断为字节"),
    make_rule("%i32_to_u16", intrinsic, "整数", "十六位无符号整数", "整数截断为十六位无符号整数"),
    make_rule("%i32_to_f64", intrinsic, "整数", "数值", "整数转换为数值"),
    make_rule("%i32.to_u32_reinterpret", intrinsic, "整数", "三十二位无符号整数", "整数按位模式转换为三十二位无符号整数"),
    make_rule("%i64_add", intrinsic, "长整数, 长整数", "长整数", "长整数加法"),
    make_rule("%i64_sub", intrinsic, "长整数, 长整数", "长整数", "长整数减法"),
    make_rule("%i64_mul", intrinsic, "长整数, 长整数", "长整数", "长整数乘法"),
    make_rule("%i64_div", intrinsic, "长整数, 长整数", "长整数", "长整数除法"),
    make_rule("%i64_mod", intrinsic, "长整数, 长整数", "长整数", "长整数取余"),
    make_rule("%i64_land", intrinsic, "长整数, 长整数", "长整数", "长整数按位与"),
    make_rule("%i64_lor", intrinsic, "长整数, 长整数", "长整数", "长整数按位或"),
    make_rule("%i64_lxor", intrinsic, "长整数, 长整数", "长整数", "长整数按位异或"),
    make_rule("%i64_lnot", intrinsic, "长整数", "长整数", "长整数按位取反"),
    make_rule("%i64_shl", intrinsic, "长整数, 整数", "长整数", "长整数左移"),
    make_rule("%i64_shr", intrinsic, "长整数, 整数", "长整数", "长整数右移"),
    make_rule("%i64_eq", intrinsic, "长整数, 长整数", "真伪", "长整数相等比较"),
    make_rule("%i64_ne", intrinsic, "长整数, 长整数", "真伪", "长整数不等比较"),
    make_rule("%i64.lt", intrinsic, "长整数, 长整数", "真伪", "长整数小于比较"),
    make_rule("%i64.le", intrinsic, "长整数, 长整数", "真伪", "长整数小于等于比较"),
    make_rule("%i64.gt", intrinsic, "长整数, 长整数", "真伪", "长整数大于比较"),
    make_rule("%i64.ge", intrinsic, "长整数, 长整数", "真伪", "长整数大于等于比较"),
    make_rule("%i64.to_u64_reinterpret", intrinsic, "长整数", "六十四位无符号整数", "长整数按位模式转换为六十四位无符号整数"),
    make_rule("%u32.add", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "无符号整数加法"),
    make_rule("%u32.sub", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "无符号整数减法"),
    make_rule("%u32.mul", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "无符号整数乘法"),
    make_rule("%u32.div", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "无符号整数除法"),
    make_rule("%u32.mod", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "无符号整数取余"),
    make_rule("%u32.bitand", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "逻辑与位运算"),
    make_rule("%u32.bitor", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "逻辑或位运算"),
    make_rule("%u32.bitxor", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "三十二位无符号整数", "逻辑异或位运算"),
    make_rule("%u32.bitnot", intrinsic, "三十二位无符号整数", "三十二位无符号整数", "逻辑取反位运算"),
    make_rule("%u32.shl", intrinsic, "三十二位无符号整数, 整数", "三十二位无符号整数", "无符号整数左移"),
    make_rule("%u32.shr", intrinsic, "三十二位无符号整数, 整数", "三十二位无符号整数", "无符号整数右移"),
    make_rule("%u32.compare", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "整数", "无符号整数比较"),
    make_rule("%u32.eq", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "真伪", "无符号整数相等比较"),
    make_rule("%u32.ne", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "真伪", "无符号整数不等比较"),
    make_rule("%u32.lt", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "真伪", "无符号整数小于比较"),
    make_rule("%u32.le", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "真伪", "无符号整数小于等于比较"),
    make_rule("%u32.gt", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "真伪", "无符号整数大于比较"),
    make_rule("%u32.ge", intrinsic, "三十二位无符号整数, 三十二位无符号整数", "真伪", "无符号整数大于等于比较"),
    make_rule("%u32.to_f64", intrinsic, "三十二位无符号整数", "数值", "无符号整数转换为数值"),
    make_rule("%u32.to_u64", intrinsic, "三十二位无符号整数", "六十四位无符号整数", "无符号整数扩展"),
    make_rule("%u32.to_i32_reinterpret", intrinsic, "三十二位无符号整数", "整数", "三十二位无符号整数按位模式转换为整数"),
    make_rule("%u64.add", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位无符号整数加法"),
    make_rule("%u64.sub", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位无符号整数减法"),
    make_rule("%u64.mul", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位无符号整数乘法"),
    make_rule("%u64.div", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位无符号整数除法"),
    make_rule("%u64.mod", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位无符号整数取余"),
    make_rule("%u64.bitand", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位按位与"),
    make_rule("%u64.bitor", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位按位或"),
    make_rule("%u64.bitxor", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "六十四位无符号整数", "六十四位按位异或"),
    make_rule("%u64.bitnot", intrinsic, "六十四位无符号整数", "六十四位无符号整数", "六十四位按位取反"),
    make_rule("%u64.shl", intrinsic, "六十四位无符号整数, 整数", "六十四位无符号整数", "六十四位左移"),
    make_rule("%u64.shr", intrinsic, "六十四位无符号整数, 整数", "六十四位无符号整数", "六十四位右移"),
    make_rule("%u64.eq", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "真伪", "六十四位相等比较"),
    make_rule("%u64.ne", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "真伪", "六十四位不等比较"),
    make_rule("%u64.lt", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "真伪", "六十四位小于比较"),
    make_rule("%u64.le", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "真伪", "六十四位小于等于比较"),
    make_rule("%u64.gt", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "真伪", "六十四位大于比较"),
    make_rule("%u64.ge", intrinsic, "六十四位无符号整数, 六十四位无符号整数", "真伪", "六十四位大于等于比较"),
    make_rule("%u64.to_f64", intrinsic, "六十四位无符号整数", "数值", "六十四位无符号整数转换为数值"),
    make_rule("%u64.to_i64_reinterpret", intrinsic, "六十四位无符号整数", "长整数", "按位模式转换为长整数"),
    make_rule("%u64.to_i32", intrinsic, "六十四位无符号整数", "整数", "截断为整数"),
    make_rule("%u64.to_u32", intrinsic, "六十四位无符号整数", "三十二位无符号整数", "截断为三十二位无符号整数"),
    make_rule("%f64_add", intrinsic, "数值, 数值", "数值", "数值加法"),
    make_rule("%f64_sub", intrinsic, "数值, 数值", "数值", "数值减法"),
    make_rule("%f64_mul", intrinsic, "数值, 数值", "数值", "数值乘法"),
    make_rule("%f64_div", intrinsic, "数值, 数值", "数值", "数值除法"),
    make_rule("%f64_neg", intrinsic, "数值", "数值", "数值取负"),
    make_rule("%f64.abs", intrinsic, "数值", "数值", "数值绝对值"),
    make_rule("%f64.sqrt", intrinsic, "数值", "数值", "数值平方根"),
    make_rule("%f64_eq", intrinsic, "数值, 数值", "真伪", "数值相等比较"),
    make_rule("%f64_ne", intrinsic, "数值, 数值", "真伪", "数值不等比较"),
    make_rule("%f64.lt", intrinsic, "数值, 数值", "真伪", "数值小于比较"),
    make_rule("%f64.le", intrinsic, "数值, 数值", "真伪", "数值小于等于比较"),
    make_rule("%f64.gt", intrinsic, "数值, 数值", "真伪", "数值大于比较"),
    make_rule("%f64.ge", intrinsic, "数值, 数值", "真伪", "数值大于等于比较"),
    make_rule("%f64_compare", intrinsic, "数值, 数值", "整数", "数值比较"),
    make_rule("%f64.to_string", intrinsic, "数值", "文本", "数值转文本"),
    make_rule("%f64_to_i32", intrinsic, "数值", "整数", "数值转换为整数"),
    make_rule("%f64_to_i64", intrinsic, "数值", "长整数", "数值转换为长整数"),
    make_rule("%f64_to_i64_reinterpret", intrinsic, "数值", "长整数", "按位模式转换为长整数"),
    make_rule("%string_length", intrinsic, "文本", "整数", "读取文本码元长度"),
    make_rule("%string_add", intrinsic, "文本, 文本", "文本", "拼接文本"),
    make_rule("%string_get", intrinsic, "文本, 整数", "十六位无符号整数", "按码元下标读取文本"),
    make_rule("%string.substring", intrinsic, "文本, 整数, 整数", "文本", "截取文本片段"),
    make_rule("%string_eq", intrinsic, "文本, 文本", "真伪", "文本相等比较"),
    make_rule("FixedArray::make_and_blit", core_import, "定长数组, 整数, 元素, 整数, 整数, 整数", "定长数组", "按容量分配并复制定长数组前缀"),
    make_rule("Bytes::from_array", core_import, "表视图[字节]", "字节串", "从字节视图复制字节串"),
    make_rule("%bytes_length", intrinsic, "字节串", "整数", "读取字节串长度"),
    make_rule("%bytes_get", intrinsic, "字节串, 整数", "字节", "按字节下标读取字节串"),
    make_rule("%bytes.equal", intrinsic, "字节串, 字节串", "真伪", "字节串相等比较"),
    make_rule("%bytes_make", intrinsic, "整数, 字节", "字节串", "创建字节串"),
    make_rule("%array.length", intrinsic, "表[T]", "整数", "读取表长度"),
    make_rule("%array.get", intrinsic, "表[T], 整数", "T", "读取表元素"),
    make_rule("%array.set", intrinsic, "表[T], 整数, T", "空", "写入表元素"),
    make_rule("%fixedarray.length", intrinsic, "定长表[T]", "整数", "读取定长表长度"),
    make_rule("%fixedarray.make", intrinsic, "整数, T", "定长表[T]", "创建定长表"),
    make_rule("FixedArray::make_and_blit", core_import, "定长表[T], 整数, T, 整数, 整数, 整数", "定长表[T]", "按容量分配并复制定长表片段"),
    make_rule("Bytes::from_array", core_import, "表视图[字节]", "字节串", "从字节视图复制字节串"),
    make_rule("%fixedarray.get", intrinsic, "定长表[T], 整数", "T", "读取定长表元素"),
    make_rule("%fixedarray.set", intrinsic, "定长表[T], 整数, T", "空", "写入定长表元素"),
    make_rule("%fixedarray.copy", intrinsic, "定长表[T], 整数, 定长表[T], 整数, 整数", "空", "复制定长表片段"),
    make_rule("%fixedarray.fill", intrinsic, "定长表[T], 整数, 整数, T", "空", "填充定长表"),
    make_rule("%arrayview.length", intrinsic, "表视图[T]", "整数", "读取表视图长度"),
    make_rule("%arrayview.get", intrinsic, "表视图[T], 整数", "T", "读取表视图元素"),
    make_rule("%mutarrayview.set", intrinsic, "可变表视图[T], 整数, T", "空", "写入可变表视图元素"),
    make_rule("%v128.make", intrinsic, "长整数, 长整数", "128 位向量", "构造 128 位向量"),
    make_rule("V128::splat", intrinsic, "数值", "128 位向量", "将标量广播为 128 位向量"),
    make_rule("%v128.lo", intrinsic, "128 位向量", "长整数", "取 128 位向量低半"),
    make_rule("%v128.hi", intrinsic, "128 位向量", "长整数", "取 128 位向量高半"),
    make_rule("Array::length", core_import, "表[T]", "整数", "core 表长度方法，调用 %array.length"),
    make_rule("Array::push", core_import, "表[T], T", "空", "core 表追加方法"),
    make_rule("Array::pop", core_import, "表[T]", "可选[T]", "core 表弹出方法"),
    make_rule("Array::make", core_import, "整数, T", "表[T]", "core 表创建方法"),
    make_rule("String::length", core_import, "文本", "整数", "core 文本长度方法，调用 %string_length"),
    make_rule("String::substring", core_import, "文本, 整数, 整数", "文本", "core 文本切片方法"),
    make_rule("String::compare", core_import, "文本, 文本", "整数", "core 文本比较方法"),
    make_rule("Bytes::length", core_import, "字节串", "整数", "core 字节串长度方法"),
    make_rule("Ref::Ref", core_import, "T", "引用[T]", "core 引用构造"),
    make_rule("Ref.val", core_import, "引用[T]", "T", "core 引用字段读取与写入"),
    make_rule("assert_true", core_import, "真伪", "空", "core 断言函数"),
    make_rule("assert_eq", core_import, "T, T", "空", "core 相等断言函数"),
]
for rule in builtin_extra_type_rules() {
  rules.push(rule)
}
rules
}

///|
/// 按内建名查询类型规则。
pub fn lookup_builtin_type_rule(name : String) -> BuiltinTypeRule? {
  let mut found : BuiltinTypeRule? = None
  for rule in builtin_type_rules() {
    if rule.name == name {
      found = Some(rule)
    }
  }
  found
}
