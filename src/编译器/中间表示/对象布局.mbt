/// SunLot 对象布局描述。
///
/// 所有受管理对象按 8 字节对齐，对象头为 16 字节，载荷紧随其后：
///   偏移 0：元信息字。位 0 至 31 为引用计数；位 32 至 39 为对象种类；
///           位 40 至 47 为标志位；位 48 至 55 为周期收集状态；其余位保留。
///   偏移 8：类型描述指针，指向只读类型描述；标量载荷或文本可为空。
///   偏移 16：载荷起始。
///
/// 文本对象载荷起始为 64 位码元数量字段，随后为连续 UTF-16 码元。
/// 字节串对象布局相同，载荷为字节序列。

/// 对象头大小（字节）。
pub const OBJECT_HEADER_SIZE : Int = 16
/// 类型描述指针偏移（字节）。
pub const TYPE_DESC_PTR_OFFSET : Int = 8
/// 载荷起始偏移（字节）。
pub const PAYLOAD_OFFSET : Int = 16
/// 文本或字节串载荷中的长度字段偏移（相对对象起始）。
pub const SEQUENCE_LENGTH_OFFSET : Int = 16
/// 文本或字节串载荷中的数据起始偏移（相对对象起始）。
pub const SEQUENCE_DATA_OFFSET : Int = 24
/// 数组对象的载荷字段偏移：长度、缓冲区引用、元素类型标识。
pub const ARRAY_LENGTH_OFFSET : Int = 16
pub const ARRAY_BUFFER_OFFSET : Int = 24
pub const ARRAY_ELEM_TYPE_OFFSET : Int = 32
/// 错误对象载荷字段偏移：错误类型标识、消息文本引用、错误载荷。
pub const ERROR_TYPE_OFFSET : Int = 16
pub const ERROR_MESSAGE_OFFSET : Int = 24
pub const ERROR_PAYLOAD_OFFSET : Int = 32
/// 闭包对象载荷字段偏移：代码入口、环境指针。
pub const CLOSURE_ENTRY_OFFSET : Int = 16
pub const CLOSURE_ENV_OFFSET : Int = 24
/// 枚举对象载荷字段偏移：判别子，随后为载荷字段。
pub const ENUM_TAG_OFFSET : Int = 16
pub const ENUM_PAYLOAD_OFFSET : Int = 24


/// 记录与元组载荷偏移。
pub const STRUCT_DATA_OFFSET : Int = 16
pub const TUPLE_LENGTH_OFFSET : Int = 16
pub const TUPLE_DATA_OFFSET : Int = 24
/// 映射对象载荷：长度、容量、条目缓冲指针。
pub const MAP_LENGTH_OFFSET : Int = 16
pub const MAP_CAPACITY_OFFSET : Int = 24
pub const MAP_ENTRIES_OFFSET : Int = 32
/// 缓冲区对象载荷：容量、元素槽区。
pub const BUFFER_CAPACITY_OFFSET : Int = 16
pub const BUFFER_DATA_OFFSET : Int = 24
/// 只读表对象载荷：长度、键值对区。
pub const TABLE_LENGTH_OFFSET : Int = 16
pub const TABLE_DATA_OFFSET : Int = 24
/// 映射与表条目大小：键 8 字节、值 8 字节。
pub const MAP_ENTRY_SIZE : Int = 16
/// 迭代器对象载荷：目标对象与当前位置。
pub const ITERATOR_TARGET_OFFSET : Int = 16
pub const ITERATOR_INDEX_OFFSET : Int = 24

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
    KRefCell => "引用单元"
    KIterator => "迭代器"
    KExternal => "外部资源"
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

/// 枚举构造子描述。
pub(all) struct EnumCaseDesc {
  name : String
  tag : Int
  payload : Array[Ty]
}

/// 类型描述。运行期通过对象头偏移 8 的指针访问。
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
  id : TypeId,
  name : String,
  fields : Array[StructFieldDesc],
  module_source : String,
) -> TypeDesc {
  let mut size = OBJECT_HEADER_SIZE
  let bitmap : Array[Bool] = []
  for field in fields {
    let field_size = ty_size(field.ty)
    let align = ty_align(field.ty)
    size = align_up(size, align) + field_size
    bitmap.push(is_managed(field.ty))
  }
  {
    id,
    name,
    kind: KStruct,
    size: align_up(size, 8),
    align: 8,
    fields,
    cases: [],
    ref_bitmap: bitmap,
    error_name: "",
    module_source,
  }
}

/// 创建枚举类型描述。
pub fn enum_type_desc(
  id : TypeId,
  name : String,
  cases : Array[EnumCaseDesc],
  module_source : String,
) -> TypeDesc {
  let mut max_payload = 0
  for item in cases {
    let mut size = 0
    for ty in item.payload {
      size = align_up(size, ty_align(ty)) + ty_size(ty)
    }
    if size > max_payload {
      max_payload = size
    }
  }
  {
    id,
    name,
    kind: KEnum,
    size: align_up(OBJECT_HEADER_SIZE + 8 + max_payload, 8),
    align: 8,
    fields: [],
    cases,
    ref_bitmap: [],
    error_name: "",
    module_source,
  }
}

/// 创建错误类型描述。
pub fn error_type_desc(id : TypeId, name : String, module_source : String) -> TypeDesc {
  {
    id,
    name,
    kind: KError,
    size: OBJECT_HEADER_SIZE + 24,
    align: 8,
    fields: [],
    cases: [],
    ref_bitmap: [true, true, false],
    error_name: name,
    module_source,
  }
}

/// 向上对齐到指定对齐。
pub fn align_up(value : Int, align : Int) -> Int {
  if align <= 1 {
    return value
  }
  let rem = value % align
  if rem == 0 {
    value
  } else {
    value + (align - rem)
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
