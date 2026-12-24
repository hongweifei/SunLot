/// SunLot 对象布局与类型描述。
///
/// 受管理对象布局由目标布局契约统一给出：对象头包含元信息字与类型描述指针，
/// 载荷紧随其后。元信息字位 0 至 31 为引用计数，位 32 至 39 为对象种类，
/// 位 40 至 47 为标志位，位 48 至 55 为周期收集状态。
/// 文本对象载荷为长度字段与连续 UTF-16 码元；字节串对象载荷为长度字段与字节序列。
/// 视图句柄载荷为源对象、起始下标与结束下标。
/// 各偏移量由 `TargetLayout` 推导，避免在类型层硬编码 64 位常量。

/// 元信息字中的永久引用计数。
pub const REFCOUNT_PERMANENT : UInt64 = 0x7FFFFFFFUL

/// 元信息字标志位（位于位 40 至 47）。
pub const FLAG_READONLY : UInt64 = 1UL
pub const FLAG_CYCLIC : UInt64 = 2UL
pub const FLAG_LARGE : UInt64 = 4UL
pub const FLAG_EXTERNAL : UInt64 = 8UL
pub const FLAG_CYCLE_CANDIDATE : UInt64 = 16UL
pub const FLAG_RELEASING : UInt64 = 32UL
pub const FLAG_ATOMIC : UInt64 = 64UL

/// 受管理对象种类。
#derive(Eq)
pub(all) enum ObjectKind {
  KStruct
  KTuple
  KEnum
  KError
  KArray
  KFixedArray
  KBuffer
  KString
  KBytes
  KMap
  KTable
  KClosure
  KEnv
  KRefCell
  KIterator
  KExternal
  KDynamic
}

/// 返回对象种类的编码值（写入元信息字位 32 至 39）。
pub fn object_kind_code(kind : ObjectKind) -> UInt64 {
  match kind {
    KStruct => 1UL
    KTuple => 2UL
    KEnum => 3UL
    KError => 4UL
    KArray => 5UL
    KFixedArray => 6UL
    KBuffer => 7UL
    KString => 8UL
    KBytes => 9UL
    KMap => 10UL
    KTable => 11UL
    KClosure => 12UL
    KEnv => 13UL
    KRefCell => 14UL
    KIterator => 15UL
    KExternal => 16UL
    KDynamic => 17UL
  }
}

/// 返回对象种类的可读名称。
pub fn object_kind_name(kind : ObjectKind) -> String {
  match kind {
    KStruct => "结构体"
    KTuple => "元组"
    KEnum => "枚举"
    KError => "错误"
    KArray => "数组"
    KFixedArray => "定长数组"
    KBuffer => "缓冲区"
    KString => "字符串"
    KBytes => "字节串"
    KMap => "映射"
    KTable => "表"
    KClosure => "闭包"
    KEnv => "环境"
    KRefCell => "引用单元或视图"
    KIterator => "迭代器"
    KExternal => "外部资源"
    KDynamic => "动态值"
  }
}

/// 打包对象头元信息字。
pub fn pack_meta(
  refcount : UInt64,
  kind : ObjectKind,
  flags : UInt64,
  cycle_state : UInt64,
) -> UInt64 {
  (refcount & 0xFFFFFFFFUL) | ((object_kind_code(kind) & 0xFFUL) << 32) |
  ((flags & 0xFFUL) << 40) | ((cycle_state & 0xFFUL) << 48)
}

/// 从元信息字提取引用计数。
pub fn meta_refcount(word : UInt64) -> UInt64 {
  word & 0xFFFFFFFFUL
}

/// 从元信息字提取对象种类编码。
pub fn meta_kind_code(word : UInt64) -> UInt64 {
  (word >> 32) & 0xFFUL
}

/// 从元信息字提取标志位。
pub fn meta_flags(word : UInt64) -> UInt64 {
  (word >> 40) & 0xFFUL
}

/// 从元信息字提取周期收集状态。
pub fn meta_cycle_state(word : UInt64) -> UInt64 {
  (word >> 48) & 0xFFUL
}

/// 结构体字段描述。
pub(all) struct StructFieldDesc {
  name : String
  ty : Ty
  mutable : Bool
}

/// 枚举与错误构造子描述。
pub(all) struct EnumCaseDesc {
  name : String
  tag : Int
  payload : Array[Ty]
}

/// 类型描述。运行期通过对象头类型描述指针偏移访问。
pub(all) struct TypeDesc {
  id : TypeId
  name : String
  kind : ObjectKind
  size : Int
  align : Int
  fields : Array[StructFieldDesc]
  cases : Array[EnumCaseDesc]
  ref_bitmap : Array[Bool]
  error_name : String
  module_source : String
}

/// 创建结构体类型描述。
pub fn struct_type_desc(
  layout : TargetLayout,
  id : TypeId,
  name : String,
  fields : Array[StructFieldDesc],
  module_source : String,
) -> TypeDesc {
  let info = struct_layout_info(layout, fields)
  {
    id,
    name,
    kind: KStruct,
    size: info.size,
    align: info.align,
    fields,
    cases: [],
    ref_bitmap: info.ref_bitmap,
    error_name: "",
    module_source,
  }
}

/// 创建枚举类型描述。
pub fn enum_type_desc(
  layout : TargetLayout,
  id : TypeId,
  name : String,
  cases : Array[EnumCaseDesc],
  module_source : String,
) -> TypeDesc {
  let info = enum_layout_info(layout, cases)
  {
    id,
    name,
    kind: KEnum,
    size: info.size,
    align: info.align,
    fields: [],
    cases,
    ref_bitmap: info.ref_bitmap,
    error_name: "",
    module_source,
  }
}

/// 创建错误类型描述，保留各错误构造子的载荷类型并计算错误对象布局。
pub fn error_type_desc(
  layout : TargetLayout,
  id : TypeId,
  name : String,
  cases : Array[EnumCaseDesc],
  module_source : String,
) -> TypeDesc {
  let info = error_layout_info(layout, cases)
  {
    id,
    name,
    kind: KError,
    size: info.size,
    align: info.align,
    fields: [],
    cases,
    ref_bitmap: info.ref_bitmap,
    error_name: name,
    module_source,
  }
}

/// 计算常量文本对象的元信息字：永久引用计数、只读标志。
pub fn constant_text_meta() -> UInt64 {
  pack_meta(REFCOUNT_PERMANENT, KString, FLAG_READONLY, 0UL)
}

/// 计算常量字节串对象的元信息字：永久引用计数、只读标志。
pub fn constant_bytes_meta() -> UInt64 {
  pack_meta(REFCOUNT_PERMANENT, KBytes, FLAG_READONLY, 0UL)
}
