// 内建目录 · 职责：内建类型、函数、原语与构造子登记数据。

///|
fn make_entry(
  name : String,
  moonbit_name : String,
  source : String,
  purpose : String,
  primitive : String,
) -> BuiltinEntry {
  {
    name: name,
    moonbit_name: moonbit_name,
    source: source,
    purpose: purpose,
    primitive: primitive,
  }
}

///|
/// 内建类型登记表。
pub fn builtin_type_entries() -> Array[BuiltinEntry] {
  let primitive = "编译器内建类型"
  let core_import = "moonbitlang/core 导入"
  [
    make_entry("空", "Unit", primitive, "空值类型", ""),
    make_entry("真伪", "Bool", primitive, "真伪值类型", ""),
    make_entry("八位有符号整数", "Int8（MoonBit 公开类型表未列出，由原生通道提供）", primitive, "8 位有符号整数", ""),
    make_entry("八位无符号整数", "Byte", primitive, "8 位无符号整数；简称字节", ""),
    make_entry("字节", "Byte", primitive, "单个字节，与八位无符号整数同型", ""),
    make_entry("十六位有符号整数", "Int16", primitive, "16 位有符号整数", ""),
    make_entry("十六位无符号整数", "UInt16", primitive, "16 位无符号整数", ""),
    make_entry("整数", "Int32，MoonBit 中 Int 为其别名", primitive, "32 位有符号整数，整数字面量默认类型", ""),
    make_entry("三十二位无符号整数", "UInt32，MoonBit 中 UInt 为其别名", primitive, "32 位无符号整数", ""),
    make_entry("长整数", "Int64", primitive, "64 位有符号整数", ""),
    make_entry("六十四位无符号整数", "UInt64", primitive, "64 位无符号整数", ""),
    make_entry("单精度数值", "Float", primitive, "IEEE 754 单精度数值", ""),
    make_entry("数值", "Double", primitive, "IEEE 754 数值，数值字面量默认类型", ""),
    make_entry("字符", "Char", primitive, "Unicode 标量值", ""),
    make_entry("文本", "String", core_import, "UTF-16 码元序列，类型定义来自 core", ""),
    make_entry("字节串", "Bytes", core_import, "不可变字节序列，类型定义来自 core", ""),
    make_entry("字节视图", "BytesView", core_import, "字节串切片产生的只读视图", ""),
    make_entry("文本视图", "StringView", core_import, "文本切片产生的只读视图", ""),
    make_entry("地址", "Address", primitive, "独立 64 位无符号机器地址", ""),
    make_entry("任意", "Any", core_import, "动态类型，类型定义来自 core", ""),
    make_entry("错误", "Error 与 Failure", core_import, "内置错误值，字段为代码与说明；通用错误由 core 提供", ""),
    make_entry("数据", "Json", core_import, "JSON 值类型，来自 core 数据包", ""),
    make_entry("正则", "Regex", core_import, "正则表达式类型，来自 core 正则包", ""),
    make_entry("BigInt", "BigInt", core_import, "任意精度整数，来自 core 大整数包", ""),
    make_entry("128 位向量", "V128", primitive, "128 位 SIMD 向量值", ""),
    make_entry("表", "Array[T]", core_import, "有序可增长表，下标从一算起；对应 core 数组", ""),
    make_entry("定长表", "FixedArray[T]", core_import, "长度固定的表；对应 core 定长数组", ""),
    make_entry("表视图", "ArrayView[T]", core_import, "数组切片产生的视图，共享底层缓冲区并记录起止下标", ""),
    make_entry("可变表视图", "ArrayViewMut[T] 与 MutArrayView[T]", core_import, "可写表视图，记录起止下标并允许按下标写入", ""),
    make_entry("映射", "Map[K, V]", core_import, "保持插入顺序的键值映射；来自 core 映射包", ""),
    make_entry("可选", "Option[T]，MoonBit 中写作 T?", core_import, "可选值类型；来自 core 枚举定义", ""),
    make_entry("成败", "Result[T, E]", core_import, "成功值与失败值二选一的成败类型；来自 core 枚举定义", ""),
    make_entry("引用", "Ref[T]", core_import, "引用单元；来自 core 引用包", ""),
    make_entry("记录", "struct", primitive, "具名记录类型，对应 MoonBit struct", ""),
    make_entry("枚举", "enum", primitive, "具名枚举类型，对应 MoonBit 枚举", ""),
    make_entry("元组", "Tuple", primitive, "有序元组类型", ""),
    make_entry("函数类型", "函数类型", primitive, "函数值类型", ""),
  ]
}

///|
/// 内建运算登记表：编译器原语与 core 导入的函数或方法。
pub fn builtin_function_entries() -> Array[BuiltinEntry] {
  let intrinsic = "编译器内建原语"
  let core_import = "moonbitlang/core 导入"
  [
    make_entry("%array.length", "Array::length", intrinsic, "返回表元素个数", "数组长度"),
    make_entry("Array::push", "Array::push", core_import, "在表末尾追加元素", "数组扩容"),
    make_entry("Array::pop", "Array::pop", core_import, "弹出表末尾元素，返回可选值", "数组取"),
    make_entry("Array::make", "Array::make", core_import, "按长度与初值创建表", "新建数组"),
    make_entry("%array.get", "Array::op_get", intrinsic, "按索引读取表元素", "数组取"),
    make_entry("%array.set", "Array::op_set", intrinsic, "按索引写入表元素", "数组置"),
    make_entry("%fixedarray.length", "FixedArray::length", intrinsic, "返回定长表元素个数", "定长数组长度"),
    make_entry("%fixedarray.make", "FixedArray::make", intrinsic, "按长度与初值创建定长表", "新建定长数组"),
    make_entry("%fixedarray.get", "FixedArray::op_get", intrinsic, "按索引读取定长表元素", "定长数组取"),
    make_entry("%arrayview.length", "ArrayView::length", intrinsic, "返回表视图元素个数", "表视图长度"),
    make_entry("%arrayview.get", "ArrayView::get", intrinsic, "按索引读取表视图元素", "表视图取"),
    make_entry("%mutarrayview.set", "MutArrayView::set", intrinsic, "按索引写入可变表视图元素", "表视图置"),
    make_entry("%v128.make", "V128::make", intrinsic, "由高低两个长整数构造 128 位向量", "新建向量"),
    make_entry("V128::splat", "V128::splat", intrinsic, "将标量广播为 128 位向量", "向量广播"),
    make_entry("%fixedarray.set", "FixedArray::op_set", intrinsic, "按索引写入定长表元素", "定长数组置"),
    make_entry("%string_length", "String::length", intrinsic, "返回文本的 UTF-16 码元个数", "文本长度"),
    make_entry("%string_add", "String 的加运算", intrinsic, "拼接两段文本", "文本连接"),
    make_entry("%string.substring", "String::substring", intrinsic, "按起止码元下标截取文本", "文本切片"),
    make_entry("%string_get", "String::at", intrinsic, "按码元下标读取 UTF-16 码元", "文本取码元"),
    make_entry("String::compare", "String::compare", core_import, "按字典序比较两段文本", "文本比较"),
    make_entry("%bytes_length", "Bytes::length", intrinsic, "返回字节串字节数", "字节串长度"),
    make_entry("%bytes_get", "Bytes::op_get", intrinsic, "按字节下标读取字节", "字节串取字节"),
    make_entry("%bytes_make", "Bytes::make", intrinsic, "创建字节串", "新建字节串"),
    make_entry("Ref::Ref", "Ref(x)", core_import, "创建保存给定值的引用单元", "分配"),
    make_entry("Ref.val", "Ref.val", core_import, "读取或写入引用单元保存的值", "结构取字段"),
    make_entry("%i32.abs", "Int32::abs", intrinsic, "返回整数的绝对值", "整数绝对值"),
    make_entry("%i32_to_i64", "Int64::to_int", intrinsic, "整数扩展为长整数", "整数扩展"),
    make_entry("%i32_to_byte", "Byte::to_byte", intrinsic, "整数截断为八位无符号整数", "整数截断"),
    make_entry("%i32_to_u16", "UInt16::to_uint16", intrinsic, "整数截断为十六位无符号整数", "整数截断"),
    make_entry("%i64_to_i32", "Int32::to_int", intrinsic, "长整数截断为整数", "整数截断"),
    make_entry("%i32_to_f64", "Double::to_double", intrinsic, "整数转换为数值", "整数到浮点"),
    make_entry("%f64_to_i32", "Int32::to_int", intrinsic, "数值转换为整数", "浮点到整数"),
    make_entry("%f64_to_i64", "Int64::to_int", intrinsic, "数值转换为长整数", "浮点到整数"),
    make_entry("%f64_to_i64_reinterpret", "Double::to_int64", intrinsic, "按位模式转换数值", "整数位宽转换"),
    make_entry("%panic", "panic()", intrinsic, "立即中止程序并产生运行期错误", "运行期终止"),
    make_entry("%abort", "abort()", intrinsic, "立即中止程序", "运行期终止"),
    make_entry("%ignore", "ignore()", intrinsic, "求值并丢弃结果，返回空值", ""),
    make_entry("%println", "println()", intrinsic, "输出文本并换行", "输出"),
    make_entry("%eprintln", "eprintln()", intrinsic, "向标准错误输出文本并换行", "错误输出"),
    make_entry("写出错误", "eprintln()", intrinsic, "立即向标准错误输出文本并换行", "错误输出"),
    make_entry("%exit", "exit()", intrinsic, "设置进程退出码并终止程序", "退出"),
    make_entry("设置退出码", "exit()", intrinsic, "设置进程退出码并终止程序", "退出"),
make_entry("读内存字节", "", intrinsic, "按地址读取八位无符号值", "读内存字节"),
make_entry("写内存字节", "", intrinsic, "按地址写入八位无符号值", "写内存字节"),
make_entry("读内存半字", "", intrinsic, "按地址读取十六位无符号值", "读内存半字"),
make_entry("写内存半字", "", intrinsic, "按地址写入十六位无符号值", "写内存半字"),
make_entry("读内存双字", "", intrinsic, "按地址读取三十二位有符号值", "读内存双字"),
make_entry("写内存双字", "", intrinsic, "按地址写入三十二位有符号值", "写内存双字"),
make_entry("读内存长字", "", intrinsic, "按地址读取六十四位有符号值", "读内存长字"),
make_entry("写内存长字", "", intrinsic, "按地址写入六十四位有符号值", "写内存长字"),
make_entry("读内存数值", "", intrinsic, "按地址读取双精度数值位模式", "读内存数值"),
make_entry("写内存数值", "", intrinsic, "按地址写入双精度数值位模式", "写内存数值"),
make_entry("读端口字节", "", intrinsic, "x86 端口读八位", "读端口字节"),
make_entry("写端口字节", "", intrinsic, "x86 端口写八位", "写端口字节"),
make_entry("读端口双字", "", intrinsic, "x86 端口读三十二位", "读端口双字"),
make_entry("写端口双字", "", intrinsic, "x86 端口写三十二位", "写端口双字"),
make_entry("内存屏障", "", intrinsic, "发出完整内存屏障指令", "内存屏障"),
make_entry("文本地址", "", intrinsic, "取文本数据起始地址", "文本地址"),
make_entry("申请原始内存", "", intrinsic, "按字节数与对齐分配裸指针视图", "申请原始内存"),
make_entry("调整原始内存", "", intrinsic, "调整分配长度并保留内容", "调整原始内存"),
make_entry("释放原始内存", "", intrinsic, "释放原始内存", "释放原始内存"),
make_entry("指针偏移", "", intrinsic, "产生缩短范围的裸指针视图", "指针偏移"),
make_entry("指针长度", "", intrinsic, "返回视图可访问字节数", "指针长度"),
make_entry("指针地址", "", intrinsic, "返回视图当前数据地址", "指针地址"),
make_entry("读指针字节", "", intrinsic, "带范围检查读取视图内字节", "读指针字节"),
make_entry("写指针字节", "", intrinsic, "带范围检查写入视图内字节", "写指针字节"),
make_entry("复制原始内存", "", intrinsic, "重叠安全复制视图内容", "复制原始内存"),
make_entry("填充原始内存", "", intrinsic, "按字节填充视图内容", "填充原始内存"),
make_entry("外部裸指针", "", intrinsic, "构造不拥有所有权的裸指针视图", "外部裸指针"),

    make_entry("assert_true", "assert_true", core_import, "断言条件为真，失败时触发运行期错误", "条件跳转"),
    make_entry("assert_eq", "assert_eq", core_import, "断言两个值相等，失败时触发运行期错误", "条件跳转"),
  ]
}

///|
/// 编译器原语登记表：登记内建操作对应的中间表示指令。
pub fn builtin_primitive_entries() -> Array[BuiltinEntry] {
  let intrinsic = "编译器内建原语"
  let core_import = "moonbitlang/core 导入"
  [
    make_entry("%array.length", "Array::length", intrinsic, "读取表长度", "数组长度"),
    make_entry("%array.get", "Array::op_get", intrinsic, "读取表元素并做边界检查", "数组取"),
    make_entry("%array.set", "Array::op_set", intrinsic, "写入表元素并做边界检查", "数组置"),
    make_entry("Array::make", "Array::make", core_import, "分配表", "新建数组"),
    make_entry("Array::push", "Array::push", core_import, "追加元素并按需扩容", "数组扩容"),
    make_entry("%fixedarray.length", "FixedArray::length", intrinsic, "读取定长表长度", "定长数组长度"),
    make_entry("%fixedarray.make", "FixedArray::make", intrinsic, "分配定长表", "新建定长数组"),
    make_entry("%fixedarray.get", "FixedArray::op_get", intrinsic, "读取定长表元素", "定长数组取"),
    make_entry("%arrayview.length", "ArrayView::length", intrinsic, "读取表视图长度", "表视图长度"),
    make_entry("%arrayview.get", "ArrayView::get", intrinsic, "读取表视图元素", "表视图取"),
    make_entry("%mutarrayview.set", "MutArrayView::set", intrinsic, "写入可变表视图元素", "表视图置"),
    make_entry("%v128.make", "V128::make", intrinsic, "构造 128 位向量", "新建向量"),
    make_entry("V128::splat", "V128::splat", intrinsic, "广播标量为 128 位向量", "向量广播"),
    make_entry("%fixedarray.set", "FixedArray::op_set", intrinsic, "写入定长表元素", "定长数组置"),
    make_entry("%string_length", "String::length", intrinsic, "读取 UTF-16 码元长度", "文本长度"),
    make_entry("%string_get", "String::at", intrinsic, "读取指定码元", "文本取码元"),
    make_entry("%string_add", "String 的加运算", intrinsic, "拼接文本", "文本连接"),
    make_entry("%string.substring", "String::substring", intrinsic, "截取文本片段", "文本切片"),
    make_entry("%bytes_length", "Bytes::length", intrinsic, "读取字节串长度", "字节串长度"),
    make_entry("%bytes_get", "Bytes::op_get", intrinsic, "读取指定字节", "字节串取字节"),
    make_entry("%bytes_make", "Bytes::make", intrinsic, "创建字节串", "新建字节串"),
    make_entry("%panic", "panic()", intrinsic, "触发运行期错误并终止程序", "运行期终止"),
    make_entry("%abort", "abort()", intrinsic, "终止程序", "运行期终止"),
    make_entry("%ignore", "ignore()", intrinsic, "丢弃求值结果", ""),
    make_entry("%println", "println()", intrinsic, "输出文本并换行", "输出"),
  ]
}

///|
/// 内建构造子登记表：可选取值、成败取值与通用错误。
pub fn builtin_constructor_entries() -> Array[BuiltinEntry] {
  let core_import = "moonbitlang/core 导入"
  [
    make_entry("有值", "Some", core_import, "构造可选类型的非空值", "新建枚举"),
    make_entry("无值", "None", core_import, "构造可选类型的空值", "新建枚举"),
    make_entry("成功", "Ok 与 Success", core_import, "构造成败或错误结果的正常值", "新建枚举"),
    make_entry("失败", "Err", core_import, "构造成败类型的失败值", "新建枚举"),
    make_entry("报错", "Failure", core_import, "构造通用错误值，携带说明文本；也是错误结果失败分支构造子", "新建错误"),
  ]
}
