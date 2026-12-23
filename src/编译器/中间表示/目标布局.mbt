/// SunLot 中间表示目标布局契约。
///
/// 布局契约集中描述目标指针宽度、对齐与端序，并据此计算类型大小、对齐、
/// 对象头、载荷字段、枚举判别子、错误载荷与视图句柄偏移。
/// 后端、校验器与类型描述构造统一读取本契约，不在各层硬编码目标常量。

/// 目标端序。
#derive(Eq)
pub(all) enum Endianness {
  Little
  Big
}

/// 目标数据布局。
#derive(Eq)
pub(all) struct TargetLayout {
  /// 指针与机器字字节数。
  pointer_bytes : Int
  /// 指针与机器字自然对齐字节数。
  pointer_align : Int
  /// 栈帧与调用参数区对齐字节数。
  stack_align : Int
  /// 目标端序。
  endian : Endianness
}

/// 默认 64 位小端布局。
pub fn default_target_layout() -> TargetLayout {
  {
    pointer_bytes: 8,
    pointer_align: 8,
    stack_align: 16,
    endian: Endianness::Little,
  }
}

/// 由目标参数构造布局契约；指针宽度低于 64 位时按字节取自然对齐。
pub fn target_layout_from_params(
  pointer_width : Int,
  endian : String,
  stack_align : Int,
) -> TargetLayout {
  let pointer_bytes = if pointer_width >= 8 {
    pointer_width / 8
  } else {
    8
  }
  let pointer_align = if pointer_bytes >= 8 { 8 } else { pointer_bytes }
  let ordered = match endian {
    "big" | "Big" | "大端" => Endianness::Big
    _ => Endianness::Little
  }
  {
    pointer_bytes,
    pointer_align,
    stack_align,
    endian: ordered,
  }
}

/// 判断布局契约是否有效。
pub fn TargetLayout::is_valid(self : TargetLayout) -> Bool {
  self.pointer_bytes == 4 || self.pointer_bytes == 8
}

/// 判断当前后端是否支持该布局契约的机器码生成。
pub fn TargetLayout::is_supported_native(self : TargetLayout) -> Bool {
  self.pointer_bytes == 8 && self.pointer_align == 8 &&
  self.stack_align >= 8 && self.endian is Endianness::Little
}

/// 机器字字节数。
pub fn TargetLayout::word_bytes(self : TargetLayout) -> Int {
  self.pointer_bytes
}

/// 机器字对齐字节数。
pub fn TargetLayout::word_align(self : TargetLayout) -> Int {
  self.pointer_align
}

/// 对象头大小。
pub fn TargetLayout::object_header_size(self : TargetLayout) -> Int {
  self.pointer_bytes * 2
}

/// 元信息字字节数。
pub fn TargetLayout::meta_word_bytes(self : TargetLayout) -> Int {
  self.pointer_bytes
}

/// 类型描述指针偏移。
pub fn TargetLayout::type_desc_offset(self : TargetLayout) -> Int {
  self.pointer_bytes
}

/// 载荷起始偏移。
pub fn TargetLayout::payload_offset(self : TargetLayout) -> Int {
  self.pointer_bytes * 2
}

/// 文本或字节串长度字段偏移。
pub fn TargetLayout::sequence_length_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 文本或字节串数据起始偏移。
pub fn TargetLayout::sequence_data_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 数组长度字段偏移。
pub fn TargetLayout::array_length_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 数组缓冲区引用偏移。
pub fn TargetLayout::array_buffer_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 数组元素类型标识偏移。
pub fn TargetLayout::array_elem_type_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes * 2
}

/// 错误代码字段偏移。
pub fn TargetLayout::error_type_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 错误结果对象中成功值或错误值字段偏移（错误结果对象以载荷字为状态标志）。
pub fn TargetLayout::result_value_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 错误消息字段偏移。
pub fn TargetLayout::error_message_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 错误载荷字段偏移。
pub fn TargetLayout::error_payload_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes * 2
}

/// 闭包入口字段偏移。
pub fn TargetLayout::closure_entry_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 闭包环境字段偏移。
pub fn TargetLayout::closure_env_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 枚举判别子偏移。
pub fn TargetLayout::enum_tag_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 枚举载荷起始偏移。
pub fn TargetLayout::enum_payload_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 结构体字段起始偏移。
pub fn TargetLayout::struct_data_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 元组长度字段偏移。
pub fn TargetLayout::tuple_length_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 元组数据起始偏移。
pub fn TargetLayout::tuple_data_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 映射长度字段偏移。
pub fn TargetLayout::map_length_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 映射容量字段偏移。
pub fn TargetLayout::map_capacity_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 映射条目缓冲指针偏移。
pub fn TargetLayout::map_entries_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes * 2
}

/// 缓冲区容量字段偏移。
pub fn TargetLayout::buffer_capacity_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 缓冲区数据起始偏移。
pub fn TargetLayout::buffer_data_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 只读表长度字段偏移。
pub fn TargetLayout::table_length_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 只读表数据起始偏移。
pub fn TargetLayout::table_data_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 映射与表条目字节数。
pub fn TargetLayout::map_entry_size(self : TargetLayout) -> Int {
  self.pointer_bytes * 2
}

/// 迭代器目标字段偏移。
pub fn TargetLayout::iterator_target_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 迭代器位置字段偏移。
pub fn TargetLayout::iterator_index_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 视图源对象字段偏移。
pub fn TargetLayout::view_source_offset(self : TargetLayout) -> Int {
  self.payload_offset()
}

/// 视图起始下标字段偏移。
pub fn TargetLayout::view_start_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes
}

/// 视图结束下标字段偏移。
pub fn TargetLayout::view_end_offset(self : TargetLayout) -> Int {
  self.payload_offset() + self.pointer_bytes * 2
}

/// 128 位向量字节数。
pub fn TargetLayout::vector_bytes(self : TargetLayout) -> Int {
  16
}

/// 128 位向量对齐字节数。
pub fn TargetLayout::vector_align(self : TargetLayout) -> Int {
  16
}

/// 返回类型在目标布局下的字节大小。
pub fn TargetLayout::ty_size(self : TargetLayout, ty : Ty) -> Int {
  match ty {
    TUnit => 0
    TBool => 1
    TInt(w, _) => int_width_bits(w) / 8
    TFloat(w) => float_width_bits(w) / 8
    TChar => 4
    TVector(_) => self.vector_bytes()
    TRawPtr => self.pointer_bytes
    TText | TBytes | TRefCell(_) | TArray(_) | TFixedArray(_, _)
    | TTable(_, _) | TMap(_, _) | TTuple(_) | TStruct(_) | TEnum(_)
    | TError(_) | TFunc(_, _, _) | TErrorResult(_, _) | TOption(_)
    | TArrayView(_, _) | TStringView | TBytesView => self.pointer_bytes
  }
}

/// 返回类型在目标布局下的自然对齐字节数。
pub fn TargetLayout::ty_align(self : TargetLayout, ty : Ty) -> Int {
  match ty {
    TUnit => 1
    TBool => 1
    TInt(w, _) => int_width_bits(w) / 8
    TFloat(w) => float_width_bits(w) / 8
    TChar => 4
    TVector(_) => self.vector_align()
    TRawPtr => self.pointer_align
    TText | TBytes | TRefCell(_) | TArray(_) | TFixedArray(_, _)
    | TTable(_, _) | TMap(_, _) | TTuple(_) | TStruct(_) | TEnum(_)
    | TError(_) | TFunc(_, _, _) | TErrorResult(_, _) | TOption(_)
    | TArrayView(_, _) | TStringView | TBytesView => self.pointer_align
  }
}

/// 值或槽位在栈帧中占用的机器字单元数；128 位向量占两个字。
pub fn TargetLayout::ty_stack_cells(self : TargetLayout, ty : Ty) -> Int {
  let bytes = self.ty_size(ty)
  let word = self.pointer_bytes
  if bytes <= word {
    1
  } else {
    (bytes + word - 1) / word
  }
}

/// 类型描述布局计算结果。
pub(all) struct TypeLayoutInfo {
  size : Int
  align : Int
  ref_bitmap : Array[Bool]
}

/// 结构体布局：字段按机器字槽依次排列并记录受管理引用位图。
pub fn struct_layout_info(
  layout : TargetLayout,
  fields : Array[StructFieldDesc],
) -> TypeLayoutInfo {
  let word = layout.word_bytes()
  let count = if fields.length() == 0 { 1 } else { fields.length() }
  let bitmap : Array[Bool] = []
  for field in fields {
    bitmap.push(is_managed(field.ty))
  }
  {
    size: layout.align_up(
      layout.struct_data_offset() + count * word,
      layout.pointer_align,
    ),
    align: layout.pointer_align,
    ref_bitmap: bitmap,
  }
}

/// 枚举布局：判别子占一个机器字，载荷按最大构造子槽数分配。
pub fn enum_layout_info(
  layout : TargetLayout,
  cases : Array[EnumCaseDesc],
) -> TypeLayoutInfo {
  let word = layout.word_bytes()
  let mut max_payload = 0
  for item in cases {
    if item.payload.length() > max_payload {
      max_payload = item.payload.length()
    }
  }
  let bitmap : Array[Bool] = []
  for index in 0..<max_payload {
    let mut managed = false
    for item in cases {
      if index < item.payload.length() && is_managed(item.payload[index]) {
        managed = true
      }
    }
    bitmap.push(managed)
  }
  {
    size: layout.align_up(
      layout.enum_payload_offset() + max_payload * word,
      layout.pointer_align,
    ),
    align: layout.pointer_align,
    ref_bitmap: bitmap,
  }
}

/// 错误对象布局：代码、消息与载荷各占一个机器字；载荷按是否可能携带受管理值标记。
pub fn error_layout_info(
  layout : TargetLayout,
  cases : Array[EnumCaseDesc],
) -> TypeLayoutInfo {
  let word = layout.word_bytes()
  let mut payload_managed = false
  for item in cases {
    if item.payload.length() == 1 && is_managed(item.payload[0]) {
      payload_managed = true
    } else if item.payload.length() > 1 {
      payload_managed = true
    }
  }
  {
    size: layout.align_up(
      layout.error_payload_offset() + word,
      layout.pointer_align,
    ),
    align: layout.pointer_align,
    ref_bitmap: [false, true, payload_managed],
  }
}

/// 按类型描述种类计算布局信息。
pub fn type_desc_layout_info(
  layout : TargetLayout,
  desc : TypeDesc,
) -> TypeLayoutInfo {
  match desc.kind {
    KStruct => struct_layout_info(layout, desc.fields)
    KEnum => enum_layout_info(layout, desc.cases)
    KError => error_layout_info(layout, desc.cases)
    _ => {
      size: layout.align_up(
        layout.payload_offset(),
        layout.pointer_align,
      ),
      align: layout.pointer_align,
      ref_bitmap: [],
    }
  }
}

/// 按目标布局重算类型描述的大小、对齐与引用位图。
pub fn normalize_type_desc(layout : TargetLayout, desc : TypeDesc) -> TypeDesc {
  let info = type_desc_layout_info(layout, desc)
  { ..desc, size: info.size, align: info.align, ref_bitmap: info.ref_bitmap }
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

/// 供布局方法调用同类辅助。
pub fn TargetLayout::align_up(self : TargetLayout, value : Int, align : Int) -> Int {
  align_up(value, align)
}
